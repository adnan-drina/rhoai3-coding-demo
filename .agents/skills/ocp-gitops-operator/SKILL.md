---
name: ocp-gitops-operator
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: ocp
  skill-group: "OpenShift Platform"
description: >
  Use when changing how the repo installs or configures Red Hat OpenShift
  GitOps: the Subscription channel patch under gitops/bootstrap, the
  openshift-gitops ArgoCD CR (health checks, controller sizing, Dex SSO, RBAC
  policy, local account), the Argo CD admin group, or who can see Applications.
---

# OpenShift GitOps operator

Repo decisions for the operator and its `openshift-gitops` instance. The rules for
Applications and manifests, and the bootstrap constraints (tracking method,
`rhoai-demo` AppProject, controller binding, Pending claims read as Healthy), are in
`gitops/AGENTS.md`. `docs/OPERATIONS.md` ("Bootstrap", "Argo CD Operations") explains
the bootstrap for people.

## When to use

- A change touches `gitops/bootstrap/`: operator channel, ArgoCD CR, AppProject,
  controller binding, Argo CD admin group.
- A person or an integration cannot see or sync Applications in Argo CD.
- A resource kind needs a custom health check, or the application controller needs
  other resources.

## Repo decisions

| Decision | Path in Git | Official section |
|---|---|---|
| The base Subscription holds a placeholder channel; overlay `operator` patches the real one. Approval is `Automatic` | `gitops/bootstrap/base/subscription.yaml`, `gitops/bootstrap/overlays/operator/patch-channel.yaml` | [Installing the GitOps Operator using CLI][install-cli] |
| The channel is written three times and changes in one commit: the patch, `OPERATOR_POLICY["openshift-gitops-operator"]` (channel and lowest accepted version) and the doc map product `openshift_gitops` | `scripts/lib.sh`, `.agents/references/red-hat-doc-map.yaml` | [Installing Red Hat OpenShift GitOps][install] |
| Bootstrap has two phases: overlay `operator`, wait for the CSV, then overlay `demo`, which needs the Argo CD CRDs. No Application owns `gitops/bootstrap/` | `stages/010-openshift-ai-platform-foundation/deploy.sh`, `gitops/bootstrap/overlays/demo/kustomization.yaml` | [Installing OLM Operators using GitOps][olm] |
| The operator's default `openshift-gitops` instance is configured in place; there is no second instance. The product default tracking method is `label`, so the CR sets `spec.resourceTrackingMethod` | `gitops/bootstrap/overlays/demo/argocd-instance.yaml` | [Annotation-based resource tracking][tracking] |
| Application controller memory is above the operator default; the values and the reason are in the file | same file, `spec.controller.resources` | [Argo CD CR properties][cr-props] |
| Custom health checks for PersistentVolumeClaim, OLM Subscription and MLflow are Lua in `spec.extraConfig` | same file | [Argo CD CR properties][cr-props] |
| Login is Dex with OpenShift OAuth. `spec.rbac.policy` maps OpenShift groups to roles: the cluster admin groups and `rhoai-gitops-admins` to `role:admin`, `rhods-admins` to `role:app-admin` (applications and logs, no settings). The default policy stays empty | same file, `gitops/bootstrap/overlays/demo/argocd-admin-group.yaml` | [SSO using Dex][dex], [Argo CD RBAC][rbac] |
| Local account `rhdh` (API key, read-only role) serves the Developer Hub Argo CD plugin; the operator renews its token | same file, `spec.localUsers`; `stages/070-advanced-app-platform/credentials/README.md` | [Local users][local-users] |
| Component Applications use AppProject `rhoai-demo`; Applications of scaffolded projects use `platform-projects` and `runtime-projects`. The roles in `spec.rbac.policy` name all three | `gitops/bootstrap/overlays/demo/argocd-project.yaml`, `gitops/stages/070-advanced-app-platform/070-pipelines/gitlab/platform-projects.yaml`, `gitops/stages/070-advanced-app-platform/070-pipelines/gitlab/runtime-projects.yaml` | [Setting up an Argo CD instance][instance] |

## Procedure

1. Change the channel in its three places in one commit. The Stage 010 deploy refuses
   a Subscription whose channel or approval differs from `OPERATOR_POLICY`.
2. Change Argo CD settings in the ArgoCD CR. The operator writes `argocd-cm` and
   `argocd-rbac-cm` from it.
