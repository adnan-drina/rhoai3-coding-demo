---
name: gitops-move-applications
metadata:
  author: rhoai3-coding-demo
  version: 3.1.0
  skill-group: "GitOps & Manifests"
description: >
  Use when a change moves objects to another Argo CD Application, splits or
  renames an Application, or moves a component folder under gitops/stages/
  (a new source.path) on a live cluster: the order of steps with
  scripts/stage-apps.sh that deletes and recreates no object.
---

# Move Objects Between Argo CD Applications

The Applications have no `resources-finalizer`, and tracking is by annotation: an Application takes an object over by rewriting its `argocd.argoproj.io/tracking-id`. Nothing is created or deleted when this is done in the right order. The steps below do it with `scripts/stage-apps.sh` and plain `oc`. A stage deploy at a new revision with unchanged names and paths is not a move: use the stage `deploy.sh`.

## When to invoke

- Splitting one Application into several, or moving objects from one component to another.
- Renaming an Application.
- Moving a component's folder, which changes `spec.source.path`.

## Before the move (in Git)

1. Write the new Application manifests as `gitops/applications/<NNN>-<component>.yaml` (file name = `metadata.name` + `.yaml`) and the folders they render (`gitops/AGENTS.md`).
2. Prove the renders: every new Application renders exactly the objects the old one did, or every difference is intended and listed in the commit message. `scripts/stage-apps.sh check-static NNN` and `scripts/validate-stage-flow.sh` must pass.
3. Update every place that names an Application or a path, not only the manifests:
   - exact tracking-id checks (`'<app>:'+...`) in deploy, validate and setup scripts;
   - in-cluster references: RBAC `resourceNames` on `applications.argoproj.io`, hook scripts that `oc get application <name>`;
   - hook Jobs that check a target's tracking-id prefix;
   - `managed-by` label values are object labels, not Application names: leave them.
4. Push the commit to a branch of its own, never straight to `main`. The live Applications track `main`: a moved folder on `main` makes the old Application render fewer objects at once, and automated prune would delete them before the new Application takes them over. The new Applications track the move branch until "After the move" switches them to `main`.

## Run

```bash
NS=openshift-gitops R=<pushed move branch> U=<GIT_REPO_URL>
# 1. Read-only: objects the new Applications will take over (reported as lacking their tracking id)
scripts/stage-apps.sh preflight NNN --repo-url "$U" --app NEW [--app NEW ...]
#    Record each object's tracking id and UID before the move
oc get <kind> <name> [-n <ns>] -o jsonpath='{.metadata.annotations.argocd\.argoproj\.io/tracking-id} {.metadata.uid}{"\n"}'
# 2. Stop automated sync on every old Application (split or rename only)
oc patch applications.argoproj.io OLD -n "$NS" --type json -p '[{"op":"remove","path":"/spec/syncPolicy/automated"}]'
# 3. Apply the new (or re-pointed) Applications at the revision, start one sync each, wait
scripts/stage-apps.sh apply NNN --app NEW [--app NEW ...] --revision "$R" --repo-url "$U" [--kustomize-patches FILE]
scripts/stage-apps.sh sync NNN --app NEW [--app NEW ...]
scripts/stage-apps.sh wait NNN --revision "$R" --repo-url "$U" --app NEW [--app NEW ...]
# 4. Check every recorded object: owner, tracking id and UID unchanged except the Application name
scripts/stage-apps.sh owner NNN <Kind> <name> [<namespace>] [--group G]
# 5. Only then delete the old Applications without cascade
oc delete applications.argoproj.io OLD -n "$NS" --cascade=orphan
```

