#!/usr/bin/env bash
# Stage 050 validation: component Applications, EvalHub storage, TLS, tokens and configured RBAC, and an
# authenticated EvalHub discovery call. Read-only (local port-forwards only); never submits an evaluation.
# --job-id with --mlflow-run-id also proves one completed evaluation and its MLflow run.
# Exit 0: everything passed, including a completed evaluation; 1: a check failed; 2: services ready, evaluation
# evidence not supplied or not complete.
# Usage: stages/050-model-evaluation/validate.sh [--job-id ID --mlflow-run-id RUN]
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
source "$REPO_ROOT/scripts/lib.sh"
JOB_ID="" RUN_ID=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --job-id) JOB_ID=${2:-}; shift 2 ;;
    --mlflow-run-id) RUN_ID=${2:-}; shift 2 ;;
    *) sed -n 's/^# Usage: //p' "$0" >&2; exit 1 ;;
  esac
done
if [[ -n "$JOB_ID$RUN_ID" ]]; then
  [[ "$JOB_ID" =~ ^[A-Za-z0-9_-]+$ && "$RUN_ID" =~ ^[a-fA-F0-9]{32}$ ]] ||
    { echo "Provide both a valid --job-id and a 32-character --mlflow-run-id" >&2; exit 1; }
fi
load_env
check_oc_logged_in