3. Put a new group mapping, or a role for a new AppProject, in `spec.rbac.policy`. A
   Kubernetes RoleBinding gives no Argo CD permission.
4. Run `scripts/validate-stage-flow.sh`.
5. Apply by running the Stage 010 deploy again, then validate (OpenShift Safety Guard
   of root `AGENTS.md` first):

   ```bash
   ./stages/010-openshift-ai-platform-foundation/deploy.sh
   ./stages/010-openshift-ai-platform-foundation/validate.sh
   ```

   The validation reads the reconciled `argocd-rbac-cm` (admin mapping, `groups`
   scope, empty default policy), the admin group, the operator CSV and the instance
   phase.

## Pitfalls

- Never `oc apply -k gitops/bootstrap/base`: its channel is a placeholder.
- Approval is `Automatic`, so a new patch release on the channel installs by itself.
  Only a channel change is a reviewed commit.
- The `010-mlflow` component deploy refuses while the live ArgoCD CR lacks the MLflow
  health check. Run the full Stage 010 deploy first.
- A person is signed in but sees no Applications: the group is missing from
  `spec.rbac.policy`, or the Dex token is older than the membership change. See
  `docs/TROUBLESHOOTING.md#argo-cd-applications-missing-after-openshift-sso-login`.
- After the operator renews the `rhdh` token, Developer Hub keeps the old one until
  the `070-rhdh` hooks run again (comment at `spec.localUsers`).
- Synced at a new revision with old manifests on the cluster:
  `docs/TROUBLESHOOTING.md#argo-cd-reports-synced-but-the-cluster-has-stale-manifests`.
- A sync started by patching `.operation` skips hooks:
  `docs/TROUBLESHOOTING.md#manually-triggered-sync-finishes-in-seconds-and-skips-hooks`.

## Official documentation

| Topic | Section |
|---|---|
| Install | [Installing Red Hat OpenShift GitOps][install], [Using the CLI][install-cli], [Installing OLM Operators using GitOps][olm] |
| Instance | [Setting up an Argo CD instance][instance], [Argo CD CR properties][cr-props], [Annotation-based tracking][tracking] |
| Access | [Configuring Argo CD RBAC][rbac], [SSO using Dex][dex], [Local users][local-users] |

## Related skills

- `review-gitops-change`: review a GitOps diff or audit a stage.
- `gitops-move-applications`: move, rename or re-point an Application; edit a live
  Application by patch.
- `ocp-authentication-identity-providers`: the OpenShift groups that the Argo CD
  policy maps.
- `rhdh-authentication`: the Developer Hub side of the `rhdh` account.

[install]: https://docs.redhat.com/en/documentation/red_hat_openshift_gitops/1.21/html-single/installing_gitops/index#installing-openshift-gitops
[install-cli]: https://docs.redhat.com/en/documentation/red_hat_openshift_gitops/1.21/html-single/installing_gitops/index#installing-gitops-operator-using-cli_installing-openshift-gitops
[instance]: https://docs.redhat.com/en/documentation/red_hat_openshift_gitops/1.21/html-single/argo_cd_instance/index#setting-up-argocd-instance
[cr-props]: https://docs.redhat.com/en/documentation/red_hat_openshift_gitops/1.21/html-single/argo_cd_instance/index#argo-cd-properties_argo-cd-cr-component-properties
[tracking]: https://docs.redhat.com/en/documentation/red_hat_openshift_gitops/1.21/html-single/argo_cd_instance/index#con-enabling-annotation-based-resource-tracking-in-argo-cd_argo-cd-cr-component-properties
[rbac]: https://docs.redhat.com/en/documentation/red_hat_openshift_gitops/1.21/html-single/access_control_and_user_management/index#configuring-argo-cd-rbac
[dex]: https://docs.redhat.com/en/documentation/red_hat_openshift_gitops/1.21/html-single/access_control_and_user_management/index#configuring-sso-for-argo-cd-using-dex
[local-users]: https://docs.redhat.com/en/documentation/red_hat_openshift_gitops/1.21/html-single/access_control_and_user_management/index#managing-local-users-in-argo-cd
[olm]: https://docs.redhat.com/en/documentation/red_hat_openshift_gitops/1.21/html-single/declarative_cluster_configuration/index#gitops-installing-olm-operators-using-gitops_configuring-an-openshift-cluster-by-deploying-an-application-with-cluster-configurations
