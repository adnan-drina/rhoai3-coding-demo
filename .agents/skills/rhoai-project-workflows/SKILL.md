---
name: rhoai-project-workflows
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: rhoai
  docs-version: "3.5"
  skill-group: "RHOAI Platform"
description: >
  Use when working with OpenShift AI projects of this demo (demo-sandbox,
  evaluated-models, internal-models and the other dashboard-labelled
  namespaces): creating a project in Git, project workbenches, attaching
  connections and the connections API annotations, cluster storage, Kueue
  scheduling status, project access, or a workbench image, hardware profile or
  serving-runtime template visible in one project only (project-scoped vs
  global, disableProjectScoped). Do NOT use for dashboard group membership
  (use rhoai-users-groups-access), connection type templates (use rhoai-
  connection-types) or the global Stage 020 profiles (use rhoai-hardware-
  profiles).
---

# RHOAI Project Workflows

Thin skill: repo decisions and pitfalls here, product behavior in the linked
OpenShift AI 3.5 sections. Detailed record:
`gitops/stages/010-openshift-ai-platform-foundation/010-access/README.md`.

## When to use

- Adding a project, or changing who can use one.
- A user creates or troubleshoots a project workbench, connection or cluster storage.
- A model or workbench manifest must reference a connection.
- One project needs its own workbench image, hardware profile or runtime template.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| Projects are Namespaces in Git with label `opendatahub.io/dashboard: "true"` and a display name: `demo-sandbox`, `internal-models`, `external-models`, `models-as-a-service`, `evaluated-models`, `ai-curated-prompts`, `mcp-servers`, `ai-agents` | `gitops/stages/010-openshift-ai-platform-foundation/010-access/namespace-demo-sandbox.yaml`; the other stages' `namespace*.yaml` (Stages 040, 050, 060) | [Use projects][projects] |
| `demo-sandbox`: `rhoai-developers` get `edit` (Contributor), `rhods-admins` get `admin`; `evaluated-models` is admins only | `gitops/stages/010-openshift-ai-platform-foundation/010-access/rolebinding-*.yaml`, `gitops/stages/050-model-evaluation/050-model-qualification/access.yaml` | [Manage access][access], [Default project roles][roles] |
| No workbench and no custom workbench role in Git; users create workbenches in the dashboard | (not in Git) | [Create a workbench][wb-create] |
| `demo-sandbox`, `internal-models`, `models-as-a-service` and `evaluated-models` carry `kueue.openshift.io/managed: "true"`; workbenches need a profile whose LocalQueue exists in the project (`lq-cpu-default` in `demo-sandbox` and `evaluated-models`) | `namespace-demo-sandbox.yaml`, `gitops/stages/020-gpu-infrastructure-private-ai/020-gpu-quotas/queues/` | [Kueue scheduling status][kueue] |
| Connections are Git-declared Secret skeletons filled by hook Jobs (see `rhoai-s3-object-storage-data`) | `gitops/stages/010-openshift-ai-platform-foundation/010-sandbox-storage/`, `gitops/stages/050-model-evaluation/050-model-qualification/storage/` | [Connections API][api] |
| Models do not use the `opendatahub.io/connections` annotation; the Stage 050 candidate pulls `hf://` directly | `gitops/stages/050-model-evaluation/050-model-qualification/candidate-qwen3-8-27b-nvfp4.yaml` | [Annotations by workload type][annot] |
| No project-scoped resources: every hardware profile, workbench image and serving-runtime template the dashboard offers is global in `redhat-ods-applications`. The Stage 050 `ServingRuntime` in `evaluated-models` is a plain runtime beside its InferenceServices, not a dashboard template; `disableProjectScoped` (Developer Preview) is unset | `gitops/stages/020-gpu-infrastructure-private-ai/020-gpu-quotas/hardware-profiles/`, `gitops/stages/050-model-evaluation/050-model-qualification/serving-runtime.yaml`, `odhdashboardconfig.yaml` in `010-rhoai-platform/` (field absent) | [Create project-scoped resources][scoped], [Dashboard configuration options][options] |
| No cluster storage is pre-created in `evaluated-models`; a workbench adds its own (`gp3-csi` binds on first use, so an unused claim stays Pending) | (not in Git) | [Add cluster storage][storage-add] |

