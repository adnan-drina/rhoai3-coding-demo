# Red Hat build of Kueue (`020-kueue`)

This Application installs the Red Hat build of Kueue Operator. The Stage 010 DataScienceCluster declares the OpenShift
AI Kueue integration `Unmanaged`, the mode in which OpenShift AI uses that operator. Kueue then admits workloads against the quotas
that `020-gpu-quotas` defines. OpenShift AI hardware profiles, workbenches and model servers in Stages 030 to 050
consume it.

| | |
|---|---|
| Argo CD Application | `020-kueue` ([manifest](../../../applications/020-kueue.yaml)) |
| Deployed by | [`stages/020-gpu-infrastructure-private-ai/deploy.sh`](../../../../stages/020-gpu-infrastructure-private-ai/deploy.sh) (deploy-order 2) |
| Validated by | [`stages/020-gpu-infrastructure-private-ai/validate.sh`](../../../../stages/020-gpu-infrastructure-private-ai/validate.sh) (operator policy, `kueue-operator current CSV Succeeded`, `Kueue Unmanaged with autoCreateQueues=false`, `Native Kueue Available with fresh owned controller`) |
| Sync | Automated, prune and self-heal; `SkipDryRunOnMissingResource`, `RespectIgnoreDifferences`; Server-Side Diff by compare-options annotation; retry 10, 5s to 3m |
| Depends on | Stage 010 `DataScienceCluster` `default-dsc`, which must declare Kueue `Unmanaged` (checked by `deploy.sh`); the cert-manager Operator (checked by `deploy.sh`); namespace `redhat-ods-applications` (Stage 010) |
| Used by | `020-gpu-quotas` (Kueue CRDs and controller); Stage 010 `demo-sandbox` namespace label `kueue.openshift.io/managed`; Stage 040/050 LocalQueues and model servers |

## Why

OpenShift AI 3.5 manages workloads with the Red Hat build of Kueue. The `Unmanaged` Kueue management state
requires that operator to be installed and running; the older `Managed` state is deprecated and incompatible with
it [1]. When `Unmanaged` is set, the OpenShift AI Operator creates the default `Kueue` custom resource if none
exists [1]. The Red Hat build of Kueue needs the cert-manager Operator and runs in `openshift-kueue-operator` [2].

The DSC field is declared by Stage 010, which owns `default-dsc` with every component in its final state. Kueue
reports Ready once this stage has installed the operator. Stage 020 adds the operator only, so no two Applications
own the same object.

## What

Operator installation:

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| Namespace | `openshift-kueue-operator` | cluster-scoped | Operator namespace, label `openshift.io/cluster-monitoring: "true"` |
| OperatorGroup | `openshift-kueue-operator` | `openshift-kueue-operator` | No `targetNamespaces` (all namespaces), `upgradeStrategy: Default` |
| Subscription | `kueue-operator` | `openshift-kueue-operator` | Channel `stable-v1.5`, `redhat-operators`, Automatic approval (sync-wave 1) |

Objects not in Git:

| Kind | Name | Owner |
|---|---|---|
| Kueue | `cluster` | Created by the OpenShift AI Operator when the DSC says `Unmanaged` (annotation `platform.opendatahub.io/instance.name: default-kueue`) |
| Deployment | `kueue-controller-manager` | Red Hat build of Kueue Operator, owned by the `Kueue` CR |
| CSV, CRDs (`kueue.x-k8s.io`, `kueue.openshift.io`) | | OLM |
| Subscription `openshift-cert-manager-operator` | namespace `cert-manager-operator` | OLM dependency resolution; not tracked by any Application |

## How

- **Installation.** Channel `stable-v1.5`, Automatic approval, no `startingCSV`.
  `check_operator_policy` in `scripts/lib.sh` requires the 1.5 release family, at least `1.5.0`.
- **cert-manager.** The component does not declare cert-manager. `deploy.sh` refuses to continue unless a
  `cert-manager-operator` CSV is `Succeeded` and the `certificates.cert-manager.io` CRD is `Established`; the
  `Kueue` status reports `CertManagerAvailable`.
- **DataScienceCluster.** Stage 010 declares `spec.components.kueue` with `managementState: Unmanaged` and
  `autoCreateQueues: false`. `deploy.sh` stops unless the live DSC says `Unmanaged`.
- **`autoCreateQueues: false`.** OpenShift AI then does not create a default ClusterQueue and LocalQueue per
  managed namespace. This is the documented choice for strict quota control; all queues come from
  `020-gpu-quotas` and the consuming stages [1]. It does not cover the dashboard: with `disableKueue: false`, a project
  created from the OpenShift AI dashboard gets the Kueue label and a default LocalQueue from the dashboard.
- **Kueue CR.** Not declared here: OpenShift AI creates it [1]. On this cluster it is named `cluster` with
  frameworks Deployment, Pod, PyTorchJob, RayCluster, RayJob, SparkApplication, StatefulSet and TrainJob.
- **ignoreDifferences.** None on this Application.
- **Secrets.** None.
- **Cluster-specific values.** None.

## Validation

`validate.sh` checks: Subscription Automatic and current CSV `Succeeded`; `default-dsc` has kueue
`Unmanaged`, `autoCreateQueues` false, reports `KueueReady` and is current; exactly one `Kueue` CR is `Available` and
`CertManagerAvailable`, not `Degraded` or `Progressing`, with a fully ready `kueue-controller-manager` it owns.

```bash
oc get datasciencecluster default-dsc -o jsonpath='{.spec.components.kueue}{"\n"}'
oc get kueues.kueue.openshift.io cluster -o jsonpath='{range .status.conditions[*]}{.type}={.status} {end}{"\n"}'
```

## Alignment with official guidance

| Topic | Official guidance (link) | This repository | Status |
|---|---|---|---|
| Kueue provider | Install the Red Hat build of Kueue Operator; `Managed` is deprecated [1] | Operator installed; DSC `Unmanaged` | Aligned |
| Operator namespace and monitoring | `openshift-kueue-operator` with cluster monitoring enabled [2] | Same, label `openshift.io/cluster-monitoring: "true"` | Aligned |
| cert-manager prerequisite | cert-manager Operator installed and configured [1][2] | Verified by `deploy.sh`, not declared | Aligned |
| `Kueue` CR | Named `cluster` [2]; OpenShift AI creates a default one in `Unmanaged` mode [1] | Left to OpenShift AI | Aligned |
| Queue creation mode | `autoCreateQueues: false` for strict quota control in multitenant GPU environments [1] | `false` | Aligned |
| DSC change method | Set `managementState: Unmanaged` on `default-dsc` [1] | Declared in the Stage 010 DSC manifest | Aligned |
| Dashboard Kueue switch | Set `disableKueue: false` in `OdhDashboardConfig` [1] | Done by Stage 010 (`odhdashboardconfig.yaml`), not here | Aligned |
| Approval | Operator from OperatorHub [2] | Automatic within `stable-v1.5` | Aligned |

## References

1. Managing workloads with Kueue, Managing OpenShift AI, Red Hat OpenShift AI Self-Managed 3.5. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html/managing_openshift_ai/managing-workloads-with-kueue
2. Red Hat build of Kueue, AI workloads, OpenShift Container Platform 4.22. https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/optimize-kueue_overview
