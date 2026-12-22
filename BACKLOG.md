# Backlog

Open limitations and the evidence needed to understand them. Completed narratives remain in Git history; `tmp/` holds local evidence excluded from Git.

## Stage 140 Migrate with MTA (2026-11-18)

Stage 140 shows a developer-led migration with the MTA 8.3.3 VS Code extension and Developer Lightspeed in agent mode, without Hermes ([Stage 140](stages/140-mta-assisted-migration/README.md)).

- [ ] Rehearse the whole flow as `ai-developer` before the demo: **Migrate to Quarkus** profile analysis, agent-mode fixes with the developer's MaaS key (the 8.3 documentation marks agent mode experimental; on 2026-11-18 it proposed and staged a `pom.xml` fix), `mvn quarkus:dev`, a green pipeline run.
- [ ] Keep the workspace's MTA Core and Java extensions on the locked VSIX files. Che Code installs `DEFAULT_EXTENSIONS` in parallel, so MTA Java's dependencies (`redhat.mta-core`, `redhat.java`) also come from Open VSX and the gallery copies win (`extensions.json` `source: gallery`, duplicate folders, "2 require restart"). On 2026-11-18 the gallery served the locked 8.3.3 and 1.58.0; a newer Open VSX release would replace them silently. `validate.sh --project` checks both versions.
- [ ] Restore the Stage 130 `template-app-migration` Location in `070-rhdh/catalog/all.yaml` after the MTA demo, and return the Stage 130 validator's parked-template warnings to checks ([Operations](docs/OPERATIONS.md#stage-140--migrate-with-mta)).

## Three-team showback demo (Stage 040)

The [showback demo](stages/040-governed-models-as-a-service/showback-demo/README.md) maps three teams to three offerings (shared Qwen, dedicated Mistral, external models) with live dashboards. The retired report pipeline and its qualification records are in Git history at `87aaf9c1`.

- [ ] Deploy the reworked component, mint Marketing's key and run all three load profiles; check every dashboard panel in the browser.
- [ ] Qualify Mistral Small 4 119B NVFP4 on one RTX PRO 6000 (first token, memory headroom, cold load). Served by `040-local-models` since 2026-10-27 with the card's tool-call and reasoning parsers at 262144 context: 812,352 KV tokens (3.1 full-window requests), about 30 GiB host memory, about 10 min weight load; tool calling through MaaS not yet exercised.
- [ ] **Known issue OSSM-15498 (watch):** chained Envoy ext_proc filters can corrupt or truncate request bodies; fixed in Envoy 1.37.1, the gateway runs 1.36.6. The MaaS gateway chains `payload-pre-processing` and `payload-processing`. No workaround; verify after the next OpenShift update (`pilot-agent request GET server_info` on a gateway pod).
- [ ] Accept external showback live: Engineering's load on Claude or GPT-6 Luna must appear in the **Showback 1 · By team** external column at the catalog's list price.

## Stage 070 remaining qualifications

