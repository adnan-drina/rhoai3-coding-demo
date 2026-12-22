# GPU MachineSets (`020-gpu-machinesets`)

This Application declares the AWS GPU worker pools as Machine API MachineSets. There are two pools: RTX PRO 6000
Blackwell (`g7e.2xlarge`, the default pool) and L40S (`g6e.2xlarge`). Git holds each pool's shape (instance type,
disk, labels, taint, starting size); the Stage 020 `deploy.sh` adds the cluster's own provider fields at deploy time.
All GPU workloads in Stages 030 to 050 run on nodes from these pools.

| | |
|---|---|
| Argo CD Application | `020-gpu-machinesets` ([manifest](../../../applications/020-gpu-machinesets.yaml)) |
| Deployed by | [`stages/020-gpu-infrastructure-private-ai/deploy.sh`](../../../../stages/020-gpu-infrastructure-private-ai/deploy.sh) (deploy-order 1), with the provider fields as a Kustomize patch on the Application |
| Validated by | [`stages/020-gpu-infrastructure-private-ai/validate.sh`](../../../../stages/020-gpu-infrastructure-private-ai/validate.sh) (`GPU MachineSets from Git have their Machines ready`, `GPU nodes are Ready and advertise labelled NVIDIA GPUs`) |
| Sync | Automated, prune and self-heal; `SkipDryRunOnMissingResource`, `RespectIgnoreDifferences`; Server-Side Diff by compare-options annotation; retry 10, 5s to 3m; `ignoreDifferences` on `/spec/replicas` of every MachineSet |
| Depends on | An AWS cluster with an active CPU worker MachineSet in each zone a GPU MachineSet names; AWS GPU instance capacity |
| Used by | `020-nvidia-gpu-operator` (driver, device plugin and GPU Feature Discovery run on these nodes); `020-gpu-quotas` (flavors select the GPU Feature Discovery product label; `deploy.sh` sizes the queues from these nodes) |

## Why

OpenShift adds GPU nodes on AWS by copying an existing compute MachineSet and changing its name, labels and
instance type [1]. A copy holds cluster-specific values (infrastructure ID, AMI, subnets, security groups, IAM
profile), so a copy committed to Git works on one cluster only. Here Git holds only what the demo decides, and
`deploy.sh` copies the rest from the cluster it deploys to, so the same commit creates the pools on any AWS
cluster. Argo CD owns the result: the MachineSets show in the Application, drift is reverted, and a change to a
pool's shape is a Git change.

The redhat-cop GitOps catalog solves the same problem with a Sync hook Job that clones a worker MachineSet [4]. That
Job creates objects Argo CD does not track and needs write access to every MachineSet; the deploy-time patch keeps
the MachineSets under the Application.

GPUs are expensive, so the replica count is the operator's to change: Git sets it when a MachineSet is created, and
Argo CD ignores it afterwards.

## What

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| MachineSet | `gpu-rtxpro6000-a` | `openshift-machine-api` | RTX PRO 6000 pool, zone suffix `a`: `g7e.2xlarge`, starts at 1 node |
| MachineSet | `gpu-rtxpro6000-b`, `gpu-rtxpro6000-c` | `openshift-machine-api` | RTX PRO 6000 pool, zone suffixes `b` and `c`: start at 0 nodes, for when zone `a` has no capacity |
| MachineSet | `gpu-l40s-a` | `openshift-machine-api` | L40S pool, zone suffix `a`: `g6e.2xlarge`, starts at 1 node |

Common to all four: a 200 GB encrypted `gp3` root volume; node label `node-role.kubernetes.io/gpu` and
`demo.rhoai.io/gpu-pool`; node taint `nvidia.com/gpu:NoSchedule`; machine role `worker`; the annotation
`argocd.argoproj.io/sync-options: Prune=false,Delete=false`.

Other files:

| File | Purpose |
|---|---|
| `kustomization.yaml` | Lists the four MachineSets |

Objects not in Git (Machine API-owned): Machines, Nodes, AWS instances, and the live `spec.replicas` value. The Machine
API fills in the `machine.openshift.io/GPU`, `vCPU` and `memoryMb` annotations from the instance type.

## How

- **Provider fields at deploy time.** `deploy.sh` (`machineset_patches`) finds, for each MachineSet in Git, the
  first active AWS CPU worker MachineSet of the cluster (by name, `spec.replicas` above 0, role `worker`, the
  cluster's infrastructure name) whose availability zone ends with the MachineSet's `demo.rhoai.io/zone-suffix`
  annotation. It copies that MachineSet's labels (infrastructure ID and, on OpenShift 5.0, the
  `machineconfiguration.openshift.io/osstream` label) and every provider field except `instanceType` and
  `blockDevices`, which Git declares. The result is a JSON patch per MachineSet in the Application's
  `spec.source.kustomize.patches`. A zone suffix with no worker MachineSet stops the deploy before the first write.
