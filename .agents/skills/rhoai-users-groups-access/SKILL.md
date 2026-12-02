---
name: rhoai-users-groups-access
metadata:
  author: rhoai3-coding-demo
  version: 4.0.0
  product: rhoai
  skill-group: "RHOAI Platform"
description: >
  Use when changing who can use OpenShift AI in this demo: the Auth resource
  in 010-rhoai-platform/auth.yaml, the rhoai-developers Group and the
  demo-sandbox RoleBindings in 010-access, persona accounts and group
  membership set by the Stage 010 deploy.sh, or removing a user and their
  resources.
---

# OpenShift AI users, groups and access

Product procedure: the linked official sections. Component records:
`gitops/stages/010-openshift-ai-platform-foundation/010-access/README.md` and the
"Auth" part of `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/README.md`.

## When to use

- A change touches `010-rhoai-platform/auth.yaml`, the `010-access/` folder or
  `gitops/applications/010-access.yaml`.
- A persona cannot sign in, cannot open the dashboard or cannot work in
  `demo-sandbox`.
- A user must lose access, or their resources must be removed.
- A request says "select the groups in Settings > User management" or
  proposes `system:authenticated`.

## Repo decisions

Paths that do not start with `gitops/` or `stages/` are relative to
`gitops/stages/010-openshift-ai-platform-foundation/`.

| Decision | Where in Git | Official section |
|---|---|---|
| Explicit groups replace the default access for every authenticated user. They are `adminGroups` and `allowedGroups` of the `Auth` resource; the dashboard `groupsConfig` is no longer used | `010-rhoai-platform/auth.yaml` | [Select admin and user groups][select], [Dashboard configuration options][dash-options] |
| Groups are not selected in the dashboard. Settings > User management shows `Auth`, which Application `010-rhoai-platform` owns with self-heal and without an `ignoreDifferences` entry, so an edit on that screen is drift that Git reverts | `gitops/applications/010-rhoai-platform.yaml` | [Select admin and user groups (Managing resources)][select-mr] |
| A group must exist before it is listed. `rhods-admins` comes from the operator, `rhoai-developers` from Git. Argo CD ignores the `users` of that Group | `010-access/group-rhoai-developers.yaml`, `gitops/applications/010-access.yaml` | [Select admin and user groups][select] |
| Accounts and membership are runtime data. `deploy.sh` creates a missing persona account in the environment's Keycloak realm, never changes an existing one, and adds `RHOAI_ADMIN_USER` and `RHOAI_DEVELOPER_USER` to their groups. Names and passwords come from the local `.env` | `stages/010-openshift-ai-platform-foundation/deploy.sh`, `env.example` | [Add users to user groups][add-users] |
| Project roles in `demo-sandbox`: the admin group gets `admin`, the developer group gets `edit` | `010-access/rolebinding-admins-admin.yaml`, `010-access/rolebinding-developer-edit.yaml` | [Platform user types][user-types] |
| Only the admin group may read the platform traces | `010-observability-operators/trace-roles/` | see `rhoai-observability` |
| Login stays on the OpenShift OAuth server, with the environment's Keycloak as its provider. GitOps does not own the provider; `validate.sh` checks that it is ready and in use | `stages/010-openshift-ai-platform-foundation/README.md` ("Deploy And Validate") | see `ocp-authentication-identity-providers` |
| Persona checks use real sessions. A task script refreshes them | `stages/010-openshift-ai-platform-foundation/personas/login.sh` | n/a |

## Procedure

1. Change the group lists in `auth.yaml` only. A new group gets a manifest
   under `010-access/`, or comes from the identity provider, before it is
   listed.
2. Deploy, which also sets the membership, then validate:
   `stages/010-openshift-ai-platform-foundation/deploy.sh`,
   `stages/010-openshift-ai-platform-foundation/validate.sh`. `validate.sh`
   checks the membership, the `demo-sandbox` label and admin binding and the
   login provider. With `RHOAI_ADMIN_KUBECONFIG` and
   `RHOAI_DEVELOPER_KUBECONFIG` it also runs `oc auth can-i` as each persona.
3. A missing or expired persona session is a warning, not a failure. Refresh
   it with `stages/010-openshift-ai-platform-foundation/personas/login.sh`
   (`stages/010-openshift-ai-platform-foundation/personas/README.md`).
4. Read-only checks, after the OpenShift safety guard in `AGENTS.md`:

   ```bash
   oc get auth auth -o jsonpath='{.spec.adminGroups} {.spec.allowedGroups}{"\n"}'
   oc get group rhods-admins rhoai-developers
   oc get rolebinding -n demo-sandbox rhoai-developers-edit rhods-admins-admin
   ```

5. Removing a user follows the official order ([Remove user access][remove]):
   stop their workbench, revoke access, back up storage, then clean up.
   Deleting a PVC, a ConfigMap or a project is destructive: ask first.

## Pitfalls

- `system:authenticated` in `allowedGroups` opens the dashboard to every
  logged-in user. The persona separation depends on leaving it out.
- Removing the `/users` pointer from `ignoreDifferences` of `010-access` lets
  Argo CD wipe the membership of `rhoai-developers`.
- The dashboard admin role does not give access to a project namespace. That
  is why `demo-sandbox` has its own `admin` binding. This is a repo
  observation, recorded in the comment of `010-access/rolebinding-admins-admin.yaml`.
- A permission change applies only after the user has logged out of all
  sessions ([Platform user types][user-types]).
- A persona that never completed a first login through the provider has no
  OpenShift `User` yet. `deploy.sh` warns and still adds the name to the group.

## Official documentation

| Topic | Section |
|---|---|
| User types and roles | [Set up user access and identity][overview], [Platform user types][user-types], [Custom roles][custom-roles] |
| View and add users | [View users][view-users], [Add users to user groups][add-users] |
| Select groups | [Select admin and user groups][select], [the same screen in Managing resources][select-mr] |
| Remove access and clean up | [Remove user access][remove], [Stop workbenches of other users][stop-wb], [Revoke workbench access][revoke], [Back up storage][backup], [Clean up after deleting users][cleanup] |
| `Auth` resource and `groupsConfig` | [Dashboard configuration options][dash-options] |

## Related skills

`rhoai-dsci-dsc-configuration`, `rhoai-observability`,
`rhoai-project-workflows`, `ocp-authentication-identity-providers`.

[overview]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#overview-of-user-types-and-permissions_managing-rhoai
[user-types]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#platform_user_types
[custom-roles]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#custom_roles_for_project_resources
[view-users]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#viewing-data-science-users_managing-rhoai
[add-users]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#adding-users-to-user-groups_managing-rhoai
[select]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#selecting-admin-and-user-groups_managing-rhoai
[select-mr]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#selecting-admin-and-user-groups_resource-mgmt
[remove]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#about-deleting-users-and-resources_managing-rhoai
[stop-wb]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#stopping-basic-workbenches-owned-by-other-users_managing-rhoai
[revoke]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#revoking-user-access-to-basic-workbenches_managing-rhoai
[backup]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#backing-up-storage-data_managing-rhoai
[cleanup]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#cleaning-up-after-deleting-users_managing-rhoai
[dash-options]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#ref-dashboard-configuration-options_dashboard
