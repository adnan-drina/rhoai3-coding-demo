---
name: rhdh-dynamic-plugins-install
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: rhdh
  docs-version: "1.10"
  skill-group: "Developer Hub"
description: >
  Use when adding, removing, pinning or debugging a Developer Hub dynamic
  plugin in this demo: the dynamic-plugins-rhdh ConfigMap referenced by the
  Backstage CR, embedded ./dynamic-plugins/dist packages versus digest-pinned
  OCI packages from rhdh-plugin-export-overlays, each enabled plugin's support
  tier (GA, Technology Preview, community), the includes of
  dynamic-plugins.default.yaml, the install-dynamic-plugins init container,
  and a portal pod that fails to start after a plugin change. Do NOT use for
  per-plugin settings, annotations or empty tabs (use
  rhdh-dynamic-plugins-configure).
---

# RHDH dynamic plugin installation

Thin skill: repo decisions and pitfalls here, product procedure and the
authoritative plugin tables in the linked Developer Hub 1.10 sections.
Detailed record: `gitops/stages/070-advanced-app-platform/070-rhdh/README.md`
("Plugins").

## When to use

- A plugin is added to, removed from, or re-pinned in
  `070-rhdh/rhdh-instance/dynamic-plugins-configmap.yaml`.
- The `backstage-developer-hub` pod stays in `Init` or crash-loops after a
  plugin change.
- Writing or reviewing a support statement about the portal's plugins, or a
  plugin moves between tiers or becomes deprecated in a release note.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| Operator path only: ConfigMap `dynamic-plugins-rhdh` (key `dynamic-plugins.yaml`) referenced by `spec.application.dynamicPluginsConfigMapName` on `Backstage` `developer-hub` (`rhdh.redhat.com/v1alpha5`) | `gitops/stages/070-advanced-app-platform/070-rhdh/rhdh-instance/dynamic-plugins-configmap.yaml`, `070-rhdh/rhdh-instance/backstage.yaml` | [Install with the Operator][operator] |
| The file `includes` `dynamic-plugins.default.yaml` and enables embedded packages by path: GitLab catalog and scaffolder modules, RBAC, Kubernetes backend and frontend, Topology | `dynamic-plugins-configmap.yaml` | [Enable plugins added in the RHDH image][embedded] |
| Tekton and the Community Argo CD frontend and backend are OCI packages from `ghcr.io/redhat-developer/rhdh-plugin-export-overlays`, pinned by `@sha256` digest, never by tag | `dynamic-plugins-configmap.yaml` (the former offline test `stage070-upgrade.test.py` that enforced it is in git history at `82092e01`) | [Install with the Operator][operator], [Community plugins][community] |
| Support tiers of the enabled plugins (1.10): GitLab catalog module, RBAC, Kubernetes backend, Topology are GA; GitLab scaffolder module and Kubernetes frontend are Technology Preview; Tekton and both Argo CD packages are community | `dynamic-plugins-configmap.yaml` | [GA plugins][ga], [Technology Preview plugins][tp], [Community plugins][community] |
| No custom plugins, no air-gapped mirroring, no registry CA for OCI pulls (ghcr.io is public) | — | [Custom plugins][custom], [Mirror plugins][mirror], [Custom certificates][oci-certs] |
| Extensions UI stays at product default; plugins are installed only through Git | `dynamic-plugins-configmap.yaml` | [Extensions][extensions] |

## Procedure

1. Look the plugin up in the 1.10 reference tables ([GA][ga], [Technology
   Preview][tp], [Community][community]) and record its tier in the change
   description; community plugins carry community support only.
2. For an OCI package, take the documented tag form, resolve the digest of
   the tag you reviewed and write `oci://...@sha256:<digest>`. Do not invent
   package names or OCI paths: copy them from the reference.
3. Edit only `dynamic-plugins-configmap.yaml` (and the app-config block the
   plugin needs, see `rhdh-dynamic-plugins-configure`). Keep `disabled: false`
   explicit.
4. Static checks: `./stages/070-advanced-app-platform/validate.sh --static`.
5. After the OpenShift safety guard in `AGENTS.md`, deploy with
   `./stages/070-advanced-app-platform/deploy.sh` and run `validate.sh`.
6. Read-only diagnosis of a failed start:

   ```bash
   oc get pods -n rhdh
   oc logs deployment/backstage-developer-hub -n rhdh -c install-dynamic-plugins --tail=100
   oc logs deployment/backstage-developer-hub -n rhdh -c backstage-backend --tail=200
   ```

Done when `validate.sh` passes and the plugin's tab or card renders for
`ai-developer`.

## Pitfalls

