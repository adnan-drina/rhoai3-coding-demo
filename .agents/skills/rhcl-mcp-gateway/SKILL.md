---
name: rhcl-mcp-gateway
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: rhcl
  docs-version: "1.4"
  skill-group: "Connectivity Link"
description: >
  Use only when proposing central MCP governance for this demo with the
  Connectivity Link MCP gateway (Technology Preview), which is not deployed:
  how an install, MCPServerRegistration, virtual servers and MCP auth policies
  would have to fit the repo. Do NOT use for the MCP servers Stage 060 runs
  today under the OpenShift AI MCP lifecycle operator (use the Stage 060
  READMEs) or MaaS Gateway policies (use rhcl-configure).
---

# Connectivity Link MCP gateway (not deployed)

Thin skill: the repo's position and the constraints an adoption must meet.
Product facts (CRs, fields, channels, listeners) come from the Connectivity
Link 1.4 MCP gateway books at task time; verify them there, not from memory.

## When to use

- Designing central MCP authentication, authorization or rate limiting.
- Comparing the MCP gateway with the per-server controls in Stage 060.
- Reviewing a proposed `MCPServerRegistration`, `MCPVirtualServer` or MCP
  AuthPolicy.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| The MCP gateway is not installed; MCP servers run under the OpenShift AI MCP lifecycle operator with per-server access control | `gitops/stages/060-agent-runtime-and-agentops/060-mcp-platform/README.md`, `gitops/stages/060-agent-runtime-and-agentops/060-agent-tools/README.md` (Gap rows) | [About the MCP gateway][about] |
| Central MCP governance is recorded as a blocked gap, not planned work | same READMEs, "Alignment with official guidance" | — |
| OpenShift AI 3.5 names the MCP gateway Operator as a prerequisite for MCP management in its MCP catalog guide | cited in the 060 READMEs | — |

## If adopted: repo constraints

| Constraint | Where | Official section |
|---|---|---|
| Record the decision in the owning stage README first; ship a new GitOps component with its own Argo CD Application, README (why/what/how, alignment table) and validate step | `.agents/rules/gitops.md`, `stages/<stage>/validate.sh` | [Install the MCP gateway][install] |
| Add the operator's channel and minimum as an `OPERATOR_POLICY` entry checked by `check_operator_policy` | `scripts/lib.sh` | [Install with OLM][olm] |
| Reuse the MaaS Gateway pattern (OpenShift Gateway controller, TLS terminate) rather than a second ingress design | `gitops/stages/040-governed-models-as-a-service/040-gateway-governance/gateway/` | [Create a Gateway][gateway], [Configure listeners][listeners] |
| Credentials never in Git: MCP credential Secrets are created at runtime | `AGENTS.md` (Security and privacy) | [Register an MCP server][register] |
| Use the existing platform Keycloak (RHBK) as the OIDC issuer, not a new identity provider | `gitops/stages/070-advanced-app-platform/070-identity/README.md` | [Authentication][authn] |
| Today's per-server controls (caller-token passthrough, Secret denial, local rate limit) are the baseline a gateway must not weaken | `gitops/stages/060-agent-runtime-and-agentops/060-agent-tools/README.md` | — |

## Pitfalls

- Technology Preview in 1.4, on a preview channel: no production SLA
  ([Technology Preview][tp]).
- `MCPServerRegistration.spec.prefix` replaced `toolPrefix` in 1.4: recreate
  old CRs, do not patch ([1.4 release notes][tp]).

## Official documentation (Connectivity Link 1.4)

| Topic | Section |
|---|---|
| What it is, architecture | [About the MCP gateway][about], [Architecture][arch] |
| Install (OLM, Gateway, listeners, extension CR, routes, isolated instances, verify) | [Install the MCP gateway][install] |
| Registration (in-cluster, external, virtual servers, Vault) | [Register MCP servers and create policies][register] |
| Authentication / authorization / revocation | [Authentication][authn], [Authorization][authz], [Revoke tool access][revoke] |
| Release status | [Technology Preview][tp] |

## Related skills

`rhcl-configure`, `rhcl-troubleshoot`, `ocp-authentication-identity-providers`.

[about]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/mcp_gateway/index#con-about-mcp-gateway_mcp-gateway-introduction
[arch]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/mcp_gateway/index#mcp-gateway-architecture_mcp-gateway-introduction
[install]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/install_the_mcp_gateway/index
[olm]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/install_the_mcp_gateway/index#proc-mcp-gateway-install-olm_mcp-gateway-install
[gateway]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/install_the_mcp_gateway/index#proc-config-mcp-gateway-gateway_mcp-gateway-install
[listeners]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/install_the_mcp_gateway/index#proc-config-mcp-gateway-listener_mcp-gateway-install
[register]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/register_mcp_servers_and_create_policies/index#proc-register-mcp-server_mcp-gateway-register-on-prem-servers
[authn]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/register_mcp_servers_and_create_policies/index#mcp-gateway-authentication
[authz]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/register_mcp_servers_and_create_policies/index#mcp-gateway-authorization
[revoke]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/register_mcp_servers_and_create_policies/index#mcp-gateway-revoke-mcp-server-tool-access
[tp]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/release_notes/index#rhcl-relnotes-tech-preview_rhcl-release-notes
