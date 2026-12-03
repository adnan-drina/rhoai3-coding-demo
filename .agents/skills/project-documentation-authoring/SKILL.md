---
name: project-documentation-authoring
metadata:
  author: rhoai3-coding-demo
  version: 2.0.0
  skill-group: "Project Structure"
description: >
  Use when writing or changing README.md, a stage or component README,
  docs/OPERATIONS.md, docs/TROUBLESHOOTING.md or BACKLOG.md, deciding which
  document holds a fact, adding stage screenshots, or checking the documents
  after a script, manifest or stage change.
---

# Write and check the repo documents

The documents are for people: why, what, how, and the runbook. The constraints on a stage README (headings, readers, trust-boundary wording, what is not a runbook) are in `stages/AGENTS.md` ("Stage READMEs"). The headings of a component README are in `gitops/AGENTS.md` ("Layout"). This skill holds the rest: which document holds a fact, how to write it, and what to check after a change.

## Which document holds what

| Content | Document |
|---|---|
| The workshop story, the three platform layers, the stage list, how to start | `README.md` |
| Why a stage's capability matters, what the stage adds, what to notice, its trust boundaries | `stages/NNN-slug/README.md` |
| One component: its objects, how it deploys (a hook Job, a delegated field, a channel), what it depends on and what uses it, its checks, its alignment with the official documentation | `gitops/stages/NNN-slug/NNN-<component>/README.md` |
| When to run each task script of a stage | The `README.md` of the task subfolder |
| Prerequisites, deployment order, validation strategy, day-2 operation, what a script does | `docs/OPERATIONS.md` |
| A symptom with its cause, diagnosis and recovery | `docs/TROUBLESHOOTING.md` |
| Where product versions come from, and which source wins | `docs/PLATFORM_BASELINE.md` |
| Open work, workarounds and known limitations, each with the condition that removes it | `BACKLOG.md` |
| The exact deploy and check behaviour | The stage `deploy.sh` and `validate.sh`. A document names the script and the option. It does not copy the body |
| What was decided, when, in which run and by whom | The commit message |

`docs/README.md` is the index of `docs/` and of the stage READMEs: update it when a document or a stage is added.

## Write

1. Read the document you change, and the documents next to it in the table, before you write.
2. Take every fact from Git. Open the script, the manifest and the Application before you describe behaviour or name an Application, a namespace or a resource.
3. For product behaviour, link the official section at the doc map's version. For messaging and positioning, use official Red Hat product pages and articles as support: read the README's own `## References` links first, and open with this repo's storyline. The order of authority is in `docs/PLATFORM_BASELINE.md` ("Source hierarchy").
4. If the documentation and the implementation disagree, say so in the document and check the installed schema (`oc explain`) or the live cluster.
5. For a stage README or the root README, read `references/readme-standard.md`.
6. Label a deferred or future capability as such. When it is work somebody will do, it has a `BACKLOG.md` entry.
7. After the edit, run the checks in `references/consistency-checks.md` and report which documents you updated, which you checked, and what needs a live cluster to confirm.

## Operations and troubleshooting

- A new entry in `docs/TROUBLESHOOTING.md` uses the format that file defines ("Use this format for new entries"). Its heading is the symptom as the reader sees it.
- Give the read-only diagnosis before any recovery command. A destructive command appears only with a safety note and when there is no safer way.
- A command is in a fenced `bash` block, complete and scoped: namespace and resource names as they are in Git, ready to paste.
- Use a table for stage mappings and exit codes. A warning stands on a line of its own, not inside a paragraph.
- `docs/OPERATIONS.md` covers every current stage: its place in the deployment order and its operating notes.
- Describe what a script does and when to run it. Do not paste its body: the script is the source of truth.

## Pitfalls

- `docs/OPERATIONS.md` and `docs/TROUBLESHOOTING.md` carry banners that mark the sections below them as historical. Check a statement from such a section against the script before you repeat it. When you rewrite the section, remove what the banner covered.
- `scripts/validate-stage-flow.sh` checks the headings of a component README. It checks only that a stage README exists. Compare a stage README with the heading list in `stages/AGENTS.md` by hand.
- A README must not claim a capability that the manifests and the stage `validate.sh` do not provide. When the implementation shrinks, the claim goes in the same change.
- A version or a channel written in a README is a copy. It must equal the pin that `python3 .agents/tools/check-doc-links.py --versions` prints. The checker compares documentation links with the map, not prose.
- A statement about the live cluster that Git cannot prove (a version observed, a screen seen working) needs a live check. Say what you could not confirm.

## References

- `references/readme-standard.md`: what a stage README and the root README hold beyond their headings: the architecture diagram, screenshots, the step format of a workflow stage, the shape of the root README. Read it when you write or restructure a README.
- `references/consistency-checks.md`: the checks to make in the documents after a change, by kind of change, and the content check of each stage README section. Read it after a change to a script, a manifest, a stage or a workaround, and when you review a README.

## Related skills

`project-demo-stage-authoring` (a new stage), `review-gitops-change` (the manifests), `prepare-pr-summary`.
