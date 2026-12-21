---
name: rhoai-model-deployment
metadata:
  author: rhoai3-coding-demo
  version: 5.0.0
  product: rhoai
  skill-group: "RHOAI Platform"
description: >
  Use when enabling KServe or changing, starting, stopping or debugging a
  KServe InferenceService or ServingRuntime in this repo: the kserve component
  of the Stage 010 DSC, the evaluated-models candidate and helper models,
  model storage URIs, token auth, queue labels, and model metrics and traces.
---

# Model deployment

Repo decisions and pitfalls for the KServe serving platform and the KServe
models. Detailed records:
`gitops/stages/030-private-model-serving/030-private-model-serving/README.md`
and `gitops/stages/050-model-evaluation/050-model-qualification/README.md`.

## When to use

- A change touches the `kserve` component in
  `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/datasciencecluster.yaml`,
  or KServe is not Ready after a Stage 030 sync.
- A change touches an `InferenceService` or the `ServingRuntime` in
  `gitops/stages/050-model-evaluation/050-model-qualification/`, or adds a
  KServe model deployment to Git.
- Someone proposes a new runtime, NVIDIA NIM, model caching, autoscaling or a
  cluster default deployment strategy.
- A model does not start, gets no GPU, shows no metrics on the Models
  dashboard, or is missing from a dashboard form.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| KServe is `Managed` in the DSC that Stage 010 declares, with `nim` and `modelExpress` `Removed`; the Stage 030 `deploy.sh` stops unless the live DSC says so | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/datasciencecluster.yaml`; `030-private-model-serving` README ("Platform settings") | [Enable the platform][enable]; see `rhoai-dsci-dsc-configuration` |
| Model deployments in Git are manifests, not wizard output: `LLMInferenceService` behind MaaS in Stage 040, `InferenceService` (`serving.kserve.io/v1beta1`) for the evaluation candidate and its two helper models in Stage 050 | `gitops/stages/040-governed-models-as-a-service/040-local-models/`, `gitops/stages/050-model-evaluation/050-model-qualification/` | [Deploy on the platform][deploy] |
| Dashboard deployments exist only in the model lifecycle demo and are not in Git: a registry deployment into Evaluated Models with the legacy method, then an llm-d deployment into `promoted-models` | `docs/OPERATIONS.md` ("Model lifecycle demo: catalog to self-service"); `gitops/stages/040-governed-models-as-a-service/040-local-models/promoted-models.yaml` | [Deploy on the platform][deploy] |
| One `ServingRuntime` `vllm-cuda-runtime` in `evaluated-models` serves every Stage 050 `InferenceService`; it is instantiated from the platform template `vllm-cuda-runtime-template`, and the Stage 050 `deploy.sh` patches in the installed template's digest-pinned image and runtime version at deploy time (the Git digest is only the default). No custom and no tested-and-verified runtime | `gitops/stages/050-model-evaluation/050-model-qualification/serving-runtime.yaml`, `stages/050-model-evaluation/deploy.sh` | [Supported runtimes][supported], [Custom runtime][custom] |
| vLLM parameters are set in the manifest `args`, not in the dashboard runtime-parameter form | the Stage 050 model manifests | [Customize the vLLM runtime][vllm-custom] |
| Model sources are pinned: an `hf://` URI with a 40-character revision for Hugging Face checkpoints, an `oci://` ModelCar pinned by digest where the catalog offers one (the guard model) | `candidate-qwen3-8-27b-nvfp4.yaml`, `risk-assessment-gemma-2-9b-abliterated.yaml`, `guardrail-gpt-oss-safeguard-20b.yaml` | [Storing models][storing], [OCI model storage][oci] |
| `RawDeployment` mode, `deploymentStrategy.type: Recreate`, one replica: a rolling update would need a second GPU | `candidate-qwen3-8-27b-nvfp4.yaml` | [KServe deployment modes][modes], [Deployment strategies][strategies] |
| Models are stopped in Git (`serving.kserve.io/stop: "true"`) and sit in the last sync wave, so a stopped model holds no GPU and blocks no other wave; the Application accepts `Suspended` | model manifests; `gitops/applications/050-model-qualification.yaml`; component README ("Why the Application is Suspended") | no product section (Argo CD health) |
| Token authentication is on and there is no route. Clients use the ServiceAccount `candidate-model-client`; a hook Job writes its token into the Secret `garak-kfp-model-auth`, so no credential is in Git | `candidate-model-auth.yaml` | [Token for a deployed model][token], [Inference endpoint][endpoint] |
| GPU placement is the hardware-profile annotations plus the `kueue.x-k8s.io/queue-name` label; the project queues are in `local-queues.yaml` | model manifests, `local-queues.yaml` | [Hardware profile matching][hw-match], [Inference service for Kueue][kueue]; see `rhoai-kueue-workload-management` |
| Models dashboard metrics: the ServiceMonitor `evaluated-models-vllm-dashboard` renames `vllm:*` to `kserve_vllm:*`, because the platform adds that prefix only for llm-d pods (observed on 3.5; recheck after an upgrade) | `model-metrics-servicemonitor.yaml` | [Models dashboard metrics][obsmodels] |
| Model servers send traces to the platform collector with `--otlp-traces-endpoint`; `--collect-detailed-traces` is left out because it skews the measured latency and throughput | the three Stage 050 model manifests | [View traces][obstraces] |
| Stage 010 declares `vLLMDeploymentOnMaaS` and `llmdTemplates` `true` for Stage 040 | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/odhdashboardconfig.yaml` | [Limited-support runtime visibility][limited] |
| Not used: NVIDIA NIM (no NGC credentials in the repo), model cache (`LocalModelCache`), a cluster default deployment strategy, the KServe timeout annotation, multi-node vLLM, metrics-based autoscaling (no KEDA) | not in Git | [Enable NIM][nim-enable], [Model cache][cache], [Default deployment strategy][strategy], [KServe timeout][timeout], [Multiple GPU nodes][multinode], [Autoscaling][autoscale] |

Paths without a directory are in `gitops/stages/050-model-evaluation/050-model-qualification/`.

## Procedure

1. Pick the path. A model behind MaaS is an `LLMInferenceService`: use
   `rhoai-distributed-inference-llmd`. A project-local `InferenceService`
   follows the Stage 050 pattern in the table above.
2. Platform: `./stages/030-private-model-serving/deploy.sh`, then
   `./stages/030-private-model-serving/validate.sh` (DSC current with
   `KserveReady` and `AIHubReady`, `default-kserve` conditions, current owned Deployments).
3. Models: `./stages/050-model-evaluation/deploy.sh`, then
   `./stages/050-model-evaluation/validate.sh`. It accepts `Suspended` only
   when every non-Healthy resource is a stopped `InferenceService`.
4. Start a model by setting its stop annotation to `"false"` in Git. Free the
   GPU first when the served model holds it
   (`docs/OPERATIONS.md#resuming-gpu-backed-stages-after-shutdown`).
