# Gen AI Studio (`040-genai-studio`)

This Application prepares the Gen AI playground (Gen AI studio) for the demo project **AI Coding Sandbox**
(`demo-sandbox`) and publishes platform MCP servers to every playground. It provisions a playground custom endpoint for
GPT-6 Luna, a saved agent "OpenShift Ops Assistant" with its reviewed system prompt in the MLflow prompt registry, a
retained state PVC, the NeMo Guardrails service with a real judge model and a demo adapter that makes the playground toggles work on 3.5.2 and 3.5.3 (see Guardrails), a CronJob that clears the stale OGX `Degraded` status a lab start leaves (see OGX status refresh), and the cluster-wide MCP server discovery
ConfigMap. Users create the playground itself from the dashboard.

| | |
|---|---|
| Argo CD Application | `040-genai-studio` ([manifest](../../../applications/040-genai-studio.yaml)) |
| Deployed by | `stages/040-governed-models-as-a-service/deploy.sh` (deploy-order 7), which then runs `stages/040-governed-models-as-a-service/studio-mcp/publish.sh --defer-if-absent` to publish the two MCP entries |
| Validated by | `stages/040-governed-models-as-a-service/validate.sh --readiness` (checks the `OpenShift-MCP` and `OpenShift-MCP-ReadWrite` entries, deferring while the Stage 060 MCP runtime is absent; `stage-apps.sh status` for Synced/Healthy) |
| Sync | Automated, `prune` and `selfHeal`. Sync options `CreateNamespace`, `SkipDryRunOnMissingResource`, `RespectIgnoreDifferences` (and a `ServerSideDiff=true` sync option that has no effect). Compare option `ServerSideDiff=true` (annotation). `ignoreDifferences` on ConfigMap `redhat-ods-applications/gen-ai-aa-mcp-servers`: `/data/OpenShift-MCP` and `/data/OpenShift-MCP-ReadWrite` |
| Depends on | Stage 010 (namespace `demo-sandbox`, OpenShift AI); `010-mlflow` (MLflow, for the Ops Assistant prompt), `040-maas-platform` (MaaS tenant); `010-rhoai-platform` (declares the OGX component, the dashboard flags `genAiStudio`, `aiAssetCustomEndpoints`, `agentConfigManagement`, `promptManagement`, and the cluster ingress domain as internal for custom endpoints), `040-gateway-governance` (Gateway `maas-default-gateway` listener `api`), `040-model-access` (subscription `playground-sandbox`), `040-local-models` (`qwen3-8-27b` for the agent), `040-external-models` (`gpt-6-luna`), Stage 060 `agent-tools` (MCP servers `openshift-mcp-server`, `openshift-mcp-server-rw`; published by `stages/040-governed-models-as-a-service/deploy.sh`, which defers while they are absent, so their absence does not block this stage) |
| Used by | Playground users in `demo-sandbox`; every playground (MCP list from `gen-ai-aa-mcp-servers`) |

## Why

The Gen AI playground lets users test governed model endpoints, prompts, MCP tools and saved agents without deploying
anything [1]. It is a Technology Preview feature [1][2]. The demo pre-provisions the parts that a platform team owns:
the MCP servers every playground may connect to (a ConfigMap in `redhat-ods-applications` [1, section 2.1]), a reviewed
agent, and a workaround endpoint for a model that the 3.5.1 playground cannot call on its normal MaaS path. One
Application holds them because they all change with the playground experience and none of them affects model serving.

## What

### Playground custom endpoint for GPT-6 Luna (workaround)

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| ServiceAccount | `playground-maas-key-provisioner` | `demo-sandbox` | Owner of subscription `playground-sandbox`; mints its MaaS key. Wave 18 |
| Role + RoleBinding | `playground-endpoint-provisioner` | `demo-sandbox` | `create/get/patch/update` on Secrets and ConfigMaps in `demo-sandbox`. Wave 18 |
| Role + RoleBinding | `playground-endpoint-provisioner-gateway-reader` | `openshift-ingress` | `get` on Gateway `maas-default-gateway` only (reads the `api` hostname). Wave 18 |
| Job (Sync hook) | `provision-playground-endpoint` | `demo-sandbox` | Mints or keeps the MaaS key, writes Secret `endpoint-api-key-gpt-6-luna-maas` and ConfigMap `gen-ai-aa-custom-model-endpoints`. Wave 20, `hook-delete-policy: BeforeHookCreation,HookSucceeded` |

