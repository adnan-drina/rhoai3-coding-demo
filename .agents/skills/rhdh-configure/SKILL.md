---
name: rhdh-configure
metadata:
  author: rhoai3-coding-demo
  version: 4.0.0
  product: rhdh
  skill-group: "Developer Hub"
description: >
  Use when changing the Developer Hub instance in 070-rhdh: the Backstage CR
  developer-hub, app-config-rhdh (title, global header, backend), the
  rhdh-secrets Secret and its hook job-configure-rhdh, cluster CA trust, the
  rollout strategy, the local database, or a portal that does not start.
---

# Developer Hub instance configuration

Repo decisions and pitfalls for the portal instance of the `070-rhdh` component. The component README, `gitops/stages/070-advanced-app-platform/070-rhdh/README.md`, explains the component for people and records every deviation in its alignment table. Paths in the tables are relative to that component folder unless they start with `gitops/`.

## When to use

- A change touches `rhdh-instance/backstage.yaml`, `rhdh-instance/app-config-configmap.yaml`, `rhdh-instance/rhdh-secrets.yaml`, `rhdh-instance/consolelink.yaml` or `jobs/configure-rhdh.yaml`.
- The portal does not start, answers 503, or `070-rhdh` is OutOfSync while the portal is healthy.
- The title, the global header or the application launcher changes.
- A first look at the component, or a review of it against the product's production checklist.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| All configuration goes through the `Backstage` CR `developer-hub`: one app-config ConfigMap, one dynamic-plugins ConfigMap, extra files and extra environment | `rhdh-instance/backstage.yaml` (`spec.application`) | [Custom resource][cr], [Extra files and environment][extra] |
| Extra files (RBAC policy file, generated catalog, cluster CA) are mounted into the backend container only | `rhdh-instance/backstage.yaml` (`extraFiles`) | [Mount to specific containers][mount] |
| The cluster CA is added to Node's trust store with `NODE_EXTRA_CA_CERTS`; the portal does not switch TLS verification off | `rhdh-instance/backstage.yaml` (`extraEnvs`) | [NODE_EXTRA_CA_CERTS][ca] |
| `spec.deployment.patch` sets a rollout that removes the old pod before it starts the new one, and adds the init container `wait-for-sso` (reason: `rhdh-authentication`) | `rhdh-instance/backstage.yaml` | [Deployment with the Operator][deploy] |
| One replica on the Operator-managed local PostgreSQL: a recorded deviation from the production guidance | `rhdh-instance/backstage.yaml` (no replica count, no database override); component README (alignment table) | [Sizing][sizing], [External PostgreSQL][pg] |
| Cluster-specific values are `${VAR}` references. The Sync hook `job-configure-rhdh` writes them into Secret `rhdh-secrets` by merge patch; Git holds placeholders under `data` only | `rhdh-instance/rhdh-secrets.yaml`, `jobs/configure-rhdh.yaml` | [Secrets][secrets] |
| The same hook patches the ConsoleLink and restarts the portal only when a value changed. The Application ignores `/data` of that Secret and the hook-owned ConsoleLink fields | `rhdh-instance/consolelink.yaml`, `gitops/applications/070-rhdh.yaml` (`ignoreDifferences`) | none |
| The backend may read only the hosts in `backend.reading.allow` | `rhdh-instance/app-config-configmap.yaml` | [Application configuration][appconfig] |
| The portal has its own title; the base URL comes from the hook | `rhdh-instance/app-config-configmap.yaml` (`app.title`, `app.baseUrl`) | [Title][title], [Base URL][baseurl] |
| The global header keeps its built-in items; the demo adds its application launcher links under `globalHeader.menuItems` (RHDH 2.1 removed the `mountPoints` wiring) | `rhdh-instance/app-config-configmap.yaml` (`globalHeader`) | [Customize the global header][header] |
| The Intelligent Assistant (Developer Lightspeed before 2.1) is off: the `intelligent-assistant` flavour is disabled, which also keeps the Operator from injecting its unconfigured sidecar. 2.1 ignores the old `lightspeed` name | `rhdh-instance/backstage.yaml` (`spec.flavours`) | [Disable by using the Operator][ls-disable] |

## Procedure

1. Edit the ConfigMap or the CR in Git. A new runtime value is a `${VAR}` reference plus a key that the hook writes in `jobs/configure-rhdh.yaml`; GitLab values arrive in Secret `rhdh-gitlab` from `070-gitlab`. Never add `stringData` or a real value to `rhdh-instance/rhdh-secrets.yaml`.
2. Header change: add or change an entry in `globalHeader.menuItems` (or `globalHeader.components`); reorder or hide a built-in item under `app.extensions`.
3. Validate statically, then deploy and validate (the cluster guard in the root `AGENTS.md` applies):

   ```bash
   ./stages/070-advanced-app-platform/validate.sh --static
   ./stages/070-advanced-app-platform/deploy.sh
   ./stages/070-advanced-app-platform/validate.sh
   ```

4. Read-only checks:

   ```bash
   oc get backstage developer-hub -n rhdh -o yaml
   oc get secret rhdh-secrets -n rhdh -o jsonpath='{.data}' | jq 'keys'
   oc logs deployment/backstage-developer-hub -n rhdh -c backstage-backend --tail=100
   ```

