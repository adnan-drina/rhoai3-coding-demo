---
name: rhoai-troubleshoot
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: rhoai
  skill-group: "Demo Environment"
description: >
  Use when a stage deploy.sh or validate.sh fails, an Argo CD Application is
  OutOfSync, Degraded or stuck on a hook, a demo component misbehaves after a
  deploy or a cluster resume, or cluster state needs a read-only inspection.
  Leads to docs/TROUBLESHOOTING.md and a fix in Git.
---

# Troubleshoot the demo

`docs/TROUBLESHOOTING.md` holds the symptoms, causes and recoveries. This skill is the procedure around it. The cluster guard and the validation rule are in root `AGENTS.md` ("OpenShift Safety Guard", "Validation").

## When to use

- A stage `deploy.sh` refuses or fails, or a `validate.sh` reports a failed check or a warning.
- An Argo CD Application is OutOfSync, Degraded or Suspended, or its sync does not finish.
- A component stopped working after a deploy or after the cluster was stopped and started.
- Someone needs the state of a stage or a component and nothing may change (read-only inspection).

## Repo decisions

| Decision | Path in Git | Official section |
|---|---|---|
| Never guess. A diagnosis rests on observed cluster state, a file in Git, or an official section at the version the documentation map names. | `.agents/references/red-hat-doc-map.yaml` | [Release notes][relnotes] (known issues) |
| Diagnosis is read-only and starts with the stage scripts, not with `oc get` across namespaces. The scripts know which objects a stage owns and what ready means. | `stages/*/validate.sh`, `scripts/stage-apps.sh` | none |
| A fix is a change in Git that the stage `deploy.sh` rolls out. An automated Application reverts a live edit. The only fields changed live are the delegated run-time ones. | `gitops/AGENTS.md`, `gitops/applications/` (`ignoreDifferences`) | none |

## Procedure

1. Follow the guard in root `AGENTS.md`. Steps 2 to 5 are read-only.
2. Run the failing stage's validation and take the first failing check. The `Usage:` line in the script header lists its modes (readiness only, one component, one run or project).

   ```bash
   ./stages/<NNN-name>/validate.sh
   ```

3. Ask the deploy engine which component is not ready, and why:

   ```bash
   scripts/stage-apps.sh status NNN        # OK, FAIL or SKIP per component, with the reason
   scripts/stage-apps.sh names NNN --all   # every component; without --all only those deployed in order
   scripts/stage-apps.sh owner NNN KIND NAME [NAMESPACE] [--group G]   # offline: the component that renders an object
   ```

   Then read that component's README, `gitops/stages/<stage>/<component>/README.md`: "What" lists its objects and namespaces, "Validation" says what healthy looks like.
4. Match the symptom in `docs/TROUBLESHOOTING.md`. The file is long: list its headings and read only the matching entry.

   ```bash
   grep -n '^## ' docs/TROUBLESHOOTING.md
   grep -n -i -E '^## .*(resume|restart|lab start|reboot)' docs/TROUBLESHOOTING.md   # after a stop and start
   ```

   No entry: read `BACKLOG.md` ("Workarounds still required", "Known limitations"), then the known issues in the release notes. For product behaviour, read the product skill of the area (Shared Skills table in root `AGENTS.md`).
5. For a read-only inspection, stop here. Report per component: state, the evidence, and what was not checked.
6. Make the smallest fix in Git, publish it, run the stage `deploy.sh`, then rerun `validate.sh`. `deploy.sh` refuses while the stage source in the checkout differs from the published branch.
7. Record what was learned. A new symptom becomes an entry in `docs/TROUBLESHOOTING.md`, in the format that file defines. A product workaround also becomes a `BACKLOG.md` entry that says what it does, why, which files hold it and when it can go; a comment in the code points to the entry. When a workaround goes, remove its entry and put the validating evidence in the commit message.
8. If one cycle does not resolve it, stop. Report what was tried, the exact errors, what could not be validated and the next checks.

## Pitfalls

