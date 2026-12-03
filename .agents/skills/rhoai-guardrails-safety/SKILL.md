---
name: rhoai-guardrails-safety
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: rhoai
  skill-group: "RHOAI Platform"
description: >
  Use when changing or debugging runtime guardrails in this repo: the two
  Git-managed NemoGuardrails resources (the playground's in demo-sandbox,
  candidate-guardrails in evaluated-models), the playground guardrail
  adapter, their judge and guard models, or a proposed new rail or detector.
---

# RHOAI Guardrails Safety

Two `NemoGuardrails` resources, both in Git. The playground's is explained in
`gitops/stages/040-governed-models-as-a-service/040-genai-studio/README.md` ("Guardrails"), the qualification
candidate's in `gitops/stages/050-model-evaluation/050-model-qualification/README.md`.

## When to use

- The playground offers no guardrails, lets a message through that it should block, or a check fails.
- A guarded risk scan scores far better than the bare one, or its attempts go unanswered.
- Changing rails, prompts, the judge or guard model, or their token caps.
- Someone proposes a new `NemoGuardrails`, a `GuardrailsOrchestrator`, detector models, or a guardrail in front of
  the coding agents.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| NeMo Guardrails only; no FMS `GuardrailsOrchestrator` | not in Git | [Migrate from FMS to NeMo][migrate] |
| The dashboard flag `guardrails` is set by the `job-enable-dsc-maas` Sync hook on a delegated field, and the Stage 040 validator requires it | `gitops/stages/040-governed-models-as-a-service/040-maas-platform/jobs/enable-maas-job.yaml` | [NeMo Guardrails][nemo] |
| The TrustyAI component, which serves the `NemoGuardrails` kind, is set `Managed` by the Stage 050 enable hook | `gitops/stages/050-model-evaluation/050-model-qualification/evaluation-enablement/enable-job.yaml` | [Basic deployment][basic] |
| Playground: Git owns `nemoguardrails` in `demo-sandbox`. The dashboard would create one only when absent, with a placeholder judge that cannot judge. Ours keeps the dashboard's self-check rails and prompts. A hook Job renders the config with the MaaS gateway URL, because NeMo reads `base_url` only from its config; the key is the `playground-sandbox` subscription key | `gitops/stages/040-governed-models-as-a-service/040-genai-studio/nemoguardrails.yaml`, `gitops/stages/040-governed-models-as-a-service/040-genai-studio/playground-guardrails-config.yaml`, `gitops/stages/040-governed-models-as-a-service/040-genai-studio/playground-endpoint-provisioner-job.yaml` | [CR configuration reference][crref], [Guardrails in the playground][pg] |
| Playground adapter: the playground backend sends an inline `guardrails.config`. The server shipped with 3.5.2 and 3.5.3 refuses it (RHOAIENG-83465), and the backend counts an error as not flagged. Git owns Service `nemoguardrails` and points it at an adapter that swaps in the server-side `config_id` and the judge model | `gitops/stages/040-governed-models-as-a-service/040-genai-studio/playground-guardrails-adapter.yaml` | [Check content without generation][checkonly] |
| Playground judge: Qwen 3.8 through MaaS. The key covers only the models of its subscription. Mistral Small 4 has its own gateway listener, GPT-6 Luna rejects the rails' `max_tokens` and Claude rejects a temperature below 1, so none of them can judge | `gitops/stages/040-governed-models-as-a-service/040-genai-studio/playground-guardrails-config.yaml`, `gitops/stages/040-governed-models-as-a-service/040-model-access/playground-sandbox-access.yaml` (`modelRefs`) | [Separate self-check model][selfcheck] |
| Candidate: `candidate-guardrails` in `evaluated-models` has self-check input and output rails judged by a separate guard model, so every candidate stands behind the same guard and none checks itself. Models are reached through their in-project predictor Services. A hook writes `config.yaml` from the guarded-model annotation, with the token caps of the main model and the guard | `gitops/stages/050-model-evaluation/050-model-qualification/guardrails/candidate-guardrails.yaml`, `gitops/stages/050-model-evaluation/050-model-qualification/maas-key-provisioner.yaml` (`max_tokens` under `parameters`), `gitops/stages/050-model-evaluation/050-model-qualification/guardrail-gpt-oss-safeguard-20b.yaml` | [Self-check rails][selfcheckrails], [Deploy with an LLM][withllm] |
| The qualification pipeline scans the guarded endpoint with the same scan as the bare model. The guarded attack success rate is the risk gate; the bare one is reported | `stages/050-model-evaluation/qualification/pipeline.py` | not product guidance |
| The candidate guardrail traces its rails and messages to a collector that forwards to Tempo and MLflow | `gitops/stages/050-model-evaluation/050-model-qualification/guardrails/guardrail-trace-collector.yaml` | [OpenTelemetry for NeMo][otel] |

## Procedure

