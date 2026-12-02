# Dashboard flags in `odh-dashboard-config`

Read this before you change a dashboard flag, when a dashboard menu is missing
or comes back, or when a request is about dashboard tiles, AutoML, AutoRAG or
usage data collection.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| One `OdhDashboardConfig` named `odh-dashboard-config` in `redhat-ods-applications`, owned by Application `010-rhoai-platform` | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/odhdashboardconfig.yaml` | [Edit the dashboard configuration][edit] |
| The Stage 010 values, their documented defaults and their support status are recorded in one place, the "OdhDashboardConfig" table of the component README | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/README.md` | [Dashboard configuration options][options] |
| A flag of a later stage is a JSON pointer in `ignoreDifferences`; the Sync hook Job of the owning stage patches it and names it in `demo.rhoai.io/writes-delegated`. The rule is in `gitops/AGENTS.md` ("Changes that delete or re-key objects") | `gitops/applications/010-rhoai-platform.yaml`; `git grep -n 'writes-delegated' -- gitops/stages` | n/a (Argo CD behaviour) |
| `observabilityDashboard` is written with its default value so that `validate.sh` can check it | `stages/010-openshift-ai-platform-foundation/validate.sh` | see `rhoai-observability` |
| `automl` and `autorag` are written `false` and are not delegated: both features are outside the demo scope | `docs/OPERATIONS.md` ("Ownership and stage boundaries") | n/a |
| Usage data collection stays at the product default. `disableTracking` is written with its default value, so the Settings section stays visible; Git holds no `odh-segment-key-config` | `odhdashboardconfig.yaml` in the same folder | [Usage data collection notice][notice] |
| The global prompt namespaces are written by `010-mlflow`, not by this component | `gitops/stages/010-openshift-ai-platform-foundation/010-mlflow/enablement/enable-job.yaml` | [Configure global prompt registry namespaces][prompts] |

## Procedure

1. Pick the owner. A Stage 010 flag changes in `odhdashboardconfig.yaml`. A
   flag of a later stage goes in that stage's enable Job, named in its
   `demo.rhoai.io/writes-delegated` annotation, with its pointer in the
   `ignoreDifferences` list of `010-rhoai-platform`.
2. Look up the option name and default in [Dashboard configuration options][options].
   Record a preview status in the README of the owning component
   (`gitops/AGENTS.md`, "Layout").
3. Check statically: `scripts/stage-apps.sh check-delegations`.
4. Deploy and validate the owning stage with its `deploy.sh` and `validate.sh`.
5. Read-only checks, after the OpenShift safety guard in `AGENTS.md`:

   ```bash
   oc get odhdashboardconfig odh-dashboard-config -n redhat-ods-applications \
     -o jsonpath='{.spec.dashboardConfig}{"\n"}'
   scripts/stage-apps.sh delegated 010 OdhDashboardConfig \
     odh-dashboard-config redhat-ods-applications --group opendatahub.io
   ```

## Pitfalls

- A flag patched live without a delegated pointer is reverted by self-heal.
- Removing a pointer makes Argo CD restore the Git value at the next sync. The
  Git value of a delegated flag otherwise applies only when the object is
  created.
- The API version is `opendatahub.io/v1alpha`, with no digit after `alpha`.
  Copy it exactly.
- A `disable*` option hides a feature when it is `true`. Every other option
  enables one. Check the name in the options table before you set it.
- A visible menu does not mean the feature works. The DSC component must be
  `Managed` too.
- `groupsConfig` and `disableHardwareProfiles` are listed as no longer used in
  the [options table][options]. Do not add them.
- The documentation disagrees on `disableTracking`: [Hide the section][hide]
  says it only hides the Settings section, the [options table][options] says
  `true` also disables tracking. To stop the collection, add the change from
  [Disable by using the CLI][disable-cli] as a Stage 010 manifest and record
  it in the component README.

[edit]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#editing-the-dashboard-configuration_dashboard
[options]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#ref-dashboard-configuration-options_dashboard
[prompts]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#configuring-global-prompt-registry-namespaces_dashboard
[notice]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#usage-data-collection-notice-for-openshift-ai
[disable-cli]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#disabling-usage-data-collection-cli_data-collection
[hide]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#hiding-usage-data-collection-ui_data-collection
