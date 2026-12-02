---
name: ocp-observability
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: ocp
  docs-version: "4.22"
  skill-group: "OpenShift Platform"
description: >
  Use when reviewing or changing cluster monitoring in this repo: the
  cluster-monitoring-config and user-workload-monitoring-config ConfigMaps in
  Stage 010 observability-operators/cluster-monitoring/, the Cluster
  Observability Operator Subscription and its monitoring UIPlugin (Perses in
  Observe > Dashboards), demo-owned ServiceMonitor, PrometheusRule and
  PersesDashboard objects, a Grafana, Grafana Operator or GrafanaDashboard
  proposal (none deployed), or Prometheus disk-pressure and empty-dashboard
  symptoms. Do NOT use for the RHOAI-generated stack in redhat-ods-monitoring
  (use rhoai-observability), traces (use ocp-distributed-tracing) or the
  console plugin list (use ocp-web-console).
---

# OCP observability

Thin skill: repo decisions and pitfalls here, product behavior in the linked
monitoring stack 4.22, Cluster Observability Operator (1-latest) and OCP 4.22
sections. Detailed records:
`gitops/stages/010-openshift-ai-platform-foundation/010-observability-operators/README.md`
and `gitops/stages/010-openshift-ai-platform-foundation/010-console-observability/README.md`.

## When to use

- A change touches `010-observability-operators/cluster-monitoring/`, the COO
  folder, or `010-console-observability/monitoring-uiplugin.yaml`.
- A workload needs scraping, an alert rule, or a console/Perses dashboard.
- A plan mentions Grafana, `GrafanaDashboard`, `GrafanaDatasource` or a
  Grafana Route, or someone follows a "MaaS Grafana ..." troubleshooting entry.
- Prometheus PVCs fill, workers evict pods, or dashboards are empty.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| User workload monitoring enabled (`enableUserWorkload: true`) | `010-observability-operators/cluster-monitoring/cluster-monitoring-config.yaml` | [Preparing to configure UWM][uwm-prep] |
| Platform Prometheus persisted: 7d / 8GB on a 40Gi `gp3-csi` PVC (emptyDir TSDBs caused disk-pressure evictions) | same file | [Storing and recording data (core)][core-storage] |
| UWM Prometheus persisted: 7d / 5GB on a 20Gi `gp3-csi` PVC | `010-observability-operators/cluster-monitoring/user-workload-monitoring-config.yaml` | [Storing and recording data (UWM)][uwm-storage] |
| Both ConfigMaps carry `Prune=false,Delete=false`: removing them from Git never deletes the cluster config | same files | — |
| COO from `stable`, Automatic, namespace `openshift-cluster-observability-operator`, bounded by `check_operator_policy` (minimum in `OPERATOR_POLICY["cluster-observability-operator"]`) | `010-observability-operators/cluster-observability-operator/`, `check_operator_policy` in `scripts/lib.sh` | [Installing COO][coo-install] |
| Perses dashboards through the `UIPlugin` `monitoring` (`type: Monitoring`, `perses.enabled: true`) | `010-console-observability/monitoring-uiplugin.yaml` | [COO UI plugins][coo-ui] |
| Demo-owned scrape and rule objects only: DCGM ServiceMonitor (Stage 020), vLLM serving PrometheusRule (Stage 040) | `gitops/stages/020-gpu-infrastructure-private-ai/020-nvidia-gpu-operator/rhoai-monitoring/`, `gitops/stages/040-governed-models-as-a-service/040-local-models/monitoring/` | [Monitoring overview][overview] |
| Custom dashboards: GPU dashboard as a console dashboard ConfigMap (`console.openshift.io/dashboard: "true"`, `openshift-config-managed`); MaaS cost tabs as `PersesDashboard` (`perses.dev/v1alpha2`), maintained directly as YAML | `gitops/stages/020-gpu-infrastructure-private-ai/020-nvidia-gpu-operator/console-dashboard/`, `gitops/stages/040-governed-models-as-a-service/040-maas-platform/observability/` | [Perses dashboards][perses] |
| No logging stack, Network Observability or power monitoring deployed | — | [Observability overview][obs-overview] |
| No Grafana: no Grafana Operator, instance, datasource or dashboard CR (no `kind: Grafana*` under `gitops/`); new dashboards extend the Perses or console-dashboard paths above. Grafana would be a new, non-Red Hat component: record it in `BACKLOG.md` first | — | [Perses dashboards][perses] |

Paths are relative to `gitops/stages/010-openshift-ai-platform-foundation/` unless they start with `gitops/`, `stages/` or `scripts/`.

## Procedure