1. Change rails, prompts, a judge or a cap in the component, never on the live CR.
2. Deploy and validate the owning stage, after the cluster guard in root `AGENTS.md`:

   ```bash
   ./stages/040-governed-models-as-a-service/deploy.sh && ./stages/040-governed-models-as-a-service/validate.sh
   ./stages/050-model-evaluation/deploy.sh && ./stages/050-model-evaluation/validate.sh
   ```

   What the two validators check and what stays a check by hand:
   `gitops/stages/050-model-evaluation/050-model-qualification/README.md` ("Validation").
3. Inspect, read-only:

   ```bash
   oc get nemoguardrails.trustyai.opendatahub.io -n demo-sandbox
   oc get nemoguardrails.trustyai.opendatahub.io -n evaluated-models
   oc logs deploy/candidate-guardrails -n evaluated-models --since=10m | grep -i -E 'error|timed out'
   ```

4. A new guardrail resource needs its own component folder with a README, and a validator check that sends one
   allowed and one blocked request.

## Pitfalls

- The playground toggles fail open: any check error passes the message. That happens while Argo CD has not synced
  the Git resource (the dashboard's placeholder judge), without the adapter, and when the judge is stopped or slower
  than the 30 s of the guardrail pod's proxy.
- A renewed MaaS key reaches the playground guardrail pod only when the pod restarts.
- Garak counts an HTTP error as a refusal, so a failing, slow or rate-limited judge makes a guarded scan look safer
  than it is. The verdict counts unanswered attempts and voids a result past `UNANSWERED_BUDGET` in `pipeline.py`.
  Read the guardrail pod log before you trust a guarded result.
- A guarded call must finish inside the evaluation sidecar's 30 s limit: input check, generation and output check
  together. Keep the guard in the cluster and cap the main model's output.
- A self-check cut off by its token cap answers empty, and the rail counts that as a block. A guard cap that is too
  small adds refusals the guard never judged.
- Why no guardrail stands in front of the coding agents:
  `gitops/stages/050-model-evaluation/050-model-qualification/README.md` ("Candidate guardrail", "Guardrail scope").
- The MaaS gateway answers TLS only for its listener hostnames, and the `NemoGuardrails` CR has no `hostAliases`. A
  guardrail reaches MaaS through the public hostname, not through the gateway's internal Service.
- The server shipped with 3.5.2 (nemoguardrails 0.24) fails a chat request that carries `stop`
  (`got multiple values for keyword argument 'stop'`) and answers it with HTTP 200 and the text
  `Internal server error`. Garak sends `stop` by default, so the pipeline sets `suppressed_params` in the benchmark
  parameter `model_parameters` (`INTENTS_TARGET_PARAMETERS`). The scan image drops `model.parameters`.
- The same server sends a model's `parameters` verbatim. Put a request field such as `chat_template_kwargs` directly
  under `parameters`; a LangChain-style `extra_body` gets HTTP 400.
- 3.5.2 operator: set `caBundleConfig.configMapNamespace`, keep one ConfigMap per `nemoConfigs` entry, and with
  `enable-auth` give callers an unnamed `get` on services in the project. Symptoms: `docs/TROUBLESHOOTING.md`,
  "NeMo Guardrails Creates No Deployment" and the two "Guarded Garak ..." sections.

## Official documentation

| Topic | Section |
|---|---|
| NeMo Guardrails | [Overview][nemo], [Basic deployment][basic], [Deploy with an LLM][withllm] |
| Rails | [Self-check rails][selfcheckrails], [Separate self-check model][selfcheck], [Check content without generation][checkonly] |
| Reference | [CR configuration reference][crref] |
| Observability | [OpenTelemetry for NeMo][otel] |
| Playground | [Guardrails in the playground][pg] |
| FMS | [Migrate from FMS to NeMo][migrate] |

## Related skills

`rhoai-gen-ai-playground`, `rhoai-evaluation`, `rhoai-maas-governance`.

[nemo]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/enabling_ai_safety_with_guardrails/index#enabling-ai-safety-with-nemo-guardrails_nemo-guardrails
[basic]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/enabling_ai_safety_with_guardrails/index#configuring-nemo-guardrails-basic-deployment_nemo-guardrails
[withllm]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/enabling_ai_safety_with_guardrails/index#deploying-the-nemo-guardrails-service-with-an-llm_nemo-guardrails
[selfcheckrails]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/enabling_ai_safety_with_guardrails/index#adding-llm-self-check-guardrails_nemo-guardrails
[selfcheck]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/enabling_ai_safety_with_guardrails/index#using-a-separate-model-for-self-check-guardrails_nemo-guardrails
[checkonly]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/enabling_ai_safety_with_guardrails/index#checking-content-against-guardrails-without-generating-responses_nemo-guardrails
[crref]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/enabling_ai_safety_with_guardrails/index#nemo-guardrails-custom-resource-configuration-reference_nemo-guardrails
[otel]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/enabling_ai_safety_with_guardrails/index#configuring-observability-for-nemo-guardrails-with-opentelemetry_nemo-guardrails
[migrate]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/enabling_ai_safety_with_guardrails/index#migrating-from-fms-to-nemo-guardrails_migrating-from-fms-to-nemo-guardrails
[pg]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/experimenting_with_models_in_the_gen_ai_playground/index#configure-guardrails-in-the-playground_rhoai-user
