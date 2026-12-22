# Red Hat Developer Hub (`070-rhdh`)

This Application installs Red Hat Developer Hub 2.1 (operator channel `fast-2.1`) as the developer portal of the platform. It publishes a software catalog and two software templates (new Quarkus application for Stage 120, migration with MTA for Stage 140; the Stage 130 application-migration template is parked) that are pinned to one reviewed platform commit in the private GitLab mirror. It signs users in through the existing Keycloak `platform` realm and shows each project's Kubernetes, Topology, Tekton and Argo CD state. Developers and the Stage 110–130 workflows start new and migration projects here.

| | |
|---|---|
| Argo CD Application | `070-rhdh` ([manifest](../../../applications/070-rhdh.yaml)) |
| Deployed by | `stages/070-advanced-app-platform/deploy.sh` → `stage-apps.sh deploy 070` (deploy-order 8, last) |
| Validated by | `stages/070-advanced-app-platform/validate.sh` (operator, portal, catalog and security checks); `validate.sh --static` (catalog renderer and template tests) |
| Sync | Automated, `prune: true`, `selfHeal: true`; `CreateNamespace`, `SkipDryRunOnMissingResource`, `RespectIgnoreDifferences`, `ClientSideApplyMigration=false`; compare-option `ServerSideDiff=true`; `ignoreDifferences` on OperatorGroup annotation `olm.providedAPIs` (OLM-owned), Secret `rhdh-secrets` `/data`, ConsoleLink `rhdh` `href`/`imageURL` |
| Depends on | `070-namespaces` (`rhdh-operator`, `rhdh`); `070-identity` (Secret `stage070-rhdh-provisioner`, a `platform`-realm client that may manage clients); `070-gitlab` (GitLab mirror of the platform repository at the synced commit, Secrets `rhdh-gitlab` and `gitlab-catalog-reader`, ConfigMap `gitlab-platform-config`, Argo CD reader token `rhdh-local-user`, from Stage 010); `070-devspaces`, `070-sonarqube` and the Coolstore enrollment in `coolstore-dev` (Routes used for links); Stage 040 (`maas-default-gateway` and `maas-gateway-internal` for migration workspaces); Stage 010 (Keycloak) |
| Used by | Developers (portal, templates, TechDocs); Stage 110–130 workflows; `070-pipelines/gitlab` enrollment (handles the GitLab issues the templates open) |

## Why

The platform needs one self-service entry point where a developer finds approved templates, documentation and the state of their project. Red Hat Developer Hub provides the catalog, the scaffolder, TechDocs and role-based access control on a supported Backstage distribution [1][2][4].

The portal is installed by its Operator and configured only through the `Backstage` custom resource, ConfigMaps and Secrets. This is the documented Operator path [1][5]. The catalog is generated at sync time from a bundle that Kustomize builds from the same checkout. The bundle name carries a content hash, so a catalog or template change is a manifest change Argo CD applies. The generator publishes only when every bundled file is byte-identical to the file in the GitLab mirror at the synced commit. Template links, skeletons and TechDocs therefore always point to one immutable revision.

Developer Hub is the last component in the deploy order. Its catalog hook needs the GitLab mirror and the scoped GitLab credentials that `070-gitlab` creates at wave 14 of its own sync. Sync waves only order resources inside one Application [8], so `stage-apps.sh deploy 070` provides the cross-component order.

## What

### `rhdh-operator/`: Operator installation

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| OperatorGroup | `rhdh-operator` | `rhdh-operator` | No target namespaces: all-namespaces mode (wave 1) |
| Subscription | `rhdh` | `rhdh-operator` | Channel `fast-2.1`, `installPlanApproval: Automatic`, `redhat-operators` (wave 2) |

The `rhdh-operator` and `rhdh` namespaces come from `070-namespaces`.

