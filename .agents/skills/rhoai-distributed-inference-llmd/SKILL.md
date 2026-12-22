---
name: rhoai-distributed-inference-llmd
metadata:
  author: rhoai3-coding-demo
  version: 4.0.0
  product: rhoai
  skill-group: "RHOAI Platform"
description: >
  Use when changing or debugging the private models served as LLMInferenceService in
  internal-models: vLLM args, the scheduler, Gateway listener refs, delegated
  replicas, the FP8 component, the promoted-models project, the serving alerts, or the
  Leader Worker Set Operator install.
---

# Distributed Inference with llm-d

Repo decisions and pitfalls for the llm-d models behind MaaS. The reason for every serving
argument is in `gitops/stages/040-governed-models-as-a-service/040-local-models/README.md`.

## When to use

- A change touches an `LLMInferenceService`, the `LLMInferenceServiceConfig` templates,
  `components/qwen38-fp8/` or `monitoring/` in `gitops/stages/040-governed-models-as-a-service/040-local-models/`.
- A model is not Ready, does not roll out, or shows "Starting" in the console.
- A serving alert fires or model metrics are empty.
- Someone proposes a second replica, autoscaling, priority queuing, disaggregation, multi-node
  serving, or a third local model.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| Two private models, each an `LLMInferenceService` (`serving.kserve.io/v1alpha2`) in `internal-models`, each from Red Hat's catalog ModelCar (`oci://registry.redhat.io/rhai/modelcar-*`) pinned by digest, one GPU each, with no runtime image override | `qwen38-27b-llminferenceservice.yaml`, `mistral-small4-119b-llminferenceservice.yaml` | [Deploy with llm-d][deploy] |
| The Gateway is chosen in YAML and every ref names a listener (`sectionName`). Only the Qwen model is on the shared `api` listener; each model also has a listener of its own | same manifests; `gitops/stages/040-governed-models-as-a-service/040-gateway-governance/gateway/gateway.yaml` | [Select a Gateway in YAML][gw-yaml], [Gateway on OpenShift][gw-ocp] |
| Models that the dashboard deploys from the registry go to the project `promoted-models`; only the Gateway listener of the same name admits it, because the dashboard's Gateway ref names no listener | `promoted-models.yaml` | [Gateway discovery][gw-disc] |
| Authentication is set explicitly (`security.opendatahub.io/enable-auth: "true"`); the Kuadrant and Authorino TLS setup is in `040-gateway-governance` | model manifests; `gitops/stages/040-governed-models-as-a-service/040-gateway-governance/governance/` | [Enable authentication][auth], [Connectivity Link authentication][auth-rhcl] |
| No `command` or `args`: the platform template's launch script serves the model (names, TLS, root path, access-log filter) and appends `VLLM_ADDITIONAL_ARGS`, which holds every serving choice; JSON values are single-quoted because the script evaluates it. No speculative decoding: tool calling is not validated with it | model manifests; component README | [Configure vLLM args][vllm-args], [Configure tool calling][tools] |
| Both models set `router.scheduler: {}`: the KServe controller creates the `InferencePool` and the endpoint picker from its default scheduler configuration (RHOAI 3.6 `kserve-config-llm-scheduler` and its default `EndpointPickerConfig` preset). Git holds no pool or picker config | model manifests | [Scheduler plugins][sched-plugins], [Scheduler upgrade][sched-upgrade] |
| Two dashboard templates in `redhat-ods-applications` for single-node deployments; the Git models do not use them. The router template keeps an inline `EndpointPickerConfig` with the queue scorer and the max-score picker | `single-node-topology.yaml`, `single-node-router.yaml` | [Config labels][topo-labels], [Router configs][router-configs] |
| Argo CD ignores `/spec/replicas` and the `modelregistry.opendatahub.io/*` labels on both models: people park and resume a model by its replica count, and the Stage 040 `deploy.sh` writes the registry labels | `ignoreDifferences` in `gitops/applications/040-local-models.yaml` | no product section (Argo CD); see `manage-resources`, `rhoai-model-registry` |
| Kueue placement is the hardware-profile annotations plus the queue label | model manifests, `local-queue.yaml` | see `rhoai-kueue-workload-management` |
| `opendatahub.io/genai-asset: "true"` lists both models as AI assets | model manifests | see `rhoai-gen-ai-playground` |
| The FP8 checkpoint is a prepared Kustomize component, off by default | `components/qwen38-fp8/kustomization.yaml`, `kustomization.yaml` | no product section |
| Serving health alerts are a repo `PrometheusRule` on vLLM metrics with demo thresholds, not an SLA. `rhoai-developers` and `rhods-admins` read them through `monitoring-rules-view` | `monitoring/prometheusrule-vllm-serving-health.yaml`, `monitoring/rolebinding-monitoring-rules-view.yaml` | [vLLM metrics][vllm], [Configure monitoring][monitorcfg] |
| User workload monitoring is enabled by Stage 010. There is no Grafana: dashboards are on the product Observability page | `gitops/stages/010-openshift-ai-platform-foundation/010-observability-operators/cluster-monitoring/` | [Configure monitoring][monitorcfg], [Monitor llm-d deployments][monitor]; see `rhoai-observability` |
| The Leader Worker Set Operator is installed only as the llm-d multi-node prerequisite. Git holds its namespace, OperatorGroup, Subscription and `LeaderWorkerSetOperator` `cluster`, and no `LeaderWorkerSet` | `gitops/stages/040-governed-models-as-a-service/040-maas-operators/lws/`; `OPERATOR_POLICY` in `scripts/lib.sh` | [Enable distributed inference][enable], [Leader Worker Set Operator][lws] |
| Not used: Workload Variant Autoscaler, priority queuing, prefill/decode disaggregation, controlled (canary) deployment, WideEP, `spec.tracing` | not in Git | [WVA][wva], [Priority queuing][flow], [P/D disaggregation][pd], [Controlled deployment][canary] |

