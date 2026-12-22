---
name: ocp-observability
metadata:
  author: rhoai3-coding-demo
  version: 5.0.0
  product: ocp
  skill-group: "OpenShift Platform"
description: >
  Use when changing cluster monitoring or tracing: the monitoring ConfigMaps,
  the Cluster Observability, Tempo and OpenTelemetry operator Subscriptions
  and the trace roles in Stage 010 observability-operators, the monitoring
  UIPlugin, or a ServiceMonitor, PrometheusRule, PersesDashboard or collector.
---

# OCP observability and tracing

Repo decisions for cluster monitoring, the Cluster Observability Operator, and the
Tempo and OpenTelemetry operators. Component records:
`gitops/stages/010-openshift-ai-platform-foundation/010-observability-operators/README.md`
and
`gitops/stages/010-openshift-ai-platform-foundation/010-console-observability/README.md`.
In the table, `obs/` means
`gitops/stages/010-openshift-ai-platform-foundation/010-observability-operators/`.

## When to use

- A change touches `obs/` (monitoring ConfigMaps, an operator Subscription, the trace
  roles) or the monitoring `UIPlugin`.
- A workload needs scraping, an alert rule or a Perses dashboard.
- Someone proposes a TempoStack, another collector, an Instrumentation, an external
  exporter or wider trace read access.
- Prometheus claims fill, workers evict pods, dashboards are empty, or spans cannot be
  written or read back.

## Repo decisions

| Decision | Path in Git | Official section |
|---|---|---|
| User workload monitoring is on. Platform and user workload Prometheus keep their data on claims; retention, size and class are in the two ConfigMaps | `obs/cluster-monitoring/cluster-monitoring-config.yaml`, `obs/cluster-monitoring/user-workload-monitoring-config.yaml` | [Preparing to configure UWM][uwm-prep], [Storing data (core)][core-storage], [Storing data (UWM)][uwm-storage] |
| Both ConfigMaps carry `Prune=false,Delete=false`: removing them from Git leaves the cluster configuration in place | same files | none: Argo CD sync option |
| Four operators, each in its own folder with a namespace, an OperatorGroup and a Subscription on a rolling channel. `OPERATOR_POLICY` holds the lowest accepted version of each. The Loki Operator serves only the MaaS usage-log LokiStack that OpenShift AI generates | `obs/cluster-observability-operator/`, `obs/tempo/`, `obs/opentelemetry/`, `obs/loki/`, `scripts/lib.sh` | [Installing COO][coo-install], [Installing the Tempo Operator][install], [Installing OpenTelemetry][otel-install], [Installing the Loki Operator][loki-install] |
| The tracing operators carry operator versions, not documentation versions. The doc map products `distributed_tracing` and `opentelemetry` record which documentation version they mean | `.agents/references/red-hat-doc-map.yaml` | none: repo mapping |
| Perses dashboards are switched on by the `UIPlugin` named `monitoring` | `gitops/stages/010-openshift-ai-platform-foundation/010-console-observability/monitoring-uiplugin.yaml` | [Monitoring UI plugin][coo-ui] |
| A PersesDashboard is YAML in Git, in namespace `redhat-ods-monitoring`, edited directly. The only repo dashboards are the optional showback tabs; the MaaS **Usage** and **My Usage** dashboards are the product's, fed by the Loki usage logs (`rhoai-observability`) | `gitops/stages/040-governed-models-as-a-service/040-showback-demo/`, `gitops/stages/040-governed-models-as-a-service/040-maas-platform/tenant-config.yaml` | [Perses dashboards][perses] |
| A ServiceMonitor or PrometheusRule belongs to the component it observes, not to Stage 010 | `git grep -l -E -e "^kind: ServiceMonitor$" -e "^kind: PrometheusRule$" -- gitops` | [About OpenShift monitoring][overview] |
| No TempoStack, TempoMonolithic or Instrumentation in Git. OpenShift AI generates the TempoMonolithic and the platform collector from the DSCI traces block | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/dsc-init.yaml` | [Configuring Tempo][configure] |
| One collector is in Git: the Stage 050 guardrail trace collector, which forwards to MLflow and over TLS to the platform collector. The 3.6 platform collector's operator-owned NetworkPolicy admits OTLP only from model pods, so the repo adds its own NetworkPolicy for this collector's pods on 4317; never edit the operator's | `gitops/stages/050-model-evaluation/050-model-qualification/guardrails/guardrail-trace-collector.yaml`, `gitops/stages/050-model-evaluation/050-model-qualification/guardrails/guardrail-trace-collector-networkpolicy.yaml` | [Installing OpenTelemetry][otel-install] |
| Trace read access: a ClusterRole with `get` on the tenant, bound to group `rhods-admins` only. The official example binds every authenticated user; the repo is narrower on purpose | `obs/trace-roles/tempo-traces-reader-role.yaml`, `obs/trace-roles/tempo-traces-reader-binding.yaml` | [Permissions and tenants][perms] |
| Trace write access is the product's: OpenShift AI 3.6 creates ClusterRole `data-science-collector-tempo-trace-export` and binds it to the generated collector's ServiceAccount; nothing in Git | none (`stages/010-openshift-ai-platform-foundation/validate.sh` checks the collector's SubjectAccessReview) | [Permissions and tenants][perms] |

## Procedure

1. Change a claim size together with `retentionSize`, and with the check in
   `stages/030-private-model-serving/validate.sh`, which compares the live claim class
   and size.
2. A channel change for Tempo or OpenTelemetry also changes its doc map product.
3. Edit a showback dashboard as YAML and run
   `stages/040-governed-models-as-a-service/showback-demo/validate.sh`.
4. Run `scripts/validate-stage-flow.sh`, then deploy and validate (OpenShift Safety
   Guard of root `AGENTS.md` first):

   ```bash
   ./stages/010-openshift-ai-platform-foundation/deploy.sh
   ./stages/010-openshift-ai-platform-foundation/validate.sh
   ./stages/010-openshift-ai-platform-foundation/validate.sh --component 010-console-observability
   ```

   The validation verifies the operator versions, asks a SubjectAccessReview for
   `create` as the collector ServiceAccount, then writes one span and reads it back by
   trace ID through the Tempo datasource.

## Pitfalls

- The writer binding names a ServiceAccount that the OpenTelemetry Operator creates
  later. A binding to a missing subject is valid, so check the SubjectAccessReview,
  not the binding. `oc auth can-i` can mis-map the tenant resource.
- The channels are rolling: a new operator minor can arrive by itself. The deploy then
  refuses until `OPERATOR_POLICY` is reviewed.
- The generated TempoMonolithic and the RHOAI Prometheus have no resources field in
  Git. Their resources are patched outside Git and a fresh deploy loses the patch:
  `docs/TROUBLESHOOTING.md#platform-tempo-restarts-in-a-loop-oomkilled` and
  `BACKLOG.md` ("Workarounds still required").