5. A new runtime needs a README decision that records its support level before
   it goes into Git. Instantiate it from the platform template, as
   `serving-runtime.yaml` does, and take the image from the installed
   template at deploy time, as the Stage 050 `deploy.sh` does.
6. Inspect, after the OpenShift safety guard in `AGENTS.md`:

   ```bash
   oc get datasciencecluster default-dsc -o jsonpath='{.spec.components.kserve.managementState}{"\n"}'
   oc get kserve default-kserve -o jsonpath='{range .status.conditions[*]}{.type}={.status} {end}{"\n"}'
   oc get servingruntime,inferenceservice -n evaluated-models
   oc get workloads.kueue.x-k8s.io -n evaluated-models
   oc get templates -n redhat-ods-applications | grep -i runtime
   ```

## Pitfalls

- After a platform upgrade the runtime keeps the old image until the Stage 050
  `deploy.sh` runs again; the rest of the runtime (arguments, `/dev/shm`) is a
  copy of the template in Git:
  `gitops/stages/050-model-evaluation/050-model-qualification/README.md` ("How", "Runtime image").
- Recreate is a choice of the `InferenceService` manifests only. The
  Git-managed `LLMInferenceService` rolls out with `maxSurge` and can deadlock
  on a full GPU queue (`docs/TROUBLESHOOTING.md#qwen-serving-change-never-finishes-rolling-out`).
- The Start evaluation run form lists `InferenceService` objects only
  (`docs/TROUBLESHOOTING.md#start-evaluation-run-offers-no-model-to-choose`).
- No Kueue Workload for a model means a missing queue label or an unmanaged
  namespace (`docs/TROUBLESHOOTING.md#private-models-do-not-produce-kueue-workloads`).
