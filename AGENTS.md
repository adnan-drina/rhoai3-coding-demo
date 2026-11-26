# AGENTS.md

## Project identity

This repository is `rhoai3-coding-demo`.

It demonstrates a trusted enterprise AI development platform on Red Hat OpenShift AI. The demo shows how platform teams can provide private and governed AI coding assistance through Red Hat OpenShift AI, Models-as-a-Service, Red Hat OpenShift Dev Spaces, Continue, OpenCode, Migration Toolkit for Applications (MTA), Red Hat Developer Hub, and GitOps-managed platform components.

The main architectural idea is:

- Developers use familiar tools.
- Sensitive code can use private models on OpenShift.
- Approved external models can be exposed through a governed access layer.
- MaaS is the control point for identity, API keys, rate limits, quotas, telemetry, and model access.
- GitOps keeps platform state reproducible.

## Human accountability

AI tools may assist with this repository, but they do not own changes.

For every AI-assisted contribution:

- A human must review the full diff.
- A human must verify the commands, manifests, scripts, and documentation.
- A human must ensure no secrets, tokens, credentials, or private data are committed.
- A human must take responsibility for correctness, security, maintainability, and licensing.
- Material AI assistance must be disclosed in the PR.

AI agents must not add `Signed-off-by` trailers on behalf of humans.

## Repository map

Important paths:

- `README.md` — main workshop overview and architecture narrative.
- `BACKLOG.md` — known workarounds, limitations, planned work, and validated status.
- `env.example` — non-secret environment variable template.
- `scripts/` — the three files every stage shares: `lib.sh` (environment, cluster guard, logging, validation checks, shared read-only prerequisites), `stage-apps.sh` (the Argo CD component engine) and `validate-stage-flow.sh` (the offline repository gate).
- `gitops/` — desired state for Argo CD and OpenShift resources.
- `gitops/applications/` — one Argo CD Application per component, flat; each file is named after its Application.
- `gitops/stages/` — desired state for stage-specific OpenShift resources.
- `stages/` — ordered workshop path: stage READMEs and exactly one complete `deploy.sh` and one complete `validate.sh` per stage, plus task-focused scripts for stage actions (demo load, showback, reset, rotation, image builds) in named subfolders with a README. `validate.sh` is required; missing `deploy.sh` means workflow-only (no Argo CD app). Stage 130 keeps its own solution architecture in that stage directory (not workshop architecture; not dest execution).
- `docs/` — operations, troubleshooting, architecture, and supporting documentation.
- `.agents/` — shared tool-neutral agent guidance (rules, skills, hooks, references).

## Demo stages

The workshop has two parts:

- Stages 010–070 build the trusted AI development platform for platform engineers.
- Stages 110 and later show enterprise developer workflows that consume that platform.

Current source stages:

1. 010 OpenShift AI Platform Foundation
2. 020 GPU Infrastructure for Private AI
3. 030 Private Model Serving
4. 040 Governed Models-as-a-Service
5. 050 Model Evaluation (EvalHub and TrustyAI on the shared Stage 010 MLflow; deployment qualification pending)
6. 060 Agent Runtime and AgentOps (sandboxed native agent runtimes and governed model access)
7. 070 Advanced Application Platform (Dev Spaces, RHDH, Pipelines, SonarQube, MTA, Coolstore)
8. 110 AI-Assisted Development (Kilo Code, one-shot coding — workflow stage)
9. 120 AI-Agentic Development (OpenCode, AGENTS.md, skills — workflow stage)
10. 130 AI-Autonomous Migration (MTA + multi-agent migration — workflow stage)
11. 140 Application Migration with MTA (MTA 8.3 VS Code extension + Developer Lightspeed agent mode — workflow stage)

The stages renumbered when stage 040 absorbed the former external-model and MCP stages during the rhoai3-demo foundation import: 070/080/090/100 became 050/060/070/080.

Developer workflow stages after 140 are deferred until each has a concrete implementation plan and validation path.

When changing one stage, check whether related changes are also needed in:

- `README.md`
- files in that stage directory (README, deploy/validate; Stage 130 keeps its solution architecture there)
- `docs/OPERATIONS.md`
- `docs/TROUBLESHOOTING.md`
- `BACKLOG.md`
- GitOps manifests
- deploy or validate scripts

## Detailed Rules

For project structure, coding discipline, change conventions, and shared agent guidance, read `.agents/rules/project.md`.

For live demo environment deployment, secrets, certs, and cluster safety, read `.agents/rules/env.md`.