1. Change monitoring ConfigMaps, Subscriptions and dashboards in Git only;
   regenerate the PersesDashboard YAML with
   `stages/040-governed-models-as-a-service/showback/generate-dashboards.sh --write`.
2. Deploy and validate Stage 010:
   `./stages/010-openshift-ai-platform-foundation/deploy.sh`,
   `./stages/010-openshift-ai-platform-foundation/validate.sh`,
   `./stages/010-openshift-ai-platform-foundation/validate.sh --component 010-console-observability`.
3. By hand, after the OpenShift safety guard in `AGENTS.md`:

   ```bash
   oc get cm cluster-monitoring-config -n openshift-monitoring -o jsonpath='{.data.config\.yaml}'
   oc get pvc -n openshift-monitoring; oc get pvc -n openshift-user-workload-monitoring
   oc get uiplugin monitoring -o jsonpath='{.spec}{"\n"}'
   oc apply --dry-run=server -k gitops/stages/040-governed-models-as-a-service/040-maas-platform/observability
   ```

## Pitfalls

- Keep `retentionSize` and the PVC size changed together; the repo values
  (8GB/40Gi, 5GB/20Gi) leave headroom. Check [core storage][core-storage]
  before resizing a live Prometheus volume.
- A rolling `stable` channel can deliver a new COO minor; `deploy.sh` fails
  closed until `check_operator_policy` is updated.
- The four `docs/TROUBLESHOOTING.md` "MaaS Grafana ..." entries (Route,
  OAuth 403, 401, No Data) describe a retired Grafana deployment; nothing in
  Git creates those objects, and Grafana docs are not Red Hat product authority.
- Known symptoms: `docs/TROUBLESHOOTING.md#worker-nodes-evict-pods-after-a-cluster-resume-kubenodeeviction`,
  `docs/TROUBLESHOOTING.md#observability-dashboard-shows-no-dashboards-found`,
  `docs/TROUBLESHOOTING.md#usage-dashboard-shows-zeros-or-gaps-limitador-podmonitor-churn`,
  `docs/TROUBLESHOOTING.md#observability-dashboards-show-empty-gpu-inter-token-latency-or-error-rate-panels`.

## Official documentation

| Topic | Section |
|---|---|
| Overview (OCP 4.22) | [Observability overview][obs-overview], [About OpenShift monitoring][overview] |
| Core platform monitoring (monitoring stack 4.22) | [Storing and recording data][core-storage] |
| User workload monitoring (monitoring stack 4.22) | [Preparing to configure UWM][uwm-prep], [Storing and recording data][uwm-storage] |
| Metrics APIs (monitoring stack 4.22) | [Accessing monitoring APIs by using the CLI][metrics-cli] |
| Cluster Observability Operator (1-latest) | [Installing COO][coo-install], [Monitoring UI plugin][coo-ui], [Perses dashboards][perses] |

## Related skills

`rhoai-observability`, `ocp-distributed-tracing`, `ocp-web-console`,
`ocp-storage`.

[obs-overview]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/observability_overview/index#observability-overview
[overview]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/monitoring/index#about-ocp-monitoring
[core-storage]: https://docs.redhat.com/en/documentation/monitoring_stack_for_red_hat_openshift/4.22/html-single/configuring_core_platform_monitoring/index#storing-and-recording-data
[uwm-prep]: https://docs.redhat.com/en/documentation/monitoring_stack_for_red_hat_openshift/4.22/html-single/configuring_user_workload_monitoring/index#preparing-to-configure-the-monitoring-stack-uwm
[uwm-storage]: https://docs.redhat.com/en/documentation/monitoring_stack_for_red_hat_openshift/4.22/html-single/configuring_user_workload_monitoring/index#storing-and-recording-data-uwm
[metrics-cli]: https://docs.redhat.com/en/documentation/monitoring_stack_for_red_hat_openshift/4.22/html-single/accessing_metrics/index#accessing-monitoring-apis-by-using-the-cli
[coo-install]: https://docs.redhat.com/en/documentation/red_hat_openshift_cluster_observability_operator/1-latest/html-single/installing_red_hat_openshift_cluster_observability_operator/index#installing-cluster-observability-operators
[coo-ui]: https://docs.redhat.com/en/documentation/red_hat_openshift_cluster_observability_operator/1-latest/html-single/ui_plugins_for_red_hat_openshift_cluster_observability_operator/index#monitoring-ui-plugin
[perses]: https://docs.redhat.com/en/documentation/red_hat_openshift_cluster_observability_operator/1-latest/html-single/ui_plugins_for_red_hat_openshift_cluster_observability_operator/index#perses-dashboard