- A PersesDashboard in `redhat-ods-monitoring` becomes a tab of the OpenShift AI
  Observability page only when its name starts with `dashboard-`
  (`gitops/stages/040-governed-models-as-a-service/040-showback-demo/README.md`).
- The Stage 040 Studio tracing is a separate, optional capability, not the platform
  collector (`stages/040-governed-models-as-a-service/README.md`).
- Known symptoms:
  `docs/TROUBLESHOOTING.md#worker-nodes-evict-pods-after-a-cluster-resume-kubenodeeviction`,
  `docs/TROUBLESHOOTING.md#observability-dashboard-shows-no-dashboards-found`,
  `docs/TROUBLESHOOTING.md#usage-dashboard-shows-zeros-or-gaps-limitador-podmonitor-churn`,
  `docs/TROUBLESHOOTING.md#observability-dashboards-show-empty-gpu-inter-token-latency-or-error-rate-panels`.

## Official documentation

| Topic | Section |
|---|---|
| Monitoring | [About OpenShift monitoring][overview], [Preparing to configure UWM][uwm-prep], [Storing data (core)][core-storage], [Storing data (UWM)][uwm-storage] |
| Cluster Observability Operator | [Installing COO][coo-install], [Monitoring UI plugin][coo-ui], [Perses dashboards][perses] |
| Tempo | [Installing the Tempo Operator][install], [Permissions and tenants][perms], [Configuring Tempo][configure] |
| OpenTelemetry | [Installing the Red Hat build of OpenTelemetry][otel-install] |

## Related skills

- `rhoai-observability`: the DSCI monitoring and traces blocks and the stack that
  OpenShift AI generates in `redhat-ods-monitoring`.
- `ocp-web-console`: the console plugin list and console dashboard ConfigMaps (the GPU
  dashboard is one, not a PersesDashboard).
- `rhoai-maas-governance`: the showback data behind the MaaS dashboards.
- `ocp-authentication-identity-providers`: groups and SubjectAccessReview checks.

[overview]: https://docs.redhat.com/en/documentation/openshift_container_platform/5.0/observe-observability_monitoring_stack
[core-storage]: https://docs.redhat.com/en/documentation/monitoring_stack_for_red_hat_openshift/5.0/configure-monitoring_store_and_record_data_for_core_platform_monitoring
[uwm-prep]: https://docs.redhat.com/en/documentation/monitoring_stack_for_red_hat_openshift/5.0/configure-monitoring_prepare_to_configure_user_workload_monitoring_stack
[uwm-storage]: https://docs.redhat.com/en/documentation/monitoring_stack_for_red_hat_openshift/5.0/configure-monitoring_store_and_record_data_for_user_workload_monitoring
[coo-install]: https://docs.redhat.com/en/documentation/red_hat_openshift_cluster_observability_operator/1-latest/install-installing_the_cluster_observability_operator
[coo-ui]: https://docs.redhat.com/en/documentation/red_hat_openshift_cluster_observability_operator/1-latest/extend-monitoring_ui_plugin
[perses]: https://docs.redhat.com/en/documentation/red_hat_openshift_cluster_observability_operator/1-latest/extend-perses_dashboard
[install]: https://docs.redhat.com/en/documentation/red_hat_openshift_distributed_tracing_platform/3.11/install-distr_tracing_tempo_installing
[perms]: https://docs.redhat.com/en/documentation/red_hat_openshift_distributed_tracing_platform/3.11/install-distr_tracing_tempo_configuring_permissions_tenants
[configure]: https://docs.redhat.com/en/documentation/red_hat_openshift_distributed_tracing_platform/3.11/reference-distr_tracing_tempo_config_default
[otel-install]: https://docs.redhat.com/en/documentation/red_hat_build_of_opentelemetry/3.11/install-otel_installing
[loki-install]: https://docs.redhat.com/en/documentation/red_hat_openshift_logging/6.7/install-install_the_loki_operator
