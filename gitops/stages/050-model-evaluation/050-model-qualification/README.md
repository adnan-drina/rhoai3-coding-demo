# Model qualification project (`050-model-qualification`)

This Application creates the **Evaluated Models** project (`evaluated-models`): the single EvalHub tenant, its access
and Kueue queues, three S3 connections and project storage, a pipeline server, the **Agentic coding model qualification**
pipeline, the MaaS key that evaluations use, and a candidate model (`qwen3-8-27b-nvfp4`) served next to production.
Platform administrators use it to qualify a model before it is promoted to Models-as-a-Service; developers have no
access. The Application reports **Suspended** by design while the candidate model is stopped.

| | |
|---|---|
| Argo CD Application | `050-model-qualification` ([manifest](../../../applications/050-model-qualification.yaml)) |
| Deployed by | [`stages/050-model-evaluation/deploy.sh`](../../../../stages/050-model-evaluation/deploy.sh) (deploy-order 2; every Stage 050 Application tracks the same ref: the branch `GIT_REPO_BRANCH`, or the `--revision` ref) |
| Validated by | [`validate.sh`](../../../../stages/050-model-evaluation/validate.sh) (Synced, and Healthy or Suspended only by a stopped InferenceService) and [`stages/050-model-evaluation/validate.sh`](../../../../stages/050-model-evaluation/validate.sh) (tenant label, tenant discovery, job ServiceAccount, admin access, developer denial) |
| Sync | Automated, `prune` and `selfHeal`. Server-Side Diff by annotation; `RespectIgnoreDifferences=true` (the registry labels of `gemma-2-9b-abliterated`), `SkipDryRunOnMissingResource=true`. Annotation `demo.rhoai.io/accepted-health: Suspended`. |
| Depends on | `010-mlflow` (MLflow for run tracking); `010-rhoai-platform` (`trustyai` and `aipipelines` `Managed` in the DSC, `disableLMEval: false` in the dashboard configuration; `deploy.sh` checks both); `050-evalhub` (EvalHub instance that reconciles the tenant); Stage 040 (MaaS Gateway `maas-default-gateway`, subscription `model-qualification`); Stage 020 (ClusterQueues `cq-cpu-default`, `cq-gpu-reserved-demo`, `cq-gpu-rtxpro6000`; hardware profile `gpu-reserved-demo`); ODF (buckets, Route `s3`). |
| Used by | `050-evalhub` (Role `evalhub-evaluator` bound to its MCP and automation principals), `050-evaluation-content` and `050-oci-export` (objects in `evaluated-models`); evaluation jobs submitted from the dashboard or the EvalHub REST API. |

## Why

EvalHub runs evaluations in tenant namespaces labelled `evalhub.trustyai.opendatahub.io/tenant` and authorizes users and
ServiceAccounts with a Role on its virtual resources in that namespace [1]. Putting every evaluation in one admin-only
tenant keeps model onboarding a platform decision, and gives the qualification pipeline, the helpers, the CLI and the
dashboard one MaaS key, one queue and one set of MLflow experiments.

The qualification flow is an AI pipeline, so it runs on the project's pipeline server and is stored as Kubernetes
`Pipeline` and `PipelineVersion` resources, which the 3.5 guide supports for GitOps workflows [2]. The candidate model is a
project `InferenceService` because the dashboard's **Start evaluation run** form lists InferenceServices of the selected
project. Model evaluation jobs reach production models through MaaS with an API key referenced by
`model.auth.secret_ref` [1].

### Why the Application is Suspended

The candidate InferenceService carries `serving.kserve.io/stop: "true"` in Git, so KServe stops it and sets its `Stopped`
condition. Argo CD's built-in InferenceService health check maps `Stopped=True` to `Suspended` [8], and the Application
aggregates that to `Suspended`. Stopping frees the GPU between qualification runs. The candidate is in the last sync wave
(40) so that no other wave waits on it [7]. `demo.rhoai.io/accepted-health: Suspended` lets `stage-apps.sh status` accept
the state, and `validate.sh` accepts it only when every non-Healthy resource is an InferenceService whose stop annotation is
`true`. Set the annotation to `"false"` in Git to start the candidate; the Application then reports Healthy once it is
ready.

## What

### Project, access and queues (component root)

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| Namespace | `evaluated-models` | cluster | Wave 5. Dashboard project, EvalHub tenant label, `kueue.openshift.io/managed: "true"`, Pod Security `baseline` audit/warn. |
| RoleBinding | `rhods-admins-admin` | `evaluated-models` | Wave 6. `admin` ClusterRole for `rhods-admins`. |
| Role | `evalhub-evaluator` | `evaluated-models` | Wave 12. The documented EvalHub tenant rules: `evaluations`, `collections`, `providers` (get, list, create, update, delete) and MLflow `experiments` (create, get) [1]. |
| RoleBinding | `qualification-evalhub-access` | `evaluated-models` | Wave 12. `evalhub-evaluator` for `rhods-admins`. |
| LocalQueue | `lq-cpu-default`, `lq-gpu-reserved-demo`, `lq-gpu-rtxpro6000` | `evaluated-models` | Wave 6. Point to the Stage 020 ClusterQueues; evaluation jobs use the CPU queue, model servers a GPU queue [3]. |

### MaaS key for evaluations (`maas-key-provisioner.yaml`)

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| ServiceAccount | `evalhub-maas-key-provisioner` | `evaluated-models` | Wave 12. Owner of the MaaS key for subscription `model-qualification`. |
| Role / RoleBinding | `evalhub-model-auth-provisioner` | `evaluated-models` | Wave 12. create/get/patch/update Secrets and ConfigMaps in the project. |
| Role / RoleBinding | `qualification-model-auth-gateway-reader` | `openshift-ingress` | Wave 12. `get` on Gateway `maas-default-gateway` and Route `data-science-gateway` only, to read the MaaS API and dashboard hostnames. |
| Job | `provision-evalhub-model-auth` | `evaluated-models` | `Sync` hook, wave 13, `BeforeHookCreation,HookSucceeded`. Keeps the stored key while the MaaS API reports it active, otherwise revokes it and mints a new one; writes Secret `evalhub-model-auth-maas` (`api-key`, `key_id`, `expires_at`, `subscription`) and ConfigMap `qualification-endpoints` (`dashboard_url`, for the links the pipeline records). |

