---
name: project-red-hat-doc-skill-authoring
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  skill-group: "Project Structure"
description: >
  Use when creating, changing, merging or removing a Red Hat product skill,
  adding or re-pointing a route in .agents/references/red-hat-doc-map.yaml,
  deciding whether a deployed component gets its own skill, or moving a
  product to a new documentation version.
---

# Author a Red Hat product skill

A product skill is the one place an agent reads before it changes a component this repo deploys. It holds the repo's decisions, procedure and pitfalls, and links the official sections for everything the product documentation explains. `.agents/references/red-hat-doc-map.yaml` (the map) holds each product's documentation version, the Git pin it must equal, and the routes from books to skills. `.agents/tools/check-doc-links.py` (the checker) enforces what a script can decide. The format rules common to every skill are in `agentskills-authoring`.

## What gets a skill

The rule is in `maintain-rules-and-skills`, `references/loading-and-budgets.md` ("Skill granularity and descriptions"). Applied to products:

- One skill per component the repo deploys: normally one Argo CD component under `gitops/stages/`, or the components that change together. Never one skill per documentation book or chapter.
- A book is a route. Several books route to the one skill that owns the component.
- A capability the repo does not deploy gets no skill. Its route has `status: not-deployed`, no `skill` field, and a one-line `note` with the one repo fact. Adopting the capability is a stage change that adds the skill and sets the route to `active`.
- A request that starts from a documentation chapter (a URL or a title) is a change to the skill of the component that chapter configures. Find the route of its book, re-point a URL of another version to the map's version, and extend that skill. Create a skill only when the repo deploys a component that no skill owns.

## Contract

The checker code is in brackets where a script decides.

- `SKILL.md` has at most 150 lines [`SKILL-SIZE`]. A `references/` file holds repo-owned material only (a working configuration, a repo pattern), never documentation text [`EXTRACTION` and `SOURCE-CAPTURE` for the two retired file names].
- The name is `<prefix>-<capability>`: the product's `skill_prefix` from the map, then the capability the repo deploys. Never a version, a stage number or a book title.
- `metadata.product` is the map key of the family. The checker takes the family from the longest matching `skill_prefix`, so `ocp-devspaces-` wins over `ocp-` [`FRONTMATTER`]. `metadata.skill-group` is the group of the skill's row in the root `AGENTS.md` table.
- No version in the frontmatter, the name, the description or a heading. `metadata.docs-version` is refused [`FRONTMATTER`]. In the body a version appears only in a link, or in a sentence that is true only for that version and names it (guide, "Version statements").
- Sections, in this order: `## When to use`, `## Repo decisions` (table: decision, path in Git, official section link), `## Procedure` (repo commands and validation), `## Pitfalls`, `## Official documentation` (table of links), `## Related skills`.
- A link is built from `docs_url_template` with the product's `docs_version`, never `/latest/` or another version [`LINK-VERSION`]. It points to a section (`#anchor`) when one exists.
- Quote only a name a decision depends on: a field, an API version, a channel, a command. Do not paraphrase a procedure, a table or an example. Red Hat documentation is CC BY-SA 3.0: a copy carries share-alike terms and goes stale at the next release.
- Provenance is in the route, not in the skill: `sections` (anchor ids) and `reviewed: {version, date, note}`.
- A constraint that binds every manifest of a family is a line in `gitops/AGENTS.md`. It is not a skill and not a rule file.

## Where each fact goes

| Fact | Home |
|---|---|
| What the product does, a procedure, a field table, a supported-configuration table | A row in "Official documentation" that links the section |
| Something the repo depends on, overrides or got wrong before: an API group, a preview status, a default the repo changes, a known issue the repo hit | One line in "Repo decisions" or "Pitfalls", with the path in Git and the section link |
| A YAML or CLI example | The path of the repo's own manifest or script. If the repo has none, a link to the official procedure |
| A value Git holds: a channel, a CSV, a replica count, a quota, a list of names | "see `<path>` (`<field>`)" |
| What happened in one run, upgrade or incident | The component README, `docs/`, `BACKLOG.md` or the commit message |

