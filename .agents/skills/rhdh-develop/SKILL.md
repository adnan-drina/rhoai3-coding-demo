---
name: rhdh-develop
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: rhdh
  skill-group: "Developer Hub"
description: >
  Use when changing the Developer Hub catalog or software templates in
  070-rhdh: catalog/all.yaml, templates/ and skeletons, the catalog
  generator and its bundle, GitLab integration, discovery and tokens,
  TechDocs settings and techdocs-ref, or an entity or template that is
  missing or flapping.
---

# Developer Hub catalog, templates, GitLab and TechDocs

Repo decisions and pitfalls for what the portal lists and creates. For people: `gitops/stages/070-advanced-app-platform/070-rhdh/README.md` (How: Catalog generation, Catalog sources) and `gitops/stages/070-advanced-app-platform/070-gitlab/README.md` (How, step 5). Relative paths below start at `gitops/stages/070-advanced-app-platform/070-rhdh/`.

## When to use

- A change touches `catalog/all.yaml`, a file under `templates/`, `jobs/catalog/`, `jobs/generate-rhdh-catalog.yaml`, or the `catalog`, `integrations` or `techdocs` blocks of `rhdh-instance/app-config-configmap.yaml`.
- A template or entity is missing, duplicated, or flaps between 200 and 404.
- A template cannot publish, or a project's `catalog-info.yaml` does not appear in the catalog.
- A Docs tab is missing, or a documentation change does not appear.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| The runtime catalog is generated. Kustomize builds one content-hashed bundle from the checkout; the generator publishes ConfigMap `catalog-runtime-rhdh` only when every bundled file is byte-identical in the GitLab mirror at the synced revision, and stamps it with that revision | `kustomization.yaml` (`configMapGenerator`), `jobs/catalog/generate.sh`, `jobs/catalog/render_catalog.py`, `jobs/generate-rhdh-catalog.yaml` | [Centralize components in the catalog][catalog] |
| Only the file location may introduce `Template` entities. The orphan strategy deletes entities and template Locations that the catalog file no longer emits | `rhdh-instance/app-config-configmap.yaml` (`catalog.locations`, `catalog.rules`, `catalog.orphanStrategy`) | [Import an existing Software Template][import-tpl] |
| The listed templates are the `Location` documents at the end of the catalog file. A template without a Location is parked: its files stay in the bundle | `catalog/all.yaml` (comment above the Locations), `templates/` | [Share templates][share-tpl] |
| GitLab discovery reads `catalog-info.yaml` of each project in the workload group and may not ingest templates | `rhdh-instance/app-config-configmap.yaml` (`catalog.providers.gitlab`) | none |
| A template publishes a private GitLab repository (`publish:gitlab`) and opens an enrollment issue (`gitlab:issues:create`). None calls `catalog:register`, and Bulk Import is not enabled: projects enter the catalog only this way | `templates/*/template.yaml` | [Create a component from a template][create-tpl] |
| GitLab is the only Git integration. Its host and token come from Secret `rhdh-gitlab`, which `070-gitlab` writes. The generator reads the mirror with the separate read-only `gitlab-catalog-reader` token | `rhdh-instance/app-config-configmap.yaml` (`integrations.gitlab`), `jobs/catalog/render_catalog.py` | [Share secrets with GitLab][gl-share] |

### TechDocs

| Decision | Where in Git | Official section |
|---|---|---|
| The portal builds, generates and publishes documentation locally: a recorded deviation (no docs pipeline, no object storage, no add-ons) | `rhdh-instance/app-config-configmap.yaml` (`techdocs`) | [Configure TechDocs][td-configure] |
| Only the platform System and Component carry `backstage.io/techdocs-ref`. The generator renders it to the platform repository tree in the GitLab mirror at the synced revision, so the docs follow the reviewed commit | `catalog/all.yaml`, `jobs/catalog/render_catalog.py` | [Add documentation][td-add] |
| Template skeletons set no `techdocs-ref`: a template-created project has no Docs tab | `templates/*/skeleton/catalog-info.yaml` | [Enable documentation for an existing entity][td-existing] |

## Procedure

1. Edit the catalog or a template in Git. Keep placeholders in the `__RHOAI3_*__` form that the renderer resolves, and list every new file under `templates/` or `catalog/` in the `configMapGenerator` of `kustomization.yaml`.
2. Static checks: `./stages/070-advanced-app-platform/validate.sh --static`. `jobs/catalog/render_catalog.test.py` and `templates/app-migration/app-migration-template.test.py` stay beside their sources and run by hand.
3. The generator can verify a commit only when the GitLab mirror holds it, and the mirror advances when `070-gitlab` runs its hooks. After a catalog-only or template-only commit, sync `070-gitlab` before `070-rhdh` (`docs/OPERATIONS.md#stage-140--migrate-with-mta`, "Template listing"): `STAGE070_RESYNC=true ./stages/070-advanced-app-platform/deploy.sh` re-runs every component's hooks in order.
4. Run `./stages/070-advanced-app-platform/validate.sh` ("Portal catalog bundle stamped", "Portal catalog has no unresolved placeholders", "Portal templates use private GitLab mirror"), then check read-only:

   ```bash
   oc get configmap catalog-runtime-rhdh -n rhdh -o jsonpath='{.metadata.annotations.rhoai3\.redhat\.com/catalog-revision}{"\n"}'
   oc get configmap catalog-runtime-rhdh -n rhdh -o jsonpath='{.data.all\.yaml}' | grep -E 'template.yaml|techdocs-ref'
   oc get cronjob refresh-rhdh-catalog -n rhdh
   oc get secret rhdh-gitlab gitlab-publisher gitlab-catalog-reader -n rhdh -o name
   ```

