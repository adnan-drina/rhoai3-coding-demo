# OpenShell agent runtime (`060-openshell-runtime`)

This Application holds what Git owns of the Stage 060 agent runtime: the Red Hat build of Agent Sandbox operator, the
one project **AI Agents** (`ai-agents`) with the PostgreSQL database of the OpenShell gateway, the images and MaaS
subscriptions of the standalone OpenCode and Hermes agents, and the MLflow trace permission. The OpenShell gateway and
its dashboard are installed into the same project by the documented RHOAI 3.6 installer, which
`stages/060-agent-runtime-and-agentops/deploy.sh` runs after this Application is Healthy. One gateway serves two
workspaces, `opencode` and `hermes`; a workspace is a gateway object, not a project [3].

| | |
|---|---|
| Argo CD Application | `060-openshell-runtime` ([manifest](../../../applications/060-openshell-runtime.yaml)) |
| Deployed by | [`stages/060-agent-runtime-and-agentops/deploy.sh`](../../../../stages/060-agent-runtime-and-agentops/deploy.sh) `--component 060-openshell-runtime` (also part of a full `deploy.sh` run) |
| Validated by | [`validate.sh --component 060-openshell-runtime`](../../../../stages/060-agent-runtime-and-agentops/validate.sh): Application reconciled, operator CSV, Sandbox API, PostgreSQL, installer state and the two Deployments. `deploy.sh` reads the workspaces and their members back through the CLI. |
| Sync | Manual (documented exception in `gitops/AGENTS.md`). The script sets `targetRevision` to the selected ref (the branch `GIT_REPO_BRANCH`, or the `--revision` ref) and starts a sync through `scripts/stage-apps.sh`. Annotation `compare-options: ServerSideDiff=true`. |
| Depends on | `060-openshell-identity` (realm `openshell`, the dashboard and bootstrap clients). Stage 040 MaaS (`MaaSSubscription` API, model `internal-models/qwen3-8-27b`). Stage 010 MLflow (`mlflow.kubeflow.org` authorization). Group `rhods-admins` (Stage 010). The `redhat-operators` catalog with package `agent-sandbox-operator`. |
| Used by | `060-agent-console` (needs this Application Healthy and the Sandbox CRD). Agent sandboxes in `ai-agents`, created through the gateway. The MLflow experiment `agent-runtime-traces`. |

## Why

RHOAI 3.6 ships OpenShell as a Technology Preview with a release-matched installer: two Helm releases, the gateway
and its dashboard, with Red Hat images pinned by digest; the RHOAI operator does not manage them [1], [4]. The
installer does not provision PostgreSQL, the identity provider or the Agent Sandbox operator: they are prerequisites
[2]. This Application provides those prerequisites from Git; `deploy.sh` runs the installer.

| Installer default or example [4], [6] | This component | Reason |
|---|---|---|
| Namespace from the config example (`openshell-team`) | `ai-agents`, created by Argo CD with the label `openshell.ai/installer: odh-dashboard` | One project for the gateway, the dashboard and the agents. The label marks a new, empty namespace as created for the installer, so reruns need no `--adopt-existing` [6]. The namespace is also a dashboard project (`opendatahub.io/dashboard`), which the upstream README warns against for an existing project; here it is new and only `rhods-admins` administer it. |
| PostgreSQL 15 or later, your choice [2]; the development example uses a PostgreSQL 18.4 Deployment [6] | `openshell-db` StatefulSet with the repository's pinned `rhel9/postgresql-16` image, 5Gi retained claim | The repository's database pattern (`040-maas-database`, `010-mlflow`). In-namespace plaintext transport, as for MLflow and MaaS. |
| The installer runs from a checkout | `deploy.sh` downloads `install.py`, `agent_telemetry.py` and the RHOAI 3.6 config example from the pinned commit in [`installer.json`](installer.json), checks each SHA-256 and changes only namespace, issuer and client IDs | Reproducible input without a vendored copy; the image digests stay those of the release example. |

