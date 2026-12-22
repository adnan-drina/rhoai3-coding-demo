# MaaS platform enablement (`040-maas-platform`)

This Application completes Models-as-a-Service (MaaS) in OpenShift AI on the AIGateway, MaaS and OGX (GenAI Studio) components and dashboard features that Stage 010 declares. It owns the `models-as-a-service` tenant namespace, declares the tenant settings the demo needs (API translation for the Anthropic model, usage telemetry with the user in the usage logs) and keeps the legacy metrics dashboard off, and grants `rhods-admins` administration of the tenant namespace. Platform administrators and every later MaaS consumer (models, access policies, GenAI Studio, Stage 050 and 070) depend on it.

| | |
|---|---|
| Argo CD Application | `040-maas-platform` ([manifest](../../../applications/040-maas-platform.yaml)) |
| Deployed by | `stages/040-governed-models-as-a-service/deploy.sh` (deploy-order 4) |
| Validated by | `stages/040-governed-models-as-a-service/validate.sh` ("AIGateway, OGX and KServe Managed and Ready; MaaS enabled; dashboard feature flags on"; "MaaS tenant on Praxis with API translation and usage-log telemetry; Loki usage dashboards present"); the `deploy.sh` preflight (the Stage 010 declarations) |
| Sync | Automated, `prune: true`, `selfHeal: true`; `CreateNamespace`, `SkipDryRunOnMissingResource`, `RespectIgnoreDifferences`; compare-option `ServerSideDiff=true`; no `ignoreDifferences`. The two tenant objects carry `ServerSideApply=true` as a per-resource sync option |
| Depends on | `010-rhoai-platform` (DataScienceCluster `default-dsc` and `odh-dashboard-config`, with `aigateway`, `modelsAsAService` and `ogx` `Managed` and the MaaS and Gen AI Studio dashboard flags `true`); `040-gateway-governance` (Gateway and Kuadrant) |
| Used by | `040-local-models`, `040-external-models` (the Anthropic model needs API translation), `040-model-access`, `040-genai-studio`, `040-showback-demo` (MLflow workspace `models-as-a-service`); Stage 050 and 070 MaaS consumers; platform administrators (Observability page) |

## Why

The MaaS guide enables MaaS through the DataScienceCluster: `spec.components.aigateway.managementState: Managed` and `spec.components.aigateway.modelsAsAService.managementState: Managed`. In 3.5 this replaces the deprecated `kserve.modelsAsService` path [1]. The vLLM-on-MaaS dashboard feature requires `spec.dashboardConfig.vLLMDeploymentOnMaaS: true` [1]. Usage telemetry and its attribution fields are set on the tenant configuration (section 1.18.3) [1].

The DataScienceCluster and `OdhDashboardConfig` belong to `010-rhoai-platform`, which declares the components and flags Stage 040 needs in their final state. That keeps one owner per object, as the repository's component rules require.

On RHOAI 3.6 the tenant's payload processing runs on Praxis, the default dataplane. The tenant settings that this demo changes from the defaults are declared in Git, as the RHOAI 3.6 MaaS guide shows them ("Enable via MaasTenantConfig CR" in its observability chapter, and the note in "External Model Setup" that an Anthropic `ExternalModel` needs API translation). The MaaS controller creates `default-tenant` and `Config` `default` and owns every other field: Git server-side applies only the fields below. No hook Job patches them.

## What

### Tenant namespace and settings (top level)

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| Namespace | `models-as-a-service` | (cluster) | MaaS tenant namespace, where the controller keeps tenant configuration and the subscriptions live. Labels `opendatahub.io/dashboard=true`, `kueue.openshift.io/managed=true`, Pod Security `restricted` audit/warn; `app.kubernetes.io/part-of=modelsasservice` (see How). Wave 1, `Prune=false,Delete=false` |
| MaasTenantConfig | `default-tenant` | `models-as-a-service` | Server-side-applied fragment: `spec.apiTranslation.enabled: true`; `spec.telemetry` `enabled: true`; `logs` `captureOrganization: true`, `captureUser: true`; `metrics` `captureOrganization: true`, `captureUser: false`, `captureGroup: false`, `captureModelUsage: true`. No payload-processing annotation. Wave 2, `ServerSideApply=true,Validate=false,Prune=false,Delete=false` |
| Config (`maas.opendatahub.io`) | `default` | (cluster) | Server-side-applied fragment: `spec.usageMetricsDashboard: false` (the legacy metrics dashboard stays off). Wave 2, same sync options |

