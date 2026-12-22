# Local Models (`040-local-models`)

This Application serves the two private models on the cluster with Distributed Inference with llm-d
(`LLMInferenceService`) and publishes each to Models-as-a-Service (MaaS) with a `MaaSModelRef`: the shared coding model
`qwen3-8-27b` (Qwen 3.8 27B) and `mistral-small4-119b` (Mistral Small 4 119B, the showback demo's dedicated Marketing
model), one RTX PRO 6000 GPU each, on GPU nodes from `020-gpu-machinesets`. It also owns the `internal-models` project, its Kueue LocalQueues and two
reusable deployment templates for the dashboard. Developers, Dev Spaces workspaces, agents, the Gen AI playground and
Stage 050 evaluations consume the models only through the MaaS gateway, never through the pod.

| | |
|---|---|
| Argo CD Application | `040-local-models` ([manifest](../../../applications/040-local-models.yaml)) |
| Deployed by | `stages/040-governed-models-as-a-service/deploy.sh` (deploy-order 5, together with `040-external-models`) |
| Validated by | `stages/040-governed-models-as-a-service/validate.sh --readiness` (runs `stages/040-governed-models-as-a-service/validate.sh`: model spec equals Git except delegated `replicas`, Ready condition unless parked, owned workloads, route listener set and canonical model header, `MaaSModelRef` Ready/GovernanceAttached/RuntimeReady, template spec and labels); `scripts/stage-apps.sh status` (Synced and Healthy at the deployed revision) |
| Sync | Automated, `prune` and `selfHeal`. Sync options `CreateNamespace`, `SkipDryRunOnMissingResource`, `RespectIgnoreDifferences` (and a `ServerSideDiff=true` sync option that has no effect). Compare option `ServerSideDiff=true` (annotation). `ignoreDifferences` on each `LLMInferenceService`: `/spec/replicas` and the `modelregistry.opendatahub.io/*` labels |
| Depends on | Stage 010 (OpenShift AI with KServe and the `rhods-admins` group), Stage 020 (`gpu-rtxpro6000` hardware profile, `cq-gpu-rtxpro6000` and `cq-gpu-reserved-demo` ClusterQueues sized from the GPU nodes), `040-maas-platform` (MaaS enabled), `040-gateway-governance` (Gateway `maas-default-gateway` with listeners `api`, `qwen3-8` and `mistral-small4`) |
| Used by | `040-model-access` (every subscription lists `qwen3-8-27b`), `040-showback-demo` (only Marketing's use-case subscriptions reach `mistral-small4-119b`), `040-genai-studio` (OpenShift Ops Assistant agent), Stage 050 evaluations, Stage 060 agent runtime subscriptions, Stage 070 Dev Spaces and MTA, `stages/040-governed-models-as-a-service/deploy.sh` (Model Registry entries) |

## Why

OpenShift AI 3.5 deploys large language models with Distributed Inference with llm-d. The `LLMInferenceService`
resource gives the model an inference scheduler (endpoint picker), an `InferencePool` and Gateway API routes, and
OpenShift AI enables authentication on it through Red Hat Connectivity Link [1]. MaaS then publishes the model through a
`MaaSModelRef`, so that subscriptions, API keys and token limits apply to it [2]. This keeps sensitive code on a private
model that runs inside the cluster, behind the same governed gateway as the approved external models.

The model, its MaaS reference and the project are one Application because they change together: switching the checkpoint
or the serving arguments syncs only this component. Access policies are a separate Application (`040-model-access`),
so changing who may use the model does not touch the serving deployment.

The two `LLMInferenceServiceConfig` objects are administrator topology templates for the deployment wizard's topology
selector [1, chapter 2]: one single-node workload template with one exclusive NVIDIA GPU, and one router template with
queue-based scoring. The Git-managed model does not reference them; they are offered to dashboard users who deploy their
own models.

## What

### Project and access

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| Namespace | `internal-models` | cluster | Project for private models. Labels: `opendatahub.io/dashboard`, `kueue.openshift.io/managed`, Pod Security `restricted` audit/warn. The Gateway `api`, `qwen3-8` and `mistral-small4` listeners admit it by name. Wave 1, `Prune=false,Delete=false` |
| RoleBinding | `rhods-admins-internal-models-admin` | `internal-models` | ClusterRole `admin` for group `rhods-admins` (hosting administrators). Wave 3 |
| LocalQueue | `lq-gpu-rtxpro6000` | `internal-models` | Queue for the RTX PRO 6000 flavor (ClusterQueue `cq-gpu-rtxpro6000`). Used by both models. Wave 8 |
| LocalQueue | `lq-gpu-reserved-demo` | `internal-models` | Queue for the L40S flavor (ClusterQueue `cq-gpu-reserved-demo`), used by the `gpu-reserved-demo` hardware profile. No model in Git uses it. Wave 8 |
| Namespace | `promoted-models` | cluster | **Promoted Models** (`promoted-models.yaml`): production project for models that passed Stage 050 qualification and are deployed from the model registry in the dashboard with **Publish as MaaS** (the deployments, their `MaaSModelRef`s and their subscriptions are not in Git). Same labels as `internal-models`; admitted only by the Gateway `promoted-models` listener, because the dashboard's gateway reference carries no `sectionName` and a second local model on `api` would take over Qwen's endpoint picker (RHOAIENG-93709). Wave 1, `Prune=false,Delete=false` |
| RoleBinding | `rhods-admins-promoted-models-admin` | `promoted-models` | ClusterRole `admin` for `rhods-admins`. Wave 3 |
| LocalQueue | `lq-gpu-rtxpro6000` | `promoted-models` | Queue of the `gpu-rtxpro6000` hardware profile in this project. Wave 8 |

### Dashboard deployment templates (`redhat-ods-applications`)

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| LLMInferenceServiceConfig | `single-node-exclusive-gpu` | `redhat-ods-applications` | `opendatahub.io/config-type: workload-single-node`: one replica, 2-4 CPU, 16-24 GiB, one `nvidia.com/gpu`. Wave 15 |
| LLMInferenceServiceConfig | `single-node-queue-router` | `redhat-ods-applications` | `opendatahub.io/config-type: router`, `opendatahub.io/supported-topologies: ["workload-single-node"]`: endpoint picker with `queue-scorer` and `max-score-picker`, an inline `llm-d.ai/v1` `EndpointPickerConfig` (whether it still starts on RHOAI 3.6 is an open check in `BACKLOG.md`). Wave 15 |

### Model serving and MaaS publication

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| LLMInferenceService (`serving.kserve.io/v1alpha2`) | `qwen3-8-27b` | `internal-models` | vLLM serving of `RedHatAI/Qwen3.8-27B-NVFP4` at a pinned Hugging Face revision on one RTX PRO 6000 (hardware profile `gpu-rtxpro6000`, queue `lq-gpu-rtxpro6000`). Routes on Gateway `maas-default-gateway` listeners `qwen3-8` and `api`. Wave 16 |
| MaaSModelRef | `qwen3-8-27b` | `internal-models` | Publishes the model to MaaS. Clients use the canonical id `publishers/internal-models/models/qwen3-8-27b` on the common `/v1` base. Wave 17 |
| LLMInferenceService (`serving.kserve.io/v1alpha2`) | `mistral-small4-119b` | `internal-models` | vLLM serving of `RedHatAI/Mistral-Small-4-119B-2603-NVFP4` at a pinned Hugging Face revision on the second RTX PRO 6000 (same profile and queue). Routes on Gateway `maas-default-gateway` listener `mistral-small4` only. Wave 16 |
| MaaSModelRef | `mistral-small4-119b` | `internal-models` | Publishes the model to MaaS. Clients use the canonical id `publishers/internal-models/models/mistral-small4-119b` on `https://mistral-small4-maas.<apps-domain>/v1`. Wave 17 |

### Optional Kustomize component `components/qwen38-fp8`

Not rendered by default. When listed under `components:` in `kustomization.yaml`, it patches the same two objects:
checkpoint `Qwen/Qwen3.8-27B-FP8` (pinned revision), label `demo.rhoai.io/quantization: fp8`, display name and
description, and the container environment variable `VLLM_USE_DEEP_GEMM=0`. The model id `qwen3-8-27b`, GPU and serving
arguments stay the same, so clients and subscriptions do not change.

### `monitoring/`: serving health

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| PrometheusRule | `vllm-serving-health` | `internal-models` | Recording rules for p95 time to first token, p95 inter-token latency, KV cache use. Alerts `VLLMHighTimeToFirstToken` (p95 > 2 s for 10 min), `VLLMRequestQueueBacklog` (> 8 waiting for 10 min), `VLLMKVCachePressure` (> 90% for 10 min), `VLLMModelServingDown` (no metrics for 15 min, severity `info`: it also fires while a model is parked or the GPU nodes are scaled to zero, so it is not a page) (wave 20) |
| RoleBinding | `rhoai-demo-monitoring-rules-view` | `internal-models` | ClusterRole `monitoring-rules-view` for Groups `rhoai-developers` and `rhods-admins` (wave 20) |

### Objects not in Git

| Object | Owner |
|---|---|
| Per model: Deployments `<model>-kserve` (vLLM, owner of the GPU) and `<model>-kserve-router-scheduler` (endpoint picker), Services, `InferencePool`, HTTPRoute `<model>-kserve-route`; the endpoint picker's configuration (the controller's default) | OpenShift AI KServe controller, from the `LLMInferenceService` |
| Auth and rate-limit policies on the model route | MaaS and Connectivity Link controllers, from `MaaSModelRef`, subscriptions and auth policies |
| Labels `modelregistry.opendatahub.io/registered-model-id`, `model-version-id` and `inference-service-id` on each `LLMInferenceService` | `stages/040-governed-models-as-a-service/deploy.sh` (links the deployment to its Model Registry entry) |
| `spec.replicas` at runtime | Operators (`oc scale`/patch); Argo CD ignores it |

