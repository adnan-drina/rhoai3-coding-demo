---
name: rhoai-dashboard-customization
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: rhoai
  docs-version: "3.5"
  skill-group: "RHOAI Platform"
description: >
  Use when reviewing or changing the OdhDashboardConfig odh-dashboard-config
  (gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/odhdashboardconfig.yaml):
  feature flags and which stage owns each through the 010-rhoai-platform
  ignoreDifferences delegation, a menu that is missing or reverted,
  application tiles (OdhApplication, Explore/Enabled, notebookController),
  a request to show AutoML or AutoRAG (automl/autorag flags, not deployed),
  or Red Hat usage data collection (disableTracking, odh-segment-key-config).
  Do NOT use for access groups (use rhoai-users-groups-access), MaaS usage
  telemetry (use rhoai-maas-governance) or basic workbenches (use
  rhoai-basic-workbenches).
---

# RHOAI dashboard customization

Thin skill: repo decisions and pitfalls here, option names, defaults and
product behavior in the linked OpenShift AI 3.5 sections. Detailed record:
`gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/README.md`
("Delegation model", "OdhDashboardConfig").

## When to use

- A change touches `odhdashboardconfig.yaml` or a stage Job that patches
  `odh-dashboard-config`; a menu is missing or flips back after a sync.
- A new stage needs its own dashboard flag.
- A request to add, hide or enable a tile, or to show AutoML or AutoRAG.
- A question whether this demo sends usage data to Red Hat.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| One `OdhDashboardConfig` (`opendatahub.io/v1alpha`) `odh-dashboard-config` in `redhat-ods-applications`, owned by `010-rhoai-platform`, sync-wave 4 | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/odhdashboardconfig.yaml` | [Edit the dashboard configuration][edit] |
| Stage 010 non-default values: `connectionTest: true` (Technology Preview), `disableKueue: false` (Developer Preview), `disableModelCatalog`/`disableModelRegistry: true`, `genAiStudio: false`, `modelAsService: false`; the delegated ones are first-creation seeds. Defaults written down for `observabilityDashboard`, `disableTracking`, `automl`, `autorag` and other flags | same file; README "OdhDashboardConfig" table | [Dashboard configuration options][options] |
| Later stages own their flags: the Application lists each one as a JSON pointer in `ignoreDifferences` with `RespectIgnoreDifferences=true`, and the owning stage's Sync-hook Job patches it | `gitops/applications/010-rhoai-platform.yaml` | — (repo GitOps rule) |
| Owners: Stage 030 (`agentsCatalog`, `disableModelCatalog`, `disableModelRegistry`, `toolCalling`, `mcpCatalog`, `mcpRegistry`); Stage 040 (`genAiStudio`, `modelAsService`, `vLLMDeploymentOnMaaS` and the other Gen AI flags, `/spec/genAiStudioConfig`); Stage 010 `010-mlflow` (`globalProjectPrompts`, `/spec/globalMLflowNamespaces`); Stage 050 (`disableLMEval`); Stage 060 (`agentOps`) | `gitops/stages/030-private-model-serving/030-private-model-serving/model-discovery/enable-job.yaml`, `gitops/stages/040-governed-models-as-a-service/040-maas-platform/jobs/enable-maas-job.yaml`, `gitops/stages/010-openshift-ai-platform-foundation/010-mlflow/enablement/enable-job.yaml`, `gitops/stages/050-model-evaluation/050-model-qualification/evaluation-enablement/enable-job.yaml`, `gitops/stages/060-agent-runtime-and-agentops/060-agent-console/enable-job.yaml` | [Dashboard configuration options][options], [Global prompt registry namespaces][prompts] |
| Delegated fields keep a Git value only for first creation; after that the owning stage wins | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/README.md` | — |
| Tiles: no `OdhApplication` (`dashboard.opendatahub.io/v1`) in Git, so Explore shows only product tiles; `enablement`, `disableInfo`, `disableISVBadges` are absent (defaults) | none under `gitops/`; `odhdashboardconfig.yaml` (fields absent) | [Add an application][add], [Prevent users from adding applications][prevent], [Show or hide information][info] |
| `spec.notebookController` is absent, so the Start basic workbench tile stays (DSC `workbenches` is `Managed`) | `odhdashboardconfig.yaml`; `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/datasciencecluster.yaml` | [Hide the default basic workbench application][hide-wb] |
| AutoML and AutoRAG (Technology Preview) are not deployed and are excluded from scope: `automl`/`autorag: false` are written down and not delegated | `odhdashboardconfig.yaml`; `docs/OPERATIONS.md`; `stages/010-openshift-ai-platform-foundation/README.md` | [AutoML][automl], [AutoRAG][autorag] |
| No AutoRAG test data, run or vector database in Git. Parts a run could use do exist: OGX (Stage 040), DSC `aipipelines` (Stage 050), MLflow (Stage 010); the only pipeline server is in the admin-only `evaluated-models` project | `gitops/stages/040-governed-models-as-a-service/040-maas-platform/jobs/enable-maas-job.yaml`, `gitops/stages/050-model-evaluation/050-model-qualification/evaluation-enablement/enable-job.yaml`, `gitops/stages/050-model-evaluation/050-model-qualification/pipeline-server.yaml` | see `rhoai-ai-pipelines` |
| Red Hat usage data collection stays at the product default: `odh-segment-key-config` is not in Git; `disableTracking: false` (default) is written down so the Settings section stays visible | none under `gitops/`; `odhdashboardconfig.yaml` | [Usage data collection notice][notice], [Disable by using the CLI][disable-cli] |

