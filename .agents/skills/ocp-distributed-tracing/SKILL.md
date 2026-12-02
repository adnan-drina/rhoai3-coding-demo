---
name: ocp-distributed-tracing
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: ocp
  docs-version: "4.22"
  skill-group: "OpenShift Platform"
description: >
  Use when reviewing or changing the Stage 010 tracing operators in this repo:
  the Tempo Operator (tempo-product) and Red Hat build of OpenTelemetry
  (opentelemetry-product) Subscriptions and OperatorGroups in
  observability-operators/tempo/ and opentelemetry/, their OPERATOR_POLICY
  entries, the trace reader/writer ClusterRoles in trace-roles/, the
  RHOAI-generated TempoMonolithic and data-science-collector, a proposed
  OpenTelemetryCollector, Instrumentation or TempoStack, or span write and
  read-back failures in Stage 010 validate.sh. Do NOT use for the DSCI
  monitoring and traces block or the COO (use rhoai-observability).
---

# OCP distributed tracing (Tempo and OpenTelemetry operators)

Thin skill: repo decisions and pitfalls here, product behavior in the linked
Red Hat OpenShift distributed tracing platform 3.11 and Red Hat build of
OpenTelemetry 3.11 sections. Detailed record (object names, namespaces,
waves): `gitops/stages/010-openshift-ai-platform-foundation/010-observability-operators/README.md`.

## When to use

- A change touches `010-observability-operators/tempo/`, `opentelemetry/` or
  `trace-roles/`, or the `tempo-product` / `opentelemetry-product` entries of
  `OPERATOR_POLICY` in `scripts/lib.sh`.
- Someone proposes a `TempoStack`, object storage for traces, an own
  `OpenTelemetryCollector`, `Instrumentation`, auto-instrumentation, an
  external exporter, or wider trace read access.
- Spans are rejected, unauthorized, or cannot be read back.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| Operators only: one folder per operator, each with its namespace (cluster-monitoring label), AllNamespaces OperatorGroup and Subscription named `tempo-product` / `opentelemetry-product`, `stable`, Automatic | `010-observability-operators/tempo/`, `010-observability-operators/opentelemetry/` | [Installing the Tempo Operator][install], [Installing OpenTelemetry (CLI)][otel-install] |
| Rolling `stable` bounded fail-closed by `OPERATOR_POLICY["tempo-product"]` (operator 0.22 = tracing 3.11) and `OPERATOR_POLICY["opentelemetry-product"]` (operator 0.158 = OpenTelemetry 3.11) | `OPERATOR_POLICY` and `check_operator_policy` in `scripts/lib.sh` | [Installing the Tempo Operator][install] |
| No `TempoStack`/`TempoMonolithic` in Git: RHOAI generates a `TempoMonolithic` in `redhat-ods-monitoring` (multitenancy `openshift`, tenant `redhat-ods-monitoring`, PV storage) from the DSCI traces block | `010-rhoai-platform/dsc-init.yaml` | [Configuring Tempo][configure] |
| No collector or `Instrumentation` in Git: RHOAI generates `OpenTelemetryCollector` `data-science-collector` in `redhat-ods-monitoring` from the DSCI | `010-rhoai-platform/dsc-init.yaml` | [Installing OpenTelemetry (CLI)][otel-install] |
| Read access: ClusterRole `rhoai-monitoring-traces-reader` (`get` on `tempo.grafana.com` / tenant / `traces`) bound to group `rhods-admins` only | `010-observability-operators/trace-roles/tempo-traces-reader-*.yaml` | [Configuring the permissions and tenants][perms] (read permissions for tenants) |
| Write access: ClusterRole `rhoai-monitoring-traces-writer` (`create`) bound to SA `redhat-ods-monitoring/data-science-collector-collector`; same shape as the documented write ClusterRole, with the repo's tenant name (not in the generated RBAC) | `010-observability-operators/trace-roles/tempo-traces-writer-*.yaml` | [Configuring the permissions and tenants][perms] (write permissions for tenants) |
| No object storage secret (PV backend) and no external telemetry sinks or exporters | — | [Configuring Tempo][configure] |

Paths are relative to `gitops/stages/010-openshift-ai-platform-foundation/` unless they start with `gitops/` or `scripts/`.

## Procedure

1. Change each Subscription together with its `OPERATOR_POLICY` minimum, and
   the trace roles, in Git; never patch the generated `TempoMonolithic` or
   collector (the RHOAI operator reconciles them).
2. Deploy and validate:
   `./stages/010-openshift-ai-platform-foundation/deploy.sh`,
   then `./stages/010-openshift-ai-platform-foundation/validate.sh` (CSVs
   `Succeeded`, `check_operator_policy --verify`, SubjectAccessReview for
   `create` as the collector SA, then one OTLP span written and read back by
   trace ID through the `tempo-datasource`).
3. By hand, after the OpenShift safety guard in `AGENTS.md`:

   ```bash
   oc get subscription,csv -n openshift-tempo-operator
   oc get subscription,csv -n openshift-opentelemetry-operator
   oc get tempomonolithic,opentelemetrycollector -n redhat-ods-monitoring
   oc get clusterrolebinding rhoai-monitoring-traces-writer rhoai-monitoring-traces-reader -o wide
   ```

## Pitfalls

- The writer binding names a service account created later by the
  OpenTelemetry Operator; a binding to a missing subject is valid, so check
  the SubjectAccessReview, not the binding.
- The guide's read-permissions example binds `system:authenticated`; the repo
  narrows reads to `rhods-admins` on purpose. Do not widen it casually.
- A new operator minor on `stable` fails `deploy.sh` closed until the policy
  minimum and the map's `distributed_tracing` / `opentelemetry` docs_version
  are updated.
- The OpenTelemetry OperatorGroup name differs from the guide's example name;
  behavior is the same (README alignment table).
- Stage 040 GenAI Studio tracing is a separate, opt-in Technology Preview
  capability (`stages/040-governed-models-as-a-service/README.md`, "Optional
  Studio Tracing"), not this collector.

## Official documentation

| Topic | Section |
|---|---|
| Tempo install (tracing 3.11) | [Installing the Tempo Operator][install] |
| Tempo configure (tracing 3.11) | [Configuring Tempo][configure] (includes "Configuring query RBAC", which filters span attributes by namespace, not tenant read access) |
| Permissions and tenants (tracing 3.11) | [Configuring the permissions and tenants][perms] |
| OpenTelemetry install (3.11) | [Installing the Red Hat build of OpenTelemetry][otel-install] |
| OCP 4.22 entries | [About the Distributed Tracing Platform][arch], [About Red Hat build of OpenTelemetry][otel-arch] (stubs that point to the standalone docs) |

## Related skills

`rhoai-observability`, `ocp-observability`, `ocp-security-rbac-scc`.

[install]: https://docs.redhat.com/en/documentation/red_hat_openshift_distributed_tracing_platform/3.11/html-single/installing_distributed_tracing/index
[perms]: https://docs.redhat.com/en/documentation/red_hat_openshift_distributed_tracing_platform/3.11/html-single/installing_distributed_tracing/index#configuring-permissions-and-tenants_distr-tracing-tempo-installing
[configure]: https://docs.redhat.com/en/documentation/red_hat_openshift_distributed_tracing_platform/3.11/html-single/configuring_distributed_tracing/index
[arch]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/distributed_tracing/index
[otel-install]: https://docs.redhat.com/en/documentation/red_hat_build_of_opentelemetry/3.11/html-single/installing_red_hat_build_of_opentelemetry/index#install-otel
[otel-arch]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/red_hat_build_of_opentelemetry/index
