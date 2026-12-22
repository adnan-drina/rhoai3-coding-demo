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
| The CI tab (Tekton), the Argo CD Overview card and the CD tab are the plugins' own New Frontend System extensions: RHDH 2.1 removed `dynamicPlugins.frontend` (`mountPoints`, `translationResources`); overrides go under `app.extensions` in app-config | `rhdh-instance/dynamic-plugins-configmap.yaml` (no frontend block) | [Using mount points][pl-mounts], [Enable the Argo CD plugin][argocd] |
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
- Adoption Insights, which has no entry in the ConfigMap: `gitops/stages/070-advanced-app-platform/070-rhdh/README.md` ("Not deployed", "Adoption Insights"; [Adoption Insights][adoption]).
- At the linked product version (1.10), [Enable the Argo CD plugin][argocd] documents `argocd/app-selector` and `argocd/instance-name`. The repo's `argocd/app-name` is not documented there.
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
| Install and wire | [Install with the Operator][operator], [Enable plugins added in the image][embedded], [Extensions][extensions], [Using mount points][pl-mounts], [Troubleshoot a pod startup failure][startup] |
| Plugin tiers | [GA][ga], [Technology Preview][tp], [Community][community], [Deprecated][pl-deprecated] |
| Argo CD | [Install and configure Argo CD][argocd-ch], [Enable the Argo CD plugin][argocd], [Use the Argo CD plugin][use-argocd] |
| Tekton | [Enable the Tekton plugin][tekton], [Use the Tekton plugin][use-tekton] |
| Topology and Kubernetes | [Kubernetes plugin annotations][topo-annot], [View OpenShift routes][topo-routes], [View Tekton PipelineRuns][topo-tekton], [Use the Topology plugin][use-topology] |
| Telemetry | [Disable telemetry with the Operator][off-op], [Adoption Insights][adoption] |
| Release notes | [Known issues][known], [Removed features][removed] |

## Related skills

`rhdh-configure` (CA trust, Secret and hook), `rhdh-authentication` (plugin permissions), `rhdh-develop` (entities and skeleton annotations), `rhdh-install-ocp` (upgrades), `ocp-pipelines-cicd` (enrollment and project pipelines), `ocp-gitops-operator` (the Argo CD instance).

[operator]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/installing_and_viewing_plugins_in_red_hat_developer_hub/index#install-dynamic-plugins-with-the-rhdh-operator_install-dynamic-plugins-in-rhdh
[embedded]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/installing_and_viewing_plugins_in_red_hat_developer_hub/index#enable-plugins-added-in-the-rhdh-container-image_plugins-in-rhdh
[extensions]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/installing_and_viewing_plugins_in_red_hat_developer_hub/index#extensions-in-rhdh_plugins-in-rhdh
[pl-mounts]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/installing_and_viewing_plugins_in_red_hat_developer_hub/index#using-mount-points_front-end-plugin-wiring
[startup]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/installing_and_viewing_plugins_in_red_hat_developer_hub/index#troubleshoot-a-pod-startup-failure-after-enabling-a-plugin_plugins-in-rhdh
[ga]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/dynamic_plugins_reference/index#ga-plugins_dynamic-plugins-reference
[tp]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/dynamic_plugins_reference/index#technology-preview-plugins_dynamic-plugins-reference
[community]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/dynamic_plugins_reference/index#community-supported-plugins_dynamic-plugins-reference
[pl-deprecated]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/dynamic_plugins_reference/index#deprecated-plugins_dynamic-plugins-reference
[argocd-ch]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_dynamic_plugins/index#install-and-configure-argo-cd_configuring-dynamic-plugins
[argocd]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_dynamic_plugins/index#enable-the-argo-cd-plugin_install-and-configure-argo-cd
[tekton]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_dynamic_plugins/index#enable-the-tekton-plugin_configuring-dynamic-plugins
[topo-routes]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_dynamic_plugins/index#view-openshift-routes_configure-the-topology-plugin
[topo-tekton]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_dynamic_plugins/index#view-tekton-pipelineruns_configure-the-topology-plugin
[topo-annot]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_dynamic_plugins/index#add-entity-annotations-and-labels-for-the-kubernetes-plugin_manage-labels-and-annotations-for-topology-plugins
[use-argocd]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/using_dynamic_plugins_in_red_hat_developer_hub/index#use-the-argo-cd-plugin_using-dynamic-plugins-in-rhdh
[use-tekton]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/using_dynamic_plugins_in_red_hat_developer_hub/index#use-the-tekton-plugin_using-dynamic-plugins-in-rhdh
[use-topology]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/using_dynamic_plugins_in_red_hat_developer_hub/index#use-the-topology-plugin_using-dynamic-plugins-in-rhdh
[off-op]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/telemetry_data_collection_and_analysis/index#disable-telemetry-data-collection-using-the-operator_disable-telemetry-data-collection-in-rhdh
[adoption]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/adoption_insights_in_red_hat_developer_hub/index#adoption-insights-overview_adoption-insights-in-rhdh
[known]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/red_hat_developer_hub_release_notes/index#known-issues
[removed]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/red_hat_developer_hub_release_notes/index#removed-features
