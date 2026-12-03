---
name: rhdh-install-ocp
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: rhdh
  skill-group: "Developer Hub"
description: >
  Use when installing or upgrading the Developer Hub operator in Stage 070:
  the rhdh Subscription and OperatorGroup in rhdh-operator, the
  approve-installplan hook and its CSV allowlist, a pending InstallPlan, the
  expected CSV in the Stage 070 validate.sh, or release notes before a
  version change.
---

# Developer Hub operator: install and upgrade

Repo decisions and pitfalls for the operator half of the `070-rhdh` component. The component README, `gitops/stages/070-advanced-app-platform/070-rhdh/README.md`, explains the component for people. Paths in the tables are relative to `gitops/stages/070-advanced-app-platform/` unless they start with `gitops/` or `stages/`.

## When to use

- A change touches `070-rhdh/rhdh-operator/` or the operator row of `stages/070-advanced-app-platform/validate.sh`.
- A new Developer Hub z-stream or minor is adopted.
- The installed CSV is not the `startingCSV`, or an InstallPlan stays pending in `rhdh-operator`.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| Operator install, not the Helm chart | `070-rhdh/rhdh-operator/` | [Installation methods][methods] |
| The operator has its own namespace and an OperatorGroup without target namespaces (all-namespaces mode) | `070-rhdh/rhdh-operator/operatorgroup.yaml`, `070-namespaces/namespaces.yaml` | [Install the Operator][install-op] |
| The Subscription uses the versioned channel, not the rolling `fast` channel, with Manual approval and an exact `startingCSV`. An upgrade is a reviewed Git change, never a console approval | `070-rhdh/rhdh-operator/subscription.yaml` (`spec.channel`, `spec.installPlanApproval`, `spec.startingCSV`) | [Install the Operator][install-op], [Upgrade the Operator][upgrade] |
| The Sync hook `approve-installplan` approves an InstallPlan only when every CSV in it is on its allowlist, then waits for the expected CSV. Its Role reaches only the InstallPlans of that namespace and this one Subscription | `070-rhdh/rhdh-operator/approve-installplan.yaml` (`ALLOWED_CSVS`, `EXPECTED_CSV`) | none (repo control) |
| The validator expects exactly the allow-listed CSV | `stages/070-advanced-app-platform/validate.sh` (row `rhdh-operator rhdh`) | none |
| `070-rhdh` deploys last in the stage, because its catalog hook needs the GitLab mirror | `gitops/applications/070-rhdh.yaml` (`demo.rhoai.io/deploy-order`) | none |

## Procedure

1. A version lives in three files and changes in one commit: `subscription.yaml` (`spec.startingCSV`, and `spec.channel` for a minor), `approve-installplan.yaml` (`ALLOWED_CSVS`, `EXPECTED_CSV`) and the `rhdh-operator rhdh` row of `stages/070-advanced-app-platform/validate.sh`. `gitops/AGENTS.md` ("Operator-owned state") holds the general rule. `OPERATOR_POLICY` in `scripts/lib.sh` covers Automatic Subscriptions only and has no entry for this operator.
2. Before an upgrade, read the release notes of the target and of every version skipped: [Fixed issues][fixed] (a new z-stream may not have its section yet), [Known issues][known], [Security fixes][sec], [Removed features][removed], [Deprecated features][deprecated], and the status of each [Technology Preview][tp] or [Developer Preview][dp] item the component README's alignment table names.
3. Check that every OCI plugin digest in `070-rhdh/rhdh-instance/dynamic-plugins-configmap.yaml` has a build for the target (`rhdh-dynamic-plugins-configure`).
4. In the same change, update the version text in the component README and in `stages/070-advanced-app-platform/README.md`. For a minor, follow the worklist of `python3 .agents/tools/check-doc-links.py --upgrade rhdh`.
5. Deploy and validate through the stage scripts:

   ```bash
   ./stages/070-advanced-app-platform/validate.sh --static
   ./stages/070-advanced-app-platform/deploy.sh
   ./stages/070-advanced-app-platform/validate.sh
   oc get installplan -n rhdh-operator
   oc get subscription rhdh -n rhdh-operator -o jsonpath='{.status.installedCSV}{"\n"}'
   ```

Done when the installed CSV is the `startingCSV`, `validate.sh` passes and `python3 .agents/tools/check-doc-links.py --family rhdh` reports nothing.

## Pitfalls

- With Manual approval nothing installs until the hook approves. A CSV that is not on the allowlist leaves the InstallPlan pending by design: the hook refuses it and the sync fails. Never approve an InstallPlan by hand.
- Argo CD ignores `startingCSV` after installation (`ignoreDifferences` in `gitops/applications/070-rhdh.yaml`), so editing it alone does not move an installed operator: the allow-listed InstallPlan does. The same list ignores the OperatorGroup annotation `olm.providedAPIs`; drift there is no reason to resync.
- An operator upgrade does not move the digest-pinned OCI plugins. Re-pin them in their own change.
- For Developer Hub 1.10, the prerequisite in [Install the Operator][install-op] names OpenShift Container Platform 4.18 to 4.21, and the demo cluster runs a later version (`ocp` `docs_version` in `.agents/references/red-hat-doc-map.yaml`). The Life Cycle page that section links is the support authority and its content is not recorded in this repo: make no support claim for the combination without reading it.
- A healthy portal with `070-rhdh` OutOfSync is an instance matter: `rhdh-configure`.

## Official documentation

| Topic | Section |
|---|---|
| Install | [Installation methods][methods], [Install the Operator][install-op] |
| Upgrade | [Upgrade the Operator][upgrade] |
| What changed | [Fixed issues][fixed], [Known issues][known], [Security fixes][sec] |
| Preview, deprecated, removed | [Technology Preview][tp], [Developer Preview][dp], [Deprecated features][deprecated], [Removed features][removed] |

## Related skills

`rhdh-configure` (the instance and its configuration), `rhdh-dynamic-plugins-configure` (plugin packages and their digests).

[methods]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/installing_red_hat_developer_hub_on_openshift_container_platform/index#rhdh-installation-methods-on-ocp_installing-rhdh-on-ocp
[install-op]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/installing_red_hat_developer_hub_on_openshift_container_platform/index#install-the-rhdh-operator_install-rhdh-on-ocp-with-the-operator
[upgrade]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/upgrading_red_hat_developer_hub/index#upgrade-the-rhdh-operator_upgrade-rhdh
[fixed]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/red_hat_developer_hub_release_notes/index#fixed-issues
[known]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/red_hat_developer_hub_release_notes/index#known-issues
[sec]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/red_hat_developer_hub_release_notes/index#fixed-security-issues
[tp]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/red_hat_developer_hub_release_notes/index#technology-preview-features
[dp]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/red_hat_developer_hub_release_notes/index#developer-preview-features
[deprecated]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/red_hat_developer_hub_release_notes/index#deprecated-features
[removed]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/red_hat_developer_hub_release_notes/index#removed-features