Not product authority unless the official section or the installed schema (`oc explain`) confirms it: upstream project documentation (Kubernetes, Open Data Hub, Kuadrant, KServe, Kubeflow), an example for another product version, a blog snippet, personal research notes.

## Procedure

1. Find the product in the map: its `docs_version`, the routes of the books involved and the skill they name. `python3 .agents/tools/check-doc-links.py --versions` prints every version and pin.
2. If the Git pin and `docs_version` disagree [`PIN-MISMATCH`], stop: that is an upgrade (below).
3. Collect the repo facts and verify each against Git today: the component manifests, the component README (its "Alignment with official guidance" table pairs decisions with sections), the stage `deploy.sh` and `validate.sh`, `docs/TROUBLESHOOTING.md` and `BACKLOG.md`. In an existing skill, re-check every row of "Repo decisions".
4. Read the sections each decision depends on, at `docs_version`, through the documentation MCP server (root `AGENTS.md`, "Product documentation"). The result's `version` field says which version you got.
5. Write or change the skill from `references/skill-template.md`. Correct a stale fact in a kept `references/` file in the same change.
6. Update the route: `skill`, `sections`, `reviewed`. A section you could not read: keep only what the repo proves and say so in the route `note`.
7. When a skill is merged or removed, re-point each of its routes to the surviving skill, or set it to `not-deployed` with a note, in the same change [`MISSING-SKILL` for an active route without a folder, `UNROUTED` for a product skill without a route]. Update the root `AGENTS.md` table.
8. Check the triggers as `agentskills-authoring` describes, then validate:

```bash
python3 .agents/tools/check-doc-links.py --family <family>
python3 .agents/tools/check-doc-links.py --live --family <family>   # optional, rate limited: URLs and anchors
python3 .agents/skills/agentskills-authoring/scripts/validate-skills.py .agents/skills/<name>
python3 .agents/tools/skill-inventory.py --report
```

Say in your final message which check you skipped and which section you could not read.

## Upgrade a product version

Follow `route_update_rules.when_upgrading_product` in the map, from the worklist:

```bash
python3 .agents/tools/check-doc-links.py --upgrade <family> --to <x.y>
```

It lists (1) the Git pin to move first, then the map's `docs_version`; (2) every link that carries the version, per file; (3) the routes reviewed at it; (4) every version-specific statement in the family's skills and in the scoped `AGENTS.md` files. Rewrite the links and check each anchor at the new version. Re-read the release notes and each route's sections and set `reviewed`. Re-read each statement in (4) and keep, update or delete it. Run the worklist before and after: (4) should shrink to statements that are still true.

## New product family

1. Add the product to the map with `name`, `skill_prefix`, `docs_slug`, `docs_version`, `deployed`, its `pin` (or `pin.none` with the reason) and its routes. A product that skills only cite goes under `cited_products`.
2. Add the family to `converted_families`, so that the checker fails on its findings instead of reporting them.
3. Add its row to the Shared Skills table in root `AGENTS.md`.

## Pitfalls

- The documentation MCP returns Markdown without anchor ids. An anchor is proven by a cross-link that carries it or by `check-doc-links.py --live`. Otherwise link the chapter and record the gap in the route `note`. Never write an anchor from memory.
- A search result can come from another version. Link the section at the map's version, and read it there before you rely on it.
- `--live` treats HTTP 403, 429 and 5xx as inconclusive, not as broken. docs.redhat.com often answers automated clients that way: an unchecked link is not a checked one.
- The checker decides by name. Every skill whose name starts with a `skill_prefix` of the map is a product skill: it needs `metadata.product`, a route and the size limit. No other skill is checked as one.

## References

- `references/skill-template.md`: the skeleton of a product skill and of its route. Read it when you create a skill or add a route.
- `.agents/references/red-hat-doc-map.yaml`: versions, pins, routes, and the status values a route can have.