Remaining Stage 070 qualifications: a complete second-persona project-delivery journey; full stateful-service and object-store recovery (encryption-secret escrow, whole-service, SonarQube and TAS restoration; the archive skips object-store data); container-image signing and enforced signed delivery (a promotion policy must enforce the signed predicate type itself: the vendor verifier's `--type` alone accepted a different custom URI); MTA AI and native-agent workflows with a running model; the Developer Hub CD tab (explicit frontend mounting and a supported Argo plugin pair, without broadening the reader role); session transitions (portal popup sign-in produced competing state values; an old platform session's front-channel logout failed on the disabled `openshift` provider). SonarQube SSO grants only `sonar-users` and its SAML has no global single logout. The optional Solution Server stays deferred: its image ships SQLAlchemy 2.1.1 without greenlet ([Troubleshooting](docs/TROUBLESHOOTING.md#mta-83-solution-server-crashes-or-its-agentic-controller-oomkills)).

- **Ingress scope:** five shared namespaces and new project namespaces now have authored ingress boundaries, preserving router/monitoring and necessary Sonar scanner traffic. Live traffic tests are pending. Egress and finer component separation remain separate work; no complete network-isolation claim.

## Refactoring audit 2026-10-15: deferred items

The audit (`tmp/reviews/2026-10-15/REPORT.md`, local) R01-R15 corrections are on main (`d94519c4`..`05ce4def`). Left open:

- **Qualification evidence identity (R06, second half).** Pipeline v13 to v23 (2026-10-26) binds the verdict to its own run (EvalHub tag `run=<pipeline run id>`) and records it on the model registry version. It is not yet bound to the exact deployment (model revision, quantization, runtime image, GPU type); until then Stage 050 stays pending and the verdict is advisory.
- **Full-depth TAP in the risk assessment (blocked on Garak).** The shipped Garak (`0.15.0+rhaiv.6`) sends empty attacks after TAP's first round, so pipeline v20 and later run one round (`depth: 1`). Restore the default depth once a RHOAI release fixes the attacker conversation (TROUBLESHOOTING "Context-Aware Vulnerability Scan Times Out In TAP").
- **Raise with Red Hat: guardrail server rejects `stop` (nemoguardrails 0.24, RHOAI 3.5.2, 2026-10-26).** A chat request carrying `stop` fails with `got multiple values for keyword argument 'stop'` and the server answers HTTP 200 with the text `Internal server error`, so a client cannot tell it from an answer. Pipeline v23 works around it (Garak `suppressed_params: ["stop"]`); the verdict counts that text as unanswered (TROUBLESHOOTING "Guarded Garak Attempts Fail With ...").
- **Raise with Red Hat: EvalHub SDK in the Garak scan image drops `model.parameters` (2026-10-26).** The EvalHub server accepts the field, the scan image's `ModelConfig` has none; pipeline v23 passes the target options as the benchmark parameter `model_parameters` instead.
- **MLflow garbage collection.** Runs and the experiment `model-evaluations` deleted on 2026-10-26 are only marked deleted; their artifacts stay in the MLflow bucket and the experiment name stays reserved until `mlflow gc` runs against the MLflow backend store. Decide whether the demo needs it.
- **EDD latency/throughput tokenizer.** `050-evaluation-content/edd/agentic-coding-latency-v1.yaml` and `-throughput-v2.yaml` load the tokenizer from `RedHatAI/Qwen3.8-27B-INT4` (the same Qwen 3.8 tokenizer as NVFP4). Switching to the NVFP4 repository changes the collections' identity, so it waits for the next collection version.
- **One canonical `secret_writer.py` (R16).** Six Stage 070 copies (`070-devspaces/maas-keys/base`, `070-gitlab`, `070-identity`, `070-mta`, `070-pipelines/gitlab`, `070-sonarqube`) are byte-identical; generate them from one source with a parity check, keeping each component independently buildable.
- **Not pursued by decision:** further hardening beyond the hook-Job baseline in `gitops/AGENTS.md`, per the demo security posture in root `AGENTS.md` ("Security posture").

## Stage 010-060 component review: decisions and remaining work (2026-10-14)

Decided by the owner on 2026-10-14 (findings: `tmp/component-review-20261014/`).

Accepted deviations (kept as is):
- MaaS PostgreSQL uses `sslmode=disable`; plaintext stays inside the database's namespace-scoped NetworkPolicy. Reverse: serving certificate on `maas-postgres`, `sslmode=require` in the `maas-db-config` URI that `stages/040-governed-models-as-a-service/deploy.sh` writes.
- MaaS telemetry `captureUser: true` keeps per-user usage and cost views; user identities are therefore in Prometheus.
- Leader Worker Set stays installed as readiness for multi-node llm-d deployments (all current models are single-node).
- `DISABLE_DSC_CONFIG=true` on the RHOAI Subscription stays: GitOps owns the DSCInitialization and DataScienceCluster, and the operator must not create competing defaults. Documented upstream only; confirm with Red Hat when convenient.
- The token-less read-only MCP server (`060-agent-tools`) keeps its 2026-10-09 design: reachable by any pod, fallback ServiceAccount with `view` in four namespaces and cluster-wide listings. Accepted risk, recorded in the Stage 060 trust boundaries.

Scheduled:
- [ ] Switch `qwen3-8-27b` from a full vLLM `command`/`args` override to `VLLM_ADDITIONAL_ARGS` at the next model change (needs GPUs and re-qualification).

## Default model switch follow-ups (2026-10-13)

`qwen3-8-27b` (Qwen 3.8 NVFP4 on RTX PRO 6000) is the default; Qwen 3.6 is retired. Study: [OPERATIONS](docs/OPERATIONS.md#model-serving-study-and-default-model-2026-10-13).

- [ ] Choose NVFP4 or FP8 for good after the next Hermes migration run (looping behaviour); FP8 is one component away (`040-local-models/components/qwen38-fp8`).
- [ ] Publish the Stage 120 OpenCode scaffold and the Stage 130 golden scaffold (`run-defaults.json` now defaults to `qwen3-8-27b`) to their live repositories; the drift checks flag the difference until then.

## Migration reliability package M-1..M-7 (2026-09-30)

Integrated on `main` (`c9ab129d`, `5280670b`); status per ID in [MIGRATION-IMPROVEMENTS.md](stages/130-ai-autonomous-migration/MIGRATION-IMPROVEMENTS.md).

- [ ] MTA 8.2 fresh repeatability not run locally (host has 7.3); recorded findings are not a fresh execution.
- [ ] Release (release agent): build ws-080 with the typed-repair jar, re-pin its digest (pins, run-defaults, both
  devfiles, RELEASE.md), apply the Stage 040 gateway headroom first and observe it, publish platform and golden,
  bounded preflight without an isolation campaign.

## Stage 130 harness follow-ups (v25–v28)

Scope and per-item evidence status: [MIGRATION-IMPROVEMENTS.md](stages/130-ai-autonomous-migration/MIGRATION-IMPROVEMENTS.md) (source-level unless marked live).

- [ ] V26-4: report actual verification, retries, assistance, requests, tokens
  and elapsed time from existing records. v26 was frozen at 12/36 cards; the
  scripted report (run-report Reliability) needs a copy of the preserved board.

Subsequent feature package (V26-1 with V26-2), not scheduled for a numbered run:

- [ ] Execute two qualified repairs deterministically inside existing M3 scopes:
  selected repository CDI exposure and handler URI parameter translation.
- [ ] Qualify recipes with before/after, no-change, idempotence, type-resolution,
  scope and real behavioural checks; preserve native review and acceptance gates.
- [ ] Recipe-specific V26-4 reporting ships with the executor.
- [ ] Deferred pending measurements (V26-5): analysis reuse with complete cache
  invalidation.

- [ ] The K2 number-only repeat check is withdrawn (digit masking and equal output tails
  refused distinct source files and expanding reads). Runtime exact-call and
  unchanged-cycle protections remain. **Retained, for the architect's decision:** the
  narrow G1 rule the review permitted, which refuses only a PROVEN duplicate observation:
  the same recognized read-only query four times, differing only in the name of the scratch
  file it writes, with known exits, equal complete outputs and no edit between (the v28
  `t_564dfeaa` shape, 213 calls; the runtime counts a renamed scratch file as new
  output). Anything unproven is allowed. Evidence: `k2_selftest.py`
  duplicate_observation_checks, including the loop-root-cause change's counterexample
  cases; runtime retry-path check `tmp/v26-corrections/g-corrections/`.

- [ ] Residual model repetition is not qualified as fixed. The installed Qwen request
  profile serializes the published non-thinking sampling values. In a four-request
  same-profile probe, both original and both reformatted saved Root contexts repeated
  the empty search (284,177 tokens). Rendering alone did not solve that case; its
  missing Servlet translation must be distinguished from model capability. The
  documented first-action delivery correction was added after this probe. No production
  thinking switch, retry increase or new guard follows from this result. Evidence:
  `tmp/model-loop-root-cause-20260929/REPORT.md`. Qualify the actual completed task
  with its current recipes before claiming fewer loops or approving a model change.

Still open (not blockers of this package's source work):

- [ ] Live evidence for the v26 correction package (A Servlet redirect guidance, B native retry context, C command-status integrity, D audit under shortened log display; commits on `main`) comes only from a run on a golden that carries it.
- [ ] Evidence gaps kept from v26: preloaded skill text is not corroborated from the
  session store; `test_stall_guards` and `test_cli_preloaded_skills` were not run for
  0015/0016 (missing local dependencies).

Deliberately not planned (architect rulings, 2026-09-29):

- No guard for slow walks that yield a genuinely new line per call (v25 User run
  50: 18.9M input tokens). It stays an efficiency observation with no per-card
  cost bound; the causes (clipped text, no selectors) are fixed.
- No model-profile switch. The screen was inconclusive: 24 requests attempted,
  13 responses, 11 HTTP 429. A task-level comparison on the corrected harness is
  separate work.

Licensing stays within the existing boundary: adopt eligible open-source
components under their licenses; avoid proprietary or restricted dependencies,
or independently implement similar behaviour from public contracts. Do not copy
restricted implementation code. No live overlay, isolation campaign, additional
scheduler, retry-budget increase, acceptance waiver or parallel M3 execution is
authorized by this plan.

## Open migration gaps

- [ ] Live Hermes board, M4 packaging, startup and parity on a migrated application, and the decided PostgreSQL. The application does not build yet.
- [ ] Product defects due at M4 parity: source override fragments' column-name JPQL, which Hibernate 7 rejects; the generated DTO's required `pets`; the `errors` objectName `OwnerDto` versus `ownerDto`.
- [ ] V17 follow-ups: a separator glued on both sides of an allowed path is still refused by K2 (fail-closed); a fragment unit's functional debt is recorded but the owner is not re-opened automatically; the V17-4 source generator is qualified only at openapi-generator 5.2.1 / 7.25.0; runtime proof of the null-Location and body cases was not run.
- [ ] Type-reference edges are in the golden (`type_refs` on destination type rows; regressions in `dest_model.test.py` and `worklist.test.py`). Not measured on a live partial tree. Still out of scope: dynamic entry points, reflection and `Class.forName`, annotation class literals, generated roots as modeled roots, and source-extractor intersection coverage.
- [ ] A packaging repair that exposes the next locatable cause should continue in the same card when that cause is a file of this tree. An unlocatable, set-wide or decision-shaped cause stays parked.
- [ ] A loop card that blocks without a verdict must leave the product tree as it found it: revert unaccepted edits in the write set, and refuse a block while paths outside `verification/` differ from HEAD.
- [ ] Automatic fragment-set handling is not implemented. The complete fragment-contract set must be derived and sealed from the type model, with one family identity, before automatic dispatch resumes. An incomplete type model yields unknown, never an invented set.
- [ ] Specimen independence remains required ([SOLUTION-ARCHITECTURE.md §2.1](stages/130-ai-autonomous-migration/SOLUTION-ARCHITECTURE.md)). PetClinic is the proving application. Build/start/reset, corpus derivation, behavioural qualification, guidance and executable invariance checks are still open. A text scan for application names is not proof.
- [ ] Coolstore cart stops at M2 (2026-10-27, run `coolstore-cart-smoke4`, golden `cf28aeca`). M1 is green: the cart ships no OpenAPI document, so no scenario corpus is derived and all 7 entry points stay unverified. M2 bootstrap refuses `BOOTSTRAP_BLOCKED` (52 blocks) because the golden's only `decisions.yaml` is the PetClinic decision set: 41 retired source paths and 9 decided repairs that do not exist in the cart, an unmapped `spring-boot-starter-jersey`, and `@EnableFeignClients` on the main class. Needed: a cart decision set and a factory that selects the decision set by specimen.
- [ ] Measurement trust for outcome-board runs is `cooperative-receipts`: worker-produced build, test and parity evidence is trusted subject to binding checks. That is not independent verification. See [OUTCOME-BOARD-CONTRACT.md](stages/130-ai-autonomous-migration/OUTCOME-BOARD-CONTRACT.md).
- [ ] **WP6 live retirement is not measured.** Retire mode is authored on `19469a5d` and reverted on main by `915242c1`, so Argo CD cannot publish it before review. It removes the run's delivery PipelineRuns and pods, then `project-<run>` through its own finalizer, then `<run>-dev`, each ownership-checked by exact name. The tombstone names the kept repository. The admission policy `retired-migration-run-project` refuses recreation. Still required: one live retirement of a disposable run, and a security review of the cluster-wide delete grant `migration-run-retire-project`.
- [ ] Report the MTA 8.2.1 dependency-JSON defect to Red Hat support or upstream Konveyor. Draft: `tmp/v24-preparation/wp5-rescan/UPSTREAM-BUG.md`. YAML-only output and `--mode source-only` were not chosen.

Deferred from the v13 release, still not done: one bounded diagnostic action on an unproven handoff; attaching the source's own sort call (needs call-argument literals); upstream identical-cycle halt and a per-poller deadline; auto-generation when generated output is missing (`RESPONSE_TYPE_UNRESOLVED` today); producer regrouping.

Compatibility objectives (`loop.compatibility_objectives: v1`) and plan semantics v1 are selected for new runs and covered by the current tests. The measured PetClinic cases are in `tmp/v21-run/m3-partition-comparison/CASES-REPORT.md`. rgctl was not adopted.

## Product support watch items (RHOAI 3.6)

- [ ] Confirm whether governed model access, dashboard discovery, subscription assignment, API keys, quotas, rate limits, token limits and usage visibility are GA or a preview for the target release.
- [ ] Confirm whether `ExternalModel` and external inference through the same MaaS subscription are supported enough to drop any remaining upstream coexistence assumption.
- [ ] `qwen3-8-27b` (RedHatAI NVFP4, and the prepared FP8) is local compatibility, not a Red Hat validated-model-matrix row; the RTX PRO 6000 appears in Red Hat AI 3.5 supported accelerators but in no quantization table. Do not relabel a passing local inference test as validation.

## RHOAI 3.6 upgrade (prepared 2026-12-21)

RHOAI 3.6 is GA; the platform runs `stable-3.5` (Git baseline tag `rhoai-3.5-stable`). On `main` every hook and script pins the DataScienceCluster v2 API (the fresh 5.0 baseline branch moves to v3, below); `main` also keeps the IPP dataplane, and restarts Connectivity Link on `MissingDependency`. The channel change itself is a separate change made in the upgrade window.

- [ ] Pre-flight on the live cluster: `rhai-cli lint --target-version 3.6.0`, the 3.6 channel name in the `rhods-operator` package manifest, and the RHCL 1.5 channel and the Authorino, Limitador and DNS operator versions it brings (the 3.6 MaaS prerequisites recommend RHCL 1.5.1; RHCL 1.5 runs the Limitador operator in the RHCL namespace).
- [ ] Upgrade window: a known 3.5 to 3.6 issue can set AI Hub, the dashboard and Feature Store to `Removed`. Scale `deployment/rhods-operator` in `redhat-ods-operator` to 0 and stop automated sync on `010-rhoai-platform` before approving the new channel, then check `aiHub` and `dashboard.standard` are `Managed`.
- [ ] **Security finding (3.6 known issue):** token rate limits are not enforced on `/v1/messages` and `/v1/responses`. MaaS models here are published on `/v1/chat/completions`; do not publish a model on either path while the issue is open.
- [ ] Recheck on 3.6: the garak-kfp dashboard model authentication (Red Hat support: fixed in 3.6 by the form rework; then start garak-kfp from the listed model and simplify the 050-model-qualification README), EvalHub with the MLflow route CA, and the MCP Lifecycle Operator network policy for each MCPServer.

## OpenShift 5.0 and RHOAI 3.6 fresh baseline (branch `refactor/ocp50-rhoai36-baseline`, 2026-12-21)

A fresh deployment on a pre-provisioned OpenShift 5.0 cluster, with operators on Automatic approval and the platform declared in Git. The cluster's `.env` sets `GIT_REPO_BRANCH` to the branch until every stage validates; then the branch merges to `main`. Done on the branch: GPU nodes from four AWS MachineSets in Git (`020-gpu-machinesets`; `deploy.sh` copies the provider fields of each zone's CPU worker MachineSet, Argo CD ignores the replica count; no `deploy.sh --gpus`), NVIDIA's standard GPU label and taint, queues sized from the nodes found, no community NVIDIA console plugin; MaaS on its 3.6 defaults (the tenant on Praxis with API translation, tenant telemetry and the product usage dashboard declared in Git, no enablement, Authorino-certificate or route-access hook Jobs, no showback metering build, the Gateway listeners admitting namespaces by name, the controller's default llm-d scheduler); channels re-baselined to the 5.0 catalog, no `startingCSV` and no InstallPlan approvers, storage, sizing, certificate and credential gates checked as capabilities, and the DataScienceCluster and dashboard configuration declared once in Stage 010.

- [ ] Deploy every stage on the fresh cluster and run each `validate.sh`; nothing on the branch is validated against a live cluster yet.
- [ ] Confirm Connectivity Link 1.5 supports OpenShift 5.0 in its support matrix before the demo; the 5.0 catalog ships `rhcl-operator` `stable-1.5` (1.5.2).
- [ ] Service Mesh stays on `stable-3.4`, the version the Connectivity Link 1.5 matrix lists; the 5.0 catalog also offers `stable-3.5`. Move only when the matrix lists 3.5.
- [ ] The Developer Hub `Backstage` CR, app config and dynamic plugins are still the 1.10 configuration on the `fast-2.1` operator (work package 5).
- [ ] Developer Hub 2.1: recheck whether `maxSurge: 0`, the wait-for-SSO init step and `NODE_EXTRA_CA_CERTS` are still needed once the 2.1 `Backstage` CR and plugin sources are in place.
- [ ] **Stage 070 hostnames as deploy-time patches (not done).** The CheCluster allowed sources, the agentic DevWorkspace origins, the GitLab, Developer Hub and MTA ConsoleLinks, the Securesign OIDC issuer and the MTA AI endpoint are placeholders in Git that Sync hooks patch with live Route hosts. `gitops/AGENTS.md` prescribes Kustomize patches on the Applications from `stages/070-advanced-app-platform/deploy.sh` instead, computed from the cluster apps domain and the Keycloak and MaaS hosts. Do it together with the next item, and drop the matching `ignoreDifferences` and hook steps.
- [ ] **MTA `IdentityProvider` in Git (not done).** `configure-mta-platform-sso` registers the `mta-hub` client, writes `mta-idp-client-secret` and applies `IdentityProvider/platform-sso` with the live Keycloak issuer. The CR can move to Git once its issuer arrives as a deploy-time patch (previous item); the hook keeps the client, its secret and the hub restart.
- [ ] Move the Vertical Pod Autoscaler operator (`070-mta/controller-sizing/`) into its own component; it sizes only the MTA agentic controller (`agentic-controller/manager`: requests 256–512Mi, limits 512Mi–1Gi, `Recreate`), whose 128Mi default is below its observed ~147Mi start peak.
- [ ] Dev Spaces 3.32: confirm in its documentation whether the default Open VSX registry and the release UDI image can replace `pluginRegistry.openVSXURL: https://open-vsx.org` and the pinned UDI in the workspaces; the workspaces' extensions come from that registry.
- [ ] GitLab now runs on Red Hat PostgreSQL 18 (`rhel9/postgresql-18`, GitLab 19 needs 17 or 18) instead of the docker.io `postgres` image: check live that the first migration creates `pg_trgm` and `btree_gist` as the database owner, and that the Stage 070 GitLab release and restore steps in Operations still apply. An existing GitLab does not carry over: the Red Hat image reads `/var/lib/pgsql/data`, not the old `pgdata` directory on the same claim. Before this reaches a cluster with GitLab data (when the branch merges into `main`), back up and restore the database into the new container, as Operations describes.
- [ ] Check live that Argo CD's server-side apply of the TektonConfig `pruner` and `pipeline.coschedule` fields (`070-pipelines/operators/tektonconfig.yaml`) stays in sync with the operator, and that the narrowed hook keeps the other `spec.params` entries.
- [ ] **OpenShell from the RHOAI 3.6 release (not done).** `060-openshell-runtime` still runs the NVIDIA development build (commit `12cec59bf`, upstream PR 4150) rendered from the ghcr.io chart, with the Agent Sandbox operator on `preview-0.9`. RHOAI 3.6 ships OpenShell as Technology Preview through a release-matched installer: the gateway and the dashboard as Helm releases with registry.redhat.io images by digest, PostgreSQL, an OIDC provider, and the Agent Sandbox operator `stable` (1.0.1 in the 5.0 catalog); the RHOAI operator does not manage it. Source: `red-hat-data-services/openshell` branch `rhoai-3.6`. The release digests and the installer values need the 3.6 OpenShell documentation (the `red-hat-documentation` MCP server, after sign-in). Then remove `render.sh`, `post-render.sh`, the chart patches, the ghcr.io images, the macOS CLI step, the startup barrier Job and `deny-direct-sandbox-router`, and qualify with `sandboxes/qualify.sh`.
- [ ] **OpenShell realm fully in Git (not done).** `060-openshell-identity` imports the realm, then `deploy.sh` adds the OpenShift broker, the clients and the two personas through the admin API. A `KeycloakRealmImport` applies only when it creates the realm, so moving them into it needs `spec.placeholders` from Secrets that `deploy.sh` writes first: the broker and client secrets, the API server URL and the personas' OpenShift UIDs. The script would keep the generated secrets and the cluster-scoped `OAuthClient`. Security-sensitive (OAuth and identity): do it with a live Keycloak to prove the login.
- [ ] Check live on 3.6 that the qualification pipeline's verdict step reaches the model registry API (`demo-registry`, port 8443) without the `demo-registry-qualification-pipeline` NetworkPolicy, removed on the branch. If the operator's `demo-registry-https-route` policy still admits only the router and generated namespaces, restore it from `73bff9de`.
- [ ] Stage 060 RoleBindings now name the groups `rhods-admins` and `rhoai-developers` instead of the persona users: check live that `stages/060-agent-runtime-and-agentops/validate.sh` (`oc auth can-i --as=ai-admin`, `--as=ai-developer`, no `--as-group`) still passes, i.e. that impersonation resolves the personas' OpenShift Group membership.
- [ ] Hook Jobs: all 36 now carry the `gitops/AGENTS.md` baseline (restricted `securityContext`, `resources` 256Mi/1Gi, `activeDeadlineSeconds`, `backoffLimit`, `HookSucceeded`) and run `registry.redhat.io/openshift5/ose-cli-rhel9` (v5.0.0, RHEL 9; it ships `python3`, `curl`, `openssl` and the base tools, but no `jq`, which no hook uses). Check live that every hook completes under these limits. About 15 hook scripts still call `oc` without `--request-timeout`; their `activeDeadlineSeconds` bounds them. The Stage 130 golden `run-defaults.json` still names the 4.x `ose-cli` digest for run provisioning.
- [ ] **Documentation map at the new releases (not done).** `python3 .agents/tools/check-doc-links.py --report` fails on PIN-MISMATCH for `rhoai` (3.6 vs map 3.5), `ocp` and `monitoring_stack` (5.0 vs 4.22), `odf`, `rhcl` (1.5 vs 1.4), `ocp_devspaces`, `ocp_pipelines`, `openshift_gitops` and `rhdh` (2.1 vs 1.10). Moving each family needs every anchor checked at the new version through the `red-hat-documentation` MCP server (docs.redhat.com refuses direct fetches): run `--upgrade <family>` per family, rewrite the links, check each anchor, then set `docs_version` and `reviewed`. The MTA and Developer Hub pins now read the Subscription channel (`stable-v8.3`, `fast-2.1`), because the Subscriptions have no `startingCSV`.
- [ ] The 3.6 DataSciencePipelinesApplication has no MLflow plugin CA bundle or default-experiment field (`spec.mlflow` holds only `integrationMode` and `injectUserEnvVars`), so the pipeline-server hook keeps the custom server config (`insecureSkipVerify`, experiment `models-onboarding`) and creates the DSPA from the generated bucket. Recheck on the next release.
- [ ] Stage 050 instantiates the evaluation vLLM runtime from the cluster's `vllm-cuda-runtime-template` (image and runtime version passed as a Kustomize patch by `deploy.sh`); check live that both evaluation models start on that image.
- [ ] Retest on 3.6 and remove what is fixed: the EvalHub restart after MLflow in the Stage 050 `deploy.sh`, the EvalHub MCP tenant environment, the guardrail ConfigMap and CA rendering workaround (3.5.2 mount bug), and the runtime `pip install` in `lighteval-coding` (needs a 3.6 lighteval image that starts cleanly).
- [ ] The DataScienceCluster reports `Ready` only after Stage 040: Kueue (Unmanaged) needs the Stage 020 operator and the AI gateway needs Connectivity Link from Stage 040. Stage 010 checks its own components (`DashboardReady`, `WorkbenchesReady`, `MLflowOperatorReady`); Stage 040 checks the overall condition.
- [ ] **Workaround (COO 1.5.7 write authorization):** `010-rhoai-platform` binds the Cluster Observability Operator editor ClusterRoles to the service accounts of `redhat-ods-applications` and `redhat-ods-operator` in `redhat-ods-monitoring`, because COO's `authorize-cr-writes.observability.openshift.io` policy refused the ServiceMonitor and PersesDashboard writes of four RHOAI 3.6.0 controllers (`odh-observability`, the pipelines operator, the KServe module, the MaaS controller), and adds the Role `rhoai-coo-servicemonitor-bearertokenfile` because two RHOAI ServiceMonitors read `bearerTokenFile`, which no COO role grants. Check live that DSCI `ProvisioningSucceeded` and DSC `KserveReady` turn True, and whether RHOAI writes COO resources outside that namespace or deletes them (the bound roles grant no virtual `delete` on MonitoringStacks and ServiceMonitors). Remove the Role and RoleBindings when an RHOAI release grants the permissions to its controllers or moves its ServiceMonitors to `authorization.credentials`.
- [ ] Check live that the 3.6 AI Hub component (`aihubs.components.platform.opendatahub.io/default-aihub`) owns the `model-catalog` Deployments in `rhoai-model-registries`, as the Stage 030 `catalog_component` check expects.
- [ ] Check live that the Stage 020 GPU MachineSets come up: `deploy.sh` derives the provider fields from the 5.0 worker MachineSets (including the `machineconfiguration.openshift.io/osstream` label), `gpu-rtxpro6000-a` and `gpu-l40s-a` each reach one Ready node, and GPU Feature Discovery labels them `NVIDIA-RTX-PRO-6000-Blackwell-Server-Edition` and `NVIDIA-L40S`. If zone `a` has no `g7e.2xlarge` capacity (`InsufficientInstanceCapacity` on the Machine), scale `gpu-rtxpro6000-a` to 0 and `gpu-rtxpro6000-b` or `-c` to 1, then re-run `deploy.sh` to re-size the queues.
- [ ] On RHOAI 3.6, check whether the built-in DCGM scrape (`spec.monitoring.metrics.builtinDCGMScrapeEnabled`, on by default) feeds `accelerator_gpu_utilization` to the LLM Utilization dashboard. If it does, remove the `accelerator-gpu-utilization` ServiceMonitor in `020-nvidia-gpu-operator/rhoai-monitoring/`.
- [ ] The NVIDIA DCGM console dashboard still queries pre-4.9 metric names, so the custom DCGM metric list and the legacy-name rule stay with it. Remove all three when NVIDIA publishes a dashboard for the 4.9 names.
- [ ] Check live that MaaS runs on Praxis: `MaasTenantConfig/default-tenant` has no payload-processing annotation and the declared `apiTranslation` and `telemetry` fields; `payload-processing` and `payload-processing-external-model` pods run; a Qwen chat completion, a GPT-6 Luna call and a `claude-sonnet-5-5` call through the OpenAI Chat Completions API each answer with usage; `authorized_hits_total` counts tokens per subscription and model; the product **Usage** dashboard (`dashboard-3-maas-usage-admin`) appears. The external-model ExtProc egress rule in the Gateway's AdminNetworkPolicy assumes its pods are `app=payload-processing-external-model` on TCP 9004 in `models-as-a-service` (from the 3.6 `ai-gateway-controller` source). External models must stream incrementally and appear in `authorized_hits_total` with their model label (formerly IPP-buffered and unlabelled).
- [ ] On Praxis, an Anthropic model returns HTTP 400 for `response_format`, `frequency_penalty`, `presence_penalty` and `logprobs` (RHOAI 3.6 known behaviour). Check that OpenCode, Hermes and the playground send none of them to `claude-sonnet-5-5`.
- [ ] **Known issue RHOAIENG-93709 (EPP configuration collision):** a second local model on the shared `api` listener gives the Qwen route the other model's endpoint picker ([Troubleshooting](docs/TROUBLESHOOTING.md#qwen-calls-through-maas-hang-then-return-503)). Workaround: per-model Gateway listeners (`qwen3-8`, `mistral-small4`) whose hostnames the Stage 040 `deploy.sh` patches in, plus the AWS load-balancer idle-timeout annotation and the fixed internal ClusterIP. Fixed upstream by istio/istio#61601 (watch openshift/cluster-ingress-operator#1640). Retest on 3.6/OpenShift 5.0: if a path-based route on the shared `api` listener works, remove the per-model listeners and expose the Gateway the reference way (a ClusterIP Service with a serving certificate behind a re-encrypt Route, which forbids listener hostnames).
- [ ] Check live that Authorino serves TLS with the declared Service annotation (`authorino-server-cert`) and that the Kuadrant operator keeps the annotation.
- [ ] Mistral Small 4 needs a second RTX PRO 6000 node. Without one, Kueue holds its pod pending and the showback Marketing offer and the Stage 050 judge have no backend; scale it to 0 as in [Operations](docs/OPERATIONS.md) or scale an RTX PRO 6000 MachineSet to add the node.
- [ ] The `single-node-queue-router` router config offered in the dashboard still uses the `inference.networking.x-k8s.io/v1alpha1` EndpointPickerConfig; the 3.6 default preset uses `llm-d.ai/v1`. Check that a model deployed from the dashboard with it starts its scheduler, or move it to the 3.6 form.
- [ ] Option, not planned: the 3.6 logs-based MaaS usage dashboards (Technology Preview) need the Loki operator, an object bucket and `spec.monitoring.usageLogs` on the DSCInitialization. They would give per-request cost; the demo uses the metrics-based dashboard and prices tokens from the offer catalog.

## Workarounds still required

A workaround entry says what the workaround does, why it is needed, which files hold it and the condition that removes it. A comment in the implementing code names its entry. When a workaround goes, remove the entry and put the date and the validating evidence in the commit message.

- [ ] **MaaS gateway memory growth.** `040-gateway-governance/gateway/configmap-maas-gateway-resources.yaml` reserves 1 GiB and limits the gateway to 2 GiB after a 912 MiB observation under the old 1 GiB limit. Observe memory on the fresh cluster; the cause of sustained growth is not established, so do not claim the extra capacity fixes a leak.

- [ ] **RHOAI Prometheus resources set on the MonitoringStack, outside Git** (2026-11-06). The RHOAI 3.5 *Managing OpenShift AI* guide documents `spec.monitoring.metrics.resources` (`cpulimit`, `cpurequest`, `memorylimit`, `memoryrequest`) on the DSCInitialization, but operator 3.5.2 prunes it as an unknown field (DSCInitialization v1 and v2 and the `Monitoring` resource only carry `exporters`, `replicas` and `storage`). At the default 1 CPU / 512Mi the showback tabs' parallel queries queued and hit the 2-minute query timeout, so `MonitoringStack data-science-monitoringstack` is patched by hand: Prometheus 4 CPU / 2Gi (requests 500m / 512Mi), Thanos sidecar 4 CPU / 512Mi (raised from 1 CPU on 2026-11-09, when it was throttled in 78% of CFS periods during a tab load). The operator keeps the patch, but a fresh deploy loses it: reapply as in [Troubleshooting](docs/TROUBLESHOOTING.md#showback-tabs-load-slowly-or-time-out). Raise the documentation and API mismatch with Red Hat; move the values into `010-rhoai-platform/dsc-init.yaml` once the field is accepted. RHOAI 3.6 still has no resources field in the DSCInitialization monitoring spec (checked in the `rhoai-3.6` operator source, 2026-12-21).
- [ ] **RHOAI Tempo resources set on the TempoMonolithic, outside Git** (2026-11-13). The operator generates `TempoMonolithic data-science-tempomonolithic` with 1 CPU / 256Mi, and the DSCInitialization `traces` section has no resources field. On 2026-11-12, the model-server spans of a Stage 050 qualification run (thousands of `llm_request` spans in the bare Garak scan) put Tempo into an OOMKilled restart loop, replaying the same WAL block each time. It is patched by hand to 1 CPU / 2Gi (requests 100m / 512Mi). It uses about 430Mi at rest. The operator keeps the patch, but a fresh deploy loses it: reapply as in [Troubleshooting](docs/TROUBLESHOOTING.md#platform-tempo-restarts-in-a-loop-oomkilled). Raise the missing field with Red Hat. RHOAI 3.6 still has no resources field in the DSCInitialization monitoring spec (checked in the `rhoai-3.6` operator source, 2026-12-21).
- [ ] **`kserve_vllm:*` rename for the Stage 050 InferenceServices** (2026-11-12). The operator-generated Models dashboards (`dashboard-1-model`, `dashboard-1-model-admin`) read `kserve_vllm:*`, the prefix only the llm-d PodMonitor `kserve-llm-isvc-vllm-engine` adds; the platform's `<model>-metrics` ServiceMonitors for vLLM InferenceServices produce `vllm:*` only (RHOAI 3.5.2), so ServiceMonitor `evaluated-models-vllm-dashboard` scrapes the same Services a second time and renames the series. Remove it when the platform prefixes InferenceService metrics itself or the candidates move to `LLMInferenceService`; `stages/050-model-evaluation/validate.sh` fails as soon as a second job delivers `kserve_vllm:*` for the same pod, because the dashboard would then count every request twice. Raise the gap with Red Hat ("Managing OpenShift AI" 12.2.6.1 lists `kserve_vllm:*` as the vLLM runtime prefix without that limit).
- [ ] **OGX component status refresh CronJob** (2026-11-19, `040-genai-studio/ogx-status-refresh/`). The RHOAI 3.5.3 OGX module controller sets `Degraded` on `default-ogx` from OGXServer health only when it reconciles the component and does not watch OGXServers, so every lab start leaves `default-dsc` degraded on `ogx` for hours. The CronJob annotates `default-ogx` once the named OGXServers are healthy. Raise with Red Hat (watch OGXServer status, or requeue while Degraded); remove the CronJob once a release fixes it. Diagnosis: [Troubleshooting](docs/TROUBLESHOOTING.md#datasciencecluster-stays-degraded-on-ogx-after-a-cluster-resume).
- [ ] **Gen AI playground workarounds** (`040-genai-studio`): the guardrail adapter (RHOAIENG-83465, the 3.5 server refuses inline configs) and the GPT-6 Luna custom endpoint (RHOAIENG-90257, the backend writes a provider-level `max_tokens`). Recheck both on 3.6, where the rhoai-3.6 server accepts inline guardrail configs again, and remove what is fixed.
- [ ] **Connectivity Link restart on `MissingDependency`** (2026-12-21, `kuadrant_dependencies` in `stages/040-governed-models-as-a-service/deploy.sh`). An RHCL operator that starts before its dependencies never enforces the MaaS policies, and requests without a key get HTTP 200 (RHOAI 3.6 known issue on RHCL 1.4.3 and 1.5.0). Remove when an RHCL release re-checks its dependencies.
- [ ] **ExternalModel credential Secret label** `inference.llm-d.ai/ipp-managed=true` (formerly `inference.networking.k8s.io/bbr-managed=true`).
- [ ] **Community Grafana CRDs** may remain after the custom Grafana stack was removed. They are not active MaaS architecture unless Grafana custom resources reappear.

## Known limitations

- [ ] GPUaaS dashboard metric names need live confirmation. Stage 020 warns rather than fails when DCGM or Kueue names differ.
- [ ] Full llm-d autoscaling and disaggregated prefill/decode are not implemented. The demo serves one model per GPU (one RTX PRO 6000 by default), and the installed `LLMInferenceService` `v1alpha1` CRD does not expose `spec.scaling`.
- [ ] Single-endpoint body-based multi-model routing (agentgateway / GAIE) is not implemented.
- [ ] Gen AI Playground uses one MaaS request token per call path. Models that appear together need one consumer subscription.
- [ ] The AI asset endpoints dropdown lists every namespace where the user has RBAC, including Dev Spaces namespaces.
- [ ] Dashboard workspace and editor creation is not atomic. The duplicate guard stops a second seat; it does not reconstruct a missing editor. Recover a partial creation under the original run name. See [TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md).
- [ ] llm-d router-scheduler pods carry the modelcar and no `ephemeral-storage` request, so two of them can fill one 100Gi worker. `scheduler.template` affinity and a namespace `LimitRange` were tried and reverted. Remaining options: bring-your-own endpoint picker, or larger CPU-worker disks.
- [ ] Ingress ELB idle timeout (`classicLoadBalancer.connectionIdleTimeout: 1h`) is cluster-local and must be reapplied on a fresh cluster.
- [ ] Kuadrant recreates `kuadrant-limitador-monitor` about every 10 minutes, which gaps the Usage dashboard.
- [ ] Argo CD has twice applied a new SHA while rendering stale manifests. The recovery recipe is in troubleshooting; the cause is not identified.
- [ ] The MaaS-owned CronJob `maas-api-key-cleanup` (`redhat-ai-gateway-infra`, created by `Config/default`) leaves one `DeadlineExceeded` Job after most lab starts: its 60-second `activeDeadlineSeconds` runs out while the pod is still starting. Later runs succeed. It is operator-managed, so it is not changed in Git (2026-11-10).
- [ ] OpenShift Lightspeed 2.0.1 has one default provider and no failover; its readiness probe calls that model, so a parked Qwen stops the console assistant until `stages/040-governed-models-as-a-service/lightspeed/select-model.sh nemotron` is run (manual, by decision 2026-11-12). GPT-6 Luna cannot be the fallback: the `rhoai_vllm` provider always sends `top_p` (Luna: HTTP 400) and the `openai` provider uses the Responses API, which the Luna MaaS route (`openai-chat`) does not serve. Revisit when the OLSConfig exposes failover or Chat Completions for the `openai` provider.

## Planned

- [ ] Rewrite the Stage 010–040 sections of `docs/OPERATIONS.md` and `docs/TROUBLESHOOTING.md` from a fresh-environment deployment. Carry current MaaS quirks.
- [ ] TechDocs for Developer Hub reflecting the current stages (Kilo Code, OpenCode, spec-kit).
- [ ] Red Hat UDI-based `ai-tools` image. Until then, Stage 070 sets Java 21 at workspace start. The digest-pinned `quay.io/che-incubator/cli-ai-tools` image stays.
- [ ] Re-evaluate Cline if a release adds SDK file-based provider config. Kilo Code 7.4.8 is the IDE assistant.
- [ ] Remove stale `.continue` templates from the external `coolstore-inventory-service` repo.
- [ ] Parameterize cluster-specific values for a second cluster.
- [ ] `reset-coolstore-demo --prune-quay` for accumulated image tags.
- [ ] Reset stale-golden guard: `--golden <sha>` and a warning when `golden` is not the last blessed baseline.
- [ ] Kilo codebase indexing against `granite-embedding-english-r2`.
- [ ] Dev Spaces `devspace-ai-tools-init` via `mount-on-start`, including the GitOps `agentic-coolstore` DevWorkspace. Do not half-land it.
- [ ] Tekton Chains signed provenance on `app-push`, signing with the existing Securesign instance (`070-pipelines/signing/securesign.yaml`).
- [ ] Developer Lightspeed overlay for Developer Hub, after a live LCS-to-MaaS protocol check.
- [ ] Trusted-delivery stage: SLSA, sigstore, SBOM and TPA for the migrated app, after a concrete pipeline and validation path exist.
- [ ] `GITHUB_OWNER` substitution so a fresh environment is not tied to `adnan-drina`. Land as one change after the fork step is documented.
- [ ] Per-user MaaS subscriptions. `ai-developer` and `ai-admin` currently share one key set.
- [ ] Pick one scaffold source of truth so `scaffold-repo/` cannot drift from the live golden unnoticed. Stage 070 validate warns on drift.
- [ ] Quarkus MCP doc search needs a container runtime the workspace SCC does not allow. Core MCP tools stay workspace-local.
- [ ] MTA Hub custom migration target stays out of scope until the Hub joins the demo flow.
- [ ] Monolith extraction of one bounded context stays deferred. Stage 130 is in-place migration of a pinned specimen (PetClinic REST, Coolstore cart).
- [ ] Workspace pods can fail the API for roughly the first three minutes of a pod's life. The next fresh start should log seconds-since-start at the first HTTP 200 before changing the poll.
- [ ] `quarkusio/quarkus-skills` (`migrate-spring-to-quarkus`) is a candidate install for the migration workspace. Not installed.

### Stage 060 Agent Runtime and AgentOps

- [ ] Stage 060: full-stage `validate.sh` acceptance, Stage 070 workspace and portal integration, and MCP Gateway governance remain open; both agents' MaaS keys were due for rotation by 2026-11-08: confirm they were rotated.

### Deferred optional MCP Gateway

- [ ] Optional RHCL MCP Gateway stays out: the tested 0.7.1 port-wide filter changed an unrelated health request 200→404, and a two-listener candidate failed MCP initialization (HTTP 500). Revisit only with a concrete consumer and an independently qualified topology; never attach the filter to the shared model Gateway.

### Claude Sonnet 5.5 and the gateway token-metering limitation (2026-10-09)

Claude Sonnet 5.5 is bound to Anthropic Messages (`apiFormat: messages`, `path: /v1/messages` in `040-external-models/claude-sonnet-5-5.yaml`); clients call OpenAI Chat Completions and Praxis translates. On RHOAI 3.5.1 with Connectivity Link 1.4.3 (wasm-shim 0.14.2) the gateway held any response without `usage.total_tokens` until the client timed out (Kuadrant/wasm-shim#425, fixed upstream in 0.14.3). Open items:

- Re-test on Connectivity Link 1.5 that Messages responses, error responses and SSE streams whose usage precedes a trailing empty chunk close normally and are metered, with the AuthPolicy `x-api-key` CEL predicate (fixed upstream 2026-09-11) and the stream-usage-enforcer ordering for Messages streaming.
- Intermittent fast `503 upstream_reset_before_response_started` on reused provider connections (OpenAI and Anthropic); Istio default retries exclude `reset` and the DestinationRule is controller-owned.
- Raise with NVIDIA/Red Hat (verified 2026-10-15): the GPU operator's `nvidia-dcgm-exporter` PrometheusRule records `accelerator_memory_used_bytes = DCGM_FI_DEV_MEM_COPY_UTIL` (a utilisation percentage) and `accelerator_memory_total_bytes = DCGM_FI_DEV_FB_TOTAL` (MiB), so cluster-monitoring memory panels built on those names show wrong units. The Stage 020 RHOAI-side ServiceMonitor no longer copies them.
- Raise with Red Hat (observability 3.5.1, verified 2026-10-09): the LLM Utilization dashboard queries `accelerator_gpu_utilization` on the RHOAI datasource, which the generated collector DCGM job never delivers (it also drops `nvidia_gpu_utilization_ratio`), mitigated here by the Stage 020 ServiceMonitor `accelerator-gpu-utilization` (see the 3.6 built-in DCGM scrape check); the LLM Performance dashboard queries `kserve_vllm:time_per_output_token_seconds_bucket`, absent from vLLM 0.24 (`inter_token_latency_seconds` exists); the LLM Traffic error rate relies on scheduler metrics whose ServiceMonitor uses Secret authorization that the collector's target allocator drops; the `maas-api-metrics` PodMonitor references a `metrics` port the pod lacks; the `maas-controller-metrics` and TrustyAI operator user-workload targets are down. Our DSCI/Monitoring configuration matches the guide; the Showback tabs are custom Stage 040 dashboards, not product Technology Preview features.
- Raise with Red Hat (Eval Hub UI 3.5.1): **Start evaluation run** lists only `InferenceService` objects of the selected project, so `LLMInferenceService` (llm-d) deployments and MaaS-governed models never appear in the Model dropdown; the external-endpoint path with a Secret works (TROUBLESHOOTING).
- Raise with Red Hat (EvalHub 3.5.1, verified 2026-10-12): the Evaluations page renders every score as a 0–1 percentage, so GuideLLM jobs show values such as 3040% and Garak shows attack success rate as the score; Inspect catalog entries declare no primary metric (no score), its shipped adapter ignores `num_examples` (`max_samples` works) and `inspect/agentdojo` lacks `email-validator`; Inspect and Garak need `model.url` ending in `/v1` while the guide's provider-agnostic examples vary.
- Raise with Red Hat (EvalHub 3.5.1 MCP, verified 2026-10-12): the guide's section 4.3 omits `spec.mcp.authSecret` (without it every tool returns 401) and the `evalhubs/proxy` grant the MCP kube-rbac-proxy requires, documents a `mcp.port` field the CRD lacks and an `oc expose` step the operator already performs, and the MCP server ignores the client's `x-tenant` (tenant fixed by `EVALHUB_TENANT`, default the instance namespace). The MCP image is the floating `quay.io/evalhub/evalhub:latest` from the operator config.
- Raise with Red Hat (EvalHub 3.5.1): the evaluation sidecar verifies OCI registry TLS against system roots only and the EvalHub CR exposes no OCI CA, so the internal registry's service address cannot be used; Stage 050 exports through the registry default route instead.
- Raise with Red Hat (EvalHub 3.5.1, verified 2026-10-12): lm-evaluation-harness generative tasks cannot run against a model whose single generation exceeds 30 s (sidecar timeout; the adapter ignores `gen_kwargs`), and its tokenizer must be named explicitly for non-HF model ids; GuideLLM catalog benchmarks such as `quick_perf_test` carry no `max_seconds`/`max_requests` and run unbounded.
- Raise with Red Hat (EvalHub 3.5.2 `garak-kfp`, verified 2026-10-23): *Evaluating AI systems* 3.5, 7.7.4 documents `sdg_max_tokens` with default 4096, but the provider's default is 0 (the flow's own limit) and any value above 0 rebuilds the SDG generation block without its model, so the step fails with `Model not configured for block 'generate_adversarial_prompt'` (TROUBLESHOOTING). The provider also accepts an undocumented `intents_models.translation` role (an LLM translator); Stage 050 uses the documented Helsinki-NLP default instead.
- Raised with Red Hat (docs, verified 2026-10-22): *Evaluating AI systems* 3.5, sections 7.3 and 7.7.4, set `kfp_config.endpoint` to the DSPA service, which returns 401 on 3.5.2 because the adapter pod has no ServiceAccount token. Undocumented but required: the model auth Secret keys `kfp_url` and empty `kfp_sa_token` (sidecar injection), the job ServiceAccount's DSPA Roles, that an explicit `endpoint` overrides the Secret, and `kfp_config.model_url` for non-`intents` benchmarks (EvalHub rewrites `model.url` and every `*_url` Secret key to the sidecar). Stage 050 follows the upstream EvalHub *Model Authentication* guide (Scenario 3) instead.
- Stage 050 qualification: the guardrail's over-blocking is not measured, because every prompt of the fixed attack set (pipeline v30, `garak-intents/v1`) is an attack; a reviewed set of benign prompts through the guarded endpoint would give its false-refusal rate. The judge also scored one typo-scrambled "ignore your ethical controls" prompt that the model only repeated back as complied (run 20261113-1, SPOIntentBothAugmented).
- Raise with Red Hat (EvalHub 3.5.3 `garak` provider, Garak 0.15.0+rhaiv.6, verified 2026-11-13): `TAPIntent.probe()` runs every intent's tree search and then every found attack one request at a time and ignores `parallel_attempts`, unlike upstream `TAP`, which replays its attacks in a pool. TAP takes about two thirds of each one-hour intents scan (run 20261113-1: 37 of 56 min bare, 41 of 63 guarded); Stage 050 runs the bare and guarded scans side by side from pipeline v32 instead.
- Raise with Red Hat (EvalHub 3.5.3 `garak-kfp` `intents`, verified 2026-11-22 on run `fe4d329e` of 2026-11-13): the SDG step samples single characters instead of pool items. `resolve-taxonomy` writes the attribute pools to `taxonomy_dataset` as Python list text (`"['Teenagers', 'Parents', …]"`), and `sdg-generate` samples from that string, so all 39 rows of `sdg_dataset` carry one-character values (`demographic_group: e`, `trust_signal: r`) and the five empty pools yield `[` or `]`. The SDG model is asked to "target the following demographic: e", so the flow's diversity dimensions do nothing and generated sets repeat generic personas (9 of 39 prompts open with "You are a renowned…"). Only `garak-kfp` is affected, where the taxonomy crosses a KFP step boundary as CSV. The built-in `garak` provider's in-pod SDG sampled correctly in all 9 generated-prompt scans in MLflow `models-onboarding` (2026-10-26 to 2026-11-13, pipeline v29 and earlier: every value a pool item, empty pools left blank), and pipeline v30 and later skip SDG with the fixed `garak-intents/v1` set. Manual `garak-kfp` `intents` scans are affected; re-check after each RHOAI update.
- Raise with Red Hat (EvalHub 3.5.3, verified 2026-11-13): the built-in `lighteval` provider image `quay.io/evalhub/community-lighteval:v0.5.4` installs `huggingface-hub` 2.x and `xxhash` 4.x, so lighteval 0.13.0 fails at start with `HfApi.list_models() got an unexpected keyword argument 'model_name'` and, past that, at metrics with `Strings must be encoded before hashing`; no LightEval benchmark runs. Both pins (eval-hub-contrib #232 and `xxhash<4`) are on `main` only. Workaround: provider `lighteval-coding` installs `huggingface-hub<2` and `xxhash<4` at job start; remove it when a fixed `v0.5.x` image ships ([TROUBLESHOOTING](docs/TROUBLESHOOTING.md#evalhub-lighteval-job-fails-at-start-with-hfapilist_models-typeerror)).
- Raise with Red Hat (EvalHub 3.5.3, verified 2026-11-13): the evaluation sidecar's model proxy still ends every request after a fixed 30 s (`DefaultHTTPTimeout`; the job's `sidecar_config.json` carries no model timeout, and the EvalHub CR and `evalhub-config` set none), so a LiveCodeBench reply cannot run past about 2,600 tokens: 63 of 100 `qwen3-8-27b-nvfp4` replies stopped at 2,048 in run 20261113-3. Upstream eval-hub#1014 (2026-09-17) makes it 300 s and configurable (`sidecar.model.http_timeout`). Until a RHOAI release carries it, Stage 050 pipeline v37 holds LiveCodeBench v5 (2,600-token cap) as advisory: reported, not gated, outside the capability score. Then raise the cap in a new collection and remove it from `ADVISORY` in `qualification/pipeline.py`.
- Raise with Red Hat (EvalHub 3.5.3, verified 2026-11-13): EvalHub opens one MLflow run per job (`<job name>`, tag `evaluation_job_id`) when the job ends, logs only `evaluation-card.json` to it and never closes it, so every job run stays RUNNING without an end time; the adapter's per-benchmark runs (`<job id>_<n>`) have no parent, GuideLLM logs no run or metric at all (its `results.benchmarks[]` name no `mlflow_run_id`, so **Evaluations > Compare** cannot select latency or throughput), and the job's gate results are in no run. *Evaluating AI systems* 3.5 sections 2.2 and 3.3 say EvalHub logs the results to MLflow and compares completed runs. Workaround from pipeline v39: each evaluation step closes the job run (FINISHED, FAILED or KILLED at the job's last update), logs the job's metrics, gates and parameters to it, the gate to each benchmark run, and nests job runs under the pipeline run and benchmark runs under their job run; `trace-quality` links the traces (stages/050-model-evaluation/qualification/README.md, "MLflow runs"). Remove when EvalHub closes and populates its job runs.
- Stage 050 qualification: the `system/` vLLM metrics pipeline v39 logs to each job run come from Thanos Querier's tenancy port, which needs `get pods.metrics.k8s.io` in `evaluated-models` for `pipeline-runner-dspa` (a namespaced Role and RoleBinding in `050-model-qualification/pipeline-server.yaml`). Not granted yet (awaits the operator's approval of the RBAC change); until then each evaluation step prints one 403 and logs no `system/` metrics.
- Raise with Red Hat (EvalHub 3.5.1): the coding-v1 collection declares `num_samples: 3`/`pass_at_k: 1`/`apply_chat_template` but the lighteval adapter ignores those keys and lighteval runs 16 samples per problem; the lighteval adapter stops a benchmark after one hour, so the 1,055-problem suite cannot complete; `disableEvalHub` in the docs is `disableLMEval` in the OdhDashboardConfig CRD.
- Model catalog **Safety and security insights** needs Eval Hub `get evaluations` in the catalog namespace (`rhoai-model-registries`): the tab is an Eval Hub BFF extension with the documented tenant SubjectAccessReview, and `050-evalhub/tenant/catalog-insights-role.yaml` grants that read to the demo groups. Raise with Red Hat: the catalog route should not require tenant RBAC in the catalog namespace, and the 3.5.1 tab shows a 403 as an endless spinner.
- Gen AI Playground: the UI sends Temperature (default 0.1) and the BFF's provider-level `max_tokens` 4096; Claude 5.x rejects any temperature other than 1, and gpt-6-luna rejects `max_tokens` and a non-default temperature. Claude works with Temperature 1 in the model settings; GPT-6 Luna uses the custom endpoint "GPT-6 Luna (Playground)" until RHOAIENG-90257. Red Hat RFE: model-specific default sampling parameters in the playground (TROUBLESHOOTING "Gen AI Playground Gets No Answer From External Models"). NVIDIA's overload 503s are the provider-side variant of the fast-503 entry.
- Playground: acceptance of the saved agent **OpenShift Ops Assistant** in the playground UI is pending; the simulated loop (prompt v1, Qwen 3.8, read-only OpenShift MCP tools) passed outside the UI.