### `rhdh-instance/`: portal configuration

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| ConfigMap | `app-config-rhdh` | `rhdh` | App config: OIDC provider, RBAC, GitLab integration and discovery, Kubernetes and Argo CD plugins, file catalog location, local TechDocs, SonarQube, Dev Spaces and GitLab links in the global header's application launcher (`globalHeader.menuItems`) (wave 5) |
| ConfigMap | `dynamic-plugins-rhdh` | `rhdh` | OCI plugin references only: the OIDC sign-in provider, GitLab catalog and scaffolder modules, RBAC, Kubernetes, Topology, Community Tekton and Argo CD; Segment telemetry off. `ref://` where a 2.1 page names the plugin, otherwise `oci://...@sha256` from the 2.1 plugin tables; no frontend wiring (wave 5) |
| ConfigMap | `rhdh-rbac-policies` | `rhdh` | `rbac-policies.csv`: `ai-developer` gets `role:default/developer` (catalog read, template use, task create/read, Kubernetes read and proxy (Tekton task logs), Argo CD view; catalog entity/location create and delete denied) (wave 5) |
| Secret | `rhdh-secrets` | `rhdh` | Placeholder `data` only; the configure hook writes runtime values (wave 5, `ServerSideApply=true`) |
| ConfigMap | `catalog-runtime-rhdh` | `rhdh` | Not in Git: created on first install and patched afterwards by the catalog Job; a refused generation keeps the previous catalog |
| ServiceAccount, Secret, ClusterRole, ClusterRoleBinding | `rhdh-kubernetes-reader` (ServiceAccount, ClusterRole, ClusterRoleBinding), `rhdh-kubernetes-reader-token` | `rhdh` / cluster | Identity of the Kubernetes, Topology and Tekton plugins; read-only ClusterRole `rhdh-kubernetes-reader` (wave 5) |
| Backstage | `developer-hub` | `rhdh` | Instance (wave 18). Mounts app config, dynamic plugins, RBAC CSV, runtime catalog and `kube-root-ca.crt`; env from `rhdh-secrets` and `rhdh-gitlab`; `maxSurge: 0` rollout; `wait-for-sso` init container; `NODE_EXTRA_CA_CERTS` set to the cluster CA; `intelligent-assistant` flavour disabled |
| ConsoleLink | `rhdh` | (cluster) | Application-menu entry; `href` patched by the configure hook (wave 15) |

### `jobs/` and `catalog/`, `templates/`: catalog generation and portal setup

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| ConfigMap (generated) | `rhdh-catalog-bundle-<hash>` | `rhdh` | `catalog/all.yaml`, `generate.sh`, `render_catalog.py` and every template and skeleton file (wave 7, `PruneLast`) |
| ServiceAccount, Role, RoleBinding | `job-generate-rhdh-catalog` | `rhdh` | ConfigMap create, and get/patch/update on `catalog-runtime-rhdh` only; no pod or exec access (wave 7, standing) |
| Role, RoleBinding | `job-generate-rhdh-catalog-maas-route` | `openshift-ingress` | `get` on Gateway `maas-default-gateway` and Service `maas-gateway-internal` only (wave 7) |
| ClusterRole, ClusterRoleBinding | `job-generate-rhdh-catalog` | (cluster) | `get`/`list` Routes, `get` Applications, `get` cluster Ingress config (wave 7) |
| Job | `job-generate-rhdh-catalog` | `rhdh` | Sync hook, wave 17, `BeforeHookCreation,HookSucceeded`: verifies the bundle against the GitLab mirror, renders and creates or patches `catalog-runtime-rhdh` |
| CronJob | `refresh-rhdh-catalog` | `rhdh` | Every 5 minutes, `SKIP_IF_CURRENT=true`: converges after syncs that skip hooks; defers while `070-rhdh` has a running operation. One pod per run, one failed Job kept, missed runs skipped after a lab stop (`startingDeadlineSeconds: 60`) (wave 19) |
| ServiceAccount, Role, ClusterRole, bindings | `job-configure-rhdh`, `job-configure-rhdh-gitops-reader` | `rhdh`, `openshift-gitops`, cluster | Sync-hook RBAC (wave 18, deleted on success): read three named Secrets, patch `rhdh-secrets`, patch Deployments, read the operator-managed `rhdh-local-user` (Argo CD token), get/list Routes, get/patch ConsoleLinks |
| Job | `job-configure-rhdh` | `rhdh` | Sync hook, wave 18: creates or updates the `rhdh` OIDC client, writes `rhdh-secrets`, patches the ConsoleLink, restarts the portal when values changed |

