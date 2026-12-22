# Trusted Enterprise AI Development Platform

Every enterprise adopting AI-assisted development must answer three foundational questions — and each one maps to a platform capability that Red Hat delivers.

## Where Do We Run It?

**Red Hat Hybrid Cloud Platform.** Before AI models can serve developers, they need infrastructure that runs consistently everywhere: on-premises, at the edge, across multiple clouds. Red Hat OpenShift is an open, unified platform designed to build, manage, and scale applications — containers, virtual machines, and AI models — from a single control plane. It provides the enterprise Kubernetes foundation: identity, RBAC, networking, routing, scheduling, storage integration, monitoring, and GitOps patterns that make platform state reproducible and auditable.

The hybrid cloud platform is the first answer because it removes the location constraint. Organizations choose where workloads run based on data sovereignty, latency, cost, and regulation — not based on infrastructure limitations.

## How Do We Serve And Govern AI?

**Red Hat Private AI Platform.** Running AI models is not enough. Enterprises need to retain data sovereignty, control costs, enforce access policy, and operate at scale — without scattering credentials and endpoints across teams. Red Hat OpenShift AI is an enterprise-grade MLOps and GenAIOps platform that builds, tunes, and deploys AI models securely on-premises or across a hybrid cloud. It offers flexibility and consistency to build, deploy, and manage AI at scale across any hardware, addressing data constraints, privacy, security, and cost control.

Centered around open-source LLMs and AI agents, it lets companies serve private models inside the platform boundary while governing approved external models through a centralized Models-as-a-Service layer — one access point where platform teams control identity, API keys, subscriptions, rate limits, token limits, quotas, telemetry, and model lifecycle.

## How Do Developers Consume It?

**Red Hat Enterprise Application Platform.** An application platform is an integrated set of tools and services for developing, testing, deploying, and managing software through its entire lifecycle — not just one phase. It comprises everything developers need to build and run both applications and AI: infrastructure management for scalability, CI/CD pipelines with quality gates, monitoring, service mesh, APIs, GitOps, runtimes, security tooling, and developer portals that provide self-service access to all of it.

Red Hat delivers this through the Advanced Developer Suite: Developer Hub for golden-path templates and software catalog, OpenShift Dev Spaces for managed cloud workspaces, OpenShift Pipelines for trusted delivery with provenance, and Migration Toolkit for Applications for modernization workflows. Every developer tool in this demo — from IDE assistants to autonomous migration agents — enters through the portal and exits through the pipeline. *Self-service in, trusted delivery out.*

## The Demo: An AI Development Maturity Ladder

With the three platform pillars in place, this workshop demonstrates a progressive developer journey. Developers do not arrive at autonomous AI workflows in one step — and tooling that skips the journey gets rejected or misused. The demo structures the developer experience as an **AI development maturity ladder**, with familiar tools at each rung, every one consuming models through the same governed platform:

| Rung | Developer experience | Tooling |
|------|----------------------|---------|
| **Assisted** (110) | First one-shot prompts in the IDE — and their limits | Dev Spaces + Kilo Code via MaaS |
| **Agentic** (120) | Enterprise standards as reusable skills and specs that agents follow and improve | OpenCode + AGENTS.md + skills |
| **Autonomous** (130) | Harness-governed legacy migration with human review gates | MTA + OpenCode |

Each rung deliberately exposes its own limits to motivate the next: one-shot prompting fails on project standards, which motivates skills and specs; skill-guided agents motivate autonomous multi-agent workflows — and every step lands on the same platform rails.

The workshop does not claim regulatory compliance. It shows controls and boundaries that help architects design AI-enabled development platforms for privacy-sensitive, sovereignty-sensitive, and regulated environments.

## Architecture

```
┌─────────────────────────────────────────────────────────────────────────────┐
│  ENTERPRISE APPLICATION PLATFORM                                            │
│                                                                             │
│  Developer Hub · Dev Spaces · CI/CD Pipelines · Migration Toolkit           │
│  Golden-path templates · Quality gates · Software catalog · TechDocs        │
├─────────────────────────────────────────────────────────────────────────────┤
│  PRIVATE AI PLATFORM                                                        │
│                                                                             │
│  OpenShift AI · Model Serving (vLLM) · Model Registry · GenAI Studio        │
│  Models-as-a-Service · GPU Scheduling (Kueue) · Model Observability         │
│  AI Gateway · Usage Metrics · Token limits · API keys · Telemetry           │
├─────────────────────────────────────────────────────────────────────────────┤
│  HYBRID CLOUD PLATFORM                                                      │
│                                                                             │
│  Red Hat OpenShift · Kubernetes · Identity & RBAC · Networking & Routing    │
│  Storage (ODF) · Monitoring · GitOps (Argo CD) · GPU Infrastructure         │
│  Scheduling · Certificate Management · Node Management                      │
└─────────────────────────────────────────────────────────────────────────────┘
```

