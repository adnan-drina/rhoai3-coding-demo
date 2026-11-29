---
name: rhdh-about
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: rhdh
  docs-version: "1.10"
  skill-group: "Developer Hub"
description: >
  Use when explaining what Red Hat Developer Hub does in this demo and how the
  portal is built: role in Stage 070 (catalog, golden-path software templates,
  TechDocs, Kubernetes/Topology/Tekton/Argo CD views), architecture and
  external dependencies, Operator vs Helm choice, single-replica sizing and
  local database posture, supported platforms, and how the 070-rhdh component
  maps onto the product's first-instance checklist. Start here for an
  overview of 070-rhdh and to find which rhdh-* skill owns a change. Do NOT
  use for installing (use rhdh-install-ocp), configuring (use rhdh-configure),
  plugins (use rhdh-dynamic-plugins-configure), or access control (use
  rhdh-authorization).
---

# About Developer Hub in this demo

Thin skill: the repo's use of Developer Hub and its deliberate deviations;
product concepts in the linked Developer Hub 1.10 sections. Detailed record:
`gitops/stages/070-advanced-app-platform/070-rhdh/README.md` and
`stages/070-advanced-app-platform/README.md`.

## When to use

- Explaining the portal's place in the workshop (Stage 070 builds it,
  Stages 110–130 consume it).
- Reviewing sizing, high availability or database choices.
- First look at the `070-rhdh` component, a review against the product's
  [production checklist][gs-checklist], or deciding which skill owns a change.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| One self-service entry point: catalog, templates `agentic-quarkus-scaffold` (Stage 120) and `migrate-with-mta` (Stage 140; `app-migration` is parked), TechDocs, delivery views for each project | `gitops/stages/070-advanced-app-platform/070-rhdh/templates/`, `070-rhdh/catalog/all.yaml` | [Key features][features] |
| Operator deployment, not the Helm chart | `gitops/stages/070-advanced-app-platform/070-rhdh/rhdh-operator/` | [Compare Helm and Operator][compare] |
| One backend replica with the Operator-managed local PostgreSQL (Deviation, justified for a single-cluster demo) | `gitops/stages/070-advanced-app-platform/070-rhdh/rhdh-instance/backstage.yaml` | [Database high availability][db-ha], [Sizing][sizing] |
| External dependencies are in-cluster: Keycloak `platform` realm, private GitLab mirror, Argo CD, Kubernetes API | `gitops/stages/070-advanced-app-platform/070-rhdh/README.md` (Depends on) | [External data dependencies][deps] |
| Catalog and templates pinned to one reviewed platform commit in the GitLab mirror | `gitops/stages/070-advanced-app-platform/070-rhdh/jobs/catalog/` | — (repo design) |

## Which skill owns a change (first-instance checklist order)

| Checklist step | Repo object | Skill |
|---|---|---|
| [Install the Operator][gs-install] | `070-rhdh/rhdh-operator/` (Manual approval, own allow-listing hook) | `rhdh-install-ocp`, `rhdh-upgrade` |
| [Prepare external services][gs-external] | local PostgreSQL; GitLab mirror and tokens from `070-gitlab`; Keycloak from Stage 010 | `rhdh-git-integration` |
| [Provision custom configuration][gs-provision] | ConfigMaps `app-config-rhdh`, `dynamic-plugins-rhdh`, `rhdh-rbac-policies`; Secret `rhdh-secrets` filled by `job-configure-rhdh` | `rhdh-configure`, `rhdh-dynamic-plugins-install` |
| [Run with the Operator][gs-run] | `Backstage` `developer-hub` (wave 18) | `rhdh-configure` |
| [Authentication with RHBK][gs-rhbk], [no guest login][gs-guest] | OIDC to realm `platform`; static Users | `rhdh-authentication` |
| [RBAC][gs-rbac-ui] | CSV policy file in Git, not the Web UI | `rhdh-authorization` |
| Catalog, templates, TechDocs, header | `070-rhdh/catalog/`, `templates/`, `jobs/catalog/` | `rhdh-develop`, `rhdh-techdocs`, `rhdh-customize` |

Day-2 notes: `docs/OPERATIONS.md#stage-070--developer-hub-rhdh-component`.
Product features the demo does not deploy (other platforms, air-gapped,
Orchestrator, Scorecards, MCP tools, monitoring, audit logs and others) have
no skill: the component README lists them under "Not deployed", and the doc
map routes them with status `not-deployed`.

## Procedure

1. For any behavior question start at the component README "Why/What/How"
   and its "Alignment with official guidance" table; it lists every Gap and
   Deviation.
2. Read-only state after the safety guard in `AGENTS.md`:

   ```bash
   oc get backstage developer-hub -n rhdh
   oc get deployment,statefulset,route -n rhdh
   ```

