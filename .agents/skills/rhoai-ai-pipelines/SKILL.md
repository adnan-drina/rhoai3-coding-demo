---
name: rhoai-ai-pipelines
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: rhoai
  skill-group: "RHOAI Platform"
description: >
  Use when changing or debugging AI pipelines in this repo: the pipeline
  server in evaluated-models and its configure-pipeline-server hook, the KFP
  qualification pipeline code (pipeline.py, compile.py), the Pipeline and
  PipelineVersion manifests, runs with an MLflow experiment, or a server reset.
---

# RHOAI AI Pipelines

The pipeline server and the one Kubeflow pipeline of this repo, both Stage 050. Objects are explained in
`gitops/stages/050-model-evaluation/050-model-qualification/README.md`. Read `references/kfp-patterns.md` before you
edit `stages/050-model-evaluation/qualification/pipeline.py` or write a new pipeline.

## When to use

- The pipeline server in `evaluated-models` is not Ready, or the `configure-pipeline-server` hook fails a sync.
- A run shows no logs, empty inputs, unopenable artifacts or MLflow errors.
- Editing pipeline code, compiling and publishing a new `PipelineVersion`, or removing an old one.
- Resetting run history.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| `aipipelines` is `Removed` in Stage 010 and set `Managed` by the `enable-model-evaluation` Sync hook, on a delegated field | `gitops/stages/050-model-evaluation/050-model-qualification/evaluation-enablement/enable-job.yaml` | [Manage AI pipelines][manage] |
| One pipeline server: DSPA `dspa` in `evaluated-models`, created by the `configure-pipeline-server` Sync hook with the values of the dashboard form. The DSPA is not in Git, so Argo CD neither prunes nor self-heals it | `gitops/stages/050-model-evaluation/050-model-qualification/pipeline-server.yaml` | [Configure a pipeline server][server] |
| The default on-cluster database is accepted for the demo; the product documents it for development and test | `gitops/stages/050-model-evaluation/050-model-qualification/pipeline-server.yaml` | [Configure a pipeline server][server] |
| Object storage comes from the Pipelines connection, which carries the external ODF S3 Route so that signed artifact links open in a browser | `gitops/stages/050-model-evaluation/050-model-qualification/storage/connection-job.yaml` | [Data storage with pipelines][storage] |
| Pipeline definitions are Kubernetes `Pipeline` and `PipelineVersion` objects, compiled into Git. The version syncs one wave after its pipeline, and server-side; the kustomization comment says why | `gitops/stages/050-model-evaluation/050-model-qualification/pipeline/kustomization.yaml` | [Kubernetes API][k8sapi], [Kubernetes-native manifests][k8scompile] |
| MLflow plugin: the hook copies the generated server config with `insecureSkipVerify` on and a default experiment, and points the DSPA field `apiServer.customServerConfigMap` at the copy | `gitops/stages/050-model-evaluation/050-model-qualification/pipeline-server.yaml` | [Enable MLflow for pipeline runs][mlflow-enable] |
| Tasks take no credential parameter. They use the runner ServiceAccount token, RoleBindings kept next to the server, and a mounted service CA ConfigMap | `gitops/stages/050-model-evaluation/050-model-qualification/pipeline-server.yaml`, `stages/050-model-evaluation/qualification/pipeline.py` (`_small`) | not product guidance |
| SDK versions, the runtime image digest and the package index are pinned in the source | `stages/050-model-evaluation/qualification/compile.py` (docstring), `stages/050-model-evaluation/qualification/pipeline.py` (`RUNTIME_IMAGE`, `EVALHUB_CLI`, `PIP_INDEX`) | [Install the SDK][sdk-install] |
| One named component per step, no `set_display_name`, `skip_*` switches instead of `dsl.If`, and caching off per task although the server has it on | `stages/050-model-evaluation/qualification/pipeline.py` (`_named`, `_small`) | [Task executions][executions], [Control caching][caching] |
| This pipeline is the one place for Python in stage code | `stages/AGENTS.md` ("Shell only") | not product guidance |

## Procedure

1. Server settings: change the hook, never the live DSPA. Connection settings cannot change in place: the hook fails
   when `dspa` points at another bucket or host. Delete the DSPA and sync to reconfigure.
2. Pipeline code: edit `pipeline.py`, then check and compile with a new version name:

   ```bash
   cd stages/050-model-evaluation/qualification
   LC_ALL=C grep -nP '[^\x00-\x7F]' pipeline.py   # must print nothing
   python compile.py v<N>                        # SDK versions: compile.py docstring
   ```

3. Review the diff of the compiled YAML, commit and push. Deploy and validate, after the cluster guard in root
   `AGENTS.md`:

   ```bash
   ./stages/050-model-evaluation/deploy.sh
   ./stages/050-model-evaluation/validate.sh
   ```

