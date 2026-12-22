---
name: rhdh-dynamic-plugins-configure
metadata:
  author: rhoai3-coding-demo
  version: 4.0.1
  product: rhdh
  skill-group: "Developer Hub"
description: >
  Use when adding, pinning or configuring a Developer Hub plugin in
  dynamic-plugins-rhdh or app-config-rhdh: Kubernetes, Topology, Tekton,
  Argo CD, telemetry, the rhdh-kubernetes-reader identity, entity
  annotations, an empty Topology, CI or CD tab, or a pod that fails after a
  plugin change.
---

# Developer Hub dynamic plugins

Repo decisions and pitfalls for the plugins of the portal in the `070-rhdh` component. For people: `gitops/stages/070-advanced-app-platform/070-rhdh/README.md` (How: Plugins, Trust, and the alignment table). Relative paths below start at `gitops/stages/070-advanced-app-platform/070-rhdh/`.

## When to use

- A change touches `rhdh-instance/dynamic-plugins-configmap.yaml`, the `kubernetes` or `argocd` blocks of `rhdh-instance/app-config-configmap.yaml`, or `rhdh-instance/kubernetes-reader.yaml`.
- A plugin is added, removed or re-pinned, or its support status must be stated.
- An entity's Topology, Kubernetes, CI or CD tab is empty or shows an error.
- The `backstage-developer-hub` pod stays in `Init` or crash-loops after a plugin change.
- Someone asks whether the portal sends usage data to Red Hat.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| Plugins are installed only through Git: ConfigMap `dynamic-plugins-rhdh`, referenced by the `Backstage` CR. The Extensions UI stays at the product default | `rhdh-instance/dynamic-plugins-configmap.yaml`, `rhdh-instance/backstage.yaml` (`dynamicPluginsConfigMapName`) | [Install with the Operator][operator], [Extensions][extensions] |
| The file includes the product defaults and enables each plugin it needs with an explicit `enabled: true`. RHDH 2.1 has no embedded wrappers: a plugin whose `ref://` name a 2.1 page documents uses it, every other one is an `oci://...@sha256` reference from the 2.1 plugin tables | `rhdh-instance/dynamic-plugins-configmap.yaml` | [Enable plugins added in the image][embedded] |
| Tekton and both Argo CD halves are Community OCI packages, pinned by `@sha256` digest and never by tag | same file | [Community plugins][community] |
| Telemetry to Red Hat is off: the Segment analytics provider is listed as `ref://backstage-community-plugin-analytics-provider-segment` with `enabled: false` | same file | [Disable telemetry with the Operator][off-op] |
| The Kubernetes plugin reads one cluster with a ServiceAccount token and the mounted cluster CA; Tekton runs and Routes are custom resources | `rhdh-instance/app-config-configmap.yaml` (`kubernetes`) | [Enable the Tekton plugin][tekton], [View OpenShift routes][topo-routes], [View Tekton PipelineRuns][topo-tekton] |
| The plugin identity `rhdh-kubernetes-reader` has its own read-only ClusterRole with named resources; it replaced `view` | `rhdh-instance/kubernetes-reader.yaml` | [Enable the Tekton plugin][tekton] |
| The CI tab (Tekton), the Argo CD Overview card and the CD tab are the plugins' own New Frontend System extensions: RHDH 2.1 removed `dynamicPlugins.frontend` (`mountPoints`, `translationResources`); overrides go under `app.extensions` in app-config | `rhdh-instance/dynamic-plugins-configmap.yaml` (no frontend block) | [Extension-based front-end plugins][pl-mounts], [Enable the Argo CD plugin][argocd] |
| Argo CD uses the Community frontend with the Community backend and one instance with a reader token | `rhdh-instance/dynamic-plugins-configmap.yaml`, `rhdh-instance/app-config-configmap.yaml` (`argocd`) | [Install and configure Argo CD][argocd-ch] |
| Entities link to cluster objects with `backstage.io/kubernetes-id`, `janus-idp.io/tekton` and `argocd/app-name` (Application `project-<name>`, created at enrollment) | `catalog/all.yaml`, `templates/*/skeleton/catalog-info.yaml` | [Kubernetes plugin annotations][topo-annot], [Enable the Tekton plugin][tekton] |
| The Kubernetes token and the Argo CD reader token reach the portal through `rhdh-secrets`, written by the configure hook | `jobs/configure-rhdh.yaml` | none |

## Procedure

1. Before adding a plugin, find it in the reference tables ([GA][ga], [Technology Preview][tp], [Community][community]) and state its tier in the change description. Copy the package name or OCI path from the reference. For an OCI package, resolve the digest of the tag you reviewed and write `oci://...@sha256:<digest>`. Read the dynamic-plugin entries of [Known issues][known] first.
2. Edit `rhdh-instance/dynamic-plugins-configmap.yaml` and the app-config block the plugin needs. A plugin with its own permissions also needs policy rows (`rhdh-authentication`). A new environment variable is a key written by the hook (`rhdh-configure`).
3. Validate statically, then deploy and validate (the cluster guard in the root `AGENTS.md` applies):

   ```bash
   ./stages/070-advanced-app-platform/validate.sh --static
   ./stages/070-advanced-app-platform/deploy.sh
   ./stages/070-advanced-app-platform/validate.sh
   ```

4. Read-only checks, also for a failed start:

   ```bash
   oc get pods -n rhdh
   oc logs deployment/backstage-developer-hub -n rhdh -c install-dynamic-plugins --tail=100
   oc logs deployment/backstage-developer-hub -n rhdh -c backstage-backend --tail=200 | grep -i -E 'kubernetes|argocd|tekton'
   oc auth can-i list pods --as=system:serviceaccount:rhdh:rhdh-kubernetes-reader -A
   ```

