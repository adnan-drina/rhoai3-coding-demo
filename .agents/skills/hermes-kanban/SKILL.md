---
name: hermes-kanban
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  skill-group: "Hermes Agent"
  hermes-version: "0.20.5"
  hermes-tag: "v2026.8.19"
description: >
  Work on the Stage 130 Hermes runtime: Kanban cards, runs and run endings on
  the patched fork, worker profiles and the dest CLI. References cover
  configuration, hooks, Managed Scope, SOUL files and skill discovery. Use
  when designing, minting, watching or reviewing dest cards, or changing
  dest-init.
---

# Hermes Kanban (Stage 130 dest)

This is the one skill for the Stage 130 Hermes runtime. Kanban is here; each other topic is a reference:

| Read | When | Cited in runtime comments as |
|------|------|------------------------------|
| `references/configuration.md` | Changing config keys, model wiring, context length, compression or worker profiles | `hermes-configuration` |
| `references/hooks.md` | Changing the K2 hook, its matcher or hook consent | `hermes-hooks` |
| `references/managed-scope.md` | Changing pins, the managed directory, or a claim about enforcement | `hermes-managed-scope` |
| `references/personality.md` | Authoring or debugging a SOUL.md | `hermes-personality` |
| `references/skills.md` | Adding a dest skill, `skills.external_dirs`, the `--skills` preload | `hermes-skills` |

## Authority

Upstream docs at tag `v2026.8.19` ([Kanban][kanban], [tutorial][tutorial],
[worker lanes][lanes], [CLI][cli]) describe stock Hermes. Stage 130 runs a
qualified local fork of that tag (`ARG HERMES_VERSION` in
`stages/130-ai-autonomous-migration/hermes-runtime/build-recipe/Dockerfile`).
Where a patch changes behaviour, the patch and the "Patch responsibilities"
table in `stages/130-ai-autonomous-migration/hermes-runtime/README.md` win.
Dest facts live in the rules under Related; this skill points to them.

Patches that change how a Kanban run ends or what it records:

- 0001-0004: guardrail loop halts; 0004 records a halted worker as a failed run.
- 0005: exhausted incomplete-output recovery ends the run as a named failure.
- 0006: exhausted HTTP 429 or billing wall exits 75; reaped as the neutral `rate_limited` requeue, no failure counted.
- 0009: local request-allowance exhaustion is a neutral, resumable deferral.
- 0011: a worker stop request ends the run (dispatcher-owned worker only).
- 0013: `kanban_request_review` / `kanban_request_changes` are terminal exits (upstream backport).
- 0016: the `--skills` preload appends one run-bound `preload` row to the task ledger.
- 0018: a repeated loop-escalation start is a guardrail halt (`loop_escalation_restart_halt`); retry start via `HERMES_START_ESCALATED_TURNS`.
- 0021: an unreachable request ceiling ends the run with `context_ceiling_unreachable` (`STOP WORKER_CONTEXT_CEILING`) without sending.

Patches 0007, 0010, 0012, 0014, 0015, 0017, 0019 and 0020 change pacing,
guardrails and tool output inside a run.

## Which primitive

| Need | Dest choice | Why |
|------|-------------|-----|
| Phase or story work (M1-M5) | Kanban card | Durable, audited, recoverable; Hermes owns orchestration (Stage 130 README, Act D) |
| Fork-join sub-agent ([Delegation][delegation]) | Not used | `delegate_task` is denied by K2 (`.hermes/kernel/pre_tool_call.sh`) and the dest-init `pre_tool_call` matcher includes it |
| Open-ended goal loop ([Goals][goals]) | Not used | No `--goal` on dest mint: `.agents/rules/native-kanban-alignment.md` item 12 |
| Card graph creation | `k4_mint.py` CLI translation | Workers never create or link cards (K2 graph-mutation veto); swarm/decompose-as-mint is banned (same rule, item 4) |

## Repo decisions