## How

**Ordering.** The Application has Argo CD wave 4 and deploy-order 5. Inside it: namespace (1), RoleBinding (3),
LocalQueues (8), templates (15), the `LLMInferenceService`s (16), the `MaaSModelRef`s (17). Every custom resource carries
`SkipDryRunOnMissingResource=true` so a first sync does not fail before the CRDs exist [5].

**Model artifact.** `spec.model.uri` is Red Hat's ModelCar for `RedHatAI/Qwen3.8-27B-NVFP4` from the Red Hat Validated
Models catalog (`oci://registry.redhat.io/rhai/modelcar-redhatai-qwen3-8-27b-nvfp4`, tag `3.0`, validated on RHOAI 3.5.0
and vLLM 0.24.0), pinned by digest so the artifact is immutable. The image is mounted into the pod, so no storage
initializer downloads the weights. The catalog notes updated quantization scales against the earlier Hugging Face
revision `2889ddee`, which the 2026-10-13 serving study and the Stage 050 qualification measured; both predate this
artifact. `model-registry-metadata.json` names each image repository under `artifact`, which is how `deploy.sh` and
`validate.sh` map a ModelCar to its registered model.

**Runtime.** No image, `command` or `args` override. The OpenShift AI operator supplies the supported vLLM image, and the
platform template `v3-6-0-kserve-config-llm-template` starts it: the launch script serves the model under its name and
`publishers/internal-models/models/<name>`, adds the TLS arguments, the root path, access-log filtering and the shutdown
timeout, then appends the `VLLM_ADDITIONAL_ARGS` environment variable of the `main` container [10]. The script evaluates
the value, so JSON arguments are single-quoted. An OpenShift AI upgrade brings its new default arguments without a change
here. Non-default arguments and their reasons:

| Argument | Reason |
|---|---|
| `--max-model-len=262144`, `--kv-cache-dtype=fp8`, `--gpu-memory-utilization=0.75` | Full context window for coding agents; FP8 KV cache fits about six full-window requests on the 96 GB GPU (serving study at 0.90, `docs/OPERATIONS.md`, "Model serving study and default model (2026-10-13)"). 0.75 since RHOAI 3.6: its runtime autotunes FP4 kernels after allocating the KV cache, and the tuning ran out of GPU memory at 0.90 and at 0.85; at 0.75 the KV pool holds about 1.4M tokens, five full-window requests |
| `--max-num-batched-tokens=16384`, `--async-scheduling` | The 2026-10-13 study profile. No MTP speculative decoding: RHOAI 3.6 has not validated tool calling with speculative decoding or MTP and says to disable them for tool-calling workloads [11]; the study's 776 ms first token and 302.6 output tokens/s were measured with MTP on the earlier revision |
| `--max-num-seqs=16` | A Stage 050 evaluation request with 16 samples decodes in one batch |
| `--enable-prefix-caching`, `--mamba-cache-mode=align` | Prefix caching for the hybrid model; this runtime rejects mode `all` |
| `--override-generation-config=...`, `--default-chat-template-kwargs={"enable_thinking":false}` | Qwen's recommended non-thinking sampling (temperature 0.7, top_p 0.8, top_k 20, presence_penalty 1.5) together with non-thinking mode [9]. Requests can override both |
| `--reasoning-parser=qwen3`, `--enable-auto-tool-choice`, `--tool-call-parser=qwen3_xml` | Tool calling for coding agents, through `VLLM_ADDITIONAL_ARGS` as the product docs show [1, chapter 9] |
| `--language-model-only`, `--enable-force-include-usage` | Text-only serving; usage in every response so MaaS token metering works |

