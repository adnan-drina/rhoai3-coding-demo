---
name: rhoai-model-registry
metadata:
  author: rhoai3-coding-demo
  version: 5.0.0
  product: rhoai
  skill-group: "RHOAI Platform"
description: >
  Use when changing or debugging the model registry demo-registry: the aiHub
  component that serves it, its ModelRegistry CR, database, route and
  RoleBindings in Stage 030, or the records the Stage 040 and 050 scripts write for models,
  versions, deployments and evaluation results.
---

# Model registry

Repo decisions and pitfalls for the one registry of this repo, `demo-registry`:
the service (Stage 030) and the records in it (Stages 040 and 050). Detailed
records: `gitops/stages/030-private-model-serving/030-private-model-serving/README.md`,
`gitops/stages/040-governed-models-as-a-service/040-local-models/README.md`
and `stages/050-model-evaluation/README.md`.

## When to use

- `stages/030-private-model-serving/validate.sh` reports the registry, its
  database or its authenticated route unhealthy.
- Granting registry access to a group or ServiceAccount, or to pods of another
  namespace.
- A served model is missing from the registry, or its deployment is not linked
  to its record.
- Recording an evaluation result on a model version, adding a checkpoint
  format, or archiving a checkpoint.
- Considering an external database, a second registry, or deleting one.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| The registry and catalogs come from the DSC component `aiHub` (the v3 name of the v2 `modelregistry`), declared `Managed` by Stage 010 with `instancesNamespace: rhoai-model-registries`. The Stage 030 `deploy.sh` checks it; `validate.sh` checks `AIHubReady` and the component `default-aihub` | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/datasciencecluster.yaml`, `stages/030-private-model-serving/validate.sh` | [Enable the component][enable] |
| The registry is a `ModelRegistry` CR in Git (`modelregistry.opendatahub.io/v1beta1`), not a dashboard creation, with `Prune=false,Delete=false` | `model-discovery/registry/modelregistry-demo.yaml` | [Create a model registry][create] |
| Default operator-generated PostgreSQL without TLS: demo only, with no high availability and no backup | same file | [Create a model registry][create] |
| The plain REST route is off; the only route is the kube-rbac-proxy one, which checks the caller's token | same file | [Create a model registry][create] |
| Access by group: `rhods-admins` and `rhoai-developers` are bound to the Role `registry-user-demo-registry`, which the operator creates. The qualification pipeline's ServiceAccount has a third binding | `model-discovery/registry/rolebinding-demo-registry-admins.yaml`, `model-discovery/registry/rolebinding-demo-registry-developers.yaml`, `gitops/stages/050-model-evaluation/050-model-qualification/pipeline-server.yaml` | [Manage permissions][perms] |
| Registry access from pods of another namespace: no NetworkPolicy of the repo's own. On 3.5 the operator's `demo-registry-https-route` admitted only the router and generated namespaces, so `demo-registry-qualification-pipeline` admitted the qualification pipeline; it was removed for RHOAI 3.6, which is expected to admit the pipeline pods itself (live retest open) | `BACKLOG.md`; `docs/TROUBLESHOOTING.md#qualification-validate-or-verdict-step-times-out-calling-the-model-registry` | no product section |
| The namespace `rhoai-model-registries` is owned by Stage 030 and also holds the catalogs | `model-discovery/registry/namespace-rhoai-model-registries.yaml` | [Catalog and registries][overview]; see `rhoai-model-catalog-sources` |
| Records are written by scripts through the registry API with the caller's token, not in the dashboard | `stages/040-governed-models-as-a-service/deploy.sh`, `stages/050-model-evaluation/deploy.sh` | [Register a model][register] |
| One registered model per checkpoint (named after its repository), one version per immutable revision, one artifact with the pinned source URI. The scripts are idempotent and never overwrite a differing artifact | same scripts | [Register a model version][version] |
| Every model the repo serves has a record. Stage 040 registers the local models and links both deployments; prepared format alternates (`components/`) get a record without a link. Stage 050 registers and links the two helper models | same scripts; `gitops/stages/040-governed-models-as-a-service/040-local-models/components/` | [View registered models][view] |
| Labels and properties are declared in Git, keyed by registered model name. A label is a string custom property with an empty value, the form the dashboard shows and searches; labels name a role, a capability or a caveat, and the values in use are the entries of these files. `deploy.sh` makes the labels exactly the declared set; other properties, such as evaluation results, stay | `gitops/stages/040-governed-models-as-a-service/040-local-models/model-registry-metadata.json`, `gitops/stages/050-model-evaluation/050-model-qualification/model-registry-metadata.json` | [Edit model metadata][editmodel] |
| A deployment is linked by `modelregistry.opendatahub.io/*` labels on the serving object. Git sets only the `name` label; `deploy.sh` stamps the id labels and Argo CD ignores them | the model manifests; `ignoreDifferences` in `gitops/applications/040-local-models.yaml` and `gitops/applications/050-model-qualification.yaml` | no product section |
| Which deployments the registry controller records, and who writes the records of llm-d models: `gitops/stages/030-private-model-serving/030-private-model-serving/README.md` ("How", "Registry records of deployments") | `stages/040-governed-models-as-a-service/deploy.sh` | no product section (observed on 3.5) |
| Evaluation evidence is a set of `evalhub.<benchmark>.<field>` custom properties on the model version, because the dashboard renders version properties. `record.sh` writes them for one EvalHub job; the qualification pipeline writes its verdict the same way | `stages/050-model-evaluation/evaluation/record.sh`, `stages/050-model-evaluation/qualification/pipeline.py` | [Edit version metadata][editversion]; see `rhoai-evaluation` |
| The registry's Deploy action is used only in the model lifecycle demo; those deployments are not in Git | `docs/OPERATIONS.md` ("Model lifecycle demo: catalog to self-service") | [Deploy a model version][deploy] |

