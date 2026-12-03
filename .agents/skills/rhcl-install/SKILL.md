---
name: rhcl-install
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: rhcl
  skill-group: "Connectivity Link"
description: >
  Use when installing or updating Connectivity Link for MaaS: the rhcl,
  authorino, limitador, dns and servicemeshoperator3 Subscriptions in
  040-maas-operators, their OPERATOR_POLICY entries, a z-stream or minor
  update, or the Kuadrant CR and its observability switch.
---

# Connectivity Link install and update

Connectivity Link (Kuadrant) is the policy layer under Models-as-a-Service. Its operators are in `gitops/stages/040-governed-models-as-a-service/040-maas-operators/rhcl/` (Application `040-maas-operators`) and its instances in `gitops/stages/040-governed-models-as-a-service/040-gateway-governance/governance/` (Application `040-gateway-governance`). Each component `README.md` explains the design for people.

## When to use

- A change to a Subscription under `rhcl/`, to its `OPERATOR_POLICY` entry, or to `governance/kuadrant.yaml`.
- A Connectivity Link z-stream arrived, or a new minor is planned.
- Stage 040 stops at the operator check, or the operators do not reach `Succeeded`.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| Five Subscriptions in `openshift-operators` (the global OperatorGroup), with Automatic approval and no `startingCSV`. Each file holds its channel | `040-maas-operators/rhcl/*-subscription.yaml` | [Install from the CLI][install-cli] |
| The Authorino, Limitador and DNS operators are declared, not left to dependency resolution: their channels are reviewed and drift shows in Argo CD | same files | [Install from the CLI][install-cli] (its verification lists them) |
| The qualified channel and minimum of each operator is one entry in `OPERATOR_POLICY`. `check_operator_policy` refuses another channel, an older release and another minor | `scripts/lib.sh` | [Release notes][relnotes] |
| `rhcl-operator` follows a per-minor channel. A z-stream arrives without a Git change; a new minor is a channel change in Git | `040-maas-operators/rhcl/rhcl-operator-subscription.yaml` (`spec.channel`) | [Update procedure][update-proc] |
| The Subscription `config` raises the Kuadrant operator's resources and sets `AUTH_SERVICE_TIMEOUT`. The comment in the manifest gives the reason | same file (`spec.config`) | not in the install guide; a Gap row in the `040-maas-operators` README |
| `servicemeshoperator3` stays installed for the Istio API CRDs the platform uses. Git declares no `Istio` CR: the Gateway runs on the OpenShift Gateway controller | `040-maas-operators/rhcl/servicemeshoperator3-subscription.yaml`, `040-maas-operators/README.md` (How, Service Mesh) | [Supported configurations][configs] |
| Git declares `Kuadrant` and `Authorino` (with the TLS listener MaaS requires: skill `rhoai-maas-governance`), but no `Limitador` and no counter storage: the operator creates `limitador` from the `Kuadrant` CR. The known issue about Redis storage does not apply | `040-gateway-governance/governance/` | [Known issues][known] |
| `Kuadrant` sets `spec.observability.enable: true`. The operator then creates the ServiceMonitors and PodMonitors that user workload monitoring scrapes. The MaaS usage views and the repo's dashboards read the Limitador series. Git configures nothing else from the observability guide | `040-gateway-governance/governance/kuadrant.yaml`, `gitops/stages/010-openshift-ai-platform-foundation/010-observability-operators/cluster-monitoring/`, `gitops/stages/040-governed-models-as-a-service/040-maas-platform/observability/` | [Enable observability monitoring][obs] |
| The operator's console plugin is enabled through the one plugin list in Git, never by a patch | `gitops/stages/010-openshift-ai-platform-foundation/010-console-observability/console-plugins.yaml` | — |

## Procedure

Install or change:

1. Change the Subscription and its `OPERATOR_POLICY` entry in Git.
2. Deploy and validate:

   ```bash
   ./stages/040-governed-models-as-a-service/deploy.sh      # checks the operator policy before its first write, then waits for the CSVs
   ./stages/040-governed-models-as-a-service/validate.sh    # the six operators match Git and their CSVs succeeded
   ```

3. Read back, read-only. The monitors are checked with the command in [Enable observability monitoring][obs]:

   ```bash
   oc get subscription rhcl-operator authorino-operator limitador-operator dns-operator servicemeshoperator3 \
     -n openshift-operators -o custom-columns=NAME:.metadata.name,CHANNEL:.spec.channel,CSV:.status.installedCSV
   oc get kuadrant kuadrant -n kuadrant-system -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}{"\n"}'
   ```

