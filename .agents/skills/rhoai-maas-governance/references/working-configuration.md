# MaaS working lessons (Stage 040)

Repo-owned lessons for `rhoai-maas-governance` that no manifest comment holds.
What is deployed is in the component READMEs under
`gitops/stages/040-governed-models-as-a-service/`; product behavior is in the
links of `SKILL.md`. Paths below are relative to that directory unless they
start with `stages/` or `scripts/`.

## Database

- Change `maas-db-config` only with `stages/040-governed-models-as-a-service/deploy.sh`.
  The script refuses a Secret that does not match the stored credentials and
  never rotates a password. If the Secret was changed by hand, restart
  `maas-api` in `redhat-ai-gateway-infra` and rerun `validate.sh --functional`:
  readiness can pass while key storage still fails.
- Keep the Service and the StatefulSet of `040-maas-database/` in the same
  sync wave. Otherwise Argo CD waits for Service endpoints that the
  StatefulSet has not created yet.
- The database stays outside a Kueue-managed namespace:
  `040-maas-database/README.md` ("How", "Database namespace and Kueue").

## Gateway and validation

- Readiness is not access. A `Ready` CR, a dashboard listing or a subscription
  list do not prove inference. Acceptance is `validate.sh --functional`.
- Validate the source CR status and a real request, not the names of the
  generated policies and filters; see `rhcl-configure`.
- The tell of the load balancer idle timeout:
  `040-gateway-governance/README.md` ("How", "Load balancer idle timeout").
- A Connectivity Link update can change the generated Wasm or AuthConfig
  schemas. Rerun the functional validation before raising a minimum in
  `OPERATOR_POLICY` in `scripts/lib.sh`; see `rhcl-install`.
- After an OpenShift AI or Connectivity Link upgrade, recheck the schemas
  (`oc explain maassubscriptions.spec`, `oc api-resources | grep -i maas`) and
  the namespace of `maas-api` and `maas-db-config`: a product upgrade moved
  both once.

## Tenant settings and usage telemetry

Red Hat usage data collection (product analytics) is a different thing; see
`rhoai-dsci-dsc-configuration`.

- Owner. `040-maas-platform/tenant-config.yaml` declares `spec.apiTranslation` and
  `spec.telemetry` of the `MaasTenantConfig` `default-tenant`, and `usageMetricsDashboard: false` of
  the cluster `Config` `default`, as server-side-applied fragments
  (`ServerSideApply=true,Validate=false,Prune=false,Delete=false`). `maas-controller` creates
  or adopts both objects and owns every other field; Argo CD owns only the declared ones.
  No hook Job patches them.
- Capture fields. `logs.captureUser: true` is the recorded deviation; it puts user
  identities into the usage logs (Loki) and the CSV export, not into metrics
  (`metrics.captureUser: false`). The other `capture*` values are in the
  fragment, and `040-maas-platform/README.md` ("Telemetry choices") gives the
  reasons.
- Change procedure. Change the fragment and the README together, then run the
  Stage 040 `deploy.sh` and `validate.sh`. The check "MaaS tenant on Praxis with
  API translation and usage-log telemetry; Loki usage dashboards present" reads the
  declared fields; that a request reaches the Usage dashboard with its user needs
  real requests. The usage-log pipeline itself is checked by the Stage 010
  `validate.sh`.
- Tenant naming. The "Enable telemetry" procedure of the guide (3.5) patches
  `tenants.maas.opendatahub.io`, while the same guide lists `Tenant` as
  deprecated and `MaaSTenantConfig` as the holder of the telemetry options.
  The repo declares `maastenantconfigs`. Confirm with
  `oc api-resources --api-group=maas.opendatahub.io` before changing a name.
- Showback, not billing. The guide calls the dashboard data showback, not
  billing-grade metering. The optional showback tabs in `040-showback-demo/`
  are edited as YAML and price the MaaS token counters with its offer catalog.
- Never commit a usage CSV: it holds user identities.