### Saved agent "OpenShift Ops Assistant"

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| ConfigMap | `openshift-ops-assistant-prompt` | `demo-sandbox` | Reviewed system prompt (`template.md`) and the registration script (`provision.py`). Wave 18 |
| ServiceAccount + Role + RoleBinding | `agent-prompt-provisioner` | `demo-sandbox` | `get/list/create/update` on `mlflow.kubeflow.org` `registeredmodels` (the MLflow permission check for prompts), nothing else. Wave 18 |
| Job (Sync hook) | `agent-prompt-provisioner` | `demo-sandbox` | Registers the prompt in the project's MLflow prompt registry when the template changed. Pinned `odh-pipeline-runtime-datascience-cpu-py312-rhel9` image digest, non-root, `RuntimeDefault` seccomp, all capabilities dropped. Wave 20, `BeforeHookCreation,HookSucceeded` |
| ConfigMap | `agent-profile-e0e610ff-3438-5d81-a3c7-eeb3e20a9ff8` | `demo-sandbox` | `AgentProfile` (labels `opendatahub.io/dashboard`, `opendatahub.io/agent-profile`): model `publishers/internal-models/models/qwen3-8-27b` through MaaS, prompt `openshift-ops-assistant` from MLflow, temperature 0.2, 2,048 output tokens, MCP server `OpenShift-MCP` limited to `resources_list`, `resources_get`, `pods_list_in_namespace`, `pods_get`, `events_list`. The name is a uuid5 of a fixed string. Wave 21 |

### Playground state

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| PersistentVolumeClaim | `genai-playground-state` | `demo-sandbox` | 1 Gi RWO volume for the playground's SQLite state (`kvstore.db`, `sql_store.db`, `inference_store.db`, `files/`). Wave 8, `Prune=false,Delete=false` |
| ConfigMap | `playground-state-prune` | `demo-sandbox` | `prune.py`, run before the playground starts: removes retained records of dashboard-configured models from `kvstore.db`, keeping one backup at `kvstore.db.bak-prune`. Wave 18 |
| ServiceAccount, Role, RoleBinding, CronJob | `playground-state-attacher` | `demo-sandbox` | Every 2 minutes, mounts `genai-playground-state` at `/opt/app-root/src/.llama/distributions/rh` in the dashboard-created playground through the `OGXServer` fields `spec.workload.overrides.volumes`/`volumeMounts`, and runs `prune.py` first through `overrides.command`, keeping the other overrides. One pod per run, a 300-second deadline that covers pod start-up after a lab start, missed runs skipped (`startingDeadlineSeconds: 60`), one failed Job kept. Role: `get`/`list`/`patch` OGXServers, `get` that PVC. Waves 18/20 |

### Playground guardrails

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| ConfigMap | `playground-guardrails-template` | `demo-sandbox` | NeMo config template: the dashboard's self-check input and output rails and policy prompts, main model engine `openai`, `base_url: ${MAAS_BASE_URL}/v1`, key from `OPENAI_API_KEY`. Wave 18 |
| NemoGuardrails | `nemoguardrails` | `demo-sandbox` | The playground's guardrail service. Config `playground-guardrails` from ConfigMap `playground-guardrails-rendered`; env `OPENAI_API_KEY` from Secret `endpoint-api-key-gpt-6-luna-maas`. Wave 21 |
| Service | `nemoguardrails-server` | `demo-sandbox` | The operator-managed guardrail pod (kube-rbac-proxy, 8443), called only by the adapter. Wave 20 |
| ConfigMap, Deployment | `nemoguardrails-playground-adapter` | `demo-sandbox` | Demo adapter (Python stdlib in the `ose-cli` image): replaces the playground's inline `guardrails.config` with `config_id: playground-guardrails` and the Qwen 3.8 judge model, forwards with the caller's token. Waves 20/21 |

