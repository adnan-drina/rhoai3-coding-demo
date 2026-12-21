#!/usr/bin/env bash
# Stage 020: GPU infrastructure (Node Feature Discovery, NVIDIA GPU Operator, Kueue, quotas and hardware profiles) on the
# GPU nodes the environment provides.
#   deploy.sh [--revision REF]
#       Deploys the component Applications tracking REF (default GIT_REPO_BRANCH, then main) after the read-only
#       prerequisites. The GPU ClusterQueue quotas are sized from the Ready GPU nodes of each flavor's
#       nvidia.com/gpu.product and reach 020-gpu-quotas as a Kustomize patch; on a fresh cluster GPU Feature Discovery
#       labels the nodes only after this stage's operators run, so the quotas are sized again once it has.
# Usage: stages/020-gpu-infrastructure-private-ai/deploy.sh [--revision REF]
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
REPO_ROOT="$ROOT_DIR"
source "$ROOT_DIR/scripts/lib.sh"
ref=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --revision) ref="${2:?}"; shift 2 ;;
    *) sed -n 's/^# Usage: //p' "$0" >&2; exit 1 ;;
  esac
done
load_env >&2
ref="${ref:-${GIT_REPO_BRANCH:-main}}"
check_oc_logged_in >&2

# ── GPU queue sizing ──────────────────────────────────────────────────────────
GPU_WAIT_SECONDS="${GPU_WAIT_SECONDS:-1800}"
# Kustomize patches for 020-gpu-quotas: each GPU ClusterQueue gets the GPUs, whole CPUs and whole GiB of memory
# allocatable on the Ready, schedulable nodes whose nvidia.com/gpu.product equals its flavor's (from Git).
gpu_quota_patches() {
  local rendered nodes
  rendered=$(oc kustomize "$stage_gitops/020-gpu-quotas" | ruby -ryaml -rjson -e 'puts JSON.generate(YAML.load_stream(STDIN.read).compact)')
  nodes=$(oc --request-timeout=10s get nodes -o json)
  jq -n -c --argjson r "$rendered" --argjson nodes "$nodes" '
    def cpu: if test("m$") then (.[:-1] | tonumber / 1000) else tonumber end;
    def gib: capture("^(?<n>[0-9.]+)(?<u>[KMGTE]i?)?$") as $m
      | ($m.n | tonumber) * ({"": 1, "Ki": 1024, "Mi": 1048576, "Gi": 1073741824, "Ti": 1099511627776,
          "K": 1e3, "M": 1e6, "G": 1e9, "T": 1e12}[$m.u // ""]) / 1073741824;
    [$nodes.items[] | select((.spec.unschedulable | not) and any(.status.conditions[]?; .type == "Ready" and .status == "True")
      and ((.status.allocatable["nvidia.com/gpu"] // "0") | tonumber) > 0)] as $gpu
    | ($r | map(select(.kind == "ResourceFlavor") | {key: .metadata.name, value: (.spec.nodeLabels["nvidia.com/gpu.product"] // "")})
        | from_entries) as $product
    | [$r[] | select(.kind == "ClusterQueue" and any(.spec.resourceGroups[]; .coveredResources == ["nvidia.com/gpu"]))
        | if [.spec.resourceGroups[0].coveredResources, (.spec.resourceGroups[0].flavors[0].resources | map(.name)),
               .spec.resourceGroups[1].coveredResources, (.spec.resourceGroups[1].flavors | length)]
             != [["cpu", "memory"], ["cpu", "memory"], ["nvidia.com/gpu"], 1]
          then error("\(.metadata.name): expected cpu/memory then one nvidia.com/gpu flavor") else . end
        | .metadata.name as $cq | $product[.spec.resourceGroups[1].flavors[0].name] as $p
        | if ($p // "") == "" then error("\($cq): its GPU flavor selects no nvidia.com/gpu.product") else . end
        | [$gpu[] | select(.metadata.labels["nvidia.com/gpu.product"] == $p)] as $n
        | {target: {group: "kueue.x-k8s.io", version: "v1beta2", kind: "ClusterQueue", name: $cq},
           patch: ([
             {op: "replace", path: "/spec/resourceGroups/0/flavors/0/resources/0/nominalQuota",
              value: ($n | map(.status.allocatable.cpu | cpu | floor) | add // 0 | tostring)},
             {op: "replace", path: "/spec/resourceGroups/0/flavors/0/resources/1/nominalQuota",
              value: "\($n | map(.status.allocatable.memory | gib | floor) | add // 0)Gi"},
             {op: "replace", path: "/spec/resourceGroups/1/flavors/0/resources/0/nominalQuota",
              value: ($n | map(.status.allocatable["nvidia.com/gpu"] | tonumber) | add // 0 | tostring)}] | tojson)}]
    | {"020-gpu-quotas": .}'
}
# GPU count per ClusterQueue in a patch file, for the log.
gpu_quota_summary() {
  jq -r '."020-gpu-quotas"[] | "\(.target.name)=\(.patch | fromjson | .[2].value) GPU"' "$1" | paste -sd, - | sed 's/,/, /g'
}
# Nodes with an allocatable NVIDIA GPU (the device plugin advertises it once the driver runs).
gpu_node_count() {
  oc --request-timeout=10s get nodes -o json | jq '[.items[] | select(((.status.allocatable["nvidia.com/gpu"] // "0") | tonumber) > 0
    and (.metadata.labels["nvidia.com/gpu.product"] // "") != "")] | length'
}

# ── Deploy ────────────────────────────────────────────────────────────────────
require_env GIT_REPO_URL "reviewed Stage 020 source repository"
assert_required_env
STAGE_APPS="$ROOT_DIR/scripts/stage-apps.sh"
revision=$("$STAGE_APPS" select 020 --ref "$ref" --repo-url "$GIT_REPO_URL" \
)
stage_gitops="$ROOT_DIR/gitops/stages/020-gpu-infrastructure-private-ai"
# All prerequisites are read-only and run before the first Application write.
"$STAGE_APPS" status 010 >/dev/null || { echo "ERROR: Stage 010 must be reconciled first" >&2; exit 1; }
oc --request-timeout=10s get "datasciencecluster.v3.datasciencecluster.opendatahub.io" default-dsc -o json | jq -e '.spec.components.kueue.managementState == "Unmanaged"' >/dev/null ||
  { echo "ERROR: the Stage 010 DataScienceCluster must declare Kueue Unmanaged" >&2; exit 1; }
# cert-manager comes with the environment (Red Hat cert-manager Operator, Automatic on its own channel): any Succeeded
# release with the Certificate API established satisfies the Kueue and KServe prerequisite.
oc --request-timeout=10s get csv -A -o json | jq -e 'any(.items[]; (.metadata.name | startswith("cert-manager-operator."))
  and .status.phase == "Succeeded")' >/dev/null &&
  oc --request-timeout=10s wait --for=condition=Established crd/certificates.cert-manager.io --timeout=10s >/dev/null ||
  { echo "ERROR: Provider cert-manager prerequisite unavailable" >&2; exit 1; }
# Existing Applications and objects must already be ours.
"$STAGE_APPS" preflight 020 --repo-url "$GIT_REPO_URL"
oc --request-timeout=10s get nodes -o json | jq -e '(.items | length) > 0 and all(.items[]; .status.nodeInfo.architecture == "amd64")' \
  >/dev/null || { echo "ERROR: Reviewed native source requires amd64 nodes" >&2; exit 1; }
require_node_sizing
quotas=$(mktemp) sized=$(mktemp); trap 'rm -f "$quotas" "$sized"' EXIT
gpu_quota_patches >"$quotas"
# First change: the component Applications at the reviewed commit; deploy applies, syncs and waits for each.
"$STAGE_APPS" deploy 020 --revision "$revision" --repo-url "$GIT_REPO_URL" --kustomize-patches "$quotas"
echo 'Stage 020 components reconciled; native Automatic operator reconciliation is bounded below.'
check_operator_policy "$ROOT_DIR/gitops/stages/020-gpu-infrastructure-private-ai" --wait 900
# GPU nodes come from the environment; NFD, the driver, the device plugin and GPU Feature Discovery make them usable.
deadline=$((SECONDS + GPU_WAIT_SECONDS))
until [[ $(gpu_node_count) -gt 0 ]]; do
  (( SECONDS < deadline )) || { log_error "No node advertises an NVIDIA GPU (nvidia.com/gpu with nvidia.com/gpu.product) after ${GPU_WAIT_SECONDS}s; the environment must provide GPU nodes (ClusterPolicy state: $(oc --request-timeout=10s get clusterpolicy gpu-cluster-policy -o jsonpath='{.status.state}' 2>/dev/null || echo unknown))"; exit 1; }
  log_info "Waiting for GPU nodes to advertise nvidia.com/gpu"
  sleep 15
done
gpu_quota_patches >"$sized"
if ! cmp -s "$quotas" "$sized"; then
  log_info "Sizing the GPU queues from the nodes found: $(gpu_quota_summary "$sized")"
  "$STAGE_APPS" apply 020 --app 020-gpu-quotas --revision "$revision" --repo-url "$GIT_REPO_URL" --kustomize-patches "$sized"
  "$STAGE_APPS" sync 020 --app 020-gpu-quotas
  "$STAGE_APPS" wait 020 --app 020-gpu-quotas --revision "$revision" --repo-url "$GIT_REPO_URL" --timeout 600
fi
log_success "GPU queues sized from the environment's GPU nodes: $(gpu_quota_summary "$sized")"
jq -e '."020-gpu-quotas"[] | select(.target.name == "cq-gpu-rtxpro6000") | .patch | fromjson | .[2].value != "0"' "$sized" >/dev/null ||
  log_warn "No NVIDIA RTX PRO 6000 node: the Stage 040 and 050 models that use the gpu-rtxpro6000 profile cannot be admitted"
