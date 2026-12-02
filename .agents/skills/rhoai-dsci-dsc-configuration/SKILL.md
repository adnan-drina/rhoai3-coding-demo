---
name: rhoai-dsci-dsc-configuration
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: rhoai
  skill-group: "RHOAI Platform"
description: >
  Use when changing DataScienceCluster default-dsc, OdhDashboardConfig or
  DSCInitialization default-dsci (not its monitoring block) in
  010-rhoai-platform: component state, dashboard flags, fields a later stage
  switches on (ignoreDifferences), trusted CA bundle, operator log level, or a
  DSC not Ready.
---

# OpenShift AI DSCInitialization and DataScienceCluster

Product fields: the linked official sections. Component record:
`gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/README.md`.
Read `references/dashboard-flags.md` before you change a dashboard flag in
`odhdashboardconfig.yaml` or in the enable Job of a stage.

## When to use

- A change touches `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/`
  or `gitops/applications/010-rhoai-platform.yaml`.
- A stage needs a new DSC component or dashboard flag, or a field that a stage
  switched on flips back.
- `default-dsci` or `default-dsc` is missing or not Ready.
- A workload needs a namespace or a trusted CA, or the operator log level must
  be raised.

## Repo decisions

Paths that do not start with `gitops/`, `scripts/` or `docs/` are relative to
`gitops/stages/010-openshift-ai-platform-foundation/`.

| Decision | Where in Git | Official section |
|---|---|---|
| GitOps creates `default-dsci`, because the operator's own creation is switched off. Predefined namespaces, no custom ones | `010-rhoai-platform/dsc-init.yaml`, `010-rhoai-operator/subscription.yaml` | [Install components by using the CLI][comp-cli], [Configure custom namespaces][custom-ns] |
| The DSC uses the API version of the documented example. Stage 010 manages only `dashboard` and `workbenches`; every other component is `Removed` in Git | `010-rhoai-platform/datasciencecluster.yaml` | [Install components by using the CLI][comp-cli] |
| The singletons (DSCI, DSC, `Auth`, `odh-dashboard-config`) have one owner: Application `010-rhoai-platform`. A later stage switches on its component from a Sync hook Job that patches only its own fields. The rule is in `gitops/AGENTS.md` ("Changes that delete or re-key objects") | `ignoreDifferences` in `gitops/applications/010-rhoai-platform.yaml` | n/a (Argo CD behaviour) |
| Which stage writes which field is read from Git, not from a list here: the annotation `demo.rhoai.io/writes-delegated` on each hook Job, and the "Delegation model" table of the README | `git grep -n 'writes-delegated' -- gitops/stages` | n/a |
| Kueue is `Unmanaged`, not `Managed`: the Red Hat build of Kueue Operator owns it | `gitops/stages/020-gpu-infrastructure-private-ai/020-kueue/dsc-enablement/job.yaml` | [Install the distributed workloads components][dw] |
| `llamastackoperator` stays `Removed`; `ogx` is the component in use. The CLI example lists `ogx` and not the old field | `010-rhoai-platform/datasciencecluster.yaml` | [Install components by using the CLI][comp-cli] |
| Components are configured through the DSC only. The generated per-component resources (`*.components.platform.opendatahub.io`) are read for readiness and never written | `gitops/stages/050-model-evaluation/050-model-qualification/evaluation-enablement/enable-job.yaml` | [View installed components][view] |
| Demo workloads stay out of the OpenShift AI namespaces. Each stage creates its own; the label `opendatahub.io/dashboard: "true"` is set only where the namespace must show as a dashboard project | `010-access/namespace-demo-sandbox.yaml`; `git grep -n 'opendatahub.io/dashboard' -- gitops/stages` | [Architecture][arch] |
| `trustedCABundle` is `Managed` with an empty `customCABundle`: no custom CA is injected | `010-rhoai-platform/dsc-init.yaml` | [Understanding certificates][cert-understand], [Custom CA bundle][cert-custom] |
| In-cluster TLS trusts the OpenShift service CA through a ConfigMap per component, not through the custom bundle | `010-mlflow/service-ca.yaml`; `git grep -n 'inject-cabundle' -- gitops/stages` | [Self-signed certificates with components][cert-selfsigned] |
| `dsc-init.yaml` sets no `devFlags`: the operator logs at its default level | `010-rhoai-platform/dsc-init.yaml` | [Configure the operator logger][logger] |
| The monitoring block of the DSCI | see `rhoai-observability` | n/a |

## Procedure

1. Decide the owner. A platform-wide setting goes in `dsc-init.yaml`. A
   component or flag of a later stage goes in that stage's hook Job: name the
   field in the Job's `demo.rhoai.io/writes-delegated` annotation and add its
   JSON pointer to `ignoreDifferences` of `010-rhoai-platform`. Never edit the
   live DSC by hand.
2. Check statically: `scripts/stage-apps.sh check-delegations` (also run by
   `scripts/validate-stage-flow.sh`).