- A plugin that needs environment variables fails the pod start until they
  exist; the repo injects them from `rhdh-secrets` and `rhdh-gitlab` through
  `extraEnvs.secrets` ([Troubleshoot a pod startup failure][startup]).
- `rhdh-secrets` `/data` is ignored by Argo CD and written by the configure
  hook; adding a variable means changing `070-rhdh/jobs/configure-rhdh.yaml`, not
  the placeholder Secret.
- One backend must run migrations on a fresh database: keep `maxSurge: 0` in
  `backstage.yaml` when a plugin change restarts the portal.
- Tekton is a Community plugin delivered as OCI in 1.10, not an embedded
  wrapper; do not switch it to a `./dynamic-plugins/dist` path.
- Do not describe templates' GitLab publishing, the Kubernetes tab, CI or
  Argo CD tabs as fully supported: they rest on Technology Preview and
  community plugins.
- Embedded is not the same as preinstalled: none of the repo's embedded
  plugins is in the 1.10 "Preinstalled" chapter; keep each enabled
  explicitly.
- Pair the Argo CD frontend and backend from one family (Community here);
  the configuration guide does not recommend mixing Community and Roadie.
- Embedded package paths and tiers change between RHDH releases; re-check
  [Preinstalled plugins][pre] and [Deprecated plugins][deprecated] on every
  RHDH minor upgrade (`rhdh-upgrade`).

## Official documentation (Developer Hub 1.10)

| Topic | Section |
|---|---|
| Operator install, dependencies | [Install with the Operator][operator], [Dependency management][deps] |
| Embedded plugins | [Enable plugins added in the RHDH image][embedded] |
| Plugin tiers | [Preinstalled][pre], [GA][ga], [Technology Preview][tp], [Community][community], [Deprecated][deprecated], [Other installable][other] |
| Custom plugins (not used) | [Custom plugins][custom] |
| Disconnected and private registries (not used) | [Mirror plugins][mirror], [Custom certificates][oci-certs] |
| Extensions UI | [Extensions][extensions] |
| Front-end wiring (mount points) | [Front-end plugin wiring][wiring], [Using mount points][mounts] |
| Pod startup failure | [Troubleshoot][startup] |

## Related skills

`rhdh-dynamic-plugins-configure`, `rhdh-configure`, `rhdh-upgrade`.

[operator]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/installing_and_viewing_plugins_in_red_hat_developer_hub/index#install-dynamic-plugins-with-the-rhdh-operator_install-dynamic-plugins-in-rhdh
[deps]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/installing_and_viewing_plugins_in_red_hat_developer_hub/index#dynamic-plugins-dependency-management_install-dynamic-plugins-in-rhdh
[embedded]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/installing_and_viewing_plugins_in_red_hat_developer_hub/index#enable-plugins-added-in-the-rhdh-container-image_plugins-in-rhdh
[custom]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/installing_and_viewing_plugins_in_red_hat_developer_hub/index#plugins-in-rhdh_mirror-rhdh-dynamic-plugins-in-disconnected-environments
[mirror]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/installing_and_viewing_plugins_in_red_hat_developer_hub/index#mirror-rhdh-dynamic-plugins-in-disconnected-environments_install-dynamic-plugins-in-rhdh
[oci-certs]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/installing_and_viewing_plugins_in_red_hat_developer_hub/index#install-plugins-from-oci-registries-by-using-custom-certificates_mirror-rhdh-dynamic-plugins-in-disconnected-environments
[extensions]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/installing_and_viewing_plugins_in_red_hat_developer_hub/index#extensions-in-rhdh_plugins-in-rhdh
[wiring]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/installing_and_viewing_plugins_in_red_hat_developer_hub/index#front-end-plugin-wiring_plugins-in-rhdh
[mounts]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/installing_and_viewing_plugins_in_red_hat_developer_hub/index#using-mount-points_front-end-plugin-wiring
[startup]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/installing_and_viewing_plugins_in_red_hat_developer_hub/index#troubleshoot-a-pod-startup-failure-after-enabling-a-plugin_plugins-in-rhdh
[pre]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/dynamic_plugins_reference/index#preinstalled-dynamic-plugins_dynamic-plugins-reference
[ga]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/dynamic_plugins_reference/index#ga-plugins_dynamic-plugins-reference
[tp]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/dynamic_plugins_reference/index#technology-preview-plugins_dynamic-plugins-reference
[community]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/dynamic_plugins_reference/index#community-supported-plugins_dynamic-plugins-reference
[deprecated]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/dynamic_plugins_reference/index#deprecated-plugins_dynamic-plugins-reference
[other]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/dynamic_plugins_reference/index#other-installable-plugins_dynamic-plugins-reference
