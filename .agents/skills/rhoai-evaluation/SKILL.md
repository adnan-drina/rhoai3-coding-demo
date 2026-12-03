---
name: rhoai-evaluation
metadata:
  author: rhoai3-coding-demo
  version: 4.0.0
  product: rhoai
  skill-group: "RHOAI Platform"
description: >
  Use when running, changing or debugging Stage 050 evaluations: the EvalHub
  CR, the evaluated-models tenant, agentic-coding collections and providers,
  the qualification gates and verdict in pipeline.py, a candidate model,
  Garak risk scans, the EvalHub MCP server, or a proposed TrustyAIService.
---

# RHOAI Evaluation

EvalHub and the model qualification of Stage 050. Why each criterion exists, how the verdict is reached and what each
check means is in `stages/050-model-evaluation/qualification/README.md`: read it before you change a gate. Objects
are explained in the component READMEs under `gitops/stages/050-model-evaluation/`.

## When to use

- An evaluation job fails, scores 0, shows an absurd score or never finishes.
- Adding or changing a provider, collection, gate or threshold.
- Onboarding a candidate model, or explaining a NOT QUALIFIED or INCONCLUSIVE verdict.
- Granting evaluation access to a user, ServiceAccount or MCP client.
- Someone proposes a `TrustyAIService`, or a bias or drift metric.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| `EvalHub` CR in its own namespace with a PostgreSQL StatefulSet. `stages/050-model-evaluation/deploy.sh` creates the database Secret | `gitops/stages/050-model-evaluation/050-evalhub/evalhub.yaml` | [Deploy EvalHub][deploy], [Database configuration][dbconf] |
| One admin-only tenant, `evaluated-models`. Role `evalhub-evaluator` holds the documented tenant rules | `gitops/stages/050-model-evaluation/050-model-qualification/access.yaml` | [Set up a tenant][tenant], [Roles][roles] |
| `trustyai` is set `Managed` by the `enable-model-evaluation` Sync hook (delegated field), because EvalHub and NeMo Guardrails run on the TrustyAI operator. No `TrustyAIService`, and never one in a project that holds these models: `gitops/stages/050-model-evaluation/050-model-qualification/README.md` ("Alignment with official guidance", "TrustyAI monitoring service") | `gitops/stages/050-model-evaluation/050-model-qualification/evaluation-enablement/enable-job.yaml` | [Enable TrustyAI][trustyenable], [Install the TrustyAI service][trustyinstall] |
| Production models are reached through MaaS: a hook mints the key Secret `evalhub-model-auth-maas` on subscription `model-qualification`. A candidate is reached inside the project with Secret `garak-kfp-model-auth` | `gitops/stages/050-model-evaluation/050-model-qualification/maas-key-provisioner.yaml`, `gitops/stages/050-model-evaluation/050-model-qualification/candidate-model-auth.yaml` | [API key authentication][apikey] |
| Jobs run through the CPU LocalQueue | `gitops/stages/050-model-evaluation/050-model-qualification/local-queues.yaml` | [Route jobs through Kueue][kueue] |
| Criteria are versioned `agentic-coding-*-vN` collections, one dimension each. A changed criterion is a new `-vN`, never an edit, so each MLflow run stays tied to the criteria that judged it. Every id is listed in the CR | `gitops/stages/050-model-evaluation/050-evaluation-content/edd/`, `gitops/stages/050-model-evaluation/050-evalhub/evalhub.yaml` (`spec.collections`, `spec.providers`) | [Custom collection][custom], [Collection ConfigMap][collcm], [Provider ConfigMap][provcm] |
| Qualification judges one candidate per pipeline run on fixed gates, with no production baseline. Gates, budgets and the advisory list are constants | `stages/050-model-evaluation/qualification/pipeline.py` (`EVALUATIONS`, `CAPABILITY_THRESHOLD`, `INTENTS_THRESHOLD`, `ADVISORY`, `UNANSWERED_BUDGET`, `CUT_OFF_BUDGET`) | not product guidance |
| Risk assessment is the built-in `garak` benchmark `intents`, run in the job pod, not as a nested `garak-kfp` pipeline. It runs twice, bare and through `candidate-guardrails`; the guarded result is the gate. The attacker is an abliterated model and the judge a different model. Both scans use one fixed, reviewed prompt set kept in the workbench bucket, not in Git | `stages/050-model-evaluation/qualification/pipeline.py` (`RISK_MODEL`, `JUDGE_MODEL`, `INTENTS_DATA`), `gitops/stages/050-model-evaluation/050-model-qualification/risk-assessment-gemma-2-9b-abliterated.yaml` | [Automated risk assessment][risk] |
| The verdict (QUALIFIED, NOT QUALIFIED or INCONCLUSIVE) and each benchmark's evidence are written on the model registry version named by `model_version_id`. `record.sh` does the same for a manual job | `stages/050-model-evaluation/qualification/pipeline.py` (`verdict`), `stages/050-model-evaluation/evaluation/record.sh` | not product guidance |
| A candidate is a project `InferenceService` with production's revision and serving arguments, stopped in Git between runs. Promotion is a Stage 040 change after QUALIFIED. A fine-tuned model takes the same path: there is no customization stage | `gitops/stages/050-model-evaluation/050-model-qualification/candidate-qwen3-8-27b-nvfp4.yaml` | [Compare evaluation runs][compare] |
| The MCP server is on, with `spec.mcp.authSecret` and `EVALHUB_TENANT`; neither is in the guide's procedure. Clients use ServiceAccount `evalhub-automation` | `gitops/stages/050-model-evaluation/050-evalhub/evalhub.yaml` (`spec.mcp`), `gitops/stages/050-model-evaluation/050-evalhub/mcp-client-identity.yaml` | [Deploy the MCP server][mcp] |
| Results are exported to the internal registry as OCI artifacts | `gitops/stages/050-model-evaluation/050-oci-export/oci-export.yaml` | [Export results to OCI][oci] |
| The catalog's safety-insights tab reads `evaluations` in the registry namespace through a Role for both demo groups. That namespace is not a tenant | `gitops/stages/050-model-evaluation/050-evalhub/tenant/catalog-insights-role.yaml` | [Grant access][grant] |
| CI gating uses the EvalHub CLI with the job body that `submit.sh --dry-run` prints. No template is kept | `stages/050-model-evaluation/evaluation/README.md` | [Install the SDK and CLI][sdk] |

