---
name: hermes-configuration
metadata:
  author: rhoai3-coding-demo
  version: 2.0.0
  skill-group: "Hermes Agent"
  hermes-version: "0.20.5"
  hermes-tag: "v2026.8.19"
description: >
  Use when changing or reviewing the Hermes configuration the Stage 130 dest
  runtime runs with: the dest-init generated Managed Scope config.yaml and
  .env, model and provider wiring from MODEL_PROFILES, context_length and
  max_tokens, compression (including patch 0021 run_scoped), auxiliary
  slots, the self-improvement posture (memory, user profile, background
  review, curator, skill write approval), and worker profiles. Do NOT use
  for Managed Scope enforcement and the /etc/hermes split (use
  hermes-managed-scope), hook wiring (use hermes-hooks) or Kanban dispatch
  and run endings (use hermes-kanban).
---

# Hermes Configuration

Stage 130 does not hand-author `~/.hermes/config.yaml`. dest-init generates the Managed Scope
`config.yaml` and `.env` from one Python block, and every model-dependent value comes from the model
profile table. Change the generator or the profile table, never a live file.

## Authority

The upstream docs at tag `v2026.8.19` describe stock Hermes 0.20.5. Stage 130 runs a patched build of
that tag. Where a patch changes behaviour, the patch and
`stages/130-ai-autonomous-migration/hermes-runtime/README.md` ("Patch responsibilities") win. Patches
that touch configuration:

- **0007**: per-run request pacer, read from `RHOAI3_REQUEST_BUDGET*` and `RHOAI3_REQUEST_LEDGER` in
  the managed `.env`.
- **0008**: auxiliary calls keep their explicit sampling and output limit, so
  `auxiliary.compression.extra_body` (including its `max_tokens`) reaches the server.
- **0010**: token accounting (`RHOAI3_ACCOUNTING_MODE=token`, `RHOAI3_TOKEN_*`) when the profile quota
  says `accounting_mode: token`.
- **0001-0004, 0012, 0014, 0015**: loop halts; 0014 is active only under
  `tool_loop_guardrails.hard_stop_enabled`, which dest-init pins true.
- **0017, 0018**: loop escalation from `providers.<p>.models.<m>.loop_escalation` (request body,
  `max_turns`, triggers); needs `model.reasoning_echo`. Absent block = off.
- **0020**: `read_file` reports lines cut at `tool_output.max_line_length`.
- **0021**: a request ceiling for every model with compression on (from its own `context_length` and
  `max_tokens`), and run-scoped compaction under `compression.run_scoped: true`.

`hermes --version` prints `0.20.5` and does not identify the patch set.

## Repo decisions

| Decision | Where in Git | Upstream section |
|----------|--------------|------------------|
| One generator writes the Managed Scope `config.yaml` (0644) and `.env` (0600) | `gitops/stages/070-advanced-app-platform/070-devspaces/maas-api-key-provisioning.yaml` | [Managed scope][managed] |
| Provider, model ID, `context_length`, `max_tokens`, request body, quota, compression overrides and loop escalation come from `MODEL_PROFILES[DEFAULT_MODEL]` | `gitops/stages/070-advanced-app-platform/070-devspaces/model-profiles.json` (ConfigMap `migration-model-profiles`); a run reads its pinned copy | [Configuring models][models] |
| Named `providers:` entry (not `custom_providers:`), 4-key `model:` mapping, `base_url: ''`, `discover_models: false`, key as `${env:MAAS_API_KEY}` | generator, `cfg["model"]` and `_provider()` | [Configuring models][models] |
| `context_length` declared below the served window; `max_tokens` set explicitly (unset, Hermes uses half the context) | `model-profiles.json`; rationale in the generator comment above `cfg["model"]` | [Providers][providers] |
| No `fallback_providers` (AD-008); dest-init refuses a config that has one | generator, pin assertions | [Fallback providers][fallback] |
| `auxiliary.title_generation.enabled: false`; `auxiliary.compression` stays `provider: auto` with the profile request body | generator, `cfg["auxiliary"]` | [Configuration][config] |
| Compression base block merged with the profile's `compression` keys (`run_scoped` comes from there) | generator, `cfg["compression"]`; `model-profiles.json` | [Configuration][config] |
| Request and stream timeouts raised for slow tool-call streams | generator, `providers.custom` and `HERMES_*_TIMEOUT` in `.env` | [Configuration][config] |
| `approvals.mode: off` for headless workers, with an explicit `approvals.deny` list | generator, `cfg["approvals"]` | [Security][security] |
| Worker profiles from templates: `profile create --no-alias`, then `config set`; never `--clone` | `stages/130-ai-autonomous-migration/scaffold-repo/quarkus-migration-scaffold/.hermes/config/profiles/*.yaml.template` | [Profiles][profiles] |
| Seat template for the dest user | `.../quarkus-migration-scaffold/.hermes/config/config.yaml.template` | [Configuration][config] |
| `HERMES_HOME` is `$PROJECT_DIR/.hermes/home`, not OS `HOME` | generator; `.agents/rules/profile-home-contract.md` | [Profiles][profiles] |

