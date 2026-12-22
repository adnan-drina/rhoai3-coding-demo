#!/usr/bin/env bash
# Read-only Stage 020 checks: the GPU MachineSets, operators, NFD, the NVIDIA ClusterPolicy and its workloads, the GPU
# nodes, Kueue, flavors, queues sized from those nodes and hardware profiles. --functional adds per-GPU CUDA vectorAdd and DCGM metrics
# evidence. Queue admission and dashboard persona visibility are separate acceptance (OPERATIONS).
# Usage: stages/020-gpu-infrastructure-private-ai/validate.sh [--readiness|--functional]
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
source "$REPO_ROOT/scripts/lib.sh"
load_env
check_oc_logged_in
STAGE_APPS="$REPO_ROOT/scripts/stage-apps.sh"

mode="${1:---readiness}"
[[ "$mode" == --readiness || "$mode" == --functional ]] || { echo "Use --readiness or --functional (both read-only)." >&2; exit 1; }
check_operator_policy "$REPO_ROOT/gitops/stages/020-gpu-infrastructure-private-ai" --verify

read_json() { oc --request-timeout=10s get "$@" -o json; }
yes_no() { jq -e "$@" >/dev/null && echo yes || echo no; }
# jq definitions shared by the checks below: condition True, condition True at the current generation, current.
JQ_DEFS='def cond($t): any(.status.conditions[]?; .type == $t and .status == "True");
  def freshcond($t): .metadata.generation as $g | any(.status.conditions[]?; .type == $t and .status == "True" and .observedGeneration == $g);
  def current: (.metadata.generation | type) == "number" and .status.observedGeneration == .metadata.generation;
  def owned_by($uid): any(.metadata.ownerReferences[]?; .uid == $uid);
  def controlled_by($uid): any(.metadata.ownerReferences[]?; .uid == $uid and .controller == true);'
# jq with the definitions above; options first, filter last (as with jq).
jqd() { local n=$# filter="${!#}"; jq "${@:1:n-1}" "$JQ_DEFS $filter"; }

# GPU flavor -> its ClusterQueue and the nvidia.com/gpu.product it selects in Git.
FLAVORS='{"gpu-l40s": ["cq-gpu-reserved-demo", "NVIDIA-L40S"],
  "gpu-rtxpro6000": ["cq-gpu-rtxpro6000", "NVIDIA-RTX-PRO-6000-Blackwell-Server-Edition"]}'

