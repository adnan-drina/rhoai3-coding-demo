---
name: odf-storagecluster
metadata:
  author: rhoai3-coding-demo
  version: 4.0.0
  product: odf
  skill-group: "OpenShift Data Foundation"
description: >
  Use when changing, upgrading or troubleshooting the ODF install behind the
  demo's buckets: the odf-operator Subscription and channel, the standalone
  Multicloud Object Gateway StorageCluster in 010-odf, NooBaa health, or a
  proposed BackingStore, BucketClass or database backup.
---

# ODF install and Multicloud Object Gateway

Component: `gitops/stages/010-openshift-ai-platform-foundation/010-odf/` (Application `010-odf`). Its `README.md` is the record for people. Short paths below are relative to that folder.

The deployment mode is decided in `gitops/AGENTS.md`, "Bootstrap and storage": standalone Multicloud Object Gateway (MCG), when a full StorageCluster may be added, and which class block volumes use. Read it there.

## When to use

- A change touches the `010-odf` folder, or the ODF channel moves.
- `NooBaa` is not `Ready`, or every ObjectBucketClaim stays `Pending`.
- Someone proposes a BackingStore, a BucketClass, a namespace bucket, a database backup, or block or file storage from ODF.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| The StorageCluster is the standalone-MCG form: `spec.multiCloudGateway.reconcileStrategy: standalone` and no `storageDeviceSets`. It is the top-level object: Git declares no StorageSystem | `storagecluster.yaml` (comment) | [Deploy standalone MCG][aws-mcg], [Creating a standalone MCG][aws-mcg-create] |
| The StorageCluster sets no `dbStorageClassName`: the MCG database uses the cluster default class, which must support `ReadWriteOncePod`. The Stage 010 `deploy.sh` checks that exactly one default class exists | `storagecluster.yaml` | [Creating a standalone MCG][aws-mcg-create] (prerequisites) |
| The channel follows the OpenShift minor and approval is Automatic. The repo policy holds the channel and the minimum version | `subscription.yaml`; `scripts/lib.sh` (`OPERATOR_POLICY`, key `odf-operator`) | [Updating ODF][update] |
| The OperatorGroup targets only `openshift-storage` | `operator-group.yaml` | [Installing the ODF Operator][aws-install] |
| The Namespace and the StorageCluster carry `Prune=false,Delete=false`: the object store behind every claim survives a prune or a cascade delete of the Application. Decommissioning is a manual step | `namespace.yaml`, `storagecluster.yaml` (comments) | None (Argo CD behaviour) |
| The StorageCluster is in a later sync wave with `SkipDryRunOnMissingResource`: its CRD exists only after the operator CSV succeeds | `storagecluster.yaml`; `gitops/applications/010-odf.yaml` | None (Argo CD behaviour) |
| Operator-owned and not in Git: `OCSInitialization/ocsinit`, `NooBaa/noobaa`, the default `pv-pool` BackingStore, the default BucketClass and the `openshift-storage.noobaa.io` StorageClass. Git declares no BackingStore, BucketClass, namespace bucket or bucket policy | `kustomization.yaml` (comment); `README.md` ("Not in Git") | None |
| No NooBaa admin credential and no bucket credential is in Git. A consumer reads the Secret that its own claim generates (`odf-object-bucket-claims`) | `README.md` ("Credentials") | None |
| The Namespace carries the label `openshift.io/cluster-monitoring` | `namespace.yaml` | [Monitoring ODF][monitor] |

## Procedure

1. Upgrade: move the channel in `subscription.yaml`, the `odf-operator` entry of `OPERATOR_POLICY` in `scripts/lib.sh` and `docs_version` of `odf` in `.agents/references/red-hat-doc-map.yaml` in one commit. `python3 .agents/tools/check-doc-links.py --upgrade odf` prints the worklist. Read [Updating ODF][update] and the [release notes][relnotes] first.
2. Deploy and validate with the Stage 010 scripts:

   ```bash
   ./stages/010-openshift-ai-platform-foundation/deploy.sh
   ./stages/010-openshift-ai-platform-foundation/validate.sh   # odf-operator CSV Succeeded, "NooBaa phase Ready", Application Synced and Healthy
   ```

3. Read-only, after the cluster guard in root `AGENTS.md`:

   ```bash
   oc get storagecluster ocs-storagecluster -n openshift-storage -o jsonpath='{.status.phase}{"\n"}'
   oc get noobaa noobaa -n openshift-storage -o jsonpath='{.status.phase}{"\n"}'
   oc get csv,backingstore,bucketclass -n openshift-storage
   ```

4. Diagnose: pods and events in `openshift-storage`, then the documented [must-gather][mustgather] with the image tag of the installed minor.

## Pitfalls

- The default backing store is a `pv-pool` on the block class: finite, one zone, no replication. Large model artifacts fill it. Check its usage before adding buckets.
- No backup of the MCG database or of bucket data: `gitops/stages/010-openshift-ai-platform-foundation/010-odf/README.md` ("How", "No backup").
- Git names no class for the MCG database: on a cluster whose default class lacks `ReadWriteOncePod`, the NooBaa database claims stay Pending.
- `noobaa-admin` is for break-glass use only: `gitops/stages/010-openshift-ai-platform-foundation/010-odf/README.md` ("How", "Credentials").
- ODF provides one StorageClass here, `openshift-storage.noobaa.io`, and it serves buckets only. A manifest that needs a block or file volume follows `gitops/AGENTS.md`.
- The verification table in [Creating a standalone MCG][aws-mcg-create] lists a `rook-ceph-operator` pod. The validator reads the `NooBaa` phase, not that pod list: do not turn the table into a check.

## Official documentation

| Topic | Section |
|---|---|
| Standalone MCG on AWS | [Deploy standalone MCG][aws-mcg], [Creating a standalone MCG][aws-mcg-create] |
| Operator install | [Installing the ODF Operator][aws-install] |
| Before proposing another deployment mode | [Planning your deployment][plan], [Architecture][arch] |
| Updates | [Updating ODF][update], [Release notes][relnotes] |
| Monitoring | [Monitoring ODF][monitor] |
| Diagnostics | [must-gather][mustgather] |

## Related skills

`odf-object-bucket-claims` (claims, generated credentials, S3 connections), `ocp-gitops-operator`.

[aws-mcg]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html-single/deploying_openshift_data_foundation_using_amazon_web_services/index#deploy-standalone-multicloud-object-gateway
[aws-mcg-create]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html-single/deploying_openshift_data_foundation_using_amazon_web_services/index#creating-standalone-multicloud-object-gateway_rhodf
[aws-install]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html-single/deploying_openshift_data_foundation_using_amazon_web_services/index#installing-openshift-data-foundation-operator-using-the-operator-hub_rhodf
[plan]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html-single/planning_your_deployment/index
[arch]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html-single/red_hat_openshift_data_foundation_architecture/index
[update]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html-single/updating_openshift_data_foundation/index
[monitor]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html-single/monitoring_openshift_data_foundation/index
[mustgather]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html-single/troubleshooting_openshift_data_foundation/index#downloading-log-files-and-diagnostic-information_rhodf
[relnotes]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html/4.22_release_notes/index