| Symptom | What it points to | Read |
|---|---|---|
| A CRD, a dashboard feature or a `DataScienceCluster` component is missing, or a setting reverts | The stage that owns the feature is not deployed, or its field is not delegated. `scripts/stage-apps.sh delegated 010 DataScienceCluster default-dsc --group datasciencecluster.opendatahub.io` prints the delegated fields; `scripts/stage-apps.sh check-delegations` compares them with the hook Jobs offline. | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/README.md`, `gitops/AGENTS.md` |
| Stage 020 node checks fail, or Stage 040 reports "model not Ready" | GPU pools at zero replicas, or a model left at one replica without a GPU. Parked capacity, not a fault. | `manage-resources` |
| `050-model-qualification` is Suspended | By design: Git keeps its models stopped. | `gitops/stages/050-model-evaluation/050-model-qualification/README.md` |
| A Stage 060 Application is OutOfSync after a change | By design, until the stage script syncs it. | `gitops/AGENTS.md` ("Applications") |
| Synced at the new commit, but the change is not on the cluster | A stale render in Argo CD. | `docs/TROUBLESHOOTING.md#argo-cd-reports-synced-but-new-manifests-are-missing`, `docs/TROUBLESHOOTING.md#argo-cd-reports-synced-but-the-cluster-has-stale-manifests` |
| A manifest never reaches the cluster and no gate fails | No `kustomization.yaml` lists the file. `scripts/validate-stage-flow.sh` does not detect an unlisted file: compare the directory with `resources:`. | the component directory |
| A sync finished in seconds and an enablement Job never ran | A hand-started sync skipped the hooks. | `docs/TROUBLESHOOTING.md#manually-triggered-sync-finishes-in-seconds-and-skips-hooks` |
| A sync waits on a hook Job | The Job waits on state that never arrives. | `docs/TROUBLESHOOTING.md#argo-cd-operation-stuck-on-a-hook-job` |
| A delegated field lost its live value after a hand-started sync | The sync did not carry the Application's sync options. | `docs/TROUBLESHOOTING.md#application-outofsync-on-delegated-configmaps-or-playground-mcp-entries-vanish` |
| An operator CSV is not Succeeded, or a script stops in the operator policy check | The installed operator release does not match `OPERATOR_POLICY` in `scripts/lib.sh` or the Subscription in Git. Only the Stage 070 MTA and Developer Hub operators use Manual approval; a Sync hook approves each from an allowlist in Git. | `docs/TROUBLESHOOTING.md#operator-csv-not-succeeded`, `docs/TROUBLESHOOTING.md#installplan-approval-carries-hidden-passenger-csvs` |
| A stage script exits with a code from 42 to 46 | A refusal in `scripts/lib.sh` before any change: cluster guard, required environment or node sizing. | the message, then `scripts/lib.sh` |

- Start a sync again with `scripts/stage-apps.sh sync NNN --app NAME --resync`. It carries the Application's own sync options. A bare `operation.sync` patch, which older entries in `docs/TROUBLESHOOTING.md` still show, drops them.
- Entries in `docs/TROUBLESHOOTING.md` are dated incidents. Check the object names and namespaces of an old entry against Git before running its recovery.
- A Stage 130 migration run follows `stages/130-ai-autonomous-migration/AGENTS.md` and `hermes-kanban`, not this procedure alone.

## Official documentation

| Need | Link |
|---|---|
| Known issues of the installed release | [Release notes][relnotes] |

Every other product section is linked from the product skill of the area.

## Related skills

| Skill | Use it for |
|---|---|
| `manage-resources` | Parking and resuming GPU capacity and served models |
| `review-gitops-change` | The gates for the fix before it is published |
| `gitops-move-applications` | A fix that moves objects between Applications |
| `rhoai-self-managed-installation` | Operator install and component enablement failures |
| `project-documentation-authoring` | Writing the new troubleshooting entry |
| `hermes-kanban` | Stage 130 runtime and Kanban diagnosis |

[relnotes]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/release_notes/index