5. Rotate the publisher token before it enters the expiry window: `stages/070-advanced-app-platform/credentials/rotate.sh publisher` (arguments in `stages/070-advanced-app-platform/credentials/README.md`, lifecycle in `docs/OPERATIONS.md#gitlab-ownership-and-lifecycle`).

Done when the stamped revision is the merged commit and the entity or template shows in the portal.

## Pitfalls

- A generator refusal (`FACTORY_BUNDLE_MISMATCH`, `CATALOG_RENDER`) keeps the previous catalog: `docs/TROUBLESHOOTING.md#rhdh-catalog-generator-refuses-factory_bundle_mismatch`. A catalog link that still contains `__RHOAI3_` was not rendered. Never edit the bundle or the runtime catalog by hand.
- A template that flaps between 200 and 404 has more than one Location: `docs/TROUBLESHOOTING.md#rhdh-template-entity-returns-200-then-404-after-a-catalog-re-stamp`. Re-run the generator; a portal restart is not the fix. For the same reason discovery must never ingest templates.
- Do not repair a missing entity by registering it in the UI ([Register components manually][register]): developers are denied (`rhdh-authentication`), and an administrator's registration bypasses the pinned bundle.
- Template input names must match the installed GitLab action schemas. Check them in the portal's list of installed actions.
- A GitLab service token inside the expiry window that `gitops/stages/070-advanced-app-platform/070-gitlab/bootstrap-scm.py` (`credential`) checks refuses the GitLab sync. Rotate first.
- Parked `app-migration`: to list it again, restore its Location document (the comment above the Locations names it), then sync `070-gitlab` and `070-rhdh`. Its run refuses `FACTORY_MAAS_ROUTE_MISSING` when the platform entity lacks the MaaS route annotations: `docs/TROUBLESHOOTING.md#migration-workspace-creation-fails-with-factory_maas_route_missing`.
- TechDocs: the procedures in [Add documentation][td-add] expect an `mkdocs.yml` at the referenced root and show only the `dir:.` form of `techdocs-ref`. This repository has no `mkdocs.yml` and uses the `url:` form. Whether the platform docs page renders is not verified here: check the Docs tab live before a demo.
- Documentation lags a push until Argo CD has synced the commit and the generator has verified the mirror.
- Discovery polls on the schedule in `catalog.providers.gitlab`. Provider and rate-limit errors: [Catalog provider errors][ratelimit].

## Official documentation

| Topic | Section |
|---|---|
| Catalog | [Centralize components in the catalog][catalog], [Register components manually][register] |
| Software templates | [Create a component from a template][create-tpl], [Import an existing Software Template][import-tpl], [Create a basic template][tpl-create], [Share templates][share-tpl] |
| GitLab | [Share secrets with GitLab][gl-share], [Catalog provider errors][ratelimit] |
| TechDocs | [Configure TechDocs][td-configure], [Add documentation][td-add], [Enable documentation for an existing entity][td-existing] |
| Using the portal (the repo's walkthrough is the Demo section of `stages/070-advanced-app-platform/README.md`) | [Onboarding workflow][onboarding] |

## Related skills

`rhdh-configure` (the instance and its Secret), `rhdh-authentication` (who may read, run and register), `rhdh-dynamic-plugins-configure` (GitLab modules, entity annotations and tabs), `ocp-pipelines-cicd` (enrollment and project pipelines).

[catalog]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/streamline_software_development_and_management_in_red_hat_developer_hub/index#centralize-your-software-components-in-the-rhdh-catalog_streamline-software-development-and-management-in-rhdh
[register]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/streamline_software_development_and_management_in_red_hat_developer_hub/index#register-components-manually-in-your-rhdh-instance_centralize-your-software-components-in-the-rhdh-catalog
[create-tpl]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/streamline_software_development_and_management_in_red_hat_developer_hub/index#create-a-software-component-using-software-templates_import-and-use-an-existing-software-template-for-faster-development
[import-tpl]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/streamline_software_development_and_management_in_red_hat_developer_hub/index#import-an-existing-software-template_import-and-use-an-existing-software-template-for-faster-development
[tpl-create]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/customizing_red_hat_developer_hub/index#create-a-basic-software-template_standardize-project-development-with-software-templates
[share-tpl]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/customizing_red_hat_developer_hub/index#share-software-templates-with-your-organization_standardize-project-development-with-software-templates
[gl-share]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/authentication_in_red_hat_developer_hub/index#share-secrets-with-gitlab_share-a-secret-with-your-identity-provider
[ratelimit]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/authentication_in_red_hat_developer_hub/index#troubleshoot-catalog-provider-errors_troubleshoot-authentication-issues
[td-configure]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/techdocs_for_red_hat_developer_hub/index#configure-techdocs_techdocs-for-rhdh
[td-add]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/manage_and_consume_technical_documentation_within_red_hat_developer_hub/index#add-documentation-to-techdocs-for-your-project_manage-and-consume-technical-documentation-within-rhdh
[td-existing]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/manage_and_consume_technical_documentation_within_red_hat_developer_hub/index#enable-documentation-for-an-existing-entity_add-documentation-to-techdocs-for-your-project
[onboarding]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/navigate_red_hat_developer_hub_on_your_first_day/index#overview-of-the-onboarding-workflow_purpose-and-structure-of-rhdh