### OGX status refresh (`ogx-status-refresh/`, workaround)

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| ServiceAccount | `ogx-status-refresh` | `demo-sandbox` | Identity of the CronJob. Wave 18 |
| ClusterRole + ClusterRoleBinding | `ogx-status-refresh` | (cluster) | `get`/`patch` on `ogxs.components.platform.opendatahub.io` `default-ogx` only; `get`/`list` on `ogxservers.ogx.io`. Wave 18 |
| CronJob | `ogx-status-refresh` | `demo-sandbox` | Every 5 minutes: when `default-ogx` reports `Degraded=True` `UnhealthyOGXServers` and every `OGXServer` it names reports `HealthCheck` and `DeploymentReady` True (or no longer exists), annotates `default-ogx` with `rhoai3-demo/status-refresh=<epoch>` so the OGX controller evaluates again; once per Degraded episode. Same pod settings as the attacher. Wave 20 |

### MCP server discovery (`mcp/`)

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| ConfigMap | `gen-ai-aa-mcp-servers` | `redhat-ods-applications` | MCP servers listed in every playground and under AI asset endpoints. Git owns the object with empty `data`; the keys are delegated. Wave 19 |

### Objects not in Git

| Object | Owner |
|---|---|
| Keys `OpenShift-MCP` and `OpenShift-MCP-ReadWrite` in `gen-ai-aa-mcp-servers` | `stages/040-governed-models-as-a-service/studio-mcp/publish.sh` (from the Stage 060 MCP servers; `deploy.sh` runs it), preserved by `ignoreDifferences` |
| Secret `endpoint-api-key-gpt-6-luna-maas` (keys `api_key`, `key_id`, `expires_at`, `subscription`) | Job `provision-playground-endpoint` |
| ConfigMap `gen-ai-aa-custom-model-endpoints` | Job `provision-playground-endpoint` creates it when absent; users may extend it from the dashboard |
| ConfigMap `playground-guardrails-rendered` (the template with the MaaS gateway URL; NeMo reads `base_url` only from its config) | Job `provision-playground-endpoint` |
| ConfigMap `guardrail-placeholder` | Dashboard, written when it created its own guardrail service; unused once `nemoguardrails` is ours |
| MLflow prompt `openshift-ops-assistant` and its versions | Job `agent-prompt-provisioner` |
| Playground `OGXServer` `lsd-genai-playground`, its pgvector database and service account | Dashboard and OpenShift AI (created when a user creates the playground) |

## How

**Ordering.** Application wave 4, deploy-order 7 (after model access). Inside it: PVC (8), ServiceAccounts, RBAC and the
prompt ConfigMap (18), MCP ConfigMap (19), the two Sync-hook Jobs (20), the agent profile (21). Sync hooks run with the
manifests of a sync, and the delete policies remove a finished Job and replace an old one [5]. Because automated syncs
that skip hooks would not rerun the Jobs, `deploy.sh` runs one native hook sync per component that has not completed a
sync at the deployed revision.

**Workaround: GPT-6 Luna custom endpoint.** GPT-6 Luna rejects `max_tokens` and any temperature other than 1. In 3.5.1
the playground's MaaS provider path sends a provider-level `max_tokens` (RHOAIENG-90257, fixed upstream, not in 3.5.1).
Custom endpoints [1, chapters 4-5] carry no such default. The Job:
1. reads the Gateway `api` hostname and fails if it is a placeholder;
2. keeps the stored key while `GET /maas-api/v1/api-keys/{id}` reports it `active` for `playground-sandbox`; otherwise it
   revokes the old key and mints a new one as the ServiceAccount (key lifetime is the 90-day maximum [3], so a sync after
   expiry renews it);