applications() {
    local out
    out=$("$STAGE_APPS" status 020 2>&1) && echo yes || grep -v "^OK" <<<"$out" | tr "\n" ";"
}
metrics_access() {
    local binding role
    binding=$(read_json rolebinding rhoai-gpu-metrics-admins -n openshift-monitoring)
    role=$(read_json role cluster-monitoring-metrics-api -n openshift-monitoring)
    jq -n -e --argjson b "$binding" --argjson r "$role" \
        '$b.roleRef == {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: "cluster-monitoring-metrics-api"}
        and $b.subjects == [{apiGroup: "rbac.authorization.k8s.io", kind: "Group", name: "rhods-admins"}]
        and any($r.rules[]?; (.apiGroups | index("monitoring.coreos.com")) and (.resources | index("prometheuses/api"))
            and (.resourceNames | index("k8s")) and (["get", "create", "update"] - .verbs | length == 0))' \
        >/dev/null && echo yes || echo no
}
console_dashboard() {
    local cm owner
    cm=$(read_json configmap nvidia-dcgm-exporter-dashboard -n openshift-config-managed)
    owner=$("$STAGE_APPS" owner 020 ConfigMap nvidia-dcgm-exporter-dashboard openshift-config-managed)
    # Hash the exact bytes (jq -j; a $(...) capture would drop the trailing newline).
    local digest
    digest=$(jq -j '.data["dcgm-exporter-dashboard.json"]' <<<"$cm" | shasum -a 256 | cut -d' ' -f1)
    [[ "$digest" == 7c2172e582524efb70d9f585502366f7fec22b2464c3b89f75418ca648353e71 ]] ||
        { echo "dashboard content differs from the pinned digest"; return; }
    jq -e --arg t "$owner:/ConfigMap:openshift-config-managed/nvidia-dcgm-exporter-dashboard" \
        '.metadata.labels["console.openshift.io/dashboard"] == "true"
        and .metadata.annotations["argocd.argoproj.io/tracking-id"] == $t
        and (.data["dcgm-exporter-dashboard.json"] | fromjson | .title) == "NVIDIA DCGM Exporter Dashboard"' \
        <<<"$cm" >/dev/null && echo yes || echo no
}
# The ClusterPolicy reads the Git metric list, and the legacy-name rule feeds the pinned console dashboard.
dcgm_metric_list() {
    local cm rule
    cm=$(read_json configmap nvidia-dcgm-metrics -n nvidia-gpu-operator)
    rule=$(read_json prometheusrule nvidia-dcgm-legacy-names -n nvidia-gpu-operator)
    jq -n -e --argjson cp "$cp" --argjson cm "$cm" --argjson r "$rule" \
        '$cp.spec.dcgmExporter.config.name == "nvidia-dcgm-metrics"
        and ($cm.data["dcgm-metrics.csv"] | test("(?m)^DCGM_FI_DEV_GPU_UTIL,") and test("(?m)^DCGM_FI_DEV_GPU_UTIL_RATIO,"))
        and ([$r.spec.groups[].rules[].record] | index("DCGM_FI_DEV_POWER_USAGE")) != null' >/dev/null && echo yes || echo no
}
# Automatic approval rolls within the reviewed channel; check-operator-policy.py above guards the release family.
operator_current() {
    local sub csv
    sub=$(read_json subscription "$2" -n "$1")
    csv=$(read_json csv "$(jq -r '.status.installedCSV' <<<"$sub")" -n "$1")
    jq -n -e --argjson s "$sub" --argjson c "$csv" '$s.spec.installPlanApproval == "Automatic"
        and $s.status.installedCSV == $s.status.currentCSV and $c.status.phase == "Succeeded"' >/dev/null && echo yes || echo no
}
nfd=$(read_json nodefeaturediscovery nfd-instance -n openshift-nfd)
NFD_UID=$(jq -r '.metadata.uid' <<<"$nfd")
# A DaemonSet or Deployment owned by uid, at its current generation, with every replica ready and updated.
native_workload() {
    read_json "$1" "$2" -n "$3" | jqd --arg uid "$4" -e 'owned_by($uid) and current
        and (if .kind == "DaemonSet"
             then .status.desiredNumberScheduled > 0 and .status.numberReady == .status.desiredNumberScheduled
                  and .status.updatedNumberScheduled == .status.desiredNumberScheduled
             else (.spec.replicas // 1) as $n | $n > 0 and .status.readyReplicas == $n
                  and .status.updatedReplicas == $n and .status.availableReplicas == $n end)' >/dev/null
}
nfd_ready() {
    jqd -e 'cond("Available")' <<<"$nfd" >/dev/null && native_workload daemonset nfd-worker openshift-nfd "$NFD_UID" &&
        native_workload deployment nfd-master openshift-nfd "$NFD_UID" && echo yes || echo no
}

# Every GPU MachineSet in Git has its Machines running: as many ready as its live (operator-scaled) replica count.
# A MachineSet whose missing Machines AWS refuses only for InsufficientInstanceCapacity reports "aws capacity: ...":
# neither Git nor the cluster can fix that, so it is a warning (the pool's README says how to try another zone).
machinesets_ready() {
    local names live machines
    names=$(oc kustomize "$REPO_ROOT/gitops/stages/020-gpu-infrastructure-private-ai/020-gpu-machinesets" \
        | ruby -ryaml -rjson -e 'puts JSON.generate(YAML.load_stream(STDIN.read).compact.map { |m| m["metadata"]["name"] })')
    live=$(read_json machinesets.machine.openshift.io -n openshift-machine-api)
    machines=$(read_json machines.machine.openshift.io -n openshift-machine-api)
    jq -r --argjson n "$names" --argjson machines "${machines:-{\"items\": []\}}" '
        [.items[] | select(.metadata.name as $m | $n | index($m))] as $ms
        | [$ms[] | select((.status.readyReplicas // 0) != .spec.replicas)] as $short
        | def capacity_only($set): [$machines.items[]
              | select(.metadata.labels["machine.openshift.io/cluster-api-machineset"] == $set and .status.phase != "Running")]
            | length > 0 and all(.[]; any(.status.providerStatus.conditions[]?;
                .type == "MachineCreation" and .status == "False" and ((.message // "") | contains("InsufficientInstanceCapacity"))));
        if ($ms | length) != ($n | length) then "missing: \($n - ($ms | map(.metadata.name)) | join(", "))"
          elif ($short | length) > 0 and all($short[]; capacity_only(.metadata.name))
          then "aws capacity: \([$short[] | "\(.metadata.name) \(.status.readyReplicas // 0)/\(.spec.replicas)"] | join(", "))"
          elif ($short | length) > 0
          then "not ready: \([$short[] | "\(.metadata.name) \(.status.readyReplicas // 0)/\(.spec.replicas)"] | join(", "))"
          elif ([$ms[].spec.replicas] | add) == 0 then "every GPU pool is scaled to 0"
          else "yes" end' <<<"$live"
}
cp=$(read_json clusterpolicy gpu-cluster-policy)
CP_UID=$(jq -r '.metadata.uid' <<<"$cp")
gpu_nodes=$(read_json nodes | jq -c '[.items[] | select(.metadata.labels["nvidia.com/gpu.present"] == "true"
    and (.spec.unschedulable | not))]')
GPU_COUNT=$(jq 'length' <<<"$gpu_nodes")
clusterpolicy_ready() { yes_no '.status.state == "ready"' <<<"$cp"; }
# A ClusterPolicy-controlled DaemonSet, current, scheduled and ready on every schedulable GPU node.
owned_daemonset() {
    read_json daemonset "$1" -n nvidia-gpu-operator | jqd --arg uid "$CP_UID" --argjson n "$GPU_COUNT" -e \
        'controlled_by($uid) and current and $n > 0 and .status.desiredNumberScheduled == $n
        and .status.numberReady == $n and .status.updatedNumberScheduled == $n' >/dev/null && echo yes || echo no
}
# Every schedulable GPU node is Ready and advertises whole GPUs with a GPU Feature Discovery product label.
gpu_nodes_ready() {
    jqd -e 'length > 0 and all(.[]; cond("Ready") and ((.status.allocatable["nvidia.com/gpu"] // "0") | tonumber) >= 1
        and (.metadata.labels["nvidia.com/gpu.product"] // "") != "")' <<<"$gpu_nodes" >/dev/null && echo yes || echo no
}
# The node's driver DaemonSet (selected by its RHCOS build) is current, and a Ready driver pod runs on the node.
driver_ready() {
    local node=$1 version daemonsets ds_uid
    version=$(jq -r --arg n "$node" '.[] | select(.metadata.name == $n)
        | .metadata.labels["feature.node.kubernetes.io/system-os_release.OSTREE_VERSION"] // ""' <<<"$gpu_nodes")
    [[ -n "$version" ]] || { echo "node has no OSTREE_VERSION label"; return; }
    daemonsets=$(read_json daemonsets -n nvidia-gpu-operator | jqd -c --arg v "$version" --arg uid "$CP_UID" \
        '[.items[] | select(.metadata.labels["openshift.driver-toolkit.rhcos"] == $v and controlled_by($uid)
          and any(.spec.template.spec.containers[]; .name == "nvidia-driver-ctr"))]')
    jqd -e 'length == 1 and (.[0] | current and .status.numberReady == .status.desiredNumberScheduled
        and .status.updatedNumberScheduled == .status.desiredNumberScheduled)' <<<"$daemonsets" >/dev/null ||
        { echo "driver DaemonSet missing or not current"; return; }
    ds_uid=$(jq -r '.[0].metadata.uid' <<<"$daemonsets")
    read_json pods -n nvidia-gpu-operator | jqd -e --arg n "$node" --arg uid "$ds_uid" \
        'any(.items[]; .spec.nodeName == $n and cond("Ready") and controlled_by($uid))' >/dev/null && echo yes || echo no
}
dsc=$(read_json datasciencecluster.v3.datasciencecluster.opendatahub.io default-dsc)
kueue_declared() {
    jqd -e '.spec.components.kueue.managementState == "Unmanaged" and .spec.components.kueue.autoCreateQueues == false
        and cond("KueueReady") and current' <<<"$dsc" >/dev/null && echo yes || echo no
}
kueue_ready() {
    local kueues uid
    kueues=$(read_json kueues.kueue.openshift.io)
    jqd -e '(.items | length) == 1 and (.items[0] | cond("Available") and cond("CertManagerAvailable")
        and (cond("Degraded") | not) and (cond("Progressing") | not))' <<<"$kueues" >/dev/null || { echo no; return; }
    uid=$(jq -r '.items[0].metadata.uid' <<<"$kueues")
    native_workload deployment kueue-controller-manager openshift-kueue-operator "$uid" && echo yes || echo no
}
flavors() {
    local flavor product
    for flavor in $(jq -r 'keys[]' <<<"$FLAVORS"); do
        product=$(jq -r --arg f "$flavor" '.[$f][1]' <<<"$FLAVORS")
        read_json resourceflavor "$flavor" | jq -e --arg p "$product" '.spec.nodeLabels == {"nvidia.com/gpu.product": $p}
            and any(.spec.tolerations[]?; .key == "nvidia.com/gpu" and .operator == "Exists")' >/dev/null || { echo "$flavor"; return; }
    done
    echo yes
}
# Each GPU ClusterQueue's GPU quota equals the GPUs allocatable on the Ready nodes of its flavor's product.
quota_sized() {
    local flavor cq product want have
    for flavor in $(jq -r 'keys[]' <<<"$FLAVORS"); do
        cq=$(jq -r --arg f "$flavor" '.[$f][0]' <<<"$FLAVORS"); product=$(jq -r --arg f "$flavor" '.[$f][1]' <<<"$FLAVORS")
        want=$(jqd --arg p "$product" '[.[] | select(cond("Ready") and .metadata.labels["nvidia.com/gpu.product"] == $p)
            | .status.allocatable["nvidia.com/gpu"] | tonumber] | add // 0' <<<"$gpu_nodes")
        have=$(read_json clusterqueue "$cq" | jq -r --arg f "$flavor" '[.spec.resourceGroups[].flavors[] | select(.name == $f)
            | .resources[] | select(.name == "nvidia.com/gpu") | .nominalQuota | tostring] | first // "missing"')
        [[ "$have" == "$want" ]] || { echo "$cq has $have GPUs, nodes provide $want (re-run deploy.sh)"; return; }
    done
    echo yes
}
queue_active() { read_json "$@" | jqd -e 'freshcond("Active")' >/dev/null && echo yes || echo no; }
profile_queue() {
    read_json hardwareprofile "$1" -n redhat-ods-applications |
        jq -r --arg q "lq-$1" 'if .spec.scheduling.kueue.localQueueName == $q then "yes" else "no" end'
}

check "Component Applications at one exact revision, Synced/Healthy" applications yes
check "AI administrators use the scoped native monitoring metrics Role" metrics_access yes
check "Pinned native NVIDIA console dashboard configuration" console_dashboard yes
check "nfd current CSV Succeeded" "operator_current openshift-nfd nfd" yes
MS_RESULT=$(machinesets_ready 2>/dev/null || echo "ERROR")
if [[ "$MS_RESULT" == "aws capacity: "* ]]; then
    record_warn "GPU MachineSets from Git have their Machines ready" "waiting for AWS GPU capacity: ${MS_RESULT#aws capacity: }"
else
    record "GPU MachineSets from Git have their Machines ready" "$MS_RESULT"
fi
check "gpu-operator-certified current CSV Succeeded" "operator_current nvidia-gpu-operator gpu-operator-certified" yes
check "kueue-operator current CSV Succeeded" "operator_current openshift-kueue-operator kueue-operator" yes
check "NFD Available with fresh native worker/master" nfd_ready yes
check "ClusterPolicy native ready" clusterpolicy_ready yes
check "nvidia-operator-validator native owner/current readiness" "owned_daemonset nvidia-operator-validator" yes
check "nvidia-dcgm-exporter native owner/current readiness" "owned_daemonset nvidia-dcgm-exporter" yes
check "DCGM metric list and legacy-name rule from Git" dcgm_metric_list yes
check "GPU nodes are Ready and advertise labelled NVIDIA GPUs" gpu_nodes_ready yes
jq -r 'group_by(.metadata.labels["nvidia.com/gpu.product"] // "unlabelled")[]
    | "  \(.[0].metadata.labels["nvidia.com/gpu.product"] // "unlabelled"): \(map(.metadata.name) | join(", "))"' <<<"$gpu_nodes"
if jq -e --argjson f "$FLAVORS" '[$f[][1]] as $p | any(.[]; .metadata.labels["nvidia.com/gpu.product"] as $l | $p | index($l))' \
    <<<"$gpu_nodes" >/dev/null; then
    record "A GPU node matches a demo GPU flavor" pass
else
    record_warn "A GPU node matches a demo GPU flavor" "no node carries $(jq -r '[.[][1]] | join(" or ")' <<<"$FLAVORS")"
fi
index=0
for node in $(jq -r '.[].metadata.name' <<<"$gpu_nodes"); do
    index=$((index + 1))
    check "GPU $index native Driver Toolkit/current driver" "driver_ready $node" yes
done
check "Kueue Unmanaged with autoCreateQueues=false" kueue_declared yes
check "Native Kueue Available with fresh owned controller" kueue_ready yes
check "Kueue gives workloads 3600 s to become ready (gang scheduling)" \
  "oc get kueues.kueue.openshift.io cluster -o jsonpath='{.spec.config.gangScheduling.policy}/{.spec.config.gangScheduling.byWorkload.admission}/{.spec.config.gangScheduling.byWorkload.timeoutSeconds}'" \
  'ByWorkload/Parallel/3600'
check "Each GPU ResourceFlavor selects its GPU product and tolerates nvidia.com/gpu" flavors yes
check "GPU ClusterQueue quotas match the GPUs of the Ready GPU nodes" quota_sized yes
for suffix in cpu-default gpu-reserved-demo gpu-rtxpro6000; do
    check "ClusterQueue $suffix Active" "queue_active clusterqueue cq-$suffix" yes
    check "Sandbox LocalQueue $suffix Active" "queue_active localqueue lq-$suffix -n demo-sandbox" yes
    check "HardwareProfile $suffix queue identity" "profile_queue $suffix" yes
done
# Consumer LocalQueues belong to their stages: internal-models to Stage 040, evaluated-models to Stage 050.
echo "One hardware profile per GPU type: gpu-reserved-demo (L40S) and gpu-rtxpro6000, each with its own ClusterQueue."
echo "Global profiles require matching LocalQueues in every consuming project."

if [[ "$mode" == --functional ]]; then
    pods=$(read_json pods -n nvidia-gpu-operator)
    validator=$(read_json daemonset nvidia-operator-validator -n nvidia-gpu-operator)
    VALIDATOR_UID=$(jq -r '.metadata.uid' <<<"$validator")
    # The newest cuda-validator pod on the node ran inside the current validator pod's cuda-validation init
    # container window and succeeded, and workload validation is not disabled.
    cuda_vectoradd() {
        local node=$1 revision
        revision=$(read_json controllerrevisions -n nvidia-gpu-operator | jqd -r --arg uid "$VALIDATOR_UID" \
            '[.items[] | select(owned_by($uid))] | max_by(.revision) | .metadata.name | split("-") | last')
        jqd -n -e --argjson pods "$pods" --argjson ds "$validator" --arg n "$node" --arg rev "$revision" \
            --arg cp "$CP_UID" --arg uid "$VALIDATOR_UID" '
            def t: fromdateiso8601;
            ([$pods.items[] | select(.metadata.labels.app == "nvidia-cuda-validator" and .spec.nodeName == $n
                and owned_by($cp))] | max_by(.metadata.creationTimestamp)) as $p
            | [$pods.items[] | select(.spec.nodeName == $n and .metadata.labels["controller-revision-hash"] == $rev
                and controlled_by($uid))] as $current
            | $p != null and ($current | length) == 1 and ($current[0] | (.metadata.deletionTimestamp == null) and cond("Ready"))
            and ([$current[0].status.initContainerStatuses[]? | select(.name == "cuda-validation") | .state.terminated]
                 | length == 1 and .[0].exitCode == 0
                 and (.[0].startedAt | t) <= ($p.metadata.creationTimestamp | t)
                 and ($p.metadata.creationTimestamp | t) <= (.[0].finishedAt | t))
            and $p.status.phase == "Succeeded"
            and (any($p.status.initContainerStatuses[]?; .name == "cuda-validation" and .state.terminated.exitCode == 0))
            and ($ds.spec.template.spec.initContainers[] | select(.name == "cuda-validation")
                 | any(.env[]?; .name == "WITH_WORKLOAD" and ((.value // "") | ascii_downcase) == "false") | not)' \
            >/dev/null && echo yes || echo no
    }
    # The node's DCGM exporter pod serves GPU utilization for an NVIDIA GPU (local port-forward, up to 30 s).
    dcgm_metrics() {
        local node=$1 exporter pod log pid port body=""
        exporter=$(read_json daemonset nvidia-dcgm-exporter -n nvidia-gpu-operator | jq -r '.metadata.uid')
        pod=$(jqd -r --arg n "$node" --arg uid "$exporter" '[.items[] | select(controlled_by($uid)
            and .metadata.deletionTimestamp == null and .metadata.labels.app == "nvidia-dcgm-exporter"
            and .spec.nodeName == $n and cond("Ready"))] | if length == 1 then .[0].metadata.name else "" end' <<<"$pods")
        [[ -n "$pod" ]] || { echo "no single Ready exporter pod"; return; }
        log=$(mktemp)
        oc --request-timeout=10s port-forward -n nvidia-gpu-operator "pod/$pod" :9400 --address=127.0.0.1 >"$log" 2>&1 &
        pid=$!
        for _ in $(seq 1 30); do
            port=$(sed -n 's/^Forwarding from 127.0.0.1:\([0-9]*\) .*/\1/p' "$log" | head -1)
            [[ -n "$port" ]] && body=$(curl -s --max-time 3 "http://127.0.0.1:$port/metrics" || true)
            [[ "$body" == *'DCGM_FI_DEV_GPU_UTIL{'* && "$body" == *'modelName="NVIDIA '* ]] && break
            sleep 1
        done
        kill "$pid" 2>/dev/null || true
        rm -f "$log"
        [[ "$body" == *'DCGM_FI_DEV_GPU_UTIL{'* && "$body" == *'modelName="NVIDIA '* ]] && echo yes || echo no
    }
    index=0
    for node in $(jq -r '.[].metadata.name' <<<"$gpu_nodes"); do
        index=$((index + 1))
        check "GPU $index native CUDA vectorAdd success" "cuda_vectoradd $node" yes
        check "GPU $index native DCGM metrics" "dcgm_metrics $node" yes
    done
    echo "Read-only CUDA/DCGM checks do not prove queue admission or dashboard persona visibility." \
        "Follow the bounded admission procedure in OPERATIONS."
else
    echo "READINESS ONLY: CUDA/DCGM, queue admission and dashboard persona visibility remain separate acceptance."
fi
validation_summary
