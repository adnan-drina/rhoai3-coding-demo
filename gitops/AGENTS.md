# gitops/: desired state for Argo CD

Constraints on every change under this directory. Procedures are skills: `review-gitops-change` (review a change or audit a stage) and `gitops-move-applications` (split, rename or re-point Applications). Each component README explains its component for people. Root `AGENTS.md` holds the cluster guard and the security posture.

Run `scripts/validate-stage-flow.sh` after every change here. It checks what a script can decide: file and folder names, the Application's name, stage label, project, source path and destination, the README headings, that components are disjoint and equal the stage kustomization, and that no hook Job patches the shared `DataScienceCluster` or `OdhDashboardConfig`.

## Layout

- A stage is reproducible from `gitops/` and its `deploy.sh`. No manual step creates an object that Argo CD should own.
- `gitops/applications/NNN-<component>.yaml` holds one Application per component, in one flat directory. The file name is `metadata.name` plus `.yaml`.
- `gitops/stages/NNN-name/NNN-<component>/` is that Application's `source.path` and has the same name. Its main manifests sit flat in the folder, with a `README.md` beside `kustomization.yaml`.
- `gitops/stages/NNN-name/kustomization.yaml` is the union of the component folders. One object has one owner.
- Every manifest that Argo CD should apply is listed in a `kustomization.yaml`. A file that none lists never reaches the cluster, and no gate fails: `scripts/validate-stage-flow.sh` does not detect it. Leave no orphaned manifest in a component folder.
- A component README has the headings `## Why`, `## What`, `## How`, `## Validation`, `## Alignment with official guidance` and `## References`, in that order. Update it in the same change as the manifests. In the alignment table, name the support status of what the component uses (Technology Preview, Developer Preview) as the release notes at the doc map's version state it.
- A further unit inside a component (a Job with its RBAC, a second operator, a generator) gets its own subfolder with its own `kustomization.yaml`.
- No wrapper layers and no placeholder that an overlay patches: write the reviewed value, for example the Subscription channel, in the manifest. The one exception in Git is the OpenShift GitOps Subscription in `gitops/bootstrap/`: its base channel is a placeholder that `overlays/operator/` patches. Add `overlays/<variant>/` only for a real variant and `components/<feature>/` only for an optional feature.
- Group components by lifecycle: operators, data (`Prune=false,Delete=false`), fast-changing content and shared configuration each get their own component.
- A cluster-specific value reaches one component as a Kustomize patch on its Application at deploy time, so Git stays cluster-neutral. Generated cluster-specific files live in their component folder.
- One resource per file, with the `.yaml` extension. A comment says why, links the official section (`# Ref:`) or warns; it never restates the kind.

## Applications

- `project: rhoai-demo`, never `default`. The destination is `server: https://kubernetes.default.svc`, `namespace: openshift-gitops`, and every namespaced object sets its own `metadata.namespace`. The destination namespace is part of the tracking id of each cluster-scoped object, so changing it is a move.
- Each Application carries the label `demo.rhoai.io/stage` and exactly one of the annotations `demo.rhoai.io/deploy-order` (deployed with the stage) or `demo.rhoai.io/deploy-script` (deployed by one mode of the stage script). Start from an Application of the same stage and keep its labels, annotations and `syncPolicy`.
- `targetRevision` is the tracked branch (`GIT_REPO_BRANCH`). Never write a commit into it and never read it as the deployed commit: that is `status.sync.revision`.
- The standard `syncPolicy` is automated with `prune` and `selfHeal`, a retry limit with backoff, `SkipDryRunOnMissingResource=true` and `RespectIgnoreDifferences=true`. The Stage 060 Applications have no `automated` policy: a sync gate waits for values that the stage `deploy.sh` writes during the sync, and an automatic sync of a new commit would start the agent runtime rollout unattended. The optional `040-showback-demo` has none either, so that a published change does not activate it unattended. They show OutOfSync after a change until their script syncs them. Do not add the policy to an Application that lacks it.
- Never add `resources-finalizer.argocd.argoproj.io` to an Application: deleting the Application would delete its workload.
- Do not set `ServerSideApply=true` or `Replace=true` in an Application's `syncOptions`. A single resource that needs one carries the `argocd.argoproj.io/sync-options` annotation and a comment with the reason.
- Server-side diff is enabled by the Application annotation `argocd.argoproj.io/compare-options: ServerSideDiff=true`. An entry in `syncOptions` does not enable it.
- Order operators before their CRs with sync waves, and rely on the retry and `SkipDryRunOnMissingResource` while a CRD installs.
- In a script or a documented command, name an Argo CD Application as `applications.argoproj.io`. RHOAI 3.6 AI Pipelines installs the CRD `applications.app.k8s.io`, so a bare `oc get application` reads the wrong API and fails with NotFound.
- Never `oc apply -k` a component that Argo CD manages. Deployment goes through the stage `deploy.sh` and `scripts/stage-apps.sh`; no script calls the `argocd` CLI.

## Changes that delete or re-key objects

