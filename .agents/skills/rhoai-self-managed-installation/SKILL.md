---
name: rhoai-self-managed-installation
metadata:
  author: rhoai3-coding-demo
  version: 4.0.0
  product: rhoai
  skill-group: "RHOAI Platform"
description: >
  Use when installing, upgrading or removing the OpenShift AI operator in
  Stage 010: the 010-rhoai-operator Application, its Subscription channel and
  OPERATOR_POLICY in scripts/lib.sh, cluster prerequisites, an install that
  does not converge, or a feature's support status in the release notes.
---

# OpenShift AI operator installation

Product procedure: the linked official sections. Component record:
`gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-operator/README.md`.

## When to use

- A change touches `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-operator/`
  or `gitops/applications/010-rhoai-operator.yaml`.
- A fresh cluster is prepared for Stage 010, or a document claims a supported
  OpenShift version, architecture or accelerator.
- The next minor release is planned, or `deploy.sh` refuses the catalog.
- Stage 010 does not converge: the `rhods-operator` CSV, `default-dsci` or
  `default-dsc` does not become ready.
- A README needs the support status of a feature or the tier of an API, or
  OpenShift AI must be removed from a cluster.

## Repo decisions

Paths that do not start with `gitops/`, `scripts/`, `docs/` or `.agents/` are
relative to `gitops/stages/010-openshift-ai-platform-foundation/`.

| Decision | Where in Git | Official section |
|---|---|---|
| CLI install method in GitOps: Namespace `redhat-ods-operator`, an OperatorGroup with no `targetNamespaces`, Subscription `rhods-operator` | `010-rhoai-operator/namespace.yaml`, `operator-group.yaml`, `subscription.yaml` | [Install the Operator by using the CLI][op-cli] |
| The operator has its own Application. DSCI, DSC, `Auth` and the dashboard configuration are in `010-rhoai-platform`, so a channel change does not re-sync the DSC | `gitops/applications/010-rhoai-operator.yaml`, `gitops/applications/010-rhoai-platform.yaml` | [Install and manage components][comp] |
| `DISABLE_DSC_CONFIG` in the Subscription `config.env` stops the operator from creating a DSCI, so GitOps creates `default-dsci`. The install guide does not document the setting; the README records the deviation | `010-rhoai-operator/subscription.yaml`, `010-rhoai-operator/README.md` | [Install the Operator by using the CLI][op-cli] |
| A version-pinned minor channel, not a rolling one: a minor upgrade is a reviewed Git change | `spec.channel` in `010-rhoai-operator/subscription.yaml` | [Update channels][channels] |
| `installPlanApproval: Automatic`: patch releases inside the minor install without review (the CLI example sets no approval mode) | `010-rhoai-operator/subscription.yaml` | [Install the Operator by using the CLI][op-cli] |
| Fail-closed policy gate: the Subscription must be `Automatic` on the policy channel, and the offered and installed versions must be in the policy minor and not older than the policy version. No `startingCSV` | `rhods-operator` entry of `OPERATOR_POLICY` and `check_operator_policy` in `scripts/lib.sh` | [Update channels][channels] |
| The documentation version of every OpenShift AI link follows the channel's minor | `products.rhoai.docs_version` in `.agents/references/red-hat-doc-map.yaml` | n/a (repo convention) |
| Node sizing is a project rule. It is stricter than the documented requirement and is not a Red Hat one | `require_node_sizing` in `scripts/lib.sh`; `docs/OPERATIONS.md` ("Provisioning contract") | [Platform requirements][platform-req] |
| The supported-configurations article is the source for the supported OpenShift range and architecture. The install guide lists a narrower range | `docs/OPERATIONS.md` ("Provisioning contract") | [Supported configurations][supcfg], [Supported accelerators][accel] |
| Removal is a delete of the Argo CD Applications in reverse deploy order. The operator's own uninstall has not been exercised in this repo | `docs/OPERATIONS.md` ("Cleanup Guidance") | [Uninstall OpenShift AI Self-Managed][uninstall] |

## Procedure

1. Change the operator objects in Git only.
2. Deploy and validate with the stage scripts:
   `stages/010-openshift-ai-platform-foundation/deploy.sh`, then
   `stages/010-openshift-ai-platform-foundation/validate.sh`. `deploy.sh` runs
   `check_operator_policy` and `require_node_sizing` before its first write
   and waits for the CSV afterwards.
3. Minor upgrade: read [Update channels][channels], then [Support removals][removals]
   and [Known issues][known] of the target release. In one change set
   `spec.channel`, the `rhods-operator` entry of `OPERATOR_POLICY` and the map's
   `docs_version`. `python3 .agents/tools/check-doc-links.py --upgrade rhoai --to <x.y>`
   prints the links and version-specific statements to re-read
   (`project-red-hat-doc-skill-authoring`). Then run every stage's `validate.sh`.
4. Support status of a feature: find it in the [Technology Preview][tp] and
   [Developer Preview][dp] chapters of the release notes. They are ordered by
   release, so read the newest mention: a feature in an older section can
   since be generally available. The status is per feature, not per
   component. `gitops/AGENTS.md` ("Layout") says where to record it.
5. An install that does not converge: run `validate.sh` and note the first
   failed check. Then look in this order: the Applications `010-rhoai-operator`
   and `010-rhoai-platform` (sync, health, `status.sync.revision`), the
   Subscription, CSV and InstallPlan in `redhat-ods-operator`, the operator
   log, the conditions of `default-dsci`, `default-dsc` and `Auth`
   (`docs/TROUBLESHOOTING.md#general-diagnostic-flow`).
