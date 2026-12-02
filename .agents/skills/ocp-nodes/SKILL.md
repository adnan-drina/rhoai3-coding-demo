---
name: ocp-nodes
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: ocp
  docs-version: "4.22"
  skill-group: "OpenShift Platform"
description: >
  Use when reviewing node labels, taints, tolerations and pod placement in this
  repo (GPU label cluster-api/accelerator, taint nvidia-gpu-only:NoSchedule,
  Kueue ResourceFlavor nodeLabels), the node-size gate `require_node_sizing` in
  `scripts/lib.sh`, control-plane or etcd health, backup or encryption
  questions, a proposed MachineConfig, KubeletConfig or custom
  MachineConfigPool, Degraded MachineConfigPools, or DiskPressure,
  KubeNodeEviction and ephemeral-storage evictions on CPU or GPU workers. Do
  NOT use for MachineSet lifecycle and scaling (use ocp-machine-management) or
  Kueue quota design (use rhoai-kueue-workload-management).
---

# OCP nodes

Thin skill: repo decisions and pitfalls here, product behavior in the linked
OpenShift Container Platform 4.22 sections. Detailed records:
`gitops/stages/020-gpu-infrastructure-private-ai/020-gpu-machinesets/README.md` and
`gitops/stages/020-gpu-infrastructure-private-ai/020-gpu-quotas/README.md`.

## When to use

- A workload must land on, or stay off, the GPU workers.
- A change touches a taint, toleration, `nodeSelector` or Kueue flavor
  `nodeLabels`.
- Nodes report `DiskPressure`, pods are `Evicted`, or a deploy stops in
  `require_node_sizing`.
- API-server timeouts, control-plane nodes `NotReady`, etcd alerts, or a
  request for etcd backup, restore, member replacement or encryption.
- A change would add a Machine Config Operator (MCO) resource, or
  MachineConfigPools are not `Updated` or are `Degraded`.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| GPU workers carry `cluster-api/accelerator` (`nvidia-rtxpro6000` or `nvidia-gpu`), `node-role.kubernetes.io/gpu` and `demo.rhoai.io/gpu-pool` labels from the MachineSet template | `020-gpu-machinesets/` | [Controlling pod placement onto nodes (scheduling)][placement] |
| GPU workers are tainted `nvidia-gpu-only:NoSchedule` so non-GPU pods stay off them | `020-gpu-machinesets/` | [Controlling pod placement onto nodes (scheduling)][placement] |
| Tolerations live with the GPU consumers: NVIDIA `ClusterPolicy`, each Kueue GPU `ResourceFlavor` (which also selects its pool by `nodeLabels`), and the Qwen `LLMInferenceService` | `020-nvidia-gpu-operator/cluster-policy.yaml`, `020-gpu-quotas/queues/gpu-rtxpro6000.yaml`, `020-gpu-quotas/queues/gpu-l40s.yaml`, `gitops/stages/040-governed-models-as-a-service/040-local-models/qwen38-27b-llminferenceservice.yaml` | [Controlling pod placement onto nodes (scheduling)][placement] |
| Workloads reach a GPU pool through a Kueue flavor, not a hand-written `nodeSelector` | `020-gpu-quotas/queues/` | [Controlling pod placement onto nodes (scheduling)][placement] |
| Control-plane and CPU workers have a minimum size (GPU nodes exempt), checked first by every stage `deploy.sh`, because an undersized control plane put etcd quorum at risk on 2026-07-20 (function header records it) | `require_node_sizing` in `scripts/lib.sh` | [Working with nodes][nodes], [Recommended etcd practices][etcd-practices] |
| Platform and user-workload Prometheus use PVCs instead of `emptyDir`, to keep TSDB growth off node ephemeral storage | `gitops/stages/010-openshift-ai-platform-foundation/010-observability-operators/cluster-monitoring/` | [Working with nodes][nodes] |
| GPU drivers come from the NVIDIA `ClusterPolicy`, not host extensions or layered images; GPU node disk is sized in the MachineSet (see `ocp-machine-management`), not by kubelet image-GC tuning | `020-nvidia-gpu-operator/cluster-policy.yaml`, `020-gpu-machinesets/` | [Image mode for OpenShift][layering] |
| Not in Git: custom scheduler profile, `PriorityClass`, node tuning, descheduler; etcd configuration, backup schedule or encryption; any MCO resource (`MachineConfig`, `KubeletConfig`, `ContainerRuntimeConfig`, `PinnedImageSet`, custom pool, image mode). Control plane, etcd and MCO pools are provisioner-owned; no script in `scripts/` or `stages/` backs up, restores or replaces etcd | `docs/OPERATIONS.md` (ownership table; core health requires master/worker pools `Updated`, not `Degraded`) | [Overview of etcd][etcd], [Machine configuration overview][mco] |

Paths are relative to `gitops/stages/020-gpu-infrastructure-private-ai/` unless they start with `gitops/`, `scripts/` or `docs/`.

## Procedure

1. Change labels and taints only in the MachineSet template (regenerate with
   `stages/020-gpu-infrastructure-private-ai/machinesets/generate.sh`, see `ocp-machine-management`); add a
   matching toleration to every GPU consumer in the same change.