3. writes the key to the Secret with `oc apply` from a private temp file, never to logs or arguments;
4. creates `gen-ai-aa-custom-model-endpoints` with a `remote::openai` provider on `https://maas.<cluster-domain>/v1`,
   model `gpt-6-luna`, display name "GPT-6 Luna (Playground)". If the ConfigMap exists, it only reconciles its own
   entry's display name; a ConfigMap that users extended without this entry is left untouched with a warning.

The `aiAssetCustomEndpoints` flag and the internal cluster domain (`genAiStudioConfig.aiAssetCustomEndpoints.clusterDomains`, with `externalProviders: false`) are declared by `010-rhoai-platform` [1, chapter 4]. The
`gen-ai-aa-custom-model-endpoints` format is the dashboard backend's internal format; the product docs describe the
feature flags and the UI, not this ConfigMap. Users add the endpoint model to the playground and set Temperature to 1.
Remove this workaround when the RHOAIENG-90257 fix ships. Rechecked on 3.5.3 (2026-11-19): the release notes list
security updates only, and the 3.5.3 playground backend still writes `max_tokens: ${env.VLLM_MAX_TOKENS_1:=4096}` into
every MaaS provider and still reads `gen-ai-aa-custom-model-endpoints`, so the workaround is still required.

**Prompt registration.** The Job uses MLflow SDK 3.14 with `MLFLOW_TRACKING_AUTH=kubernetes-namespaced`: inside the
cluster the plugin uses the mounted ServiceAccount token and namespace [4]. `MLFLOW_WORKSPACE=demo-sandbox` and the
service CA bundle are set explicitly. `provision.py` registers a new version only when the template differs from the
latest version. The agent profile references the prompt by name and loads its latest version, so a template change in
Git reaches the agent on the next sync.

**Saved agent.** Saved playground agents are a Developer Preview feature [1, chapter 15]. The profile restricts tools
with `allowedTools`; the read-only MCP server additionally acts as its own bounded ServiceAccount (Stage 060), which
cannot read Secrets or write.

**MCP discovery and delegated fields.** The product reads MCP servers from ConfigMap `gen-ai-aa-mcp-servers` in
`redhat-ods-applications`; each key is a case-sensitive unique name with a JSON value holding `url` and `description`
[1, section 2.1]. Git creates the empty object; `stages/040-governed-models-as-a-service/studio-mcp/publish.sh`, which `deploy.sh` runs with
`--defer-if-absent`, writes each key from the endpoint the Stage 060 lifecycle operator reports (in-cluster service address for the token-less read-only server, HTTPS Route for the
read-write server). `ignoreDifferences` on exactly those two JSON pointers with `RespectIgnoreDifferences=true` keeps
Argo CD from removing them [6][7]. `publish.sh` refuses to write unless this Application is Synced and Healthy on the
tracked branch, and needs `--replace` to change a published value.

