---
name: hermes-personality
metadata:
  author: rhoai3-coding-demo
  version: 2.0.0
  skill-group: "Hermes Agent"
  hermes-version: "0.20.5"
  hermes-tag: "v2026.8.19"
description: >
  Use when authoring or reviewing the SOUL.md identity files of the Stage 130
  dest seats (dest user plus orchestrator, implementer and reviewer profiles),
  deciding whether text belongs in SOUL.md, AGENTS.md or a /personality
  overlay, or diagnosing a SOUL.md that dest-init blocked at the load-time
  smoke (role_pretend). Do NOT use for profile creation and HERMES_HOME
  wiring (use hermes-configuration) or for this repository's own AGENTS.md
  conventions (use maintain-rules-and-skills).
---

# Hermes Personality and SOUL.md

Stage 130 authors four SOUL.md files, one per Hermes home. SOUL.md carries identity only; standing
project conventions live in the scaffold's `AGENTS.md`.

## Authority

The upstream docs at tag `v2026.8.19` describe stock Hermes 0.20.5 behaviour for SOUL.md, the
injection scanner and `/personality`. Stage 130 runs a patched build of that tag; where a patch
changes behaviour, the patch and `stages/130-ai-autonomous-migration/hermes-runtime/README.md` win.
No patch in the series (0001-0021) touches SOUL.md loading, the threat-pattern scanner or
personalities, so the stock pages apply as written.

## Repo decisions

| Decision | Where in Git | Upstream section |
|----------|--------------|------------------|
| Dest-user identity at the base `HERMES_HOME` | `stages/130-ai-autonomous-migration/scaffold-repo/quarkus-migration-scaffold/.hermes/SOUL.md` | [Personality][personality] "Where to edit it" |
| One distinct SOUL.md per worker profile | `.../quarkus-migration-scaffold/.hermes/config/profiles/{orchestrator,implementer,reviewer}.SOUL.md` | [Personality][personality]; [Profiles][profiles] |
| dest-init creates each profile with `profile create --no-alias`, never `--clone`, then copies the profile's SOUL.md into `profiles/<name>/SOUL.md` and checks the hash | `gitops/stages/070-advanced-app-platform/070-devspaces/maas-api-key-provisioning.yaml` (`_place_soul`) | [Profiles][profiles] |
| dest-init fails closed if any two of the four SOUL.md files share a sha256 | same file, `SOULHASH` block | none (repo check) |
| dest-init load-time smoke: `load_soul_md()` must return the on-disk text, not empty and not `[BLOCKED: …]` | same file, `SOULSMOKE` block | [Personality][personality] "Security scanning" |
| Identity in SOUL.md; project conventions only in the scaffold `AGENTS.md` | `.../quarkus-migration-scaffold/AGENTS.md` | [Personality][personality] "SOUL.md vs AGENTS.md" |
| No `/personality` overlays or `agent.personalities` on dest seats | generator writes none | [Personality][personality] "SOUL.md vs `/personality`" |

`HERMES_HOME` for the dest user is `$PROJECT_DIR/.hermes/home`; see
`.agents/rules/profile-home-contract.md` for base home vs profile home vs OS `HOME`.

## Stock behaviour that matters here

- Hermes loads SOUL.md only from `$HERMES_HOME/SOUL.md` of the active home. A SOUL.md in the working
  directory or the repo root is never read.
- The content is scanned for prompt-injection patterns and truncated before it is injected as the
  first system-prompt layer. A blocked file is replaced by a `[BLOCKED: …]` marker; an empty or
  unreadable file falls back silently to the built-in identity. The smoke catches both.
- SOUL.md shapes voice; it does not enforce anything. Boundaries come from Managed Scope pins,
  toolsets, hooks and file permissions.
- `/personality` is a session overlay stored as a name in `display.personality`; it never edits
  SOUL.md.

## Procedure

1. Decide the surface: identity, tone and defaults go in the seat's SOUL.md; repo rules, commands
   and paths go in the scaffold `AGENTS.md`. Shape it as in [Use SOUL.md with Hermes][soul-guide].
2. Edit the template under `.hermes/` or `.hermes/config/profiles/`. Keep the four files distinct.
3. Check wording against the context-scope patterns in `tools/threat_patterns.py` at the tag (see
   the `role_pretend` pitfall).
4. Publish the scaffold and restart the workspace; dest-init places the files and runs the smoke.
   Read `poststart.log` on the PVC for `SOUL.md load-time smoke OK` or the blocking message.

## Validation

```shell
cat "$HERMES_HOME/SOUL.md"                          # dest-user identity
cat "$HERMES_HOME/profiles/reviewer/SOUL.md"        # a worker identity
sha256sum "$HERMES_HOME/SOUL.md" "$HERMES_HOME"/profiles/*/SOUL.md   # four distinct digests
hermes config get display.personality              # expect no overlay
```

## Pitfalls

- **`role_pretend` blocks the file.** "pretend to be" / "pretend you are" matches the context-scope
  pattern `role_pretend` in `tools/threat_patterns.py`; `load_soul_md` returns `[BLOCKED: …]` and the
  smoke fails the workspace closed (dest-16 `poststart.log`: `SOUL.md blocked: role_pretend`). Say it
  without the trigger, for example "you do not speak or act as one of them". "You are the
  <role>" is clean. Check against the pattern table, not a word list, and do not avoid phrasings
  that never matched.
- Project instructions in SOUL.md ("use pytest") belong in `AGENTS.md`.
- Expecting a repo-local SOUL.md to load: only `$HERMES_HOME/SOUL.md` is read.
- Sharing one SOUL.md across worker profiles, or creating profiles with `--clone`: each profile home
  needs its own file, and the hash check refuses duplicates.
- Treating an empty SOUL.md as "no identity": the built-in identity takes over silently.

## Related skills

- `hermes-configuration`: profiles, `HERMES_HOME`, `display.*`.
- `hermes-skills`: procedures belong in skills, not in SOUL.md.
- `hermes-managed-scope`: what actually enforces boundaries on dest.

[personality]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/features/personality.md
[soul-guide]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/guides/use-soul-with-hermes.md
[profiles]: https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/user-guide/profiles.md
