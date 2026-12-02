---
name: rhoai-kueue-workload-management
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: rhoai
  skill-group: "RHOAI Platform"
description: >
  Use when changing or debugging Kueue admission in this demo: the Kueue
  operator and the job-enable-dsc-kueue hook (020-kueue), the ResourceFlavors,
  ClusterQueues, LocalQueues and HardwareProfiles of 020-gpu-quotas, a project
  that needs a queue, or a workload that is not admitted.
---

# Kueue queues and hardware profiles

Two Stage 020 Applications: `020-kueue` installs the Red Hat build of Kueue and
switches the OpenShift AI integration on; `020-gpu-quotas` holds the quota and
the hardware profiles. Their READMEs explain the design for people:
`gitops/stages/020-gpu-infrastructure-private-ai/020-kueue/README.md` and
`gitops/stages/020-gpu-infrastructure-private-ai/020-gpu-quotas/README.md`.

## When to use

- A change touches `gitops/stages/020-gpu-infrastructure-private-ai/020-kueue/` or `gitops/stages/020-gpu-infrastructure-private-ai/020-gpu-quotas/`.
- A project needs a LocalQueue, or a model server or workbench names a profile (`opendatahub.io/hardware-profile-name`).
- A workload stays pending, `SchedulingGated` or is refused for its queue.
- The Stage 020 sync waits on `job-enable-dsc-kueue`.

## Repo decisions

Paths are relative to `gitops/stages/020-gpu-infrastructure-private-ai/` unless they start with `gitops/`, `stages/` or `scripts/`.

