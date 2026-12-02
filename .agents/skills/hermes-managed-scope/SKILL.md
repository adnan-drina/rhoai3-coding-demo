---
name: hermes-managed-scope
metadata:
  author: rhoai3-coding-demo
  version: 2.0.0
  skill-group: "Hermes Agent"
  hermes-version: "0.20.5"
  hermes-tag: "v2026.8.19"
description: >
  Use when changing or reviewing Hermes Managed Scope on the Stage 130 dest
  runtime: dest-init relocating the managed dir to /projects/.platform/hermes
  (workspace-owned, not root), what it pins in config.yaml and .env, the MaaS key
  in a 0600 managed .env, why pinned-key counts are precedence and not
  containment, profile keys that Managed Scope refuses to set, and the planned
  image-baked /etc/hermes. Do NOT use for the meaning of individual config keys
  or the model profile (use hermes-configuration) or the K2 hook itself (use
  hermes-hooks).
---

# Hermes Managed Scope (Stage 130 dest runtime)

Thin skill: repo setup and pitfalls here, product behaviour in the upstream
Managed Scope page at tag `v2026.8.19`. That page describes stock Hermes with a
root-owned `/etc/hermes`. Stage 130 runs a patched fork (version 0.20.5,
`stages/130-ai-autonomous-migration/hermes-runtime/README.md`); no local patch
changes how Managed Scope is resolved, so the deviations below are deployment
choices, and the rule `.agents/rules/managed-scope-enforcement.md` is the
authority on what they mean.

## What dest actually does

| Decision | Where in Git | Upstream section |
|---|---|---|
| dest-init tries `/etc/hermes`; postStart runs as the workspace user and cannot write it, so it relocates to `/projects/.platform/hermes` via `HERMES_MANAGED_DIR` (`managed_mode=relocated` in the postStart "Hermes AD-H" line) | dest-init in `gitops/stages/070-advanced-app-platform/070-devspaces/maas-api-key-provisioning.yaml` | [Managed Scope][ms] (Relocating the directory) |
| The relocated dir and its files are owned `user:user` and writable by the workspace uid; `HERMES_MANAGED_DIR` is exported in the shell and `~/.bashrc`, so a user can repoint it. Managed Scope here is precedence, not enforcement | same file; `.agents/rules/managed-scope-enforcement.md` | [Managed Scope][ms] (Security model and limitations) |
| Generated `config.yaml` (mode 0644) pins the model, compression, `security.tirith_enabled: false`, approvals, skills governance, memory and curator off, hooks and Kanban policy; values live in the generator, not here | same file (`cfg_path` write) | [Managed Scope][ms] (Precedence) |
| Managed `.env` (mode 0600, not upstream's world-readable 0644) carries the MaaS base URL and key, `HERMES_WRITE_SAFE_ROOT`, `K2_ALLOW_ROOT`, the run's request or token budget and stream timeouts | same file (`env_path` write) | [Managed Scope][ms] |
| Secrets stay in Managed Scope: dest-init refuses any assignment in a profile `.env`, refuses `MAAS_*` in `$HERMES_HOME/.env`, and deletes Portal `auth.json` leftovers | same file | [Security][security] |
| Profile keys Managed Scope pins cannot be set with `hermes -p NAME config set`; dest-init writes `skills.external_dirs` straight into each profile's `config.yaml` (Operator 151500Z) | same file (profile toolset block) | [Managed Scope][ms] |
| K2 hook script is copied into `<managed dir>/agent-hooks/`, so it is as writable as the config | same file; see `hermes-hooks` | — |
| Planned, not done: bake immutable pins and the hook script into a root-owned `/etc/hermes` in the overlay image; keep per-dest values in dest-init | `.agents/rules/managed-scope-enforcement.md` items 2–3 | [Managed Scope][ms] |
| Not used: Bitwarden, 1Password and command-helper secret sources, the iron-proxy egress feature, NixOS whole-config lock | — | [Security][security] |

## Procedure

1. Change a pin in the dest-init generator, never by hand on a seat: the next
   postStart rewrites the managed files.
2. Keep high-sensitivity values out of `config.yaml` (0644). A new secret goes
   in the managed `.env`, which dest-init writes at 0600.
3. A key Managed Scope pins can no longer be set per profile with
   `config set`; if a profile needs it, write the profile `config.yaml` in the
   generator the way `skills.external_dirs` is written.
4. Do not describe the relocated dir, the `hermes doctor` pinned-key count or
   K2 as containment in docs, PRs or reviews (rule item 1).
5. The generator writes `config.yaml` after a JSON round trip with no line
   wrapping: the harness reader refuses YAML anchors and folded lines. Keep it
   that way when you add keys.

## Validation

On a live dest seat (after the OpenShift safety guard in `AGENTS.md`):

```bash
echo "$HERMES_MANAGED_DIR"                       # /projects/.platform/hermes
stat -c '%a %U:%G %n' "$HERMES_MANAGED_DIR"/config.yaml "$HERMES_MANAGED_DIR"/.env
                                                 # 644 user:user, 600 user:user (known gap)
hermes doctor                                    # resolved managed dir, pinned keys
hermes config set model.default x                # expect refusal naming the managed path
```

A `stat` that shows workspace ownership matches the documented gap; it is not a
new defect and not proof of control. Offline: `./stages/130-ai-autonomous-migration/validate.sh`.

## Pitfalls

- Upstream's guidance assumes root ownership and a user who cannot set
  `HERMES_MANAGED_DIR`; neither holds on dest, so upstream's security claims do
  not transfer.
- A malformed managed file is logged and ignored, not fatal; check
  `hermes doctor` after a generator change.
- Managed `.env` values beat the shell environment when Hermes starts, but
  nothing stops a subprocess the agent runs from setting another value in its
  own shell.
- Tirith is retired: keep `security.tirith_enabled: false` pinned (rule item
  4).
- Running Hermes as root would make every pin advisory; the workspace does not
  run as root.

## Related skills

- `hermes-configuration`: what the pinned keys mean and the model profile.
- `hermes-hooks`: the K2 hook registered from the managed dir.
- `hermes-kanban`: how workers inherit the managed environment.

[ms]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/managed-scope.md
[security]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/security.md
