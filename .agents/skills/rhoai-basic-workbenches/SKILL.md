---
name: rhoai-basic-workbenches
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: rhoai
  docs-version: "3.5"
  skill-group: "RHOAI Platform"
description: >
  Use when someone starts, uses or administers an OpenShift AI basic workbench
  (Start basic workbench tile, namespace rhods-notebooks): the user flow
  (notebooks, Git, packages, restart with new settings, stop), the
  Administration tab and other users' workbenches, the idle timeout, hardware
  profile tolerations, Jupyter 404 or disk full, the cluster default PVC size,
  or the Storage classes settings (gp3-csi, no ReadWriteMany). Do NOT use for
  project workbenches (use rhoai-project-workflows), IDE work (use
  rhoai-data-science-ide-workflows), connected application tiles (use
  rhoai-dashboard-customization), custom images (use
  rhoai-workbenches-custom-images) or ODF classes (use odf-storage-classes).
---

# RHOAI Basic Workbenches

Thin skill: repo decisions and pitfalls here, product behavior in the linked
OpenShift AI 3.5 sections. Detailed record:
`gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/README.md`
(Workbenches component).

## When to use

- A user starts a basic workbench, or an administrator must start, open or stop
  one (or stop all to free capacity before a demo or shutdown).
- Jupyter 404, a workbench that does not start, or a disk-full error.
- Someone proposes an idle timeout, tolerations, a larger default PVC, RWX or a
  storage class change.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| Workbenches component `Managed`, `workbenchNamespace: rhods-notebooks`; the operator creates that namespace | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/datasciencecluster.yaml` | [Manage basic workbenches][basic] |
| Demo work uses project workbenches (`demo-sandbox`) and Dev Spaces (Stage 070); the basic workbench is in no stage flow, a support path only; its tile is not hidden | `gitops/stages/010-openshift-ai-platform-foundation/010-access/README.md`, `stages/070-advanced-app-platform/README.md` | [Use basic workbenches][u-basic] |
| Basic workbenches get no repo S3 connection; those exist only in project namespaces | `gitops/stages/010-openshift-ai-platform-foundation/010-sandbox-storage/` | [Start a basic workbench][u-start] |
| No basic workbench, idle timeout or culler ConfigMap in Git; the timeout is what an administrator sets in the dashboard | (not in Git) | [Stop idle workbenches][idle] |
| No workbench tolerations: in 3.5 they come from hardware profiles, and the repo's Queue-type profiles carry none (Kueue ResourceFlavors place pods) | `gitops/stages/020-gpu-infrastructure-private-ai/020-gpu-quotas/hardware-profiles/` | [Workbench pod tolerations][tol] |
| Dashboard groups `rhods-admins` (admin) and `rhoai-developers` (user) in the `Auth` CR; membership from the Stage 010 deploy script, not Git | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/auth.yaml`, `stages/010-openshift-ai-platform-foundation/deploy.sh` | [Jupyter 404][t404] |
| Cluster default PVC size not set (3.5 default 20GiB, "Restore Default"); no workbench PVC in Git, so size a one-off at workbench creation | none under `gitops/` | [Configure PVC size][pvc], [Restore PVC size][pvc-restore] |
| Block storage is the cluster's AWS EBS CSI class `gp3-csi`; repo-managed PVCs name it explicitly | `gitops/stages/010-openshift-ai-platform-foundation/010-odf/README.md` ("Depends on"), e.g. `gitops/stages/010-openshift-ai-platform-foundation/010-mlflow/postgresql-pvc.yaml` | [Storage classes in OpenShift AI][sc] |
| ODF is standalone MCG only: `openshift-storage.noobaa.io` serves ObjectBucketClaims, not PVCs; no Ceph block or file class, so no RWX class; share data through S3 connections | `gitops/stages/010-openshift-ai-platform-foundation/010-odf/`, `gitops/stages/010-openshift-ai-platform-foundation/010-sandbox-storage/README.md` | [Access modes][access], [Object storage endpoints][object] |
| No OpenShift AI storage class settings (enabled list, names, access modes, default) in Git | none under `gitops/` | [Storage class settings][sc-settings], [Default storage class][sc-default] |

## Procedure

1. User side: [start][u-start], then notebooks, Git and packages per the linked
   sections; change image or size by [restarting with new settings][u-restart];
   [stop][u-stop] when done.
2. Administration tab: dashboard Applications, Enabled, Start basic workbench
   tile, Administration ([administration interface][admin]). Treat opening
   another user's workbench as a support action.
3. Dashboard-only settings ([idle timeout][idle], [PVC size][pvc],
   [storage class settings][sc-settings]) are live state: record any change with its date in
   `docs/OPERATIONS.md`; a rebuilt cluster returns to the defaults. Prefer a
   per-workbench size over a new cluster default.
4. RWX needs a new storage backend (for example ODF file storage): a platform
   change with its own GitOps component and README (`odf-storage-classes`).
5. Read-only checks after the OpenShift safety guard in `AGENTS.md`:

   ```bash
   ./stages/010-openshift-ai-platform-foundation/validate.sh
   oc get notebooks.kubeflow.org -n rhods-notebooks
   oc get configmap notebook-controller-culler-config -n redhat-ods-applications
   oc get group rhods-admins rhoai-developers -o custom-columns=NAME:.metadata.name,USERS:.users
   oc get storageclass
   oc get pvc -n demo-sandbox -o custom-columns=NAME:.metadata.name,SIZE:.spec.resources.requests.storage,CLASS:.spec.storageClassName,MODES:.spec.accessModes
   ```