Probes use HTTPS `/health` with a 600 s liveness delay and up to 10 minutes of readiness failures, for the model
download and load. A 60-minute startup probe (360 x 10 s) replaces the platform default of 10 minutes: on the RHOAI 3.6
runtime a cold start runs FlashInfer FP4 autotuning after the weights load (about 16 minutes for Qwen on one RTX PRO
6000), and the default killed vLLM mid-warmup. Kueue's gang-scheduling timeout, set by the Stage 020 deploy, is 60
minutes to match; its 30-minute default evicted every cold Qwen start on a new GPU node. `rolloutStrategy` sets `maxSurge: 0` and `maxUnavailable: 1` on both models: each replica needs one GPU from a
queue sized to the GPU nodes, so the default rolling update (one surge pod) waited for a second GPU and never finished.
A spec change now replaces the pod in place, with a short outage. Resources: 2-4 CPU, 16-24 GiB memory, one GPU, and a 2 GiB in-memory `/dev/shm`.

**Scheduling.** The hardware profile `gpu-rtxpro6000` (Stage 020) is a queue-type profile that names `lq-gpu-rtxpro6000`;
the Kueue resource flavor places the pod on the RTX PRO 6000 node. The `kueue.x-k8s.io/queue-name` label on the model and
`kueue.openshift.io/managed=true` on the namespace follow the documented Kueue enforcement [3]. The template adds the GPU
toleration `nvidia.com/gpu`, the taint NVIDIA documents for dedicated GPU nodes.

**Mistral Small 4.** `mistral-small4-119b` follows the same pattern: Red Hat's ModelCar
(`modelcar-mistral-small-4-119b-2603-nvfp4`, tag `3.0`, validated on RHOAI 3.4 and vLLM 0.18.0) pinned by digest, the
platform launch script with `VLLM_ADDITIONAL_ARGS`, hardware profile `gpu-rtxpro6000`, the controller's default scheduler, `security.opendatahub.io/enable-auth`, and Git
`replicas: 1` delegated to operators. Its differences and why:

| Setting | Reason |
|---|---|
| Gateway listener `mistral-small4` only, not `api` | Known issue RHOAIENG-93709: a second local model on the shared `api` listener hands the Qwen route this model's endpoint picker and every Qwen call through MaaS fails ([Troubleshooting](../../../../docs/TROUBLESHOOTING.md#qwen-calls-through-maas-hang-then-return-503)). Add the `api` ref once the gateway's Istio carries istio/istio#61601 |
| `--reasoning-parser=mistral`, `--enable-auto-tool-choice`, `--tool-call-parser=mistral` | The model card's vLLM command. The chat template defaults to `reasoning_effort` `none` (non-thinking, as Qwen); clients ask for `high` per request |
| `--max-model-len=262144`, `--max-num-seqs=16`, `--max-num-batched-tokens=16384` | Same window and batch as Qwen; the KV pool held 868,592 tokens on this GPU (2026-10-27), about three full-window requests. The checkpoint uses MLA, so the KV cache dtype stays the default |
| `startupProbe` 360 x 10 s; 4-7 CPU, 48-56 GiB | Loading about 66 GB of weights takes about 10 minutes, then the FP4 autotune runs; host memory for a 70.8 GB checkpoint (30 GiB in use once loaded). The ModelCar replaces the Hugging Face download, which the RHOAI 3.6 storage initializer could not finish (OOMKilled at its 24Gi limit) |

