---
name: rhoai-distributed-workloads
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: rhoai
  docs-version: "3.5"
  skill-group: "RHOAI Platform"
description: >
  Use when someone proposes a default-dsc component this demo keeps Removed:
  Ray or CodeFlare clusters, PyTorchJob or Trainer v2 TrainJob training,
  fine-tuning or the model customization workflow (Docling, SDG Hub, Training
  Hub), Spark (`sparkoperator`, SparkApplication, Spark Connect), or Feature
  Store (`feastoperator`, Feast); also quota or RDMA for such jobs and how a
  stage would delegate the DSC field. Do NOT use for the Kueue integration,
  queues and admission of model servers and workbenches (use
  rhoai-kueue-workload-management), or qualifying a fine-tuned model (use
  rhoai-model-evaluation).
---

# RHOAI Distributed Workloads and Removed Components

Thin skill: repo decisions and pitfalls here, product behavior in the linked
OpenShift AI 3.5 sections. **Not deployed in this demo**: no Ray, Training
Operator, Trainer, Spark or Feature Store workloads, no customization stage.
Detailed record:
`gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/README.md`
(DSC components and delegated fields).

## When to use

- A stage proposes distributed training, fine-tuning, Spark or Feature Store.
- A change touches `ray`, `trainingoperator`, `trainer`, `sparkoperator` or
  `feastoperator` in
  `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/datasciencecluster.yaml`.
- Someone asks whether the demo can run a Ray, TrainJob or customization example.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| `ray`, `trainingoperator`, `trainer`, `sparkoperator` and `feastoperator` are `Removed` in `default-dsc` and not delegated to any stage | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/datasciencecluster.yaml` | [Install the distributed workloads components][dw-install] |
| Stage 010 `validate.sh` requires its listed non-delegated components (including `sparkoperator`, `trainer`) `Removed` | `stages/010-openshift-ai-platform-foundation/validate.sh` | [Install and manage components][components] |
| A DSC component is turned on only by the owning stage's Sync hook after the field is delegated in the Stage 010 Application (`ignoreDifferences` + `RespectIgnoreDifferences`) | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/README.md` | [Install and manage components][components] |
| Kueue prerequisite met for other reasons: Red Hat build of Kueue Operator, DSC `kueue` delegated `Unmanaged`, `autoCreateQueues: false` | `gitops/stages/020-gpu-infrastructure-private-ai/020-kueue/` | see `rhoai-kueue-workload-management` |
| cert-manager is a cluster prerequisite checked by Stage 020 `deploy.sh`, not declared in Git | `stages/020-gpu-infrastructure-private-ai/deploy.sh` | [Install the distributed workloads components][dw-install] |
| Queues are only the Stage 020 ones, one ClusterQueue per GPU type, sized for model servers and workbenches (quota: `nominalQuota` in the files); NVIDIA only, no cohorts, no preemption | `gitops/stages/020-gpu-infrastructure-private-ai/020-gpu-quotas/queues/` | [Configure quota management][quota], [NVIDIA GPUs without shared cohort][nvidia] |
| No RDMA or accelerated networking is configured | none | [Configure a cluster for RDMA][rdma] |
| `demo-sandbox` is a Kueue-managed project and workbenches are `Managed`, so a training workbench would live there | `gitops/stages/010-openshift-ai-platform-foundation/010-access/namespace-demo-sandbox.yaml` | [Create a workbench for distributed training][workbench] |
| Experiment tracking would use the Stage 010 MLflow server | `gitops/stages/010-openshift-ai-platform-foundation/010-mlflow/` | [Track experiments with MLflow and Training Hub][cust-mlflow]; see `rhoai-mlflow` |
| No model customization: models are served as published; a customized model is promoted only through Stage 050 qualification | `gitops/stages/050-model-evaluation/050-model-qualification/README.md` | [Model customization workflow][cust-workflow]; see `rhoai-model-evaluation` |

## If enabled

1. Read the release prerequisites: the install chapter lists per-surface
   states, [Component requirements][comp-req] lists extra operators (for
   example the JobSet Operator for `trainer`). Confirm support status with
   `rhoai-release-and-support-posture` and API tiers with `rhoai-api-tiers`.
2. Delegate `/spec/components/<field>` in the Stage 010 Application (Stage 010
   `validate.sh` then stops requiring `Removed`) and set it `Managed` from a
   Sync hook in the owning stage (patterns:
   `gitops/stages/020-gpu-infrastructure-private-ai/020-kueue/dsc-enablement/`,
   `gitops/stages/050-model-evaluation/050-model-qualification/evaluation-enablement/enable-job.yaml`).
3. Add quota in Git (a ClusterQueue or more nominal quota under
   `gitops/stages/020-gpu-infrastructure-private-ai/020-gpu-quotas/queues/`,
   or in the new stage) and a LocalQueue per project; label every job with
   `kueue.x-k8s.io/queue-name`. Treat RDMA as out of scope unless the nodes and
   network meet the official prerequisites.
4. Keep jobs, runtimes, SparkApplications, `FeatureStore` instances, RBAC and
   PVCs in the new stage's GitOps folder; check fields with `oc explain`
   against the installed CRD. Tokens, S3 keys and database credentials stay in
   `.env` or cluster Secrets, never in Git or notebooks.
5. Validate Stage 010, Stage 020 (`--readiness`) and the new stage; read-only
   after the OpenShift safety guard in `AGENTS.md`:

   ```bash
   oc get datasciencecluster default-dsc -o json | jq '.spec.components | {ray, trainingoperator, trainer, sparkoperator, feastoperator}'
   oc get clusterqueue,localqueue -A; oc get workloads -A
   ```

## Pitfalls

