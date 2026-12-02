---
name: ocp-pipelines-install-config
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: ocp_pipelines
  docs-version: "1.24"
  skill-group: "OpenShift Platform"
description: >
  Use when reviewing or changing how this demo installs and configures Red Hat
  OpenShift Pipelines: the openshift-pipelines-operator-rh Subscription on
  pipelines-1.24, the operator-owned TektonConfig singleton and the Sync-hook
  patches for the pruner, coschedule and createRbacResource, the retired
  config-triggers-core-interceptors workaround, which 1.24 z-stream runs,
  release notes, breaking and removed features, and checks before moving the
  channel. Do NOT use for pipeline and trigger authoring, step resources or
  quotas (use ocp-pipelines-cicd), build security and SCCs (use
  ocp-pipelines-security), or RHOAI data science pipelines (use
  rhoai-ai-pipelines).
---

# OpenShift Pipelines install and configuration

Thin skill: repo decisions and pitfalls here, product procedure in the linked
OpenShift Pipelines 1.24 sections. Detailed record:
`gitops/stages/070-advanced-app-platform/070-pipelines/README.md`.

## When to use

- A change touches `gitops/stages/070-advanced-app-platform/070-pipelines/operators/`
  or `.../pipelines/build/` (TektonConfig hooks, Triggers settings).
- The Pipelines channel moves, a z-stream lands and behavior changes, or
  `TektonConfig` is not Ready after an update.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| Subscription `openshift-pipelines-operator-rh` in `openshift-operators`, channel `pipelines-1.24`, Automatic; no `startingCSV`, so OLM installs the channel head (a floor below the head upgraded mid-install and OLM lost the operator webhook Service) | `070-pipelines/operators/pipelines-subscription.yaml` | [Install by using the CLI][install-cli] |
| Live z-streams (Automatic, no review): 1.24.1 on 2026-10-15, 1.24.2 on 2026-10-26; the validator accepts any `openshift-pipelines-operator-rh.v1.24.*`; docs version and pin are tied in the doc map (`ocp_pipelines`) | `stages/070-advanced-app-platform/validate.sh`, `.agents/references/red-hat-doc-map.yaml` | [Compatibility matrix][matrix] |
| Automatic approval because `openshift-operators` is shared (RHTAS too); Dev Spaces is Automatic too, while RHDH and MTA use Manual approval with their own approver hooks | same; `070-devspaces/subscription.yaml`, `070-rhdh/rhdh-operator/subscription.yaml`, `070-mta/mta-operator/subscription.yaml`; `stages/070-advanced-app-platform/validate.sh` (minor check) | [Install by using the CLI][install-cli] |
| `TektonConfig` `config` is operator-owned: Sync-hook Jobs patch single fields, never declare the CR | `070-pipelines/operators/configure-tekton-pruner.yaml`, `070-pipelines/build/tektonconfig-affinity.yaml` | [Customizing TektonConfig][tektonconfig] |
| Pruner: PipelineRuns only, keep 10, hourly (product default keep 100, daily at 08:00) | `070-pipelines/operators/configure-tekton-pruner.yaml` | [Configuring the pruner][pruner] |
| `createRbacResource=false`: no per-namespace `pipeline` SA grants or `pipelines-scc-rolebinding`; one named SA gets one SCC | `070-pipelines/build/tektonconfig-affinity.yaml`, `070-pipelines/operators/image-builder-scc.yaml` | [Disabling automatic RBAC creation][rbac], [RBAC and Trusted CA flags][rbac-flags] |
| `spec.pipeline.coschedule: pipelineruns` so one run can bind the source PVC and the `maven-cache` PVC | `070-pipelines/build/tektonconfig-affinity.yaml` | not in the 1.24 Red Hat guides (verified live on the operator; upstream Tekton field) |
| `config-triggers-core-interceptors` is operator-owned again on 1.24 (its `TektonInstallerSet`); the Git copy added for the 1.22.6 gap was removed on 2026-10-15 | — | operator-owned operand; see Pitfalls |

## Procedure

1. Change Subscriptions and hooks in Git only; keep the channel equal to the
   doc map pin (`python3 .agents/tools/check-doc-links.py --family ocp_pipelines`).
2. Deploy and validate through the stage scripts:
   `./stages/070-advanced-app-platform/deploy.sh`, then
   `./stages/070-advanced-app-platform/validate.sh` (checks
   `openshift-pipelines-operator-rh stays on selected minor` and `TektonConfig ready`).
3. Read-only, after the OpenShift safety guard in `AGENTS.md`:

   ```bash
   oc get subscription openshift-pipelines-operator-rh -n openshift-operators \
     -o custom-columns=CHANNEL:.spec.channel,CSV:.status.installedCSV
   oc get tektonconfig config -o jsonpath='{.spec.pruner}{"\n"}{.spec.pipeline.coschedule}{"\n"}{.spec.params}{"\n"}'
   oc get deploy -n openshift-pipelines
   ```