5. For a component review, compare the alignment table of the component README with the product's [production checklist][gs-checklist].

Done when `validate.sh` reports "Portal instance exists" and "Developer Hub reachable".

## Pitfalls

- Backstage replaces a whole array when the same key appears in two config files: an `app.extensions` list in a second app-config replaces the first one, it does not merge.
- Two backends that start on an empty database both run the migrations, crash with `relation ... already exists`, and the portal stays 0/1. Keep the `maxSurge: 0` rollout. `strategy.type: Recreate` is no alternative: the Operator keeps its base `rollingUpdate` block and the Deployment becomes invalid.
- Because the old pod stops first, every configuration or plugin change makes the portal briefly unavailable.
- The Operator disables service-account token automount in the portal pod, so the usual in-pod CA path does not exist: the cluster CA comes from ConfigMap `kube-root-ca.crt` through `extraFiles`. Symptom and recovery: `docs/TROUBLESHOOTING.md#developer-hub-topologycikubernetes-tabs-show-problem-retrieving-kubernetes-objects`.
- Argo CD ignores `/data` of `rhdh-secrets`, so a sync keeps the runtime values. `stringData` in the Git placeholder would overwrite them.
- The Operator owns Deployment `backstage-developer-hub`: do not scale or edit it by hand, change the CR.
- OutOfSync while the portal is healthy: add a narrow `ignoreDifferences` entry for the one Operator-owned or hook-owned field, never for a whole spec (`docs/TROUBLESHOOTING.md#red-hat-developer-hub-is-healthy-but-stage-070-is-outofsync`). Day-2 notes: `docs/OPERATIONS.md#stage-070--developer-hub-rhdh-component`.

## Official documentation

| Topic | Section |
|---|---|
| Configuration files | [Application configuration][appconfig], [Secrets][secrets], [Custom resource][cr] |
| Container injection | [Extra files and environment][extra], [Mount to specific containers][mount], [Deployment with the Operator][deploy] |
| Trust | [NODE_EXTRA_CA_CERTS][ca] |
| Database and sizing | [External PostgreSQL][pg], [Sizing][sizing] |
| Appearance | [Title][title], [Base URL][baseurl], [Customize the global header][header], [Mount points][mounts] |
| Overview and first instance | [Key features][features], [System architecture][arch], [Production checklist][gs-checklist] |
| Troubleshooting | [Configuration issues][ts] |
| Developer Lightspeed (off) | [Disable by using the Operator][ls-disable] |

## Related skills

`rhdh-install-ocp` (operator and upgrades), `rhdh-authentication` (sign-in and RBAC), `rhdh-develop` (catalog, templates, GitLab, TechDocs), `rhdh-dynamic-plugins-configure` (plugins).

[appconfig]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_red_hat_developer_hub/index#application-configuration-file_understanding-rhdh-configuration-files
[secrets]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_red_hat_developer_hub/index#rhdh-secrets_understanding-rhdh-configuration-files
[cr]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_red_hat_developer_hub/index#custom-resource_understanding-rhdh-configuration-files
[extra]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_red_hat_developer_hub/index#inject-extra-files-and-environment-variables-into-containers_configuring-rhdh
[mount]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_red_hat_developer_hub/index#mount-secrets-and-pvcs-to-specific-containers_configuring-rhdh
[deploy]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_red_hat_developer_hub/index#configure-rhdh-deployment-when-using-the-operator_configuring-rhdh
[ca]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_red_hat_developer_hub/index#configure-trust-for-corporate-certificate-authority-with-node-extra-ca-certs_configuring-rhdh
[pg]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_red_hat_developer_hub/index#configure-external-postgresql-databases_configuring-rhdh
[ts]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/configuring_red_hat_developer_hub/index#troubleshoot-rhdh-configuration-issues_configuring-rhdh
[sizing]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/about_red_hat_developer_hub/index#sizing-requirements-for-rhdh_about-rhdh
[features]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/about_red_hat_developer_hub/index#key-features
[arch]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/about_red_hat_developer_hub/index#system-architecture-for-deployment-planning_about-rhdh
[gs-checklist]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/setting_up_and_configuring_your_first_red_hat_developer_hub_instance/index#checklist-to-run-your-first-rhdh-instance-in-production_setting-up-and-configuring-your-first-red-hat-developer-hub-instance
[title]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/customizing_red_hat_developer_hub/index#customize-your-rhdh-title_customizing-rhdh
[baseurl]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/customizing_red_hat_developer_hub/index#customize-your-rhdh-base-url_customizing-rhdh
[header]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/customizing_red_hat_developer_hub/index#customize-your-rhdh-global-header_configure-the-global-header-in-rhdh
[mounts]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/customizing_red_hat_developer_hub/index#mount-points-for-dynamic-plugin-integration_configure-the-global-header-in-rhdh
[ls-disable]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/interacting_with_red_hat_developer_lightspeed_for_red_hat_developer_hub/index#disable-by-using-the-operator_configure-to-initialize-the-ai-assistant
