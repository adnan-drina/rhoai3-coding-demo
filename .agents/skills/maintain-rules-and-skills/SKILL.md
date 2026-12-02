---
name: maintain-rules-and-skills
metadata:
  author: rhoai3-coding-demo
  version: 3.6.0
  platform-family: "rhoai"
  platform-baseline: "repo"
  ocp-baseline: "repo"
  skill-group: "Project Structure"
description: >
  Manage shared agent guidance for this project — AGENTS.md, shared rules,
  shared skills, hooks, and tool bridges. Use when the user asks to
  create a rule, update a skill, audit rules, review skills, add a hook, create
  a subagent, or asks about .agents/ or .cursor/ configuration. Also use when
  discussing what type of component (rule vs skill vs hook vs subagent) is
  appropriate for a given need, or when deciding whether guidance should be a
  rule, skill, documentation, PR checklist, or local/private workflow.
  Do NOT use for deploying the demo (use deploy.sh), troubleshooting
  cluster issues (use rhoai-troubleshoot), or manifest review (use
  review-gitops-change).
---

# Maintain Rules, Skills, and Hooks

Structured workflow for creating, updating, and auditing shared agent guidance and tool bridges in this project.

## Decision Framework: Which Component Type?

| Need | Component | Why |
|------|-----------|-----|
| Tool-neutral project contract | **AGENTS.md** | Applies across agents and should stay concise |
| Short tool-neutral guidance for a file family or domain | **Rule** (`.agents/rules/*.md`) | Small constraints that should apply across tools |
| Persistent guidance for ALL files | **AGENTS.md** | Keep always-on instructions concise and tool-neutral |
| Multi-step workflow with domain knowledge | **Skill** (`.agents/skills/*/SKILL.md`) | Progressive disclosure; agent invokes when relevant |
| Destructive or sensitive workflow | **Skill** with `disable-model-invocation: true` | Only invoked explicitly via `/skill-name` |
| Complex multi-step task needing context isolation | **Subagent** only when tool-specific isolation is required | Own context window; parallel execution; readonly option |
| Automated validation after file edits | **Tool hook config + script** | Runs scripts automatically; no agent decision needed |
| Gate risky shell commands | **Shared hook implementation** (`.agents/hooks/`) | Reusable safety logic called by tool-specific configs |

## Design Decision: Where Should This Guidance Live?

| Guidance type | Put it in | When to use |
|---------------|-----------|-------------|
| Always-on behavior constraint | **Rule** (`.agents/rules/*.md`) | Agent must consistently enforce it |
| Repeatable workflow with steps and output | **Skill** (`.agents/skills/*/SKILL.md`) | Task-specific, invoked when relevant |
| Explanatory context or policy | **Documentation** (`docs/`, `AGENTS.md`) | Informational, not enforced by agent |
| Single confirmation during review | **PR template checklist** | Only needed at PR time |
| Personal preferences or local setup | **Local/private** | Applies to one person only |

## Skill Groups

Keep folders flat and use the prefix plus frontmatter `metadata.skill-group` for logical ownership:

| Group | Prefix | Purpose |
|-------|--------|---------|
| Project Structure | `project-*` | Repo layout, demo stage authoring, GitOps authoring, documentation structure, RHOAI docs-to-skill generation, manifest review, Red Hat source alignment, and shared AI guidance |
| Demo Environment | (none) | Live demo deployment, validation, troubleshooting, shutdown, recovery, and redeploy |
| RHOAI Platform | `rhoai-*` | Official-doc-backed active-baseline RHOAI component installation, configuration, and usage |
| OpenShift Platform | `ocp-*` | Official-doc-backed OpenShift Container Platform guidance for infrastructure, networking, auth, monitoring, GitOps, cluster, and storage integration |
| OpenShift Data Foundation | `odf-*` | Official-doc-backed OpenShift Data Foundation storage, object storage, Ceph, NooBaa, storage class, and data-service integration guidance |
| Assets & Miscellaneous | (none) | Visual, deck, and presentation assets |

Use `project-red-hat-doc-skill-authoring` for new or updated product skills (all prefixes listed in `AGENTS.md`), and `.agents/references/red-hat-doc-map.yaml` for product documentation versions and book → skill routes.

## Instructions

### Before Creating Any Component

1. Read `AGENTS.md`, `.agents/rules/*.md`, and this skill for current governance, taxonomy, and inventory
2. Read `references/conventions.md` for detailed patterns
3. Check for overlaps — does an existing rule/skill already cover this?
4. Decide the component type using the decision framework above
5. If `AGENTS.md` or a rule references a canonical repo skill that exists under
   `.agents/skills/` but is missing from the runtime-discovered skill list, read the on-disk skill as project guidance and record the discovery gap in the work summary or backlog.

### Creating a Rule

- Use `.md` extension under `.agents/rules/`
- Keep rules short, tool-neutral, and focused on one domain or file family
- Include YAML frontmatter with `name` and optional `applies-to` patterns
- Point to `.agents/skills/<skill>/SKILL.md` and specific references instead
  of copying workflow content
- Put always-on project instructions in `AGENTS.md`
- Put multi-step procedures in `.agents/skills/`

### Creating a Skill

**Consult `agentskills-authoring` FIRST** — it encodes the official
agentskills.io standard that `.agents/skills/` is the default discovery
path for. Its format constraints are binding (name ≤64 chars,
lowercase-hyphen, matching the folder; description ≤1024 chars; SKILL.md
under 500 lines with depth in `references/`). Use
`agentskills-descriptions` for the description field and
`agentskills-evaluation` before landing a substantial skill. The
conventions below are this repo's additions on top — stricter, never
looser.

