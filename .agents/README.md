# Agent Guidance

This directory contains tool-neutral shared agent guidance. It is the canonical source for skills, hooks, checkers and reference data. Constraints that bind a directory live in that directory's `AGENTS.md` (`gitops/`, `stages/`, `stages/130-ai-autonomous-migration/`), which the tools load by path. The `maintain-rules-and-skills` skill says what belongs in each artifact. Tool-specific configuration lives in thin bridge files that point here.

## Layout

| Path | Purpose |
|------|---------|
| `hooks/` | Shared hook implementations (command guard, YAML validation, session init) and their unit tests |
| `skills/*/SKILL.md` | Canonical shared skills following the Agent Skills layout |
| `references/` | Shared reference maps and supporting data |
| `tools/` | Checker scripts and their unit tests (doc links, skill inventory and budgets) |

## Hooks inventory

| Hook | Purpose | Wired in |
|------|---------|----------|
| `guard-openshift-command.py` | Block a mutating `oc`/`kubectl` command or a stage `deploy.sh` unless the logged-in API server is the one `.env` names. Block `git commit -s`/`--signoff` and a forced push to `main` | `.claude/settings.json` (PreToolUse, Bash), `.codex/hooks.json` (PreToolUse, Bash), `.cursor/hooks.json` (beforeShellExecution) |
| `validate-yaml.sh` | Run `kustomize build` after an edit to a GitOps YAML file and tell the agent when it fails | `.claude/settings.json` (PostToolUse), `.cursor/hooks.json` (postToolUse) |
| `session-init.sh` | Report the cluster login at session start | `.claude/settings.json` (SessionStart), `.cursor/hooks.json` (sessionStart) |

The guard reads `.env` from the checkout, or from the main checkout when the session runs in a linked Git worktree. A hook that blocks must be wired for every tool: `python3 .agents/tools/skill-inventory.py` fails with `HOOK-PARITY` otherwise.

## Tool-specific directories

Each tool directory tracks wiring only. Everything else in it is gitignored and local.

- `.claude/settings.json` holds the Claude Code hook wiring. VS Code Copilot reads the same hooks (a Preview feature).
- `.claude/skills` is a link to `.agents/skills`, because Claude Code scans no other project folder for skills. `python3 .agents/tools/skill-inventory.py` fails with `SKILLS-LINK` when the link is missing.
- `.codex/hooks.json` holds the Codex hook wiring. Codex runs a project hook only after you review and trust it once.
- `.cursor/` holds `hooks.json` (event wiring), `mcp.json` (shared MCP servers) and `agents/*.md` (thin subagent stubs that point to shared skills).
- `.mcp.json` (repo root) is the Claude Code project MCP config; it lists the same secret-free servers as `.cursor/mcp.json`.

Cursor also loads the hooks in `.claude/settings.json` by default, so a hook can run twice there. Every hook here is safe to run twice.

## MCP servers

| Server | URL | Auth | Tools |
|--------|-----|------|-------|
| `red-hat-documentation` | `https://docs-mcp.api.redhat.com/mcp` | Red Hat SSO (OAuth, first use) | `redhat_docs_search`, `redhat_docs_fetch` |

Set up per the official [MCP server for Red Hat Documentation](https://docs.redhat.com/en/documentation/mcp_server_for_red_hat_documentation/current/get_started-configure_mcp_server_for_docs_in_your_ide) guide. Claude Code asks to approve the project server on first start (`claude mcp list` shows it); Cursor lists it under Settings > Tools & MCP. Other tools (VS Code, Codex, OpenCode) add the same URL in their own user config.

## Adding a new hook

1. Write the implementation in `.agents/hooks/`, with a unit test beside it.
2. Wire it in each tool's file, on an event whose output reaches the agent. A hook that blocks is wired in all three files.
3. Update this README.
