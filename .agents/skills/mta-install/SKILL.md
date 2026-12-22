---
name: mta-install
metadata:
  author: rhoai3-coding-demo
  version: 5.0.0
  product: mta
  skill-group: "Application Modernization"
description: >
  Use when changing or debugging the MTA install in component 070-mta: the
  mta-operator Subscription and its channel, a z-stream or minor update,
  the Tackle CR auth and storage fields, the platform-sso hook, or the
  agentic-controller memory VPA.
---

# MTA install

The component is `gitops/stages/070-advanced-app-platform/070-mta/` (Application `070-mta`). Its `README.md` lists every object and explains the design for people. Short paths below are relative to that folder.

## When to use

- A change to `mta-operator/`, `mta-instance/`, `jobs/configure-mta-platform-sso.yaml` or `controller-sizing/`.
- `070-mta` does not sync, the `Tackle` instance is not ready, or the MTA login does not redirect to the platform realm.
- An MTA z-stream that installed, or a move to another minor.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| The operator has its own namespace on `stable-v8.3`, held at `mta-operator.v8.3.4` with Manual approval: 8.3.5 (ansible-core 2.20) leaves the AI components' templates unrendered. The `approve-installplan` Sync hook approves only the allowlisted CSV; a move is a Git change to `startingCSV` and the allowlist | `mta-operator/subscription.yaml` (`spec.startingCSV`, `spec.installPlanApproval`), `mta-operator/approve-installplan.yaml` (`ALLOWED_CSVS`) | [Install the MTA Operator][op]; the guide gives no channel or approval guidance |
| The validator accepts any installed `mta-operator.v8.3.*` CSV that has `Succeeded`; a minor changes the channel and that row together | `stages/070-advanced-app-platform/validate.sh` (row `openshift-mta mta-operator`) | — |
| Hub authentication is on and the platform identity provider is primary | `mta-instance/tackle.yaml` (`feature_auth_required`, `idp_primary`) | [Create an instance][inst], [Authentication fields][authfields] |
| All Hub volumes are RWO on the default StorageClass. The repo leaves `rwo_storage_class` unset, and `deploy.sh` stops unless exactly one default class exists | `mta-instance/tackle.yaml` (`rwx_supported`), `stages/070-advanced-app-platform/deploy.sh` | [Persistent volume requirements][pv], [Custom resource settings][crs] |
| A Sync hook wires platform SSO: the realm roles, client `mta-hub`, the `+role.<name>` client scopes, the client Secret and the `IdentityProvider`. It restarts the Hub when something changed and patches the `ConsoleLink` | `jobs/configure-mta-platform-sso.yaml` | [IdP client secret][idpsecret], [IdentityProvider CR][idpcr], [URI templating][uri], [Roles and personas][roles] |
| The memory of `agentic-controller` is set by a VerticalPodAutoscaler on that one Deployment, not by a Tackle field or a Deployment patch | `controller-sizing/agentic-memory.yaml` | `docs/OPERATIONS.md#mta-native-agents-and-controller-memory-sizing` |
| The operator, the Stage 070 workspace image and the Stage 140 workspace image pin MTA separately. Each pin is qualified on its own | `mta-operator/subscription.yaml`, `stages/070-advanced-app-platform/workspace-image/artifacts.lock.json`, `stages/140-mta-assisted-migration/workspace-image/artifacts.lock.json` | [Release notes][rn] |
| The AI fields of the Tackle CR, the `konveyor.io` Gateway and the MaaS key belong to the skill `mta-lightspeed` | `mta-instance/tackle.yaml`, `jobs/configure-ai.yaml` | — |

## Procedure

1. A z-stream installs by itself: read the [release notes][rn] and the errata of the installed CSV. For a minor, change the channel in `mta-operator/subscription.yaml` and the CSV prefix of the validator row in one commit, and the version text in the component `README.md`.
2. Deploy and validate:

   ```bash
   ./stages/070-advanced-app-platform/deploy.sh
   ./stages/070-advanced-app-platform/validate.sh            # operator rows, then the MTA steps
   ./stages/070-advanced-app-platform/validate.sh --static   # no cluster: render, disjoint components, script syntax
   ```

3. Read back, read-only:

   ```bash
   oc get subscription mta-operator -n openshift-mta -o jsonpath='{.status.installedCSV}{"\n"}'
   oc get tackle,identityprovider -n openshift-mta
   oc get deployment,vpa,pvc -n openshift-mta
   ```

## Pitfalls

- The Tackle schema preserves unknown fields: a dry run accepts a misspelled or guessed parameter, and so does a sync. Confirm a new field in [Custom resource settings][crs] and read the operand back after the sync.
- The operator fixes the memory of `agentic-controller` in its Deployment. Removing the VPA brings the OOMKill back when the pod is next created. The Deployment still shows the operator's value because the VPA acts on pods: `docs/TROUBLESHOOTING.md#mta-83-solution-server-crashes-or-its-agentic-controller-oomkills`.
- No OpenShift login on the Hub: the hook is `job-configure-mta-platform-sso` in this component and the object to check is the `IdentityProvider` (`docs/TROUBLESHOOTING.md#mta-openshift-login-does-not-appear`; that runbook's names and commands were corrected from Git and not re-verified on a cluster).
- The release notes at the linked version describe 8.3.0 only. For a fix in a later z-stream, read the errata of that CSV.

## Official documentation

| Topic | Section |
|---|---|
| Operator, instance, CR settings | [Install the MTA Operator][op], [Create an instance][inst], [Custom resource settings][crs] |
| Storage | [Persistent volume requirements][pv] |
| Hub OIDC and the external identity provider | [Authentication fields][authfields], [IdP client secret][idpsecret], [IdentityProvider CR][idpcr], [URI templating][uri], [Roles and personas][roles] |
| Release notes | [Release notes][rn] |

## Related skills

`mta-lightspeed` (model access, native Agents), `mta-vscode` (workspace images and extensions), `ocp-authentication-identity-providers` (the platform Keycloak realm).

[op]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/install-assembly_installing_mta_ui
[inst]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/install-assembly_installing_mta_ui
[crs]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/install-assembly_installing_mta_ui
[pv]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/install-assembly_installing_mta_ui
[roles]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/secure-assembly_red_hat_build_of_keycloak
[idpsecret]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/secure-assembly_identity_provider_authentication
[idpcr]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/secure-assembly_identity_provider_authentication
[authfields]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/secure-ref_authentication_fields_tackle_cr
[uri]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/secure-assembly_uri_templating_wildcard_patterns
[rn]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/whats_new-assembly_mta_8_3
