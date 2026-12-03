---
name: project-demo-stage-authoring
metadata:
  author: rhoai3-coding-demo
  version: 2.0.0
  skill-group: "Project Structure"
description: >
  Use when adding a stage under stages/, renumbering or renaming one,
  deciding whether a capability is a new stage, a component of an existing
  stage or a workflow stage on Stage 070, or checking that a new stage is
  complete.
---

# Create or renumber a demo stage

The order of work for a new stage, and what changes when a stage moves. The constraints are not repeated here: `stages/AGENTS.md` holds the script and README rules, `gitops/AGENTS.md` the layout, the Applications and the hook Jobs, root `AGENTS.md` the cluster guard and the security posture.

## Decide what it is

| It is | When | Has |
|---|---|---|
| A component of an existing stage | The capability extends that stage's story | A folder and an Application `NNN-<component>` in that stage, deployed with it or by one mode of its `deploy.sh` (`gitops/AGENTS.md`, "Applications") |
| A platform stage | A new capability of the platform, built before the developer workflows (010 to 070 today) | README, `deploy.sh`, `validate.sh`, its component Applications |
| A workflow stage | A hands-on developer exercise on the platform (110 and later) | README and `validate.sh`. No `deploy.sh` and no Application |

- A workflow stage owns nothing on the cluster. What it needs there (a workspace definition, a software template, an operator, a pipeline) is added to the Stage 070 component that owns that kind of object, for example `070-devspaces`, `070-rhdh` or `070-mta`. Its `validate.sh` checks that those capabilities are healthy.
- One stage is one concept an audience cares about and one deployable slice. If it does not fit in one README and one slice, split it.
- `scripts/validate-stage-flow.sh` finds stages from the directory names. There is no catalogue to register a stage in. A stage with a `deploy.sh` is a GitOps stage: the same name must exist under `stages/` and `gitops/stages/`, and stage ids are unique and ascending.

## New stage

1. Agree the scope with the user before creating files: number and slug, the concept, the audience, the stages it depends on, the components it adds, what is out of scope, and what a viewer sees when it works.
2. For each product component, read the official section at the product's version in the doc map (`python3 .agents/tools/check-doc-links.py --versions`) through the documentation MCP server. Note its support status (Technology Preview, Developer Preview, community, demo-only): it goes into the component README. A product the map does not know is added with `project-red-hat-doc-skill-authoring`.
3. Decide the owner of every object. One object has one owning component. A field of an object another stage owns (the `DataScienceCluster`, the dashboard configuration) is set from a hook Job on a delegated field (`gitops/AGENTS.md`, "Changes that delete or re-key objects"), and the stage's `deploy.sh` checks the delegation before its first write, as `stages/030-private-model-serving/deploy.sh` does with `scripts/stage-apps.sh delegated`.
4. Write the components: start from an Application and a component folder of a neighbouring stage. A new operator needs its Subscription and its `OPERATOR_POLICY` entry in `scripts/lib.sh` in one commit.
5. Write `deploy.sh` and `validate.sh` from a neighbouring stage. `validate.sh` proves what the viewer sees (an authenticated request answered, a page served, a workload admitted), not only that objects exist.
6. Write the stage README with `project-documentation-authoring`.
7. Update what lists the stages: the stage tables, the stage count and the script lists in `README.md`; the learning path in `docs/README.md`; the deployment order in `docs/OPERATIONS.md`; the validation list in `CONTRIBUTING.md`; the `## Next Stage` link of the stage before it. Add the capability to the root architecture diagram when a platform layer gains one.
8. A newly deployed component gets a skill, or its book a route, with `project-red-hat-doc-skill-authoring`.
9. Run `scripts/validate-stage-flow.sh`, then review with `review-gitops-change`. With a cluster, run the stage `deploy.sh` and `validate.sh` and prove them as `stages/AGENTS.md` ("Proof") says.
10. Land the README, the components, the Applications, the scripts and the document updates as one change.

## Renumber or rename a stage

A stage number is part of names, so a renumbering is a move, not an edit.

- The number is in: the directory under `stages/` and under `gitops/stages/`; every Application's file name, `metadata.name`, `demo.rhoai.io/stage` label, `source.path` and `demo.rhoai.io/deploy-script` annotation; tracking-id checks and cross-stage calls in the stage scripts (`scripts/stage-apps.sh status NNN`, another stage's `validate.sh --readiness`); the component READMEs; the documents of step 7. Find them with `git grep -n` for the old number and the old slug.
- A platform stage on a live cluster: the Application names and source paths change, so follow `gitops-move-applications` (rename) on a branch of its own. Editing the names on the tracked branch makes the old Applications prune their objects.
- A workflow stage has no Application. Rename the directory and fix the references, including the Stage 070 components and the scoped `AGENTS.md` that name it.

## Process rules

- Do not drop, downgrade or defer a component of an agreed scope on your own. When it is blocked, costly or better in a later stage, stop and ask. A deferral enters `BACKLOG.md` only after the user accepts it.
- Stop before implementing when: the concept has no clear value for its audience; the official documentation of a component cannot be found or read; a field, an API version, a channel or an image cannot be confirmed; two components would own one object; or the README would claim something the manifests and `validate.sh` do not provide.

## Done when

- `scripts/validate-stage-flow.sh` passes, and `review-gitops-change` has no open finding.
- On a live cluster `deploy.sh` is idempotent and `validate.sh` exits 0, or the change says "Not validated against a live cluster. Static review only."
- Every claim in the stage README is backed by a manifest and a check.
- The documents of step 7 name the stage, and the architecture diagrams show its components.
- Every deferral is accepted by the user and recorded in `BACKLOG.md`.

## Related skills

`project-documentation-authoring`, `review-gitops-change`, `gitops-move-applications`, `project-red-hat-doc-skill-authoring`.