APPS=redhat-ods-applications
TENANT=evaluated-models
read_json() { oc --request-timeout=10s get "$@" -o json 2>/dev/null || echo '{}'; }
# Secret key names only; credential values never reach the validator.
secret_keys() {
  oc --request-timeout=10s get secret "$1" -n "$2" -o go-template='{{range $k, $v := .data}}{{$k}}{{"\n"}}{{end}}' 2>/dev/null || true
}
has_keys() { local name=$1 ns=$2 key keys; shift 2; keys=$(secret_keys "$name" "$ns"); for key in "$@"; do grep -qx "$key" <<<"$keys" || return 1; done; }
yes_no() { jq -e "$@" >/dev/null && echo yes || echo no; }
# jq: a workload with current, fully ready replicas.
FRESH='def fresh: (.spec.replicas // 1) as $n | .status as $s | $n > 0 and .metadata.generation != null
  and $s.observedGeneration == .metadata.generation and ($s.readyReplicas // 0) >= $n
  and ($s.updatedReplicas // 0) == $n and ($s.replicas // 0) == $n and ($s.availableReplicas // 0) == $n;'

# ── Component Applications ────────────────────────────────────────────────────
check_stage_applications 050
# A deliberately stopped candidate model (serving.kserve.io/stop) leaves 050-model-qualification Suspended;
# nothing else may be unhealthy.
parked_only() {
  local app resource
  app=$(read_json applications.argoproj.io 050-model-qualification -n openshift-gitops)
  [[ $(jq -r '.status.health.status // ""' <<<"$app") == Suspended ]] || { echo yes; return; }
  while IFS= read -r resource; do
    [[ $(jq -r '.health' <<<"$resource") == "Suspended" && $(jq -r '.kind' <<<"$resource") == InferenceService ]] || { echo no; return; }
    [[ $(oc --request-timeout=10s get inferenceservice "$(jq -r '.name' <<<"$resource")" -n "$(jq -r '.namespace' <<<"$resource")" \
      -o jsonpath='{.metadata.annotations.serving\.kserve\.io/stop}' 2>/dev/null) == true ]] || { echo no; return; }
  done < <(jq -c '.status.resources[]? | {kind, name, namespace, health: (.health.status // "Healthy")} | select(.health != "Healthy")' <<<"$app")
  echo yes
}
check "050-model-qualification is Suspended only by a stopped candidate InferenceService" parked_only yes
# Each helper model (the risk assessment model and the guardrail's guard model) is registered once (pinned version
# and artifact, the labels and properties of model-registry-metadata.json) and its InferenceService is linked to it.
helper_model_record() {
  local dir="$REPO_ROOT/gitops/stages/050-model-evaluation/050-model-qualification" name=$1 title=$2
  local host meta uri rev model mid vid isvc
  host=$(oc --request-timeout=10s get modelregistries.modelregistry.opendatahub.io demo-registry -n rhoai-model-registries \
    -o jsonpath='{.status.hosts[0]}' 2>/dev/null) || { echo "demo-registry unreadable"; return; }
  registry() {
    printf 'header = "Authorization: Bearer %s"\n' "$(oc whoami -t)" |
      curl --config - -sf --max-time 20 "https://$host/api/model_registry/v1alpha3$1"
  }
  uri=$(oc kustomize "$dir" | yaml_json | jq -r --arg n "$name" '.[] | select(.kind == "InferenceService" and .metadata.name == $n)
    | .spec.predictor.model.storageUri')
  case "$uri" in
    hf://*) rev=${uri##*:} ;;
    oci://*@sha256:*) rev=${uri##*@sha256:} ;;
    *) echo "$name source not pinned"; return ;;
  esac
  meta=$(jq -c -e --arg t "$title" '.[$t]' "$dir/model-registry-metadata.json") || { echo "$title metadata missing"; return; }
  model=$(registry '/registered_models?pageSize=500' | jq -c --arg t "$title" '[.items[] | select(.name == $t)]') ||
    { echo "registry listing failed"; return; }
  [[ $(jq length <<<"$model") == 1 ]] || { echo "$title not registered exactly once"; return; }
  jq -e --argjson m "$meta" '.[0].customProperties // {} | . as $p
    | ([to_entries[] | select(.value == {metadataType: "MetadataStringValue", string_value: ""}) | .key] | sort) == ($m.labels | sort)
    and all($m.properties | to_entries[]; $p[.key].string_value == .value)' <<<"$model" >/dev/null ||
    { echo "$title labels or properties differ from model-registry-metadata.json"; return; }
  mid=$(jq -r '.[0].id' <<<"$model")
  vid=$(registry "/registered_models/$mid/versions?pageSize=500" | jq -r --arg v "source-$rev" \
    '[.items[] | select(.name == $v)] | if length == 1 then .[0].id else "" end')
  [[ -n "$vid" ]] || { echo "$title version source-$rev not registered exactly once"; return; }
  registry "/model_versions/$vid/artifacts" | jq -e --arg u "$uri" '[.items[] | .uri] == [$u]' >/dev/null ||
    { echo "$title artifact differs"; return; }
  isvc=$(read_json inferenceservice "$name" -n "$TENANT")
  jq -e --arg m "$mid" --arg v "$vid" '.metadata.labels // {} | .["modelregistry.opendatahub.io/name"] == "demo-registry"
    and .["modelregistry.opendatahub.io/registered-model-id"] == $m and .["modelregistry.opendatahub.io/model-version-id"] == $v' \
    <<<"$isvc" >/dev/null || { echo "InferenceService $name not linked to $title"; return; }
  echo yes
}
check "Risk assessment model registered with its labels and linked to its InferenceService" \
  "helper_model_record gemma-2-9b-abliterated gemma-2-9b-it-abliterated" yes
check "Guard model registered with its labels and linked to its InferenceService" \
  "helper_model_record gpt-oss-safeguard-20b gpt-oss-safeguard-20b" yes
# Model call traces: every model server in the tenant sends its request spans to the platform OpenTelemetry Collector
# (Tempo, "Managing OpenShift AI" 12.5) and none collects detailed traces, whose engine timing work would skew the
# latency and throughput the qualification measures.
model_trace_args() {
  read_json inferenceservice -n "$TENANT" | jq -e --arg e "--otlp-traces-endpoint=https://data-science-collector-collector-headless.redhat-ods-monitoring.svc:4317" \
    '[.items[]? | .spec.predictor.model.args // []] | length > 0
      and all(any(.[]; . == $e) and all(.[]; startswith("--collect-detailed-traces") | not))' >/dev/null &&
    echo yes || echo "an InferenceService lacks the platform trace endpoint or collects detailed traces"
}
check "Model servers trace to the platform collector without detailed traces" model_trace_args yes
# Guardrail traces (Guardrails guide 1.2.8): the OTEL endpoint on the CR starts the server instrumented, and the
# config.yaml tracing block (written by the provision-evalhub-model-auth hook) adds rail spans with the messages,
# through the OpenTelemetryWithInput adapter so blocked attacks keep the caller's message.
# guardrail-trace-collector forwards them to the platform Tempo and to MLflow experiment models-onboarding.
guardrail_tracing() {
  read_json nemoguardrails candidate-guardrails -n "$TENANT" | jq -e \
    '[.spec.env[]? | select(.name == "OTEL_EXPORTER_OTLP_ENDPOINT") | .value]
      == ["http://guardrail-trace-collector-collector.evaluated-models.svc:4317"]' >/dev/null ||
    { echo "candidate-guardrails does not export to guardrail-trace-collector"; return; }
  read_json deployment guardrail-trace-collector-collector -n "$TENANT" | jq -e '(.status.availableReplicas // 0) >= 1' >/dev/null ||
    { echo "guardrail-trace-collector is not available"; return; }
  local cfg
  cfg="$(read_json configmap candidate-guardrails-config -n "$TENANT")"
  jq -r '.data["config.yaml"] // ""' <<<"$cfg" |
    awk '/^tracing:/{t=1;next} /^[^ ]/{t=0} t&&/enabled: true/{e=1} t&&/enable_content_capture: true/{c=1} t&&/name: OpenTelemetryWithInput$/{a=1} END{exit !(e&&c&&a)}' ||
    { echo "candidate-guardrails-config has no tracing block with content capture and adapter OpenTelemetryWithInput"; return; }
  # The adapter that gives blocked attacks their Request (config.py from candidate-guardrails-prompts).
  jq -r '.data["config.py"] // ""' <<<"$cfg" | grep -q 'register_log_adapter(OpenTelemetryWithInputAdapter)' &&
    echo yes || echo "candidate-guardrails-config has no config.py registering OpenTelemetryWithInput"
}
check "Guardrail traces rails and messages to Tempo and MLflow models-onboarding" guardrail_tracing yes
# The Tempo leg: guardrail-trace-collector exports over TLS to the platform collector's headless Service (its
# certificate names only that Service), and our NetworkPolicy beside the operator's admits its pods on 4317 only.
guardrail_platform_export() {
  read_json opentelemetrycollector guardrail-trace-collector -n "$TENANT" | jq -e '.spec.config as $c
    | $c.exporters["otlp_grpc/platform"].endpoint == "data-science-collector-collector-headless.redhat-ods-monitoring.svc:4317"
      and $c.exporters["otlp_grpc/platform"].tls.ca_file == "/var/run/secrets/kubernetes.io/serviceaccount/service-ca.crt"
      and ($c.service.pipelines["traces/platform"].exporters // [] | index("otlp_grpc/platform") != null)' >/dev/null ||
    { echo "guardrail-trace-collector has no TLS export to the platform collector"; return; }
  read_json networkpolicy guardrail-trace-collector-otlp-ingress -n redhat-ods-monitoring | jq -e '
    .spec.podSelector.matchLabels["app.kubernetes.io/instance"] == "redhat-ods-monitoring.data-science-collector"
    and [.spec.ingress[]?.ports[]? | "\(.protocol)/\(.port)"] == ["TCP/4317"]
    and [.spec.ingress[]?.from[]? | .namespaceSelector.matchLabels["kubernetes.io/metadata.name"]] == ["evaluated-models"]
    and [.spec.ingress[]?.from[]? | .podSelector.matchLabels["app.kubernetes.io/instance"]] == ["evaluated-models.guardrail-trace-collector"]' \
    >/dev/null && echo yes || echo "NetworkPolicy guardrail-trace-collector-otlp-ingress missing or wider than TCP 4317 from the guardrail collector"
}
check "Guardrail collector forwards to the platform collector through its own NetworkPolicy" guardrail_platform_export yes
# Models dashboard: evaluated-models-vllm-dashboard is the only source of kserve_vllm:* in the tenant. A second job for
# the same pod (the platform adding the prefix itself, or a candidate moved to LLMInferenceService) would make the
# dashboard's sum-by-model queries count every request twice; remove the ServiceMonitor when this fails (BACKLOG).
kserve_vllm_single_source() {
  local host out
  host=$(oc --request-timeout=10s get route thanos-querier -n openshift-monitoring -o jsonpath='{.spec.host}' 2>/dev/null)
  [[ -n "$host" ]] || { echo "Thanos querier route not found"; return; }
  out=$(printf 'header = "Authorization: Bearer %s"\n' "$(oc whoami -t)" |
    curl --config - -sk -m 20 -G "https://$host/api/v1/query" --data-urlencode \
      "query=count by (pod) (count by (pod, job) (kserve_vllm:num_requests_running{namespace=\"$TENANT\"})) > 1") ||
    { echo "Thanos query failed"; return; }
  jq -e '.status == "success"' <<<"$out" >/dev/null || { echo "Thanos query failed"; return; }
  jq -e '.data.result == []' <<<"$out" >/dev/null && echo yes ||
    echo "kserve_vllm:* from more than one job for: $(jq -r '[.data.result[].metric.pod] | join(", ")' <<<"$out")"
}
check "Models dashboard series of $TENANT come from one scrape job per pod" kserve_vllm_single_source yes
# Stage 020 owns the ClusterQueues; this stage owns the consumer LocalQueues in the tenant.
for queue in lq-gpu-reserved-demo lq-gpu-rtxpro6000; do
  record "LocalQueue $queue Active in $TENANT" "$(read_json localqueue "$queue" -n "$TENANT" |
    yes_no 'any(.status.conditions[]?; .type == "Active" and .status == "True")')"
done

# ── Dashboard and the shared MLflow (Stage 010) ───────────────────────────────
record "Evaluation dashboard configuration" "$(read_json odhdashboardconfig odh-dashboard-config -n "$APPS" |
  yes_no '.spec.dashboardConfig.disableLMEval == false')"
record "evalhub PostgreSQL current and ready" "$(read_json statefulset evalhub-postgresql -n evalhub |
  yes_no "$FRESH"' fresh and (.status.currentRevision // "") != "" and .status.currentRevision == .status.updateRevision')"
