# MaaS operators (`040-maas-operators`)

This Application installs the operators that OpenShift AI Models-as-a-Service (MaaS) and Distributed Inference with llm-d build on: Red Hat Connectivity Link (Kuadrant), which deploys its Authorino, Limitador and DNS operators itself, OpenShift Service Mesh 3, and the Leader Worker Set Operator. It creates no policy or gateway itself. The `040-gateway-governance` component creates the Kuadrant and Authorino instances on top of these operators, and the OpenShift AI MaaS controller generates the AuthPolicy and TokenRateLimitPolicy objects that they enforce.

| | |
|---|---|
| Argo CD Application | `040-maas-operators` ([manifest](../../../applications/040-maas-operators.yaml)) |
| Deployed by | `stages/040-governed-models-as-a-service/deploy.sh` (deploy-order 1) |
| Validated by | `stages/040-governed-models-as-a-service/validate.sh` → `stages/040-governed-models-as-a-service/validate.sh` ("Stage 040 operators match Git; CSVs Succeeded with available workloads"); `check_operator_policy` in `scripts/lib.sh` --verify` (channel and minimum version); `check_operator_policy --wait` in `deploy.sh` (read-only wait for Automatic resolution) |
| Sync | Automated, `prune: true`, `selfHeal: true`; `CreateNamespace`, `SkipDryRunOnMissingResource`, `ServerSideDiff`, `RespectIgnoreDifferences`; compare-option `ServerSideDiff=true`; retry 10x with backoff 5s to 3m |
| Depends on | Stage 010 (OpenShift AI 3.6 and the `redhat-operators` catalog) |
| Used by | `040-gateway-governance` (Kuadrant and Authorino CRs), the OpenShift AI MaaS controller (generated AuthPolicy and TokenRateLimitPolicy), `040-local-models` (llm-d serving through the MaaS Gateway) |

## Why

MaaS enforces API-key authentication and per-subscription token limits through Red Hat Connectivity Link. OpenShift AI 3.6 MaaS needs Connectivity Link 1.5.1 or later in `openshift-operators`, with a ready `Kuadrant` resource in `kuadrant-system`, as a platform prerequisite [1]. Connectivity Link uses Authorino for authentication and Limitador for rate limiting [1]. Connectivity Link 1.5 is one operator: its `rhcl-operator` Subscription deploys the Authorino, Limitador and DNS operators, so the demo declares only that Subscription [2].

The Leader Worker Set Operator is the OpenShift operator for leader/worker pod groups [4]. The llm-d guide needs it only for multi-node deployments [3]. This demo serves single-node models, so LWS is installed as a prerequisite for that option, not for the current models.

All operators share one Application because they share one lifecycle: an operator upgrade is a platform change. Model, access and policy changes live in other components and do not touch the operators.

## What

### `lws/`: Leader Worker Set Operator

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| Namespace | `openshift-lws-operator` | (cluster) | Operator namespace (wave 1) |
| OperatorGroup | `lws-operator` | `openshift-lws-operator` | Own-namespace install, `upgradeStrategy: Default` (wave 2) |
| Subscription | `leader-worker-set` | `openshift-lws-operator` | Channel `stable-v1.1`, Automatic (wave 3) |
| LeaderWorkerSetOperator | `cluster` | (cluster) | Operator instance, `managementState: Managed`, log level `Normal` (wave 7, `SkipDryRunOnMissingResource`) |

### `rhcl/`: Connectivity Link and Service Mesh

Both Subscriptions are in `openshift-operators` (global OperatorGroup), source `redhat-operators`, approval Automatic, wave 3.

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| Subscription | `rhcl-operator` | `openshift-operators` | Connectivity Link (Kuadrant) operator, channel `stable-1.5`, with `config.env` and `config.resources` (see How) |
| Subscription | `servicemeshoperator3` | `openshift-operators` | OpenShift Service Mesh 3 operator, channel `stable-3.4` |

### Objects not in Git

| Object | Owner |
|---|---|
| InstallPlans, CSVs, operator Deployments | OLM |
| Authorino, Limitador and DNS operators | `rhcl-operator` (Connectivity Link 1.5) |
| `Kuadrant`/`Authorino` instances, `kuadrant-system` namespace | `040-gateway-governance` |
| `Limitador` instance `limitador` in `kuadrant-system` | Kuadrant operator (created from the `Kuadrant` CR) |
| `AuthPolicy maas-gateway-auth`, `TokenRateLimitPolicy` objects (`gateway-default-deny`, `maas-trlp-<model>`) | OpenShift AI MaaS controller |

## How

- **Installation.** Every Subscription uses Automatic approval on a named channel, without `startingCSV`. The repository's fresh-install policy (`check_operator_policy` in `scripts/lib.sh`) refuses a channel other than the reviewed one and an installed version outside the qualified minor line (`rhcl-operator` 1.5.1+, `servicemeshoperator3` 3.4.3+, `leader-worker-set` 1.1.0+). `deploy.sh` runs it before it applies the Applications, and then waits read-only for resolution (`--wait 900`). It never approves an InstallPlan.
- **Ordering.** Namespace (wave 1), OperatorGroup (wave 2), Subscriptions (wave 3), then the LWS instance (wave 7) once its CRD exists. `SkipDryRunOnMissingResource` lets the first sync pass before the CRD is registered. Argo CD retry covers the CRD race.
- **Connectivity Link Subscription `config`.** The `rhcl-operator` Subscription sets `AUTH_SERVICE_TIMEOUT=10s` on the Kuadrant operator and raises its requests and limits to 500m/512Mi and 2 CPU/1Gi. The variable sets the WASM plugin's timeout for its Authorino call; the 200 ms default with `failureMode: deny` turns slow authentication under concurrent load into HTTP 500/503 (RHOAIENG-71638). The Connectivity Link installation guide does not describe it; the value follows the RHOAI MaaS guide (rh-aiservices-bu/rhoai-maas-guide, post-upgrade troubleshooting, Issue 7).
- **Updating Connectivity Link.** A z-stream arrives without a Git change: approval is Automatic on the per-minor channel. A new minor is a channel change in Git, and it merges to the tracked branch before anything runs. On a running cluster `check_operator_policy` refuses a live Subscription whose channel differs from the manifest (`Existing selected operator has incompatible source/channel scope`), so `deploy.sh` stops until Argo CD has applied the new channel. Patching the live Subscription does not help: self-heal restores the channel of the tracked branch. The order is: merge, start the sync with `scripts/stage-apps.sh sync 040`, wait for the CSVs, then run `deploy.sh` and `validate.sh`. The same commit changes the channel, the `rhcl-operator` entry in `OPERATOR_POLICY` and the documentation version in `.agents/references/red-hat-doc-map.yaml`.
- **One Connectivity Link Subscription.** Authorino, Limitador and DNS have no Subscriptions of their own: the Connectivity Link 1.5 operator deploys and updates them with its own release, so one channel covers all four.
- **Service Mesh.** The MaaS Gateway uses the OpenShift Gateway API controller (`openshift.io/gateway-controller/v1`). The Ingress Operator installs its own lightweight Istio control plane for that controller [5]. Connectivity Link does not need a separate Service Mesh installation, and 3.4 is the Service Mesh release it supports if you do install it [2]. The demo installs `servicemeshoperator3` on `stable-3.4`. Live, the Service Mesh 3 operator's CSV provides the Istio API CRDs this platform uses: `ServiceEntry` and `DestinationRule` for the external providers, `WasmPlugin` for the Kuadrant shim, plus `EnvoyFilter`, `Telemetry` and others (20 CRDs carry its OLM label). No `Istio` or `IstioRevision` resources exist; the gateway's istiod is the Ingress Operator's Helm install. On the fresh OpenShift 5.0 cluster (2026-12-22) the Ingress Operator created all 15 `*.istio.io` CRDs (including `WasmPlugin`, `DestinationRule` and `ServiceEntry`) with the GatewayClass, 2.5 hours before the Service Mesh Subscription, and OLM adopted them later (GatewayClass condition `CRDsReady` reports `MixedOwnership`). So the CRDs do not depend on this operator; whether to keep it is open in `BACKLOG.md`.
- **No delegated fields.** The Application has no `ignoreDifferences`.
- **Secrets.** None.
- **Cluster-specific values.** None.

## Validation

`stages/040-governed-models-as-a-service/validate.sh` renders the stage and checks every Subscription it renders. For each one, the live channel, source, approval and `startingCSV` must match Git, `installedCSV` must equal `currentCSV`, the CSV phase must be `Succeeded`, and every Deployment the CSV declares must be owned by that CSV and available. The `deploy.sh` preflight (`preflight.sh`) refuses existing Subscriptions that another owner tracks.

By hand:

```bash
oc get subscription rhcl-operator servicemeshoperator3 -n openshift-operators \
  -o custom-columns=NAME:.metadata.name,CHANNEL:.spec.channel,CSV:.status.installedCSV
