---
name: ocp-pipelines-cicd
metadata:
  author: rhoai3-coding-demo
  version: 4.0.0
  product: ocp_pipelines
  skill-group: "OpenShift Platform"
description: >
  Use when changing or debugging the Tekton delivery path or its build
  security: the per-project app-push Pipeline and Tasks, the GitLab
  EventListener and webhook, the provision-migration-run Pipeline, step
  resources, the Buildah user-namespace build, the image-builder SCC or image
  signing.
---

# OpenShift Pipelines delivery path and build security

Component: `gitops/stages/070-advanced-app-platform/070-pipelines/` (Application `070-pipelines`). Its `README.md` is the record for people. Short paths below are relative to that folder.

## When to use

- A change touches `project-pipeline/`, `project-enrollment/`, `gitlab/reconcile.py`, `build/*provision-migration-run*` or `operators/image-builder-scc.yaml`.
- A pushed commit starts no PipelineRun, a PipelineRun fails, or a TaskRun is OOMKilled, evicted or unschedulable.
- Someone proposes `privileged`, `anyuid`, an SCC for all project ServiceAccounts, an external registry, image signing, Pipelines as Code, a hub task or a quota on a build namespace.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| Plain Triggers per project, not Pipelines as Code (the reason: `gitops/stages/070-advanced-app-platform/070-pipelines/README.md`, "Why"). The enrollment reconciler renders `TriggerTemplate` `gitlab-push`, `EventListener` `gitlab` and Route `gitlab-webhook` | `gitlab/reconcile.py` (`trigger_resources`) | [Adding triggers][triggers], [Creating webhooks][webhooks] |
| Event filter: the `gitlab` interceptor checks the `gitlab-webhook` token and the event type; then `cel` admits only the registered project and repository, the `main` branch and a full commit SHA | same | [Adding triggers][triggers]; CEL example in [GitHub interceptor][gh-filter] |
| The webhook Route terminates TLS at the edge and redirects HTTP | same | [Secure connection with routes][el-tls] |
| The PipelineRun name is built from the project id and the commit: a duplicate webhook delivery ends in AlreadyExists | `gitlab/reconcile.py` (`pipeline_run`) | [Running a pipeline][run] |
| Tasks are local, namespaced Tasks rendered with the project. No ClusterTask and no hub, bundle or git resolver | `project-pipeline/task-*.yaml` | [Resolvers][resolvers] |
| Pipeline `app-push` runs: resolve registry, clone, Maven build, Sonar gate, image build into the internal registry, digest promotion into the delivery repository | `project-pipeline/pipeline.yaml` | [Assembling a pipeline][assemble] |
| Workspaces: a per-run `volumeClaimTemplate` for the source, the persistent `maven-cache` PVC and the `basic-auth` Secret workspace | `gitlab/reconcile.py` (`pipeline_run`), `project-pipeline/pvc-maven-cache.yaml` | [Workspaces][workspaces] |
| Stage 130 runs are created and retired only by Pipeline `provision-migration-run` in `app-platform-build`, which the reconciler dispatches. Never by hand | `build/pipeline-provision-migration-run.yaml`, `build/task-provision-migration-run.yaml`, `gitlab/reconcile.py` (`provision_migration`) | [Pipelines concepts][concepts] |
| Project Tasks set no step `computeResources`. Only the provisioning step bounds its memory; the Task's comment gives the reason | `build/task-provision-migration-run.yaml` | [Step compute resources][step] |
| Buildah runs as a non-root UID in a pod user namespace (`hostUsers: false`) under the default `nested-container` SCC. This is not the guide's CRI-O annotation method or its custom SCC | `project-pipeline/task-build-image.yaml`; `gitlab/reconcile.py` (`taskRunSpecs` in `pipeline_run`) | [Non-root Buildah][nonroot], [Pod templates][podtemplate] |
| `use` on `nested-container` comes only from ClusterRole `pipeline-userns-builder`, bound only to ServiceAccount `image-builder`. Only the image task runs as that account, and its step refuses to build outside a mapped user namespace | `operators/image-builder-scc.yaml`, `project-pipeline/rbac-image-build-scc.yaml`, `project-pipeline/task-build-image.yaml` | [Custom SCC and SA for runs][custom-scc] |
| Git credentials reach the clone as a Secret workspace that holds a read-only deploy token (`gitlab-read-source`). Registry login uses the TaskRun's projected ServiceAccount token | `project-pipeline/task-git-clone.yaml`, `project-pipeline/task-build-image.yaml`, `gitlab/reconcile.py` (`bootstrap_project`) | [Secrets using workspaces][ws-secrets] |
| The image task pushes only to its own project's path in the internal registry, tags with the full commit and returns the digest. There is no external registry fallback | `project-pipeline/task-build-image.yaml`, `project-pipeline/registry-policy.yaml` | None (repo policy) |
| Tekton Chains signing is not wired into `app-push` (a known gap). A `Securesign` instance exists for later use | `signing/securesign.yaml`; `BACKLOG.md` | [Tekton Chains][chains], [Sign image and provenance][chains-sign] |
| Not used: Pipelines as Code, Tekton Hub and remote resolvers, Tekton Results, and `tkn` in automation. The durable evidence of a delivery is the digest in the delivery repository plus the Argo CD runtime Application. Scripts and runbooks use `oc` | `gitlab/reconcile.py`; `project-pipeline/task-promote.yaml` | None |