## Pitfalls

- A Jupyter 404 is usually missing group membership; fix it with
  `stages/010-openshift-ai-platform-foundation/deploy.sh` (persona names from
  `.env`), not by widening the `Auth` groups ([Jupyter 404][t404]).
- The `cpu-default` profile names LocalQueue `lq-cpu-default`, which Git
  declares only in `demo-sandbox` and `evaluated-models`, not in
  `rhods-notebooks`. A basic workbench that does not start with it is a queue
  problem before a sizing problem ([Does not start][tstart];
  `rhoai-hardware-profiles`). Unresolved: whether Kueue enforces in
  `rhods-notebooks`; check the pod events.
- A basic workbench is per user and outside projects: no project connections,
  storage or pipelines. Move work that needs them to `demo-sandbox`.
- Disk full: the workbench PVC is exhausted; back up and enlarge it
  ([Disk full][tdisk]). A new default PVC size applies to new PVCs only.
- Changing the PVC size restarts the workbench pod (unavailable up to 30 s,
  [Configure PVC size][pvc]); not during a demo.
- The OpenShift AI default storage class can differ from the OpenShift default
  ([Default storage class][sc-default]); check both when a PVC lands on an
  unexpected class. Read [Shared storage (RWX)][rwx] before enabling RWX.
- Do not look for a cluster-wide toleration setting; hardware profiles replaced
  it ([Workbench pod tolerations][tol]).

## Official documentation (OpenShift AI 3.5)

| Topic | Section |
|---|---|
| User basic workbench | [Use][u-basic], [Start][u-start], [Notebooks][u-nb], [Git][u-git], [Packages][u-pkg], [Restart with new settings][u-restart], [Stop][u-stop] |
| Administration | [Manage basic workbenches][basic], [Administration interface][admin] |
| Other users' workbenches | [Start][start], [Access][open], [Stop][stop], [Revoke access][revoke] |
| Idle timeout and tolerations | [Stop idle workbenches][idle], [Workbench pod tolerations][tol] |
| PVC size | [Manage cluster PVC size][pvc-ch], [Configure][pvc], [Restore][pvc-restore] |
| Storage classes | [Chapter][sc-ch], [Persistent storage][persistent], [In OpenShift AI][sc], [Access modes][access], [RWX][rwx], [Settings][sc-settings], [Default][sc-default], [Object storage endpoints][object] |
| Troubleshooting | [Administrator reference][ts], [404][t404], [Does not start][tstart], [Disk full][tdisk] |

## Related skills

`rhoai-project-workflows`, `rhoai-data-science-ide-workflows`,
`rhoai-users-groups-access`, `rhoai-hardware-profiles`,
`rhoai-dashboard-customization`, `rhoai-s3-object-storage-data`,
`odf-storage-classes`, `odf-object-bucket-claims`, `ocp-storage`, `rhoai-troubleshoot`.

[basic]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#managing-basic-workbenches_notebook-mgmt
[admin]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#accessing-the-administration-interface-for-basic-workbenches_notebook-mgmt
[start]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#starting-basic-workbenches-owned-by-other-users_notebook-mgmt
[open]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#accessing-basic-workbenches-owned-by-other-users_notebook-mgmt
[stop]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#stopping-basic-workbenches-owned-by-other-users_notebook-mgmt
[revoke]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#revoking-user-access-to-basic-workbenches_managing-rhoai
[idle]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#stopping-idle-workbenches_notebook-mgmt
[tol]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#workbench-pod-tolerations-hardware-profiles_notebook-mgmt
[ts]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#troubleshooting-common-problems-in-workbenches-for-administrators_notebook-mgmt
[t404]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#a_user_receives_a_404_page_not_found_error_when_logging_in_to_jupyter
[tstart]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#a_users_workbench_does_not_start
[tdisk]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#the_user_receives_a_database_or_disk_is_full_error_or_a_no_space_left_on_device_error_when_they_run_notebook_cells
[u-basic]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_connected_applications/index#using-basic-workbenches_connected-apps
[u-start]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_connected_applications/index#starting-a-basic-workbench_connected-apps
[u-nb]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_connected_applications/index#creating-and-importing-jupyter-notebooks_connected-apps
[u-git]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_connected_applications/index#collaborating-on-jupyter-notebooks-by-using-git_connected-apps
[u-pkg]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_connected_applications/index#managing-python-packages_connected-apps
[u-restart]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_connected_applications/index#updating-workbench-settings-by-restarting-your-workbench_connected-apps
[u-stop]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_with_connected_applications/index#stopping-basic-workbenches_connected-apps
[pvc-ch]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#managing-cluster-pvc-size
[pvc]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#configuring-the-default-pvc-size-for-your-cluster_resource-mgmt
[pvc-restore]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#restoring-the-default-pvc-size-for-your-cluster_resource-mgmt
[sc-ch]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#managing-storage-classes
[persistent]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#about-persistent-storage_resource-mgmt
[sc]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#storage_classes_in_openshift_ai
[access]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#access_modes
[rwx]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#using_shared_storage_rwx
[sc-settings]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#configuring-storage-class-settings_resource-mgmt
[sc-default]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#configuring-the-default-storage-class-for-your-cluster_resource-mgmt
[object]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#overview-of-object-storage-endpoints_resource-mgmt
