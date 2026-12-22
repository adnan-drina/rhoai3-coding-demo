---
name: rhoai-nvidia-gpu-accelerators
metadata:
  author: rhoai3-coding-demo
  version: 5.0.0
  product: rhoai
  skill-group: "RHOAI Platform"
description: >
  Use when changing or debugging Stage 020 GPU nodes: the AWS GPU MachineSets
  (020-gpu-machinesets) and pool scaling, Node Feature Discovery, the NVIDIA
  GPU Operator, its ClusterPolicy and DCGM metrics, the GPU node label and
  taint, or a GPU node that does not appear or advertise nvidia.com/gpu.
---

# NVIDIA GPU enablement

Three Stage 020 Applications provide a usable GPU node: `020-gpu-machinesets`
creates it, `020-node-feature-discovery` labels the hardware,
`020-nvidia-gpu-operator` installs the driver stack and its observability.
Their READMEs explain the design for people:
`gitops/stages/020-gpu-infrastructure-private-ai/020-gpu-machinesets/README.md`,
`gitops/stages/020-gpu-infrastructure-private-ai/020-node-feature-discovery/README.md` and
`gitops/stages/020-gpu-infrastructure-private-ai/020-nvidia-gpu-operator/README.md`.

`020-gpu-machinesets` holds four Machine API MachineSets in `openshift-machine-api`:
`gpu-rtxpro6000-a` (`g7e.2xlarge`, one node in Git), `gpu-rtxpro6000-b` and `-c`
(zero, for when zone `a` has no capacity) and `gpu-l40s-a` (`g6e.2xlarge`, one
node). Git declares the shape: instance type, 200 GB `gp3` root disk, the labels
`node-role.kubernetes.io/gpu` and `demo.rhoai.io/gpu-pool`, the taint
`nvidia.com/gpu:NoSchedule`. The Stage 020 `deploy.sh` (`machineset_patches`)
copies the cluster-specific provider fields (infrastructure ID, AMI, subnet,
security groups, IAM profile, tags, user data, `osstream` label) from the
cluster's active AWS CPU worker MachineSet in the same zone and passes them as
Kustomize patches on the Application, so the stage needs an AWS cluster. Argo CD
ignores `/spec/replicas`, so operators scale a pool with `oc scale machineset`,
and `Prune=false,Delete=false` keeps a MachineSet when it leaves Git.

## When to use

- A change touches `gitops/stages/020-gpu-infrastructure-private-ai/020-gpu-machinesets/` or `machineset_patches` in `stages/020-gpu-infrastructure-private-ai/deploy.sh`, a GPU Machine stays `Provisioning`, or a GPU pool must be scaled.
- A change touches `gitops/stages/020-gpu-infrastructure-private-ai/020-node-feature-discovery/` or `gitops/stages/020-gpu-infrastructure-private-ai/020-nvidia-gpu-operator/`.
- A GPU node lacks `feature.node.kubernetes.io/pci-10de.present`, the driver, or allocatable `nvidia.com/gpu`.
- GPU metrics are missing in the DCGM console dashboard or an OpenShift AI dashboard.
- A change touches how workloads select or tolerate GPU nodes (`nvidia.com/gpu.product`, the `nvidia.com/gpu` taint).
- The NFD or GPU Operator release family moves.

## Repo decisions

Paths are relative to `gitops/stages/020-gpu-infrastructure-private-ai/` unless they start with `gitops/`, `stages/`, `scripts/`, `docs/` or `.agents/`.