The generator still writes the `providers:` key and `model_aliases` entry by name, so adding a second
profile to `model-profiles.json` also needs a generator change. Do not copy model names, windows or
limits into this skill or a README; name `model-profiles.json`.

### Secrets in the managed `.env`

The repo puts `MAAS_API_KEY` and the MaaS base URL in the managed `.env`, written mode 0600 (the
product default is 0644). The managed directory falls back to `/projects/.platform/hermes`, owned by
the workspace user, so the agent's own uid can read the key. That is accepted demo posture
(`.agents/rules/env.md`, "Security Posture"): the key is the developer's own MaaS key, which the
workspace already receives as `MAAS_API_KEY` through `workspace-maas-credentials`. The file is not
world-readable, which is what `.agents/rules/managed-scope-enforcement.md` asks. Containment claims
stay with that rule: the PVC managed scope is precedence, not a boundary.

### Self-improvement posture

dest-init pins posture **A (honest off)** ([Memory][memory], [Curator][curator]), and its pin assertions
refuse anything else:

- `memory.memory_enabled: false` and `memory.user_profile_enabled: false`. Both are needed: the first
  alone leaves USER.md on and the memory tool in the schema.
- `auxiliary.background_review.enabled: false`, so no post-turn self-improvement fork runs.
  `display.memory_notifications: off` only hides the line; it is not this switch.
- `curator.enabled: false`, so the curator does not age or archive profile skills.
- `skills.write_approval: true` and `skills.guard_agent_created: true` stay on.

Typed Kanban card metadata is the durable lesson channel. `skill_manage` is in both `pre_tool_call`
matchers the generator writes (the write fence and K2), and `skills.write_approval` stages skill
writes as well.

Posture **B (governed on)** follows the upstream fleet recipe: both memory stores on with
`memory.write_approval: true`, skill gates kept, learned skills in a gitignored writable directory
(never the golden `.hermes/skills/` `external_dirs`), and someone draining `/skills pending` on the
dest dashboard. Headless workers have no one to approve, so B needs an Operator GO and a generator
change.

## Procedure

1. Find the key in the generator `cfg` dict or in `model-profiles.json`. A model-dependent value goes
   in the profile, not the generator.
2. Check the key at the tag ([Configuration][config]), then check whether a patch reads it (list
   above).
3. Edit the generator. If you add or change a pin, update its pin assertion in the same block.
4. Keep `context_length` at or above 64,000 tokens: Hermes rejects smaller windows at startup
   ([Providers][providers]). Keep the request ceiling in mind: prompt plus `max_tokens` must fit the
   declared `context_length` (patch 0021).
5. Run `stages/130-ai-autonomous-migration/validate.sh` and `scripts/validate-stage-flow.sh`. A config
   change reaches a workspace only after a restart (dest-init runs at start).

## Validation

```shell
hermes config get model --json         # resolved main model
hermes config get compression --json   # base block plus profile overrides
hermes doctor                          # pinned keys (precedence, not enforcement)
cat "$HERMES_MANAGED_DIR/model-profile.json"   # the profile dest-init resolved
```

## Pitfalls

- Hermes sends no `max_tokens` on auxiliary calls; without the profile body in
  `auxiliary.compression.extra_body`, summaries ran with thinking on and no output bound.
- The request timeout for a `base_url` provider is read under the `custom` provider id, not per model.
- At the stock `compression.threshold` of 0.50, long cards hit compaction early and the summary timed
  out; the repo base is higher. Do not restore the stock value.
- A YAML anchor or a wrapped long scalar in the generated config makes the harness refuse it
  (`MODEL_PROFILE_MISMATCH`); the generator dumps with `width=1000000`.

## Related skills

- `hermes-managed-scope`: the `/etc/hermes` split and what the relocated directory does not enforce.
- `hermes-hooks`: the `pre_tool_call` matchers named above.
- `hermes-kanban`: run endings the patches add (`rate_limited`, `WORKER_CONTEXT_CEILING`).
- `hermes-skills`: `external_dirs` and skill write approval.

[config]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/configuration.md
[models]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/configuring-models.md
[providers]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/integrations/providers.md
[fallback]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/features/fallback-providers.md
[managed]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/managed-scope.md
[profiles]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/profiles.md
[security]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/security.md
[memory]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/features/memory.md
[curator]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/features/curator.md
