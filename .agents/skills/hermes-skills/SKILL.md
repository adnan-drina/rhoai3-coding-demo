---
name: hermes-skills
metadata:
  author: rhoai3-coding-demo
  version: 2.0.0
  skill-group: "Hermes Agent"
  hermes-version: "0.20.5"
  hermes-tag: "v2026.8.19"
description: >
  Use when authoring, placing or reviewing the Hermes skills Stage 130 dest
  workers load: the scaffold skill tree under .hermes/skills/<category>/,
  skills.external_dirs (project plus dest-user roots) and its silent skip of
  missing paths, the write-approval and guard pins, the --skills preload and
  its ledger row (patch 0016), and HERMES_HOME relocation. Do NOT use for this
  repo's own .agents/skills (use maintain-rules-and-skills or
  agentskills-authoring) or which skills a Kanban card pins (use hermes-kanban).
---

# Hermes Skills (Stage 130 dest runtime)

Thin skill: repo layout and pitfalls here, product behaviour in the upstream
pages at tag `v2026.8.19`. Those pages describe stock Hermes. Stage 130 runs a
patched fork (version 0.20.5); where a local patch changes behaviour, the patch
and `stages/130-ai-autonomous-migration/hermes-runtime/README.md` win.

Local patch in this area: **0016** — the `--skills` preload of a Kanban worker
appends one run-bound `preload` row to the task's execution ledger (status, and
per skill that actually loaded its resolved `SKILL.md` and sha256). A requested
skill that failed to load is never listed as loaded. See the README row.

## Scaffold skill tree

Root: `stages/130-ai-autonomous-migration/scaffold-repo/quarkus-migration-scaffold/.hermes/skills/`,
one directory per skill under a category. `.hermes/LAYOUT.md` in the same
scaffold is the index; read it before adding a skill.

| Category | Holds |
|---|---|
| `analysis/` | freeze input, build evidence, inventory, MTA scan, evidence bundle |
| `migration/` | bootstrap, `fix-until-green` (common repair loop and typed repair), Quarkus, persistence and pom domain skills |
| `planning/` | worklist, plan admission, serial roadmap, live Kanban loop check |
| `gates/` | M4 oracles and asserts (`compose-m4-verdict`, `check-domain-parity`, `assert-no-fence-evasion`, ...) |
| `paved-road/` | phase index skills `paved-road-m1` ... `paved-road-m5` and `allowlist.json` |
| `harness/` | `dispatch-phase` (dest-init autostart mint) |
| `evaluation/` | `run-report` |
| `sdd/` | `derive-story-oracles`, reference only (Spec Kit is removed) |

## Repo decisions

| Decision | Where in Git | Upstream section |
|---|---|---|
| `skills.external_dirs` = project `/projects/modernized/.hermes/skills` and dest-user `/home/user/.hermes/skills`, in the managed config and written into each profile `config.yaml` | dest-init in `gitops/stages/070-advanced-app-platform/070-devspaces/maas-api-key-provisioning.yaml`; `.agents/rules/external-dirs-home-contract.md` | [Skills][skills] (external skill directories) |
| dest-init asserts every `external_dirs` path exists and is readable (A1), and the KEEP gate re-checks the dest-user literal, because Hermes skips a missing path silently | same generator; scaffold `.hermes/lib/check-external-dirs.py` | [Skills][skills] |
| Pins: `skills.write_approval: true`, `skills.guard_agent_created: true`, `skills.inline_shell: false`, `curator.enabled: false` | same generator (managed config) | [Skills][skills]; [Configuration][config] |
| K2 matcher includes `skill_manage`, so skill writes also pass the hook | same generator; see `hermes-hooks` | [Hooks][hooks] |
| `HERMES_HOME` is relocated to `/projects/modernized/.hermes/home` so profile state is in the repo; it is separate from the scaffold skills root | same generator; `.agents/rules/profile-home-contract.md` | [Configuration][config] |
| Kanban cards pin a paved-road index skill; workers preload it with `--skills` and open sub-skills with `skill_view`; gates read the 0016 `preload` row, not the argv | `.hermes/LAYOUT.md`; `.hermes/lib/paved_road.py` (`preloaded_skill`) | [Skills][skills] |

## Procedure

1. Add a skill under the right category in the scaffold, then add it to
   `.hermes/LAYOUT.md` and, for paved-road kinds, to
   `.hermes/skills/paved-road/allowlist.json`.
2. Write `SKILL.md` per the upstream format ([Creating skills][creating]);
   check `requires_*` against `fallback_for_*` (they hide the skill in
   opposite cases).
3. Skill scripts belong in the skill's `scripts/`; every worker-facing script
   must be named in a `SKILL.md` or reachable from a named one (scaffold
   `.hermes/kernel/assert-skill-scripts-named.py`).
4. A scaffold change reaches a dest only through publish (Stage 130 README);
   never edit skills on a seat by hand.

## Validation

```bash
H=stages/130-ai-autonomous-migration/scaffold-repo/quarkus-migration-scaffold/.hermes
python3 "$H/lib/check-external-dirs.test.py"
./stages/130-ai-autonomous-migration/validate.sh
```

On a live dest seat: `hermes -p implementer skills list` (the new skill is
listed), `python3 .hermes/lib/check-external-dirs.py` from the destination
root, and the task's `preload` ledger row after a worker run.

## Pitfalls

- A mistyped or missing `external_dirs` path produces no error; the skills
  just vanish. Validate by listing skills, and keep the A1 assert and the KEEP
  gate (rule `external-dirs-home-contract.md`).
- The KEEP gate compares against the dest-user literal
  `/home/user/.hermes/skills`, not `Path.home()` of the worker; inside
  `hermes -p <profile>` those differ. Do not retarget dest-init at the profile
  home to satisfy it.
- `external_dirs` is a read root, not a write boundary: a directory writable
  by the Hermes process can be changed by `skill_manage`. The write gate
  (`write_approval`) and K2 are what stop agent skill writes; the dest-user
  root is not a grant to write there.
- `hermes -p NAME config set skills.external_dirs` is refused while Managed
  Scope pins the key; dest-init writes the profile file instead.
- The preload continues when one requested skill loads and another is
  missing, disabled or times out; only the 0016 `preload` row shows which
  ones actually loaded.
- Curator is pinned off; agent-created skills are not archived, and nothing
  cleans them up automatically.

## Related skills

- `hermes-kanban`: card skill pins and worker runs.
- `hermes-configuration`: the generated config these pins live in.
- `hermes-managed-scope`: why pinned keys refuse per-profile `config set`.
- `maintain-rules-and-skills`: this repo's own `.agents/skills`.

[skills]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/features/skills.md
[creating]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/developer-guide/creating-skills.md
[config]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/configuration.md
[hooks]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/features/hooks.md
