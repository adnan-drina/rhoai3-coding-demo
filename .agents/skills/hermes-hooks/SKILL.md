---
name: hermes-hooks
metadata:
  author: rhoai3-coding-demo
  version: 2.0.0
  skill-group: "Hermes Agent"
  hermes-version: "0.20.5"
  hermes-tag: "v2026.8.19"
description: >
  Use when changing or reviewing the Hermes hooks of the Stage 130 dest runtime:
  the K2 pre_tool_call shell hook (.hermes/kernel/pre_tool_call.sh) that dest-init
  copies into Managed Scope with fail_closed, its tool-name matcher (native
  kanban_complete and the outcome-board v2 tools), hooks_auto_accept for headless
  workers, the post_tool_call terminal observer, the hook event set at the pinned
  tag, and how the local guardrail patches count hook refusals. Do NOT use for
  Kanban run endings, dispatch or review handoff (use hermes-kanban) or other
  config keys (use hermes-configuration).
---

# Hermes Hooks (Stage 130 dest runtime)

Thin skill: repo wiring and pitfalls here, product behaviour in the upstream
pages at tag `v2026.8.19`. Those pages describe stock Hermes. Stage 130 runs a
patched fork (version 0.20.5, `ARG HERMES_VERSION` in
`stages/130-ai-autonomous-migration/hermes-runtime/build-recipe/Dockerfile`);
where a local patch changes behaviour, the patch and the "Patch
responsibilities" table in `stages/130-ai-autonomous-migration/hermes-runtime/README.md`
win over the upstream docs.

## Local patches that meet hooks

| Patch | Where it meets hooks |
|---|---|
| 0012 | A call refused before execution (a `pre_tool_call` hook such as K2, or a scope denial) now counts as a failed call of that tool; the 3rd consecutive identical refusal with identical text halts the turn (`identical_refusal_halt`) |
| 0002 | Fields a result-transform hook adds to a terminal result (spill path, timing) no longer make an unchanged repeat look like progress to the identical-call streak |
| 0001, 0003, 0014, 0015 | Loop halts and result stubs run in the guardrail controller, not as hooks; a hook cannot switch them off, and hook-added transport fields do not count as new output |
| 0019, 0020 | Change the result text of a cut foreground `terminal` call and of a `read_file` line cut; a `post_tool_call` observer receives the patched text |

Read the README rows for detail; do not restate them in hook code comments.

## Repo decisions

| Decision | Where in Git | Upstream section |
|---|---|---|
| One fail-closed `pre_tool_call` shell hook: K2 `pre_tool_call.sh` from the destination tree, copied into `$HERMES_MANAGED_DIR/agent-hooks/` with `timeout: 5`, `fail_closed: true` | dest-init generator in `gitops/stages/070-advanced-app-platform/070-devspaces/maas-api-key-provisioning.yaml` ("K2 REHOST" block); script `stages/130-ai-autonomous-migration/scaffold-repo/quarkus-migration-scaffold/.hermes/kernel/pre_tool_call.sh` | [Hooks][hooks] (shell hooks, `fail_closed`) |
| Matcher is a tool-name regex that names `kanban_complete` (not a terminal call), `skill_manage`, `delegate_task` and the write tools; outcome-board/v2 runs append `kanban_block`, `kanban_request_review`, `kanban_comment`, `kanban_attach`, `kanban_create`, `kanban_link` | same generator ("outcome-board hooks" block); contract `stages/130-ai-autonomous-migration/OUTCOME-BOARD-CONTRACT.md` | [Hooks][hooks] (matchers) |
| No K2 file on the destination: register an empty `pre_tool_call` and print a WARN, never fail postStart (a fail-closed copy of a missing path killed a postStart) | same generator ("EX-3" branch) | — |
| `hooks_auto_accept: true` at the top level of the managed config, so non-TTY Kanban workers register the shell hooks without the consent prompt; nested under `hooks:` it is read as an unknown event and never approves | same generator | [Hooks][hooks] (consent); [`agent/shell_hooks.py`][shellhooks] |
| `post_tool_call` observer `.hermes/kernel/post_tool_call.py` for `terminal`, copied beside K2, no `fail_closed` (only blocking events honour it) | same generator ("post-tool-call observer" block); scaffold `.hermes/kernel/` | [Hooks][hooks] |
| outcome-board/v1 (retired for new runs) adds an `on_kanban_dispatch_tick` reconciler (`.hermes/kernel/outcome_reconcile.py`); v2 registers none | same generator | [Hooks][hooks] |
| K2 is instrumentation against accidents, not a write fence or claimed control: the script sits in a workspace-writable managed dir | `.agents/rules/managed-scope-enforcement.md`, `.agents/rules/k2-env-assignment-not-access.md`, `.agents/rules/k2-opaque-not-pathless.md` | [Security][security] |

