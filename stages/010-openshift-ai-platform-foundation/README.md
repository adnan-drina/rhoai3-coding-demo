# Stage 010: OpenShift AI Platform Foundation

## Why This Matters

Enterprise AI has moved past experimentation. Business leaders are asking how to scale it safely, control costs, and protect sensitive data. Autonomous agents, model serving, pipelines, and evaluation workflows all require a stable, governed infrastructure beneath them. Without that foundation, AI projects stall at the proof-of-concept stage.

This stage builds the durable, GitOps-managed demo base that every subsequent demo stage depends on. It proves that a platform team can deliver a private AI platform on OpenShift — with S3-compatible object storage, identity and observability — before a single model is deployed. The infrastructure-first lesson: you cannot bypass the boring work of standardization if you want to reach the exciting work of AI innovation.

Red Hat OpenShift AI 3.6 delivers this as a metal-to-agent platform that runs consistently across bare-metal, private cloud, managed Kubernetes, and edge footprints. Open models such as Llama, Qwen, Granite, and DeepSeek run locally with predictable costs. The same platform integrates governed access to proprietary endpoints when required. Object storage is the connective tissue — model artifacts, pipeline data, and evaluation evidence all flow through S3-compatible storage provided natively by OpenShift Data Foundation.

The AI Coding Sandbox provides two S3 connections: **Models** stores model artifacts, and **Workbench** supports shared object exchange between workbenches. Workbench object storage complements the persistent workspace filesystem; workspace PVCs continue to hold files that need POSIX filesystem access.

The OpenShift console integrates Perses dashboards through the native monitoring plugin. In **Observe → Dashboards (Perses)**, select the AI monitoring project to explore the available platform and model-serving dashboards. Access follows the user's project permissions; model-specific measurements appear after models and traffic are introduced.

## Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│  OpenShift Container Platform 5.0 (AWS)                         │
│                                                                 │
│  ┌───────────────────────────────────────────────────────────┐  │
│  │  OpenShift GitOps (openshift-gitops)                      │  │
│  │  Argo CD · AppProject: rhoai-demo · tracking: annotation  │  │
│  └───────────────────┬───────────────────────────────────────┘  │
│                      │ reconciles                               │
│         ┌────────────┴────────────┐                            │
│         ▼                         ▼                            │
│  ┌─────────────────┐   ┌──────────────────────────────────┐   │
│  │  ODF MCG        │   │  Red Hat OpenShift AI 3.6        │   │
│  │  (openshift-    │   │  (redhat-ods-operator)           │   │
│  │   storage)      │   │                                  │   │
│  │  NooBaa/S3 ─────┼──▶│  DSCI · DSC (v2)                 │   │
│  │  OBC storage    │   │  Dashboard · Workbenches         │   │
│  │  class          │   │                                  │   │
│  │       │         │   │  (redhat-ods-applications)       │   │
│  └───────┼─────────┘   └──────────────────────────────────┘   │
│          │ OBC                          ▲                      │
│          ▼                              │ Contributor          │
│  ┌──────────────────────────────────────┴────────────────┐    │
│  │  demo-sandbox (data science project)                  │    │
│  │  S3 connections: Models, Workbench  ·  ai-developer   │    │
│  └───────────────────────────────────────────────────────┘    │
│  Auth: existing identity provider and explicit demo groups  │
└─────────────────────────────────────────────────────────────────┘
```

## Demo

### OpenShift AI Dashboard

The platform control plane with the AI Coding Sandbox project (resource name `demo-sandbox`), AI Hub, Observe and Monitor, and Settings navigation.

![RHOAI Dashboard](images/01-rhoai-dashboard-projects.png)

### Serving Runtimes

Serving runtimes configuration ready for custom runtime definitions in later stages.

![Serving Runtimes](images/03-serving-runtimes.png)

### Hardware Profiles

CPU Default, NVIDIA L40S (48 GB) - Demo Team and NVIDIA RTX PRO 6000 Blackwell (96 GB) profiles. These are deployed by Stage 020 and visible here once that stage is applied.

![Hardware Profiles](images/04-hardware-profiles.png)

### DataScienceCluster

The `default-dsc` DataScienceCluster resource showing Ready status.

![DataScienceCluster](images/05-datasciencecluster.png)

### OpenShift Groups

Demo groups (`rhods-admins`, `rhoai-developers`) establishing the identity base for RBAC.

![OpenShift Groups](images/06-openshift-groups.png)

## What This Stage Adds

A durable demo AI platform foundation that all subsequent stages build on.

- **OpenShift GitOps** — Argo CD (channel `gitops-1.23`) with AppProject `rhoai-demo` and annotation-based resource tracking, reconciling all platform resources from Git; `gitops-plugin` console plugin enabled for Argo CD visibility in the OpenShift web console. The full console plugin list (`consoles.operator.openshift.io/cluster` `spec.plugins`) is declared in `gitops/stages/010-openshift-ai-platform-foundation/010-console-observability/console-plugins.yaml` and kept by Argo CD self-heal; add plugins there
- **OpenShift Data Foundation MCG** — standalone Multicloud Object Gateway (NooBaa) providing S3-compatible object storage via `ObjectBucketClaim`; its database volume uses the cluster default StorageClass
- **Red Hat OpenShift AI 3.6** — operator on `stable-3.6`; Dashboard and Workbenches; model serving and MaaS are added by later stages
- **Observability stack** — Cluster Observability Operator, Red Hat build of OpenTelemetry and Tempo through native RHOAI monitoring; metrics dashboards and PV-backed tracing; the Loki Operator and an ODF bucket for the MaaS usage logs behind the Usage and My Usage dashboards (Stage 040)
- **Dashboard capabilities** — native metrics dashboards; AutoRAG and AutoML are disabled
- **Platform access** — existing provider identities mapped to explicit `rhods-admins` and `rhoai-developers` groups; administrators and developers receive separate project permissions
- **Demo storage** — native NooBaa local object storage and separate persistent PostgreSQL databases; finite capacity and single-instance databases suit the workshop rather than an HA production deployment
- **MLflow tracking** — the shared OpenShift AI MLflow server (`010-mlflow`) with its PostgreSQL database, an ODF artifact bucket and the curated prompt workspace; each project is its own MLflow workspace, used by GenAI Studio tracing, evaluation, pipelines and agents
- **S3 connections** — two project-scoped `ObjectBucketClaim` buckets exposed as the **Models** and **Workbench** connections (`010-sandbox-storage`) using the dashboard's pre-installed S3 connection type

## What To Notice And Why It Matters

- **GitOps from day one** — every resource is in Git and reconciled by Argo CD, so the platform is reproducible and auditable
- **The whole platform in one declaration** — the DataScienceCluster and the dashboard configuration list every component and flag the demo uses, in their final state; no later stage patches them, and each later stage checks that what it needs is declared
- **Ready follows the prerequisites** — a component whose operator a later stage installs (Kueue in 020; Connectivity Link, Service Mesh and Leader Worker Set in 040) reports Ready once that stage has run, so this stage checks its own components (Dashboard, Workbenches, MLflow) and Stage 040 checks the whole DataScienceCluster
- **MCG-only ODF** — no Ceph OSDs; full block/file storage is deferred until a stage explicitly needs it
- **Observability-first** — the observability operators and RHOAI are applied together; Argo CD retries the observability settings until the operators are installed, so the dashboard menu is backed by real services
- **Identity separation** — `rhods-admins` is the operator-owned admin group referenced in the RHOAI auth CR; `rhoai-developers` is a project-level contributor group; both are distinct roles with distinct access

## How Red Hat And Open Source Make It Work

OpenShift GitOps provides declarative reconciliation through Argo CD. OpenShift Data Foundation delivers S3-compatible object storage through the Multicloud Object Gateway (NooBaa). Red Hat OpenShift AI installs the control plane — Dashboard and Workbenches — with a single operator. The Cluster Observability Operator, OpenTelemetry Operator, and Tempo Operator provide the metrics and tracing stack that the RHOAI observability dashboard consumes. OpenShift identity providers and RBAC give platform teams fine-grained control over who can access which AI resources.

## Trust Boundaries

| Boundary | Control |
|----------|---------|
| Cluster admin vs AI admin | `kubeadmin` is the recovery path; `ai-admin` gets RHOAI dashboard admin via `rhods-admins` and namespace admin on `demo-sandbox` only |
| Admin vs developer | `ai-developer` has edit (not admin) on `demo-sandbox`; no cluster-scoped privileges |
| Object storage | Per-namespace OBC; credentials are generated and never committed to Git |
| Secrets posture | Identity credentials and S3 connection secrets remain outside Git |
| Observability | Native RHOAI metrics dashboards and tracing; verify authorized user access |

## Red Hat Products Used

| Product | Version/Channel |
|---------|-----------------|
| Red Hat OpenShift Container Platform | 5.0 |
| Red Hat OpenShift AI Self-Managed | stable-3.6 |
| Red Hat OpenShift Data Foundation | stable-5.0 (MCG-only) |
| Red Hat OpenShift GitOps | gitops-1.23 |
| Cluster Observability Operator | stable (reviewed CSV v1.5.3) |
| Red Hat build of OpenTelemetry | stable |
| Red Hat OpenShift distributed tracing platform (Tempo) | stable |
| Loki Operator (Red Hat OpenShift Logging) | stable-6.7 |

## Open Source Projects To Know

| Project | Role |
|---------|------|
| Argo CD | GitOps reconciliation engine |
| NooBaa | S3-compatible object gateway (MCG) |
| Open Data Hub | Upstream for RHOAI operator and dashboard |
| Perses | Observability dashboard (COO operand) |
| OpenTelemetry | Distributed tracing and telemetry |
| Grafana Tempo | Trace storage backend |
| Grafana Loki | MaaS usage-log storage |

## Deploy And Validate

**Prerequisite:** the demo environment provides Red Hat build of Keycloak (`keycloak/keycloak`, realm `sso`) and configures it as the OpenShift login provider `rhbk`. GitOps does not own it; `validate.sh` checks that it is Ready and in use.

```bash
# Bootstrap GitOps, deploy the stage and assign the demo group membership
./stages/010-openshift-ai-platform-foundation/deploy.sh

