---
name: agentskills-authoring
metadata:
  author: rhoai3-coding-demo
  version: 2.0.0
  skill-group: "Agent Skills Standard"
description: >
  Use when writing or editing a SKILL.md under .agents/skills/: its
  frontmatter and folder layout, what goes in the body or in references/,
  checking that the description triggers on the right requests, or measuring
  whether a skill improves the output.
---

# Author an Agent Skill

How to write or change a `SKILL.md` in this repo. `maintain-rules-and-skills` decides whether a piece of guidance is a skill at all and holds the budgets. A product skill also follows the contract in `project-red-hat-doc-skill-authoring`. The format is the Agent Skills standard: this file links its pages and does not copy them.

## The standard

| Read it for | Page |
|---|---|
| Frontmatter fields, name rules, folder layout, what a tool loads and when | [Specification](https://agentskills.io/specification) |
| A first skill, and where tools look for skills | [Quickstart](https://agentskills.io/skill-creation/quickstart) |
| What belongs in a skill and how prescriptive to be | [Best practices](https://agentskills.io/skill-creation/best-practices) |
| Writing a description and measuring its trigger rate | [Optimizing descriptions](https://agentskills.io/skill-creation/optimizing-descriptions) |
| Measuring the output with and without a skill | [Evaluating skills](https://agentskills.io/skill-creation/evaluating-skills) |

## Repo decisions

| Decision | Where it is held |
|---|---|
| A skill is a flat folder `.agents/skills/<name>/`. No nested skill folders. Which tool scans that path, and what the others do, is in the guide | `maintain-rules-and-skills`, `references/loading-and-budgets.md` ("What each tool loads") |
| Frontmatter is `name` (the folder name), `description` and `metadata`. Under `metadata`: `author: rhoai3-coding-demo`, `version` (the skill's own semantic version, never a product version), `skill-group`, and `product` for a product skill | `maintain-rules-and-skills` ("Skill") |
| The description is one folded scalar (`description: >`) and `metadata` holds plain `key: value` lines. Both checkers read frontmatter line by line, not with a YAML parser | `.agents/tools/skill-inventory.py` (`frontmatter`) |
| The size and description budgets are tighter than the standard's | `maintain-rules-and-skills`, `references/loading-and-budgets.md` ("Budgets and the checks that enforce them") |
| Detail that only some activations need is `references/<topic>.md`, one level deep, repo-owned content only. An external page is linked, never captured | `maintain-rules-and-skills` ("Skill `references/`") |
| A `scripts/` folder holds logic an agent would otherwise rewrite on every run. The checker of this skill is the example | `.agents/skills/agentskills-authoring/scripts/validate-skills.py` |

## Write or change a skill

1. Decide with `maintain-rules-and-skills` ("Choose the artifact", and the create and remove tests of a skill). Most new guidance belongs in an existing skill.
2. Take the content from this repo, not from general knowledge: the manifests and scripts, the component README, `docs/TROUBLESHOOTING.md`, `BACKLOG.md` and the fixes in Git history. Open each file a statement is about.
3. Keep a line only if an agent would get the task wrong without it. Name the file and key that hold a value instead of copying the value. Link an official page instead of restating it.
4. Order the body for use: when to use, the decisions with their paths, the procedure with its validation command, the pitfalls, the links.
5. Give exact commands where the order matters or a step cannot be undone. Give the reason where the agent has to judge. Offer one default, not a menu.
6. Keep a pitfall in `SKILL.md`. An agent does not open a reference file for a trap it does not know exists.
7. Move the rest to `references/<topic>.md` and write in `SKILL.md` when to read it: "read `references/x.md` when the sync hook fails", not "see references".
8. Write the description and check its triggers (next section).
9. Validate (below).

## Description

The rules (length, "Use when", no version, no list of sibling skills, no default "Do NOT use" clause) are in `maintain-rules-and-skills`, `references/loading-and-budgets.md` ("Skill granularity and descriptions"). In addition:

- Say what the user is trying to do and name the repo objects that give the task away: a path, a resource kind, a component name. Do not describe how the skill works.
- Measure the length the way the checker does: the folded lines joined with single spaces.

### Check the triggers

Do this for every new, merged or re-scoped skill before it lands.

1. Write three requests that should load the skill. Vary them: one names the object, one describes the need without the skill's own words, one hides the task inside a longer request.
2. Write two near-misses: requests that share its keywords but belong to another skill. Name that skill.
3. Read only the names and descriptions of this skill and its neighbours: the skills of the same group in the root `AGENTS.md` table and the skills your near-misses name. For each request, decide which skill a reader would pick from that text alone.
4. A request that should load the skill but picks another one, or none: the description is too narrow. Name the task or the object in more general terms.
5. A near-miss that picks this skill: the description is too broad. Name the repo objects it covers.
6. Do not paste the words of a failed request into the description. Fix the category the request stands for.
7. Add a boundary clause ("not for ...") only when steps 4 to 6 cannot separate two skills.
8. Two skills that the same requests always load together are one skill: merge them.
9. Put the five requests in the pull request description, so the reviewer can repeat the check.

A skill that still misfires in real sessions needs the measured method of [Optimizing descriptions](https://agentskills.io/skill-creation/optimizing-descriptions): a labelled set of requests with near-miss negatives, several runs per request because triggering is not deterministic, a fixed split into a training and a validation part, revisions driven by the training failures only, and the description chosen by its validation score. This repo holds no trigger eval set and no harness for one.

## Evaluate the output

No output eval set exists in this repo. Skills are checked by the gates below and by the trigger check. Evaluate the output when the value of a skill is in doubt (the remove test of the guide: a fresh model does the task unprompted) or before a large rewrite. The method is the standard's, in [Evaluating skills](https://agentskills.io/skill-creation/evaluating-skills):

- Run each test request twice in a clean context: with the skill, and without it or with the previous version. Without that baseline the result measures the model, not the skill.
- Write the assertions after the first outputs, grade each with evidence quoted from the output, and compare pass rate, time and tokens between the two runs.
- A skill that does not beat its baseline is removed or merged, not extended.

If a set is added, the standard keeps it in `evals/evals.json` inside the skill folder. Name it in that skill's `SKILL.md`.

## Validate

```bash
python3 .agents/skills/agentskills-authoring/scripts/validate-skills.py .agents/skills/<name>   # the standard: name, description, layout
python3 .agents/tools/skill-inventory.py --report    # repo budgets, dead paths, run references, machine paths, the skill table
python3 .agents/tools/check-doc-links.py --report    # skill names, documentation link versions, product skill size
wc -l .agents/skills/<name>/SKILL.md
```

The full gate list for a harness change is in `maintain-rules-and-skills` ("Change the harness").

## Pitfalls

- `validate-skills.py` passes a skill that breaks this repo's budgets. It tests the limits of the standard (the constants at the top of the script), which are looser.
- A limit in `skill-inventory.py` can be a ratchet above the guide's budget (guide, "Budgets and the checks that enforce them"). Passing the checker is not meeting the budget: measure the description yourself.
- `check-doc-links.py` reports `SKILL-SIZE` for product skills only. Count the lines of any other skill yourself.
- A path in `SKILL.md` that starts with `gitops/`, `stages/`, `scripts/`, `docs/` or `.agents/` must exist, or the inventory reports `DEAD-PATH`. A script of the skill itself is written with its full repo path, because a path that begins with `scripts/` is read as the repo's own folder. A placeholder (`NNN`, `<name>`, a glob) is skipped.
- A backticked name with a product prefix or `project-` on a line that contains the word "skill" is read as a skill reference. `check-doc-links.py` reports `MISSING-SKILL` when no such folder exists. The exceptions are listed under `skill_reference_ignore` in `.agents/references/red-hat-doc-map.yaml`.
- A renamed or removed skill is still named elsewhere. Run `git grep` for the name: the root `AGENTS.md` table, the doc map routes, the scoped `AGENTS.md` files, the stubs in `.cursor/agents/`, other skills, READMEs and `docs/`. Change them in the same commit.

## Related skills

`maintain-rules-and-skills`, `project-red-hat-doc-skill-authoring`.
