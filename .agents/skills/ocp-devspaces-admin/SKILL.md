---
name: ocp-devspaces-admin
metadata:
  author: rhoai3-coding-demo
  version: 4.0.0
  product: ocp_devspaces
  skill-group: "OpenShift Platform"
description: >
  Use when changing how the demo installs, upgrades or configures Dev Spaces:
  the devspaces Subscription and its webhook-wait hook, the CheCluster in
  070-devspaces, the wksp-* persona projects and RBAC, editor settings,
  workspace network policies, or the GitLab OAuth values 070-gitlab writes.
---

# Dev Spaces installation and administration

Component `070-devspaces`: the operator, the CheCluster and the persona projects. Its README, `gitops/stages/070-advanced-app-platform/070-devspaces/README.md`, lists every object and the alignment with the official guidance. A file named below without a folder is in that component folder.

## When to use

- A change touches `subscription.yaml`, `wait-for-operator-webhook.yaml`, `checluster.yaml`, `workspaces.yaml`, `vscode-editor-configurations.yaml`, a proposed workspace network policy, the `wksp-*` namespaces in `070-namespaces`, or the `devspaces` entry of `OPERATOR_POLICY` in `scripts/lib.sh`.
- `070-devspaces` stalls before the CheCluster, or a Dev Spaces or Dev Workspace Operator update is reviewed.
- Workspaces get no storage, are idled, cannot start from a URL, or lose GitLab OAuth.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| GitOps install: Subscription, CheCluster and Kustomization in Git, reconciled by the Application `070-devspaces` | `kustomization.yaml`, `gitops/applications/070-devspaces.yaml` | [Deploy using GitOps and Argo CD][gitops] |
| The Subscription `devspaces` is in `openshift-operators` (all namespaces), as the guide requires. OLM installs the Dev Workspace Operator beside it. Git adds no OperatorGroup and no ignore rule for the Subscription | `subscription.yaml` | [Deploy using GitOps and Argo CD][gitops], [Dev Workspace Operator][dwo] |
| The channel and the approval mode are in the Subscription. The qualified channel and minimum version are `OPERATOR_POLICY["devspaces"]`: `check_operator_policy` refuses another channel, another minor, or a lower version | `subscription.yaml`, `scripts/lib.sh` | [Approval strategy][approval], [How upgrades work][upgrade] |
| A Sync hook waits for the operator rollout and its webhook endpoints, one wave before the CheCluster | `wait-for-operator-webhook.yaml` | [How installation works][overview] |
| Storage is `per-workspace` with a persistent home, not the default `per-user`. Size and class are in the file | `checluster.yaml` (`spec.devEnvironments.storage`, `persistUserHome`) | [Storage strategy][storage], [Persistent home][home] |
| Idling is off and the start timeout is raised: agent workers run unattended, and the tooling image and its bootstrap are slow to start | `checluster.yaml` (`secondsOfInactivityBeforeIdling`, `startTimeoutSeconds`) | [CheCluster fields][fields] |
| Running workspaces per user, and CPU and memory per container, are capped | `checluster.yaml` (`maxNumberOfRunningWorkspacesPerUser`, `containerResourceCaps`) | [Multiple running workspaces][multi] |
| `allowedSources.urls` is an `.invalid` placeholder in Git. The `070-gitlab` hub writes the GitLab group URLs, `gitServices` and the OAuth Secret `gitlab-oauth-config`. Argo CD ignores the URL list and the GitLab endpoint | `checluster.yaml`; `ignoreDifferences` in `gitops/applications/070-devspaces.yaml`; `gitops/stages/070-advanced-app-platform/070-gitlab/bootstrap-scm.py` | [Allowed URLs][allowed], [GitLab OAuth app][gitlabapp], [Apply the GitLab Secret][gitlabsecret] |
| Extensions come from the public registry named in `pluginRegistry.openVSXURL`, not from the managed Open VSX registry, which starts empty. Server metrics are on | `checluster.yaml`; `BACKLOG.md` | [Alternative registry][openvsx], [Managed registry][managedovsx], [Server metrics][metrics] |
| The three persona projects are pre-provisioned with the documented labels and the username annotation, which maps each project to its user. `autoProvision` stays on for other users | `gitops/stages/070-advanced-app-platform/070-namespaces/namespaces.yaml` | [Provision projects in advance][preprov] |
| Editor settings are one ConfigMap `vscode-editor-configurations` per persona project | `vscode-editor-configurations.yaml` | [Apply IDE settings][editorcfg] |
| Each persona user gets the ClusterRole `edit` in its project | `workspaces.yaml` | [Grant permissions][roles] |
| No egress policy selects workspace pods: they keep the default egress. Model access is governed by MaaS keys, not by the network. Do not add an egress policy unless the user asks | component `README.md` ("Workspace egress") | [Network policies][netpol] |

## Procedure

1. Change the manifest in Git. Do not patch a CheCluster field that `070-gitlab` owns.
2. Deploy and validate. The cluster guard in root `AGENTS.md` comes first.

   ```bash
   ./stages/070-advanced-app-platform/validate.sh --static
   ./stages/070-advanced-app-platform/deploy.sh
   ./stages/070-advanced-app-platform/validate.sh   # operator revision, then "Existing identity and Dev Spaces"
   ```

3. Read-only checks:

   ```bash
   oc get subscription devspaces -n openshift-operators -o jsonpath='{.status.installedCSV}{"\n"}'
   oc get csv -n openshift-operators | grep -E 'devspaces|devworkspace'
   oc get checluster devspaces -n openshift-devspaces -o jsonpath='{.status.chePhase} {.status.cheVersion}{"\n"}'
   oc get checluster devspaces -n openshift-devspaces -o jsonpath='{.spec.devEnvironments.storage}{"\n"}{.spec.devEnvironments.allowedSources}{"\n"}'
   ```