- `name` in frontmatter MUST match the parent folder name
- Include `metadata` with `version` and `skill-group`; product skills add
  `product` (see `project-red-hat-doc-skill-authoring`); never a copy of the
  map's version
- Write "pushy" descriptions: enumerate specific scenarios, not generic triggers
- Include negative triggers: "Do NOT use for X (use Y instead)"
- Use `disable-model-invocation: true` for destructive operations
- Keep SKILL.md under 500 lines; use `references/` for detailed knowledge
- If the skill has a companion rule, reference it instead of duplicating content
- Create and edit skills only under `.agents/skills/`; update tool bridges only
  when skill folders are added, renamed, or removed

### Creating a Product Documentation Skill

For skills backed by official Red Hat documentation (every product family in
`.agents/references/red-hat-doc-map.yaml`):

1. Use `project-red-hat-doc-skill-authoring` for the thin-skill contract and
   workflow; `project-rhoai-doc-chapter-skill-authoring` is its RHOAI entry point
2. Skills are thin: repo decisions with manifest paths, procedure, pitfalls,
   and links to versioned official sections; no copied documentation text
3. Do not add `references/official-doc-extraction.md` or
   `references/source-capture.md`; provenance goes into the map route
   (`sections`, `reviewed`)
4. Frontmatter carries `metadata.product` only; the version lives once, in
   the map, checked against its Git pin. Upgrade a product with
   `check-doc-links.py --upgrade <family>`
5. Do not create nested skill folders that mirror Red Hat documentation categories
6. Run `python3 .agents/tools/check-doc-links.py --family <family>`

### Creating a Subagent

- Prefer a shared skill first. Add a tool-specific subagent only when normal
  skill invocation does not provide enough context isolation or parallelism.
- Set `readonly: true` for information-gathering agents
- Write focused descriptions — avoid generic "helper" agents

### Creating a Hook

- Put reusable hook logic in `.agents/hooks/`
- Define tool-specific wiring in the tool's hook config
- Cursor-only scripts go in `.cursor/hooks/` when they depend on Cursor payloads
- Use matchers to filter by file pattern or command
- Use `failClosed: true` for security-critical hooks
- Test hooks manually before relying on them

### Auditing All Components

Run this audit periodically or after major changes. Mechanical checks come
first, so reading effort goes where they point:

1. Run `python3 .agents/tools/skill-inventory.py --budget`. It fails on
   skills missing from (or named but absent in) the AGENTS.md Shared Skills
   table, rules AGENTS.md never names, `name` differing from the folder,
   missing `skill-group` or description, repo paths in skills or rules
   that no longer exist, and operator minimums in a skill that disagree
   with `OPERATOR_POLICY` in `scripts/lib.sh` (`OPERATOR-MIN`), and Hermes
   links or `hermes-version`/`hermes-tag` frontmatter off the Stage 130
   runtime pin (`HERMES-PIN`); it reports
   current copies of those minimums (`COPIED-MIN`: replace them with a
   pointer, per "Name the Git Source of a Repo Value" in
   `.agents/rules/project.md`), descriptions without a "Do NOT use"
   clause and skills nothing but the table names (orphans). `--csv PATH`
   writes one row per skill for sorting by group, size or reference count;
   generate it on demand, do not commit it.
2. Run `python3 .agents/tools/check-doc-links.py --report` (static) and,
   from an egress docs.redhat.com accepts, `--live --family <family>`
3. Review one skill group at a time: trigger overlap between siblings,
   thinness, stale stage numbers or model names, whether it should be a
   rule, a skill, documentation or nothing
4. Check content duplication between rules and skills
5. For product skills, sample "Repo decisions" rows against Git and the
   pinned official section (Red Hat Documentation MCP `redhat_docs_fetch`)
6. Update `AGENTS.md`, `.agents/rules/*.md`, and this skill when inventory or taxonomy changes

For detailed conventions and patterns, read `references/conventions.md`.

### Documentation Alignment Loop

When a rules/skills/agent update changes how GitOps manifests or stage READMEs are authored, keep the product-documentation loop current:

1. Check whether the change affects a GitOps-managed component, ArgoCD app, or
   stage README.
2. For scoped follow-up on a single stage, run `update-demo-docs` for that
   stage only.
3. Update `docs/OPERATIONS.md` if deployment or validation behavior changes.
4. Update `docs/TROUBLESHOOTING.md` if a failure mode or recovery path changes.

## Tool Bridges

This project keeps shared guidance in tool-neutral locations where possible, then exposes that guidance to tools through small bridge files only when needed.

### Canonical shared sources

- **Project contract**: `AGENTS.md`
- **Rules**: `.agents/rules/*.md`
- **Skills**: `.agents/skills/*/SKILL.md`
- **Reference maps**: `.agents/references/*.yaml`
- **Reusable hook implementations**: `.agents/hooks/`
- **Platform baseline**: `docs/PLATFORM_BASELINE.md`

### Tool-specific bridges

- `.cursor/` contains hook configuration and Cursor-specific hook scripts
- Do not add tool-specific rule copies unless there is a proven tool-only gap
- Prefer improving `AGENTS.md`, `.agents/rules/`, or a shared skill first

Shared `.agents/` and `.cursor/` files in this repo are project guidance and should be reviewed like source. Personal or machine-specific guidance belongs in home-directory config, not the repo.

## Shared Versus Local

A shared rule or skill may be committed only when it:
- applies to all contributors
- contains no secrets or private environment details
- is stable enough to maintain
- can be reviewed by another contributor

## Quality Bar

Rules should be: short, specific, durable, enforceable, non-duplicative.

Skills should include: when to use, required inputs, files to inspect, steps to follow, validation commands, expected output, things the agent must not do.