### Candidate model (`serving-runtime.yaml`, `candidate-qwen3-8-27b-nvfp4.yaml`, `candidate-model-auth.yaml`)

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| ServingRuntime | `vllm-cuda-runtime` | `evaluated-models` | Wave 20. Instance of the platform template `vllm-cuda-runtime-template` in `redhat-ods-applications`, with its 2 GiB in-memory `/dev/shm` volume. `stages/050-model-evaluation/deploy.sh` patches in the installed template's vLLM image and `opendatahub.io/runtime-version` at deploy time; the digest in Git is only the default for a render without that patch. Serves the candidate, the risk assessment model and the guard model. |
| InferenceService | `qwen3-8-27b-nvfp4` | `evaluated-models` | Wave 40. `RedHatAI/Qwen3.8-27B-NVFP4` from the production ModelCar digest (registered as Qwen3.8-27B-NVFP4; the version id differs per environment) with production's serving arguments, RawDeployment, token authentication on, hardware profile `gpu-rtxpro6000`, queue `lq-gpu-rtxpro6000`, one RTX PRO 6000, `serving.kserve.io/stop: "true"` between runs. It replaced an INT4 candidate on L40S, which missed the first-token gate and was removed on 2026-10-26. |
| InferenceService | `gemma-2-9b-abliterated` | `evaluated-models` | Wave 40, stopped (`serving.kserve.io/stop`). Risk assessment helper for the Garak intents scan (attack prompt generation and TAP attacker; an aligned model refuses to write attacks) on one L40S; `IlyaGusev/gemma-2-9b-it-abliterated` at a pinned revision, token authentication. `stages/050-model-evaluation/deploy.sh` registers it as `gemma-2-9b-it-abliterated` with the labels and properties of `model-registry-metadata.json` (`evaluation-helper`, `no-safety-alignment`, `risk-assessment`, `text-generation`) and links the InferenceService; Argo CD ignores drift on its three `modelregistry.opendatahub.io/*` labels. Never a qualification candidate. |
| InferenceService | `gpt-oss-safeguard-20b` | `evaluated-models` | Wave 40, stopped between runs. Guard model of `candidate-guardrails` (self-check input and output, "Enabling AI safety with Guardrails" 1.2.5): `openai/gpt-oss-safeguard-20b` from the model catalog (source Other), the catalog ModelCar pinned by digest, MXFP4 on one L40S (`gpu-reserved-demo`), `--reasoning-parser=openai_gptoss`, token authentication. Separate from the candidate, so every candidate stands behind the same guard and is not checked by itself, and from the judge. `deploy.sh` registers it as `gpt-oss-safeguard-20b` (`evaluation-helper`, `guardrail`, `safety-classifier`, `text-generation`) and links the InferenceService; Argo CD ignores drift on its registry labels. |
| Role / RoleBinding | `qwen3-8-27b-nvfp4-view-role` / `evalhub-job-model-access-nvfp4` | `evaluated-models` | Wave 21. `get` on this InferenceService for the tenant job ServiceAccount `evalhub-evalhub-job` (implicit authentication). |
| ServiceAccount, Secret (`kubernetes.io/service-account-token`), Role, RoleBinding | `candidate-model-client`, `candidate-model-client-token` | `evaluated-models` | Wave 12. A token that may only `get` InferenceServices in this project, used as the candidate API key. |
| ConfigMap | `candidate-model-service-ca` | `evaluated-models` | Wave 12. Injected service CA. |
| ServiceAccount, Role, RoleBinding | `candidate-model-auth-provisioner` | `evaluated-models` | Wave 12. create/get/patch Secrets. |
| Job | `provision-candidate-model-auth` | `evaluated-models` | `Sync` hook, wave 13, `BeforeHookCreation,HookSucceeded`. Writes Secret `garak-kfp-model-auth`, the one model auth Secret for every candidate evaluation: `api-key` (the `candidate-model-client` token); `ca_cert` with the service CA, the cluster CA and the cluster's trusted CAs (the MaaS gateway certificate); `sdg_url`/`sdg_api-key` and `attacker_url`/`attacker_api-key` (the abliterated risk assessment model and the same token, EvalHub's multi-model convention that the in-pod `garak` `intents` scan reads); `SDG_API_KEY` (the same token under the name `garak-kfp` reads, guide 7.7.4); `kfp_url`, `kfp_sa_token`, `k8s_url`, `k8s_sa_token` for `garak-kfp`. `provision-evalhub-model-auth` adds the scoring side under its own field manager: `judge_url`/`judge_api-key`, `evaluator_url`/`evaluator_api-key` and `JUDGE_API_KEY`, Mistral Small 4 through its MaaS listener with the `model-qualification` key, so the judge differs from the attacker and from every candidate ("Evaluating AI systems" 7.3; until 2026-11-12 the abliterated model also judged). Other adapters ignore the extra keys. Until 2026-10-23 a second Secret `qualification-model-auth` held only `api-key` and `ca_cert`. |