## Procedure

1. New or changed criterion: add `agentic-coding-<dimension>-v<N+1>.yaml` next to the existing collections, list its
   id in the EvalHub CR, update the criteria table in the qualification README, then name it in `EVALUATIONS` and
   compile a new pipeline version (`rhoai-ai-pipelines`).
2. Deploy and validate, after the cluster guard in root `AGENTS.md`:

   ```bash
   ./stages/050-model-evaluation/deploy.sh
   ./stages/050-model-evaluation/validate.sh
   oc get evalhub evalhub -n evalhub -o jsonpath='{.status.phase} {.status.ready}{"\n"}'
   ```

3. Qualify a candidate: register it, start it and the helper models (the `serving.kserve.io/stop` annotation in Git,
   GPUs through `stages/020-gpu-infrastructure-private-ai/deploy.sh`), then start a pipeline run with `model_name`
   and `model_version_id` (`docs/OPERATIONS.md`, "Stage 050 model qualification pipeline").
4. One evaluation by hand: dashboard **Develop & train > Evaluations**, or `submit.sh` and then `record.sh`
   (`stages/050-model-evaluation/evaluation/README.md`). Check a finished job with
   `./stages/050-model-evaluation/validate.sh --job-id ID --mlflow-run-id RUN`.

## Pitfalls

- A collection or provider id longer than 36 characters makes the new EvalHub pod fail its start-up check while the
  old pod keeps serving, so the change looks applied and is not. The same happens when the CR lists an id whose
  ConfigMap has not synced yet.
- The evaluation sidecar ends every model request after 30 s, and the LightEval adapter stops a benchmark after one
  hour. The caps that fit are in the collection and provider files (`max_new_tokens`, `num_examples`, `max_samples`,
  the provider `env`) and in `submit.sh --max-new-tokens`. The arithmetic is in
  `gitops/stages/050-model-evaluation/050-evaluation-content/README.md` ("Sizing choices"): redo it before raising one.
  Parameters each built-in provider needs:
  `docs/TROUBLESHOOTING.md#evalhub-provider-jobs-fail-or-never-finish-against-maas-models`.
- EvalHub runs the benchmarks of a collection in parallel. Never put a saturation benchmark beside a single-session
  one, or LiveCodeBench beside another benchmark.
- EvalHub matches a primary metric by exact key. A wrong key yields no pass or fail.
- A Garak result without per-probe `<probe>_asr` metrics is an empty scan, not a pass: the job ran without the model
  auth Secret and the adapter scored nothing. `verdict` and `record.sh` refuse it. From the dashboard, choose
  **Other (External endpoint)** with the Secret.
- Garak counts an unanswered attempt as a refusal, and a reply cut off at its cap cannot be scored. Past the two
  budgets a result is not valid: it is not judged against its gate, and a run in which nothing failed is INCONCLUSIVE.
