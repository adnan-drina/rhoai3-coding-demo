---
name: rhoai-maas-governance
metadata:
  author: rhoai3-coding-demo
  version: 6.0.0
  product: rhoai
  skill-group: "RHOAI Platform"
description: >
  Use when changing or debugging Stage 040 Models-as-a-Service: the tenant settings
  (API translation, telemetry), the MaaS database Secret, the Gateway listeners and
  Authorino TLS, MaaSModelRef publication, external models, subscriptions and auth
  policies, API keys, or a gateway 401, 403 or 429.
---

# Models-as-a-Service governance

Repo decisions and pitfalls for MaaS. Each component under
`gitops/stages/040-governed-models-as-a-service/` has a README with its objects and reasons; start
with `040-maas-platform/README.md`. Lessons that no manifest holds are in
`references/working-configuration.md`: read it before changing the database Secret, the tenant
settings, or an operator minimum.

## When to use

- A Stage 040 MaaS component (`040-maas-*`, `040-gateway-governance`, `040-local-models`,
  `040-external-models`, `040-model-access`) changes or fails validation.
- A user, workspace, evaluation or agent gets 401, 403, 404 or 429 from the MaaS hostname.
- Someone adds a model, a consumer, a token budget or a Gateway listener.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| MaaS is enabled in the DSC and dashboard configuration that Stage 010 declares (`aigateway` and `modelsAsAService` `Managed`, `ogx` `Managed`, the MaaS and Gen AI Studio flags `true`); the Stage 040 `deploy.sh` stops unless the live values match. No hook Job enables or patches MaaS. The deprecated `kserve.modelsAsService` is not used | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/datasciencecluster.yaml`, `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/odhdashboardconfig.yaml` | [MaaS configuration][config], [Dashboard configuration][dash] |
| The tenant settings are declared as server-side-applied fragments of controller-owned objects: `MaasTenantConfig` `default-tenant` gets `apiTranslation.enabled: true` and `spec.telemetry` with `captureUser: true` (product default `false`) for per-user showback; `Config` `default` gets `usageMetricsDashboard: true`, the product usage dashboard. The tenant carries no payload-processing annotation, so it runs on Praxis, the RHOAI 3.6 default | `040-maas-platform/tenant-config.yaml`; `040-maas-platform/README.md` ("How") | [Enable telemetry][telemetry], [Observability dashboard][maas-dashboard] |
| PostgreSQL runs in the cluster in a namespace of its own. The Secret `maas-db-config` is created by script, not in Git | `040-maas-database/`, `stages/040-governed-models-as-a-service/deploy.sh` | [Database secret][db] |
| One Gateway `maas-default-gateway` with a shared API listener, one listener per local model and one for promoted models. Git holds placeholder hostnames; `deploy.sh` patches the real ones by listener index | `040-gateway-governance/gateway/gateway.yaml`, `stages/040-governed-models-as-a-service/deploy.sh` | [Gateway requirements][gw], [Configure TLS][tls] |
| Authorino TLS is declared on the Authorino CR (TLS listener and CA mount), instead of `oc set env`. The serving-cert annotation is a server-side-applied fragment of the operator-owned Service | `040-gateway-governance/governance/authorino.yaml`, `040-gateway-governance/governance/authorino-service-tls.yaml` | [Configure TLS][tls] |
| A local model is published by a `MaaSModelRef` in the model's namespace, next to its `LLMInferenceService` | `040-local-models/qwen38-27b-maas-modelref.yaml`, `040-local-models/mistral-small4-119b-maas-modelref.yaml` | [Deploy models with MaaS][deploy] |
| One registration, two network paths: in-cluster clients reach the same Gateway through the Service `maas-gateway-internal` and keep the public hostname (workspace `hostAlias`), so keys, limits and metering are the same on both paths | `040-gateway-governance/gateway/service-maas-gateway-internal.yaml` | [Deploy models with MaaS][deploy], [Select Gateway using YAML][gwyaml] |
| Clients call every external model with OpenAI Chat Completions, the format subscription token limits meter. GPT-6 Luna and Nemotron are `apiFormat: openai-chat`; Claude is `messages` (Anthropic's native API), which Praxis translates because the tenant enables `apiTranslation`. A provider with an OpenAI-compatible API is registered as provider `openai` | `040-external-models/`, `040-maas-platform/tenant-config.yaml` | [External models][ext], [apiFormat values][apiformat] |
| Provider keys are Secrets that `deploy.sh` creates from `.env` with the label `inference.llm-d.ai/ipp-managed`; never in Git | `stages/040-governed-models-as-a-service/deploy.sh` | [External models][ext] |
| One `MaaSSubscription` and `MaaSAuthPolicy` pair per consumer, owned by users or ServiceAccounts, not groups. Models, limits, windows and priorities are the manifests; personal priorities sit above the service ones | `040-model-access/`; other pairs in `040-showback-demo/`, `gitops/stages/060-agent-runtime-and-agentops/060-openshell-runtime/`, `gitops/stages/070-advanced-app-platform/070-mta/` | [Subscriptions][subs], [Priority levels][prio], [Authorization policies][authz] |
| Default MaaS tenant only (external models require it) | `040-external-models/README.md` | [Multi-tenancy][tenancy] |
| API keys keep the product default lifetime and are minted at runtime by their owners; none is in Git | not in Git | [Manage API keys][keys], [Expiration limit][keyexp] |
| Usage export is the dashboard Usage page; the repo adds a raw export script. The optional showback demo adds its own dashboards | `stages/040-governed-models-as-a-service/showback/export-usage.sh`, `040-showback-demo/` | [Export usage data][export] |

Paths without a leading `gitops/` or `stages/` are in `gitops/stages/040-governed-models-as-a-service/`.

## Procedure

1. Change the component that owns the object (README "What" tables). Access changes go only into
   `040-model-access/`; a model change only into `040-local-models/` or `040-external-models/`.
2. Deploy and validate, after the OpenShift safety guard in `AGENTS.md`:

   ```bash
   ./stages/040-governed-models-as-a-service/deploy.sh
   ./stages/040-governed-models-as-a-service/validate.sh --readiness
   ./stages/040-governed-models-as-a-service/validate.sh --functional
   ./stages/040-governed-models-as-a-service/validate.sh --quota
   ```

   Readiness does not prove inference or quota. `--functional` mints a temporary key as a
   persona, sends bounded requests and revokes the key; `--quota` proves a 429 with the
   `quota-probe` subscription. The script header lists the inputs (persona kubeconfig, one model,
   one completion).
3. Inspect:

   ```bash
   oc get maasmodelref -A
   oc get maassubscription,maasauthpolicy -n models-as-a-service
   oc get externalprovider,externalmodel -n external-models
   oc get maastenantconfigs default-tenant -n models-as-a-service -o jsonpath='{.spec.apiTranslation}{" "}{.spec.telemetry}{"\n"}'
   oc get configs.maas.opendatahub.io default -o jsonpath='{.spec.usageMetricsDashboard}{"\n"}'
   ```

4. A new listener: add it at the end of `gateway.yaml`, then extend the hostname list in
   `deploy.sh` and the listener checks in `validate.sh`.
5. A new upstream namespace needs its name in the listener's `allowedRoutes` and an allow rule
   in the AdminNetworkPolicy `maas-gateway-boundary` (`040-gateway-governance/README.md`).

## Pitfalls

- A subscription without a matching `MaaSAuthPolicy` returns 403 even with quota
  ([Authorization policies][authz]).
- A `router.gateway.refs` entry to a Gateway other than the MaaS Gateway bypasses MaaS: no keys,
  no quotas, no metering, only llm-d authentication ([Select Gateway using YAML][gwyaml]).
- A Gateway ref without `sectionName` attaches the model to every listener that admits its
  namespace; see `rhoai-distributed-inference-llmd`.
- `deploy.sh` patches listener hostnames by position; adding, reordering or removing a listener:
  `gitops/stages/040-governed-models-as-a-service/040-gateway-governance/README.md` ("How", "Cluster-specific hostnames").
- Priority selects the subscription only when a key is created without naming one: the key takes
  the highest-priority subscription its owner matches ([Priority levels][prio]). That is why
  personal priorities are the highest.
- The guide (3.5) links a "Publish a model using YAML" section that is not published. The YAML is
  `spec.modelRef` with `kind` and `name`, in the model's namespace, as the `*-maas-modelref.yaml`
  files show.
- `ExternalModel` names and `targetModel`:
  `gitops/stages/040-governed-models-as-a-service/040-external-models/README.md` ("How", "Names").
- `ExternalProvider` and `ExternalModel` are in the API group `inference.opendatahub.io`, the
  MaaS kinds in `maas.opendatahub.io`. Check a field with `oc explain`.
- Do not author the deprecated `Tenant` ([Multi-tenancy][tenancy]). Declare only the changed
  fields of `MaasTenantConfig` and `Config`; the controller owns the rest.
- On Praxis an Anthropic model returns HTTP 400 for `response_format`, `frequency_penalty`,
  `presence_penalty` and `logprobs`; Claude clients must not send them (`BACKLOG.md`).
- An OpenShift token is not the inference credential: clients send a MaaS API key, and every
  service consumer has its own key-minting ServiceAccount.
- Symptoms: a response held open
  (`docs/TROUBLESHOOTING.md#maas-gateway-holds-a-response-open-until-the-client-times-out`), 429
  (`docs/TROUBLESHOOTING.md#maas-gateway-returns-429`), an empty MaaS tab
  (`docs/TROUBLESHOOTING.md#maas-tab-shows-no-models`).

