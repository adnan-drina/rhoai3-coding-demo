---
name: maintain-rules-and-skills
metadata:
  author: rhoai3-coding-demo
  version: 4.1.0
  skill-group: "Project Structure"
description: >
  Decide where a piece of agent guidance belongs and create, change, audit or
  remove it: root or scoped AGENTS.md, skill, hook, MCP server, checker or doc
  map route. Use when changing anything under .agents/, an
  AGENTS.md or a tool bridge.
---

# Maintain the agent harness

The harness is `AGENTS.md` (root and scoped), `.agents/` and the tool bridges (`.claude/`, `.cursor/`, `.codex/`, `.mcp.json`). This skill says what each artifact is for. Read `references/loading-and-budgets.md` for what each tool loads, the budgets and the checks behind them, Stage 130, and version statements.

## What the harness is for

It helps an engineer implement Red Hat products here the way the official documentation describes. It holds what an agent cannot get from that documentation: which documented option this repo chose, where the choice lives in Git, and what breaks when it changes.

| Kind of knowledge | What it is | Where it lives |
|---|---|---|
| Product practice | What the product does and how Red Hat says to configure it | The official documentation at the doc map's version. The harness holds a link, never a copy |
| Repo choice | The documented option this repo uses, the file that holds it, and the pitfall that makes it non-obvious | A skill, and the component README for people |
| Use-case knowledge | What happened in one run, incident, upgrade or review, and who ruled on it | The stage README, `docs/`, `BACKLOG.md`, or Git history |

**The test.** Remove the dates, the run and card IDs, and the names of who decided. If a sentence remains that still changes what an agent does after the next upgrade and the next run, keep that sentence. If nothing remains, it is history.

**Name the Git source of a value; do not copy it.** A value that Git or a script holds (an operator minimum in `OPERATOR_POLICY` in `scripts/lib.sh`, a quota, a list of names, a timeout) is written once, there. Guidance names the file and the key. A copy drifts and no check notices, except `OPERATOR-MIN` and `COPIED-MIN` for operator minimums.

## Choose the artifact

Ask in this order. Stop at the first yes.

1. **Can a script decide it?** A hook when it must stop an action as it happens; a checker in `.agents/tools/` when it can wait for the gate. Text may explain a check, never replace one.
2. **Is it in the official documentation?** A link in the skill that owns the capability, and a route in the doc map.
3. **Does an agent need it on most tasks, in any directory, and is a miss costly?** A line in root `AGENTS.md`.
4. **Does it constrain every change under one directory?** That directory's `AGENTS.md`.
5. **Is it what an agent needs to change or operate one capability this repo deploys, or to carry out one repeatable task?** A skill.
6. **Does the task need its own context window?** No file: the agent runs the skill in a subagent of its own tool.
7. **Is it authoritative data that lives outside the repo?** An MCP server.
8. **Is it for people: why, what, how, a walkthrough, a runbook, a symptom and its recovery?** A component README, a stage README or `docs/`.
9. **Is it open work or a known gap with a removal condition?** A `BACKLOG.md` entry.
10. **Otherwise** it is a commit message. Git history is the archive.

## The artifact types

**Root `AGENTS.md`** is the contract every session needs: what the repo is, where things are, the cluster guard, the security posture, how to validate, and where the scoped instructions and skills are.

- *Loaded:* at session start by every tool. It is the only harness text all of them load.
- *Budget:* at most 150 lines and 12,000 characters.
- *Add a line when:* an agent gets most tasks wrong without it, a miss is costly, and no script can decide it.
- *Remove a line when:* a fresh model does it unprompted; a hook or checker enforces it; it applies to one directory or one task; or it copies a value Git holds (a version, a count, a list of names).

**Scoped `AGENTS.md`** is this repo's form of a rule: constraints on every change under one directory. A separate rules directory is not used, because no tool loads one.