- Never edit `default-dsc` by hand: Argo CD restores the Git value (`Removed`)
  for any field that is not delegated, which uninstalls it. Removing a
  delegated pointer from `ignoreDifferences` also reverts the field.
- GPU jobs share each ClusterQueue's quota with the model servers and
  workbenches; a training or fine-tuning job can hold it for hours. Add GPU
  nodes or quota first.
- The live `Kueue` CR lists RayCluster, RayJob, PyTorchJob, TrainJob and
  SparkApplication frameworks (`gitops/stages/020-gpu-infrastructure-private-ai/020-kueue/README.md`);
  that does not install the operators behind them.
- The official quota examples name other GPU models (and AMD); keep this
  repo's flavors and one-ClusterQueue-per-GPU-type pattern.
- Ray from an AI pipeline (Stage 050 has a pipeline server) still needs the
  `ray` component and quota; Feature Store Ray or Spark compute engines need
  those components too.
- The Kubeflow Training Operator (v1) is deprecated in favor of Trainer v2
  ([Support removals][removals]); the Spark operator is Developer Preview
  ([Developer Preview features][relnotes-dp]).
- Spark DSC field: the served `datasciencecluster.opendatahub.io/v2` CRD has
  `spec.components.sparkoperator` (`oc explain`, 2026-11-10), as in the repo
  DSC and the guide's workbench chapter; the activate chapter was reported to
  say `kubeflowsparkoperator` (not re-confirmed). Use `sparkoperator`.

## Official documentation (OpenShift AI 3.5)

| Topic | Section |
|---|---|
| Install and prerequisites | [Install the distributed workloads components][dw-install], [Component requirements][comp-req], [Install and manage components][components] |
| Administration | [Manage distributed workloads][dw], [Configure quota management][quota], [Example Kueue configurations][examples], [RDMA][rdma], [Admin troubleshooting][ts-admin] |
| User workflows | [Overview][overview], [Workbench][workbench], [Ray][ray], [Training Operator][kfto], [Trainer v2][trainer], [Checkpointing][checkpoint], [Monitor][monitor], [User troubleshooting][ts-user] |
| Model customization | [Workflow][cust-workflow], [Distribute with Kubeflow Trainer][cust-distribute], [MLflow and Training Hub][cust-mlflow] |
| Spark | [Kubeflow Spark Operator][spark], [Activate][spark-activate], [Spark from workbenches][spark-connect] |
| Feature Store | [Overview][feast], [Enable the component][feast-enable] |
| Support status | [Support removals][removals], [Developer Preview features][relnotes-dp] |

## Related skills

`rhoai-kueue-workload-management`, `rhoai-dsci-dsc-configuration`,
`rhoai-model-evaluation`, `rhoai-mlflow`, `rhoai-api-tiers`,
`rhoai-release-and-support-posture`, `ocp-ai-workloads`.

[dw-install]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/installing_and_uninstalling_openshift_ai_self-managed/index#installing-the-distributed-workloads-components_install
[comp-req]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/installing_and_uninstalling_openshift_ai_self-managed/index#component_requirements
[components]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/installing_and_uninstalling_openshift_ai_self-managed/index#installing-and-managing-openshift-ai-components_component-install
[dw]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#managing-distributed-workloads_managing-rhoai
[quota]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#configuring-quota-management-for-distributed-workloads_managing-rhoai
[examples]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#ref-example-kueue-resource-configurations_managing-rhoai
[nvidia]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#nvidia_gpus_without_shared_cohort
[rdma]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#configuring-a-cluster-for-rdma_managing-rhoai
[ts-admin]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#troubleshooting-common-problems-with-distributed-workloads-for-administrators_managing-rhoai
[overview]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_distributed_workloads/index#overview-of-distributed-workloads_distributed-workloads
[workbench]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_distributed_workloads/index#creating-a-workbench-for-distributed-training_distributed-workloads
[ray]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_distributed_workloads/index#running-ray-based-distributed-workloads_distributed-workloads
[kfto]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_distributed_workloads/index#running-kfto-based-distributed-training-workloads_distributed-workloads
[trainer]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_distributed_workloads/index#running-kubeflow-trainerv2_distributed-workloads
[checkpoint]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_distributed_workloads/index#configuring-model-checkpointing-for-distributed-training-with-kubeflow-trainerv2_distributed-workloads
[monitor]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_distributed_workloads/index#monitoring-distributed-workloads_distributed-workloads
[ts-user]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_distributed_workloads/index#troubleshooting-common-problems-with-distributed-workloads-for-users_distributed-workloads
[cust-workflow]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/customize_models_for_gen_ai_and_agentic_ai_applications/index#overview-of-the-model-customization-workflow_custom-models
[cust-distribute]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/customize_models_for_gen_ai_and_agentic_ai_applications/index#distribute-training-jobs_custom-models
[cust-mlflow]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/customize_models_for_gen_ai_and_agentic_ai_applications/index#track-experiments-with-mlflow_custom-models
[spark]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/creating_distributed_data_processing_applications_with_the_kubeflow_spark_operator/index#overview-of-kubeflow-operator_data-processing
[spark-activate]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/creating_distributed_data_processing_applications_with_the_kubeflow_spark_operator/index#activate-the-ks-operator_data-processing
[spark-connect]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/creating_distributed_data_processing_applications_with_the_kubeflow_spark_operator/index#running-spark-workloads-from-rhoai-workbenches_data-processing
[feast]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_machine_learning_features/index#overview-of-feature-store_featurestore
[feast-enable]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_machine_learning_features/index#enabling-the-feature-store-component_featurestore
[removals]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/release_notes/index#support-removals_relnotes
[relnotes-dp]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/release_notes/index#developer-preview-features_relnotes
