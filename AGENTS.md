# AGENTS.md

`rhoai3-coding-demo` demonstrates a trusted enterprise AI development platform on Red Hat OpenShift AI: private models on OpenShift, approved external models behind a governed access layer (Models-as-a-Service), developer tools that consume both, and GitOps for every platform component. `README.md` tells the story.

AI tools assist here. A human reviews the full diff and owns the change; disclose material AI assistance in the PR.

## Where things are

| Path | Holds | Read before changing it |
|---|---|---|
| `gitops/` | Desired state: one Argo CD Application per component in `gitops/applications/`, its manifests under `gitops/stages/` | `gitops/AGENTS.md` |
| `stages/` | The workshop path: per stage a README, one `deploy.sh` (platform stages), one `validate.sh`, and task scripts in named subfolders | `stages/AGENTS.md` |
| `stages/130-ai-autonomous-migration/` | The Hermes runtime and the migration scaffold. Its dest-init generator lives under `gitops/` | `stages/130-ai-autonomous-migration/AGENTS.md` |
| `scripts/` | The three files every stage shares: `lib.sh`, `stage-apps.sh`, `validate-stage-flow.sh` | `stages/AGENTS.md` |
| `docs/` | Operations, troubleshooting and supporting documents | skill `project-documentation-authoring` |
| `BACKLOG.md` | Known workarounds, limitations and planned work | |
| `.agents/` | Skills, hooks, checkers and the documentation map | skill `maintain-rules-and-skills` |

Your tool may load a scoped `AGENTS.md` only while you work in its directory, or not at all. Read the one that matches the paths you change. An `AGENTS.md`, `SOUL.md` or `SKILL.md` below a `scaffold-repo/` directory instructs the workspace agent of a migration run, not you.

Stages 010 to 070 build the platform and have a `deploy.sh` and a `validate.sh`. Stages 110 and later are developer workflows on the Stage 070 platform and have a `validate.sh` only. The directory names under `stages/` are the list, in order. A behaviour change updates its manifests, scripts, README and `docs/` in the same change.

## OpenShift Safety Guard

- Open this repository as its own project for live cluster work, never a parent folder: the hooks and the guard are wired per project.
- Before a live `oc` or `kubectl` command, call `load_env` and `check_oc_logged_in` from `scripts/lib.sh`.
- Set `RHOAI_EXPECTED_API_SERVER` in the local `.env` to a unique substring of the target API server before any deploy, validate or resource-management script runs.
- Do not bypass the guard with `RHOAI_ALLOW_UNGUARDED_CLUSTER=true` unless the user confirms the current cluster and the command is low risk.
- A cluster-wide change outside Git (etcd, control plane, MachineConfig, cluster authentication, node drain or deletion, a storage mutation) needs the user's explicit go-ahead.

## Security posture

This is a demo with self-signed certificates and a deliberately simple security configuration.

- Never commit a real credential, token, kubeconfig, private cluster URL, customer data or private source from another project. Real values come from the untracked `.env` (template `env.example`). Use placeholders in examples.
- Skipping TLS verification is fine everywhere. Do not build PKI, CA distribution or certificate rotation.
- Use the product's default or documented basic security setup. Do not add hardening unless the user asks or a stage's story is about that control: no extra admission policies, per-object RBAC scoping, token-rotation tooling, NetworkPolicies or egress restrictions.
- When a security finding comes up, record it in the component README or `BACKLOG.md` and say so. Do not build a control.
- Keep the controls the demo shows: MaaS identity, API keys, quotas and rate limits, the separation of the `ai-admin` and `ai-developer` personas, and governed model access. Do not remove a working control to simplify.
- Accepted here: demo-value Secrets in Git under a `DEMO VALUES ONLY` header, cluster-admin for the Argo CD application controller, database passwords in environment variables. Never accepted: `privileged: true`, `hostPath`, container runtime sockets, wildcard RBAC outside Argo CD.
- A change to MaaS auth and keys, Authorino or Kuadrant policies, gateway routing, RBAC, NetworkPolicy, OAuth and identity, external model credentials, Dev Spaces workspace configuration or MCP integrations is security-sensitive: state its validation and risk in the PR.

## Commits and branches

- `main` is the trunk and Argo CD syncs from it. Use a feature branch for a change that spans stages, needs review, or touches `.agents/`, a tool bridge, an `AGENTS.md` or `CONTRIBUTING.md`.
- Commit messages are `type(scope): description` with a subject under 72 characters. Types: `feat`, `fix`, `docs`, `refactor`, `chore`, `ci`. The scope is the stage number, or the component for a cross-cutting change.
- Never force-push to `main` and never add a `Signed-off-by` trailer: a human signs off. The command guard blocks both.
- When a workaround, a limitation or a validated status changes, update `BACKLOG.md` in the same change.

## Change style

- Make the smallest change that does the job, in the patterns the repo already uses. Do not introduce a tool without a documented reason.
- Do not rename a resource casually: OpenShift and Argo CD objects depend on names.
- Do not remove a workaround or its documentation until the replacement behaviour is validated.

## Validation

Use the narrowest check that covers the change, and never report a check you did not run.

- Any change: `scripts/validate-stage-flow.sh` (offline: layout, Applications, component READMEs, shell syntax). Add `--live` with a cluster.
- One stage: its `validate.sh` (read-only; exit 0 pass, 1 fail, 2 ready but pending).
- The harness (`.agents/`, an `AGENTS.md`, a tool bridge): the gate list in the skill `maintain-rules-and-skills`.

If a change needs a live cluster and none is available, say: "Not validated against a live cluster. Static review only."

For a PR summary, use the skill `prepare-pr-summary`.

## Product documentation