### `access/`

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| RoleBinding | `rhods-admins-maas-admin` | `models-as-a-service` | ClusterRole `admin` for Group `rhods-admins` in the MaaS tenant namespace (wave 3) |

### Objects not in Git

| Object | Owner |
|---|---|
| Every other field of `MaasTenantConfig default-tenant` and `Config default` | MaaS controller (`maas-controller`), which creates or adopts both |
| PersesDashboards `dashboard-4-maas-usage-logs-admin` (**Usage**) and `dashboard-5-maas-usage-logs` (**My Usage**), and the usage-log tenancy proxy | MaaS controller, while `Config default` exists |
| LokiStack and usage-log collector in `redhat-ods-monitoring` | OpenShift AI operator, from `spec.monitoring.usageLogs` in the Stage 010 DSCInitialization (`010-rhoai-platform`) |
| Praxis payload processing (`payload-processing` in `openshift-ingress`, `payload-processing-external-model` in `models-as-a-service`) | OpenShift AI MaaS controller |
| Namespace `redhat-ai-gateway-infra`, `maas-api` Deployment, AIGateway/OGX operands | OpenShift AI operator |

## How

- **Ordering.** Namespace (wave 1), tenant settings (wave 2), RoleBinding (wave 3). The controller creates `models-as-a-service` when it starts; Git adds its labels and never prunes or deletes it. The tenant objects retry through `SkipDryRunOnMissingResource` and the Application's retry until the MaaS CRDs exist.
- **Server-side-applied fragments.** `tenant-config.yaml` holds only the fields the demo sets. With `ServerSideApply=true` Argo CD owns those fields and the controller keeps the rest of each object; `Prune=false,Delete=false` leaves both objects with the controller when the Application stops declaring them [2]. `scripts/stage-apps.sh` lists `maas.opendatahub.io/Config` as cluster-scoped.
- **Dataplane.** The tenant carries no `maas.opendatahub.io/payload-processing-type` annotation, so it runs on Praxis, the RHOAI 3.6 default.
- **API translation.** `apiTranslation.enabled: true` lets Praxis translate a client's OpenAI Chat Completions request to the Anthropic Messages API for `claude-sonnet-5-5` (`040-external-models`). Clients still call `/v1/chat/completions`.
- **Telemetry choices.** `captureUser` defaults to `false` for privacy [1]. The demo turns it on for the usage logs only (`telemetry.logs`), so the Loki-based **Usage** and **My Usage** dashboards and their CSV export can attribute tokens to a user. `telemetry.metrics.captureUser` stays `false`: no user label in Prometheus, which is the cardinality problem the log pipeline exists to avoid [1]. The other capture fields are written out at their stated values.
- **Usage dashboards.** On RHOAI 3.6 the Loki-based **Usage** and **My Usage** dashboards are the product's usage dashboards, generally available, and the legacy metrics-based dashboard is opt-in only [1][3]. The controller applies the two Loki dashboards while `Config default` exists; they show data once Stage 010 has turned on the usage-log pipeline (`spec.monitoring.usageLogs`). Git writes `usageMetricsDashboard: false` rather than omitting it, so a `true` left from an earlier configuration is switched off. The demo adds no custom dashboard here; the optional showback tabs belong to `040-showback-demo`.
- **`part-of` label.** The kustomization's `replacements` set `app.kubernetes.io/part-of=modelsasservice` on the `models-as-a-service` namespace and on MaasTenantConfig `default-tenant`, the value `maas-controller` writes on every reconcile, so Argo CD and the controller do not fight over it (on RHOAI 3.6 the tenant otherwise stayed OutOfSync). The other `part-of` labels in the component stay `rhoai3-coding-demo`.
- **Stage 010 declarations.** Stage 010 declares `aigateway` and `modelsAsAService` `Managed`, `batchGateway` `Removed` and `ogx` `Managed` in `default-dsc`; it sets `genAiStudio`, `genAiTracing`, `modelAsService`, `vLLMDeploymentOnMaaS`, `llmdTemplates`, `guardrails`, `agentConfigManagement`, `promptManagement` and `aiAssetCustomEndpoints` to `true` in `odh-dashboard-config`, with `genAiStudioConfig.aiAssetCustomEndpoints` set to `externalProviders: false` and the cluster ingress domain in `clusterDomains`. Playground custom endpoints may then target the MaaS hostname but not third-party providers. The `deploy.sh` preflight refuses to deploy unless the live DSC declares the three components and the dashboard enables the first eight flags; it does not check `aiAssetCustomEndpoints` or `genAiStudioConfig`.
- **Secrets.** None.
- **Cluster-specific values.** None. The ingress domain in `genAiStudioConfig` belongs to `010-rhoai-platform`, whose `deploy.sh` patches it in.