The older v1 branch (`write-set-hook.py` from
`.hermes/skills/harness/enforce-authority-boundary/`) only runs when those
scripts exist; the current scaffold does not ship them.

## Event set at the pinned tag

The authoritative list is `VALID_HOOKS` in [`hermes_cli/plugins.py`][plugins]
at `v2026.8.19`: 37 event names. That includes the Kanban worker and dispatcher
observers (`on_kanban_worker_spawned`, `on_kanban_worker_exited`,
`on_kanban_worker_stale_claim`, `on_kanban_task_updated`,
`on_kanban_dispatch_tick`), the stream observers and `pre_command`. The earlier
"23" and "24" counts came from the v0.20.0 docs page and are obsolete.
`VALID_HOOKS` is also the shell-hook allow-list, minus `SHELL_UNSUPPORTED_HOOKS`
(`transform_api_error_classification`). Read the set at the tag before adding an
event; do not trust a count in prose.

## Procedure

1. Change hook behaviour in the scaffold kernel (`.hermes/kernel/`), not in the
   dest-init generator. Change registration (matcher, timeout, event) in the
   generator.
2. When a new tool must pass through K2, add it to the matcher regex in both
   branches of the generator; a tool missing from the matcher never reaches the
   hook (dest-14: `kanban_complete` ran with the hook never invoked).
3. Keep `fail_closed: true` on `pre_tool_call` only; on other events the
   runtime ignores it with a warning.
4. Remember 0012: a worker that repeats a call K2 refuses halts on the third
   identical refusal. Make the refusal text name the missing artifact so the
   worker changes course instead.
5. dest-init copies the script and writes the registration at workspace
   postStart, so a hook change reaches a dest only after publish and the next
   workspace start (see `hermes-kanban` and the Stage 130 README).

## Validation

```bash
S=stages/130-ai-autonomous-migration/scaffold-repo/quarkus-migration-scaffold/.hermes/kernel
python3 "$S/k2_selftest.py"            # K2 decisions on recorded command shapes
python3 "$S/post_tool_call.test.py"    # observer
./stages/130-ai-autonomous-migration/validate.sh
```

On a live dest seat: `hermes hooks list` (registered hooks and consent),
`hermes hooks doctor`, and the hook-written breadcrumb
`evidence/receipts/hook/complete-invocations.jsonl` (absent means the hook
never ran for a complete). The postStart log prints
`EX-3: fail_closed pre_tool_call from .hermes/kernel/pre_tool_call.sh` when K2
registered.

## Pitfalls

- Shell hooks are fail-open by default; exit code 2 blocks only
  `pre_tool_call`.
- The consent allowlist keys on the command string, not a file hash: an edited
  K2 script stays trusted. Combined with the writable managed dir, the agent
  can rewrite the hook (rule `managed-scope-enforcement.md`).
- Gateway hooks (`HOOK.yaml`) do not load in CLI or Kanban worker processes;
  dest uses shell hooks only.
- `ctx._cli_ref` is `None` in Kanban workers; plugin logic that reaches
  through it does nothing there.
- Kanban lifecycle hooks fire after the board commit, in different processes:
  `kanban_task_claimed` in the dispatcher, completed/blocked in the worker.

## Related skills

- `hermes-kanban`: run endings, dispatch, review handoff, worker launch.
- `hermes-configuration`: the rest of the generated managed config.
- `hermes-managed-scope`: where the hook script lives and why that is not a
  boundary.

[hooks]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/features/hooks.md
[security]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/security.md
[plugins]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/hermes_cli/plugins.py
[shellhooks]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/agent/shell_hooks.py
