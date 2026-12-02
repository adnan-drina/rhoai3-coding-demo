---
name: ocp-lightspeed-about
metadata:
  author: rhoai3-coding-demo
  version: 4.0.0
  product: ocp_lightspeed
  docs-version: "2.0"
  skill-group: "OpenShift Platform"
description: >
  Use when explaining OpenShift Lightspeed on this demo cluster: the console AI
  assistant whose operator the environment provisioner installs and whose
  OLSConfig Stage 040 manages in Git, its models (Qwen through MaaS by default,
  Nemotron 3 Ultra as the manual fallback), data handling, whether to install
  or move the operator into Git, using the console chat or REST API, which
  operator release the cluster runs, release notes and known issues, and which
  documentation set fits it. Do NOT use for OLSConfig changes (use
  ocp-lightspeed-configure) or failures and unready pods (use
  ocp-lightspeed-troubleshoot).
---

# OpenShift Lightspeed: what it is here

Thin skill: repo decisions here, product concepts, install, usage and release
content in the linked OpenShift Lightspeed documentation. The documentation
set and the observed operator versions live in
`.agents/references/red-hat-doc-map.yaml` (`products.ocp_lightspeed`,
`docs_version` and `pin.none`).

## When to use

- Someone asks whether Lightspeed is part of the demo or uses its models.
- A fresh cluster lacks Lightspeed, or someone proposes managing the operator
  in Git.
- Showing the console assistant, or calling its REST API from a tool.
- The provisioner's Automatic `stable` subscription moved the operator and
  someone asks what changed, or whether the doc map's set still fits.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| The provisioner installs the operator (channel `stable`, Automatic; no Subscription in Git); Stage 040 `040-openshift-lightspeed` owns the OLSConfig | `gitops/stages/040-governed-models-as-a-service/040-openshift-lightspeed/`, `docs/OPERATIONS.md` (Fresh environment baseline) | [Overview][overview], [How Operators are installed][operators] |
| Moving the operator into Git is not planned; it would need a stage owner, a Subscription and a doc-map `pin` replacing `pin.none` | `.agents/references/red-hat-doc-map.yaml` | [Supported product subscriptions][subs] |
| The plugin `lightspeed-console-plugin` is in the Git-owned Console `spec.plugins` list, so a reinstall needs no console patch | `gitops/stages/010-openshift-ai-platform-foundation/010-console-observability/console-plugins.yaml` | [Supported interfaces][interfaces], [Install from the software catalog][catalog] |
| Lightspeed answers on Qwen through MaaS by default; Nemotron 3 Ultra through MaaS is the approved external fallback, selected by hand while Qwen is parked; the provisioner's Azure OpenAI stays as a third provider | `040-openshift-lightspeed/olsconfig.yaml`, `stages/040-governed-models-as-a-service/lightspeed/select-model.sh` | [LLM requirements][llm] |
| The OpenShift AI provider type (`rhoai_vllm`) is used against the MaaS gateway's OpenAI-compatible `/v1` API with a MaaS key | `040-openshift-lightspeed/` | [Red Hat OpenShift AI][llm-rhoai] |
| A Stage 040 component, not a workshop exercise: demo flows use the governed MaaS models directly; no repo script or tool calls the Lightspeed REST API | `gitops/stages/040-governed-models-as-a-service/040-openshift-lightspeed/README.md` | [Using the chat window][chat], [Interacting with the API][api] |
| The "2.0" documentation set is used for the 2.0.x operator; observed versions with dates are recorded once, in the doc map `pin.none` | `.agents/references/red-hat-doc-map.yaml` | [Release notes][relnotes] |
| Autonomous agents (2.0, Technology Preview, OpenShift 5.0 only) are not deployed: the cluster runs OpenShift 4.22 | `040-openshift-lightspeed/olsconfig.yaml` | [Version 2.0][v20] |

## Procedure

