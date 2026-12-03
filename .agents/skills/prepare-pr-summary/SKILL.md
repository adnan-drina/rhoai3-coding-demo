---
name: prepare-pr-summary
metadata:
  author: rhoai3-coding-demo
  version: 2.0.0
  skill-group: "Project Structure"
description: >
  Use when writing the summary or description of a pull request for this
  repo, or stating the risk and the rollback of a change: the section format,
  the risk level, how a change to an Argo CD Application or a stage script
  rolls back, and the AI assistance disclosure.
---

# Prepare a PR summary

This skill is the one home of the PR format. The summary describes the diff of the branch, not the conversation that produced it.

## Gather

1. Run `git log main..HEAD --oneline` and `git diff main...HEAD --stat`. Run `git status --short` too: an uncommitted change is not in the PR.
2. Read the changed files, not only the list.
3. List the checks that were run on this state of the branch, with their results. A check that ran before a later commit changed what it covers does not count: run it again or leave it out.
4. Find the security-sensitive paths in the diff. The list of areas is in root `AGENTS.md` ("Security posture").
5. Check that the documents changed with the behaviour, with `project-documentation-authoring`. A manifest change is reviewed with `review-gitops-change` before the summary is written.
6. If you do not know which tools and models were used, or whether a human has read the full diff, ask the user.

## Format

```markdown
## Summary

<one to three sentences: what changed>

## Why

<the problem, or the improvement>

## Changed files

- `<path>`: <what changed>

## Validation

<each command that was run, and its result>

## Risk

<Low, Medium or High>: <what can go wrong, and who notices>

## Rollback

<the steps that undo the change>

## AI assistance

Tool/model used: <the tool and the model, or "none">
Human review performed: <what the human reviewed, or "pending">
```

Keep the seven headings and the two disclosure lines as they are.

## What each section holds

- **Changed files.** One line per file. For a large change, one line per component folder or skill folder, with the number of files.
- **Validation.** The commands as they were run and what they returned: an exit code, a count, the failing line. Name offline gates (`scripts/validate-stage-flow.sh`) and live checks (a stage `validate.sh`) separately. If no live cluster was used, the section holds this sentence exactly: "Not validated against a live cluster. Static review only." For a security-sensitive area, say which check covers that area.
- **Risk.** The level from the table below, then the failure it could cause and its consumer: developer workspaces, the MaaS gateway, a later stage.
- **Rollback.** Concrete steps, from the facts below. "Revert the commit" is complete only when a revert restores everything.
- **AI assistance.** A human owns the change. Write what the user told you about the review. Do not state that a human reviewed the diff when nobody told you so: write "pending".

## Risk level

| Level | The change |
|---|---|
| Low | Documents, comments, skills, a check that only reads |
| Medium | A new manifest or component, a script change, a configuration change, each with the validation that covers it |
| High | A security-sensitive area, a change of model access, an operator channel or version, a removed workaround, a moved or renamed Application, anything that deletes or re-keys objects |

Before you write the level, look in the diff for: a real credential or a private cluster URL; an RBAC subject or verb that became wider; a model reachable by a group that could not reach it before; a path to a model that does not pass MaaS; a trust-boundary statement in a README that the change makes false. Each one you find goes under Risk. A real credential stops the PR.

## Rollback facts

- Every Application tracks the branch. A revert on `main` rolls back a manifest change: an Application with automated sync applies it without a further step.
- The Stage 060 Applications and `040-showback-demo` have no automated sync. After a revert, name the command that syncs them: it is the `demo.rhoai.io/deploy-script` annotation of the Application.
- A revert does not bring back what a sync deleted. Say whether the change prunes or deletes an object that holds data (a PVC, a bucket claim, a database). Objects with the sync option `Prune=false` or `Delete=false` survive; the others do not.
- A revert does not undo what ran outside the manifests: a hook Job that completed, a Secret or a delegated field that a script wrote, an operator version that is already installed. Write the manual step, or say that there is none.
- A moved or renamed Application rolls back by the procedure in `gitops-move-applications`, not by a revert.
- A change to a stage script rolls back with the revert. What the script already wrote to the cluster does not.

## Pitfalls

- A summary written from memory of the session names files the branch does not change and misses files it does. Take the list from `git diff`.
- A check you did not run is not in the Validation section. A check that failed is, with its failure.
- `main` is the branch Argo CD syncs. The summary of a change that is already on `main` says so: its rollback is a revert that the cluster applies at once.

## Related skills

`review-gitops-change`, `project-documentation-authoring`, `gitops-move-applications`.
