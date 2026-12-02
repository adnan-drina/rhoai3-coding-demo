---
name: ocp-lightspeed-configure
metadata:
  author: rhoai3-coding-demo
  version: 4.0.0
  product: ocp_lightspeed
  skill-group: "OpenShift Platform"
description: >
  Use when changing or debugging OpenShift Lightspeed on the demo cluster: the
  OLSConfig in 040-openshift-lightspeed, its providers and MaaS key Secrets,
  the default model and select-model.sh, or a console assistant that does not
  answer (OLSConfig ApiReady=False).
---

# OpenShift Lightspeed

Component `040-openshift-lightspeed`: one OLSConfig and the Job that keeps its MaaS key. One task script selects the default model. The component README, `gitops/stages/040-governed-models-as-a-service/040-openshift-lightspeed/README.md`, gives the reasons; `stages/040-governed-models-as-a-service/lightspeed/README.md` says when to run the script. A file named below without a folder is in the component folder. Take OLSConfig field names from the API reference or `oc explain olsconfig`, never from memory.

## When to use

- A change touches `olsconfig.yaml`, the key Job, the `openshift-lightspeed` subscription in `040-model-access`, or `select-model.sh`.
- Lightspeed should answer on another model, or its default model is about to be parked.
- The console assistant does not answer, or the OLSConfig is not Ready.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| The environment provisioner installs the operator. There is no Subscription in Git and none is planned: it would need a stage owner, a Subscription, and a pin in the doc map in place of `pin.none` | `kustomization.yaml` (header comment); `.agents/references/red-hat-doc-map.yaml` (`products.ocp_lightspeed`) | — |
| Git owns the OLSConfig `cluster` and the two MaaS key Secrets. The provisioner owns the operator and the Azure Secret `azure-api-keys`; a fault in either goes to the provisioner | `olsconfig.yaml`; `docs/TROUBLESHOOTING.md#a-fresh-cluster-is-available-but-the-baseline-has-exceptions` | [Configuring and deploying][configure] |
| Three providers, in this order: `qwen-maas` (the default), `nemotron-maas` (the fallback) and `Azure` (the provisioner's, kept). Both MaaS providers use the type `rhoai_vllm` against the `/v1` API of the MaaS gateway | `olsconfig.yaml` (`spec.llm.providers`, `spec.ols.defaultProvider`) | [Red Hat OpenShift AI as provider][llm-rhoai], [`.spec.llm.providers[]`][api-providers] |
| Provider URLs are placeholders in Git. The Stage 040 `deploy.sh` patches them onto the Application by provider index: the MaaS host for the first two, the Azure endpoint read from the live OLSConfig (never committed) for the third, or it removes the third when the environment has no Azure provider | `stages/040-governed-models-as-a-service/deploy.sh` | — |
| One MaaS key on the subscription `openshift-lightspeed` serves both MaaS providers. A Sync-hook Job keeps it in `qwen-maas-api-keys` (key `apitoken`) and copies it to `nemotron-maas-api-keys` | `maas-key-provisioner-job.yaml`; `gitops/stages/040-governed-models-as-a-service/040-model-access/openshift-lightspeed-access.yaml` | [Credentials secret (CLI)][secret-cli] |
| No CA ConfigMap: the certificate of the MaaS gateway is publicly trusted | `olsconfig.yaml` | [Trusted CA for the LLM][trusted-ca] |
| Lightspeed has one default provider and no failover. `select-model.sh nemotron` or `qwen` moves the default with a patch on the Application, because self-heal reverts a direct OLSConfig edit. A `deploy.sh` run returns to Qwen | `stages/040-governed-models-as-a-service/lightspeed/select-model.sh` | [Configuring and deploying][configure] |
| Each MaaS model entry sets its context window and its response token limit | `olsconfig.yaml` (`contextWindowSize`, `maxTokensForResponse`) | [Prompt is too long][toolong], [Truncated responses][truncated] |
| Cluster interaction is on (`introspectionEnabled`). Git sets no `toolsApprovalConfig`, so the documented defaults apply: approval for operations that are not read-only, and inspection of tool results. Do not switch them off | `olsconfig.yaml` | [Live cluster state][cluster], [Security defaults][security-defaults], [Tool-result inspection][tool-inspection] |
| Every other OLSConfig setting is the provisioner's original value, kept: the query filter, the conversation cache, data collection, the deployment replicas | `olsconfig.yaml` | [OLSConfig API][api], [Filtering and redacting][filters] |
| `lightspeed-console-plugin` is in the Console plugin list that Stage 010 owns, so a reinstalled operator needs no console patch. Never patch that list by hand | `gitops/stages/010-openshift-ai-platform-foundation/010-console-observability/console-plugins.yaml` | — |

## Procedure

1. Change the OLSConfig in `olsconfig.yaml`; self-heal reverts a live edit. When the provider list, its order or a provider name changes, change the index-based patch in `deploy.sh` and the names in `select-model.sh` and `validate.sh` in the same commit.
2. Deploy and validate. The cluster guard in root `AGENTS.md` comes first.

   ```bash
   ./stages/040-governed-models-as-a-service/deploy.sh
   ./stages/040-governed-models-as-a-service/validate.sh   # providers, key Secrets, API Ready; warns while the fallback is selected
   ```

3. Move the default model:

   ```bash
   ./stages/040-governed-models-as-a-service/lightspeed/select-model.sh nemotron   # before Qwen is parked
   ./stages/040-governed-models-as-a-service/lightspeed/select-model.sh qwen       # refused while Qwen has no replicas
   ```

4. Diagnose from status only; do not read Secret values. Then match the symptom to a pitfall below.

   ```bash
   oc get olsconfig cluster -o jsonpath='{.spec.ols.defaultProvider}{"\n"}{range .status.conditions[*]}{.type}={.status}{"\n"}{end}'
   oc get deployment lightspeed-app-server -n openshift-lightspeed
   ```

5. After a fix, confirm `ApiReady=True`, an available `lightspeed-app-server` and one answered question in the console panel ([Verifying the deployment][verify]).
6. Operator update. The provisioner's subscription updates the operator on its own. Read the installed CSV version, then the [release notes][relnotes] and [known issues][known] of that version, and record the observed version in `pin.none` of the doc map. A new documentation set follows `project-red-hat-doc-skill-authoring`.

## Pitfalls

- Two providers cannot share one `credentialsSecretRef`: the operator mounts one volume per provider Secret, and its Deployment update fails with a duplicate volume name. Give each provider its own Secret. That is why the Job copies the key.
- The readiness probe calls the default model. A parked or failing default makes `ApiReady=False` and the console panel silent, whatever other providers exist: `docs/TROUBLESHOOTING.md#lightspeed-api-unready-while-qwen-is-parked`.
- `select-model.sh` is for a parked Qwen, not a fix for a failing provider. Do not bypass readiness or patch the Deployment the operator generates.
- Azure is not the default provider. An Azure authentication error such as `AADSTS700016` is the provisioner's to correct: `docs/TROUBLESHOOTING.md#lightspeed-api-unready-azure-application-identity-not-found`. Never rotate, switch or commit a provider credential to work around it.
- A Succeeded CSV and non-empty Secret keys prove neither that a credential is valid nor that the service is healthy.
- `credentialHotReload` is off: a re-minted key reaches Lightspeed only after `lightspeed-app-server` restarts (component README, "Key lifecycle"). Each model switch also restarts it, for about a minute. A 502 in the console during a restart is expected: [502 Bad Gateway][502].
- A provider type fixes the request shape, and the OLSConfig has no switch for it. `rhoai_vllm` always sends `top_p` (0.95) and `frequency_penalty` (1.03); `openai` calls the Responses API. Probe a candidate model through MaaS with that shape before adding it; the component README records a model that failed both.
- With Qwen, questions and the cluster resources Lightspeed reads stay on the cluster. With Nemotron selected they go to an external provider through MaaS ([Data flow][dataflow]). Feedback and transcript collection is the provisioner's setting: [Disabling data collection][datacollection].
- Git adds no Lightspeed role bindings. Access is not open to every authenticated user: read the [RBAC framework][rbac] before announcing Lightspeed to workshop users.
- The OLSConfig keeps the provisioner's `agenticConsole` replica. Autonomous agents need OpenShift 5.0 ([Deploying autonomous agents][agentic]); on OpenShift 4.22 that console stays unready with `UnsupportedOCPVersion`. It is not a fault, and the demo configures no agents.

## Official documentation

| Topic | Section |
|---|---|
| Configure | [Configuring and deploying][configure], [Credentials secret (CLI)][secret-cli], [Trusted CA for the LLM][trusted-ca], [Verifying the deployment][verify] |
| Field reference | [OLSConfig API][api], [`.spec.llm.providers[]`][api-providers] |
| Provider requirements | [LLM requirements][llm], [Red Hat OpenShift AI as provider][llm-rhoai] |
| Access and redaction | [RBAC framework][rbac], [Filtering and redacting][filters] |
| Cluster interaction | [Live cluster state][cluster], [Security defaults][security-defaults], [Tool-result inspection][tool-inspection], [Deploying autonomous agents][agentic] |
| Data handling | [Data flow][dataflow], [Disabling data collection][datacollection] |
| Releases | [Release notes][relnotes], [Known issues][known] |
| Troubleshooting | [Troubleshooting][troubleshoot], [502 Bad Gateway][502], [Prompt is too long][toolong], [Truncated responses][truncated] |

## Related skills

`rhoai-maas-governance` (the subscription and its keys), `manage-resources` (parking and resuming Qwen), `ocp-web-console` (the Console plugin list), `rhoai-troubleshoot`.

[configure]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/configure/index#ols-configuring-openshift-lightspeed
[secret-cli]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/configure/index#ols-creating-the-credentials-secret-using-cli_ols-configuring-openshift-lightspeed
[trusted-ca]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/configure/index#ols-configuring-lightspeed-with-a-trusted-ca-certificate-for-the-llm_ols-configuring-openshift-lightspeed
[verify]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/configure/index#ols-verifying-openshift-lightspeed-deployment_ols-configuring-openshift-lightspeed
[rbac]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/configure/index#ols-about-lightspeed-and-role-based-access-control_ols-configuring-openshift-lightspeed
[filters]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/configure/index#ols-filtering-and-redacting-information_ols-configuring-openshift-lightspeed
[cluster]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/configure/index#about-cluster-interaction_ols-configuring-openshift-lightspeed
[security-defaults]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/configure/index#ols-security-defaults-by-deployment-mode_ols-configuring-openshift-lightspeed
[tool-inspection]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/configure/index#ols-ref-tool-result-safety-inspection_ols-configuring-openshift-lightspeed
[agentic]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/configure/index#ols-configuring-deploying-agentic-lightspeed
[api]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/configure/index#olsconfig-api
[api-providers]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/configure/index#spec-llm-providers-2
[llm]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/about/index#ols-large-language-model-requirements_ols-about-openshift-lightspeed
[llm-rhoai]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/about/index#rhoai_ols-large-language-model-requirements
[dataflow]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/about/index#ols-data-flow-architecture_ols-model-provider-evaluation-results
[datacollection]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/operate/index#ols-disabling-data-collection-operator_ols-using-openshift-lightspeed
[relnotes]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/release_notes/index#ols-release-notes
[known]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/release_notes/index#ols-2-0-known-issues_ols-release-notes
[troubleshoot]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/troubleshoot/index#ols-troubleshooting-openshift-lightspeed
[502]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/troubleshoot/index#ols-502-bad-gateway-errors_ols-troubleshooting-openshift-lightspeed
[toolong]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/troubleshoot/index#ols-proc-error-prompt-is-too-long_ols-troubleshooting-openshift-lightspeed
[truncated]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/troubleshoot/index#ols-proc-resolving-truncated-responses_ols-troubleshooting-openshift-lightspeed
