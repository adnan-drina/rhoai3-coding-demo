---
name: rhdh-authentication
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: rhdh
  skill-group: "Developer Hub"
description: >
  Use when changing who can sign in to Developer Hub and what they may do:
  the OIDC provider on the Keycloak platform realm, the rhdh client and
  session secrets, User entities in catalog/all.yaml, the rbac-policies.csv
  roles and pluginsWithPermission, adding a persona, or a failing sign-in.
---

# Developer Hub sign-in and RBAC

Repo decisions and pitfalls for authentication and authorization of the portal in the `070-rhdh` component. For people: `gitops/stages/070-advanced-app-platform/070-rhdh/README.md` (How: Authentication, Authorization, Credentials) and `gitops/stages/070-advanced-app-platform/070-identity/README.md`. Paths in the tables are relative to `gitops/stages/070-advanced-app-platform/`.

## When to use

- A change touches the `auth`, `signInPage` or `permission` blocks of `app-config-rhdh`, the policy file `070-rhdh/rhdh-instance/rbac-policy.yaml`, the `User` entities in `070-rhdh/catalog/all.yaml`, or the client part of `070-rhdh/jobs/configure-rhdh.yaml`.
- Sign-in fails or loops, or a signed-in user has no catalog identity.
- A persona is added, or sees or can do more or less than expected.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| Sign-in is OIDC against the Keycloak `platform` realm with client `rhdh`; the sign-in page offers only that provider | `070-rhdh/rhdh-instance/app-config-configmap.yaml` (`auth.providers.oidc`, `signInPage`) | [Enable authentication with RHBK][rhbk] |
| Guest login is off (`auth.environment: production`) | same file | [Disable the Guest login][guest] |
| The resolver matches the Keycloak username to the name of a `User` entity; it is a documented alternative to the default resolver | same file (`signIn.resolvers`) | [Enable authentication with RHBK][rhbk] |
| Users are static `User` entities in Git, not imported from Keycloak: a recorded deviation | `070-rhdh/catalog/all.yaml` | [User provisioning][prov], [Import users and groups from RHBK][import] |
| The `platform` realm brokers to the base `sso` realm, so users sign in with their OpenShift account | `070-identity/README.md` (How, steps 3 and 4) | [Authentication][authn] |
| The backend starts only after the realm's discovery document answers: init container `wait-for-sso` | `070-rhdh/rhdh-instance/backstage.yaml` (`spec.deployment.patch`) | none |
| Hook `job-configure-rhdh` uses the scoped client `stage070-rhdh-provisioner` to create or update client `rhdh`, keeps an existing client secret and session secret, and writes them to `rhdh-secrets` | `070-rhdh/jobs/configure-rhdh.yaml`, `070-identity/README.md` (How, step 5) | [Share a secret with RHBK][share] |
| RBAC is on; the policy administrators are named in app-config | `070-rhdh/rhdh-instance/app-config-configmap.yaml` (`permission.rbac.admin.users`) | [Enable RBAC][enable] |
| Policies come only from a CSV file in Git, mounted from ConfigMap `rhdh-rbac-policies`; no Web UI or REST edits | `070-rhdh/rhdh-instance/rbac-policy.yaml`, `070-rhdh/rhdh-instance/backstage.yaml` (`extraFiles`) | [Policy source][source], [External files with the Operator][files-op] |
| One role, `role:default/developer`, for `ai-developer`: read and use rights, plus explicit denies on catalog location create and on entity create and delete, so only the platform catalog adds entities and templates | `070-rhdh/rhdh-instance/rbac-policy.yaml` | [Catalog][perm-catalog], [Scaffolder][perm-scaffolder], [Kubernetes][perm-k8s], [Argo CD][perm-argocd] permissions |
| The plugins whose permissions the CSV governs are listed in `pluginsWithPermission` | `070-rhdh/rhdh-instance/app-config-configmap.yaml` (`permission.rbac`) | [Enable RBAC][enable] |

## Procedure

1. Sign-in settings: edit the `auth` block of `070-rhdh/rhdh-instance/app-config-configmap.yaml`. Never put the client secret or the session secret in Git: the hook keeps existing values and generates only missing or placeholder ones. `stages/070-advanced-app-platform/credentials/rotate.sh` rotates the GitLab publisher token and the Argo CD reader token, not these two.
2. A new persona needs all of: a sign-in identity that the `platform` realm accepts (`070-identity`, see its README); a `User` entity in `070-rhdh/catalog/all.yaml` whose name is the Keycloak username; a `g` row in the policy file, or an entry in the administrators list. A workspace and a GitLab persona are separate: the component README (How: Authentication) says what a user without them cannot do.
3. A new permission: grant only what a persona needs. A plugin with its own permissions needs its ID in `pluginsWithPermission` and rows from the [permission reference][perms].
4. Validate statically, then deploy and validate (the cluster guard in the root `AGENTS.md` applies):

   ```bash
   ./stages/070-advanced-app-platform/validate.sh --static
   ./stages/070-advanced-app-platform/deploy.sh
   ./stages/070-advanced-app-platform/validate.sh
   oc get configmap rhdh-rbac-policies -n rhdh -o jsonpath='{.data.rbac-policies\.csv}'
   oc logs deployment/backstage-developer-hub -n rhdh -c backstage-backend --tail=200 | grep -i 'auth\|OPError'
   ```