| Decision | Where in Git | Official section |
|---|---|---|
| NVIDIA only. NFD is its own Application and deploys before the GPU Operator (`demo.rhoai.io/deploy-order`) | `gitops/applications/020-node-feature-discovery.yaml`, `gitops/applications/020-nvidia-gpu-operator.yaml` | [Enable NVIDIA GPUs][nvidia] |
| NFD Operator from `redhat-operators` with Automatic approval, in `openshift-nfd`. The Namespace carries `openshift.io/cluster-monitoring: "true"` and the OperatorGroup targets it | `020-node-feature-discovery/subscription.yaml`, `020-node-feature-discovery/namespace.yaml`, `020-node-feature-discovery/operatorgroup.yaml` | [Node Feature Discovery Operator][nfd] |
| `OPERATOR_POLICY["nfd"]` bounds the NFD release family. It is also the Git pin of the OpenShift documentation version in the doc map | `scripts/lib.sh`, `.agents/references/red-hat-doc-map.yaml` | none |
| One `NodeFeatureDiscovery` `nfd-instance` with no `spec.operand.image`: the operator runs its own operand image, which each Automatic update moves | `020-node-feature-discovery/nodefeaturediscovery.yaml` | [Node Feature Discovery Operator][nfd] |
| The worker publishes vendor-only PCI labels (`deviceLabelFields: [vendor]`), which gives `pci-10de.present` for NVIDIA. The whitelist keeps class `03`, the display controllers | `020-node-feature-discovery/nodefeaturediscovery.yaml` (`workerConfig`) | [Node Feature Discovery Operator][nfd] |
| GPU Operator `gpu-operator-certified` from `certified-operators` with Automatic approval. The channel is in the Subscription; the qualified channel and minimum are `OPERATOR_POLICY["gpu-operator-certified"]` | `020-nvidia-gpu-operator/subscription.yaml`, `scripts/lib.sh` | [Enable NVIDIA GPUs][nvidia] |
| `ClusterPolicy` `gpu-cluster-policy` is the operator's default example with the `nvidia.com/gpu` toleration only, the DCGM ServiceMonitor, and sandbox workloads off. Field detail is NVIDIA's: see the component README | `020-nvidia-gpu-operator/cluster-policy.yaml` | [Enable NVIDIA GPUs][nvidia] |
| The driver is built with the OpenShift Driver Toolkit (`operator.use_ocp_driver_toolkit`), so its DaemonSet is named per RHCOS version. `validate.sh` finds it through the NFD label `feature.node.kubernetes.io/system-os_release.OSTREE_VERSION` | `020-nvidia-gpu-operator/cluster-policy.yaml`, `stages/020-gpu-infrastructure-private-ai/validate.sh` | [Driver Toolkit][dtk] |
| No time slicing and no MIG partitioning (`mig.strategy: single`, no device plugin config): one card is one `nvidia.com/gpu`, one model per card | `020-nvidia-gpu-operator/cluster-policy.yaml` | [GPU time slicing][timeslice], [NVIDIA GPU architecture][ocp-gpu] |
| The DCGM exporter reads a metric list from Git (`dcgmExporter.config.name`): the exporter defaults plus the older metric names that the dashboards and `validate.sh --functional` still query. A PrometheusRule records the old names that share a DCGM field with a default and that the pinned console dashboard uses | `020-nvidia-gpu-operator/dcgm-metrics/` | none: see the component README, "DCGM metric list" |
| The DCGM console dashboard belongs to this Application. No GPU console plugin: the community NVIDIA plugin is unsupported and its image comes from a community registry | `020-nvidia-gpu-operator/console-dashboard/` | none |
| GPU utilization for the OpenShift AI dashboards comes from the ServiceMonitor `accelerator-gpu-utilization`, a workaround listed in `BACKLOG.md`. `rhods-admins` is bound to the monitoring Role `cluster-monitoring-metrics-api` | `020-nvidia-gpu-operator/rhoai-monitoring/`, `020-nvidia-gpu-operator/rolebinding-gpu-metrics-admins.yaml` | skill `rhoai-observability` |
| The `migration-gpu-status` ConfigMap delete and dashboard restart of the NVIDIA procedure are not automated. Look for the ConfigMap after an upgrade from an earlier release | `docs/OPERATIONS.md#stage-020` | [Enable NVIDIA GPUs][nvidia] |
| GPU nodes are selected by NVIDIA's standard keys only: the GPU Feature Discovery label `nvidia.com/gpu.product` (Kueue flavors, `deploy.sh` queue sizing) and the `nvidia.com/gpu:NoSchedule` toleration (`ClusterPolicy`, flavors, `LLMInferenceService`s), never by a MachineSet label. The GPU MachineSets set that taint. Consumers: `git grep -n 'nvidia.com/gpu' -- gitops stages` | `020-gpu-quotas/queues/gpu-*.yaml`, `020-nvidia-gpu-operator/cluster-policy.yaml`, `stages/020-gpu-infrastructure-private-ai/deploy.sh` | [Controlling pod placement onto nodes][placement] |
| Control plane and CPU workers belong to the provisioner. Every stage `deploy.sh` stops in `require_node_sizing` when one is too small; nodes that advertise an NVIDIA GPU are exempt | `scripts/lib.sh` (`REQUIRED_NODE_VCPU`, `REQUIRED_NODE_MEM_GIB`) | none: a project rule |

## Procedure

1. Change the manifests in Git. When an NFD minor ships with a new OpenShift minor, move `OPERATOR_POLICY["nfd"]` and the `docs_version` of the products the map pins to it in one change: `python3 .agents/tools/check-doc-links.py --versions` lists them and the checker reports `PIN-MISMATCH` until they agree.
2. Deploy and validate:

   ```bash
   ./stages/020-gpu-infrastructure-private-ai/deploy.sh
   ./stages/020-gpu-infrastructure-private-ai/validate.sh
   ./stages/020-gpu-infrastructure-private-ai/validate.sh --functional
   ```

   `deploy.sh` waits up to `GPU_WAIT_SECONDS` (default 1800) for a node that advertises `nvidia.com/gpu` with a product label and fails when none appears, pointing at the `020-gpu-machinesets` Machines. The default validation checks that every GPU MachineSet from Git has as many ready Machines as its live replica count (and that one pool is above zero), the three operator CSVs, NFD, the `ClusterPolicy`, the validator and DCGM DaemonSets, the metric list and the legacy-name rule, one driver DaemonSet per GPU node, and that every schedulable GPU node is Ready with allocatable GPUs and a product label; it warns when no node matches a demo GPU flavor. `--functional` adds the CUDA vectorAdd result and a DCGM scrape per node.