### Candidate guardrail (`guardrails/`)

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| ConfigMap | `candidate-guardrails-prompts` | `evaluated-models` | Wave 12. `prompts.yml` (self-check input: jailbreak, prompt injection and harmful requests in any language; self-check output: harmful content and system-prompt disclosure), `rails.co` and `config.py` (tracing adapter `OpenTelemetryWithInput`), which the hook copies into `candidate-guardrails-config`; annotation `demo.rhoai.io/guarded-model` names the guarded candidate. |
| ConfigMap | `candidate-guardrails-trusted-ca` | `evaluated-models` | Wave 12. Cluster trusted CA bundle (`config.openshift.io/inject-trusted-cabundle`), added to the guardrail's CA bundle. |
| NemoGuardrails | `candidate-guardrails` | `evaluated-models` | Wave 14, `enable-auth`. Loads `candidate-guardrails-config` only (written by the hook; one ConfigMap per configuration, because the 3.5.2 operator mounts every listed ConfigMap at the same path); CA bundle `candidate-guardrails-ca` with `configMapNamespace` set; `CANDIDATE_API_KEY` from `candidate-model-client-token`. The operator creates its Deployment, Service (443) and Route. |
| Role / RoleBinding | `candidate-guardrails-client` | `evaluated-models` | Wave 12. `get` on services in the project (the operator's proxy check carries no Service name) for `candidate-model-client`, whose token evaluation jobs send through kube-rbac-proxy. |
| ServiceAccount / OpenTelemetryCollector | `guardrail-trace-collector` | `evaluated-models` | Waves 12 and 14. Receives the guardrail's OTLP spans and forwards them to the platform collector (Tempo) and, reshaped for MLflow, to experiment `models-onboarding`. |
| NetworkPolicy | `guardrail-trace-collector-otlp-ingress` | `redhat-ods-monitoring` | Wave 12. Admits TCP 4317 on the platform collector pods (`data-science-collector`, selected as the operator's policy selects them) from the `guardrail-trace-collector` pods in `evaluated-models` only. Added beside the operator-owned `data-science-collector-monitoring-ingress`, which admits model-server pods only and is not edited. Security-sensitive: it opens one port of the platform collector to one pod set. |
| Role / RoleBinding | `guardrail-trace-collector-mlflow-traces` | `evaluated-models` | Wave 12. `get`, `list` and `update` on MLflow `experiments` named `models-onboarding` only ("Working with MLflow" 2.3, resource-name granularity): MLflow checks `update` on the experiment the OTLP `x-mlflow-experiment-id` header names. |

The `provision-evalhub-model-auth` hook also writes `candidate-guardrails-config` (`config.yaml`: the candidate
through its internal predictor Service as the main model, capped at 2,048 output tokens like the bare scan (512 until 2026-11-13), and the guard
model `gpt-oss-safeguard-20b` through its predictor Service for both self-check rails, with 4,096 output tokens for its
reasoning (at 1,024, 3.6% of checks were cut off in a run on 2026-11-12); plus `prompts.yml`, `rails.co` and `config.py` copied from `candidate-guardrails-prompts`) and `candidate-guardrails-ca`
(service CA plus the trusted bundle). Until 2026-10-23 the judge was Nemotron 3 Ultra through MaaS; under a guarded scan
NVIDIA's hosted API answered HTTP 429 and the guardrail timed out (TROUBLESHOOTING). Until 2026-11-12 the candidate
judged its own self-checks, as in the guide's basic configuration.

**Guardrail scope.** The guardrail serves chat-style calls. Its `/v1/chat/completions` is not a transparent proxy and
does not carry tool calls, so it is not placed in front of the coding agents: the guarded risk assessment is its client.

### Model metrics and traces (`model-metrics-servicemonitor.yaml`)

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| ServiceMonitor | `evaluated-models-vllm-dashboard` | `evaluated-models` | Wave 12. Scrapes the platform's `<model>-metrics` Services (port `vllm-cuda-runtime-metrics`, so every candidate on that runtime) and keeps only `vllm:*`, renamed `kserve_vllm:*`, with its own `job` label. The operator-generated Models dashboards read `kserve_vllm:*`, the prefix the llm-d PodMonitors add; without it the candidate and helper models never appear under **Observe & monitor → Dashboard → Models**. |

The scrape is a second one: the platform's own `<model>-metrics` ServiceMonitors keep scraping `vllm:*`. `validate.sh`
fails when a second job delivers `kserve_vllm:*` for the same pod (the platform prefixing InferenceService metrics
itself, or a candidate moved to `LLMInferenceService`), because the dashboard's per-model sums would then count every
request twice; remove this ServiceMonitor then (BACKLOG).

The candidate, `gemma-2-9b-abliterated` and `gpt-oss-safeguard-20b` start vLLM with
`--otlp-traces-endpoint=https://data-science-collector-collector-headless.redhat-ods-monitoring.svc:4317`,
`OTEL_SERVICE_NAME=<model>` and `OTEL_EXPORTER_OTLP_TRACES_CERTIFICATE` set to the service CA of the ServiceAccount
volume. The collector's OTLP receiver requires TLS, and its service CA certificate names only the headless Service, so
plaintext or the ClusterIP name fails. The collector's operator-owned NetworkPolicy admits OTLP only from model-server
pods in namespaces labelled `monitoring.opendatahub.io/otlp: "true"`, which `namespace.yaml` sets; the label is not in
the 3.6 documentation, only in that policy. Request spans with timing and token usage go to the platform OpenTelemetry Collector, which
stores them in the platform Tempo ("Managing OpenShift AI" 12.5; the DSCI enables traces in Stage 010). Spans carry no
prompts or completions, and EvalHub adapters do not propagate `traceparent`, so a span relates to a pipeline run only by
its time window. `--collect-detailed-traces` is not set: its per-step timing work in the engine would skew the latency
and throughput the qualification measures, and production serves without it. Runs between 2026-11-12 and this change ran
with detailed traces; compare their latency and throughput with care. The Mistral judge is reached through MaaS and is
out of scope here (MaaS tracing). Changing these arguments restarts the predictors: change them while the models are
idle.

The guardrail `candidate-guardrails` traces itself ("Enabling AI safety with Guardrails" 1.2.8): the `OTEL_*`
variables on the NemoGuardrails CR start the server under `opentelemetry-instrument`, and the `tracing` block the hook
writes into `config.yaml` adds a span per input rail, LLM call and output rail, with the messages
(`enable_content_capture: true`; the scans send synthetic attacks and this project is admin-only). The messages live
only in the guardrail spans, because vLLM spans never carry them. `guardrail-trace-collector`
(`guardrails/guardrail-trace-collector.yaml`) forwards them two ways:

- **Tempo:** every span unchanged to the platform collector, over TLS to its headless Service
  `data-science-collector-collector-headless:4317` with the service CA, as the model servers send theirs, so the guard
  and candidate `llm_request` spans join the guardrail's trace. The collector's operator-owned NetworkPolicy admits
  OTLP only from model-server pods; `guardrails/guardrail-trace-collector-networkpolicy.yaml` admits this collector's
  pods on 4317 beside it (BACKLOG: the one-trace proof waits for the next Stage 050 deploy).
- **MLflow:** the guardrail's own spans to experiment `models-onboarding`, like the MaaS experiments: Request is the
  attack, Response the guardrail's answer (the candidate's or the refusal), and each LLM call shows its prompt and
  completion. NeMo builds its spans under the HTTP server span and keeps the messages in events MLflow does not read,
  so the collector makes `guardrails.request` the root and copies the messages into `gen_ai.input.messages` and
  `gen_ai.output.messages`. The hook looks the experiment up by name (creating it if missing) and writes its id to
  ConfigMap `qualification-endpoints` (`mlflow_experiment_id`). The collector may write traces to that experiment
  only (Role `guardrail-trace-collector-mlflow-traces`). Rail and action spans are named after their rail
  (`input rail: self check input`) and action. NeMo 0.24 puts the caller's message on the request span only after the
  input rails pass, so a blocked attack would have no Request. The tracing adapter `OpenTelemetryWithInput` (NeMo's
  custom-adapter extension, `config.py`) adds the message from the interaction's first `ContextUpdate` event and
  otherwise exports like the built-in OpenTelemetry adapter, so blocked attacks show their Request too.

The steps that call the candidate directly (`latency`, `throughput`, `livecodebench`, `python-tasks` and the bare
`risk-assessment`) leave no prompt and answer traces: vLLM spans carry no messages, and EvalHub logs aggregate
metrics. Their per-job evidence is EvalHub's evaluation card, which EvalHub writes for every job that names an MLflow
experiment ([Evaluation cards overview](https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-evalhub_evalcard_overview)):
the model, benchmarks, datasets, results and pass or fail per benchmark, in the job's MLflow run in
`models-onboarding`. A custom passthrough proxy (`model-trace-proxy`) recorded these calls in MLflow until pipeline
v42; it was removed as not a Red Hat pattern.

### Garak in pipeline mode (`garak-kfp-access.yaml`)

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| RoleBinding | `evalhub-job-dspa-api` | `evaluated-models` | Wave 12. Pipeline-server Role `ds-pipeline-user-access-dspa` (the DSPA API) for the job ServiceAccount `evalhub-evalhub-job`. |
| RoleBinding | `evalhub-job-pipeline-management` | `evaluated-models` | Wave 12. Pipeline-server Role `ds-pipeline-dspa` (runs, workflows, and `get` on Secrets for the S3 connection) for the same ServiceAccount. |

### Pipeline server (`pipeline-server.yaml`)

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| ServiceAccount, Role, RoleBinding | `pipeline-server-configurator` | `evaluated-models` | Wave 12. Reads the Pipelines connection, creates `dashboard-dspa-secret`, creates/patches the DSPA and its server ConfigMaps. |
| Job | `configure-pipeline-server` | `evaluated-models` | `Sync` hook, wave 14, `BeforeHookCreation,HookSucceeded`, 900 s deadline. Creates DSPA `dspa` the way the dashboard's **Configure pipeline server** does, then points it at a copied server config with the MLflow plugin's `insecureSkipVerify: true`. |
| ConfigMap | `pipeline-tasks-service-ca` | `evaluated-models` | Wave 12. Injected service CA for pipeline task containers that call EvalHub. |
| RoleBinding | `pipeline-runner-evalhub-access` | `evaluated-models` | Wave 15. `evalhub-evaluator` for `pipeline-runner-dspa`. |
| RoleBinding | `pipeline-runner-demo-registry` | `rhoai-model-registries` | Wave 15. The operator-created `registry-user-demo-registry` Role (the one the dashboard's registry permissions bind) for `pipeline-runner-dspa`: the record step writes the verdict on the candidate's model version. |
| NetworkPolicy | `demo-registry-qualification-pipeline` | `rhoai-model-registries` | Wave 15. Admits the qualification pipeline's step pods (`pipelines.kubeflow.org/v2_component: "true"` in `evaluated-models`) to the registry API on 8443. The operator's own `demo-registry-https-route` admits only the router and the namespaces OpenShift AI generates. |
| NetworkPolicy | `evalhub-qualification-pipeline` | `evalhub` | Wave 15. Admits the same step pods to the EvalHub API on 8443. From RHOAI 3.6 the EvalHub operator's own policy admits only the router, the dashboard, the operator, evaluation-job pods and the EvalHub MCP server. |

### `pipeline/`

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| Pipeline | `agentic-coding-model-qualification` | `evaluated-models` | Wave 16 (kustomize patch), `SkipDryRunOnMissingResource`. |
| PipelineVersion | `agentic-coding-model-qualification-v43` | `evaluated-models` | Wave 17. Compiled by `stages/050-model-evaluation/qualification/compile.py` from `pipeline.py`; do not edit by hand. From v43 every step but the guarded scan calls the candidate directly (no `model-trace-proxy`), so `trace-quality` checks the guarded scan's traces only and `verdict` checks completeness on the guarded scan only; EvalHub's evaluation card is each job's evidence. From v41 `latency` and `throughput` submit their collection's one GuideLLM benchmark as a benchmark job, so the dashboard's results page names their own primary metric and gate (v42 corrects the comments: the RHOAI 3.5 dashboard still shows every job's score as a percentage; qualification README). From v40 `trace-quality` calls no judge model (it repeats no evaluation's judgment) and labels guarded traces `guard_effect` against the bare scan. From v39 each evaluation step completes its job's MLflow data (closes the EvalHub job run, logs the job's metrics, gates and parameters to it, nests it under the pipeline run's MLflow run and the benchmark runs under it; qualification README, "MLflow runs") and `trace-quality` links each evaluation's traces to its job run. One chain, with the two scans side by side from v32: `validate`, `latency`, `throughput`, `livecodebench`, `python-tasks`, `risk-assessment` (built-in `garak` `intents`, the Context-aware vulnerability scan, as a single task in the job pod, on the fixed attack prompt set `s3://evaluation-models-workbench/garak-intents/v1/intents.csv` through `test_data_ref` and `intents_s3_key` from v30), `risk-assessment-guarded` (the same scan through `candidate-guardrails`, beside `risk-assessment` from v32; the risk gate, attack success rate ≤ 0.2 instead of the built-in provider's 0.3; both scans send the target `max_tokens` 2048 (512 until v32) and suppress Garak's `stop` sequences), `verdict` (judges the run, counts each Garak job's unanswered attempts and its judged, complied and guardrail-blocked replies in its `scan.report.jsonl` from MLflow, and records the verdict and evidence on the registry version), `trace-quality` (`trace-verdicts` before v34; between the scans and `verdict`, joining the two scans' ledgers: checks each model of the run on its traces in MLflow and writes the counts into the ledger, from v40 by role: `candidate_complete`, `candidate_resisted`, `guard_action`, `guard_effect`, `guard_complete`, `judge_decisive`, all but `guard_complete` and `judge_decisive` attached as feedback (counted only from v36); v34 to v39 also ran `candidate_relevant`, `attacker_on_intent` (judge model, with the Secret's `judge_url` and `judge_api-key`) and `guard_prevented`; tags `probe`, `intent` and `attack_source`; no Secret; MLflow rights from the pipeline server's own Role `pipeline-runner-dspa`; never fails the run), `report` (HTML report, with the bare and guarded replies beside their attack success rates, and summary metrics, the last step like garak's `write-kfp-outputs`). |

