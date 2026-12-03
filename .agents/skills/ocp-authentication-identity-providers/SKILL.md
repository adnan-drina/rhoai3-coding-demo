---
name: ocp-authentication-identity-providers
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: ocp
  skill-group: "OpenShift Platform"
description: >
  Use when changing who can log in or what a persona or ServiceAccount may do:
  the rhbk identity provider check, persona accounts and groups in the Stage
  010 deploy, persona kubeconfigs, the Stage 060 and 070 Keycloak realms,
  demo-sandbox RoleBindings, SCC grants or pod security labels.
---

# Authentication, identity providers and access grants

Repo decisions for login, personas, role bindings, SCC grants and pod security labels.
Component records:
`gitops/stages/010-openshift-ai-platform-foundation/010-access/README.md`,
`gitops/stages/070-advanced-app-platform/070-identity/README.md` and
`gitops/stages/060-agent-runtime-and-agentops/060-openshell-identity/README.md`.
Rollback and recovery of the shared SSO are in `docs/OPERATIONS.md` ("Shared
base-platform SSO").

## When to use

- A persona cannot log in, is missing from a group, or a persona check of the Stage
  010 `validate.sh` warns or fails.
- A change touches an `OAuthClient`, a Keycloak realm import or the persona steps of
  the Stage 010 `deploy.sh`.
- A change adds a Role, a binding, an SCC grant or a pod security label; a pod is
  refused by SCC admission; a persona gets `forbidden`.

## Repo decisions

| Decision | Path in Git | Official section |
|---|---|---|
| The cluster identity provider is provisioned, not owned by Git: one OpenID provider `rhbk` on the environment Keycloak, realm `sso`. The repo checks `OAuth/cluster` and never edits it | `stages/010-openshift-ai-platform-foundation/validate.sh` | [Configuring an OpenID Connect identity provider][oidc] |
| Personas are named in `.env`. The Stage 010 deploy creates a missing persona account in realm `sso` with the `.env` password and never changes an existing account | `stages/010-openshift-ai-platform-foundation/deploy.sh` (`ensure_persona_account`), `env.example` | [Understanding identity provider configuration][idp-about] |
| Group membership is runtime data: the same deploy adds the personas to `rhods-admins` and `rhoai-developers`, and the Application ignores `/users` of `rhoai-developers` | `gitops/applications/010-access.yaml` | [Using RBAC][rbac] |
| Project access is by group and on `demo-sandbox` only: `rhoai-developers` get `edit`, `rhods-admins` get `admin`. The dashboard admin role alone gives no project access | `gitops/stages/010-openshift-ai-platform-foundation/010-access/rolebinding-developer-edit.yaml`, `gitops/stages/010-openshift-ai-platform-foundation/010-access/rolebinding-admins-admin.yaml` | [Using RBAC][rbac] |
| Persona acceptance uses real browser logins in separate kubeconfigs, never impersonation | `stages/010-openshift-ai-platform-foundation/personas/login.sh`, `stages/010-openshift-ai-platform-foundation/personas/README.md` | [Managing OAuth access tokens][tokens] |
| The Stage 070 application realm `platform` brokers to realm `sso` through the hook-managed provider `base-sso`. OpenShift, OpenShift AI, Dev Spaces and Argo CD keep the native OpenShift login | `gitops/stages/070-advanced-app-platform/070-identity/` | [Keycloak identity brokering][kc-broker] |
| OAuthClient `platform-keycloak` holds placeholders and is kept for rollback of the disabled `openshift` provider. No code writes its secret; the component README names this gap | `gitops/stages/070-advanced-app-platform/070-identity/rhbk-instance/oauthclient.yaml` | [Configuring OAuth clients][oauth-clients] |
| The Stage 060 realm `openshell` brokers the OpenShift login and refuses an identity that was not linked in advance. The stage deploy adds the broker, the clients, the personas and OAuthClient `openshell-broker` after the realm import | `gitops/stages/060-agent-runtime-and-agentops/060-openshell-identity/realm-openshell.yaml`, `stages/060-agent-runtime-and-agentops/deploy.sh` | [Keycloak identity brokering][kc-broker] |
| No custom SCC object. An SCC is granted by name with the `use` verb through a Role or ClusterRole; each grant is explained in its component README | `git grep -n -i -e securitycontextconstraints -e system:openshift:scc -- gitops` | [Role-based access to SCCs][scc-rbac], [Default SCCs][default-sccs] |
| Pod security labels are `audit` and `warn` only; no namespace in Git sets `enforce` | `git grep -n pod-security.kubernetes.io -- gitops` | [Pod security admission][psa] |

## Procedure

1. Never commit a provider secret, a client secret or a password. Hooks and the stage
   deploy scripts write them.
2. Write a new grant as a namespaced Role and RoleBinding. Grant an SCC by name with
   `use`; do not add a subject to an SCC.
3. Record an `anyuid` or `cluster-admin` grant as a deviation in the component README.
4. Assign groups, refresh the persona sessions and validate (OpenShift Safety Guard of
   root `AGENTS.md` first):

   ```bash
   ./stages/010-openshift-ai-platform-foundation/deploy.sh
   stages/010-openshift-ai-platform-foundation/personas/login.sh
   ./stages/010-openshift-ai-platform-foundation/validate.sh
   ```

   The validation checks Keycloak, provider `rhbk`, the group bindings and
   memberships, and each persona session with a real permission on `demo-sandbox`.
5. Check one permission with the persona kubeconfig:
   `oc --kubeconfig "$RHOAI_DEVELOPER_KUBECONFIG" auth can-i <verb> <resource> -n <ns>`.

## Pitfalls

- A persona without a first provider login has no `User` object and an unproven membership: `gitops/stages/010-openshift-ai-platform-foundation/010-access/README.md` ("How", "First login").
- A missing or expired persona session is a warning; a wrong user or a wrong cluster
  is a failure. Refresh with `personas/login.sh`.
- `oc auth can-i` can mis-map a virtual resource. A SubjectAccessReview checks the
  exact attributes; the Stage 010 validation does this for the trace tenants.
- Impersonation (`--as`) is a review aid, not acceptance evidence.
- A username or email match never links an application account to an OpenShift
  identity. The Stage 070 identity hook compares the subject.
- Realm imports are create-only, and reverting a realm or hook change in Git does not
  undo Keycloak database state. Use the rollback steps in `docs/OPERATIONS.md`.
- Passing SCC admission does not prove that a user namespace works: buildah can still
  fail. See `docs/TROUBLESHOOTING.md#buildah-inside-native-openshift-user-namespaces`.
  Do not answer with `SYS_ADMIN` or a privileged SCC.
- Known symptoms:
  `docs/TROUBLESHOOTING.md#stage-070-shared-sso-refuses-a-user-or-sonarqube-login`,
  `docs/TROUBLESHOOTING.md#mta-openshift-login-does-not-appear`.

## Official documentation

| Topic | Section |
|---|---|
| Login | [Identity provider configuration][idp-about], [OpenID Connect][oidc], [OAuth clients][oauth-clients], [Access tokens][tokens] |
| Grants | [Using RBAC][rbac], [Role-based access to SCCs][scc-rbac], [Default SCCs][default-sccs], [Pod security admission][psa] |
| Keycloak | [Identity brokering][kc-broker] |

## Related skills

- `rhoai-users-groups-access`: OpenShift AI admin and user groups.
- `ocp-gitops-operator`: the Argo CD role each OpenShift group gets.
- `rhdh-authentication`: Developer Hub sign-in and permissions.
- `ocp-devspaces-admin`: the `container-build` SCC that Dev Spaces injects.
- `ocp-pipelines-cicd`: the `nested-container` grant of the build Task.
- `ocp-image-registry-and-mirroring`: pull Roles per ImageStream.

[tokens]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/authentication_and_authorization/index#managing-oauth-access-tokens
[oauth-clients]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/authentication_and_authorization/index#configuring-oauth-clients
[idp-about]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/authentication_and_authorization/index#understanding-identity-provider
[oidc]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/authentication_and_authorization/index#configuring-oidc-identity-provider
[rbac]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/authentication_and_authorization/index#using-rbac
[default-sccs]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/authentication_and_authorization/index#default-sccs_configuring-internal-oauth
[scc-rbac]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/authentication_and_authorization/index#role-based-access-to-ssc_configuring-internal-oauth
[psa]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/authentication_and_authorization/index#understanding-and-managing-pod-security-admission
[kc-broker]: https://docs.redhat.com/en/documentation/red_hat_build_of_keycloak/26.4/html-single/server_administration_guide/index#identity_broker
