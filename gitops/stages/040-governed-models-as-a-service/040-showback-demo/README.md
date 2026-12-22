# Showback demo (`040-showback-demo`)

This optional Application holds the cluster side of the three-team showback demo: team access, three live showback dashboards with their price catalog, and the daily quality scoring of the demo's MLflow request traces. The demo flow, load scripts and dashboard guide are in [showback-demo](../../../../stages/040-governed-models-as-a-service/showback-demo/README.md).

## Why

The demo needs its own team subscriptions, dashboards and prices without changing how ordinary Stage 040 deploys or who owns the models, gateway and monitoring stack. Both private models, Qwen and Marketing's dedicated Mistral, are served and published to MaaS by `040-local-models`. One manual-sync Application keeps all of it together and removable.

## What

| Files | Objects |
|---|---|
| `team-*-subscription.yaml`, `team-*-auth-policy.yaml` | `MaaSSubscription` and `MaaSAuthPolicy` per team in `models-as-a-service`: Engineering → Qwen, GPT-6 Luna, Claude Sonnet 5.5 and Nemotron; Engineering CI (`team-engineering-ci`, overnight) → Qwen and Claude Sonnet 5.5; Marketing → Mistral; Support → Qwen. Each is owned by the team user `showback-<team>` |
| `dedicated/` | Marketing's use-case subscriptions and auth policies (`marketing-content`, `marketing-rag`, `marketing-campaigns`) for Mistral Small 4 119B NVFP4 (`internal-models/mistral-small4-119b`, served by `040-local-models`) |
| (traces) | No object: `generate-load.sh` writes its traces to the MLflow workspace of the MaaS project `models-as-a-service` (owned by `040-maas-platform`), where `rhods-admins` already have `admin`, which aggregates the MLflow operator's edit and view roles. Traces hold prompts and answers; no other group has a role there that reaches MLflow |
| `quality/` | Daily quality scoring of the request traces in `models-as-a-service` and the Gen AI playground's conversations in `demo-sandbox` (a batch job at 17:00 UTC, the end of the working day; a Role in `demo-sandbox` gives `get`, `list` and `update` on MLflow `experiments` to read those traces and write feedback): ServiceAccount `maas-quality-judge`, its own `MaaSSubscription` and `MaaSAuthPolicy` (two judges: Qwen 3.8, 4,000,000 tokens per hour, grades every model but itself; GPT-6 Luna, 3,000,000 tokens per hour, grades Qwen and receives its prompts and answers, billed to Platform at list price; cost centre `ai-platform`), a Role for its key Secret, endpoint ConfigMap and MLflow `experiments` (read traces, write feedback), a Role in `openshift-ingress` to read the MaaS Gateway hostname, read-only Roles for the MaaS model references (`internal-models`, `external-models`, with the ExternalModels for their provider) and the offer catalog (`redhat-ods-monitoring`), so the scorer keeps one MLflow experiment per MaaS model with its offering and provider tags, the Sync hook `provision-maas-quality-judge` that mints the judge key (the Stage 050 key procedure), and the CronJob `maas-quality-scorer` with its script ConfigMap. The `showback-quality-exporter` Deployment in `redhat-ods-monitoring` (ServiceAccount, read-only MLflow `experiments` Role in `models-as-a-service`, script ConfigMap, Service, ServiceMonitor) publishes the verdict counts per model, judge, subscription and result, for the last 7 days as `showback_quality_verdicts` and as the running total `showback_quality_verdicts_total` that the Shared and Dedicated tabs read, refreshed every 6 hours in small, paced pages so the scan does not starve MLflow's health checks. The judge calls the public MaaS hostname through the internal gateway Service; the scorer authenticates to MLflow with `kubernetes-namespaced` |
| `offer-catalog.yaml` | `PrometheusRule` (`monitoring.rhobs/v1`) in `redhat-ods-monitoring` recording the team of every MaaS subscription (Engineering, Support, Marketing, Platform) and, per private model, its offering, sponsor, GPU worker price, demonstrated capacity, and (shared only) on-demand and committed tariffs and per-subscription commitments, plus the `showback_platform_coefficient` on private-model prices, the external list price per million tokens of `gpt-6-luna`, `claude-sonnet-5-5` and `nemotron-3-ultra-550b-a55b` (offer `external`; blended at three input tokens to one output token, because MaaS counts total tokens), and the `showback_usd_per_eur` rate the dashboards use to show the USD prices in euros; it also copies each subscription's hourly MaaS token limit per model, which Stage 040 `validate.sh` compares with the live MaaSSubscriptions |
| `dashboard-offer-*.yaml` | Model-agnostic `PersesDashboard`s **Showback 1 · By team**, **Showback 2 · Shared private** and **Showback 3 · Dedicated private** in `redhat-ods-monitoring`, querying the RHOAI datasource live and joining on the offer catalog. The OpenShift AI Observability page shows every `PersesDashboard` in `redhat-ods-monitoring` whose name starts with `dashboard-` as a tab and orders the tabs by resource name, so the names carry the tab number: `dashboard-offer-1-by-team-admin` to `dashboard-offer-3-dedicated-private-admin` |