- How far the documentation covers the `hf://` URI form:
  `gitops/stages/050-model-evaluation/050-model-qualification/README.md`
  ("Alignment with official guidance", "Model source URI"; [Precache][precache]).
- A second scrape job that delivers `kserve_vllm:*` for the same pod doubles
  the dashboard values. `stages/050-model-evaluation/validate.sh` fails on it;
  the open item is in `BACKLOG.md`.
- Do not route the vLLM traces to a project collector or to MLflow: vLLM spans
  carry no prompts. Prompt and answer traces of an evaluation come from
  `model-trace-proxy.yaml`.
- Changing the serving arguments restarts the predictors. Change them while
  the models are idle.

## Official documentation

| Topic | Section |
|---|---|
| Platform and runtimes | [Enable the platform][enable], [Supported runtimes][supported], [Custom runtime][custom], [Customize the vLLM runtime][vllm-custom], [Limited-support runtime visibility][limited] |
| Storage | [Storing models][storing], [OCI model storage][oci], [Precache][precache] |
| Deploy | [Deploy on the platform][deploy], [KServe deployment modes][modes], [Deployment strategies][strategies], [Hardware profile matching][hw-match], [Inference service for Kueue][kueue] |
| Inference | [Token for a deployed model][token], [Inference endpoint][endpoint] |
| Metrics and traces | [Models dashboard metrics][obsmodels], [View traces][obstraces] |
| Not used | [Enable NIM][nim-enable], [Model cache][cache], [Default deployment strategy][strategy], [KServe timeout][timeout], [Multiple GPU nodes][multinode], [Autoscaling][autoscale] |

## Related skills

`rhoai-distributed-inference-llmd`, `rhoai-maas-governance`,
`rhoai-model-registry`, `rhoai-kueue-workload-management`, `rhoai-evaluation`,
`rhoai-dsci-dsc-configuration`, `rhoai-observability`, `manage-resources`.

[enable]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/configuring_your_model-serving_platform/index#enabling-the-model-serving-platform_rhoai-admin
[supported]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/configuring_your_model-serving_platform/index#supported-model-serving-runtimes_rhoai-admin
[custom]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/configuring_your_model-serving_platform/index#adding-a-custom-model-serving-runtime_rhoai-admin
[vllm-custom]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/configuring_your_model-serving_platform/index#Customizing-the-vllm-runtime_rhoai-admin
[limited]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/configuring_your_model-serving_platform/index#unsupported-runtime-visibility_rhoai-admin
[nim-enable]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/configuring_your_model-serving_platform/index#enabling-the-nvidia-nim-model-serving-platform_rhoai-admin
[strategy]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/configuring_your_model-serving_platform/index#setting-a-default-cluster-wide-deployment-strategy_rhoai-admin
[cache]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/configuring_your_model-serving_platform/index#model-cache-overview_rhoai-admin
[storing]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploying_models/index#deploying-models_rhoai-user
[oci]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploying_models/index#using-oci-containers-for-model-storage_rhoai-user
[precache]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploying_models/index#deploying-an-llminferenceservice-with-a-cached-model_rhoai-user
[deploy]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploying_models/index#deploying-models-on-the-model-serving-platform_rhoai-user
[modes]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploying_models/index#about-kserve-deployment-modes_rhoai-user
[strategies]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploying_models/index#deployment-strategies-for-resource-optimization_rhoai-user
[hw-match]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploying_models/index#hardware_profile_matching
[token]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploying_models/index#accessing-authentication-token-for-deployed-model_rhoai-user
[endpoint]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploying_models/index#accessing-inference-endpoint-for-model_rhoai-user
[kueue]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/managing_and_monitoring_models/index#configuring-an-inference-service-for-kueue_cluster-admin
[timeout]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/managing_and_monitoring_models/index#setting-timeout-for-kserve_cluster-admin
[multinode]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/managing_and_monitoring_models/index#deploying-models-using-multiple-gpu-nodes_cluster-admin
[autoscale]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/managing_and_monitoring_models/index#configuring-metrics-based-autoscaling_cluster-admin
[obsmodels]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/managing_openshift_ai/index#models-dashboard-metrics_observability-dashboards
[obstraces]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/managing_openshift_ai/index#viewing-traces-in-external-tracing-platforms_managing-rhoai
