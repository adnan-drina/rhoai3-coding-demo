---
name: rhoai-observability
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: rhoai
  skill-group: "RHOAI Platform"
description: >
  Use when changing the OpenShift AI observability stack of Stage 010:
  spec.monitoring in 010-rhoai-platform/dsc-init.yaml, the operator
  Subscriptions and trace roles in 010-observability-operators, the
  monitoring.opendatahub.io/scrape label, or metrics, traces or dashboard
  pages that are missing.
---

# OpenShift AI observability

Product procedure: the linked official sections. Component records:
`gitops/stages/010-openshift-ai-platform-foundation/010-observability-operators/README.md`
and the DSCInitialization part of
`gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/README.md`.

## When to use

- A change touches `spec.monitoring` in `010-rhoai-platform/dsc-init.yaml`, the
  `010-observability-operators/` folder, or `observabilityDashboard` in
  `010-rhoai-platform/odhdashboardconfig.yaml`.
- A workload must be scraped into the OpenShift AI datasource.
- Metrics, traces or the observability pages of the dashboard are missing.
- Prometheus or Tempo in `redhat-ods-monitoring` is slow or restarts.

## Repo decisions

Paths that do not start with `gitops/`, `scripts/` or `docs/` are relative to
`gitops/stages/010-openshift-ai-platform-foundation/`.

| Decision | Where in Git | Official section |
|---|---|---|
| The prerequisite operators are installed first: Cluster Observability Operator, Red Hat build of OpenTelemetry, Tempo Operator. Each follows a rolling channel with automatic approval, bounded by `OPERATOR_POLICY` | `010-observability-operators/cluster-observability-operator/subscription.yaml`, `opentelemetry/subscription.yaml`, `tempo/subscription.yaml`; `check_operator_policy` in `scripts/lib.sh` | [Enable the observability stack][enable] |
| The stack is enabled in the DSCI. Replicas, storage, retention and trace sampling are the values of the `spec.monitoring` block; the README explains each one. The namespace is created in Git, before the DSCI, with the cluster-monitoring label | `010-rhoai-platform/dsc-init.yaml`, `010-rhoai-platform/monitoring-namespace.yaml` | [Enable the observability stack][enable] |
| `observabilityDashboard` is written with its default value so that `validate.sh` can check it | `010-rhoai-platform/odhdashboardconfig.yaml` | [Enable the observability dashboards][enable-dash] |
| The repo adds the trace tenant RBAC: a writer role for the generated collector service account, a reader role for the admin group only | `010-observability-operators/trace-roles/` | [View traces in external tracing platforms][traces], [Tempo tenant permissions][tempoperms] |
| The scrape label is set only on monitors that the demo owns. No operator-managed workload is relabelled | `git grep -n 'monitoring.opendatahub.io/scrape' -- gitops/stages` | [Collect metrics from user workloads][user-workloads] |
| The operator generates the operands in `redhat-ods-monitoring` (`MonitoringStack`, `TempoMonolithic`, `OpenTelemetryCollector`, `PersesDatasource`). They are not in Git | `gitops/AGENTS.md` ("Operator-owned state") | [Manage platform observability][chapter] |
| MaaS usage logs are on: `spec.monitoring.usageLogs.storage` names the Secret `rhoai-usage-logs-s3`, which a Sync hook fills from an ODF bucket claim. The endpoint is the ODF S3 Route, because the LokiStack the operator generates sets no storage CA; this needs a publicly trusted ingress certificate. The Loki Operator (`stable-6.7`) is the fourth operator; no ClusterLogForwarder | `010-rhoai-platform/dsc-init.yaml`, `010-rhoai-platform/usage-logs-storage/`, `010-observability-operators/loki/` | [Usage logs pipeline][usage-logs] |

## Procedure

1. Change the DSCI monitoring block and the operator Subscriptions in Git
   only. Do not patch a generated operand as a durable fix.
2. A workload that must be scraped gets its own ServiceMonitor with the scrape
   label in the component that owns the workload. Follow one of the existing
   monitors.