The Application owns no shared Namespace, model, Gateway, operator or MaaS `Config`. Qwen and Mistral stay with `040-local-models` and GPU capacity with Stage 020. It changes no MaaS payload-processing configuration.

The dashboards are the generated output of a small, uncommitted generator; edit the YAML directly for small changes. Tokens come from the MaaS counter `authorized_hits_total` (per subscription and model; the user stays out of Prometheus, per-user usage is on the product's Loki-based **Usage** dashboard; a team is the catalog's mapping of the subscription, because the counter does not carry the subscription's cost centre), running time from the presence of vLLM metrics, prices and offer membership from the catalog, external spend from the same token counter times the catalog's external list price. Onboarding a private model to an offering is a catalog entry, not a dashboard change.

## How

[040-showback-demo](../../../applications/040-showback-demo.yaml) uses the `rhoai-demo` project and the `openshift-gitops` destination, with `demo.rhoai.io/optional: 'true'`, a `deploy-script` annotation, no `deploy-order`, no automated sync and no `ignoreDifferences`. Deploy and validate only through the stage entrypoints:

```bash
./stages/040-governed-models-as-a-service/deploy.sh --component 040-showback-demo
./stages/040-governed-models-as-a-service/validate.sh --component 040-showback-demo
```

Mistral needs a second RTX PRO 6000 node, from scaling an RTX PRO 6000 MachineSet of `020-gpu-machinesets`; its replicas belong to `040-local-models`.

## Validation

Offline:

```bash
kustomize build gitops/stages/040-governed-models-as-a-service/040-showback-demo
./stages/040-governed-models-as-a-service/showback-demo/validate.sh
scripts/stage-apps.sh check-static 040
scripts/validate-stage-flow.sh
```

Live, `validate.sh --component 040-showback-demo` checks the Application's revision, sync and health, every owned object and its workload readiness, and that the catalog's hourly limits match the live MaaSSubscriptions. Offline, `showback-demo/validate.sh` also checks that the catalog has an external list price for every model in `showback-demo/provider-pricing.json`. Broad Stage 040 validation prints `SKIP 040-showback-demo (not activated)` while the Application is absent. Running `showback-demo/generate-load.sh` and watching the dashboards is the functional check.

Rollback is a revert of this component's source. Revoke team keys through MaaS and leave shared model, gateway and monitoring resources with their owners.

## Alignment with official guidance

| Topic | Repository choice | Status |
|---|---|---|
| MaaS identity and quotas [1] | One user-owned subscription and matching authorization policy per team; users mint their own keys | Engineering and Support keys verified; Marketing, Engineering CI and the external models for Engineering take effect at the next deployment |
| Usage and pricing [1] | MaaS usage counters (`authorized_hits_total`) per subscription and model for every model; external tokens priced at the provider list price from the offer catalog | Counters verified for private models on RHOAI 3.5; external models on the RHOAI 3.6 Praxis dataplane not yet checked live (`BACKLOG.md`). List prices are estimates, not invoices |
| Model serving [2] | Mistral Small 4 NVFP4 on one RTX PRO 6000 through llm-d, served by `040-local-models` | Running on this cluster since 2026-10-27; qualification pending (`BACKLOG.md`) |
| Observability [3] | `PersesDashboard`s on the RHOAI datasource, shown on the OpenShift AI Observability page | Queries verified against the live datasource |
| Quality scoring [5] | Not documented for OpenShift AI 3.5: MLflow online judges need the MLflow AI Gateway and server job execution, which the product ships disabled | A CronJob runs MLflow judges (`make_judge`) with the SDK and logs feedback on the traces; upstream MLflow behaviour, verified on MLflow 3.14 |
| Request traces [5] | The MaaS project as the MLflow workspace for the traces; authentication with the caller's OpenShift token; access through RBAC on `mlflow.kubeflow.org` | Traces written with OTLP/HTTP to MLflow `/v1/traces`, which is upstream MLflow (3.6+), not described in the Red Hat MLflow book; verified on MLflow 3.14 |
| GitOps [4] | One optional manual-sync Application with immutable revisions; shared fields keep their owners | Deployed and validated through the stage entrypoints |

## References

1. [OpenShift AI 3.6: Control model access within a cluster with MaaS](https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/configure-header_rhoai_3_configure_and_manage_maas)
2. [OpenShift AI 3.6: Deploy models by using Distributed Inference with llm-d](https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/deploy-deploying_models_using_distributed_inference)
3. [OpenShift AI 3.6: Observe platform and model metrics, observability dashboards](https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/observe-observability_dashboards#observability-dashboards_observability-dashboards)
4. [Red Hat OpenShift GitOps 1.23 documentation](https://docs.redhat.com/en/documentation/red_hat_openshift_gitops/1.23)
5. [OpenShift AI 3.6: Track machine learning experiments with MLflow](https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-experiment_tracking_with_mlflow); upstream [MLflow OpenTelemetry ingestion](https://mlflow.org/docs/latest/genai/tracing/opentelemetry/ingest/)