The Helm releases are not Argo CD objects. That deviates from the repository's single-owner rule on purpose: the
documented install path is the installer, and its state ConfigMap `openshell-installer` records what it owns.

## What

`oc kustomize` renders 16 objects.

### `operator/`: Agent Sandbox operator

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| Namespace | `agent-sandbox-system` | — | Wave -30. The installer's default operator namespace (`agent_sandbox_namespace`). |
| OperatorGroup | `agent-sandbox` | `agent-sandbox-system` | AllNamespaces. Wave -20. |
| Subscription | `agent-sandbox-operator` | `agent-sandbox-system` | Channel `stable` (1.0 or later, as the prerequisites require [2]), `redhat-operators`, `installPlanApproval: Automatic`, no `startingCSV`. Wave -20. |

### `project/`: the AI Agents project

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| Namespace | `ai-agents` | — | Display name **AI Agents**, labels `opendatahub.io/dashboard` and `openshell.ai/installer: odh-dashboard`. Wave -30, `Delete=false,Prune=false`. |
| RoleBinding | `rhods-admins-ai-agents-admin` | `ai-agents` | ClusterRole `admin` for group `rhods-admins`. Wave -20. |

### `database/`: gateway PostgreSQL

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| Service | `openshell-db` | `ai-agents` | Port 5432. Wave 0. |
| StatefulSet | `openshell-db` | `ai-agents` | `registry.redhat.io/rhel9/postgresql-16` by digest, credentials from Secret `openshell-db-credentials`, `pg_isready` probes, 5Gi claim from the default StorageClass. Wave 0, `Prune=false,Delete=false`. |

### `images/`, `hermes-images/`: agent images

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| ImageStream | `opencode-runtime` | `ai-agents` | Receives `opencode-runtime:1.18.16` from the BuildConfig below; no spec tags. `Delete=false,Prune=false`. |
| BuildConfig | `opencode-runtime` | `ai-agents` | Binary Docker build [9] to `opencode-runtime:1.18.16`; started by [`images/build-opencode.sh`](../../../../stages/060-agent-runtime-and-agentops/images/README.md). |
| ImageStream, BuildConfig | `hermes-runtime-api` | `ai-agents` | Binary Docker build to `hermes-runtime-api:0.20.5-api`; started by [`images/build-hermes.sh`](../../../../stages/060-agent-runtime-and-agentops/images/README.md). ImageStream `Delete=false,Prune=false`. |

All at wave 10. Sandboxes run in `ai-agents`, the project of the ImageStreams, so no pull Role is needed.

### `opencode/`, `hermes/`: agent model access

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| MaaSSubscription | `opencode-developer-qwen38` | `models-as-a-service` | Owner `ai-developer` (member of workspace `opencode`), only `internal-models/qwen3-8-27b`, 100,000 tokens per hour, priority 135, cost metadata. Wave 18, `SkipDryRunOnMissingResource=true`. |
| MaaSSubscription | `hermes-private-qwen38`, `opencode-private-qwen38` | `models-as-a-service` | The same scope for owner `ai-admin`, priority 130 / 140. Stage 040's showback catalog names both. |

### `client-traces/`: selected-call tracing

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| Role, RoleBinding | `agent-trace-experiments`, `ai-admin-agent-trace-experiments` | `ai-agents` | `mlflow.kubeflow.org` `experiments` get/list/create/update for group `rhods-admins` (the binding keeps its `ai-admin-` name). |

### `installer.json`: installer pins (not a cluster object)

Source repository and commit, the SHA-256 of each downloaded file, the release config example, the chart versions it
names (gateway 0.1.3, dashboard 0.1.5), the matching OpenShell CLI (0.1.3) and the minimum Helm version (3.17.3) [2].

### Not in Git