The three layers work together as a single governed stack. Developers interact with the top layer — portals, workspaces, and AI coding assistants. Their prompts and code flow through the middle layer where models are served, access is governed, and usage is metered. Everything runs on the bottom layer where infrastructure, identity, networking, and state are managed consistently across hybrid cloud environments.

The central design choice: developers and their tools never connect directly to scattered model endpoints. They connect through Models-as-a-Service, where platform teams publish approved model choices and enforce access policy — one governed gateway for every AI consumer.

## What The Demo Shows

The demo follows an eleven-stage flow organized in two parts.

**Part 1: Building the platform (GitOps-driven)**

Stages 010–070 construct the three platform layers declaratively — platform resources reconciled from Git by Argo CD. Stage 060 has a deployed runtime foundation; full AgentOps acceptance remains pending.

| Stage | Intent |
|-------|--------|
| [010 - OpenShift AI Platform Foundation](stages/010-openshift-ai-platform-foundation/README.md) | Establish the AI control plane: operator, dashboard, identity, and observability |
| [020 - GPU Infrastructure for Private AI](stages/020-gpu-infrastructure-private-ai/README.md) | Create GPU nodes from MachineSets in Git, enable them and add quota-controlled scheduling for model workloads |
| [030 - Private Model Serving](stages/030-private-model-serving/README.md) | Prepare native KServe, Model Registry, Model Catalog and Agent Catalog discovery for governed model deployments |
| [040 - Governed Models-as-a-Service](stages/040-governed-models-as-a-service/README.md) | Expose private and external models through a governed MaaS gateway with API keys, rate limits, and telemetry |
| [050 - Model Evaluation](stages/050-model-evaluation/README.md) | Evaluate model behavior through EvalHub and retain experiments and artifacts in MLflow |
| [060 - Agent Runtime and AgentOps](stages/060-agent-runtime-and-agentops/README.md) | Host standalone OpenCode and Hermes agents in isolated, policy-controlled sandboxes with governed models, MCP tools and traced evidence |
| [070 - Advanced Application Platform](stages/070-advanced-app-platform/README.md) | Add the developer-facing layer: Developer Hub, Dev Spaces, Pipelines, quality gates, and provenance |

**Part 2: Climbing the AI development maturity ladder (use-case-driven)**

Stages 110–140 are developer workflow exercises that consume the platform built above. Each enters through the developer portal, uses governed models from MaaS, and exits through the CI pipeline.

| Stage | Intent |
|-------|--------|
| [110 - AI-Assisted Development](stages/110-ai-assisted-development/README.md) | One-shot AI coding in the IDE — and its limits without project standards |
| [120 - AI-Agentic Development](stages/120-ai-agentic-development/README.md) | Spec-driven development where agent-executable standards guide every change |
| [130 - AI-Autonomous Migration](stages/130-ai-autonomous-migration/README.md) | Multi-agent legacy migration with human review gates ([stage architecture](stages/130-ai-autonomous-migration/SOLUTION-ARCHITECTURE.md)) |
| [140 - Application Migration with MTA](stages/140-mta-assisted-migration/README.md) | Developer-led legacy migration in VS Code with the MTA extension and Developer Lightspeed in agent mode on Models-as-a-Service |

## How Red Hat And Open Source Make It Work

Red Hat OpenShift provides the enterprise Kubernetes foundation: identity, RBAC, networking, routing, scheduling, storage integration, monitoring, and GitOps patterns. Red Hat OpenShift AI adds the AI control plane for model serving, GenAI Studio, model registry, and MaaS. Red Hat Advanced Developer Suite capabilities bring workspaces, modernization, portal discovery, and AI-assisted developer experiences into the same platform story.

