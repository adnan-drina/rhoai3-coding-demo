---
name: rhoai-gen-ai-playground
metadata:
  author: rhoai3-coding-demo
  version: 5.0.1
  product: rhoai
  skill-group: "RHOAI Platform"
description: >
  Use when changing or debugging the Stage 040 Gen AI playground in demo-sandbox:
  the 040-genai-studio Application, the OGX component and the playground
  OGXServer, the MCP list in gen-ai-aa-mcp-servers, the custom endpoint Job,
  the saved agent and its prompt, or the playground state PVC.
---

# RHOAI Gen AI Playground

The playground and the OGX component behind it (OGX replaces Llama Stack). Every object and workaround is explained in
`gitops/stages/040-governed-models-as-a-service/040-genai-studio/README.md`.

## When to use

- A playground in `demo-sandbox` shows no models, no MCP servers or no answer.
- Changing the MCP list, the saved agent, its prompt, the custom endpoint Job or the state PVC.
- `default-ogx` is not Ready or stays Degraded, or the dashboard cannot create a playground.
- Someone proposes `llamastackoperator`, a `LlamaStackDistribution` or an OGX server in Git.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| Users create the playground in the dashboard. Git holds only the platform-owned parts. The `OGXServer` and its pgvector database are dashboard-owned: never pre-author or patch them | `gitops/stages/040-governed-models-as-a-service/040-genai-studio/README.md` ("Objects not in Git") | [Configure a playground][configure], [Resources created][resources] |
| The `ogx` component and the playground dashboard flags are declared by `010-rhoai-platform` in the Stage 010 manifests; the Stage 040 `deploy.sh` preflight checks the live values | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/datasciencecluster.yaml`, `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/odhdashboardconfig.yaml` | [Prerequisites][prereq], [Activate the OGX Operator][activate] |
| `ogx` is the playground component; the DSC declares no Llama Stack component | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/datasciencecluster.yaml` | [Llama Stack to OGX migration][migration] |
| Custom endpoints are on with `externalProviders: false` and the cluster ingress domain in `clusterDomains`: an endpoint may target the MaaS hostname, not a third-party provider. Git holds a placeholder domain that the Stage 010 `deploy.sh` replaces through a Kustomize patch | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/odhdashboardconfig.yaml` (`genAiStudioConfig`), `stages/010-openshift-ai-platform-foundation/deploy.sh` | [Enable custom endpoints][customon] |
| GPT-6 Luna is reached through a custom endpoint that a hook Job provisions: ConfigMap `gen-ai-aa-custom-model-endpoints` and a MaaS key Secret on subscription `playground-sandbox`. It works around RHOAIENG-90257: the playground's MaaS provider path sends a `max_tokens` the model rejects | `gitops/stages/040-governed-models-as-a-service/040-genai-studio/playground-endpoint-provisioner-job.yaml` | [Create custom endpoints][customuse] |
| MCP servers for every playground: Git owns ConfigMap `gen-ai-aa-mcp-servers` with empty `data`. `studio-mcp/publish.sh` writes one key per Stage 060 server, and `ignoreDifferences` on those keys keeps Argo CD from removing them | `gitops/stages/040-governed-models-as-a-service/040-genai-studio/mcp/`, `gitops/applications/040-genai-studio.yaml`, `stages/040-governed-models-as-a-service/studio-mcp/README.md` | [Configuring MCP servers][mcp] |
| Saved agent "OpenShift Ops Assistant": an `AgentProfile` in a labelled ConfigMap. Its model, prompt reference and `allowedTools` are in the file | `gitops/stages/040-governed-models-as-a-service/040-genai-studio/agent-profile-openshift-ops-assistant.yaml` | [Saved agents][agents] |
| The agent's system prompt is a file in Git. A hook Job registers a new version in the project's MLflow prompt registry only when the template changed | `gitops/stages/040-governed-models-as-a-service/040-genai-studio/openshift-ops-assistant-prompt.yaml`, `gitops/stages/040-governed-models-as-a-service/040-genai-studio/agent-prompt-provisioner-job.yaml` | [Reusable system instructions][prompts] |
| Playground state survives a re-created playground: the retained PVC `genai-playground-state` is mounted by the `playground-state-attacher` CronJob through the `OGXServer` field `spec.workload.overrides` | `gitops/stages/040-governed-models-as-a-service/040-genai-studio/genai-playground-state-pvc.yaml`, `gitops/stages/040-governed-models-as-a-service/040-genai-studio/playground-state-attacher.yaml` | [Deploy an OGX server][deploy] |
| The guardrail toggles use a Git-managed `NemoGuardrails` and an adapter: see `rhoai-guardrails-safety` | `gitops/stages/040-governed-models-as-a-service/040-genai-studio/nemoguardrails.yaml`, `gitops/stages/040-governed-models-as-a-service/040-genai-studio/playground-guardrails-adapter.yaml` | [Guardrails][guardrails] |
| Tracing is on only per session, by the user's choice | `stages/040-governed-models-as-a-service/README.md` ("Optional Studio Tracing") | [How tracing works][tracing] |

## Procedure

1. Change the files of the component. Change DSC components and dashboard flags only in the Stage 010 manifests of
   `010-rhoai-platform` (`rhoai-dsci-dsc-configuration`), never on the live objects.
2. Deploy and validate, after the cluster guard in root `AGENTS.md`:

   ```bash
   ./stages/040-governed-models-as-a-service/deploy.sh
   ./stages/040-governed-models-as-a-service/validate.sh --readiness
   ```

   `deploy.sh` publishes missing MCP entries. A reviewed change of a published entry needs
   `stages/040-governed-models-as-a-service/studio-mcp/publish.sh --replace`.
3. The validator checks the Application, both MCP keys and the guardrail adapter routing, and warns on the state mount
   and the OGX status refresh. The custom endpoint, the prompt and the agent are user acceptance in the dashboard. The
   read-write MCP entry has its own check: `stages/040-governed-models-as-a-service/catalog/qualify-mcp.sh`.
4. Inspect, read-only (never print the endpoint Secret):

   ```bash
   oc get datasciencecluster default-dsc -o jsonpath='{.spec.components.ogx.managementState}{"\n"}'
   oc get ogxs.components.platform.opendatahub.io default-ogx -o jsonpath='{range .status.conditions[*]}{.type}={.status} {end}{"\n"}'
   oc get ogxservers.ogx.io,pvc -n demo-sandbox
   oc get configmap gen-ai-aa-mcp-servers -n redhat-ods-applications -o jsonpath='{.data}'
   ```

## Pitfalls

- The format of `gen-ai-aa-custom-model-endpoints` is the dashboard backend's internal format, not a documented API.
  Re-check the Job against it on every upgrade.
- The endpoint workaround, the guardrail adapter and the OGX status refresh each have a removal condition in the
  component README and `BACKLOG.md`. Do not remove one because it looks redundant.
- Claude and GPT-6 Luna need Temperature 1 in the playground
  (`gitops/stages/040-governed-models-as-a-service/040-external-models/README.md`).
- The attacher mounts the PVC only into a new playground, or when the PVC already holds state. It leaves an older
  playground with an empty PVC alone, and `validate.sh` warns: delete and re-create that playground. Deleting removes
  the playground and its pgvector data for every user of the project ([Delete][delete]).
- Never attach the PVC to a playground that has state of its own. Moving state is the backup and restore procedure in
  `docs/OPERATIONS.md` (Studio storage).
- On 3.5.3 `default-ogx` can stay `Degraded=True` with reason `UnhealthyOGXServers` after a lab start while the
  playground is healthy, because the OGX controller does not watch `OGXServer`. The `ogx-status-refresh` CronJob
  clears it. Do not patch the status
  (`docs/TROUBLESHOOTING.md#datasciencecluster-stays-degraded-on-ogx-after-a-cluster-resume`).