1. Do not install or remove the operator from this repo; route a missing or
   broken operator to the provisioner (`docs/TROUBLESHOOTING.md`, "A fresh
   cluster is available but the baseline has exceptions"). If that decision
   changes, author a GitOps component per `.agents/rules/gitops.md`, follow
   the linked install section, and replace `pin.none` with a pin.
2. Before using the chat or API, check service health
   (`ocp-lightspeed-troubleshoot`); a Succeeded operator with an unready API
   returns errors in the chat. Take API tokens from the documented
   authentication flow; never paste them into Git or chat.
3. On an operator update: read the installed CSV version (read-only, after
   the OpenShift safety guard in `AGENTS.md`), then that version's release
   notes and known issues, not only the newest; update `pin.none` with the
   dated observation.
4. If Red Hat publishes another documentation set (for example `/2.1/`),
   follow `route_update_rules.when_upgrading_product` in the doc map and
   `project-red-hat-doc-skill-authoring`.

## Pitfalls

- Version naming: Red Hat published the "2.0" set on 2026-11-12; before that
  the only set was labelled "1.0" and also carried the 1.1.x and 2.0 notes.
  Link `/2.0/`. Four data-handling anchors in the About book moved to the
  `_ols-model-provider-evaluation-results` suffix in 2.0.
- Operator `Succeeded` is not service health. On the observed cluster the
  OLSConfig was NotReady; see `ocp-lightspeed-troubleshoot`.
- Never patch the cluster Console `spec.plugins` by hand; Stage 010 owns that
  list by server-side apply.
- Questions leave the cluster to the configured provider. With Qwen they stay
  on the cluster; with the Nemotron fallback they go to an external provider
  through MaaS. Feedback and transcripts may be collected. Read
  [data flow][dataflow], [how data is used][datause] and
  [disabling data collection][datacollection] before demoing with sensitive
  content.
- 2.0 [known issue][v20-known]: the tool classifier can reject a large tool
  result as malicious; 2.0.1 fixes inspection regressions and says why a
  result is rejected. Keep tool inspection on (`ocp-lightspeed-configure`).
- An API call can fail for authentication or RBAC reasons that look like
  service faults; read [API authentication requirements][authmatrix].

## Official documentation (OpenShift Lightspeed, "2.0" set)

| Topic | Section |
|---|---|
| Overview and requirements | [Overview][overview], [OpenShift requirements][ocpreq], [LLM requirements][llm], [Restricted networks][disconnected] |
| Data handling | [Data flow architecture][dataflow], [How your data is used][datause], [Telemetry and transcripts][telemetry], [Disabling data collection][datacollection] |
| Install | [How Operators are installed][operators], [Subscriptions][subs], [From the software catalog][catalog] |
| Use | [Chat window][chat], [Attaching a resource][attach], [Troubleshooting alerts][alerts] |
| REST API | [Interacting with the API][api], [Authentication requirements][authmatrix] |
| Releases | [Release notes (1.0 to 2.0.1)][relnotes], [Version 2.0.1][v201], [Version 2.0][v20], [2.0 known issues][v20-known] |

## Related skills

`ocp-lightspeed-configure`, `ocp-lightspeed-troubleshoot`,
`rhoai-maas-governance`, `ocp-web-console`, `ocp-gitops-operator`.

[overview]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/about/index#ols-openshift-lightspeed-overview_ols-about-openshift-lightspeed
[interfaces]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/about/index#ols-con-supported-interfaces_ols-about-openshift-lightspeed
[ocpreq]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/about/index#ols-openshift-requirements_ols-about-openshift-lightspeed
[llm]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/about/index#ols-large-language-model-requirements_ols-about-openshift-lightspeed
[llm-rhoai]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/about/index#rhoai_ols-large-language-model-requirements
[disconnected]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/about/index#about-running-openshift-lightspeed-in-disconnected-mode_ols-model-provider-evaluation-results
[dataflow]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/about/index#ols-data-flow-architecture_ols-model-provider-evaluation-results
[datause]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/about/index#ols-about-data-use_ols-model-provider-evaluation-results
[telemetry]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/about/index#ols-about-data-telemetry-transcript-and-feedback-collection_ols-model-provider-evaluation-results
[subs]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/install/index#about-subscription-requirements_ols-installing-openshift-lightspeed
[operators]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/install/index#ols-about-adding-operators-to-a-cluster_ols-installing-openshift-lightspeed
[catalog]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/install/index#ols-installing-operator-from-software-catalog_ols-installing-openshift-lightspeed
[chat]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/operate/index#ols-initiating-chat-using-chat-window_ols-using-openshift-lightspeed
[attach]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/operate/index#ols-attaching-a-resource-object-to-your-query_ols-using-openshift-lightspeed
[alerts]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/operate/index#ols-using-lightspeed-to-troubleshoot-alerts_ols-using-openshift-lightspeed
[datacollection]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/operate/index#ols-disabling-data-collection-operator_ols-using-openshift-lightspeed
[api]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/operate/index#ols-interacting-with-the-api
[authmatrix]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/operate/index#ols-api-authentication-matrix_ols-interacting-with-the-api
[relnotes]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/release_notes/index#ols-release-notes
[v201]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/release_notes/index#ols-2-0-1-release-notes_ols-release-notes
[v20]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/release_notes/index#ols-2-0-release-notes_ols-release-notes
[v20-known]: https://docs.redhat.com/en/documentation/red_hat_openshift_lightspeed/2.0/html-single/release_notes/index#ols-2-0-known-issues_ols-release-notes