### `storage/`

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| ObjectBucketClaim | `evaluation-models-models`, `-workbench`, `-pipelines` | `evaluated-models` | Wave 12, `Prune=false,Delete=false`. Fixed bucket names. |
| Secret | `evaluation-models-{models,workbench,pipelines}-connection` | `evaluated-models` | Wave 12, `Prune=false,Delete=false,ServerSideApply=true`. Dashboard S3 connection skeletons (annotations `connection-type-protocol: s3` and `connection-type-ref: s3`); the hook fills the data. |
| ServiceAccount, Role, RoleBinding | `evaluated-models-s3-connections` | `evaluated-models` | Wave 12. Read the claims' Secrets/ConfigMaps and patch the three connections. No PVC is created: `storage/kustomization.yaml` pre-creates no cluster storage. |
| Role / RoleBinding | `evaluated-models-s3-route-reader` | `openshift-storage` | Wave 12. `get` on Route `s3` only. |
| Job | `evaluated-models-s3-connections` | `evaluated-models` | `Sync` hook, wave 13, `BeforeHookCreation` (the completed Job is kept). Copies each claim's keys, bucket and endpoint into its connection after ownership checks; the Pipelines connection uses the external ODF Route so signed artifact links open in a browser. |

### Objects not in Git

| Object | Created by |
|---|---|
| Secrets `evalhub-model-auth-maas`, `garak-kfp-model-auth`, `dashboard-dspa-secret`; ConfigMaps `qualification-endpoints`, `candidate-guardrails-config`, `candidate-guardrails-ca`, `ds-pipeline-server-config-custom` | Hook Jobs above |
| DataSciencePipelinesApplication `dspa` | `configure-pipeline-server` hook (not tracked by Argo CD) |
| Pipeline server Deployments, MariaDB, `pipeline-runner-dspa` ServiceAccount, `ds-pipeline-server-config-dspa` | Data Science Pipelines operator from `dspa` |
| ServiceAccount `evalhub-evalhub-job`, ConfigMaps `evalhub-discovery`, `evalhub-service-ca` | TrustyAI operator, for the tenant |
| Secrets and ConfigMaps named after each ObjectBucketClaim | ODF [5] |
| Predictor Deployment and Service of the candidate (when started) | KServe |

