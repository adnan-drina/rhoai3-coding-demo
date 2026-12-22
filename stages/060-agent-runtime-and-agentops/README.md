# Stage 060: Agent Runtime And AgentOps

## Why This Matters

An AI coding agent does more than answer a prompt: it edits files, runs programs and calls services. Platform teams need a way to let developers bring useful agents without giving those agents unrestricted access to code, credentials or infrastructure.

AgentOps provides that operating boundary: controlled execution, identity, policy, lifecycle and evidence. Red Hat's [kernel-level agent security story](https://www.redhat.com/en/blog/beyond-container-boundaries-kernel-level-agent-security-red-hat-openshift-ai-35) explains why runtime enforcement complements model guardrails. Here, a standalone agent can retain its work while the developer closes the IDE, with access and background execution governed by the platform.

## Architecture

```mermaid
flowchart LR
    subgraph Runtime["Stage 060: AgentOps platform"]
        Control[Authenticated OpenShell control plane] --> OpenCode[Isolated OpenCode instance]
        Control --> Hermes[Isolated Hermes instance]
        OpenCode --> OpenCodeState[OpenCode state and scoped checkout]
        Hermes --> HermesState[Hermes state and separate checkout]
    end
    Client[Developer client] --> Control
    OpenCode --> MaaS[Existing governed MaaS]
    Hermes --> MaaS
    Runtime -. Explicit selected-call instrumentation .-> MLflow[Existing MLflow]
    Catalog[Existing Agent Catalog discovery] -. Verified runtime metadata .-> Runtime
```

- **New in this stage:** standalone agent hosting, policy-controlled execution and persistent lifecycle outside the IDE.
- **Already available:** model/agent discovery, governed model access, existing MCP services, evaluation and tracking.
- **Value of the integration:** a repeatable execution boundary for both OpenCode and Hermes, with project-scoped evidence and consumption.

## Demo

The demo shows the OpenShell gateway of RHOAI 3.6 hosting two agents in one project, **AI Agents** (`ai-agents`):
workspace `opencode` for the developer's OpenCode agent and workspace `hermes` for the administrator's Hermes agent.

**One-time setup (platform team).** Run `deploy.sh`. It installs the gateway and its dashboard with the documented
installer and creates both workspaces with their members. Agent sandboxes are not created by the script yet:
sandbox provisioning on the RHOAI 3.6 gateway is open in [BACKLOG.md](../../BACKLOG.md).

**Run the demo.**

1. Open the OpenShell dashboard (`https://dashboard-ai-agents.<apps-domain>`) and sign in with OpenShift as
   `ai-developer`. The workspace `opencode` is listed; `hermes` is not, because `ai-developer` is not a member.
   Sign in as `ai-admin` to see both: the administrator role spans every workspace.
2. Connect the CLI as the developer, following the documented procedure [Connect the OpenShell CLI to a
   gateway](https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/install-connect_the_openshell_cli_to_a_gateway):
   gateway `https://gateway-ai-agents.<apps-domain>:443`, issuer `https://<keycloak-host>/realms/openshell`, client
   `openshell-cli-ai-agents`, audience `openshell-api-ai-agents`, and the gateway CA from Secret
   `ai-agents/openshell-client-tls`. Then `openshell sandbox list --workspace opencode`.
3. Show the same sandboxes in the OpenShift AI dashboard under **AI hub → Agents**.

## What This Stage Adds

The platform provides:

- **Bring-your-own agents:** reproducible images and toolchains for standalone OpenCode and Hermes.
- **Controlled access:** runtime filesystem, process and network policies, with authenticated changes and approvals.
- **Persistent work:** logical agent state survives IDE restarts; approved background jobs remain bounded and cancellable.
- **Project isolation:** separate credentials, state and Git checkouts, with reviewed changes exchanged through Git.
- **Operational evidence:** security audit events and explicit selected-call MLflow tracing alongside existing MaaS usage.

OpenCode and Hermes both run in the AI Agents project.

The stage is four Argo CD Applications. Each component folder has a README with its object inventory, configuration choices and checks:

| Application | Purpose | Component README |
|---|---|---|
| `060-openshell-identity` | `openshell` realm in Red Hat build of Keycloak; the OIDC issuer the OpenShell gateway trusts | [openshell-identity](../../gitops/stages/060-agent-runtime-and-agentops/060-openshell-identity/README.md) |
| `060-openshell-runtime` | Agent Sandbox operator, the AI Agents project with the gateway's PostgreSQL, agent images and MaaS subscriptions; `deploy.sh` adds the OpenShell gateway and dashboard with the RHOAI 3.6 installer | [openshell-runtime](../../gitops/stages/060-agent-runtime-and-agentops/060-openshell-runtime/README.md) |
| `060-agent-tools` | OpenShift MCP Server 0.4 as read-only and read-write native MCPServers | [agent-tools](../../gitops/stages/060-agent-runtime-and-agentops/060-agent-tools/README.md) |
| `060-agent-console` | AgentOps view in the OpenShift AI dashboard, read-only for developers | [agent-console](../../gitops/stages/060-agent-runtime-and-agentops/060-agent-console/README.md) |