4. Upgrade. Automatic approval takes patch releases. The channel also moves to the next minor on its own; `deploy.sh` then refuses it and `validate.sh` fails until one commit moves `OPERATOR_POLICY["devspaces"]`, the expected CSV prefix in `stages/070-advanced-app-platform/validate.sh`, the doc map's `docs_version`, and the versioned links in the Dev Spaces skills and the component README. Read the target [release notes][rn] and [known issues][known] first, and work from `python3 .agents/tools/check-doc-links.py --upgrade ocp_devspaces`.

## Pitfalls

- All Subscriptions in `openshift-operators` resolve together. A Manual one there would hold the others' updates, so every Subscription the repo puts there is Automatic, and `check_operator_policy` refuses a foreign Manual Subscription in the namespace.
- The Dev Workspace Operator Subscription that is not in Git, and why it is no drift: `gitops/stages/070-advanced-app-platform/070-devspaces/README.md` ("How", "Dev Workspace Operator"; [Fix a duplicate DWO][dwofix]).
- Applying the CheCluster before the operator webhook answers fails admission. Keep the wait hook's wave below the CheCluster's.
- A per-user RWO claim cannot attach to two running workspaces; that is why the repo uses `per-workspace`. Symptom: `docs/TROUBLESHOOTING.md#factory-workspace-failedmount-while-coolstore-inventory-service-is-running`.
- `gitServices.gitlab[].endpoint` is deprecated in favour of the Secret annotation ([CheCluster fields][fields]). `070-gitlab` sets both; keep both until the field is removed.
- The Open VSX default that changes in 3.32: `gitops/stages/070-advanced-app-platform/070-devspaces/README.md` ("Alignment with official guidance", "Extension registry"; [Deprecated features][deprecated]).
- A running workspace keeps an expired GitLab token until it is stopped and opened again: `docs/TROUBLESHOOTING.md#stage-070-running-workspace-retains-an-expired-gitlab-credential`.
- In a RoleBinding subject the user `kube:admin` is written base64-encoded with the prefix `b64:` (see `workspaces.yaml`). The plain name does not match.
- Dev Spaces keeps the native OpenShift login. Only the application tools use the Keycloak `platform` realm: `docs/OPERATIONS.md#stage-070--identity-identity-component`.
- Namespace-wide Secret writers remain in `wksp-ai-developer` (component README, Alignment table, "Least privilege"). Record a finding there; do not build a control.
- Before an OpenShift upgrade, check the range this Dev Spaces minor supports: [Supported platforms][platforms].

## Official documentation

| Topic | Section |
|---|---|
| Architecture | [How it works][how], [Dev Workspace Operator][dwo] |
| Install | [Deploy using GitOps and Argo CD][gitops], [How installation works][overview], [Verify][verify], [Supported platforms][platforms] |
| Upgrade | [How upgrades work][upgrade], [Approval strategy][approval], [Verify upgrade][verifyup], [Fix a duplicate DWO][dwofix] |
| Release | [Release notes][rn], [Deprecated features][deprecated], [Known issues][known] |
| CheCluster | [CheCluster fields][fields], [Allowed URLs][allowed], [Multiple running workspaces][multi] |
| Storage | [Storage strategy][storage], [Persistent home][home] |
| Projects and RBAC | [Provision projects in advance][preprov], [Grant permissions][roles] |
| Git OAuth | [GitLab OAuth app][gitlabapp], [Apply the GitLab Secret][gitlabsecret] |
| Editors and extensions | [Apply IDE settings][editorcfg], [Alternative registry][openvsx] |
| Network and metrics | [Network policies][netpol], [Server metrics][metrics] |

## Related skills

`ocp-devspaces-user-guide` (what runs inside a workspace: DevWorkspaces, devfiles, mounts), `ocp-gitops-operator`, `ocp-authentication-identity-providers`.

[how]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/discover-assembly_architecture
[dwo]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/discover-con_devworkspace_operator
[gitops]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/install-proc_deploying_devspaces_using_gitops
[overview]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/install-con_installation_overview
[verify]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/install-proc_verifying_the_installation
[platforms]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/plan-supported_platforms_ref
[upgrade]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/upgrade-con_upgrade_overview
[approval]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/upgrade-proc_specifying_update_approval_strategy
[verifyup]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/upgrade-proc_verify_upgrade_completed
[dwofix]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/upgrade-proc_repairing_devworkspace_operator
[rn]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/whats_new-ref_release_notes
[deprecated]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/whats_new-ref_deprecated_functionalities
[known]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/whats_new-ref_known_issues
[fields]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/configure-ref_checluster_custom_resource_fields
[allowed]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/configure-proc_configuring_allowed_urls_for_cde
[multi]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/configure-proc_enabling_multiple_workspaces_simultaneously
[storage]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/configure-proc_configuring_storage_strategy
[home]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/configure-con_persistent_user_home
[preprov]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/configure-proc_provisioning_projects_in_advance
[roles]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/secure-proc_configuring_cluster_roles_for_users
[gitlabapp]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/integrate-proc_setting_up_the_gitlab_authorized_application
[gitlabsecret]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/integrate-proc_applying_the_gitlab_authorized_application_secret
[editorcfg]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/extend-proc_applying_editor_configurations
[openvsx]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/extend-proc_configuring_open_vsx_registry_url
[managedovsx]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/extend-proc_enabling_the_managed_open_vsx_registry
[netpol]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/configure-con_network_policies
[metrics]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/observe-proc_enabling_devspaces_metrics