- The dashboard's **Evaluation score** on 3.5 shows the job score times 100 as a percentage, also for latency,
  throughput and lower-is-better metrics. Read the benchmark row and the MLflow run.
- **Start evaluation run** lists only `InferenceService` objects of the project. A MaaS model goes through
  **Other (External endpoint)**: `docs/TROUBLESHOOTING.md#start-evaluation-run-offers-no-model-to-choose`.
- A manual `garak-kfp` job must name `garak-kfp-model-auth`, must not set `kfp_config.endpoint`, and for `intents`
  must not set `sdg_max_tokens` (`docs/TROUBLESHOOTING.md`, the three "Garak KFP ..." sections).
- On 3.5.1 SWE-bench grading cannot run inside EvalHub
  (`docs/TROUBLESHOOTING.md#swe-bench-grading-job-fails-with-invalid-kube-config-file`), and the MCP server needs
  the three fixes in `docs/TROUBLESHOOTING.md#evalhub-mcp-server-returns-403-401-or-forbidden-from-its-tools`.
- The guide's `disableEvalHub` against the `disableLMEval` the enable hook sets:
  `gitops/stages/050-model-evaluation/050-model-qualification/README.md` ("Alignment with official guidance",
  "Dashboard flag for evaluations"; [dashboard prerequisites][dashprereq]).

## Official documentation

| Topic | Section |
|---|---|
| Overview | [Evaluation of AI systems][overview], [EvalHub][evalhub], [Architecture][arch] |
| Jobs | [Submit][submit], [Track][track], [Cancel and delete][cancel], [Job fields][jobfields], [SDK and CLI][sdk] |
| Collections and data | [Built-in collections][builtin], [Custom collection][custom], [S3 data][s3] |
| Results | [MLflow tracking][mlflow], [Compare runs][compare], [Evaluation cards][cards], [Export to OCI][oci] |
| Access | [Multi-tenancy and RBAC][rbac], [Grant access][grant], [Roles][roles] |
| Dashboard and MCP | [Evaluate with the dashboard][dashboard], [MCP server][mcp], [MCP `edd_workflow` prompt][edd] |
| Risk assessment | [Automated risk assessment][risk], [Test model safety][risktest] |

## Related skills

`rhoai-ai-pipelines`, `rhoai-mlflow`, `rhoai-guardrails-safety`, `rhoai-maas-governance`,
`rhoai-kueue-workload-management`, `rhoai-model-registry`, `run-guidellm-load-test`.

[overview]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#overview-evaluating-ai-systems_evaluate
[evalhub]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-overview_evaluate
[arch]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-architecture-overview_evaluate
[deploy]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-deploy-with-the-trustyai-operator_evaluate
[dbconf]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#database_configuration
[sdk]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-install-the-evalhub-sdk-and-cli_evaluate
[kueue]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-route-evaluation-jobs-through-kueue_evaluate
[submit]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-submit-an-evaluation-job_evaluate
[track]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-track-evaluation-jobs-and-results_evaluate
[cancel]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-cancel-and-delete-jobs_evaluate
[jobfields]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#job_submission_fields
[builtin]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-built-in-collections_evaluate
[custom]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-create-a-custom-collection_evaluate
[collcm]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-add-a-collection-configmap_evaluate
[provcm]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-add-a-custom-provider-configmap_evaluate
[apikey]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-configure-api-key-authentication_evaluate
[s3]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-use-custom-data-from-s3_evaluate
[oci]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-export-evaluation-results-to-oci-registry_evaluate
[mlflow]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-configure-mlflow-experiment-tracking_evaluate
[compare]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-evaluation-run-comparison_evaluate
[cards]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-evaluation-cards_evaluate
[rbac]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-multi-tenancy-and-rbac_evaluate
[tenant]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-set-up-a-tenant-namespace_evaluate
[grant]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-grant-access-to-evalhub_evaluate
[roles]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-roles-reference_evaluate
[dashboard]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-use-the-dashboard-to-evaluate-your-system_evaluate
[dashprereq]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#prerequisites
[mcp]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#evalhub-deploy-mcp-server_evaluate
[edd]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#edd_workflow_prompt
[risk]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#automated-risk-assessment-overview_evaluate
[risktest]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/evaluating_ai_systems/index#test-model-safety-with-automated-risk-assessment_evaluate
[trustyenable]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/monitoring_your_ai_systems/index#enabling-trustyai-component_monitor
[trustyinstall]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/monitoring_your_ai_systems/index#installing-trustyai-service_monitor
