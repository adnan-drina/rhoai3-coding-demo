# OpenShift AI platform configuration (`010-rhoai-platform`)

This Application owns the shared OpenShift AI singletons: the DSCInitialization `default-dsci`, the
DataScienceCluster `default-dsc`, the `Auth` resource and the dashboard configuration `odh-dashboard-config`. It
declares the whole platform in one place: every DSC component and every dashboard flag the demo uses, in its final
state, the native observability stack with the MaaS usage-log pipeline and its object storage, and the group-based access. No later stage patches the DSC or the dashboard
configuration; a component whose prerequisite a later stage installs reports Ready once that stage has run (see
[How](#how)).

| | |
|---|---|
| Argo CD Application | `010-rhoai-platform` ([manifest](../../../applications/010-rhoai-platform.yaml)) |
| Deployed by | [`stages/010-openshift-ai-platform-foundation/deploy.sh`](../../../../stages/010-openshift-ai-platform-foundation/deploy.sh) (deploy-order 2) |
| Validated by | [`validate.sh`](../../../../stages/010-openshift-ai-platform-foundation/validate.sh) (DSCI and Auth Ready; DSC current with Dashboard, Workbenches and MLflow ready; DSC and dashboard configuration match Git; monitoring fields; `observabilityDashboard`; MaaS usage logs (LokiStack and collector available, storage Secret filled); dashboard route); [`stages/010-openshift-ai-platform-foundation/validate.sh`](../../../../stages/010-openshift-ai-platform-foundation/validate.sh) (metrics query and one synthetic trace round trip) |
| Sync | Automated, prune and self-heal; `CreateNamespace`, `SkipDryRunOnMissingResource`, `RespectIgnoreDifferences`; Server-Side Diff via annotation; no `ignoreDifferences`; one Kustomize patch (the cluster ingress domain) set by `deploy.sh` |
| Depends on | `010-rhoai-operator` (CRDs and controller); `010-observability-operators` (COO, OpenTelemetry, Tempo and Loki CRDs for `spec.monitoring`); `010-odf` (the object bucket class for the usage logs) |
| Used by | All later stages, whose `deploy.sh` checks the components and flags it needs: 020 (Kueue), 030 (KServe, AI Hub model registry, catalogs), 040 (AI Gateway/MaaS, OGX, Gen AI Studio), 010-mlflow (MLflow, global prompts), 050 (TrustyAI, AI pipelines, evaluation), 060 (MCP Lifecycle Operator, AgentOps); `010-access` (Auth groups) |

## Why

The RHOAI operator configures the platform through a DSCInitialization (platform-wide settings such as the
applications namespace, monitoring and the trusted CA bundle) and a DataScienceCluster (one `managementState` per
component) [1]. The DataScienceCluster, DSCInitialization and `Auth` are cluster singletons. OpenShift AI 3.5 sets
dashboard access groups in the `Auth` resource (`spec.adminGroups`, `spec.allowedGroups`), and the dashboard
`groupsConfig` field is read-only [2]. Dashboard features are switched with `spec.dashboardConfig` in
`odh-dashboard-config` [2]. The native observability stack is enabled in `DSCInitialization.spec.monitoring` [3].

These singletons change together and have one owner, so they form one Application. The operator lifecycle sits in
`010-rhoai-operator`, and project-level access sits in `010-access`.

## What

| Kind | Name | Namespace | Wave | Purpose |
|---|---|---|---|---|
| Namespace | `redhat-ods-monitoring` | (cluster) | 1 | Monitoring namespace, created before the DSCI with `openshift.io/cluster-monitoring: "true"`. The operator also labels it `opendatahub.io/generated-namespace` |
| Role, RoleBinding | `rhoai-coo-writes`; `rhoai-operator-coo-writes` | `redhat-ods-monitoring` | 2 | Grant the RHOAI service accounts (groups of `redhat-ods-applications` and `redhat-ods-operator`) the Cluster Observability Operator write verbs they need in this namespace (see How) |
| DSCInitialization | `default-dsci` | (cluster) | 2 | Applications namespace `redhat-ods-applications`; monitoring `Managed` in `redhat-ods-monitoring`, with MaaS usage logs (`usageLogs`); trusted CA bundle `Managed` |
| DataScienceCluster | `default-dsc` | (cluster) | 3 | Every component in the state the demo uses (see How) |
| Auth | `auth` | (cluster) | 4 | `adminGroups: [rhods-admins]`, `allowedGroups: [rhods-admins, rhoai-developers]` |
| OdhDashboardConfig | `odh-dashboard-config` | `redhat-ods-applications` | 4 | Every dashboard flag the demo uses, the global prompt namespace and the Gen AI Studio custom-endpoint domain (see How) |
| Config (`imageregistry.operator.openshift.io`) | `cluster` | (cluster) | 0 | Partial manifest: `spec.defaultRoute: true` only, `Prune=false,Delete=false`; exposes the internal registry route that Stage 050 OCI export uses |

`usage-logs-storage/`: object storage for the MaaS usage-log LokiStack (see How):

| Kind | Name | Namespace | Wave | Purpose |
|---|---|---|---|---|
| ObjectBucketClaim | `rhoai-usage-logs` | `redhat-ods-monitoring` | 1 | Bucket `rhoai-usage-logs` on `openshift-storage.noobaa.io`; `Prune=false,Delete=false` keeps the usage record |
| Secret | `rhoai-usage-logs-s3` | `redhat-ods-monitoring` | 1 | Skeleton named by `usageLogs.storage.secretName`; server-side applied, `Prune=false,Delete=false`; Git holds no data |
| ServiceAccount, Role, RoleBinding | `rhoai-usage-logs-s3` | `redhat-ods-monitoring` | 1 | The hook reads the claim's generated ConfigMap and Secret and patches only `rhoai-usage-logs-s3` |
| Role, RoleBinding | `rhoai-usage-logs-s3-route-reader` | `openshift-storage` | 1 | `get` on Route `s3` only |
| Job (Sync hook) | `rhoai-usage-logs-s3` | `redhat-ods-monitoring` | 5 | Writes `access_key_id`, `access_key_secret`, `bucketnames`, `endpoint` and `forcepathstyle` into the Secret |

The kustomization adds `SkipDryRunOnMissingResource=true` to every object. The only hook is the usage-log storage Job.

Not in Git (generated by the RHOAI operator from these CRs): the `redhat-ods-applications` and `rhods-notebooks`
namespaces, the per-component CRs (`*.components.platform.opendatahub.io`), the `Monitoring` service
`default-monitoring`, the `MonitoringStack`, `ThanosQuerier`, `TempoMonolithic` `data-science-tempomonolithic`,
`OpenTelemetryCollector` `data-science-collector`, the usage-log `LokiStack` and collector and the `PersesDatasource` objects in `redhat-ods-monitoring`. The
operator also creates the `rhods-admins` Group from the `Auth` CR. Its membership is set by `stages/010-openshift-ai-platform-foundation/deploy.sh`, not Git.

## How

**DSCInitialization.**
`default-dsci` exists in Git because the operator's automatic creation is disabled (`DISABLE_DSC_CONFIG=true` in
[`010-rhoai-operator`](../010-rhoai-operator/README.md)). The monitoring block follows the documented example field by
field [3]:

| Field | Value | Documented meaning [3] |
|---|---|---|
| `monitoring.managementState` | `Managed` | Enables and manages the observability stack |
| `monitoring.namespace` | `redhat-ods-monitoring` | Namespace for the monitoring components (documented example value) |
| `metrics.replicas` | `1` | Number of Prometheus instances. One replica is enough for a demo |
| `metrics.storage.size` / `retention` | `5Gi` / `90d` | Prometheus storage size and retention, as in the example |
| `traces.sampleRatio` | `'0.1'` | Samples 10 % of traces |
| `traces.storage.backend` / `retention` | `pv` / `2160h0m0s` | PV-backed Tempo; 90-day retention |
| `alerting` | `{}` | Default Alertmanager settings |
| `usageLogs.storage` | `type: s3`, `secretName: rhoai-usage-logs-s3`, `credentialMode: static` | MaaS usage logs for the Loki-based Usage and My Usage dashboards [10]; `size` (1x.extra-small) and `storageClassName` (gp3-csi, the cluster default) stay at the CRD defaults |

The documentation lists the Cluster Observability Operator, Tempo Operator and Red Hat build of OpenTelemetry as
prerequisites [3]. This component therefore depends on `010-observability-operators`. Both are applied in one batch,
so the order comes from Argo CD retry and from the RHOAI operator's own reconcile loop.

**DataScienceCluster.**
The DSC uses `datasciencecluster.opendatahub.io/v3`, the API version OpenShift AI 3.6 stores, and follows the Red Hat
GitOps reference chart [6]. It declares every component in the state the demo uses:

| Component | State | Used by |
|---|---|---|
| `dashboard` | `standard` Managed, `maasPortal` Removed | All stages |
| `workbenches` | Managed, `workbenchNamespace: rhods-notebooks` [1], `workbenchesV2` Removed | Notebook work in a project |
| `kueue` | `Unmanaged`, `autoCreateQueues: false` | Stage 020: the Red Hat build of Kueue Operator owns Kueue, and the demo declares its queues in Git |
| `kserve` | Managed, `nim` and `modelExpress` Removed | Stage 030 model serving |
| `aiHub` | Managed, `instancesNamespace: rhoai-model-registries` | Stage 030 model registry `demo-registry`; in v3 it takes the place of the v2 `modelregistry` component |
| `mlflowoperator` | Managed | `010-mlflow` |
| `aigateway` | Managed, `modelsAsAService` Managed, `batchGateway` Removed | Stage 040 Models-as-a-Service |
| `ogx` | Managed | Stage 040 Gen AI Studio playground |
| `trustyai`, `aipipelines` | Managed | Stage 050 evaluation and AI pipelines |
| `mcplifecycleoperator` | Managed | Stage 060 MCP Catalog and the MCP servers |
| `ray`, `trainer`, `sparkoperator`, `data.featureStore`, `databaseservice` | Removed | Not used by the demo |

A component needs its prerequisite operator before it reports Ready: Kueue needs the operator from Stage 020, and the
AI gateway needs Connectivity Link, Service Mesh and Leader Worker Set from Stage 040. The overall DSC `Ready`
condition is therefore `True` only after Stage 040. Stage 010 checks the conditions of its own components instead
(`DashboardReady`, `WorkbenchesReady`, `MLflowOperatorReady`), and Stage 040 checks the overall condition.

Workbenches are for notebook and data work in a project such as `demo-sandbox`; users create them in the dashboard and
Git declares none. The basic workbench, which runs in `rhods-notebooks`, is in no stage flow: no stage script, check or
exercise uses it.

**One declaration.**
Git holds the final state of the DSC and of `odh-dashboard-config`. No hook Job patches them, and the Application
ignores none of their fields, so Argo CD self-heal reverts a live edit. A later stage reads what it needs: its
`deploy.sh` stops when the DSC or the dashboard configuration does not declare its component or flag, for example
Stage 030 when KServe or AI Hub is not `Managed`. `scripts/stage-apps.sh check-delegations` (run by
`scripts/validate-stage-flow.sh`) fails when a hook Job patches either object or when `010-rhoai-platform` ignores one
of their fields.

Rules for changes:

- To change a component or a flag, change it in this folder. Never edit the live DSC by hand.
- Setting a component to `Removed` uninstalls it at the next sync. Remove the stage that uses it first.

**Auth.**
`rhods-admins` is the admin group. `rhoai-developers` (created by `010-access`) is the second user group. Together
they replace the default access for every authenticated user (`system:authenticated`) [4]. The admin and user groups
must exist in OpenShift [4]. `rhods-admins` is created by the operator, and `rhoai-developers` by `010-access`.

**OdhDashboardConfig.**
Every flag the demo uses is written in its final state, grouped by the stage that uses it:

| Stage | Flags |
|---|---|
| 010 | `disableKueue: false`, `observabilityDashboard`, `disableTracking: false`; `globalProjectPrompts` for the curated prompts in `010-mlflow` |
| 030 | `disableModelCatalog: false`, `disableModelRegistry: false`, `agentsCatalog`, `toolCalling`, `mcpCatalog`, `mcpRegistry` |
| 040 | `modelAsService`, `vLLMDeploymentOnMaaS`, `llmdTemplates`, `genAiStudio`, `genAiTracing`, `guardrails`, `agentConfigManagement`, `promptManagement`, `aiAssetCustomEndpoints` |
| 050 | `disableLMEval: false` (the Evaluations view) |
| 060 | `agentOps` |

The RHOAI 3.6 schema has no `connectionTest` field and rejects a change to the deprecated `externalModels`, `mlflow`,
`disableFineTuning`, `disableHardwareProfiles`, `disableAcceleratorProfiles` and `maasAuthPolicies` flags, so Git sets none
of them. A flag without a value in this table is `true`. `autorag` and `automl` are `false`: both features are outside the demo
scope. Values that differ from the documented RHOAI 3.6 defaults [2], with the support level the reference gives:

| Field | Value | Default [2] | Support level [2] | Used by |
|---|---|---|---|---|
| `autorag`, `automl` | `false` | `true` | GA | Hidden: outside the demo scope |
| `disableKueue` | `false` | `true` | Developer Preview | Stage 020 Kueue hardware profiles and queues |
| `globalProjectPrompts` | `true` | `false` | Technology Preview | `010-mlflow` curated prompts |
| `agentsCatalog` | `true` | `false` | Developer Preview | Stage 030 Agent Catalog |
| `toolCalling`, `mcpCatalog`, `mcpRegistry` | `true` | `false` | Technology Preview | Stage 030 catalogs |
| `vLLMDeploymentOnMaaS`, `llmdTemplates` | `true` | `false` | Technology Preview | Stage 040 model deployment options |
| `genAiTracing`, `guardrails`, `aiAssetCustomEndpoints` | `true` | `false` | Technology Preview | Stage 040 playground |
| `agentConfigManagement` | `true` | `false` | Developer Preview | Stage 040 saved playground agents |
| `disableLMEval` | `false` | `true` | GA | Stage 050 Evaluations view |
| `agentOps` | `true` | `false` | Developer Preview | Stage 060 Agent Ops view |

`modelAsService` and `promptManagement` (both Technology Preview) and `genAiStudio` default to `true` on 3.6; Git sets
them anyway so a stage's dependency is visible. `spec.globalMLflowNamespaces` is Technology Preview as well. The flag
reference gives `observabilityDashboard` no label, while the observability guide calls the dashboard Technology Preview.

`observabilityDashboard` and `disableTracking` keep their defaults (`true`, `false`). Writing them down makes the
intent visible and lets `validate.sh` check `observabilityDashboard`.

`spec.globalMLflowNamespaces` is `[ai-curated-prompts]`, the namespace `010-mlflow` creates for the curated prompts.
`spec.genAiStudioConfig.aiAssetCustomEndpoints` sets `externalProviders: false`, so third-party external providers stay
off, and lists the cluster ingress domain in `clusterDomains`: the MaaS gateway hostnames live under that domain, so the
playground treats them as internal.

**Credentials.** None. `trustedCABundle.customCABundle` is empty.

**Cluster-specific values.** One: the ingress domain in `genAiStudioConfig.aiAssetCustomEndpoints.clusterDomains`. Git
holds the placeholder `apps.placeholder.example.com`. `stages/010-openshift-ai-platform-foundation/deploy.sh` reads
`ingresses.config.openshift.io/cluster` and passes the domain to the Application as a Kustomize patch
(`scripts/stage-apps.sh deploy 010 --kustomize-patches`), so Git stays cluster-neutral.

**MaaS usage logs.** OpenShift AI 3.6 reads MaaS usage for the **Usage** and **My Usage** dashboards and their CSV
export from logs in Loki; this is generally available and replaces the metrics-based dashboard [10][11]. The documented
steps are: install the Loki Operator (`010-observability-operators`), put an S3 credentials Secret in the monitoring
namespace and name it in `spec.monitoring.usageLogs.storage` [10]. RHOAI then creates the LokiStack and its own
usage-log collector; no ClusterLogForwarder is needed. The bucket is an ODF claim, and the Sync hook writes its keys
in the format of the Logging 6.7 ODF procedure [12]. The endpoint is the ODF S3 Route
(`https://s3-openshift-storage.<ingress domain>`), not the in-cluster service: the LokiStack that RHOAI generates sets
no storage CA, and the DSCI has no field for one, so Loki could not verify the service-CA certificate of the internal
endpoint. The Route serves the cluster's ingress certificate, which is publicly trusted on the demo clusters; with a
self-signed ingress certificate Loki cannot write and usage logs are dropped (`BACKLOG.md`). The hook follows
`010-sandbox-storage`: it checks the claim owns the generated inputs and that the target Secret is this component's,
and sends the keys on stdin. The user is captured in the logs by `040-maas-platform` (`telemetry.logs.captureUser`).

**Monitoring writes under Cluster Observability Operator 1.5.7.** COO 1.5.7 adds the ValidatingAdmissionPolicy
`authorize-cr-writes.observability.openshift.io`: a create, update or delete of a COO resource (MonitoringStack,
ServiceMonitor, Perses, PersesDashboard, PersesDatasource and others) is admitted only when the writer also holds that
verb on the same resource in the virtual API group `authorization.observability.openshift.io`, in the object's
namespace [8]. RHOAI 3.6.0 predates the policy and grants this to none of its controllers. On the fresh cluster four of
them were refused in `redhat-ods-monitoring`: `odh-observability` and the pipelines operator (ServiceMonitors), the
KServe module controller and the MaaS controller (PersesDashboards). The upstream fix gives the operator one Role with
these verbs [9]. Until an RHOAI release ships it, the Role `rhoai-coo-writes` does the same in `redhat-ods-monitoring`
only, bound to the groups `system:serviceaccounts:redhat-ods-applications` and `system:serviceaccounts:redhat-ods-operator`
[7]. Groups, not named accounts, because 3.6 spreads these writes over module controllers that a release can add or
rename. It grants `create`, `update` and `delete` on `monitoringstacks`, `servicemonitors`, `perses`, `persesdashboards`
and `persesdatasources`; `servicemonitors/crossnamespace`, because the pipelines ServiceMonitor selects
`redhat-ods-applications`; and `create` and `update` on `servicemonitors/bearertokenfile`, because the collector and
pipelines ServiceMonitors read `bearerTokenFile`. The MonitoringStack sets no `namespaceSelector`, so neither
`monitoringstacks/crossnamespace` nor `monitoringstacks/clusterrolebindings` is granted. This is a workaround recorded in
`BACKLOG.md`: remove it when RHOAI grants the permission itself.

## Validation

`validate.sh` checks the following:

- DSCI phase and Ready condition.
- The DSCI monitoring fields (`Managed`, namespace, replicas `1`, size `5Gi`, backend `pv`, ratio `0.1`).
- `observabilityDashboard: true`.
- MaaS usage logs: `usageLogs.storage.secretName` is `rhoai-usage-logs-s3`, the DSCI reports
  `UsageLogsCollectorAvailable` True, the LokiStack `data-science-usage-logs-lokistack` is Ready, and the Secret has the
  five Loki keys (presence only). DSCI `LokiStackAvailable` is not checked: it tracks the cluster-logs feature, which the
  demo does not enable, and reads False with reason `LokiNotRequired`.
- The DSC status is current, with `DashboardReady`, `WorkbenchesReady` and `MLflowOperatorReady` True. The overall
  DSC `Ready` condition is a Stage 040 check (see How).
- The `Auth` CR is Ready at the current generation.
- The DSC and the dashboard configuration match Git: the live Application ignores none of their fields and both are
  `Synced`.
- The `rhods-dashboard` route answers.

`stages/010-openshift-ai-platform-foundation/validate.sh` runs authenticated probes as an administrator:

- It requires exactly one Ready `Monitoring` resource.
- It queries recent `up` samples through the namespace Prometheus proxy.
- It checks that the collector service account may write the Tempo tenant (SubjectAccessReview).
- It sends one OTLP span and reads it back from Tempo by its ID.

Check by hand:

```bash
oc get dsci default-dsci -o jsonpath='{.status.phase}{"\n"}'
oc get dsc default-dsc -o jsonpath='{range .status.conditions[*]}{.type}={.status}{"\n"}{end}'
oc get obc rhoai-usage-logs -n redhat-ods-monitoring; oc get lokistack -n redhat-ods-monitoring
scripts/stage-apps.sh check-delegations
```

## Alignment with official guidance

| Topic | Official guidance (link) | This repository | Status |
|---|---|---|---|
| DSC API and components | `managementState` Managed/Removed per component [1]; the Red Hat GitOps reference chart declares the DSC at `datasciencecluster.opendatahub.io/v3` with every component [6] | v3; every component declared in its final state | Aligned |
| Workbench namespace | `workbenchNamespace` sets a custom namespace [1] | `rhods-notebooks` | Aligned |
| Observability prerequisites | COO, Tempo and OpenTelemetry operators installed first [3] | Installed by `010-observability-operators`; same batch, ordered by Argo CD retry | Aligned |
| `spec.monitoring` fields | Example values: `5Gi`, `90d`, `replicas: 1`, `pv`, `'0.1'`, `2160h` [3] | Same values | Aligned |
| MaaS usage logs | Loki Operator, an S3 Secret in the monitoring namespace and `spec.monitoring.usageLogs.storage` [10]; generally available in 3.6 [11]; ODF Secret keys for LokiStack [12] | Same; ODF bucket, Secret filled by a hook, endpoint on the ODF S3 Route because the generated LokiStack has no CA setting | Aligned (the Route endpoint needs a publicly trusted ingress certificate) |
| Observability dashboard | Available automatically once metrics are enabled [3]; `observabilityDashboard` default `true` [2] | `true`, written down | Aligned |
| Access groups | Select admin and user groups; groups must exist; `system:authenticated` allows all users [4]; groups set in the `Auth` resource [2] | `Auth` from Git with explicit groups | Aligned |
| Usage data collection | The options table says `disableTracking: true` hides the Settings section and disables tracking [2]. "Hide the usage data collection section in the dashboard UI" describes the same flag as hiding the section only, and "Disable usage data collection by using the CLI" is a separate procedure on the ConfigMap `odh-segment-key-config` [5] | `disableTracking: false`, the default: the section stays visible and collection stays at the product default. Git holds no `odh-segment-key-config` | Aligned. The two sections disagree on what `true` does: to stop the collection, add the change from the CLI procedure [5] as a Stage 010 manifest and record it here, not the flag alone |
| Dashboard options | Documented options and defaults [2] | 16 non-default values (table above): 4 Developer Preview, 10 Technology Preview flags turned on | Deviation (justified: each flag shows a demo feature; preview levels are labelled) |
| Ownership of shared CRs | The reference chart declares the DSC once, with every component [6] | One manifest per singleton; no hook Job patches them and no `ignoreDifferences`, checked by `scripts/stage-apps.sh check-delegations` | Aligned |
| COO 1.5.7 write authorization | Bind trusted writers to the COO editor ClusterRoles (COO 1.5 advisory; applied to the RHOAI operator in [7]) | Five RoleBindings and one Role in `redhat-ods-monitoring` | Workaround (`BACKLOG.md`) |

## References

1. Install and manage Red Hat OpenShift AI components by using the CLI. Red Hat OpenShift AI 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/install-installing_openshift_ai_components_using_cli#installing-openshift-ai-components-by-using-cli
2. Dashboard configuration options. Red Hat OpenShift AI 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/configure-dashboard_configuration_reference
3. Manage platform observability (Enable the observability stack; Enable the observability dashboards). Red Hat OpenShift AI 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/observe-manage_platform_observability
4. Set up user access and identity (Select admin and user groups). Red Hat OpenShift AI 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/configure-set_up_user_access_and_identity
5. Manage the collection of usage data (Disable usage data collection by using the CLI; Hide the usage data collection section in the dashboard UI). Red Hat OpenShift AI 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/observe-managing_collection_of_usage_data#managing-collection-of-usage-data
6. rhai-on-openshift-chart, branch `rhoai-3.6` (Red Hat GitOps reference). red-hat-data-services/odh-gitops. https://github.com/red-hat-data-services/odh-gitops/tree/rhoai-3.6/charts/rhai-on-openshift-chart
7. Let the RHOAI operator write its own Perses dashboards, pull request 35 (Red Hat demo platform GitOps). rhpds/openclaw-on-openshift-gitops. https://github.com/rhpds/openclaw-on-openshift-gitops/pull/35
8. Cluster Observability Operator 1.5.7 release notes. Red Hat OpenShift Cluster Observability Operator 1-latest. https://docs.redhat.com/en/documentation/red_hat_openshift_cluster_observability_operator/1-latest/whats_new-cluster_observability_operator_release_notes
9. Grant the operator the COO write authorization, pull request 248. opendatahub-io/odh-observability. https://github.com/opendatahub-io/odh-observability/pull/248
10. Monitor Models-as-a-Service usage with Loki-based showback dashboards, "Configure the usage logs pipeline for Models-as-a-Service showback". Red Hat OpenShift AI 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/configure-maas_observability#configure-loki-pipeline-maas
11. Red Hat OpenShift AI 3.6 release notes ("Loki-based showback for Models-as-a-Service is now generally available"). https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/whats_new-red_hat_openshift_ai_3_6_release_notes
12. Preparing object storage for LokiStack, "Configure OpenShift Data Foundation storage for LokiStack". Red Hat OpenShift Logging 6.7. https://docs.redhat.com/en/documentation/red_hat_openshift_logging/6.7/install-prepare_object_storage_for_lokistack
