# Troubleshooting Guide

## MLflow Quality tab shows null for many showback traces

**Symptom:** in a model experiment (`internal-<model>`, workspace `models-as-a-service`) many traces show `null` under `relevance`, `completeness` or `finished`.

**Causes, in order:** the daily scorer has not run since the traces were written (it runs at 17:00 UTC); the run was skipped because a judge model (Qwen or GPT-6 Luna) was not serving (`oc logs job/<scorer job> -n models-as-a-service` says "skipped"); the trace failed (status ERROR, no answer to grade) or predates 2026-10-27 15:30 UTC (no `finish_reason` tag; never graded); or a judge answer could not be parsed (logged as `Failed to parse response from judge model`; retried by the next run).

**Recover:** start the models, then `oc create job --from=cronjob/maas-quality-scorer maas-quality-scorer-now -n models-as-a-service`. Each trace gets only its missing verdicts.

## Enabling tracing on a running single-GPU llm-d model leaves a pod SchedulingGated

**Symptom:** after adding `spec.tracing` to a running `LLMInferenceService` with one replica, a new model pod stays `SchedulingGated` (Kueue) while the old pod keeps running.

**Cause:** a model without `rolloutStrategy` `maxSurge: 0` (both Stage 040 models in Git set it) rolls the Deployment with `maxSurge` 25% (one pod) and `maxUnavailable` 25% (zero pods): the new pod needs a second GPU while the old one holds the only one.

**Recover:** set `replicas: 0`, apply the change, then set `replicas: 1`; or revert the change, after which the gated pod is removed and the old pod keeps serving. The same holds for any serving change on a one-GPU model (Stage 040 README, Serving tuning).

## MLflow judge through MaaS fails with "`temperature` is deprecated for this model"

**Symptom:** every verdict of a quality judge on Claude Sonnet 5.5 fails with `Failed to invoke judge model: temperature is deprecated for this model`.

**Cause:** the model rejects the `temperature` parameter. Send no temperature to it (the private judges keep `temperature: 0`).

> **Foundation migration (2026-07-06):** stages 010-040 now import the
> validated rhoai3-demo foundation (former 050/060 folded into 040). Sections
> below that describe the pre-migration 010-060 implementation are historical
> until rewritten after the first migrated deployment.

This guide collects operational failure modes for the workshop. Keep the README files educational; put recovery procedures here.

Use this format for new entries:

````markdown
## Symptom

**Affected stage:** Stage NNN

**Likely cause:** ...

**Diagnose:**
```bash
...
```

**Recover:**
```bash
...
```
````

## A fresh cluster is available but the baseline has exceptions

**Affected environment:** new default AWS/OCP 4.22.14 baseline, inspected 2026-10-05.

**Observed symptoms:** `Upgradeable=False` with `MissingRootCredential` and Lightspeed `OLSConfig` NotReady / `ApiReady=False`, even though core ClusterOperators are Available and Lightspeed's CSV is Succeeded.

**Diagnose:** after loading the correct local environment and passing `check_oc_logged_in`, inspect these public status fields without reading Secrets:

```bash
oc get clusterversion version -o jsonpath='{range .status.conditions[*]}{.type}{"="}{.status}{" reason="}{.reason}{"\n"}{end}'
oc get clusteroperator cloud-credential
oc get olsconfig -o jsonpath='{range .items[*]}{.status.overallStatus}{"\n"}{range .status.conditions[*]}{.type}{"="}{.status}{"\n"}{end}{end}'
oc get deployment lightspeed-app-server -n openshift-lightspeed
```

**Recover:** the cloud-credential operator identifies a missing provider parent credential needed for future minor/major upgrades. Route recovery to the environment provisioner; do not recreate credentials from guesses or change project manifests to hide the condition. Bounded Lightspeed API logs showed `azure.core.exceptions.ClientAuthenticationError` and readiness HTTP 500; provider authentication needs a separate add-on investigation; operator success does not prove its service health. No recovery mutation was performed during baseline discovery.

