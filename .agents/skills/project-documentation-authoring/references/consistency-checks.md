# Check the documents after a change

Read this after a change to a script, a manifest, an Application, a stage or a workaround, and when you review a stage README.

What `stages/AGENTS.md` ("Stage READMEs") and `gitops/AGENTS.md` ("Layout") state is not repeated here: the heading lists and their order, the trust-boundary wording, no compliance claim, runbook content in `docs/`, documentation links at the doc map's version.

## Mechanical checks first

```bash
scripts/validate-stage-flow.sh                        # a README per stage and task folder; component README headings
python3 .agents/tools/check-doc-links.py --report     # docs.redhat.com link versions in READMEs and docs/
python3 .agents/tools/check-doc-links.py --versions   # the pin a version written in a README must equal
git diff --check
```

No script makes the checks below.

## By kind of change

| Change | Check |
|---|---|
| A stage added, removed, renamed or renumbered | The stage tables, the stage count and the script lists in `README.md`; the learning path in `docs/README.md`; the deployment order in `docs/OPERATIONS.md`; the validation list in `CONTRIBUTING.md`; the `## Next Stage` link of its neighbours (`## Previous Stage` on the last stage) |
| An Application added, renamed or moved | The component list of the stage README; the header table of the component README (Application, deployed by, validated by, sync, depends on, used by) and of each component that names it; the commands in `docs/OPERATIONS.md` and `docs/TROUBLESHOOTING.md` |
| An option, a check name or an exit code of `deploy.sh` or `validate.sh` | `## Deploy And Validate` of the stage README; "Running The Workshop" in `README.md`; `docs/OPERATIONS.md`; "Validated by" in the component README; the folder README of a task script |
| The components or objects a stage deploys | The architecture diagram and delta list of the stage README; the "What" tables of the component README; the root diagram when a platform layer gains or loses a capability |
| Model serving, gateway or MaaS behaviour | Every statement about a private model and about an external model still holds; the role of MaaS as the control point for model access is still described correctly; a tool boundary is still stated apart from model access |
| An operator channel or a product version | A version or channel written in a README equals the pin; the links are at the map's version |
| A workaround added, changed or removed | Its `BACKLOG.md` entry (what it does, why, the files, the condition that removes it) is added, updated or removed; the symptom has an entry in `docs/TROUBLESHOOTING.md`; a comment at the code names the entry |
| A namespace, a resource, a route or a script renamed | `git grep` the old name in the READMEs and in `docs/`: every command names a real object |

## Stage README sections

For a platform stage. Review each section against its line.

| Section | Check |
|---|---|
| Opening and `## Why This Matters` | It leads with this workshop's storyline and the enterprise concern. An article, a blog or a product page supports the point after the role of the stage is clear; it is not the opening voice. It names the stage it builds on and does not lean on the capabilities of later stages. |
| `## Architecture` | The diagram shows what Git deploys today. The delta list below it says what is new in this stage, what was already available and what the combination gives. |
| `## What This Stage Adds` | A capability sentence and a short list in product language. It is not a manifest inventory: object lists, field paths, hook Jobs, probe timings and check behaviour belong in the component READMEs. A resource kind or name appears only when it is a concept the stage teaches. An item links its component README, not a manifest. |
| `## What To Notice And Why It Matters` | The proof points a presenter shows, each with the reason it matters to an enterprise: privacy, sovereignty, identity, quota, telemetry, credentials or the external-provider boundary, where the stage touches them. |
| `## How Red Hat And Open Source Make It Work` | One to three short paragraphs on how the products and the upstream projects fit together. It keeps the support status and any deviation the demo makes. It does not repeat the product list or the project list and holds no operating detail. |
| `## Trust Boundaries` | Only the boundaries this stage introduces: privacy, sovereignty, model provider, credentials, tool context. A stage that exposes tools (MCP servers, agent tools) states the tool boundary apart from model access. |
| `## Red Hat Products Used` | Only the products and productized components this stage uses. No product of a later stage, no downstream consumer, no product named for context. |
| `## Deploy And Validate` | The commands match the options the scripts have today. A task script links the README of its folder. |
| The whole README | Continuity with the neighbouring stages is carried by the opening, the diagram, the trust boundaries and `## Next Stage`. It has no section of its own. |

## Report

Say what changed, which documents you updated, which you checked and found current, and which statements need a live cluster to confirm.