3. Deploy and validate only through the stage scripts (`070-rhdh` is
   deploy-order 8, last): `./stages/070-advanced-app-platform/deploy.sh`,
   then `./stages/070-advanced-app-platform/validate.sh`.

## Pitfalls

- Sizing guidance recommends two or more application replicas and an
  external database for production; the demo knowingly runs one replica on
  the local database ([Sizing][sizing]). Do not scale the Deployment by hand;
  it is Operator-owned and `maxSurge: 0` is set for migration safety.
- Supported OpenShift versions come from the lifecycle page linked from
  [Supported platforms][platforms], not from this skill. The 1.10 install
  prerequisite names OpenShift 4.18 to 4.21 while the demo runs 4.22; the
  lifecycle page was not checked (unconfirmed, 2026-11-27 review).
- Roles created in the Web UI are not in Git and are contradicted by the CSV
  file; change `rbac-policy.yaml` instead (`rhdh-authorization`).

## Official documentation (Developer Hub 1.10)

| Topic | Section |
|---|---|
| Concepts | [Internal developer platforms][idp], [Key features][features] |
| Architecture | [System architecture][arch], [External data dependencies][deps] |
| Deployment method | [Compare Helm and Operator][compare] |
| HA and sizing | [High availability][ha], [Database high availability][db-ha], [Sizing][sizing] |
| Integrations | [Integrations][integrations], [OpenShift integration][ocp] |
| Platforms and support | [Supported platforms][platforms], [Support][support] |
| First instance | [Checklist][gs-checklist], [Understand authentication and provisioning][gs-authn] |

## Related skills

`rhdh-install-ocp`, `rhdh-configure`, `rhdh-upgrade`,
`rhdh-getting-started-navigate`, `rhdh-dynamic-plugins-configure`.

[idp]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/about_red_hat_developer_hub/index#understanding-internal-developer-platforms_about-rhdh
[features]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/about_red_hat_developer_hub/index#key-features
[arch]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/about_red_hat_developer_hub/index#system-architecture-for-deployment-planning_about-rhdh
[deps]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/about_red_hat_developer_hub/index#external-data-dependencies
[compare]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/about_red_hat_developer_hub/index#compare-the-helm-chart-and-operator-to-choose-the-optimal-deployment-method_about-rhdh
[ha]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/about_red_hat_developer_hub/index#high-availability-with-database-and-cache-layers_about-rhdh
[db-ha]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/about_red_hat_developer_hub/index#database-high-availability
[sizing]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/about_red_hat_developer_hub/index#sizing-requirements-for-rhdh_about-rhdh
[integrations]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/about_red_hat_developer_hub/index#integrations-in-rhdh_about-rhdh
[ocp]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/about_red_hat_developer_hub/index#integration-with-red-hat-openshift-container-platform
[platforms]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/about_red_hat_developer_hub/index#supported-platforms_about-rhdh
[support]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/about_red_hat_developer_hub/index#rhdh-support_about-rhdh
[gs-checklist]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/setting_up_and_configuring_your_first_red_hat_developer_hub_instance/index#checklist-to-run-your-first-rhdh-instance-in-production_setting-up-and-configuring-your-first-red-hat-developer-hub-instance
[gs-install]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/setting_up_and_configuring_your_first_red_hat_developer_hub_instance/index#install-the-rhdh-operator_setting-up-and-configuring-your-first-red-hat-developer-hub-instance
[gs-external]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/setting_up_and_configuring_your_first_red_hat_developer_hub_instance/index#prepare-your-external-services_setting-up-and-configuring-your-first-red-hat-developer-hub-instance
[gs-provision]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/setting_up_and_configuring_your_first_red_hat_developer_hub_instance/index#provision-your-custom-rhdh-configuration_setting-up-and-configuring-your-first-red-hat-developer-hub-instance
[gs-run]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/setting_up_and_configuring_your_first_red_hat_developer_hub_instance/index#use-the-rhdh-operator-to-run-rhdh-with-your-custom-configuration_enable-authentication-in-rhdh-with-mandatory-steps-only
[gs-rhbk]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/setting_up_and_configuring_your_first_red_hat_developer_hub_instance/index#enable-authentication-with-rhbk_enable-authentication-in-rhdh-with-mandatory-steps-only
[gs-guest]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/setting_up_and_configuring_your_first_red_hat_developer_hub_instance/index#disable-the-guest-login_enable-or-disable-authentication-with-the-guest-user
[gs-rbac-ui]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/setting_up_and_configuring_your_first_red_hat_developer_hub_instance/index#manage-role-based-access-controls-rbac-using-the-rhdh-web-ui_enable-authentication-in-rhdh-with-mandatory-steps-only
[gs-authn]: https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/setting_up_and_configuring_your_first_red_hat_developer_hub_instance/index#understand-authentication-and-user-provisioning_enable-authentication-in-rhdh-with-mandatory-steps-only