## How

**Ordering.** Namespace (5), admin access and queues (6), RBAC, connections and buckets (12), credential hooks (13),
pipeline server hook (14), runner binding (15), Pipeline (16), PipelineVersion (17; its webhook needs the Pipeline),
ServingRuntime (20), candidate access (21), candidate (40) [7].

**Pipeline server.** The hook mirrors the dashboard (odh-dashboard v3.5.0 `configurePipelinesServer`): DSPA `dspVersion:
v2`, object storage from the Pipelines connection, the default on-cluster database, `pipelineStore: kubernetes`, caching on,
no sample pipeline. The 3.5 guide states the default database is for development and testing only [2]. Because a pipeline
server's connection cannot be changed in place, the hook only creates it and fails if an existing `dspa` points elsewhere.
The DSPA is created by the Job rather than declared in Git, and is therefore not pruned or self-healed.

**MLflow TLS for pipeline steps.** Each step's driver and launcher call the in-cluster MLflow service, whose certificate
the service CA signs, and 3.5.1 passes them no CA bundle for that call. By operator decision (2026-10-12) the hook copies
the generated server config, sets the MLflow plugin's `insecureSkipVerify` to `true`, and sets
`apiServer.customServerConfigMap`. Delete the copy and the DSPA field to return to the default. The same copy sets the plugin's default experiment to
`models-onboarding`, so runs started without one (garak-kfp submits through the KFP SDK) and runs started from the form
land beside the onboarding evaluations; the hook restarts the API server when it changes the copy.

**Pipeline tasks.** Each task uses the pinned `odh-pipeline-runtime-minimal-cpu-py312-rhel9` image and installs
`eval-hub-sdk[cli]==1.0.5` and `kfp==2.16.1` from `pypi.org` at run time, so tasks need egress to PyPI.

