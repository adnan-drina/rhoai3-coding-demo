---
name: rhoai-nvidia-gpu-accelerators
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: rhoai
  skill-group: "RHOAI Platform"
description: >
  Use when changing or debugging GPU enablement in Stage 020: Node Feature
  Discovery (020-node-feature-discovery), the NVIDIA GPU Operator and its
  ClusterPolicy, DCGM metrics and the GPU console plugin
  (020-nvidia-gpu-operator), or a GPU node that does not advertise
  nvidia.com/gpu.
---

# NVIDIA GPU enablement

Two Stage 020 Applications make a GPU node usable: `020-node-feature-discovery`
labels the hardware, `020-nvidia-gpu-operator` installs the driver stack and
its observability. Their READMEs explain the design for people:
`gitops/stages/020-gpu-infrastructure-private-ai/020-node-feature-discovery/README.md` and
`gitops/stages/020-gpu-infrastructure-private-ai/020-nvidia-gpu-operator/README.md`.

## When to use

- A change touches `gitops/stages/020-gpu-infrastructure-private-ai/020-node-feature-discovery/` or `gitops/stages/020-gpu-infrastructure-private-ai/020-nvidia-gpu-operator/`.
- A GPU node lacks `feature.node.kubernetes.io/pci-10de.present`, the driver, or allocatable `nvidia.com/gpu`.
- GPU metrics are missing in the console, the DCGM dashboard or an OpenShift AI dashboard.
- The NFD or GPU Operator release family moves.

## Repo decisions

Paths are relative to `gitops/stages/020-gpu-infrastructure-private-ai/` unless they start with `gitops/`, `stages/`, `scripts/`, `docs/` or `.agents/`.

| Decision | Where in Git | Official section |
|---|---|---|
| NVIDIA only. NFD is its own Application and deploys before the GPU Operator (`demo.rhoai.io/deploy-order`) | `gitops/applications/020-node-feature-discovery.yaml`, `gitops/applications/020-nvidia-gpu-operator.yaml` | [Enable NVIDIA GPUs][nvidia] |
| NFD Operator from `redhat-operators` with Automatic approval, in `openshift-nfd`. The Namespace carries `openshift.io/cluster-monitoring: "true"` and the OperatorGroup targets it | `020-node-feature-discovery/subscription.yaml`, `020-node-feature-discovery/namespace.yaml`, `020-node-feature-discovery/operatorgroup.yaml` | [Node Feature Discovery Operator][nfd] |
| `OPERATOR_POLICY["nfd"]` bounds the NFD release family. It is also the Git pin of the OpenShift documentation version in the doc map | `scripts/lib.sh`, `.agents/references/red-hat-doc-map.yaml` | none |
| One `NodeFeatureDiscovery` `nfd-instance`. `spec.operand.image` is pinned by digest and must equal the installed CSV's operand image; `validate.sh` fails when they differ | `020-node-feature-discovery/nodefeaturediscovery.yaml` | [Node Feature Discovery Operator][nfd] |
| The worker publishes vendor-only PCI labels (`deviceLabelFields: [vendor]`), which gives `pci-10de.present` for NVIDIA. The whitelist keeps class `03`, the display controllers | `020-node-feature-discovery/nodefeaturediscovery.yaml` (`workerConfig`) | [Node Feature Discovery Operator][nfd] |
| GPU Operator `gpu-operator-certified` from `certified-operators` with Automatic approval. The channel is in the Subscription; the qualified channel and minimum are `OPERATOR_POLICY["gpu-operator-certified"]` | `020-nvidia-gpu-operator/subscription.yaml`, `scripts/lib.sh` | [Enable NVIDIA GPUs][nvidia] |
| `ClusterPolicy` `gpu-cluster-policy` is the operator's default example plus a toleration for the `nvidia-gpu-only` taint, the DCGM ServiceMonitor, and sandbox workloads off. Field detail is NVIDIA's: see the component README | `020-nvidia-gpu-operator/cluster-policy.yaml` | [Enable NVIDIA GPUs][nvidia] |
| The driver is built with the OpenShift Driver Toolkit (`operator.use_ocp_driver_toolkit`), so its DaemonSet is named per RHCOS version. `validate.sh` finds it through the NFD label `feature.node.kubernetes.io/system-os_release.OSTREE_VERSION` | `020-nvidia-gpu-operator/cluster-policy.yaml`, `stages/020-gpu-infrastructure-private-ai/validate.sh` | [Driver Toolkit][dtk] |
| No time slicing and no MIG partitioning (`mig.strategy: single`, no device plugin config): one card is one `nvidia.com/gpu`, one model per card | `020-nvidia-gpu-operator/cluster-policy.yaml` | [GPU time slicing][timeslice], [NVIDIA GPU architecture][ocp-gpu] |
| The DCGM exporter reads a metric list from Git (`dcgmExporter.config.name`): the exporter defaults plus the older metric names that the console plugin, the dashboards and `validate.sh --functional` still query. A PrometheusRule records the old names that share a DCGM field with a default | `020-nvidia-gpu-operator/dcgm-metrics/` | none: see the component README, "DCGM metric list" |
| The GPU console plugin and the DCGM console dashboard belong to this Application. The plugin is enabled in the console plugin list that `010-console-observability` owns, not by a patch | `020-nvidia-gpu-operator/console-plugin/`, `020-nvidia-gpu-operator/console-dashboard/`, `gitops/stages/010-openshift-ai-platform-foundation/010-console-observability/console-plugins.yaml` | none |
| GPU utilization for the OpenShift AI dashboards comes from the ServiceMonitor `accelerator-gpu-utilization`, a workaround listed in `BACKLOG.md`. `rhods-admins` is bound to the monitoring Role `cluster-monitoring-metrics-api` | `020-nvidia-gpu-operator/rhoai-monitoring/`, `020-nvidia-gpu-operator/rolebinding-gpu-metrics-admins.yaml` | skill `rhoai-observability` |
| The `migration-gpu-status` ConfigMap delete and dashboard restart of the NVIDIA procedure are not automated. Look for the ConfigMap after an upgrade from an earlier release | `docs/OPERATIONS.md#stage-020` | [Enable NVIDIA GPUs][nvidia] |
| The GPU pools (instance type, pool label, taint, root disk, replicas) are the MachineSets of `020-gpu-machinesets`: skill `ocp-machine-management` | `020-gpu-machinesets/` | none |

