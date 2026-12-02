---
name: rhoai-model-catalog-sources
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: rhoai
  docs-version: "3.5"
  skill-group: "RHOAI Platform"
description: >
  Use when changing or reviewing the OpenShift AI Model Catalog or the
  Developer Preview Agent Catalog in this repo: the Stage 030
  enable-model-discovery Job (disableModelCatalog, agentsCatalog), the
  agent-catalog-sources ConfigMap, a proposed model-catalog-sources ConfigMap
  or Hugging Face source, a catalog with no models or a source load error, or
  a user browsing the catalog (model card, performance view, tensor variants,
  safety insights) and registering into demo-registry or deploying into
  internal-models. Do NOT use for registry records (use
  rhoai-model-registry-workflows), the GitOps-managed qwen3-8-27b deployment
  (use rhoai-model-deployment), or MCP catalog entries (Stage 060).
---

# RHOAI Model Catalog

Thin skill: repo decisions and pitfalls here, product behavior in the linked
OpenShift AI 3.5 sections. Detailed records:
`gitops/stages/030-private-model-serving/030-private-model-serving/README.md`
("model-discovery") and
`gitops/stages/040-governed-models-as-a-service/040-local-models/README.md`.

## When to use

- Someone proposes adding, disabling or filtering a Model Catalog source.
- The Agent Catalog cards (`opencode`, `hermes`) change or disappear.
- AI hub → Catalog is empty or reports a source load error.
- Walking the "discover, compare, register, deploy" story in the dashboard, or
  the deploy wizard offers no hardware profile, queue or topology.

## Repo decisions

Paths start at `gitops/stages/030-private-model-serving/030-private-model-serving/model-discovery/` unless they start with `gitops/` or `stages/`.

| Decision | Where in Git | Official section |
|---|---|---|
| Model Catalog uses the default Red Hat sources only; no `model-catalog-sources` ConfigMap and no Hugging Face source in Git | not in Git (absence is the decision) | [View sources][view], [Configure sources in OpenShift][cm] |
| Catalog and registry are enabled by a Sync-hook Job: `modelregistry` Managed with `registriesNamespace: rhoai-model-registries`; `disableModelCatalog: false`, `disableModelRegistry: false`, `agentsCatalog: true` on delegated Stage 010 fields | `enable-job.yaml` | [Manage sources in the dashboard][dashboard], [Model catalog and model registries][overview] |
| Stage 010 ships the catalog hidden (`disableModelCatalog: true`) so the base platform validates alone | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/odhdashboardconfig.yaml` | [Manage sources in the dashboard][dashboard] |
| Agent Catalog (Developer Preview) source `governed-coding-agents` with two metadata-only cards pointing at Stage 060; schema pinned to an upstream model-registry commit because 3.5 documents custom sources only for the Model Catalog | `agent-catalog-sources.yaml` | [Configure sources in OpenShift][cm] (Model Catalog only) |
| `stages/030-private-model-serving/deploy.sh` adopts only an empty `agent-catalog-sources` ConfigMap | `stages/030-private-model-serving/deploy.sh` | not documented |
| One registry, `demo-registry` in `rhoai-model-registries`; both persona groups bound to `registry-user-demo-registry` | `registry/` | [Register a model from the catalog][register] |
| The production model `qwen3-8-27b` is deployed from Git (`LLMInferenceService`), not from the catalog; catalog deployment is a user demonstration | `gitops/stages/040-governed-models-as-a-service/040-local-models/qwen38-27b-llminferenceservice.yaml` | [Deploy a model from the catalog][deploy] |
| Catalog deployments into `internal-models` pick the hardware profile, LocalQueue and llm-d topology/router templates that Stage 040 declares (names in Git) | `gitops/stages/040-governed-models-as-a-service/040-local-models/` (`local-queue.yaml`, `single-node-*.yaml`) | [Deploy a model from the catalog][deploy] |
| Safety-insights tab needs EvalHub `get evaluations` in `rhoai-model-registries` for both groups | `gitops/stages/050-model-evaluation/050-evalhub/tenant/catalog-insights-role.yaml` | [Safety and security insights][safety]; see `rhoai-evaluation` |

## Procedure

1. A new Model Catalog source needs a README decision in the Stage 030
   component first (provenance, visibility patterns, who reviews). Then declare
   it as a `model-catalog-sources` ConfigMap in `rhoai-model-registries` under
   `model-discovery/`, disabled until reviewed; do not add sources from the
   dashboard only.
2. Agent cards change only in `agent-catalog-sources.yaml`; keep image,
   template and credentials out of the cards.
3. Deploy and validate after the OpenShift safety guard in `AGENTS.md`:

   ```bash
   ./stages/030-private-model-serving/deploy.sh
   ./stages/030-private-model-serving/validate.sh
   oc get configmap -n rhoai-model-registries | grep -i catalog
   oc get modelregistry demo-registry -n rhoai-model-registries
   ```

   `validate.sh` requires catalog items and exactly one `opencode` and one
   `hermes` card from `governed-coding-agents`.
4. Catalog walk-through: find the model, compare variants by tensor type and
   the performance view, check safety insights, register into
   `demo-registry`, deploy into a project you own. To publish it to
   developers, move it to Git and MaaS (`MaaSModelRef`, subscription); see
   `rhoai-model-deployment` and `rhoai-maas-governance`.

## Pitfalls

- Hugging Face sources: public, non-gated models only, and the cluster needs
  network access to Hugging Face ([Hugging Face limits][hf]).
- Default catalog sources cannot be deleted, only disabled ([Delete][delete]).
- Custom sources are not supported on `s390x` ([Configure sources in OpenShift][cm]).
- Agent Catalog format is undocumented in 3.5; re-check the pinned upstream
  schema on every RHOAI upgrade.
- A dashboard deployment in `internal-models` competes with `qwen3-8-27b` for
  the GPU queues; check quota with `rhoai-kueue-workload-management` first.
- A catalog-deployed model is not governed until it has a `MaaSModelRef`;
  clients must not call its pod or route directly.
- Validated-model performance data describes Red Hat's test hardware, not this
  cluster's nodes; measure with `run-guidellm-load-test`.
- Source load error after a reboot:
  `docs/TROUBLESHOOTING.md#model-catalog-crash-loops-after-a-cluster-reboot-source-load-error-in-the-dashboard`.
