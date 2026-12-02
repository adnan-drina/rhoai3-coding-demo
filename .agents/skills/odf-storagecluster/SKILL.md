---
name: odf-storagecluster
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: odf
  docs-version: "4.22"
  skill-group: "OpenShift Data Foundation"
description: >
  Use when reviewing, changing, upgrading, or troubleshooting the demo's
  OpenShift Data Foundation install and its shared S3 service: the odf-operator
  Subscription channel, the standalone-MCG StorageCluster, NooBaa health and the
  default pv-pool backing store, MCG capacity and database backup, a proposed
  BackingStore or BucketClass, or a request for RWX or Ceph RBD/CephFS storage.
  Do NOT use for project ObjectBucketClaims (use odf-object-bucket-claims),
  choosing a PVC storage class (use ocp-storage), or RHOAI workbench S3
  consumption (use rhoai-s3-object-storage-data).
---

# ODF StorageCluster

Thin skill: repo decisions and pitfalls here, product behavior in the linked
ODF 4.22 sections. The component README is the detailed record:
`gitops/stages/010-openshift-ai-platform-foundation/010-odf/README.md`.

## When to use

- A change touches `gitops/stages/010-openshift-ai-platform-foundation/010-odf/`.
- Someone proposes Ceph RBD/CephFS or RWX storage, an ODF upgrade, a new
  BackingStore, BucketClass, namespace bucket, or endpoint scaling.
- NooBaa is not `Ready`, OBCs stay `Pending`, or S3 clients cannot connect.
- Planning how much object data the demo can hold, or how to back it up.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| Standalone Multicloud Object Gateway only; no Ceph, no `storageDeviceSets`. MCG is the S3 store for models, workbenches, pipelines, MLflow and GitLab | `010-odf/storagecluster.yaml` (`spec.multiCloudGateway.reconcileStrategy: standalone`) | [Deploy standalone MCG][aws-mcg] |
| No Ceph means no `ocs-storagecluster-ceph-rbd`/`-cephfs` classes and no RWX; ODF's only class is `openshift-storage.noobaa.io` (OBCs) | — | [Storage classes][sc] |
| No StorageSystem object; the StorageCluster is the top-level resource (no `odf.openshift.io` StorageSystem API on this cluster) | `010-odf/storagecluster.yaml` | [Creating a standalone MCG][aws-mcg-create] |
| MCG database on `gp3-csi` (AWS EBS CSI, RWOP) — a cluster-specific value | `010-odf/storagecluster.yaml` (`dbStorageClassName`) | [Deploy standalone MCG][aws-mcg] (RWOP prerequisite) |
| Channel `stable-4.22` matching the OpenShift minor, approval `Automatic` | `010-odf/subscription.yaml`; minimum in `OPERATOR_POLICY["odf-operator"]` in `scripts/lib.sh` | [Updating ODF][update] |
| OwnNamespace OperatorGroup in `openshift-storage` | `010-odf/operator-group.yaml` | [Installing the ODF Operator][aws-install] |
| `OCSInitialization/ocsinit`, NooBaa, the default `pv-pool` BackingStore and BucketClass, and the `openshift-storage.noobaa.io` StorageClass stay operator-owned (not in Git); no custom BackingStore, BucketClass, namespace bucket or bucket policy | 010-odf README "Not in Git"; `ocsinit` comment in `010-odf/kustomization.yaml` | [Managing hybrid and multicloud resources][mcg] |
| No committed NooBaa admin or bucket credentials; consumers read generated OBC Secrets in-cluster | `gitops/stages/010-openshift-ai-platform-foundation/010-sandbox-storage/` | [Object Bucket Claim][obc] |
| `SkipDryRunOnMissingResource` set by the Application; StorageCluster at wave 2 | `gitops/applications/010-odf.yaml`; `010-odf/storagecluster.yaml` | — (Argo CD behavior) |

The version is pinned once, in `.agents/references/red-hat-doc-map.yaml`
(`products.odf.docs_version`), and the checker verifies it against the
Subscription channel.

## Procedure

1. Object storage only? Stay on MCG and route bucket work to
   `odf-object-bucket-claims`. Full StorageCluster/Ceph needs a real RWO/RWX
   requirement that the cluster's default CSI storage cannot meet, a recorded
   decision in the component README, and the [AWS dynamic-device
   procedure][aws-dynamic].
2. Upgrade: change the channel in `010-odf/subscription.yaml` to the new OpenShift
   minor, the minimum in `check_operator_policy`, and `docs_version` in the
   doc map together; run `python3 .agents/tools/check-doc-links.py`; re-read
   the [release notes][relnotes] and [Updating ODF][update].
