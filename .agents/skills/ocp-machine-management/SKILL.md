---
name: ocp-machine-management
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: ocp
  skill-group: "OpenShift Platform"
description: >
  Use when generating, changing or scaling the Stage 020 GPU MachineSets, or
  changing the GPU node label, taint, instance type or root disk and whatever
  selects or tolerates them, or when a GPU Machine stays Provisioning, a deploy
  stops on node size, or a node reports DiskPressure.
---

# OCP machine management and GPU node placement

Repo decisions for the GPU worker pools and for how workloads reach them. This skill
is the one place for the GPU node label, taint, instance type and disk facts; other
skills point here. Component record:
`gitops/stages/020-gpu-infrastructure-private-ai/020-gpu-machinesets/README.md`. The
steps for people are in `stages/020-gpu-infrastructure-private-ai/machinesets/README.md`.
In the table, `s020/` means `stages/020-gpu-infrastructure-private-ai/` and `pools/`
means `gitops/stages/020-gpu-infrastructure-private-ai/020-gpu-machinesets/`.

## When to use

- A change touches a pool file, the `020-gpu-machinesets` Application or the generator.
- GPU workers must be added, parked at zero, resumed or moved to another zone.
- A change touches the GPU label, the taint, a toleration or the `nodeLabels` of a
  Kueue flavor; a workload must land on, or stay off, the GPU workers.
- A GPU Machine stays `Provisioning`, a deploy stops in `require_node_sizing`, or a
  node reports `DiskPressure`.

## Repo decisions

| Decision | Path in Git | Official section |
|---|---|---|
| GPU pools are Machine API MachineSets generated from the active CPU worker MachineSet of the same zone. The generator copies the provider settings and changes name, labels, instance type and disk, so the files are cluster-specific | `s020/machinesets/generate.sh`, `pools/machineset-rtxpro6000.yaml`, `pools/machineset-gpu.yaml` | [Managing compute machines with the Machine API][machine-api] |
| Two pools: `rtxpro6000` (default; one MachineSet per zone, because a MachineSet launches in one zone only) and `l40s` (one MachineSet in the source zone). The instance type and accelerator label of each pool are in `POOLS` | `s020/machinesets/generate.sh` | [Managing compute machines with the Machine API][machine-api] |
| Every GPU node gets the labels `cluster-api/accelerator` (one value per pool) and `node-role.kubernetes.io/gpu` and the taint `nvidia-gpu-only:NoSchedule` from the MachineSet template. Only the default pool also carries `demo.rhoai.io/gpu-pool` | the two pool files | [Modifying a compute machine set][modify] |
| The root volume is larger than the worker default so that a model image fits; size and type are `GPU_VOLUME_SIZE` and `GPU_VOLUME_TYPE` | `s020/machinesets/generate.sh` | [Modifying a compute machine set][modify] |
| Replicas are zero in Git. The stage scripts own the live count, and the Application ignores `/spec/replicas` of each MachineSet by name | `gitops/applications/020-gpu-machinesets.yaml`, `s020/deploy.sh` | [Manually scaling a compute machine set][scale] |
| MachineSets carry `Prune=false,Delete=false`: removing a pool from Git leaves it on the cluster | the two pool files | [Deleting a machine][delete] |
| Tolerations and node selection live with the consumers: the NVIDIA `ClusterPolicy`, each Kueue GPU `ResourceFlavor` (it selects its pool by `nodeLabels`) and each `LLMInferenceService` | `git grep -n nvidia-gpu-only -- gitops stages` | [Controlling pod placement onto nodes][placement] |
| A workload reaches a GPU pool through a Kueue flavor, not through a hand-written `nodeSelector` | `gitops/stages/020-gpu-infrastructure-private-ai/020-gpu-quotas/queues/` | [Controlling pod placement onto nodes][placement] |
| Control plane and CPU workers belong to the provisioner; no stage scales them. Stage deploys stop in `require_node_sizing` when one of them is too small; GPU nodes are exempt | `scripts/lib.sh` (`REQUIRED_NODE_VCPU`, `REQUIRED_NODE_MEM_GIB`) | [Overview of machine management][overview] |

## Procedure

