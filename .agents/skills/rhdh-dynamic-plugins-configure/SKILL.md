---
name: rhdh-dynamic-plugins-configure
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: rhdh
  docs-version: "1.10"
  skill-group: "Developer Hub"
description: >
  Use when changing or reviewing how this demo configures Developer Hub
  plugins: the Kubernetes, Topology, Tekton and Argo CD plugins in
  dynamic-plugins-rhdh and app-config-rhdh, the entity annotations the
  catalog and templates set (backstage.io/kubernetes-id, janus-idp.io/tekton,
  argocd/app-name), the rhdh-kubernetes-reader identity, the cluster CA, and
  an empty or failing Topology, Kubernetes, CI (Tekton) or Argo CD tab on the
  coolstore-inventory-service entity or a template-created project ("Problem
  retrieving Kubernetes objects"). Do NOT use for installing, packaging or
  support tiers of plugins (use rhdh-dynamic-plugins-install), or
  authentication and RBAC (use rhdh-authentication, rhdh-authorization).
---

# RHDH dynamic plugin configuration

Thin skill: repo decisions, empty-tab diagnosis and pitfalls here; product
configuration and plugin usage in the linked Developer Hub 1.10 sections. Detailed record:
`gitops/stages/070-advanced-app-platform/070-rhdh/README.md` ("Plugins", "Trust").

## When to use

- A change touches `070-rhdh/rhdh-instance/dynamic-plugins-configmap.yaml`,
  the `kubernetes:` or `argocd:` blocks of `app-config-configmap.yaml`, or
  `kubernetes-reader.yaml`.
- An entity's Topology, Kubernetes, CI or Argo CD tab is empty or shows an
  error, or a presenter shows a project's delivery state (Stage 070 and the
  Stage 110–140 workflows).