- **Placeholder.** Git holds `infra-id-set-by-deploy` where the infrastructure ID goes. Syncing the Application
  without the deploy-time patch creates MachineSets whose Machines fail; deploy only through `deploy.sh`.
- **Disk size.** 200 GB because a 100 GB worker hit kubelet `DiskPressure` while pulling a ~36 GB model image.
- **Taint and labels.** `nvidia.com/gpu:NoSchedule` is the taint NVIDIA documents for dedicated GPU nodes; the
  `ClusterPolicy` and each Kueue GPU flavor tolerate it. Kueue selects nodes by the GPU Feature Discovery product
  label, not by a MachineSet label. Only the MachineSet template is durable: a label or a taint set on a node with
  `oc label` or `oc adm taint` is lost when its Machine is replaced.
- **Machine config pool.** The GPU machines have role `worker` and the platform's `worker-user-data`, and Git
  declares no `MachineConfigPool`, so the GPU nodes are in the `worker` pool: a change to that pool also rolls
  through the GPU nodes and drains the model servers.
- **Scaling.** Scale a pool by hand [2]; Argo CD keeps the live count because of `ignoreDifferences` on
  `/spec/replicas` with `RespectIgnoreDifferences=true` [3]. The Git value applies only when a MachineSet is
  created. A MachineSet launches in one subnet and zone and never retries another zone, so when `gpu-rtxpro6000-a`
  reports `InsufficientInstanceCapacity`, scale it to 0 and scale `-b` or `-c` to 1:

  ```bash
  oc scale machineset gpu-rtxpro6000-a -n openshift-machine-api --replicas=0
  oc scale machineset gpu-rtxpro6000-b -n openshift-machine-api --replicas=1
  ```

  After the GPU nodes change, re-run `deploy.sh` so the GPU queue quotas follow.
- **Delete protection.** `Prune=false,Delete=false` keeps a MachineSet when it is removed from Git or when the
  Application is deleted [3]. Removing a pool is a manual, reviewed step: scale it to 0, then delete the MachineSet.
- **Secrets.** The MachineSets reference the platform's `aws-cloud-credentials` and `worker-user-data` Secrets by
  name, copied from the source MachineSet; no secret value is in Git.

## Validation

`validate.sh` checks that every MachineSet in this folder exists and has `readyReplicas` equal to its live
`spec.replicas`, and that at least one pool is scaled above 0. The GPU node checks that follow need the GPU
Operator: every schedulable GPU node is Ready, advertises `nvidia.com/gpu` and carries a GPU Feature Discovery
product label.

```bash
oc get machinesets -n openshift-machine-api -L demo.rhoai.io/gpu-pool
oc get machines -n openshift-machine-api -l machine.openshift.io/cluster-api-machine-role=worker
stages/020-gpu-infrastructure-private-ai/validate.sh
```

## Alignment with official guidance

| Topic | Official guidance (link) | This repository | Status |
|---|---|---|---|
| GPU MachineSet creation | Copy a default compute MachineSet, change name, labels and instance type [1] | `deploy.sh` copies the provider fields of the worker MachineSet in the same zone; Git sets name, instance type, disk, labels and taint | Aligned |
| Scaling | Scale a compute MachineSet manually [2] | Scaled with `oc scale`; Argo CD ignores replicas | Aligned |
| Ignored field on create | `RespectIgnoreDifferences` only protects existing resources [3] | Git's replicas (1, 0, 0, 1) apply on create | Aligned |
| Cluster-specific values | Repository rule `gitops/AGENTS.md`: a cluster-specific value reaches a component as a Kustomize patch on its Application at deploy time | Provider fields and the infrastructure ID come from that patch | Aligned |
| Accelerator label for the cluster autoscaler | Label GPU MachineSets with `cluster-api/accelerator` [1] | Not set: no `ClusterAutoscaler` is used | Not applicable |

## References

1. Managing compute machines with the Machine API (2.1.3 Label GPU machine sets for the cluster autoscaler; 2.1.11 Add a GPU node to an existing OpenShift Container Platform cluster), Machine management, OpenShift Container Platform 4.22. https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/plan-machine_managing_compute_machines
2. Manually scaling a compute machine set, Machine management, OpenShift Container Platform 4.22. https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/deploy-shared_machineset_manually_scaling
3. Sync Options (Respect Ignore Difference Configs; Prune and Delete resource annotations), Argo CD (stable) (upstream). https://argo-cd.readthedocs.io/en/stable/user-guide/sync-options/
4. aws-gpu-machineset component, redhat-cop GitOps catalog (community). https://github.com/redhat-cop/gitops-catalog/tree/main/gpu-operator-certified/instance/components/aws-gpu-machineset
