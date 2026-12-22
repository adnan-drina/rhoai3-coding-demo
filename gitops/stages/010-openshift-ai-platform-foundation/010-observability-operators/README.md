# Observability operators and trace roles (`010-observability-operators`)

This Application installs the three operators that the native OpenShift AI observability stack needs: the Cluster
Observability Operator (COO), the Red Hat build of OpenTelemetry and the Tempo Operator. It also installs the Loki
Operator, which stores the MaaS usage logs behind the product's Usage and My Usage dashboards. It also grants read access to the
RHOAI-generated Tempo tenant to RHOAI administrators; RHOAI 3.6 grants the collector's write access itself. [`010-rhoai-platform`](../010-rhoai-platform/README.md) (DSCI `spec.monitoring`) and
[`010-console-observability`](../010-console-observability/README.md) (UIPlugin) consume these operators.

| | |
|---|---|
| Argo CD Application | `010-observability-operators` ([manifest](../../../applications/010-observability-operators.yaml)) |
| Deployed by | [`stages/010-openshift-ai-platform-foundation/deploy.sh`](../../../../stages/010-openshift-ai-platform-foundation/deploy.sh) (deploy-order 1) |
| Validated by | [`validate.sh`](../../../../stages/010-openshift-ai-platform-foundation/validate.sh) (four CSVs `Succeeded`; `check_operator_policy --verify`); [`stages/010-openshift-ai-platform-foundation/validate.sh`](../../../../stages/010-openshift-ai-platform-foundation/validate.sh) (SubjectAccessReview for the collector's write access; trace written and read back) |
| Sync | Automated, prune and self-heal; `CreateNamespace`, `SkipDryRunOnMissingResource`, `RespectIgnoreDifferences`; Server-Side Diff via annotation |
| Depends on | OpenShift GitOps bootstrap and the `redhat-operators` catalog |
| Used by | `010-rhoai-platform` (monitoring stack and MaaS usage logs), `010-console-observability` (UIPlugin CRD and Perses), any later stage that creates OpenTelemetry collectors or reads RHOAI traces |

## Why

The OpenShift AI observability stack requires the Cluster Observability Operator (Prometheus and Alertmanager), the
Tempo Operator (trace backend) and the Red Hat build of OpenTelemetry (collector) to be installed before it is
enabled [1]. RHOAI then generates the operands itself. These are OLM operators with independent lifecycles, but they
form one prerequisite set, so they share one Application with one subfolder per operator.

The MaaS usage logs need the Loki Operator: RHOAI creates a LokiStack from `spec.monitoring.usageLogs` in the DSCI,
and the Loki Operator runs it [8][9]. No Red Hat OpenShift Logging (ClusterLogForwarder) operator is needed; RHOAI
runs its own usage-log collector. The Loki Operator is a platform operator like the other three, so it lives here.

The reader role is needed because the RHOAI-generated `TempoMonolithic` runs in `openshift` multitenancy mode with
tenant `redhat-ods-monitoring`. Tempo's gateway authorizes each request against a virtual resource: API group
`tempo.grafana.com`, resource = tenant name, resource name `traces`. It uses `get` for reads [2] and `create` for writes
("Configuring the write permissions for tenants" [6]; upstream shows the same [3]). On RHOAI 3.6 the operator creates the write grant
itself: ClusterRole `data-science-collector-tempo-trace-export`, owned by Monitoring `default-monitoring` and bound to
the collector service account, so this component no longer declares a writer role.

## What

`cluster-observability-operator/`, `opentelemetry/`, `tempo/`, `loki/` (one operator each):

| Kind | Name | Namespace | Wave | Purpose |
|---|---|---|---|---|
| Namespace | `openshift-cluster-observability-operator` | (cluster) | -1 | Recommended COO namespace [4]; `openshift.io/cluster-monitoring: "true"` |
| OperatorGroup | `cluster-observability-operator` | same | 0 | AllNamespaces (no `targetNamespaces`) [4] |
| Subscription | `cluster-observability-operator` | same | 0 | Channel `stable`, `Automatic` |
| Namespace | `openshift-opentelemetry-operator` | (cluster) | -1 | `openshift.io/cluster-monitoring: "true"` [5] |
| ClusterRole, ClusterRoleBinding | `rhoai-demo-opentelemetry-cert-manager` | (cluster) | -1 | cert-manager `issuers`, `certificaterequests` and `certificates` for the operator's ServiceAccount, the rules RHOAI grants later (see How) |
| OperatorGroup | `opentelemetry-product` | same | 0 | AllNamespaces |
| Subscription | `opentelemetry-product` | same | 0 | Channel `stable`, `Automatic` [5] |
| Namespace | `openshift-tempo-operator` | (cluster) | -1 | `openshift.io/cluster-monitoring: "true"` [6] |
| OperatorGroup | `tempo-product` | same | 0 | AllNamespaces [6] |
| Subscription | `tempo-product` | same | 0 | Channel `stable`, `Automatic` [6] |
| Namespace | `openshift-operators-redhat` | (cluster) | -1 | `openshift.io/cluster-monitoring: "true"` [10] |
| OperatorGroup | `loki-operator` | same | 0 | AllNamespaces, `upgradeStrategy: Default` [10] |
| Subscription | `loki-operator` | same | 0 | Channel `stable-6.7`, `Automatic`, `redhat-operators` [10] |

`trace-roles/`:

| Kind | Name | Namespace | Wave | Purpose |
|---|---|---|---|---|
| ClusterRole | `rhoai-monitoring-traces-reader` | (cluster) | 0 | `get` on `tempo.grafana.com` / `redhat-ods-monitoring` / `traces` |
| ClusterRoleBinding | `rhoai-monitoring-traces-reader` | (cluster) | 0 | Grants it to Group `rhods-admins` only |

There are no hooks.

Not in Git (OLM and operator-owned): the CSVs and CRDs. The operands the RHOAI operator generates
from the DSCI are also not here: `MonitoringStack`, `ThanosQuerier`, `TempoMonolithic`, `OpenTelemetryCollector` and
`PersesDatasource` objects in `redhat-ods-monitoring`, and the usage-log `LokiStack`. The collector ServiceAccount is created by the OpenTelemetry
Operator for the RHOAI-generated collector.

### `cluster-monitoring/`: platform and user-workload monitoring configuration

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| ConfigMap | `cluster-monitoring-config` | `openshift-monitoring` | `enableUserWorkload: true`; platform Prometheus 7 d / 8 GB retention on a 40 Gi PVC on the cluster default StorageClass. |
| ConfigMap | `user-workload-monitoring-config` | `openshift-user-workload-monitoring` | User-workload Prometheus 7 d / 5 GB retention on a 20 Gi PVC on the cluster default StorageClass. |

## How

- **Channels and approval.** COO, OpenTelemetry and Tempo use the rolling `stable` channel with `Automatic` approval, which is what the
  product guides show [4][5][6]. A rolling channel can cross minor versions. The repository bounds this in
  `check_operator_policy` in `scripts/lib.sh`: it requires `stable` and the qualified minor versions with minimums COO
  `1.5.3`, OpenTelemetry `0.158.0-2` and Tempo `0.22.0-2`. A new minor version on the channel makes deployment fail
  closed until it is qualified. `docs/PLATFORM_BASELINE.md` maps OpenTelemetry 0.158 and Tempo 0.22 to product
  release 3.11.
- **Loki channel.** The Loki Operator has minor channels; `stable-6.7` is the only and default channel in the
  OpenShift 5.0 catalog, and `OPERATOR_POLICY` requires it with minimum `6.7.2`. The Logging 6.7 installation page
  still shows `stable-6.6` in its example [10]; the catalog wins.
- **OpenTelemetry cert-manager access.** The operator checks once, at start, whether it may manage cert-manager
  objects; without it, its webhook refuses the RHOAI collector, which uses mTLS with `useCertManager`. RHOAI 3.6 grants
  the access (`odh-observability-opentelemetry-cert-manager`) only after both operators run. The same rules, under our
  own name, are bound in wave -1 so the operator starts with them. This is a workaround recorded in `BACKLOG.md`.
- **Waves.** Namespaces and the cert-manager grant are in wave -1. OperatorGroups, Subscriptions and roles are in wave 0. RHOAI reads these
  operators only when the DSCI is reconciled. `010-rhoai-platform` retries until the CRDs exist.
- **Trace RBAC scope.** The reader binding is limited to `rhods-admins`, not every authenticated user. The upstream
  query RBAC example binds `system:authenticated` [2]. Read and write are separate roles, so the collector cannot read
  and administrators cannot write.
- **Credentials.** None. Tempo uses PV storage (`traces.storage.backend: pv` in the DSCI), so there is no object
  storage secret. The usage-log LokiStack's object storage Secret belongs to `010-rhoai-platform`.
- **Cluster-specific values.** None.

## Validation

`validate.sh` checks each Subscription's installed CSV for `Succeeded`. It also runs `check_operator_policy --verify`,
which checks the channel and minimum version. `stages/010-openshift-ai-platform-foundation/validate.sh` sends a SubjectAccessReview as
`system:serviceaccount:redhat-ods-monitoring:data-science-collector-collector` for `create` on the tenant resource. It
then pushes a synthetic span through the collector and reads it back from Tempo by its trace ID.

```bash
oc get csv -n openshift-cluster-observability-operator; oc get csv -n openshift-tempo-operator; oc get csv -n openshift-opentelemetry-operator
oc get csv -n openshift-operators-redhat
oc get clusterrolebinding rhoai-monitoring-traces-reader -o wide
oc get clusterrole data-science-collector-tempo-trace-export -o wide
```

## Alignment with official guidance

| Topic | Official guidance (link) | This repository | Status |
|---|---|---|---|
| Prerequisite operators | COO, Tempo and OpenTelemetry installed before enabling RHOAI observability [1] | All three, in the same batch as the platform | Aligned |
| COO install | Namespace `openshift-cluster-observability-operator`, all namespaces, `stable`, Automatic [4]; 1.5.3 released [7] | Same; live 1.5.3 | Aligned |
| OpenTelemetry install | Namespace with the cluster-monitoring label, OperatorGroup with only `upgradeStrategy`, Subscription `opentelemetry-product` `stable` Automatic [5] | Same, except the OperatorGroup name is `opentelemetry-product` instead of `openshift-opentelemetry-operator` | Aligned (name only) |
| Tempo install | Namespace with the cluster-monitoring label, OperatorGroup with no targets, `tempo-product` `stable` Automatic [6] | Same | Aligned |
| Loki install | Namespace `openshift-operators-redhat` with the cluster-monitoring label, OperatorGroup `loki-operator` with `upgradeStrategy: Default`, Subscription `loki-operator` [10]; Loki Operator required for MaaS usage logs [8] | Same; channel `stable-6.7` (the page's example says `stable-6.6`) | Aligned |
| Trace read RBAC | ClusterRole `get` on `tempo.grafana.com` tenant `traces` [2] | Reader role bound to `rhods-admins` | Aligned (narrower subject) |
| Trace write RBAC | ClusterRole `create` on `tempo.grafana.com` tenant `traces`, bound to the collector service account ("Configuring the write permissions for tenants") [6]; upstream shows the same [3] | RHOAI 3.6 creates `data-science-collector-tempo-trace-export` for its collector | Aligned (product-owned; the repository's own writer role was removed as a duplicate) |
| Version pinning | Rolling `stable` channel in the guides | Rolling channel with Automatic approval; the minor/minimum check runs at deploy and validate time only, so OLM may update unattended between runs (accepted for the demo) | Aligned |

## References

1. Manage platform observability, Enable the observability stack (prerequisites). Red Hat OpenShift AI 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/observe-manage_platform_observability
2. Configuring distributed tracing, Configuring query RBAC. Red Hat OpenShift distributed tracing platform 3.11. https://docs.redhat.com/en/documentation/red_hat_openshift_distributed_tracing_platform/3.11/secure-distr_tracing_tempo_config_query_rbac
3. Tempo Operator, Multitenancy: RBAC for writing data (upstream). Grafana Tempo documentation. https://grafana.com/docs/tempo/latest/setup/operator/multitenancy/
4. Installing Red Hat OpenShift Cluster Observability Operator, Installing the Cluster Observability Operator in the web console. Cluster Observability Operator 1-latest (no 1.5-specific page is published). https://docs.redhat.com/en/documentation/red_hat_openshift_cluster_observability_operator/1-latest/install-installing_the_cluster_observability_operator
5. Installing Red Hat build of OpenTelemetry (CLI). Red Hat build of OpenTelemetry 3.11. https://docs.redhat.com/en/documentation/red_hat_build_of_opentelemetry/3.11/install-otel_installing
6. Installing distributed tracing, Tempo Operator (CLI) and "Configuring the write permissions for tenants". Red Hat OpenShift distributed tracing platform 3.11. https://docs.redhat.com/en/documentation/red_hat_openshift_distributed_tracing_platform/3.11/install-distr_tracing_tempo_installing
7. Cluster Observability Operator release notes (1.5.3). Cluster Observability Operator 1-latest. https://docs.redhat.com/en/documentation/red_hat_openshift_cluster_observability_operator/1-latest/whats_new-cluster_observability_operator_release_notes
8. Monitor Models-as-a-Service usage with Loki-based showback dashboards, "Configure the usage logs pipeline for Models-as-a-Service showback". Red Hat OpenShift AI 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/configure-maas_observability#configure-loki-pipeline-maas
9. Red Hat OpenShift AI 3.6 release notes ("Loki-based showback for Models-as-a-Service is now generally available"). https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/whats_new-red_hat_openshift_ai_3_6_release_notes
10. Installing the Loki Operator. Red Hat OpenShift Logging 6.7. https://docs.redhat.com/en/documentation/red_hat_openshift_logging/6.7/install-install_the_loki_operator