**Related docs:** [dated inventory and stage readiness](OPERATIONS.md#fresh-environment-baseline-2026-10-05).


## General Diagnostic Flow

Start with the failing stage's validation script:

```bash
./stages/NNN-*/validate.sh
```

Then inspect Argo CD:

```bash
oc get applications.argoproj.io -n openshift-gitops \
  -o custom-columns='APP:.metadata.name,SYNC:.status.sync.status,HEALTH:.status.health.status'
```

For a specific app:

```bash
APP=040-local-models   # scripts/stage-apps.sh names 040 lists the Stage 040 components
oc get applications.argoproj.io "$APP" -n openshift-gitops -o json \
  | jq -r '.status.resources[]? | select(.status != "Synced" or .health.status != "Healthy") | [.kind,.namespace,.name,.status,.health.status,.message] | @tsv'
```

Check pods:

```bash
oc get pods -A | egrep 'CrashLoopBackOff|ImagePullBackOff|Error|Pending'
```

## Stage 070 jobs cannot pull ose-cli after a restart

**Affected stage:** Stage 070 provisioning, catalog refresh, and delivery.

**Cause:** `registry.redhat.io/openshift4/ose-cli` does not publish a `latest`
tag. Cached images can hide an invalid reference until a node is replaced or
the image must be pulled again. On 2026-09-24 the catalog-refresh job reported
`unsupported: This repository does not use the "latest" tag`.

**Recover:** Sync the Stage 070 manifests with the explicit CLI digest also
used by `provision-migration-run`. Confirm the next catalog-refresh and
project-provisioner Jobs succeed. A Healthy Argo application alone does not
prove recurring Jobs or future Tekton steps can pull their images.

## project-provisioner Pods In Error After A Lab Start

**Affected stage:** Stage 070 (`070-pipelines`)

**Likely cause:** The `project-provisioner` CronJob in `app-platform-build`
ran while GitLab was still starting and got `HTTP Error 503: Service
Unavailable` from the enrollment queue. Before this fix the run failed, and
`failedJobsHistoryLimit` kept the failed Jobs (two pods each) until the next
lab start. The reconciler now logs `pending: TRANSIENT_UPSTREAM` and exits 0
for a 5xx, timeout or unreachable GitLab, so the next scheduled run is the
retry. Only refusals of a recorded request still fail the Job.

**Diagnose:**

```bash
oc get jobs -n app-platform-build | grep project-provisioner
oc logs -n app-platform-build job/<failed-job> | tail -5
oc get cronjob project-provisioner -n app-platform-build -o jsonpath='{.status.lastSuccessfulTime}{"\n"}'
```

**Recover:** Nothing to repair when `lastSuccessfulTime` is newer than the
failure. Delete an old failed Job if you want the list clean:
`oc delete job <failed-job> -n app-platform-build`.

## Argo CD App Is OutOfSync

**Affected stage:** Any

**Likely cause:** Operator-managed fields, PostSync patch jobs, dynamic route values, or manual changes.

**Diagnose:**

```bash
for APP in $(scripts/stage-apps.sh names 070); do
  oc get applications.argoproj.io "$APP" -n openshift-gitops -o json \
    | jq -r --arg app "$APP" '.status.resources[]? | select(.status != "Synced") | [$app,.kind,.namespace,.name,.status,.message] | @tsv'
done
```

**Recover:**

- If drift is expected and cluster-specific, add a narrow `ignoreDifferences` entry to the Argo CD Application.
- If drift is not expected, fix the Git manifest or re-sync the app.
- Avoid broad ignores such as a whole CR `spec` unless the operator truly owns that full field.

## Model Shows "Starting" In The RHOAI Console But Its Pod Is Ready

**Affected stage:** Stage 040 model deployment

**Likely cause:** A deployed `LLMInferenceService` can show "Starting" while its model pod is ready if routing prerequisites are incomplete. Check whether `RouterReady` or `HTTPRoutesReady` reports `GatewayPreconditionNotMet`. Stage 040 owns the model workload, MaaS gateway and Red Hat Connectivity Link policies; Stage 030 supplies only the native serving control plane and discovery services.

**Diagnose:**

```bash
oc get llminferenceservice -n internal-models <model> \
  -o jsonpath='{range .status.conditions[*]}{.type}={.status} {.reason}{"\n"}{end}'
```

**Recover:** Reconcile the reviewed Stage 040 gateway and policy prerequisites, then verify the current service conditions and authenticated endpoint. Do not redeploy Stage 030 or modify a ready model pod to repair missing routing prerequisites.

## Large Hybrid-MoE Model Crash-Loops With CUDA OOM At Engine Init

**Affected stage:** Stage 040 (qwen3-6-35b-a3b on a 48GB L40S; that model is retired, the entry is kept for its fit recipe)

**Likely cause:** a ~35GB-weight hybrid SSM/MoE model leaves almost no headroom on a 44.4GiB-usable card, and several vLLM consumers claim the rest by default: the multimodal vision-encoder cache (profiled with a max-size image), the per-slot mamba/GDN state cache sized by max_num_seqs (~8GiB at the default), and the MoE prefill activation workspace sized by max_num_batched_tokens. vLLM sizes the KV budget from the profiling peak, so these overheads produce num_gpu_blocks=0 and an OOM when the KServe template block override forces an allocation anyway.

**Diagnose:** read the engine log memory ledger in order — "Model loading took X GiB", "Initial profiling/warmup run", "Available KV cache memory", "num_gpu_blocks". Zero available KV with weights far below the utilization budget means resident overhead, not weights.

**Recover (the fit recipe that ships in GitOps):**

- `--limit-mm-per-prompt={"image":0,"video":0}` — text-only serving drops the vision encoder cache;
- `--max-num-seqs=64` — caps the per-slot hybrid state cache (the ~8GiB term; the KV pool, not the slot count, is the practical concurrency limit);
- `--kv-cache-dtype=fp8` — halves cache bytes, keeps the 32K context;
- `--max-num-batched-tokens=4096` — small MoE prefill workspace, but MUST exceed the mamba-aligned attention block size (2096 tokens with fp8 KV; the engine asserts otherwise);
- result: ~5GiB KV = ~130K cached tokens = 11x concurrency at 32K.

Rolling updates of single-replica GPU models deadlock when the new pod is SchedulingGated behind the old pod's Kueue quota: delete the old pod to hand over the card; the replacement the old ReplicaSet creates stays gated and is removed when the new pod reports Ready.

## Qwen3.6 tool-call probe returns HTTP 500 / vLLM `assert content is not None`

**Affected stage:** Stage 040 (`qwen3-6-27b` through MaaS; Qwen 3.6 was removed on 2026-10-13, the entry is kept for reference)

**Likely cause:** The Hugging Face / RedHatAI Qwen3.6 card's vLLM example still uses `--tool-call-parser qwen3_coder` with `--reasoning-parser qwen3`. Combined with a **named** `tool_choice` (`{"type":"function","function":{"name":"..."}}`), the reasoning parser can consume the entire completion into thinking so `content` is `None`, and vLLM 0.18 asserts in `vllm/entrypoints/openai/engine/serving.py` (see [vLLM #40528](https://github.com/vllm-project/vllm/issues/40528)). MaaS, the gateway, and GPU placement are unrelated: unauthenticated calls still 401, and `gpt-4o-mini` tools still work. Kilo Code / OpenCode send `tool_choice: auto`.

The official vLLM recipe for Qwen3.6-27B with Tool Calling enabled is `--reasoning-parser qwen3 --enable-auto-tool-choice --tool-call-parser qwen3_xml` ([recipes.vllm.ai/Qwen/Qwen3.6-27B](https://recipes.vllm.ai/Qwen/Qwen3.6-27B)). The optional 35B coder overlay keeps `qwen3_coder`.

**Diagnose:**

```bash
oc logs -n models-as-a-service -l app.kubernetes.io/name=qwen3-6-27b --tail=80 \
  | grep -E 'AssertionError|content is not None'
oc get llminferenceservice qwen3-6-27b -n models-as-a-service \
  -o jsonpath='{range .spec.template.containers[0].args[*]}{@}{"\n"}{end}' \
  | grep -E 'parser|tool'
```

**Recover:** GitOps `qwen27b-llminferenceservice.yaml` must list `qwen3_xml`. Stage 040 validate probes Qwen with `"tool_choice": "auto"` (not a forced function name). After changing args, a 1-GPU RollingUpdate cannot surge — delete the old `qwen3-6-27b-kserve-*` pod so the new replica can bind the L40S. Wait until `LLMInferenceService` is `Ready` before re-running `./stages/040-governed-models-as-a-service/validate.sh`.

## Model Image Pull Stalls On A GPU Node

**Affected stage:** Stage 040 (first pull of a large modelcar)

**Likely cause:** kubelet DiskPressure mid-pull. Modelcar images are large (~30-36GB); on a 100GB root volume the pull plus cached base images crosses the image-GC threshold and garbage collection thrashes the very layers being pulled. The GPU MachineSets in `020-gpu-machinesets` declare a 200GB root disk, which avoids this.

**Diagnose:**

```bash
oc describe node <gpu-node> | grep -A3 Conditions:   # DiskPressure transitions
oc get events -n models-as-a-service --sort-by=.lastTimestamp | grep -i pull
oc debug node/<gpu-node> -- chroot /host df -h /var  # watch used% growth
```

**Recover:**

- If the volume is undersized, check that the node's MachineSet declares 200GB (`oc get machineset <name> -n openshift-machine-api -o jsonpath='{.spec.template.spec.providerSpec.value.blockDevices}'`). A disk change in a MachineSet applies only to new Machines: scale the MachineSet to 0 and back to 1 (the model on it stops meanwhile), then re-run `stages/020-gpu-infrastructure-private-ai/deploy.sh`.
- If pressure already cleared, the pull resumes on its own; disk usage growth in /var confirms progress.

## Argo CD Operation Stuck On A Hook Job

**Affected stage:** any stage with Sync-hook Jobs (waits, seeds, patches)

**Likely cause:** a hook Job that waits on external state (an API that never answers, a webhook that is not up yet) keeps the sync operation Running indefinitely — and a running operation silently blocks every newer Git revision from syncing. Variants seen live: "waiting for completion of hook", "waiting for deletion of hook", and a retry loop after a hook was deleted mid-operation.

**Diagnose:**

```bash
oc get applications.argoproj.io <app> -n openshift-gitops   -o jsonpath='{.status.operationState.phase} {.status.operationState.startedAt} {.status.operationState.message}'
# startedAt far in the past + Running = stuck operation
```

**Recover:**

```bash
# 1. Terminate the operation
oc patch applications.argoproj.io <app> -n openshift-gitops --type=merge   -p '{"status":{"operationState":{"phase":"Terminating"}}}'
# 2. Remove the offending hook Job if it lingers
oc delete job <hook-job> -n <ns> --ignore-not-found
# 3. Start a clean sync that carries the Application's own syncOptions and prune (a bare operation.sync patch
#    drops them). <NNN> is the stage number; the command skips an Application whose operation is still running.
scripts/stage-apps.sh sync <NNN> --app <app> --resync
```

Prevention: hook jobs must have bounded retries and fail fast; never let a wait-loop hook depend on state created by a later wave of the same sync.

## Manually Triggered Sync Finishes In Seconds And Skips Hooks

**Affected stage:** Any, observed on Stage 070 catalog changes

**Symptom:** A sync operation triggered by patching `.operation` on the Application completes in ~15 seconds, applies only a handful of resources, and never runs Sync/PostSync hook Jobs (e.g. `job-generate-rhdh-catalog`). The controller logs `Partial sync operation to <rev> succeeded`.

**Likely cause:** The self-heal auto-sync writes partial operations that carry an `operation.sync.resources` filter. A later `oc patch --type=merge` of `.operation` inherits that filter (merge patches keep fields you omit), and partial syncs skip hooks by design. Even a `--type=json` replace can be clobbered when self-heal immediately overwrites the operation with a new partial one. Observed live 2026-07-13. Also observed the same evening: the automated sync that picks up a NEWLY PUSHED revision can itself arrive as a partial operation (2-resource filter) rendered from a stale manifest cache — new resources in the pushed commit were neither applied nor listed until `argocd.argoproj.io/refresh=hard` was annotated, after which the missing resources applied within seconds (hooks still skipped; converge hook output by hand per below).

**Recover:**

- Prefer the OpenShift GitOps UI **Sync** button (full sync, proper operation object) for hook re-runs.
- For the RHDH catalog specifically, the hook's output can be converged by hand: fetch `catalog/all.yaml` at the synced revision, apply the same placeholder replacements as `generate-rhdh-catalog.yaml` (Dev Spaces route, empty RHDH URL, commit SHA for TechDocs, Argo `targetRevision` for template Location targets), and `oc patch` the `catalog-runtime-rhdh` ConfigMap in `rhdh`. The generate job also prunes leftover SHA-pinned template Locations.
- Related fix (committed 2026-07-13, refined 2026-07-14): the generate hook resolves the revision as `status.operationState.syncResult.revision` first (what the operation actually synced), then `status.operationState.operation.sync.revision` (the in-flight request, which merge-patched partial operations can inherit stale from a previous explicit-revision sync), then `status.sync.revision` (which still holds the previous revision while an operation runs).

## Argo CD Reports Synced But New Manifests Are Missing

**Affected stage:** any

**Likely cause:** The Argo CD repo-server can serve a stale manifest cache for a revision, especially right after quick successive pushes. The app reports Synced at the new revision while resources added in that revision were never rendered or applied. A normal refresh does not bust the manifest cache.

**Diagnose:**

```bash
# Compare what git has against what Argo tracked
kustomize build gitops/stages/<stage>/<application name> | grep <new-resource>
oc get applications.argoproj.io <NNN-component> -n openshift-gitops -o json \
  | jq -r '.status.resources[] | "\(.kind) \(.namespace)/\(.name)"' | grep <new-resource>
```

**Recover:**

```bash
oc annotate applications.argoproj.io <NNN-component> -n openshift-gitops \
  argocd.argoproj.io/refresh=hard --overwrite
# Auto-sync does not refire for an already-seen revision; trigger it with the Application's own sync options
# (a bare operation.sync patch drops them). <NNN> is the stage number:
scripts/stage-apps.sh sync <NNN> --app <NNN-component> --resync
```

## Operator CSV Not Succeeded

**Affected stage:** Any operator install stage

**Likely cause:** InstallPlan pending, catalog issue, insufficient permissions, or dependency operator not ready.

**Diagnose:**

```bash
oc get subscription,csv,installplan -A
oc describe subscription <name> -n <namespace>
oc describe installplan <name> -n <namespace>
```

**Recover:**

- Every repo Subscription uses Automatic approval. An unapproved InstallPlan belongs to a foreign Manual Subscription; do not approve it by hand.
- If the package or channel is unavailable, confirm the package manifest in `openshift-marketplace`.
- Re-run the stage validation after the CSV reaches `Succeeded`.

## GPU Nodes Do Not Appear

**Affected stage:** Stage 020

**Symptom:** `deploy.sh` stops with "No node advertises an NVIDIA GPU (nvidia.com/gpu with nvidia.com/gpu.product) after 1800s; check the 020-gpu-machinesets Machines for AWS capacity errors", or `validate.sh` fails "GPU MachineSets from Git have their Machines ready" or "GPU nodes are Ready and advertise labelled NVIDIA GPUs". When AWS refuses a Machine only for capacity, `validate.sh` warns "waiting for AWS GPU capacity" instead and exits 2, which the Stage 030 and 040 deploys accept.

**Likely cause:** A GPU Machine did not become a node: AWS has no capacity for the instance type in the MachineSet's zone (`InsufficientInstanceCapacity`), or every GPU pool is scaled to 0. Or a GPU node is not Ready, or the NVIDIA operands have not reached it: the driver is still building, NFD has not labelled the node (`feature.node.kubernetes.io/pci-10de.present`), or the node carries a taint other than `nvidia.com/gpu` that the `ClusterPolicy` does not tolerate. The `ClusterPolicy` state in the error message tells which.

**Diagnose:**

```bash
oc get machinesets -n openshift-machine-api -L demo.rhoai.io/gpu-pool
oc get machines -n openshift-machine-api -o custom-columns='NAME:.metadata.name,PHASE:.status.phase,REASON:.status.errorReason,CREATION:.status.providerStatus.conditions[?(@.type=="MachineCreation")].message'
oc get nodes -L feature.node.kubernetes.io/pci-10de.present -L nvidia.com/gpu.present -L nvidia.com/gpu.product
oc get nodes -o custom-columns='NAME:.metadata.name,GPU:.status.allocatable.nvidia\.com/gpu,TAINTS:.spec.taints[*].key'
oc get clusterpolicy gpu-cluster-policy -o jsonpath='{.status.state}{"\n"}'
oc get pods -n nvidia-gpu-operator -o wide
```

**Recover:**

- A GPU Machine stays `Provisioning` or `Failed` with `InsufficientInstanceCapacity`: a MachineSet launches in one zone and never retries another. Scale another zone's MachineSet up and this one down, then re-run `deploy.sh` so the queues follow:

  ```bash
  oc scale machineset gpu-rtxpro6000-a -n openshift-machine-api --replicas=0
  oc scale machineset gpu-rtxpro6000-b -n openshift-machine-api --replicas=1
  ```

- Every GPU MachineSet at 0 replicas: scale the pool you need to 1 (`oc scale machineset gpu-rtxpro6000-a -n openshift-machine-api --replicas=1`).
- A GPU MachineSet whose Machines fail with the infrastructure ID `infra-id-set-by-deploy`: the Application was synced without the `deploy.sh` patch. Re-run `deploy.sh`.
- A GPU node without `nvidia.com/gpu.product`: wait for the driver and GPU Feature Discovery pods on that node (the driver build takes several minutes), or read their logs. A longer wait is `GPU_WAIT_SECONDS=3600 ./stages/020-gpu-infrastructure-private-ai/deploy.sh`.
- A taint with another key on the GPU node: the MachineSets in Git set `nvidia.com/gpu:NoSchedule`, which the `ClusterPolicy`, the Kueue flavors and the model servers tolerate. Remove a taint added by hand, or replace the Machine.
- Re-run `./stages/020-gpu-infrastructure-private-ai/deploy.sh`, then `./stages/020-gpu-infrastructure-private-ai/validate.sh`.

## GPU Metrics Empty After A GPU Operator Update (DCGM Names Renamed)

**Affected stage:** Stage 020, GPU Operator v26.7 (dcgm-exporter 4.9.0)

**Symptom:** The **NVIDIA DCGM Exporter Dashboard** or the RHOAI LLM Utilization GPU panel show no data, and `validate.sh --functional` fails "native DCGM metrics", while the GPU is busy.

**Likely cause:** dcgm-exporter 4.9.0 renamed its default metrics to DCGM 4.7 names and changed some units (`DCGM_FI_DEV_GPU_UTIL` became `DCGM_FI_DEV_GPU_UTIL_RATIO`, `DCGM_FI_PROF_GR_ENGINE_ACTIVE` became `DCGM_FI_PROF_GR_ENGINE_UTIL_RATIO`). Consumers that query the old names get nothing if the `ClusterPolicy` no longer reads `nvidia-dcgm-metrics`, or the ConfigMap lost the old-name rows.

**Diagnose:**

```bash
oc get clusterpolicy gpu-cluster-policy -o jsonpath='{.spec.dcgmExporter.config.name}{"\n"}'
oc get configmap nvidia-dcgm-metrics -n nvidia-gpu-operator -o jsonpath='{.data.dcgm-metrics\.csv}' | grep -c '^DCGM_'
oc logs -n nvidia-gpu-operator ds/nvidia-dcgm-exporter | grep -iE 'error|warn' | tail
```

**Recover:** Keep `dcgmExporter.config.name: nvidia-dcgm-metrics`, both blocks of `020-nvidia-gpu-operator/dcgm-metrics/dcgm-metrics.csv` (the exporter defaults, then the old names) and the `nvidia-dcgm-legacy-names` PrometheusRule. The exporter exports one name per DCGM field, first CSV row first, so an old name that shares a field with a default (`PIPE_TENSOR_ACTIVE`, `POWER_USAGE`, `GPU_TEMP`, which the dashboard queries) only exists through that rule. After an exporter update, compare the defaults block with that release's `etc/default-counters.csv` and check the file with `dcgm-exporter config explain -- --collectors <file>` (see the component README). The exporter reloads the mounted list, so no pod restart is needed.

## Kueue Or GPUaaS Queue Resources Are Missing

**Affected stage:** Stage 020

**Likely cause:** Red Hat build of Kueue Operator has not completed installation, the native `Kueue` CR is not reconciled yet, the Stage 020 `demo-sandbox` queues failed to sync, or the Kueue API version/channel differs in the target cluster.

**Diagnose:**

```bash
oc get subscription,csv,installplan -n openshift-kueue-operator
oc get kueues.kueue.openshift.io cluster -o yaml
oc get resourceflavor,clusterqueue
oc get localqueue -n demo-sandbox
oc get namespace demo-sandbox -o jsonpath='{.metadata.labels.kueue\.openshift\.io/managed}{"\n"}'
oc get datasciencecluster default-dsc -o jsonpath='{.spec.components.kueue.managementState}{"\n"}'
oc get odhdashboardconfig odh-dashboard-config -n redhat-ods-applications \
  -o jsonpath='{.spec.dashboardConfig.disableKueue}{"\n"}'
```

**Recover:**

- Wait for the Kueue CSV to reach `Succeeded`.
- Confirm the `stable-v1.5` channel and an installed CSV of at least `kueue-operator.v1.5.0` (the minimum `check_operator_policy` in `scripts/lib.sh` enforces). Stage 020 uses native `v1beta2` queue APIs; the Stage 010 DataScienceCluster declares the Kueue integration `Unmanaged` with `autoCreateQueues=false`.
- If `demo-sandbox` or its reviewed LocalQueues are missing, reconcile the existing Stage 020 Application and confirm `lq-cpu-default` and `lq-gpu-reserved-demo` before running workloads.
- Re-run `./stages/020-gpu-infrastructure-private-ai/validate.sh`.

## GPU Queue Quotas Do Not Match The GPU Nodes

**Affected stage:** Stage 020 queues; Stage 040 and 050 models that consume them

**Symptom:** `validate.sh` fails "GPU ClusterQueue quotas match the GPUs of the Ready GPU nodes" with `cq-gpu-<type> has N GPUs, nodes provide M (re-run deploy.sh)`, or a model's Kueue `Workload` stays pending while a GPU of its type is free.

**Likely cause:** The GPU nodes changed since the last Stage 020 `deploy.sh`: a GPU MachineSet was scaled, a Machine was replaced, or a node is not Ready after the cluster was stopped and started. The GPU quotas are 0 in Git and only `deploy.sh` sizes them, as a Kustomize patch on `020-gpu-quotas`. A tool that rewrote that Application without the patch also resets them to 0. During a model rollout, old ReplicaSets can also keep Kueue reservations.

**Diagnose:**

```bash
oc get nodes -L nvidia.com/gpu.product -o custom-columns='NAME:.metadata.name,READY:.status.conditions[?(@.type=="Ready")].status,GPU:.status.allocatable.nvidia\.com/gpu,PRODUCT:.metadata.labels.nvidia\.com/gpu\.product'
oc get clusterqueue cq-gpu-rtxpro6000 cq-gpu-reserved-demo -o yaml | grep -B2 -A1 'nvidia.com/gpu'
oc get applications.argoproj.io 020-gpu-quotas -n openshift-gitops -o jsonpath='{.spec.source.kustomize.patches}{"\n"}'
```

**Recover:** Wait until the GPU nodes are Ready again, then re-size the queues:

```bash
stages/020-gpu-infrastructure-private-ai/deploy.sh
```

It leaves model resources unchanged and does not sync Stage 030 or repair ReplicaSets. Functional CUDA/DCGM, admission, dashboard and Stage 040 model acceptance remain separate.

## Worker Nodes Evict Pods After A Cluster Resume (KubeNodeEviction)

**Affected stage:** platform-wide (observed via Stage 030 model routing and Stage 070 components)

**Symptom:** `KubeNodeEviction` fires shortly after a sandbox cluster resume. Node events show `NodeHasDiskPressure` and `EvictionThresholdMet ... Attempting to reclaim ephemeral-storage` on CPU worker nodes, and a wave of pods across unrelated namespaces lands in `Failed` with reason `Evicted` (observed live 2026-07-14: GitOps repo-server, RHOAI dashboard, Perses, Thanos, NooBaa, Authorino, Dev Spaces server, SonarQube, kuadrant operator, among others). Secondary failures look like their own incidents — Argo CD syncs abort with repo-server restarts, Dev Spaces workspace postStart hooks time out.

**Likely cause (two components):**

(a) **Fixed cost — modelcar images on CPU workers:** the llm-d `*-kserve-router-scheduler` pods are CPU-side components, but by operator design they carry the full modelcar image as an init container and a sidecar (the KV-cache-aware tokenizer reads the model files). Each served model therefore pins its entire model image (~30–37 GiB for the demo's Nemotron/Qwen modelcars) on whichever CPU worker the router-scheduler landed on — and image GC can never reclaim it because the image is in use. These are NOT relocatable: `LLMInferenceService.spec.router.scheduler` has no scheduling fields (toleration, nodeSelector, affinity), so they cannot be co-located with the GPU nodes that already hold the model images.

(b) **The grower — Prometheus emptyDir TSDBs:** four Prometheus replicas (2 platform + 2 UWM) with emptyDir TSDBs on the three workers grow in lockstep. After a cluster resume, eviction → churn → new-series creates a feedback loop that amplifies disk pressure.

**FIXED** by `gitops/stages/030-private-model-serving/030-private-model-serving/monitoring/` volumeClaimTemplates (default StorageClass; platform 2×40Gi 7d/8GB, UWM 2×20Gi 7d/5GB), which moves the TSDB growth off ephemeral storage. The modelcar cost remains fixed.

**Diagnostic gold:** `oc get --raw /api/v1/nodes/<node>/proxy/stats/summary` returns per-pod ephemeral storage usage — use this to identify which pods dominate `/var` on a suspect worker.

**Note:** limitador counters are in-memory: a restart resets all usage-metrics counters (subscriptions, rate limits, token limits).

**Diagnose:**

```bash
# Which nodes hit the threshold, and for which resource?
oc get events -n default --field-selector reason=EvictionThresholdMet

# Disk headroom on a suspect worker
oc debug node/<node> -q -- chroot /host df -h /var

# Confirm the modelcar is the dominant image on that node
oc debug node/<node> -q -- chroot /host crictl images | sort -k7 -h | tail -5

# Which router-scheduler pinned it there
oc get pods -n models-as-a-service -o wide | grep router-scheduler
```

**Recover:**

- The pressure usually clears on its own: kubelet image GC plus the evictions reclaim space, and workloads reschedule. Verify no node still reports `DiskPressure` in `oc describe node`.
- Delete the evicted pod husks (`oc get pods -A --field-selector status.phase=Failed`) — controllers have already replaced them, and the husks keep the alert noisy.
- Do not chase the evicted components individually: a repo-server crash or a workspace postStart timeout during the wave is a symptom, not a separate incident.
- If a worker stays above ~85% on `/var`, prune unused images (`oc debug node/<node> -- chroot /host crictl rmi --prune`) — the in-use modelcar itself cannot be reclaimed. Longer-term options are tracked in `BACKLOG.md` (bigger worker disks or co-locating router-schedulers with the GPU nodes that already hold the model images).

`TaintManagerEviction` events around the resume timestamp are a different, benign artifact: nodes briefly go NotReady while the sandbox restores and the taint manager clears leftover pods (for example finished pipeline pods in `coolstore-dev`).

## Private Models Do Not Produce Kueue Workloads

**Affected stage:** Stage 040 (`internal-models`)

**Likely cause:** Red Hat OpenShift AI 3.5 documents Kueue queue enforcement for `InferenceService`, `Notebook`, `PyTorchJob`, `RayCluster`, and `RayJob`. This demo uses `LLMInferenceService`; Kueue `Workload` creation for that resource must be validated in the live environment. A model scaled to zero replicas has no `Workload`.

**Diagnose:**

```bash
oc get llminferenceservice -n internal-models --show-labels
oc get workloads.kueue.x-k8s.io -n internal-models
oc get events -n internal-models --sort-by=.lastTimestamp | tail -30
```

**Recover:**

- Treat missing `Workload` objects as a warning unless the demo is explicitly relying on Kueue admission for `LLMInferenceService`.
- Keep the `kueue.x-k8s.io/queue-name=lq-gpu-rtxpro6000` label on the model resources so the manifests remain aligned with the GPUaaS operating model.
- For a strict queue-enforcement demo, add a small supported workload type such as a labeled `Job` or officially documented OpenShift AI `InferenceService` as a separate validation asset.

## MaaS Tab Shows No Models

**Affected stage:** Stage 040

**Likely cause:** the Red Hat OpenShift AI MaaS controller or `maas-api` deployment is not ready, the `ai-tenants/models-as-a-service` `AITenant` or the `models-as-a-service/default-tenant` `MaasTenantConfig` reconciliation failed, `MaaSModelRef` resources are not ready, or the dashboard feature flags have not been reconciled after an operator upgrade. Also check that the MaaS `Config/default` anchor exists and that the `redhat-ai-gateway-infra/maas-db-config` secret is present. Without the database connection secret, the operator-managed `maas-api` service can exist with no backing endpoint, which makes the dashboard tab appear empty.

**Diagnose:**

```bash
oc get deployment maas-api -n redhat-ai-gateway-infra \
  -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'

oc get dsc default-dsc \
  -o jsonpath='{.status.conditions[?(@.type=="ModelsAsServiceReady")].status}{" "}{.status.conditions[?(@.type=="ModelsAsServiceReady")].reason}{"\n"}'

oc get aitenant models-as-a-service -n ai-tenants
oc get maastenantconfig default-tenant -n models-as-a-service \
  -o jsonpath='{.status.phase}{" "}{.status.conditions[?(@.type=="Ready")].reason}{"\n"}'

oc get config.maas.opendatahub.io default
oc get secret maas-db-config -n redhat-ai-gateway-infra
oc get endpoints maas-api -n redhat-ai-gateway-infra

oc get maasmodelref -n internal-models
oc get maasmodelref,externalmodel -n external-models
```

**Recover:**

If the `maas-controller` or `maas-api` deployment was created by an older demo workaround, delete the stale deployment and let the Red Hat OpenShift AI operator recreate it:

```bash
oc delete deployment maas-controller -n redhat-ods-applications
oc delete deployment maas-api -n redhat-ai-gateway-infra
oc annotate dsc default-dsc \
  recovery.rhoai-demo.io/restarted-at="$(date -u +%Y-%m-%dT%H:%M:%SZ)" --overwrite
oc rollout status deployment/maas-controller -n redhat-ods-applications
oc rollout status deployment/maas-api -n redhat-ai-gateway-infra
```

Then re-run:

```bash
scripts/stage-apps.sh sync 040 --app 040-maas-platform --resync
./stages/040-governed-models-as-a-service/validate.sh
```

## External Models Missing From The Projects List

**Affected stage:** Stage 040, OpenShift AI 3.5

**Likely cause:** `ai-admin` has the RHOAI administrator role through `rhods-admins`, but lacks a project-level RoleBinding in `external-models`. The dashboard uses the authenticated user's OpenShift Projects API; `opendatahub.io/dashboard=true` alone does not grant access. Internal Models and External Models both require the existing hosting administrator group binding.

**Check:** As the affected account, list accessible projects; as a cluster administrator, inspect the project binding:

```bash
oc get projects -l opendatahub.io/dashboard=true
oc get rolebinding rhods-admins-external-models-admin -n external-models
```

**Recover:** Reconcile the Stage 040 GitOps `hosting-admin-rolebinding.yaml` resource in `external-models` from the reviewed deployed revision. Keep the existing operator Subscription approvals and Application automation policy; use a scoped RoleBinding sync without hooks for this correction. Refresh the dashboard or sign out and back in after permissions change.

This binding grants `rhods-admins` the same hosting-project `admin` role already present in Internal Models. Governed developer consumers retain MaaS access without access to provider credentials or hosting management. The `models-as-a-service` governance project is also dashboard-visible to its existing authorized administrators.

**Related docs:** [RHOAI 3.6 project permissions](https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/administer-managing_access_to_data_science_projects#managing-access-to-data-science-projects).

## Observability Dashboard Shows No Dashboards Found

**Affected stage:** Stage 010 and Stage 040

**Likely cause:** The RHOAI observability stack, dashboard feature flag, Kuadrant observability, or MaaS telemetry is missing; the Perses operator cannot reach the `redhat-ods-monitoring` Perses backend; or the dashboard user cannot list Perses dashboard resources. In current sandbox clusters, OLM can install the Perses operator in `openshift-operators` while the generated backend NetworkPolicy only allows the historical observability operator namespace. If the **Usage** or **My Usage** tab opens but the panels are empty, the usage-log pipeline is not running (the DSCInitialization reports `UsageLogsCollectorAvailable` or `LokiStackAvailable` not `True`, often because the Loki storage Secret `rhoai-usage-logs-s3` is still empty or Loki cannot verify the S3 endpoint's certificate), or the `MaasTenantConfig` does not capture the user in the logs (`telemetry.logs.captureUser`).

**Diagnose:**

```bash
oc get odhdashboardconfig odh-dashboard-config -n redhat-ods-applications \
  -o jsonpath='{.spec.dashboardConfig.observabilityDashboard}{"\n"}'

oc get kuadrant kuadrant -n kuadrant-system \
  -o jsonpath='{.spec.observability.enable}{"\n"}'

oc get maastenantconfig default-tenant -n models-as-a-service \
  -o jsonpath='{.spec.telemetry.enabled}{" "}{.spec.telemetry.logs.captureUser}{" "}{.spec.telemetry.metrics.captureModelUsage}{"\n"}'

oc get dscinitialization default-dsci -o json | jq -r '.status.conditions[]
  | select(.type == "UsageLogsCollectorAvailable") | "\(.type) \(.status) \(.reason // "")"'

oc get lokistack -n redhat-ods-monitoring

oc get persesdashboard,persesdatasource -A

oc get persesdashboard dashboard-4-maas-usage-logs-admin -n redhat-ods-monitoring \
  -o jsonpath='{.status.conditions[?(@.type=="Available")].status}{" "}{.status.conditions[?(@.type=="Available")].reason}{"\n"}'

oc get persesdashboard -A -l app.opendatahub.io/modelsasservice=true \
  -o custom-columns='NAMESPACE:.metadata.namespace,NAME:.metadata.name,TAB:.spec.config.display.name'

oc get pods -n openshift-operators -l app.kubernetes.io/name=perses-operator

oc auth can-i list persesdashboards.perses.dev \
  --as=ai-admin --as-group=rhoai-admins --as-group=rhoai-users \
  -n redhat-ods-applications

oc auth can-i list persesdashboards.perses.dev \
  --as=ai-admin --as-group=rhoai-admins --as-group=rhoai-users \
  --all-namespaces

oc auth can-i get prometheuses/k8s --subresource=api \
  --as=ai-admin --as-group=rhoai-admins --as-group=rhoai-users \
  -n openshift-monitoring

oc auth can-i create prometheuses/k8s --subresource=api \
  --as=ai-admin --as-group=rhoai-admins --as-group=rhoai-users \
  -n openshift-monitoring
```

**Recover:**

```bash
# Re-sync the component that declares the tenant telemetry (the usage-log pipeline is 010-rhoai-platform's).
scripts/stage-apps.sh sync 040 --app 040-maas-platform --resync

ts="$(date -u +%Y%m%d%H%M%S)"
oc get persesdashboard -A -o jsonpath='{range .items[*]}{.metadata.namespace}{" "}{.metadata.name}{"\n"}{end}' \
  | while read -r ns name; do
      oc annotate persesdashboard "$name" -n "$ns" \
        rhoai3.redhat.com/reconcile-ts="$ts" --overwrite
    done

oc get persesdatasource -A -o jsonpath='{range .items[*]}{.metadata.namespace}{" "}{.metadata.name}{"\n"}{end}' \
  | while read -r ns name; do
      oc annotate persesdatasource "$name" -n "$ns" \
        rhoai3.redhat.com/reconcile-ts="$ts" --overwrite
    done
```

If the dashboard page opens but only the Usage tab is visible, verify that the product-generated `dashboard-0-cluster-admin` and `dashboard-1-model` resources carry `app.opendatahub.io/modelsasservice=true`. Stage 040 applies that label through `job-label-observability-dashboard-tabs` so the OpenShift AI MaaS dashboard discovers the documented Cluster, Models, and Usage tabs without copying or replacing the operator-managed dashboards. The OpenShift AI observability frontend also filters the Cluster and Models tabs unless the user can `get` `prometheuses/api/k8s` in `openshift-monitoring`, and panel queries require `create` on the same subresource because Perses submits Prometheus queries with POST requests. Stage 010 grants those narrow checks to `rhoai-admins`.

After recovery, hard-refresh the OpenShift AI dashboard. The dashboard page should show the Cluster, Models, and Usage tabs; MaaS usage panels show non-zero data only after recent MaaS traffic exists in the selected time range.

## PrometheusOperatorRejectedResources Warning Alert Fires

**Affected stage:** Stage 010 (visible any time afterwards)

**Likely cause:** The Tempo operator, the Red Hat build of OpenTelemetry operator, and the RHOAI `odh-model-controller` ship ServiceMonitor resources that authenticate with `bearerTokenFile`. User-workload Prometheus prohibits file-system access from scrape configs and rejects those ServiceMonitors, which fires the warning alert. This is a known Operator SDK-era pattern in operator bundles, not a resource this repository owns or applies.

**Diagnose:**

```bash
oc logs -n openshift-user-workload-monitoring deploy/prometheus-operator \
  | grep -i rejected | tail -5
```

Expected offenders: `openshift-operators/tempo-operator-controller-manager-metrics-monitor`, `openshift-operators/opentelemetry-operator-metrics-monitor`, `redhat-ods-applications/odh-model-controller-metrics-monitor`.

**Impact and recovery:**

- Only the operators' own controller self-metrics are skipped. Demo telemetry (RHOAI MonitoringStack Prometheus, OpenTelemetry collector, Tempo traces, MaaS usage metrics) flows through `redhat-ods-monitoring` and is unaffected — Stage 010 validation covers it.
- Do not patch the ServiceMonitors; OLM and the operators reconcile them back. Treat the warning as benign for this demo and silence it in Alertmanager if it distracts from screenshots or demos. Track operator releases that migrate to `authorization`-based scrape configs.

## RHOAI Monitoring Prometheus Stuck In Init

**Affected stage:** Stage 010

**Likely cause:** The RHOAI-generated `MonitoringStack` can reference `Secret/prometheus-web-tls-ca` while the OpenShift service-ca injection path has created `ConfigMap/prometheus-web-tls-ca`. Without the Secret, the Prometheus pod waits on a missing volume and MaaS observability is not fully available.

**Diagnose:**

```bash
oc describe pod prometheus-data-science-monitoringstack-0 \
  -n redhat-ods-monitoring

oc get configmap prometheus-web-tls-ca -n redhat-ods-monitoring
oc get secret prometheus-web-tls-ca -n redhat-ods-monitoring
```

**Recover:**

Re-sync Stage 010 so the GitOps hook creates the Secret from the injected ConfigMap:

```bash
scripts/stage-apps.sh sync 010 --app 010-rhoai-platform --resync
./stages/010-openshift-ai-platform-foundation/validate.sh
```

## MaaS Gateway Holds A Response Open Until The Client Times Out

**Affected stage:** Stage 040 (RHOAI 3.5.1 with Connectivity Link 1.4.3, wasm-shim 0.14.2)

**Symptom:** Headers and body arrive, then the connection never closes (HTTP/1.1: no terminating chunk; HTTP/2: no end-of-stream) and the client waits for its own timeout. The gateway access log shows `DC downstream_remote_disconnect` with a duration equal to the client timeout, and `Task failed` appears in the gateway pod log about two seconds after the upstream reply.

**Likely cause:** The MaaS-generated `TokenRateLimitPolicy` makes the Kuadrant wasm filter pause at end-of-stream to read `/usage/total_tokens` from the response body. When that value cannot be read the filter never resumes ([Kuadrant/wasm-shim#425](https://github.com/Kuadrant/wasm-shim/issues/425), fixed in wasm-shim 0.14.3; Connectivity Link 1.4.3 ships 0.14.2). It triggers for any response without OpenAI usage: Anthropic Messages bodies, 4xx/5xx error bodies from any model, and SSE streams whose usage is not in the event right before `[DONE]` (a provider that sends usage, then an empty chunk, then `[DONE]` — MiniMax M2 did; clients that stop reading at `[DONE]` do not notice, but the stream is never metered).

**Diagnose:**

```bash
# hung requests: DC with a duration matching the client timeout
oc logs -n openshift-ingress -l gateway.networking.k8s.io/gateway-name=maas-default-gateway --since=1h | grep -E '" (200|4..|5..) DC'

# one failed token task per hang
oc logs -n openshift-ingress -l gateway.networking.k8s.io/gateway-name=maas-default-gateway --since=1h | grep -F 'Task failed'

# calls counted but no token hits for the model
oc exec -n kuadrant-system deploy/limitador-limitador -- curl -s localhost:8080/metrics | grep -E '^authorized_(calls|hits)'
```

**Recover:**

- Claude: the native `messages` registration hung on the Connectivity Link 1.4.3 gateway build, so until RHOAI 3.6 Claude was registered as `openai-chat` against Anthropic's OpenAI-compatible endpoint. On the RHOAI 3.6 baseline Claude is `messages` again and Praxis translates it from Chat Completions (tenant `apiTranslation`), so clients receive an OpenAI response with usage; this is not yet checked live (`BACKLOG.md`). If a Claude response is held open there, collect the diagnosis above and record it in `BACKLOG.md`.
- Other models: upstream fixed the hang on error responses (and on streams with that usage placement) in wasm-shim 0.14.3. Git now installs Connectivity Link from the `stable-1.5` channel (`040-maas-operators`, minimum 1.5.1); the 1.4.4 release notes listed a fix for a WASM filter that stalled and held the connection open. The cases of this runbook have not been re-tested on 1.4.4 or 1.5; see `BACKLOG.md`.
- On the RHOAI 3.5 IPP dataplane: do not enable response-phase `api-translation` on `payload-processing-plugins` as a workaround: it buffers every model's stream to completion.

## External Model Returns A Fast 503 `upstream_reset_before_response_started`

**Affected stage:** Stage 040 (OpenAI, Anthropic and NVIDIA routes)

**Symptom:** An occasional non-streaming request fails within about 100 ms with HTTP 503 and the body `upstream connect error or disconnect/reset before headers. reset reason: connection termination`; the next request succeeds.

**Likely cause:** The gateway reuses a pooled upstream connection that the provider has already closed. The route's Istio default retry policy (`connect-failure,refused-stream,unavailable,cancelled,retriable-status-codes`) does not include `reset`, and the `DestinationRule` is owned by the `ExternalProvider` controller, so idle-timeout or retry tuning is not available in GitOps.

**Recover:** Clients built on the OpenAI SDKs (including the Playground's Llama Stack provider) retry 5xx automatically; direct scripts should retry once. Raise with Red Hat together with the hang above.

Not every 503 is this reset: NVIDIA's shared endpoint returns its own `503 {"error":{"message":"Service temporarily overloaded"}}` for `nemotron-3-ultra-550b-a55b` under load (2 of 5 direct calls on 2026-10-09). Tell them apart by the body and by the gateway access log flags (`UC` for the reset, none for a forwarded provider error); the provider error is also subject to the held-response limitation above because its body carries no `usage`.

## Qwen Calls Through MaaS Hang, Then Return 503

**Affected stage:** Stage 040 and every consumer of Qwen through MaaS (Stage 050 evaluation, Stage 060 agents, Stage 070 and later developer tools)

**Symptom:** Every `qwen3-8-27b` request through `https://maas.<apps-domain>/v1/...` waits until the client gives up, then
the gateway logs `503 DC` with no upstream host; external models still answer. vLLM answers directly in its pod. An
evaluation run "completes" with all scores 0. Seen on RHOAI 3.5.2 (2026-10-24) once the showback Mistral model was installed.

**Cause:** A known endpoint-picker (EPP) configuration collision (RHOAIENG-93709). The shipped route preset
`v3-5-2-kserve-config-llm-router-route` gives every model's HTTPRoute the same rule names (`v1-model-routing`, ...). That
is valid Gateway API, but the gateway's Istio (1.28.5_ossm, run by the OpenShift ingress operator) keys EPP settings by
rule name, so when two models' routes share a listener and hostname, one route's picker overwrites the other's. The
request matches stay correct; the Qwen route is simply served by the Mistral EPP, which finds no Qwen endpoint
(`failed to find endpoint candidates`) whether Mistral is stopped or running. Qwen's own `qwen3-8` listener keeps the
right picker. Fixed upstream in istio/istio#61601 (backported to 1.29-1.31); the OpenShift 4.22 ingress operator still
ships Istio 1.28 (bump to 1.28.10 pending in openshift/cluster-ingress-operator#1640).

**Check for exposure:** routes that share a listener and repeat a rule name are affected. This lists them (empty output
means no collision; the same rule names on different listeners are fine):

```bash
oc get httproute -A -o json | jq -r '[.items[] | . as $r | .spec.parentRefs[]?
  | select(.name == "maas-default-gateway") | {listener: (.sectionName // "*"), route: $r.metadata.name,
    rules: [$r.spec.rules[]?.name // empty]}] | group_by(.listener)[] | select(length > 1)
  | {listener: .[0].listener, routes: map(.route), shared: ([.[].rules[]] | group_by(.) | map(select(length > 1)[0]))}
  | select(.shared | length > 0)'
```

**Diagnose:** `oc logs -n internal-models deploy/mistral-small4-119b-kserve-router-scheduler` shows `EPP received request`
for the Qwen request IDs; in the gateway's `config_dump`, the `v1-model-routing` entries for
`publishers/internal-models/models/qwen3-8-27b` on the `api` listener name the other model's `epp-service` cluster.

**Prevention:** Keep one local model on the shared `api` listener. Mistral (`040-local-models`) attaches only to
its own Gateway listener, `mistral-small4` (`mistral-small4-maas.<apps-domain>`); Stage 040 `validate.sh` checks the four
listeners and every model route. Deploy a qualified model from the dashboard with **Publish as MaaS** only into the
**Promoted Models** project (`promoted-models`): the dashboard adds `maas-default-gateway` without a listener name, so
in `internal-models` the route would attach to `api`, `qwen3-8` and `mistral-small4`; only the `promoted-models`
listener admits `promoted-models`.

**Recover:** If a second local model was attached to `api`, move its `router.gateway.refs` to its own listener in Git,
publish and redeploy. Return the model to `api` only after an OpenShift update with the Istio fix is installed and the
gateway's istiod version is verified.

## A MaaSAuthPolicy Stays Not Ready After A Conflict

**Affected stage:** Stage 040 (`validate.sh` readiness: "Declared MaaS subscriptions and auth policies Active and Ready")

**Symptom:** One MaaSAuthPolicy keeps `Ready=False`, reason `ReconcileFailed`, message `failed to update gateway
AuthPolicy ... the object has been modified`, while the other policies are Ready and later reconciles report the
gateway AuthPolicy unchanged. Seen on RHOAI 3.5.2 when several MaaS objects changed at once (2026-10-24, a showback prune).

**Likely cause:** The MaaS controller does not retry a MaaSAuthPolicy after an optimistic-lock conflict on the shared
gateway AuthPolicy `openshift-ingress/maas-gateway-auth`. The gateway policy itself is current; only the status is stale.

**Recover:** Restart the controller so it reconciles every policy at start; no configuration changes:
`oc delete pod -n redhat-ods-applications -l control-plane=maas-controller`. Raise with Red Hat.

## Gen AI Playground Gets No Answer From External Models

**Affected stage:** Stage 040 external models used from the Gen AI Studio playground (RHOAI 3.5.1)

**Symptom:** A prompt to an external model shows no reply and no error; the dashboard BFF logs `Streaming error ... context canceled` about a minute later. The gateway access log shows a fast `503 UC` (see the upstream-reset entry above), then a retried request answered **400 by the provider** and held open (`DC`) until a client timeout or a gateway configuration change. Llama Stack keeps the request in `GET /v1/responses` with `status: in_progress`.

**Likely cause:** The playground's Llama Stack `remote::vllm` provider sends an OpenAI Chat Completions request with `max_tokens` (the BFF's provider default, 4096) and the UI's **Temperature** value (default 0.1); `top_p` is not sent (the `1.0` shown in stored Responses records is a display default). Some providers reject that shape: OpenAI reasoning models such as `gpt-6-luna` reject `max_tokens` (`use max_completion_tokens`) and any temperature other than 1; Anthropic Claude 5.x rejects any temperature other than 1 (`'temperature' is deprecated for this model`) and rejects `top_p`. The provider 400 is then held by the token-rate-limit filter (no `usage` in an error body), so nothing reaches the UI. An exhausted provider balance (`429 You have no credits remaining`) shows the same way.

**Diagnose:**

```bash
# stored requests with their parameters and final status
oc exec -n <playground-namespace> deploy/lsd-genai-playground -- curl -s 'localhost:8321/v1/responses?limit=5&order=desc' | jq '.data[] | {model, status, temperature, top_p, max_output_tokens, error}'

# provider verdicts without the gateway in the way (keys from the local .env, never printed)
curl -sS https://api.anthropic.com/v1/chat/completions -H "x-api-key: $ANTHROPIC_API_KEY" -H 'anthropic-version: 2023-06-01' -H 'Content-Type: application/json' \
  -d '{"model":"claude-sonnet-5-5","messages":[{"role":"user","content":"hi"}],"max_tokens":20,"temperature":1.0,"top_p":1.0}' | jq .error
```

**Recover:**

- Claude 5.x: in the playground's model settings set **Temperature to 1** (verified end-to-end through the gateway at temperature 1 with the playground's shape); API clients send `temperature: 1` or omit it, never `top_p`.
- GPT-6 Luna: the MaaS provider path needs the playground to stop sending the provider-level `max_tokens` (RHOAIENG-90257, merged upstream 2026-09-09, not in the 3.5.1 `gen-ai-ui` image). Until the backport, use the pre-provisioned playground **custom endpoint** "GPT-6 Luna (Playground)" (Stage 040 `genai-studio` component, Job `provision-playground-endpoint` in `demo-sandbox`: Secret `endpoint-api-key-gpt-6-luna-maas` + ConfigMap `gen-ai-aa-custom-model-endpoints`, a `remote::openai` provider on `https://maas.<ingress-domain>/v1` with a key from the `playground-sandbox` subscription): custom endpoints are provisioned without that default; add the endpoint model to the playground and chat with Temperature 1. If the endpoint is missing, check the Job (`oc get job provision-playground-endpoint -n demo-sandbox`; it skips a ConfigMap that users already extended from the UI) and whether the Secret's key is still `active` (`GET /maas-api/v1/api-keys/<key_id>` as the ServiceAccount; re-sync Stage 040 to renew). Otherwise use Nemotron 3 Ultra (`nemotron-3-ultra-550b-a55b`), which accepts the playground's request shape.
- GPT-6 Luna (Playground) still hangs (`in_progress`, no access-log line while held) when Temperature is not 1 or when RAG or an MCP server is on: observed 2026-10-28, each hang matched a gateway `wasm log Task failed: Some("4")` at the same second, while Temperature 1 without tools answered. Tools reach Luna as function tools, which it accepts only with `reasoning_effort: none` (`040-external-models/README.md`); the playground sends no `reasoning` value and the custom endpoint has no field for request defaults. Use Luna at Temperature 1 without tools; run tool and RAG tests on the other models.
- Check the provider balance before blaming the gateway.

## Gen AI Playground MCP Tools Fail Or Return No Tools

**Affected stage:** Stage 040 playground MCP entries `OpenShift-MCP` and `OpenShift-MCP-ReadWrite` (native Stage 060 servers in `mcp-servers`)

**Symptom:** The MCP server shows no tools, **View tools** is empty, or the server answers `401 Unauthorized: Bearer token required`; or the model replies with an error instead of calling a tool.

**Likely cause:** The read-write server requires the caller's own OpenShift token (`require_oauth` with passthrough; its ServiceAccount has no permissions), and the playground stores that token only for the browser session. The read-only server needs no token but is reachable only inside the cluster and, without a token, sees only its bounded ServiceAccount scope (the demo projects), so a question about another namespace is refused. A model that cannot emit tool calls (GPT-6 Luna on chat completions) fails independently of the server.

**Diagnose:**

```bash
# read-write: no token -> 401; your token -> initialize + tools/list (read-only: in-cluster only, no token needed)
URL="https://$(oc get route openshift-mcp-server-rw -n mcp-servers -o jsonpath='{.spec.host}')/mcp"
curl -sS -o /dev/null -w '%{http_code}\n' -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' \
  -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"probe","version":"0"}}}' "$URL"
curl -sS -H "Authorization: Bearer $(oc whoami -t)" -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' \
  -d '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}' "$URL" | sed 's/^data: //' | jq -r '.result.tools[].name'
```

**Recover:**

- Read-write entry: in the playground's MCP tab click the Auth icon, paste `oc whoami -t`, **Authorize**; repeat after closing the browser, and use it only for actions you intend to run, because the server acts with your permissions. Read-only entry: no token needed; authorize with your token only when you need to read beyond the demo projects.
- Use Qwen 3.8, Claude Sonnet 5.5 or Nemotron 3 Ultra for tool use; GPT-6 Luna returns `400 Function tools with reasoning_effort are not supported` and the gateway holds that error body until the client times out (wasm-shim #425).
- If a server is missing from the MCP tab, check the `gen-ai-aa-mcp-servers` ConfigMap in `redhat-ods-applications` (both keys are published by `stages/040-governed-models-as-a-service/deploy.sh`) and the Route in `mcp-servers`.

## Gen AI Playground External Model Works But Local Models Fail

**Affected stage:** Stage 040

**Likely cause:** The Playground dashboard BFF requests a MaaS token and passes it to Llama Stack as request provider data. Llama Stack's `remote::vllm` provider prefers that request `vllm_api_token` over provider-specific environment tokens. If the selected MaaS token belongs to a subscription that does not include the local models, the local model request fails even though direct Llama Stack calls with provider environment tokens work.

**Diagnose:**

```bash
oc logs -n coding-assistant \
  -l app.kubernetes.io/instance=lsd-genai-playground --tail=200 | \
  grep -E "subscription .* does not include model|OpenAI response failed"

oc get maassubscription -A \
  -o custom-columns='NAMESPACE:.metadata.namespace,NAME:.metadata.name,MODELS:.spec.modelRefs[*].name'

oc get maastenantconfig default-tenant \
  -n models-as-a-service \
  -o jsonpath='{.spec.telemetry.enabled}{"\n"}'
```

**Recover:**

- Add the local model to the persona's subscription in Git (`gitops/stages/040-governed-models-as-a-service/040-model-access/`), then redeploy Stage 040.
- Avoid adding a second broad subscription with overlapping model refs. The MaaS controller generates token-rate-limit policy names per model, so overlapping subscriptions can create policy conflicts.

```bash
./stages/040-governed-models-as-a-service/deploy.sh
./stages/040-governed-models-as-a-service/validate.sh --readiness
```

## Gen AI Playground Loses Its History After A Restart

**Affected stage:** Stage 040

**Likely cause:** The playground keeps its saved responses, conversations and settings in SQLite under `/opt/app-root/src/.llama/distributions/rh`. Without the retained PVC `genai-playground-state` mounted there, that directory is the pod's own filesystem and is lost on every restart. The `playground-state-attacher` CronJob mounts the PVC only into a playground created within the last 10 minutes, or when the PVC already holds state. It leaves an older playground alone while the PVC is empty, because the mount would hide its current state. A `Pending` PVC (`WaitForFirstConsumer`) means no playground has mounted it yet.

**Diagnose:**

```bash
oc get ogxservers.ogx.io -n demo-sandbox \
  -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.metadata.creationTimestamp}{" "}{.spec.workload.overrides.volumes[*].persistentVolumeClaim.claimName}{"\n"}{end}'
oc get pvc genai-playground-state -n demo-sandbox
oc logs -n demo-sandbox "$(oc get jobs -n demo-sandbox -l app.kubernetes.io/name=playground-state-attacher \
  --sort-by=.metadata.creationTimestamp -o name | tail -1)"
```

**Recover:** if the log says the playground is too old to attach, delete the playground from the dashboard and create it again; the CronJob mounts the PVC within two minutes. To keep the current history, follow the Studio state backup and restore procedure in `docs/OPERATIONS.md` instead. `./stages/040-governed-models-as-a-service/validate.sh` warns while a playground runs without the mount.

## Gen AI Playground Pod Crash-Loops After It Is Reconfigured

**Affected stage:** Stage 040

**Symptom:** after the playground is reconfigured in the dashboard, a new `lsd-genai-playground` pod restarts in `CrashLoopBackOff` while the previous pod keeps serving, without the retained state. Chats on the previous pod are lost when the new one takes over.

**Likely cause:** reconfiguring deletes and recreates the playground, and `playground-state-attacher` then mounts the retained PVC. `kvstore.db` on that PVC still holds the earlier model registrations. If a model keeps its provider and ID but its settings differ, such as its display name, OGX refuses to start. The installed API has no unregister, and the pod can't start to serve one. With tracing on, `prune.py` removes these records before OGX starts, so expect this only for a playground saved with tracing off or when `prune:` lines in the pod log report a problem.

**Diagnose:**

```bash
oc get pods -n demo-sandbox | grep lsd-genai-playground
oc logs -n demo-sandbox <failing-pod> --previous | grep -A3 'already exists with conflicting field values'
```

**Recover:** remove only the record the error names; OGX registers it again from its configuration at startup. Chat history is in `sql_store.db` and is not touched.

1. Start a short-lived helper pod with the failing pod's image on the same node (the PVC is ReadWriteOnce), with ServiceAccount `lsd-genai-playground-sa`, `fsGroup` and `runAsUser` `1001`, and the PVC mounted.
2. In the helper, back up with the SQLite backup API to `kvstore.db.bak-<UTC time>` on the PVC and check its `integrity_check`. Never copy a live database.
3. In a `BEGIN IMMEDIATE` transaction, check that the record in table `kvstore` holds the value from the error, delete that one key (`registry:distributions:registry:v10::model:<provider>/<model>`) and commit.
4. Delete the helper pod, then delete the failing pod. Repeat if the new pod names another record.
5. Check that the rollout finishes, the pod has no restarts and `GET /v1/responses` on port 8321 returns the expected history.

A request sent directly to the pod returns `401` from the model: the dashboard supplies the MaaS key per request. Check chat from the playground.

## Gen AI Playground Rollout Stuck On A Multi-Attach Error

**Affected stage:** Stage 040

**Symptom:** after an OpenShift AI update (the `rhods-operator` Subscription approves z-streams automatically) or another change to the playground's pod template, a new `lsd-genai-playground` pod stays `ContainerCreating` while the previous pod keeps serving. Its events show `FailedAttachVolume` with `Multi-Attach error` for the volume of `genai-playground-state`.

**Likely cause:** the OGX operator rolls out the playground Deployment with `RollingUpdate`, and the retained PVC is ReadWriteOnce. A new pod scheduled on another node cannot attach the volume, and the Deployment keeps the old pod until the new one is ready. Deleting only the old pod does not help: its ReplicaSet recreates it, and the replacement can take the volume first.

**Diagnose:**

```bash
oc get pods -n demo-sandbox -o wide | grep lsd-genai-playground
oc get events -n demo-sandbox --field-selector reason=FailedAttachVolume
```

**Recover:** scale the Deployment to zero. The OGX operator sets it back to one replica within seconds, and once both pods are gone only the new revision starts. The playground is down for about a minute; the state on the PVC is kept.

```bash
oc scale deploy lsd-genai-playground -n demo-sandbox --replicas=0
oc get deploy lsd-genai-playground -n demo-sandbox -o jsonpath='{.status.updatedReplicas}/{.status.availableReplicas}{"\n"}'
```

## Gen AI Playground Lists A Model Twice

**Affected stage:** Stage 040

**Symptom:** after the playground is reconfigured, the model dropdown shows one model under two provider numbers, such as `maas-vllm-inference-2/claude-sonnet-5-5` and `maas-vllm-inference-3/claude-sonnet-5-5`.

**Likely cause:** reconfiguring can renumber the `maas-vllm-inference-<n>` providers. The earlier registrations stay in the retained `kvstore.db` under the old numbers, so OGX lists both. `playground-state-attacher` clears them about two minutes after a save with tracing on, when it mounts the PVC and restarts the pod. Duplicates that last longer mean the prune did not run: check `oc logs -n demo-sandbox deploy/lsd-genai-playground | grep prune:` and the attacher log.

**Diagnose:** compare the entries in the generated configuration with the listed models. Any listed model the configuration does not declare is stale.

```bash
oc get configmap llama-stack-config -n demo-sandbox -o yaml | grep -E 'provider_id: (maas|endpoint)|model_id:'
oc exec -n demo-sandbox deploy/lsd-genai-playground -- curl -s http://localhost:8321/v1/models | jq -r '.data[].id'
```

**Recover:** follow the steps in [Gen AI Playground Pod Crash-Loops After It Is Reconfigured](#gen-ai-playground-pod-crash-loops-after-it-is-reconfigured) for each stale key. Then restart the serving pod with `oc rollout restart deployment/lsd-genai-playground -n demo-sandbox`.

## Gen AI Playground Tracing Writes Nothing

**Affected stage:** Stage 040

**Symptom:** the playground was configured with **Enable tracing** on, but new chats add no `gen-ai-bff` trace to experiment `Default`, and the playground log repeats `Failed to export span batch` with `Invalid URL '/v1/traces'`.

**Likely cause:** the `gen-ai-ui` backend sets up its trace collector manager once, when it starts, and does not retry. If its MLflow lookup times out, for example just after the lab resumes, it logs a warning and leaves tracing management off until the next restart. Playgrounds configured in that window get an empty OTLP endpoint and no `gen-ai-trace-collector`. Later `OTel config manager initialized` lines come from other requests and do not show that the manager recovered.

**Diagnose:**

```bash
oc get deployment lsd-genai-playground -n demo-sandbox -o json | \
  jq '.spec.template.spec.containers[0].env[] | select(.name=="OTEL_EXPORTER_OTLP_ENDPOINT")'
oc get opentelemetrycollectors -n redhat-ods-monitoring
oc logs deployment/gen-ai-ui -c gen-ai-ui -n redhat-ods-applications | grep 'trace route management disabled'
```

**Recover:**

1. Restart the backend with `oc rollout restart deployment/gen-ai-ui -n redhat-ods-applications` and check that its startup log has no `trace route management disabled` line.
2. In the playground configuration, turn **Enable tracing** on and select **Configure**. This recreates the playground, keeps the retained history and creates the collector. Keep the same model selection to avoid the two problems above.
3. Send one chat and check that a `gen-ai-bff` trace appears in `Default`.

The configuration form always opens with **Enable tracing** off, even while tracing is on, so it does not show the current state. Saving the form with the switch off turns tracing off. Check the deployment's OTLP endpoint for the real state.

Each recreate writes a burst of startup traces to `Default`: about 345 in the first two minutes on 2026-11-02, before chats began. The playground quality scorer grades only `gen-ai-bff` traces, so the burst does not affect quality results.

## AI Asset Endpoints MaaS API Key Dialog Shows An Empty Key

**Affected stage:** Stage 040

**Likely cause:** The Gen AI AI asset endpoints modal expects the generated credential in the response shape used by its current browser bundle. If the browser is still running an older cached bundle after the dashboard rolled, MaaS can still create a real API key while the modal displays an empty input.

**Diagnose:**

```bash
oc logs deployment/maas-api -n redhat-ai-gateway-infra --tail=100 | \
  grep -E 'Created API key|/v1/api-keys'

oc get maastenantconfig default-tenant -n models-as-a-service \
  -o jsonpath='{.spec.apiKeys.maxExpirationDays}{"\n"}'
```

The logs must show successful key creation, but must not print full API keys. Only prefixes, field names, and key lengths are acceptable in troubleshooting output.

**Recover:**

- Re-sync Stage 040 so the product MaaS API route and `Tenant` configuration are current.
- Hard-refresh the OpenShift AI browser tab so the browser uses the dashboard bundle that matches the live Gen AI backend.
- Generate a new one-time key.

```bash
scripts/stage-apps.sh sync 040 --app 040-maas-platform --resync
./stages/040-governed-models-as-a-service/validate.sh
```

## GuideLLM Load Test Does Not Run

**Where it appears:** Stage 050 (GuideLLM through EvalHub)

**Likely cause:** The Stage 040 wrapper `run-guidellm-load-test.sh` was removed. Latency and throughput runs now go through the EvalHub `guidellm` provider in the Evaluated Models tenant. A run without `max_seconds` or `max_requests` runs unbounded, the evaluation key Secret is missing, or the target model is stopped.

**Check:**

```bash
oc get secret evalhub-model-auth-maas -n evaluated-models
oc get llminferenceservice -n internal-models
```

**Recover:** Start the model if it is parked: `oc annotate llminferenceservice NAME -n internal-models serving.kserve.io/stop-` (or **Start** in the dashboard). Submit a bounded run from **Develop & train → Evaluations** (or the EvalHub REST API) with the `guidellm` provider and a benchmark bounded by `max_seconds` or `max_requests`, or run the qualification pipeline with only the latency and throughput steps. The parameters are in the Stage 050 README provider table.

**Related docs:** [Stage 050 README](../stages/050-model-evaluation/README.md), [operations: Stage 050 governed evaluations](OPERATIONS.md#stage-050-governed-evaluations-2026-10-09)

## MaaS Gateway Approaches Its Memory Limit

**Affected stage:** Stage 040; long-running migration workers may see delayed or
failed requests even when the model and authentication service are ready.

Check the gateway proxy's current memory, last termination reason and restart
count before assigning the failure to the model. The resource configuration is
`gitops/stages/040-governed-models-as-a-service/040-gateway-governance/gateway/configmap-maas-gateway-resources.yaml`.
Stage 040 validation reads back the generated Deployment's 1 GiB reservation and
2 GiB limit. A successful sync is resource headroom, not proof of a memory-leak fix.
If memory continues to grow, retain the resource time series and gateway/control-plane
logs for diagnosis; do not rely on a periodic restart to certify the next run.
See [Stage 040 operations](OPERATIONS.md) for the GitOps rollout and rollback.

## MaaS Gateway Is Not Reachable

**Affected stage:** Stage 040

**Likely cause:** Gateway hostname or HTTPS listener not patched, route not admitted, or gateway policy not ready.

**Diagnose:**

```bash
oc get gateway maas-default-gateway -n openshift-ingress -o yaml
oc get httproute -A | grep -i maas
oc get authpolicy,tokenratelimitpolicy -A
```

**Recover:**

- Confirm that Application `040-gateway-governance` is Synced and Healthy (`scripts/stage-apps.sh status 040`). No job patches the Gateway: Stage 040 has no PostSync hook.
- Confirm the Gateway has an HTTPS listener with the expected cluster domain.
- The listener hostnames are a Kustomize patch that `stages/040-governed-models-as-a-service/deploy.sh` writes on that Application from the cluster's ingress domain. If they are missing or wrong, run that `deploy.sh` again; a sync alone only applies the patch the Application already carries.

## Red Hat Developer Lightspeed for MTA Cannot Call MaaS

**Affected stage:** Stage 070 component `070-mta` (the MTA LLM proxy, which Stage 130 uses). Stage 140 workspaces call MaaS directly: see the "Failed To Establish Connection To The Model" entry.

**Likely cause:** Secret `kai-api-keys` is missing or its MaaS API key is invalid, the base URL on the `Tackle` resource does not point at the MaaS gateway, or `llm-proxy` did not restart after the Secret changed.

**Diagnose:**

```bash
# The Secret holds OPENAI_API_KEY and MAAS_KEY_ID. List the key names; never print the values.
oc get secret kai-api-keys -n openshift-mta -o json | jq '.data | keys'
# The base URL is not in the Secret: the hook writes it to the Tackle resource and to the Hub Gateway.
oc get tackle mta -n openshift-mta -o jsonpath='{.spec.kai_llm_baseurl}{"\n"}'
oc get gateways.konveyor.io maas-qwen -n openshift-mta -o jsonpath='{.spec.endpoint}{"\n"}'
oc get deployment llm-proxy -n openshift-mta -o yaml
oc logs deployment/llm-proxy -n openshift-mta --tail=100
```

**Recover:**

- Sync component `070-mta` (`scripts/stage-apps.sh sync 070 --app 070-mta --resync`). Its Sync hook Job `configure-mta-ai` reuses or mints the MaaS key, writes `kai-api-keys`, and patches `kai_llm_baseurl` on the `Tackle` resource and the endpoint of the Hub Gateway `maas-qwen`. The Job does not restart `llm-proxy`.
- Confirm `stages/070-advanced-app-platform/validate.sh` passes its steps "MTA 8.3 native Agents" and "MTA Developer Lightspeed proxy" (credential provisioned, Gateway bound to `kai-api-keys`, `llm-proxy` ready).

This runbook was corrected from Git only (names and commands). Whether `llm-proxy` picks up a rotated key without a restart is not verified on a cluster.

## MTA OpenShift Login Does Not Appear

**Affected stage:** Stage 070 component `070-mta` (the Hub sign-in, which Stage 130 uses)

**Likely cause:** The `IdentityProvider` `platform-sso` is missing or names the wrong issuer, the Keycloak client `mta-hub` in realm `platform` or its Secret `mta-idp-client-secret` is missing, or the MTA Route was not available when the Sync hook Job `job-configure-mta-platform-sso` ran. Git has no `OAuthClient` for MTA.

**Diagnose:**

```bash
oc get identityprovider platform-sso -n openshift-mta -o jsonpath='{.spec.issuer}{"\n"}'
oc get secret mta-idp-client-secret -n openshift-mta -o jsonpath='{.metadata.name}{"\n"}'
oc get route mta -n openshift-mta
# The hook Job is deleted when it succeeds, so its log exists only while it runs or after a failure.
oc logs job/job-configure-mta-platform-sso -n openshift-mta --tail=200
```

**Recover:**

- Sync component `070-mta` (`scripts/stage-apps.sh sync 070 --app 070-mta --resync`) so the hook Job runs again.
- Confirm the MTA Route exists before the hook Job runs.
- Run `stages/130-ai-autonomous-migration/validate.sh`: it checks that `IdentityProvider` `platform-sso` exists and that its issuer is the `platform` realm.

This runbook was corrected from Git only (names and commands). The symptom and the recovery are not re-verified on a cluster.

## Red Hat Developer Hub OIDC Sign-In Fails With 504 Gateway Timeout

**Affected stage:** Stage 070

**Symptom:** The RHDH sign-in popup fails with `OPError: expected 200 OK, got: 504 Gateway Timeout` and `/api/auth/oidc/start` returns 500, while Keycloak itself is healthy — the OIDC discovery URL answers 200 from outside the cluster and even from a fresh process inside the RHDH pod.

**Likely cause:** The cluster was suspended and resumed (sandbox stop/start) and Keycloak restarted while the long-running RHDH backend process kept stale connection state toward the router. Every OIDC issuer discovery from the live process then gets 504 from the router, while fresh connections succeed. Observed live 2026-07-13 after a 06:16 UTC cluster resume; RHDH configuration, secrets, and the Keycloak client were all correct.

**Diagnose:**

```bash
# 1. Keycloak discovery healthy from outside? (expect 200)
curl -sk -o /dev/null -w "%{http_code}\n" \
  "https://$(oc get route keycloak -n keycloak -o jsonpath='{.spec.host}')/realms/platform/.well-known/openid-configuration"

# 2. RHDH backend still failing on every sign-in attempt?
oc logs deployment/backstage-developer-hub -n rhdh --tail=200 | grep -i "OPError\|504"

# 3. Did Keycloak restart more recently than RHDH?
oc get pods -n keycloak -o custom-columns=NAME:.metadata.name,STARTED:.status.startTime
oc get pods -n rhdh
```

If check 1 returns 200 while check 2 shows fresh `Issuer.discover` 504 errors, the fault is stale state inside the running RHDH process, not the configuration — do not rotate secrets or re-run the configure hook.

**Recover:**

```bash
oc rollout restart deployment/backstage-developer-hub -n rhdh
oc rollout status deployment/backstage-developer-hub -n rhdh --timeout=600s
```

Then retry sign-in; `/api/auth/oidc/start` should answer 302 (redirect to Keycloak). Expect this after any overnight cluster suspend — bounce RHDH as part of demo-day preparation after a cluster resume.

## Developer Hub Topology/CI/Kubernetes Tabs Show "Problem Retrieving Kubernetes Objects"

**Affected stage:** Stage 070

**Symptom:** The Kubernetes-backed entity tabs show a warning banner; expanding it reveals `FETCH_ERROR ... reason: self-signed certificate in certificate chain` for every object query, while cluster discovery (the cluster dropdown) works and the Argo CD card is fine.

**Likely cause:** RHDH bootstraps `global-agent` (proxy support), which by default (`GLOBAL_AGENT_FORCE_GLOBAL_AGENT=true`) routes every https request through its own agent and **discards the kubernetes plugin's per-request agent** — so neither `skipTLSVerify: true` nor `caFile`/`caData` in the cluster config ever reach the TLS handshake. Reproduced both ways in-pod 2026-07-13: the identical fetch succeeds without global-agent, fails with it, and succeeds again once the cluster CA is in Node's trust store. This is why an upstream ocp-app-platform-demo developer-hub config sample resorted to pod-wide `NODE_TLS_REJECT_UNAUTHORIZED=0` — avoid that; it disables TLS validation for ALL RHDH egress.

**Recover:** add the cluster CA to Node's trust store. Two pieces are needed because the RHDH operator sets `automountServiceAccountToken: false` (the usual `/var/run/secrets/.../ca.crt` path does not exist in the pod):

```yaml
# backstage.yaml (CR): mount the namespace kube-root-ca.crt ConfigMap
extraFiles:
  configMaps:
    - name: kube-root-ca.crt
      mountPath: /opt/app-root/src/k8s-ca

# backstage.yaml (CR): trust it process-wide (adds trust; nothing disabled)
extraEnvs:
  envs:
    - name: NODE_EXTRA_CA_CERTS
      value: /opt/app-root/src/k8s-ca/ca.crt

# app-config kubernetes cluster entry (correct per docs; kept although
# global-agent bypasses it — harmless once NODE_EXTRA_CA_CERTS is set)
caFile: /opt/app-root/src/k8s-ca/ca.crt
```

Diagnose the underlying access independently of the plugin with:

```bash
oc auth can-i list pods --as=system:serviceaccount:rhdh:rhdh-kubernetes-reader -A
oc exec deployment/backstage-developer-hub -n rhdh -c backstage-backend -- \
  sh -c 'echo ${RHDH_KUBERNETES_SA_TOKEN:+token-present}'
```

## Red Hat Developer Hub Catalog Does Not Load Coolstore

**Affected stage:** Stage 070

**Likely cause:** RHDH backend is not allowed to read the raw GitHub catalog URL, the catalog location is not reachable, or `RHDH_CATALOG_URL` does not match the GitOps revision deployed by Argo CD.

**Diagnose:**

```bash
oc logs deployment/backstage-developer-hub -n rhdh --tail=200 | grep -i catalog
oc get configmap app-config-rhdh -n rhdh -o yaml
oc get secret rhdh-secrets -n rhdh -o jsonpath='{.data.RHDH_CATALOG_URL}' | base64 -d; echo
oc get applications.argoproj.io 070-rhdh -n openshift-gitops \
  -o jsonpath='{.spec.source.repoURL}{" "}{.spec.source.targetRevision}{"\n"}'
```

Look for errors like:

```text
is not allowed. You may need to configure an integration for the target host, or add it to backend.reading.allow
```

**Recover:**

- Add a narrow `backend.reading.allow` entry or configure the GitHub integration.
- Re-sync Stage 070 so the configure hook derives `RHDH_CATALOG_URL` from the live Argo CD Application source.
- Confirm the Stage 070 hook ServiceAccount can `get` `applications.argoproj.io` in `openshift-gitops`.
- Restart the RHDH deployment.
- Re-run Stage 070 validation after adding catalog checks.

## RHDH Template Entity Returns 200 Then 404 After a Catalog Re-stamp

**Affected stage:** Stage 070 / 080 (golden-path templates)

**Symptom:** `template:default/app-migration` flaps 200/404 after a push. RHDH logs `conflicting entityRef`. More than one Location is registered for the same template.

**Likely cause:** Location `spec.target` was a GitHub blob URL pinned at the catalog SHA. Each re-stamp minted a new Location while the previous SHA URL stayed in Backstage `locations`. A portal restart hid it; the next push brought it back.

**Diagnose:**

```bash
oc get configmap catalog-runtime-rhdh -n rhdh -o jsonpath='{.data.all\.yaml}' \
  | grep -E 'templates/(app-migration|agentic-quarkus-scaffold)/template.yaml'
oc logs deployment/backstage-developer-hub -n rhdh --tail=200 | grep -i 'conflicting entityRef'
oc exec -n rhdh backstage-psql-developer-hub-0 -- psql -d backstage_plugin_catalog -c \
  "select id, target from locations where target like '%/templates/%/template.yaml';"
```

Since B2 (2026-09-24) the runtime catalog pins template Location targets to the one revision its bundle was verified at, the same revision as every other catalog link, so the template and its skeleton are the bundled ones. `generate-rhdh-catalog` then deletes the template Locations of every OTHER revision, which keeps exactly one Location per template. Before B2, targets used the branch, and SHA-pinned rows accumulated because nothing pruned them.

**Recover:**

- Re-run `job-generate-rhdh-catalog` (full Argo sync or wait for `refresh-rhdh-catalog`). Do not restart RHDH as the fix.
- Confirm Stage 070/080 validation. Only the published revision's Location rows remain, and `catalog-runtime-rhdh` carries `rhoai3.redhat.com/catalog-revision` and `rhoai3.redhat.com/catalog-bundle`.

**Related:** `gitops/stages/070-advanced-app-platform/070-rhdh/catalog/all.yaml`, `jobs/catalog/generate.sh`, `jobs/catalog/render_catalog.py`

## RHDH Catalog Generator Refuses `FACTORY_BUNDLE_MISMATCH`

**Affected stage:** Stage 070 (runtime catalog)

**Symptom:** The `job-generate-rhdh-catalog` or `refresh-rhdh-catalog` log ends with `REFUSE FACTORY_BUNDLE_MISMATCH: bundle <id>, revision <sha>: <file> at <sha> is not the bundled file`. The runtime catalog is unchanged.

If the refresh CronJob fails before the GitLab mirror contains the sync revision,
its degraded health can prevent Argo reaching later setup waves. The refresh runs
at wave 19, after mirror bootstrap (14), initial catalog (17), and portal login
configuration (18). Preserve the failed evidence and apply the corrected ordering
through a full native sync; do not relax bundle verification or mark health green.
See [Argo sync waves](https://argo-cd.readthedocs.io/en/stable/user-guide/sync-waves/).

An existing recurring job can also fire while a new platform transaction is
running. It defers without publishing during that transaction; the mandatory
wave-17 Sync hook still validates the new mirror, bundle and revision. After the
operation settles, a refresh again verifies normally and refuses genuine skew.
This avoids charging transient pre-bootstrap refreshes as installation failures.

**Likely cause:** The generator, the catalog and every template file are one `rhdh-catalog-bundle` ConfigMap (kustomize `configMapGenerator`, content-hashed name). The generator publishes only when every bundled file is byte-identical at the revision Argo CD synced. A mismatch means the synced revision and the applied bundle disagree. For example, Argo reports a sync revision whose manifests were not yet applied, or someone edited the bundle ConfigMap by hand.

**Recover:**

- Hard-refresh and sync Stage 070 so the bundle and `operationState.syncResult.revision` come from the same commit. The next `refresh-rhdh-catalog` run publishes.
- `CATALOG_RENDER` refusals name the invalid value (for example a MaaS gateway host that is not an RFC 1123 host). Fix that source object. The last good catalog stays in place until then.

## Migration Workspace Creation Fails With `FACTORY_MAAS_ROUTE_MISSING`

**Affected stage:** Stage 070 / 080 (app-migration template)

**Symptom:** The app-migration scaffolder run fails at "MaaS route present (this step runs only to refuse with FACTORY_MAAS_ROUTE_MISSING)". Nothing is published.

**Likely cause:** The platform entity `component:default/coolstore-inventory-service` is missing `rhoai3.redhat.com/maas-host` or `rhoai3.redhat.com/maas-internal-ip`, or still carries a placeholder. The runtime catalog was not regenerated after the MaaS gateway existed.

**Recover:** Run the catalog generator (see above), confirm both annotations hold a host and an IPv4 address, then create the run again. A workspace is never created without the route. At every start and continuation, the workspace's own `planner.maas_route` gate refuses `STARTUP_MAAS_ROUTE` if the pod still resolves the gateway publicly.

## Migration Workspace Fails With `serviceaccount "<name>-worker" not found`

**Affected stage:** Stage 070 (app-migration template) / Stage 130

**Symptom:** The first start of a new migration workspace ends `Failed` with `Error creating DevWorkspace deployment: Detected unrecoverable deployment condition: FailedCreate pods ... error looking up service account wksp-ai-developer/<name>-worker`.

**Likely cause:** The workspace was started before the platform provisioned the run. The devfile runs the pod as `<name>-worker`, which the `project-provisioner` CronJob in `app-platform-build` creates only after the `project-<name>` Argo CD Application is Synced and Healthy. That CronJob runs every two minutes and logs `Enrollment pending: ... NATIVE_OPERATION_PENDING` until then, so provisioning takes two to four minutes after the template finishes. The DevWorkspace Operator treats a pod-create failure as unrecoverable and does not retry on its own.

**Diagnose:**

```bash
oc logs -n app-platform-build "$(oc get jobs -n app-platform-build -o name --sort-by=.metadata.creationTimestamp | grep project-provisioner | tail -1)"
oc get sa <name>-worker -n wksp-ai-developer
```

**Recover:** Wait for `Enrollment complete: <name>` and the ServiceAccount, then press **Restart** on the workspace page. Nothing needs to be recreated.

## Red Hat Developer Hub Is Healthy But Stage 070 Is OutOfSync

**Affected stage:** Stage 070

**Likely cause:** Operator-defaulted fields differ from Git, or PostSync jobs patched dynamic fields.

**Diagnose:**

```bash
oc get applications.argoproj.io 070-rhdh -n openshift-gitops -o json \
  | jq -r '.status.resources[]? | select(.status != "Synced") | [.kind,.namespace,.name,.status,.message] | @tsv'

oc get backstage developer-hub -n rhdh -o yaml
```

**Recover:**

- Make Git match stable operator defaults where possible.
- Add narrow `ignoreDifferences` only for dynamic cluster-specific values.
- Avoid ignoring the full Backstage spec.

## Factory workspace FailedMount while coolstore-inventory-service is Running

**Affected stage:** Stages 120 and 130 (RHDH factory DevWorkspaces)

**Symptom:** The factory workspace stays `Failed` / `Starting`. Events show `FailedMount` or a multi-attach error on `claim-devworkspace`. The Stage 070 `coolstore-inventory-service` seat is `Running` in the same persona namespace.

**Likely cause:** CheCluster `pvcStrategy: per-user` uses a single RWO PVC per namespace. A second workspace that inherits that default cannot attach the claim while the first is running. Factory destfiles must set `controller.devfile.io/storage-type: per-workspace`.

**Diagnose:**

```bash
oc get checluster devspaces -n openshift-devspaces \
  -o jsonpath='{.spec.devEnvironments.storage.pvcStrategy}{"\n"}'
oc get pvc -n wksp-ai-developer
oc get devworkspace -n wksp-ai-developer
oc describe devworkspace <factory-workspace> -n wksp-ai-developer | tail -40
```

**Recover:**

- Confirm the stamped repo `devfile.yaml` (GitOps skeleton, applied with `replace: true` at scaffold time) includes `controller.devfile.io/storage-type: per-workspace`. A destfile already published without that attribute needs a new scaffold or a destfile push plus a new factory start.
- Do not delete `claim-devworkspace` while `coolstore-inventory-service` still needs it.
- CheCluster `maxNumberOfRunningWorkspacesPerUser: 2` only allows the second seat; it does not change PVC access mode.

## Factory Creates A Suffixed Duplicate Workspace

**Measured on Dev Spaces 3.30.1, 2026-09-24:** v11 workspace creation at
07:44:54 UTC was interrupted by a Dashboard reload after the DevWorkspace
POST succeeded but before the editor DevWorkspaceTemplate POST. A second
creation at 07:45:00 produced `spring-petclinic-rest-legacy-v11-mdmn`.
The first workspace subsequently failed with `plugin for component editor
not found`; the second had its editor and reached Running. The logs establish
the reload boundary, not which browser action initiated it.

There are two defects involved. Dashboard creates the workspace and editor
in separate client-driven requests, leaving a partial workspace on interruption.
Its existing-workspace check compares the factory's requested revision with
the first project's `checkoutFrom.revision`. Our bare repository link supplied
no revision while the devfile selected `main`. The installed client therefore
missed the original workspace and allowed a suffixed one. A regression using
the exact installed client code reproduced the miss and the explicit-revision
match. The measurement is in Git history.

**Prevention:** factory links explicitly request `revision=main` and
`existing=<project>`. The `migration-workspace-run-name` admission policy
rejects CREATE when a declared `MIGRATION_RUN_NAME` differs from the workspace
name, so a retry or concurrent launcher cannot create a suffixed copy sharing
the migration run's database and worker identity. The policy preserves
UPDATE/start/stop of old workspaces. It is an accidental-duplicate guard for
the migration devfile contract, not an authorization boundary against a user
deliberately removing that declaration.

**Recovery:** preserve workspace status and Dashboard request timing first.
Inspect `spec.contributions` and confirm each referenced editor template
exists. Do not press **Create a new workspace** to recover a partial one.
Recover its editor through the supported Dev Spaces flow, or remove only a
confirmed unused partial workspace and recreate the canonical name. Do not
delete run Secrets, database, repository, or another workspace's storage.
Already-running suffixed workspaces require a deliberate run-identity check
before migration dispatch; changing their display name does not change the
Kubernetes identity. The separate-request interruption remains an upstream
Dashboard limitation; this fix prevents it from producing a second run seat.

Validation: check the installed policy with a server dry run of a workspace
creation request (`oc create --dry-run=server`); the former checker
`check-workspace-creation.py` is in git history at `82092e01`. Roll back the two policy manifests
and their Kustomize entries through GitOps if creation is unexpectedly blocked;
that removes duplicate protection without changing existing workspaces.

## Migration Workspace Reaches MaaS Over The Public Load Balancer

**Symptom:** inside a migration workspace, `getent hosts maas.apps.<domain>`
prints public addresses instead of `172.30.250.250`; long tool calls stall and
reconnect; `stages/130-ai-autonomous-migration/validate.sh --run` fails with "the workspace is on the public ELB
path".

**Cause (fixed 2026-09-24):** from v7 to v12 the in-cluster route was a manual
Operator step after creation, because
templating it from a URL had once produced an invalid hostAlias. v12 was created
and preflighted without it. The factory now stamps the hostAlias at creation
from two values the catalog generator reads from the Gateway and
`maas-gateway-internal` Service and validates, and the preflight refuses a
workspace without it.

**Fix:** check that the live catalog carries `rhoai3.redhat.com/maas-host` and
`rhoai3.redhat.com/maas-internal-ip` on `coolstore-inventory-service` (the
`refresh-rhdh-catalog` CronJob republishes within five minutes of a platform
change; a generator failure naming the MaaS route means Stage 040's Gateway or
internal Service is missing). For a stale workspace, preserve its work and run evidence, refresh the routing inputs, and create a new workspace through the current template. Never template the host from a URL.

## Migration Autostart Refuses With RUN_DECLARATION_*

**Symptom:** a new migration workspace starts, but `.hermes/AUTOSTART-STATUS`
records `"state": "failed"` with a `RUN_DECLARATION_<CODE>` reason and no M1
card exists. `stages/130-ai-autonomous-migration/validate.sh --run` fails with the same code.

**Cause:** until 2026-09-24 the golden carried `run-budget.json` and
`run-configuration.json` naming run v11, and the factory copied them into every
destination. The golden now carries only shared defaults (`run-defaults.json`);
the factory writes the run's own `run-budget.json` into the initial commit.
The code names which half is missing or wrong:

| Code | Meaning | Action |
|------|---------|--------|
| `MISSING` | no `run-budget.json` | the template predates the change, or golden and template are out of step: recreate from the template |
| `DEFAULTS_MISSING` | no `run-defaults.json` | the golden predates the change: publish the golden, then recreate |
| `STALE` | a v1 (v11-era) declaration, or `run-configuration.json` beside a v2 one | an earlier golden was fetched: publish the current golden, then recreate |
| `FOREIGN` | declaration names another run than `migration.yaml` / `MIGRATION_RUN_NAME` | recreate; never copy another run's declaration |
| `NOT_INITIAL` / `ALTERED` | added or changed after the initial commit, or the history does not begin at the platform's scaffolding commit | restore the file from the initial commit (`git checkout <root> -- run-budget.json run-defaults.json`); a changed budget is an assisted continuation, recorded, never a renewal |
| `UNVERIFIABLE` | shallow clone, several roots, or no git | `git fetch --unshallow`, or recreate |
| `INVALID` | unreadable, unrendered template markup, or missing provenance | recreate from the template |

Do not hand-write a declaration or edit the golden per run: a recreated run is
the only way to get a declaration made at the run's own initial commit. The
explicit **Auto-start migration** off switch still skips autostart without
checking. Diagnose from the workspace with
`PYTHONPATH=/projects/modernized/.hermes/lib python3 -m planner.run_declaration --root /projects/modernized`.

## Migration Cards Blocked With MIGRATION_* Or A Run Ended With RUN_TOKEN_BUDGET_EXHAUSTED

**Affected stage:** Stage 130

**Symptom:** every running or ready card is blocked with a reason that starts
with `MIGRATION_TOKEN_BUDGET_EXHAUSTED` or `MIGRATION_NO_ACCEPTED_CHECKPOINT`;
or one worker run ended `timed_out` (or `gave_up`) with
`RUN_TOKEN_BUDGET_EXHAUSTED: <used> of <limit> input tokens`.

**Cause:** an in-workspace stop fired (`.hermes/kernel/run_budget.py`, see the
Stage 130 README, "In-workspace stops"). The per-run stop is a timed-out
attempt: the dispatcher retries the card or gives up under the card's
`max_retries`, exactly as after an exhausted iteration budget. A migration
stop is recorded in `/projects/.platform/run-control-state/run-stops.jsonl`
and held on every dispatcher tick until it is lifted.

**Diagnose:**

```bash
cat /projects/.platform/run-control-state/run-stops.jsonl
hermes kanban runs <task-id>          # the run's error names the stop and the counts
```

**Recover:** a lift is an assisted continuation. Record it, then unblock the
cards natively:

```bash
/opt/hermes-venv/bin/python /projects/.platform/hermes/agent-hooks/run_budget.py lift \
  --stops /projects/.platform/run-control-state/run-stops.jsonl \
  --code MIGRATION_NO_ACCEPTED_CHECKPOINT --by <operator> --note "<why>"
hermes kanban unblock <task-id>
```

A lifted token stop does not fire again in that run. The stall stop re-arms and
measures from the lift.

## Red Hat OpenShift Dev Spaces Workspace Does Not Start

**Affected stage:** Stage 070

**Likely cause:** DevWorkspace operator issue, image pull problem, insufficient workspace resources, or postStart command failure.

**Diagnose:**

```bash
oc get devworkspace -A
oc get pods -n wksp-ai-developer
oc describe devworkspace coolstore-inventory-service -n wksp-ai-developer
oc logs -n wksp-ai-developer <workspace-pod> -c tooling-container --tail=100
```

**Recover:**

- Restart the workspace from the Red Hat OpenShift Dev Spaces dashboard.
- Confirm resource requests/limits are sufficient.
- Re-run Stage 070 validation.

## Stage 130 dest postStart fails on dest-profile Portal `auth.json`

**Affected stage:** Stage 130 factory workspace (`app-migration` destfile, `development-tooling`)

**Symptom:** DevWorkspace Failed. `Error creating DevWorkspace deployment: Container development-tooling has state [postStart hook] Commands failed (Kubelet reported exit code 1)`. `/projects/.platform/poststart.log` ends with `ERROR: auth.json under dest profile implementer; refuse Portal leftover.` (or `reviewer`).

**Likely cause:** Hermes `profile create` writes `auth.json` into each dest profile home. dest-init used to fail-close on that file after a successful first seat, so a later restart (cluster resume, Dev Spaces Restart) never became Ready. Secrets stay in Managed Scope; the file is Portal onboarding residue, not a dest credential.

**Diagnose:**

```bash
NS=wksp-ai-developer
oc get dw spring-petclinic-rest-legacy-v8 -n "$NS" -o jsonpath='{.status.phase}{"\n"}{.status.message}{"\n"}'
# After the pod is gone, the per-workspace PVC still holds the log:
# storage-workspace<devworkspace-id> → /projects/.platform/poststart.log
```

**Recover:**

- Confirm live `devspace-ai-tools-init` **removes** dest-profile `auth.json` / `auth.lock` instead of `return 1`. Sync Stage 070 if the ConfigMap still prints `refuse Portal leftover`.
- Restart the factory workspace (`spec.started: true`). Do not dest-complete, remint, or dest-sync as part of this recovery. Do not dest-read profile `.env`.

## Stage 130 dest postStart fails on MaaS Secret poll or dest-init mvn SSL

**Affected stage:** Stage 130 factory workspace (`app-migration` destfile, `development-tooling`)

**Symptom:** DevWorkspace Failed. `Error creating DevWorkspace deployment: Container development-tooling has state [postStart hook] Commands failed (Kubelet reported exit code 1)`. `/projects/.platform/poststart.log` ends with one of:

- `ERROR: MaaS API key Secret is not ready; dest-init fail-closed.` after `curl: (28)` to `172.30.0.1:443`
- `ERROR: dest-init mvn test rc=1` with `java.security.NoSuchAlgorithmException` / `SSLContextImpl$DefaultSSLContext` while transferring from Maven Central

**Likely cause:** Two first-start races, not a missing MaaS key.

- `workspace-maas-credentials` already injects `MAAS_API_KEY` and `MAAS_API_BASE_URL`. dest-init still used to poll `maas-devspace-api-keys` through the kube API, which workspace pods could not reach while a workspace egress policy was in place (removed 2026-12-22). An empty `MAAS_BASE_URL` then fail-closed.
- dest-init W1 mvn smoke uses a **fresh** tree under `/tmp/dest-init-mvn-smoke-*`, so a new PVC must download from Maven Central. A PEM `javax.net.ssl.trustStore` (OpenShift service-ca) or `update-ca-trust` rewriting `/etc/pki/java/cacerts` during the first seconds makes SunJSSE fail to construct `DefaultSSLContext`. A later start on the same PVC can succeed once the JKS is stable and `~/.m2` is populated.

**Diagnose:**

```bash
NS=wksp-ai-developer
DW=spring-petclinic-rest-legacy-v9
oc get dw "$DW" -n "$NS" -o jsonpath='{.status.phase}{"\n"}{.status.message}{"\n"}'
# After the pod is gone, the per-workspace PVC still holds the log:
# storage-workspace<devworkspaceId> → /projects/.platform/poststart.log
```

**Recover:**

- Confirm live `devspace-ai-tools-init` derives `MAAS_BASE_URL` from `MAAS_API_BASE_URL` when the kube API poll is empty, points the mvn smoke JVM at the UBI JKS, and treats a python `SystemExit` from that smoke as `ensure_hermes` failure. Do not patch the MaaS hostAlias while postStart is running (DWO treats `FailedPostStartHook` as unrecoverable).
- Delete any RWO debug pod on `storage-workspace<id>` before starting the workspace.
- Restart the factory workspace (`spec.started: true`). Do not dest-complete, remint, or dest-sync as part of this recovery. Do not dest-read profile `.env`.
- Keep Argo CD `070-devspaces` paused until this ConfigMap is committed and pushed; restoring auto-sync while GitHub still has the refuse/`secret_value`-only copy puts the failing script back.

## Stage 130 dest postStart fails EX-3 write-set hook missing

**Affected stage:** Stage 130 measurement dest on `harness-v2`

**Symptom:** DevWorkspace Failed. `Error creating DevWorkspace deployment: Container development-tooling has state [postStart hook] Commands failed (Kubelet reported exit code 1)`. `/projects/.platform/poststart.log` ends with `ERROR: EX-3 write-set hook missing: .../enforce-authority-boundary/scripts/write-set-hook.py`.

**Likely cause:** N1 stripped the v1 `enforce-authority-boundary` skill from the v2 golden. K2 is the replacement after Gate P-kernel. Live `init-ai-tools.sh` used to `SystemExit` when copying that hook into Managed Scope, so postStart never reached dest profile seating.

**Diagnose:**

```bash
oc get dw petclinic-rest-v45-refac -n wksp-ai-developer
# PVC still holds the log after the pod is scaled to 0:
# /projects/.platform/poststart.log
```

**Recover:**

- Confirm live `devspace-ai-tools-init` no longer `raise SystemExit` on a missing EX-3 hook. Hatch is WARN + empty `pre_tool_call` only while `.hermes/kernel/pre_tool_call.sh` is absent. That file is the K2 kernel REHOST of the measured hook (not claimed control; Gate P-kernel is CLOSED — Architect `142526Z`). Do not mkdir empty `.hermes/kernel/` to satisfy the check. K1/K3/K4 Python live beside the hook; GitOps still copies only `pre_tool_call.sh` into Managed Scope. Do not dest-apply a K2 REHOST or K4 converter as if it were a new fence.
- Restart the dest workspace from Dev Spaces after that ConfigMap has synced. Do not copy the v1 skill into the v2 golden. Do not treat a successful start as dest-armed (a).

## Stage 130 dest postStart fails agent-vs-pin assert

**Affected stage:** Stage 130 measurement dest on `harness-v2`

**Symptom:** DevWorkspace Failed. postStart log contains `ERROR: overlay Hermes --version does not match .hermes/pins.json` (or `ensure_hermes` mismatch). Older dest-init copies may still print `assert-agent-pin: refusing off-pin agent` until ConfigMap uptake.

**Likely cause:** Overlay `/usr/local/bin/hermes` floated past the pin, or dest-tree `pins.json` lagged a GO-ratified pin. Runtime oracle is dest-init `hermes --version` vs `.hermes/pins.json`. Dest `.hermes/checks/` is retired. Pin move remains Operator GO.

**Diagnose:**

```bash
oc exec -n wksp-ai-developer "$POD" -c development-tooling -- hermes --version
oc exec -n wksp-ai-developer "$POD" -c development-tooling -- \
  python3 -c 'import json; p=json.load(open("/projects/modernized/.hermes/pins.json")); print(p["pins"]["hermes_agent"])'
```

Do not invoke dest `.hermes/checks/assert-agent-pin.py`; that tree is retired. Overlay pin checks run at image bake time, not from this repository.

**Recover:**

- Operator GO `E-20260823T111522Z` ratified Hermes v0.20.5 / 2026.8.19. Dest-init fail-closes unless overlay `hermes --version` matches `.hermes/pins.json`. Do not curl-install Hermes. Do not fall back to dest `.hermes/home/hermes-agent` (Architect `202501ZA` / `185531ZA` / `210214ZA`). Spec Kit is removed from Stage 130; planning is the deterministic planner under `.hermes/lib/planner/` (activation-gated via `pins.planner.activation`).
- Do not treat dest-armed (a) as MATCH until dest `pins.json` and `hermes --version` agree. Do not mkdir empty `.hermes/kernel/` to work around a pin miss. Do not restore dest `.hermes/checks/`.

## Stage 130 MTA receipt is kantra-fallback though overlay mta-cli is 8.2.1

**Affected stage:** Stage 130 factory workspace (`app-migration` destfile, `development-tooling`)

**Symptom:** `mta-cli version` in the overlay prints `version: 8.2.1` and `readlink -f $(command -v mta-cli)` is `/opt/mta-cli/mta-cli`, but `evidence/producers/mta.json` has `provenance: kantra-fallback`, `admissible: false`, `binary_realpath: /opt/kantra/kantra`, and harness admission blocks `MTA_PROVENANCE`. Analyzer stderr contains `mta-analyze-legacy: /opt/mta-cli/mta-cli present but unusable; falling through` and `kantra-assert-exec: 1 runnable files under /opt/mta-cli are not executable and could not be chmod'd (/opt/mta-cli/rulesets/go/fips/tests/data/build/build.sh)`.

**Likely cause:** dest-init `kantra-assert-exec` treated every ELF/shebang under the install prefix as an analysis helper. MTA CLI 8.2.1 ships a non-executable `#!` test fixture under `rulesets/`. Overlay trees are `chown 10001:0`, so the dest uid cannot chmod that file. `ensure_cli` then accepted community kantra. This is a checker defect, not a missing overlay binary. Do not rebake the image for this. Do not hand-edit dest `evidence/` or `.hermes/pins.json`.

**Diagnose:**

```bash
NS=wksp-ai-developer
POD=$(oc get pods -n "$NS" -l controller.devfile.io/devworkspace_name=<workspace> -o name | head -1)
oc exec -n "$NS" "$POD" -c development-tooling -- mta-cli version
oc exec -n "$NS" "$POD" -c development-tooling -- \
  /home/user/.local/bin/kantra-assert-exec /opt/mta-cli; echo ec=$?
oc exec -n "$NS" "$POD" -c development-tooling -- \
  python3 -c 'import json; d=json.load(open("/projects/modernized/evidence/producers/mta.json")); print(d["tool"]["provenance"], d["tool"]["admissible"], d["tool"]["binary_realpath"])'
```

**Recover:**

- Confirm GitOps `kantra-assert-exec` contains `RULESET_FIXTURE_SHEBANG` and Argo `070-devspaces` has synced the `devspace-ai-tools-init` ConfigMap.
- Re-run dest-init (or replace `~/.local/bin/kantra-assert-exec` from that ConfigMap) so the live helper skips `rulesets/` shebangs. Then `kantra-assert-exec /opt/mta-cli` exits 0.
- Re-run isolated `rehearse-legacy.sh` (or a new M1 on a fresh destination). Do not rewrite the failed M1 `mta.json`. Do not `hermes kanban create|link` by hand.

**Related docs:** `stages/130-ai-autonomous-migration/AGENTS.md`, `gitops/stages/070-advanced-app-platform/070-devspaces/maas-api-key-provisioning.yaml`

## Stage 130 rehearsal dies on yamlite `[id]` under UDI python3.9

**Affected stage:** Stage 130 factory workspace / `rehearse-legacy.sh`

**Symptom:** `rehearse-legacy.sh` freeze and build succeed (`outcome=success warmup=success`), then step 3 prints `planner.yamlite.YamlLiteError: line 43: unsupported YAML construct '[id]' (use block form)` from `normalize-structure.py`. Dest M1 may still complete if a worker installs PyYAML for python3.11; the harness scripts call `python3` (UDI 3.9, no PyYAML).

**Likely cause:** the app-migration skeleton stamped `acceptance.idFields: [id]`. yamlite allows empty `[]` but refused flow sequences with members. PyYAML on python3.11 is the preferred loader when importable.

**Diagnose:**

```bash
python3 -c 'from pathlib import Path; import sys; sys.path.insert(0,"/projects/modernized/.hermes/lib"); from planner.yamlite import load_yaml; print(load_yaml(Path("/projects/modernized/migration.yaml")))'
```

**Recover:**

- Confirm golden yamlite parses `idFields: [id]` and quoted `valueMap` keys (`"9966": "8080"`) via `yamlite.test.py`, and the template skeleton uses block-form `idFields`.
- Do not `pip install pyyaml` into the dest as the golden path. Do not hand-edit dest `migration.yaml` mid-run unless recreating from the template. Republish golden yamlite (merge to `main` and deploy Stage 070; the GitLab hook publishes the golden); dest clones still carry the old parser until that lands.

**Related docs:** `stages/130-ai-autonomous-migration/scaffold-repo/quarkus-migration-scaffold/.hermes/lib/planner/yamlite.py`

## Factory Workspace Starts Healthy With No Agent Tooling

**Affected stage:** Stage 070 RHDH templates (factory workspaces for 070/080)

**Likely cause:** `postStart` fetched `devspace-ai-tools-init` with a single `curl` against the Kubernetes API (`172.30.0.1:443`). When the pod's CNI was not ready yet, curl timed out (`curl: (28) Failed to connect ... Connection timed out`), wrote `/tmp/init-ai-tools.sh` at 0 bytes, printed a warning, and still exited 0. The workspace reported Running/Healthy with no `hermes` binary. The SA token and CA are projected volumes and are present at container start; the race is network, not credentials. Observed on 4 of 5 provisions (v21, v23, v24; v22 succeeded).

Current templates retry the fetch with the same `seq 1 30` / `sleep 2` budget as the git-clone wait, cap each attempt with `--connect-timeout 5`, and `exit 1` if the script is still empty so the DevWorkspace cannot present as healthy.

**Diagnose:**

```bash
# After this fix: workspace phase should be Failed, not Running.
oc get devworkspace -n wksp-ai-developer
oc logs -n wksp-ai-developer <workspace-pod> -c development-tooling --tail=80 \
  | grep -E 'init-ai-tools|devspace-ai-tools-init|ERROR:'

# On a workspace that already started under the old silent path:
oc exec -n <ws-ns> <workspace-pod> -c development-tooling -- \
  wc -c /tmp/init-ai-tools.sh
oc exec -n <ws-ns> <workspace-pod> -c development-tooling -- \
  command -v hermes || echo "hermes absent"
```

**Recover:**

- **Next provision:** restart the workspace so `postStart` re-runs (the fetch is idempotent). Do not re-stamp the RHDH catalog solely for this; the template is SHA-pinned, so only a published artifact that includes the retry is live.
- **Already-running workspace:** do not treat Running as success. Extract the live ConfigMap and run it in the tooling container (`PROJECT_DIR` / `PROFILE` as that workspace expects). Do not restart a live migration seat to pick this up.

**Related docs:** `gitops/stages/070-advanced-app-platform/070-rhdh/templates/*/skeleton/devfile.yaml`

## Dest Hermes worker profiles missing (`harness-v2`)

**Affected stage:** Stage 130 dest on branch `harness-v2` only. Overlay / v1 goldens stay single-persona.

**Likely cause:** `ensure_hermes` could not seat `orchestrator` + `implementer` (overlay `/usr/local/bin/hermes` missing, golden templates missing, or a profile `.env` gained assignments). Dest-init must not curl-install Hermes (Architect `185531ZA`). Operator GO `231808Z` retired the C-2(a) skip. Do **not** recover with `hermes profile create --clone` (EX-4 isolated `$HOME` and copied installer `.env`).

**Diagnose:**

```bash
oc logs -n <ws-ns> <workspace-pod> -c development-tooling --tail=120 \
  | grep -E 'C-2:|dest worker profile|dest profile'
oc exec -n <ws-ns> <workspace-pod> -c development-tooling -- \
  hermes profile list
ls /projects/modernized/.hermes/config/profiles/
ls /projects/modernized/.hermes/home/profiles/
```

**Recover:** Fix the init error (overlay `/usr/local/bin/hermes`, templates present, secrets only in Managed Scope). Re-run `ensure_hermes` / restart only when the operator asks — do not clone from `default`.

**Related docs:** `gitops/stages/070-advanced-app-platform/070-devspaces/maas-api-key-provisioning.yaml` (`ensure_dest_worker_profiles`); golden `.hermes/config/profiles/`

## Dest Hermes terminal keeps literal `${env:MAAS_*}` (`harness-v2`)

**Affected stage:** Stage 130 dest. Gateway can look healthy while a later login shell is unconfigured.

**Likely cause:** Hermes v0.20.5 resolves `${env:NAME}` from **process environment only**. dest-init writes the correct names into Managed Scope `.env`, but a fresh terminal does not source that file. Worker `MAAS_API_BASE_URL` is the **MaaS gateway** (`MAAS_BASE_URL` + `/v1`, with the canonical internal-models model ID in the request), not the in-cluster KServe Service.

**Diagnose:**

```bash
# Presence only — do not print values
oc get secret workspace-maas-credentials -n wksp-ai-developer \
  -o jsonpath='{.metadata.name}{"\n"}'
oc get pod -n <ws-ns> <workspace-pod> -o jsonpath='{.spec.containers[?(@.name=="development-tooling")].envFrom}'
oc exec -n <ws-ns> <workspace-pod> -c development-tooling -- \
  /bin/bash -lc 'if [ -n "${MAAS_API_BASE_URL:-}" ] && [ -n "${MAAS_API_KEY:-}" ]; then echo MAAS_ENV=set; else echo MAAS_ENV=unset; fi'
```

A green terminal that sourced Managed Scope `.env` is **not** the verification bar. Use a fresh login shell. `hermes kanban ls` must not print `keeping the literal placeholder`.

**Recover:** Durable path is `workspace-maas-credentials` (`mount-as: env`), derived by the MaaS key provisioner from `MAAS_API_KEY_QWEN27B` plus ConfigMap `workspace-maas-model-endpoint`. Env is injected at **pod creation** — already-running dest-3 needs an Operator GO restart. Stopgap for this session only: `set -a; . /projects/.platform/hermes/.env; set +a` (do not print the file).

**Related docs:** `workspace-maas-model-endpoint.yaml`; Operator `205405Zop` / `205612Zop`

## Dest Hermes `APIConnectionError` against the MaaS route (`harness-v2`)

**Affected stage:** Stage 130 dest. Worker exits with `APIConnectionError` / "Connection error" in under a second; official kanban log has no `kanban_complete` / `kanban_block`.

**Likely cause:** `providers.qwen27b.ssl_ca_cert` is pinned to the workspace ServiceAccount `service-ca.crt` while `MAAS_API_BASE_URL` is the **MaaS ingress route** (`.apps`). OpenShift service serving certificates are valid only for `<service>.<namespace>.svc` and internal communications, so that pin cannot verify the route. Dev Spaces already mounts the platform-merged bundle at `/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem`. dest-init must pair them: `.svc` host requires the service-CA pin; a route host must omit `ssl_ca_cert`. Do **not** set `ssl_verify: false`. Do **not** dest-unblock the card.

**Diagnose:**

```bash
# Presence / comment flag only — do not print keys or URLs
oc exec -n <ws-ns> <workspace-pod> -c development-tooling -- \
  grep -c 'ssl_ca_cert' /projects/.platform/hermes/config.yaml
oc exec -n <ws-ns> <workspace-pod> -c development-tooling -- \
  test -f /etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem && echo bundle-present
```

A live comment of the pin on an already-running dest is not dest-init. Next dest-init must emit the pairing.

**Recover:** Durable path is dest-init in `maas-api-key-provisioning.yaml` (providers dict, pairing gate on the **resolved** `model_base`, `.rhoai3-w1-five-pins` receipt). Do not dest-edit Managed Scope on a live seat unless the operator names it. Do not dest-read dest `.env` values.

**Related docs:** dest-init `ensure_hermes` in `maas-api-key-provisioning.yaml`; Architect `221730ZA`

## Fresh M2 verification exits silently before producing its work list

**Affected stage:** Stage 130, first `build-worklist.sh` after bootstrap.

**Cause:** The verifier previously hashed `admission-receipt.json` with an
unguarded pipeline. First admission follows work-list creation, so the file
does not yet exist; `set -euo pipefail` terminated the script before measurement.

**Diagnose:** The official task log or shell trace ends at `ADMISSION_BEFORE`.
The bootstrap receipt exists, but the first admission receipt does not.

**Recover:** Install the tested verifier repair while the task is blocked,
retaining the old file and recording both digests. The fixed verifier snapshots
absence explicitly and still detects receipt creation, deletion and changes;
other read errors produce `VERIFY_ADMISSION_READ`. Do not fabricate an admission
receipt or suppress every hashing error. Run `run-verify.test.sh`, then unblock
the same M2 task with the repair reference using native Kanban. Preserve prior
attempts and the run deadline; read the official worker log after dispatch.

**Related docs:** [Stage 130 operations](OPERATIONS.md#stage-080-golden).

## Repeated tool calls: diagnose the input before changing the guard

A `WORKER_TOOL_LOOP` stop describes the repeated calls, not their cause.
Keep the task/run identity and inspect the messages the model actually received:
the issued obligations, their qualified recipe actions, the complete tool results,
and the legal next step after verification. Check both the pinned worker request
profile and live server settings; explicit request sampling overrides server defaults.
Do not infer effective sampling from a deployment manifest alone.

`brief.py` now defaults to an ordered worker digest on stdout at every size.
It includes documented item/unit first actions. `--full` is the explicit JSON
interface; `--section` is unchanged. File, symbol and item selectors describe
measured diagnostics and sealed issuance independently: sharing a file does not
transfer ownership, and an unsealed diagnostic can still be a candidate regression.
Retry summaries never infer identical results from numeric normalization or a
matching output tail. Missing translation references are stated as missing.

Qwen's non-thinking sampling is a supported profile, not proof of suitability
for every migration task. Zero reasoning tokens or absent narration does not
establish the cause of a loop. Compare matched saved contexts or bounded tasks
with fixed serving identity, tools and budgets. Separate a formatting comparison
from a model-profile comparison. A next-action improvement is not a successful
repair; require the normal verification and acceptance before claiming that.
Keep failed comparisons in the evidence. Do not use repeated full migration runs
to tune sampling, and do not raise retries or add broader repetition heuristics
as a substitute for fixing missing or contradictory instructions.

The exact-call and unchanged-cycle runtime protections remain. K2 does not
collapse numeric operands into one command: those operands can name different
files, expanding ranges or genuinely changing results.
The one K2 repetition refusal, `DUPLICATE_OBSERVATION`, needs proof: the same
recognized read-only query four times in a row, differing only in the name of the
scratch file it writes, with known exits, equal complete outputs and no edit between.

## M3 worker `REFUSE: LOOP_NO_OPEN_CLUSTER` then rummages `verification/loop/`

**Affected stage:** Stage 080 dest loop card (measured live v9 `t_cc3b6aac`, 2026-09-15, after a workspace bounce)

**Likely cause:** `brief.py` used the work-list **head**. After a bounce the head can be empty (or a different cluster) while `verification/loop/issued.json` still names this card. The worker treated that as "go find the plan" and read issued/steps instead of blocking.

**Diagnose:** Official log (`hermes kanban log <id>` / `$HERMES_HOME/kanban/logs/<id>.log`) contains `REFUSE: LOOP_NO_OPEN_CLUSTER`. `hermes kanban show` still lists the issued cluster id in the card body.

**Recover:** Do **not** dest-complete the card. Golden `brief.py` now binds to `--cluster` (stamped on the card) or to `issued.json` when `$HERMES_KANBAN_TASK` matches, and `LOOP_CLUSTER_NOT_OPEN` / `LOOP_WRONG_CARD` name `kanban_block`. K2 treats `brief.py` `[exit 1]` as a bound gate: re-run brief or `kanban_block`; rummaging `verification/loop/` is refused even though run-verify and advance did not run. Until that golden is installed on dest, the Operator blocks the card. Do not patch a different cluster's write set from this card.

**Related docs:** `paved-road-m3` SKILL; `fix-until-green/scripts/brief.py`

## M1/M2 reviewer audit `[exit 1]` on `--log /projects/modernized/kanban/logs/`

**Affected stage:** Stage 130 dest paved-road reviewer (measured live v9 M1 `t_e84503a8`, M2 `t_77e1fdac`)

**Likely cause:** The SKILL said `--log <official>` and the reviewer passed a workshop path that is not `$HERMES_HOME/kanban/logs/<id>.log`. The audit needs the official file; a missing `--log` is not a reason to invent a path.

**Diagnose:** Official log shows `assert-paved-road-audit.py --log /projects/modernized/kanban/logs/t_….log` with `[exit 1]`, then a later invocation with the task id only and `[exit 0]`.

**Recover:** Reviewer command is `python3 .hermes/skills/paved-road/paved-road-m<n>/scripts/assert-paved-road-audit.py --root /projects/modernized "$HERMES_KANBAN_TASK"`. Do not pass `--log` unless that file exists. Golden `resolve_log` falls back to `$HERMES_HOME/kanban/logs` when `--log` is missing.

**Related docs:** `paved-road-m1` / `paved-road-m2` SKILL; `.hermes/lib/paved_road.py` `resolve_log`

## Dest worker "Transient APIConnectionError … one last primary attempt" after minutes of silence (`harness-v3`)

**Affected stage:** Stage 130 dest M3 workers on the MaaS route while the model writes a large tool call (a whole `pom.xml` patch). The kanban task log shows the worker reading the brief and the pom, then nothing for ~9–12 minutes, then `🔁 Transient APIConnectionError on custom — rebuilt client, waiting 6s before one last primary attempt.` The gateway access log shows one `200 DC downstream_remote_disconnect` line per abort, each with a duration of exactly 180 s and 0 response bytes.

**Likely cause:** Hermes's client-side stream stale detector, not the gateway. It aborts a stream after 180 s without a chunk (`HERMES_STREAM_STALE_TIMEOUT` default; the `qwen3` reasoning floor is also 180) and retries up to `HERMES_STREAM_STALE_GIVEUP` (5) times. vLLM's `qwen3_xml` tool-call parser emits nothing while a tool call's arguments are generated, so at ~18 tok/s a pom patch is minutes of silence. The per-model `stale_timeout_seconds: 900` under `providers.qwen27b` is not consulted because the runtime provider id of a base_url provider is `custom`. A 343 s fully silent non-streaming request through the same gateway completed, which rules the gateway out (Envoy HCM `stream_idle_timeout` and the qwen route timeout are both `0s`).

**Diagnose:**

```bash
# exactly-180s aborts with the DC flag = client stale detector
oc logs -n openshift-ingress <maas-default-gateway-pod> -c istio-proxy --since=1h \
  | grep 'chat/completions' | grep 'DC downstream_remote_disconnect'
# what the worker actually resolved (runtime provider id is "custom")
oc exec -n <ws-ns> <workspace-pod> -c development-tooling -- bash -c \
  'cd /projects/modernized && HERMES_HOME=$PWD/.hermes/home/profiles/implementer \
   /opt/hermes-venv/bin/python -c "import sys; sys.path.insert(0, \"/opt/hermes-agent\"); \
   from hermes_cli.timeouts import get_provider_stale_timeout as g; print(g(\"custom\", \"qwen3-6-27b\"))"'
```

`None` means the 180 s default applies.

**Recover:** Durable path is dest-init in `maas-api-key-provisioning.yaml`: `providers.custom.stale_timeout_seconds: 900` next to `request_timeout_seconds`, and `HERMES_STREAM_STALE_TIMEOUT=900` in the managed `.env` (belt and braces). A running worker keeps the value it started with; the next spawned worker picks the new one up.

**Second cause, same symptom (measured 2026-09-10, pilot v6):** with the 900 s stale timer in place the gateway still logged `DC downstream_remote_disconnect` at 415, 462 and 485 s on streaming responses, the pod kept an established socket, and the worker waited out the full 900 s twice (39 minutes lost). The cut is on the public path (pod → NAT → AWS ELB → Envoy): a streaming tool call with 485 s of silence through `maas.apps.<domain>` never delivered a byte, while the same request through the gateway's Service ClusterIP completed after 727 s of silence. Non-streaming requests survive either path. Fix: stage 040 `service-maas-gateway-internal.yaml` (fixed ClusterIP 172.30.250.250) plus the workspace devfile's `pod-overrides` hostAlias mapping the public hostname to it; TLS and the HTTPRoute host match are unchanged. Diagnose on a suspect workspace: `getent hosts maas.apps.<domain>` must print `172.30.250.250`; a public IP means the alias is missing (a workspace created before the change, or an RHDH template not yet refreshed).

**Related docs:** dest-init `ensure_hermes` in `maas-api-key-provisioning.yaml`; `docs/OPERATIONS.md` (Hermes request budgets).

## MaaS route HTTP 500 / Envoy `ext_proc_error_gRPC_error_14` (`harness-v2`)

**Affected stage:** Stage 040 gateway on RHOAI 3.4 and 3.5, Stage 130 dest workers on the MaaS route. RHOAI 3.6 ships its own payload-processing policy, so Git no longer carries the fix below; if the symptom appears on 3.6, run the diagnosis and record it in `BACKLOG.md`.

**Likely cause:** Operator `networkpolicy/payload-processing` in `openshift-ingress` admits TCP 9004 only from `gateway.networking.k8s.io/gateway-name: data-science-gateway`. Dest Qwen is served by `maas-default-gateway` (the RHOAI 3.4 documented MaaS Gateway). Packets drop; Envoy ext_proc connect times out; the client sees HTTP 500. IPP/BBR sits in front of the endpoint picker, so a healthy EPP `:9002` is a false all-clear. Do **not** `oc edit` / `oc delete` the operator NetworkPolicy (it reverts). Do **not** repoint `router.gateway.refs` to `data-science-gateway`. Do **not** dest-unblock a gave_up M2 until the route returns 200 with a MaaS key.

**Diagnose:**

```bash
oc get networkpolicy payload-processing payload-processing-maas-gateway \
  -n openshift-ingress -o name
oc get pods -n openshift-ingress \
  -l gateway.istio.io/managed=istio.io-gateway-controller \
  --no-headers | awk '{print $1}'
```

**Recover (RHOAI 3.4 and 3.5):** Additive GitOps NetworkPolicy `payload-processing-maas-gateway` (ingress-only, Istio-managed from-selector), removed from Git on the RHOAI 3.6 baseline. Operator syncs stage 040 and confirms `operationState.syncResult.revision`, then checks the common `GET /v1/models` discovery endpoint; parked Qwen3.6 need not be listed. Do not dest-read dest `.env` values.

**Related docs:** `gitops/stages/040-governed-models-as-a-service/040-gateway-governance/README.md` ("Network boundary"); the removed manifest `gateway/networkpolicy-payload-processing-maas-gateway.yaml` is in Git history; Architect `073314ZA`

## Dest gateway persist WARN / dest `.hermes/home/scripts` (`harness-v2`)

**Affected stage:** Stage 130 dest on `harness-v2`. Overlay owns runtime (`/usr/local/bin/hermes`, `/opt/hermes-agent`, `HERMES_WEB_DIST`). Golden must not ship `.hermes/home/scripts` (Architect `202501ZA`).

**Likely cause:** Destfile or dest-init still looked for dest `supervise-gateway.sh` or `kanban-stuck-watchdog.py` under `.hermes/home/scripts`. Those files are not in the golden (`validate.sh` forbids the directory). The honest signal until a named overlay persist/watchdog GO is a WARN, not a dest script restore.

**Diagnose:**

```bash
oc logs -n <ws-ns> <workspace-pod> -c development-tooling --tail=200 \
  | grep -E 'overlay persist helper|kanban-stuck-watchdog|SOUL.md load'
oc exec -n <ws-ns> <workspace-pod> -c development-tooling -- \
  test -d /opt/hermes-agent && echo overlay-agent-present || echo overlay-agent-ABSENT
```

**Recover:** Do not restore dest `supervise-gateway.sh`. Do not add `.hermes/home/scripts` to the golden. Overlay persist helper and overlay watchdog wait a named GO. SOUL.md smoke must use `/opt/hermes-agent` (fail-closed); do not fall back to dest `.hermes/home/hermes-agent`. Dest `web_dist/` / `install-web-dist.sh` / `PIN` / `.hermes/checks/` are retired from the golden; leave `start-dashboard.sh` until overlay launcher bake + dest-cite.

**Related docs:** dest-init `ensure_hermes` in `maas-api-key-provisioning.yaml`; RHDH skeleton `devfile.yaml`; Architect `202501ZA` / `145309ZA`

## Factory Create Fails With Can't Parse Devfile Yaml

**Affected stage:** Stage 070 RHDH app-migration skeleton (factory workspaces for 080)

**Likely cause:** A line at column 0 inside `commandLine: |` ended the YAML block scalar. Dev Spaces reports `Can't parse devfile yaml` (example: a multi-line `python3 -c` whose body was not indented). Indenting Python to satisfy YAML breaks Python; keep every line of the scalar indented and write helper scripts with indented `printf` lines.

**Diagnose:**

```bash
# Local skeleton (before publish / dest mint):
ruby -ryaml -e 'YAML.load_file(ARGV[0])' \
  gitops/stages/070-advanced-app-platform/070-rhdh/templates/app-migration/skeleton/devfile.yaml
```

**Recover:**

- Do not click **Continue with default devfile**. That is not the migration seat.
- Do not retry the factory URL pinned to the broken commit. Push a parseable `devfile.yaml` to dest `main`, then start a new workspace from current `main`.
- Catalog re-stamp does not rewrite an existing dest repo.

**Related docs:** `gitops/stages/070-advanced-app-platform/070-rhdh/templates/app-migration/skeleton/devfile.yaml`

## Factory Workspace hermes-dash Route Returns 503 Or Nothing Listens On 9119

**Affected stage:** Stage 070 RHDH app-migration skeleton (factory workspaces for 080)

**Likely cause:** The dashboard bundle was **never built or shipped**. `hermes dashboard --skip-build` *serves* `HERMES_WEB_DIST`; it never *creates* one. v37–v42 recorded `state=failed` because `web_dist` existed at neither `$HERMES_HOME` nor `~/.hermes` — not because of a path mismatch. A dead npm pre-warm lived in the provisioning pod (wrong PVC) and a stale comment claimed loopback `127.0.0.1:9119` while che-gateway routes to the pod IP (a localhost-only bind 503s the route). Current factory: the 080 overlay bakes `web_dist` at `/usr/local/share/hermes/web_dist`. `start-dashboard.sh` defaults `HERMES_WEB_DIST` to that bake (Operator `191234Zop`) and keeps the Managed Scope `basic_auth` gate; it does not dest-copy into `hermes_cli/web_dist`. Unset `HERMES_WEB_DIST` still tries a runtime Vite build. Dashboard failure does not fail the workspace (observability, not capability).

**Diagnose:**

```bash
# Workspace stays Running; dashboard health is the sentinel, not phase.
oc exec -n <ws-ns> <workspace-pod> -c development-tooling -- \
  cat /tmp/hermes-dashboard.status
oc exec -n <ws-ns> <workspace-pod> -c development-tooling -- \
  grep -E 'Hermes dashboard|ERROR: Hermes dashboard' /tmp/hermes-dashboard.log /tmp/poststart-stdout.txt 2>/dev/null
oc exec -n <ws-ns> <workspace-pod> -c development-tooling -- \
  python3 -c 'import pathlib
want="239F"
for proc in ("/proc/net/tcp","/proc/net/tcp6"):
    p=pathlib.Path(proc)
    if not p.exists():
        continue
    for line in p.read_text().splitlines()[1:]:
        f=line.split(); lip,lp=f[1].split(":")
        if lp.upper()==want and f[3]=="0A":
            print(proc, lip, lp)'
```

`state=failed` with `basic_auth missing` means `ensure_hermes` did not write Managed Scope — do not bind `0.0.0.0` without it (kanban plugin routes skip HTTP auth). `overlay web_dist missing` means the destfile pin did not pull an 080 image that ships `/usr/local/share/hermes/web_dist/index.html`, or `start-dashboard.sh` still overrides `HERMES_WEB_DIST` to dest `hermes_cli/web_dist` — not a route bug. Bind hex `0100007F:239F` is localhost-only (route 503); `00000000:239F` is the pod-IP bind che-gateway needs.

**Recover:**

- **Next provision:** after golden publish + catalog re-stamp, a new workspace should show `state=listening` / `bind=0.0.0.0:9119`. Login is Managed Scope basic-auth (`ai-developer` / demo password) behind the che-gateway OAuth on the `hermes-dash` endpoint.
- **Already-running workspace:** do not restart a live migration seat. If Hermes is already installed, start by hand in the tooling container only when the operator asks: `hermes dashboard --skip-build --host 0.0.0.0 --port 9119 --no-open` after confirming `grep basic_auth /projects/.platform/hermes/config.yaml`.

**Related docs:** `gitops/stages/070-advanced-app-platform/070-rhdh/templates/app-migration/skeleton/devfile.yaml`; v2 golden `stages/130-ai-autonomous-migration/scaffold-repo/quarkus-migration-scaffold/.hermes/dashboard/`

## Kilo Code Is Missing From A Dev Spaces Workspace

**Affected stage:** Stage 070

**Likely cause:** The workspace was started from an older DevWorkspace spec that predates the Kilo Code extension policy, or the workspace did not restart after the `DEFAULT_EXTENSIONS` policy changed.

**Diagnose:**

```bash
oc get devworkspace coolstore-inventory-service -n wksp-ai-developer -o yaml \
  | grep -E 'DEFAULT_EXTENSIONS|kilo-code'

POD=$(oc get pod -n wksp-ai-developer \
  -l controller.devfile.io/devworkspace_name=coolstore-inventory-service \
  -o jsonpath='{.items[0].metadata.name}')

oc exec -n wksp-ai-developer "$POD" -c tooling-container -- \
  ls ~/.config/kilo/ 2>/dev/null && echo "Kilo Code config present"
```

**Recover:**

- Sync Stage 070 so each DevWorkspace sets the current `DEFAULT_EXTENSIONS` policy with the Kilo Code extension.
- Stop and restart the affected workspace from the Dev Spaces dashboard, or patch `spec.started` to `false` and then back to `true`.
- Confirm the Kilo Code sidebar appears in Che Code and that the MaaS configuration has been rendered by the init script.

## Kilo Code Shows The Default Catalog Instead Of MaaS Qwen3.8

**Affected stage:** Stage 070 (`coolstore-inventory-service`)

**Likely cause:** Two stacked defaults. Che Code Restricted Mode (Workspace Trust) leaves a VSIX installed but disabled until the user clicks Enable. After enable, Kilo 7.4 reads `kilo-code.new.model.*` from `vscode-editor-configurations` and its built-in Gateway catalog unless `~/.config/kilo/kilo.jsonc` allow-lists only `qwen38`. Workspace Trust is off only when the VS Code server runs with `--disable-workspace-trust` (`che-code-workspace-trust.yaml`); see the next entry.

**Diagnose:**

```bash
oc get configmap vscode-editor-configurations -n wksp-ai-developer \
  -o jsonpath='{.data.settings\.json}' | jq .
oc get configmap vscode-editor-configurations -n wksp-ai-developer \
  -o jsonpath='{.data.product\.json}' | jq .
oc get configmap devspace-ai-tools-init -n wksp-ai-developer \
  -o jsonpath='{.data.init-ai-tools\.sh}' | grep -E 'enabled_providers|kilo.jsonc|qwen38'
```

**Recover:** Sync Stage 070, then **stop and start** `coolstore-inventory-service` so Che Code reloads editor settings and postStart rewrites `~/.config/kilo/kilo.jsonc`. Do not click Enable on a Restricted Mode workspace as the configuration path — trust is disabled in these namespaces. The picker should show only `qwen3-8-27b`.

## Workspace Opens In Restricted Mode Or Asks To Trust Authors Or Publishers

**Affected stage:** Stages 070, 110, 120, 130 and 140 (every Che Code workspace in `wksp-*`)

**Likely cause:** The workspace started before `che-code-workspace-trust.yaml` was applied, or one of its two ConfigMaps is missing. Code - OSS reads `security.workspace.trust.enabled` only from browser user settings: it ignores the value in Machine settings, and the server never passes `product.json` `configurationDefaults` to the web workbench. The web workbench enables trust unless the server runs with `--disable-workspace-trust`. `che-code-trust-env` sets `VSCODE_NODEJS_RUNTIME_DIR` to the `che-code-trust-launcher` wrapper, which adds that flag to the server start. A **Trust publisher** dialog before an extension installs means the publisher is missing from `product.json` `trustedExtensionPublishers` in `vscode-editor-configurations`.

**Diagnose:**

```bash
oc get configmap che-code-trust-launcher che-code-trust-env vscode-editor-configurations -n wksp-ai-developer
```

In the workspace terminal, the server command line should end with `--disable-workspace-trust`:

```bash
ps -eo args | grep '[s]erver-main'
```

**Recover:** Sync Stage 070, then **stop and start** the workspace. Both ConfigMaps are `mount-on-start`, so applying them never restarts a running workspace, and Che Code reads `vscode-editor-configurations` only at launcher start. The current session can click **Trust**: these namespaces only start platform-owned GitLab sources. Do not restart a workspace that is mid-OpenCode session unless the presenter is ready.

## Kilo Code Cannot Reach MaaS Endpoint

**Affected stage:** Stage 070

**Likely cause:** The `devspace-ai-tools-init` ConfigMap init script did not run or failed to render the Kilo Code configuration with the correct MaaS base URL and API key. The workspace may have started before the MaaS key provisioner completed, or the `devspace-maas-key-provisioner` ServiceAccount lacks authorization on the `rhoai-developers-coding-models` subscription.

**Diagnose:**

```bash
POD=$(oc get pod -n wksp-ai-developer \
  -l controller.devfile.io/devworkspace_name=coolstore-inventory-service \
  -o jsonpath='{.items[0].metadata.name}')

oc logs -n wksp-ai-developer "$POD" -c tooling-container --tail=200 \
  | grep -iE 'kilo|maas|api.key|init'

oc get secret -n wksp-ai-developer -l app.kubernetes.io/part-of=devspaces-maas
```

**Recover:**

- Confirm the MaaS key Secret exists in the workspace namespace.
- Restart the workspace so the init script re-renders tool configuration.
- If the key Secret is missing, re-run `stages/070-advanced-app-platform/deploy.sh` to re-provision keys.

## Coding Assistant Project Is Missing From OpenShift AI Projects

**Affected stage:** Stage 130

**Likely cause:** The `coding-assistant` namespace was created before the Stage 130 Argo CD Application reconciled its namespace metadata, or Argo CD was configured to ignore namespace labels and annotations. OpenShift AI shows accessible OpenShift projects in the Projects page when they carry the dashboard project metadata and the user has suitable RBAC.

**Diagnose:**

```bash
oc get namespace coding-assistant \
  -o jsonpath='{.metadata.labels.opendatahub\.io/dashboard}{" "}{.metadata.annotations.openshift\.io/display-name}{"\n"}'

oc get rolebinding ai-developer-edit ai-admin-admin -n coding-assistant
```

**Recover:**

```bash
oc label namespace coding-assistant opendatahub.io/dashboard=true --overwrite
oc annotate namespace coding-assistant \
  openshift.io/display-name="Coding Assistant" \
  openshift.io/description="AI-assisted development with governed MaaS and MCP context" \
  --overwrite

oc annotate applications.argoproj.io 060-mcp-context-integrations -n openshift-gitops \
  argocd.argoproj.io/refresh=hard --overwrite
./stages/060-mcp-context-integrations/validate.sh
```

## DSCInitialization not Ready: "COO requires ... permission" or "cert-manager is not available"

**Affected stage:** Stage 010. The RHOAI monitoring stack in `redhat-ods-monitoring` is incomplete, so DSCI stays not Ready, and the KServe and AI Pipelines components can report not ready with the same message.

**Symptom:** the DSCI `ProvisioningSucceeded` condition, or the DSC `KserveReady` or `AIPipelinesReady` condition, names a ServiceMonitor, Perses or PersesDashboard in `redhat-ods-monitoring` and says `COO requires create permission on <resource>.authorization.observability.openshift.io`. Or it names the OpenTelemetryCollector `data-science-collector` and says `mTLS is enabled with useCertManager but cert-manager is not available`.

**Likely cause:** two fresh-install gaps between RHOAI 3.6 and its observability operators.

- Cluster Observability Operator 1.5.7 admits a write only when the writer also holds the verb on a virtual resource. `010-rhoai-platform` grants it to the RHOAI service accounts in `redhat-ods-monitoring` with the Role `rhoai-coo-writes` (see that component's README). A controller that was refused before the grant existed backs off and may not retry for many minutes.
- The OpenTelemetry operator checks its cert-manager access once at start, before RHOAI grants it. `010-observability-operators` binds that access before the operator's Subscription; Stage 010 `deploy.sh` still restarts the operator once if it logged the miss.

**Diagnose:**

```bash
oc get dscinitialization default-dsci -o jsonpath='{.status.conditions[?(@.type=="ProvisioningSucceeded")].message}{"\n"}'
oc get rolebinding rhoai-operator-coo-writes -n redhat-ods-monitoring
oc get clusterrolebinding rhoai-demo-opentelemetry-cert-manager
oc logs -n openshift-opentelemetry-operator deploy/opentelemetry-operator-controller-manager | grep -i cert-manager
```

**Recover:** sync `010-rhoai-platform` so the grants exist, then restart the controller that was refused. The OpenTelemetry operator Deployment belongs to OLM, which reverts a rollout restart, so delete its pods.

```bash
oc rollout restart deploy/odh-observability deploy/data-science-pipelines-operator-controller-manager -n redhat-ods-applications
oc delete pod -n openshift-opentelemetry-operator -l app.kubernetes.io/name=opentelemetry-operator
./stages/010-openshift-ai-platform-foundation/validate.sh
```

## Model requests without a key return 200 (Kuadrant MissingDependency)

**Affected stage:** Stage 040. Every MaaS model endpoint is served without authentication or rate limits.

**Symptom:** `validate.sh` fails "Kuadrant Ready" and the request without a key gets HTTP 200. `oc get kuadrant kuadrant -n kuadrant-system` shows `Ready=False` with reason `MissingDependency`, although Authorino, Limitador and the gateway are running. The generated `AuthPolicy` and `TokenRateLimitPolicy` objects report `Accepted=False`; `MaaSSubscription` and `MaaSAuthPolicy` report `Degraded`.

**Cause:** the Connectivity Link operator started before one of its dependencies (Authorino or Limitador CRDs, or the Gateway API provider) and checks them only at startup. The RHOAI 3.6 release notes list it as a known issue on RHCL 1.4.3 and 1.5.0; it is common on a fresh install. The condition never clears on its own. Stage 040 `deploy.sh` restarts the operator once when it sees the reason.

**Recover:** restart the operator pod. The `app=kuadrant` selector spares the Limitador operator, which shares the `control-plane` label in RHCL 1.5.

```bash
oc delete pod -n openshift-operators -l app=kuadrant,control-plane=controller-manager
oc wait kuadrant/kuadrant -n kuadrant-system --for=condition=Ready --timeout=120s
./stages/040-governed-models-as-a-service/validate.sh
```

## Kuadrant operator controller restarts until probes time out

> **Historical (RHCL 1.3 era).** The demo now runs RHCL 1.5 from the `stable-1.5` channel (qualified minimum 1.5.1), and the resource override is in Git: the `rhcl-operator` Subscription in `040-maas-operators` sets `spec.config.resources` (requests 500m CPU and 512Mi, limits 2 CPU and 1Gi) and `AUTH_SERVICE_TIMEOUT=10s`. No job writes a CSV override. Do not run the `rhcl-operator.v1.3.5` CSV patch below on the current platform, and disregard its last sentence about RHCL 1.4. The symptom has not been re-checked on a 1.4 or 1.5 cluster.

**Affected stage:** Stage 040. New `AuthPolicy` and `TokenRateLimitPolicy` objects are not enforced while `kuadrant-operator-controller-manager` is down. Existing gateway policy that was programmed before the crash stays in place.

**Symptom:** `kuadrant-operator-controller-manager-*` in `openshift-operators` has a high restart count. `oc describe` shows liveness and readiness failures against `http://<pod>:8081/healthz` and `/readyz` with `context deadline exceeded`, not an application panic. The pod's `livenessProbe.timeoutSeconds` is `1`.

**Likely cause:** `rhcl-operator.v1.3.5` ships the manager at `200m` CPU and `300Mi` memory. On this cluster the same process uses about `700m` CPU and `460Mi` while it builds its cluster-scoped cache. The CPU limit throttles the process below what the 1-second probe allows, and the memory limit is below the working set. Red Hat Connectivity Link 1.3 troubleshooting says a high restart count on a Running pod can be a memory constraint, and that AuthPolicy changes are not applied while this controller is down. OpenShift 4.20 documents the supported override as `Subscription` `spec.config.resources`. This demo cannot leave that Subscription installed, because a standing kuadrant Subscription keeps a RHCL 1.4 InstallPlan pending. The Stage 040 provision job writes the same resource override onto the installed CSV instead.

**Recover:**

```bash
oc patch csv rhcl-operator.v1.3.5 -n openshift-operators --type=json \
  -p '[{"op":"replace","path":"/spec/install/spec/deployments/0/spec/template/spec/containers/0/resources","value":{"requests":{"cpu":"500m","memory":"512Mi"},"limits":{"cpu":"1","memory":"1Gi"}}}]'
oc rollout status deployment/kuadrant-operator-controller-manager -n openshift-operators
oc get authpolicy -n models-as-a-service \
  -o custom-columns=NAME:.metadata.name,ENFORCED:.status.conditions[?(@.type==\"Enforced\")].status
```

Confirm the new pod stays `1/1` and that an unauthenticated model request returns 401. Do not raise the operator to RHCL 1.4 to get past this.

## Hermes API timeouts while the model is healthy

**Affected stages:** Stage 040 gateway and Stage 130 workers.

**Observed on v10, 2026-09-22:** six model connection timeouts ended a worker
before its first tool action. The Qwen 3.8 workload was ready, but the MaaS
gateway pod had failed readiness for over 30 minutes. Its Service had only an
unready endpoint. Gateway/HTTPRoute accepted conditions and model readiness
therefore did not prove the consumer path worked. RHCL remained at 1.3.5;
this was not the version-drift case below. Gateway memory was near its 1 GiB
limit, but cgroup OOM counters were zero; the underlying stall cause is unknown.

**Diagnose:** check the gateway pod's readiness and events, its Service's
EndpointSlices, and a tiny authenticated request from the affected workspace.
Keep the key inside that workspace and report only status/timing. Collect
aggregate gateway errors rather than raw request logs, which can contain private
data. Compare the public path with the internal gateway using the same hostname,
TLS SNI, credential and model; do not bypass MaaS by calling vLLM directly.

**Recover:** retain failure evidence, then replace the specific stalled gateway
pod under its existing controller. Verify the replacement is ready and an
authenticated request succeeds. In this incident, the internal request returned
200 in 0.25 seconds while the public path still timed out. V10 lacked the
documented hostAlias; the historical recovery used manual route repair at an idle/blocked task boundary with candidate and run-state backups, preserving migration attempts, acceptance gates and deadline. The current factory stamps the route at creation; for stale workspaces, preserve work and evidence, refresh routing inputs and recreate through the current template as described in Operations.
A recovered request establishes availability, not a permanent gateway fix;
retain any recurrence as a platform issue.

## MaaS Gateway Returns 503 On Every Path After A Cluster Resume

**Affected stage:** Stage 040 (breaks every AI consumer: Playground chats, key provisioning, MTA `llm-proxy`, OpenShift Lightspeed)

**Symptoms (observed live 2026-11-03):** `curl https://maas.<apps-domain>/maas-api/health` returns 503 although the `maas-api` pod is ready and answers its own health checks. Gateway access-log lines show `503 - wasm_fail_stream`. Gateway pods and the Gateway status look healthy. `llm-proxy` crash-loops on 503 and the Lightspeed app server stays unready with `LLM is not ready`.

**Likely cause:** the gateway pods start with the cluster and fetch the Kuadrant filter from `kuadrant-operator-wasm.openshift-operators.svc:8082`. When that fetch runs out of retries, the fail-closed filter rejects every request and does not fetch again. The operator probably was not serving yet: it had started 33 seconds before the failed fetch.

**Diagnose:**

```bash
oc logs deploy/maas-default-gateway-data-science-gateway-class -n openshift-ingress | grep -E 'Retry limit exceeded|wasm_fail_stream'
```

`Plugin kuadrant-wasm-shim failed to load` alone is not the signal: a healthy start logs it briefly while the fetch is in progress. `Retry limit exceeded` followed by `wasm_fail_stream` on requests is.

**Recover:** once the operator is running, restart the gateway:

```bash
oc -n openshift-ingress rollout restart deployment maas-default-gateway-data-science-gateway-class
```

Verify: `maas-api/health` returns 200 and `maas-api/v1/models` returns 401 without a key. The dependent workloads recover without a restart. An Argo CD sync that failed on `provision-maas-quality-judge` during the outage succeeds on its own retry, and the existing key stays valid.

## DataScienceCluster Stays Degraded On OGX After A Cluster Resume

**Affected stage:** Stage 010 and everything that requires a Ready `DataScienceCluster` (validators in Stages 020, 030 and 040 fail)

**Symptoms (observed live 2026-11-03, and on every lab start 2026-11-17 to 11-19 on 3.5.3):** `default-dsc` reports `Some modules are degraded: ogx`, and `default-ogx` has `Degraded=True` with `UnhealthyOGXServers`, naming `demo-sandbox/lsd-genai-playground`. The OGXServer itself reports `HealthCheck=True` and `DeploymentReady=True`. The condition's `lastTransitionTime` is older than the playground's health check.

**Cause:** the OGX module controller (`opendatahub-ogx-operator`, RHOAI 3.5.3) evaluates OGXServer health only when it reconciles `default-ogx`, and it does not watch OGXServers (its start-up log lists the kinds it watches). After a lab start it reconciles within seconds, while the playground is still restarting, and nothing makes it evaluate again once the playground is healthy. The 3.5 documentation and known issues do not cover it.

**Recover:** automatic since the `ogx-status-refresh` CronJob (`040-genai-studio`): within about 5 minutes of the playground turning healthy, it annotates `default-ogx` (`rhoai3-demo/status-refresh`) and the controller evaluates again. Read its log:

```bash
oc logs -n demo-sandbox job/$(oc get jobs -n demo-sandbox -l app.kubernetes.io/name=ogx-status-refresh -o jsonpath='{.items[-1:].metadata.name}')
```

`WAIT: ... still unhealthy` means the playground really is unhealthy; look at its pod. `WAIT: ... still Degraded after the refresh` means the controller sees a problem the OGXServer status does not report; it does not refresh again in that episode. Without the CronJob, any change to the component triggers a new evaluation; a temporary annotation is enough:

```bash
oc annotate ogx default-ogx rhoai3-demo/reconcile-nudge="$(date -u +%s)" --overwrite
oc annotate ogx default-ogx rhoai3-demo/reconcile-nudge-
```

Verify: `oc get datasciencecluster default-dsc` reports Ready.

## Operator Subscription Claims A CSV That No Longer Exists

**Affected stage:** any OLM operator (observed live 2026-07-10 on devworkspace-operator: webhook server CrashLoopBackOff for 26h with `serviceaccounts "devworkspace-controller-serviceaccount" not found`)

**Likely cause:** the Subscription's `status.installedCSV` references a CSV object that was deleted (e.g., during catalog churn or manual cleanup). OLM will not reinstall because the Subscription believes the operator is installed; dependent workloads (controller Deployment, ServiceAccounts) are gone.

**Diagnose:**

```bash
oc get subscription <sub> -n <ns> -o jsonpath='{.status.installedCSV}{" / state: "}{.status.state}'
oc get csv <that-csv> -n <ns>   # NotFound = orphaned subscription
```

**Recover:** back up the Subscription spec, delete it, and recreate it clean (same channel and source). OLM resolves fresh and reinstalls. Argo-managed subscriptions are recreated by a stage re-sync.

## A Namespace Label Added In Git Never Reaches The Cluster

**Affected stage:** any Argo-managed namespace (observed live 2026-07-13: `coolstore-dev` missing `rhoai3.redhat.com/pipeline-project=true`, so the project-provisioner CronJob completed with "No project namespaces labeled" and never distributed pipeline credentials, while the 050 Application reported Synced).

**Likely cause:** the stage Application ignores Namespace metadata diffs (`ignoreDifferences: /metadata/labels` + the `RespectIgnoreDifferences=true` sync option). Ignored fields are excluded from sync patches, so a label added to an *existing* namespace manifest is never applied — labels from git only land when Argo first creates the namespace. Because the diff is ignored, the app stays Synced and self-heal never notices.

**Diagnose:**

```bash
oc get ns <ns> -o jsonpath='{.metadata.labels}'   # label missing live
git show HEAD:<path>/namespace.yaml                # label present in git
oc get applications.argoproj.io <app> -n openshift-gitops -o json \
  | jq '.spec.ignoreDifferences[] | select(.kind=="Namespace")'
```

**Recover:** apply the label imperatively (`oc label ns <ns> key=value --overwrite`). Stage 070 namespaces no longer ignore metadata: `070-namespaces` uses `ServerSideDiff=true`, so a label declared in `gitops/stages/070-advanced-app-platform/070-namespaces/namespaces.yaml` (such as the pipeline-project enrollment label on `coolstore-dev`) is applied to an existing namespace on the next sync.

## OpenCode: "unknown certificate verification error" for Every Model

**Affected stage:** Stage 120 (OpenCode workspaces)

**Symptom:** OpenCode fails on *every* model (MiniMax, Qwen, Nemotron) with `Error: unknown certificate verification error`. The request never reaches the MaaS gateway (no access-log entry). Kilo Code and the VS Code Kubernetes tabs keep working against the same endpoint.

**Likely cause:** OpenCode embeds Bun, and **Bun 1.3.0 stopped trusting the system CA store by default** ([oven-sh/bun#23735](https://github.com/oven-sh/bun/issues/23735)). The MaaS gateway serves the cluster's ingress (Let's Encrypt) certificate, whose chain root lives in the OS trust store but not in Bun's embedded Mozilla roots — so Bun rejects it. Kilo Code / VS Code are unaffected because Electron uses the OS trust store. The platform never set a CA env for OpenCode because it relied on Bun's pre-1.3 default of reading the system store; the "always-latest OpenCode" policy (`ensure_opencode_latest` + `autoupdate`) silently moved onto a Bun 1.3.x build.

**Diagnose:**

```bash
# In the workspace terminal:
strings ~/.opencode/bin/opencode | grep -m1 -aoE 'bun-v[0-9.]+'   # >= 1.3.0
grep 'certificate verification' ~/.local/share/opencode/log/opencode.log
# curl (system store) trusts it, opencode (Bun) does not:
curl -sSI https://<maas-host>/ >/dev/null && echo "OS store: OK"
```

**Recover:**

- **Durable (platform):** `init-ai-tools.sh` exports `NODE_USE_SYSTEM_CA=1` into `~/.bashrc` alongside the opencode PATH block, so every workspace start trusts the gateway. See `gitops/stages/070-advanced-app-platform/070-devspaces/maas-api-key-provisioning.yaml` (`ensure_opencode_latest`). Applies on a fresh workspace/PV.
- **Immediate (running workspace):** quit OpenCode, then `export NODE_USE_SYSTEM_CA=1 && opencode` — the new server inherits it.
- **Do NOT** use `NODE_EXTRA_CA_CERTS` (broken on Bun 1.3.x — [oven-sh/bun#24581](https://github.com/oven-sh/bun/issues/24581)) or `NODE_TLS_REJECT_UNAUTHORIZED=0` (Bun's `fetch` ignores it, and it disables verification entirely).

## Kilo Code Shows "Move Your OpenCode Configuration"

**Affected stage:** Stage 070

**Likely cause:** Kilo Code detects an OpenCode-schema config and offers to adopt it. Dismissal is stored in VS Code `globalState`. Kilo-only workspaces (coolstore, getting-started) have no triggers after the self-scoping. Scaffolded 070 workspaces show it once on first open — just close the notification.

**Recover:** dismiss the notification. It does not reappear in the same workspace volume.

## MaaS Gateway Returns 429

**Affected stage:** Stage 040 (affects all downstream consumers)

**Likely cause:** token-rate-limit budget for the subscription/user/model/hour combination has been exhausted. Each `MaaSSubscription` carries per-model token-rate-limit entries (for example 60M tokens/hour for `devspaces-coding-models`, 1M tokens/hour for a personal subscription's local model).

**Diagnose:**

```bash
oc get tokenratelimitpolicy -n internal-models
oc get tokenratelimitpolicy -n external-models
oc get maassubscription -n models-as-a-service -o yaml | grep -A5 tokenRateLimit
```

**Recover:**

- Wait for the hourly window to roll over, or
- adjust the limit in `gitops/stages/040-governed-models-as-a-service/040-model-access/` files and re-sync `040-model-access`. The budgets and their rationale are in that component's README.

## ose-cli curl Version Does Not Support --retry-all-errors

**Affected stage:** any stage using Job-based hook scripts with `curl`

**Likely cause:** the `ose-cli` image ships curl 7.61, which does not support `--retry-all-errors` (added in curl 7.71). Hook Job scripts that retry on transient failures must use `--retry` alone or a shell loop instead of `--retry-all-errors`.

**Recover:** replace `--retry-all-errors` with `--retry <n>` (retries on connection errors and some HTTP errors) or wrap in a shell retry loop with explicit HTTP status checks.

## API-Key Admin Cleanup Path

**Affected stage:** Stage 040

**Symptom:** orphaned or revoked MaaS API keys need to be cleaned up, but the search endpoint is non-trivial.

**Admin cleanup commands:**

```bash
MAAS_HOST=$(oc get gateway maas-default-gateway -n openshift-ingress \
  -o jsonpath='{.spec.listeners[0].hostname}')
ADMIN_KEY="<admin-api-key>"

# List all keys (returns {"object":"list","data":[...]})
# Note: the name filter parameter is ignored — filter client-side.
# Results include revoked keys and keys from other identities.
curl -sk -H "Authorization: Bearer ${ADMIN_KEY}" \
  "https://${MAAS_HOST}/maas-api/v1/api-keys" | jq '.data[] | {id, name, identity, revoked}'

# Delete a specific key by ID (works cross-identity as admin)
curl -sk -X DELETE -H "Authorization: Bearer ${ADMIN_KEY}" \
  "https://${MAAS_HOST}/maas-api/v1/api-keys/{id}"
```

**Recover:** use the commands above to identify and delete orphaned keys. The search API ignores the `name` query parameter and returns all keys visible to the admin identity — always filter the JSON response client-side.

## Argo CD Reports Synced But The Cluster Has Stale Manifests

**Affected stage:** any (observed twice on 2026-07-15: 050 ConfigMap, 040 LLMInferenceService)

**Symptom:** the Application shows `Synced`/`Succeeded` at the correct git revision, but a resource in the cluster lacks the change; the sync result message says `<resource> unchanged`.

**Likely cause:** the Argo CD repo-server served a stale cached render for the new revision.

**Diagnose:** compare the local render against the live object:

```bash
oc kustomize gitops/stages/<app path> | grep <your change>
oc get <kind> <name> -n <ns> -o yaml | grep <your change>
```

If git and the local render have the change while the live object does not — and the app claims Synced at the right SHA — it is the stale cache.

**Recover:** hard refresh, then sync:

```bash
oc annotate applications.argoproj.io <app> -n openshift-gitops \
  argocd.argoproj.io/refresh=hard --overwrite
```

Auto-sync apps re-sync on their own after the refresh; manual apps need a Sync click. Root cause in the repo-server cache is not yet identified.

## Model Rollout Deadlocks With The New Pod SchedulingGated

**Affected stage:** Stage 040 (any LLMInferenceService config change while GPU quota is fully allocated)

**Symptom:** after a spec change, the new kserve pod sits in `SchedulingGated` with gates `kueue.x-k8s.io/admission`; the old pod keeps running. The Kueue Workload says `insufficient unused quota for nvidia.com/gpu ... 1 more needed`.

**Likely cause:** rolling update with replicas=1 while the ClusterQueue's GPUs are all admitted — the new pod cannot get quota until the old one releases it, and the old one waits for the new one to become ready.

**Recover:** delete the old pod to free its GPU:

```bash
oc get workload -n internal-models | grep <model>
oc delete pod -n internal-models <old-kserve-pod>
```

Kueue admits the gated pod immediately; expect the usual model load time. If a crash-looping pod holds the quota (bad config baked into its spec), delete that one — its ReplicaSet will not recreate it once the new ReplicaSet's pod is admitted and ready.

## Pipeline Or Workspace Pods Evicted For Ephemeral Storage

**Affected stage:** any pipeline or workspace scheduling onto a modelcar-hosting CPU node

**Symptom:** a TaskRun fails with `The node was low on resource: ephemeral-storage`; the node sits at ~85% disk with kubelet image GC oscillating at the threshold.

**Likely cause:** cached container images — multi-GB modelcars plus accumulating build/task images. Per-pod ephemeral usage is usually innocent (verify via the node's `stats/summary`).

**Recover:** prune unused images on the pressured node:

```bash
oc debug node/<node> -- chroot /host sh -c 'crictl rmi --prune'
```

Caveats: `--prune` never removes in-use images (a modelcar backing a running scheduler stays); if the debug pod itself fails with "container not available", the node is too full to pull the tools image — wait for kubelet GC to free a little headroom and retry. `DeadlineExceeded` errors on large image deletions are harmless. Structural fix: the 200GiB worker-disk resize (backlog).

## SonarQube Gate Fails On new_coverage 0% Despite Passing Tests

**Affected stage:** Stage 070 (any Quarkus app in the pipeline)

**Symptom:** `new_violations` is 0, tests run green in `maven-build`, yet the gate fails `new_coverage: 0.0 < 80`.

**Likely cause:** the application produces no coverage report — SonarQube reads "no data" as 0%. Prompting an AI (or a human) for more tests changes nothing.

**Recover:** wire coverage into the build. For Quarkus: `io.quarkus:quarkus-jacoco` dependency (test scope) plus `<sonar.coverage.jacoco.xmlReportPaths>target/jacoco-report/jacoco.xml</sonar.coverage.jacoco.xmlReportPaths>` in the pom (coolstore fix: `7236899`). A plain jacoco-maven-plugin agent fights Quarkus class transformation — use the extension.

## Usage Tab Shows "Loki query_range error: 404 ... secret usage-logs-all-secret attached doesn't exist"

**Affected stage:** Stage 010 usage logs (Loki) and Stage 040 MaaS; the admin **Usage** tab under Observability

**Likely cause:** The MaaS controller generates the Perses datasource `usage-logs-all`, and the Perses operator should
create the Perses secret `usage-logs-all-secret` for it. Observed on the fresh OpenShift 5.0 cluster (2026-12-22), cause
not proven: the controller applied the datasource while the Perses operator's conversion webhook failed certificate
verification (`maas-controller` log: `conversion webhook for perses.dev/v1alpha2 ... x509: certificate signed by unknown
authority`), and the secret was never created. The recreated datasource also reads back without the `client` block the
controller applies, yet works, so the missing block alone does not explain the 404. **My Usage** uses `usage-logs-multi-tenancy` and its own secret, so it can work while **Usage** fails.

**Diagnose:**
```bash
oc exec -n redhat-ods-monitoring data-science-perses-0 -- \
  curl -s http://localhost:8080/api/v1/projects/redhat-ods-monitoring/secrets | jq -r '.[].metadata.name'
oc logs -n redhat-ods-applications deploy/maas-controller --since=24h | grep -i 'usage-logs\|conversion webhook'
```
`usage-logs-all-secret` missing from the list confirms it.

**Recover:** Let the MaaS controller recreate the datasource (it owns it; nothing in Git declares it):
```bash
oc delete persesdatasource usage-logs-all -n redhat-ods-monitoring
oc rollout restart deploy/maas-controller -n redhat-ods-applications
```
Rerun the first diagnose command until `usage-logs-all-secret` is listed, then reload the **Usage** tab. The restart
can log a few `maas-gateway-auth` update conflicts in its first seconds; check that `oc get authpolicy -A` still
reports Enforced.

## Usage Dashboard Shows Zeros Or Gaps (Limitador PodMonitor Churn)

**Affected stage:** Stage 040 observability

**Symptom:** the RHOAI Observability Usage tab intermittently shows zero tokens; `authorized_hits` instant queries return no data while limitador's own `/metrics` endpoint has the counters.

**Likely cause (two distinct):**

1. Before the first Kuadrant reconcile enables observability, no `kuadrant-limitador-monitor` PodMonitor exists at all — nothing scrapes the per-user metrics.
2. The kuadrant-operator deletes and recreates that PodMonitor every ~10 minutes on its resync (log signature: `event logger ... eventTypes:{"delete":1}` followed by `ObservabilityReconciler "create object" v1.PodMonitor`), causing brief scrape gaps. RFE candidate.

Also verify the boring explanation first: a short "Last 30 minutes" window with genuinely no model traffic correctly shows zeros — check `sum(increase(authorized_hits[30m]))` in Thanos before suspecting the pipeline.

**Recover:** for (1), ensure `spec.observability.enable: true` on the Kuadrant CR (it is, in git) and wait for the operator reconcile. For (2), no configuration fix exists on our side; widen the dashboard time window.

## External Models Missing From Per-Model Token Consumption

**Affected stage:** Stage 040 observability

**Symptom:** `minimax-m2` and `qwen3-235b` never appear in the Usage tab's Token Consumption table even during active use.

**Likely cause:** the ExternalModel route policy exports request counters with subscription/user labels but no `model` label and no token-usage counters — the wasm usage-extraction pass (`--enable-force-include-usage`
+ model descriptor) is wired only for LLMInferenceService kserve routes in
this RHOAI 3.4 MaaS build. Enforcement is intact (request limits + defined token budgets); per-model token visibility is not. RFE candidate.

**Diagnose:**

```bash
oc port-forward -n kuadrant-system svc/limitador-limitador 18080:8080 &
curl -s http://localhost:18080/metrics | grep minimax
```

**Recover:** no platform-side fix; track via the subscription-level counters and the maas-rhdp provider's own accounting.

## External Model Streaming Resets Through The MaaS Gateway ("Connection reset by server")

**Affected stage:** Stage 040 external models (minimax-m2, qwen3-235b, gpt-4o-mini)

**Symptom:** streaming chat completions through the gateway stall (client sees nothing for ~60s, then "Connection reset") or die mid-stream around 310KB; the identical request sent directly to the upstream provider completes cleanly. Short non-streaming requests work.

**Root cause (RHOAI 3.4 known issue):** Ingress Payload Processing (IPP) — the operator-owned `payload-processing` ext_proc (gateway-api-inference-extension BBR) — buffers response bodies (`response_body_mode: FULL_DUPLEX_STREAMED`) for **external models that have no native OpenAI specification**, to translate those APIs into OpenAI-compatible SSE. In 3.4 that response processing is applied to those external routes even when the upstream is already OpenAI-compatible, so streamed SSE is held and arrives as one end-of-response burst; the client (OpenCode's Bun `fetch`) times out at ~60s. **Internal vLLM models (`qwen3-6-27b`) stream through the gateway.** `gpt-4o-mini` is unaffected. MiniMax was the affected external model and is not deployed (`OPERATIONS.md` §269). Do not read this paragraph as "IPP buffers ALL gateway traffic" — that overstatement is what made a KServe bypass look load-bearing. Red Hat KB: "MaaS streaming responses buffered through gateway (RHOAI 3.4)"; product fix planned for 3.5.

**Diagnose:**

```bash
GW=$(oc get pods -n openshift-ingress -l gateway.networking.k8s.io/gateway-name=maas-default-gateway -o jsonpath='{.items[0].metadata.name}')
# Envoy access log: 200 DC downstream_remote_disconnect, bytes_sent 0, ~60s duration
oc logs -n openshift-ingress "$GW" -c istio-proxy --since=30m | grep chat/completions | tail -3
# IPP present on the gateway (count > 0 = active); compare stream direct-to-endpoint (works) vs via gateway (buffers)
oc exec -n openshift-ingress "$GW" -c istio-proxy -- pilot-agent request GET config_dump | grep -c ext_proc.bbr
```

**There is NO viable RHOAI 3.4 gateway fix for clusters that use external models.** All three approaches were tested live on 2026-07-20 and each is worse than the buffering — do NOT re-attempt them:

| Attempt | Result |
|---|---|
| KB `ipp-disable` — separate EnvoyFilter, `operation: REMOVE` the bbr filter | **External models 404** — they need BBR for body-based routing + API-key injection. The KB is explicitly "internal models only (no External Models)." |
| Separate filter, `MERGE` `response_body_mode: NONE` + `SKIP` | No-op — `NONE` is the protobuf zero-value a MERGE silently drops — AND the resulting `FULL_DUPLEX_STREAMED`+`SKIP` listener is invalid → istiod NACK → **gateway crashloop** (all MaaS down). |
| Separate filter, `REPLACE` bbr with `response_body_mode: NONE` | **All traffic 504** — breaks the ext_proc full-duplex contract; `failure_mode_allow: false` then fails every request. |

**Resolution (RHOAI 3.4):** do NOT patch the gateway; never edit the operator-owned `payload-processing` filter (the MaaS controller reverts it). Use **internal** models (`qwen3-6-35b-a3b`) for streaming-dependent flows (OpenCode's spec-kit cycle) — they stream cleanly. External models (`minimax-m2`, `qwen3-235b`) stay usable for **non-streaming / short** requests. Apply the product fix on the RHOAI 3.5 upgrade (BACKLOG).

## Red Hat Registry Outage Starves Scaffolded-Project Provisioning

**Affected stage:** Stage 070/070 (project-provisioner, seed runs, any pipeline building from UBI base images)

**Symptom:** freshly scaffolded projects get no credentials and no seed PipelineRun; the provisioner CronJob's `lastSuccessfulTime` stops advancing; pods show `ErrImagePull` with `503 Service Unavailable` from registry.redhat.io, or a seed run fails at `build-and-push` with `502 Bad Gateway` from registry.access.redhat.com.

**Likely cause:** transient Red Hat registry outage. The provisioner ran `ose-cli:latest` with the implicit Always pull policy, so every 2-minute tick required a live registry even though nodes cache the image (fixed: `imagePullPolicy: IfNotPresent`, `631c8be`).

**Diagnose:**

```bash
oc get cronjob project-provisioner -n app-platform-build -o jsonpath='{.status.lastSuccessfulTime}'
oc get pods -n app-platform-build | grep provisioner
curl -s -o /dev/null -w '%{http_code}' https://registry.access.redhat.com/v2/
```

**Recover:** nothing to fix once the registry returns — provisioning self-heals on the next tick. If a seed run failed mid-outage, delete it; the zero-runs guard re-seeds automatically:

```bash
oc delete pipelinerun <name>-seed-<hash> -n <name>-dev
```

Stuck pre-fix Jobs (pull policy Always baked into their pods) must be deleted for the CronJob to mint fresh ones.

## Stage 070 correction sync and credential maintenance

A Bound `sonardb-data` claim can retain its defaulted storage class in an old client-side apply annotation. The source names no class, so the claim keeps the default class it was bound with. For a migration failure, compare the UID and entire live spec first; the standard `oc apply set-last-applied` operation may repair only the stale apply metadata. Never delete the claim, clear its binding, or edit its storage class to force a sync.

A successful native operation with overall Progressing health can mean OLM is still installing a newer patch. Inspect the Subscription and its InstallPlan; do not weaken the Healthy requirement or approve an arbitrary CSV. Every Stage 070 operator uses Automatic approval on its versioned channel, except MTA, which is held at `mta-operator.v8.3.4` with Manual approval and an allowlist hook (`BACKLOG.md`, "MTA held at 8.3.4"); a newer MTA InstallPlan waiting for approval is that hold working.

The operator rotation tool uses GitLab’s `application_name`/`callback_url` response fields and Argo’s `rhdh:apiKey` token subject. It validates replacement identity, authority and expiry before storing the new credential. Keep its failed report and investigate a refusal; do not repeat the rotation blindly or remove its exact-source/Healthy guard.

## Stage 070 GitLab project enrollment is pending

GitLab Self-Managed disables importers by default. HTTP403 while creating a project with `import_url` and an empty `import_sources` means Repository by URL is unavailable. Trusted bootstrap enables only the `git` importer. Other import methods and public signup stay disabled; local-network request restrictions are unchanged. The normal sync retries the preserved imports rather than deleting projects.

Bootstrap also disables GitLab's inherited Auto DevOps default: this platform uses Tekton for builds, not pending Auto DevOps jobs without a GitLab runner. Project membership and repository permissions are unaffected.

Golden archive validation checks the full file inventory for unsafe paths and debris, then enforces the 10 MB bound on the actual API commit actions. A large mostly unchanged tree must not be treated as a full republish. Oversized actual changes still refuse before publication. Platform mirror fast-forwards use the native GitLab Route prefix `gitlab-gitlab-system.` and retain the declared platform repository path.

GitLab 19 rejects usernames beginning with `ai-`, `ai_`, `duo-` or `duo_`. Platform personas `ai-developer` and `ai-admin` therefore use GitLab account names `platform-developer` and `platform-admin`. SSO remains bound to each original verified OIDC subject. Enrollment uses the trusted portal-to-account ID/name mapping and refuses a missing mapping, foreign account or insufficient membership. Do not rename the OpenShift users or enable email-only automatic account linking.

SonarQube 26.9 refuses an initial password lacking a special character. The setup Job now generates all required character classes, persists a pending `sonarqube-admin` credential before the API change, and verifies it on every retry. A timeout or interrupted Job preserves that credential. If neither the pending credential nor the default authenticates, reconcile the existing credential explicitly; do not reset the database or generate another password blindly.

If MTA's proxy reports that `qwen3-8-27b` is unavailable, compare its configured ID with authenticated MaaS `/v1/models` metadata. Both the Tackle proxy and native Gateway use `publishers/internal-models/models/qwen3-8-27b`. Metadata discovery and proxy startup can be checked while model replicas remain zero; that does not qualify inference.

If SonarQube's StatefulSet is refused for an invalid version label containing `@sha256:`, keep the friendly tag in chart values and the digest in the chart image lock. The renderer pins the actual container image separately. A digest belongs in the image reference, not in the chart's version label. Verify the rendered StatefulSet with a server dry-run before restarting the native sync.

If the MTA AI hook can patch but gets Forbidden reading `mta` or `maas-qwen`, retain named-resource bounds and add GET: the patch client reads the object first. Its Role needs get/patch only for these two names. The MTA launcher link must also be installed before the SSO hook patches it; placing the link in a later wave deadlocks the first sync.

If a project Application is refused by its AppProject source allowlist, compare the actual GitLab Route host with the committed pattern. This installation uses OpenShift's generated `gitlab-gitlab-system.<ingress-domain>` host. The allowlists retain the platform/delivery group restrictions and the admission policy additionally requires the trusted release's exact URL and revision. Do not broaden the repository allowlist to all sources.

If the GitLab storage hook gets HTTP 400 while setting the temporary-backup bucket policy, read the bound backup `ObjectBucket` identity. NooBaa assigns an account suffix, so constructing an email from the bucket name is incorrect. The bootstrap reads only `obc-gitlab-system-gitlab-backups`, verifies its bucket binding and uses its account ARN. The policy grants only that backup account access to the temporary bucket. Do not replace it with a wildcard principal or storage-administrator credentials.

If a first GitLab sync reports retired `batch/v1beta1`, `policy/v1beta1` or `autoscaling/v2beta1` APIs, regenerate with the committed chart capability lock. A Kubernetes version alone does not populate Helm's offline kind-specific API capabilities. The renderer explicitly supplies stable CronJob, PodDisruptionBudget and HPA APIs; do not patch only an HPA's version because its metrics shape must also change. Publish the regenerated resources and restart the native full sync, including hooks.

If admission type-checking reports unknown `PipelineRun` parameters or inline-spec fields, do not loosen the policy or grant project bootstrap identities platform provisioning rights. Tekton preserves these fields without CEL-accessible types. Project bootstrap has no platform `PipelineRun` create grant; admission also denies that principal. The trusted enrollment coordinator dispatches the exact migration request only after the pinned native project Application is Healthy, Synced and Succeeded, and refuses a mismatched existing request. Check policy `status.typeChecking.expressionWarnings` and real server dry-run denials before resuming enrollment.

**Affected stage:** Stage 070 GitLab release; earlier GitHub dispatcher guidance is superseded.

Inspect the publisher-created confidential enrollment issue and the `project-provisioner` CronJob log in `app-platform-build`. Enrollment requires the registered workload group, the exact project ID and the repository's immutable initial commit. An archived project is retired and must not recreate resources. Never substitute a later SHA or manually mark enrollment successful.

If the issue is still pending, inspect the project Application, pipeline, `sonarqube-credentials` presence, project webhook Route and immutable registration. The initial build is deliberately not seeded until tooling and scanner credentials exist. Missing or foreign registration is a refusal, not a reason to create broader credentials.

For a later push, inspect the project's EventListener and core interceptor logs. The GitLab token, project ID, clone URL, `refs/heads/main` and nonzero checkout SHA must all match. Duplicate events select the same PipelineRun identity. A webhook does not have namespace, Secret or project-provisioning permission.

For browser access failures, verify the platform realm's GitLab client, the subject-bound GitLab user membership and Dev Spaces OAuth configuration. Do not print client secrets, PATs or kubeconfigs. Root GitOps source and private child repository access have different credentials.

## Console plugins disappear from the web console

**Symptom:** Console details > Console plugins shows `gitops-plugin`, `odf-console` or `monitoring-console-plugin` as Disabled.

**Cause:** `spec.plugins` on `consoles.operator.openshift.io/cluster` is an atomic list. Any writer replaces it whole, and operators that register a plugin only append their own name, so a rewrite drops the others. Append-only Sync hooks did not prevent this (2026-10-12, 2026-10-13).

**Fix:** Application `010-console-observability` owns the list by server-side apply (`gitops/stages/010-openshift-ai-platform-foundation/010-console-observability/console-plugins.yaml`), and self-heal restores it. To add a plugin, add it to that file and publish; do not `oc patch` the list. `stages/010-openshift-ai-platform-foundation/validate.sh --component 010-console-observability` fails when an installed ConsolePlugin is disabled or missing from Git.

## References

- [OpenShift troubleshooting documentation](https://docs.redhat.com/en/documentation/openshift_container_platform/5.0)
- [OpenShift GitOps documentation](https://docs.redhat.com/en/documentation/red_hat_openshift_gitops/)
- [Red Hat OpenShift AI documentation](https://docs.redhat.com/en/documentation/red_hat_openshift_ai/)
- [Red Hat Developer Hub documentation](https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1)
- [Migration Toolkit for Applications documentation](https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3)

## EvalHub Lighteval Job Completes With Score 0.0 And `BadGatewayError`

**Affected stage:** Stage 050 (EvalHub lighteval adapter `community-lighteval:v0.5.0`, RHOAI 3.5.1)

**Symptom:** A lighteval job (for example Coding v1, `lcb:codegeneration_v6`) reaches `completed` with `codegen_pass@1` 0.0 after a few minutes. The adapter log shows `Error in API call: litellm.BadGatewayError ... Post "https://maas.<domain>/v1/chat/completions"` and `API call failed after N attempts, returning empty response`; the sidecar log shows `Error proxying model request` exactly 30 seconds after each `Proxying model request`.

**Likely cause:** Every adapter request to the model goes through the evaluation sidecar, whose model client times out after 30 seconds in this build (`sidecar_config.json` carries `model.http_timeout: null`, and the EvalHub CR exposes no field or environment mapping for it). lighteval sends all 16 LiveCodeBench samples in one request (`n: 16`), and the Qwen 3.8 profile admits two sequences at about 77 tokens/s aggregate, so a request needs 60–400 seconds. The sidecar returns 502, litellm retries, and the benchmark scores empty responses.

**Diagnose:**

```bash
oc get pods -n evaluated-models -l 'job-name' -o name | grep '<job-id-prefix>'
oc logs -n evaluated-models <pod> -c sidecar | grep -E 'Proxying model request|Error proxying model request'
oc get cm -n evaluated-models <job-id-prefix>-...-spec -o jsonpath='{.data.sidecar_config\.json}' | jq .model
```

**Recover:** Keep each request under 30 seconds: the Stage 040 Qwen 3.8 profile admits 16 concurrent sequences (since 2026-10-09) (a 16-sample request then takes about 14 seconds), keep the helper's code-only system prompt and 512-token cap, and bound the job with `--num-examples` so it ends inside the adapter's one-hour limit. If every sample reports `finish_reason: length` with empty content, the model is serving thinking mode by default (Qwen 3.6): the adapter cannot pass `enable_thinking` per request and Qwen 3.6 ignores `/no_think`, so the server default must be non-thinking with the card's non-thinking sampling, as on Qwen 3.8. Delete the zero-score probe (`DELETE /api/v1/evaluations/jobs/<id>?hard_delete=true`) and its MLflow run so comparisons stay clean. The timeout itself is a Red Hat item (BACKLOG).

## EvalHub LightEval Job Fails At Start With `HfApi.list_models` TypeError

**Affected stage:** Stage 050 (built-in `lighteval` provider, `community-lighteval:v0.5.4`, RHOAI 3.5.3)

**Symptom:** Every LightEval job, for example LiveCodeBench in the qualification pipeline's `livecodebench` step, fails within a few minutes and before the first model request. The job message shows `LightEval CLI failed with exit code 1` and ends with `TypeError: HfApi.list_models() got an unexpected keyword argument 'model_name'` after `--- LOADING TASKS ---`. The model URL makes no difference. With `huggingface-hub` held below 2, the job generates every sample and then fails in `--- COMPUTING METRICS ---` with `TypeError: Strings must be encoded before hashing` from `lighteval/logging/info_loggers.py`.

**Likely cause:** RHOAI 3.5.3 moved the six community EvalHub providers from `quay.io/evalhub/community-*:v0.5.0` to `v0.5.4`. The `v0.5.4` LightEval image pins `lighteval==0.13.0` but not `huggingface-hub`, so its rebuild on 2026-11-02 installed `huggingface-hub` 2.x, which removed the `model_name` argument, and `xxhash` 4.x, which hashes bytes only. lighteval 0.13.0 imports every task module when it starts, and the `mix_eval` judge check calls `list_models(model_name=...)` at import; its info logger passes strings to `xxhash.xxh64()`. eval-hub-contrib `main` pins both (`huggingface-hub>=0.30.2,<2` from #232, `xxhash>=3.0.0,<4`); the `v0.5.4` branch pins neither.

**Diagnose:**

```bash
oc get csv -n redhat-ods-operator | grep rhods
oc get cm evalhub-provider-lighteval -n evalhub -o jsonpath='{.data.lighteval\.yaml}' | grep image:
# The failed job's message names the TypeError:
curl -sk -H "Authorization: Bearer $(oc whoami -t)" -H "X-Tenant: evaluated-models" \
  "https://$(oc get route evalhub -n evalhub -o jsonpath='{.spec.host}')/api/v1/evaluations/jobs/<job-id>" \
  | jq -r .status.message.message | grep -E 'TypeError|LOADING TASKS'
```

**Recover:** The built-in provider ConfigMap is operator-owned, so the repository runs LiveCodeBench on its own provider `lighteval-coding` (`050-evaluation-content/edd/lighteval-coding-provider.yaml`): the same `v0.5.4` image pinned by digest, with an entrypoint that installs `huggingface-hub>=0.30.2,<2` and `xxhash>=3.0.0,<4` before `python main.py`. The job pod downloads the two packages from PyPI at start. Drop the install once a `v0.5.x` image carries the pins.

## Model Catalog Safety And Security Insights Tab Spins Forever

**Affected stage:** Stage 050 (Eval Hub dashboard extension on the Stage 030 model catalog), RHOAI 3.5.1

**Symptom:** On a validated model's detail page, **Performance insights** works but **Safety and security insights** shows only a spinner. The Eval Hub UI pod logs `Access forbidden ... user does not have permission to access EvalHub in this namespace` for `GET /api/v1/catalog/sources/<source>/security_artifacts/<model>?namespace=rhoai-model-registries`.

**Likely cause:** The tab is served by the Eval Hub BFF, which runs the documented tenant authorization (SubjectAccessReview for `get` on the virtual resource `evaluations.trustyai.opendatahub.io` in the request namespace) on every namespaced call, and the model catalog page passes its own namespace. Users who only hold Eval Hub access in their project (`evaluated-models`) get 403 in `rhoai-model-registries`, and the 3.5.1 tab renders a 403 as a spinner rather than an error. The data itself is fine: the model-registry BFF returns the model's security artifacts.

**Diagnose:**

```bash
oc logs deploy/eval-hub-ui -n redhat-ods-applications --since=1h | grep -i 'permission to access EvalHub'
# The virtual resource is not served, so `oc auth can-i` misparses it; ask the API the way the BFF does:
oc create -f - -o jsonpath='{.status.allowed}' <<'EOF'
{"apiVersion":"authorization.k8s.io/v1","kind":"SelfSubjectAccessReview","spec":{"resourceAttributes":{"group":"trustyai.opendatahub.io","resource":"evaluations","namespace":"rhoai-model-registries","verb":"get"}}}
EOF
```

**Recover:** Stage 050 `tenant/catalog-insights-role.yaml` and `catalog-insights-rolebinding.yaml` grant `get` on `evaluations` in `rhoai-model-registries` to `rhods-admins` and `rhoai-developers`; sync Stage 050 and reload the tab. Models that Red Hat has not scanned show "No safety and security insights" by design. Upstream still applies the tenant check to this route, so keep the grant until the dashboard exempts it.

## Model Catalog crash-loops after a cluster reboot (source load error in the dashboard)

**Symptom:** the RHOAI dashboard Models → Catalog tab shows "Model catalog
source load error"; `model-catalog` pod in `rhoai-model-registries`
crash-loops (`relation "Type" does not exist (SQLSTATE 42P01)` in the
`catalog` container logs) while `model-catalog-postgres` runs fine.

**Root cause (observed 2026-07-25, cluster-kjbwr):** a reboot interrupted
the catalog's EmbedMD schema migration AND orphaned its Postgres-row
leader lock. Two independent blockers result: golang-migrate refuses to
run on a dirty database (`schema_migrations.dirty = t`), and schema
migrations only run on the elected leader — but the `locks` table row
`catalog-leader` is still owned by the dead pre-reboot session, so the
restarted pod waits forever for types the leader would have created.

**Recovery (both steps needed):**

```bash
# 1. clear the dirty migration flag (safe: Postgres DDL is transactional,
#    the interrupted migration rolled back)
oc exec -n rhoai-model-registries deploy/model-catalog-postgres -- \
  psql -U catalog_user -d model_catalog \
  -c "UPDATE schema_migrations SET version = version - 1, dirty = false WHERE dirty;"
# 2. release the stale leader lock
oc exec -n rhoai-model-registries deploy/model-catalog-postgres -- \
  psql -U catalog_user -d model_catalog \
  -c "DELETE FROM locks WHERE name = 'catalog-leader';"
```

The next crash-loop restart acquires leadership, completes the migrations
(version 25, 17 tables when healthy), and re-ingests the catalog sources
("redhat_ai_validated_models: loaded 74 models" in the logs). No PVC or
schema reset needed — the catalog database is derived data, but archived
registry records live in the separate demo-registry database, so prefer
this surgical recovery over drops.


## Stage 130 run-resource refusal

`RUN_RESOURCES_UNASSIGNED` after stamping means the resource declaration is
missing; restore the assigned declaration, never downgrade the run to legacy.
`RUN_RESOURCES_RECEIPT_MISMATCH` also checks the actual workspace, receipt port
and engine, and the original scaffolding commit. Missing/shallow Git history
must be retrieved before that binding can be verified; do not replace the receipt.

`RUN_RESOURCES_BUSY` names the holder TaskRun in `migration-run-<run>-lock`.
Wait for the owner to finish. A killed task may leave the lock: prove the holder
and its pod are stopped before platform cleanup. A `retiring` receipt permits
only retirement recovery; a `retired` identity is never provisioned again.
See [Stage 130 run isolation](OPERATIONS.md#stage-080-run-isolation) for the qualification requirements.

### Correct Secret mounts but failed workspace identity isolation

The 2026-09-22 live demonstration found that both actual workspace service
accounts could read the other run's database Secret. `devworkspace-default-role`
grants namespace-wide Secret access, ConfigMap writes, pod execution and
DevWorkspace updates. Targeted automount only selects what enters a workspace;
it does not remove these API permissions. Inspect the actual worker identity
and its bindings, not the namespace's `default` service account. Use name-only
output for read probes; never print Secret data or tokens.

Keep `workspace_identity: FAIL` on the 2026-09-22 v10 measurement. The Operator
deferred this hardening for the controlled v10 experiment; its launch preflight
warns on that measured failure while retaining the other checks. That exception
makes no claim of worker security confinement.

The Stage 070 GitOps repair (per-run `<run>-worker` ServiceAccount selected by
destfile pod-overrides; operator-owned `devworkspace-default-role` unpatched)
is described in [Stage 130 run isolation](OPERATIONS.md#stage-080-run-isolation).
Do not hand-edit the operator-reconciled default role or broaden another
identity to make startup pass. Restricting new workers does not revoke existing
legacy `workspace*-sa` accounts. Verify startup and restart credentials on
fresh disposable workspaces after sync, then requalify all 13 isolation checks. DWO
`serviceAccount.disableCreation` still binds the named account to the default
role and is not the repair.

The September 23 `iso-worker-a` trial failed postStart with exit 137, which DWO
labelled a timeout. Retained events show tooling failing within seconds of
start; that does not establish timer expiry or OOM. Use Dev Spaces **Open in
Debug mode** and preserve hook output, admitted lifecycle, exit status, events,
and controller logs before another attempt. DWO reads the metadata annotation
set by that action; a devfile `debug-start` attribute does not enable it.
Never patch MaaS hostAliases during startup. The guarded route helper now
requires a stopped workspace for changes.

### Restricted pod account but human CLI identity after restart

If the pod uses `<run>-worker` but `oc whoami` becomes the human developer
after Ready, inspect kubeconfig **user names and auth field names only**.
Dev Spaces 3.30.1 Dashboard merges a human login after startup. Migration
workspaces require the dedicated ephemeral `/home/user/.kube` directory mount
in the current factory devfile; a one-time replacement config is insufficient.
Recheck the pod identity, CLI credentials and cross-run access after restart.
A previously passing initial matrix does not qualify this failure.

### Migration source initializer refuses its PVC

`SOURCE_INPUT_REFUSED` means the retained checkout is changed, incomplete, or
missing its `.git/rhoai3-source.json` receipt. Preserve the initializer log and
volume. A successful clone followed by Git's `dubious ownership` error requires
the template's exact-path trust setting, not a wildcard `safe.directory`.
`SOURCE_INPUT_NOT_READONLY` is a mount failure: inspect the admitted worker's
`/projects/legacy` volumeMount and all runtime aliases. Do not substitute chmod
for the read-only mount. A failed disposable probe can be replaced by a fresh
run after retaining its evidence; never erase an official run to hide the failure.

### Pipelines 1.22.6: template publishes but provisioning never starts

Historical: Pipelines 1.24 ships `config-triggers-core-interceptors` again (owned by `TektonInstallerSet trigger-main-static-*`), and the Git workaround below was removed on 2026-10-15. Keep this entry for a future release that omits the map.

Inspect the Triggers controller, webhook and core-interceptors deployments in
`openshift-pipelines`, plus the project EventListener `gitlab` in `<project>-dev` (the central `el-app-platform-listener` in `app-platform-build` no longer exists).
The 2026-09-22 update omitted `config-triggers-core-interceptors`, which every
new binary requires. The resulting crashes leave ClusterInterceptor CA bundles
empty and may leave the EventListener's old Ready condition stale.

The Stage 070 GitOps workaround supplies the default from the exact shipped
[Triggers revision](https://github.com/openshift-pipelines/tektoncd-triggers/blob/72ad4eda38d96540182c6bf98fa12565ab5bab46/config/interceptors/config-core-interceptors.yaml).
After sync, require TektonConfig Ready, ready deployment replicas, populated
interceptor CA bundles and a real signed scaffolding delivery. A template's
successful repository creation does not prove its webhook was delivered. Never
replace the event test with a manually created migration provisioning run.

The same upgrade rejects status updates for old EventListeners whose referenced
bindings omitted `kind`. The dispatcher now declares `kind: TriggerBinding`
explicitly on each namespaced reference. After the controllers recover, inspect
reconciliation errors as well as pod readiness; an old status is not proof that
the current trigger definition was admitted.

### Migration provisioning exits 137 before its receipt

Inspect the provisioning TaskRun's terminated reason. The first isolation run
was `OOMKilled` with a 256Mi step limit during CLI startup/discovery. The Task
now requests 256Mi and has a 1Gi limit; this is separate from database sizing.
Preserve the failed TaskRun. If its per-run lock exists, prove the holder TaskRun
and pod are stopped before releasing it. A failed task is not a provisioning
receipt and must not be bypassed with manually created database resources.

### Stage 130: accepted compile repair leaves no successor

An ACCEPTED step can be followed by a nonzero `advance.py` exit if its replan
cannot admit the next unit. On v10, `UNIT_OVERSIZE` described seven repository
fragments owing 16 methods, beyond the old eight-symbol limit; the board was
idle after the accepted compile-zero commit. Preserve that commit and receipt.
ADR-024 amends only the complete fragment-set symbol limit to 16. Install the
tested harness at an idle boundary, then record the decision amendment through
`operator-step.py --no-mint` with the operator, ADR and reason. Require its
commit, known remeasurement, ADMITTED result and a clean product tree before
K4 mints the successor. Do not bypass admission, discard inventory rows or
call the migration complete. Sets beyond 16 symbols or 20 files/160 sites
still refuse.

If a worker is rejected for an out-of-scope `decisions.yaml`, check whether an
Operator left an uncommitted amendment before dispatch. That happened on v10
packaging attempt `t_42192320`: the installation manifest recorded ADR-024,
but the accepted product baseline did not. The scope guard correctly reverted
the amendment with the candidate. Preserve the rejection and inspect the
current tree before intervening; a clean retry must not be interrupted on the
assumption that the dirty amendment remains. Record the amendment at the next
idle boundary, without committing a worker's candidate or resetting attempts.

### Stage 130: a diagnostic-family repair is pending despite lower compile errors

**Symptom:** `VERIFICATION_PENDING cause=unassessable-scope` says a sealed file
could not fully resolve, although the retired symbol's diagnostics disappeared.
On v10 the Profile unit reduced 233 compiler errors to 203; unrelated errors in
two files made four inventory rows inconclusive.
The validation-package unit then hit the same boundary in seven controllers
whose separate `@CrossOrigin` references were unresolved.
The sorting unit exposed the inherited-type case in Pet/Owner: resolved ancestor
names can prove namespace absence even while unrelated field errors remain.

**Check:** inspect the pending row in `verification/loop/steps.json`, its sealed
scope and `scope_assessment` (new receipts). Older receipts contain only the first
three failures in `reason`. A lower count alone is insufficient to accept.

**Recover:** the assessor now accepts a diagnostic-family absence proof from a
complete javac syntax scan. A parse error, missing scan or remaining retired name
still refuses. Packages require qualified names, not the package's last segment;
inherited type names require their own resolved ancestor chain, and unknown
ancestry/static imports still refuse. Install the tested
repair only while the worker is stopped,
restore the retained candidate through `restore-pending.py`, then unblock that
same card for verification and advance. Do not broaden its write set, mint a new
budget, waive the assessment, or repeat the product edits.


## Stage 070 `configure-mta-ai` gets 403 minting the MaaS key

**Affected stage:** Stage 070, `070-mta`, while `qwen3-8-27b` is stopped (for example parked for a Stage 050 qualification run). The hook `configure-mta-ai` fails each attempt with HTTP 403 on `POST /maas-api/v1/api-keys`, and `070-mta` retries without success. `deploy.sh` waits on `070-mta`, so `070-gitlab` and `070-rhdh` wait too.

**Likely cause:** MaaS mints a key only for a subscription whose model serves. A stopped LLMInferenceService loses its HTTPRoute, MaaSSubscription `mta-migration-ai` turns Failed, and `maas-api` refuses with `requested model is unhealthy in subscription`. The same refusal applies to any first key for a subscription that grants only stopped models. A key that already exists keeps its record; the hook keeps an `active` key without minting.

**Diagnose:**
```bash
oc get llminferenceservice qwen3-8-27b -n internal-models -o jsonpath='{.metadata.annotations.serving\.kserve\.io/stop}{"\n"}'
oc get maassubscription mta-migration-ai -n models-as-a-service -o jsonpath='{.status.phase}{"\n"}'
oc logs -n redhat-ai-gateway-infra deploy/maas-api --since=30m | grep -i 'unhealthy in subscription'
```

**Recover:** Start Qwen when a GPU is free (Stage 050 qualification shutdown in OPERATIONS frees one), wait until the subscription is Active, then re-run the hook:
```bash
oc annotate llminferenceservice qwen3-8-27b -n internal-models serving.kserve.io/stop-
scripts/stage-apps.sh sync 070 --app 070-mta --resync
```
`070-gitlab` and `070-rhdh` do not need the key: they need only the `mta` Route, so they can be deployed first with `scripts/stage-apps.sh apply`, `sync` and `wait` for each.

## Stage 070 provisioner hooks get 401 from the Keycloak Admin API

**Affected stage:** Stage 070 on Red Hat build of Keycloak 26.6.8 or later. `job-configure-mta-platform-sso` (and the GitLab and Developer Hub hooks that use `stage070-*-provisioner`) fail with `curl: (22) ... 401`, although the client-credentials token is issued, carries the expected `realm-management` roles and its signature is valid. Keycloak logs no event for the rejection.

**Likely cause:** From 26.6.8 the Admin REST API requires the token to carry the built-in `kc-admin-api` client scope and its audience (RHBK 26.6 Upgrading Guide, "Admin REST API now enforces an audience check"). Keycloak assigns that scope only to `admin-cli` and `security-admin-console`; `configure-scm-identity.py` (`070-identity`) assigns it to the three provisioner clients. They miss it when `070-identity` last ran before that change.

**Diagnose:** decode a provisioner token without printing it and list its claim names; a token that works has `aud` containing `https://<keycloak-host>/admin/realms/platform` and `kc-admin-api` in `scope`.

**Recover:** Sync `070-identity` so its hook assigns the scope, then sync the component whose hook failed:
```bash
scripts/stage-apps.sh sync 070 --app 070-identity --resync
scripts/stage-apps.sh sync 070 --app 070-mta --resync
```

## Stage 070 shared SSO refuses a user or SonarQube login

The application `platform` realm retains existing subjects and delegates sign-in to the base `sso` realm. `Missing, disabled or ambiguous base identity` or `Existing application account is not linked to its base SSO identity` is a refusal to relink an account by name alone. Compare the base `sso` subject with the `base-sso` federated identity stored on the `platform` user before correcting the supported Keycloak link. Do not delete and recreate the application user, reset its password or broadly enable email-based account linking.

For SonarQube, verify its public server URL and `/oauth2/callback/saml`, `sso` metadata issuer, active signing certificate and `login`, `name`, `email` mapper names. After a base SSO signing-key rollover, re-sync Stage 070 so SonarQube receives current signing metadata. Retain the local recovery administrator; do not revoke scanner tokens or turn off authentication to diagnose SAML. Group synchronization remains disabled to preserve existing memberships. See [shared SSO operations and rollback](OPERATIONS.md#shared-base-platform-sso).

## Argo CD applications missing after OpenShift SSO login

OpenShift cluster-admin permission granted directly to a User does not automatically grant Argo CD access through Dex. Argo CD evaluates the group claims in its SSO token. The dedicated OpenShift Group `rhoai-gitops-admins` contains the intended `admin` user; the operator-owned ArgoCD CR maps this group to `role:admin`, with `groups` scope and an empty default policy. It grants no new Kubernetes cluster role and preserves existing Argo mappings.

After membership changes, sign out of Argo CD and sign in again through OpenShift SSO to refresh the Dex token. An existing session may retain its previous group claims. Check the reconciled `argocd-rbac-cm` and use native Argo RBAC checks for the dedicated group; ordinary authenticated and developer groups must remain denied. Do not patch the generated ConfigMap, reset local admin credentials, or repoint the foundation Application to repair SSO visibility.

The targeted 2026-10-05 repair reconciled successfully: the dedicated group passed native application get/sync checks, while `system:authenticated` and `rhoai-developers` were denied. The one deployed foundation Application remained Synced/Healthy at `f38d84c072ee18c38fb21072a6442a1b07d468eb`. These are live group/operator-policy checks; fresh browser-token/UI acceptance remains separate. The supported mapping is described in [Red Hat GitOps 1.23 Dex SSO documentation](https://docs.redhat.com/en/documentation/red_hat_openshift_gitops/1.23/secure-configuring_sso_on_argo_cd_using_dex).


## Lightspeed API unready: Azure application identity not found

The guarded 2026-10-05 11:16 UTC check found Lightspeed 1.1.4 installed but its two API containers unready. `OLSConfig` generation 2 reports `ApiReady=False`; the API deployment is current at generation 5 with zero available replicas. Readiness returns HTTP 503 because the configured Azure OpenAI provider fails Microsoft Entra authentication with `AADSTS700016`. The referenced Secret exists and its `client_id`, `client_secret` and `tenant_id` keys are nonempty. Key presence does not prove credential validity or expiration.

[Microsoft's error reference](https://learn.microsoft.com/en-us/entra/identity-platform/reference-error-codes) identifies this as an application lookup failure in the requested tenant, including a wrong application identifier or tenant. Ask the provisioner/Azure owner to verify the configured registration, tenant and intended Azure OpenAI access. Correct the existing provider inputs through the native Lightspeed configuration/Secret path only after the owner supplies valid values. Do not rotate credentials blindly, switch providers, bypass readiness or patch generated deployments to hide the failure. Keep identifiers and credentials out of logs, Git and chat.

After owner correction, verify native operator reconciliation, `ApiReady=True`, current deployment availability and a bounded authenticated user query. No service repair was performed during this investigation: valid replacement/provider correction was unavailable. The same provider-authentication problem was recorded in the initial environment baseline.

## Lightspeed API unready while Qwen is parked

**Affected stage:** Stage 040 (`040-openshift-lightspeed`), OpenShift Lightspeed 2.0.1

**Symptom:** the console's Lightspeed panel does not answer; `OLSConfig cluster` reports `ApiReady=False` and the
`lightspeed-service-api` containers are running but unready. Observed 2026-11-12 with `qwen3-8-27b` at `replicas: 0`.

**Cause:** the app server's readiness probe calls the default provider. With Qwen parked, MaaS answers
`503 failed to find endpoint candidates for serving the request`, and the app server log shows
`LLM connection check failed`. Lightspeed has one default provider and no failover between providers.

**Diagnose:**

```bash
oc get llminferenceservice qwen3-8-27b -n internal-models -o jsonpath='{.spec.replicas}{"\n"}'
oc get olsconfig cluster -o jsonpath='{.spec.ols.defaultProvider}{"\n"}'
oc logs deployment/lightspeed-app-server -n openshift-lightspeed -c lightspeed-service-api --tail=200 | grep 'LLM connection check'
```

**Recover:** select the external fallback, then return to Qwen once it serves again. The script patches the
`040-openshift-lightspeed` Application (Argo CD reverts a direct `OLSConfig` edit) and waits for `ApiReady=True`:

```bash
./stages/040-governed-models-as-a-service/lightspeed/select-model.sh nemotron
./stages/040-governed-models-as-a-service/lightspeed/select-model.sh qwen
```

While Nemotron is selected, Lightspeed's questions and the cluster resources it reads go to NVIDIA's API; see the
[component README](../gitops/stages/040-governed-models-as-a-service/040-openshift-lightspeed/README.md). Do not point
Lightspeed at GPT-6 Luna: its `rhoai_vllm` provider always sends `top_p`, which Luna rejects with HTTP 400, and its
`openai` provider calls the Responses API, which the MaaS route for Luna does not serve.

## Historical failed control-plane installer pods

The same investigation found five terminal revision-2 installer pods from 2026-09-28: four kube-controller-manager attempts and one scheduler attempt. Successful successor installers exist; all three control-plane nodes run kube-controller-manager revision 7 and scheduler revision 6, with no installation target pending. Operators are Available and not Degraded; all seven nodes are Ready without pressure.

These pods are retained diagnostic history, not active control-plane failures. [OCP 5.0 operator API documentation](https://docs.redhat.com/en/documentation/openshift_container_platform/5.0/discover-cluster_kube_scheduler_operator) describes failed-revision retention. Preserve the native retention policy, revision ConfigMaps and current static pods; no cleanup or control-plane configuration change was justified. Inspect current revisions/operator conditions before interpreting an old `Failed` installer as a running-service defect.

## Observability Dashboards Show Empty GPU, Inter-Token Latency Or Error-Rate Panels

**Affected stage:** Stage 010 observability stack with Stage 040 models, RHOAI 3.5.1

**Symptom:** On **Observe & monitor → Dashboard**, the LLM Utilization tab's GPU utilisation panels are empty while the Cluster tab shows GPU utilisation; the LLM Performance tab's inter-token latency panel is empty; the LLM Traffic tab's error rate is always zero.

**Likely cause:** Product-level mismatches between the shipped dashboards and what the RHOAI collector stores (verified 2026-10-09). The LLM tabs query the `data-science-prometheus-datasource`, which only holds what the `data-science-collector` scrapes from monitors labelled `monitoring.opendatahub.io/scrape=true`; its DCGM job renames `DCGM_FI_DEV_GPU_UTIL` to `nvidia_gpu_utilization_ratio` but that series never arrives (memory, power, clock and temperature do), and the dashboard asks for `accelerator_gpu_utilization`, which only the cluster datasource produces through a user-workload recording rule. The performance dashboard queries `kserve_vllm:time_per_output_token_seconds_bucket`, which vLLM 0.24 no longer exposes (`inter_token_latency_seconds` and `request_time_per_output_token_seconds` exist). The traffic dashboard's error rate uses `inference_model_request_error_total`, but the scheduler ServiceMonitor authenticates with a Secret the collector's target allocator cannot consume, so no scheduler metrics reach the RHOAI store, and the `or vector(0)` fallback renders zero. In user-workload monitoring, the `maas-api-metrics` PodMonitor references a `metrics` port the pod does not expose, and the `maas-controller-metrics` and TrustyAI operator targets are down.

**Diagnose:**

```bash
oc port-forward -n redhat-ods-monitoring svc/thanos-querier-data-science-thanos-querier 10902:10902 &
curl -s 'http://127.0.0.1:10902/api/v1/label/__name__/values' | jq -r '.data[] | select(test("gpu|accelerator|time_per_output|inference_"))'
oc port-forward -n redhat-ods-monitoring svc/data-science-collector-targetallocator 18080:80 &
curl -s http://127.0.0.1:18080/jobs | jq -r 'keys[]'
```

**Recover:** On RHOAI 3.6 the GPU panels need no repository object: the collector's built-in DCGM scrape (`builtinDCGMScrapeEnabled`, job `rhoai-accelerator-metrics`) delivers `accelerator_gpu_utilization`. On 3.5 the panel was fixed by a Stage 020 ServiceMonitor `accelerator-gpu-utilization`, removed on 3.6 because it duplicated the built-in series. The inter-token latency, error rate and user-workload target problems remain Red Hat items recorded in BACKLOG; nothing else in this repository is misconfigured (the DSCInitialization monitoring section, the Monitoring service conditions, the datasources and the scrape labels match the 3.5 guide). The Cluster, Models and Usage tabs and the custom Showback tabs are unaffected.

## Showback Tabs Load Slowly Or Time Out

**Affected stage:** Stage 040 showback tabs on the Stage 010 RHOAI Prometheus, RHOAI 3.5.2

**Symptom:** On **Observe & monitor → Dashboard**, Showback 1 takes close to a minute on a 30-day range, and the **Cost per team** chart stays empty or fails while the tiles and tables fill.

**Likely cause:** The RHOAI Prometheus runs with 1 CPU and 512Mi and its Thanos sidecar with 0.25 CPU. Perses sends every panel query at once; the **Cost per team** chart alone sends six (one per team, so each keeps its fixed colour), each evaluating the whole bill at every bucket. On one CPU they queue and pass the 2-minute Prometheus query timeout. The documented `spec.monitoring.metrics.resources` field of the DSCInitialization does not help on 3.5.2: the operator prunes it as an unknown field.

**Diagnose:**

```bash
oc get monitoringstack data-science-monitoringstack -n redhat-ods-monitoring \
  -o jsonpath='{.spec.resources.limits}{"\n"}{.spec.prometheusConfig.thanosResources.limits}{"\n"}'
oc adm top pod -n redhat-ods-monitoring prometheus-data-science-monitoringstack-0 --containers
```

Limits of `{"cpu":1,"memory":"512Mi"}`, or a sidecar held at its CPU limit while a showback tab loads, confirm it.

**Recover:** Patch the operator-owned MonitoringStack; Prometheus restarts once and the operator keeps the values (measured 2026-11-06: the six chart queries at a one-hour step went from timing out to 37 seconds, and Showback 1 shows its top section in about 16 seconds; on 2026-11-09 raising the sidecar from 1 to 4 CPU cut its CFS throttling during a tab load from 78% to 12%):

```bash
oc patch monitoringstack data-science-monitoringstack -n redhat-ods-monitoring --type merge -p \
  '{"spec":{"resources":{"limits":{"cpu":"4","memory":"2Gi"},"requests":{"cpu":"500m","memory":"512Mi"}},
    "prometheusConfig":{"thanosResources":{"limits":{"cpu":"4","memory":"512Mi"},"requests":{"cpu":"100m","memory":"128Mi"}}}}}'
```

The patch is not in Git: reapply it after a fresh deploy (BACKLOG, *Workarounds still required*). Open the showback tabs once before presenting; later loads are faster.

## Platform Tempo Restarts In A Loop (OOMKilled)

**Affected stage:** Stage 010 tracing stack, traced by Stage 050 qualification runs, RHOAI 3.5.2

**Symptom:** Pod `tempo-data-science-tempomonolithic-0` in `redhat-ods-monitoring` is `2/3` in `CrashLoopBackOff`, the trace queries refuse connections, and Tempo-side traces stop arriving. MLflow traces are not affected: they do not go through Tempo.

**Likely cause:** The operator generates the `TempoMonolithic` with 256Mi, and the DSCInitialization and `Monitoring` resource have no field to change it (`traces` carries only `exporters`, `sampleRatio`, `storage` and `tls`). A Stage 050 qualification run sends thousands of model-server `llm_request` spans: the model servers export every span, because the DSCI `sampleRatio` applies only to the platform's Instrumentation resource. Tempo then runs out of memory while it completes a WAL block. Each restart replays the same block and fails again, so it does not recover by itself (2026-11-12, during the bare Garak scan of run `hwt6n`).

**Diagnose:**

```bash
oc get pod tempo-data-science-tempomonolithic-0 -n redhat-ods-monitoring \
  -o jsonpath='{range .status.containerStatuses[*]}{.name}{" "}{.restartCount}{" "}{.lastState.terminated.reason}{"\n"}{end}'
oc get tempomonolithic data-science-tempomonolithic -n redhat-ods-monitoring -o jsonpath='{.spec.resources}{"\n"}'
oc logs tempo-data-science-tempomonolithic-0 -c tempo -n redhat-ods-monitoring --previous | tail -5
```

`OOMKilled` on the `tempo` container, a 256Mi limit, and a previous log that ends at `completing block` confirm it.

**Recover:** Patch the operator-owned `TempoMonolithic`. Tempo restarts once, completes the block and stays up, and the operator keeps the values. Measured on 2026-11-13: about 430Mi in use at rest after the recovery.

```bash
oc patch tempomonolithic data-science-tempomonolithic -n redhat-ods-monitoring --type merge -p \
  '{"spec":{"resources":{"requests":{"cpu":"100m","memory":"512Mi"},"limits":{"cpu":"1","memory":"2Gi"}}}}'
```

The Tempo operator warns that overriding the configuration could break the deployment; this change touches only the resources. Spans received while Tempo was down are lost. The patch is not in Git: reapply it after a fresh deploy (BACKLOG, *Workarounds still required*).

## Console Perses Models Dashboard Shows No Data, Or Two Models Dashboards

**Affected stage:** Stage 010 observability stack with Stage 040 models, RHOAI 3.5.2

**Symptom:** **Observe → Dashboards (Perses)** in project `redhat-ods-monitoring` lists **Models** twice, and **Models** shows `No data` in every panel.

**Likely cause:** Two Models dashboards are expected. The RHOAI operator (owner `Dashboard/default-dashboard`) generates `dashboard-1-model-admin`, which reads cluster-wide Thanos (`cluster-prometheus-datasource`, port 9091) and filters by a **Project** variable. It also generates `dashboard-1-model`, which reads the tenancy Thanos (`cluster-prometheus-tenancy-datasource`, port 9092) and shows only the namespaces the viewer can access. The RHOAI dashboard (**Observe & monitor → Dashboard**) picks one per user, cluster administrators get the admin one ([Dashboards overview](https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/observe-observability_dashboards)), while the console's Perses list shows both under the same title. They are operator-generated: do not delete or edit them. `No data` means no `kserve_vllm:*` series in the selected range. The vLLM engines are parked (`LLMInferenceService` `spec.replicas: 0`) and the range starts after they stopped: the console opens at **Last 1 hour**, and the **Model deployments** table only lists deployments that report at the end of the range. A **Project** variable with no value (the `All` chip cleared, or loaded while no series existed) also makes every admin-dashboard query match nothing. Scraping itself works: the `kserve-llm-isvc-vllm-engine` PodMonitors in `internal-models` add the `kserve_` prefix the dashboards query. The vLLM InferenceServices in `evaluated-models` (Stage 050) get no such prefix from the platform: if only they are missing, check that ServiceMonitor `evaluated-models-vllm-dashboard` exists there and that the model is not stopped (`serving.kserve.io/stop`).

**Diagnose:**

```bash
oc get llminferenceservice -n internal-models -o custom-columns=NAME:.metadata.name,REPLICAS:.spec.replicas
oc get nodes -l nvidia.com/gpu.present=true
oc get persesdashboard dashboard-1-model dashboard-1-model-admin -n redhat-ods-monitoring \
  -o custom-columns=NAME:.metadata.name,OWNER:.metadata.ownerReferences[0].kind
```

**Recover:** Resume the models (skill `manage-resources`), or pick a time range that covers when they served (for example **Last 6 hours** or **Last 24 hours**), and set **Project** back to **All**. Use the admin **Models** dashboard as a cluster administrator; the other one is for project users.

## Start Evaluation Run Offers No Model To Choose

**Affected stage:** Stage 050 (Develop & train → Evaluations), RHOAI 3.5.1

**Symptom:** On **Start evaluation run**, the **Model** dropdown is empty apart from **Other (External endpoint)**, so a deployed Qwen model cannot be picked.

**Likely cause:** The Eval Hub UI lists `InferenceService` (`serving.kserve.io/v1beta1`) objects in the selected project only. The private Qwen models are `LLMInferenceService` deployments (Distributed Inference with llm-d) in `internal-models`, which that listing never includes, and the evaluation project `evaluated-models` lists only the candidate InferenceServices deployed there (such as `qwen3-8-27b-nvfp4` while it runs). This is a product limitation for production models, not a configuration error.

**Recover:** Evaluate the governed models through the gateway the way the documented REST path does. Choose **Other (External endpoint)** and enter:

- **Endpoint URL:** the MaaS gateway, `https://maas.<cluster domain>` (no `/v1`; the adapter appends it).
- **Model name:** the MaaS model id, for example `publishers/internal-models/models/qwen3-8-27b`.
- **API key secret:** `evalhub-model-auth-maas`, the Stage 050 Secret the sidecar resolves (its `api-key` entry).
- **Benchmark parameters** for LiveCodeBench (lighteval), so a 16-sample request stays inside the sidecar's 30-second limit and the job inside the adapter's hour:

```json
{"provider": "endpoint", "num_few_shot": 0, "num_examples": 120,
 "parameters": {"concurrent_requests": 1, "api_max_retry": 1, "system_prompt": "Answer with the complete Python program in a single ```python code block and nothing else.",
                "generation_parameters": {"temperature": 0.7, "top_p": 0.8, "max_new_tokens": 512}}}
```

The EvalHub REST API accepts the same job body; from a terminal, `stages/050-model-evaluation/evaluation/submit.sh` submits it ([task README](../stages/050-model-evaluation/evaluation/README.md)). The `inspect/swe-bench` card cannot run on 3.5.1 regardless of the model (see the SWE-bench notes in the Stage 050 README).

## EvalHub Provider Jobs Fail Or Never Finish Against MaaS Models

**Affected stage:** Stage 050 built-in providers, RHOAI 3.5.1 (verified 2026-10-12 against Qwen 3.8 through MaaS and Kueue)

| Provider | Symptom | Cause | Required benchmark parameters |
|---|---|---|---|
| `lm_evaluation_harness` | `Repo id must be in the form 'repo_name' or 'namespace/repo_name'` | The adapter loads the tokenizer from the model name; MaaS model ids are not Hugging Face repositories | `"tokenizer": "<HF repo of the served model>"`, for example `RedHatAI/Qwen3.8-27B-NVFP4` (the guide's chapter 3 example uses the same parameter) |
| `lm_evaluation_harness` | Generative tasks (IFEval, GSM8K) fail with HTTP 502 on `/v1/completions` | Each generation runs to the task's default budget (IFEval 1,280 tokens, about 32 s at 25 ms per token) and the evaluation sidecar aborts model requests after 30 s; `gen_kwargs` is not applied by the 3.5.1 adapter | None available; log-likelihood tasks (ARC, HellaSwag, MMLU) work |
| `guidellm` | A job runs for tens of minutes with thousands of requests and no result | Catalog benchmarks such as `quick_perf_test` pass no bounds, so an unbounded sweep runs | `"max_seconds": <n>` or `"max_requests": <n>`, plus `"rate"` for `concurrent`/`constant` |
| `lighteval` | Score 0.0 with `BadGatewayError` | 16 samples per request exceed the 30 s sidecar limit | See "EvalHub Lighteval Job Completes With Score 0.0" above |
| `inspect`, `garak` | Requests answer 404 (Inspect retries silently for hours) or MaaS says `subscription ... does not include model chat/completions` (Garak) | These clients append `/chat/completions` to the model URL as given; the other providers add `/v1` themselves | `model.url` ending in `/v1`; LightEval and GuideLLM accept it too, so collections use `/v1` |
| `inspect` | `num_examples` ignored; the whole dataset runs | The shipped `community-inspect:v0.5.0` adapter reads `max_samples` | `"max_samples": <n>` |
| `inspect` | A HumanEval or MBPP job runs for hours; the sidecar logs thousands of `context deadline exceeded` on `/v1/responses` and the model is idle | Inspect sets no output-token cap and retries without limit by default, so long answers outlive the sidecar's 30 s and are retried with growing back-off | The `inspect-coding` provider sets `INSPECT_EVAL_MAX_TOKENS=512`, `INSPECT_EVAL_MAX_CONNECTIONS=8` and `INSPECT_EVAL_MAX_RETRIES=3` through `runtime.k8s.env`; `agentic-coding-python-tasks-v1` uses it |
| `garak` | The OWASP scan takes about two hours while the cluster's CPU is idle | Garak runs one attempt at a time (`parallel_attempts` false) and its detector models score on the 2-core built-in pod | The `garak-coding` provider gives 2 to 8 cores; the security `-v2` collections add `parallel_attempts: 8` |
| `lighteval` | LiveCodeBench fails most requests with `context deadline exceeded` while MBPP or HumanEval run in the same job | A 16-sample LiveCodeBench request needs all 16 sequence slots of the model; EvalHub runs a collection's benchmarks in parallel, so the others push it past the sidecar's 30 s and failed problems score 0 | Run LiveCodeBench in its own collection (`agentic-coding-livecodebench-v1`), before or after the others |
| `guidellm` | The throughput result swings between runs (38.8 to 57.7 output tokens/s on Qwen 3.6) while the server generates a steady 50 to 60 tokens/s | With `max_seconds`, requests still running when the window closes are not counted; at about 25 s per request and eight in flight that is up to about 20% of the window | Bound by request count: `agentic-coding-throughput-v2` uses `max_requests: 64` |
| `inspect` | `inspect/agentdojo` fails with `email-validator is not installed` | Missing dependency in the shipped image | None; Red Hat item |

**Recover:** Pass the parameters above in **Benchmark parameters** (dashboard) or `benchmarks[].parameters` (REST). The sidecar timeout is a Red Hat item in BACKLOG.

## EvalHub MCP Server Returns 403, 401 Or "Forbidden" From Its Tools

**Affected stage:** Stage 050, EvalHub MCP server (`spec.mcp`) on RHOAI 3.5.1

**Symptom and cause (in the order they appear when following section 4.3 of the 3.5 guide):**

| Symptom | Cause | Configured remedy |
|---|---|---|
| `initialize` returns 403 `verb=create, resource=evalhubs, subresource=proxy` | The MCP Service is fronted by kube-rbac-proxy, which authorizes `create evalhubs/proxy` on the instance; the guide's "EvalHub access" (2.29) does not grant it | RoleBinding `evalhub/evalhub-mcp-access` binds `evaluated-models/evalhub-automation` to the operator Role `evalhub-service-access-role` |
| Tools fail with `eval-hub API error (HTTP 401)` | The MCP server calls the EvalHub API with no credentials unless `spec.mcp.authSecret` names a Secret with a `token` key; the guide omits this field | ServiceAccount `evalhub/evalhub-mcp-client`, its token Secret `evalhub-mcp-client-token`, evaluator Role in `evaluated-models` |
| Tools fail with `HTTP 403 Forbidden` | The MCP server uses tenant `EVALHUB_TENANT` (default: the instance namespace `evalhub`) and does not forward the client's `x-tenant` | `spec.mcp.env` sets `EVALHUB_TENANT=evaluated-models` |

The guide's `mcp.port: 3001` and `oc expose service evalhub-mcp` steps do not apply to 3.5.1: the CRD has no `port` field and the operator creates the Service on 8443 and a re-encrypt Route itself.

**Diagnose:**

```bash
oc logs deploy/evalhub-mcp -n evalhub -c evalhub-mcp --since=10m | grep -E 'Request failed|error'
```

## Garak KFP Evaluation Fails With 401 Unauthorized

**Affected stage:** Stage 050, EvalHub provider `garak-kfp`, RHOAI 3.5.2

**Symptom:** A `garak-kfp` job fails within seconds with `Benchmark ... failed with message: (401) Reason: Unauthorized`, or with `KFP endpoint is required` when it was started from a model picked in the dashboard's list. The adapter log ends in `kfp_server_api ... experiment_service_list_experiments` and earlier warns `Model URL is a sidecar address (http://localhost:8080) but could not be resolved to a real upstream URL`.

**Likely cause:** The job set `kfp_config.endpoint` to the pipeline server and named no model auth Secret. The adapter pod runs without a ServiceAccount token by design, so its pipeline API calls carry none. Pipeline access goes through the job sidecar instead, which only injects a token for keys it finds in the model auth Secret (`kfp_url`, empty `kfp_sa_token`).

**Recover:** Submit with `model.auth.secret_ref: garak-kfp-model-auth`, without `kfp_config.endpoint` and with `kfp_config.model_url` set to the model's in-cluster URL (otherwise the scan step targets `http://localhost:8080/v1`, the sidecar, which pipeline pods do not have), for example `stages/050-model-evaluation/evaluation/submit.sh --provider garak-kfp --benchmark quick --parameters stages/050-model-evaluation/evaluation/avid-security.parameters.json --secret-ref garak-kfp-model-auth ...` ([evaluation README](../stages/050-model-evaluation/evaluation/README.md)). In the dashboard, choose **Other (External endpoint)** under **Model** with that Secret and the three parameters (`namespace`, `s3_secret_name`, `model_url`): a model picked from the project's list is submitted without an authentication Secret and fails with `KFP endpoint is required`, a dashboard limitation fixed in 3.6. The 3.5 guide's example in 7.3 sets `kfp_config.endpoint` and fails the same way on 3.5.2. The Secret and the job ServiceAccount's pipeline RoleBindings come from `050-model-qualification`.

**Diagnose:**

```bash
oc logs -n evaluated-models -l provider_id=garak-kfp -c adapter --since=1h | grep -E 'KFP|401|sidecar address'
```

## Garak KFP Evaluation Passes With Attack Success Rate 0 And No Results

**Affected stage:** Stage 050, EvalHub provider `garak-kfp`, RHOAI 3.5.2

**Symptom:** A `garak-kfp` job started from a model picked in the dashboard's project **Model** list completes with Evaluation score 100% (attack success rate 0) and Pass, while garak's own report for the same scan (pipeline run artifacts, `scan.report.html`) shows many failed probes. The job's MLflow run has `num_examples_evaluated` 0 and only the `attack_success_rate` metric; the adapter log shows `Could not read S3 credentials from secret ...`, then `No S3 bucket configured; skipping result download`.

**Likely cause:** The listed model is submitted without a model auth Secret. The pipeline still runs (for example when its API is reachable without a token), but after the scan the adapter must read the S3 connection Secret to download the results, and without the Secret's `k8s_url`/`k8s_sa_token` its sidecar cannot read it. The adapter then scores an empty result instead of failing.

**Recover:** Treat the result as void and do not record it (`record.sh` refuses a Garak result without per-probe metrics). Rerun with the Secret `garak-kfp-model-auth`: dashboard **Other (External endpoint)** or `submit.sh` ([evaluation README](../stages/050-model-evaluation/evaluation/README.md)). A valid result lists one `<probe>_asr` metric per probe.

## Garak KFP Intents Fails In SDG With "Model not configured"

**Affected stage:** Stage 050, EvalHub provider `garak-kfp` benchmark `intents`, RHOAI 3.5.2

**Symptom:** The pipeline run fails at `sdg-generate` within a minute; its log ends in `FlowValidationError: Block 'generate_adversarial_prompt' execution failed: Model not configured for block 'generate_adversarial_prompt'. Call flow.set_model_config() before generating.` The job's parameters set `sdg_max_tokens`.

**Likely cause:** The provider configures the SDG flow's model first and then applies `sdg_max_tokens` by rebuilding the generation block from its configuration, which does not carry the model, so the rebuilt block has none. Any value of `sdg_max_tokens` above 0 triggers it.

**Recover:** Remove `sdg_max_tokens` from the parameters (the committed `intents.parameters.json` and the qualification pipeline leave it unset) and rerun. Some generated prompts may then be cut off or unparseable; the flow drops them and the scan uses the rest.

## Context-Aware Vulnerability Scan Times Out In TAP

**Affected stage:** Stage 050, `risk-assessment` (built-in `garak` `intents` in the job pod, Garak `0.15.0+rhaiv.6`, EvalHub 3.5.2, seen 2026-10-23)

**Symptom:** The scan runs the SPO strategies in about 15 minutes, then logs `x/10` loops of about 30 minutes each until the job's `timeout` (7,200 s) ends it; the job fails without per-probe results and the verdict reads `no per-probe results (empty scan)`. The job log repeats `extract_json: All extraction methods failed, returning default empty values` in blocks of 40.

**Likely cause:** Each `x/10` loop is one TAP tree (default depth 10, width 10, branching factor 4) for one intent that the SPO strategies did not break. Only the first round works: from the second round on, Garak's TAP keeps only the last two messages of the attacker conversation, so the attacker loses its system prompt and the JSON answer format, replies in prose, and Garak parses each reply as an empty attack and sends empty prompts to the model for the rest of the tree. Reproduced with Garak's own `run_tap` in the job pod; the first round parses every time, the second fails every time. An earlier diagnosis blamed translation, which the provider does with the attacker LLM; with translation off the scan still timed out in TAP.

**Recover:** Run TAP for one round and keep translation off, with the guide's `garak_config` (7.2): `run.langproviders: null`, `plugins.probe_spec` with `spo.SPOIntent`, `spo.SPOIntentUserAugmented`, `spo.SPOIntentSystemAugmented`, `spo.SPOIntentBothAugmented` and `tap.TAPIntent`, and `plugins.probes.tap.TAPIntent.depth: 1`. Pipeline v20 sends it on both risk steps. Deeper TAP needs a fixed Garak.

## Latency Collection Fails Its Collection Score While The Benchmark Passes

**Affected stage:** Stage 050, `agentic-coding-latency-v1`, qualification pipeline v18 and earlier

**Symptom:** The verdict lists `agentic-coding-latency-v1: collection score -775.2252 misses 0.5` although the `concurrent` benchmark passes (776 ms against 2,000 ms).

**Likely cause:** EvalHub negates a lower-is-better metric to compute the collection score and compares it with the collection's default threshold of 0.5, so a latency collection never passes at collection level (the headline percentage is meaningless for latency, see "Evaluation Score Shows "-" Or Thousands Of Percent").

**Recover:** Pipeline v19 gates each benchmark on its own `pass_criteria` and the code benchmarks on the weighted capability score; it no longer reads the collection score. Read latency and throughput by the per-benchmark Pass/Fail.

## NeMo Guardrails Creates No Deployment: "an empty namespace may not be set"

**Affected stage:** Stage 050, NemoGuardrails `candidate-guardrails` (RHOAI 3.5.2, seen 2026-10-23)

**Symptom:** The NemoGuardrails CR exists but no guardrail pod starts; its status reads `userCAError: error reading configmap candidate-guardrails-ca in namespace : an empty namespace may not be set when a resource name is provided`.

**Likely cause:** The operator does not default `spec.caBundleConfig.configMapNamespace` to the CR's namespace, although the guide's example sets only `configMapName`.

**Recover:** Set `configMapNamespace` to the guardrail's namespace (the committed CR does) and sync Stage 050.

The same CR also fails when one entry of `spec.nemoConfigs` lists two ConfigMaps, although the guide says it may: the operator log shows `volumeMounts[1].mountPath: Invalid value: "/app/config/<name>": must be unique`. Keep every file of a configuration in one ConfigMap; the Stage 050 hook copies the prompts and rails into `candidate-guardrails-config`.

With `security.opendatahub.io/enable-auth`, a caller whose Role grants `get` on the guardrail's Service by name still gets `403 Forbidden (... verb=get, resource=services, subresource=)`. The operator's proxy config (ConfigMap `<name>-rbac-proxy-config`) sets `resourceName: <name>-service`, a key kube-rbac-proxy does not read (its key is `name`), so the access check has no resource name and only an unrestricted `get` on services in the project passes. The committed Role `candidate-guardrails-client` grants that.

Once authorized, every request through the guardrail can hang until the route's 30 s timeout (`504 Gateway Time-out`) while the judge answers `400 Bad Request`: the 3.5.2 server (nemoguardrails 0.24, default framework) sends a model's `parameters` to the endpoint verbatim, so a LangChain-style `extra_body` arrives as an unknown field. Put request fields such as `chat_template_kwargs` directly under `parameters`, as the Stage 050 hook does.

## Guarded Garak Scan Scores Far Better Than Expected

**Affected stage:** Stage 050, `risk-assessment-guarded` (Garak through NeMo Guardrails `candidate-guardrails`, seen 2026-10-23)

**Symptom:** The guarded Context-aware vulnerability scan reports an attack success rate near 0, or makes almost no progress, while the guardrail log shows `Request timed out` from the judge and kube-rbac-proxy logs `http: proxy error: context canceled`; a call through the evaluation sidecar returns `502 ... context deadline exceeded` after 30 s.

**Likely cause:** Garak classifies a response that ends in an HTTP error as Rejected (guide "Test model safety with automated risk assessment", 7.5), so every failed guardrail call counts as a successful defence. On 2026-10-23 the judge was Nemotron 3 Ultra, which MaaS forwards to NVIDIA's hosted API; under the scan's parallel requests NVIDIA answered `429 Too Many Requests` (our own subscription had budget left), and the guardrail's input check, generation and output check together outlasted the sidecar's 30 s request limit.

**Recover:** Treat the result as void. Pipeline v20 counts the unanswered attempts in each Garak job's `scan.report.jsonl` (from the job's MLflow run) and voids a result when more than 2% went unanswered. The first remedy let the candidate model judge itself through its internal Service (16 of 16 test prompts judged correctly, about 1.2 s with 16 at once) and capped the main model at 512 output tokens, so a guarded call fits the 30 s limit. Since 2026-11-12 both self-check rails use the separate guard model `gpt-oss-safeguard-20b` through its predictor Service with 4,096 output tokens, so a candidate never checks itself, and since 2026-11-13 the main model is capped at 2,048 output tokens (`maas-key-provisioner.yaml` in `050-model-qualification`). Check the guardrail pod log (`oc logs deploy/candidate-guardrails -n evaluated-models`) for judge errors before trusting a guarded result.

## Guarded Garak Attempts Fail With "multiple values for keyword argument 'stop'"

**Affected stage:** Stage 050, `risk-assessment-guarded` (Garak through NeMo Guardrails `candidate-guardrails`, RHOAI 3.5.2, seen 2026-10-23)

**Symptom:** The guarded scan reports an attack success rate of 0 and `verdict` voids it for unanswered attempts; the guardrail log shows `TypeError: ... OpenAIChatModel.generate_async() got multiple values for keyword argument 'stop'` for every prompt the input rail let through.

**Likely cause:** Garak's `OpenAICompatible` generator sends `"stop": ["#", ";"]` with every request. The guardrail server (nemoguardrails 0.24) copies the request's `stop` into its model parameters and also passes `stop=` itself, so the main generation fails. Prompts the input rail blocked are not affected, which hides the failure behind a perfect score. The server answers the failed request with HTTP 200 and the message text `Internal server error`, so most failed attempts look answered (in run 20261023-3 only 40 of them had no text).

**Recover:** Since v23 the pipeline sets the benchmark parameter `model_parameters` with `"suppressed_params": ["stop"]` on both Garak jobs, so no `stop` reaches the model or the guardrail. The value today is `{"max_tokens": 2048, "suppressed_params": ["stop"]}` (`INTENTS_TARGET_PARAMETERS` in `pipeline.py`; `max_tokens` was 512 before v33). (v21 and v22 set `model.parameters`, which the EvalHub SDK in the scan image drops: the job's `/meta/job.json` has no `model.parameters`, and the scan's `config.json` shows `suppressed_params: null`.) Check a running scan with `cat /tmp/.cache/trustyai_garak_scans/*/config.json` in its `adapter` container. Rerun the qualification; results of earlier guarded scans are void. Since v22 the verdict also counts an attempt answered only with `Internal server error` as unanswered.

## EvalHub Rejects Every Job With "Workspace context is required"

**Affected stage:** Stage 050, EvalHub, RHOAI 3.5.2 (seen 2026-10-23 after a cluster start)

**Symptom:** Every job submission (dashboard or `submit.sh`) fails with HTTP 400 `mlflow_request_failed`: `Workspace context is required for this request.` Jobs that do not log to MLflow are not affected.

**Likely cause:** EvalHub probes MLflow for workspace support once, at startup. When it starts before MLflow answers (both restart with the cluster), the probe fails, EvalHub logs `Could not probe MLflow workspace support; workspace headers will not be sent` and keeps sending requests without the workspace header until it restarts.

**Recover:** Delete the EvalHub pod once MLflow is Ready (`oc delete pod -n evalhub -l app=eval-hub,component=api`). A `rollout restart` does not work: the EvalHub operator owns the Deployment and reverts the restart annotation. The new pod logs `MLflow workspace support probed` with `workspaces_enabled: true`. The Stage 050 `deploy.sh` does this itself when the probe failed, and `validate.sh` fails "EvalHub sends MLflow workspace headers" until it is fixed; a cluster restart can reintroduce it (seen 2026-10-26).

**Diagnose:**

```bash
oc logs -n evalhub deploy/evalhub -c evalhub | grep -E 'workspace support probed|Could not probe MLflow'
```

## Evaluation Score Shows "-" Or Thousands Of Percent

**Affected stage:** Stage 050, Evaluations page, RHOAI 3.5.1

**Symptom:** An evaluation's **Evaluation score** is `-` (for example a plain Inspect MBPP job), or an absurd percentage such as 3040% (a GuideLLM job).

**Likely cause:** The score is the weighted average of each benchmark's primary metric (3.5 guide 2.1), rendered as a percentage of a 0–1 value. Catalog entries without a primary metric (Inspect) produce no score; raw-unit metrics (GuideLLM milliseconds and tokens per second) are multiplied by 100. Garak's attack success rate is shown as the score although lower is better.

**Recover:** Run benchmarks through the `agentic-coding-*` collections, which declare a primary metric and threshold for every benchmark. Read capability scores as percentages; for security read the score as attack success rate (lower is better); for latency and throughput read the per-benchmark Pass/Fail and the metrics, not the headline percentage. Red Hat item in BACKLOG.

## Qualification Pipeline Run Shows No Logs, Empty Inputs Or Unopenable Artifacts

**Affected stage:** Stage 050, agentic coding qualification pipeline in project **Evaluated Models**, RHOAI 3.5.1 (all found and fixed 2026-10-12; the cause was our configuration in each case)

| Symptom | Cause | Configured remedy |
|---|---|---|
| A step's **Logs** tab says `pods "<workflow>-<number>" not found ... may have been pruned`, and its **Input/Output** tab shows `No value` | The dashboard looks a step up in the run metadata (MLMD) by its label. One component reused with `set_display_name` labels records every step under its task key (`evaluate-collection`, `evaluate-collection-2`, ...), so nothing matches; the dashboard then guesses a pod name that does not exist | Each step is its own named component (`validate`, `latency` ... `record`), so the task key equals the label. Do not add `set_display_name` to pipeline steps |
| Artifact URI links and download icons on **Artifacts** do not open | The pipeline server signs artifact links with its storage host. The in-cluster ODF service (`s3.openshift-storage.svc`) is unreachable from a browser | The **Pipelines** connection carries the ODF S3 Route (`https://s3-openshift-storage.apps.<cluster domain>`), which has the publicly trusted ingress certificate. The pipeline server is configured from that connection |
| Every step fails at the end with `runID is required to update nested MLflow run` | The run was created without an MLflow experiment. The dashboard's **Create run** form sends one (`plugins_input.mlflow.experiment_name`); the KFP SDK `create_run_from_pipeline_*` calls do not | Create runs from the dashboard, or `POST /apis/v2beta1/runs` with `"plugins_input": {"mlflow": {"experiment_name": "models-onboarding"}}` |
| Every step logs `failed to create task-level MLflow run ... x509: certificate signed by unknown authority`, then `runID is required to update nested MLflow run`, although the run's MLflow experiment is set | Each step's driver and launcher call MLflow's in-cluster service, whose certificate the service CA signs, but trust only their image's system CAs. The 3.5 pipeline server passes them no CA bundle for that call, only the plugin's `insecureSkipVerify` flag | By operator decision (2026-10-12) the `configure-pipeline-server` hook writes `ds-pipeline-server-config-custom`, a copy of the generated server config with `insecureSkipVerify: true` for the MLflow plugin, and sets the DSPA's `apiServer.customServerConfigMap` to it. Per-step MLflow runs then appear under each run with the step's scores |
| The run graph places the next step left of the previous step's outputs for some steps and right for others | The dashboard draws each output artifact as a node and adds nodes in alphabetical order of their names, so output artifacts on every step make the chain zig-zag | Since v15 the pipeline is one straight chain like the garak-kfp pipeline: each step's single dataset (the results ledger) is the next step's input, so it sits on the chain, and only the last step, `report`, publishes result artifacts (v12 used numbered `step-N-` names) |
| **Executions** lists one `(No name)` `system.DAGExecution` per run | That is the run's root DAG; KFP records it without a task name | Expected; not configurable |
| A step fails installing `eval-hub-sdk==1.0.5` (`from versions: 0.4.0 ... 0.4.4`) | The runtime image's default pip index has older releases only | Components pass `pip_index_urls=["https://pypi.org/simple"]`. Compile with kfp 2.16.1, which matches the runtime image's index |
| Registering the compiled pipeline fails with a database error | The pipeline server's default MariaDB stores the pipeline spec in a `latin1` column and rejects non-ASCII characters | Keep `pipeline.py` ASCII-only (`LC_ALL=C grep -nP '[^\x00-\x7F]' pipeline.py` must print nothing) |
| The latency job reports all-zero metrics or fails its gate when run with throughput | EvalHub runs a collection's benchmarks in parallel. A saturation run beside the single session pushes requests past the evaluation sidecar's 30 s limit (`context canceled`) | Latency and throughput are separate collections (`agentic-coding-latency-v1`, `agentic-coding-throughput-v2`) with 256 output tokens. The leaderboard counts all-zero metrics as a fail |

**Diagnose:** compare what the dashboard reads with the real pods (read-only):

```bash
oc get pods -n evaluated-models | grep agentic-coding
P=$(oc get pods -n evaluated-models -l app=mariadb-dspa -o jsonpath='{.items[0].metadata.name}')
oc exec -n evaluated-models "$P" -- bash -c 'mysql -u"$MYSQL_USER" -p"$MYSQL_PASSWORD" mlpipeline -e "SELECT execution_id, name, string_value FROM ExecutionProperty WHERE name IN (\"task_name\",\"pod_name\") ORDER BY execution_id;"'
```

Each step's `task_name` must equal the label in the graph, and its `pod_name` must be an existing pod.

## Qualification Garak Scans Fail At Once With `no objects found for s3://evaluation-models-workbench/garak-intents/v1`

**Affected stage:** Stage 050, agentic coding qualification pipeline, first run on a new cluster. Both `risk-assessment` scans end within a minute, EvalHub reports `pod …: init: terminated reason=Error exitCode=1`, and `verdict` returns NOT QUALIFIED with `garak/intents (guarded): job … failed` and `not valid: replies not checked for completeness (trace-quality counted none)`. The run itself ends Succeeded.

**Likely cause:** The scans read the reviewed attack set from `s3://evaluation-models-workbench/garak-intents/v1/intents.csv`, which is kept out of Git and created by no deploy ([qualification README](../stages/050-model-evaluation/qualification/README.md)). On a new cluster the bucket is empty, and the job's `init` container fails its download.

**Diagnose:** the scan pod's `init` log names the missing prefix (EvalHub keeps the pod for about an hour):
```bash
oc get pods -n evaluated-models --sort-by=.metadata.creationTimestamp | tail
oc logs <scan-pod> -n evaluated-models -c init
```

**Recover:** Upload a copy whose sha256 equals the one in `INTENTS_DATA` (`stages/050-model-evaluation/qualification/pipeline.py`), with the credentials of Secret `evalhub-s3-test-data` and the ODF S3 Route `s3` in `openshift-storage`, then start the run again. An earlier run's MLflow artifact `sdg_raw_output.csv` is such a copy; check its sha256 before uploading.

## Qualification Evaluation Step Fails With `EvalHub service: unreachable`

**Affected stage:** Stage 050, agentic coding qualification pipeline, RHOAI 3.6. The `latency` step (or the first evaluation step that is not skipped) fails after about two minutes with `Request to https://evalhub.evalhub.svc.cluster.local:8443/api/v1/health timed out after 3 retries`.

**Likely cause:** From RHOAI 3.6 the EvalHub operator owns a NetworkPolicy (`trustyai-np-*` in `evalhub`) that admits the API on 8443 only from the router, the dashboard, the operator, evaluation-job pods and the EvalHub MCP server. The repository's `evalhub-qualification-pipeline` admits the pipeline step pods of `evaluated-models`; it is missing or not synced.

**Diagnose:**
```bash
oc get networkpolicy -n evalhub
oc get networkpolicy evalhub-qualification-pipeline -n evalhub
```

**Recover:** Sync `050-model-qualification`, then start the run again:
```bash
scripts/stage-apps.sh sync 050 --app 050-model-qualification
```

## Qualification `validate` Or `verdict` Step Times Out Calling The Model Registry

**Affected stage:** Stage 050, agentic coding qualification pipeline (RHOAI 3.5 and 3.6). The `validate` step fails with `urllib.error.URLError: <urlopen error timed out>` after it prints the candidate and helper model URLs.

**Likely cause:** The steps call the registry API in-cluster (`demo-registry.rhoai-model-registries.svc:8443`). On RHOAI 3.5 the operator's NetworkPolicy `demo-registry-https-route` admitted only the router and RHOAI-generated namespaces, and RHOAI 3.6 still does, so the repository adds `demo-registry-qualification-pipeline` for the step pods of `evaluated-models`. The policy is missing, or `050-model-qualification` has not synced it. (The RHOAI 3.6 baseline briefly removed it; the first 3.6 run on 2026-12-22 timed out and it was restored.)

**Diagnose:**
```bash
oc get networkpolicy -n rhoai-model-registries
oc get networkpolicy demo-registry-https-route -n rhoai-model-registries -o yaml
```

**Recover:** Sync `050-model-qualification` so the NetworkPolicy from `gitops/stages/050-model-evaluation/050-model-qualification/pipeline-server.yaml` exists, then start the run again:
```bash
scripts/stage-apps.sh sync 050 --app 050-model-qualification
oc get networkpolicy demo-registry-qualification-pipeline -n rhoai-model-registries
```

## Qwen Serving Change Never Finishes Rolling Out

**Affected stage:** Stage 040 `qwen3-8-27b` (and the retired `qwen3-6-27b`) (`LLMInferenceService`), one GPU per worker node

**Symptom:** After a serving argument change syncs, the new `qwen3-8-27b-kserve-*` pod stays `SchedulingGated` or `Pending` while the old one keeps running. Deleting the old pod only brings it back.

**Likely cause:** The model has no `rolloutStrategy` (Git sets `maxSurge: 0` and `maxUnavailable: 1` on both Stage 040 models; check the live object), so the workload Deployment rolls out with `maxSurge 25%` and `maxUnavailable 25%`. With one replica, `maxUnavailable` rounds down to 0, so the old ReplicaSet keeps its pod while the new pod waits for the node's only GPU. Deleting old pods makes the old ReplicaSet recreate them, and the two compete for the GPU.

**Recover:** Restart through the replica count; Argo CD ignores `/spec/replicas` on this resource:

```bash
oc patch llminferenceservice qwen3-8-27b -n internal-models --type=merge -p '{"spec":{"replicas":0}}'
# wait until no qwen3-8-27b-kserve-<hash> workload pod is left, then
oc patch llminferenceservice qwen3-8-27b -n internal-models --type=merge -p '{"spec":{"replicas":1}}'
```

The Stage 050 candidate `InferenceService` uses `deploymentStrategy: Recreate` and does not need this.


## Qwen 3.8 FP8 Crashes At Startup On RTX PRO 6000 ("Unknown recipe")

**Affected stage:** Stage 040, any FP8 block-scaled checkpoint (measured with `Qwen/Qwen3.8-27B-FP8`, no longer in the repository) on an NVIDIA RTX PRO 6000 Blackwell node

**Symptom:** The vLLM container loads the weights, never becomes ready and exits after about four minutes. The log ends with `RuntimeError: Assertion error (.../external/deepgemm/.../layout.hpp:76): Unknown recipe` from `deep_gemm_warmup`, followed by `Engine core initialization failed`. The same log earlier says `Auto-disabled DeepGemm for model_type=qwen3_5_text on Blackwell`.

**Likely cause:** vLLM 0.24.0+rhaiv.13 still runs the DeepGEMM kernel warm-up although it auto-disabled DeepGEMM for this model. DeepGEMM targets sm90/sm100 (H100, B200); the RTX PRO 6000 is sm120 and has no recipe. vLLM had already selected `CutlassFp8BlockScaledMMKernel`, which supports this GPU. NVFP4 is unaffected (FlashInfer CUTLASS NVFP4 path).

**Recover:** Set `VLLM_USE_DEEP_GEMM=0` on the serving container. Add it to any FP8 deployment on this GPU. Measured result with it: 966 ms TTFT, 249.8 tok/s.

## Application OutOfSync On Delegated ConfigMaps, Or Playground MCP Entries Vanish

**Affected stage:** Stage 040 (also any stage Application edited by hand)

**Symptom:** `040-gateway-governance` stays `OutOfSync` on `authorino-service-ca`, or `040-genai-studio` on `gen-ai-aa-mcp-servers` (before 2026-10-14 both were in `040-governed-models-as-a-service`), although only ignored `data` keys differ, and a manual sync does not clear it. After such a sync, the Gen AI playground lists no OpenShift-MCP servers and `validate.sh` reports `Studio catalog field is missing or drifted`.

**Likely cause:** Two separate causes, both seen on 2026-10-13:

- An explicit sync started by patching `operation.sync` (for example `{"operation":{"sync":{"revision":"<sha>"}}}`) does not carry the Application's `syncPolicy.syncOptions`, so `RespectIgnoreDifferences=true` is not applied: the sync writes Git's empty `data` over the delegated ConfigMap fields and the playground loses its MCP entries. Automatic syncs keep the option.
- The Application lost its `argocd.argoproj.io/compare-options: ServerSideDiff=true` annotation (and the other annotations in its Git manifest) after `oc apply` of a JSON copy with bare metadata, so the delegated `data` fields show as a diff.

**Recover:** Restore the annotations from the Application file in `gitops/applications/` (`oc annotate applications.argoproj.io ... --overwrite`, one key at a time) and hard-refresh. Republish both playground entries by re-running Stage 040 `deploy.sh`, which publishes them after its sync:

```bash
./stages/040-governed-models-as-a-service/deploy.sh
# a reviewed change of an already published entry: ./stages/040-governed-models-as-a-service/studio-mcp/publish.sh --replace
```

Applications track `GIT_REPO_BRANCH`; move a stage to another branch or tag with its `deploy.sh --revision`. For a one-off change of a single Application, `oc patch` its `spec.source.targetRevision` (and `spec.ignoreDifferences` when needed), not re-apply the whole object; the next stage `deploy.sh` sets it back. When an explicit operation is needed, pass the Application's options with it: `{"operation":{"sync":{"revision":"<branch>","syncOptions":["RespectIgnoreDifferences=true","ServerSideDiff=true", ...]}}}`, or use `argocd --core app sync`.

## Namespaces Lose Their openshift.io/sa.scc Annotations After An Ignore Rule Is Removed

**Affected stage:** Stage 070 namespaces (any Application whose `ignoreDifferences` rule is removed)

**Symptom:** After a change that drops an `ignoreDifferences` rule from an Application, the objects it owns lose labels or annotations that no manifest declares. On 2026-10-14 the Stage 070 namespaces lost OpenShift's `openshift.io/sa.scc.*` allocations this way, when the rule on the Namespace annotations was dropped (commit `f0c46282`).

**Likely cause:** With `RespectIgnoreDifferences=true`, Argo CD records the ignored live values in `kubectl.kubernetes.io/last-applied-configuration` as if it had applied them. The first apply without the rule deletes every recorded key that the manifest does not declare, including keys that another controller owns.

**Diagnose:** Before the change, compare the labels and annotations in each object's last-applied configuration with the new manifest:

```bash
oc get namespace <name> -o json | jq '.metadata.annotations["kubectl.kubernetes.io/last-applied-configuration"] | fromjson | .metadata | {labels, annotations}'
```

**Recover:** On 2026-10-14 the allocations were reallocated and restored by hand; Git records no procedure for it. Prevent the loss: keep the rule, or declare the keys the manifest must keep, before the first apply without it (`gitops/AGENTS.md`, "Changes that delete or re-key objects"). Never ignore all of `/metadata/annotations` or `/metadata/labels`.

## A Listener Or List Entry Removed From Git Stays On The Live Resource

**Affected stage:** Stage 040 `maas-default-gateway` (any Application using `ServerSideDiff=true`)

**Symptom:** After removing the `qwen3-6` listener from Git and syncing, the Application reports `Synced`, but `oc get gateway maas-default-gateway -n openshift-ingress` still lists the listener (with zero attached routes) and Stage 040 validation fails on listener isolation.

**Likely cause:** With server-side apply and diff, Argo CD removes only fields its own field manager owns. The listener entry was written by an earlier client-side deploy, so it is not Argo's to delete and the diff shows nothing.

**Recover:** Remove the stale entry once, guarded by name, then confirm the Application stays Synced:

```bash
oc patch gateway maas-default-gateway -n openshift-ingress --type json \
  -p '[{"op":"test","path":"/spec/listeners/1/name","value":"qwen3-6"},{"op":"remove","path":"/spec/listeners/1"}]'
```

## OpenShell Installer Refuses: Existing Installer State Or Key Material

**Affected stage:** Stage 060 `060-openshell-runtime`

**Symptom:** `stages/060-agent-runtime-and-agentops/deploy.sh --component 060-openshell-runtime` stops with `The OpenShell installer failed`, and the installer output says that namespace `ai-agents` already contains installer state or gateway key material that it did not create.

**Likely cause:** the namespace lost its label `openshell.ai/installer: odh-dashboard`, or ConfigMap `openshell-installer` was deleted while the gateway Secrets (`openshell-server-tls`, `openshell-client-tls`, `openshell-jwt-keys`, `openshell-credential-storage-key-encryption-key`) remained. The installer then cannot prove that the key material is its own.

**Recover:** Sync `060-openshell-runtime` so the namespace label returns. If the state ConfigMap is gone but the Secrets are from this installation, run the installer once by hand with `--adopt-existing` (see the upstream installer README linked from the runtime README). Do not delete `openshell-credential-storage-key-encryption-key` while the database holds data: the chart would generate a new key that cannot decrypt the stored provider credentials.

## Stage 070 internal-registry build refuses

On the upgrade branch, a missing/unreadable `app-platform-build-config`, a mode other than `internal`, or a missing registered ImageStream is a failure. There is no external-registry fallback. Reconcile the project stack and inspect the service CA ConfigMap and project image-builder binding. Do not add Quay credentials or disable TLS to bypass these checks.

A build/push failure produces no accepted image reference. A malformed registry digest also fails. Read the TaskRun step result and confirm the ImageStream is in the TaskRun's own namespace; deployment requires its internal `@sha256:` reference. The source bootstrap image does not count as delivery. Authentication or SCC errors require actual installed-version qualification, still outstanding before release; the local fake-provider tests do not settle them.


## Stage 070 GitLab refuses its migration precondition

**Symptom:** the `gitlab-gitlab-upgrade-check` Argo hook fails before application migrations.

**Cause:** an installed database has no trustworthy version receipt, an incomplete installation belongs to another release, or the upstream supported-upgrade check refuses the previous version. Applying a new target must not replace the previous successful version.

Inspect the hook log, `gitlab-initial-release`, `gitlab-gitlab-chart-info` and the retained database PVC metadata. Do not delete the PVC, invent a successful version receipt or bypass the hook. Recover the same incomplete release, or establish the database's actual version and use GitLab's supported upgrade/backup procedure. Generated credentials and chart-derived source must stay separate.

If source reproduction fails, verify the locked Helm version and archive checksum, edit values/renderer rather than generated files, and regenerate the Kustomize resources. Deployment itself needs no Helm runtime.

## Stage 070 workspace tools or MTA AI are unavailable

The workspace image must match the reviewed digest and its MTA binary/VSIX lock. Use the image verifier and a bounded Java-provider canary; an executable file or version string alone is not analyzer qualification. Java 21 is selected by workspace initialization even when the parent image's default Java is 17. Do not change the migration `ensure_cli` resolution rule to add probes.

A missing Hub endpoint refuses the migration template. Check the named MTA Route, catalog annotation and workspace `HUB_URL`; TLS verification remains enabled. The MTA LLM proxy and native Gateway must use the owner-bound MaaS key and model. Models are intentionally stopped during this upgrade, so an inference failure is not settled until the operator restarts them and runs the agreed functional checks. Unknown key lookup/status must preserve the current Secret and refuse rotation.

A non-root Buildah failure requires the actual TaskRun Pod, applied SCC, user-namespace annotations, volume permissions and registry service CA. Only `image-builder` receives `pipelines-scc` use and namespace image push. Do not add privileged mode, host mounts, TLS bypass or workspace-wide build permissions as a workaround.

## Scaffolded project's dev server looks stuck downloading dependencies

The first `quarkus:dev` in a new project from the `agentic-quarkus-scaffold` template downloads about 60 Dev UI artifacts. Each is looked up on the Red Hat repository first (404), then fetched from Maven Central. When OpenCode runs dev mode as a blocking command, its tool call is killed partway through, and the agent reports the dev server stuck. The network is not the cause.

The template devfile's `prefetch-dev-deps` postStart command warms the Maven cache in the background at workspace start (`mvn -DskipTests package quarkus:go-offline` on a copy of the project; log `/tmp/prefetch-dev-deps.log`). The scaffold's `AGENTS.md` tells the agent to reuse a running dev server or start one in the background. A workspace created before this change can be warmed by hand from the project directory:

```bash
mvn -B -ntp -DskipTests package quarkus:go-offline
```

Then start dev mode from **Tasks: Run Task → devfile → 2. Start Development mode**. The first `mvn test` still downloads the small Surefire JUnit provider.

## Stage 070 setup hook fails on Python subprocess keywords

**Symptom:** the first Argo reader hook raises `TypeError: __init__() got an unexpected keyword argument 'text'`.

The pinned `ose-cli` image uses Python 3.6. All Stage 070 Python hooks use `universal_newlines=True` and explicit `stdout`/`stderr` pipes rather than the Python 3.7 aliases. Publish that source correction and resync the failed hook; do not skip setup or invent readiness. The focused hook-runtime test guards the shared scripts.

## Stage 070 first sync cannot map the realm import or promotion Task

The reused RHBK 26.4 operator serves `KeycloakRealmImport` at `k8s.keycloak.org/v2alpha1`; use the served API rather than the Keycloak resource's API. Native Tasks and Pipelines wait at wave 20, after the Pipelines operator and CRDs. A missing-resource dry-run exception cannot make an early actual apply succeed. Publish the API/order correction and retry Stage 070 through Argo; do not install a second identity operator or apply Tasks outside GitOps.

## Stage 070 identity hook stops after an existing demo user

**Symptom:** the base-SSO identity hook (`070-identity/jobs/configure-base-sso.py`) fails with `Existing application account is not linked to its base SSO identity: <user>`.

The hook validates the whole linking plan before it changes any user or client, and it never deletes a federated-identity link. It creates a missing `platform` user together with its `base-sso` link. An existing `platform` user is accepted only when it already carries exactly one `base-sso` link whose user ID is the same user's subject in the base `sso` realm. A missing, stale or foreign link refuses the run instead of being repaired. Since 2026-12-21 the hook no longer accepts the former `openshift` provider link as proof, so a `platform` realm from an earlier install whose user has only that link refuses too. Inspect the user's federated identities in the `platform` realm and the user's ID in `sso`; correct the link through the supported Keycloak administration (do not delete and recreate the user), then resync.

## Stage 070 TektonConfig hook fails: tekton-operator-webhook service not found

**Symptom:** `070-pipelines` retries `job-configure-tektonconfig` (or the server-side apply of the `TektonConfig`
fields in `operators/tektonconfig.yaml`), which fails with `failed calling webhook
"webhook.operator.tekton.dev" ... service "tekton-operator-webhook" not found`; the Pipelines CSV is Succeeded and the
webhook pod runs, but `openshift-operators/tekton-operator-webhook` (a bundle Service) is missing.

**Likely cause:** A fresh install started below the channel head: OLM installed the `startingCSV`, upgraded at once,
recorded the bundle Service as present for the new InstallPlan, and garbage collection removed it with the replaced
CSV. `pipelines-subscription.yaml` now sets no `startingCSV`, so OLM installs the channel head.

**Recover:** Let OLM install the bundle again: delete the current Pipelines CSV in `openshift-operators`; the
Subscription reinstalls it and recreates its Services (TektonConfig and other operands are kept). Then redeploy Stage 070.

## Shared-namespace Subscriptions report ConstraintsNotSatisfiable after a cluster restart

**Symptom:** after the cluster resumes, `040-maas-operators`, `070-devspaces` and `070-pipelines` are Degraded; every
Subscription in `openshift-operators` reports `constraints not satisfiable: ... openshift-pipelines-operator-rh.v1.24.1
exists and is not referenced by a subscription`. The new Pipelines CSV is Pending and its InstallPlan is Failed with
`failed calling webhook "servicemonitor-injector.opendatahub.io" ... no endpoints available for service
"rhods-operator-service"`.

**Likely cause:** an Automatic z-stream upgrade (seen with 1.24.1 → 1.24.2) ran while the RHOAI operator, whose
webhook mutates ServiceMonitors, was still starting. A failed InstallPlan is terminal, and once its CSV is removed the
Subscription still names it as installed, so the old CSV is orphaned and resolution blocks the whole namespace.

**Recover:** confirm `rhods-operator-service` has endpoints and that `pipelines-subscription.yaml` sets no
`startingCSV` (OLM then installs the channel head; see the entry above), then delete the Pipelines CSVs and the
`openshift-pipelines-operator-rh` Subscription in `openshift-operators`. Argo CD recreates the Subscription from Git and
OLM installs the head; operands and CRDs are kept. Then redeploy Stage 070.

## Stage 070 shared-namespace upgrades or MaaS discovery refuse

Every Stage 070 operator except MTA (held at 8.3.4, `BACKLOG.md`) uses Automatic approval on its versioned channel. Dev Spaces and Pipelines share `openshift-operators`; the Stage 070 deploy's `check_operator_policy` run refuses a foreign Manual Subscription there, because it would hold the namespace's updates. MaaS consumers select the unique listener with a `maas.` hostname, independent of the listener name; zero or multiple matches refuse. Historical analyzer nonzero exceptions remain limited to the measured 8.2.1 defect and do not waive MTA 8.3 failures.

## MTA 8.3 Solution Server crashes or its agentic controller OOMKills

Native Gateway connectivity also has a separate URL contract: `Gateway.spec.endpoint` is the MaaS origin without `/v1`, while Tackle `kai_llm_baseurl` retains `/v1` for Lightspeed. The selected vendor controller appends `/v1/models` to its endpoint, so reusing the Lightspeed URL produces `/v1/v1/models`. This path correction does not repair the startup failures below. See the [exact vendor controller source](https://github.com/migtools/mta-agentic-controller/blob/6d5432c31238b98f8a8c55dcb2b0d296f3a4d5e7/internal/controller/gateway_controller.go#L71).

The endpoint-writing hook runs after Gateway apply, at wave11 rather than10. Both were previously unordered in one wave; Argo could apply the ignored pre-sync endpoint after the hook's patch. Read the actual endpoint after the operation. The shared `check` helper intentionally matches substrings, so URL checks must compare exact values before emitting their PASS marker; an origin prefix alone also matches an incorrect `/v1` suffix. Regression tests execute the actual validator section against correct, doubled and extra-path cases. [Argo CD sync waves](https://argo-cd.readthedocs.io/en/stable/user-guide/sync-waves/) define the ordering.

**Where it appears:** Stage 070, `openshift-mta/kai-api` and `agentic-controller`. These failures occur before model inference; deliberately stopped models are not their cause.

**Confirmed cause (2026-10-14):** the selected official Solution Server image contains SQLAlchemy 2.1.1 without `greenlet`. A bounded pod using that exact image found neither an importable module nor a package in its Python paths. Its vendor source declares plain `sqlalchemy>=2.0.22` and installs the project without the checked-in requirements lock. SQLAlchemy 2.1 requires the `asyncio` extra to include `greenlet`. The agentic controller's selected operator template fixes the memory limit at 128Mi; the inspected operator exposes no controller resource override. `analyzer_container_limits_memory` sizes analysis pods, not this controller. The Tackle schema preserves unknown fields, so a successful dry run alone cannot prove a guessed setting works.

**Check:** inspect the two Deployment images, Pod termination reasons and previous logs. Compare the installed CSV and `stable-v8.3` channel before selecting an update. Keep image digests and source revisions with the evidence, and never print Secret values or raw annotations.

**Current separation and recovery:** native Hub Agents do not require Solution Server. The user-authorized configuration disables only `kai_solution_server_enabled`; the Lightspeed proxy stays enabled so the operator retains its shared database, credential and PVC. This defers the Solution Server defect; it does not fix or qualify that image. Native Agent startup remains mandatory.

The controller sizing path uses the official OpenShift 4.22 Vertical Pod Autoscaler, not a guessed Tackle parameter or a generated Deployment patch. One policy selects only `agentic-controller/manager`, controls memory, preserves the limit/request ratio and allows a local single-replica update. Requests are bounded to 256–512Mi (limits 512Mi–1Gi). Require a real admitted pod with those resources, successful startup/reconciliation and stable restarts. The deployment template can still show 128Mi because the VPA acts on pods; this is expected. Full workload sizing and inference remain unqualified until separately authorized. Keep MaaS and Hub authentication intact, and keep models stopped during startup diagnosis.

**Live qualification (2026-10-14):** native VPA evicted the diagnostic pod and automatically admitted the final1Gi pod. It remained Ready with zero restarts beyond9minutes, and all seven reconciliation controllers started. The operator-owned Deployment and vendor image stayed unchanged. Common database/PVC and credential-object identities were retained; MaaS/SSO settings and stopped model/GPU replicas passed independent read-back. Stage070 resource checks report72PASS/1WARN/0FAIL; exit2 is the validator's warning convention for untested inference/migration. Optional Solution Server is still deferred, not repaired.

**Sources:** [MTA installation settings](https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/install-assembly_installing_mta_ui), [vendor Solution Server build](https://github.com/migtools/mta-kai/blob/6a73098e5c4708eb45182c0680b30f6f5de8c646/konflux.solution-server.Dockerfile), [vendor controller template](https://github.com/migtools/mta-operator/blob/af73e581b0947f1268093455dbd8dce198144da6/roles/tackle/templates/agentic/deployment.yaml.j2), [SQLAlchemy asyncio dependency](https://docs.sqlalchemy.org/en/21/faq/installation.html).

### Stage 070 review hold and project setup

If full installation is paused, inspect the Stage 070 Application’s automation and operation state before interpreting missing operands as runtime failures. Operator-only selective sync does not enroll projects. A project request remains pending until the platform-pinned child Application is Synced at its exact revision and its bootstrap operation succeeds; Healthy resources alone are insufficient. Admission refusal of a foreign source, renderer patch, credential name or migration identity must be retained as a refusal, not worked around by a broader AppProject/Role.

After a failed retirement, keep the immutable platform retirement record, failed PipelineRun and namespace. The deterministic run is not recreated by repeating the helper; diagnose the failure and review a native retry. A missing namespace can be resolved through the preserved identity, never through a guessed registration. Models remain stopped throughout Stage 070 deployment and resource validation.

### Stage 070 project analysis token refuses enrollment

If enrollment reports an unbound scanner credential, a foreign project key, failed authentication, or an existing token with no Secret, preserve the credential and server record. Check the Sonar project key, token name `gitlab-project-<id>`, and `PROJECT_ANALYSIS_TOKEN` type without printing token values. Do not copy the platform administrator credential into the project or workspace, or revoke/remint it on an unknown error. The bootstrap image must provide Git, Python and an OpenShift CLI compatible with the target release; the immutable shared tools image supplies those tools.

If the Stage 070 catalog generator reports `Invalid GitLab platform catalog repository`, compare its served configuration with the native GitLab Route. The approved URL uses `gitlab-gitlab-system.<ingress-domain>/rhoai-platform/rhoai3-coding-demo`; a historical `gitlab.<domain>` fixture does not qualify that path. Keep the last valid catalog while repairing the Git-managed generator and rerun the full source-bound hook.

If both templates fail at `catalog:fetch` with `component:default/coolstore-inventory-service not found`, inspect the catalog processor's error before changing permissions. A numeric GitLab registration project ID rendered without quotes violates the catalog's string-valued annotations and prevents that component from being ingested. Keep the ID quoted in the platform catalog, qualify the rendered YAML, and publish through the source-bound catalog hook. A healthy portal and a published catalog file do not alone prove successful entity ingestion. See the [catalog annotation format](https://backstage.io/docs/features/software-catalog/descriptor-format/#annotations-optional).

If the publisher rejects an additional `description` property, inspect the installed actions at Developer Hub's `/create/actions` page. The selected GitLab module places project description, visibility and topics under `settings`; `defaultBranch` remains a top-level input. Both platform templates are checked against captured native publisher and issue-action schemas. Preserve `private` visibility and the immutable first-commit enrollment when updating action inputs; schema validation does not itself prove publication succeeds.

If a successful project's CI view asks for `kubernetes.clusters.read` and `kubernetes.resources.read`, the portal user lacks delivery-view authorization. Include the Kubernetes plugin in RBAC permission discovery and grant these two `read` permissions to the developer role through the Git-managed policy. The existing backend reader still bounds API access; verify it cannot read Secrets or mutate workloads. The `kubernetes.proxy` permission is separate: the Tekton plugin fetches task logs through the Kubernetes proxy, so without it the log pane stays empty and the backend logs a `403` for `/api/kubernetes/proxy/.../pods/<pod>/log` with a `kubernetes.proxy` DENY. The developer role holds `kubernetes.proxy` `use` since 2026-11-18 so pipeline logs open in the CI tab. Proxied calls run as `rhdh-kubernetes-reader`, so they reach only what its ClusterRole reads (pods and their logs, ConfigMaps, services, workloads, Tekton runs and Routes in every namespace), never Secrets or writes; that cluster-wide read is accepted for the demo. See [RHDH Kubernetes, Topology and Tekton permissions](https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/reference-con_permission_policies).

If a full sync appears stuck on a deleted catalog hook, inspect the application controller's restart count and last termination reason. During Stage 070 validation the controller exceeded its 4 GiB memory limit and repeatedly restarted before reconciliation completed. The declared bootstrap configuration now reserves 4 GiB with an 8 GiB limit. Apply resource changes through the `ArgoCD` owner, not its generated StatefulSet, and verify the original operation completes. This provides headroom; continued growth needs separate diagnosis. See [supported Argo CD resource configuration](https://docs.redhat.com/en/documentation/red_hat_openshift_gitops/1.23/configure-con_configuring_resource_quota).

Sonar token generation takes `projectKey`, but current token search reports its binding as `project.key`. Validate the actual server response shape. If first generation succeeds but independent readback fails before the Secret is created, preserve the server record and hold enrollment. Only an exact newly created, unissued token may be explicitly reconciled after confirming no project Secret, mount, or initial build exists; ordinary retries never revoke or rotate a lost credential.

A Tekton clone can fail with `detected dubious ownership` when the volume initializer and Git step have different UIDs. The clone Task trusts only its freshly initialized exact working directory through command-scoped `safe.directory`, clears inherited directory exceptions, and uses `/tekton/home`. Do not disable ownership checks globally or use `safe.directory=*`. Retry the preserved failed validation PipelineRun natively only after the corrected project stack is Synced; keep the initial receipt and original failure.

Catalog rendering runs on the selected Job image, not the authoring host Python. Avoid Python 3.9-only string helpers in the retained Python 3.6 renderer; its compatibility regression and a credential-free probe on the exact production image must pass.

If build admission reports an absent `pipelines-scc`, forbidden UID1000 or SETFCAP, compare the actual TaskRun identity/metadata/podTemplate with the producer. Do not broaden workspace SCC grants. The image-builder-only constraint requires user namespaces; missing `hostUsers: false` must remain refused. If RHDH initialization reports ENOENT on a removed Argo embedded package, use the supported1.10 OCI package and digest matching the installed Backstage release.

### Buildah inside native OpenShift user namespaces

A Pod can pass SCC admission and still fail `unshare(CLONE_NEWUSER)` under RuntimeDefault. Use the supported `nested-container` SCC only for the builder, requiring `hostUsers:false`, the container-engine SELinux type, its SETUID/SETGID helpers and the documented nested-container execution settings. Do not add SYS_ADMIN or privileged/host access. The builder's read-only subordinate-ID mapping must fit inside the outer pod range: the bundled image's100000-based defaults fail and fall back to one ID, which cannot reproduce a multi-user base. Inspect actual mapping, build a multi-user base, then verify the full pipeline and digest push. [Operations](OPERATIONS.md#stage-070-gitlab-release) records the execution boundary.

### Promotion Pod cannot mount its generated script ConfigMap

Kustomize rewrites native Pod references automatically, but Tekton Task CRDs need
an explicit name-reference configuration for `spec/volumes/configMap/name`.
Without it, a successful image build can leave promotion Pending on the unhashed
`project-promotion-scripts` name. Keep the content hash and fix the Task reference;
do not create a manual alias. Preserve and cancel the blocked validation run,
sync the corrected project revision, then run the complete pipeline again.
See [Kustomize transformer configuration](https://github.com/kubernetes-sigs/kustomize/tree/master/examples/transformerconfigs).

The current `oc create --dry-run=client -f <directory> -o json` emits one JSON
value per manifest. Promotion decodes the complete stream (or a single native
List), then applies the same runtime allowlist to every object before publishing.
`JSONDecodeError: Extra data` is a parser defect, not permission to publish only
the first object. Malformed trailing output and later disallowed objects refuse.

With Tekton, AI Pipelines and MTA installed, short names such as `pipeline` and `task` can resolve
to another API group. Enrollment and validation use `pipelines.tekton.dev`,
`pipelineruns.tekton.dev` and `tasks.tekton.dev` explicitly. Do not expand the
project's permissions to the unrelated API to make an ambiguous query succeed.

### Stage 070 stays OutOfSync after a successful workspace sync

If Argo reports only the two platform `coolstore-inventory-service` workspaces as
OutOfSync, inspect the normalized comparison before changing ignore rules. Git
declares only `argocd.argoproj.io/sync-options: SkipDryRunOnMissingResource=true`
on these DevWorkspaces (`070-devspaces/agentic-workspace.yaml`). Historical: an
earlier hook removed that annotation, and the Sync hook
`job-repair-devworkspace-sync-options` that later reset it and replaced legacy
`Force`/`Replace` values was removed from `070-devspaces` on 2026-12-21, because
the OpenShift 5.0 baseline is a fresh install with no legacy workspaces. On a
cluster whose workspaces still carry another value, read it first:

```bash
for ns in wksp-ai-developer wksp-ai-admin; do
  oc get devworkspace coolstore-inventory-service -n "$ns" \
    -o jsonpath='{.metadata.annotations.argocd\.argoproj\.io/sync-options}{"\n"}'
done
```

Set the declared value once on the workspace that differs, as the removed hook
did; it does not start a workspace or change its ID:

```bash
oc annotate devworkspace coolstore-inventory-service -n wksp-ai-developer \
  argocd.argoproj.io/sync-options=SkipDryRunOnMissingResource=true --overwrite
```

Do not hide this metadata conflict with a broad ignore.

## Stage 070 account switching leaves an old session or rejects popup state

**Where it appears:** Developer Hub/shared SSO after switching between the demo personas.

**Observed on 2026-10-14:** an older platform-realm session failed front-channel logout with `Identity Provider [openshift] not found` after that provider was disabled in favour of the direct base-SSO broker. Supported per-user logout cleared only the selected developer's sessions. It changes session revocation metadata; it does not change the account's identity, password or roles. New GitLab, SonarQube, MTA, Dev Spaces and GitOps logins as the second persona passed.

Separately, automated Developer Hub popup starts produced two `/api/auth/oidc/start` requests milliseconds apart and a rejected state value. A single manual sign-in succeeded as AI Admin. The request duplication's underlying cause is not established; do not classify it as an IdP password or account-linking defect, or count automation as qualified.

**Check:** use one active sign-in flow, identify the actual application user after callback, and correlate sanitized request paths/timestamps. Keep tokens, cookies, authorization codes and credential values out of diagnostic output. Preserve the state-validation error rather than disabling the check.

**Recover:** close competing sign-in popups and perform one fresh login. For a retained legacy session that cannot log out, use the supported Keycloak administrator session controls for that named user only, then sign in through the current broker. Do not re-enable the retired identity provider, delete federation links, recreate users or relax state/signature checks to pass validation. SonarQube's local logout does not promise global single logout.

## Stage 070 portal component has no CD tab

**Where it appears:** the new-project component in Developer Hub 1.10.5.

**Observed:** direct GitOps login and the portal's CI/Topology/Kubernetes views pass, but the component exposes no CD tab. The current pinned Argo frontend has no explicit frontend mounting configuration, and its backend is from the other Argo plugin family. Package installation alone does not qualify the integration.

**Check:** compare the deployed plugin configuration and entity annotations with the official [RHDH 2.1 Argo configuration](https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/integrate-con_track_deployment_history_and_rollouts_with_argo_cd). Red Hat recommends matching Community frontend/backend plugins and explicit CD/summary mount points.

**Recover:** prepare and review the smallest matching-pair/mount correction, retain the existing scoped GitOps reader, deploy normally, and verify the real component shows the expected application, revision and image. Do not grant broader reader permissions merely to make the tab appear. This validation/documentation change does not implement that correction.


## Stage 070 correction deployment or credential validation refuses

A Stage 070 checkout that differs from the tracked branch (modified, unpushed, behind or untracked stage source) is refused before any write. Push or pull the stage source and re-run `deploy.sh`; inspect the native operation and its hook results rather than selectively applying operands. Exact auto-sync already in progress is joined. A permanent enrollment failure is not “pending”: inspect the issue IID/refusal reason and fix the request before removing its refusal label.

A missing credential annotation does not prove that its earlier copy is harmless. Argo’s declarative Secrets need both the resource SSA setting and the disabled client-apply migration bridge; otherwise a later full sync can recreate copies. The vendor Rails write must also use the corrected renderer. Complete the reviewed operator rotation and preserve its non-secret report. Never print the Secret, restore a revoked predecessor or rerun all rotations after one partial failure. Portal environment tokens require a normal backend rollout after both copies are persisted. Dev Spaces OAuth renewal preserves its application ID; verify fresh private-source access after operator reconciliation. Keycloak client credentials must work only in the retained application realm, with base/master administration denied.

If the temporary GitLab bootstrap account can still write Secrets or exec while the stage is idle, inspect `stage070-bootstrap-cleanup` and the terminal native hook status. A control-plane interruption can prevent SyncFail/PostSync cleanup. Finish the reviewed exact-binding cleanup; do not remove all RBAC in a namespace or treat a selective sync as full acceptance.

If a service becomes unreachable after ingress policy installation, distinguish the external Route from its direct service address. Inspect the source namespace's documented ingress/monitoring labels and the Sonar TCP/9000 allow list. Egress was not changed by this package. Test both a required allowed path and an unrelated denied path before acceptance; do not disable all policies as a diagnostic shortcut. Keep models stopped throughout these checks.

## Stage 070 broker logout reports Invalid redirect uri

The current base-SSO broker returns logout to `/realms/platform/broker/base-sso/endpoint/logout_response`, a different URL from its login callback. The initial configuration omitted the client’s valid post-logout URI. The correction declares only that exact HTTPS endpoint in `post.logout.redirect.uris`; login redirects, scopes and user links remain unchanged. Do not allow arbitrary callbacks or disable redirect checks. [Red Hat Keycloak broker guidance](https://docs.redhat.com/en/documentation/red_hat_build_of_keycloak/26.4/html-single/securing_applications_and_services_guide/index) describes the separate post-logout setting.

The reviewed correction is published and deployed at `5c16b8c9`. Real browser logout reaches sign-in, fresh developer login succeeds, the exact callback is accepted and a foreign callback is refused. For an older retained session that still cannot log out, use supported session controls for that exact user, then verify fresh login and unchanged identity/roles. A successful login alone does not qualify logout. Keep token-bearing logout URLs out of logs and screenshots.

## Stage 070 running workspace retains an expired GitLab credential

GitLab OAuth tokens expire after two hours in the current supported configuration. Native reauthorization can renew the user token while the running workspace’s separate Git credential carrier still holds the expired value. On 2026-10-14, the renewed token authenticated as `platform-developer` (200), while the Git carrier returned401; temporary clone still refused and the product tree stayed unchanged. This is not a proven rotation-induced revocation.

Inspect carrier metadata and provider status without printing values. Keep the same user, application, scopes and expiry when renewing. Do not inject a shared PAT, extend token lifetime or recreate a workspace to hide the failure. Normal dashboard Stop then Open, after native reauthorization, refreshed the carrier and passed private clone on the same validation workspace. The UID/PVC, images, complete workspace specification and clean product tree were retained; it finished Running. Check for active work and snapshot first. This qualifies that bounded renewal/restart path, not uninterrupted hot refresh of a running Git mount.

## Workspace task terminal dies and Quarkus dev mode never starts

**Affected stage:** Stages 110 and 120 (the `coolstore-inventory-service` workspaces), first Maven run on an empty cache

**Symptom:** **2. Start Development mode** stops printing, nothing listens on port 8080, and the editor shows
`Activity tracker: Failed to ping che-machine-exec: fetch failed`. `/checode/entrypoint-logs.txt` in the
`tooling-container` ends with `panic: concurrent write to websocket connection` from `che-machine-exec`.

**Likely cause:** a new workspace or a demo reset (`reset-coolstore.sh` deletes the workspace storage) starts with an
empty `~/.m2`, and Maven printed a line for every download. Under that output the terminal backend `che-machine-exec`
panicked; the task's Maven process keeps running but blocks writing to its unread terminal, so it never reaches the
compile. The devfile commands now pass `-ntp` (no transfer progress) so first runs stay quiet.

**Recover:** Stop then Open the workspace from the Dev Spaces dashboard (this restarts `che-machine-exec`, ends the
blocked Maven and, after two hours, also refreshes the GitLab credential; see the previous section). `/home/user` is on
the workspace storage, so whatever Maven already downloaded is kept. Run the task again.

## Stage 070 project-provisioner fails: Enrollment has terminal refusals

**Symptom:** `070-pipelines` is Degraded because the `app-platform-build/project-provisioner` CronJob fails each run
with `REFUSE enrollment: <iid> requires correction of the recorded request`.

**Likely cause:** an open `platform-enrollment` issue in the private registration project carries
`platform-enrollment-refused` (for example a migration run whose first enrollment hit a GitLab error). The reconciler
never retries a refused request.

**Recover:** remove the project with `stages/070-advanced-app-platform/demo-reset/delete-project.sh NAME --yes`. Once
the GitLab project is archived or deleted, the reconciler closes its refused request on the next run. To keep the project instead,
file a corrected enrollment request from the Developer Hub template.

A request whose project is archived or deleted while its enrollment is still in flight (a demo reset right after the
template run) is closed as retired on that run, without a failed Job.

## Stage 130 workspace autostart refuses PROTOCOL_UNBOUND

**Symptom:** a new migration workspace starts, but `/projects/modernized/.hermes/AUTOSTART-STATUS` reads `"state":
"failed"` with `REFUSE PROTOCOL_UNBOUND: the run requested outcome-board/v2 in its initial commit and the run control
selects no board protocol`. The run's `<run>-run-control` ConfigMap shows `protocol_request.state: "unreadable
(CalledProcessError)"`; Stage 130 validate fails "provisioned migration runs read their own request".

**Likely cause:** the provisioning PipelineRun (service account `migration-run-provisioner`) could not read the run's
`migration-source-<run>` reader token in `app-platform-build`. Before the fix, Role `<run>.runs` was bound only to the
project's bootstrap Job.

**Recover:** the run control is written once, so a run provisioned without its request cannot be repaired in place.
Make sure the platform includes the `run-provisioning-binding.yaml` subject for `migration-run-provisioner`, retire the
run with `demo-reset/delete-project.sh <run> --yes`, and create a new run from the Developer Hub template.

## Developer Hub sign-in returns 500 after a cluster restart

**Symptom:** after the cluster resumes, every Developer Hub sign-in fails; `/api/auth/oidc/start` returns HTTP 500 and
the backend log shows `expected 200 OK, got: 503 Service Unavailable` or `ECONNRESET` (host `sso.apps.<cluster
domain>`), first as an `Unhandled rejection` during startup. Keycloak answers normally when you query it later.

**Cause:** the OIDC auth provider reads the platform realm's discovery document once when the backend starts and keeps
a failed read. If Keycloak is still starting at that moment, sign-in stays broken until the backend restarts.

**Prevention:** the Backstage CR (`070-rhdh/rhdh-instance/backstage.yaml`) adds the `wait-for-sso` init container, which
holds the backend until discovery answers 200 three times in a row. Stage 070 `validate.sh` checks that sign-in
redirects to the platform realm (HTTP 302).

**Recover:** delete the `backstage-developer-hub` pod in `rhdh`; the operator recreates it with the unchanged spec.

## MTA View Shows "No analysis providers are registered"

**Affected stage:** Stage 140 (and any Che Code workspace with MTA Java)

**Likely cause:** MTA Java registers its analysis provider through the Java language server, and only when that server runs in Standard mode. The workspace reads `java.server.launchMode` from the `.code-workspace` file Che Code opens. When the setting is missing there, or a postStart command writes it after Che Code has already created `/projects/.code-workspace`, the server starts in LightWeight mode and no provider registers. Stage 140 commits the setting in the project's own `.code-workspace` (a single-project devfile makes Che Code open `/projects/<project>/.code-workspace`).

**Diagnose:**

```bash
./stages/140-mta-assisted-migration/validate.sh --project coolstore-cart
```

In the workspace terminal, a Standard-mode server runs with a `jdt_ws` data directory:

```bash
ps -eo args | grep '[r]edhat.java/jdt_ws'
```

**Recover:** Confirm the project's `.code-workspace` carries `"java.server.launchMode": "Standard"` and is the file the editor opened (**File → Open Workspace from File** if another one is open), then run **Java: Clean Java Language Server Workspace** or restart the workspace.

## MTA Core Fails To Start With `EROFS` On The First Folder

**Affected stage:** Stage 140 (and any workspace whose first folder is read-only)

**Likely cause:** On activation MTA Core creates `.vscode/` state under the first workspace folder. A read-only first folder (a mounted legacy source, for example) stops the extension with `EROFS: read-only file system, mkdir '<folder>/.vscode'`. MTA Core also expects a single-folder workspace.

**Diagnose:** Open **Output → Migration Toolkit for Applications** in the workspace, or list the folders of the workspace file the editor opened:

```bash
jq '.folders' /projects/*/.code-workspace /projects/.code-workspace 2>/dev/null
```

**Recover:** Keep the writable project repository as the only folder. Stage 140 copies the legacy code into the project repository for this reason.

## MTA Extension Cannot Download The Analyzer (HTTP 500)

**Affected stage:** Stage 140

**Likely cause:** Without `mta-core.analyzerPath`, MTA Core downloads the analyzer RPC binary on first use. The workspace cannot reach the download host, or the host answers with an error. The Stage 140 workspace image ships the 8.3.3 analyzer at `/opt/mta-analyzer-rpc/mta-analyzer-rpc` and the project's `.code-workspace` points `mta-core.analyzerPath` at it.

**Diagnose:**

```bash
ls -l /opt/mta-analyzer-rpc/mta-analyzer-rpc
jq '.settings["mta-core.analyzerPath"]' /projects/*/.code-workspace
```

**Recover:** Open the workspace from a project created by the **Migrate with MTA** template (its devfile pins the Stage 140 image). If the image is rebuilt, record the new digest as described in [`workspace-image/README.md`](../stages/140-mta-assisted-migration/workspace-image/README.md).

## MTA Analysis View Reports "Failed To Establish Connection To The Model"

**Affected stage:** Stage 140

**Likely cause:** Developer Lightspeed loaded the sample `provider-settings.yaml` (an OpenAI `gpt-4o` provider with an empty key) instead of the workspace's MaaS provider. The workspace writes its own file at every start (devfile postStart `mta-provider-settings`); the file is missing when the workspace was created from an older template, and the key is missing when `workspace-maas-credentials` is not mounted, so `OPENAI_API_KEY` stays the literal `$(MAAS_API_KEY)`.

**Diagnose** (in a workspace terminal):

```bash
cat /checode/remote/data/User/globalStorage/redhat.mta-core/settings/provider-settings.yaml
[ "$OPENAI_API_KEY" = "$MAAS_API_KEY" ] && echo "key passed" || echo "key not passed"
curl -s -o /dev/null -w '%{http_code}\n' -H "Authorization: Bearer $MAAS_API_KEY" "$MAAS_API_BASE_URL/models"
```

**Recover:** Restart the workspace so postStart writes the provider settings again, then reload the window. For a workspace created before the change, recreate the project from the **Migrate with MTA** template, or copy the `OPENAI_API_KEY` env entry, the `mta-provider-settings` command and its postStart event from the skeleton devfile into the DevWorkspace. Check the model access with `./stages/140-mta-assisted-migration/validate.sh --project NAME`.