| Decision | Where in Git | Official section |
|---|---|---|
| Red Hat build of Kueue Operator from OLM with Automatic approval, in `openshift-kueue-operator` (cluster-monitoring label, all-namespaces OperatorGroup). The channel is in the Subscription; the qualified channel and minimum are `OPERATOR_POLICY["kueue-operator"]` | `020-kueue/subscription.yaml`, `020-kueue/namespace.yaml`, `020-kueue/operatorgroup.yaml`, `scripts/lib.sh` | [Red Hat build of Kueue][ocp-kueue] |
| cert-manager is a prerequisite that Git does not declare: `deploy.sh` stops unless its CSV is `Succeeded` | `stages/020-gpu-infrastructure-private-ai/deploy.sh` | [Configure workload management][kueue-config] |
| DSC `kueue` is `Unmanaged` with `autoCreateQueues: false`, written by the Sync hook Job `job-enable-dsc-kueue`. Stage 010 owns `default-dsc` (Git value `Removed`) and delegates `/spec/components/kueue` | `020-kueue/dsc-enablement/job.yaml`, `gitops/applications/010-rhoai-platform.yaml` (`ignoreDifferences`) | [Kueue workload management][kueue] |
| Not in Git: the `Kueue` CR and the `default-profile` HardwareProfile. OpenShift AI creates both | `020-kueue/README.md`, `020-gpu-quotas/README.md` ("Objects not in Git") | [Kueue workload management][kueue] |
| All queues are Git objects: one ResourceFlavor and one ClusterQueue per GPU type, plus a CPU flavor and queue. One ClusterQueue per GPU type because a profile names one LocalQueue and Kueue takes the first flavor that fits inside a ClusterQueue. Quota is `nominalQuota` in each file | `020-gpu-quotas/queues/cq-*.yaml` | [Manage queues outside the Operator][kueue-outside] |
| A GPU flavor selects its pool by the MachineSet label `cluster-api/accelerator` and tolerates the `nvidia-gpu-only` taint. No cohorts and no preemption settings: workbenches need a non-preemptive queue | `020-gpu-quotas/queues/gpu-*.yaml` | [Kueue workload management][kueue] |
| Three global HardwareProfiles in `redhat-ods-applications`, all scheduling type `Queue` with `localQueueName` `lq-<profile>` and no node selector or toleration: the flavor places the pod | `020-gpu-quotas/hardware-profiles/*.yaml` | [Manage hardware profiles][hwp], [Create a hardware profile][hwp-create] |
| A GPU profile allows exactly one `nvidia.com/gpu` (one card, no time slicing). Its CPU and memory `maxCount` stay below one worker's allocatable capacity, so one pod fits one worker | `020-gpu-quotas/hardware-profiles/gpu-*.yaml`, comment in `020-gpu-quotas/queues/cq-gpu-rtxpro6000.yaml` | [Create a hardware profile][hwp-create], [GPU time slicing][timeslice] |
| The profiles' LocalQueues exist only in the projects meant to use them. Stage 020 declares those of `demo-sandbox`; each consuming stage declares its own. List them with `git grep -l 'kind: LocalQueue' -- gitops`. This deviates from "a `LocalQueue` name that exists in all user projects" and is recorded | `020-gpu-quotas/queues/lq-*.yaml`, `020-gpu-quotas/README.md` (alignment table) | [Create a hardware profile][hwp-create] |
| A Kueue-managed project carries the Namespace label `kueue.openshift.io/managed: "true"`, set by the stage that owns the Namespace (`git grep -l 'kueue.openshift.io/managed' -- gitops`) | for example `gitops/stages/010-openshift-ai-platform-foundation/010-access/namespace-demo-sandbox.yaml` | [Kueue workload management][kueue] |
| A model server names its profile and queue in its manifest: annotations `opendatahub.io/hardware-profile-name` and `opendatahub.io/hardware-profile-namespace`, label `kueue.x-k8s.io/queue-name` | `gitops/stages/040-governed-models-as-a-service/040-local-models/qwen38-27b-llminferenceservice.yaml`, `gitops/stages/050-model-evaluation/050-model-qualification/candidate-qwen3-8-27b-nvfp4.yaml` | [Kueue workflow][kueue-flow] |
| The Stage 050 ServingRuntime carries `opendatahub.io/recommended-accelerators` | `gitops/stages/050-model-evaluation/050-model-qualification/serving-runtime.yaml` | [Recommended accelerator for serving runtimes][rec-runtime] |
| Dashboard Kueue switch on (`disableKueue: false`); the `Queue` profiles depend on it | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/odhdashboardconfig.yaml` | [Enable Kueue in the dashboard][kueue-dash] |

## Procedure

1. Change the Subscription, queues, flavors and profiles in Git only, never in the dashboard. `check_operator_policy`, which `deploy.sh` and `validate.sh` run, fails on a channel or approval mode that differs from `OPERATOR_POLICY`.
2. A new GPU type needs, in this order: a ResourceFlavor that selects the new pool label and a ClusterQueue (same sync wave as the existing ones), then a profile and a LocalQueue in every project that will select it (one wave later). Add the pool to `POOLS` and the queue to the loop in `stages/020-gpu-infrastructure-private-ai/validate.sh`. The MachineSets are `ocp-machine-management`.
3. Size a profile's `maxCount` against one worker: `oc describe node -l cluster-api/accelerator=<pool>`.
4. Deploy and validate:

   ```bash
   ./stages/020-gpu-infrastructure-private-ai/deploy.sh
   ./stages/020-gpu-infrastructure-private-ai/validate.sh
   ```

   The validation checks the DSC delegation, one `Kueue` CR `Available` with `CertManagerAvailable`, that each GPU flavor selects only its pool, the ClusterQueues and the `demo-sandbox` LocalQueues `Active`, and that each profile names `lq-<profile>`. The LocalQueues of the consuming projects are checked by the `validate.sh` of Stages 040 and 050.
5. By hand, after the cluster guard in root `AGENTS.md`:

   ```bash
   oc get datasciencecluster default-dsc -o jsonpath='{.spec.components.kueue}{"\n"}'
   oc get kueue cluster -o jsonpath='{range .status.conditions[*]}{.type}={.status} {end}{"\n"}'
   oc get resourceflavor,clusterqueue
   oc get localqueue,workloads.kueue.x-k8s.io -A
   oc get hardwareprofile -n redhat-ods-applications \
     -o custom-columns=NAME:.metadata.name,QUEUE:.spec.scheduling.kueue.localQueueName
   ```

6. The queue-admission acceptance test (a labelled Pod in `demo-sandbox`) is in `docs/OPERATIONS.md#stage-020`. No script creates that workload.

## Pitfalls