## Official documentation

| Topic | Section |
|---|---|
| Prerequisites, Gateway, TLS, database | [Prerequisites][prereq], [Gateway requirements][gw], [Configure TLS][tls], [Database secret][db] |
| Enablement and dashboard | [MaaS configuration][config], [Dashboard configuration][dash] |
| Models | [Deploy models with MaaS][deploy], [Select Gateway using YAML][gwyaml], [External models][ext], [apiFormat values][apiformat] |
| Access | [Subscriptions][subs], [Priority levels][prio], [Authorization policies][authz], [Manage API keys][keys], [Expiration limit][keyexp], [Multi-tenancy][tenancy] |
| Usage | [Enable telemetry][telemetry], [Observability dashboard][maas-dashboard], [Export usage data][export] |
| Troubleshooting | [Administration][admints], [User access][userts] |

## Related skills

`rhoai-distributed-inference-llmd`, `rhoai-model-registry`, `rhcl-configure`,
`rhcl-install`, `rhoai-gen-ai-playground`, `ocp-ingress-gateway-routes`,
`ocp-devspaces-user-guide`, `rhoai-troubleshoot`.

[prereq]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/govern_llm_access_with_models-as-a-service/index#maas-prerequisites_maas-deploy
[gw]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/govern_llm_access_with_models-as-a-service/index#maas-gateway-requirements_maas-deploy
[tls]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/govern_llm_access_with_models-as-a-service/index#configure-tls-for-maas_maas-deploy
[db]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/govern_llm_access_with_models-as-a-service/index#configure-postgresql-secret-for-maas_maas-deploy
[config]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/govern_llm_access_with_models-as-a-service/index#maas-configuration_maas-deploy
[dash]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/govern_llm_access_with_models-as-a-service/index#maas-dashboard-configuration_maas-deploy
[deploy]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/govern_llm_access_with_models-as-a-service/index#deploy-models-using-dashboard-wizard_maas-deploy
[gwyaml]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploy_models_using_distributed_inference_with_llm-d/index#select-gateway-yaml_gateway-discovery
[subs]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/govern_llm_access_with_models-as-a-service/index#maas-subscriptions_maas-deploy
[prio]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/govern_llm_access_with_models-as-a-service/index#priority_levels
[authz]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/govern_llm_access_with_models-as-a-service/index#maas-authorization-policies_maas-deploy
[keys]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/govern_llm_access_with_models-as-a-service/index#managing-admin-api-keys_maas-deploy
[keyexp]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/govern_llm_access_with_models-as-a-service/index#configure-api-key-expiration-limit_maas-deploy
[telemetry]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/govern_llm_access_with_models-as-a-service/index#enable-maas-telemetry_maas-deploy
[maas-dashboard]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/govern_llm_access_with_models-as-a-service/index#view-maas-observability-dashboard_maas-deploy
[export]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/govern_llm_access_with_models-as-a-service/index#export-maas-usage-data_maas-deploy
[tenancy]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/govern_llm_access_with_models-as-a-service/index#managing-maas-multi-tenancy
[ext]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/govern_llm_access_with_models-as-a-service/index#configuring-maas-external-models_maas-deploy
[apiformat]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/govern_llm_access_with_models-as-a-service/index#apiformat_field_values
[admints]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/govern_llm_access_with_models-as-a-service/index#maas-administration-troubleshooting_maas-deploy
[userts]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/govern_llm_access_with_models-as-a-service/index#maas-user-access-troubleshooting_maas-user
