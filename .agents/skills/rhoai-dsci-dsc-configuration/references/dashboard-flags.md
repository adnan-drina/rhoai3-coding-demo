# Dashboard flags in `odh-dashboard-config`

Read this before you change a dashboard flag, when a dashboard menu is missing
or comes back, or when a request is about dashboard tiles, AutoML, AutoRAG or
usage data collection.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| One `OdhDashboardConfig` named `odh-dashboard-config` in `redhat-ods-applications`, owned by Application `010-rhoai-platform` | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/odhdashboardconfig.yaml` | [Edit the dashboard configuration][edit] |
| The Stage 010 values, their documented defaults and their support status are recorded in one place, the "OdhDashboardConfig" table of the component README | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/README.md` | [Dashboard configuration options][options] |
| Every flag the demo uses is in this file in its final state, with a comment naming the stage that uses it; no hook Job patches the object. The rule is in `gitops/AGENTS.md` ("Changes that delete or re-key objects") | `odhdashboardconfig.yaml` in the same folder; `scripts/stage-apps.sh check-delegations` | n/a (Argo CD behaviour) |
| `observabilityDashboard` is written with its default value so that `validate.sh` can check it | `stages/010-openshift-ai-platform-foundation/validate.sh` | see `rhoai-observability` |
| `automl` and `autorag` are written `false`: both features are outside the demo scope | `docs/OPERATIONS.md` ("Ownership and stage boundaries") | n/a |
| Usage data collection stays at the product default. `disableTracking` is written with its default value, so the Settings section stays visible; Git holds no `odh-segment-key-config` | `odhdashboardconfig.yaml` in the same folder | [Usage data collection notice][notice], [Disable by using the CLI][disable-cli], [Hide the section][hide] |
| The global prompt namespace `ai-curated-prompts` (`globalMLflowNamespaces`, `globalProjectPrompts: true`) is declared here for `010-mlflow`, which creates the namespace | `odhdashboardconfig.yaml`, `gitops/stages/010-openshift-ai-platform-foundation/010-mlflow/prompts/namespace.yaml` | [Configure global prompt registry namespaces][prompts] |
| `genAiStudioConfig.aiAssetCustomEndpoints.clusterDomains` holds a placeholder; the Stage 010 `deploy.sh` replaces it with the cluster ingress domain through a Kustomize patch on the Application | `odhdashboardconfig.yaml`, `stages/010-openshift-ai-platform-foundation/deploy.sh` | n/a |

## Procedure

1. Change the flag in `odhdashboardconfig.yaml`, under the comment of the
   stage that uses it. When a later stage depends on it, add the flag to the
   check in that stage's `deploy.sh`.
2. Look up the option name and default in [Dashboard configuration options][options].
   Record a preview status in the README of the owning component
   (`gitops/AGENTS.md`, "Layout").
3. Check statically: `scripts/stage-apps.sh check-delegations`.
4. Deploy Stage 010 with its `deploy.sh`, then validate the stage that uses
   the flag with its `validate.sh`.
5. Read-only checks, after the OpenShift safety guard in `AGENTS.md`:

   ```bash
   oc get odhdashboardconfig odh-dashboard-config -n redhat-ods-applications \
     -o jsonpath='{.spec.dashboardConfig}{"\n"}'
   ```

## Pitfalls

- A flag patched live is reverted by self-heal. Change it in Git.
- The API version is `opendatahub.io/v1alpha`, with no digit after `alpha`.
  Copy it exactly.
- A `disable*` option hides a feature when it is `true`. Every other option
  enables one. Check the name in the options table before you set it.
- A visible menu does not mean the feature works. The DSC component must be
  `Managed` too.
- `groupsConfig` and `disableHardwareProfiles` are listed as no longer used in
  the [options table][options]. Do not add them.
- The documentation disagrees on what `disableTracking: true` does, and how to stop the collection: `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/README.md` (alignment table, "Usage data collection").

[edit]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/managing_resources/index#editing-the-dashboard-configuration_dashboard
[options]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/managing_resources/index#ref-dashboard-configuration-options_dashboard
[prompts]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/managing_resources/index#configuring-global-prompt-registry-namespaces_dashboard
[notice]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/managing_resources/index#usage-data-collection-notice-for-openshift-ai
[disable-cli]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/managing_resources/index#disabling-usage-data-collection-cli_data-collection
[hide]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/managing_resources/index#hiding-usage-data-collection-ui_data-collection