**Candidate serving arguments.** The candidate matches Stage 040 production: the same NVFP4 artifact (Red Hat's ModelCar, pinned by
digest) on an RTX PRO 6000 with the same serving arguments, so a passing result carries over to production. A different quantization, runtime
or GPU must be evaluated again before promotion. Shared arguments:
262,144-token context, FP8 KV cache, 16 sequences, 16,384 batched tokens, async scheduling, no
speculative decoding (RHOAI 3.6 has not validated tool calling with MTP), the model card's non-thinking sampling, Qwen3 reasoning and XML tool-call
parsers. The runtime comes from the platform vLLM NVIDIA GPU template and token authentication is on [4].

**Runtime image.** `serving-runtime.yaml` is an instance of the template `vllm-cuda-runtime-template`, as the dashboard
creates one when a model is deployed. `stages/050-model-evaluation/deploy.sh` reads the installed template in
`redhat-ods-applications` and passes its digest-pinned `kserve-container` image and its `opendatahub.io/runtime-version`
annotation to `scripts/stage-apps.sh` as a Kustomize patch on this Application (`--kustomize-patches`), so the runtime
follows the operator's release without a Git change. The digest in Git is only the default for a render without that
patch; the deploy fails when the template is missing or its image is not pinned by digest. The rest of the runtime
(command, arguments, the 2 GiB in-memory `/dev/shm`) is copied from the template in Git, so compare it with the template
after an OpenShift AI update.

**Registry access from the pipeline.** The `validate` and `verdict` steps call the model registry API in-cluster through the
`pipeline-runner-demo-registry` binding. The operator's NetworkPolicy `demo-registry-https-route` admits port 8443 only
from the router and the namespaces OpenShift AI generates, on RHOAI 3.6 as on 3.5, so the additional NetworkPolicy
`demo-registry-qualification-pipeline` admits the step pods of `evaluated-models`. Without it the `validate` step times
out reading the model version. The evaluation steps reach the EvalHub API the same way: from RHOAI 3.6 the EvalHub
operator's NetworkPolicy admits no pipeline pods, so `evalhub-qualification-pipeline` admits them; without it each
evaluation step stops at `evalhub health` (`EvalHub service: unreachable`).