`network-policy.yaml` adds NetworkPolicy `platform-ingress` in `rhdh`: ingress only from the same namespace, the OpenShift router and monitoring namespaces. Egress is unchanged.

Not in Git: the Deployment `backstage-developer-hub`, StatefulSet `backstage-psql-developer-hub`, the Route and the default app-config ConfigMaps (all owned by the Operator); Secrets `rhdh-gitlab`, `gitlab-catalog-reader`, `gitlab-publisher` and ConfigMap `gitlab-platform-config` (owned by the `070-gitlab` integration hub); Secret `stage070-rhdh-provisioner` (declared by `070-identity`).

## How

- **Installation.** The Subscription uses the versioned `fast-2.1` channel in the recommended `rhdh-operator` namespace with all-namespaces mode [1]. Approval is `Automatic`, so OLM installs the channel head and applies 2.1 patch updates; a move to another minor is a channel change in Git. The validator accepts any installed `rhdh-operator.v2.1.*` CSV that has Succeeded.
- **Ordering inside the Application.** Wave 5 creates config; wave 7 the bundle and generator RBAC; wave 17 the catalog Job; wave 18 the `Backstage` CR and the configure Job; wave 19 the refresh CronJob, so a failed refresh cannot gate setup.
- **Catalog generation.** `generate.sh` reads the synced revision from `070-rhdh` `status.operationState.syncResult.revision`. `render_catalog.py verify` reads every bundled file from the GitLab API with the read-only `gitlab-catalog-reader` token and refuses `FACTORY_BUNDLE_MISMATCH` when any byte differs. `render` substitutes the Dev Spaces, SonarQube, Coolstore, MaaS and GitLab values and refuses any unresolved placeholder. The result is stamped with `rhoai3.redhat.com/catalog-revision` and `catalog-bundle`. Template Locations of a previous revision are no longer emitted, so the catalog deletes them as orphans (`orphanStrategy: delete`); the generator has no database access.
- **Catalog sources.** Only the file location may introduce `Template` entities. The GitLab discovery provider reads `catalog-info.yaml` on `main` in the `rhoai-workloads` group every minute and may not ingest templates. Templates publish private repositories and open an enrollment issue; they do not call `catalog:register`. `orphanStrategy: delete` removes retired entities.
- **Authentication.** OIDC against `https://<keycloak-host>/realms/platform`, client `rhdh`, `auth.environment: production`, resolver `preferredUsernameMatchingUserEntityName` [3]. RHDH 2.1 no longer ships authentication providers statically, so `dynamic-plugins-rhdh` installs the GA OIDC provider plugin that `auth.providers.oidc` needs [24]. User entities `admin` (the environment's cluster administrator), `ai-admin` and `ai-developer` come from `catalog/all.yaml`. `admin` has no Dev Spaces workspace or GitLab persona, so enrollment refuses projects it requests; developer runs start as `ai-developer` or `ai-admin`.
- **Authorization.** RBAC is enabled with `admin` and `ai-admin` as policy administrators and a CSV policy file mounted through `extraFiles`, as documented [4]. `pluginsWithPermission` adds `kubernetes` and `argocd`. The policy rows use permission names that RHDH 2.1 keeps: its renames and the unified `use` action cover only the former `lightspeed.*` permissions, which the CSV does not use [23][4].
- **Plugins.** RHDH 2.1 has no bundled plugin wrappers, so every entry is an OCI reference [14][15]. Plugins whose `ref://` name a 2.1 page documents use it, as the migration guide prefers (Segment, RBAC, Kubernetes backend and frontend) [16][11][4][5]; the OIDC provider, the GitLab modules and Topology are `oci://quay.io/rhdh/...@sha256` references copied from the GA and Technology Preview tables, and Tekton and both Argo CD halves are the digest-pinned `ghcr.io` references of the community table [17][18][19]. Entries use `enabled`, which replaces the deprecated `disabled` [26]. On the New Frontend System the plugins' own extensions provide the CI and CD tabs and the Argo CD card; the former `mountPoints` and `translationResources` blocks are removed keys [20]. The Kubernetes plugin uses a ServiceAccount token and the cluster CA from `kube-root-ca.crt`; Tekton PipelineRuns, TaskRuns and Routes are custom resources [5].
- **Trust.** `NODE_EXTRA_CA_CERTS` adds the cluster CA to Node's trust store instead of disabling TLS checks [6].
- **Rollout.** `maxSurge: 0` through `spec.deployment.patch` lets only one backend run database migrations on a fresh database [6].
- **Start after Keycloak.** The same patch adds the `wait-for-sso` init container: the backend starts once the platform realm's discovery document answers 200 three times in a row, because the OIDC provider keeps a discovery failure from startup [6].
- **Credentials.** The configure Job exchanges the `stage070-rhdh-provisioner` client credentials for a `platform`-realm token, keeps an existing client secret and session secret or generates new ones, and writes them with the Kubernetes reader token, the Argo CD reader token and the service URLs into `rhdh-secrets` by merge patch. The Application ignores `/data` of that Secret, so syncs keep the runtime values. GitLab tokens arrive in `rhdh-gitlab` from `070-gitlab`. No value is stored in Git or in apply annotations.
- **Operations.** Day-2 notes: [Operations, Developer Hub](../../../../docs/OPERATIONS.md#stage-070--developer-hub-rhdh-component). Failure recovery: [catalog generator refusal](../../../../docs/TROUBLESHOOTING.md#rhdh-catalog-generator-refuses-factory_bundle_mismatch), [OIDC 504](../../../../docs/TROUBLESHOOTING.md#red-hat-developer-hub-oidc-sign-in-fails-with-504-gateway-timeout) and [sign-in 500 after a restart](../../../../docs/TROUBLESHOOTING.md#developer-hub-sign-in-returns-500-after-a-cluster-restart).

## Validation

`validate.sh` checks for this component:

- `rhdh stays on selected minor` (an installed `rhdh-operator.v2.1.*` CSV) and `<installed CSV> succeeded`.
- `Portal instance exists`, `Portal catalog bundle stamped`, `Portal catalog has no unresolved placeholders`, `Portal templates use private GitLab mirror`, `Developer Hub reachable`.
- `Scoped integration Secret rhdh/gitlab-publisher exists` and `rhdh/gitlab-catalog-reader exists`.
- `Stage 070 corrected security boundaries` (`stages/070-advanced-app-platform/validate.sh`): no apply annotation on `rhdh-gitlab`, `rhdh-local-user` or any Secret in `rhdh`; Developer Hub's Argo CD token equals the operator's `rhdh-local-user` token; `job-configure-rhdh` cannot read the master admin Secret; `stage070-rhdh-provisioner` can read only its `platform` client and cannot administer `sso` or `master`; `platform-ingress` is installed in `rhdh`.

`validate.sh --static` checks renders, disjoint components and script syntax. `jobs/catalog/render_catalog.test.py` (bundle coverage, hash rename, mismatch refusal, Python 3.6 compatibility, wave order) and `templates/app-migration/app-migration-template.test.py` stay beside their sources and run by hand; the former stage tests (`security-boundaries.test.py` and others) are in git history at `82092e01`.

By hand (read-only):

```bash
oc get subscription rhdh -n rhdh-operator -o jsonpath='{.status.installedCSV}{"\n"}'
oc get backstage developer-hub -n rhdh; oc get pods -n rhdh
oc get configmap catalog-runtime-rhdh -n rhdh -o jsonpath='{.metadata.annotations.rhoai3\.redhat\.com/catalog-revision}{"\n"}'
```

## Alignment with official guidance

| Topic | Official guidance | This repository | Status |
|---|---|---|---|
| Operator install | Namespace `rhdh-operator`, channel `fast` or `fast-2.1`, all-namespaces mode [1] | Namespace, channel `fast-2.1` and mode as documented, Automatic approval | Aligned |
| OpenShift version | The 2.1 install prerequisite names OpenShift Container Platform 4.19 to 5.0; the Developer Hub Life Cycle page is the authority for supported platforms [1] | The demo cluster's OpenShift version is set by the platform baseline, not by this component | Unverified (the Life Cycle page is not recorded in this repository: make no support claim for the combination without reading it) |
| Configuration | Custom app config, dynamic plugins, extra files and env through the `Backstage` CR [26] | `appConfig`, `dynamicPluginsConfigMapName`, `extraFiles`, `extraEnvs` | Aligned |
| Guest access | `auth.environment: production` disables guest login [3] | Set | Aligned |
| User provisioning | Users must exist in the catalog; the Keycloak catalog provider imports them [3] | Three static User entities in `catalog/all.yaml` | Deviation (justified: the cluster administrator and two fixed demo personas) |
| Sign-in resolver | Default `oidcSubClaimMatchingKeycloakUserId`; `preferredUsernameMatchingUserEntityName` is a documented value, but in production only the immutable-ID resolvers are recommended [3] | `preferredUsernameMatchingUserEntityName`, matching the static entity names | Deviation (justified: static demo personas named by their Keycloak username) |
| Authentication provider | Authentication providers are dynamic plugins in 2.1; each one is installed and configured under `auth.providers.<id>` [24]. The RHBK procedure uses the Keycloak provider plugin [3] | GA OIDC provider plugin (`oci://quay.io/rhdh/...`, digest-pinned) with `auth.providers.oidc` | Deviation (justified: the generic OIDC provider is a GA plugin and keeps the 1.10 configuration; the Keycloak provider is the documented RHBK path) |
| RBAC | Policy admins in `permission.rbac.admin.users`; CSV through `policies-csv-file` and `extraFiles`; list plugin IDs in `pluginsWithPermission` [4]. 2.1 renames only the former `lightspeed.*` permissions to `intelligent-assistant.*` with the `use` action [23] | As documented, CSV in Git; no `lightspeed.*` rows, so no rename applies | Aligned |
| Plugin references | Bundled wrappers (`./dynamic-plugins/dist/...`) are removed; use `ref://<plugin_name>` where possible, otherwise `oci://` from the plugin tables [14][15][16] | `ref://` for the four plugins a 2.1 page names; digest-pinned `oci://` for the rest | Aligned |
| Frontend wiring | The Old Frontend System is removed; `dynamicPlugins.frontend` keys (`mountPoints`, `translationResources`) are removed and plugin extensions are auto-discovered; overrides go under `app.extensions` [20][14] | No `dynamicPlugins.frontend` block; no `app.extensions` overrides | Aligned (the CI and CD tabs depend on the Community plugins exposing NFS extensions: unverified until Developer Hub 2.1 runs) |
| Tekton plugin | Community OCI package from `rhdh-plugin-export-overlays`, digest recommended; Kubernetes plugin with a ServiceAccount; Tekton custom resources [19][5] | Community `bs_1.54.9__4.0.5`, digest-pinned; `pipelineruns`, `taskruns` | Aligned |
| Kubernetes plugin RBAC | Read-only ClusterRole with named resources (for example `backstage-read-only` with Tekton `get`/`list`) [5] | ClusterRole `rhdh-kubernetes-reader`: the Backstage Kubernetes plugin's documented read rules plus Tekton runs and Routes [12] | Aligned |
| Argo CD plugin | Recommended: Community frontend with Community backend; mixing Community and Roadie plugins is not recommended (1.10 guidance [25]); both are in the 2.1 community table [19] | Community frontend `bs_1.54.9__3.1.3` with Community backend `bs_1.54.9__1.7.2`, both digest-pinned | Aligned |
| Custom CA | Configure trust with `NODE_EXTRA_CA_CERTS` [6] | Cluster CA through `NODE_EXTRA_CA_CERTS` | Aligned |
| Database | Operator-managed local PostgreSQL by default; external PostgreSQL for production [6]. 2.1 changes the local database image to PostgreSQL 18; an existing PostgreSQL 15 data directory needs a migration [21] | Operator-managed local PostgreSQL at the Operator default (no image pin); a fresh install starts on PostgreSQL 18 | Deviation (justified: single-cluster demo) |
| TechDocs | Local builder is not intended for production; use CI-built docs in object storage [7] | `builder: local` | Deviation (justified: one platform docs source, no docs pipeline) |
| Intelligent Assistant (Developer Lightspeed before 2.1) | Enabled by default; disable the `intelligent-assistant` flavour when no LLM is configured, which also stops the unconfigured sidecar; configuration that names `lightspeed` is ignored in 2.1 [9][14] | `flavours: [{name: intelligent-assistant, enabled: false}]` in the Backstage CR | Aligned |
| Namespace ingress | NetworkPolicy allowing the OpenShift router namespaces by `policy-group.network.openshift.io/ingress` [10] | Same, plus same-namespace and monitoring | Aligned |
| Telemetry | `analytics-provider-segment` is enabled by default; disable it with `ref://backstage-community-plugin-analytics-provider-segment` and `enabled: false` in the dynamic plugins ConfigMap [11] | Disabled | Aligned |
| Global header | Header items are built in; add launcher links under `globalHeader.menuItems` and reorder or hide built-in items under `app.extensions` [22] | Three `app-launcher` links (SonarQube, Dev Spaces, GitLab) in `globalHeader.menuItems` | Aligned |

### Not deployed

Developer Hub documents these features; this demo does not deploy them,
so they have no agent skill (the doc map routes their books with status
`not-deployed`, and the Red Hat Documentation MCP supplies product content).
Adopting one is a Stage 070 change that records the decision here and adds a
skill.

| Feature | This repository |
|---|---|
| Install on AKS, EKS, GKE, OpenShift Dedicated on Google Cloud | OpenShift Container Platform only, Operator from `redhat-operators` (`rhdh-operator/`) |
| Air-gapped install | Connected cluster; plugins are pulled from quay.io and ghcr.io at pod start, and `ref://` references resolve against the online plugin catalog. A disconnected variant would mirror every artifact and use `oci://` references [14][15] |
| Custom dynamic plugins | None built; only Red Hat and Community plugins from the 2.1 plugin tables |
| Orchestrator (serverless workflows) | Self-service is Software Templates and the scaffolder; no Orchestrator plugin, SonataFlow or OpenShift Serverless Logic |
| Adoption Insights | Not configured and not used in the demo. The plugin is preinstalled and enabled by default [13], and `dynamic-plugins-rhdh` has no entry for it, so it presumably runs with the product defaults; this was not checked on a cluster |
| Scorecards | No plugin; code quality is the SonarQube gate in each project's pipeline (`070-sonarqube/`) |
| MCP tools, OpenShift AI connector (Developer Preview) | Not enabled; models are published through MaaS (Stage 040), not as catalog entities |
| Argo CD notifications (preview book) | Argo CD state comes from the Argo CD plugins only |
| Monitoring and log levels | The Backstage CR sets no `spec.monitoring`, so no ServiceMonitor exists; the documented path is `spec.monitoring.enabled: true` with user workload monitoring on. NetworkPolicy `platform-ingress` already admits the monitoring namespaces |
| Audit logs | No collection or forwarding; read them from the `backstage-developer-hub` pod logs in `rhdh` (forwarding needs a cluster log collector, not deployed) |
| Diagnostic data (must-gather, heap dumps) | No configuration; must-gather output can contain configuration values, so review it before sharing. Repo-specific failures are in `docs/TROUBLESHOOTING.md` |

## References

1. Install the Operator, Red Hat Developer Hub 2.1. https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/install-proc_install_the_operator_for_install
2. Integrating Red Hat Developer Hub with your Git provider, chapter 2 "Integrate with GitLab", Red Hat Developer Hub 1.10 (not re-checked at 2.1). https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/integrating_red_hat_developer_hub_with_your_git_provider/index
3. Enable authentication to verify identities against enterprise directories ("Enable authentication with RHBK", guest login, sign-in resolvers), Red Hat Developer Hub 2.1. https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/secure-con_enable_authentication_to_verify_identities_against_enterprise_directories
4. Enable the RBAC plugin, Red Hat Developer Hub 2.1. https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/secure-proc_enable_and_give_access_to_the_role_based_access_control_rbac_feature, and Permission policies (catalog, scaffolder, Kubernetes, Topology, Tekton and Argo CD permissions), Red Hat Developer Hub 2.1. https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/reference-con_permission_policies
5. Monitor continuous integration pipelines with Tekton, Red Hat Developer Hub 2.1. https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/integrate-proc_enable_the_tekton_plugin, and Visualize Kubernetes workloads and pod health with Topology, Red Hat Developer Hub 2.1. https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/integrate-con_visualize_kubernetes_workloads_and_pod_health_with_topology, and Configure TLS connections to encrypt external platform traffic (`ref://backstage-plugin-kubernetes-backend`, `ref://backstage-plugin-kubernetes`), Red Hat Developer Hub 2.1. https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/configure-proc_configure_an_rhdh_instance_with_a_tls_connection_in_kubernetes
6. Configuring Red Hat Developer Hub, chapters 6, 10 "Configure trust for corporate Certificate Authority with NODE_EXTRA_CA_CERTS", 14 and 17, Red Hat Developer Hub 1.10 (not re-checked at 2.1). https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_red_hat_developer_hub/index
7. TechDocs for Red Hat Developer Hub, chapter 2 "Configure TechDocs", Red Hat Developer Hub 1.10 (not re-checked at 2.1). https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/techdocs_for_red_hat_developer_hub/index
8. Sync phases and waves, Argo CD (upstream). https://argo-cd.readthedocs.io/en/stable/user-guide/sync-waves/
9. Disable Developer Hub Intelligent Assistant by using the Operator, Red Hat Developer Hub 2.1. https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/integrate-proc_disable_by_using_the_operator
10. Network policy, 3.1.1.1 "Policy additivity" (`allow-from-router` example), OpenShift Container Platform 4.22. https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/plan-nw_networkpolicy_about
11. Disable telemetry collection, "Disable telemetry data collection using the Operator", Red Hat Developer Hub 2.1. https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/observe-con_disable_telemetry_collection
12. Kubernetes plugin configuration, "Role Based Access Control", Backstage (upstream). https://backstage.io/docs/features/kubernetes/configuration
13. Preinstalled dynamic plugins, Red Hat Developer Hub 2.1. https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/extend-con_preinstalled_dynamic_plugins
14. Migrate from RHDH 1.10 to RHDH 2.1 (breaking changes), Red Hat Developer Hub 2.1. https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/migrate-migrate_from_rhdh_1_10_to_rhdh_2_1
15. Migrate plugin references to OCI format, Red Hat Developer Hub 2.1. https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/migrate-migrate_plugin_references_to_oci_format, and Plugin wrapper to RHDH 2.1 OCI reference mapping. https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/migrate-plugin_wrapper_to_rhdh_2_1_oci_reference_mapping
16. Update permissions and configuration to match renamed services (prefer `ref://`), Red Hat Developer Hub 2.1. https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/migrate-update_permissions_and_configuration_to_match_renamed_services
17. Red Hat Generally Available (GA) plugins, Red Hat Developer Hub 2.1. https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/reference-ref_ga_plugins
18. Red Hat Technology Preview plugins, Red Hat Developer Hub 2.1. https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/reference-ref_technology_preview_plugins
19. Red Hat community supported plugins, Red Hat Developer Hub 2.1. https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/reference-ref_community_supported_plugins
20. Configuration key mapping from old to new front-end system, Red Hat Developer Hub 2.1. https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/migrate-configuration_key_mapping_from_old_to_new_front_end_system
21. Container image renames from RHEL 9 to RHEL 10, Red Hat Developer Hub 2.1. https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/migrate-container_image_renames_from_rhel_9_to_rhel_10
22. Customize your Red Hat Developer Hub global header, Red Hat Developer Hub 2.1. https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/configure-proc_customize_your_rhdh_global_header
23. Permission changes from RHDH 1.10 to 2.1, Red Hat Developer Hub 2.1. https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/migrate-ai_permissions_mapping_from_1_x_to_2_1
24. Removed features, "Authentication providers are no longer shipped statically with Red Hat Developer Hub", Red Hat Developer Hub 2.1 release notes. https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/whats_new-removed_features
25. Configuring dynamic plugins, chapter 2 "Install and configure Argo CD", Red Hat Developer Hub 1.10 (Community versus Roadie guidance, not re-checked at 2.1). https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_dynamic_plugins/index
26. Default configurations to establish a deployment foundation (Backstage CR fields, dynamic plugins configuration schema), Red Hat Developer Hub 2.1. https://docs.redhat.com/en/documentation/red_hat_developer_hub/2.1/configure-con_default_configurations_to_establish_a_deployment_foundation

Repository: [Stage 070 README](../../../../stages/070-advanced-app-platform/README.md), [Application manifest](../../../applications/070-rhdh.yaml), [stage validator](../../../../stages/070-advanced-app-platform/validate.sh).
