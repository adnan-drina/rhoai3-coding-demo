# Product skill template

Copy, then replace every `<...>`. The contract in `SKILL.md` explains each part. A neighbouring skill of the same family shows the result.

````markdown
---
name: <prefix>-<capability>
metadata:
  author: rhoai3-coding-demo
  version: 1.0.0
  product: <map key of the family>
  skill-group: "<group of its row in the root AGENTS.md table>"
description: >
  Use when <the task>, naming the repo objects that give it away: <a path, a
  resource kind, a component name>.
---

# <Title>

<One or two sentences: the component, the stage that deploys it, and the component README that explains it for people.>

## When to use

- <a situation tied to a path, a resource or a symptom>

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| <what this repo chose> | `<path>` (`<field>`) | [<section title>][<ref>] |

## Procedure

1. <the repo step: the file to change, the script to run>
2. Validate, after the cluster guard in root `AGENTS.md`:

   ```bash
   <the stage validate.sh, or a read-only oc command>
   ```

## Pitfalls

- <a trap this repo hit that the documentation does not state>, with [<section>][<ref>] or the entry in `docs/TROUBLESHOOTING.md`.

## Official documentation

| Topic | Section |
|---|---|
| <topic> | [<section title>][<ref>] |

## Related skills

`<skill>`, `<skill>`.

[<ref>]: <docs_url_template with the product's docs_slug and docs_version>html-single/<book>/index#<anchor>
````

For a product with `docs_format: task_pages` in the map, the link is one page per task, with no guide or anchor: `<docs_url_template ...><category>-<page>`, for example `install-proc_install_on_openshift_cli_cio`.

The route in `.agents/references/red-hat-doc-map.yaml`, under the product's category:

```yaml
          - book: <book_slug>
            status: active
            skill: <prefix>-<capability>
            sections:
              - <anchor-id>
            reviewed: { version: "<docs_version>", date: <YYYY-MM-DD>, note: "<what was not verified, if anything>" }
```

A book whose capability the repo does not deploy:

```yaml
          - book: <book_slug>
            status: not-deployed
            reviewed: { version: "<docs_version>", date: <YYYY-MM-DD>, note: "not deployed; <the one repo fact, with a path>" }
```
