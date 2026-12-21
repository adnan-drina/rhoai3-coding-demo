---
name: rhoai-model-catalog-sources
metadata:
  author: rhoai3-coding-demo
  version: 5.0.0
  product: rhoai
  skill-group: "RHOAI Platform"
description: >
  Use when changing or reviewing the Model Catalog or the Agent Catalog of
  this repo: the catalog dashboard flags Stage 010 declares, the agent-catalog-sources
  ConfigMap and its two cards, a proposed model catalog source, an empty
  catalog, a source load error, or the safety insights tab.
---

# Model Catalog and Agent Catalog

Repo decisions and pitfalls for the two catalogs. Detailed record:
`gitops/stages/030-private-model-serving/030-private-model-serving/README.md`
("model-discovery").

## When to use

- Someone proposes adding, disabling or filtering a Model Catalog source.
- The Agent Catalog cards change or disappear.
- The catalog page is empty, reports a source load error, or the safety
  insights tab does not load.
- Someone wants to deploy a catalog model from the dashboard.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| The Model Catalog uses the default Red Hat sources only. Git holds no `model-catalog-sources` ConfigMap and no Hugging Face source | not in Git (the absence is the decision) | [View sources][view], [Configure sources in OpenShift][cm] |
| Stage 010 declares the catalog, the registry and the Agent Catalog shown (`disableModelCatalog: false`, `disableModelRegistry: false`, `agentsCatalog: true`) and the `aiHub` component `Managed`; the Stage 030 `deploy.sh` stops unless the live values match | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/odhdashboardconfig.yaml`, `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/datasciencecluster.yaml`, `stages/030-private-model-serving/deploy.sh` | [Manage sources in the dashboard][dashboard] |
| The Agent Catalog has one source with two metadata-only cards that point at Stage 060. Its schema is pinned to the upstream model-registry commit named in the file comment, because the guide documents custom sources only for the Model Catalog | `model-discovery/agent-catalog-sources.yaml` | [Configure sources in OpenShift][cm] (Model Catalog only) |
| The Stage 030 scripts name the source and its two cards: `gitops/stages/030-private-model-serving/030-private-model-serving/README.md` ("How", "Agent catalog source") | `stages/030-private-model-serving/deploy.sh` (`agent_catalog_preflight`), `stages/030-private-model-serving/validate.sh` | no product section |
| Models served by this repo are deployed from Git, not from the catalog. A catalog deployment is a demonstration; a published one goes to the project `promoted-models` | `gitops/stages/040-governed-models-as-a-service/040-local-models/promoted-models.yaml`; `docs/OPERATIONS.md` ("Model lifecycle demo: catalog to self-service") | [Deploy a model from the catalog][deploy]; see `rhoai-distributed-inference-llmd` |
| A model registered from the catalog lands in the one registry, `demo-registry` | `model-discovery/registry/` | [Register a model from the catalog][register]; see `rhoai-model-registry` |
| The safety insights tab needs `get` on EvalHub `evaluations` in `rhoai-model-registries` for both persona groups | `gitops/stages/050-model-evaluation/050-evalhub/tenant/catalog-insights-role.yaml`, `gitops/stages/050-model-evaluation/050-evalhub/tenant/catalog-insights-rolebinding.yaml` | [Safety and security insights][safety]; see `rhoai-evaluation` |

Paths that start with `model-discovery/` are in `gitops/stages/030-private-model-serving/030-private-model-serving/`.

## Procedure

1. A new Model Catalog source needs a README decision in the Stage 030
   component first: provenance, visibility patterns, who reviews it. Then
   declare it as a `model-catalog-sources` ConfigMap in
   `rhoai-model-registries` under `model-discovery/`, disabled until reviewed.
   Do not add a source in the dashboard only.
2. Agent cards: change the three files that the component README names
   ("How", "Agent catalog source") together. Keep images, templates and
   credentials out of the cards.
3. Deploy and validate, after the OpenShift safety guard in `AGENTS.md`:

   ```bash
   ./stages/030-private-model-serving/deploy.sh
   ./stages/030-private-model-serving/validate.sh
   oc get configmap -n rhoai-model-registries | grep -i catalog
   ```

4. To offer a catalog model to developers, move it into Git and MaaS; see
   `rhoai-model-deployment` and `rhoai-maas-governance`.

## Pitfalls

- The Agent Catalog source format is not documented for this release (3.5).
  Recheck the pinned upstream schema on every OpenShift AI upgrade.
- Never deploy a catalog model from the dashboard into `internal-models`: it
  attaches to the shared listeners and competes for the GPU queue. Check the
  quota with `rhoai-kueue-workload-management` first.
- A catalog-deployed model is not governed until it has a `MaaSModelRef` and
  a subscription.
- The performance data of a validated model describes Red Hat's test
  hardware ([Validated model performance][perfdata]), not the nodes of this
  cluster. Measure with `run-guidellm-load-test`.
- Source load error after a reboot:
  `docs/TROUBLESHOOTING.md#model-catalog-crash-loops-after-a-cluster-reboot-source-load-error-in-the-dashboard`.
- Safety insights spinner:
  `docs/TROUBLESHOOTING.md#model-catalog-safety-and-security-insights-tab-spins-forever`.

## Official documentation

| Topic | Section |
|---|---|
| Sources | [Manage sources in the dashboard][dashboard], [View sources][view], [Configure sources in OpenShift][cm] |
| Use the catalog | [Validated model performance][perfdata], [Safety and security insights][safety], [Register a model from the catalog][register], [Deploy a model from the catalog][deploy] |

## Related skills

`rhoai-model-registry`, `rhoai-model-deployment`,
`rhoai-distributed-inference-llmd`, `rhoai-maas-governance`,
`rhoai-kueue-workload-management`, `rhoai-evaluation`,
`rhoai-dsci-dsc-configuration`, `run-guidellm-load-test`.

[dashboard]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/manage_and_govern_model_catalog_sources/index#manage-model-catalog-sources-in-dashboard_manage-govern-model-catalog-sources
[view]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/manage_and_govern_model_catalog_sources/index#view_model_catalog_sources
[cm]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/manage_and_govern_model_catalog_sources/index#configuring-model-catalog-sources-in-openshift_manage-govern-model-catalog-sources
[perfdata]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/working_with_the_model_catalog/index#viewing-performance-data-for-validated-models_working-model-catalog
[safety]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/working_with_the_model_catalog/index#about-safety-and-security-insights_working-model-catalog
[register]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/working_with_the_model_catalog/index#registering-a-model-from-the-model-catalog_working-model-catalog
[deploy]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/working_with_the_model_catalog/index#deploying-a-model-from-the-model-catalog_working-model-catalog
