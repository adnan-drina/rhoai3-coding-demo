#!/usr/bin/env bash
# Stage 060 validation (read-only): the four component Applications; the runtime's Agent Sandbox operator, PostgreSQL and
# the gateway and dashboard of the RHOAI 3.6 installer; the agent console's dashboard flag and read-only discovery
# permissions; the native MCP lifecycle operator and the two native OpenShift MCP servers. The workspaces opencode and
# hermes are gateway objects that deploy.sh reads back; reading them here would need a gateway credential.
# Full-stage acceptance (persona handshake, agent lifecycle) is pending by design, so a complete run exits 2 at best;
# --component checks one component and exits 0 when it passes. --static checks only the repository render.
# Usage: stages/060-agent-runtime-and-agentops/validate.sh [--static | --component 060-openshell-runtime|060-agent-console|mcp-lifecycle|060-agent-tools]
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
source "$REPO_ROOT/scripts/lib.sh"
COMPONENT=""
case "${1:-}" in
  --static) "$REPO_ROOT/scripts/stage-apps.sh" check-static 060; exit 0 ;;
  --component) COMPONENT=${2:?}; [[ $# -eq 2 ]] || { sed -n 's/^# Usage: //p' "$0" >&2; exit 1; } ;;
  "") ;;
  *) sed -n 's/^# Usage: //p' "$0" >&2; exit 1 ;;