## Procedure

1. New project: add a Namespace with the dashboard label in its stage
   component, RoleBindings like `010-access`, and a LocalQueue per hardware
   profile it will use (`rhoai-hardware-profiles`). Do not create projects in
   the dashboard for anything a stage depends on.
2. Workbench: create, start, stop and delete follow [Use project
   workbenches][workbenches]; attach the project's S3 connection at creation.
3. Project-scoped copy: put it in the GitOps component that owns the project
   (not Stage 010), set `metadata.namespace` and a name unique there; a
   `Queue` profile also needs its LocalQueue in that project. Showing them in
   the dashboard needs `disableProjectScoped` set explicitly in
   `odhdashboardconfig.yaml`, with the Developer Preview status in its README.
4. Validate after the OpenShift safety guard in `AGENTS.md`:

   ```bash
   ./stages/010-openshift-ai-platform-foundation/validate.sh
   oc get ns -l opendatahub.io/dashboard=true
   oc get notebooks.kubeflow.org,pvc -n demo-sandbox
   oc auth can-i create notebooks.kubeflow.org -n demo-sandbox --as=<developer> --as-group=rhoai-developers
   ```

## Pitfalls

- Resource names are fixed at creation; only display names and descriptions change.
- Deleting a project or cluster storage deletes its data; the OBC-backed
  connections and buckets are `Prune=false,Delete=false` but PVCs are not.
- Connection changes reach a workbench only after restart ([Connections API][api]).
- Connections cannot be used across namespaces; a Notebook lists them as
  `namespace/name`, an InferenceService or LLMInferenceService by plain name
  ([Annotations by workload type][annot]).
- Editing a global resource in `redhat-ods-applications` changes every
  project; users see a project-scoped one only where they have permissions.
- Developers have `edit`, so they cannot change RoleBindings; access changes go through Git.

## Official documentation (OpenShift AI 3.5)

| Topic | Section |
|---|---|
| Projects | [Use projects][projects], [Create][p-create], [Delete][p-delete] |
| Workbenches | [Use project workbenches][workbenches], [Create][wb-create], [Env vars][env], [Kueue status][kueue], [Stop (CLI)][wb-stop] |
| Connections | [Use connections][conn], [Connections API][api], [Annotations][annot] |
| Storage | [Configure cluster storage][storage], [Add][storage-add] |
| Project-scoped resources | [Create project-scoped resources][scoped], [`disableProjectScoped`][options], [Allocate additional resources][allocate] |
| Access | [Manage access][access], [Default project roles][roles], [Custom workbench roles][custom-roles] |

## Related skills

`rhoai-users-groups-access`, `rhoai-connection-types`,
`rhoai-s3-object-storage-data`, `rhoai-data-science-ide-workflows`,
`rhoai-hardware-profiles`, `rhoai-basic-workbenches`,
`rhoai-model-serving-platform`, `rhoai-workbenches-custom-images`,
`rhoai-ai-pipelines`.

[projects]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#using-projects_projects
[p-create]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#creating-a-project_projects
[p-delete]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#deleting-a-project_projects
[workbenches]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#using-project-workbenches_projects
[wb-create]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#creating-a-project-workbench_projects
[env]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#configure-environment-variables_projects
[kueue]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#kueue-workbench-scheduling-status_projects
[wb-stop]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#stopping-a-project-workbench-cli_projects
[conn]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#using-connections_projects
[api]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#using-connections-api_projects
[annot]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#using_connection_annotations_based_on_workload_type
[storage]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#configuring-cluster-storage_projects
[storage-add]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#adding-cluster-storage-to-your-project_projects
[access]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#managing-access-to-projects_projects
[roles]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#default_project_roles
[custom-roles]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#workbench-custom-roles-overview_projects
[scoped]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#creating-project-scoped-resources_managing-rhoai
[allocate]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#allocating-additional-resources-to-users_managing-rhoai
[options]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#ref-dashboard-configuration-options_dashboard