For dest Hermes Kanban observation, read `.agents/rules/kanban-log-watch.md`. After every dest card spawn, read `hermes kanban log <id>` (or `$HERMES_HOME/kanban/logs/<id>.log`) in the same turn.

For Stage 130 golden `ensure_cli` / kantra resolution, read `.agents/rules/ensure-cli-capability.md`. Presence (`[ -x ]`) is not usability.

For Stage 130 dest Hermes security honesty, K2 env-assignment vs access, opaque vs pathless, and skill path classes, read `.agents/rules/k2-env-assignment-not-access.md`, `.agents/rules/k2-opaque-not-pathless.md`, and `.agents/rules/skill-path-declaration.md`.

For Stage 130 PVC Managed Scope vs `/etc/hermes` enforcement, read `.agents/rules/managed-scope-enforcement.md`. Tirith is retired (Operator `122315ZO`; AMEND `112249ZA` item 1): pin `security.tirith_enabled: false` before dropping dest-init PATH prepend; do not cite `112249ZA`; KEEP `assert-no-fence-evasion`.

For Stage 130 dest `external_dirs` home vs profile, M2 PLAN assignee, and M2→M3 native dispatch, read `.agents/rules/external-dirs-home-contract.md`, `.agents/rules/m2-plan-assignee-implementer.md`, and `.agents/rules/m2-m3-native-dispatch.md`.

For Stage 130 dest profile `HERMES_HOME` vs OS `HOME`, read `.agents/rules/profile-home-contract.md`.

For Stage 130 native Kanban review/attach vs custom M4 receipts and K4 mint translation, read `.agents/rules/native-kanban-alignment.md`. Mechanical M4 facts stay code; LLM judgement needs a deterministic check (same file).

For GitOps authoring, manifests, labels, and schema validation, read `.agents/rules/gitops.md`.

For operator scripts (one complete `deploy.sh` and one complete `validate.sh` per stage, task scripts in named stage subfolders, shell only except the Stage 050 KFP pipeline, `scripts/` limited to `lib.sh`, `stage-apps.sh` and `validate-stage-flow.sh`), read `.agents/rules/scripts.md`.

For documentation standards, README structure, and operations docs, read `.agents/rules/docs.md`.

For RHOAI platform component guidance backed by official Red Hat documentation, read `.agents/rules/rhoai.md`.

For OpenShift Container Platform infrastructure, control plane, networking, authentication, monitoring, GitOps, cluster, and storage integration guidance, read `.agents/rules/ocp.md`.

For OpenShift Data Foundation storage, object storage, NooBaa, and ODF storage classes, read `.agents/rules/odf.md`.

## OpenShift Safety Guard

- Open this repository as its own project; do not open `/Users/adrina/Sandbox` as the active project for live cluster work.
- Before running live `oc`/`kubectl` commands, call `load_env` and `check_oc_logged_in` from `scripts/lib.sh`.
- Set `RHOAI_EXPECTED_API_SERVER` in the local `.env` to a unique target API-server substring before deploy, validate, bootstrap, or resource-management scripts run.
- Do not bypass the guard with `RHOAI_ALLOW_UNGUARDED_CLUSTER=true` unless the user explicitly confirms the current cluster and the command is low risk.

## Security and privacy

Never commit:

- API keys
- OpenShift tokens
- kubeconfigs
- Hugging Face tokens
- OpenAI or external model provider keys
- private cluster URLs if they are not intended for publication
- real user passwords
- customer data
- internal/private source code from another project

Use placeholders in examples.

Sensitive areas include:

- MaaS auth and API key handling
- Authorino and Kuadrant policies
- Gateway routing
- RBAC
- NetworkPolicy
- OpenShift OAuth and identity configuration
- External model credentials
- Red Hat OpenShift Dev Spaces workspace configuration
- MCP integrations

For these areas, include explicit validation notes in the PR.

This is a demo environment with self-signed certificates: skipping TLS verification is fine, and platform components run with a simple, documented security configuration. Do not build extra hardening (admission policies, token-rotation tooling, egress restrictions, PKI) unless asked; see the demo security posture in `.agents/rules/env.md`.

## Agent workflow

For non-trivial tasks, follow this workflow:

1. Read the relevant README, stage docs, and manifests before editing.
2. State the intended change and affected files.
3. Make the smallest useful change.
4. Avoid broad refactors unless explicitly requested.
5. Update documentation in the same PR as behavior changes.
6. Run the narrowest validation command available.
7. If cluster validation is required but unavailable, state exactly what could not be validated.
8. Produce a PR summary with risks, rollback notes, and validation evidence.
9. After starting a dest Hermes Kanban task, read its official log in the same turn (`.agents/rules/kanban-log-watch.md`).

## Coding and manifest style

General rules:

- Prefer clear, boring, maintainable changes.
- Preserve the stage-based workshop structure.
- Preserve GitOps idempotency.
- Prefer Kustomize overlays and existing patterns over one-off scripts.
- Do not introduce new tools unless the reason is documented.
- Do not rename resources casually; OpenShift and Argo CD resources may depend on names.
- Keep comments where they explain operational intent or known platform quirks.
- Do not remove workaround documentation unless the replacement behavior has been validated.

Shell scripts:

- Use `set -euo pipefail` where practical.
- Quote variables.
- Keep scripts repeatable.
- Prefer explicit error messages.

YAML and Kubernetes manifests:

- Preserve namespaces, labels, annotations, sync waves, and Argo CD ordering unless the task explicitly requires changes.
- Check RBAC, NetworkPolicy, AuthPolicy, RateLimitPolicy, and TokenRateLimitPolicy changes carefully.
- Treat gateway, auth, model access, and credential-related manifests as security-sensitive.
- Do not place real credentials in Git.

## Shared Skills

Canonical skills live in `.agents/skills/`, the shared tool-neutral skill discovery path. Keep skill folders flat and use the prefix plus `metadata.skill-group` taxonomy for skill review:

| Group | Prefix | Skills | Purpose |
|-------|--------|--------|---------|
| Project Structure | `project-*` | `maintain-rules-and-skills`, `prepare-pr-summary`, `project-demo-stage-authoring`, `project-documentation-authoring`, `project-red-hat-doc-skill-authoring`, `project-rhoai-doc-chapter-skill-authoring` | Governance, PR output, stage lifecycle, documentation structure, thin product-skill authoring (links, not copies) |
| GitOps & Manifests | | `review-gitops-change`, `review-manifest-compliance`, `review-doc-alignment`, `gitops-move-applications` | Review changes, explain risk, verify compliance and doc alignment; split, rename or re-point Argo CD Applications without deleting objects |
| Documentation | | `update-demo-docs`, `demo-operations-docs` | Keep docs aligned, author operational docs |
| Demo Environment | | `validate-demo-step`, `rhoai-troubleshoot`, `inspect-cluster`, `manage-devspaces`, `manage-resources`, `resume-gpu-demo`, `run-guidellm-load-test`, `workaround-review` | Deploy, validate, diagnose, scale |
| RHOAI Platform | `rhoai-*` | `rhoai-architecture-overview`, `rhoai-release-and-support-posture`, `rhoai-platform-planning`, `rhoai-api-tiers`, `rhoai-update-channels`, `rhoai-self-managed-installation`, `rhoai-dsci-dsc-configuration`, `rhoai-distributed-workloads`, `rhoai-kueue-workload-management`, `rhoai-distributed-workload-operations`, `rhoai-distributed-workload-workflows`, `rhoai-kubeflow-spark-operator`, `rhoai-nvidia-gpu-accelerators`, `rhoai-hardware-profiles`, `rhoai-certificate-management`, `rhoai-observability`, `rhoai-logs-and-audit-records`, `rhoai-installation-troubleshooting`, `rhoai-uninstallation`, `rhoai-users-groups-access`, `rhoai-access-group-selection`, `rhoai-central-authentication-service`, `rhoai-dashboard-applications`, `rhoai-connected-applications`, `rhoai-dashboard-customization`, `rhoai-cluster-pvc-size`, `rhoai-storage-classes`, `rhoai-connection-types`, `rhoai-s3-object-storage-data`, `rhoai-project-workflows`, `rhoai-data-science-ide-workflows`, `rhoai-project-scoped-resources`, `rhoai-component-resource-customization`, `rhoai-telemetry-admin-settings`, `rhoai-feature-store`, `rhoai-automl`, `rhoai-basic-workbenches`, `rhoai-workbenches-custom-images`, `rhoai-workbench-image-import`, `rhoai-workbench-gateway-api-migration`, `rhoai-model-serving-platform`, `rhoai-model-deployment`, `rhoai-maas-governance`, `rhoai-distributed-inference-llmd`, `rhoai-model-management-monitoring`, `rhoai-monitoring-trustyai`, `rhoai-model-catalog-sources`, `rhoai-model-catalog-workflows`, `rhoai-gen-ai-playground`, `rhoai-autorag`, `rhoai-enterprise-rag`, `rhoai-model-registry`, `rhoai-model-registry-workflows`, `rhoai-llama-stack`, `rhoai-ai-pipelines`, `rhoai-mlflow`, `rhoai-model-customization-training`, `rhoai-evaluation`, `rhoai-guardrails-safety`, `rhoai-chatbot-customization`, `rhoai-model-evaluation`, `rhoai-kfp-pipeline-authoring` | Thin skills on RHOAI 3.5: this repo's component decisions, procedures and pitfalls with links to official sections; areas the demo does not deploy say so (repo-specific `rhoai-kfp-pipeline-authoring`, `rhoai-model-evaluation`, `rhoai-chatbot-customization`, `rhoai-enterprise-rag` carry repo routes) |
| OpenShift Platform | `ocp-*` | `ocp-ai-workloads`, `ocp-authentication-identity-providers`, `ocp-cicd-builds`, `ocp-distributed-tracing`, `ocp-etcd`, `ocp-grafana-operator`, `ocp-gitops-operator`, `ocp-image-registry-and-mirroring`, `ocp-ingress-gateway-routes`, `ocp-machine-configuration`, `ocp-machine-management`, `ocp-node-feature-discovery`, `ocp-nodes`, `ocp-observability`, `ocp-opentelemetry`, `ocp-security-rbac-scc`, `ocp-storage`, `ocp-web-console` | Thin skills on OCP 4.22 (and the separately versioned GitOps, monitoring, OpenTelemetry and distributed tracing documentation the map names): infrastructure, networking, auth, monitoring, GitOps, and storage integration |
| OpenShift Dev Spaces | `ocp-devspaces-*` | `ocp-devspaces-about`, `ocp-devspaces-release-notes`, `ocp-devspaces-install`, `ocp-devspaces-admin`, `ocp-devspaces-user-guide` | Official-doc-backed OpenShift Dev Spaces 3.31 cloud development environments, DevWorkspace operator, CheCluster CR, and workspace management |
| OpenShift Lightspeed | `ocp-lightspeed-*` | `ocp-lightspeed-about`, `ocp-lightspeed-release-notes`, `ocp-lightspeed-install`, `ocp-lightspeed-configure`, `ocp-lightspeed-operate`, `ocp-lightspeed-troubleshoot` | Thin skills on the OpenShift Lightspeed "1.0" documentation set, which covers the installed operator (preinstalled by the provisioner; the OLSConfig is Stage 040 `040-openshift-lightspeed`): OLSConfig, LLM providers, RBAC, troubleshooting |
| OpenShift Pipelines | `ocp-pipelines-*` | `ocp-pipelines-release-notes`, `ocp-pipelines-about`, `ocp-pipelines-install-config`, `ocp-pipelines-performance`, `ocp-pipelines-security`, `ocp-pipelines-observability`, `ocp-pipelines-as-code`, `ocp-pipelines-cicd`, `ocp-pipelines-tekton-hub`, `ocp-pipelines-cli-reference` | Official-doc-backed OpenShift Pipelines 1.24 CI/CD, Tekton, Pipelines as Code, supply chain security, and observability |
| OpenShift Data Foundation | `odf-*` | `odf-storagecluster`, `odf-storage-classes`, `odf-object-bucket-claims`, `odf-multicloud-gateway` | Thin skills on ODF 4.22: standalone MCG, ObjectBucketClaims, storage classes; repo decisions plus links to official sections |
| Connectivity Link | `rhcl-*` | `rhcl-about`, `rhcl-mcp-gateway`, `rhcl-release-notes`, `rhcl-install`, `rhcl-install-mcp`, `rhcl-configure`, `rhcl-mcp-config`, `rhcl-observability`, `rhcl-troubleshoot`, `rhcl-update` | Thin skills on Connectivity Link 1.4 (Stage 040 runs 1.4.x): MaaS policy layer install, update, policies, observability, troubleshooting; MCP gateway (not deployed) |
| Migration Toolkit for Applications | `mta-*` | `mta-release-notes`, `mta-install`, `mta-lightspeed`, `mta-cli`, `mta-ui`, `mta-vscode`, `mta-intellij`, `mta-rules` | Official-doc-backed MTA 8.3 application modernization: release notes, installation, Developer Lightspeed AI, CLI/UI/VS Code/IntelliJ analysis tools, and custom rule development |
| Developer Hub | `rhdh-*` | `rhdh-about`, `rhdh-release-notes`, `rhdh-preview-features`, `rhdh-getting-started-setup`, `rhdh-getting-started-navigate`, `rhdh-install-ocp`, `rhdh-install-aks`, `rhdh-install-eks`, `rhdh-install-osd-gcp`, `rhdh-install-gke`, `rhdh-install-airgapped`, `rhdh-upgrade`, `rhdh-configure`, `rhdh-customize`, `rhdh-techdocs-config`, `rhdh-authentication`, `rhdh-authorization`, `rhdh-git-integration`, `rhdh-developer-lightspeed`, `rhdh-mcp-tools`, `rhdh-openshift-ai-connector`, `rhdh-develop`, `rhdh-techdocs-manage`, `rhdh-adoption-insights`, `rhdh-audit-logs`, `rhdh-monitoring`, `rhdh-telemetry`, `rhdh-scorecards`, `rhdh-diagnostic-data`, `rhdh-orchestrator`, `rhdh-dynamic-plugins-develop`, `rhdh-dynamic-plugins-install`, `rhdh-dynamic-plugins-usage`, `rhdh-dynamic-plugins-reference`, `rhdh-dynamic-plugins-configure`, `rhdh-helm-reference` | Official-doc-backed RHDH 1.10 developer portal: concepts, installation (OCP/AKS/EKS/GKE/OSD/air-gapped), upgrade, configuration, customization, authentication, authorization, Git/AI/MCP integration, development workflows, observability, dynamic plugins, orchestrator, and Helm reference |
| Hermes Agent | `hermes-*` | `hermes-about`, `hermes-cli`, `hermes-configuration`, `hermes-delegation`, `hermes-goals`, `hermes-hooks`, `hermes-kanban`, `hermes-managed-scope`, `hermes-one-three-one-rule`, `hermes-personality`, `hermes-self-improvement`, `hermes-sessions`, `hermes-skills`, `hermes-tools` | Hermes Agent mechanisms used by the Stage 130 dest runtime: CLI, configuration, Kanban, delegation, goals, hooks, managed scope, sessions, skills and tools |
| Agent Skills Standard | `agentskills-*` | `agentskills-authoring`, `agentskills-descriptions`, `agentskills-evaluation` | agentskills.io guidance for writing a SKILL.md, its description field, and evaluating whether a skill improves output |
| Assets & Miscellaneous | | `red-hat-quick-deck` | Red Hat-aligned presentations |