- *Loaded:* by path, in the tools that support nested files. Root `AGENTS.md` names each scoped file, for the tools that do not.
- *Budget:* at most 120 lines, 60 for a single stage, and four files besides the root.
- *Create when:* the constraint binds files in one directory, an agent editing there breaks something without it, and no script decides it.
- *Remove or merge when:* it restates a script, a checker or a skill; it is a procedure; it narrates a ruling; or it lists skills.

**Skill** holds what an agent needs to change or operate one deployed capability, or to carry out one repeatable task: the repo decisions with their file paths, the procedure and its validation command, the pitfalls, and links to the official sections.

- *Loaded:* name and description sit in every session's catalogue; the body loads on activation. A skill named in `AGENTS.md` that your tool does not list is still guidance: read its `SKILL.md` from disk.
- *Budget:* description at most 300 characters, all descriptions at most 16,000, `SKILL.md` at most 150 lines.
- *Frontmatter:* `name` equal to the folder, `description`, `metadata.skill-group` (its row in the `AGENTS.md` table) and, for a product skill, `metadata.product`.
- *Create when:* it holds at least three repo decisions or pitfalls an agent would get wrong from the official documentation alone, each naming a file in Git, and no existing skill has the trigger.
- *Remove or merge when:* the capability is not deployed; it always loads with another skill for the same change; its body is mostly links or copied values; or a copied value has drifted from Git.
- Product skills follow `project-red-hat-doc-skill-authoring`. The format rules are in `agentskills-authoring`.

**Skill `references/`** hold detail that only some activations need, one level deep, repo-owned content only. `SKILL.md` names each file and says when to read it. Never capture an external source: link it.

**Hook** stops or annotates an action as it happens. The implementation is one script in `.agents/hooks/` with a unit test; the wiring is per tool.

- *Create when:* a wrong action is costly or cannot be undone, and a script can decide from the command or the file alone. A hook that blocks is wired for every tool in the same commit.
- *Remove when:* it only reminds; its output does not reach the agent on the wired event; or it needs judgement.

**Subagent** files are not tracked. A subagent definition lives in one tool's folder and carries instructions there, so it splits the harness by tool. A task that needs its own context window (large output, a read-only review) is a skill the agent runs in a subagent of its own tool.

**MCP server** gives access to authoritative data outside the repo that changes without us. Its tool descriptions cost context in every session. Add one only when agents must read a source the repo should not copy and the configuration holds no secret.

**Checker script** (`.agents/tools/`) decides properties of files: sizes, inventories, link versions, dead paths, copied values. A statement in this guide that a script can decide lands with its check and unit test in the same commit.

**Doc map route** says which official book and section, at which version, backs which skill. A capability the repo does not deploy gets a route with `status: not-deployed` and a one-line note. It gets no skill.

| For people, not agents | Holds |
|---|---|
| Component README, stage README, `docs/` | Why, what, how, walkthroughs, runbooks. A skill names the README; it does not copy it |
| `BACKLOG.md` entry | Open work, known gaps and workarounds, each with a removal condition |
| Git history only | What was decided, when, by whom and in which run; retired approaches; text removed from the harness |

## Change the harness

- Shared guidance applies to every contributor and holds no secret and no machine path. Bridge files hold wiring only.
- Move content before deleting it. The commit that removes harness text puts the facts this guide keeps in their new home and names the last commit that held the full text.
- Update the `AGENTS.md` skill table and the doc map routes in the commit that makes them stale.
- Check a new or merged skill's triggers the way `agentskills-authoring` describes before it lands.
- Run the gates after every commit:

```bash
python3 .agents/tools/check-doc-links.py --report
python3 .agents/tools/skill-inventory.py --report
python3 .agents/tools/check-doc-links.test.py
python3 .agents/tools/skill-inventory.test.py
python3 .agents/hooks/guard-openshift-command.test.py
python3 .agents/skills/agentskills-authoring/scripts/validate-skills.py --all
scripts/validate-stage-flow.sh
git diff --check
```

To audit, run `python3 .agents/tools/skill-inventory.py --budget` first. It prints the size of the always-loaded text and every finding. Then read one skill group at a time against the create and remove tests above.