- Moving objects between Applications, renaming an Application, or changing its `source.path` or destination follows `gitops-move-applications`, on a branch of its own. On the tracked branch the old Application would prune what it loses at once.
- Never ignore all of `/metadata/annotations` or `/metadata/labels` in `ignoreDifferences`. It hides `argocd.argoproj.io/tracking-id`, so no other Application can take the object over.
- Before removing an `ignoreDifferences` rule, compare each object's last-applied labels and annotations with the manifest. With `RespectIgnoreDifferences=true` the ignored live values are recorded as applied; without the rule, the next apply deletes every recorded key the manifest does not declare, including keys another controller owns (for example the `openshift.io/sa.scc.*` annotations on a Namespace).
- Stage 010 (`010-rhoai-platform`) declares the shared `DataScienceCluster` and `OdhDashboardConfig` in their final state; no other component patches them, and `010-rhoai-platform` ignores none of their fields. A later stage that needs a component or a dashboard flag changes it in those two manifests and checks it in its `deploy.sh`. A cluster-specific value in them reaches the Application as a Kustomize patch at deploy time.

## Operator-owned state

- CSVs, `relatedImages`, operator Deployments and the operands a controller generates (monitoring, KServe, gateway and dashboard resources) belong to the operator. Do not copy them into Git and do not patch their image fields as a fix. Change the owning custom resource or the Subscription.
- An operator version is the Subscription channel in Git, together with the operator's entry in `OPERATOR_POLICY` in `scripts/lib.sh` when it has one. Change both in one commit. Every Subscription is `Automatic` on a reviewed channel, with no `startingCSV`: OLM keeps the operator at the channel head. The Stage 070 operators other than Dev Spaces have no policy entry: their pin is the Subscription channel alone.
- To set a few fields of an object an operator creates (for example `TektonConfig/config`, `MaasTenantConfig/default-tenant`), declare only those fields with the resource annotation `argocd.argoproj.io/sync-options: ServerSideApply=true,Validate=false,Prune=false,Delete=false`, not a hook Job that patches it. Argo CD then owns those fields and nothing else. A list field without merge keys in the CRD is atomic under server-side apply: declare it whole or leave it to a hook.
- Do not invent a CR field, API version, annotation or operator setting. Confirm it in the official documentation at the doc map's version (`.agents/references/red-hat-doc-map.yaml`), or with `oc explain` against the installed CRD.
- A manifest that introduces an image or a model names where it comes from: a Red Hat registry, the validated model catalogue, or a demo exception that the README states.
- Do not add the label `opendatahub.io/managed: "true"` to a Secret in Git. The model controller deletes a labelled Secret it did not create, and Argo CD re-creates it in a loop.
- Before changing MaaS, gateway, RHOAI or model-serving behaviour, read `BACKLOG.md` for a workaround on that object. Do not remove workaround code because it looks redundant.
- Model consumers reach models through MaaS, not through a model endpoint.

## Secrets and hook Jobs

- Never commit a real credential. A demo Secret with placeholder values starts with a `# DEMO VALUES ONLY` comment. A Secret that an ObjectBucketClaim generates is a credential.
- A Job writes a Secret with the component's `secret_writer.py`, never with `oc apply -f` of a rendered Secret: client-side apply copies every value into the last-applied annotation.
- A hook Job has `activeDeadlineSeconds`, a small `backoffLimit` and `--request-timeout` on its `oc` calls, so that it cannot block a sync without end.
- Its image is pinned by digest. It has a restricted `securityContext` and `resources`; the `oc` client needs about 256Mi requested and a 1Gi limit.
- Its delete policy is `BeforeHookCreation,HookSucceeded`, unless the finished Job is kept as evidence and a comment says so.
- Its RBAC is a namespaced Role with the verbs it uses. Nothing pipes a remote installer into a shell: download a pinned release and verify its checksum.
- Not accepted, even in this demo: `privileged: true`, `hostPath` volumes, container runtime socket mounts, and wildcard RBAC outside Argo CD.

## Bootstrap and storage

- `gitops/bootstrap/` is applied by the Stage 010 deploy. It sets Argo CD resource tracking to `annotation` (never a label method), creates the `rhoai-demo` AppProject, makes the application controller cluster-admin, and defines the custom health checks in `gitops/bootstrap/overlays/demo/argocd-instance.yaml`. One of them reads every Pending PersistentVolumeClaim as Healthy: a storage failure shows on the workload that consumes the claim.
- Object storage is the standalone Multicloud Object Gateway with ObjectBucketClaims. Add a full StorageCluster only when a stage needs block or file volumes from ODF. The repo creates no StorageClass, and a PersistentVolumeClaim or operator storage field names none: block volumes use the cluster default class. The Stage 010, 030, 040 and 070 deploys check that exactly one default StorageClass exists (`require_default_storage_class` in `scripts/lib.sh`).

## Stage 130 generator

`gitops/stages/070-advanced-app-platform/070-devspaces/maas-api-key-provisioning.yaml` generates the Stage 130 Hermes runtime configuration (dest-init). Read `stages/130-ai-autonomous-migration/AGENTS.md` before editing it.