oc get subscription leader-worker-set -n openshift-lws-operator -o jsonpath='{.status.installedCSV}{"\n"}'
```

## Alignment with official guidance

| Topic | Official guidance (link) | This repository | Status |
|---|---|---|---|
| Connectivity Link version and namespace | MaaS on OpenShift AI 3.6 needs Connectivity Link 1.5.1 or later in `openshift-operators` [1] | `rhcl-operator` 1.5.1 or later (`OPERATOR_POLICY` in `scripts/lib.sh`) in `openshift-operators` | Aligned |
| Connectivity Link channel | `stable-1.5` [2][6] | `stable-1.5` | Aligned |
| Authorino, Limitador, DNS operators | Deployed by the Connectivity Link operator [2] | No Subscriptions of their own; `rhcl-operator` deploys them | Aligned |
| Gateway API provider | OpenShift Gateway controller is the default. No separate Service Mesh is required for Connectivity Link 1.3+; use 3.4 if installed [2][5] | `servicemeshoperator3` on `stable-3.4`; the Gateway uses the OpenShift controller | Aligned. The operator supplies the Istio API CRDs this platform consumes (`ServiceEntry`, `DestinationRule`, `WasmPlugin`; see Service Mesh above) |
| LWS for llm-d | Needed only for multi-node llm-d deployments [3] | Installed; all served models are single-node | Deviation (justified: kept ready for a multi-node topology; not used by the current models) |
| LWS installation | Leader Worker Set Operator chapter, OpenShift 4.22 [4] | `openshift-lws-operator`, own-namespace OperatorGroup, `stable-v1.1`, CR `cluster` | Aligned |
| Upgrade approval | OLM Automatic or Manual are both supported | Automatic, gated by a channel and minimum-version policy | Aligned (repository policy) |
| Kuadrant operator tuning | Not covered by the installation guide [2] | `AUTH_SERVICE_TIMEOUT=10s` (RHOAIENG-71638), raised resources | Gap: tuning follows a known issue, not the installation guide |

## References

1. Govern LLM access with Models-as-a-Service, sections 1.2 "Platform and Operator prerequisites for Models-as-a-Service" and 1.18.2 (Kuadrant observability), Red Hat OpenShift AI Self-Managed 3.5. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/govern_llm_access_with_models-as-a-service/index
2. Install Connectivity Link on OpenShift Container Platform, sections 1.1.1, 1.2 and 1.3, Red Hat Connectivity Link 1.4. https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/install-con_rhcl_install_on_ocp_overview
3. Deploy models using Distributed Inference with llm-d, section 1.1 "Enable Distributed Inference with llm-d", Red Hat OpenShift AI Self-Managed 3.5. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.5/html-single/deploy_models_using_distributed_inference_with_llm-d/index
4. AI workloads, "Leader Worker Set Operator" (3.3.1 "Installing the Leader Worker Set Operator"), OpenShift Container Platform 4.22. https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/optimize-lws_about
5. Ingress and load balancing, "Configuring Gateway API" (3.2.1), OpenShift Container Platform 4.22. https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/networking-gateway_api_implementation_specifics
6. Release notes for Connectivity Link 1.4, "Red Hat Connectivity Link 1.4.4 bug fix and security update" (requires channel `stable-1.4`). https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/whats_new-con_rhcl_release_notes