## Procedure

1. Pick the owner. A Stage 010 flag changes in `odhdashboardconfig.yaml`. A
   flag for a later stage goes in that stage's enable Job (declared in its
   `demo.rhoai.io/writes-delegated` annotation), and its pointer goes into the
   `010-rhoai-platform` `ignoreDifferences` list. Static check:
   `scripts/stage-apps.sh check-delegations` (also run by
   `scripts/validate-stage-flow.sh`).
2. Look up the option name, default and support status in [Dashboard
   configuration options][options]; record any preview status in the owning
   component README ("Alignment with official guidance").
3. Tiles: add the field to `odhdashboardconfig.yaml`, or put an
   `OdhApplication` in `redhat-ods-applications` from the component that
   delivers the application (`oc explain odhapplication.spec` first). Add a
   tile only for a capability the demo deploys and validates. SaaS tile keys
   are typed in the dashboard ([enable a tile][enable]), never committed.
4. AutoML or AutoRAG: agree the scope change first and label it Technology
   Preview in READMEs and talk tracks ([AutoML limitations][automl-tp],
   [AutoRAG limitations][autorag-tp]). Pick the owning stage, delegate the flag
   and set it from that stage's enable Job, as Stage 040 does for
   `guardrails`. Give the project a pipeline server and S3 connection
   (`rhoai-ai-pipelines`); route AutoRAG foundation and embedding models
   through MaaS; keep test data in Git without customer content; add a check
   to the stage's `validate.sh`.
5. Usage data: to stop collection, add the `odh-segment-key-config` change
   from [Disable by using the CLI][disable-cli] as a Stage 010 manifest; to
   only hide the Settings section, set `disableTracking: true`. Record the
   choice in the rhoai-platform README.
6. Deploy and validate the owning stage, for example
   `./stages/010-openshift-ai-platform-foundation/validate.sh` (checks
   `observabilityDashboard`) or the later stage's `validate.sh`.