Paths without a directory are in `gitops/stages/040-governed-models-as-a-service/040-local-models/`.

## Procedure

1. Read the component README and the manifest comments before editing an argument. Measured
   values are in `docs/OPERATIONS.md` ("Model serving study and default model").
2. Check a new field against the installed schema (`oc explain llminferenceservice.spec.<field>`):
   the guide mixes `v1alpha1` and `v1alpha2` examples.
3. Deploy with `./stages/040-governed-models-as-a-service/deploy.sh`. Validate with
   `./stages/040-governed-models-as-a-service/validate.sh --readiness` (reviewed spec, workloads,
   one owned route per listener, no shared rule name on a listener), then `--functional` for
   inference through MaaS.
4. Inspect, after the OpenShift safety guard in `AGENTS.md`:

   ```bash
   oc get llminferenceservice -n internal-models
   oc get llminferenceservice qwen3-8-27b -n internal-models \
     -o jsonpath='{.spec.replicas}{" "}{range .status.conditions[*]}{.type}={.status} {end}{"\n"}'
   oc get pods,httproute,inferencepool,workloads.kueue.x-k8s.io -n internal-models
   oc get prometheusrule vllm-serving-health -n internal-models
   oc get subscription leader-worker-set -n openshift-lws-operator -o jsonpath='{.status.installedCSV}{"\n"}'
   ```

5. Serve FP8: enable `components/qwen38-fp8` in `kustomization.yaml`, publish the branch and run
   the Stage 040 `deploy.sh`.
6. Measure latency and throughput with `run-guidellm-load-test`; results go to
   `docs/OPERATIONS.md`, not into this file.

## Pitfalls

- A second local model on the shared `api` listener gives the Qwen route its endpoint picker
  (RHOAIENG-93709). Never add the `api` ref to another model and never deploy from the dashboard
  into `internal-models` (`docs/TROUBLESHOOTING.md#qwen-calls-through-maas-hang-then-return-503`).
- Services with a custom scheduler config keep it on upgrade ([scheduler upgrade][sched-upgrade]).
  The Git models have none, so an upgrade brings the controller's new defaults. The router
  template `single-node-queue-router` still names `inference.networking.x-k8s.io/v1alpha1`; whether a
  dashboard deployment with it starts on RHOAI 3.6 is an open check in `BACKLOG.md`.
- How the launch script uses `VLLM_ADDITIONAL_ARGS`: read the `main` container of
  `v3-6-0-kserve-config-llm-template` in `redhat-ods-applications` (`oc get llminferenceserviceconfigs`). The guide
  says `VLLM_ADDITIONAL_ARGS` merges with the system defaults ([Configure vLLM args][vllm-args]) and that a custom
  `--disable-access-log-for-endpoints` list replaces the default filter ([Endpoint log filtering][log-filter]).
- Any serving change on a one-GPU model rolls out with `maxSurge` and deadlocks on a full GPU
  queue; adding `spec.tracing` to a running model is such a change. Restart through the replica
  count (`docs/TROUBLESHOOTING.md#qwen-serving-change-never-finishes-rolling-out`,
  `docs/TROUBLESHOOTING.md#model-rollout-deadlocks-with-the-new-pod-schedulinggated`,
  `docs/TROUBLESHOOTING.md#enabling-tracing-on-a-running-single-gpu-llm-d-model-leaves-a-pod-schedulinggated`).
- The console shows "Starting" with a Ready pod: check the Gateway preconditions, not the model
  (`docs/TROUBLESHOOTING.md#model-shows-starting-in-the-rhoai-console-but-its-pod-is-ready`).
- FP8 on this GPU needs the `VLLM_USE_DEEP_GEMM` setting of the component
  (`docs/TROUBLESHOOTING.md#qwen-38-fp8-crashes-at-startup-on-rtx-pro-6000-unknown-recipe`).
- `VLLMModelServingDown` while a model is parked:
  `gitops/stages/040-governed-models-as-a-service/040-local-models/README.md` ("What", monitoring table).
