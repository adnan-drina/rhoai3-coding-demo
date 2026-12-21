---
name: rhdh-install-ocp
metadata:
  author: rhoai3-coding-demo
  version: 4.0.0
  product: rhdh
  skill-group: "Developer Hub"
description: >
  Use when installing or upgrading the Developer Hub operator in Stage 070:
  the rhdh Subscription channel and OperatorGroup in rhdh-operator, an
  operator that does not install or update, the CSV family check in the
  Stage 070 validate.sh, or release notes before a channel change.
---

# Developer Hub operator: install and upgrade

Repo decisions and pitfalls for the operator half of the `070-rhdh` component. The component README, `gitops/stages/070-advanced-app-platform/070-rhdh/README.md`, explains the component for people. Paths in the tables are relative to `gitops/stages/070-advanced-app-platform/` unless they start with `gitops/` or `stages/`.

## When to use

- A change touches `070-rhdh/rhdh-operator/` or the operator row of `stages/070-advanced-app-platform/validate.sh`.
- A new Developer Hub z-stream or minor is adopted.
- The installed CSV is not in the channel's minor family, or it does not reach `Succeeded` in `rhdh-operator`.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| Operator install, not the Helm chart | `070-rhdh/rhdh-operator/` | [Installation methods][methods] |
| The operator has its own namespace and an OperatorGroup without target namespaces (all-namespaces mode) | `070-rhdh/rhdh-operator/operatorgroup.yaml`, `070-namespaces/namespaces.yaml` | [Install the Operator][install-op] |
| The Subscription uses the versioned channel (`fast-2.1`), not the rolling `fast` channel, with Automatic approval and no `startingCSV`. OLM installs the channel head and applies its z-streams; a minor is a reviewed channel change in Git | `070-rhdh/rhdh-operator/subscription.yaml` (`spec.channel`, `spec.installPlanApproval`) | [Install the Operator][install-op], [Upgrade the Operator][upgrade] |
| The validator accepts any installed CSV of the channel's minor family that has `Succeeded`, never one exact z-stream | `stages/070-advanced-app-platform/validate.sh` (row `rhdh-operator rhdh`, `rhdh-operator.v2.1.`) | none |
| The `Backstage` CR, app config and dynamic plugins are still the 1.10 configuration; their move to 2.1 is a later change | `070-rhdh/rhdh-instance/`, component README "Alignment with official guidance" | none |
| `070-rhdh` deploys last in the stage, because its catalog hook needs the GitLab mirror | `gitops/applications/070-rhdh.yaml` (`demo.rhoai.io/deploy-order`) | none |

## Procedure

1. The version lives in the Subscription channel alone. A minor changes `spec.channel` in `subscription.yaml` and the CSV prefix in the `rhdh-operator rhdh` row of `stages/070-advanced-app-platform/validate.sh` in one commit; a z-stream needs no Git change. `gitops/AGENTS.md` ("Operator-owned state") holds the general rule. `OPERATOR_POLICY` in `scripts/lib.sh` has no entry for this operator: the Stage 070 deploy checks only `070-devspaces` against it.
2. Before an upgrade, read the release notes of the target and of every version skipped: [Fixed issues][fixed] (a new z-stream may not have its section yet), [Known issues][known], [Security fixes][sec], [Removed features][removed], [Deprecated features][deprecated], and the status of each [Technology Preview][tp] or [Developer Preview][dp] item the component README's alignment table names.
3. Check that every OCI plugin digest in `070-rhdh/rhdh-instance/dynamic-plugins-configmap.yaml` has a build for the target (`rhdh-dynamic-plugins-configure`).
4. In the same change, update the version text in the component README and in `stages/070-advanced-app-platform/README.md`. For a minor, follow the worklist of `python3 .agents/tools/check-doc-links.py --upgrade rhdh`.
5. Deploy and validate through the stage scripts:

   ```bash
   ./stages/070-advanced-app-platform/validate.sh --static
   ./stages/070-advanced-app-platform/deploy.sh
   ./stages/070-advanced-app-platform/validate.sh
   oc get subscription rhdh -n rhdh-operator -o jsonpath='{.status.installedCSV}{"\n"}'
   ```

Done when the installed CSV is in the channel's minor family and `Succeeded`, `validate.sh` passes and `python3 .agents/tools/check-doc-links.py --family rhdh` reports nothing.

## Pitfalls

- Automatic approval means a new z-stream on `fast-2.1` installs without a Git change. Read its release notes when the validator reports a new CSV.
- Argo CD ignores the OperatorGroup annotation `olm.providedAPIs` (`ignoreDifferences` in `gitops/applications/070-rhdh.yaml`); drift there is no reason to resync.
- An operator upgrade does not move the digest-pinned OCI plugins. Re-pin them in their own change.
- The OpenShift versions the 1.10 install prerequisite names, against the cluster's: `gitops/stages/070-advanced-app-platform/070-rhdh/README.md` ("Alignment with official guidance", "OpenShift version"; [Install the Operator][install-op]). Make no support claim for the combination without reading the Life Cycle page.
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
