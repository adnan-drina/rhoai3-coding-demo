# AgentOps console (`060-agent-console`)

This Application lets developers read, in the AgentOps view of the OpenShift AI dashboard, the agent `Sandbox`
resources and Services in the **AI Agents** project (`ai-agents`), where the one OpenShell gateway runs every
sandbox. It is discovery only: agents are started, stopped and deleted through the OpenShell dashboard or CLI
(`060-openshell-runtime`), never from the OpenShift AI console.

| | |
|---|---|
| Argo CD Application | `060-agent-console` ([manifest](../../../applications/060-agent-console.yaml)) |
| Deployed by | [`stages/060-agent-runtime-and-agentops/deploy.sh --component 060-agent-console [--revision REF]`](../../../../stages/060-agent-runtime-and-agentops/deploy.sh --component 060-agent-console) (own deploy script) |
| Validated by | [`stages/060-agent-runtime-and-agentops/validate.sh --component 060-agent-console`](../../../../stages/060-agent-runtime-and-agentops/validate.sh --component 060-agent-console) (Application Synced and Healthy at the tracked ref; `agentOps` is `true`; `ai-developer` can get/list Sandboxes and Services in `ai-agents` and cannot create or delete Sandboxes there) |
| Sync | Manual (documented exception in `gitops/AGENTS.md`). The script sets `targetRevision` to the selected ref (the branch `GIT_REPO_BRANCH`, or the `--revision` ref) and starts a hook-strategy sync through `scripts/stage-apps.sh`. Sync option `RespectIgnoreDifferences=true`. |
| Depends on | `060-openshell-runtime` Synced and Healthy, with the `sandboxes.agents.x-k8s.io` CRD established and project `ai-agents` present. `010-rhoai-platform` declaring `agentOps: true` in `odh-dashboard-config`. |
| Used by | Dashboard users in the groups `rhods-admins` and `rhoai-developers`, the personas `ai-admin` and `ai-developer` (AgentOps / agent deployments view). |

## Why

OpenShift AI 3.5 can list running agent deployments in the dashboard; they are OpenShell-managed `Sandbox` custom
resources, shown with name and status per namespace (Developer Preview) [1]. The view is behind the dashboard flag
`spec.dashboardConfig.agentOps` (Developer Preview, default `false`) [2]. A user sees only what Kubernetes RBAC lets them
read. In RHOAI 3.6 a workspace is a gateway object, not a project [4], and sandbox pods run in the installation
namespace (the verification procedure inspects them there [5]). So the per-workspace split happens in the gateway, and this component gives developers read access to the
one project.

The view is kept apart from the runtime because it has a different risk: the runtime component carries the gateway's
write permissions, while this one must never grant a human Sandbox create or delete rights. The generic console
creation wizard is not qualified with the hardened OpenShell launch path, so no create permission is given.

The `OdhDashboardConfig` is owned by Stage 010, which declares `agentOps: true`. This component adds only the read
access, so the shared object keeps one owner.

## What

### `console-discovery/`: read access in `ai-agents`

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| Role | `agent-discovery-readers` | `ai-agents` | get/list on `agents.x-k8s.io` `sandboxes` and core `services`. Wave 5. |
| RoleBinding | `agent-discovery-readers` | `ai-agents` | Binds the Role to group `rhoai-developers`. Wave 5. |

Stage 010 `deploy.sh` adds `RHOAI_ADMIN_USER` to `rhods-admins` and `RHOAI_DEVELOPER_USER` to `rhoai-developers`.
`rhods-admins` read the project through the `admin` binding in `060-openshell-runtime`.

## How

- **Dashboard flag.** Stage 010 declares `agentOps: true`. `stages/060-agent-runtime-and-agentops/deploy.sh --component 060-agent-console`
  checks the live value before any write.
- **Guards.** The script selects the ref (`stage-apps.sh select`: the stage source in the checkout equals what the
  repository serves for the ref), requires the runtime Application to be
  Healthy and Synced and the Sandbox CRD to be established, and refuses foreign-owned objects with the same names.
- **Least privilege.** Read verbs only, two resources, one group. Developers see every sandbox in the project, the
  Hermes sandbox included; sandbox lifecycle and file access stay in the OpenShell API, where the gateway checks
  workspace membership.
- **Pruning** this Application removes the Roles and RoleBindings; the `agentOps` flag stays with Stage 010.
- **No secrets, no cluster-specific values.**

## Validation

`stages/060-agent-runtime-and-agentops/validate.sh --component 060-agent-console` (read-only; uses `oc auth can-i --as`). By hand:

```bash
oc get odhdashboardconfig odh-dashboard-config -n redhat-ods-applications -o jsonpath='{.spec.dashboardConfig.agentOps}{"\n"}'
oc auth can-i list sandboxes.agents.x-k8s.io -n ai-agents --as=ai-developer
```

Expect `true` and `yes`. The validator does not prove that a running agent appears in the browser.

## Alignment with official guidance

| Topic | Official guidance (link) | This repository | Status |
|---|---|---|---|
| Feature flag | `spec.dashboardConfig.agentOps`, Developer Preview, default `false` [2] | `true` in the Stage 010 dashboard configuration | Aligned |
| What the view shows | Running agents as OpenShell-managed `Sandbox` CRs per namespace [1] | Read access to `sandboxes` in the gateway namespace | Aligned |
| Access model | Default `view` role sees most objects in a project; `admin` can modify them [3] | Custom Role with get/list on two resources | Aligned (narrower than `view`) |
| Support level | Developer Preview [1], [2] | Stated in the stage README | Aligned |
| GitOps ownership | n/a | The flag is declared by Stage 010; this component holds only RBAC | Aligned |
| Coverage | Sandboxes of all workspaces of a gateway share its namespace [4], [5] | Developers can list every sandbox in `ai-agents`, not only those of workspace `opencode` | Deviation (justified: discovery only; workspace isolation is enforced by the gateway) |

## References

1. Red Hat OpenShift AI 3.6, Release notes, "Developer Preview features" (View running agent deployments in the dashboard). https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/whats_new-red_hat_openshift_ai_3_6_release_notes
2. Red Hat OpenShift AI 3.6, "Customize the dashboard configuration" (dashboard configuration options). https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/configure-customizing_the_dashboard
3. OpenShift Container Platform 5.0, "RBAC overview". https://docs.redhat.com/en/documentation/openshift_container_platform/5.0/secure-security_rbac_overview
4. Red Hat OpenShift AI 3.6, "OpenShell deployment topology". https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/install-openshell_deployment_topology
5. Red Hat OpenShift AI 3.6, "Verify OpenShell on a restricted network" (sandbox pod `default--verify-01` in the installation namespace). https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/install-verify_openshell_on_a_restricted_network