Paths that start with `model-discovery/` are in `gitops/stages/030-private-model-serving/030-private-model-serving/`.

## Procedure

1. Service: change the manifests, publish, then run
   `./stages/030-private-model-serving/deploy.sh` and `validate.sh`. The
   deploy script refuses a live `demo-registry` whose spec differs from Git,
   or whose database PVC and credential Secret it does not own.
2. Records: `./stages/040-governed-models-as-a-service/deploy.sh` and
   `./stages/050-model-evaluation/deploy.sh` register after their stage is
   ready. `./stages/040-governed-models-as-a-service/validate.sh --readiness`
   checks every declared checkpoint, its labels and each deployment link.
3. Evaluation result: `stages/050-model-evaluation/evaluation/record.sh`
   (usage in the script header; `--dry-run` changes nothing).
4. New access: add a RoleBinding beside the two existing ones; avoid
   `system:authenticated`.
5. Inspect, after the OpenShift safety guard in `AGENTS.md`:

   ```bash
   oc get modelregistries.modelregistry.opendatahub.io demo-registry -n rhoai-model-registries \
     -o jsonpath='{.status.hosts[0]}{" "}{range .status.conditions[*]}{.type}={.status} {end}{"\n"}'
   oc get deploy,pvc,route,role,rolebinding,networkpolicy -n rhoai-model-registries
   oc get llminferenceservice -n internal-models --show-labels
   ```

## Pitfalls

- Role name not verified. The guide spells the generated Role
  `registry-users-<registry name>` ([Manage permissions][perms]); every
  binding in Git names `registry-user-demo-registry`. Git does not create the
  Role, so read it with `oc get role -n rhoai-model-registries` before adding
  a binding or after an upgrade.
- Deleting the registry does not delete its database
  ([Delete a model registry][delete]). The CR and the namespace are
  `Prune=false,Delete=false`, so removing them from Git leaves them too. The
  records live in that database.
- Registration refuses until Stage 040 is reconciled at the tracked revision
  and each active model is Ready. A parked model gets metadata only.
- The `hf://` entries are records, not deployable sources: the registry
  deploys a URI-registered model only from a public OCI repository
  ([Register a model][register]).
- The dashboard's registry Deployments column shows `-` for llm-d models. It
  counts only `InferenceService` objects that carry the `registered-model-id`
  label (odh-dashboard, `packages/model-serving/modelRegistry/DeploymentsColumn.tsx`).
- The registry API accepts metric artifacts and experiment runs, but the
  dashboard (3.5) does not render them. Use version custom properties.
- A model with a deployed version cannot be archived
  ([Archive a model][archive]).
- History of the registry before Stage 030 owned it:
  `docs/OPERATIONS.md#stage-030`.

## Official documentation

| Topic | Section |
|---|---|
| Service | [Catalog and registries][overview], [Enable the component][enable], [Create a model registry][create], [Manage permissions][perms], [Delete a model registry][delete] |
| Records | [Register a model][register], [Register a model version][version], [View registered models][view], [Edit model metadata][editmodel], [Edit version metadata][editversion] |
| Deploy and archive | [Deploy a model version][deploy], [Archive a model][archive] |

## Related skills

`rhoai-model-catalog-sources`, `rhoai-model-deployment`,
`rhoai-distributed-inference-llmd`, `rhoai-evaluation`,
`rhoai-dsci-dsc-configuration`, `rhoai-users-groups-access`.

[overview]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/managing_model_registries/index#overview-of-model-registries_managing-model-registries
[enable]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/managing_model_registries/index#enabling-the-model-registry-component_managing-model-registries
[create]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/managing_model_registries/index#creating-a-model-registry_managing-model-registries
[perms]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/managing_model_registries/index#managing-model-registry-permissions_managing-model-registries
[delete]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/managing_model_registries/index#deleting-a-model-registry_managing-model-registries
[register]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/working_with_model_registries/index#registering-a-model_model-registry
[version]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/working_with_model_registries/index#registering-a-model-version_model-registry
[view]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/working_with_model_registries/index#viewing-registered-models_model-registry
[editmodel]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/working_with_model_registries/index#editing-model-metadata-in-a-model-registry_model-registry
[editversion]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/working_with_model_registries/index#editing-model-version-metadata-in-a-model-registry_model-registry
[deploy]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/working_with_model_registries/index#deploying-a-model-version-from-a-model-registry_model-registry
[archive]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/working_with_model_registries/index#archiving-a-model_model-registry