3. Deploy and validate:
   `stages/010-openshift-ai-platform-foundation/deploy.sh`, then
   `stages/010-openshift-ai-platform-foundation/validate.sh`. It checks the
   operator CSVs and policy, the DSCI monitoring fields,
   `observabilityDashboard`, the usage-log conditions and Secret keys, a metrics
   query, the collector's SubjectAccessReview, and one synthetic span read back from Tempo.
4. Read-only checks, after the OpenShift safety guard in `AGENTS.md`:

   ```bash
   oc get dsci default-dsci -o jsonpath='{.spec.monitoring}{"\n"}'
   oc get monitoring,monitoringstack,tempomonolithic,opentelemetrycollector,lokistack -n redhat-ods-monitoring
   oc get clusterrole data-science-collector-tempo-trace-export
   oc get clusterrolebinding rhoai-monitoring-traces-reader -o wide
   ```

## Pitfalls

- At the documentation version in the map, the release notes list centralized
  platform observability as a [Technology Preview feature][tp]. Do not present
  it as supported. Read the notes again at each upgrade.
- A new minor on a rolling channel makes `deploy.sh` fail closed until the
  entry in `OPERATOR_POLICY` is updated.
- The DSCI has no working field for the resources of Prometheus or Tempo. Two
  hand patches on the operands live outside Git, and a fresh deploy loses
  them. `BACKLOG.md` records both;
  `docs/TROUBLESHOOTING.md#showback-tabs-load-slowly-or-time-out` and
  `docs/TROUBLESHOOTING.md#platform-tempo-restarts-in-a-loop-oomkilled` say
  how to reapply them and on which release they were seen.
- The Cluster dashboard is for cluster administrators. Other users see the
  Models dashboard for the namespaces they can access
  ([Dashboards overview][dash-overview]).
- Other symptoms this repo met:
  `docs/TROUBLESHOOTING.md#observability-dashboard-shows-no-dashboards-found`,
  `docs/TROUBLESHOOTING.md#rhoai-monitoring-prometheus-stuck-in-init`,
  `docs/TROUBLESHOOTING.md#observability-dashboards-show-empty-gpu-inter-token-latency-or-error-rate-panels`.

## Official documentation

| Topic | Section |
|---|---|
| Chapter | [Manage platform observability][chapter] |
| Enable | [Enable the observability stack][enable], [Enable the observability dashboards][enable-dash] |
| Dashboards | [Observe platform and model metrics][dashboards], [Dashboards overview][dash-overview], [Metrics beyond the built-in dashboards][beyond] |
| User workloads | [Collect metrics from user workloads][user-workloads] |
| Traces | [View traces in external tracing platforms][traces], [Tempo tenant permissions][tempoperms] |
| MaaS usage logs | [Usage logs pipeline][usage-logs] |
| Alerts | [Access built-in alerts][alerts] |
| Support status | [Technology Preview features][tp] |

## Related skills

`rhoai-dsci-dsc-configuration`, `rhoai-self-managed-installation`,
`rhoai-users-groups-access`, `rhoai-model-deployment`, `rhoai-evaluation`,
`ocp-observability`.

[chapter]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/observe-manage_platform_observability
[enable]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/observe-enabling_the_observability_stack_and_metrics#enabling-the-observability-stack
[dashboards]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/observe-observability_dashboards#observability-dashboards_observability-dashboards
[dash-overview]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/observe-observability_dashboards
[enable-dash]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/observe-observability_dashboards
[beyond]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/observe-observability_dashboards
[user-workloads]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/observe-enabling_the_observability_stack_and_metrics
[traces]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/observe-extending_platform_observability
[tempoperms]: https://docs.redhat.com/en/documentation/red_hat_openshift_distributed_tracing_platform/3.11/install-distr_tracing_tempo_configuring_permissions_tenants
[alerts]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/observe-extending_platform_observability
[tp]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/whats_new-red_hat_openshift_ai_3_6_release_notes
[usage-logs]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/configure-maas_observability#configure-loki-pipeline-maas