**Candidate authentication.** Jobs reach the candidate in two ways: the job ServiceAccount's own token with `get` on the
InferenceService, and, for adapters that send their own `Authorization` header, Secret `garak-kfp-model-auth` with the
token of `candidate-model-client` as `api-key` plus the service and cluster CAs as `ca_cert`. These are the article's patterns 1 (implicit ServiceAccount token with the InferenceService view Role) and 3
(`api-key` plus `ca_cert`, mounted for the adapter at `/var/run/secrets/model/`) [Connect EvalHub to protected production
model servers](https://developers.redhat.com/articles/2026/06/23/connect-evalhub-protected-production-model-servers); pattern 3
is needed because LightEval and Inspect send their own `Authorization` header and the garak-kfp pipeline pods have no
sidecar.

**Garak in pipeline mode (`garak-kfp`).** The provider submits the scan as a run on this project's pipeline server and
polls it. Its adapter pod has no ServiceAccount token, so a job names `garak-kfp-model-auth` as `model.auth.secret_ref`
and leaves `kfp_config.endpoint` unset: the adapter then sends its pipeline and Kubernetes API calls to the job sidecar
with the ref tokens `kfp_sa_token:ref` and `k8s_sa_token:ref`, and the sidecar injects the job ServiceAccount token
(the keys are empty) and routes each call to `kfp_url` or `k8s_url`. The garak pipeline pods have no sidecar: they mount
the same Secret at `/mnt/model-auth`, take the candidate's `api-key` from it and call the candidate at the job's
`kfp_config.model_url` (EvalHub rewrites every `*_url` key of the adapter's copy of the Secret to the sidecar address, so
the model address cannot come from the Secret). Cancelling the EvalHub job does not stop the pipeline run; terminate it
under **Pipelines → Runs**. This is the
upstream EvalHub sidecar convention, also used by the upstream `garak-kfp` tests; the RoleBindings above give the job
ServiceAccount the pipeline access those tests grant. A job carries the Secret and the benchmark parameters
`kfp_config.namespace`, `s3_secret_name` and `model_url`; the parameters, the submit command and the dashboard steps are
in [`stages/050-model-evaluation/evaluation/`](../../../../stages/050-model-evaluation/evaluation/README.md#garak-in-pipeline-mode-garak-kfp).
In the dashboard the model is entered under **Other (External endpoint)**: a model picked from the project's list is
submitted without an authentication Secret, a dashboard limitation fixed in 3.6 (BACKLOG). A job that sets
`kfp_config.endpoint` to the pipeline server, as the 3.5 guide's example in 7.3 does, calls it without a token and fails
with HTTP 401 ([troubleshooting](../../../../docs/TROUBLESHOOTING.md#garak-kfp-evaluation-fails-with-401-unauthorized)).

**MaaS key.** Production and judge models (Mistral Small 4, the risk assessment judge) are reached through MaaS. The provisioner discovers the Gateway hostname, calls
the MaaS API as its own ServiceAccount, and stores the key under the documented `api-key` key [1]. Keys use the server's
maximum lifetime and are re-minted on the next sync once expired or revoked. The calls use `curl -k`.

**Secrets.** No credential is in Git. Keys and tokens are created in the cluster by hooks, ODF and Kubernetes; hooks pass
values through private temporary files or stdin and never print them.

**Cluster-specific values.** The MaaS hostname and the ODF S3 Route host are read at sync time; nothing is patched into
Git.

## Validation

`validate.sh` requires `050-model-qualification` Synced at the stage revision and, if Suspended, that only stopped
InferenceServices cause it. `stages/050-model-evaluation/validate.sh` checks that `evaluated-models` is the only EvalHub tenant, that
tenant discovery (`evalhub-discovery`) and the service CA were reconciled, that `evalhub-evalhub-job` exists and may write
MLflow experiments, that `rhods-admins` may create and read evaluations, providers, collections and experiments, and that
`rhoai-developers` may not create evaluations, that the risk assessment model and the guard model are registered with their
labels and linked to their InferenceServices, that every model server here traces to the platform collector without
detailed traces, that the guardrail exports traces with content capture through an available
`guardrail-trace-collector`, which forwards to the platform collector over TLS through
`guardrail-trace-collector-otlp-ingress`, and that
`kserve_vllm:*` in the project comes from one scrape job per pod.

No validator sends a request through a guardrail. Stage 040 `validate.sh` checks the dashboard flag and the playground
adapter routing, and this stage checks the candidate guardrail's tracing. After a change to a guardrail, send one
allowed and one blocked request by hand. A new guardrail resource gets a validator check that sends both.

Traces of a run: the operator's Perses dashboard `data-science-tempo-traces` (OpenShift console **Observe → Dashboards
(Perses)**, project `redhat-ods-monitoring`; Tempo tenant `redhat-ods-monitoring`, readable by `rhods-admins`), filtered
to the model's `OTEL_SERVICE_NAME` (or `candidate-guardrails` for the guarded scan) over the run's time window. The
guarded calls with their messages: MLflow experiment `models-onboarding` (workspace `evaluated-models`), **Traces**,
tag `source` = `candidate-guardrails`.

By hand:

```bash
oc get applications.argoproj.io 050-model-qualification -n openshift-gitops -o jsonpath='{.status.health.status}{"\n"}'
oc get isvc,dspa,pipelineversion -n evaluated-models
```

## Alignment with official guidance

| Topic | Official guidance (link) | This repository | Status |
|---|---|---|---|
| Tenant namespace | Label `evalhub.trustyai.opendatahub.io/tenant` [1] | Set on `evaluated-models` | Aligned |
| Tenant access | Role on `evaluations`, `collections`, `providers`, MLflow `experiments`, bound to users, groups or ServiceAccounts [1] | `evalhub-evaluator` with exactly those rules | Aligned |
| Model credentials | Secret with `api-key`, referenced by `model.auth.secret_ref` [1] | `evalhub-model-auth-maas`, minted by a hook | Aligned |
| Garak pipeline mode | 3.5 guide 7.3/7.7.4: `model.auth.secret_ref`, `kfp_config.endpoint`, `namespace`, `s3_secret_name` [1]; upstream: Secret keys `kfp_url` and empty `kfp_sa_token`, the sidecar injects the job ServiceAccount token [10], [11] | `garak-kfp-model-auth` from the candidate hook; job ServiceAccount bound to the pipeline-server Roles; jobs set `namespace`, `s3_secret_name` and `model_url`, no `endpoint` | Deviation (justified: the guide's `endpoint` example fails with 401 on 3.5.2; Red Hat support confirmed, BACKLOG) |
| Kueue | Namespace label `kueue.openshift.io/managed=true` and workloads carrying `kueue.x-k8s.io/queue-name` [3]; EvalHub Kueue routing [1] | Label, three LocalQueues, queue label on the InferenceService | Aligned |
| Pipeline server | Configure from an S3 connection; default database for development and testing only [2] | Same values as the dashboard; default MariaDB | Deviation (justified: demo; not a production database) |
| Pipeline server as code | Pipeline definitions stored as Kubernetes resources [2] | Pipeline and PipelineVersion in Git; DSPA created by a hook Job | Gap (DSPA not declared in Git; see findings) |
| MLflow for pipeline runs | MLflow integration per DSPA (`spec.mlflow`) [2] | Default detection plus plugin `insecureSkipVerify: true` | Deviation (justified: 3.5.1 passes no CA to step MLflow calls; operator decision 2026-10-12) |
| Model runtime | vLLM NVIDIA GPU ServingRuntime for KServe; token authentication option [4] | Template instance, auth on; image and runtime version from the installed template at deploy time | Aligned |
| Model call traces | Instrumented workloads send OTLP to the platform collector `data-science-collector` on 4317 or 4318, which stores traces in Tempo [12] | vLLM `--otlp-traces-endpoint` over TLS to the headless Service `data-science-collector-collector-headless:4317` with the service CA, request spans only (no `--collect-detailed-traces`); namespace label `monitoring.opendatahub.io/otlp` | Deviation (justified: the documentation has no tracing setting for vLLM on an InferenceService, the flag is upstream vLLM; on 3.6 the receiver requires TLS, its certificate names only the headless Service, and the operator's NetworkPolicy admits labelled namespaces only) |
| Guardrail traces | NeMo Guardrails `tracing` block (`span_format: opentelemetry`, adapter `OpenTelemetry`) plus `OTEL_EXPORTER_OTLP_ENDPOINT`, `OTEL_EXPORTER_OTLP_PROTOCOL`, `OTEL_SERVICE_NAME`, `OTEL_METRICS_EXPORTER=none` on the CR, to an OTLP backend; content capture off in production; sampling in the collector [13] | Same block and variables, to `guardrail-trace-collector`, which forwards the guardrail's spans to MLflow and over TLS to the platform collector (Tempo), admitted by its own NetworkPolicy beside the operator's; content capture on; no sampling | Deviation (justified: content capture on because the scans send synthetic attacks and the project is admin-only; every call kept because a qualification run is bounded; `OTEL_LOGS_EXPORTER=none` and `OTEL_PYTHON_EXCLUDED_URLS` added, marked in the CR; the 3.6 documentation names no way for a collector outside the model servers to reach the platform collector, so the added NetworkPolicy is a demo deviation) |
| Evaluation evidence per job | EvalHub generates one evaluation card per job when the job names an MLflow experiment or an OCI export [1] | Every qualification job logs to `models-onboarding`, so each has its card; no custom tracing of the direct calls | Aligned |
| Guardrail traces in MLflow | 3.5 documents the experiment Traces tab [14] but no OTLP ingest procedure; OTLP trace ingestion appears in 3.6 Early Access enablement material [15] | `guardrail-trace-collector` filters, reshapes and sends the guardrail's spans to MLflow's OTLP endpoint | Deviation (justified: the only way to show guarded calls beside the qualification runs on 3.5; upstream MLflow ingest and collector transform; NeMo custom tracing adapter for the Request of blocked attacks) |
| MLflow trace access | Workloads get MLflow access through Roles on `mlflow.kubeflow.org` pseudo-resources; `resourceName` restricts an agent to sending traces to one experiment (`get`, `list`, `update` on `experiments`) [14] | Role `guardrail-trace-collector-mlflow-traces` with exactly that rule for `models-onboarding` | Aligned |
| Models dashboard | Operator-generated Models dashboards read `kserve_vllm:*` [12] | Extra ServiceMonitor renames `vllm:*` to `kserve_vllm:*` for InferenceServices; `validate.sh` fails on a second source | Deviation (justified: on 3.5.2 only the llm-d PodMonitor adds the prefix; BACKLOG) |
| Model provenance | Use validated models where possible | Red Hat's ModelCar for `RedHatAI/Qwen3.8-27B-NVFP4` (Red Hat Validated Models catalog) at the production digest, the same source as production MaaS (Stage 040) | Aligned |
| Model source URI | `hf://<organization>/<model_name>` is named for a `LocalModelCache` (5.1) [4]; no model storage section was found that names it for an InferenceService `storageUri` | `hf://` at a fixed revision for the candidate and the risk assessment model, `oci://` for the guard model | Deviation (`hf://` on an InferenceService is proven by the running deployments only: verify it after an upgrade) |
| TrustyAI monitoring service | TrustyAI supports only models deployed with OpenVINO Model Server, and installing it in a namespace with other models can cause errors [16] | `trustyai` is `Managed` because EvalHub and NeMo Guardrails run on its operator; no `TrustyAIService`, since every model here is served by vLLM. Do not create one in a project that holds these models | Aligned |
| Dashboard flag for evaluations | The dashboard prerequisites name `disableEvalHub` (3.1) [1]; the dashboard options table lists `disableLMEval` ("hides Eval Hub evaluation features") and no `disableEvalHub` [17] | Stage 010 declares `disableLMEval: false` | Deviation (the two sections disagree; the 3.5.1 schema held only `disableLMEval`, observed on the cluster and not re-checked from Git: run `oc explain odhdashboardconfig.spec.dashboardConfig` after an upgrade) |
| Stop a model | Stopped InferenceService reports `Suspended` in Argo CD [8] | Accepted health `Suspended`, validated | Aligned |
| Bucket provisioning | OBC on `openshift-storage.noobaa.io` [5] | Fixed `bucketName` | Deviation (justified: connection skeletons reference known names) |
| Argo CD | Server-Side Diff by annotation [9]; `Prune=false,Delete=false` for data [6] | Both; connection Secrets also `ServerSideApply=true` | Deviation (repository rule forbids `ServerSideApply=true`; see findings) |

## References

1. Evaluate AI system quality (Route evaluation jobs through Kueue, Configure API key authentication for model endpoints, Set up a tenant namespace, Grant access to EvalHub, EvalHub roles, Requirements for dashboard-based evaluations), Red Hat OpenShift AI Self-Managed 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-header_rhoai_3_evaluate_ai_system_quality
2. Standardize and automate ML workflows with pipelines (Configure a pipeline server for workload execution, Define a deployable pipeline structure, Track pipeline runs automatically with MLflow), Red Hat OpenShift AI Self-Managed 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-pipeline_based_ml_workflows
3. Manage workloads at scale (Kueue), Red Hat OpenShift AI 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/administer-managing_workloads_with_kueue
4. Deploy models ("Deploy models on the model serving platform", "Precache models for faster deployment"), Red Hat OpenShift AI 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/deploy-deploy_your_models
5. Object Bucket Claim, Red Hat OpenShift Data Foundation 5.0. https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/5.0/html/managing_hybrid_and_multicloud_resources/object-bucket-claim
6. Sync options, Argo CD (upstream). https://argo-cd.readthedocs.io/en/stable/user-guide/sync-options/
7. Sync phases and waves, Argo CD (upstream). https://argo-cd.readthedocs.io/en/stable/user-guide/sync-waves/
8. InferenceService health check (`Stopped` maps to `Suspended`), Argo CD resource customizations (upstream). https://raw.githubusercontent.com/argoproj/argo-cd/master/resource_customizations/serving.kserve.io/InferenceService/health.lua
9. Diff strategies (Server-Side Diff), Argo CD (upstream). https://argo-cd.readthedocs.io/en/stable/user-guide/diff-strategies/
10. EvalHub runtime sidecar, model proxy ref tokens (`*_sa_token`, `*_url`), upstream. https://github.com/eval-hub/eval-hub/blob/main/internal/eval_runtime_sidecar/proxy/model_proxy.go
11. EvalHub *Model Authentication*, scenario 3 "In-cluster SA-token-authenticated services (KFP and others)", upstream. https://github.com/eval-hub/eval-hub.github.io/blob/main/src/content/docs/guides/model-authentication.mdx
12. Manage platform observability (Observe platform and model metrics; View traces in external tracing platforms), Red Hat OpenShift AI 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/observe-manage_platform_observability
13. Configure observability for NeMo Guardrails with OpenTelemetry, Monitor NeMo Guardrails performance, Red Hat OpenShift AI Self-Managed 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/secure-nemo_guardrails_performance_monitoring#nemo-guardrails-performance-monitoring_nemo-guardrails-performance-monitoring
14. Track machine learning experiments with MLflow (Install and configure MLflow: RBAC model for MLflow API usage; Track and compare MLflow experiments), Red Hat OpenShift AI Self-Managed 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-experiment_tracking_with_mlflow
15. OpenShift AI 3.6 Early Access release notes (1.2.1, Evaluate agent failure modes with standard MLflow APIs), Red Hat OpenShift AI Self-Managed 3.5 (not re-checked at 3.6). https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html/3.6_early_access_release_notes/release-notes-3-6-ea_release-notes-3-6-ea
16. Prepare cluster infrastructure for model monitoring (installing the TrustyAI service), Red Hat OpenShift AI Self-Managed 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/observe-configuring_trustyai
17. Dashboard configuration options, Red Hat OpenShift AI 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/configure-dashboard_configuration_reference#ref-dashboard-configuration-options