Skills are invoked workflows. Rules are always-on behavior constraints.

### Product documentation links

Product skills link to official Red Hat documentation instead of copying it. Each product's single documentation version, the Git pin it must match (Subscription channel, `startingCSV` or operator policy), and the book → skill routes live in `.agents/references/red-hat-doc-map.yaml`. `.agents/tools/check-doc-links.py` checks skill frontmatter (`metadata.product`, `metadata.docs-version`), docs.redhat.com link versions in skills, component READMEs, stage READMEs (`stages/*/README.md`) and top-level docs (`docs/*.md`), pins and skill references; it fails only for the map's `converted_families` (currently `mta`, `ocp`, `ocp_devspaces`, `ocp_lightspeed`, `ocp_pipelines`, `odf`, `rhcl`, `rhdh`, `rhoai`) and for skills listed in `converted_skills` (a family converted skill by skill; empty now), and reports the rest. Author or convert product skills with `project-red-hat-doc-skill-authoring`. A product with a reviewed `pin.none` reason (no Git pin) is reported, never failing.

To read official documentation, prefer the MCP server for Red Hat Documentation (`red-hat-documentation`, `https://docs-mcp.api.redhat.com/mcp`) over web fetches, which docs.redhat.com often blocks for automated clients. It is configured per project in `.mcp.json` (Claude Code) and `.cursor/mcp.json` (Cursor), authenticates with Red Hat SSO on first use, and offers `redhat_docs_search` and `redhat_docs_fetch`. Search results guide reading only: link the section at the map's `docs_version`, never the version the search happened to return.

## Subagents

No shared subagents are currently tracked. Add tool-specific subagents only for genuinely tool-specific context isolation needs; shared workflows belong in `.agents/skills/`.

## Stage deployment skill map

When deploying, validating, or changing a stage, consult the matching doc-grounded skills BEFORE making decisions; their doc-backed procedures are authoritative for Red Hat alignment, while repo-specific defaults live in the stage READMEs:

| Stage | Primary skills |
|-------|----------------|
| 010 foundation | `rhoai-mlflow`, `rhoai-self-managed-installation`, `rhoai-dsci-dsc-configuration`, `rhoai-update-channels`, `rhoai-users-groups-access`, `rhoai-observability`, `ocp-gitops-operator`, `ocp-authentication-identity-providers`, `odf-multicloud-gateway`, `odf-object-bucket-claims` |
| 020 GPU infra | `rhoai-nvidia-gpu-accelerators`, `rhoai-hardware-profiles`, `rhoai-kueue-workload-management`, `rhoai-distributed-workloads`, `ocp-machine-management`, `ocp-node-feature-discovery` |
| 030 serving | `rhoai-model-serving-platform`, `rhoai-model-deployment`, `rhoai-model-registry`, `rhoai-model-registry-workflows`, `ocp-grafana-operator` |
| 040 MaaS | `rhoai-maas-governance`, `rhoai-distributed-inference-llmd`, `rhoai-gen-ai-playground`, `rhoai-model-catalog-sources`, `ocp-ingress-gateway-routes` |
| 050 evaluation | `rhoai-mlflow`, `rhoai-evaluation`, `rhoai-monitoring-trustyai`, `rhoai-dsci-dsc-configuration` |
| 070 advanced platform | `rhoai-data-science-ide-workflows`, `rhoai-gen-ai-playground`, `manage-devspaces`, `ocp-devspaces-install`, `ocp-devspaces-admin`, `ocp-pipelines-install-config`, `ocp-pipelines-cicd`, `ocp-pipelines-security`, `mta-install`, `mta-lightspeed`, `mta-ui`, `rhdh-install-ocp`, `rhdh-configure`, `rhdh-authentication`, `rhdh-authorization`, `rhdh-git-integration`, `rhdh-getting-started-setup`, `rhdh-getting-started-navigate`, `rhdh-dynamic-plugins-reference`, `rhdh-dynamic-plugins-configure`, `rhdh-dynamic-plugins-install`, `rhdh-dynamic-plugins-usage`, `rhdh-helm-reference`, `ocp-authentication-identity-providers`, `ocp-web-console` |
| 110 assisted dev | `rhoai-maas-governance` (key consumption), `manage-devspaces` |
| 120 agentic dev | `rhoai-maas-governance`, workspace-repo skills |
| 130 migration | `rhoai-maas-governance`, `ocp-authentication-identity-providers` (Keycloak), `mta-cli`, `mta-rules`, `mta-vscode`, `ocp-devspaces-user-guide` |
| 140 MTA migration | `mta-vscode`, `mta-lightspeed`, `mta-ui`, `ocp-devspaces-user-guide`, `rhoai-maas-governance` |

Skill project-default sections were authored in rhoai3-demo; where this repo deliberately diverges (no GPU time-slicing, two GPU workers, two private models), the stage README is the source of truth and the skill defaults have been updated to match.

## Validation expectations

Use the most specific validation possible.

Examples:

```bash
for script in scripts/*.sh stages/*/deploy.sh stages/*/validate.sh; do bash -n "$script" || exit; done
scripts/validate-stage-flow.sh
scripts/validate-stage-flow.sh --live

./stages/010-openshift-ai-platform-foundation/validate.sh
./stages/020-gpu-infrastructure-private-ai/validate.sh
./stages/030-private-model-serving/validate.sh
./stages/040-governed-models-as-a-service/validate.sh
./stages/050-model-evaluation/validate.sh
./stages/060-agent-runtime-and-agentops/validate.sh
./stages/070-advanced-app-platform/validate.sh
./stages/110-ai-assisted-development/validate.sh
./stages/120-ai-agentic-development/validate.sh
./stages/130-ai-autonomous-migration/validate.sh
./stages/140-mta-assisted-migration/validate.sh
```

Stage 120 consumes the Stage 070 Dev Spaces platform and Stage 070 Developer Hub assets; its skills content lives in an external repository, so beyond its validate script use `scripts/validate-stage-flow.sh` and any specific commands documented in the Stage 120 README when a live workspace and cluster are available.

If validation requires a live OpenShift cluster and one is not available, do not pretend validation passed. Say:

> Not validated against a live cluster. Static review only.

## Pull request output expected from agents

When asked to prepare a PR summary, use this format:

```markdown
## Summary
## Why
## Changed files
## Validation
## Risk
## Rollback
## AI assistance
Tool/model used:
Human review performed:
```
