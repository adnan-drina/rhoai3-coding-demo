# OpenShell identity (`060-openshell-identity`)

This Application seeds the `openshell` realm in the existing Red Hat build of Keycloak instance. The realm is the OIDC
issuer that the OpenShell gateway and dashboard (`060-openshell-runtime`) trust for every call. It defines the two
OpenShell roles and a first-login flow that refuses any OpenShift identity that was not enrolled in advance. Clients, the
OpenShift identity broker and the enrolled personas are added afterwards by `stages/060-agent-runtime-and-agentops/deploy.sh`.

| | |
|---|---|
| Argo CD Application | `060-openshell-identity` ([manifest](../../../applications/060-openshell-identity.yaml)) |
| Deployed by | [`stages/060-agent-runtime-and-agentops/deploy.sh`](../../../../stages/060-agent-runtime-and-agentops/deploy.sh) (own deploy script, `demo.rhoai.io/deploy-script`); a full run then deploys `060-openshell-runtime` |
| Validated by | No dedicated validator. `deploy.sh` waits for the import condition `Done`, and its identity setup step asserts the realm, clients, broker and personas. [`validate.sh`](../../../../stages/060-agent-runtime-and-agentops/validate.sh) reports the whole stage as pending (exit 2). |
| Sync | Manual (documented exception in `gitops/AGENTS.md`). The script sets `targetRevision` to the selected ref (the branch `GIT_REPO_BRANCH`, or the `--revision` ref) and starts a hook-strategy sync through `scripts/stage-apps.sh`. Annotation `compare-options: ServerSideDiff=true`. Sync options `CreateNamespace=true`, `SkipDryRunOnMissingResource=true`, `RespectIgnoreDifferences=true` (and a `ServerSideDiff=true` entry, which Argo CD ignores as a sync option). |
| Depends on | The `keycloak` Keycloak CR in namespace `keycloak` and its re-encrypt Route `keycloak` (not in this repository's Git; no Argo CD tracking). The Red Hat build of Keycloak operator 26.4. OpenShift Users `ai-admin` and `ai-developer` (cluster identity provider; Stage 010 adds them to the RHOAI groups). |
| Used by | `060-openshell-runtime`: `deploy.sh` passes the issuer `https://<keycloak-host>/realms/openshell`, the client IDs and the dashboard client secret to the OpenShell installer. People sign in to the dashboard through `openshell-dashboard-ai-agents` and to the CLI through `openshell-cli-ai-agents`; `deploy.sh` manages workspaces through `openshell-bootstrap`. |

## Why

The RHOAI 3.6 OpenShell gateway and dashboard authenticate callers with OIDC and map the realm roles claim to an
administrator and a user role [4], [7]. This repository needs an issuer that:

- issues tokens only to known OpenShift users (`ai-admin`, `ai-developer`), never to any user who can log in to OpenShift;
- carries a realm roles claim (`realm_access.roles`) with `openshell-admin` or `openshell-user` [7];
- is separate from the platform realm used by Stage 070, so OpenShell roles cannot leak into other applications.

A dedicated realm in the existing Keycloak instance meets this. Keycloak brokers the OpenShift login through its
OpenShift 4 identity provider [2], so users authenticate with their OpenShift credentials and no password is stored
in Keycloak. The realm is seeded with a `KeycloakRealmImport` CR, the operator's declarative realm import [1]. OpenShell
is a Technology Preview feature in OpenShift AI 3.6 [3].

## What

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| KeycloakRealmImport | `openshell-realm` | `keycloak` | Wave 1, `Prune=false`. Creates realm `openshell` (display name "Agent Runtime") with `sslRequired: all`, registration, password reset, email login and username edit disabled; realm roles `openshell-admin` and `openshell-user`; top-level flow `openshell-prelinked-only` whose only step is `deny-access-authenticator`; realm attribute `openshell-managed: rhoai3-coding-demo` (ownership marker checked by the helpers). |

Objects deliberately not in Git, created by [`stages/060-agent-runtime-and-agentops/deploy.sh`](../../../../stages/060-agent-runtime-and-agentops/deploy.sh) after the import:

| Object | Where | Owner and purpose |
|---|---|---|
| Secret `openshell-auth` | `keycloak` | Generated broker, bootstrap and dashboard client secrets (random, never printed). Annotated with the realm import UID. |
| OAuthClient `openshell-broker` | cluster | OpenShift OAuth client for the Keycloak broker: `grantMethod: prompt`, scope restricted to `user:info`, one redirect URI. |
| Identity provider `openshift-v4` | realm `openshell` | Keycloak OpenShift 4 broker, `syncMode: IMPORT`, first-login flow `openshell-prelinked-only`, token not stored. |
| Client `openshell-api-ai-agents` | realm `openshell` | The gateway API client: the access-token audience. No client authentication, every flow off [4]. |
| Client `openshell-dashboard-ai-agents` | realm `openshell` | Confidential, standard flow, PKCE S256, root, home and web origin the dashboard URL, redirect `/oauth2/callback`, post-logout `/*` [4]. Audience mapper adds the API client. |
| Client `openshell-cli-ai-agents` | realm `openshell` | Public, standard flow, PKCE S256, loopback redirect `http://127.0.0.1/*`, no device grant [4]. Audience mapper adds the API client. |
| Client `openshell-bootstrap` | realm `openshell` | Confidential service-account client holding `openshell-admin`, with the API audience; `deploy.sh` uses it with the CLI's client-credentials mode [8] to manage workspaces. Not part of the documented procedure. |
| Users `ai-admin`, `ai-developer` | realm `openshell` | Pre-created and pre-linked to the OpenShift User UID; `ai-admin` holds `openshell-admin`, `ai-developer` holds `openshell-user`; email `<name>@example.com` marked verified, which the dashboard requires; no credentials, no groups. |

## How

- **Ordering.** `deploy.sh` checks that the published branch head equals the local revision and that the scoped
  files have no local diff, refuses a foreign or busy Application, runs its identity preflight and `scripts/stage-apps.sh preflight`, applies the
  Application at the selected ref, syncs and waits, waits for `keycloakrealmimport/openshell-realm` condition `Done`,
  then runs its identity setup step and, in a full run, deploys `060-openshell-runtime`.
- **Realms from before RHOAI 3.6.** Because the import is create-only, the setup step adds the role `openshell-admin`
  and the dashboard client secret when an older realm lacks them. The old clients `openshell-cli` and the role
  `openshell-platform-admin` stay unused.
- **Pre-linked enrollment only.** The first-login flow denies every broker login that is not already linked. Keycloak's
  default first-login flow creates a user automatically [2]; replacing it with a deny step means only the two users
  the helper pre-creates and links (by OpenShift User UID, not by username) can sign in.
- **Import is create-only.** The Keycloak operator imports a realm only if it does not exist; it never updates or
  deletes it [1]. Changing `realm-openshell.yaml` therefore has no effect on an existing realm. Configuration after the
  first import is owned by the identity setup step of `stages/060-agent-runtime-and-agentops/deploy.sh`, which is idempotent and refuses to adopt objects without the
  `openshell-managed` marker.
- **The import CR is kept.** The operator guide recommends deleting the CR after import [1]. This repository keeps it
  (`Prune=false`) because the identity setup step uses its UID as the ownership anchor for the generated Secret and
  OAuthClient.
- **Secrets.** Broker, bootstrap and dashboard client secrets are generated in memory and stored only in `keycloak/openshell-auth`
  and the OAuthClient. The helper signs in to the Keycloak admin API with the operator-generated `keycloak-initial-admin` Secret (owner-checked against the Keycloak CR).
  Nothing secret is in Git.
- **Cluster-specific values.** The issuer host and the broker base URL (API server) are read from the live cluster at
  run time; no hostname is committed.

## Validation

`deploy.sh` and its identity setup step are the checks. By hand (read-only):

```bash
oc get keycloakrealmimport openshell-realm -n keycloak -o jsonpath='{.status.conditions}'
oc get applications.argoproj.io 060-openshell-identity -n openshift-gitops -o jsonpath='{.status.sync.status} {.status.health.status}'
```

The first should show `Done=True` and `HasErrors=False`; the second `Synced Healthy`.

## Alignment with official guidance

| Topic | Official guidance (link) | This repository | Status |
|---|---|---|---|
| Realm creation | `KeycloakRealmImport` (`k8s.keycloak.org/v2alpha1`) in the same namespace as the Keycloak CR [1] | Same API, namespace `keycloak`, `keycloakCRName: keycloak` | Aligned |
| Realm updates | Import only creates; changes are not synced back [1] | Post-import configuration by an idempotent API helper | Aligned |
| Import CR lifecycle | Delete the CR after the import [1] | Kept with `Prune=false` as ownership anchor | Deviation (justified: helper ownership checks use its UID) |
| Who may edit realm import CRs | Restrict to namespace admins because placeholders expose environment variables [1] | No placeholders used; CR written only by Argo CD | Aligned |
| OpenShift broker | OpenShift 4 provider: client ID/secret, API base URL, matching OAuthClient and redirect URI [2], [5] | `openshift-v4` provider, OAuthClient `openshell-broker` with one redirect URI, `grantMethod: prompt` | Aligned |
| Automatic user creation | Default first-login flow creates users; can be disabled [2] | Custom flow denies every unlinked identity | Aligned (stricter) |
| Profile at login | The `verify profile` required action asks users to update the user profile while required attributes are missing [6] | Disabled by `deploy.sh`: personas are pre-linked broker identities without names, so the default profile would stop their first login with a form | Aligned (realm has no profile use) |
| OpenShell clients | API, dashboard and CLI clients per gateway namespace, audience mappers [4] | As documented for namespace `ai-agents` | Aligned |
| OpenShell roles | Realm roles `openshell-admin` and `openshell-user` in `realm_access.roles` [7] | As documented | Aligned |
| Dashboard users | Users need an email address marked verified [7] | Personas get `<name>@example.com`, verified (demo values, no mail) | Aligned |
| Automation client | n/a in the Red Hat procedure; upstream CLI supports client credentials [8] | `openshell-bootstrap` with `openshell-admin` | Deviation (justified: non-interactive workspace setup) |
| Support level | OpenShell is Technology Preview in RHOAI 3.6 [3] | Documented as Technology Preview | Aligned |
| Validation | n/a | No component validator; `validate.sh` is pending | Gap (no read-only identity check) |

## References

1. Red Hat build of Keycloak 26.4, Operator Guide, "Automating a realm import". https://docs.redhat.com/en/documentation/red_hat_build_of_keycloak/26.4/html/operator_guide/realm-import-
2. Red Hat build of Keycloak 26.4, Server Administration Guide, "Integrating identity providers" (OpenShift 4 provider; First login flow). https://docs.redhat.com/en/documentation/red_hat_build_of_keycloak/26.4/html/server_administration_guide/identity_broker
3. Red Hat OpenShift AI 3.6, Release notes, "Technology Preview features". https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/whats_new-red_hat_openshift_ai_3_6_release_notes
4. Red Hat OpenShift AI 3.6, "Configure OIDC for OpenShell". https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/install-configure_oidc_for_openshell
5. OpenShift Container Platform 5.0, "Register an additional OAuth client". https://docs.redhat.com/en/documentation/openshift_container_platform/5.0/secure-oauth_register_additional_client
6. Red Hat build of Keycloak 26.4, Server Administration Guide, "Managing users" (required actions; managing user attributes). https://docs.redhat.com/en/documentation/red_hat_build_of_keycloak/26.4/html/server_administration_guide/assembly-managing-users_server_administration_guide#user-profile
7. Red Hat OpenShift AI 3.6, "Configure OpenShell user roles and client scopes in Keycloak". https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/install-configure_openshell_user_roles_and_client_scopes_in_keycloak
8. OpenShell v0.1.3, "Gateway authentication" (client-credentials mode) (upstream). https://github.com/ai-openshell/openshell/blob/e1f3c82caa3ed3b65de22889ae7ef32a774878ef/docs/how-it-works/gateways/authentication.mdx