## Procedure

1. Edit the templates in Git; never edit a project namespace's Tasks live. A project Application renders `project-enrollment/` (which includes `project-pipeline/`) at the `PLATFORM_REVISION` of the reconciler's config (`project_application` in `gitlab/reconcile.py`). The release procedure for existing projects is `docs/OPERATIONS.md#stage-070-gitlab-release`.
2. Keep the SCC binding per ServiceAccount. Never bind an SCC to all project ServiceAccounts.
3. Check:

   ```bash
   ./stages/070-advanced-app-platform/validate.sh --static   # the stage renders, components are disjoint, scripts parse
   ./stages/070-advanced-app-platform/validate.sh            # "Coolstore pipeline installed", "Webhook listener ready",
                                                             # "Pipeline may push its own images", "Pipeline cannot push another project image"
   ```

4. Read-only, after the cluster guard in root `AGENTS.md`:

   ```bash
   oc get eventlistener,triggertemplate,route -n <project>-dev
   oc get pipelinerun -n <project>-dev --sort-by=.metadata.creationTimestamp
   oc get taskrun -n <project>-dev -l tekton.dev/pipelineRun=<run> \
     -o custom-columns=TASK:.metadata.labels.tekton\\.dev/pipelineTask,STATUS:.status.conditions[0].reason
   oc get rolebinding pipeline-userns-builder -n <project>-dev -o jsonpath='{.subjects}{"\n"}'
   oc get pod -n <project>-dev -l tekton.dev/pipelineTask=build-and-push \
     -o jsonpath='{.items[*].metadata.annotations.openshift\.io/scc}{"\n"}'
   ```

5. The Coolstore end-to-end order (namespace, enrollment, digest, delivery Git) is in `docs/OPERATIONS.md#stage-070--coolstore-dev-environment`.
6. OOMKilled or pending TaskRun: read the pod's container states. Change step resources in the Task in Git, then run `validate.sh --static`. For a support case use the documented [must-gather][mustgather].

## Pitfalls

- In `tekton.dev/v1` a step block named `resources` is accepted and silently dropped, and the step runs with no requests. This was observed in this repo (Argo CD showed permanent drift); the product documentation does not state it. Use `computeResources`. The comment in `build/task-provision-migration-run.yaml` records it.
- The guide's user-namespace methods at the map's version (1.24) use CRI-O annotations. The repo uses `hostUsers: false` with `nested-container`. Do not change the Task to the annotation form without qualifying it on OpenShift 4.22.
- The build step sets `allowPrivilegeEscalation`, `SETUID`, `SETGID` and `procMount: Unmasked`, and its pod template an unconfined seccomp profile. They act only inside the pod user namespace (comment in `project-pipeline/task-build-image.yaml`). Do not tighten them without a build run; do not copy them to a pod without `hostUsers: false`.
- Never add credentials of an external registry to get past a refusal of the image task. Authentication, SCC and registry-mode refusals: `docs/TROUBLESHOOTING.md#stage-070-internal-registry-build-refuses`.
- A repository that a template created does not prove that the webhook fired. Check the EventListener and the PipelineRun (`docs/TROUBLESHOOTING.md#pipelines-1226-template-publishes-but-provisioning-never-starts`).
- Enrollment stays pending until the reconciler validates the issue: `docs/TROUBLESHOOTING.md#stage-070-gitlab-project-enrollment-is-pending`.
- An evicted TaskRun on a node that also holds model images is node disk pressure: `docs/TROUBLESHOOTING.md#pipeline-or-workspace-pods-evicted-for-ephemeral-storage`.
- A quota on a build namespace: `gitops/stages/070-advanced-app-platform/070-pipelines/README.md` ("How", "Step resources and quotas"; [Quota alternatives][quota-alt]).
- Enabling Chains also needs signing secrets ([cosign key pair][cosign]). `BACKLOG.md` holds the item.
- Two PVC workspaces in one run work only with the `coschedule` setting that `ocp-pipelines-install-config` owns.