## Procedure

1. Change the manifests in Git. When an NFD minor ships with a new OpenShift minor, move `OPERATOR_POLICY["nfd"]` and the `docs_version` of the products the map pins to it in one change: `python3 .agents/tools/check-doc-links.py --versions` lists them and the checker reports `PIN-MISMATCH` until they agree.
2. After an Automatic NFD operator update, copy the operand image of the new CSV (`NODE_FEATURE_DISCOVERY_IMAGE`) into `spec.operand.image`. `validate.sh` fails until they match.
3. Deploy and validate:

   ```bash
   ./stages/020-gpu-infrastructure-private-ai/deploy.sh
   ./stages/020-gpu-infrastructure-private-ai/validate.sh
   ./stages/020-gpu-infrastructure-private-ai/validate.sh --functional
   ```

   The default run checks the three operator CSVs, NFD and its operand image, the `ClusterPolicy`, the validator and DCGM DaemonSets, the metric list and the console plugin, one driver DaemonSet per GPU node, and one GPU plus the taint on every Ready GPU node. `--functional` adds the CUDA vectorAdd result and a DCGM scrape per node. The GPU node checks fail by design while the pools are at zero.
4. By hand, after the cluster guard in root `AGENTS.md`:

   ```bash
   oc get nodefeaturediscovery nfd-instance -n openshift-nfd -o jsonpath='{.status.conditions[?(@.type=="Available")].status}{"\n"}'
   oc get clusterpolicy gpu-cluster-policy -o jsonpath='{.status.state}{"\n"}'
   oc get nodes -L feature.node.kubernetes.io/pci-10de.present -L nvidia.com/gpu.present
   oc get nodes -l node-role.kubernetes.io/gpu -o custom-columns='NAME:.metadata.name,GPU:.status.allocatable.nvidia\.com/gpu'
   oc get configmap -A --field-selector metadata.name=migration-gpu-status
   ```

## Pitfalls

- Changing the taint key means changing the `ClusterPolicy` tolerations, both GPU ResourceFlavors (`020-gpu-quotas/queues/gpu-*.yaml`), the MachineSet generator and the taint check in `validate.sh` together.
- With the pools at zero the `ClusterPolicy` still reports `ready`, and no node carries a GPU label. Scale a pool before judging the operator (`ocp-machine-management`). No GPU node at all is a MachineSet question, not an operator one.
- The `nfd-worker` DaemonSet runs on every node, control plane included. A node without a worker pod has no feature labels.
- A custom DCGM metric list replaces the exporter defaults, and the exporter exports one name per DCGM field: the first row wins without a warning. After an exporter update follow `docs/TROUBLESHOOTING.md#gpu-metrics-empty-after-a-gpu-operator-update-dcgm-names-renamed`.
- Kernel Module Management is not installed and not needed: the GPU Operator builds the driver. A verification list in [Enable accelerators][accel] that names it does not make it a prerequisite here ([Kernel Module Management Operator][kmm]).

## Official documentation

| Topic | Section |
|---|---|
| Enablement order and verification | [Enable NVIDIA GPUs][nvidia], [Enable accelerators][accel], [install guide][accel-install] |
| NFD | [Node Feature Discovery Operator][nfd] |
| Driver build | [Driver Toolkit][dtk]; not used: [Kernel Module Management Operator][kmm] |
| GPU sharing (not used) | [GPU time slicing][timeslice], [NVIDIA GPU architecture][ocp-gpu] |

The `ClusterPolicy` fields, the console dashboard and the console plugin are documented by NVIDIA and upstream projects; the component README links them.

## Related skills

`ocp-machine-management` (GPU pools and scaling), `rhoai-kueue-workload-management` (flavors, queues and hardware profiles), `rhoai-observability` (OpenShift AI dashboards), `rhoai-troubleshoot` (live diagnosis).

[nvidia]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_accelerators/index#enabling-nvidia-gpus_accelerators
[accel]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_accelerators/index#enabling-accelerators_accelerators
[accel-install]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/installing_and_uninstalling_openshift_ai_self-managed/index#enabling-accelerators_install
[timeslice]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_accelerators/index#about-gpu-time-slicing_accelerators
[nfd]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/specialized_hardware_and_driver_enablement/index#psap-node-feature-discovery-operator
[dtk]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/specialized_hardware_and_driver_enablement/index#driver-toolkit
[kmm]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/specialized_hardware_and_driver_enablement/index#kernel-module-management-operator
[ocp-gpu]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/hardware_accelerators/index#nvidia-gpu-architecture