Qualification on this cluster is open in `BACKLOG.md`. On a cluster with one RTX PRO 6000 node, park it with
`oc patch llminferenceservice mistral-small4-119b -n internal-models --type merge -p '{"spec":{"replicas":0}}'` (the LLMInferenceService CRD has no scale subresource, so `oc scale` fails).

**Router.** Both models set `router.scheduler: {}`: the KServe controller of RHOAI 3.6 creates the `InferencePool` and
the endpoint picker from its default scheduler configuration (`kserve-config-llm-scheduler` and its default
`EndpointPickerConfig` preset). Git holds no pool or picker configuration, so a product upgrade brings its new
defaults. The documented default profile scores queue depth, KV cache utilization and prefix-cache hits
[1, chapter 10].

**Gateway and authentication.** `router.gateway.refs` attaches the Qwen route to listener `qwen3-8` (the dedicated
compatibility hostname) and `api` (the shared `/v1` hostname with body-based model routing), and the Mistral route to
`mistral-small4` only.
`security.opendatahub.io/enable-auth: "true"` keeps platform authentication on explicitly [1, chapter 5].

**Delegated fields.** `ignoreDifferences` with `RespectIgnoreDifferences=true` [6][5] hands two things to runtime owners:
- `/spec/replicas`: a model is parked at 0 to save GPU cost and resumed by an operator. Git says 1. Because the
  rollout uses `maxSurge`, a serving change with both GPUs busy needs the old workload pod deleted first (comment in the
  manifest).
- The `modelregistry.opendatahub.io/*` labels: `stages/040-governed-models-as-a-service/deploy.sh` stamps the model and version ids
  after it registers the checkpoint, and `inference-service-id` after it writes the registry's deployment record (the
  registry controller records only `serving.kserve.io` InferenceServices). Git only sets `modelregistry.opendatahub.io/name: demo-registry`.

**Switching to FP8.** Add `components: [components/qwen38-fp8]` to `kustomization.yaml`, publish, and run
`stages/040-governed-models-as-a-service/deploy.sh` [7]. The Application tracks the branch, so there is nothing to
re-pin. The component sets `VLLM_USE_DEEP_GEMM=0` because vLLM's DeepGEMM warm-up has no FP8
recipe for this GPU (sm120) and aborts startup. `stages/040-governed-models-as-a-service/deploy.sh` also registers every prepared component's
checkpoint without deployment linkage, so the registry lists both builds.

**Registry labels.** `model-registry-metadata.json` declares the labels and properties of each Qwen record, keyed by
registered model name (`Qwen3.8-27B-NVFP4`: `shared`, `production`, `coding`, `tool-calling`; `Qwen3.8-27B-FP8`:
`onboarding-candidate`, `coding`, `tool-calling`; `Mistral-Small-4-119B-2603-NVFP4`: `dedicated`, `production`,
`text-generation`, `tool-calling`). It is read by `deploy.sh` and `validate.sh`, not applied by Argo CD;
edit it in Git and rerun `deploy.sh`, which makes the labels exactly the declared set.

**Secrets.** None. The Hugging Face checkpoints are public and are fetched by the KServe storage initializer.

**Cluster-specific values.** None in this component. Gateway hostnames are patched into `040-gateway-governance` by
`deploy.sh`.

## Validation

`validate.sh --readiness` checks, for each model, that the live `LLMInferenceService` contains the rendered spec (except delegated
`replicas`), that it is Ready unless parked (replicas 0 with the delegation in place), that its workloads are owned and
complete, that its single route attaches to exactly its listeners (`qwen3-8` and `api`, or `mistral-small4`) with the
canonical `x-gateway-model-name` match on `/v1/chat/completions` on `api`, that the `MaaSModelRef` is Ready with its governance and runtime
conditions current, and that both templates match Git and are owned by this Application. Inference, streaming and quota
are checked only by `validate.sh --functional` with a persona kubeconfig.

By hand (read-only):

```bash
oc get llminferenceservice -n internal-models \
  -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.spec.replicas}{" "}{range .status.conditions[*]}{.type}={.status} {end}{"\n"}{end}'
oc get maasmodelref -n internal-models
```

## Alignment with official guidance

