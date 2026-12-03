---
name: mta-lightspeed
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: mta
  skill-group: "Application Modernization"
description: >
  Use when changing or debugging MTA model access: the Tackle kai_llm_* and
  agentic_* fields, the kai-api-keys MaaS key and its rotation, the
  konveyor.io Gateway maas-qwen for native Agents, the disabled Solution
  Server, or Developer Lightspeed agent mode in Stage 140 workspaces.
---

# MTA model access: Developer Lightspeed and native Agents

MTA has three AI paths here, and all of them call a private model through MaaS: the Developer Lightspeed proxy in the Hub, the native Agents in the Hub, and agent mode in a Stage 140 workspace. The Hub paths live in `gitops/stages/070-advanced-app-platform/070-mta/`; short paths below are relative to that folder, and its `README.md` explains the design for people.

## When to use

- A change to the AI fields of `mta-instance/tackle.yaml`, or to `jobs/configure-ai.yaml` or `jobs/configure-ai.py`.
- The `llm-proxy` or a native Agent cannot reach the model, or the key in `kai-api-keys` is refused or must be rotated.
- A Stage 140 workspace reports no connection to the model.
- Someone proposes to turn the Solution Server on.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| The proxy and the Gateway name the same model, by its MaaS canonical id | `mta-instance/tackle.yaml` (`kai_llm_model`), `jobs/configure-ai.yaml` (Gateway `spec.model.name`) | [Enable the proxy in Tackle][proxy], [Gateway configuration][gwconf] |
| The Lightspeed proxy is on, with provider `openai` | `mta-instance/tackle.yaml` (`kai_llm_proxy_enabled`, `kai_llm_provider`) | [Enable the proxy in Tackle][proxy], [Provider settings][provider] |
| The Solution Server is off. The proxy stays on so that the operator keeps `kai-db` and its volume | `mta-instance/tackle.yaml` (`kai_solution_server_enabled`) | [Solution Server][ss] |
| Native Agents are on and steering is off. The Agent Sandbox controller they need comes from Stage 060 | `mta-instance/tackle.yaml` (`agentic_enabled`, `agentic_steer_enabled`), `gitops/stages/060-agent-runtime-and-agentops/060-openshell-runtime/` | [Enable agents in Tackle][enable], [Agent prerequisites][prereq] |
| Gateway `maas-qwen` reads its key from `kai-api-keys`, key `OPENAI_API_KEY`: one Secret for both paths, not the Secret of the documented example | `jobs/configure-ai.yaml` (`spec.credentialRef`) | [Gateway secret][gwsecret] |
| Git holds no real endpoint: the Gateway carries a placeholder and the Tackle CR omits the field. Hook `configure-mta-ai` writes both after the Gateway is applied: Tackle `kai_llm_baseurl` with `/v1`, Gateway `spec.endpoint` as the bare origin. Argo CD ignores both fields | `jobs/configure-ai.py`, `gitops/applications/070-mta.yaml` (`ignoreDifferences`) | [Enable the proxy in Tackle][proxy], [Gateway configuration][gwconf] |
| The key belongs to ServiceAccount `mta-maas-provisioner` and subscription `mta-migration-ai`. The hook keeps a key that MaaS reports active and mints one otherwise. A foreign owner, a foreign subscription or an unknown status stops it before it mints or revokes | `jobs/configure-ai.py`, `jobs/configure-ai.yaml` (`MaaSSubscription`, `MaaSAuthPolicy`; the token limit is there) | [Model secret][secret]; MaaS objects: see `rhoai-maas-governance` |
| Private hosting is the answer to code leaving the organization: every request goes to the MaaS Gateway | `jobs/configure-ai.py` (endpoint from `maas-default-gateway`) | [Self-managed hosting][selfhost] |
| Git declares only the Gateway. Agents, skills and workflows made in the Hub UI are not in Git | `jobs/configure-ai.yaml` | [Agents, skills and workflows][skills] |
| A Stage 140 workspace uses agent mode without the proxy and without a Hub. The devfile passes the developer's MaaS key as `OPENAI_API_KEY`, and its postStart command `mta-provider-settings` writes the provider file at every start. The key is never written to a file | `gitops/stages/070-advanced-app-platform/070-rhdh/templates/migrate-with-mta/skeleton/devfile.yaml` | [Agent mode][agentmode], [Provider settings][provider] |

## Procedure

1. Change the Tackle fields, the Gateway or the hook in Git. Never write an endpoint or a key into Git.
2. Validate. The Stage 070 validator sends no inference request:

   ```bash
   ./stages/070-advanced-app-platform/validate.sh    # steps for native Agents, the Lightspeed proxy and the Solution Server
   ./stages/140-mta-assisted-migration/validate.sh --project NAME    # a Stage 140 workspace and its model access
   ```

3. Read back, read-only. Never print the key:

   ```bash
   oc get tackle mta -n openshift-mta -o jsonpath='{.spec.kai_llm_baseurl}{"\n"}'
   oc get gateways.konveyor.io maas-qwen -n openshift-mta -o jsonpath='{.spec.endpoint}{"\n"}'
   oc get deployment llm-proxy agentic-controller -n openshift-mta
   oc get maassubscription,maasauthpolicy mta-migration-ai -n models-as-a-service
   ```