- Split or rename: the old Application(s) are retired in steps 2 and 5. Re-point only: skip steps 2 and 5; the names stay and only the source path changes.
- Apply, sync and wait one Application at a time in deploy order (`scripts/stage-apps.sh names NNN --all`) when a component's hooks need another component's hooks to have run at the new revision (Stage 070: the GitLab integration hub needs the earlier components, Developer Hub's catalog hook needs the GitLab mirror).
- Objects that no new Application renders stay tracked by the old Application; review that list before deleting any of them by hand.
- Re-running after a failure is safe as long as the UIDs from step 1 are kept.
- `scripts/stage-apps.sh sync` starts one hook-strategy sync per Application that is not Synced after a successful sync (a new Application always gets one), carrying the Application's own `syncOptions` and `prune`.

## Rules (and why)

- **Stop automated sync on the old Application first.** Otherwise both Applications reconcile the same objects and the old one rewrites the tracking ids back.
- **Applications without automated sync (the Stage 060 Applications and `040-showback-demo`) need one explicit sync, carrying their own `syncOptions`.** A bare `operation.sync` drops them, so `RespectIgnoreDifferences` is not applied and delegated data is overwritten (the 2026-10-13 case: `docs/TROUBLESHOOTING.md#application-outofsync-on-delegated-configmaps-or-playground-mcp-entries-vanish`). Use `scripts/stage-apps.sh sync`, never a hand-written sync patch.
- **Sync gates.** `060-openshell-runtime` waits in its `openshell-runtime-prerequisites` hook for `stages/060-agent-runtime-and-agentops/deploy.sh --component 060-openshell-runtime` to write `openshell-runtime-ready` (with the sync operation's commit). The stamp must be written after this sync applied the ConfigMap; written earlier, the sync's own apply puts the old value back. Run the gate between `sync` and `wait` for that Application, and do the same for any new Application whose hook waits for a runtime step.
- **Sync hooks with `BeforeHookCreation` get a new UID on every sync.** Only their owner is checked.
- **Some Application settings are specific to the cluster.** The `source.kustomize` patches of Stage 010 (the Gen AI Studio `clusterDomains` on `010-rhoai-platform`), Stage 020 (the provider fields of each GPU MachineSet on `020-gpu-machinesets`, copied from the zone's CPU worker MachineSet; the GPU ClusterQueue quotas on `020-gpu-quotas`, sized from the GPU nodes) and Stage 040 (the Gateway listener hostnames, the OpenShift Lightspeed provider URLs) exist only on the cluster: the stage `deploy.sh` computes them. Read them from the Application that owns the objects today and carry them over with `--kustomize-patches`, as that script does. Without the Stage 020 patches the GPU MachineSets get the placeholder infrastructure ID and their Machines fail, and the GPU quotas fall back to the `0` in Git and no GPU workload is admitted.
- **No apply may delete keys only `last-applied-configuration` still records.** An ignore rule under `RespectIgnoreDifferences` copies live fields (controller-owned annotations included) into last-applied; the first apply without the rule deletes them. Compare the live objects' `kubectl.kubernetes.io/last-applied-configuration` with the new render before step 3 and stop if keys would be removed: a Namespace would lose its `openshift.io/sa.scc.*` allocations (`gitops/AGENTS.md`, "Changes that delete or re-key objects"; the 2026-10-14 case: `docs/TROUBLESHOOTING.md#namespaces-lose-their-openshiftiosascc-annotations-after-an-ignore-rule-is-removed`).
- **Carried ignore rules must still select a rendered object.** Only cluster-specific rules for objects the Application keeps are carried; a rule for an object that moved away is dropped.
- **Never `oc apply` a hand-edited JSON copy of a live Application.** Change a live Application with `oc patch` or through `scripts/stage-apps.sh apply`.

## After the move

1. Run the stage `validate.sh` with `GIT_REPO_BRANCH=<move branch>` (and the component validators for script-deployed Applications).
2. Merge the move branch into `main`.
3. Re-run the stage `deploy.sh` (default `main`): it switches the new Applications from the move branch to `main` with no change to what they render. Then delete the move branch.

## Rollback

Re-create the previous Application at its last revision (a tag or commit as `--revision`) with automated sync off, sync it so it takes the objects back, delete the new Applications (no cascade), then turn automated sync on again.
