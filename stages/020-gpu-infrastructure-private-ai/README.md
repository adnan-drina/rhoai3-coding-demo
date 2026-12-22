# Stage 020: GPU Infrastructure for Private AI

## Why This Matters

Before teams can build or serve AI models, the platform must make scarce GPU capacity available in a controlled way. A GPU worker costs materially more than a CPU worker, and demand will always exceed supply once multiple teams start building AI workloads.

The enterprise problem is not just "add a GPU node." Platform teams need to decide who can use GPUs, how much capacity each team can consume, and which work gets admitted first. Data scientists should not have to understand node taints, tolerations, device-plugin labels, or queue objects to get started.

This stage turns the GPU into a platform service. Data scientists select a hardware profile from the RHOAI dashboard; the platform handles node placement, taint toleration, quota enforcement, and admission control transparently.

## Architecture

```
AWS GPU MachineSets from Git → GPU nodes (NVIDIA RTX PRO 6000 Blackwell on g7e.2xlarge, L40S on g6e.2xlarge)
   │
   ▼
NFD Operator → NodeFeatureDiscovery → node hardware feature labels
   │
   ▼
NVIDIA GPU Operator → driver, toolkit, GFD, DCGM, device plugin
   │
   ▼
device plugin: 1 physical GPU → 1 schedulable nvidia.com/gpu unit (no time-slicing)
   │
   ▼
Red Hat build of Kueue → ResourceFlavor (nvidia.com/gpu.product) → ClusterQueue (sized from the nodes) → LocalQueue
   │
   ▼
RHOAI Hardware Profiles → CPU Default / NVIDIA L40S / NVIDIA RTX PRO 6000
   │
   ▼
Data scientist selects governed capacity from the RHOAI dashboard
```

Stage 030 uses this capacity to serve a private LLM. Stage 040 exposes validated model access through Models-as-a-Service.

## Demo

### Hardware Profile Selection

The workbench creation form exposes GPU capacity as simple dropdown choices — no node taints or tolerations required.


### Kueue ClusterQueues

The CPU queue supports workbenches; `cq-gpu-rtxpro6000` (RTX PRO 6000) and `cq-gpu-reserved-demo` (L40S) provide exclusive GPUs for model-serving consumers, each through its own LocalQueue in `demo-sandbox`, `internal-models` and `evaluated-models`. Each GPU queue holds as many GPUs as the Ready GPU nodes of that type provide.


## What This Stage Adds

The GPU-as-a-Service layer on top of the Stage 010 base platform.

- **GPU MachineSets** — four Machine API MachineSets in Git create the GPU nodes on AWS: `gpu-rtxpro6000-a` (`g7e.2xlarge`, starts at one node), `gpu-rtxpro6000-b` and `-c` (start at zero, for when zone `a` has no capacity) and `gpu-l40s-a` (`g6e.2xlarge`, starts at one node), each with a 200 GB root disk and the taint `nvidia.com/gpu:NoSchedule`. `deploy.sh` copies the cluster-specific provider fields from the cluster's CPU worker MachineSet in the same zone
- **GPU types** — the stage makes the GPU nodes usable and governed. The default GPU type is the NVIDIA RTX PRO 6000 Blackwell Server Edition (96 GB, FP8 and NVFP4 tensor cores), chosen by the 2026-10-13 serving study; the NVIDIA L40S (48 GB) is the second supported type
- **Node Feature Discovery** — NFD Operator (`stable` channel, Automatic approval) publishes hardware feature labels; GPU Feature Discovery within the GPU Operator adds NVIDIA-specific labels used for Kueue placement
- **NVIDIA GPU Operator** — certified operator (`v26.7` channel, Automatic updates within the channel, driver 595.91.07 supports Blackwell) installs driver stack, container toolkit, GFD, DCGM exporter, and device plugin; each GPU is one schedulable `nvidia.com/gpu` unit with no time-slicing
- **GPU in the OpenShift console** — the pinned **NVIDIA DCGM Exporter Dashboard** under **Observe → Dashboards**; the DCGM exporter collects its default metrics plus the pre-4.9 names the dashboard queries
- **Red Hat build of Kueue** — standalone operator (`stable-v1.5` channel, Automatic approval); the Stage 010 DataScienceCluster declares the integration `kueue.managementState: Unmanaged` with `autoCreateQueues: false`, and Kueue reports Ready once this operator runs; the existing Red Hat cert-manager installation is reused as a prerequisite
- **Queue topology** — one CPU ResourceFlavor and one ResourceFlavor per GPU type (`gpu-l40s`, `gpu-rtxpro6000`), each selecting only its GPU product by the GPU Feature Discovery label `nvidia.com/gpu.product` and tolerating the `nvidia.com/gpu` taint; one ClusterQueue per GPU type (`cq-gpu-reserved-demo` for L40S, `cq-gpu-rtxpro6000`) because a hardware profile names one LocalQueue and Kueue picks the first fitting flavor inside a ClusterQueue. The GPU queue quotas are zero in Git; `deploy.sh` sets them to the GPUs, CPU and memory of the Ready GPU nodes
- **RHOAI Hardware Profiles** — CPU Default, NVIDIA L40S and NVIDIA RTX PRO 6000 Queue-type profiles turn queue and resource choices into dashboard-friendly dropdown selections; the flavor, not the profile, places the workload (RHOAI 3.5, Manage workloads with Kueue)