| Topic | Official guidance (link) | This repository | Status |
|---|---|---|---|
| Serving API | llm-d deployments use `LLMInferenceService` [1] | `serving.kserve.io/v1alpha2` `LLMInferenceService` | Aligned |
| Support status | The topology selector and Gateway discovery are Technology Preview; core MaaS governance is generally available, while external models and vLLM deployment on MaaS are Technology Preview [1][4] | Demo platform, not production | Aligned |
| Runtime image | Platform-supplied vLLM runtime [1] | No image override | Aligned |
| Model artifact | Validated models from the Red Hat catalog, served from their ModelCar | Red Hat ModelCars pinned by digest | Aligned |
| Tool calling with speculative decoding | Not validated; disable speculative decoding or MTP for tool-calling workloads [11] | No speculative decoding on either model | Aligned |
| vLLM arguments | Tool-calling flags through `VLLM_ADDITIONAL_ARGS`; a custom `args` list overrides the platform default [1, chapters 8-9] | No `command` or `args`; the serving choices in `VLLM_ADDITIONAL_ARGS` [10] | Aligned |
| Request routing | Default profile with queue, KV-cache, prefix-cache and no-hit-LRU scorers; inline config allowed [1, chapter 10] | `scheduler: {}`: the controller's default pool and picker configuration | Aligned |
| Authentication | Enabled by default with Connectivity Link; annotation `security.opendatahub.io/enable-auth` [1, chapter 5] | Annotation set to `"true"` | Aligned |
| MaaS publication | Publish with a `MaaSModelRef` in the model's namespace [2] | `MaaSModelRef` `qwen3-8-27b` in `internal-models` | Aligned |
| Kueue | Managed namespace label, `kueue.x-k8s.io/queue-name` label, dashboard model servers use a hardware profile with a local queue [3] | All three present | Aligned |
| Topology templates | Administrators create `LLMInferenceServiceConfig` templates with `opendatahub.io/config-type`; router templates declare `opendatahub.io/supported-topologies` [1, chapter 2] | Two templates with these labels/annotation | Aligned |
| Model validation | Red Hat validated models are listed per release | `RedHatAI/Qwen3.8-27B-NVFP4` and `RedHatAI/Mistral-Small-4-119B-2603-NVFP4` are not in that list; recorded in `BACKLOG.md` | Gap (compatibility only, not validated) |
| Model artifact | Immutable model source | Pinned Hugging Face revision; no OCI modelcar available | Aligned |
| GitOps delegation | `ignoreDifferences` JSON pointers with `RespectIgnoreDifferences` [6][5] | `replicas` and registry id labels only | Aligned |
| Shared `/v1` routing | Every MaaS model on the shared hostname with body-based routing [2] | Mistral on its own listener (RHOAIENG-93709) | Deviation (product defect; revert when the gateway's Istio is fixed) |
| Optional variant | Kustomize Components are switched on with `components:` [8] | `components/qwen38-fp8`, off by default | Aligned |

## References

1. Deploy models by using Distributed Inference with llm-d, Red Hat OpenShift AI 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/deploy-deploying_models_using_distributed_inference
2. Control model access within a cluster with MaaS, Red Hat OpenShift AI 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/configure-header_rhoai_3_configure_and_manage_maas
3. "Manage workloads at scale" (Kueue), Red Hat OpenShift AI 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/administer-managing_workloads_with_kueue
4. Release notes, "Technology Preview features", Red Hat OpenShift AI 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/whats_new-red_hat_openshift_ai_3_6_release_notes
5. Argo CD, "Sync Options" (upstream). https://argo-cd.readthedocs.io/en/stable/user-guide/sync-options/
6. Argo CD, "Diffing Customization" (upstream). https://argo-cd.readthedocs.io/en/stable/user-guide/diffing/
7. Repository: `docs/OPERATIONS.md`, "Model serving study and default model (2026-10-13)".
8. Kustomize, "Kustomize Components" (upstream). https://kubectl.docs.kubernetes.io/guides/config_management/components/
9. Qwen3.8-27B model card, "Best Practices" (upstream). https://huggingface.co/Qwen/Qwen3.8-27B
10. Configure vLLM runtime arguments, Red Hat OpenShift AI 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/optimize-vllm_configuration
11. Tool calling through Distributed Inference with llm-d, Red Hat OpenShift AI 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/optimize-tool_calling_through_llmd
