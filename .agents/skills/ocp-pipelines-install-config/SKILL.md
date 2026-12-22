---
name: ocp-pipelines-install-config
metadata:
  author: rhoai3-coding-demo
  version: 5.0.0
  product: ocp_pipelines
  skill-group: "OpenShift Platform"
description: >
  Use when changing how OpenShift Pipelines is installed or tuned here: the
  operator Subscription and channel in 070-pipelines/operators, the TektonConfig
  fields declared by server-side apply (pruner, coschedule), the hook that sets
  createRbacResource, or the checks before a channel move.
---

# OpenShift Pipelines install and configuration

Component: `gitops/stages/070-advanced-app-platform/070-pipelines/` (Application `070-pipelines`). Its `README.md` is the record for people. Short paths below are relative to that folder.

## When to use

- A change touches `operators/pipelines-subscription.yaml`, `operators/tektonconfig.yaml` or `build/tektonconfig-rbac-param.yaml`.
- The Pipelines channel moves, or `TektonConfig` is not Ready after an operator update.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| The Subscription is in `openshift-operators` on a versioned channel and sets no `startingCSV`: OLM installs the channel head. A floor below the head upgraded during a fresh install, and OLM lost the operator webhook Service | `operators/pipelines-subscription.yaml` (comment) | [Install by using the CLI][install-cli] |
| Approval is Automatic because `openshift-operators` is shared with other Subscriptions of this stage; a z-stream lands without a review | same file (`spec.installPlanApproval`) | [Install by using the CLI][install-cli] |
| The minor is pinned in two places: the Subscription channel and the CSV prefix that the validator accepts. `OPERATOR_POLICY` in `scripts/lib.sh` has no entry for this operator | `operators/pipelines-subscription.yaml` (`spec.channel`); `stages/070-advanced-app-platform/validate.sh` (the operator rows) | [Compatibility matrix][matrix] |
| The operator creates and owns `TektonConfig` `config`. Git declares only the fields it sets, as a server-side-apply fragment (`ServerSideApply=true`, `Prune=false`, `Delete=false` on the resource), so Argo CD owns those fields and the operator keeps the rest | `operators/tektonconfig.yaml` | [Customizing TektonConfig][tektonconfig] |
| The pruner is tighter than the product default (PipelineRuns only, keep 10, hourly): at demo scale the default never fires and failed runs keep their TaskRun pods | `operators/tektonconfig.yaml` (`spec.pruner`) | [Configuring the pruner][pruner] |
| `createRbacResource=false`: the operator creates no per-namespace `pipeline` ServiceAccount grants and no `pipelines-scc-rolebinding`. One named ServiceAccount gets one SCC. `spec.params` is an atomic list the operator also writes, so the Sync hook `job-configure-tektonconfig` rewrites it with every other entry kept instead of declaring it | `build/tektonconfig-rbac-param.yaml`; `operators/image-builder-scc.yaml` | [Disabling automatic RBAC creation][rbac], [RBAC and Trusted CA flags][rbac-flags] |
| `spec.pipeline.coschedule: pipelineruns`, so one run can bind the per-run source PVC and the `maven-cache` PVC | `operators/tektonconfig.yaml` (comment) | None found in the Red Hat guides at the map's version: an upstream Tekton field, checked on the installed operator |

## Procedure

1. Change the Subscription, the declared `TektonConfig` fields and the hook in Git only. A channel move changes three things in one commit: the channel, the CSV prefix in `stages/070-advanced-app-platform/validate.sh`, and `docs_version` of `ocp_pipelines` in `.agents/references/red-hat-doc-map.yaml`. `python3 .agents/tools/check-doc-links.py --upgrade ocp_pipelines` prints the worklist.
2. Before a channel move: check that the [matrix][matrix] lists the cluster's OpenShift minor. Read the [deprecated][deprecated] and [removed][removed] features of the new minor and the breaking changes of each z-stream in the [release notes][relnotes]. Search the repo for each removed item (`git grep -n -i <feature>`).
3. Deploy and validate with the stage scripts:

   ```bash
   ./stages/070-advanced-app-platform/deploy.sh
   ./stages/070-advanced-app-platform/validate.sh   # "... stays on selected minor", "TektonConfig ready", "TektonConfig pruner, coschedule and createRbacResource as declared", "Webhook listener ready"
   ```

4. Read-only, after the cluster guard in root `AGENTS.md`:

   ```bash
   oc get subscription openshift-pipelines-operator-rh -n openshift-operators \
     -o custom-columns=CHANNEL:.spec.channel,CSV:.status.installedCSV
   oc get tektonconfig config -o jsonpath='{.spec.pruner}{"\n"}{.spec.pipeline.coschedule}{"\n"}{.spec.params}{"\n"}'
   ```

## Pitfalls

- A new `TektonConfig` setting is one more field in `operators/tektonconfig.yaml`, and one more value in the validator's TektonConfig check. Declare only the fields the demo sets: a full CR in Git fights the operator. An atomic list that the operator also writes (`spec.params`) is not declared, because the fragment would replace the operator's entries; it goes through the hook, which keeps the other entries.
- With `createRbacResource=false` a new namespace gets no `pipeline` ServiceAccount. Each project's ServiceAccounts come from `project-pipeline/serviceaccounts.yaml`.
- The validator checks the minor, not the patch. When behaviour changes without a commit, read the installed CSV and its z-stream release notes first.
- An operator update can remove an operand ConfigMap: Triggers then crash-loops and no webhook starts a run. Symptom and recovery are in `docs/TROUBLESHOOTING.md#pipelines-1226-template-publishes-but-provisioning-never-starts`. The operator ships `config-triggers-core-interceptors` again, so Git holds no copy: do not add one while the operator owns it.

## Official documentation

| Topic | Section |
|---|---|
| Install | [Install by using the CLI][install-cli] |
| TektonConfig | [Customizing TektonConfig][tektonconfig], [Configuring the pruner][pruner] |
| RBAC defaults | [Disabling automatic RBAC creation][rbac], [RBAC and Trusted CA flags][rbac-flags] |
| Version status | [Release notes][relnotes], [Compatibility matrix][matrix], [Deprecated][deprecated], [Removed][removed] |

## Related skills

`ocp-pipelines-cicd` (pipelines, triggers and build security), `ocp-gitops-operator`.

[install-cli]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.25/install-op_installing_pipelines_operator_using_the_cli
[tektonconfig]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.25/configure-customize_tektonconfig_settings
[rbac]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.25/configure-disable_automatic_rbac_resource_creation
[rbac-flags]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.25/configure-rbac_and_trusted_ca_flags
[pruner]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.25/configure-default_pruner_configuration
[relnotes]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.25/whats_new-review_the_latest_changes__1_25_
[matrix]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.25/whats_new-review_version_compatibility_and_support_matrix
[deprecated]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.25/whats_new-review_the_latest_changes__1_25_
[removed]: https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.25/whats_new-review_the_latest_changes__1_25_