esac
load_env
check_oc_logged_in
GITOPS=gitops/stages/060-agent-runtime-and-agentops
read_json() { oc --request-timeout=10s get "$@" --ignore-not-found -o json 2>/dev/null || true; }
yes_no() { jq -e "$@" >/dev/null 2>&1 && echo yes || echo no; }
# Application tracking the branch: Synced, Healthy, and its last operation a successful sync of this source.
reconciled() {
  read_json applications.argoproj.io "$1" -n openshift-gitops | yes_no --arg repo "$GIT_REPO_URL" --arg path "$GITOPS/$1" --arg rev "${GIT_REPO_BRANCH:-main}" '
    .spec as $s | .status as $st | $s.source.repoURL == $repo and $s.source.path == $path and $s.project == "rhoai-demo"
    and $s.source.targetRevision == $rev and $s.sources == null and (.metadata.ownerReferences // [] | length) == 0
    and $s.destination == {server: "https://kubernetes.default.svc", namespace: "openshift-gitops"}
    and $st.sync.status == "Synced" and $st.health.status == "Healthy"
    and $st.operationState.phase == "Succeeded" and $st.operationState.syncResult.source.path == $s.source.path'
}

# ── 060-openshell-runtime: the operator, the database and the installer's two Helm releases in ai-agents ──────
NS=ai-agents
rolled_out() { read_json deployment "$1" -n "$2" | yes_no '(.spec.replicas // 1) as $n | .status as $s | $n > 0 and $s.observedGeneration == .metadata.generation
  and all("replicas", "updatedReplicas", "readyReplicas", "availableReplicas"; ($s[.] // 0) == $n)'; }
validate_runtime() {
  local sub csv
  record "060-openshell-runtime reconciled from this repository" "$(reconciled 060-openshell-runtime)"
  sub=$(read_json subscription agent-sandbox-operator -n agent-sandbox-system)
  csv=$(read_json csv "$(jq -r '.status.installedCSV // "none"' <<<"${sub:-null}")" -n agent-sandbox-system)
  record "Agent Sandbox operator on the stable channel, current CSV Succeeded" "$(yes_no --argjson c "${csv:-null}" \
    '.spec.channel == "stable" and .status.installedCSV == .status.currentCSV and $c.status.phase == "Succeeded"' <<<"${sub:-null}")"
  record "Sandbox API served (agents.x-k8s.io)" "$(read_json crd sandboxes.agents.x-k8s.io | yes_no 'any(.status.conditions[]?; .type == "Established" and .status == "True")')"
  record "OpenShell PostgreSQL ready" "$(read_json statefulset openshell-db -n "$NS" | yes_no '.status.readyReplicas == 1')"
  record "Installer state present (openshell-installer)" "$(read_json configmap openshell-installer -n "$NS" | yes_no '(.data["gateway-host"] // "") != ""')"
  record "Gateway Deployment openshell rolled out" "$(rolled_out openshell "$NS")"
  record "Dashboard Deployment openshell-dashboard rolled out" "$(rolled_out openshell-dashboard "$NS")"
}

# ── 060-agent-console: AgentOps flag; ai-developer discovers agents in ai-agents read-only ──────────────────
validate_console() {
  record "060-agent-console reconciled from this repository" "$(reconciled 060-agent-console)"
  record "Dashboard AgentOps enabled" "$(read_json odhdashboardconfig odh-dashboard-config -n redhat-ods-applications |
    yes_no '.spec.dashboardConfig.agentOps == true')"
  # Impersonation does not add OpenShift Group memberships: pass the user's groups explicitly.
  can() {
    local g args=()
    for g in $(read_json groups | jq -r --arg u "$4" '.items[] | select(any(.users[]?; . == $u)) | .metadata.name'); do
      args+=(--as-group="$g"); done
    oc --request-timeout=10s auth can-i "$1" "$2" -n "$3" --as="$4" --as-group=system:authenticated ${args[@]+"${args[@]}"} 2>/dev/null || true
  }
  discovery() {
    local user=$1 ns=$2 resource verb
    for resource in sandboxes.agents.x-k8s.io services; do
      for verb in get list; do [[ $(can "$verb" "$resource" "$ns" "$user") == yes ]] || { echo "cannot $verb $resource in $ns"; return; }; done
    done
    for verb in create delete; do [[ $(can "$verb" sandboxes.agents.x-k8s.io "$ns" "$user") == no ]] || { echo "may $verb sandboxes"; return; }; done
    echo yes
  }
  check "ai-developer discovers agents in ai-agents read-only" "discovery ai-developer ai-agents" yes
}

# ── mcp-lifecycle: the native MCP Lifecycle Operator (DataScienceCluster), its API and its current workload ──────────────────────
validate_mcp_lifecycle() {
  local dsc component deployments
  dsc=$(read_json datasciencecluster.v3.datasciencecluster.opendatahub.io default-dsc)
  component=$(read_json mcplifecycleoperators.components.platform.opendatahub.io default)
  deployments=$(oc --request-timeout=10s get deployments -n redhat-ods-applications -l app.kubernetes.io/name=mcp-lifecycle-operator -o json 2>/dev/null || echo '{}')
  record "MCP lifecycle component Managed and MCPLifecycleOperatorReady" "$(yes_no '.spec.components.mcplifecycleoperator.managementState == "Managed"
    and any(.status.conditions[]?; .type == "MCPLifecycleOperatorReady" and .status == "True")' <<<"$dsc")"
  record "MCPLifecycleOperator owned by the current DataScienceCluster and Ready at its generation" "$(jq -n -e \
    --argjson c "${component:-null}" --argjson d "$dsc" '$c != null and $c.metadata.deletionTimestamp == null and $c.spec.managementState == "Managed"
    and any($c.metadata.ownerReferences[]?; .uid == $d.metadata.uid and .kind == "DataScienceCluster" and .controller == true)
    and $c.status.observedGeneration == $c.metadata.generation
    and any($c.status.conditions[]?; .type == "Ready" and .status == "True" and .observedGeneration == $c.metadata.generation)' >/dev/null && echo yes || echo no)"
  record "One operator Deployment, owned by the component, rolled out" "$(jq -n -e --argjson ds "$deployments" \
    --argjson c "${component:-null}" '($ds.items // []) | length == 1 and (.[0] | (.spec.replicas // 1) as $n | .status as $s
    | .metadata.deletionTimestamp == null and any(.metadata.ownerReferences[]?; .uid == $c.metadata.uid and .kind == "MCPLifecycleOperator" and .controller == true)
    and $n > 0 and $s.observedGeneration == .metadata.generation
    and all("replicas", "updatedReplicas", "readyReplicas", "availableReplicas"; ($s[.] // 0) == $n))' >/dev/null && echo yes || echo no)"
  record "MCPServer API established, v1beta1 served and stored (mcp.x-k8s.io)" "$(read_json crd mcpservers.mcp.x-k8s.io | yes_no '.spec.group == "mcp.x-k8s.io"
    and any(.spec.versions[]; .name == "v1beta1" and .served and .storage) and any(.status.conditions[]?; .type == "Established" and .status == "True")')"
}

# ── 060-agent-tools: the token-less read-only server and the token-bearing read-write server ──────────────────
# TOML subset of config.toml (key = value, [table], [[array-table]]) as JSON; values are TOML literals JSON shares.
toml_json() {
  awk '/^[[:space:]]*(#|$)/ { next }
    /^\[\[.*\]\]$/ { t = substr($0, 3, length($0) - 4); n[t]++; prefix = "\"" t "\"," (n[t] - 1) ","; next }
    /^\[.*\]$/ { prefix = "\"" substr($0, 2, length($0) - 2) "\","; next }
    { k = $0; sub(/[[:space:]]*=.*/, "", k); v = $0; sub(/^[^=]*=[[:space:]]*/, "", v); print "[[" prefix "\"" k "\"]," v "]" }' |
    jq -n 'reduce inputs as [$path, $value] ({}; setpath($path; $value))'
}
MCP_IMAGE=$(jq -r '.image' "$REPO_ROOT/$GITOPS/060-agent-tools/catalog-source.json")
# check_server NAME READ_ONLY REQUIRE_OAUTH ROUTE SERVICE_ACCOUNT
check_server() {
  local name=$1 read_only=$2 oauth=$3 route=$4 sa=$5 server obj resource deployment
  server=$(read_json mcpservers.mcp.x-k8s.io "$name" -n mcp-servers)
  [[ -n "$server" ]] || { echo "MCPServer $name absent"; return; }
  obj=$(read_json route "$name" -n mcp-servers)
  if [[ "$route" == true ]]; then
    jq -e --arg n "$name" '.metadata.annotations["argocd.argoproj.io/tracking-id"] == "060-agent-tools:route.openshift.io/Route:mcp-servers/\($n)"
      and (.metadata.ownerReferences // [] | length) == 0 and .spec.tls == {termination: "edge", insecureEdgeTerminationPolicy: "Redirect"}
      and .spec.to.name == $n and .spec.port.targetPort == 8080
      and any(.status.ingress[]?.conditions[]?; .type == "Admitted" and .status == "True")' <<<"${obj:-null}" >/dev/null 2>&1 ||
      { echo "HTTPS edge Route differs or is not admitted"; return; }
  else
    [[ -z "$obj" ]] || { echo "token-less server must not have a Route"; return; }
  fi
  oc --request-timeout=10s get configmap "$name" -n mcp-servers -o jsonpath='{.data.config\.toml}' | toml_json |
    jq -e --argjson ro "$read_only" --argjson oauth "$oauth" '.stateless == true and .skip_jwt_verification == true and .disable_dynamic_client_registration == true
      and .require_oauth == $oauth and .read_only == $ro and ($ro or .disable_destructive == false)
      and .cluster_auth_mode == "passthrough" and .cluster_provider_strategy == "in-cluster" and .require_tls == false
      and .toolsets == ["core", "config"] and (.enabled_tools // [] | length) == 0 and (.disabled_tools // [] | length) == 0
      and .denied_resources == [{group: "", version: "v1", kind: "Secret"}]' >/dev/null || { echo "caller-auth/read-only/tool policy differs"; return; }
  # The MCPServer v1beta1 contract: Accepted, Available (a replica Ready) and Verified (MCP handshake answered).
  jq -e --arg image "$MCP_IMAGE" '[.status.conditions[]?] as $cond | .spec.source.containerImage.ref == $image and .spec.config.port == 8080 and .spec.config.path == "/mcp"
    and all("Accepted", "Available", "Verified"; . as $t | [$cond[] | select(.type == $t)] | length == 1
      and .[0].status == "True" and .[0].observedGeneration == $ARGS.named.g)' \
    --argjson g "$(jq '.metadata.generation' <<<"$server")" <<<"$server" >/dev/null || { echo "image, handshake configuration or readiness differs"; return; }
  for resource in deployment service networkpolicy; do
    read_json "$resource" "$name" -n mcp-servers | jq -e --arg uid "$(jq -r '.metadata.uid' <<<"$server")" \
      'any(.metadata.ownerReferences[]?; .uid == $uid and .kind == "MCPServer" and .controller == true)' >/dev/null 2>&1 ||
      { echo "$resource is not controlled by the MCPServer"; return; }
  done
  deployment=$(read_json deployment "$name" -n mcp-servers)
  jq -e --arg sa "$sa" --arg image "$MCP_IMAGE" '(.spec.replicas // 1) as $n | .status as $s | .spec.template.spec.serviceAccountName == $sa
    and (.spec.template.spec.containers | length == 1 and .[0].image == $image) and $s.observedGeneration == .metadata.generation
    and all("replicas", "updatedReplicas", "readyReplicas", "availableReplicas"; ($s[.] // 0) == $n)' <<<"$deployment" >/dev/null ||
    { echo "Deployment service account, image or rollout differs"; return; }
  echo yes
}
validate_agent_tools() {
  local ns binding
  record "060-agent-tools reconciled from this repository" "$(reconciled 060-agent-tools)"
  ns=$(read_json namespace mcp-servers)
  record "MCP hosting project tracked, named and visible in the dashboard" "$(yes_no '.metadata.annotations["argocd.argoproj.io/tracking-id"]
    == "060-agent-tools:/Namespace:openshift-gitops/mcp-servers" and .metadata.annotations["openshift.io/display-name"] == "MCP servers"
    and .metadata.labels["opendatahub.io/dashboard"] == "true"' <<<"${ns:-null}")"
  binding=$(read_json rolebinding mcp-host-admin -n mcp-servers)
  record "Hosting project grants admin only to the rhods-admins group" "$(yes_no '.roleRef == {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: "admin"}
    and .subjects == [{apiGroup: "rbac.authorization.k8s.io", kind: "Group", name: "rhods-admins"}]' <<<"${binding:-null}")"
  check "openshift-mcp-server: token-less, read-only, in-cluster only" "check_server openshift-mcp-server true false false openshift-mcp-server-ro" yes
  check "openshift-mcp-server-rw: token required, read-write, HTTPS Route" "check_server openshift-mcp-server-rw false true true openshift-mcp-server" yes
  check "MCP registry (MLflow) lists both servers, active, each with its serving endpoint" registry_entries yes
}
# Each catalog-source.json registry server exists in the MLflow MCP registry (workspace mcp-servers) with its version
# active and exactly one access endpoint: the server's serving address (in-cluster) or its HTTPS Route.
registry_entries() {
  local pin="$REPO_ROOT/gitops/stages/060-agent-runtime-and-agentops/060-agent-tools/catalog-source.json" work port entry name url
  local version path
  work=$(mktemp -d)
  oc --request-timeout=15s get configmap service-ca -n openshift-config-managed -o jsonpath='{.data.ca-bundle\.crt}' >"$work/ca.crt"
  oc port-forward -n redhat-ods-applications svc/mlflow :8443 >"$work/forward.log" 2>&1 & local pf=$!
  for _ in $(seq 1 30); do port=$(sed -n 's/^Forwarding from 127\.0\.0\.1:\([0-9]*\).*/\1/p' "$work/forward.log" | head -1); [[ -n "$port" ]] && break; sleep 1; done
  reg() {
    printf 'header = "Authorization: Bearer %s"\n' "$(oc whoami -t)" |
      curl --config - -sf --max-time 30 --resolve "mlflow.redhat-ods-applications.svc:$port:127.0.0.1" --cacert "$work/ca.crt" \
        -H 'X-MLFLOW-WORKSPACE: mcp-servers' "https://mlflow.redhat-ods-applications.svc:$port/mlflow/api/3.0/mlflow/mcp-servers$1"
  }
  version=$(jq -r '.registry_version' "$pin")
  while IFS= read -r entry; do
    name=$(jq -r '.name' <<<"$entry"); path=$(jq -rn --arg n "$name" '$n | @uri')
    case "$(jq -r '.endpoint' <<<"$entry")" in
      mcpserver) url=$(read_json mcpservers.mcp.x-k8s.io "$(jq -r '.server' <<<"$entry")" -n mcp-servers | jq -r '.status.address.url // ""') ;;
      route) url="https://$(read_json route "$(jq -r '.server' <<<"$entry")" -n mcp-servers | jq -r '.spec.host // ""')/mcp" ;;
    esac
    reg "/$path/versions/$(jq -rn --arg v "$version" '$v | @uri')" | jq -e '(.mcp_server_version // .) | .status == "active"' >/dev/null ||
      { echo "$name $version not active"; kill $pf 2>/dev/null; rm -rf "$work"; return; }
    reg "/$path/endpoints" | jq -e --arg u "$url" '[.mcp_access_endpoints // [] | .[].url] == [$u]' >/dev/null ||
      { echo "$name endpoint is not $url"; kill $pf 2>/dev/null; rm -rf "$work"; return; }
  done < <(jq -c '.registry_servers[]' "$pin")
  kill $pf 2>/dev/null; rm -rf "$work"
  echo yes
}

case "$COMPONENT" in
  "")
    log_step "Stage 060 component Applications"
    check_stage_applications 060
    validate_runtime; validate_console; validate_mcp_lifecycle; validate_agent_tools
    record_warn "Full-stage acceptance" "persona handshake and agent lifecycle remain pending by design" ;;
  060-openshell-runtime) validate_runtime ;;
  060-agent-console) validate_console ;;
  mcp-lifecycle) validate_mcp_lifecycle ;;
  060-agent-tools) validate_mcp_lifecycle; validate_agent_tools ;;
  *) echo "Unknown component $COMPONENT" >&2; exit 1 ;;
esac
echo "Scope: configuration, ownership and readiness; MCP protocol, caller isolation and browser workflows are not qualified here."
validation_summary
