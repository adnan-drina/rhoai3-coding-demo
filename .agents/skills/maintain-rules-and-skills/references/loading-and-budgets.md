# Loading, budgets, hooks, Stage 130 and versions

Detail behind `SKILL.md`. Read the section you need.

- [What each tool loads](#what-each-tool-loads)
- [Budgets and the checks that enforce them](#budgets-and-the-checks-that-enforce-them)
- [When a constraint must be a hook or a check](#when-a-constraint-must-be-a-hook-or-a-check)
- [Skill granularity and descriptions](#skill-granularity-and-descriptions)
- [What earns always-on cost](#what-earns-always-on-cost)
- [Stage 130 and Hermes](#stage-130-and-hermes)
- [Version statements](#version-statements)
- [Examples of the three kinds of knowledge](#examples-of-the-three-kinds-of-knowledge)
- [Sources](#sources)

## What each tool loads

Read from each tool's documentation on 2026-12-02. Only the Claude Code column was also observed in a session. Re-read the sources below before relying on a cell.

| Artifact | Claude Code | Cursor | Codex | VS Code Copilot |
|---|---|---|---|---|
| Root `AGENTS.md` | At session start, when no `CLAUDE.md` exists | Yes | Yes | Yes |
| Nested `AGENTS.md` | When it reads a file in that directory | For files in that directory and below | Only from the repo root down to the start directory | Yes |
| `.agents/skills/` | Only through `.claude/skills`, a tracked link to `../.agents/skills`. It scans no other project folder | Yes | Yes | Yes, per the GitHub documentation |
| Hooks | `.claude/settings.json` | The hooks in `.claude/settings.json` (on by default; this repo has no `.cursor/hooks.json`) | `.codex/hooks.json` | The hooks in `.claude/settings.json` (a Preview feature) |
| Subagent stubs | `.claude/agents/` | `.cursor/agents/` | `.codex/agents/` | Its own agent files |
| MCP servers | `.mcp.json` | `.cursor/mcp.json` | The user's own `config.toml` only | `.mcp.json` |
| Any other file under `.agents/` | Only when opened | Only when opened | Only when opened | Only when opened |

What follows from the table:

- Root `AGENTS.md` is the only harness text every tool loads. Codex stops reading its instruction chain at 32 KiB.
- No tool loads a plain Markdown rules directory. Path-scoped rules exist only in tool-specific forms. The shared path-scoped mechanism is the nested `AGENTS.md`.
- An `AGENTS.md` inside a scaffold (`scaffold-repo/`) is a deliverable for the workspace agent, yet tools that load nested files read it as an instruction when an agent works beside it. Scoped files and root `AGENTS.md` say so.
- Cursor gets its hooks from `.claude/settings.json`. A `.cursor/hooks.json` would make each hook run twice there, so the repo has none. If Cursor's setting for hooks from other tools is off, Cursor runs no hook; `scripts/lib.sh` still checks the cluster inside every stage script.
- `.claude/skills` is one link to the whole folder, so a new skill needs no second step. The Claude Code documentation describes a link per skill inside `.claude/skills/`; a link in place of the folder is not described and was not observed in a session. If Claude Code lists no shared skill, replace the link with a folder that holds one link per skill, and change the `SKILLS-LINK` check with it. A tool that reads both `.agents/skills/` and `.claude/skills/` can list a skill twice.

## Budgets and the checks that enforce them

`python3 .agents/tools/skill-inventory.py` reports each code. `REPORT_ONLY` in the script lists the codes that do not fail the gate.

| Limit | Value | Code | Basis |
|---|---|---|---|
| Root `AGENTS.md` | 150 lines, 12,000 characters | `AGENTS-SIZE` | Claude Code asks for under 200 lines per instruction file; Codex caps the chain at 32 KiB |
| Scoped `AGENTS.md` | 120 lines; 60 for one stage; 4 files | `SCOPED-SIZE` | Same |
| One description | 300 characters | `DESC-LONG` | agentskills.io and Anthropic: about 50 to 100 tokens of metadata per skill |
| All descriptions | 16,000 characters | `DESC-TOTAL` | Claude Code lists skills within 1% of the context window; Codex within 2%, or 8,000 characters when the window is unknown |
| `SKILL.md` | 150 lines | `SKILL-SIZE` in `check-doc-links.py` (product skills) | The standard's ceiling is 500 lines and about 5,000 tokens |
| Run or ruling reference in an `AGENTS.md` or a skill | none | `RUN-REF` | Use-case knowledge is history |
| Machine path such as `/Users/<name>` | none | `LOCAL-PATH` | Shared guidance holds no machine path |
| Product version in root `AGENTS.md` or a description | none | `VERSION-COPY` | See version statements below |
| Blocking hook wired for one tool only | none | `HOOK-PARITY` | A guard that one tool skips is not a guard |
| `.claude/skills` is not a link to `.agents/skills` | none | `SKILLS-LINK` | Without it Claude Code lists no shared skill, and says nothing |

The constants in the script equal the values here. A limit changes here and in the script in one commit.

At the tightest published budget (8,000 characters) a tool keeps every name and drops the least-used descriptions. So the name must say the capability, and the first sentence of a description must work alone.

## When a constraint must be a hook or a check

A constraint is enforced, not written, when a script can decide it and a miss is costly or silent.

- It must stop an action as it happens: a hook. Today that is the cluster guard, `.agents/hooks/guard-openshift-command.py`, which blocks a mutating `oc` or `kubectl` command when the logged-in API server is not the one named in `.env`.
- It can wait for the gate: a checker in `.agents/tools/`, or `scripts/validate-stage-flow.sh` for the layout of stages and GitOps components.
- Text that only restates an existing check keeps one clause that names the check.

A hook that only prints a reminder is not a constraint. Remove it, or turn it into a check.

Wire a hook on an event whose output reaches the agent. In Cursor, `afterFileEdit` has no documented output; `postToolUse` and the `before*` events do. A blocking hook exits 2 with the reason on stderr: Claude Code, Codex and Cursor all read that as a deny. Cursor's `failClosed: true` also blocks when the hook itself crashes; the cluster guard does not set it, because `scripts/lib.sh` checks the cluster again inside every stage script.

## Skill granularity and descriptions

One skill per unit of work an engineer asks for.

- A component skill covers one capability the repo deploys: normally one Argo CD component, or a group of components that change together.
- A task skill covers one repeatable operation that has its own command and its own evidence.
- Never one skill per documentation book or chapter. Books are routes in the doc map.
- Two skills that must both load for the same change are one skill.
- A sub-topic that only some activations need is a reference file.
- A capability the repo does not deploy has no skill.

Published basis: agentskills.io asks for "coherent units", warns that skills "scoped too narrowly force multiple skills to load for a single task", and gives the test "Would the agent get this wrong without this instruction? If the answer is no, cut it."

Descriptions:

- Say what the skill covers and when to use it. Imperative voice: "Use when …".
- No versions, no copied values, no list of sibling skills.
- No default "Do NOT use" clause. Add one boundary clause only after a trigger check shows a false trigger.

The two published sources disagree on voice: agentskills.io says "Use imperative phrasing", Anthropic says to write in the third person. This repo follows agentskills.io, the cross-tool standard.

## What earns always-on cost

- A constraint says what must hold. A skill says how to do something. Text with steps, commands and expected output is a skill.
- Text that must hold even when no skill triggers goes in an `AGENTS.md`: the root when it applies anywhere, a scoped file when it applies to one directory.
- A line earns root `AGENTS.md` when all four are true: it applies to most tasks whatever the directory; a miss is costly or cannot be undone; no script can decide it; it fits in one or two lines.
- Anything in a scoped file that is costly to miss also gets a check where a script can decide it.

## Stage 130 and Hermes

Stage 130 knowledge lives in three places:

1. The stage directory's `AGENTS.md`, at most 60 lines: the standing constraints, each with one clause of reason and the code or test that enforces it.
2. One skill, `hermes-kanban`, for how to work on the runtime, with a reference file per sub-topic.
3. Git history for the rulings: who ruled, in which run, and what was superseded.

Why not elsewhere: the stage README is the walkthrough for people and no tool loads it for an agent; the stage's design documents are large and hold no agent constraints; a skill alone does not hold when no skill triggers; a scoped file alone has no room for the CLI verbs and the configuration generator.

The dest-init generator lives outside the stage directory, in the Stage 070 Dev Spaces component. The `AGENTS.md` under `gitops/` carries one line that sends an agent editing it to the Stage 130 file.

## Version statements

A product version may appear in:

1. A Git pin: Subscription channel, `startingCSV`, `OPERATOR_POLICY`, an image tag, a lock file.
2. The doc map's `docs_version`, which `check-doc-links.py` compares with the pin.
3. A documentation link, which the checker compares with the map.
4. A version-specific statement in a skill body or a scoped `AGENTS.md`: a sentence that is true only for a named version and names it, so that `check-doc-links.py --upgrade <family>` lists it.
5. The Hermes pin in the Hermes skill's frontmatter (`HERMES-PIN`).

It may not appear in root `AGENTS.md`, a skill name or a description. A "checked on" date belongs in the route's `reviewed` field, not in the skill.

An upgrade follows the worklist of `check-doc-links.py --upgrade <family>`: move the pin, then the map, then the links, then re-read each route's sections, then re-read each version-specific statement and keep, update or delete it.

## Examples of the three kinds of knowledge

From the review of 2026-12-02.

| Kind | Example | Why |
|---|---|---|
| Product practice | "Default catalog sources cannot be deleted, only disabled" | The official section says it. A link is enough |
| Product practice | "PVC expansion needs `allowVolumeExpansion` on the class and is one-way" | Same |
| Repo choice | "Removing a pointer from `ignoreDifferences` restores the Git value (`Removed`) on the next sync and uninstalls that component." | No documentation says it. It follows from this repo's delegation design |
| Repo choice | "Never ignore all of `/metadata/annotations` or `/metadata/labels`: it also hides `argocd.argoproj.io/tracking-id`" | A constraint on every Application here. The dated incident behind it is history |
| Use-case knowledge | A numbered ruling that opens with a run name, an operator timestamp and two amendment IDs | Nothing survives the test except what the code already enforces |
| Use-case knowledge | "Live z-streams (Automatic, no review): 1.24.1 on 2026-10-15, 1.24.2 on 2026-10-26" | A log. The Subscription and the operator policy hold the fact |

## Sources

Read on 2026-12-02. Three sets of pages had moved; the addresses below are where they resolved.

- Agent Skills standard: <https://agentskills.io/specification> and the skill-creation pages beside it.
- Anthropic Agent Skills: <https://platform.claude.com/docs/en/agents-and-tools/agent-skills/overview> and `best-practices` beside it.
- Claude Code: <https://code.claude.com/docs/en/memory>, and `skills`, `hooks`, `sub-agents`, `mcp`, `features-overview` beside it.
- AGENTS.md: <https://agents.md>.
- OpenAI Codex: <https://learn.chatgpt.com/docs/agent-configuration/agents-md> and the pages beside it.
- Cursor: <https://docs.grok.com/build> (rules, skills, hooks, subagents, MCP).
- VS Code Copilot: <https://code.visualstudio.com/docs/agent-customization/overview> and <https://docs.github.com/en/copilot>.

Gaps in the published guidance: no source gives a maximum number of skills or a total catalogue size; only Claude Code's features overview says when to use a hook rather than text ("Put guardrails in hooks"); `agents.md` gives no size guidance; no source describes a tool-neutral rules directory.