| Object | Owner |
|---|---|
| Secret `openshell-db-credentials` (user, password, database, URI) | `deploy.sh`, before the database first starts; reused, never rotated |
| Helm releases `openshell` and `openshell-dashboard`: Deployments, Services, passthrough gateway Route, edge dashboard Route, chart NetworkPolicies | The installer [3], [4] |
| Secrets `openshell-gateway-db`, `openshell-dashboard-oidc`, `openshell-server-tls`, `openshell-client-tls`, `openshell-jwt-keys`, `openshell-credential-storage-key-encryption-key`; ConfigMaps `openshell-oidc-ca`, `openshell-installer` | The installer and the gateway chart |
| Workspaces `opencode` (member `ai-developer`, user) and `hermes` (member `ai-admin`, admin) | `deploy.sh`, through the gateway API with the CLI |
| Operator CSV, `agent-sandbox-controller`, Sandbox CRDs (`agents.x-k8s.io`, `extensions.agents.x-k8s.io`) | OLM / Agent Sandbox bundle |
| Sandboxes and their pods and claims in `ai-agents` | Gateway and Agent Sandbox controller |

## How

`deploy.sh --component 060-openshell-runtime`:

1. Checks the operator channel against `OPERATOR_POLICY` and the catalog (`check_operator_policy`), and that
   `060-openshell-identity` has written `keycloak/openshell-auth`.
2. Applies and syncs this Application, creates `openshell-db-credentials` once the namespace exists, waits for Synced
   and Healthy, then for the operator CSV `Succeeded`.
3. Runs the installer from a private temporary directory: the pinned files, the release example with this cluster's
   namespace, issuer (`https://<keycloak>/realms/openshell`), dashboard client `openshell-dashboard-ai-agents`,
   audience `openshell-api-ai-agents` and CLI client `openshell-cli-ai-agents`; the database URI, the dashboard client
   secret and the ingress CA as owner-only files. Then waits for both Deployments to roll out [4].
4. Registers the gateway in a private CLI profile with the gateway CA from `openshell-client-tls` [12], signs in with
   the bootstrap client's client-credentials grant [7], and creates or confirms the two workspaces and their members.

Workstation tools: `helm` 3.17.3 or later, `uv` (the installer runs on Python 3.12), `kubectl`, `oc`, `openssl`,
`curl`, `base64` and the OpenShell CLI 0.1.3 on `PATH` (or `RHOAI_STAGE060_OPENSHELL_CLI`) [2]. The Helm charts come
from `ghcr.io` and `quay.io`, the images from `registry.redhat.io`.

Design decisions:

- **Agent trace relay.** Needs OpenShell 0.1.6-rhaiv.3 or later; with gateway 0.1.3 the installer skips it and warns.
- **Upgrade.** A new RHOAI release changes `installer.json` (commit, checksums, config example); `deploy.sh` reruns the
  installer, which upgrades both releases in place. Back up the key-encryption-key Secret with the database [6].
- **Removal.** `helm uninstall` of both releases, then the Application; the namespace, the database and its claim are
  `Delete=false`.

## Validation

```bash
./stages/060-agent-runtime-and-agentops/validate.sh --component 060-openshell-runtime
oc rollout status deployment/openshell -n ai-agents   # readiness as in [14]
oc rollout status deployment/openshell-dashboard -n ai-agents
helm list -n ai-agents
```

## Alignment with official guidance