## What To Notice And Why It Matters

A policy written in a prompt is different from a denied operation enforced by the runtime. Demonstrate both allowed and denied actions, and connect them to their audit evidence. A stopped IDE is also different from a stopped agent: background work needs an explicit lifetime and cancellation policy.

Agent discovery does not host an agent, and aggregate model usage does not reveal every tool or planning step. Keep those responsibilities distinct when assessing safety and task success.

The gateway, its dashboard, its database and every sandbox share one project, **AI Agents** (`ai-agents`). Its
OpenShift project administrators are `rhods-admins`; developers get read-only discovery of its sandboxes. Inside the
gateway, the workspaces `opencode` and `hermes` separate the two agents: `ai-developer` is a user member of `opencode`,
and `ai-admin` holds the OpenShell administrator role and is an administrator member of `hermes`. Each agent owner has
a dedicated Qwen3.8-only MaaS subscription.

## How Red Hat And Open Source Make It Work

OpenShift supplies the execution and identity platform. OpenShell supplies sandbox controls and policy interfaces, while OpenCode and Hermes supply the agent workflows. Existing Models-as-a-Service governs inference, and existing MLflow retains explicitly instrumented evidence.

OpenShell is a Technology Preview in RHOAI 3.6. It is installed by the release-matched installer as two Helm releases
with Red Hat images; the RHOAI operator does not manage it. The Agent Catalog and the AgentOps dashboard view are
Developer Preview. Broader semantic guardrails, red-team campaigns and VM isolation are separate extensions.

## Trust Boundaries

The runtime must restrict each agent to its approved checkout, tools and service access. Validation must prove that an agent cannot approve its own permission expansion or read provider credentials from its runtime context. Independent verification remains outside its writable boundary. Traces require scoped access and redaction; no automatic capture of every MaaS, MCP or internal agent interaction is implied.

## Red Hat Products Used

- **Red Hat OpenShift Container Platform** provides the execution, identity and network foundations.
- **Red Hat OpenShift AI** supplies existing catalog discovery, governed inference, evaluation and tracking.
- **Red Hat OpenShift GitOps** reconciles the reviewed runtime configuration from Git.

## Open Source Projects To Know

OpenShell controls sandbox execution and access. OpenCode and Hermes run the development workflows; MLflow records selected instrumented evidence. These components have separate version and support boundaries.

## Deploy And Validate

