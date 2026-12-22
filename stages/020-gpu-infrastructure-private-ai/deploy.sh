#!/usr/bin/env bash
# Stage 020: GPU infrastructure (AWS GPU MachineSets, Node Feature Discovery, NVIDIA GPU Operator, Kueue, quotas and
# hardware profiles).
#   deploy.sh [--revision REF]
#       Deploys the component Applications tracking REF (default GIT_REPO_BRANCH, then main) after the read-only
#       prerequisites. Each GPU MachineSet in Git gets the provider fields of the cluster's CPU worker MachineSet in its
#       zone as a Kustomize patch on 020-gpu-machinesets. The GPU ClusterQueue quotas are sized from the Ready GPU nodes of each flavor's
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

KUEUE_PODS_READY_TIMEOUT=3600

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
# Kustomize patches for 020-gpu-machinesets: each GPU MachineSet copies, from the active AWS CPU worker MachineSet whose
# zone ends with its demo.rhoai.io/zone-suffix, the labels (infrastructure ID, OS stream) and every provider field
# except those Git declares (instanceType, blockDevices). The first such worker MachineSet by name is the source.
machineset_patches() {
  local rendered live infra
  rendered=$(oc kustomize "$stage_gitops/020-gpu-machinesets" | ruby -ryaml -rjson -e 'puts JSON.generate(YAML.load_stream(STDIN.read).compact)')
  live=$(oc --request-timeout=10s get machinesets.machine.openshift.io -n openshift-machine-api -o json)
  infra=$(oc --request-timeout=10s get infrastructure cluster -o jsonpath='{.status.infrastructureName}')
  jq -n -c --argjson r "$rendered" --argjson live "$live" --arg infra "$infra" '
    def esc: gsub("~"; "~0") | gsub("/"; "~1");
    [$live.items[] | select((.metadata.labels["demo.rhoai.io/gpu-pool"] // "") == ""
      and .spec.template.spec.providerSpec.value.kind == "AWSMachineProviderConfig"
      and .spec.template.metadata.labels["machine.openshift.io/cluster-api-machine-role"] == "worker"
      and .metadata.labels["machine.openshift.io/cluster-api-cluster"] == $infra
      and (.spec.replicas // 0) > 0)] | sort_by(.metadata.name) as $workers
    | [$r[] | select(.kind == "MachineSet")
        | .metadata.name as $ms | .metadata.annotations["demo.rhoai.io/zone-suffix"] as $z
        | ([$workers[] | select(.spec.template.spec.providerSpec.value.placement.availabilityZone | endswith($z))] | first) as $src
        | if $src == null then error("\($ms): no active AWS CPU worker MachineSet of cluster \($infra) in a zone ending with \($z)") else . end
        | {target: {group: "machine.openshift.io", version: "v1beta1", kind: "MachineSet", name: $ms},
           patch: ([
             ($src.metadata.labels | to_entries[] | {op: "add", path: "/metadata/labels/\(.key | esc)", value: .value}),
             {op: "add", path: "/spec/selector/matchLabels/machine.openshift.io~1cluster-api-cluster", value: $infra},
             ($src.spec.template.metadata.labels | to_entries[] | select(.key != "machine.openshift.io/cluster-api-machineset")
               | {op: "add", path: "/spec/template/metadata/labels/\(.key | esc)", value: .value}),
             ($src.spec.template.spec.providerSpec.value | to_entries[]
               | select(.key | IN("instanceType", "blockDevices", "apiVersion", "kind") | not)
               | {op: "add", path: "/spec/template/spec/providerSpec/value/\(.key | esc)", value: .value})] | tojson)}]
    | {"020-gpu-machinesets": .}'
}
# GPU count per ClusterQueue in a patch file, for the log.
gpu_quota_summary() {
  jq -r '."020-gpu-quotas"[] | "\(.target.name)=\(.patch | fromjson | .[2].value) GPU"' "$1" | paste -sd, - | sed 's/,/, /g'
}
# Nodes with an allocatable NVIDIA GPU (the device plugin advertises it once the driver runs).
# Counts the GPU nodes the queue sizing counts: Ready and schedulable, so a node the driver upgrade has cordoned is
# waited for instead of being sized as zero GPUs.
gpu_node_count() {
  oc --request-timeout=10s get nodes -o json | jq '[.items[] | select((.spec.unschedulable | not)
    and any(.status.conditions[]?; .type == "Ready" and .status == "True")
    and ((.status.allocatable["nvidia.com/gpu"] // "0") | tonumber) > 0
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
[[ $(oc --request-timeout=10s get infrastructure cluster -o jsonpath='{.status.platformStatus.type}') == AWS ]] ||
  { echo "ERROR: the GPU MachineSets in Git are AWS machine pools; this cluster is not on AWS" >&2; exit 1; }
require_node_sizing
quotas=$(mktemp) sized=$(mktemp) patches=$(mktemp); trap 'rm -f "$quotas" "$sized" "$patches"' EXIT
gpu_quota_patches >"$quotas"
machineset_patches | jq -s 'add' - "$quotas" >"$patches"
log_info "GPU MachineSets derived from the worker MachineSets of their zones: $(jq -r '."020-gpu-machinesets" | map(.target.name) | join(", ")' "$patches")"
# First change: the component Applications at the reviewed commit; deploy applies, syncs and waits for each.
"$STAGE_APPS" deploy 020 --revision "$revision" --repo-url "$GIT_REPO_URL" --kustomize-patches "$patches"
echo 'Stage 020 components reconciled; native Automatic operator reconciliation is bounded below.'
check_operator_policy "$ROOT_DIR/gitops/stages/020-gpu-infrastructure-private-ai" --wait 900
# Gang scheduling: Kueue evicts a workload whose pods are not ready within the timeout ("Gang scheduling configuration",
# OpenShift 5.0). The default, 30 minutes, evicted cold Qwen starts on a new GPU node (ModelCar pull 10-15 minutes, then
# load and warm-up; with vLLM's FlashInfer FP4 autotune, since turned off, about 28 more). OpenShift AI creates the Kueue CR
# (Kueue Unmanaged), so the field is patched here rather than declared in Git.
for _ in $(seq 1 60); do oc --request-timeout=10s get kueues.kueue.openshift.io cluster >/dev/null 2>&1 && break; sleep 10; done
oc --request-timeout=10s get kueues.kueue.openshift.io cluster >/dev/null || { log_error "OpenShift AI has not created the Kueue CR"; exit 1; }
oc --request-timeout=30s patch kueues.kueue.openshift.io cluster --type merge -p "$(jq -cn --argjson t "$KUEUE_PODS_READY_TIMEOUT" \
  '{spec: {config: {gangScheduling: {policy: "ByWorkload", byWorkload: {admission: "Parallel", timeoutSeconds: $t}}}}}')" >/dev/null
log_success "Kueue gang scheduling: workloads get ${KUEUE_PODS_READY_TIMEOUT}s to become ready"
# The Machine API boots the GPU nodes; NFD, the driver, the device plugin and GPU Feature Discovery make them usable.
deadline=$((SECONDS + GPU_WAIT_SECONDS))
until [[ $(gpu_node_count) -gt 0 ]]; do
  (( SECONDS < deadline )) || { log_error "No node advertises an NVIDIA GPU (nvidia.com/gpu with nvidia.com/gpu.product) after ${GPU_WAIT_SECONDS}s; check the 020-gpu-machinesets Machines for AWS capacity errors (ClusterPolicy state: $(oc --request-timeout=10s get clusterpolicy gpu-cluster-policy -o jsonpath='{.status.state}' 2>/dev/null || echo unknown))"; exit 1; }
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
log_success "GPU queues sized from the GPU nodes: $(gpu_quota_summary "$sized")"
jq -e '."020-gpu-quotas"[] | select(.target.name == "cq-gpu-rtxpro6000") | .patch | fromjson | .[2].value != "0"' "$sized" >/dev/null ||
  log_warn "No NVIDIA RTX PRO 6000 node: the Stage 040 and 050 models that use the gpu-rtxpro6000 profile cannot be admitted"
