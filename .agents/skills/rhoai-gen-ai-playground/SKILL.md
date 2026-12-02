---
name: rhoai-gen-ai-playground
metadata:
  author: rhoai3-coding-demo
  version: 4.0.0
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
| The `ogx` component and the playground dashboard flags are set by the `job-enable-dsc-maas` Sync hook, on fields that `010-rhoai-platform` delegates, not in the Stage 010 manifests | `gitops/stages/040-governed-models-as-a-service/040-maas-platform/jobs/enable-maas-job.yaml` (annotation `demo.rhoai.io/writes-delegated`) | [Prerequisites][prereq], [Activate the OGX Operator][activate] |
| `llamastackoperator` stays `Removed` and is not delegated, so Argo CD enforces it | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/datasciencecluster.yaml`, `gitops/applications/010-rhoai-platform.yaml` (`ignoreDifferences`) | [Llama Stack to OGX migration][migration] |
| Custom endpoints are on with `externalProviders: false` and the cluster ingress domain in `clusterDomains`: an endpoint may target the MaaS hostname, not a third-party provider | `gitops/stages/040-governed-models-as-a-service/040-maas-platform/jobs/enable-maas-job.yaml` (`genAiStudioConfig`) | [Enable custom endpoints][customon] |
| GPT-6 Luna is reached through a custom endpoint that a hook Job provisions: ConfigMap `gen-ai-aa-custom-model-endpoints` and a MaaS key Secret on subscription `playground-sandbox`. It works around RHOAIENG-90257: the playground's MaaS provider path sends a `max_tokens` the model rejects | `gitops/stages/040-governed-models-as-a-service/040-genai-studio/playground-endpoint-provisioner-job.yaml` | [Create custom endpoints][customuse] |
| MCP servers for every playground: Git owns ConfigMap `gen-ai-aa-mcp-servers` with empty `data`. `studio-mcp/publish.sh` writes one key per Stage 060 server, and `ignoreDifferences` on those keys keeps Argo CD from removing them | `gitops/stages/040-governed-models-as-a-service/040-genai-studio/mcp/`, `gitops/applications/040-genai-studio.yaml`, `stages/040-governed-models-as-a-service/studio-mcp/README.md` | [Configuring MCP servers][mcp] |
| Saved agent "OpenShift Ops Assistant": an `AgentProfile` in a labelled ConfigMap. Its model, prompt reference and `allowedTools` are in the file | `gitops/stages/040-governed-models-as-a-service/040-genai-studio/agent-profile-openshift-ops-assistant.yaml` | [Saved agents][agents] |
| The agent's system prompt is a file in Git. A hook Job registers a new version in the project's MLflow prompt registry only when the template changed | `gitops/stages/040-governed-models-as-a-service/040-genai-studio/openshift-ops-assistant-prompt.yaml`, `gitops/stages/040-governed-models-as-a-service/040-genai-studio/agent-prompt-provisioner-job.yaml` | [Reusable system instructions][prompts] |
| Playground state survives a re-created playground: the retained PVC `genai-playground-state` is mounted by the `playground-state-attacher` CronJob through the `OGXServer` field `spec.workload.overrides` | `gitops/stages/040-governed-models-as-a-service/040-genai-studio/genai-playground-state-pvc.yaml`, `gitops/stages/040-governed-models-as-a-service/040-genai-studio/playground-state-attacher.yaml` | [Deploy an OGX server][deploy] |
| The guardrail toggles use a Git-managed `NemoGuardrails` and an adapter: see `rhoai-guardrails-safety` | `gitops/stages/040-governed-models-as-a-service/040-genai-studio/nemoguardrails.yaml`, `gitops/stages/040-governed-models-as-a-service/040-genai-studio/playground-guardrails-adapter.yaml` | [Guardrails][guardrails] |
| Tracing is on only per session, by the user's choice | `stages/040-governed-models-as-a-service/README.md` ("Optional Studio Tracing") | [How tracing works][tracing] |

## Procedure

1. Change the files of the component. Change DSC components and dashboard flags only in the enable-maas Job, never on
   the live objects.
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
   oc get datasciencecluster default-dsc -o jsonpath='{.spec.components.ogx.managementState} {.spec.components.llamastackoperator.managementState}{"\n"}'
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

[overview]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/experimenting_with_models_in_the_gen_ai_playground/index#playground-overview_rhoai-user
[prereq]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/experimenting_with_models_in_the_gen_ai_playground/index#playground-prerequisites_rhoai-user
[mcp]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/experimenting_with_models_in_the_gen_ai_playground/index#configuring-model-context-protocol-servers_rhoai-user
[configure]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/experimenting_with_models_in_the_gen_ai_playground/index#configuring-a-playground-for-your-project_rhoai-user
[customon]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/experimenting_with_models_in_the_gen_ai_playground/index#enable-custom-endpoints-for-the-playground_rhoai-user
[customuse]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/experimenting_with_models_in_the_gen_ai_playground/index#create-and-use-custom-endpoints-in-the-playground_rhoai-user
[resources]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/experimenting_with_models_in_the_gen_ai_playground/index#resources-created-when-you-create-a-playground_rhoai-user
[guardrails]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/experimenting_with_models_in_the_gen_ai_playground/index#configure-guardrails-in-the-playground_rhoai-user
[tracing]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/experimenting_with_models_in_the_gen_ai_playground/index#how-tracing-works-in-the-playground_rhoai-user
[prompts]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/experimenting_with_models_in_the_gen_ai_playground/index#reusable-system-instructions_rhoai-user
[agents]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/experimenting_with_models_in_the_gen_ai_playground/index#saved-agents-in-the-gen-ai-playground_rhoai-user
[delete]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/experimenting_with_models_in_the_gen_ai_playground/index#Deleting-a-playground-from-your-project_rhoai-user
[ts]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/experimenting_with_models_in_the_gen_ai_playground/index#troubleshooting-playground-issues_rhoai-user
[ogx]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_ogx/index#overview-of-ogx_rag
[migration]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_ogx/index#llama-stack-to-ogx-migration_rag
[activate]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_ogx/index#activating-the-ogx-operator_rag
[deploy]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_ogx/index#deploying-ogx-server_rag
[apis]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_ogx/index#ogx-apis_rag
[providers]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_ogx/index#ogx-provider-support_rag
