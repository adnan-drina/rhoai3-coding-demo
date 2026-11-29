---
name: rhdh-techdocs
metadata:
  author: rhoai3-coding-demo
  version: 1.0.0
  product: rhdh
  docs-version: "1.10"
  skill-group: "Developer Hub"
description: >
  Use when changing, reviewing or using this demo's Developer Hub TechDocs:
  the local builder, generator and publisher in app-config-rhdh, which
  entities carry backstage.io/techdocs-ref and where their content comes from
  (the pinned platform revision in the private GitLab mirror), how a docs
  change reaches the portal, a docs page that does not build, render or
  update, and proposals for object storage, a CI docs pipeline or TechDocs
  add-ons. Do NOT use for general app-config (use rhdh-configure), catalog
  and template workflows (use rhdh-develop), or ObjectBucketClaims (use
  odf-object-bucket-claims).
---

# RHDH TechDocs

Thin skill: repo decisions and pitfalls here; product configuration,
authoring and reading procedures in the linked Developer Hub 1.10 sections.
Detailed record: `gitops/stages/070-advanced-app-platform/070-rhdh/README.md`
(Alignment row "TechDocs", "Catalog generation").

## When to use

- A change touches the `techdocs:` block of
  `070-rhdh/rhdh-instance/app-config-configmap.yaml`, or a `techdocs-ref` in
  `070-rhdh/catalog/all.yaml`.
- A docs page fails to build or render, or a docs change does not appear.
- A presenter or developer looks for platform documentation in the portal,
  or a new entity or template should show a Docs tab.
- Someone proposes CI-built docs, object storage, or TechDocs add-ons.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| `techdocs.builder: local`, `generator.runIn: local`, `publisher.type: local`: the portal builds docs itself (Deviation, justified: one platform docs source, no docs pipeline) | `gitops/stages/070-advanced-app-platform/070-rhdh/rhdh-instance/app-config-configmap.yaml` | [Configure TechDocs][configure] |
| Docs are attached to platform-owned entities only (System `coolstore`, Component `coolstore-inventory-service`) through `backstage.io/techdocs-ref: url:__RHOAI3_PLATFORM_TREE_URL__` | `070-rhdh/catalog/all.yaml` | [Add documentation][add] |
| The catalog generator renders that URL to `<platform repo>/-/tree/<revision>` at the commit `070-rhdh` synced, so docs follow the reviewed commit | `070-rhdh/jobs/catalog/render_catalog.py`, `070-rhdh/jobs/catalog/generate.sh` | [Import documentation from a remote repository][import] |
| Docs are read from GitLab through the GitLab integration and `backend.reading.allow` for `${GITLAB_HOST}` | `app-config-configmap.yaml` | see `rhdh-git-integration` |
| Template skeletons set no `techdocs-ref`; template-created projects have no Docs tab | `070-rhdh/templates/*/skeleton/catalog-info.yaml` | [Enable documentation for an existing entity][existing] |
| No object storage, no CI/CD or GitHub Actions publishing, no add-ons beyond product defaults | — | [Storage][storage], [CI/CD][cicd], [GitHub Actions][gha], [Add-ons][addons] |

## Procedure

1. Change documentation in the platform repository and merge it; TechDocs
   settings change only in `app-config-configmap.yaml`. A change to the docs
   source or a new `techdocs-ref` changes `catalog/all.yaml` and goes through
   the catalog generator (bundle hash, GitLab byte check).
2. Static checks: `./stages/070-advanced-app-platform/validate.sh --static`.
3. After the OpenShift safety guard in `AGENTS.md`, deploy with
   `./stages/070-advanced-app-platform/deploy.sh`; then check read-only:

   ```bash
   oc get configmap catalog-runtime-rhdh -n rhdh \
     -o jsonpath='{.metadata.annotations.rhoai3\.redhat\.com/catalog-revision}{"\n"}'
   oc get configmap catalog-runtime-rhdh -n rhdh -o jsonpath='{.data.all\.yaml}' | grep techdocs-ref
   oc logs deployment/backstage-developer-hub -n rhdh -c backstage-backend --tail=300 | grep -i techdocs
   ```

4. In the portal: Docs, then search ([Search][search], [Access and navigate][navigate]).

Done when the stamped catalog revision is the merged commit and the Docs tab
renders the change.

## Pitfalls

- The 1.10 docs-adding procedures expect an `mkdocs.yml` and a `docs/`
  directory with `index.md` at the referenced root, and show only the
  `dir:.` form of `techdocs-ref` ([Add documentation][add-docs]). The platform
  repository has no `mkdocs.yml`, and the repo uses `url:<tree>`; whether the
  platform docs page renders is unverified here (check live before demoing).
- Docs lag a push until Argo CD has synced the commit and the generator has
  verified the GitLab mirror. A docs link that still contains `__RHOAI3_`
  means the runtime catalog was not rendered, and a hand-edited bundle is
  refused: `docs/TROUBLESHOOTING.md#rhdh-catalog-generator-refuses-factory_bundle_mismatch`.