Official Red Hat documentation is the product authority. Product skills link its sections and do not copy them. `.agents/references/red-hat-doc-map.yaml` holds, per product, the one documentation version, the Git pin it must match, and the routes from each book to a skill. `python3 .agents/tools/check-doc-links.py` checks links against it: `--versions` prints the pins, and `--upgrade <family>` prints the worklist for a new version. Do not invent a CR field, channel, version or anchor: confirm it in the documentation or with `oc explain`.

Read documentation through the `red-hat-documentation` MCP server (`redhat_docs_search`, `redhat_docs_fetch`), configured in `.mcp.json` and `.cursor/mcp.json` with Red Hat SSO on first use; docs.redhat.com often blocks automated fetches. A search result guides reading only: link the section at the map's version, never the version the search returned.

## Shared Skills

Skills live in `.agents/skills/<name>/SKILL.md`. If your tool does not list them, read the file from disk when a task matches a name below. `maintain-rules-and-skills` says what belongs in a skill, an `AGENTS.md`, a hook or a README. The two Cursor subagent stubs in `.cursor/agents/` give a review or an inspection its own context window; each points at a shared skill.

| Group | Prefix | Skills |
|-------|--------|--------|
| Project Structure | `project-*` | `maintain-rules-and-skills`, `prepare-pr-summary`, `project-demo-stage-authoring`, `project-documentation-authoring`, `project-red-hat-doc-skill-authoring`, `project-rhoai-doc-chapter-skill-authoring` |
| GitOps & Manifests |  | `review-gitops-change`, `gitops-move-applications` |
| Documentation |  | `update-demo-docs`, `demo-operations-docs` |
| Demo Environment |  | `validate-demo-step`, `rhoai-troubleshoot`, `inspect-cluster`, `manage-devspaces`, `manage-resources`, `resume-gpu-demo`, `run-guidellm-load-test`, `workaround-review` |
| RHOAI Platform | `rhoai-*` | `rhoai-architecture-overview`, `rhoai-release-and-support-posture`, `rhoai-platform-planning`, `rhoai-api-tiers`, `rhoai-self-managed-installation`, `rhoai-dsci-dsc-configuration`, `rhoai-distributed-workloads`, `rhoai-kueue-workload-management`, `rhoai-nvidia-gpu-accelerators`, `rhoai-hardware-profiles`, `rhoai-certificate-management`, `rhoai-observability`, `rhoai-logs-and-audit-records`, `rhoai-installation-troubleshooting`, `rhoai-uninstallation`, `rhoai-users-groups-access`, `rhoai-central-authentication-service`, `rhoai-dashboard-customization`, `rhoai-connection-types`, `rhoai-s3-object-storage-data`, `rhoai-project-workflows`, `rhoai-data-science-ide-workflows`, `rhoai-component-resource-customization`, `rhoai-basic-workbenches`, `rhoai-workbenches-custom-images`, `rhoai-model-serving-platform`, `rhoai-model-deployment`, `rhoai-maas-governance`, `rhoai-distributed-inference-llmd`, `rhoai-model-management-monitoring`, `rhoai-model-catalog-sources`, `rhoai-gen-ai-playground`, `rhoai-enterprise-rag`, `rhoai-model-registry`, `rhoai-model-registry-workflows`, `rhoai-llama-stack`, `rhoai-ai-pipelines`, `rhoai-mlflow`, `rhoai-evaluation`, `rhoai-guardrails-safety`, `rhoai-model-evaluation`, `rhoai-kfp-pipeline-authoring` |
| OpenShift Platform | `ocp-*` | `ocp-ai-workloads`, `ocp-authentication-identity-providers`, `ocp-cicd-builds`, `ocp-distributed-tracing`, `ocp-gitops-operator`, `ocp-image-registry-and-mirroring`, `ocp-ingress-gateway-routes`, `ocp-machine-management`, `ocp-node-feature-discovery`, `ocp-nodes`, `ocp-observability`, `ocp-security-rbac-scc`, `ocp-storage`, `ocp-web-console` |
| OpenShift Dev Spaces | `ocp-devspaces-*` | `ocp-devspaces-install`, `ocp-devspaces-admin`, `ocp-devspaces-user-guide` |
| OpenShift Lightspeed | `ocp-lightspeed-*` | `ocp-lightspeed-about`, `ocp-lightspeed-configure`, `ocp-lightspeed-troubleshoot` |
| OpenShift Pipelines | `ocp-pipelines-*` | `ocp-pipelines-install-config`, `ocp-pipelines-security`, `ocp-pipelines-cicd` |
| OpenShift Data Foundation | `odf-*` | `odf-storagecluster`, `odf-object-bucket-claims` |
| Connectivity Link | `rhcl-*` | `rhcl-mcp-gateway`, `rhcl-install`, `rhcl-configure`, `rhcl-observability`, `rhcl-troubleshoot`, `rhcl-update` |
| Migration Toolkit for Applications | `mta-*` | `mta-install`, `mta-lightspeed`, `mta-cli`, `mta-ui`, `mta-vscode`, `mta-rules` |
| Developer Hub | `rhdh-*` | `rhdh-about`, `rhdh-getting-started-navigate`, `rhdh-install-ocp`, `rhdh-upgrade`, `rhdh-configure`, `rhdh-customize`, `rhdh-authentication`, `rhdh-authorization`, `rhdh-git-integration`, `rhdh-techdocs`, `rhdh-develop`, `rhdh-telemetry`, `rhdh-dynamic-plugins-install`, `rhdh-dynamic-plugins-configure` |
| Hermes Agent | `hermes-*` | `hermes-kanban` |
| Agent Skills Standard | `agentskills-*` | `agentskills-authoring`, `agentskills-descriptions`, `agentskills-evaluation` |
| Assets & Miscellaneous |  | `red-hat-quick-deck` |