Done when `validate.sh` reports "Developer Hub sign-in redirects to the platform realm" and its "Scoped client stage070-rhdh-provisioner" checks, and the persona sees what the policy grants.

## Pitfalls

- After a cluster suspend and resume the backend can keep stale connections and fail every sign-in with 504 while Keycloak is healthy. Restart the Deployment; do not rotate secrets or re-run the hook: `docs/TROUBLESHOOTING.md#red-hat-developer-hub-oidc-sign-in-fails-with-504-gateway-timeout`. The diagnosis commands of that entry still name the retired MTA Keycloak route and `mta` realm: check the `keycloak` Route in namespace `keycloak` and the `platform` realm instead.
- Sign-in returns 500 after a restart when the backend started before Keycloak answered, because the OIDC provider keeps a failed discovery read. `wait-for-sso` prevents it; recovery: `docs/TROUBLESHOOTING.md#developer-hub-sign-in-returns-500-after-a-cluster-restart`.
- A user who signs in without a matching `User` entity fails with "unable to resolve user identity" ([Login failed errors][loginfail]). Add the entity to `catalog/all.yaml`; do not work around it with another resolver.
- Listing a plugin in `pluginsWithPermission` puts its permissions under the CSV. Read its reference ([Tekton][perm-tekton], [Topology][perm-topology]) and add the rows first, or its views can disappear for `ai-developer`.
- The policy administrators need no CSV role. A role created in the Web UI is not in Git: change the policy file instead.
- `ai-developer` cannot register or delete catalog entities. That is intended: projects enter through templates (`rhdh-develop`).
- `job-configure-rhdh` must never be able to read the Keycloak master admin Secret. `stages/070-advanced-app-platform/validate.sh` proves it with the check "No master-realm Secret for job-configure-rhdh".
- Git sets no `permission.rbac.policyFileReload`, the key that [External files with the Operator][files-op] shows. Whether a CSV-only change reaches a running backend is not verified here: after a policy change, confirm that the new rows work and restart the pod if they do not.

## Official documentation

| Topic | Section |
|---|---|
| Authentication | [Authentication][authn], [User provisioning][prov], [Disable the Guest login][guest] |
| Keycloak | [Share a secret with RHBK][share], [Import users and groups from RHBK][import], [Enable authentication with RHBK][rhbk] |
| Sign-in failures | [Login failed errors][loginfail] |
| RBAC | [Enable RBAC][enable], [Policy source][source], [External files with the Operator][files-op] |
| Permission reference | [Reference][perms], [Catalog][perm-catalog], [Scaffolder][perm-scaffolder], [Kubernetes][perm-k8s], [Topology][perm-topology], [Tekton][perm-tekton], [Argo CD][perm-argocd] |

## Related skills

`rhdh-configure` (the CR, the Secret and the hook), `rhdh-develop` (catalog entities and templates), `rhdh-dynamic-plugins-configure` (the plugins the policy governs), `ocp-authentication-identity-providers` (Keycloak and OpenShift OAuth).

[authn]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/authentication_in_red_hat_developer_hub/index#authentication
[prov]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/authentication_in_red_hat_developer_hub/index#user-provisioning
[guest]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/authentication_in_red_hat_developer_hub/index#disable-the-guest-login_enable-or-disable-authentication-with-the-guest-user
[share]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/authentication_in_red_hat_developer_hub/index#share-a-secret-with-rhbk_share-a-secret-with-your-identity-provider
[import]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/authentication_in_red_hat_developer_hub/index#import-users-and-groups-from-rhbk_import-users-and-groups-from-your-identity-provider
[rhbk]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/authentication_in_red_hat_developer_hub/index#enable-authentication-with-rhbk_enable-authentication-with-your-identity-provider
[loginfail]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/authentication_in_red_hat_developer_hub/index#troubleshoot-login-failed-errors_troubleshoot-authentication-issues
[enable]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/authorization_in_red_hat_developer_hub/index#enable-and-give-access-to-the-role-based-access-control-rbac-feature_authorization-in-rhdh
[source]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/authorization_in_red_hat_developer_hub/index#determine-permission-policy-and-role-configuration-source_authorization-in-rhdh
[files-op]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/authorization_in_red_hat_developer_hub/index#define-authorizations-in-external-files-by-using-the-operator_manage-authorizations-by-using-external-files
[perms]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/authorization_in_red_hat_developer_hub/index#permission-policies-reference_authorization-in-rhdh
[perm-catalog]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/authorization_in_red_hat_developer_hub/index#catalog-permissions_permission-policies-reference
[perm-scaffolder]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/authorization_in_red_hat_developer_hub/index#scaffolder-permissions_permission-policies-reference
[perm-k8s]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/authorization_in_red_hat_developer_hub/index#kubernetes-permissions_permission-policies-reference
[perm-topology]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/authorization_in_red_hat_developer_hub/index#topology-permissions_permission-policies-reference
[perm-tekton]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/authorization_in_red_hat_developer_hub/index#tekton-permissions_permission-policies-reference
[perm-argocd]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/authorization_in_red_hat_developer_hub/index#argocd-permissions_permission-policies-reference
