# Agent Guidance

This directory contains tool-neutral shared agent guidance. It is the canonical source for rules, skills, hooks, and reference data. The `maintain-rules-and-skills` skill says what belongs in each artifact. Tool-specific configuration lives in thin bridge files (e.g. `.cursor/hooks.json`) that point here.

## Layout

| Path | Purpose |
|------|---------|
| `hooks/` | Shared hook implementations (cluster guard, YAML validation, doc consistency, session init) |
| `rules/*.md` | Short tool-neutral domain rules |
| `skills/*/SKILL.md` | Canonical shared skills following the Agent Skills layout |
| `references/` | Shared reference maps and supporting data |
| `tools/` | Checker scripts and their unit tests (doc links, skill inventory and budgets) |

## Hooks inventory

| Hook | Purpose | Used by |
|------|---------|---------|
| `guard-openshift-command.py` | Block mutating `oc`/`kubectl` commands unless cluster guard matches | `.cursor/hooks.json` (beforeShellExecution) |
| `validate-yaml.sh` | Run `kustomize build` after GitOps YAML edits | `.cursor/hooks.json` (afterFileEdit) |
| `check-docs-consistency.sh` | Remind when manifest edits lack companion README updates | `.cursor/hooks.json` (afterFileEdit) |
| `session-init.sh` | Inject cluster login status on session start | `.cursor/hooks.json` (sessionStart) |

## Tool-specific directories

- `.cursor/` contains only `hooks.json` (event wiring), `mcp.json` (shared MCP
  servers) and `agents/*.md` (thin subagent stubs that point to shared skills). It must not contain shared rules, skills, or hook implementations.
- `.mcp.json` (repo root) is the Claude Code project MCP config; it lists the
  same secret-free servers as `.cursor/mcp.json`.
- `.claude/` and `.codex/` are gitignored — they hold local runtime preferences
  only.

## MCP servers

| Server | URL | Auth | Tools |
|--------|-----|------|-------|
| `red-hat-documentation` | `https://docs-mcp.api.redhat.com/mcp` | Red Hat SSO (OAuth, first use) | `redhat_docs_search`, `redhat_docs_fetch` |

Set up per the official [MCP server for Red Hat Documentation](https://docs.redhat.com/en/documentation/mcp_server_for_red_hat_documentation/current/get_started-configure_mcp_server_for_docs_in_your_ide) guide. Claude Code asks to approve the project server on first start (`claude mcp list` shows it); Cursor lists it under Settings > Tools & MCP. Other tools (VS Code, Codex, OpenCode) add the same URL in their own user config.

## Adding a new hook

1. Write the implementation in `.agents/hooks/`.
2. Add a bridge entry in each tool's config file (e.g. `.cursor/hooks.json`).
3. Update this README.
