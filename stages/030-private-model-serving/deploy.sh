#!/usr/bin/env bash
# Stage 030: native KServe, the model registry and catalogs, and persistent monitoring, tracking
# REF (default GIT_REPO_BRANCH, then main). Read-only prerequisites first: Stage 010 reconciled and
# declaring what Stage 030 uses, existing objects already ours, a retained registry database intact, the agent
# catalog source ours or the installer's empty one, and serving prerequisites. Never re-points Stage 010 or seeds models.
# Usage: stages/030-private-model-serving/deploy.sh [--revision REF]
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
source "$ROOT_DIR/scripts/lib.sh"
REPO_ROOT="${RHOAI_ENV_ROOT:-$ROOT_DIR}"
load_env
check_oc_logged_in
require_env GIT_REPO_URL "reviewed Stage 030 source repository"
assert_required_env
ref="${GIT_REPO_BRANCH:-main}"
if [[ "${1:-}" == --revision && $# -eq 2 ]]; then ref="$2"; elif [[ $# -ne 0 ]]; then sed -n 's/^# Usage: //p' "$0" >&2; exit 1; fi
STAGE_APPS="$ROOT_DIR/scripts/stage-apps.sh"
revision=$("$STAGE_APPS" select 030 --ref "$ref" --repo-url "$GIT_REPO_URL" \
)
# Agent catalog source: the desired ConfigMap holds exactly the reviewed source and the two metadata-only agent cards;
# an existing one must be ours, or the installer's empty customer source (the only shape that may be adopted).
agent_catalog_preflight() {

  NAME=agent-catalog-sources
  NS=rhoai-model-registries
  DESIRED="$REPO_ROOT/gitops/stages/030-private-model-serving/030-private-model-serving/model-discovery/agent-catalog-sources.yaml"
  fail() { echo "[FAIL] $*"; exit 1; }
  # A ConfigMap as JSON with each data value parsed from YAML.
  parse_data() { ruby -ryaml -rjson -e 'cm = JSON.parse(STDIN.read)
      cm["parsed"] = (cm["data"] || {}).transform_values { |v| YAML.safe_load(v) }
      puts JSON.generate(cm)'; }

  desired=$(ruby -ryaml -rjson -e 'puts JSON.generate(YAML.load_file(ARGV[0]))' "$DESIRED" | parse_data)
  jq -e '.data | keys == ["governed-coding-agents.yaml", "sources.yaml"]' <<<"$desired" >/dev/null ||
      fail "Desired catalog file inventory differs"
  jq -e '.parsed["sources.yaml"] == {agent_catalogs: [{id: "governed-coding-agents", name: "Governed Coding Agents",
      type: "yaml", enabled: true, properties: {yamlCatalogPath: "governed-coding-agents.yaml"}, labels: ["coding"]}]}' \
      <<<"$desired" >/dev/null || fail "Desired source ID/path/schema differs"
  jq -e '.parsed["governed-coding-agents.yaml"].agents // [] | length == 2
      and (map({key: .name, value: .displayName}) | from_entries) == {opencode: "OpenCode", hermes: "Hermes"}
      and all(.[]; (.readme // "") != "" and (.templates | not) and (.artifacts | not))' <<<"$desired" >/dev/null ||
      fail "Desired agent cards must be the two reviewed metadata-only entries"

  if [[ -z "$(oc --request-timeout=10s get namespace "$NS" --ignore-not-found -o name)" ]]; then
      echo "[PASS] Agent catalog namespace absent; clean installation"
      return 0
  fi
  existing=$(oc --request-timeout=10s get configmap "$NAME" -n "$NS" --ignore-not-found -o json)
  if [[ -n "$existing" ]]; then
      jq -e '(.metadata.ownerReferences // [] | length) == 0 and .metadata.deletionTimestamp == null and (.immutable | not)' \
          <<<"$existing" >/dev/null || fail "Catalog configuration is native-owned, terminating, or immutable"
      tracking=$(jq -r '.metadata.annotations["argocd.argoproj.io/tracking-id"] // ""' <<<"$existing")
      if [[ "$tracking" != "030-private-model-serving:/ConfigMap:$NS/$NAME" ]]; then
          [[ -z "$tracking" ]] && jq -e '(.binaryData | not) and (.data | keys) == ["sources.yaml"]' <<<"$existing" >/dev/null ||
              fail "Foreign catalog configuration requires reviewed merge"
          parse_data <<<"$existing" | jq -e '.parsed["sources.yaml"] == {agent_catalogs: []}' >/dev/null ||
              fail "Existing custom agent sources cannot be overwritten"
      fi
  fi
  echo "[PASS] Agent catalog source ownership/content preflight"
}

# Read-only prerequisites precede even sizing and the first Application write.
fail() { echo "ERROR: $*" >&2; exit 1; }
read_optional() { oc --request-timeout=10s get "$@" --ignore-not-found -o json; }
REG_NS=rhoai-model-registries
"$STAGE_APPS" status 010 >/dev/null || fail "Stage 010 must be reconciled first"
read_optional "datasciencecluster.v3.datasciencecluster.opendatahub.io" default-dsc | jq -e --arg ns "$REG_NS" '.spec.components
  | .kserve.managementState == "Managed" and .aiHub.managementState == "Managed" and .aiHub.instancesNamespace == $ns' >/dev/null ||
  fail "The Stage 010 DataScienceCluster must declare KServe and AI Hub Managed (registries in $REG_NS)"
read_optional odhdashboardconfig odh-dashboard-config -n redhat-ods-applications | jq -e '.spec.dashboardConfig
  | .agentsCatalog == true and .disableModelCatalog == false and .disableModelRegistry == false and .toolCalling == true
    and .mcpCatalog == true and .mcpRegistry == true' >/dev/null || fail "The Stage 010 dashboard configuration must enable the catalogs and registry"
# Existing Application identity and rendered objects. The registry namespace is either untracked (the RHOAI 3.6 operator
# creates it from the DataScienceCluster aiHub.instancesNamespace; this stage adopts it) or already this stage's.
# The one ConfigMap, agent-catalog-sources, is a reviewed adoption: the RHOAI 3.6 model registry operator creates it
# empty (agent_catalogs: []) and agent_catalog_preflight below accepts only that shape or this stage's own, so the
# generic guard skips the kind.
"$STAGE_APPS" preflight 030 --repo-url "$GIT_REPO_URL" --skip-kind ConfigMap
registry_ns=$(read_optional namespace "$REG_NS")
if [[ -n "$registry_ns" ]]; then
  jq -e '(.metadata.annotations["argocd.argoproj.io/tracking-id"] // "" | . == "" or startswith("030-private-model-serving:"))
    and .metadata.deletionTimestamp == null' <<<"$registry_ns" >/dev/null || fail "Registry namespace is tracked by another component or being deleted"
fi
# Existing deployments keep their native registry database; a partial leftover forbids a clean recreation.
registry_crd=$(read_optional customresourcedefinition modelregistries.modelregistry.opendatahub.io)
registry=""
[[ -n "$registry_crd" ]] && registry=$(read_optional modelregistries.modelregistry.opendatahub.io demo-registry -n "$REG_NS")
claim=$(read_optional pvc demo-registry-postgres-storage -n "$REG_NS")
credential=$(read_optional secret demo-registry-postgres-credentials -n "$REG_NS" | jq -c '{metadata}' 2>/dev/null || true)
if [[ -n "$registry" ]]; then
  expected_spec=$(ruby -ryaml -rjson -e 'puts JSON.generate(YAML.load_file(ARGV[0])["spec"])' \
    "$ROOT_DIR/gitops/stages/030-private-model-serving/030-private-model-serving/model-discovery/registry/modelregistry-demo.yaml")
  jq -e --argjson spec "$expected_spec" '.spec == $spec' <<<"$registry" >/dev/null ||
    fail "Existing registry native spec differs from reviewed source"
  uid=$(jq -r '.metadata.uid' <<<"$registry")
  controlled='any(.metadata.ownerReferences[]?; .uid == $uid and .controller == true)'
  [[ -n "$claim" ]] && jq -e --arg uid "$uid" ".metadata.deletionTimestamp == null and .status.phase == \"Bound\" and $controlled" \
    <<<"$claim" >/dev/null || fail "Existing registry database missing or foreign"
  [[ -n "$credential" ]] && jq -e --arg uid "$uid" "$controlled" <<<"$credential" >/dev/null ||
    fail "Existing registry credential missing or foreign"
elif [[ -n "$claim" || -n "$credential" ]]; then
  fail "Partial retained registry database forbids clean recreation"
fi
# Platform monitoring configuration belongs to 010-observability-operators.
for config in openshift-monitoring/cluster-monitoring-config openshift-user-workload-monitoring/user-workload-monitoring-config; do
  cm=$(read_optional configmap "${config#*/}" -n "${config%%/*}")
  [[ -z "$cm" ]] || jq -e '.metadata.annotations["argocd.argoproj.io/tracking-id"] // ""
    | startswith("010-observability-operators:")' <<<"$cm" >/dev/null ||
    fail "Platform monitoring configuration must be owned by 010-observability-operators"
done
require_default_storage_class >/dev/null
oc --request-timeout=10s get namespace redhat-ods-applications openshift-gitops >/dev/null
echo "PASS Read-only foundation declarations and native storage prerequisites"
agent_catalog_preflight
if [[ -n "$(oc --request-timeout=10s get applications.argoproj.io 030-private-model-serving -n openshift-gitops --ignore-not-found -o jsonpath='{.metadata.uid}')" ]]; then
  # An existing discovery update must not start models deliberately parked at zero replicas.
  check_serving_prerequisites 030
else
  # Exit 2 is ready with a warning, such as a GPU pool waiting for AWS capacity.
  gpu_rc=0; "$ROOT_DIR/stages/020-gpu-infrastructure-private-ai/validate.sh" --readiness || gpu_rc=$?
  (( gpu_rc == 0 || gpu_rc == 2 )) || { echo "ERROR: Stage 020 GPU readiness failed" >&2; exit 1; }
fi
require_node_sizing
# First change: this stage's own Application at the reviewed commit; deploy applies, syncs and waits for it.
"$STAGE_APPS" deploy 030 --revision "$revision" --repo-url "$GIT_REPO_URL"
for _ in $(seq 1 120); do
  if "$SCRIPT_DIR/validate.sh"; then exit 0; fi
  sleep 5
done
echo "ERROR: native Stage 030 service readiness timed out after Application reconciliation." >&2
exit 1
