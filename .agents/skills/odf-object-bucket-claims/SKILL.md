---
name: odf-object-bucket-claims
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: odf
  skill-group: "OpenShift Data Foundation"
description: >
  Use when adding, reviewing or debugging an ObjectBucketClaim or the S3
  connection built from it: a new bucket for a stage, the generated ConfigMap
  and Secret, the hook Jobs that fill connections in demo-sandbox and
  evaluated-models, bucket retention, or an S3 endpoint or certificate error.
---

# ODF bucket claims and S3 connections

From bucket claim to data connection is one task here. Copy an existing claim from Git, not a documentation example. The records for people are `gitops/stages/010-openshift-ai-platform-foundation/010-sandbox-storage/README.md` and `gitops/stages/050-model-evaluation/050-model-qualification/README.md` (`storage/`).

## When to use

- A stage needs a new S3 bucket, or a claim stays `Pending`.
- Reviewing how bucket credentials reach a workload or an OpenShift AI connection.
- An S3 call from a workbench or a pipeline fails on endpoint, credentials or TLS.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| Every bucket is an ObjectBucketClaim on `openshift-storage.noobaa.io` | the claims listed below | [Object Bucket Claim][obc] |
| A claim sets a fixed `bucketName`, not `generateBucketName`: the bucket keeps its name after a rebuild and a manifest can name it. Exception: the GitLab buckets use `generateBucketName` | `gitops/stages/010-openshift-ai-platform-foundation/010-sandbox-storage/obc-models.yaml`; `gitops/stages/070-advanced-app-platform/070-gitlab/buckets.yaml` | [Object Bucket Claim][obc] |
| Bucket objects carry `argocd.argoproj.io/sync-options: Prune=false,Delete=false` so data outlives the Application. The GitLab buckets carry `Prune=false` only | same files | None (Argo CD behaviour) |
| Generated credentials never enter Git. A Sync-hook Job copies each claim's output into its connection Secret inside the cluster. Before it writes, it checks that the claim owns the generated objects, that the bucket name matches, that the endpoint is HTTPS on 443 and that the target Secret belongs to the component | `010-sandbox-storage/connection-job.yaml` and `role.yaml`; `gitops/stages/050-model-evaluation/050-model-qualification/storage/connection-job.yaml` | [Object Bucket Claim][obc] |
| A connection is a Secret skeleton in Git with the dashboard label and the `opendatahub.io/connection-type-protocol: s3` annotation, and no data. Only the skeletons use server-side apply, so Argo CD owns their labels and annotations and never the credentials | `010-sandbox-storage/connection-*.yaml`; `050-model-qualification/storage/connection-*.yaml` | Connection format: see `rhoai-project-workflows` |
| Stage 010 also ignores `/data` of both connection Secrets and sets `ClientSideApplyMigration=false`, so a sync neither blanks nor replays the credentials. The Stage 050 Application has no such rule and relies on server-side apply alone | `gitops/applications/010-sandbox-storage.yaml`; `gitops/applications/050-model-qualification.yaml` | None (Argo CD behaviour) |
| `demo-sandbox` has the connections Models and Workbench, filled by hook `sandbox-s3-connections`. `evaluated-models` has Models, Workbench and Pipelines, filled by hook `evaluated-models-s3-connections` | the two `connection-job.yaml` files | None |
| A connection points at the in-cluster HTTPS service that the claim's ConfigMap publishes; the OpenShift service CA signs its certificate. The Stage 050 Pipelines connection uses the external ODF Route `s3` instead, so signed links open in a browser: the pipeline server signs artifact download links with its storage host, and the dashboard opens them in the browser | `050-model-qualification/storage/connection-job.yaml`, `route-reader.yaml` | [Object storage endpoints][endpoints] |

Claims to copy from:

- `gitops/stages/010-openshift-ai-platform-foundation/010-sandbox-storage/obc-models.yaml`, `obc-workbench.yaml`
- `gitops/stages/010-openshift-ai-platform-foundation/010-mlflow/objectbucketclaim.yaml`
- `gitops/stages/050-model-evaluation/050-model-qualification/storage/obc-*.yaml`
- `gitops/stages/070-advanced-app-platform/070-gitlab/buckets.yaml`

## Procedure

1. New bucket: copy the nearest claim. Keep its namespace, a fixed `bucketName`, the storage class and the `Prune=false,Delete=false` option.
2. Consume the generated ConfigMap and Secret (both named after the claim) through `envFrom` or `valueFrom`, or through an in-cluster Job. Never copy a value.
3. New dashboard connection: add a Secret skeleton, then add the claim to the hook Job's loop and to the `resourceNames` of its Role in the same folder.
4. Document the bucket in the README of the component that owns it ("What" table and "Not in Git").
5. Validate, after the cluster guard in root `AGENTS.md`:

   ```bash
   ./stages/010-openshift-ai-platform-foundation/validate.sh --component 010-sandbox-storage   # prints no values, makes no S3 call
   oc get obc -n <namespace> <claim> -o jsonpath='{.status.phase}{"\n"}'   # Bound
   oc get configmap,secret -n <namespace> <claim>
   ```

## Pitfalls

- Treat removing a claim as removing its bucket and its data: the reclaim policy of `openshift-storage.noobaa.io` is `Delete` on the live cluster, as `gitops/stages/010-openshift-ai-platform-foundation/010-odf/README.md` records ("Not in Git"). That is why bucket objects forbid prune and delete. Not verified in the documentation: the [Object Bucket Claim][obc] chapter gives the steps to delete a claim, but states neither the reclaim policy nor what happens to the data.
- The S3 endpoint comes from each claim's ConfigMap. Reaching it from outside the cluster: `gitops/stages/010-openshift-ai-platform-foundation/010-sandbox-storage/README.md` ("How", "Reaching the endpoint").
- The ConfigMap may lack `BUCKET_REGION`. The hook Jobs then write a default region (see `connection-job.yaml`).
- TLS: the repo configures no CA trust for the service-CA endpoint. The `010-sandbox-storage` README records this as a gap. If a client rejects the certificate, follow [Self-signed certificates][selfsigned]. Do not switch to plain HTTP.
- No validate script makes an authenticated S3 call. A Bound claim and a filled connection do not prove that reads and writes work.
- When a changed connection reaches a workbench: `gitops/stages/010-openshift-ai-platform-foundation/010-sandbox-storage/README.md` ("How", "Changing a connection").
- Each connection names one fixed bucket that its claim owns. A new bucket is a new claim in Git, not a `create_bucket` call from a notebook. Never delete a claim-owned bucket from a notebook.
- The adoption preflight refuses a claim or a connection Secret that already has another owner or tracking id: `stages/010-openshift-ai-platform-foundation/deploy.sh --component 010-sandbox-storage` (`preflight` in `scripts/stage-apps.sh`).

## Official documentation

| Topic | Section |
|---|---|
| Claim, generated ConfigMap and Secret, deleting a claim | [Object Bucket Claim][obc] |
| S3 endpoints and certificates from workbench code | [Object storage endpoints][endpoints], [Self-signed certificates][selfsigned] |

## Related skills

`odf-storagecluster` (the object gateway behind the claims), `rhoai-project-workflows` (connections and workbenches), `rhoai-ai-pipelines` (pipeline artifact store), `rhoai-mlflow` (artifact bucket), `rhoai-dsci-dsc-configuration` (CA bundles).

[obc]: https://docs.redhat.com/en/documentation/red_hat_openshift_data_foundation/4.22/html/managing_hybrid_and_multicloud_resources/object-bucket-claim
[endpoints]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_data_in_an_s3-compatible_object_store/index#overview-of-object-storage-endpoints_s3
[selfsigned]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_data_in_an_s3-compatible_object_store/index#accessing-s3-compatible-object-storage-with-self-signed-certificates_s3