- The 1.10 guide states the default local builder setup is not intended for
  production ([Configure TechDocs][configure]); keep the deviation recorded
  if this demo is reused as a production pattern.
- The GitLab discovery provider may not ingest Templates and the catalog
  file is the only Template source; new docs-bearing templates go into
  `catalog/all.yaml`.
- Moving to S3 or ODF storage needs a bucket (an OBC, `odf-object-bucket-claims`),
  credentials outside Git, and a CI step that builds and publishes the site;
  that is a new design, not a config toggle.

## Official documentation (Developer Hub 1.10)

| Topic | Section |
|---|---|
| Overview | [About TechDocs][about] |
| Builder and publisher | [Configure TechDocs][configure] |
| Add docs | [Add documentation][add], [Import from a remote repository][import], [Standalone documentation][standalone], [Existing entity][existing] |
| Read and change docs | [Search][search], [Access and navigate][navigate], [Make changes][edit], [Video content][video] |
| Storage (not used) | [Storage for TechDocs files][storage], [Amazon S3][s3], [OpenShift Data Foundation][odf], [Operator object storage][odf-operator] |
| CI/CD publishing (not used) | [Generate and publish TechDocs sites][cicd], [GitHub Actions][gha] |
| Add-ons (not used) | [TechDocs add-ons][addons], [Operator install of an add-on][addon-operator], [Create an add-on][addon-create] |

## Related skills

`rhdh-configure`, `rhdh-develop`, `rhdh-git-integration`,
`rhdh-getting-started-navigate`, `odf-object-bucket-claims`.

[about]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/techdocs_for_red_hat_developer_hub/index#about-techdocs_techdocs-for-rhdh
[configure]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/techdocs_for_red_hat_developer_hub/index#configure-techdocs_techdocs-for-rhdh
[storage]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/techdocs_for_red_hat_developer_hub/index#configuring-storage-for-techdocs-files_configure-techdocs
[s3]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/techdocs_for_red_hat_developer_hub/index#configure-amazon-s3-for-file-storage_configure-techdocs
[odf]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/techdocs_for_red_hat_developer_hub/index#configure-for-file-storage_configure-techdocs
[odf-operator]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/techdocs_for_red_hat_developer_hub/index#make-object-storage-accessible-to-containers-by-using-the-operator_configure-techdocs
[cicd]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/techdocs_for_red_hat_developer_hub/index#configuring-ci-cd-to-generate-and-publish-techdocs-sites_configure-techdocs
[addons]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/techdocs_for_red_hat_developer_hub/index#techdocs-add-ons_techdocs-for-rhdh
[addon-operator]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/techdocs_for_red_hat_developer_hub/index#install-and-configure-an-external-techdocs-add-on-using-the-operator_install-and-configure-a-techdocs-add-on
[add-docs]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/manage_and_consume_technical_documentation_within_red_hat_developer_hub/index#add-documentation-to-techdocs-for-your-project_manage-and-consume-technical-documentation-within-rhdh
[addon-create]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/techdocs_for_red_hat_developer_hub/index#create-a-techdocs-add-on_techdocs-for-rhdh
[add]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/manage_and_consume_technical_documentation_within_red_hat_developer_hub/index#add-documentation-to-techdocs-for-your-project_manage-and-consume-technical-documentation-within-rhdh
[import]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/manage_and_consume_technical_documentation_within_red_hat_developer_hub/index#import-documentation-into-techdocs-from-a-remote-repository_add-documentation-to-techdocs-for-your-project
[standalone]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/manage_and_consume_technical_documentation_within_red_hat_developer_hub/index#create-standalone-documentation-in-techdocs_add-documentation-to-techdocs-for-your-project
[existing]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/manage_and_consume_technical_documentation_within_red_hat_developer_hub/index#enable-documentation-for-an-existing-entity_add-documentation-to-techdocs-for-your-project
[search]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/manage_and_consume_technical_documentation_within_red_hat_developer_hub/index#search-for-relevant-content_manage-and-consume-technical-documentation-within-rhdh
[navigate]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/manage_and_consume_technical_documentation_within_red_hat_developer_hub/index#access-and-navigate-documentation_manage-and-consume-technical-documentation-within-rhdh
[edit]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/manage_and_consume_technical_documentation_within_red_hat_developer_hub/index#make-changes-to-project-documentation-in-techdocs_manage-and-consume-technical-documentation-within-rhdh
[video]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/manage_and_consume_technical_documentation_within_red_hat_developer_hub/index#add-video-content-to-enhance-techdocs_manage-and-consume-technical-documentation-within-rhdh
[gha]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/manage_and_consume_technical_documentation_within_red_hat_developer_hub/index#streamline-documentation-builds-using-github-actions_manage-and-consume-technical-documentation-within-rhdh