3. Deploy and validate: `stages/010-openshift-ai-platform-foundation/deploy.sh`,
   then `stages/010-openshift-ai-platform-foundation/validate.sh` (DSCI, DSC and
   `Auth` Ready; `dashboard` and `workbenches` `Managed`; components that are
   not delegated `Removed`), then the scripts of the stage that owns the field.
4. Trust for a new workload: a service signed by the service CA gets a
   service-CA ConfigMap in its own component, as MLflow does. A private
   external CA goes into `customCABundle` in `dsc-init.yaml`.
5. Operator log level: set `spec.devFlags.logLevel` in `dsc-init.yaml` in a Git
   change, deploy, collect the log, then revert the change.
6. Read-only checks, after the OpenShift safety guard in `AGENTS.md`:

   ```bash
   oc get dsci default-dsci -o jsonpath='{.status.phase}{"\n"}'
   oc get dsc default-dsc -o jsonpath='{.status.phase}{"\n"}{.status.installedComponents}{"\n"}'
   scripts/stage-apps.sh delegated 010 DataScienceCluster default-dsc --group datasciencecluster.opendatahub.io
   ```

## Pitfalls

- Removing a pointer from `ignoreDifferences` restores the Git value
  (`Removed`) at the next sync and uninstalls that component. Switch the
  component off through its stage first.
- Without `RespectIgnoreDifferences=true` a sync re-applies the Git value and
  `stage-apps.sh delegated` returns nothing. The `deploy.sh` of every stage
  that owns a delegated field then refuses to deploy.
- The Git value of a delegated field applies only when the object is created.
- A missing `default-dsci` points to `010-rhoai-platform`, not to the
  operator: the operator does not create it here.
- The DSC has three writers: Argo CD (`010-rhoai-platform`), the stage hook
  Jobs on their own fields, and the operator. An audit review separates them
  by user ([View audit records][audit]).
- The log level applies to `rhods-operator` only, not to the components it
  deploys. Do not patch it live: a DSCI field that Git does not declare can
  stay changed without anyone noticing.
- Do not describe Llama Stack as deployed. Do not count a catalog entry or a
  dashboard tile as a deployed component (`docs/OPERATIONS.md`, "Ownership and
  stage boundaries").

## Official documentation

| Topic | Section |
|---|---|
| Components and `managementState` | [Install and manage components][comp], [by using the CLI][comp-cli], [View installed components][view] |
| Namespaces and architecture | [Configure custom namespaces][custom-ns], [Architecture][arch] |
| Kueue | [Install the distributed workloads components][dw] |
| Certificates | [Work with certificates][cert-chapter], [Understanding certificates][cert-understand], [Custom CA bundle][cert-custom], [Self-signed certificates with components][cert-selfsigned] |
| Operator log and audit records | [View logs and audit records][logs], [Configure the operator logger][logger], [View audit records][audit] |
| Dashboard configuration | [Customize the dashboard][dash-custom], [Dashboard configuration options][dash-options], [Usage data collection notice][usage] |

## Related skills

`rhoai-self-managed-installation`, `rhoai-observability`,
`rhoai-users-groups-access`, `rhoai-kueue-workload-management`,
`ocp-gitops-operator`, `review-gitops-change`, `gitops-move-applications`.

[comp]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/installing_and_uninstalling_openshift_ai_self-managed/index#installing-and-managing-openshift-ai-components_component-install
[comp-cli]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/installing_and_uninstalling_openshift_ai_self-managed/index#installing-openshift-ai-components-using-cli_component-install
[view]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/installing_and_uninstalling_openshift_ai_self-managed/index#viewing-installed-components_component-install
[custom-ns]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/installing_and_uninstalling_openshift_ai_self-managed/index#configuring-custom-namespaces
[arch]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/installing_and_uninstalling_openshift_ai_self-managed/index#architecture-of-openshift-ai-self-managed_install
[dw]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/installing_and_uninstalling_openshift_ai_self-managed/index#installing-the-distributed-workloads-components_install
[cert-chapter]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/installing_and_uninstalling_openshift_ai_self-managed/index#working-with-certificates_certs
[cert-understand]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/installing_and_uninstalling_openshift_ai_self-managed/index#understanding-certificates_certs
[cert-custom]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/installing_and_uninstalling_openshift_ai_self-managed/index#adding-certificates-to-a-custom-ca-bundle_certs
[cert-selfsigned]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/installing_and_uninstalling_openshift_ai_self-managed/index#using_self_signed_certificates_with_openshift_ai_components
[logs]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#viewing-logs-and-audit-records_managing-rhoai
[logger]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#configuring-the-operator-logger_managing-rhoai
[audit]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#viewing-audit-records_managing-rhoai
[dash-custom]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#customizing-the-dashboard
[dash-options]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#ref-dashboard-configuration-options_dashboard
[usage]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#usage-data-collection-notice-for-openshift-ai