**Retained state PVC.** `Prune=false,Delete=false` keeps playground history when the Application or object is removed
[6]. A user creates the playground from the dashboard at any time after this stage, and the dashboard may rewrite
its `OGXServer`, so the `playground-state-attacher` CronJob reconciles the mount instead of a one-time deploy step. It
attaches the PVC only to a playground created within the last 10 minutes, or when the PVC is already Bound (it then
holds an earlier playground's state, which the new one resumes). It leaves an older playground alone while the PVC is
empty, because the mount would hide that playground's current state; its log says so, and
`validate.sh` warns: delete and re-create the playground to persist it. With more than one `OGXServer` in
`demo-sandbox` it attaches nothing (one RWO volume holds one playground). Moving existing state needs the backup and
restore procedure in `docs/OPERATIONS.md`.

**Retained model records.** A save can renumber the `maas-vllm-inference-<n>` providers, and OGX has no unregister API,
so records from an earlier save would show as duplicates or stop the pod when their settings differ. `prune.py` removes
those records before OGX starts, and OGX registers the current models from its configuration. It runs only when the
save set a start command, which the dashboard does with tracing on; with tracing off, the attacher mounts the PVC
without it and its log says so. Chat history and embedding models are not touched.

The playground Deployment rolls out with `RollingUpdate`; like the
service-owned `genai-pgvector` volume, a rollout whose new pod lands on another node waits for the old pod to release
the RWO volume.

**Guardrails.** On RHOAI 3.5.2 the playground backend sends each check to `nemoguardrails` with an inline judge config
(`guardrails.config`). The shipped NeMo Guardrails server (0.24) refuses inline configs with `status: error`
(deliberate 3.5 security hardening, RHOAIENG-83465; the `rhoai-3.6` server accepts them again on this endpoint), and
the backend counts an error as not flagged, so without help every message passes (observed 2026-10-28; raised with Red
Hat support, which offers no supported 3.5.z workaround and advises against replacing the managed image). Rechecked on
3.5.3 (2026-11-19, security updates only): a check with an inline config sent straight to `nemoguardrails-server`
still returns `status: error`, "Inline guardrails configuration is not supported. Use config_id to reference a
server-side configuration.", while the same check with `config_id: playground-guardrails` runs the rails.

**Workaround: guardrail adapter (3.5; being retired on 3.6).** The backend finds the server through the Service named
after the NemoGuardrails CR (`https://nemoguardrails.demo-sandbox.svc.cluster.local:443`). On 3.5 the operator created
that Service only when absent and never updated it, so Git declared it with a selector on the
`nemoguardrails-playground-adapter` pod. The RHOAI 3.6 operator deploys no guardrails pod while it does not own that
Service, and a 3.6 check with an inline config is no longer refused (2026-12-22), so Git no longer declares it: the
backend reaches the managed pod directly, and the adapter below is unused until a playground toggle is checked and its
files are removed (`BACKLOG.md`). On 3.5 it worked as follows. The adapter rewrites `POST /v1/guardrail/checks` bodies that carry an inline
config to `guardrails.config_id: playground-guardrails` and `model: publishers/internal-models/models/qwen3-8-27b`,
passes every other request through, and forwards to the unmodified managed pod through `nemoguardrails-server` with
the caller's bearer token, so kube-rbac-proxy still authorizes each call. The server's role routing runs input rails
for user messages and output rails for assistant messages. The playground's own judge prompts and judge-model choice
are ignored: the server-side prompts and Qwen 3.8 apply. The adapter logs path, roles and result status, never
message content. The managed pod's kube-rbac-proxy cuts a check at 30 seconds, so the judge must be running (a paused
Qwen 3.8 makes every check fail, which the backend again counts as not flagged). Remove the adapter files when the
playground and server agree (3.6). The service also blocks when called directly, for example `POST
/v1/guardrail/checks` with `"model": "publishers/internal-models/models/qwen3-8-27b"`. The dashboard creates `nemoguardrails`, when none with this name
exists, with the endpoint `http://placeholder.invalid/v1`, so even the server config cannot judge. Git therefore owns
`nemoguardrails`: the same rails and prompts, judged through the MaaS gateway with the `playground-sandbox` key, which
covers `qwen3-8-27b` and `nemotron-3-ultra-550b-a55b`. Use Qwen 3.8 as judge. Mistral Small 4 has its own gateway
listener, GPT-6 Luna rejects the rails' `max_tokens: 200`, and Claude rejects temperatures below 1, so none of them can
judge. A renewed key reaches the guardrail pod only when it restarts. Where a playground already created the
dashboard's `nemoguardrails`, `deploy.sh` adopts it after checking that it is untracked, unowned and carries the
dashboard label.

**Guardrail path to MaaS.** The guardrail calls its judge at the gateway's public `api` hostname: the endpoint Job
reads the listener hostname and renders it into `base_url`. The gateway answers TLS and matches routes only for its
listener hostnames, and the in-cluster Service `maas-gateway-internal` is usable only by a pod that maps the hostname
to it with a `hostAlias`, as the workspaces do (`040-gateway-governance` README, "In-cluster path"). No NemoGuardrails
resource in Git sets `hostAliases`, and the 3.5 CR was observed to have no such field (not re-checked from Git), so a
guardrail reaches MaaS through the public hostname.