| Topic | Official guidance (link) | This repository | Status |
|---|---|---|---|
| Support level | OpenShell is Technology Preview in RHOAI 3.6 [1] | Stage README states Technology Preview | Aligned |
| Install method | Release-matched installer; gateway and dashboard Helm releases; not managed by the RHOAI operator [4] | `deploy.sh` runs the pinned installer with the release config example | Aligned |
| Images | Red Hat images by digest from the release config [4] | Digests from the checksummed release example, unchanged | Aligned |
| Agent Sandbox operator | Red Hat build of Agent Sandbox Operator 1.0 or later [2] | `stable` channel, Automatic | Aligned |
| Database | PostgreSQL 15 or later, reachable from the namespace, separate from sandbox storage [2] | PostgreSQL 16 StatefulSet in `ai-agents`, own claim | Aligned |
| Topology | One gateway per namespace with its dashboard; workspaces are gateway resources [3] | One gateway in `ai-agents`, workspaces `opencode` and `hermes` | Aligned |
| Identity | Keycloak API, dashboard and CLI clients, realm roles `openshell-admin` and `openshell-user` [5] | As documented, plus the bootstrap client (see `060-openshell-identity`) | Aligned |
| Ownership | n/a | Helm releases outside Argo CD | Deviation (justified: documented install path) |
| Agent sandboxes | Created in a workspace through the gateway CLI or dashboard [13] | Not provisioned by `deploy.sh`; provisioning on the 3.6 gateway is open in `BACKLOG.md` | Gap |
| OpenCode | OpenCode deployment is Technology Preview with MLflow tracing [1] | Built image 1.18.16, Qwen 3.8 via MaaS | Aligned (own build, not the Red Hat-provided image) |
| MLflow authorization | `experiments` pseudo-resource in `mlflow.kubeflow.org` covers runs and traces [8] | Project-wide Role for group `rhods-admins` in `ai-agents` | Aligned |
| MaaS access | Subscriptions grant per-model token limits [10] | One subscription per agent owner, Qwen 3.8 only | Aligned |
| Install approval | OLM Automatic or Manual approval strategy [11] | Automatic, repository policy for fresh installs | Aligned |

## References

1. Red Hat OpenShift AI 3.6, Release notes, "Technology Preview features". https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/whats_new-red_hat_openshift_ai_3_6_release_notes
2. Red Hat OpenShift AI 3.6, "OpenShell installation prerequisites". https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/install-openshell_installation_prerequisites
3. Red Hat OpenShift AI 3.6, "OpenShell deployment topology". https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/install-openshell_deployment_topology
4. Red Hat OpenShift AI 3.6, "Installing OpenShell". https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/install-openshell_installing-openshell
5. Red Hat OpenShift AI 3.6, "Configure OpenShell user roles and client scopes in Keycloak". https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/install-configure_openshell_user_roles_and_client_scopes_in_keycloak
6. opendatahub-io/openshell, RHOAI installer README at the pinned commit (upstream). https://github.com/opendatahub-io/openshell/blob/60dc47414de05264a3c4b045e284cb2d8cde5c5e/deploy/rhoai/README.md
7. OpenShell v0.1.3, "Gateway authentication" (client-credentials mode) (upstream). https://github.com/ai-openshell/openshell/blob/e1f3c82caa3ed3b65de22889ae7ef32a774878ef/docs/how-it-works/gateways/authentication.mdx
8. Red Hat OpenShift AI Self-Managed 3.6, Install and configure MLflow, "RBAC model for MLflow API usage". https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-install_and_configure_mlflow
9. OpenShift Container Platform 5.0, "Build inputs" (binary source). https://docs.redhat.com/en/documentation/openshift_container_platform/5.0/develop-builds_define_build_inputs
10. Red Hat OpenShift AI 3.6, "Manage MaaS subscriptions and access". https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/configure-managing_maas_subscriptions_dashboard
11. OpenShift Container Platform 5.0, "Install from the software catalog by using the CLI" (approval strategy). https://docs.redhat.com/en/documentation/openshift_container_platform/5.0/extend-olm_installing_from_software_catalog_using_cli_admin
12. Red Hat OpenShift AI 3.6, "Connect the OpenShell CLI to a gateway". https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/install-connect_the_openshell_cli_to_a_gateway
13. Red Hat OpenShift AI 3.6, "Run agents with OpenShell". https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-run_agents_with_openshell
14. Red Hat OpenShift AI 3.6, "Verify the OpenShell deployment". https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/install-verify_the_openshell_deployment