- Safety insights spinner:
  `docs/TROUBLESHOOTING.md#model-catalog-safety-and-security-insights-tab-spins-forever`.

## Official documentation (OpenShift AI 3.5)

| Topic | Section |
|---|---|
| Dashboard governance | [Manage sources in the dashboard][dashboard], [View][view], [Enable or disable][enable], [Visibility patterns][visibility] |
| Hugging Face limits | [Hugging Face limits][hf] |
| Add, manage, delete | [Add][add], [Manage][manage], [Delete][delete] |
| ConfigMap sources | [Configure sources in OpenShift][cm] |
| Concepts, discover | [Model catalog and model registries][overview], [Discover models][discover], [Operational metrics][opmetrics] |
| Performance, variants | [Performance view][perfview], [Validated model performance][perfdata], [Tensor types][tensor], [Filter by tensor type][tensorfilter] |
| Safety | [Safety and security insights][safety], [View insights][viewsafety], [Filter results][filtersafety] |
| Register, deploy | [Register a model][register], [Deploy a model][deploy] |

## Related skills

`rhoai-model-registry`, `rhoai-model-registry-workflows`,
`rhoai-model-deployment`, `rhoai-maas-governance`,
`rhoai-dashboard-customization`, `rhoai-evaluation`.

[dashboard]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/manage_and_govern_model_catalog_sources/index#manage-model-catalog-sources-in-dashboard_manage-govern-model-catalog-sources
[view]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/manage_and_govern_model_catalog_sources/index#view_model_catalog_sources
[enable]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/manage_and_govern_model_catalog_sources/index#enable_or_disable_catalog_sources
[visibility]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/manage_and_govern_model_catalog_sources/index#configure_model_visibility_settings_to_allow_and_disallow_models
[hf]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/manage_and_govern_model_catalog_sources/index#limitations_for_hugging_face_model_sources
[add]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/manage_and_govern_model_catalog_sources/index#add-model-catalog-source_manage-govern-model-catalog-sources
[manage]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/manage_and_govern_model_catalog_sources/index#manage-model-catalog-source_manage-govern-model-catalog-sources
[delete]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/manage_and_govern_model_catalog_sources/index#delete-model-catalog-source_manage-govern-model-catalog-sources
[cm]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/manage_and_govern_model_catalog_sources/index#configuring-model-catalog-sources-in-openshift_manage-govern-model-catalog-sources
[overview]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_the_model_catalog/index#overview-of-model-registries_working-model-catalog
[discover]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_the_model_catalog/index#viewing-models-in-the-catalog_working-model-catalog
[opmetrics]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_the_model_catalog/index#about-model-catalog-operational-metrics_working-model-catalog
[perfview]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_the_model_catalog/index#about-the-model-performance-view_working-model-catalog
[perfdata]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_the_model_catalog/index#viewing-performance-data-for-validated-models_working-model-catalog
[tensor]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_the_model_catalog/index#about-tensor-type-model-variants_working-model-catalog
[tensorfilter]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_the_model_catalog/index#filtering-model-catalog-tensor-type_working-model-catalog
[safety]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_the_model_catalog/index#about-safety-and-security-insights_working-model-catalog
[viewsafety]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_the_model_catalog/index#viewing-safety-and-security-insights_working-model-catalog
[filtersafety]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_the_model_catalog/index#filtering-safety-and-security-evaluation-results_working-model-catalog
[register]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_the_model_catalog/index#registering-a-model-from-the-model-catalog_working-model-catalog
[deploy]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_the_model_catalog/index#deploying-a-model-from-the-model-catalog_working-model-catalog