4. Before moving the channel: check the [matrix][matrix] lists OpenShift
   4.22; read each z-stream's breaking changes and, for a new minor, the
   [deprecated][deprecated] and [removed][removed] features, then search the
   repo for each removed item (`git grep -n -i <feature>`). Follow
   `route_update_rules.when_upgrading_product` in
   `.agents/references/red-hat-doc-map.yaml`.

## Pitfalls

- An operator update can drop an operand ConfigMap: Triggers crash-loops and
  webhooks never start provisioning
  (`docs/TROUBLESHOOTING.md#pipelines-1226-template-publishes-but-provisioning-never-starts`).
  On 1.24 the ConfigMap is owned by the operator's `TektonInstallerSet`
  again and the Git copy was removed on 2026-10-15.
- Declaring `TektonConfig` in Git fights the operator; patch fields from a hook.
- With `createRbacResource=false` new namespaces get no `pipeline` SA: each
  project's ServiceAccounts come from `070-pipelines/project-pipeline/serviceaccounts.yaml`.
- 1.24.1's only breaking change is in Manual Approval Gate (explicit
  RoleBindings), which the repo does not use; 1.24 PAC dropped Tekton Hub,
  and the repo uses neither (`ocp-pipelines-cicd`).
- The Subscription sets no `startingCSV` (see Repo decisions); the validator
  enforces the minor, not the patch.

## Official documentation (OpenShift Pipelines 1.24)

| Topic | Section |
|---|---|
| Install (console, CLI, restricted network) | [Web console][install-console], [CLI][install-cli], [Restricted environment][install-restricted] |
| TektonConfig fields | [Customizing TektonConfig][tektonconfig], [Modifiable fields][fields], [HA mode][ha] |
| RBAC and SCC defaults | [Disabling automatic RBAC creation][rbac], [RBAC and Trusted CA flags][rbac-flags] |
| Pruning | [Automatic pruning][pruning], [Configuring the pruner][pruner], [Event-driven pruner][event-pruner] |
| Triggers and resolvers | [Disabling Triggers][triggers-off], [Configuring resolvers][resolvers] |
| Uninstall | [Uninstalling OpenShift Pipelines][uninstall] |
| Version status | [Release notes][relnotes], [Compatibility matrix][matrix], [1.24.1 breaking changes][r1241-break], [Deprecated][deprecated], [Removed][removed] |

## Related skills

`ocp-pipelines-cicd`, `ocp-pipelines-security`, `ocp-gitops-operator`.

[install-console]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/installing_and_configuring/index#op-installing-pipelines-operator-in-web-console_installing-pipelines
[install-cli]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/installing_and_configuring/index#op-installing-pipelines-operator-using-the-cli_installing-pipelines
[install-restricted]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/installing_and_configuring/index#op-pipelines-operator-in-restricted-environment_installing-pipelines
[tektonconfig]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/installing_and_configuring/index#customizing-configurations-in-the-tektonconfig-cr
[fields]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/installing_and_configuring/index#op-modifiable-fields-with-default-values_customizing-configurations-in-the-tektonconfig-cr
[ha]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/installing_and_configuring/index#op-ha-mode-options_customizing-configurations-in-the-tektonconfig-cr
[rbac]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/installing_and_configuring/index#op-disabling-automatic-creation-of-rbac-resources_customizing-configurations-in-the-tektonconfig-cr
[rbac-flags]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/installing_and_configuring/index#op-configuration-rbac-trusted-ca-flags.adoc_customizing-configurations-in-the-tektonconfig-cr
[pruning]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/installing_and_configuring/index#op-automatic-pruning-taskrun-pipelinerun_customizing-configurations-in-the-tektonconfig-cr
[pruner]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/installing_and_configuring/index#default-pruner-configuration_customizing-configurations-in-the-tektonconfig-cr
[event-pruner]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/installing_and_configuring/index#event-pruner-configuration_customizing-configurations-in-the-tektonconfig-cr
[triggers-off]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/installing_and_configuring/index#op-disabling-pipeline-triggers_customizing-configurations-in-the-tektonconfig-cr
[resolvers]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/installing_and_configuring/index#op-configuring-pipeline-resolvers_customizing-configurations-in-the-tektonconfig-cr
[uninstall]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/installing_and_configuring/index#uninstalling-pipelines
[relnotes]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/release_notes/index#op-release-notes-1-24
[matrix]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/release_notes/index#compatibility-support-matrix_op-release-notes-1-24
[r1241-break]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/release_notes/index#breaking-changes-1-24-1_op-release-notes-1-24
[deprecated]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/release_notes/index#deprecated-features-1-24-0_op-release-notes-1-24
[removed]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/release_notes/index#removed-features-1-24-0_op-release-notes-1-24