4. Rotate the key with `stages/070-advanced-app-platform/credentials/rotate.sh mta`; the `README.md` beside it gives the arguments. Rotation authenticates as `mta-maas-provisioner`, so that ServiceAccount must stay.
5. To cut the proxy off in an emergency, follow [Disable the proxy][shutcli] and change the value in Git too. Without the Git change, self-heal turns the proxy on again.

## Pitfalls

- Lightspeed takes an API base that ends in `/v1`; the native Gateway endpoint must be the bare origin, because the controller appends `/v1/models` itself. One value used for both gives `/v1/v1/models`. The validator compares exact values: `docs/TROUBLESHOOTING.md#mta-83-solution-server-crashes-or-its-agentic-controller-oomkills`.
- Keep the hook one sync wave after the Gateway. In the same wave Argo CD can apply the placeholder endpoint after the hook has patched it.
- The Secret holds `OPENAI_API_KEY` and `MAAS_KEY_ID` only, the base URL is in the Tackle CR, and the hook is `configure-mta-ai`: `docs/TROUBLESHOOTING.md#red-hat-developer-lightspeed-for-mta-cannot-call-maas`. That runbook's names and commands were corrected from Git; whether `llm-proxy` needs a restart after a key change is not verified on a cluster.
- The Solution Server image fails at start (a missing Python dependency, a vendor defect). Do not turn it on to reproduce the crash. Native Agents do not need it, and the validator reports it as deferred.
- A failed chat while the model is scaled to zero is not a configuration fault. Check the model first.
- Stage 140: when the extension reports no connection to the model, it loaded the sample provider file, or `OPENAI_API_KEY` is the literal `$(MAAS_API_KEY)` because the Secret `workspace-maas-credentials` is not mounted: `docs/TROUBLESHOOTING.md#mta-analysis-view-reports-failed-to-establish-connection-to-the-model`.

## Official documentation

| Topic | Section |
|---|---|
| Lightspeed proxy | [Model secret][secret], [Enable the proxy in Tackle][proxy], [Provider settings][provider] |
| Solution Server and agent mode | [Solution Server][ss], [Agent mode][agentmode] |
| Data protection | [Self-managed hosting][selfhost] |
| Emergency shutdown | [Disable the proxy][shutcli], [Re-enable the proxy][reenable] |
| Native Agents | [Agent prerequisites][prereq], [Enable agents in Tackle][enable], [Gateway secret][gwsecret], [Gateway configuration][gwconf], [Agents, skills and workflows][skills], [Troubleshooting agents][ts] |

## Related skills

`mta-install` (operator, Tackle auth and storage, controller memory), `mta-vscode` (workspace images, extensions and settings), `rhoai-maas-governance` (subscriptions, keys and the MaaS Gateway).

[ss]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/html-single/configuring_and_using_red_hat_developer_lightspeed_for_mta/index#solution-server_dl-context
[agentmode]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/html-single/configuring_and_using_red_hat_developer_lightspeed_for_mta/index#enabling-agent-mode_agent-ai
[secret]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/html-single/configuring_and_using_red_hat_developer_lightspeed_for_mta/index#tackle-llm-secret_getting-started
[proxy]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/html-single/configuring_and_using_red_hat_developer_lightspeed_for_mta/index#tackle-enable-llm-proxy_getting-started
[selfhost]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/html-single/configuring_and_using_red_hat_developer_lightspeed_for_mta/index#ip-protection-mitigation_configuring-llm
[provider]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/html-single/configuring_and_using_red_hat_developer_lightspeed_for_mta/index#llm-provider-settings_configuring-llm
[shutcli]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/html-single/configuring_and_using_red_hat_developer_lightspeed_for_mta/index#disable-llm-proxy-cli_assembly-emergency-llm-proxy-shutdown
[reenable]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/html-single/configuring_and_using_red_hat_developer_lightspeed_for_mta/index#reenable-llm-proxy_assembly-emergency-llm-proxy-shutdown
[prereq]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/html-single/configuring_and_managing_the_migration_toolkit_for_applications_user_interface/index#agent-prerequisites_configuring-and-using-mta-agents
[enable]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/html-single/configuring_and_managing_the_migration_toolkit_for_applications_user_interface/index#enable-agent-in-tackle_cluster-configuration
[gwsecret]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/html-single/configuring_and_managing_the_migration_toolkit_for_applications_user_interface/index#llm-gateway-secret_cluster-configuration
[gwconf]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/html-single/configuring_and_managing_the_migration_toolkit_for_applications_user_interface/index#llm-gateway-configuration_cluster-configuration
[skills]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/html-single/configuring_and_managing_the_migration_toolkit_for_applications_user_interface/index#agents-skills-and-workflow-configuration_configuring-and-using-mta-agents
[ts]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/html-single/configuring_and_managing_the_migration_toolkit_for_applications_user_interface/index#troubleshooting-agents_configuring-and-using-mta-agents