`deploy.sh` deploys the four components in order: `060-openshell-identity`, `060-openshell-runtime` (then the
OpenShell installer and the workspaces `opencode` and `hermes`; this step needs `helm` 3.17.3 or later, `uv`, `kubectl`
and the OpenShell CLI 0.1.3 on `PATH`, see the [runtime README](../../gitops/stages/060-agent-runtime-and-agentops/060-openshell-runtime/README.md#how)), `060-agent-console` and `060-agent-tools`; `deploy.sh --component NAME` deploys one of them. It takes an optional `--revision REF` (default `GIT_REPO_BRANCH`, then `main`), checks that the stage source in your checkout matches that branch, runs each component's read-only preflight, applies its Application tracking the branch, starts a sync and waits, through `scripts/stage-apps.sh`. The four components sync manually by design (`gitops/AGENTS.md`): after a push they show OutOfSync until `deploy.sh` syncs them. `validate.sh` reports full-stage acceptance as pending by design; `validate.sh --component NAME` checks the runtime, the console, the MCP Lifecycle Operator (`mcp-lifecycle`) or the agent tools (which includes the `mcp-lifecycle` checks) alone.

The native MCP Lifecycle Operator is the RHOAI component `mcplifecycleoperator`, which the Stage 010 DataScienceCluster declares `Managed`; it exposes the native MCPServer API through the RHOAI operator. `deploy.sh --component 060-agent-tools` waits for it, and `bash ./stages/060-agent-runtime-and-agentops/validate.sh --component mcp-lifecycle` checks it alone. The MCP Catalog is Developer Preview; the lifecycle operator is Technology Preview.

The catalog's **OpenShift MCP Server 0.4** uses a pinned Red Hat image and a project-scoped native MCPServer. Its deployment policy retains the catalog's read-only core/config tools and denies Secret resources; it is token-less and in-cluster only (a request without a bearer acts as the bounded ServiceAccount `openshift-mcp-server-ro`, a caller's OpenShift token is forwarded and acts as the caller), while the read-write companion on its HTTPS Route requires each caller's token. The approved boundary is HTTPS at the public entrypoint and HTTP inside the cluster, including forwarded tokens; the operator's generated ingress policy permits cluster peers. Registry metadata is registered through the installed, version-coupled native MLflow API because this RHOAI 3.5.1 catalog does not include the adjacent Register action. A callable HTTPS endpoint is advertised only after runtime and caller-authorization checks pass. The earlier MCP service was retired on 2026-10-09.

For a protected Gen AI Studio connection, the native workflow is **Playground → MCP**, enter your own session access token, choose **Authorize**, then **View tools**. No shared token is stored in the Registry or server configuration. Use the **OpenShift-MCP** entry (no token needed) or **OpenShift-MCP-ReadWrite** (your token) in project **AI Coding Sandbox** (`demo-sandbox`); the legacy **OpenShift-MCP** entry was retired on 2026-10-09. Enter your own OpenShift token, not a model MaaS key.

On 2026-10-09, on the earlier NVIDIA development build of OpenShell, both agents passed owner-client access and
selected-task MLflow tracing (experiment `agent-runtime-traces`, workspace `ai-agents`). That build, its sandbox task
scripts and their qualification were replaced by the RHOAI 3.6 installer; they remain in git history. The agent images
are built by [images/](images/README.md) (`build-opencode.sh`, `build-hermes.sh`).

The catalog server is registered with native version **0.4.0** (catalog version **0.4**) and deployed with 13 read-only core/config tools. A second native MCPServer, `openshift-mcp-server-rw`, serves the same catalog image with `read_only = false` for callers who need to create, update, scale or delete resources; it keeps caller-token passthrough, the Secret denial and the HTTPS edge boundary, is published to Studio as **OpenShift-MCP-ReadWrite**, and every action is bounded by the caller's own RBAC. As `ai-admin` (the hosting project grants `admin` to the group `rhods-admins`), browse it under **AI hub → MCP servers → Registry** or **Deployments** in **MCP servers**. `ai-developer` (group `rhoai-developers`) has no access to this hosting project; developer Studio consumption uses the direct HTTPS endpoint with the developer's own session token and workload-project permissions. The read-write HTTPS endpoint requires your OpenShift token; the read-only endpoint is in-cluster and token-less. Direct Studio publication uses the documented global discovery ConfigMap and per-session authorization. MCP Gateway aggregation and governance remain separately blocked; this direct connection does not use MaaS API keys or model quotas.

For console discovery only, deploy the separate `060-agent-console` component with `bash ./stages/060-agent-runtime-and-agentops/deploy.sh --component 060-agent-console`, then run `bash ./stages/060-agent-runtime-and-agentops/validate.sh --component 060-agent-console`. Stage 010 declares the Developer Preview AgentOps view (`agentOps: true`); this component permits `rhoai-developers` to read Services and Sandboxes in `ai-agents`. Launch and lifecycle remain in the OpenShell dashboard and CLI. The generic console creation wizard is not qualified and receives no Sandbox creation permission from this component.

Qualification of agent sandboxes on the RHOAI 3.6 gateway (OpenCode and Hermes with governed model access, policy
denials, persistence) is open; see [BACKLOG.md](../../BACKLOG.md). The results recorded for the earlier development build
do not carry over.

## References

- [Red Hat: kernel-level agent security](https://www.redhat.com/en/blog/beyond-container-boundaries-kernel-level-agent-security-red-hat-openshift-ai-35)
- [RHOAI 3.6 release notes](https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/whats_new-red_hat_openshift_ai_3_6_release_notes)
- [RHOAI 3.6: Installing OpenShell](https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/install-openshell_installing-openshell)
- [RHOAI 3.6: Run agents with OpenShell](https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-run_agents_with_openshell)
- [OpenCode server](https://opencode.ai/docs/server/)
- [Hermes agent API](https://hermes-agent.nousresearch.com/docs/user-guide/features/api-server)

## Next Stage

[Stage 070: Advanced Application Platform](../070-advanced-app-platform/README.md) provides developer workspaces, portal and delivery services, including the GitLab integration. The AgentOps runtime can be qualified independently, then integrated with these developer clients.

After the catalog runtime is ready, publish its Studio entries by running Stage 040 again (an idempotent redeploy at its revision), and check them with its validator:

```bash
./stages/040-governed-models-as-a-service/deploy.sh
./stages/040-governed-models-as-a-service/validate.sh
```

The Stage040 Application delegates the exact `OpenShift-MCP` and `OpenShift-MCP-ReadWrite` data fields in Git. No other discovery fields or playground state change. The private ownership journal is keyed by the current ConfigMap UID; keep it for idempotent repeat publication. Regular Stage040 deployment defers when the separately owned catalog runtime is absent.

Catalog publication and qualification require the Stage 040 and Stage 060 Applications Synced and Healthy at `GIT_REPO_BRANCH`. Metadata connection and tool listing prove bearer-header transport; the server's opaque-token mode validates caller authority when an actual Kubernetes resource is requested. A nonempty invalid bearer must be denied on that resource call, not inferred invalid from metadata discovery.

Operator installation uses native Automatic approval on the selected channels. Historical CSVs shown here are qualified baselines, not immutable future installation pins. See [Fresh operator deployment](../../docs/OPERATIONS.md#fresh-operator-deployment) for compatible-version checks, rolling-channel limits and the standard cluster-credential prerequisite.