After a z-stream arrived:

1. Read its section of the [release notes][relnotes].
2. Run `./stages/040-governed-models-as-a-service/validate.sh --functional` (its header names the inputs). It tests what MaaS needs from the gateway filter: fail-closed without a key, a completion with usage, a stream.
3. Re-read the version-specific pitfalls in the skill `rhcl-configure`. Raise the minimum in `OPERATOR_POLICY` when the repo now depends on a fix.

New minor:

1. Run `python3 .agents/tools/check-doc-links.py --upgrade rhcl --to <x.y>` for the worklist: the pin, the map version, the links and the version-specific statements. Compare [Supported configurations][configs] with the cluster's OpenShift, Service Mesh and cert-manager versions.
2. In one commit: the channel in `rhcl-operator-subscription.yaml`, the `OPERATOR_POLICY` entries of the four Kuadrant operators, `docs_version` in `.agents/references/red-hat-doc-map.yaml`, and the links.
3. Merge to the tracked branch first. Then start the sync with `scripts/stage-apps.sh sync 040`, wait for the CSVs, and run `deploy.sh` and `validate.sh`.

## Pitfalls

- `openshift-operators` is shared: one InstallPlan there can carry the whole Kuadrant family together with another operator. Never approve a foreign InstallPlan by hand. `check_operator_policy` stops the deploy while another owner's Manual Subscription sits in that namespace.
- On a running cluster a channel change that is only in the checkout stops `deploy.sh`: `check_operator_policy` refuses a live Subscription whose channel differs (`Existing selected operator has incompatible source/channel scope`). Patching the live Subscription does not help, because self-heal restores the channel of the tracked branch. That is why the minor update merges first.
- Start that sync with `scripts/stage-apps.sh sync`, never with a hand-written `operation.sync`: the script carries each Application's own sync options.
- Do not remove `config.resources` from the `rhcl-operator` Subscription. With the operator's shipped limits the manager was throttled below its probe timeout and restarted, and new policies are not enforced while it is down: `docs/TROUBLESHOOTING.md#kuadrant-operator-controller-restarts-until-probes-time-out`. The CSV patch in that runbook dates from 1.3.5; the Subscription `config` replaced it.
- `spec.observability.enable: false` removes the monitors the operator made; the usage views then go empty. Short gaps with the switch on are the operator re-creating the Limitador PodMonitor: `docs/TROUBLESHOOTING.md#usage-dashboard-shows-zeros-or-gaps-limitador-podmonitor-churn`.
- `docs/TROUBLESHOOTING.md#maas-gateway-times-out-on-every-path-rhcl-14x-drift` is a rollback to 1.3 from an earlier design with Manual approval. Do not apply it.
- The [update procedure][update-proc] names the unversioned channel `stable`. Do not follow it here: Git uses the per-minor channel, and the `040-maas-operators` README (Alignment table) records where the unversioned channel stops.

## Official documentation

| Topic | Section |
|---|---|
| Install and verification | [Install from the CLI][install-cli] |
| Supported platform versions | [Supported configurations][configs] |
| Update | [Update with the web console][update-console], [Update procedure][update-proc] |
| Releases | [Release notes][relnotes], [Known issues][known] |
| Monitors | [Enable observability monitoring][obs] |

## Related skills

`rhcl-configure` (policies on the MaaS Gateway and its runbooks), `rhoai-maas-governance` (MaaS, Authorino TLS, usage dashboards), `ocp-ingress-gateway-routes` (the Gateway), `ocp-observability` (user workload monitoring).

[install-cli]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/install_connectivity_link/index#proc-install-on-ocp-cmd-cio_install-on-ocp
[configs]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/update_red_hat_connectivity_link/index#rhcl-supported-configs_updating-rhcl
[update-console]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/update_red_hat_connectivity_link/index#con-update-rhcl-with-web-console_updating-rhcl
[update-proc]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/update_red_hat_connectivity_link/index#proc-update-rhcl-with-web-console_updating-rhcl
[relnotes]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/release_notes/index#rhcl-relnotes-about_rhcl-release-notes
[known]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/release_notes/index#rhcl-relnotes-known-issues_rhcl-release-notes
[obs]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/observability/index#rhcl-enable-observability-monitor_rhcl-observability