## What To Notice And Why It Matters

- **One model per card** — this project uses exclusive cards to leave memory available for its selected model weights and inference runtime; it does not demonstrate GPU time-slicing
- **CPU queue sizing** — `cq-cpu-default` provides cpu: 40, memory: 128Gi, sized for the CPU model plane (reranker, embedding InferenceServices, workbenches)
- **Git owns the pool shape, the administrator owns the size** — Git declares each GPU pool's instance type, disk, labels and taint; Argo CD ignores the replica count, so an administrator scales a pool with `oc scale machineset` and GPUs are paid for only while needed. Kueue and the GPU Operator select GPU nodes by NVIDIA's standard labels, not by MachineSet. After the GPU nodes change, re-running `deploy.sh` re-sizes the queues
- **One DataScienceCluster** — Stage 020 changes no DataScienceCluster field; it installs the operator that the Stage 010 declaration waits for, and `deploy.sh` checks that Kueue is declared `Unmanaged`

## How Red Hat And Open Source Make It Work

The OpenShift Machine API creates the GPU nodes from MachineSets in Git. Node Feature Discovery publishes hardware facts. The NVIDIA GPU Operator installs the driver stack and exposes GPU capacity to Kubernetes. The Red Hat build of Kueue turns that capacity into quota-controlled queues with admission control and fair sharing. Red Hat OpenShift AI hardware profiles present those queues as simple dashboard choices so data scientists never interact with node-level scheduling primitives.

## Trust Boundaries

| Boundary | Control |
|----------|---------|
| GPU access | Workloads reach a GPU node through a Kueue ResourceFlavor, which selects the GPU product and tolerates the `nvidia.com/gpu` taint; the GPU MachineSets taint their nodes, so only those workloads land there |
| Quota enforcement | Kueue ClusterQueues bound by nominal quota — workloads exceeding quota are queued, not rejected silently |
| Isolation | `cq-gpu-reserved-demo` has no cohort; its GPU allocation cannot be borrowed by other queues |
| Capacity | Each GPU queue admits at most the GPUs its type provides; models give their GPU back by scaling to zero or with the `serving.kserve.io/stop` annotation |

## Red Hat Products Used

| Product | Version/Channel |
|---------|-----------------|
| Red Hat OpenShift Container Platform | 5.0 |
| Red Hat OpenShift AI Self-Managed | stable-3.6 (hardware profiles, Kueue integration) |
| Node Feature Discovery Operator | stable, Automatic |
| NVIDIA GPU Operator (certified) | v26.7, Automatic |
| Red Hat build of Kueue | stable-v1.5, Automatic |

## Open Source Projects To Know

| Project | Role |
|---------|------|
| Kueue | Kubernetes-native job queuing and quota management |
| NVIDIA GPU Operator | Driver stack, device plugin, DCGM exporter |
| Node Feature Discovery | Hardware label publisher |
| NVIDIA GPU Feature Discovery | GPU-specific label publisher (within GPU Operator) |

