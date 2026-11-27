---
name: manage-resources
metadata:
  author: rhoai3-coding-demo
  version: 1.1.1
  platform-family: "rhoai"
  platform-baseline: "repo"
  ocp-baseline: "repo"
  skill-group: "Demo Environment"
disable-model-invocation: true
description: >
  Scale models and GPU MachineSets up or down in the RHOAI demo environment.
  Use when the user wants to stop/start models, scale GPU nodes, save costs,
  manage cluster resources, reduce cloud spend overnight, or shut down GPU
  capacity. For resuming Stage 020/030 after GPU nodes were scaled to zero,
  use the resume-gpu-demo skill instead.
  Do NOT use for deploying or re-deploying stages (use deploy.sh scripts),
  troubleshooting failures (use rhoai-troubleshoot), or manifest review
  (use review-gitops-change skill).
---

# Manage Demo Resources

Scale MachineSets and model-serving resources without conflicting with Argo CD. For the Stage 020/030 private model-serving path, prefer the first-class resume script:

```bash
stages/020-gpu-infrastructure-private-ai/validate.sh
stages/020-gpu-infrastructure-private-ai/deploy.sh --gpus 0
stages/020-gpu-infrastructure-private-ai/deploy.sh --gpus 1
```

Manual scaling should remain operational and temporary. Git remains the desired state for the demo.

## Prerequisites

- Logged in with `oc` (cluster-admin)
- ArgoCD Applications 020/030 use `selfHeal: true` with `ignoreDifferences` on MachineSet `/spec/replicas` and model replicas — manual scaling is tolerated via ignoreDifferences, not by disabling selfHeal

## Resource Inventory

Discover the current state before making changes:

```bash
# Models (if any deployed)
oc get llminferenceservice -n internal-models -o custom-columns='NAME:.metadata.name,READY:.status.conditions[?(@.type=="Ready")].status'

# GPU-backed demo path
stages/020-gpu-infrastructure-private-ai/validate.sh

# ArgoCD sync status (all apps)
oc get applications -n openshift-gitops -o custom-columns='APP:.metadata.name,SYNC:.status.sync.status,HEALTH:.status.health.status'
```

## Scale Down a Model

Patch the LLMInferenceService replicas to 0. The resource remains; only the serving pods are removed.

```bash
oc patch llminferenceservice <MODEL_NAME> -n internal-models --type merge \
  -p '{"spec":{"replicas":0}}'
```

## Scale Down a GPU MachineSet

Scale the MachineSet to 0 replicas. The GPU node drains and terminates. Pods on that node are evicted (models become unavailable).

```bash
stages/020-gpu-infrastructure-private-ai/deploy.sh --gpus 0
```

**Dependency chain — scale down in this order:**

1. Stop models that use the GPU node first
2. Then scale down the MachineSet

## Scale Back Up

Reverse order — start the MachineSet first, wait for the node, then start models.

```bash
stages/020-gpu-infrastructure-private-ai/deploy.sh --gpus 1
```

## Restore Full Git State

To bring everything back to the Git-declared state, sync via ArgoCD:

```bash
# Sync one stage's Applications (or one of them with --app NAME); this carries
# each Application's own syncOptions, which a bare operation.sync patch drops
scripts/stage-apps.sh sync NNN [--app <STAGE_APP_NAME>]
```

Do not hand-write an `operation.sync` patch (`gitops-move-applications`). A
manual sync can also reset parked replicas: check them afterwards.

## Verification

After any scaling operation, verify the state:

```bash
# Check ArgoCD shows expected status
oc get applications -n openshift-gitops \
  -o custom-columns='APP:.metadata.name,SYNC:.status.sync.status,HEALTH:.status.health.status'

# Check model readiness (if applicable)
oc get llminferenceservice -n internal-models

# Check node availability
oc get nodes -l node-role.kubernetes.io/gpu
```

## ArgoCD Behavior Reference

| Action | ArgoCD Status | Auto-heal? |
|--------|---------------|------------|
| Manual scale down model | Synced (ignored field) | Tolerated via ignoreDifferences |
| Manual scale down MachineSet | Synced (ignored field) | Tolerated via ignoreDifferences on `/spec/replicas` |
| Push Git change to the stage | Auto-syncs | Yes (automated=true, selfHeal=true) |
| Click Sync in ArgoCD UI | Synced | Restores Git state |