3. Validate (after the OpenShift safety guard in `AGENTS.md`):
   `./stages/010-openshift-ai-platform-foundation/validate.sh`, or by hand:

   ```bash
   oc get storagecluster ocs-storagecluster -n openshift-storage -o jsonpath='{.status.phase}{"\n"}'
   oc get noobaa noobaa -n openshift-storage -o jsonpath='{.status.phase}{"\n"}'
   oc get csv -n openshift-storage
   oc get backingstore,bucketclass -n openshift-storage
   ```

4. Diagnose: pods and events in `openshift-storage`, the ODF dashboards
   ([Monitoring][monitor]), then [must-gather][mustgather] with the image tag
   that matches the installed ODF minor. Expected MCG pods: the
   [standalone-MCG verification][aws-mcg-create].
5. New MCG resource (BackingStore, BucketClass, namespace bucket): read the
   matching chapter of [Managing hybrid and multicloud resources][mcg], check
   the schema with `oc explain`, record the decision in the 010-odf README, and
   keep it in the `010-odf` Application.
6. Durable data: the demo configures no NooBaa database backup; follow
   [Backing up and recovering the MCG database][noobaa-db] before relying on it.

## Pitfalls

- The AWS guide's standalone-MCG verification lists `rook-ceph-operator`
  among expected pods while its own section 2.5 says it is absent in
  standalone mode; do not treat its absence as a failure.
- The default backing store is a `pv-pool` on `gp3-csi`: finite, single-zone,
  no replication, not an HA design. Large model artifacts fill it; check usage
  before adding buckets.
- `noobaa-admin` credentials are break-glass only; never copy them into Git,
  READMEs, or connection Secrets.
- Do not run Ceph commands; Red Hat supports them only when support or the
  documentation instructs it ([Troubleshooting][ts]).
- `dbStorageClassName` must change on any non-AWS cluster.

## Official documentation (ODF 4.22)

| Topic | Section |
|---|---|
| Standalone MCG on AWS | [Deploy standalone Multicloud Object Gateway][aws-mcg] |
| Operator install | [Installing the ODF Operator][aws-install] |
| Full internal-mode cluster | [Deploy using dynamic storage devices][aws-dynamic] |
| Backing stores, bucket classes, endpoints, NooBaa DB backup | [Managing hybrid and multicloud resources][mcg], [MCG database backup][noobaa-db] |
| Storage classes | [Storage classes][sc] |
| Planning and architecture | [Planning your deployment][plan], [Architecture][arch] |
| Updates | [Updating OpenShift Data Foundation][update] |
| Monitoring | [Monitoring OpenShift Data Foundation][monitor] |
| Diagnostics | [must-gather][mustgather], [alerts and errors][ts] |
| Release notes | [4.22 release notes][relnotes] |

## Related skills

`odf-object-bucket-claims`, `ocp-storage`, `rhoai-s3-object-storage-data`.

[aws-mcg]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html-single/deploying_openshift_data_foundation_using_amazon_web_services/index#deploy-standalone-multicloud-object-gateway
[aws-mcg-create]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html-single/deploying_openshift_data_foundation_using_amazon_web_services/index#creating-standalone-multicloud-object-gateway_rhodf
[aws-install]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html-single/deploying_openshift_data_foundation_using_amazon_web_services/index#installing-openshift-data-foundation-operator-using-the-operator-hub_rhodf
[aws-dynamic]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html-single/deploying_openshift_data_foundation_using_amazon_web_services/index#deploy-using-dynamic-storage-devices-aws
[plan]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html-single/planning_your_deployment/index
[arch]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html-single/red_hat_openshift_data_foundation_architecture/index
[update]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html-single/updating_openshift_data_foundation/index
[monitor]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html-single/monitoring_openshift_data_foundation/index
[mustgather]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html-single/troubleshooting_openshift_data_foundation/index#downloading-log-files-and-diagnostic-information_rhodf
[ts]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html-single/troubleshooting_openshift_data_foundation/index#troubleshooting-alerts-and-errors-in-openshift-data-foundation
[mcg]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html/managing_hybrid_and_multicloud_resources/index
[noobaa-db]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html-single/managing_hybrid_and_multicloud_resources/index
[obc]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html/managing_hybrid_and_multicloud_resources/object-bucket-claim
[sc]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html-single/managing_and_allocating_storage_resources/index#storage-classes_rhodf
[relnotes]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html/4.22_release_notes/index