## Validation

`stages/040-governed-models-as-a-service/validate.sh` requires the following:

- `default-dsc` is current and `Ready`.
- `aigateway`, `ogx` and `kserve` are `Managed`, and each component CR is current, `Ready` and in phase `Ready`.
- `modelsAsAService` is `Managed`.
- Nine dashboard flags are `true`. `aiAssetCustomEndpoints` is not checked.
- `default-tenant` has no `ipp` payload-processing annotation, `apiTranslation.enabled`, `telemetry.enabled` and `telemetry.logs.captureUser` are `true` and `telemetry.metrics.captureUser` is not; `Config` `default` does not enable `usageMetricsDashboard`; `dashboard-4-maas-usage-logs-admin` and `dashboard-5-maas-usage-logs` exist in `redhat-ods-monitoring`. The usage-log pipeline (LokiStack and collector) is checked by the Stage 010 `validate.sh`.

It does not send a request: that Praxis serves the models and that a usage record reaches Loki need real traffic (`validate.sh --functional`, then the **Usage** dashboard).

By hand:

```bash
oc get datasciencecluster default-dsc -o jsonpath='{.spec.components.aigateway}{"\n"}'
oc get maastenantconfigs default-tenant -n models-as-a-service -o jsonpath='{.spec.apiTranslation}{" "}{.spec.telemetry}{"\n"}'
oc get dscinitialization default-dsci -o jsonpath='{.status.conditions[?(@.type=="UsageLogsCollectorAvailable")].status}{"\n"}'
```

## Alignment with official guidance

| Topic | Official guidance (link) | This repository | Status |
|---|---|---|---|
| Enable MaaS | `aigateway` and `aigateway.modelsAsAService` `Managed` in the DSC (section 1.6) [1] | Declared in the Stage 010 DSC | Aligned |
| vLLM on MaaS (Technology Preview) | `dashboardConfig.vLLMDeploymentOnMaaS: true` [1] | Declared in the Stage 010 dashboard configuration | Aligned |
| User workload monitoring for usage metrics | Required. Without it the deployment is `Degraded` (section 1.2) [1] | Enabled by `030-private-model-serving` (`cluster-monitoring-config`), not this component | Aligned |
| Tenant settings | Set telemetry on the `MaasTenantConfig` (section 1.18.3) [1]; RHOAI 3.6 shows the CR declared ("Enable via MaasTenantConfig CR") | Declared as a server-side-applied fragment; the controller owns the rest | Aligned (3.6 section read from the source comment; the doc map still pins 3.5) |
| Telemetry attribution | `captureUser` default `false` for privacy and cardinality; `captureGroup` default `false`; `captureOrganization` and `captureModelUsage` default `true`; per-user showback through `telemetry.logs` ("Configure the usage logs pipeline") [1] | `logs.captureUser: true`; metrics at the defaults | Deviation (justified: per-user showback is a demo goal; user identities appear in the usage logs, not in metrics) |
| Anthropic external models | RHOAI 3.6 "External Model Setup": an Anthropic `ExternalModel` needs tenant API translation | `apiTranslation.enabled: true` | Aligned (not checked against a live cluster; `BACKLOG.md`) |
| Usage dashboards | Loki-based **Usage** and **My Usage** preferred and generally available; metrics-based dashboard opt-in only [1][3] | Loki dashboards (pipeline enabled in Stage 010); `usageMetricsDashboard: false`; no custom dashboard in this component | Aligned |
| Dataplane | Praxis is the RHOAI 3.6 default | No payload-processing annotation | Aligned |

## References

1. Control model access within a cluster with MaaS: "Configure MaaS for deployment" (prerequisites), "Enable MaaS" ("MaaS configuration") and "Enable telemetry for Models-as-a-Service" (in "Monitor MaaS usage by using the observability dashboard"), Red Hat OpenShift AI 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/configure-header_rhoai_3_configure_and_manage_maas; "Monitor Models-as-a-Service usage with Loki-based showback dashboards" and "Configure the usage logs pipeline for Models-as-a-Service showback". https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/configure-maas_observability
2. Sync options, "Server-Side Apply", "No Prune Resources", "No Resource Deletion", Argo CD (upstream). https://argo-cd.readthedocs.io/en/stable/user-guide/sync-options/
3. Red Hat OpenShift AI 3.6 release notes ("Loki-based showback for Models-as-a-Service is now generally available"). https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/whats_new-red_hat_openshift_ai_3_6_release_notes