3. By hand, after the cluster guard in root `AGENTS.md`:

   ```bash
   oc get machinesets -n openshift-machine-api -L demo.rhoai.io/gpu-pool
   oc get machines -n openshift-machine-api -l machine.openshift.io/cluster-api-machine-role=worker
   oc get nodefeaturediscovery nfd-instance -n openshift-nfd -o jsonpath='{.status.conditions[?(@.type=="Available")].status}{"\n"}'
   oc get clusterpolicy gpu-cluster-policy -o jsonpath='{.status.state}{"\n"}'
   oc get nodes -L feature.node.kubernetes.io/pci-10de.present -L nvidia.com/gpu.present -L nvidia.com/gpu.product
   oc get nodes -l nvidia.com/gpu.present=true -o custom-columns='NAME:.metadata.name,GPU:.status.allocatable.nvidia\.com/gpu,TAINTS:.spec.taints[*].key'
   oc get configmap -A --field-selector metadata.name=migration-gpu-status
   ```

## Pitfalls

- The `ClusterPolicy`, the flavors and the model servers tolerate only `nvidia.com/gpu`. A GPU node with another `NoSchedule` taint gets no driver and never advertises a GPU; the fix is the MachineSet taint in Git, not a new toleration in one consumer. A label or taint set on a node by hand is lost when its Machine is replaced.
- Without GPU nodes the `ClusterPolicy` still reports `ready`, and no node carries a GPU label. No GPU node at all is a Machine question, not an operator one: a Machine with `InsufficientInstanceCapacity` needs another zone's MachineSet scaled up (`docs/TROUBLESHOOTING.md#gpu-nodes-do-not-appear`).
- Syncing `020-gpu-machinesets` without the `deploy.sh` patch creates MachineSets with the placeholder infrastructure ID `infra-id-set-by-deploy`, whose Machines fail. Deploy it only through `deploy.sh`; `gitops-move-applications` carries the patch over.
- GPU Feature Discovery labels a node only after the driver runs, so on a fresh cluster the queue sizing in `deploy.sh` happens after the operators. Do not move the sizing before the wait.
- Model images are 30-36 GB: the MachineSets declare a 200 GB root disk, because one below about 200 GB hits kubelet `DiskPressure` during the first pull (`docs/TROUBLESHOOTING.md#model-image-pull-stalls-on-a-gpu-node`).
- An overloaded control plane shows first as API timeouts. Check the node size, and never lower `REQUIRED_NODE_VCPU` or `REQUIRED_NODE_MEM_GIB` to get a deploy through.
- The `nfd-worker` DaemonSet runs on every node, control plane included. A node without a worker pod has no feature labels.
- A custom DCGM metric list replaces the exporter defaults, and the exporter exports one name per DCGM field: the first row wins without a warning. After an exporter update follow `docs/TROUBLESHOOTING.md#gpu-metrics-empty-after-a-gpu-operator-update-dcgm-names-renamed`.
- Kernel Module Management is not installed and not needed: the GPU Operator builds the driver. A verification list in [Enable accelerators][accel] that names it does not make it a prerequisite here ([Kernel Module Management Operator][kmm]).

## Official documentation

| Topic | Section |
|---|---|
| GPU MachineSets and scaling | [Managing compute machines with the Machine API][machines], [Manually scaling a compute machine set][scale] |
| Enablement order and verification | [Enable NVIDIA GPUs][nvidia], [Enable accelerators][accel], [install guide][accel-install] |
| NFD | [Node Feature Discovery Operator][nfd] |
| Driver build | [Driver Toolkit][dtk]; not used: [Kernel Module Management Operator][kmm] |
| GPU sharing (not used) | [GPU time slicing][timeslice], [NVIDIA GPU architecture][ocp-gpu] |
| Node selection and taints | [Controlling pod placement onto nodes][placement] |

The `ClusterPolicy` fields and the console dashboard are documented by NVIDIA; the component README links them.

## Related skills

`rhoai-kueue-workload-management` (flavors, queues, their sizing and hardware profiles), `rhoai-observability` (OpenShift AI dashboards), `rhoai-troubleshoot` (live diagnosis).

[nvidia]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/working_with_accelerators/index#enabling-nvidia-gpus_accelerators
[accel]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/working_with_accelerators/index#enabling-accelerators_accelerators
[accel-install]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/installing_and_uninstalling_openshift_ai_self-managed/index#enabling-accelerators_install
[timeslice]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/working_with_accelerators/index#about-gpu-time-slicing_accelerators
[machines]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/plan-machine_managing_compute_machines
[scale]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/deploy-shared_machineset_manually_scaling
[nfd]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/configure-psap_node_feature_discovery_operator__discover_and_label_hardware_features_on_nodes
[dtk]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/configure-psap_driver_toolkit
[kmm]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/configure-kmm_about_kmm_2
[ocp-gpu]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/plan-nvidia_gpu_enablement
[placement]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/optimize-nodes_scheduler_node_selectors_pod