Open-source models and AI-assisted tooling make the developer experience possible. Open models such as Qwen run locally on the platform through vLLM, keeping prompts and code inside the trust boundary. [Kilo Code](https://kilocode.ai/) is an open-source AI coding assistant that runs inside the IDE, providing one-shot prompt-and-edit workflows — the starting point of the maturity ladder. [OpenCode](https://opencode.ai/) is a terminal-based AI coding agent that goes further: it reads `AGENTS.md` (a project-level file that organizes reusable skills) to apply enterprise conventions on every change without longer prompts. [Spec-kit](https://github.com/adnan-drina/spec-kit) completes the agentic workflow — a lightweight spec-driven development tool that turns natural-language requirement briefs into structured specifications the agent implements against, closing the loop between what the team wants and what the agent builds. All three tools consume models exclusively through the governed MaaS gateway, so platform teams retain full visibility and control regardless of which tool or model a developer chooses.

Red Hat's role in this architecture is integration, lifecycle, support posture, and operational consistency — turning open-source building blocks into a governed enterprise platform.

## Running The Workshop

The READMEs explain the architecture. Use the commands below only in a prepared OpenShift environment.

The workshop uses an AWS multinode OpenShift Container Platform 5.0 foundation with OpenShift AI 3.6. See the [Operations Guide](docs/OPERATIONS.md) for environment requirements and deployment preparation.

**Environment sizing (required).** The full stack (RHOAI + ODF + GPU + MaaS + model serving) puts heavy, sustained load on the control plane. Provision nodes with at least 16 vCPU / 60 GiB for the control plane *and* the CPU workers. A 4 vCPU / 16 GiB control plane is **not** sufficient: kube-apiserver exhausts the node's CPU/memory and masters fail one after another. Stage 020 creates the GPU nodes from AWS MachineSets in Git (NVIDIA RTX PRO 6000 Blackwell for the default models); they are exempt from this rule. The cluster must have exactly one default StorageClass: no claim in Git names a class. Every stage's `deploy.sh` runs `require_node_sizing` in `scripts/lib.sh` first and refuses to start on undersized nodes.

```bash
git clone https://github.com/adnan-drina/rhoai3-coding-demo.git
cd rhoai3-coding-demo
```

**Environment configuration (required).** Before deploying any stage, copy the environment template and fill in the values for your target cluster. The `.env` file drives Git source references for Argo CD, cluster safety guards, demo persona credentials, external model API keys, and Stage 070 prerequisites. Its upgrade branch provisions scoped GitLab integrations through GitOps; Quay credentials are reserved for shared image releases. Deploy scripts source this file automatically — deployment will fail or produce incomplete results without it.

```bash
cp env.example .env
# Edit .env — fill in RHOAI_EXPECTED_API_SERVER, credentials, and API keys
oc login --token=<token> --server=<api>
scripts/validate-stage-flow.sh
```

**Deploy the platform stages in order.** Stage 010 bootstraps OpenShift GitOps itself (declarative overlays in `gitops/bootstrap/`) before handing the platform to Argo CD.

```bash
./stages/010-openshift-ai-platform-foundation/deploy.sh
./stages/020-gpu-infrastructure-private-ai/deploy.sh
./stages/030-private-model-serving/deploy.sh
./stages/040-governed-models-as-a-service/deploy.sh
./stages/050-model-evaluation/deploy.sh
./stages/060-agent-runtime-and-agentops/deploy.sh
./stages/070-advanced-app-platform/deploy.sh
```

Every Argo CD Application tracks `GIT_REPO_BRANCH` from `.env` (default `main`), so a push to that branch reaches the cluster through Argo CD alone. A stage `deploy.sh` runs only when its source in your checkout matches the branch on `GIT_REPO_URL`. To freeze the demo, set `GIT_REPO_BRANCH` to a tag such as `rhoai-3.4-stable` and re-run the stage scripts.

Each stage has one `deploy.sh` and one `validate.sh`; stage capabilities are options of those two (for example Stage 060 `deploy.sh --component NAME` deploys one of its five components). See each stage README.

**Validate the developer workflow stages.** Stages 110–140 are workflow-only: their developer tooling and infrastructure (workspaces, pipelines, quality gates, the MTA stack) are supplied by Stage 070; standalone agent hosting belongs to Stage 060. Each keeps a read-only `validate.sh` for its demo prerequisites:

```bash
./stages/110-ai-assisted-development/validate.sh
./stages/120-ai-agentic-development/validate.sh
./stages/130-ai-autonomous-migration/validate.sh
./stages/140-mta-assisted-migration/validate.sh
```

For deployment detail, validation strategy, and recovery procedures, see:

- [Documentation Index](docs/README.md)
- [Operations Guide](docs/OPERATIONS.md)
- [Troubleshooting Guide](docs/TROUBLESHOOTING.md)
- [Backlog and Workaround Register](BACKLOG.md)

## Repository Map

```text
rhoai3-coding-demo/
|-- README.md
|-- AGENTS.md                        # Entry point for AI coding agents working on this repo
|-- BACKLOG.md                       # Workarounds, limitations, and deferred work
|-- CONTRIBUTING.md
|-- env.example
|-- scripts/                         # lib.sh, stage-apps.sh, validate-stage-flow.sh (shared by every stage)
|-- .agents/                         # Tool-neutral shared agent guidance: skills, hooks, checkers, references
|-- gitops/
|   |-- bootstrap/                   # Declarative OpenShift GitOps bootstrap (stage 010)
|   |-- applications/                # Argo CD Applications: one file per component, named after it
|   `-- stages/                      # GitOps source for stage manifests
|-- stages/                          # Stage READMEs and one deploy.sh + one validate.sh per stage
`-- docs/                            # Operations, troubleshooting, TechDocs, and governance docs
```

## This Repository Practices What It Demonstrates

Stage 120 teaches agentic development with `AGENTS.md` and reusable skills. This repository is maintained the same way: [`AGENTS.md`](AGENTS.md) is the agent entry point, the rules that bind a directory are in its own `AGENTS.md` (`gitops/`, `stages/`, `stages/130-ai-autonomous-migration/`), and [`.agents/`](.agents/README.md) holds doc-grounded skills for every Red Hat product in the demo, checkers, and safety hooks (including a cluster guard that blocks mutating `oc`/`kubectl` commands against unintended clusters). Tool-specific directories such as `.cursor/` contain only thin bridge files that point at the shared layer.

## Demo Personas

| User | Purpose |
|------|---------|
| `ai-admin` | Platform administrator persona for OpenShift AI, MTA, portal, and model administration |
| `ai-developer` | Developer persona consuming workspaces, models, and modernization workflows |
| `kubeadmin` | Cluster administrator for platform setup and recovery |

## Red Hat Products Demonstrated

| Red Hat product | Role in the workshop |
|-----------------|----------------------|
| [Red Hat OpenShift](https://www.redhat.com/en/technologies/cloud-computing/openshift) | Kubernetes application platform for identity, RBAC, networking, routing, scheduling, monitoring, and operations |
| [Red Hat OpenShift AI](https://www.redhat.com/en/technologies/cloud-computing/openshift/openshift-ai) | AI platform for model serving, GenAI Studio, model registry, and MaaS |
| [Red Hat Advanced Developer Suite](https://www.redhat.com/en/products/advanced-developer-suite) | Product family for the developer productivity layer represented by Dev Spaces, MTA, Developer Hub, and Developer Lightspeed |

## References

- [Red Hat AI](https://www.redhat.com/en/products/ai)
- [Red Hat OpenShift](https://www.redhat.com/en/technologies/cloud-computing/openshift)
- [Red Hat OpenShift AI](https://www.redhat.com/en/technologies/cloud-computing/openshift/openshift-ai)
- [Red Hat OpenShift AI 3.5 documentation](https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/)
- [Red Hat OpenShift AI 3.5 MaaS documentation](https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/govern_llm_access_with_models-as-a-service/index)
- [MaaS code assistant quickstart](https://docs.redhat.com/en/learn/ai-quickstarts/rh-maas-code-assistant)
- [Migration Toolkit for Applications 8.3 documentation](https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/)
- [Red Hat Developer Hub 1.10 documentation](https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10)
- [Red Hat OpenShift Dev Spaces documentation](https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/)
- [A guide to AI code assistants with Red Hat OpenShift Dev Spaces](https://developers.redhat.com/articles/2026/01/28/guide-ai-code-assistants-red-hat-openshift-dev-spaces)
- [Vibes, specs, skills, and agents: The four pillars of AI coding](https://developers.redhat.com/articles/2026/03/30/vibes-specs-skills-agents-ai-coding)

Fresh platform deployment uses native Automatic operator approval on selected release channels, with compatible-version preflight and bounded readiness checks. No Subscription sets `startingCSV`. The standard cluster-credential prerequisite and rolling-channel exceptions are listed in [Fresh operator deployment](docs/OPERATIONS.md#fresh-operator-deployment).