**Workaround: OGX status refresh.** The OGX module controller (`opendatahub-ogx-operator`, RHOAI 3.5.3) sets
`Degraded` on `default-ogx` from the health of every `OGXServer`, but only when it reconciles `default-ogx`: it watches
the component CR and its own Deployments, ConfigMaps, Services and RBAC, not `OGXServer` (its start-up log lists the
twelve watched kinds). After a lab start the controller restarts and reconciles within seconds, while the playground
still restarts for several minutes (its liveness probe kills it during a slow start that lists every MaaS model), so
it records `Degraded=True` `UnhealthyOGXServers`, and `default-dsc` reports "Some modules are degraded: ogx" (which
fails the Stage 010 to 040 validators) until another event reconciles it, hours later; observed on the 2026-11-02,
11-17, 11-18 and 11-19 starts. The 3.5 documentation describes neither the condition nor a recovery ("Working with OGX"
verifies a server by its own `OGXServer` conditions and phase [8]) and the known issues do not list it [9]. Any change
to `default-ogx` makes the controller evaluate again, so the CronJob annotates it once every server the condition names
reports `HealthCheck` and `DeploymentReady` True. It never writes a status, so a really unhealthy playground stays
Degraded; it waits on any other `Degraded` reason; and it refreshes once per episode (an annotation newer than the
condition's `lastTransitionTime` means it already did), logging instead of repeating if the condition survives. Argo CD
does not manage `default-ogx` (the operator owns it through the DataScienceCluster), so the annotation is no drift.
Remove `ogx-status-refresh/` when the controller watches `OGXServer` or requeues while Degraded (BACKLOG).

**Secrets.** No secret values in Git. The only Secret is the endpoint key, minted at runtime.

**Cluster-specific values.** The MaaS hostname is read from the Gateway at Job run time; the MCP endpoints are read from
the Stage 060 objects at publication time.

## Validation

`validate.sh --readiness` requires this Application to be Synced and Healthy at the deployed revision and checks
both MCP keys (it passes with an explicit deferral while the Stage 060 MCP
runtime is absent). It does not check the endpoint Secret, the custom endpoint ConfigMap, the MLflow prompt or the agent
profile; playground use is a user acceptance step. It warns when the `ogx-status-refresh` CronJob is missing,
suspended, or its last Job failed. The model-free persona qualification of the
token-required `OpenShift-MCP-ReadWrite` entry is [`stages/040-governed-models-as-a-service/catalog/qualify-mcp.sh`](../../../../stages/040-governed-models-as-a-service/catalog/README.md).

By hand (read-only; do not print the Secret):

```bash
oc get configmap gen-ai-aa-mcp-servers -n redhat-ods-applications -o jsonpath='{.data}' | python3 -c 'import json,sys; print(sorted(json.load(sys.stdin)))'
oc get configmap gen-ai-aa-custom-model-endpoints,agent-profile-e0e610ff-3438-5d81-a3c7-eeb3e20a9ff8 -n demo-sandbox
oc get ogxs.components.platform.opendatahub.io default-ogx -o jsonpath='{range .status.conditions[?(@.type=="Degraded")]}{.status} {.reason} {.lastTransitionTime}{"\n"}{end}'
oc logs -n demo-sandbox job/$(oc get jobs -n demo-sandbox -l app.kubernetes.io/name=ogx-status-refresh -o jsonpath='{.items[-1:].metadata.name}')
```

## Alignment with official guidance

| Topic | Official guidance (link) | This repository | Status |
|---|---|---|---|
| MCP servers | ConfigMap `gen-ai-aa-mcp-servers` in `redhat-ods-applications`, one JSON entry per unique key [1, section 2.1] | Same object; keys published by script and delegated | Aligned |
| Custom endpoints | Enabled with `aiAssetCustomEndpoints`; credential stored as a project Secret; created in the UI [1, chapters 4-5] | Created by a Job writing the backend ConfigMap and Secret | Deviation (justified: GitOps pre-provisioning of the RHOAIENG-90257 workaround; depends on an undocumented internal format) |
| Saved agents | Developer Preview [1, chapter 15] | One agent provisioned from Git | Aligned (demo use only) |
| Prompt registry | Saved prompts are stored in MLflow [1, chapter 13]; SDK `kubernetes-namespaced` auth with the pod's ServiceAccount [4] | Job registers the prompt with that auth | Aligned |
| Support status | Gen AI playground is Technology Preview [1][2] | Demo use | Aligned |
| Job image | Pinned images | Prompt Job and endpoint Job (`registry.redhat.io/openshift5/ose-cli-rhel9`) both pinned by digest | Aligned |
| TLS | Verify server certificates | Endpoint Job calls the MaaS API with `curl -k` | Gap (TLS verification disabled when sending the ServiceAccount token) |
| Pod security | Restricted profile | Prompt Job sets non-root, seccomp, drop ALL; endpoint Job sets no security context or resources | Gap (endpoint Job relies on SCC defaults) |
| Guardrails | `NemoGuardrails` created automatically with the playground; Guardrail model is any running playground model [1, chapter 9] | Git-managed `nemoguardrails` with a MaaS judge; judge models limited to the `playground-sandbox` subscription | Deviation (justified: the dashboard-created service has a placeholder judge) and Gap (product: the hardened 3.5.2 server refuses the playground's inline config and the playground maps the error to not flagged, so the toggles fail open; raised with Red Hat support 2026-10-28). Workaround: the Git-managed `nemoguardrails` Service routes through an adapter that swaps the inline config for the server config |
| Hook lifecycle | `BeforeHookCreation`, `HookSucceeded` delete policies [5] | Both Jobs | Aligned |
| OGX component status | Verify an OGX server by its `OGXServer` conditions and phase [8]; no `default-ogx` condition or recovery documented, and no known issue [9] | `ogx-status-refresh` CronJob annotates `default-ogx` when its `UnhealthyOGXServers` condition is stale | Gap (product: the 3.5.3 OGX controller does not watch `OGXServer`, so a lab start leaves the DataScienceCluster degraded). Workaround: refresh trigger only, no status written; to be raised with Red Hat |

## References

1. Experimenting with models in the Gen AI playground, Red Hat OpenShift AI Self-Managed 3.5. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/experimenting_with_models_in_the_gen_ai_playground/index
2. Release notes, "Technology Preview features", Red Hat OpenShift AI Self-Managed 3.5. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html/release_notes/technology-preview-features_relnotes
3. Govern LLM access with Models-as-a-Service, "Deploy and manage Models-as-a-Service" (API key expiration), Red Hat OpenShift AI Self-Managed 3.5. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html/govern_llm_access_with_models-as-a-service/deploy-and-manage-models-as-a-service
4. Working with MLflow, "Install and authenticate the MLflow SDK", Red Hat OpenShift AI Self-Managed 3.5. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html/working_with_mlflow/installing-and-authenticating-mlflow-sdk_mlflow
5. Argo CD, "Sync Phases and Waves" (upstream). https://argo-cd.readthedocs.io/en/stable/user-guide/sync-waves/
6. Argo CD, "Sync Options" (upstream). https://argo-cd.readthedocs.io/en/stable/user-guide/sync-options/
7. Argo CD, "Diffing Customization" (upstream). https://argo-cd.readthedocs.io/en/stable/user-guide/diffing/
8. Working with OGX, "Migrating from Llama Stack to OGX" (verification), Red Hat OpenShift AI Self-Managed 3.5. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/working_with_ogx/index#llama-stack-to-ogx-migration_rag
9. Release notes, "Known issues", Red Hat OpenShift AI Self-Managed 3.5. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html/release_notes/known-issues_relnotes