## Deploy And Validate

The stage is deployed as five Argo CD Applications that track `GIT_REPO_BRANCH` (default `main`): `020-gpu-machinesets` (the GPU MachineSets), `020-node-feature-discovery`, `020-nvidia-gpu-operator`, `020-kueue` and `020-gpu-quotas` (Kueue queues and hardware profiles). It requires an AWS cluster: `deploy.sh` first copies the provider fields of each zone's CPU worker MachineSet into a Kustomize patch on `020-gpu-machinesets`. It then waits for a GPU node to advertise `nvidia.com/gpu` (`GPU_WAIT_SECONDS`, default 1800) and fails when none does, sizes the GPU queues from those nodes and warns when no RTX PRO 6000 node exists.

```bash
# Deploy; re-run after a GPU MachineSet is scaled to re-size the GPU queues
./stages/020-gpu-infrastructure-private-ai/deploy.sh

# Native readiness (GPU Machines ready, GPU nodes Ready with labelled GPUs, queue quotas equal to them)
./stages/020-gpu-infrastructure-private-ai/validate.sh --readiness

# Read-only native CUDA validator and per-node DCGM checks
./stages/020-gpu-infrastructure-private-ai/validate.sh --functional
```

Global hardware profiles require their named LocalQueue in each consuming project. This stage creates those queues in `demo-sandbox`; other projects need an explicit queue setup before selecting these profiles. With `disableKueue: false`, a project created from the OpenShift AI dashboard gets the Kueue label and a default LocalQueue from the dashboard itself, whatever the DataScienceCluster's `autoCreateQueues` says. See [Operations](../../docs/OPERATIONS.md#stage-020) for queue admission and GPU dashboard acceptance.

Administrators open **Observe → Dashboards** and select **NVIDIA DCGM Exporter Dashboard** to inspect GPU temperature, power, clocks, utilization, framebuffer memory and tensor activity. Use the AI administrator account for cluster GPU metrics. Idle GPUs may correctly report zero utilization; this stage does not generate load just to populate charts. In the OpenShift AI dashboard, the **GPUaaS Infrastructure** page (flag `gpuaas`, on by default in RHOAI 3.6) shows cluster GPU capacity, accelerator utilization and, on its **Cluster queue utilization** tab, how full each Kueue ClusterQueue is. Its **Workloads** tab, a Technology Preview in 3.6 ([release notes](https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/whats_new-red_hat_openshift_ai_3_6_release_notes)), lists workbenches, train jobs, Ray jobs and inference services with their Kueue admission status.

## References

| Source | Role |
|--------|------|
| [RHOAI 3.6 - Set up hardware profiles and accelerators](https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/configure-header_set_up_hardware_profiles_and_accelerators) | NVIDIA GPU enablement and hardware profiles |
| [RHOAI 3.6 - Manage workloads at scale](https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/administer-managing_workloads_with_kueue) | Kueue integration posture |
| [RHOAI 3.6 - Manage distributed workloads](https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/administer-managing_distributed_workloads) | ResourceFlavor, ClusterQueue, LocalQueue concepts |
| [OCP 5.0 - Compute machine management](https://docs.redhat.com/en/documentation/openshift_container_platform/5.0/plan-machine_managing_compute_machines) | GPU MachineSets on AWS |
| [OCP 5.0 - Node Feature Discovery](https://docs.redhat.com/en/documentation/openshift_container_platform/5.0/configure-psap_node_feature_discovery_operator__discover_and_label_hardware_features_on_nodes) | NFD Operator and hardware feature labels |

## Next Stage

[Stage 030: Private Model Serving](../030-private-model-serving/) proves that a real LLM can be served on this governed GPU capacity — turning accelerator infrastructure into a working model endpoint before MaaS governance is introduced.

Operator installation uses native Automatic approval on the selected channels; no Subscription pins a CSV. See [Fresh operator deployment](../../docs/OPERATIONS.md#fresh-operator-deployment) for compatible-version checks, rolling-channel limits and the standard cluster-credential prerequisite.