2. Validate: `./stages/020-gpu-infrastructure-private-ai/validate.sh` checks
   that each Ready GPU node allocates one `nvidia.com/gpu`, has its pool's GPU
   product label and the `nvidia-gpu-only` taint, and that each GPU flavor
   selects exactly its own pool.
3. Read-only checks after the OpenShift safety guard in `AGENTS.md`:

   ```bash
   oc get nodes -L cluster-api/accelerator,demo.rhoai.io/gpu-pool
   oc get clusteroperator etcd kube-apiserver; oc get machineconfigpool
   oc get nodes -o custom-columns=NAME:.metadata.name,TAINTS:.spec.taints
   oc describe node <node> | grep -A6 Conditions:
   oc get --raw /api/v1/nodes/<node>/proxy/stats/summary   # per-pod ephemeral storage
   ```

4. An undersized control plane is resized through the provisioner; never
   lower `REQUIRED_NODE_VCPU` / `REQUIRED_NODE_MEM_GIB` to get a deploy through.
5. Any etcd operation (backup, restore, member replacement, defragmentation,
   encryption) or MCO resource is a high-risk change (`.agents/rules/ocp.md`):
   stop, state the blast radius (drain, reboot, CRI-O reload), get explicit
   user approval, follow the linked 4.22 section verbatim, and record in the
   component README why the default does not work. Prefer a
   [node disruption policy][disruption] over a reboot where the change type
   allows it.

## Pitfalls

- Node labels and taints set by `oc label`/`oc adm taint` are lost when the
  Machine is replaced; only the MachineSet template is durable.
- llm-d router-scheduler pods run on CPU workers and pin the full modelcar
  image (~30-37 GiB); `LLMInferenceService.spec.router.scheduler` exposes no
  placement fields, so they cannot be moved to GPU nodes
  (`docs/TROUBLESHOOTING.md#worker-nodes-evict-pods-after-a-cluster-resume-kubenodeeviction`).
- Image pruning (`crictl rmi --prune`) and kubelet image GC never remove an
  in-use modelcar; GC tuning does not fix the router-scheduler disk cost
  (`docs/TROUBLESHOOTING.md#pipeline-or-workspace-pods-evicted-for-ephemeral-storage`).
- Control-plane exhaustion shows first as API timeouts and lost kubelet
  status, not etcd errors; check node size before suspecting etcd.
- An etcd restore is [disaster recovery][etcd-dr], not a way to undo a bad
  sync; GitOps re-sync is the repo's recovery path.
- GPU nodes are in the `worker` pool: any `worker` change rolls through them
  and can drain model servers holding the whole GPU quota; targeting GPU nodes
  alone needs a [custom pool][custom-mcp], which also changes how upgrades roll.
- A Degraded pool blocks cluster upgrades; read the Machine Config Daemon
  logs before deleting rendered configs.
- A 100 GB GPU root disk hits DiskPressure while pulling a large modelcar
  (`docs/TROUBLESHOOTING.md#model-image-pull-stalls-on-a-gpu-node`).
- `TaintManagerEviction` events right after a sandbox resume are benign.
- Node drain, reboot, cordon and taint changes on a live cluster are
  live-environment operations (`.agents/rules/ocp.md`).

## Official documentation (OpenShift Container Platform 4.22)

| Topic | Section |
|---|---|
| Overview | [Overview of nodes][overview] |
| Placement | [Controlling pod placement onto nodes (scheduling)][placement] |
| Nodes | [Working with nodes][nodes], [Node metrics dashboard][dashboard] |
| Pods and containers | [Working with pods][pods], [Working with containers][containers] |
| Cluster-wide | [Working with clusters][clusters] |
| etcd | [Overview of etcd][etcd], [Recommended etcd practices][etcd-practices], [Backing up and restoring etcd data][etcd-backup], [Disaster recovery][etcd-dr] |
| Machine configuration | [Machine configuration overview][mco], [Node disruption policies][disruption], [Custom machine config pools][custom-mcp], [Image mode for OpenShift][layering] |

## Related skills

`ocp-machine-management`, `ocp-node-feature-discovery`, `rhoai-kueue-workload-management`,
`rhoai-hardware-profiles`, `rhoai-nvidia-gpu-accelerators`.

[overview]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/nodes/index#overview-of-nodes
[pods]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/nodes/index#working-with-pods
[placement]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/nodes/index#controlling-pod-placement-onto-nodes-scheduling
[nodes]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/nodes/index#working-with-nodes
[containers]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/nodes/index#working-with-containers
[clusters]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/nodes/index#working-with-clusters
[dashboard]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/nodes/index#nodes-dashboard-using
[etcd]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/etcd/index#etcd-overview
[etcd-practices]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/etcd/index#etcd-practices
[etcd-backup]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/etcd/index#backing-up-and-restoring-etcd-data
[etcd-dr]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/etcd/index#etcd-disaster-recovery
[mco]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/machine_configuration/index#machine-config-index
[disruption]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/machine_configuration/index#machine-config-node-disruption_machine-configs-configure
[custom-mcp]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/machine_configuration/index#machine-config-creating-custom-mcp
[layering]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/machine_configuration/index#mco-coreos-layering