# Validate (persona sessions expire: refresh them with personas/login.sh)
./stages/010-openshift-ai-platform-foundation/validate.sh
./stages/010-openshift-ai-platform-foundation/personas/login.sh
```

Persona sign-in is a task script, described in [`personas/README.md`](personas/README.md).

The deploy script bootstraps OpenShift GitOps, then applies five component Argo CD Applications that reconcile the Stage 010 resources: `010-rhoai-operator`, `010-odf`, `010-observability-operators`, `010-rhoai-platform` and `010-access`. It then deploys the separate `010-sandbox-storage`, `010-console-observability` and `010-mlflow` Applications (each alone with `deploy.sh --component NAME`, checked with `validate.sh --component NAME`) creates `RHOAI_ADMIN_USER` and `RHOAI_DEVELOPER_USER` in the Keycloak realm `sso` when an account is missing (a fresh environment ships only `admin`; the passwords come from `AI_ADMIN_PASSWORD` and `AI_DEVELOPER_PASSWORD` in `.env`, and existing accounts are never changed), and adds both to their demo groups (`rhods-admins` is operator-owned, so membership stays out of Git). Sign each persona in once with `personas/login.sh` before Stage 070, which links their OpenShift identities.

## References

| Source | Role |
|--------|------|
| [RHOAI 3.6 installation and deployment](https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/install-installing_and_deploying_openshift_ai) | Operator, DSCI, DSC CR fields |
| [ODF 5.0 on AWS](https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/5.0/html-single/deploying_openshift_data_foundation_using_amazon_web_services/index) | MCG standalone deployment |
| [RHOAI 3.6 Manage platform observability](https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/observe-manage_platform_observability) | Observability stack prerequisites and dashboard flag |
| [OpenShift GitOps 1.23 installation](https://docs.redhat.com/en/documentation/red_hat_openshift_gitops/1.23/install-installing_openshift_gitops) | OpenShift GitOps operator |
| [OCP 5.0 Monitoring stack components](https://docs.redhat.com/en/documentation/openshift_container_platform/5.0/observe-observability_monitoring_stack) | OpenShift observability component boundary |
| [Red Hat build of OpenTelemetry 3.11](https://docs.redhat.com/en/documentation/red_hat_build_of_opentelemetry/3.11) | OpenTelemetry Operator |
| [Red Hat OpenShift distributed tracing platform 3.11](https://docs.redhat.com/en/documentation/red_hat_openshift_distributed_tracing_platform/3.11) | Tempo Operator |
| [RHOAI 3.6 Loki-based MaaS showback](https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/configure-maas_observability#configure-loki-pipeline-maas) | MaaS usage-logs pipeline (`spec.monitoring.usageLogs`) |
| [Red Hat OpenShift Logging 6.7: install the Loki Operator](https://docs.redhat.com/en/documentation/red_hat_openshift_logging/6.7/install-install_the_loki_operator) | Loki Operator |

## Next Stage

[Stage 020: GPU Infrastructure for Private AI](../020-gpu-infrastructure-private-ai/) provisions GPU worker capacity, installs the NVIDIA runtime stack, and creates quota-controlled queues so the platform can serve AI models on governed accelerators.

Operator installation uses native Automatic approval on the selected channels. Historical CSVs shown here are qualified baselines, not immutable future installation pins. See [Fresh operator deployment](../../docs/OPERATIONS.md#fresh-operator-deployment) for compatible-version checks, rolling-channel limits and the standard cluster-credential prerequisite.
