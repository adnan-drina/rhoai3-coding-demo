---
name: rhoai-project-workflows
metadata:
  author: rhoai3-coding-demo
  version: 4.0.0
  product: rhoai
  skill-group: "RHOAI Platform"
description: >
  Use when adding or changing an OpenShift AI project in Git (a
  dashboard-labelled Namespace, its RoleBindings, queues and connection
  Secrets), or when helping with a workbench, connection or cluster storage in
  demo-sandbox or another project.
---

# OpenShift AI projects, workbenches and connections

Projects are Git objects; workbenches are not. The first project, its group and
its bindings are explained for people in
`gitops/stages/010-openshift-ai-platform-foundation/010-access/README.md`, its
connections in
`gitops/stages/010-openshift-ai-platform-foundation/010-sandbox-storage/README.md`.

## When to use

- Adding a project, or changing who can use one.
- Declaring a connection Secret, or reviewing its annotations.
- A user creates or troubleshoots a workbench, a connection or cluster storage.
- Someone proposes a workbench, a workbench image or a dashboard setting as a Git object.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| A project is a Namespace in Git with the label `opendatahub.io/dashboard: "true"` and a display-name annotation, declared by the stage that owns it. Procedure step 4 lists them | for example `gitops/stages/010-openshift-ai-platform-foundation/010-access/namespace-demo-sandbox.yaml` | [Use projects][projects] |
| Access is a Git RoleBinding to a group. In `demo-sandbox` `rhoai-developers` get `edit` (Contributor) and `rhods-admins` get `admin`; `evaluated-models` binds administrators only. Developers cannot change bindings, so an access change goes through Git | `gitops/stages/010-openshift-ai-platform-foundation/010-access/`, `gitops/stages/050-model-evaluation/050-model-qualification/access.yaml` | [Manage access][access], [Default project roles][roles] |
| No workbench (`Notebook`), workbench image, workbench role, workbench route or cluster storage is in Git. Users create project workbenches in the dashboard from the pre-installed images | not in Git | [Create a workbench][wb-create] |
| Developer coding happens in Dev Spaces (Stage 070), not in workbenches. Workbenches are for notebook and data work. The basic workbench (namespace `rhods-notebooks`) is in no stage flow | `gitops/stages/070-advanced-app-platform/070-devspaces/`, `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/datasciencecluster.yaml` (`workbenches`) | [Access your workbench IDE][ide] |
| A Kueue-managed project (Namespace label `kueue.openshift.io/managed: "true"`) needs a LocalQueue for every hardware profile its users select. The owning stage declares it | `gitops/stages/020-gpu-infrastructure-private-ai/020-gpu-quotas/queues/` for `demo-sandbox`; the project's own component otherwise | [Kueue scheduling status][kueue] |
| A connection is a Secret skeleton in Git that a hook Job fills. It names its type with the annotation `opendatahub.io/connection-type-protocol: s3` and carries the label `opendatahub.io/dashboard: "true"` and a display-name annotation. No credential data and no custom connection type is in Git | `gitops/stages/010-openshift-ai-platform-foundation/010-sandbox-storage/`, `gitops/stages/050-model-evaluation/050-model-qualification/storage/` | [Connections API][api] |
| The Stage 050 connection Secrets also carry the deprecated annotation `opendatahub.io/connection-type-ref`. Remove it when that storage next changes, then run `./stages/050-model-evaluation/validate.sh` | `gitops/stages/050-model-evaluation/050-model-qualification/storage/` | [S3 connection through the API][api-s3] |
| Model manifests do not use the `opendatahub.io/connections` annotation: they name their source in `storageUri` or `uri` | for example `gitops/stages/050-model-evaluation/050-model-qualification/candidate-qwen3-8-27b-nvfp4.yaml` | [Annotations by workload type][annot] |

## Procedure