4. Inspect, then delete the previous version by hand: Argo CD does not prune it, and the run form should offer one
   version.

   ```bash
   oc get dspa dspa -n evaluated-models -o jsonpath='{range .status.conditions[*]}{.type}={.status} {end}{"\n"}'
   oc get pipeline,pipelineversion -n evaluated-models
   oc delete pipelineversion agentic-coding-model-qualification-v<N-1> -n evaluated-models
   ```

5. Start a run from the dashboard **Create run** form with the MLflow experiment set. A script sends the same body
   to `POST /apis/v2beta1/runs` with `plugins_input.mlflow.experiment_name`. That field is not named in the product
   guide ([REST API and SDK][rest]). Run once with the long steps skipped, then in full.
6. Reset the server (discards all run history): `docs/OPERATIONS.md`, "Stage 050 model qualification pipeline".

## Pitfalls

- `runID is required to update nested MLflow run` at the end of every step: the step could not create its MLflow
  run. Either the `insecureSkipVerify` copy is missing (the step log first shows
  `x509: certificate signed by unknown authority`), or the run reached the server with no experiment. The KFP SDK
  `create_run_from_pipeline_*` helpers send none; the hook's default experiment covers them.
- `set_display_name` on a reused component breaks the dashboard's Logs and Input/Output tabs: the dashboard looks a
  step up by its task key, which must equal the label.
- Step names and the `skip_*` switches follow two rules of the engine (no leading digit, no dependency on a step
  inside `dsl.If`): `stages/050-model-evaluation/qualification/README.md` ("Pipeline").
- A non-ASCII character in the pipeline source makes registration fail: the default database stores the spec in a
  `latin1` column.
- The runtime image's default package index has only older EvalHub SDK releases. Without `pip_index_urls` the
  install fails, and with it the task needs egress to that index.
- A large `PipelineVersion` applied client-side fails with `metadata.annotations: Too long`. Keep
  `ServerSideApply=true` on it.
- Run metadata (executions, artifacts) has no delete API. Only a server reset removes it.
- Symptoms with their fixes:
  `docs/TROUBLESHOOTING.md#qualification-pipeline-run-shows-no-logs-empty-inputs-or-unopenable-artifacts`.

## Official documentation

| Topic | Section |
|---|---|
| Server and definitions | [Manage AI pipelines][manage], [Configure a pipeline server][server], [Options for defining a pipeline][define] |
| Kubernetes storage | [Kubernetes API][k8sapi], [Kubernetes-native manifests][k8scompile] |
| SDK | [Install the SDK][sdk-install], [REST API and SDK][rest] |
| Versions and caching | [Pipeline versions][versions], [Control caching][caching] |
| Runs, executions, logs | [Manage pipeline runs][runs], [Task executions][executions], [Pipeline logs][logs], [Data storage][storage] |
| MLflow | [MLflow tracking for pipeline runs][mlflow], [Enable MLflow][mlflow-enable], [SDK access from tasks][mlflow-sdk] |
| Troubleshooting | [DSPA component errors][dspa-ts] |

## Related skills

`rhoai-evaluation`, `rhoai-mlflow`, `rhoai-dsci-dsc-configuration`, `odf-object-bucket-claims`, `ocp-pipelines-cicd`.

[manage]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_ai_pipelines/index#managing-ai-pipelines_ai-pipelines
[server]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_ai_pipelines/index#configuring-a-pipeline-server_ai-pipelines
[define]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_ai_pipelines/index#defining-a-pipeline_ai-pipelines
[k8sapi]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_ai_pipelines/index#defining-a-pipeline-by-using-the-kubernetes-api_ai-pipelines
[k8scompile]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_ai_pipelines/index#compiling-kubernetes-native-manifests-with-kfp-sdk_ai-pipelines
[sdk-install]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_ai_pipelines/index#installing-kfp-sdk_ai-pipelines
[rest]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_ai_pipelines/index#pipelines-sdk-overview_ai-pipelines
[versions]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_ai_pipelines/index#overview-of-pipeline-versions_ai-pipelines
[caching]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_ai_pipelines/index#controlling-caching-in-pipelines_ai-pipelines
[runs]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_ai_pipelines/index#managing-pipeline-runs_ai-pipelines
[executions]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_ai_pipelines/index#viewing-pipeline-task-executions_ai-pipelines
[logs]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_ai_pipelines/index#working-with-pipeline-logs_ai-pipelines
[storage]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_ai_pipelines/index#storing-data-with-pipelines_ai-pipelines
[mlflow]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_ai_pipelines/index#mlflow-pipeline-integration-overview_ai-pipelines
[mlflow-enable]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_ai_pipelines/index#enabling-mlflow-for-pipeline-runs_ai-pipelines
[mlflow-sdk]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_ai_pipelines/index#direct-sdk-access-from-pipeline-tasks_ai-pipelines
[dspa-ts]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_ai_pipelines/index#troubleshooting-dspa-component-errors_ai-pipelines