- Older material uses `LlamaStackDistribution`. Follow the [migration chapter][migration]; do not port it.
- The playground, custom endpoints and tracing are Technology Preview and saved agents are Developer Preview
  ([Overview][overview], [Saved agents][agents]). OGX is Technology Preview, and each OGX API and provider has its own
  support level ([OGX overview][ogx], [OGX APIs][apis], [Provider support][providers]).
- Symptoms and recovery: the "Gen AI Playground ..." sections of `docs/TROUBLESHOOTING.md`, and
  `docs/TROUBLESHOOTING.md#application-outofsync-on-delegated-configmaps-or-playground-mcp-entries-vanish`.

## Official documentation

| Topic | Section |
|---|---|
| Playground: status, prerequisites, creation | [Overview][overview], [Prerequisites][prereq], [Configure a playground][configure], [Resources created][resources] |
| MCP servers and custom endpoints | [MCP servers][mcp], [Enable custom endpoints][customon], [Create and use them][customuse] |
| Agents, prompts, guardrails, tracing | [Saved agents][agents], [Reusable system instructions][prompts], [Guardrails][guardrails], [Tracing][tracing] |
| Delete and troubleshoot | [Delete a playground][delete], [Troubleshoot playground issues][ts] |
| OGX | [Overview][ogx], [Migration from Llama Stack][migration], [Activate the operator][activate], [Deploy a server][deploy], [APIs][apis], [Providers][providers] |

## Related skills

`rhoai-guardrails-safety`, `rhoai-maas-governance`, `rhoai-mlflow`, `rhoai-dsci-dsc-configuration`,
`rhoai-troubleshoot`.

[overview]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-rhoai_3_use_the_gen_ai_playground
[prereq]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-configure_playground_requirements_and_assets#configure-playground-requirements-and-assets
[mcp]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-configure_playground_requirements_and_assets#configure-playground-requirements-and-assets
[configure]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-set_up_a_playground#set-up-a-playground
[customon]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-configure_playground_endpoints#configure-playground-endpoints
[customuse]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-configure_playground_endpoints#configure-playground-endpoints
[resources]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-configure_playground_postgresql_for_rag#configure-playground-postgresql-for-rag
[guardrails]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-evaluate_playground_safety#evaluate-playground-safety
[tracing]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-observe_playground_responses#observe-playground-responses
[prompts]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-manage_playground_prompts#manage-playground-prompts
[agents]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-manage_playground_agents#manage-playground-agents
[delete]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-manage_and_troubleshoot_a_playground#manage-and-troubleshoot-a-playground
[ts]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-manage_and_troubleshoot_a_playground#manage-and-troubleshoot-a-playground
[ogx]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-ogx_overview_and_apis#ogx-overview-and-apis
[migration]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-migrate_from_llama_stack_to_ogx#migrate-from-llama-stack-to-ogx
[activate]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-activate_and_deploy_ogx_server#activate-and-deploy-ogx-server
[deploy]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-activate_and_deploy_ogx_server#activate-and-deploy-ogx-server
[apis]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-ogx_overview_and_apis#ogx-overview-and-apis
[providers]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-ogx_overview_and_apis#ogx-overview-and-apis