1. New project: in the component of the stage that owns it, add the Namespace (dashboard label, display name), RoleBindings like those of `010-access`, and a LocalQueue for each profile it will use (`rhoai-kueue-workload-management`). Copy the Namespace's `Prune=false,Delete=false` sync option from a neighbour when the project will hold buckets or Secrets that must survive. Do not create a project in the dashboard for anything a stage depends on.
2. New connection: copy a Secret skeleton and the hook Job that fills it from `010-sandbox-storage`. The bucket side is `odf-object-bucket-claims`.
3. Workbench help: the shared project is `demo-sandbox` (display name "AI Coding Sandbox"). Lifecycle, connections and storage are product practice: [Use project workbenches][workbenches], [Use connections][conn], [Configure cluster storage][storage].
4. Validate, after the cluster guard in root `AGENTS.md`:

   ```bash
   git grep -l 'opendatahub.io/dashboard' -- gitops | xargs grep -l 'kind: Namespace'
   ./stages/010-openshift-ai-platform-foundation/validate.sh
   oc get ns -l opendatahub.io/dashboard=true
   oc get localqueue -A
   oc get secret -A -l opendatahub.io/dashboard=true \
     -o custom-columns='NS:.metadata.namespace,NAME:.metadata.name,PROTOCOL:.metadata.annotations.opendatahub\.io/connection-type-protocol'
   oc get notebooks.kubeflow.org,pvc -n demo-sandbox
   oc auth can-i create notebooks.kubeflow.org -n demo-sandbox --as=<developer> --as-group=rhoai-developers
   ```

## Pitfalls

- Not every Kueue-managed project declares every queue. A workbench or model server whose profile names a LocalQueue that the project lacks is not admitted. Compare the Namespace labels with `git grep -l 'kind: LocalQueue' -- gitops`.
- The `cpu-default` profile names `lq-cpu-default`, which Git declares in project namespaces such as `demo-sandbox`, not in `rhods-notebooks`. A basic workbench that does not start with that profile is a queue problem before a sizing problem ([does not start][tstart]). Whether Kueue enforces in `rhods-notebooks` is not established: read the pod events. A basic workbench also has no project connection or storage; move such work to `demo-sandbox`.
- A Jupyter 404, or a project that a user cannot see, is usually missing group membership. Fix it with the Stage 010 `deploy.sh` (`rhoai-users-groups-access`), not by widening a binding ([Jupyter 404][t404]).
- There is no ReadWriteMany storage class: ODF provides object storage only. Workbenches share data through the project's S3 connection, not through a shared volume.
- Deleting a project deletes its claims and Secrets with it, whatever their own sync options say. That is why most project Namespaces carry `Prune=false,Delete=false`.
- Every hardware profile and serving-runtime template the dashboard offers is global in `redhat-ods-applications`: an edit changes every project. The Stage 050 `ServingRuntime` in `evaluated-models` is a plain runtime beside its InferenceServices, not a dashboard template.
- A dashboard-only setting (idle timeout, default PVC size, storage class settings, a hidden workbench image) is live state that Git does not hold. A rebuilt cluster returns to the default, so record a change in `docs/OPERATIONS.md`.
- Calling a model from a notebook is the ordinary MaaS consumer flow ([Test MaaS models in a notebook][maasnb]). Keys and endpoints are `rhoai-maas-governance`.

## Official documentation

| Topic | Section |
|---|---|
| Projects and access | [Use projects][projects], [Manage access][access], [Default project roles][roles] |
| Workbenches | [Use project workbenches][workbenches], [Create a workbench][wb-create], [Kueue scheduling status][kueue], [Access your workbench IDE][ide] |
| Connections | [Use connections][conn], [Connections API][api], [S3 connection through the API][api-s3], [Annotations by workload type][annot] |
| Cluster storage | [Configure cluster storage][storage] |
| Basic workbench troubleshooting | [does not start][tstart], [Jupyter 404][t404] |
| MaaS from a notebook | [Test MaaS models in a notebook][maasnb] |

## Related skills

`rhoai-kueue-workload-management` (queues and hardware profiles), `rhoai-users-groups-access` (groups and membership), `odf-object-bucket-claims` (buckets behind the connections), `ocp-devspaces-user-guide` (developer workspaces), `rhoai-maas-governance` (model access), `rhoai-dsci-dsc-configuration` (the DSC and the dashboard configuration).

[projects]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#using-projects_projects
[access]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#managing-access-to-projects_projects
[roles]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#default_project_roles
[workbenches]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#using-project-workbenches_projects
[wb-create]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#creating-a-project-workbench_projects
[kueue]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#kueue-workbench-scheduling-status_projects
[conn]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#using-connections_projects
[api]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#using-connections-api_projects
[api-s3]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#creating-s3-compatible-connection-type-api_projects
[annot]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#using_connection_annotations_based_on_workload_type
[storage]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#configuring-cluster-storage_projects
[ide]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_in_your_data_science_ide/index#accessing-your-workbench-ide_ide
[tstart]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#a_users_workbench_does_not_start
[t404]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#a_user_receives_a_404_page_not_found_error_when_logging_in_to_jupyter
[maasnb]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/govern_llm_access_with_models-as-a-service/index#test-maas-models-in-notebook_maas-user