7. Read-only check, after the OpenShift safety guard in `AGENTS.md`:

   ```bash
   oc get odhdashboardconfig odh-dashboard-config -n redhat-ods-applications \
     -o jsonpath='{.spec.dashboardConfig}{"\n"}{.spec.notebookController}{"\n"}'
   scripts/stage-apps.sh delegated 010 OdhDashboardConfig \
     odh-dashboard-config redhat-ods-applications --group opendatahub.io
   oc get odhapplications -n redhat-ods-applications
   oc get configmap odh-segment-key-config -n redhat-ods-applications -o yaml
   ```

## Pitfalls

- A flag patched live without a delegated pointer is reverted by self-heal.
  Removing a pointer makes Argo CD restore the Git value on the next sync.
- `disable*` options hide a feature when `true`; the others enable it. Check
  each name in the options table before setting it.
- A visible menu or an enabled tile does not mean the component works; the
  DSC component must be `Managed` too (see `rhoai-dsci-dsc-configuration`).
- `disableHardwareProfiles` and `groupsConfig` are no longer used in 3.5
  ([Dashboard configuration options][options]).
- Disabling a connected application means uninstalling its Operator
  ([Disable connected applications][disable]); GitOps owns the Subscriptions,
  so ask first and remove it through Git.
- Hiding the basic workbench tile does not remove workbenches; DSC
  `workbenches` still controls the component.
- The 3.5 docs disagree on `disableTracking`: [Hide the section][hide] says it
  only hides the UI, the [options table][options] says `true` also stops
  tracking. To stop collection, use [Disable by using the CLI][disable-cli].
- Read the AutoML task types and data limits in the guide before promising a
  data set.

## Official documentation (OpenShift AI 3.5)

| Topic | Section |
|---|---|
| Dashboard config | [Customize the dashboard][chapter], [Edit the configuration][edit], [Options, defaults, preview status][options], [Global prompt namespaces][prompts] |
| Application tiles | [Manage applications in the dashboard][apps], [Add][add], [Prevent adding][prevent], [Show or hide information][info], [Hide the basic workbench tile][hide-wb], [Disable connected applications][disable] |
| User tile flow | [View connected applications][view], [Enable a tile][enable], [Remove a disabled tile][remove] |
| AutoML, AutoRAG | [AutoML overview][automl], [AutoML limitations][automl-tp], [AutoRAG overview][autorag], [AutoRAG limitations][autorag-tp] |
| Usage data collection | [Notice][notice], [Disable by using the CLI][disable-cli], [Hide the section][hide] |

## Related skills

`rhoai-dsci-dsc-configuration`, `rhoai-users-groups-access`,
`rhoai-basic-workbenches`, `rhoai-ai-pipelines`, `rhoai-llama-stack`,
`rhoai-maas-governance`, `review-gitops-change`.

[chapter]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#customizing-the-dashboard
[edit]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#editing-the-dashboard-configuration_dashboard
[prompts]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#configuring-global-prompt-registry-namespaces_dashboard
[options]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#ref-dashboard-configuration-options_dashboard
[apps]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#managing-applications-that-show-in-the-dashboard
[add]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#adding-an-application-to-the-dashboard_dashboard
[prevent]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#preventing-users-from-adding-applications-to-the-dashboard_dashboard
[disable]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#disabling-applications-connected_dashboard
[info]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#showing-hiding-information-about-available-applications_dashboard
[hide-wb]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#hiding-the-default-basic-workbench-application_dashboard
[view]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_connected_applications/index#viewing-connected-applications_connected-apps
[enable]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_connected_applications/index#enabling-applications-connected_connected-apps
[remove]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_connected_applications/index#removing-disabled-applications_connected-apps
[automl]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_automl/index#automl-overview_automl
[automl-tp]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_automl/index#technology-preview-limitations_automl
[autorag]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_autorag/index#autorag-overview_autorag
[autorag-tp]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_autorag/index#technology_preview_limitations
[notice]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#usage-data-collection-notice-for-openshift-ai
[disable-cli]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#disabling-usage-data-collection-cli_data-collection
[hide]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#hiding-usage-data-collection-ui_data-collection