5. An empty tab for one entity: the tabs need the project's namespace, its PipelineRuns and its `project-<name>` Application. On the platform side `validate.sh` checks "Coolstore pipeline installed" and "Runtime is reconciled from delivery Git".

   ```bash
   oc get deployment,pipelinerun -n <project>-dev -l backstage.io/kubernetes-id=<name>
   oc get applications.argoproj.io project-<name> -n openshift-gitops
   ```

Done when the tab or card renders for `ai-developer` and `validate.sh` passes.

## Pitfalls

- `caFile` in the cluster entry alone does not work: the portal's `global-agent` drops the Kubernetes plugin's own agent and, with it, the CA. The cluster CA must be in Node's trust store through `NODE_EXTRA_CA_CERTS` (`rhdh-instance/backstage.yaml`); never set `NODE_TLS_REJECT_UNAUTHORIZED=0`. Diagnosis: `docs/TROUBLESHOOTING.md#developer-hub-topologycikubernetes-tabs-show-problem-retrieving-kubernetes-objects`.
- Telemetry is on by default, so removing the entry from Git turns telemetry back on. Read the ConfigMap, not a README, to know the state.
- Adoption Insights, which has no entry in the ConfigMap: `gitops/stages/070-advanced-app-platform/070-rhdh/README.md` ("Not deployed", "Adoption Insights"; [Set up the Adoption Insights plugin][adoption]).
- At the linked product version (2.1), [Enable the Argo CD plugin][argocd] documents `argocd/app-selector` and `argocd/instance-name`. The repo's `argocd/app-name` is not documented there.
- Keep both Argo CD halves Community: mixing with Roadie is "not recommended" ([Install and configure Argo CD][argocd-ch]).
- RHDH 2.1 removed every embedded wrapper: a `./dynamic-plugins/dist` path no longer resolves. Never add one.
- A plugin that needs an environment variable fails the pod start until the variable exists ([Troubleshoot a pod startup failure][startup]). The variables come from Secrets `rhdh-secrets` and `rhdh-gitlab`.
- Workloads must carry the `backstage.io/kubernetes-id` label as well as the entity annotation, or Topology shows nothing ([Kubernetes plugin annotations][topo-annot]).
- The tabs of a new project appear only after enrollment has created its namespace and Application (`ocp-pipelines-cicd`).
- An operator upgrade does not move the digest pins, and tiers and embedded paths change between releases: re-check [Deprecated plugins][pl-deprecated] at every upgrade (`rhdh-install-ocp`).
- Template publishing to GitLab and the Kubernetes, CI and CD tabs rest on Technology Preview and Community plugins. Read the tier tables before any support statement.

## Official documentation

| Topic | Section |
|---|---|
| Install and wire | [Install with the Operator][operator], [Enable plugins added in the image][embedded], [Extensions][extensions], [Extension-based front-end plugins][pl-mounts], [Troubleshoot a pod startup failure][startup] |
| Plugin tiers | [GA][ga], [Technology Preview][tp], [Community][community], [Deprecated][pl-deprecated] |
| Argo CD | [Install and configure Argo CD][argocd-ch], [Enable the Argo CD plugin][argocd], [Use the Argo CD plugin][use-argocd] |
| Tekton | [Enable the Tekton plugin][tekton], [Use the Tekton plugin][use-tekton] |
| Topology and Kubernetes | [Kubernetes plugin annotations][topo-annot], [View OpenShift routes][topo-routes], [View Tekton PipelineRuns][topo-tekton], [Use the Topology plugin][use-topology] |
| Telemetry | [Disable telemetry with the Operator][off-op], [Set up the Adoption Insights plugin][adoption] |
| Release notes | [Known issues][known], [Removed features][removed] |

## Related skills

`rhdh-configure` (CA trust, Secret and hook), `rhdh-authentication` (plugin permissions), `rhdh-develop` (entities and skeleton annotations), `rhdh-install-ocp` (upgrades), `ocp-pipelines-cicd` (enrollment and project pipelines), `ocp-gitops-operator` (the Argo CD instance).

[operator]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/extend-con_install_with_operator
[embedded]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/extend-proc_enable_plugins_added_in_the_rhdh_container_image
[extensions]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/extend-con_browse_and_manage_available_plugins_using_the_extensions_ui
[pl-mounts]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/extend-con_configure_core_front_end_wiring_for_navigation_and_ui_components
[startup]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/troubleshoot-proc_troubleshoot_a_pod_startup_failure_after_enabling_a_plugin
[ga]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/reference-ref_ga_plugins
[tp]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/reference-ref_technology_preview_plugins
[community]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/reference-ref_community_supported_plugins
[pl-deprecated]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/extend-dynamic_plugin_reference
[argocd-ch]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/integrate-con_track_deployment_history_and_rollouts_with_argo_cd
[argocd]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/integrate-con_track_deployment_history_and_rollouts_with_argo_cd
[tekton]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/integrate-proc_enable_the_tekton_plugin
[topo-routes]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/integrate-con_visualize_kubernetes_workloads_and_pod_health_with_topology
[topo-tekton]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/integrate-con_visualize_kubernetes_workloads_and_pod_health_with_topology
[topo-annot]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/integrate-con_visualize_kubernetes_workloads_and_pod_health_with_topology
[use-argocd]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/integrate-con_track_deployment_history_and_rollouts_with_argo_cd
[use-tekton]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/integrate-proc_use_the_tekton_plugin
[use-topology]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/integrate-con_visualize_kubernetes_workloads_and_pod_health_with_topology#enable-users-to-use-the-topology-plugin
[off-op]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/observe-con_disable_telemetry_collection
[adoption]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/administer-con_set_up_the_adoption_insights_plugin
[known]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/whats_new-known_issues
[removed]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/whats_new-removed_features