- A template skeleton's `catalog-info.yaml` annotations change.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| Kubernetes plugin: one `config` cluster `local-cluster`, `authProvider: serviceAccount`, token from `rhdh-secrets`, `caFile` from the mounted `kube-root-ca.crt` | `gitops/stages/070-advanced-app-platform/070-rhdh/rhdh-instance/app-config-configmap.yaml` | [Kubernetes plugin annotations][topo-annot] |
| Plugin identity `rhdh-kubernetes-reader` bound to its own read-only ClusterRole `rhdh-kubernetes-reader` (the Kubernetes plugin's documented read rules plus Tekton runs and Routes; it replaced `view`) | `070-rhdh/rhdh-instance/kubernetes-reader.yaml` | [Enable the Tekton plugin][tekton] |
| `customResources`: Tekton `pipelineruns`, `taskruns` (`tekton.dev/v1`) and OpenShift `routes` | `app-config-configmap.yaml` | [View OpenShift routes][topo-routes], [View Tekton PipelineRuns][topo-tekton] |
| Tekton frontend mounted at `entity.page.ci/cards` (`TektonCI`, guarded by `isTektonCIAvailable`) | `070-rhdh/rhdh-instance/dynamic-plugins-configmap.yaml` | [Enable the Tekton plugin][tekton] |
| Argo CD: Community frontend with the Community backend, as the guide recommends, one `config` instance `main` with a reader token | `dynamic-plugins-configmap.yaml`, `app-config-configmap.yaml` | [Enable the Argo CD plugin][argocd] |
| Entities link to cluster objects with `backstage.io/kubernetes-id`, `janus-idp.io/tekton` and `argocd/app-name`: the reference entity `component:default/coolstore-inventory-service` (`argocd/app-name: project-coolstore-inventory-service`) and every template-created project (Argo CD app `project-<name>`, created by the enrollment coordinator) | `070-rhdh/catalog/all.yaml`, `070-rhdh/templates/*/skeleton/catalog-info.yaml` | [Enable the Tekton plugin][tekton], [Kubernetes plugin annotations][topo-annot] |
| Plugins in use: Topology, Kubernetes, Tekton (CI tab), Argo CD; no Keycloak, JFrog, Nexus or Ansible plugins | `dynamic-plugins-configmap.yaml` | [Use Topology][use-topology], [Use Tekton][use-tekton], [Use Argo CD][use-argocd] |
| `kubernetes` and `argocd` listed in `permission.rbac.pluginsWithPermission`; developers get `kubernetes.clusters.read`, `kubernetes.resources.read`, `kubernetes.proxy` and `argocd.view.read` | `app-config-configmap.yaml`, `070-rhdh/rhdh-instance/rbac-policy.yaml` | see `rhdh-authorization` |
| Argo CD reader token and Kubernetes token are written into `rhdh-secrets` by the configure hook, never in Git | `070-rhdh/jobs/configure-rhdh.yaml` | — (repo pattern) |

## Procedure

1. Change plugin config only in the two ConfigMaps above; keep the Tekton and
   Argo CD packages as digest-pinned OCI references (`rhdh-dynamic-plugins-install`).
2. Static checks: `./stages/070-advanced-app-platform/validate.sh --static`
   (the former offline tests `stage070-upgrade.test.py` and
   `security-boundaries.test.py` are in git history at `82092e01`).
3. After the OpenShift safety guard in `AGENTS.md`, sync `070-rhdh` through
   `./stages/070-advanced-app-platform/deploy.sh` and run `validate.sh`.
4. Read-only checks:

   ```bash
   oc auth can-i list pods --as=system:serviceaccount:rhdh:rhdh-kubernetes-reader -A
   oc get configmap dynamic-plugins-rhdh -n rhdh -o jsonpath='{.data.dynamic-plugins\.yaml}'
   oc logs deployment/backstage-developer-hub -n rhdh -c backstage-backend --tail=200 | grep -i -E 'kubernetes|argocd|tekton'
   ```

5. An empty tab for one entity: sign in as `ai-developer` or `ai-admin`
   (Keycloak `platform` realm) and check the objects behind it; the tabs need
   the project's namespace, PipelineRuns and the `project-<name>` Argo CD
   Application:

   ```bash
   oc get deployment,pipelinerun -n <project>-dev -l backstage.io/kubernetes-id=<name>
   oc get application project-<name> -n openshift-gitops
   ```

   Platform-side checks are in `./stages/070-advanced-app-platform/validate.sh`
   ("Coolstore pipeline installed", "Runtime is reconciled from delivery Git").

Done when the tabs render for `ai-developer` and `validate.sh` passes.

## Pitfalls

- `caFile` alone does not work: RHDH's `global-agent` drops the plugin's
  agent, so the cluster CA must be trusted through `NODE_EXTRA_CA_CERTS`
  (`backstage.yaml`). Never use `NODE_TLS_REJECT_UNAUTHORIZED=0`; see
  `docs/TROUBLESHOOTING.md#developer-hub-topologycikubernetes-tabs-show-problem-retrieving-kubernetes-objects`.
- The Operator disables ServiceAccount token automount, so
  `/var/run/secrets/...` does not exist in the pod; the CA comes from the
  `kube-root-ca.crt` ConfigMap through `extraFiles`.
- The 1.10 Argo CD section documents `argocd/app-selector` and
  `argocd/instance-name`; the repo's `argocd/app-name` is not in that
  section (unverified against 1.10).
- Mixing Community and Roadie Argo CD plugins is "not recommended"
  ([Install and configure Argo CD][argocd-ch]); keep both halves Community.
- Workloads must carry the `backstage.io/kubernetes-id` label as well as the
  entity annotation, or Topology shows nothing ([Kubernetes plugin annotations][topo-annot]).
- Tabs for a new project appear only after the enrollment coordinator has
  created the namespace and Application (`ocp-pipelines-cicd`).
- The Coolstore entity disappears when the runtime catalog is stale or
  refused: `docs/TROUBLESHOOTING.md#red-hat-developer-hub-catalog-does-not-load-coolstore`
  and `docs/TROUBLESHOOTING.md#rhdh-catalog-generator-refuses-factory_bundle_mismatch`.
- Operator defaults and hook-patched fields can make `070-rhdh` OutOfSync while
  healthy: `docs/TROUBLESHOOTING.md#red-hat-developer-hub-is-healthy-but-stage-070-is-outofsync`.

## Official documentation (Developer Hub 1.10)

| Topic | Section |
|---|---|
| Argo CD plugin | [Install and configure Argo CD][argocd-ch], [Enable the Argo CD plugin][argocd] |
| Tekton plugin | [Enable the Tekton plugin][tekton] |
| Topology plugin | [Install the Topology plugin][topo], [Configure][topo-config], [Labels and annotations][topo-labels] |
| Using the tabs | [Use Argo CD][use-argocd], [Use Tekton][use-tekton], [Use Topology][use-topology], [Enable users to use Topology][topology-users] |
| Bulk Import, Kubernetes custom actions (not used) | [Bulk importing][bulk], [Kubernetes custom actions][k8s-actions] |
| Core backend service overrides (not used) | [Override core backend service configuration][override] |

## Related skills

`rhdh-dynamic-plugins-install`, `rhdh-configure`, `rhdh-authorization`,
`rhdh-develop`, `rhdh-getting-started-navigate`, `ocp-gitops-operator`,
`ocp-pipelines-cicd`.

[argocd-ch]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_dynamic_plugins/index#install-and-configure-argo-cd_configuring-dynamic-plugins
[argocd]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_dynamic_plugins/index#enable-the-argo-cd-plugin_install-and-configure-argo-cd
[tekton]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_dynamic_plugins/index#enable-the-tekton-plugin_configuring-dynamic-plugins
[topo]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_dynamic_plugins/index#install-the-topology-plugin_configuring-dynamic-plugins
[topo-config]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_dynamic_plugins/index#configure-the-topology-plugin_install-the-topology-plugin
[topo-routes]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_dynamic_plugins/index#view-openshift-routes_configure-the-topology-plugin
[topo-tekton]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_dynamic_plugins/index#view-tekton-pipelineruns_configure-the-topology-plugin
[topo-labels]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_dynamic_plugins/index#manage-labels-and-annotations-for-topology-plugins_install-the-topology-plugin
[topo-annot]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_dynamic_plugins/index#add-entity-annotations-and-labels-for-the-kubernetes-plugin_manage-labels-and-annotations-for-topology-plugins
[bulk]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_dynamic_plugins/index#bulk-importing-in-rhdh_install-the-topology-plugin
[k8s-actions]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_dynamic_plugins/index#kubernetes-custom-actions-in-rhdh_install-the-topology-plugin
[override]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_dynamic_plugins/index#override-core-backend-service-configuration_install-the-topology-plugin
[use-argocd]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/using_dynamic_plugins_in_red_hat_developer_hub/index#use-the-argo-cd-plugin_using-dynamic-plugins-in-rhdh
[use-tekton]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/using_dynamic_plugins_in_red_hat_developer_hub/index#use-the-tekton-plugin_using-dynamic-plugins-in-rhdh
[use-topology]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/using_dynamic_plugins_in_red_hat_developer_hub/index#use-the-topology-plugin_using-dynamic-plugins-in-rhdh
[topology-users]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/using_dynamic_plugins_in_red_hat_developer_hub/index#enable-users-to-use-the-topology-plugin_use-the-topology-plugin