record "evalhub durable PostgreSQL PVC Bound" "$(read_json pvc evalhub-postgresql -n evalhub |
  yes_no '.status.phase == "Bound" and (.spec.storageClassName // "") != ""')"
has_keys evalhub-db-credentials evalhub database-user database-password database-name db-url && R=pass || R="keys missing"
record "evalhub database Secret has its required keys" "$R"
MLFLOW=$(read_json mlflows.mlflow.opendatahub.io mlflow)
record "Shared MLflow (Stage 010 010-mlflow) Available" "$(yes_no 'any(.status.conditions[]?; .type == "Available" and .status == "True")' <<<"$MLFLOW")"
# The operator-owned server Deployment carries the custom resource's name (EvalHub with spec.mcp also owns evalhub-mcp).
owned_deployment() {
  read_json deployments -n "$3" | jq -c --arg kind "$1" --argjson cr "$2" "$FRESH"' [.items[]
    | select(.metadata.name == $cr.metadata.name and any(.metadata.ownerReferences[]?;
        .kind == $kind and .uid == $cr.metadata.uid and .controller == true))]
    | if length == 1 and (.[0] | fresh) then .[0] else {} end'
}

# ── EvalHub ───────────────────────────────────────────────────────────────────
HUB=$(read_json evalhubs.trustyai.opendatahub.io evalhub -n evalhub)
record "Native EvalHub multi-tenant PostgreSQL ready" "$(yes_no '.status.ready == "True" and .status.phase == "Ready"
  and .spec.tenancy == "multi" and .spec.database.type == "postgresql" and .spec.database.secret == "evalhub-db-credentials"
  and ((.spec.database | keys) - ["type", "secret", "maxIdleConns", "maxOpenConns"] | length) == 0
  and (.spec.database.maxIdleConns // 5) == 5 and (.spec.database.maxOpenConns // 25) == 25' <<<"$HUB")"
HUB_DEPLOYMENT=$(owned_deployment EvalHub "$HUB" evalhub)
record "EvalHub has one current operator-owned Deployment" "$(yes_no 'length > 0' <<<"$HUB_DEPLOYMENT")"
SERVICE_ACCOUNT=$(jq -r '.spec.template.spec.serviceAccountName // ""' <<<"$HUB_DEPLOYMENT")
record "EvalHub tracks the ready MLflow address" "$(jq -n -e --argjson d "$HUB_DEPLOYMENT" --argjson m "$MLFLOW" \
  --argjson cm "$(read_json configmap evalhub-mlflow-connection -n evalhub)" '($m.status.address.url // "") as $u
  | $u != "" and $cm.data["tracking-uri"] == $u
  and any($d.spec.template.spec.containers[]?.env[]?; .name == "MLFLOW_TRACKING_URI"
      and .valueFrom.configMapKeyRef == {name: "evalhub-mlflow-connection", key: "tracking-uri"})' >/dev/null && echo yes || echo no)"
record "EvalHub database Secret mounted read-only" "$(yes_no '.spec.template.spec as $p
  | [$p.volumes[]? | select(.secret.secretName == "evalhub-db-credentials" and any(.secret.items[]?; .key == "db-url" and .path == "db-url")) | .name] as $v
  | any($p.containers[]?; .name == "evalhub" and any(.volumeMounts[]?; (.name | IN($v[])) and .mountPath == "/etc/evalhub/secrets" and .readOnly == true))' <<<"$HUB_DEPLOYMENT")"
# RHOAI 3.6: the operator mounts its own MLflow CA bundle (evalhub-mlflow-ca-bundle), which must hold the service CA.
# A base64 line of the service CA certificate; the operator's bundle must contain it.
SERVICE_CA_LINE=$(read_json configmap evalhub-service-ca -n evalhub | jq -r '.data["service-ca.crt"] // ""' | sed -n 2p)
record "EvalHub mounts an MLflow CA bundle with the service CA and a short-lived projected token" "$(jq -n -e --argjson d "$HUB_DEPLOYMENT" \
  --arg caline "$SERVICE_CA_LINE" --argjson bundle "$(read_json configmap evalhub-mlflow-ca-bundle -n evalhub)" '$d.spec.template.spec as $p
  | ([$p.containers[]?.env[]?] | map({key: .name, value: (.value // "")}) | from_entries) as $env
  | [$p.containers[]?.volumeMounts[]?] as $mounts
  | $env.MLFLOW_CA_CERT_PATH == "/etc/evalhub/mlflow-ca/ca-bundle.crt" and $env.MLFLOW_TOKEN_PATH == "/var/run/secrets/mlflow/token"
  and $env.MLFLOW_WORKSPACE == "evalhub" and (($env.MLFLOW_INSECURE_SKIP_VERIFY // "false") | ascii_downcase) != "true"
  and any($p.volumes[]?; .name == "mlflow-ca-bundle" and .configMap.name == "evalhub-mlflow-ca-bundle")
  and any($p.volumes[]?; .name == "mlflow-token" and any(.projected.sources[]?; .serviceAccountToken.path == "token"
      and (.serviceAccountToken.expirationSeconds // 0) > 0 and .serviceAccountToken.expirationSeconds <= 3600))
  and any($mounts[]; .name == "mlflow-ca-bundle" and .mountPath == "/etc/evalhub/mlflow-ca")
  and any($mounts[]; .name == "mlflow-token" and .mountPath == "/var/run/secrets/mlflow")
  and $caline != "" and ($bundle.data["ca-bundle.crt"] // "" | contains($caline))' >/dev/null && echo yes || echo no)"
TENANT_LABEL=evalhub.trustyai.opendatahub.io/tenant
tenant_only() {
  local ns
  read_json namespace "$TENANT" | jq -e --arg l "$TENANT_LABEL" '.metadata.labels | has($l)' >/dev/null || { echo no; return; }
  for ns in demo-sandbox evalhub; do
    read_json namespace "$ns" | jq -e --arg l "$TENANT_LABEL" '.metadata.labels // {} | has($l) | not' >/dev/null || { echo no; return; }
  done
  echo yes
}
check "Evaluated Models is the only tenant; AI Coding Sandbox and the server namespace are not" tenant_only yes
record "Tenant discovery and callback service CA reconciled" "$(jq -n -e --argjson d "$(read_json configmap evalhub-discovery -n "$TENANT")" \
  --argjson ca "$(read_json configmap evalhub-service-ca -n "$TENANT")" '($d.data["evalhub.url"] // "") != "" and ($ca.data["service-ca.crt"] // "") != ""' \
  >/dev/null && echo yes || echo no)"
JOB_ACCOUNT=evalhub-evalhub-job
oc --request-timeout=10s get serviceaccount "$JOB_ACCOUNT" -n "$TENANT" >/dev/null 2>&1 && R=pass || R=missing
record "Tenant evaluation job service account exists" "$R"

# allowed USER GROUPS-CSV API-GROUP RESOURCE VERB NAMESPACE [NAME]: a SubjectAccessReview for the exact attributes.
allowed() {
  jq -n --arg u "$1" --arg g "$2" --arg api "$3" --arg r "$4" --arg v "$5" --arg ns "$6" --arg n "${7:-}" '{apiVersion: "authorization.k8s.io/v1",
    kind: "SubjectAccessReview", spec: {user: $u, groups: ($g | split(",")),
    resourceAttributes: ({group: $api, resource: $r, verb: $v, namespace: $ns} + (if $n == "" then {} else {name: $n} end))}}' |
    oc --request-timeout=10s create -f - -o json 2>/dev/null | jq -e '.status.allowed == true' >/dev/null
}
all_allowed() { local user=$1 groups=$2 api=$3 resource=$4 ns=$5 verb; shift 5; for verb in "$@"; do allowed "$user" "$groups" "$api" "$resource" "$verb" "$ns" || return 1; done; }
SA_GROUPS=system:serviceaccounts,system:serviceaccounts:evalhub,system:authenticated
[[ -n "$SERVICE_ACCOUNT" ]] && all_allowed "system:serviceaccount:evalhub:$SERVICE_ACCOUNT" "$SA_GROUPS" mlflow.kubeflow.org experiments evalhub create get update && R=pass || R=denied
record "EvalHub service authorized for MLflow in its workspace" "$R"
# Started before MLflow answered, EvalHub sends no workspace header until restarted (TROUBLESHOOTING).
oc --request-timeout=10s logs -n evalhub deploy/evalhub -c evalhub 2>/dev/null | grep 'MLflow workspace support probed' |
  tail -1 | grep -q '"workspaces_enabled":true' && R=pass || R="not probed; delete the EvalHub pod"
record "EvalHub sends MLflow workspace headers" "$R"
[[ -n "$SERVICE_ACCOUNT" ]] && allowed "system:serviceaccount:evalhub:$SERVICE_ACCOUNT" "$SA_GROUPS" batch jobs create "$TENANT" && R=pass || R=denied
record "EvalHub service authorized to create tenant jobs" "$R"
all_allowed "system:serviceaccount:$TENANT:$JOB_ACCOUNT" "system:serviceaccounts,system:serviceaccounts:$TENANT,system:authenticated" \
  mlflow.kubeflow.org experiments "$TENANT" create get update && R=pass || R=denied
record "Tenant job authorized for MLflow experiment results" "$R"
# MLflow checks update on the experiment the OTLP x-mlflow-experiment-id header names; the collector's Role names
# models-onboarding only ("Working with MLflow" 2.3, resource-name granularity).
TRACE_SA=system:serviceaccount:$TENANT:guardrail-trace-collector
TRACE_GROUPS=system:serviceaccounts,system:serviceaccounts:$TENANT,system:authenticated
if ! allowed "$TRACE_SA" "$TRACE_GROUPS" mlflow.kubeflow.org experiments update "$TENANT" models-onboarding; then R=denied
elif allowed "$TRACE_SA" "$TRACE_GROUPS" mlflow.kubeflow.org experiments update "$TENANT" another-experiment; then R="may write other experiments"
else R=pass; fi
record "Guardrail trace collector may write traces to models-onboarding only" "$R"
# The pipeline's trace-quality step adds feedback and tags to traces (update on their experiment). The pipeline
# server's own Role pipeline-runner-dspa (DSPA operator) grants update on every experiment in the project.
RUNNER_SA=system:serviceaccount:$TENANT:pipeline-runner-dspa
allowed "$RUNNER_SA" "$TRACE_GROUPS" mlflow.kubeflow.org experiments update "$TENANT" models-onboarding && R=pass || R=denied
record "Pipeline runner may attach trace quality feedback in models-onboarding" "$R"
admin_access() {
  local g=rhods-admins,system:authenticated
  all_allowed ai-admin "$g" trustyai.opendatahub.io evaluations "$TENANT" create get && all_allowed ai-admin "$g" trustyai.opendatahub.io providers "$TENANT" get &&
    all_allowed ai-admin "$g" trustyai.opendatahub.io collections "$TENANT" get && all_allowed ai-admin "$g" mlflow.kubeflow.org experiments "$TENANT" create get &&
    echo yes || echo no
}
check "Configured ai-admin group grants evaluation and MLflow access" admin_access yes
allowed ai-developer rhoai-developers,system:authenticated trustyai.opendatahub.io evaluations create "$TENANT" && R="developer may create evaluations" || R=pass
record "Developers have no evaluation access (Evaluated Models is admin-only)" "$R"

# ── Authenticated EvalHub API (and the selected evaluation, when supplied) ────
WORK=$(mktemp -d)
trap 'while read -r p; do kill "$p" 2>/dev/null || true; done <"$WORK/pids"; rm -rf "$WORK"' EXIT  # forwards started in check subshells are not children: kill, never wait
: >"$WORK/pids"
oc --request-timeout=10s get configmap evalhub-service-ca -n "$TENANT" -o jsonpath='{.data.service-ca\.crt}' >"$WORK/ca.crt" 2>/dev/null || true
# Port-forward the Service behind an HTTPS address; sets HOST, PORT and BASE (the address path) for api().
connect() {
  local url=$1 service=$2 ns=$3 rest
  [[ "$url" =~ ^https://([^/:@]+)(:([0-9]+))?(/.*)?$ ]] || return 1
  HOST=${BASH_REMATCH[1]} BASE=${BASH_REMATCH[4]%/}
  oc port-forward -n "$ns" "service/$service" ":${BASH_REMATCH[3]:-443}" --address=127.0.0.1 >"$WORK/forward-$service.log" 2>&1 &
  echo "$!" >>"$WORK/pids"
  disown "$!" 2>/dev/null || true  # the EXIT trap kills it; no job-termination notice
  for _ in $(seq 1 100); do
    PORT=$(sed -n 's/^Forwarding from 127.0.0.1:\([0-9]*\) .*/\1/p' "$WORK/forward-$service.log" | head -1)
    [[ -n "$PORT" ]] && return 0
    sleep 0.2
  done
  return 1
}
# GET PATH: the JSON body on HTTP 200 (bounded at 2 MiB); the caller's token reaches curl only through --config on stdin.
api() {
  local status
  status=$(printf 'header = "Authorization: Bearer %s"\n' "$(oc whoami --show-token)" |
    curl --config - -s --max-time 30 --max-filesize 2097152 --cacert "$WORK/ca.crt" --resolve "$HOST:$PORT:127.0.0.1" \
      -H "X-Tenant: $TENANT" -H "X-MLFLOW-WORKSPACE: $TENANT" -o "$WORK/body" -w '%{http_code}' "https://$HOST:$PORT$BASE/$1" || echo 000)
  [[ "$status" == 200 ]] && cat "$WORK/body"
}
DISCOVERY_URL=$(oc --request-timeout=10s get configmap evalhub-discovery -n "$TENANT" -o jsonpath='{.data.evalhub\.url}' 2>/dev/null || true)
discovery() {
  connect "$DISCOVERY_URL" evalhub evalhub || { echo "port-forward unavailable"; return; }
  [[ $(api api/v1/health | jq -r '.status // ""') == healthy ]] || { echo "health not healthy"; return; }
  local kind
  # ProviderResourceList and CollectionResourceList both list items[] with a resource id.
  for kind in "providers?benchmarks=true" collections; do
    api "api/v1/evaluations/$kind" | jq -e '(.items | type) == "array" and (.items | length) > 0
      and all(.items[]; (.resource.id // "") != "")' >/dev/null || { echo "no ${kind%%\?*} discovered"; return; }
  done
  echo yes
}
check "Authenticated EvalHub health, providers and collections with tenant and native CA" discovery yes

if [[ -z "$JOB_ID" ]]; then
  record_warn "Completed real evaluation" "none supplied (--job-id, --mlflow-run-id); service readiness is not evaluation proof"
else
  connect "$DISCOVERY_URL" evalhub evalhub
  JOB=$(api "api/v1/evaluations/jobs/$(jq -rn --arg j "$JOB_ID" '$j | @uri')" || echo '{}')
  STATE=$(jq -r --arg j "$JOB_ID" --arg t "$TENANT" 'if .resource.tenant == $t and .resource.id == $j then .status.state // "" else "identity or tenant differs" end' <<<"$JOB")
  if [[ "$STATE" == pending || "$STATE" == running ]]; then
    record_warn "Completed real evaluation" "selected evaluation has not completed"
  else
    record "Selected evaluation completed with one benchmark, a model and metrics, referencing the run" "$(jq -r --arg r "$RUN_ID" '
      if .status.state != "completed" then "state \(.status.state)"
      elif (.results.benchmarks | length) != 1 or (.results.benchmarks[0].metrics // {} | length) == 0 or (.model.name // "") == "" then "no single benchmark with metrics"
      elif .results.benchmarks[0].mlflow_run_id != $r then "result does not reference the selected MLflow run"
      else "pass" end' <<<"$JOB")"
    # EvalHub 1.0.0 may report the experiments collection URL without an id; then the experiment name resolves it.
    EXPERIMENT_ID=$(jq -r '.results.mlflow_experiment_url // "" | capture("/experiments/(?<id>[0-9]+)").id // ""' <<<"$JOB")
    EXPERIMENT_NAME=$(jq -r '.experiment.name // ""' <<<"$JOB")
    connect "$(jq -r '.status.address.url // ""' <<<"$MLFLOW")" mlflow "$APPS"
    if [[ -z "$EXPERIMENT_ID" && -n "$EXPERIMENT_NAME" ]]; then
      EXPERIMENT_ID=$(api "api/2.0/mlflow/experiments/get-by-name?experiment_name=$(jq -rn --arg n "$EXPERIMENT_NAME" '$n | @uri')" |
        jq -r '.experiment.experiment_id // ""' || true)
    fi
    record "Exact MLflow run FINISHED with metrics in the evaluation experiment" "$(api "api/2.0/mlflow/runs/get?run_id=$RUN_ID" |
      jq -r --arg r "$RUN_ID" --arg e "$EXPERIMENT_ID" '.run as $run | if $e != "" and $run.info.run_id == $r and $run.info.experiment_id == $e
        and $run.info.status == "FINISHED" and ($run.data.metrics // [] | length) > 0 then "pass" else "run, experiment or metrics differ" end' || echo "run not readable")"
    # A run whose model calls all failed still completes, with every score 0; prove the job's own endpoint and Secret
    # reach the model now, and do not accept an all-zero run as evaluation proof.
    model_answers() {
      local url name secret
      url=$(jq -r '.model.url // ""' <<<"$JOB"); name=$(jq -r '.model.name // ""' <<<"$JOB"); secret=$(jq -r '.model.auth.secret_ref // ""' <<<"$JOB")
      [[ "$url" == https://* && -n "$name" && -n "$secret" ]] || { echo "job model endpoint, name or Secret missing"; return; }
      [[ "$url" == */v1 ]] || url="${url%/}/v1"
      oc --request-timeout=10s get secret "$secret" -n "$TENANT" -o jsonpath='{.data.api-key}' | base64 -d |
        awk '{ printf "header = \"Authorization: Bearer %s\"\n", $0 }' |
        curl --config - -sk --max-time 60 -o "$WORK/answer" -w '%{http_code}' -H 'Content-Type: application/json' \
          --data-binary "$(jq -cn --arg m "$name" '{model: $m, messages: [{role: "user", content: "Reply with OK."}], max_tokens: 16}')" \
          "$url/chat/completions" > "$WORK/answer.code" || true
      [[ $(cat "$WORK/answer.code") == 200 ]] && jq -e '(.choices[0].message.content // "") | length > 0' "$WORK/answer" >/dev/null &&
        echo yes || echo "HTTP $(cat "$WORK/answer.code") without an answer"
    }
    check "Evaluated model answers through the job's endpoint with its tenant Secret" model_answers yes
    if jq -e '[.results.benchmarks[].metrics[]] | all(. == 0)' <<<"$JOB" >/dev/null; then
      record_warn "Evaluation scores" "every metric is 0; confirm the model answered during the run before accepting it"
    fi
  fi
fi
echo "Scope: service/storage configuration, configured-group authorization and API discovery; persona sessions and dashboard checks are separate."
validation_summary
