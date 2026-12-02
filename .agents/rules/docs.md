---
name: docs
skill-group: Documentation
skill-prefix: docs-
applies-to:
  - README.md
  - "**/README.md"
  - "**/README.mdx"
  - docs/OPERATIONS.md
  - docs/TROUBLESHOOTING.md
  - docs/**/*.md
---

# Documentation Standards

Use the documentation-related skills for work that changes README files, operations docs, or troubleshooting guides:

- `.agents/skills/project-documentation-authoring/SKILL.md` — authoring and structuring READMEs
- `.agents/skills/update-demo-docs/SKILL.md` — consistency checks after changes
- `.agents/skills/demo-operations-docs/SKILL.md` — operational documentation

## Golden Rule: Read Before You Write

Before implementing a change, consult the relevant stage README, GitOps manifests, scripts, and operations docs. The documentation describes the intended demo story; the manifests and scripts describe the implemented behavior.

## Documentation Sources

| Source | Purpose | When to consult |
|--------|---------|-----------------|
| `README.md` | Workshop landing article, architecture story, product map | Overall platform narrative |
| `stages/NNN-*/README.md` | Stage educational article and demo explanation | Before modifying a stage |
| `docs/OPERATIONS.md` | Deployment, validation, GitOps operation, day-2 notes | When changing deploy/validate behavior |
| `docs/TROUBLESHOOTING.md` | Symptom-based diagnostics and recovery | When fixing a failure mode |
| `stages/*/deploy.sh` | Executable deployment entrypoint | Before changing installation |
| `stages/*/validate.sh` | Executable readiness check | Before claiming stage health |
| `gitops/**` | Declarative source of truth | Before documenting platform behavior |

## Content Placement

| Content type | Put it here |
|--------------|-------------|
| Why the stage matters, what it teaches, Red Hat product value | Stage README |
| Workshop / project architecture and trust boundaries | Root README or stage README |
| Stage-local implementation architecture | That stage's directory. Stage 130: `stages/130-ai-autonomous-migration/SOLUTION-ARCHITECTURE.md`. Do not lift it into `docs/` or repo root; it is not the workshop SAD. |
| Stage 130 demo walkthrough | `stages/130-ai-autonomous-migration/README.md` |
| Deployment order, script behavior, validation commands | `docs/OPERATIONS.md` |
| Failure symptoms, root causes, diagnostic commands, recovery | `docs/TROUBLESHOOTING.md` |
| Cluster-specific commands for repeated use | Script, then reference from ops docs |
| Future ideas or non-implemented enhancements | README section marked as future/deferred |

Do not turn stage READMEs into runbooks.

## Stage README Standard

Each stage README is an educational artifact first. Readers should understand the "why, what, how, and so what" even without running the demo.

### Primary Audience

Enterprise architects, solution architects, platform engineers, and developer experience teams evaluating Red Hat OpenShift AI for regulated or security-sensitive software development use cases.

### Required Structure

This list is the one source of the stage README headings; the authoring
references explain what goes in each section.

Platform stages (010–070):

```markdown
# Stage NNN: Capability Name

## Why This Matters

## Architecture

## Demo                                    (optional; live-environment evidence)

## What This Stage Adds

## What To Notice And Why It Matters

## How Red Hat And Open Source Make It Work

## Trust Boundaries

## Red Hat Products Used

## Open Source Projects To Know            (when the stage introduces upstream projects)

## Deploy And Validate

## References

## Next Stage
```

Workflow stages (110 and later) are hands-on exercises:

```markdown
# Stage NNN: Capability Name

## What You'll Do

## Step 1: <action>                        (one section per step)

## Wrap-up

## Red Hat Products Used

## Open Source Projects To Know

## References

## Next Stage                              (## Previous Stage on the last stage)
```

Stage-specific sections (for example Stage 040 "Usage And Showback") go
before `## References`.

### Narrative Principles

- Lead with this demo's storyline, not with external articles
- Explain why the capability matters for private and governed AI coding
- Make trust boundaries, credentials, and data movement explicit
- Use official Red Hat product terminology

### Red Hat Product Requirements

Every stage README must clearly identify relevant Red Hat products and explain their role. Use official product names and link to product pages.

### Trust Boundary Language

Approved:
- "Private local models keep prompts and code inside the OpenShift platform boundary."
- "Governed external models are centrally controlled, but prompts are still processed by the external provider."

Avoid:
- "All AI traffic is private" when external models are present
- Claims of EU AI Act compliance (say the architecture supports controls and readiness)

## Root README Standard

The root README is a workshop landing article. It must explain the enterprise platform pattern before operational details.

Required sections, in this order (matching `README.md`): the three platform
questions (Where Do We Run It?, How Do We Serve And Govern AI?, How Do
Developers Consume It?), The Demo: An AI Development Maturity Ladder,
Architecture, What The Demo Shows, How Red Hat And Open Source Make It Work,
Running The Workshop, Repository Map, This Repository Practices What It
Demonstrates, Demo Personas, Red Hat Products Demonstrated, References. Trust
boundaries and upstream projects are covered per stage, not in the root README.

## Operations Documentation

| File | Responsibility |
|------|----------------|
| `docs/OPERATIONS.md` | Deployment order, validation strategy, GitOps operations |
| `docs/TROUBLESHOOTING.md` | Failure symptoms, causes, diagnostics, recovery |

### Troubleshooting Entry Template

The one template for `docs/TROUBLESHOOTING.md`; skills and references point
here instead of carrying their own.

````markdown
## <Symptom as the reader sees it>

**Affected stage:** Stage NNN (`<component>`)

**Likely cause:** <short explanation>

**Diagnose:**

```bash
<read-only command>
```

**Recover:** <safe recovery, with commands>

**Related docs:** <link>                   (optional)
````

## Version-Sensitive Notes

Tag version-sensitive information explicitly. When official documentation conflicts with the implementation, document the conflict and include a verification command.

## Official Docs Remain The Source Of Truth

- Local documentation supplements, but does not replace, official Red Hat documentation.
- Prefer official Red Hat documentation links for product behavior. Link the
  section (with its anchor) at the product's `docs_version` in
  `.agents/references/red-hat-doc-map.yaml`; do not paste documentation text
  into READMEs or skills.
- `.agents/tools/check-doc-links.py` checks docs.redhat.com link versions in
  component READMEs (`gitops/stages/*/*/README.md`) and skills.
- Read official sections through the Red Hat Documentation MCP
  (`redhat_docs_search`, `redhat_docs_fetch`; see `.agents/README.md`) when it
  is connected; fall back to a browser. Link the `docs_version` section, not
  whatever version a search returned.
- Prefer upstream project documentation only for open source internals not covered by Red Hat docs.

## Architecture Diagrams

- Use ASCII diagrams directly in README files for architecture representation
- Keep diagrams simple, showing the three platform layers and key components
- Stage READMEs may include stage-specific Mermaid or ASCII diagrams inline
