---
name: manage-resources
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  skill-group: "Demo Environment"
disable-model-invocation: true
description: >
  Use when parking or resuming the served models on the live cluster to free
  or reclaim the environment's GPUs: LLMInferenceService replicas in
  internal-models and the stopped Stage 050 InferenceServices, for a shutdown,
  a restart or after the GPU nodes change.
---

# Park and resume the served models

The environment provides the GPU nodes and owns their number and power state; no stage creates, scales or stops a node. The demo controls only which models hold a GPU. The cluster guard is in root `AGENTS.md` ("OpenShift Safety Guard"). Parking a model stops its endpoint for every consumer, so do it for a shutdown or on the user's request, not on your own initiative.

## What is changed at run time

| Object | Application | In Git | Changed with |
|---|---|---|---|
| `LLMInferenceService`s in `internal-models` | `040-local-models` | one replica; `/spec/replicas` is ignored | `oc patch` (below) |
| Stage 050 `InferenceService`s in `evaluated-models` | `050-model-qualification` | annotation `serving.kserve.io/stop`; not ignored | a commit on the tracked branch; Argo CD syncs it |
| GPU ClusterQueue quotas | `020-gpu-quotas` | `0`; a Kustomize patch on the live Application holds the sized values | `stages/020-gpu-infrastructure-private-ai/deploy.sh` (re-sizes from the GPU nodes) |

- The ignored fields are in `ignoreDifferences` of the Application files under `gitops/applications/`. Argo CD keeps `selfHeal` on and tolerates the live value; nothing is disabled to park a model.
- Model names, queues and GPU types are in `gitops/stages/040-governed-models-as-a-service/040-local-models/README.md`. Each served model takes one GPU of its type, and a queue admits at most the GPUs that type's nodes provide.
- Which Stage 050 model uses which GPU type, and when to set its stop annotation: `gitops/stages/050-model-evaluation/050-model-qualification/README.md` and `docs/OPERATIONS.md` ("Shutdown state").

## State (read-only)

```bash
stages/020-gpu-infrastructure-private-ai/validate.sh   # lists the GPU nodes per product; fails when a queue quota no longer matches them
```

Model replicas and readiness: the read-only block under "Validation" in the `040-local-models` README.

## Park

Before a planned shutdown of the environment, or to free a GPU, set each served model to zero replicas:

```bash
oc patch llminferenceservice NAME -n internal-models --type merge -p '{"spec":{"replicas":0}}'
```

Keep the Stage 050 models stopped (`serving.kserve.io/stop: "true"` in Git). Why the models go first: `docs/OPERATIONS.md` ("Resuming GPU-Backed Stages After Shutdown").

## Resume

1. After the environment was stopped and started, check the Stage 020 components first: `scripts/stage-apps.sh status 020`, then `stages/020-gpu-infrastructure-private-ai/validate.sh`. When the GPU nodes are Ready again the checks pass.
2. When the environment now provides other GPU nodes (more, fewer or another type), the quota check fails: run the plain Stage 020 `deploy.sh` to re-size the queues. It deploys the tracked branch and never touches a model.
3. Start the models: the same `oc patch` with `"replicas":1`.
4. Validate:

   ```bash
   stages/020-gpu-infrastructure-private-ai/validate.sh
   stages/040-governed-models-as-a-service/validate.sh
   ```

   Expect the GPU nodes Ready with an allocatable `nvidia.com/gpu`, the queue quotas equal to them, a Kueue `Workload` per model and each model Ready.

## Pitfalls

- **A hand-started sync can write Git's replicas back.** Check the replicas after any manual sync: `docs/OPERATIONS.md` ("Resuming GPU-Backed Stages After Shutdown").
- **A model stays pending although a GPU is free**: its queue quota no longer matches the nodes. Re-run the Stage 020 `deploy.sh` (`docs/TROUBLESHOOTING.md#gpu-queue-quotas-do-not-match-the-gpu-nodes`).
- **No GPU node after a restart**: the environment's owner restores it; see `docs/TROUBLESHOOTING.md#gpu-nodes-do-not-appear`.
- **A serving change on a running one-GPU model deadlocks**: the new pod waits for a second GPU. Set replicas to zero, apply the change, set one (`docs/TROUBLESHOOTING.md#qwen-serving-change-never-finishes-rolling-out`).
- **A parked Qwen makes OpenShift Lightspeed unready.** Switch its default model with `stages/040-governed-models-as-a-service/lightspeed/select-model.sh nemotron`, and back with `qwen` after the resume (`docs/TROUBLESHOOTING.md#lightspeed-api-unready-while-qwen-is-parked`).
- A cluster stop and start breaks more than GPUs. `docs/OPERATIONS.md` ("Resuming GPU-Backed Stages After Shutdown") lists the other restarts; for a symptom, use `rhoai-troubleshoot`.

## Related skills

| Skill | Use it for |
|---|---|
| `rhoai-troubleshoot` | A model or node that does not come back after the resume |
| `rhoai-nvidia-gpu-accelerators` | The GPU operator, GPU node labels and taint |
| `rhoai-kueue-workload-management` | Queues, flavors, quota sizing and why a model pod is gated |
| `rhoai-distributed-inference-llmd` | The `LLMInferenceService` itself |
| `rhoai-evaluation` | Starting the Stage 050 models for a qualification run |
| `run-guidellm-load-test` | Load on a resumed model |
