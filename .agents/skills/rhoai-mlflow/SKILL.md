---
name: rhoai-mlflow
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: rhoai
  skill-group: "RHOAI Platform"
description: >
  Use when changing or debugging the shared MLflow tracking server of Stage 010:
  the 010-mlflow Application, the cluster-scoped MLflow CR, its PostgreSQL and
  ODF artifact bucket, the mlflowoperator enable hook, the ai-curated-prompts
  workspace, or a client's MLflow SDK authentication and roles.
---

# RHOAI MLflow

One MLflow server for the whole demo: Stages 040, 050 and 060 all write to it, each project as its own workspace.
Every object is explained in `gitops/stages/010-openshift-ai-platform-foundation/010-mlflow/README.md`.

## When to use

- The MLflow CR is not `Available`, or EvalHub, the qualification pipeline or playground tracing cannot write runs.
- Changing the MLflow database, artifact storage, CA trust or sizing.
- Adding a global prompt workspace, or reviewing who may read MLflow data.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| `mlflowoperator` is set `Managed` by the `enable-mlflow` Sync hook, on a field that `010-rhoai-platform` delegates. The same Job writes the dashboard fields for global prompts | `gitops/stages/010-openshift-ai-platform-foundation/010-mlflow/enablement/enable-job.yaml` (annotation `demo.rhoai.io/writes-delegated`) | [Enable the MLflow Operator component][enable] |
| One cluster-scoped `MLflow` named `mlflow`. Its Secret and ConfigMap references resolve in `redhat-ods-applications` | `gitops/stages/010-openshift-ai-platform-foundation/010-mlflow/mlflow.yaml` | [MLflow configuration parameters][params] |
| Metadata in PostgreSQL through `backendStoreUriFrom`, not SQLite. `stages/010-openshift-ai-platform-foundation/deploy.sh` creates the Secret `mlflow-db-credentials`, so no credential is in Git | `gitops/stages/010-openshift-ai-platform-foundation/010-mlflow/postgresql-statefulset.yaml`, `gitops/stages/010-openshift-ai-platform-foundation/010-mlflow/mlflow.yaml` | [Install and configure MLflow][install], [Storage and database compatibility][storage] |
| Artifacts in an ODF bucket, served by MLflow (`serveArtifacts`), so clients never hold S3 keys | `gitops/stages/010-openshift-ai-platform-foundation/010-mlflow/objectbucketclaim.yaml`, `gitops/stages/010-openshift-ai-platform-foundation/010-mlflow/mlflow.yaml` (`artifactsDestination`) | [MLflow configuration parameters][params] |
| `ai-curated-prompts` is a global prompt workspace: a namespace label plus the dashboard list `globalMLflowNamespaces` | `gitops/stages/010-openshift-ai-platform-foundation/010-mlflow/prompts/namespace.yaml`, `gitops/stages/010-openshift-ai-platform-foundation/010-mlflow/enablement/enable-job.yaml` | [Cluster roles for global prompt registry namespaces][globalroles] |
| Demo sizing: replicas, workers and schema migration are set in the CR, with the reason for the worker count in a comment | `gitops/stages/010-openshift-ai-platform-foundation/010-mlflow/mlflow.yaml` (`spec.replicas`, `spec.workers`, `spec.migration`) | [MLflow configuration parameters][params] |
| MLflow is its own Argo CD Application because every data object (PVC, StatefulSet, bucket, CR) carries `Prune=false,Delete=false` | `gitops/applications/010-mlflow.yaml` | not product guidance |
| The database URI uses `sslmode=disable`, and the NetworkPolicy admits every pod of the namespace on the database port. Accepted for the demo | `gitops/stages/010-openshift-ai-platform-foundation/010-mlflow/postgresql-networkpolicy.yaml`, `stages/010-openshift-ai-platform-foundation/deploy.sh` | not product guidance |

## Procedure

1. Change the manifests of the component, commit and push to the tracked branch.
2. Deploy and validate the component, after the cluster guard in root `AGENTS.md`:

   ```bash
   ./stages/010-openshift-ai-platform-foundation/deploy.sh --component 010-mlflow
   ./stages/010-openshift-ai-platform-foundation/validate.sh --component 010-mlflow
   ```

3. Inspect, read-only:

   ```bash
   oc get mlflows.mlflow.opendatahub.io mlflow -o jsonpath='{range .status.conditions[*]}{.type}={.status} {end}{"\n"}'
   oc get statefulset,pvc,obc -n redhat-ods-applications | grep -i mlflow
   ```

4. A client authenticates with `MLFLOW_TRACKING_AUTH=kubernetes-namespaced` and uses its OpenShift project as the
   MLflow workspace ([SDK][sdk], [pods][sdkpods]). Grant access with the aggregate `mlflow-view` and `mlflow-edit`
   roles ([aggregate roles][roles]).

## Pitfalls

- `stages/010-openshift-ai-platform-foundation/deploy.sh` refuses to regenerate `mlflow-db-credentials` while the
  database PVC or StatefulSet exists. A lost Secret means restoring it, not re-running the script: a new password
  would not match the database.
- `caBundleConfigMap` (trust for the ODF S3 service) is in the CR but was not found in the documented
  [parameter list][params]. Check `oc explain mlflows.spec.caBundleConfigMap` before using it elsewhere.
- A pipeline step that cannot reach MLflow over TLS is a pipeline server setting, not an MLflow one: see
  `rhoai-ai-pipelines`.
- A deleted MLflow experiment keeps its name reserved. Delete runs, not the experiment, when the name is used again
  (`docs/OPERATIONS.md`, "Stage 050 model qualification pipeline").
- The enable hook refuses to merge with a `globalMLflowNamespaces` value it did not write. Add a workspace in the
  Job, not on the live dashboard configuration.

## Official documentation

| Topic | Section |
|---|---|
| Concepts, projects as workspaces | [MLflow for experiment tracking][about] |
| Enable, install, CR fields | [Enable the component][enable], [Install and configure MLflow][install], [Parameters][params], [Storage and database compatibility][storage] |
| Roles and API authorization | [Aggregate cluster roles][roles], [Global prompt namespace roles][globalroles], [RBAC model][rbac] |
| SDK setup and errors | [Install and authenticate the SDK][sdk], [Pods][sdkpods], [Troubleshooting][sdktrouble], [Version compatibility][versions] |

## Related skills

`rhoai-evaluation`, `rhoai-ai-pipelines`, `rhoai-gen-ai-playground`, `rhoai-dsci-dsc-configuration`,
`odf-object-bucket-claims`.

[about]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_mlflow/index#about-mlflow_mlflow
[enable]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_mlflow/index#enabling-mlflow-component_mlflow
[install]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_mlflow/index#installing-mlflow_mlflow
[params]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_mlflow/index#mlflow-configuration-parameters_mlflow
[storage]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_mlflow/index#mlflow-storage-database-compatibility_mlflow
[roles]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_mlflow/index#reference-aggregate-cluster-roles_mlflow
[globalroles]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_mlflow/index#cluster_roles_for_global_prompt_registry_namespaces
[rbac]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_mlflow/index#rbac-model-api-usage_mlflow
[sdk]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_mlflow/index#installing-and-authenticating-mlflow-sdk_mlflow
[sdkpods]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_mlflow/index#configuring-mlflow-sdk-environment-variables-for-pods_mlflow
[sdktrouble]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_mlflow/index#troubleshooting-mlflow-sdk_mlflow
[versions]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_mlflow/index#mlflow-version-compatibility_mlflow