- Automatic approval renames the CSV, so anything that waits for a fixed CSV name hangs. The hook follows the Subscription's `status.installedCSV` (`docs/TROUBLESHOOTING.md#stage-020-sync-hangs-on-job-enable-dsc-kueue-after-an-operator-update`).
- Do not set DSC `kueue` to `Managed`: the embedded Kueue is deprecated and conflicts with the operator ([Kueue workload management][kueue], [Support removals][relnotes-removed], [Migrate to the Red Hat build of Kueue Operator][kueue-migrate]).
- With `autoCreateQueues: false` nothing creates a queue for a new project. Selecting a global profile in a project without its LocalQueue fails admission ([local queue does not exist][kueue-lq-missing], `docs/TROUBLESHOOTING.md#kueue-or-gpuaas-queue-resources-are-missing`).
- In 3.5 the webhook enforces the queue label on `InferenceService`, `Notebook`, `PyTorchJob`, `RayCluster` and `RayJob`, not on `LLMInferenceService` ([Kueue workload management][kueue]). The repo labels its `LLMInferenceService` objects anyway, with the queue their hardware profile names, so every model manifest follows the same queue model. Admission for that kind is not a documented integration: check the `Workload` objects live and treat a missing one as a warning (`docs/TROUBLESHOOTING.md#private-models-do-not-produce-kueue-workloads`).
- A rolling update of a one-replica GPU model deadlocks when the ClusterQueue's GPU quota is fully admitted: the new pod stays `SchedulingGated` (`docs/TROUBLESHOOTING.md#model-rollout-deadlocks-with-the-new-pod-schedulinggated`).
- Kueue stops a workload whose pods are not ready in time; the first pull of a large model image can hit this ([pod terminated before the image is pulled][kueue-imgpull]).
- `gpu-reserved-demo` is the L40S profile. Its queue uses flavor `gpu-l40s`, whose pool label is `nvidia-gpu`; the resource names say neither.
- The flavors' `nodeLabels` and toleration must match the MachineSet labels and taint. `validate.sh` compares them with its `POOLS` map.
- The operator-created `Kueue` CR lists frameworks (Ray, PyTorchJob, TrainJob, SparkApplication) whose components are `Removed` in `default-dsc`. The list does not install them.
- New queue objects use the API version of `020-gpu-quotas/queues/`. `gitops/stages/050-model-evaluation/050-model-qualification/local-queues.yaml` still declares the older one that `020-gpu-quotas/README.md` calls deprecated.

## Official documentation

| Topic | Section |
|---|---|
| Operator install, `Kueue` CR, queue and flavor API | [Red Hat build of Kueue][ocp-kueue] (OpenShift) |
| States, queue modes, enforcement, restrictions | [Kueue workload management][kueue], [Kueue workflow][kueue-flow] |
| Configuration | [Configure workload management][kueue-config], [Enable Kueue in the dashboard][kueue-dash], [Manage queues outside the Operator][kueue-outside] |
| Hardware profiles | [Manage hardware profiles][hwp], [Create a hardware profile][hwp-create], [Recommended accelerator for serving runtimes][rec-runtime] |
| Troubleshooting | [Kueue troubleshooting][kueue-ts], [webhook error][kueue-webhook], [local queue does not exist][kueue-lq-missing], [image pull][kueue-imgpull] |
| Not used | [GPU time slicing][timeslice], [Migrate to the Red Hat build of Kueue Operator][kueue-migrate] |

## Related skills

`rhoai-nvidia-gpu-accelerators` (GPU Operator, node labels), `ocp-machine-management` (GPU pools), `rhoai-dsci-dsc-configuration` (the DSC and its delegated fields), `rhoai-project-workflows` (projects and their queues), `rhoai-model-deployment` (model servers that name a profile).

[ocp-kueue]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/ai_workloads/index#red-hat-build-of-kueue
[kueue]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#overview-of-managing-workloads-with-kueue_kueue
[kueue-flow]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#kueue-workflow_kueue
[kueue-config]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#configuring-workload-management-with-kueue_kueue
[kueue-dash]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#enabling-kueue-in-the-dashboard_kueue
[kueue-outside]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#managing-queues-outside-the-operator_kueue
[kueue-ts]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#troubleshooting-common-problems-with-Kueue_kueue
[kueue-webhook]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#a_user_receives_a_failed_to_call_webhook_error_message_for_kueue
[kueue-lq-missing]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#a_user_receives_a_local_queue_provided_does_not_exist_error_message
[kueue-imgpull]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#the_pod_provisioned_by_kueue_is_terminated_before_the_image_is_pulled
[kueue-migrate]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#migrating-to-the-rhbok-operator_kueue
[relnotes-removed]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/release_notes/index#support-removals_relnotes
[hwp]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_accelerators/index#working-with-hardware-profiles_accelerators
[hwp-create]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_accelerators/index#creating-a-hardware-profile_accelerators
[rec-runtime]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_accelerators/index#configuring-a-recommended-accelerator-for-serving-runtimes_accelerators
[timeslice]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_accelerators/index#about-gpu-time-slicing_accelerators
