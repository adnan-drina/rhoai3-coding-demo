---
name: manage-resources
metadata:
  author: rhoai3-coding-demo
  version: 2.0.0
  skill-group: "Demo Environment"
disable-model-invocation: true
description: >
  Use when starting, parking or resuming GPU capacity and served models on the
  live cluster: GPU MachineSets through the Stage 020 deploy.sh --gpus,
  LLMInferenceService replicas in internal-models, and the stopped Stage 050
  InferenceServices, for a shutdown, a restart or to save cost.
---

# Park and resume GPU capacity and models

Git declares every GPU pool at zero replicas; the running count is a run-time value that operators set. The cluster guard is in root `AGENTS.md` ("OpenShift Safety Guard"). Scaling a pool down deletes nodes, so it needs the user's go-ahead: do it for cost saving or a shutdown, not on your own initiative.

## What is scaled at run time

| Object | Application | In Git | Changed with |
|---|---|---|---|
| GPU `MachineSet`s in `openshift-machine-api` | `020-gpu-machinesets` | zero replicas; `/spec/replicas` is ignored | `stages/020-gpu-infrastructure-private-ai/deploy.sh --gpus N` |
| `LLMInferenceService`s in `internal-models` | `040-local-models` | one replica; `/spec/replicas` is ignored | `oc patch` (below) |
| Stage 050 `InferenceService`s in `evaluated-models` | `050-model-qualification` | annotation `serving.kserve.io/stop`; not ignored | a commit on the tracked branch; Argo CD syncs it |

- The ignored fields are in `ignoreDifferences` of the Application files under `gitops/applications/`. Argo CD keeps `selfHeal` on and tolerates the live value; nothing is disabled to scale.
- Model names, queues and instance types are in `gitops/stages/040-governed-models-as-a-service/040-local-models/README.md` and `gitops/stages/020-gpu-infrastructure-private-ai/020-gpu-machinesets/README.md`. Each GPU worker has one GPU and each served model takes one.
- Which Stage 050 model uses which pool, and when to set its stop annotation: `gitops/stages/050-model-evaluation/050-model-qualification/README.md` and `docs/OPERATIONS.md` ("Shutdown state").

## State (read-only)

```bash
stages/020-gpu-infrastructure-private-ai/validate.sh   # prints the replicas per pool; its node checks fail while the pools are at zero
```

Model replicas and readiness: the read-only block under "Validation" in the `040-local-models` README.

## Park

1. Models first, each served model:

   ```bash
   oc patch llminferenceservice NAME -n internal-models --type merge -p '{"spec":{"replicas":0}}'
   ```

   At zero replicas the Stage 040 `validate.sh` reports the model as parked. A model left at one replica without a GPU fails as "model not Ready".
2. Then the pools:

   ```bash
   stages/020-gpu-infrastructure-private-ai/deploy.sh --gpus 0
   ```

   It scales every GPU pool to zero, so that no forgotten pool keeps billing.

## Resume

1. After a full stop and start of the cluster, check the Stage 020 components first: `scripts/stage-apps.sh status 020`. Run the plain Stage 020 `deploy.sh` only when one is not reconciled; it deploys the tracked branch.
2. Start capacity:

   ```bash
   stages/020-gpu-infrastructure-private-ai/deploy.sh --gpus 1                 # one worker in the default pool
   stages/020-gpu-infrastructure-private-ai/deploy.sh --gpus 2                 # two workers: one per served model
   GPU_POOL=l40s stages/020-gpu-infrastructure-private-ai/deploy.sh --gpus 1   # the other pool
   ```

   The script header names the pools, `GPU_ZONE` and the wait time.
3. Start the models: the same `oc patch` with `"replicas":1`.
4. Validate:

   ```bash
   stages/020-gpu-infrastructure-private-ai/validate.sh
   stages/040-governed-models-as-a-service/validate.sh
   ```

   Expect the pool's replicas ready, the GPU nodes Ready with an allocatable `nvidia.com/gpu`, a Kueue `Workload` per model and each model Ready.

## What `--gpus N` does

- It sets the replica count of one MachineSet: the one of the selected pool (`GPU_POOL`) and zone (`GPU_ZONE`). N is the count, not an increment. A worker that runs in another zone stays.
- It refuses a MachineSet that the Application `020-gpu-machinesets` does not track.
- It waits for Ready nodes with an allocatable GPU and for the NVIDIA `ClusterPolicy`.
- It does nothing else: no Argo CD sync, no validation, no model start or stop, no Machine deletion.

## Pitfalls

- **GPU Machines stuck `Stopped` after a cloud shutdown and start never recover.** Run `--gpus 0`, delete the stopped Machines, then run `--gpus N` again: new Machines are provisioned and take their labels and taint from the MachineSet template (`docs/TROUBLESHOOTING.md#gpu-nodes-do-not-appear`). Park the pools before a planned shutdown.
- **A hand-started sync can write Git's replicas back**: one per model, zero per pool. Check the replicas after any manual sync. Start a sync with `scripts/stage-apps.sh sync NNN --app NAME`, which carries the Application's sync options (`docs/TROUBLESHOOTING.md#application-outofsync-on-delegated-configmaps-or-playground-mcp-entries-vanish`).
- **From two workers to one, the MachineSet picks the Machine it deletes.** When one model must keep running, mark the other Machine for deletion first (`ocp-machine-management`).
- **A serving change on a running one-GPU model deadlocks**: the new pod waits for a second GPU. Set replicas to zero, apply the change, set one (`docs/TROUBLESHOOTING.md#qwen-serving-change-never-finishes-rolling-out`).
- **A parked Qwen makes OpenShift Lightspeed unready.** Switch its default model with `stages/040-governed-models-as-a-service/lightspeed/select-model.sh nemotron`, and back with `qwen` after the resume (`docs/TROUBLESHOOTING.md#lightspeed-api-unready-while-qwen-is-parked`).
- **A Machine stays `Provisioning`**: the zone has no capacity and the Machine API keeps retrying it. Run `--gpus 0`, then try another `GPU_ZONE` (`docs/TROUBLESHOOTING.md#gpu-machine-stays-provisioning-or-fails-capacity-or-spot-policy`).
- A cluster stop and start breaks more than GPUs. `docs/OPERATIONS.md` ("Resuming GPU-Backed Stages After Shutdown") lists the other restarts; for a symptom, use `rhoai-troubleshoot`.

## Related skills

| Skill | Use it for |
|---|---|
| `rhoai-troubleshoot` | A model or node that does not come back after the resume |
| `rhoai-nvidia-gpu-accelerators` | The GPU operator and node labels |
| `rhoai-kueue-workload-management` | Queues, flavors and why a model pod is gated |
| `ocp-machine-management` | MachineSets, a new pool, Machine deletion |
| `rhoai-distributed-inference-llmd` | The `LLMInferenceService` itself |
| `rhoai-evaluation` | Starting the Stage 050 models for a qualification run |
| `run-guidellm-load-test` | Load on a resumed model |