1. On a new cluster, or when the deploy reports that a MachineSet differs from its
   source worker, regenerate. Without `--write` the script only prints:

   ```bash
   stages/020-gpu-infrastructure-private-ai/machinesets/generate.sh <cpu-machineset> --write
   ```

   It replaces both pool files and the replica exceptions in the Application. Review,
   commit and publish them. Never edit a provider spec by hand.
2. To change a pool's instance type or accelerator label, change the three scripts that
   `s020/machinesets/README.md` ("Changing a pool") lists, together. Then regenerate.
3. To change the label key or the taint, also change every consumer that the `git grep`
   of the table lists, in the same change.
4. Deploy, scale and validate (OpenShift Safety Guard of root `AGENTS.md` first):

   ```bash
   ./stages/020-gpu-infrastructure-private-ai/deploy.sh
   ./stages/020-gpu-infrastructure-private-ai/deploy.sh --gpus 1   # 0 parks every pool
   ./stages/020-gpu-infrastructure-private-ai/validate.sh
   ```

   `GPU_POOL` selects the pool and `GPU_ZONE` the zone of the default pool. The
   validation checks the instance type of each pool, one GPU per Ready node, the taint,
   and that each GPU flavor selects its own pool. Node checks fail while pools are at
   zero.

## Pitfalls

- A MachineSet never retries another zone. On a capacity error, start the pool in
  another zone and park the stuck MachineSet. Spot is denied by the AWS organization.
  See `docs/TROUBLESHOOTING.md#gpu-machine-stays-provisioning-or-fails-capacity-or-spot-policy`.
- A template change (disk, labels, taint) applies to new Machines only. Recreate the
  GPU Machines after it
  (`docs/TROUBLESHOOTING.md#model-image-pull-stalls-on-a-gpu-node`).
- Node labels and taints set by hand do not survive a Machine replacement:
  `gitops/stages/020-gpu-infrastructure-private-ai/020-gpu-machinesets/README.md` ("How", "Taint and labels").
- The ignore rule protects only an existing MachineSet. A new one is created with the
  Git value, so Git must stay at zero replicas.
- GPU nodes are in the `worker` machine config pool:
  `gitops/stages/020-gpu-infrastructure-private-ai/020-gpu-machinesets/README.md` ("How", "Machine config pool").
- The llm-d router-scheduler pods run on CPU workers and pin the full model image.
  `LLMInferenceService.spec.router.scheduler` has no placement fields, so they cannot
  move to GPU nodes, and image garbage collection never removes an image in use. See
  `docs/TROUBLESHOOTING.md#worker-nodes-evict-pods-after-a-cluster-resume-kubenodeeviction`
  and `docs/TROUBLESHOOTING.md#pipeline-or-workspace-pods-evicted-for-ephemeral-storage`.
- An overloaded control plane shows first as API timeouts. Check the node size, and
  never lower `REQUIRED_NODE_VCPU` or `REQUIRED_NODE_MEM_GIB` to get a deploy through.
- Missing GPU nodes: `docs/TROUBLESHOOTING.md#gpu-nodes-do-not-appear`,
  `docs/TROUBLESHOOTING.md#demo-was-restarted-with-zero-gpu-nodes`.

## Official documentation

| Topic | Section |
|---|---|
| MachineSets | [Overview of machine management][overview], [Managing compute machines with the Machine API][machine-api], [Modifying a compute machine set][modify] |
| Scaling and deletion | [Manually scaling a compute machine set][scale], [Deleting a machine][delete] |
| Placement | [Controlling pod placement onto nodes][placement] |

## Related skills

- `rhoai-nvidia-gpu-accelerators`: the GPU Operator, its `ClusterPolicy` and GPU metrics.
- `rhoai-kueue-workload-management`: the GPU flavors, queues and hardware profiles.
- `rhoai-distributed-inference-llmd`: the model services that tolerate the taint.
- `manage-resources`: park and resume GPU capacity around a demo.

[overview]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/machine_management/index#overview-of-machine-management
[machine-api]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/machine_management/index#managing-compute-machines-with-the-machine-api
[scale]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/machine_management/index#manually-scaling-machineset
[modify]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/machine_management/index#modifying-machineset
[delete]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/machine_management/index#deleting-machine
[placement]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/nodes/index#controlling-pod-placement-onto-nodes-scheduling