- Kueue `Workload` creation for `LLMInferenceService` is not a documented integration. Treat a
  missing Workload as a warning (`docs/TROUBLESHOOTING.md#private-models-do-not-produce-kueue-workloads`).
- The checkpoints are not Red Hat validated models; a successful load proves compatibility only
  (`BACKLOG.md`).
- Empty Observability page: `docs/TROUBLESHOOTING.md#observability-dashboard-shows-no-dashboards-found`.
  Rejected monitors: `docs/TROUBLESHOOTING.md#prometheusoperatorrejectedresources-warning-alert-fires`.

## Official documentation

| Topic | Section |
|---|---|
| Deploy and enable | [Deploy with llm-d][deploy], [Enable distributed inference][enable], [Leader Worker Set Operator][lws] |
| Gateway and authentication | [Gateway discovery][gw-disc], [Select a Gateway in YAML][gw-yaml], [Gateway on OpenShift][gw-ocp], [Enable authentication][auth], [Connectivity Link authentication][auth-rhcl] |
| vLLM | [Configure vLLM args][vllm-args], [Endpoint log filtering][log-filter], [Configure tool calling][tools] |
| Scheduler and templates | [Inline scheduler config][sched-inline], [Scheduler plugins][sched-plugins], [Scheduler upgrade][sched-upgrade], [Config labels][topo-labels], [Router configs][router-configs] |
| Monitoring | [Monitor llm-d deployments][monitor], [Configure monitoring][monitorcfg], [vLLM metrics][vllm], [Troubleshooting][ts] |
| Not used | [WVA][wva], [Priority queuing][flow], [P/D disaggregation][pd], [Controlled deployment][canary] |

## Related skills

`rhoai-model-deployment`, `rhoai-maas-governance`, `rhoai-model-registry`,
`rhoai-kueue-workload-management`, `rhoai-nvidia-gpu-accelerators`,
`rhoai-observability`, `rhcl-configure`, `ocp-ingress-gateway-routes`,
`manage-resources`, `run-guidellm-load-test`.

[deploy]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploy_models_using_distributed_inference_with_llm-d/index#deploying-models-using-distributed-inference_distributed-inference
[enable]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploy_models_using_distributed_inference_with_llm-d/index#enabling-distributed-inference_distributed-inference
[topo-labels]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploy_models_using_distributed_inference_with_llm-d/index#llmd-configuration-labels-and-topology-mapping_topology-selector
[router-configs]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploy_models_using_distributed_inference_with_llm-d/index#router-configs-and-supported-topologies_topology-selector
[gw-disc]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploy_models_using_distributed_inference_with_llm-d/index#gateway-discovery-for-llmd-overview_gateway-discovery
[gw-yaml]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploy_models_using_distributed_inference_with_llm-d/index#select-gateway-yaml_gateway-discovery
[gw-ocp]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploy_models_using_distributed_inference_with_llm-d/index#configuring-gateway-for-llmd-on-openshift_gateway-discovery
[auth-rhcl]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploy_models_using_distributed_inference_with_llm-d/index#configuring-authentication-for-llmd_distributed-inference
[auth]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploy_models_using_distributed_inference_with_llm-d/index#enabling-authentication-and-authorization-for-llm-inference-service_distributed-inference
[canary]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploy_models_using_distributed_inference_with_llm-d/index#controlled-deployment_distributed-inference
[vllm-args]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploy_models_using_distributed_inference_with_llm-d/index#configuring-vllm-args-llm-d_distributed-inference
[log-filter]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploy_models_using_distributed_inference_with_llm-d/index#configure-vllm-endpoint-log-filtering_distributed-inference
[tools]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploy_models_using_distributed_inference_with_llm-d/index#configuring-tool-calling-for-llmd_distributed-inference
[sched-inline]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploy_models_using_distributed_inference_with_llm-d/index#configuring-scheduler-inline_configuring-llm-scheduler
[sched-plugins]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploy_models_using_distributed_inference_with_llm-d/index#scheduler-plugins_configuring-llm-scheduler
[sched-upgrade]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploy_models_using_distributed_inference_with_llm-d/index#upgrading-epp-scheduler-configuration-rhoai-3-5_configuring-llm-scheduler
[flow]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploy_models_using_distributed_inference_with_llm-d/index#managing-mixed-workloads-with-priority-queuing
[wva]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploy_models_using_distributed_inference_with_llm-d/index#autoscaling-llmd-model-deployments
[pd]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploy_models_using_distributed_inference_with_llm-d/index#llmd-configuring-pd-disaggregation_distributed-inference
[monitor]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploy_models_using_distributed_inference_with_llm-d/index#monitoring-llmd-deployments
[ts]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploy_models_using_distributed_inference_with_llm-d/index#troubleshooting-llm-d-deployment-issues_distributed-inference
[monitorcfg]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/managing_and_monitoring_models/index#configuring-monitoring-for-the-model-serving-platform_cluster-admin
[vllm]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/managing_and_monitoring_models/index#ref-vllm-metrics_cluster-admin
[lws]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/optimize-lws_about