## Official documentation

| Topic | Section |
|---|---|
| Concepts | [Concepts][concepts], [Workspaces][workspaces], [Pod templates][podtemplate] |
| Pipelines and triggers | [Assembling][assemble], [Running][run], [Adding triggers][triggers], [Creating webhooks][webhooks], [GitHub interceptor][gh-filter], [Resolvers][resolvers] |
| Step resources | [Step compute resources][step], [Quota alternatives][quota-alt] |
| Build security | [Non-root Buildah][nonroot], [Custom SCC and SA][custom-scc], [Secrets using workspaces][ws-secrets], [Secure connection with routes][el-tls] |
| Signing | [Tekton Chains][chains], [Sign image and provenance][chains-sign], [Cosign key in TektonConfig][cosign] |
| Diagnostics | [Must-gather][mustgather] |

## Related skills

`ocp-pipelines-install-config` (operator, TektonConfig), `ocp-image-registry-and-mirroring`, `ocp-authentication-identity-providers`, `rhdh-dynamic-plugins-configure` (Tekton plugin), `rhoai-ai-pipelines` (Kubeflow Pipelines, not Tekton).

[concepts]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/about_openshift_pipelines/index#op-pipelines-concepts_understanding-openshift-pipelines
[workspaces]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/about_openshift_pipelines/index#about-workspaces_understanding-openshift-pipelines
[podtemplate]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/about_openshift_pipelines/index#about-podtemplate_understanding-openshift-pipelines
[mustgather]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/about_openshift_pipelines/index#op-about-must-gather_op-proc-gathering-diagnostic-information
[assemble]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/creating_cicd_pipelines/index#assembling-a-pipeline_creating-applications-with-cicd-pipelines
[run]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/creating_cicd_pipelines/index#running-a-pipeline_creating-applications-with-cicd-pipelines
[triggers]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/creating_cicd_pipelines/index#adding-triggers_creating-applications-with-cicd-pipelines
[webhooks]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/creating_cicd_pipelines/index#creating-webhooks_creating-applications-with-cicd-pipelines
[gh-filter]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/creating_cicd_pipelines/index#op-filtering-pull-requests-using-GitHub-interceptor_creating-applications-with-cicd-pipelines
[resolvers]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/creating_cicd_pipelines/index#remote-pipelines-tasks-resolvers
[step]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/managing_performance_and_resource_use/index#op-setting-compute-resources-for-a-task-step_reducing-pipelines-resource-consumption
[quota-alt]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/managing_performance_and_resource_use/index#alternative-approaches-compute-resource-quota-pipelines_setting-compute-resource-quota-for-openshift-pipelines
[nonroot]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/securing_openshift_pipelines/index#unprivileged-building-of-container-images-using-buildah
[custom-scc]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/securing_openshift_pipelines/index#op-running-pipeline-run-and-task-run-with-custom-scc-and-service-account_configuring-security-context-for-pods
[ws-secrets]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/securing_openshift_pipelines/index#providing-secrets-using-workspaces_authenticating-pipelines-repos-using-secrets
[el-tls]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/securing_openshift_pipelines/index#op-providing-secure-connection_securing-webhooks-with-event-listeners
[chains]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/securing_openshift_pipelines/index#using-tekton-chains-for-openshift-pipelines-supply-chain-security
[chains-sign]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/securing_openshift_pipelines/index#using-tekton-chains-to-sign-and-verify-image-and-provenance_using-tekton-chains-for-openshift-pipelines-supply-chain-security
[cosign]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/installing_and_configuring/index#op-generating-cosign-key-pairs_customizing-configurations-in-the-tektonconfig-cr