6. Removal: `docs/OPERATIONS.md` ("Cleanup Guidance"), only on the user's
   explicit request for a confirmed cluster.

Read-only checks, after the OpenShift safety guard in `AGENTS.md`:

```bash
(source scripts/lib.sh && load_env && check_oc_logged_in && require_node_sizing \
  && check_operator_policy gitops/stages/010-openshift-ai-platform-foundation --verify)
oc get subscription rhods-operator -n redhat-ods-operator \
  -o jsonpath='{.spec.channel} {.status.state} {.status.installedCSV}{"\n"}'
oc get csv,installplan -n redhat-ods-operator
```

## Pitfalls

- `deploy.sh` applies the stage's deploy-order Applications together. Order
  against `010-rhoai-platform` comes from Argo CD retry and
  `SkipDryRunOnMissingResource`: early missing-CRD sync errors are expected.
- A CSV in `Succeeded` does not prove the DSC is ready. Check both.
- Removing `DISABLE_DSC_CONFIG` lets the operator create a DSCI that GitOps
  must then adopt. Keep it while `010-rhoai-platform` owns the DSCI.
- `check_operator_policy` also refuses a cluster whose cloud credential mode
  is not the standard one (`RHOAI_OPERATOR_CREDENTIAL_MODE` in `env.example`).
- A channel only changes what OLM offers. A DSC patch that needs a new schema
  waits until the new CSV has succeeded.
- Symptoms this repo met, in `docs/TROUBLESHOOTING.md`:
  `#operator-csv-not-succeeded`,
  `#operator-subscription-claims-a-csv-that-no-longer-exists`,
  `#argo-cd-reports-synced-but-new-manifests-are-missing`,
  `#stage-020-sync-hangs-on-job-enable-dsc-kueue-after-an-operator-update`
  (a hook waited on a fixed CSV name) and
  `#a-fresh-cluster-is-available-but-the-baseline-has-exceptions`.
- `Auth` is a Git object (`010-rhoai-platform/auth.yaml`). An `Auth` left over
  from a previous install blocks a reinstall ([Reinstalling fails][reinstall]).
  Delete it only in that case, after an uninstall.
- The other [installation troubleshooting][troubleshoot] sections describe
  symptoms this repo has not met: follow one only when its exact error appears.
- The tier of the repo's APIs is unverified ([API tiers][tiers] needs a login): `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-operator/README.md` (alignment table, "API tiers").
- The API tiers article, the supported-configurations article and the
  [life cycle][lifecycle] page carry no version in their URL: quote the date
  you read them.

## Official documentation

| Topic | Section |
|---|---|
| Requirements, supported versions and accelerators | [Platform requirements][platform-req], [Component requirements][comp-req], [Supported configurations][supcfg], [Supported accelerators][accel] |
| Operator install, components, channels, life cycle | [Install the Operator by using the CLI][op-cli], [Install and manage components][comp], [Update channels][channels], [life cycle][lifecycle] |
| Support status and removals | [Technology Preview][tp], [Developer Preview][dp], [Support removals][removals], [Known issues][known], [API tiers][tiers] |
| Install troubleshooting | [Troubleshooting reference: Installation][troubleshoot], [Reinstalling fails][reinstall] |
| Removal and backup | [Uninstall OpenShift AI Self-Managed][uninstall], [Back up storage data][backup] |

## Related skills

`rhoai-dsci-dsc-configuration`, `rhoai-users-groups-access`,
`rhoai-observability`, `rhoai-troubleshoot`, `ocp-gitops-operator`,
`manage-resources`, `project-red-hat-doc-skill-authoring`.

[channels]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/installing_and_uninstalling_openshift_ai_self-managed/index#understanding-update-channels_install
[platform-req]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/installing_and_uninstalling_openshift_ai_self-managed/index#platform_requirements
[comp-req]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/installing_and_uninstalling_openshift_ai_self-managed/index#component_requirements
[op-cli]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/installing_and_uninstalling_openshift_ai_self-managed/index#installing-openshift-ai-operator-using-cli_operator-install
[comp]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/installing_and_uninstalling_openshift_ai_self-managed/index#installing-and-managing-openshift-ai-components_component-install
[troubleshoot]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/installing_and_uninstalling_openshift_ai_self-managed/index#troubleshooting-common-installation-problems_install
[reinstall]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/installing_and_uninstalling_openshift_ai_self-managed/index#reinstalling_openshift_ai_fails_with_an_error
[uninstall]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/installing_and_uninstalling_openshift_ai_self-managed/index#uninstalling-openshift-ai-self-managed_uninstalling-openshift-ai-self-managed
[backup]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#backing-up-storage-data_data-mgmt
[tp]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/release_notes/index#technology-preview-features_relnotes
[dp]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/release_notes/index#developer-preview-features_relnotes
[removals]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/release_notes/index#support-removals_relnotes
[known]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/release_notes/index#known-issues_relnotes
[supcfg]: https://access.redhat.com/articles/rhoai-supported-configs-3.x
[accel]: https://docs.redhat.com/en/documentation/red_hat_ai/3/html-single/supported_product_and_hardware_configurations/index#rhoai-supported-ai-accelerators_supported-configurations
[lifecycle]: https://access.redhat.com/support/policy/updates/rhoai-sm/lifecycle
[tiers]: https://access.redhat.com/articles/7047935