| Decision | Where in Git | Upstream section |
|----------|--------------|------------------|
| Dispatcher pins (`dispatch_in_gateway`, `review_dispatch`, `failure_limit`, `max_in_progress`, `dispatch_interval_seconds`, `auto_decompose: false`) and their refusal checks | `gitops/stages/070-advanced-app-platform/070-devspaces/maas-api-key-provisioning.yaml` (dest-init `kanban` block) | [Kanban][kanban] |
| Three profiles: `orchestrator`, `implementer`, `reviewer`, created `--no-alias`, never `--clone` | `stages/130-ai-autonomous-migration/scaffold-repo/quarkus-migration-scaffold/.hermes/config/profiles/*.yaml.template` | [Kanban][kanban] |
| Profile toolsets and `agent.disabled_toolsets` per profile | same templates | [Tools][tools] |
| Implementer ends with `kanban_request_review`; reviewer `kanban_complete` is hook-refused until the paved-road audit is green | `.agents/rules/native-kanban-alignment.md` items 2 and 6; `.hermes/kernel/pre_tool_call.sh` | [Kanban][kanban] |
| Cards minted by K4, stories parent to M2, implementer stories carry `--skill` and `--workspace dir:/projects/modernized` | `.hermes/kernel/k4_mint.py`; `native-kanban-alignment.md` items 13, 16, 17 | [CLI][cli] |
| M2 to M3 is native dispatch, no second gate; M2 PLAN assignee | `.agents/rules/m2-m3-native-dispatch.md`, `.agents/rules/m2-plan-assignee-implementer.md` | [Kanban][kanban] |
| Dest M1-M4 cards use `--max-retries 1` | `native-kanban-alignment.md` item 12 | [Kanban][kanban] |
| Per-run prompt-token budget ends a run through the native failure path | `.hermes/kernel/run_budget.py` | [Kanban][kanban] |
| Board, logs and DBs under the run's `HERMES_HOME` | `.agents/rules/profile-home-contract.md` | [Environment variables][env] |

`.hermes/` is `stages/130-ai-autonomous-migration/scaffold-repo/quarkus-migration-scaffold/.hermes/`.

## Toolsets

- The `kanban` toolset is opt-in and is not switched on by `all`. Dispatcher-spawned
  workers still receive `kanban_*` tools through `HERMES_KANBAN_TASK` even when
  the profile does not list `kanban` (comment in `implementer.yaml.template`).
- The orchestrator template seats `kanban`, `gateway`, `memory` and disables the
  write toolsets; do not seat the `hermes-gateway` preset (it re-expands core tools).
- The reviewer keeps `kanban` and `terminal`; file, code execution and delegation
  stay disabled so it cannot author the evidence it audits. K2 enforces the same
  per-profile denials in `pre_tool_call.sh`.

## Sessions and run accounting

- No `worker_session_id` metadata convention remains in Git; do not ask workers for one.
- The run report counts requests and tokens from each profile's `state.db`
  `sessions` rows with `source='kanban'` (`.hermes/skills/evaluation/run-report/scripts/run-report.py`).
- The run budget takes the hook payload `session_id`, else `HERMES_SESSION_ID`
  (`.hermes/kernel/run_budget.py`). See [Sessions][sessions].

## Procedure

1. Read the rule that owns the area first (Related), then the patch table.
2. Start `hermes kanban watch` before creating any card (Stage 130 README, Act D).
3. Mint through `k4_mint.py`; the only hand `kanban create` is the README's M1 seed.
4. After every spawn, read the worker log in the same turn
   (`.agents/rules/kanban-log-watch.md`). A `running` or `done` row is not observation.
5. Name a run ending by its event or patch reason (`rate_limited`,
   `context_ceiling_unreachable`, guardrail halt, `gave_up`, `stale`,
   `protocol_violation`), never "the task failed".

## Dest CLI verbs

```shell
export HERMES_HOME=/projects/modernized/.hermes/home   # Stage 130 README, Act D
hermes kanban watch --interval 1      # before any create
hermes kanban list
hermes kanban show <task_id>          # what the worker sees
hermes kanban runs <task_id>          # attempt history; task_id required
hermes kanban log <task_id>           # official worker log
hermes kanban diagnostics --json      # stranded tasks, board health
hermes kanban assignees --json        # profiles that exist
hermes -p <profile> config set ...    # profile templates, applied dest-time
hermes doctor                          # pinned-key report; precedence, not a boundary
hermes hooks doctor                    # run by dest-init after seeding hooks
```

## Pitfalls

- Never `hermes kanban daemon --force` (claim races). No gateway, no dispatch.
- Unknown assignee names fail silently; check `kanban assignees`.
- Workers cannot see sibling cards; every card body carries the decisions it needs.
- A 429 requeue (0006) and an allowance deferral (0009) are neutral: do not count
  them as failures toward `failure_limit`.
- Review handoff is terminal (0013); `kanban_block` is escalation, not review feedback.
- Do not dest-apply review settings onto boards that predate the reviewer profile.
- No secrets, tokens or PII in card summaries or metadata; rows are durable.
- The Hermes dashboard (`:9119`) is operator-only, not part of the demo acts.

## Related

Rules (`.agents/rules/`): `kanban-log-watch`, `native-kanban-alignment`, `m2-m3-native-dispatch`, `m2-plan-assignee-implementer`,
`profile-home-contract`, `external-dirs-home-contract`, `managed-scope-enforcement`, `k2-env-assignment-not-access`.

[kanban]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/features/kanban.md
[tutorial]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/features/kanban-tutorial.md
[lanes]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/features/kanban-worker-lanes.md
[cli]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/reference/cli-commands.md
[tools]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/features/tools.md
[sessions]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/sessions.md
[env]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/reference/environment-variables.md
[delegation]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/features/delegation.md
[goals]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/features/goals.md
