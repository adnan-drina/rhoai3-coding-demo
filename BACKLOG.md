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
- [ ] **Known issue RHOAIENG-93709 (EPP configuration collision):** a second local model on the shared `api` listener gives the Qwen route the other model's endpoint picker, so Qwen through MaaS fails ([Troubleshooting](docs/TROUBLESHOOTING.md#qwen-calls-through-maas-hang-then-return-503)). Worked around 2026-10-27: Mistral has its own Gateway listener (`mistral-small4`). Return it to `api` once the OpenShift ingress operator ships an Istio with istio/istio#61601 (watch openshift/cluster-ingress-operator#1640) and the gateway's istiod is verified.
- [ ] **Known issue OSSM-15498 (watch):** chained Envoy ext_proc filters can corrupt or truncate request bodies; fixed in Envoy 1.37.1, the gateway runs 1.36.6. The MaaS gateway chains `payload-pre-processing` and `payload-processing`. No workaround; verify after the next OpenShift update (`pilot-agent request GET server_info` on a gateway pod).
- [ ] Accept external metering live: load on an external model must match the ledger and the External dashboard.

## Stage 070 shared base SSO

Published and live-validated on 2026-10-14: SSO `78a14254`, reconciliation correction `1c4afd87`. Applications use the existing base Keycloak `sso` authority; the retained `platform` realm preserves OIDC subjects/roles, and SonarQube uses signed SAML directly. Fresh SonarQube, Developer Hub, GitLab, MTA and Argo CD logins passed; native Dev Spaces and OpenShift AI access passed. Existing user IDs/roles, GitLab memberships, local Sonar administrator and scanner credentials are preserved. The corrected full sync preserved all seven checked credential fingerprints, including the portal's session/client secrets. Two TAS loopback ports pass routing; foreign host/path callbacks are refused. Models and all seven GPU MachineSets remain at zero. Resource validation is 72 PASS / 0 FAIL / 1 WARN; authoring is 143 tests plus catalog/template checks. Evidence: `tmp/stage070-live-20261013/sso-alignment/LIVE-REPORT.md`. [Operation and rollback](docs/OPERATIONS.md#shared-base-platform-sso).

The earlier sync did rotate the portal's session/client secrets because `stringData` bypassed the `/data` ignore rule; that original failed preservation result remains in the packet. Correction `1c4afd87` prevents recurrence and its fresh portal login passes. The initial browser proof used `ai-developer`; the subsequent non-model validation below adds `ai-admin` and a TAS validation artifact, without implying signed pipeline delivery. SonarQube SAML does not provide global single logout.

## Stage 070 integrated upgrade — remaining qualifications (2026-10-14)

The reviewed platform and security corrections are published and deployed; the initial installation pause has ended. The [live qualification](#stage-070-live-qualification) records the completed private-project, pipeline, registry, delivery and workspace checks and their exact evidence boundaries. Existing contributor changes in the primary checkout were excluded from the isolated SSO publication.

GitLab CE 19.4.2/chart 10.4.2 and SonarQube Community Build 26.9/chart 2026.5.1002 deploy as native Kustomize resources. Project checkout, enrollment, quality gate and deployment use GitLab, scoped credentials and internal image digests. The shared workspace candidate `sha256:e4ac365b…` is published in Quay and passed a bounded MTA 8.3.0/Java-provider canary. No models were called or restarted. Product skills for MTA, Dev Spaces, Pipelines and selected RHDH topics were refreshed to the current documentation versions.

The reviewed security/deployment correction and its approved follow-ups are published and deployed at `c9082b54`, followed by the exact broker logout correction at `5c16b8c9`. MTA 8.3.1 is Succeeded; its Hub, native controller and Gateway are Ready, and fresh SSO passes. Workspace CLI/RPC stays at its separately qualified 8.3.0. All seven approved credential rotations pass replacement/predecessor checks, and all 43 security checks pass. Old Secret apply copies were removed without changing data; ingress probes pass approved-build access and unrelated-namespace denial. Post-rotation full reconciliations at both corrections Succeeded; the latest completed at 18:13:42Z. All 23 inventoried integration Secret values/UIDs were preserved after the rotations, and temporary bootstrap bindings were removed. Live resource validation is 74 PASS / 0 FAIL / 1 WARN; 191 authoring tests pass. Post-rotation workflow evidence is recorded in `tmp/stage070-live-20261013/corrections-20261014/`. This does not qualify model-dependent workflows.

Post-rotation session/lifecycle checks now pass through the supported paths. The exact broker logout response callback is declared, real logout reaches sign-in, fresh developer login works, and a foreign callback is refused. Native Dev Spaces OAuth renewal followed by one normal stop/start refreshes the Git carrier; private clone passes with the same workspace UID/PVC/images/complete specification and clean source. No shared PAT or token-lifetime change was used. Uninterrupted hot refresh of a running Git mount is not qualified; the supported renewal/restart procedure is recorded in Operations.

Remaining qualifications include a complete second-persona project-delivery journey, full stateful service/object-store recovery, container-image signing and signed-delivery enforcement, and MTA AI/native-agent workflows after an authorized model restart. The optional Solution Server remains deferred for its vendor dependency defect. Preserve the detailed validation boundaries below; successful SSO and resource checks do not close those requirements. Platform root GitHub-to-GitLab cutover remains separate. No historical migration run is upgraded.

### Additional non-model validation (2026-10-14)

TechDocs rendering and its Operations navigation passed. Its documentation index had stale stage text and links outside the published tree; the source correction is included here. The new-project component has no CD tab. Resolve and qualify explicit frontend mounting and a matching supported Argo plugin pair without broadening the existing reader role. Direct GitOps login is separate evidence.

Second-persona login passed as `ai-admin` for GitLab, SonarQube, MTA, Dev Spaces, Developer Hub and GitOps. Sonar SSO still grants only `sonar-users`; local recovery administration is retained. Dev Spaces shows only that user's stopped workspace; GitOps retains `rhods-admins` and shows no application access. Portal automated popup starts produced competing state values; a manual sign-in passed and the existing administrator RBAC view was accessible. An older platform session's front-channel logout failed on the disabled `openshift` provider; supported per-user logout cleared its sessions without role changes. These observations remain open for session-transition/automation qualification.

TAS 1.5.0 was exercised with its digest-pinned vendor cosign 3.0.4 client and the existing PKCE/SSO client. A validation text artifact was signed and attested; exact identity/issuer checks and signed subject/type comparisons passed. Wrong signer, wrong issuer and tampered content were refused. The vendor attestation verifier's `--type` flag alone returned success for a different custom URI; any future promotion policy must explicitly enforce the signed predicate type. This is a validation artifact, not application build provenance or enforced signed delivery. No signing roots, model settings or promotion policy were changed.

The scheduled archive's PostgreSQL 17.6 dump restored in an isolated, network-disabled temporary database; all eight repository bundles restored with refs preserved and passed integrity checks. The test container was removed and live GitLab was untouched. Full service recovery remains open: the archive predates the new validation project, object-store data is skipped, and encryption-secret escrow/whole-service and Sonar/TAS restoration are not demonstrated. Evidence: `tmp/stage070-live-20261013/nonmodel-validation-20261014/`.

## Refactoring audit 2026-10-15: deferred items

The audit (`tmp/reviews/2026-10-15/REPORT.md`, local) R01-R15 corrections are on main (`d94519c4`..`05ce4def`). Left open:

- **Qualification evidence identity (R06, second half).** Pipeline v13 to v23 (2026-10-26) binds the verdict to its own run (EvalHub tag `run=<pipeline run id>`) and records it on the model registry version. It is not yet bound to the exact deployment (model revision, quantization, runtime image, GPU type); until then Stage 050 stays pending and the verdict is advisory.
- **Full-depth TAP in the risk assessment (blocked on Garak).** The shipped Garak (`0.15.0+rhaiv.6`) sends empty attacks after TAP's first round, so pipeline v20 and later run one round (`depth: 1`). Restore the default depth once a RHOAI release fixes the attacker conversation (TROUBLESHOOTING "Context-Aware Vulnerability Scan Times Out In TAP").
- **Raise with Red Hat: guardrail server rejects `stop` (nemoguardrails 0.24, RHOAI 3.5.2, 2026-10-26).** A chat request carrying `stop` fails with `got multiple values for keyword argument 'stop'` and the server answers HTTP 200 with the text `Internal server error`, so a client cannot tell it from an answer. Pipeline v23 works around it (Garak `suppressed_params: ["stop"]`); the verdict counts that text as unanswered (TROUBLESHOOTING "Guarded Garak Attempts Fail With ...").
- **Raise with Red Hat: EvalHub SDK in the Garak scan image drops `model.parameters` (2026-10-26).** The EvalHub server accepts the field, the scan image's `ModelConfig` has none; pipeline v23 passes the target options as the benchmark parameter `model_parameters` instead.
- **EvalHub after a cluster restart.** EvalHub probes MLflow workspace support once at start; started before MLflow, every job fails `Workspace context is required`. Stage 050 `deploy.sh` restarts the EvalHub pod and `validate.sh` checks it, but nothing recovers it between deploys: after a cluster resume run Stage 050 `validate.sh` before a qualification run.
- **MLflow garbage collection.** Runs and the experiment `model-evaluations` deleted on 2026-10-26 are only marked deleted; their artifacts stay in the MLflow bucket and the experiment name stays reserved until `mlflow gc` runs against the MLflow backend store. Decide whether the demo needs it.
- **EDD latency/throughput tokenizer.** `050-evaluation-content/edd/agentic-coding-latency-v1.yaml` and `-throughput-v2.yaml` load the tokenizer from `RedHatAI/Qwen3.8-27B-INT4` (the same Qwen 3.8 tokenizer as NVFP4). Switching to the NVFP4 repository changes the collections' identity, so it waits for the next collection version.
- **One canonical `secret_writer.py` (R16).** Seven Stage 070 components carry byte-identical copies; generate them from one source with a parity check, keeping each component independently buildable.
- **Not pursued by decision:** explicit resources on the 35 hook containers (R10) and further hardening, per the demo security posture in root `AGENTS.md` ("Security posture"); no OOM has been observed.

## Stage 010-060 component review: decisions and remaining work (2026-10-14)

Decided by the owner on 2026-10-14 (findings: `tmp/component-review-20261014/`).

Accepted deviations (kept as is):
- MaaS PostgreSQL uses `sslmode=disable`; plaintext stays inside the database's namespace-scoped NetworkPolicy. Reverse: serving certificate on `maas-postgres`, `sslmode=require` in `setup-database.sh`.
- The Stage 050 pipeline server sets the MLflow plugin `insecureSkipVerify: true`: the 3.5 pipeline server passes no CA bundle for that call. Re-test on every RHOAI update and remove when a CA option exists.
- MaaS telemetry `captureUser: true` keeps per-user usage and cost views; user identities are therefore in Prometheus.
- Leader Worker Set stays installed as readiness for multi-node llm-d deployments (all current models are single-node).
- `DISABLE_DSC_CONFIG=true` on the RHOAI Subscription stays: GitOps owns the DSCInitialization and DataScienceCluster, and the operator must not create competing defaults. Documented upstream only; confirm with Red Hat when convenient.
- The token-less read-only MCP server (`060-agent-tools`) keeps its 2026-10-09 design: reachable by any pod, fallback ServiceAccount with `view` in four namespaces and cluster-wide listings. Accepted risk, recorded in the Stage 060 trust boundaries.

Scheduled:
- [ ] Switch `qwen3-8-27b` from a full vLLM `command`/`args` override to `VLLM_ADDITIONAL_ARGS` at the next model change (needs GPUs and re-qualification).

In progress (owner go-ahead 2026-10-14):
- [x] Service Mesh 3 operator: **not removed**. The review's "no consumer" finding was wrong: its CSV provides the Istio API CRDs the platform uses (ServiceEntry and DestinationRule for the external providers, WasmPlugin for the Kuadrant shim, EnvoyFilter, Telemetry and others; 20 CRDs). The Ingress Operator's istiod is Helm-managed, but nothing shows it would supply those CRDs on a fresh cluster. Kept; documented in `040-maas-operators/README.md`.
- [x] Removed the dormant H100 MachineSet pool (generator, Git, scripts, live MachineSets).
- [x] `060-openshell-runtime` re-tested with server-side diff: Synced, nothing out of sync; switched to `ServerSideDiff=true`.
- [x] Deleted the OpenShell `*-pre-pr4150` recovery set (PVC, VolumeSnapshot, four Secrets) after confirming nothing referenced it; runtime Synced/Healthy.
- [x] Keycloak `keycloak/keycloak`: investigated. The namespace, the RHBK operator Subscription, the Keycloak CR and its PostgreSQL, the `sso` realm import and the cluster OAuth identity provider `rhbk` were all created on 2026-09-28 at 10:38, 14 minutes after cluster install, by one provisioning client (`OpenAPI-Generator`): the demo environment provides it, and OpenShift login depends on it. **Decided:** keep it environment-provided rather than adopting it into Argo CD (prune/self-heal would put cluster login at risk and conflict with re-provisioning); document it as a Stage 010 prerequisite and add a read-only presence/readiness check to Stage 010 validation. Stage 060 (`openshell-realm`) and Stage 070 (`platform-realm`) keep owning only their realm imports.
- [x] Moved the DCGM ServiceMonitor `accelerator-gpu-utilization` to `020-nvidia-gpu-operator` (`rhoai-monitoring/`).
- [x] Removed the unreferenced v1 collections `agentic-coding-security-quick-v1` and `agentic-coding-security-full-v1`. Kept `livecodebench-v1` and `throughput-v1` (3 of 51 EvalHub jobs reference them) and `capability-v1` (used by `stages/050-model-evaluation/edd/agentic-coding-capability.ci.yaml`).
- [x] Retired the third sandbox bucket: OBC `demo-sandbox-bucket`, the `demo-sandbox-s3` connection and the `setup-access.sh` step. Its 16 objects were the 2026-10-12 SWE-bench pilot run (`swebench/pilot-q38-1012/`); the owner chose to discard them.
- [x] Job-driven settings: superseded on branch `refactor/ocp50-rhoai36-baseline` (2026-12-21). Stage 010 declares the DataScienceCluster and OdhDashboardConfig in their final state, no hook Job patches them, and `validate-stage-flow.sh` checks that; the image-registry `defaultRoute` stays declared in Git by `010-rhoai-platform`.

Done:
- [x] Credential copies in `kubectl.kubernetes.io/last-applied-configuration` removed from nine Stage 010-060 Secrets (data unchanged); writers use server-side apply. Not rotated: exposure was to principals who can already read those Secrets, no copy exists in saved evidence, and rotating the OpenShell key-encryption key would orphan its data.

## Fresh-environment migration gates (2026-10-05)

The [baseline inventory](docs/OPERATIONS.md#fresh-environment-baseline-2026-10-05) is read-only evidence on OCP 4.22.14, not a deployed stage verdict.

- [ ] Stage 010: finish real OpenID persona/dashboard acceptance; historical synthetic MLflow artifact/database persistence passed; fresh foundation source no longer installs it. RHOAI 3.5.1/ODF 4.22.5 installed; native registry, metrics, Perses transport and exact trace retrieval passed. The old COO hold and monitoring transport workarounds are retired; AutoRAG/AutoML remain disabled.
- [ ] Provisioner follow-up: Lightspeed 1.1.4 installed but API NotReady; cloud-credential missing parent credentials prevents future OCP minor/major upgrades. Preserve add-on/operator ownership; no credentials or resources were changed during inventory.
- [ ] Stage 020: native NFD, NVIDIA and Kueue readiness, per-node CUDA/DCGM and UID-bound queue admission passed on the earlier two-L40S topology (NVIDIA 26.7.1, Kueue 1.4.2). The Subscriptions now use Automatic approval within their channels (installed 2026-10-14: NVIDIA v26.7.2, Kueue 1.4.3), and `main` declares three GPU pools at 0 replicas with RTX PRO 6000 (`g7e.2xlarge`) as the default (the OpenShift 5.0 baseline branch uses the environment's GPU nodes instead). Scoped native metrics repair permits genuine ai-admin queries and preserves developer denial; actual dashboard/profile browser confirmation remains pending. No CPU pool scaling or bucket changes occurred.
- [x] Stage 070: existing `keycloak/keycloak` and base `sso` authority reused; subject/role preservation and developer SSO passed on 2026-10-14. No second Keycloak deployment. Second-persona and legacy-session logout checks are tracked separately.
- [x] Stage 030: native serving/discovery is deployed at `147b6208` after the protected core `882f327f` handoff. Independent registry/database/credential/MLflow identity and existing-bucket preservation passed; both genuine personas passed verified-TLS registry, Model Catalog and Agent Catalog API checks. The user confirmed Model Catalog and Agent Catalog visual checks on 2026-10-05, completing Stage 030 acceptance. Stage 040 acceptance limits are recorded separately; Stage 050 service foundation is deployed. AutoRAG/AutoML remain excluded.

- [x] Stage 050 service foundation: native EvalHub/TrustyAI plus retained MLflow adopted after protected handoff; no evaluation or GPU restart.
- [ ] Stage 050 evaluation: select a native chat-compatible ten-sample benchmark, approve model resume, then prove completed results and exact FINISHED MLflow correlation. UI remains user-owned.

Zero-replica provider MachineSets, the preinstalled Keycloak PVC and platform revision pods are not project cleanup candidates. Historical validation stays historical; obsolete project resources need purpose, owner, replacement behavior and a validated removal condition before deletion.


## Default model switch follow-ups (2026-10-13)

`qwen3-8-27b` (Qwen 3.8 NVFP4 on RTX PRO 6000) is the default; Qwen 3.6 is retired. Study: [OPERATIONS](docs/OPERATIONS.md#model-serving-study-and-default-model-2026-10-13).

- [ ] Choose NVFP4 or FP8 for good after the next Hermes migration run (looping behaviour); FP8 is one component away (`040-local-models/components/qwen38-fp8`).
- [x] Stage 060 runtime redeployed at `c26d900c` (2026-10-13): `hermes-private-qwen38` and `opencode-private-qwen38` reference `qwen3-8-27b` and are Active/Ready. The emptied `openshell-credentials` key was restored from the running gateway's container config (not rotated; PVC data retained), `setup-runtime.py` now accepts the `/data` delegation from `a769444a`. Open: `setup-ai-agents.py` needs the pinned OpenShell CLI (`RHOAI_STAGE060_OPENSHELL_CLI`), not installed on the operator workstation; local `argocd` v1.7.7 lacks `--core`, so `deploy-runtime.sh` cannot run unmodified (steps were run with `oc`, see `tmp/stage060-redeploy-runtime.sh`).
- [ ] Publish the Stage 120 OpenCode scaffold and the Stage 130 golden scaffold (`run-defaults.json` now defaults to `qwen3-8-27b`) to their live repositories; the drift checks flag the difference until then.
- [ ] Stage 050 qualification pipeline: summary metrics/params/tags on the parent MLflow run via the documented `injectUserEnvVars` path (verified plan in `tmp/model-study/STUDY.md`). The plan's `dsl.If` for skipped steps is dropped: the pipeline keeps its `skip_*` switches on purpose, because a later step cannot depend on a step inside `dsl.If`.
- [x] Stage 050 qualification baseline: pipeline v13 (2026-10-23, v23 since; first QUALIFIED run 20261026-3 on the NVFP4 candidate) qualifies a candidate on fixed gates only; the production baseline path and its leaderboard were removed.

## Migration reliability package M-1..M-7 (2026-09-30, unpublished)

Branch `feat/migration-reliability-m1-m7` (base `next/after-v28` `26bc9c2b`); status per ID in
[MIGRATION-IMPROVEMENTS.md](stages/130-ai-autonomous-migration/MIGRATION-IMPROVEMENTS.md).
Local evidence: `tmp/reliability-evidence/` in that worktree. Not validated against a live cluster.

- [x] Integrated with `next/after-v28` (`c9ab129d`) and architect commit `ee7bc6d6`; qualification PASS on
  `5280670b` (118/118 + 14/14 suites under python3.9, repeatability 26/0, M-3 CONTROLS PASS, rehearsal 47 of 47
  across both modes, ADR-026 qualified on PostgreSQL 16). Evidence: worktree `tmp/reliability-evidence/qualification-5280670b/`.
- [ ] MTA 8.2 fresh repeatability not run locally (host has 7.3); recorded findings are not a fresh execution.
- [ ] Release (release agent): build ws-080 with the typed-repair jar, re-pin its digest (pins, run-defaults, both
  devfiles, RELEASE.md), apply the Stage 040 gateway headroom first and observe it, publish platform and golden,
  bounded preflight without an isolation campaign.

## v26 reliability release and the subsequent feature package (scope decided 2026-09-29)

v25 (`spring-petclinic-rest-legacy-v25`, the v24 package) is preserved as an
**assisted diagnostic run**: 21 of 36 cards, two recorded harness rebases and
four unblocks. It is a partial baseline for M1, M2 and part of M3, not an
end-to-end one.

**v26 is the reliability validation release:** M1→M5 without harness overlays or
Operator rescues, with every acceptance gate preserved. Scope and per-item
evidence status are in
[MIGRATION-IMPROVEMENTS.md](stages/130-ai-autonomous-migration/MIGRATION-IMPROVEMENTS.md).
Status there is source-level (tests, model-free reproductions) unless marked live.

In v26:

- [x] V26-6 known defects: brief ownership, liveness, selectors and whole
  architecture; retry-state diagnostics; the REVERTED lockout; unchanged rework;
  the preload of required skills; near-duplicate progress (runtime 0015).
  Source-level evidence; see MIGRATION-IMPROVEMENTS.md.
- [x] V26-6 open items (Servlet redirect guidance, native retry handoff, producer
  exit code through a filter) were NOT in v26; they are implemented after it
  (source-level, unpublished): see the correction package table below.
- [x] V26-3 targeted context (instructions, selectors, owned obligations, saved
  diagnostics, retry context). The resolved-context attachment and a
  classpath/API lookup are deferred.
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

**v26 frozen (Operator-requested stop, 2026-09-29 10:53:48Z).** The workspace was
stopped through `spec.started=false` at 12 of 36 cards done (2 blocked, 2 ready, 1
running, 19 todo), destination HEAD `48b063c1`; PVC, board, logs, budgets and the
uncommitted state are preserved. It is not a successful validation run: the four
corrections below were known unfinished requirements. Snapshot and identities:
`tmp/v26-corrections/` (freeze-snapshot, devworkspace YAML, IMPLEMENTATION-REPORT.md).

Correction package after v26 (branch `next/after-v26`; source-level unless a live
column says otherwise; nothing overlaid on v26). Every included requirement:

| Requirement | Implementation | Regression evidence | Published | Live evidence |
|---|---|---|---|---|
| A. Servlet redirect guidance (V26-6 item 1) | catalog `handler_parameters` Servlet rows + `migration_recipes.servlet-redirect-response` (qualified by the handler's calls); `source_requirements.recipe_call_gap`; `worklist._response_verdict` and the jakarta ban; no `javax.servlet` rename; brief CAPABILITY GAP (78a74e69, d4592bdf) | `servlet-redirect-package.test.py` (pinned BOM, offline: rename does not compile, emptied and relative forms refused or differ, the recipe's form matches the recorded source 302 over HTTP, renamed equivalent); `source_requirements.test.py` servlet case (real + renamed applicable, getWriter and request unresolved with named gaps); worklist test | no (golden publish owed) | worker exercise only (below); none in a run |
| B. Native retry context (V26-6 item 2) | post-tool observer output tail; brief PREVIOUS RUN (halted investigation vs rejected candidate, repeated call and bounded result, last step, tree) and LAST VERIFICATION current/stale (d4592bdf, earlier 657be426) | `native_board.test.py` NativeRetryContext (a real native retry through the board path), `outcome-line.test.py` PreviousRun/VerificationState, `post_tool_call.test.py` | no | worker exercise only; a Hermes-dispatched retry is first observable in the next run |
| C. Command-status integrity (V26-6 item 3) | `verify_record.py` (`rhoai3.last-verify/v2`: procedure, compilation, tests apart; bound to the terminal call), `run-verify.sh` start/finish (fbeb51e1) | `verify_record.test.py` (real run-verify.sh behind `\| tail -1; echo`: pipeline 0, record keeps the failure; compile errors stay failed; skipped tests stay not-run) | no | none |
| D. Audit under shortened log display | `paved_road.evaluate_audit` ledger-first, completeness bound, call-bound verifier record (fbeb51e1) | `paved_road.test.py` LedgerFirstAudit (Profile shape both displays, failed build behind clean wrapper, newer unfinished or never-reached invocation, wrong run/card, lost ledger row); replay of v26 `t_d5579123` run 17 (`tmp/v26-corrections/replays/`) | no | none |
| Witness checkpoint gets no repair credit | run-report `step_relation`, `accepted_repairs`/`accepted_witnesses` (94dc4bbf, earlier a9d81a3b) | `run-report.test.py` with the v26 rows: 4 repairs, 1 witness (`93bf5c97`) | no | none |
| Unchanged worker re-issue records nothing | `native_control.issue(replay_unchanged)`, `native_gate.py issue` (94dc4bbf) | `family_budget.test.py`; replay: released 7 records for 7 calls, corrected 1 | no | none |
| Card/handoff wording, image pins, V26-4 report | 398afb97, edb93305, c3b3b80d | their suites | no | none |

Worker exercise (bounded, declared ceiling 4 requests / 300,000 tokens; used 4 /
232,354; production non-thinking profile; key created and revoked through the MaaS
workflow): the v25 Root card retry decision point, control vs corrected brief. Control:
2 of 2 kept investigating. Corrected: 2 of 2 edited the controller at once; 1 wrote the
qualified form, 1 dropped the redirect (a void handler). The second shape is now
refused by the structural check (added from this result). Two samples per arm: a
direction, not a rate. `tmp/v26-corrections/worker-exercise/`.

Next golden (branch `next/after-v28`, unpublished; v28 runs on golden `6bef18f5` untouched):

- [x] A read-only call after a required-argument step no longer fails the step (v28
  `t_c5ac91e7`: a bare `handoff_facts.py` read-back after the `--write` cost one review
  round). The audit grades the latest invocation that CARRIES the required arguments; a
  later invocation without them must have completed with exit 0, else it still refuses.
  Evidence: `paved_road.test.py` (clean read-back keeps the step; failed or unfinished
  read-back refuses; a plan-only call alone still refuses), paved-road selftests. Live: none.

- [x] The Servlet redirect recipe refuses a SpEL servlet-context field left on the handler's
  type (v28 `t_25819d9c`, commit `dfeda3d`: the verified redirect with
  `@Value("#{servletContext.contextPath}")` kept). The pinned platform refuses to package it
  ("SpEL expressions are not supported"), so v28 meets it at its first package gate as an
  `unsupported-spel` obligation. Architect review G3 narrowed the check: only a field whose
  Spring `@Value` (resolved through the type's imports) injects `#{servletContext…}` is
  refused; the same text in another annotation is data, and an annotation no import binds
  is left to the package gate. Evidence: `servlet-redirect-package.test.py` (the v28 form
  is refused structurally and does not package; the recipe form packages and answers the
  recorded 302), `response_injection.test.py` (renamed type and field, a `@JsonProperty`
  literal, unbound and foreign `Value`, `${…}` placeholders).

- [x] Worker information delivery (architect review G2 and the loop-root-cause change
  `793c344a`, integrated): every default brief is the human digest on stdout at any size;
  `--full` (alias `--json`) returns the complete JSON for programs, and persisted JSON is
  unchanged. The documented unit and item first actions are printed before the write set
  (`DOCUMENTED FIRST ACTIONS`; the earlier worker experiment inserted this action by hand,
  so it tested a better prompt than workers received). A missing reference is said to be
  missing, never a classpath conclusion. A card whose compile items are gone but whose
  planned requirement is still owed gets one NEXT ACTION, identical to its PROCEDURE; a
  retained or on-tree candidate keeps precedence. The retry history groups by the exact
  command (numeric operands preserved) and calls results identical only on complete
  recorded fingerprints and known exits. Evidence: `brief.test.py` (the real catalog ->
  sealed unit -> default CLI first action), `outcome-line.test.py` (36 tests, including
  WorkerInformation, OwedPlannedRequirement); five worker-visible regressions fail on
  `ac24504d` and pass after. Live: none.

- [x] Diagnostic ownership (architect ruling 5): selectors and the shared-file summary
  label each diagnostic as issued to this card or not in its sealed set, with its measured
  clusters (stable identities survive line shifts; foreign or missing issuance stays
  unknown). On a native card each item also names its plan owner and card, and whether it
  blocks this card. Nothing widens scope or exempts a regression. Evidence:
  `outcome-line.test.py` WorkerInformation and DiagnosticOwnership.

- [x] The K2 number-only repeat check is withdrawn (digit masking and equal output tails
  refused distinct source files and expanding reads). Runtime exact-call and
  unchanged-cycle protections remain. **Retained, for the architect's decision:** the
  narrow G1 rule the review permitted, which refuses only a PROVEN duplicate observation:
  the same recognized read-only query four times, differing only in the name of the scratch
  file it writes, with known exits, equal complete outputs and no edit between (the v28
  `t_564dfeaa` shape, 213 calls; the runtime counts a renamed scratch file as new
  output). Anything unproven is allowed. Evidence: `k2_selftest.py`
  duplicate_observation_checks, including the loop-root-cause change's counterexample
  cases; runtime retry-path check `tmp/v26-corrections/g-corrections/`.

- [x] The card that must repair a Servlet diagnostic is given its documented translation
  (v28 `t_25819d9c`, v26 Root17). M2 formed two outcomes for RootRestController: the file
  cluster `source:c:488e7e2d2ac4` owns all four compile diagnostics and no requirement;
  `objective:controller-request-boundary:1053f4400b4b` owns the `servlet-redirect-response`
  and CrossOrigin requirements, no diagnostic, and runs after it. The COMPILE card was
  issued `package javax.servlet.http does not exist` and `cannot find symbol
  HttpServletResponse` with no first action (only the CrossOrigin items had one), no
  REQUIRED SHAPE, and a line calling the recipe's requirements "not yours". The
  documented-first-action rendering could not help: there was no action to render. A
  compile item whose qualified type (explicit import, or the import a "package X does not
  exist" diagnostic stands on) has a compat-mapping `handler_parameters` row now carries
  that row's action as its first action. The other-owners line says the issued
  diagnostics are still this card's. DOCUMENTED FIRST ACTIONS now follow RETRY STATE,
  ahead of the checks, other diagnostics and REQUIRED SHAPE. Evidence: `brief.test.py`
  `_servlet_compile_item_first_action_case` (real catalog, default CLI output, a renamed
  specimen, both spellings) fails on `8c61115e` and passes after. Live: none.

- [ ] Residual model repetition is not qualified as fixed. The installed Qwen request
  profile serializes the published non-thinking sampling values. In a four-request
  same-profile probe, both original and both reformatted saved Root contexts repeated
  the empty search (284,177 tokens). Rendering alone did not solve that case; its
  missing Servlet translation must be distinguished from model capability. The
  documented first-action delivery correction was added after this probe. No production
  thinking switch, retry increase or new guard follows from this result. Evidence:
  `tmp/model-loop-root-cause-20260929/REPORT.md`. Qualify the actual completed task
  with its current recipes before claiming fewer loops or approving a model change.

- [x] Architect review F1: a skipped `run-verify.sh` invocation earlier in the run no
  longer refuses a later successful verification (the latest invocation is judged by its
  own call-bound record). F2: a current but failed or diagnostic-only verification asks
  for acceptance verification without a product edit, instead of forbidding it
  (`a7050053`; the architect's `architect-regressions.py` passes).
- [x] v27 M1: the source analysis copy is its own Maven project base (`MAVEN_BASEDIR`
  pinned by the build, source-packaging and MTA producers), so a source without `.mvn`
  no longer inherits the destination's `maven.config` (`beb8e4f7`;
  `maven-basedir-isolation.test.py` with real Maven on the nested layout).
- [x] **Parallel M3 pilot (scope decision 2026-09-29, supersedes the deferral for one
  pair):** exactly one pair of independent M3 repair outcomes runs concurrently in native
  worktrees; everything else stays serial. Requirements, implementation and evidence
  (synthetic, real-git, native-runtime) are in
  [PARALLEL-M3-PILOT.md](stages/130-ai-autonomous-migration/PARALLEL-M3-PILOT.md). On
  v28's real plan it selects RootRestController with `@Profile`. Live demonstration is
  owed by the next validation run: two overlapping workers and both changes verified
  after integration. Trade-off: in the pilot's chain, a blocked card holds back the cards
  after it.

Still open (not blockers of this package's source work):

- [ ] Publication: fast-forward `main` and publish the golden (Operator steps);
  the runtime is unchanged (image `9147834b`).
- [ ] Live evidence for A-D comes only from the next run.
- [x] An obligation no open card discharges no longer strands M3 BEHAVIOR (v28, an
  assisted diagnostic after the Operator unblocked PetType `t_1cec0a74`). Once compilation
  reached zero errors the package gate ran for the first time and failed at
  RootRestController.java (the SpEL field the accepted COMPILE card `t_25819d9c` kept;
  G3 now refuses it there). No plan node owned `rt:package:f4aa0ab756c50669`: M2 froze
  ownership before it existed, and M4's routing of later findings is never reached,
  because M4 waits on the BEHAVIOR cards. Five of the eight (Owner, Pet, PetType, Root,
  Specialty) were issued no write set, recorded witness checkpoints, stayed PENDING and
  blocked asking the Operator. Now `native_control.issue` on a behavior or runtime card
  first routes every open mandatory obligation no open outcome owns (only on a work
  list measured on the current tree), by M4's rules:
  - to its frozen owner, where `owner_of_finding` now also resolves the work-list
    cluster one outcome was formed from;
  - through a follow-up sharing that owner's budget when the owner is accepted, which
    becomes a prerequisite of every open behavior/runtime card and of M4 (the card ends
    with `OWNER_REPAIR_PENDING`, i.e. `kanban_block kind=dependency`, and native
    promotion resumes the waiting cards);
  - to the card itself when it owns the file;
  - otherwise to a named `ISSUE_ORPHANED_OBLIGATION` (`kind=needs_input`).
  FakeNative `link` now demotes a ready child as the pinned `kanban_db.link_tasks` does.
  Evidence: `native_m3_recovery.test.py` OrphanedObligations (5 tests); a replay on
  v28's plan r1 and live work list routes the one orphan to
  `followup:source:c:488e7e2d2ac4:m3g1` (RootRestController.java, the owner's budget),
  with all 8 BEHAVIOR cards and M4 waiting on it (`tmp/v26-corrections/orphan-route/`).
  Live: none.
- [ ] Evidence gaps kept from v26: preloaded skill text is not corroborated from the
  session store; `test_stall_guards` and `test_cli_preloaded_skills` were not run for
  0015/0016 (missing local dependencies).
- [ ] The v26 PVC was not copied after the stop (a read-only reader pod was refused by
  the permission classifier); the replays use the logs saved before the freeze.

Platform follow-ups (not package code):

- [ ] Plan the Qwen3.8 serving rollout for `c928d917` (non-thinking server
  defaults plus `--default-chat-template-kwargs`).
  - It is on `main`, but Argo 040 was deliberately not refreshed: the rollout
    needs a free GPU, and the Qwen3.6 pod is already Pending.
  - The flag is supported by vLLM `0.18.0+rhaiv.14`.
- [ ] Qwen3.6 serves the thinking-mode sampling defaults while its workers run
  with thinking off (the mismatch recorded for Qwen3.8 in v12). Out of v26 scope.
- [ ] Reconcile the shared checkout: local `main` holds pre-cherry-pick copies
  of the v26 commits, plus uncommitted edits the release has superseded.

Deliberately not planned (architect rulings, 2026-09-29):

- No guard for slow walks that yield a genuinely new line per call (v25 User run
  50: 18.9M input tokens). It stays an efficiency observation with no per-card
  cost bound; the causes (clipped text, no selectors) are fixed.
- No model-profile switch. The screen was inconclusive: 24 requests attempted,
  13 responses, 11 HTTP 429. A task-level comparison on the corrected harness is
  separate work.

Evidence history (v25):

- V26-6 as recorded on v25: qualify Servlet response/redirect
  guidance, carry actionable context into native retries, and expose saved
  verification diagnostics to prevent repeated searches and recompilation.
  Preserve the build's exit code through output filtering; run 18's final echo
  returned 0 while masking Maven's status, then the loop exhausted native retries.
  Keep the five-repeat guard and existing budgets; qualify the no-local-example
  and Profile recovery cases. Count worker halts even when native retry later
  completes the card. No overlay onto the active v25 run.
  Confirmed follow-up: derive the brief's immediate checks from its issued
  outcome; same-file repository requirements were incorrectly labelled as due
  now on the Profile compile card. Tool results and repeat warnings were present
  in all three failed sessions, with no observed compression. Qualify corrected
  inputs against both cases before attributing all loops to the model.
  DAO follow-up `t_90e674d6`: also fix composite-objective liveness and provide
  bounded brief selectors. Runtime patch 0014 falsely treats new diagnostic IDs
  in repeated JSON as no progress (installed-runtime reproduction: page 13).
  Its fix needs runtime tests and a new image alongside the golden; preserve
  the identical-repeat halt and the inline-Python restriction.

Licensing stays within the existing boundary: adopt eligible open-source
components under their licenses; avoid proprietary or restricted dependencies,
or independently implement similar behaviour from public contracts. Do not copy
restricted implementation code. No live overlay, isolation campaign, additional
scheduler, retry-budget increase, acceptance waiver or parallel M3 execution is
authorized by this plan.

## v24 package — golden `221de165` published; validation run `spring-petclinic-rest-legacy-v25`

The v24 validation run was named `spring-petclinic-rest-legacy-v25` by mistake when it was created
(2026-09-28). It is the v24 run: its destination's initial commit `1a26eab` carries a `.hermes` tree
identical to golden `221de165` (source `706e2fdd`, scaffold tree `9f271640`), `run_id`
`spring-petclinic-rest-legacy-v25`, `plan_semantics: v1`, `compatibility_objectives: v1`. No
`…-v24` run, record or repository exists. Records refer to it as "the v24 validation run (`…-v25`)".
`95ead23f` (tree `b0db84bd`) was superseded by `221de165` after the F1–F3 review and was never used
for a run.

Plan: `tmp/v23-run/V24-IMPLEMENTATION-PLAN.md`. Release identities and publication
notes: `tmp/v24-preparation/RELEASE-READINESS.md`. v23 is not changed by this package.

| Identity | Value | What it covers |
|---|---|---|
| Published golden | `95ead23f9e0d30c64df48203b7b61334a3bf2e87` | scaffold tree `b0db84bd24a361f76ac4a0ad253c52de8d6bdcd2` |
| Cleanup scaffold | `19db154b5b0d7876ed1bae1100d3bce78ecbe301` | refuses `rhoai3.run-budget/v1`; not published |
| Runtime | Hermes tree `498e2faf`, image `quay.io/rhoai3-coding-demo/rhoai3-ws-080@sha256:2ea8ebd6860519c450730f72550201b191beda7374275a79c79ec811689c93b7` | unchanged by the golden |

Do not attribute the `95ead23f` replay or validation to scaffold tree `19db154b`
or to any uncommitted working-tree correction.

Published in `95ead23f` (commits `e8c13adb`, `efb59233`, `9b3e1b92`, `e974e863`):

- WP1: the reviewer audit compares structured M1/M2 handoff facts. The narrative is not parsed.
- WP2: a measurement class is what the verification executed. Source-outcome `measure:tests` moves to M4. Outcome-board/v1 does not get that deferral; new runs use v2.
- WP3: M5 keeps `ship: false` until unresolved plan rows are resolved. The first published version accepted a hand-written resolution file and treated a lost plan as empty; that is what `95ead23f` contains.
- WP4: checkpoint and outcome lines are distinct; a satisfied outcome names a witness; the brief leads with retry state.
- WP5: `--json-output` is a boolean; a nonzero analyzer exit is accepted only for `MTA-8.2.1-DEPENDENCIES-JSON-MARSHAL` under the recorded conditions. Pinned rescan: `[4, 233, 0]`, 24 clusters.

- [x] **Decided (architect, revised 2026-09-28): the M2-published family budget governs v24** (`89005fe5`). One limit and one count on a governed outcome-board/v2 card: the issued contract's family key and limit (Pet family: 12 across the family, not 3, not 12 per card) and native `family_spent` (rejected candidates plus reviewer change requests). `advance.py` projects that count instead of adding its own; `decisions.max_attempts` stays an input to the initial budget and governs only the legacy serial/v1 loop. Cards, restarts and checkpoints never replenish the family; the twelfth charge exhausts it. No published budget refuses (`ISSUE_BUDGET_UNPUBLISHED`); an inconsistent account refuses (`LOOP_BUDGET_INCONSISTENT`). The published total is unchanged; v23 keeps its pinned rules. This supersedes the earlier "keep three" decision.
- [ ] **Republish with the F1–F3 review corrections** (committed as `b00585fd`, not in `95ead23f`). F1: M5 does not read `unresolved-resolutions.json`; resolution comes only from M4-bound parity receipts, per entry point and owed mode. F2: whether a plan is owed comes from pinned `loop.plan_semantics` and the admission seal; a missing, bare, list-less, duplicated, unsealed or re-bound plan blocks release; a declared legacy run and a valid empty admitted list pass. F3: the parity stage separates requested scope, execution and the verdict bound to this candidate and mode. Corrected reporting of the combined check: 93 executed checks and 2 skips; the replay proved equal derived plans, not two admitted native M2 runs.
- [x] **Harness defect found on the v24 validation run (…-v25) M1, fixed in the golden.** The `require_args` audit check tokenized the whole compound command, so `… --write; echo "EXIT=$?"` gave `--write;` and the reviewer's audit refused a correct M1 (both `handoff_facts.py --write` and `kanban_attach.py --exec` had run); the reviewer then looped reading the ledger and the loop guard halted it (card blocked). `args_of_run` now reads the tokens of the exact command that runs the script; the plan-only refusal is unchanged. With the fix, that M1's own log audits green (read-only check). Not in golden `221de165`.
- [ ] **WP6 live retirement is not measured.** Retire mode is authored on `19469a5d` and reverted on main by `915242c1`, so Argo CD cannot publish it before review. It removes the run's delivery PipelineRuns and pods, then `project-<run>` through its own finalizer, then `<run>-dev`, each ownership-checked by exact name. The tombstone names the kept repository. The admission policy `retired-migration-run-project` refuses recreation. Still required: one live retirement of a disposable run, and a security review of the cluster-wide delete grant `migration-run-retire-project`.
- [ ] Report the MTA 8.2.1 dependency-JSON defect to Red Hat support or upstream Konveyor. Draft: `tmp/v24-preparation/wp5-rescan/UPSTREAM-BUG.md`. YAML-only output and `--mode source-only` were not chosen.

## v23 comparison baseline — assisted where noted

`spring-petclinic-rest-legacy-v23` on golden `0ccb05e` (main `b77a6229`). M1 reproduced the fresh local derivation: 131 classpath entries, 100/100 types and 437/437 methods resolved, 34 entry points. Local facts: `tmp/v23-run/m1-facts.json`, `m2-facts.json`, and the `*.assisted.json` pair.

These results are not an autonomous success:

- M1 attach was plan-only until the six originals were attached to `t_56d38285` as operator-assisted attachments 36–41. Card result and verdict were unchanged.
- The Pet repository contract (`t_71d9117b`) was an assisted continuation. The Operator unblocked the card; run 3 rewrote `PetRepositoryImpl.java` and commit `439587bb` was accepted. Native review completed green. Retry accounting was not reset.
- M1/M2 prose contradicted the sealed artifacts (inventory is HTTP 34, non-HTTP 0; the plan keeps 7 ship-blocking groups). Correction comments and computed facts were added; the card histories were unchanged. Enforcement of that comparison is WP1, and the F1–F3 corrections above are not yet published.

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

Deferred from the v13 release, still not done: one bounded diagnostic action on an unproven handoff; attaching the source's own sort call (needs call-argument literals); upstream identical-cycle halt and a per-poller deadline; auto-generation when generated output is missing (`RESPONSE_TYPE_UNRESOLVED` today); producer regrouping.

Compatibility objectives (`loop.compatibility_objectives: v1`) and plan semantics v1 are selected for new runs and covered by the current tests. The measured PetClinic cases are in `tmp/v21-run/m3-partition-comparison/CASES-REPORT.md`. rgctl was not adopted.

## RHOAI 3.4 watch items

- [ ] Confirm whether governed model access, dashboard discovery, subscription assignment, API keys, quotas, rate limits, token limits and usage visibility are GA or a preview for the target release.
- [ ] Confirm whether `ExternalModel` and external inference through the same MaaS subscription are supported enough to drop any remaining upstream coexistence assumption.
- [ ] `qwen3-8-27b` (RedHatAI NVFP4, and the prepared FP8) is local compatibility, not a Red Hat validated-model-matrix row; the RTX PRO 6000 appears in Red Hat AI 3.5 supported accelerators but in no quantization table. Do not relabel a passing local inference test as validation.

## RHOAI 3.6 upgrade (prepared 2026-12-21)

RHOAI 3.6 is GA; the platform runs `stable-3.5` (Git baseline tag `rhoai-3.5-stable`). On `main` every hook and script pins the DataScienceCluster v2 API (the fresh 5.0 baseline branch moves to v3, below); `main` also keeps the IPP dataplane, and restarts Connectivity Link on `MissingDependency`. The channel change itself is a separate change made in the upgrade window.

- [ ] Pre-flight on the live cluster: `rhai-cli lint --target-version 3.6.0`, the 3.6 channel name in the `rhods-operator` package manifest, and the RHCL 1.5 channel and the Authorino, Limitador and DNS operator versions it brings (the 3.6 MaaS prerequisites recommend RHCL 1.5.1; RHCL 1.5 runs the Limitador operator in the RHCL namespace).
- [ ] Upgrade window: a known 3.5 to 3.6 issue can set AI Hub, the dashboard and Feature Store to `Removed`. Scale `deployment/rhods-operator` in `redhat-ods-operator` to 0 and stop automated sync on `010-rhoai-platform` before approving the new channel, then check `aiHub` and `dashboard.standard` are `Managed`.
- [x] Done on branch `refactor/ocp50-rhoai36-baseline` for the fresh OpenShift 5.0 baseline (see below): the DataScienceCluster is declared at v3 with no `ignoreDifferences` and no enable hooks. For an in-place upgrade instead: move `datasciencecluster.yaml`, the `010-rhoai-platform` `ignoreDifferences` paths, the hook patches and the validators to the v3 field names (`modelregistry` becomes `aiHub`, `dashboard` becomes `dashboard.standard`, `kserve.modelsAsService` becomes `aigateway.modelsAsAService`), then drop the `.v2.` resource pins.
- [ ] **Security finding (3.6 known issue):** token rate limits are not enforced on `/v1/messages` and `/v1/responses`. MaaS models here are published on `/v1/chat/completions`; do not publish a model on either path while the issue is open.
- [ ] Remap the 397 links at RHOAI 3.5 to the 3.6 topic pages (`check-doc-links.py --upgrade rhoai --to 3.6`); 3.6 has no `html-single` books.
- [ ] Recheck on 3.6: the playground guardrail adapter (3.6 accepts inline guardrail configs again), the garak-kfp dashboard model authentication, EvalHub with the MLflow route CA, and the MCP Lifecycle Operator network policy for each MCPServer.

## OpenShift 5.0 and RHOAI 3.6 fresh baseline (branch `refactor/ocp50-rhoai36-baseline`, 2026-12-21)

A fresh deployment on a pre-provisioned OpenShift 5.0 cluster, with operators on Automatic approval and the platform declared in Git. The cluster's `.env` sets `GIT_REPO_BRANCH` to the branch until every stage validates; then the branch merges to `main`. Done on the branch: GPU nodes come from the environment (no GPU MachineSets, no `deploy.sh --gpus`, NVIDIA's standard GPU label and taint, queues sized from the nodes found, no community NVIDIA console plugin); channels re-baselined to the 5.0 catalog, no `startingCSV` and no InstallPlan approvers, storage, sizing, certificate and credential gates checked as capabilities, and the DataScienceCluster and dashboard configuration declared once in Stage 010.

- [ ] Deploy every stage on the fresh cluster and run each `validate.sh`; nothing on the branch is validated against a live cluster yet.
- [ ] Confirm Connectivity Link 1.5 supports OpenShift 5.0 in its support matrix before the demo; the 5.0 catalog ships `rhcl-operator` `stable-1.5` (1.5.2).
- [ ] Service Mesh stays on `stable-3.4`, the version the Connectivity Link 1.5 matrix lists; the 5.0 catalog also offers `stable-3.5`. Move only when the matrix lists 3.5.
- [ ] `check-doc-links.py` reports pin mismatches (rhoai, ocp, rhcl, rhdh, mta) until the documentation links and the doc map move to the new versions (work package 6).
- [ ] The Developer Hub `Backstage` CR, app config and dynamic plugins are still the 1.10 configuration on the `fast-2.1` operator (work package 5).
- [ ] The agent sandbox operator stays on `preview-0.9`; the 5.0 catalog has `stable` 1.0.1 (work package 4).
- [ ] The DataScienceCluster reports `Ready` only after Stage 040: Kueue (Unmanaged) needs the Stage 020 operator and the AI gateway needs Connectivity Link from Stage 040. Stage 010 checks its own components (`DashboardReady`, `WorkbenchesReady`, `MLflowOperatorReady`); Stage 040 checks the overall condition.
- [ ] Check live that the 3.6 AI Hub component (`aihubs.components.platform.opendatahub.io/default-aihub`) owns the `model-catalog` Deployments in `rhoai-model-registries`, as the Stage 030 `catalog_component` check expects.
- [ ] Read the environment's GPU nodes before Stage 020: their `nvidia.com/gpu.product` values and whether they carry the `nvidia.com/gpu` taint. The demo flavors select `NVIDIA-RTX-PRO-6000-Blackwell-Server-Edition` (the Stage 040 and 050 models) and `NVIDIA-L40S` (the reserved team queue and the Stage 050 helper models); another GPU type gets no queue. Stage 020 sizes both GPU queues from the nodes it finds, so re-run its `deploy.sh` after the environment's GPU nodes change.
- [ ] On RHOAI 3.6, check whether the built-in DCGM scrape (`spec.monitoring.metrics.builtinDCGMScrapeEnabled`, on by default) feeds `accelerator_gpu_utilization` to the LLM Utilization dashboard. If it does, remove the `accelerator-gpu-utilization` ServiceMonitor in `020-nvidia-gpu-operator/rhoai-monitoring/`.
- [ ] The NVIDIA DCGM console dashboard still queries pre-4.9 metric names, so the custom DCGM metric list and the legacy-name rule stay with it. Remove all three when NVIDIA publishes a dashboard for the 4.9 names.

## Workarounds still required

A workaround entry says what the workaround does, why it is needed, which files hold it and the condition that removes it. A comment in the implementing code names its entry. When a workaround goes, remove the entry and put the date and the validating evidence in the commit message.

- [ ] **MaaS gateway memory growth.** Release consolidation adds a GitOps-managed 1 GiB reservation / 2 GiB limit after a 912 MiB observation under the old 1 GiB limit. Resource rollout and bounded observation remain required; the cause of sustained growth is not established. Do not claim that extra capacity fixes a leak.

- [ ] **External-model streaming is buffered by IPP.** No viable 3.4 workaround. Internal models stream. `qwen3-235b` and `minimax-m2` stay off the gateway path until that changes. Diagnosis: [TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md).
- [ ] **Gateway AuthPolicy patch for user OAuth tokens** (former `jobs/configure-kuadrant.yaml`; the file is not in the 3.5 component layout, so confirm whether the patch is still needed): dashboard `gen-ai-ui` forwards user tokens; the operator policy accepts ServiceAccount tokens.
- [ ] **Authorino SSL env vars** on the same job, so Authorino trusts the OpenShift service CA.
- [ ] **Gateway hostname patch** (now a source patch on `040-gateway-governance`; the former `jobs/patch-gateway-hostname.yaml` is gone).
- [ ] **Model Registry NetworkPolicy** allowing `redhat-ods-applications` to port 8080.
- [ ] **RHOAI Prometheus resources set on the MonitoringStack, outside Git** (2026-11-06). The RHOAI 3.5 *Managing OpenShift AI* guide documents `spec.monitoring.metrics.resources` (`cpulimit`, `cpurequest`, `memorylimit`, `memoryrequest`) on the DSCInitialization, but operator 3.5.2 prunes it as an unknown field (DSCInitialization v1 and v2 and the `Monitoring` resource only carry `exporters`, `replicas` and `storage`). At the default 1 CPU / 512Mi the showback tabs' parallel queries queued and hit the 2-minute query timeout, so `MonitoringStack data-science-monitoringstack` is patched by hand: Prometheus 4 CPU / 2Gi (requests 500m / 512Mi), Thanos sidecar 4 CPU / 512Mi (raised from 1 CPU on 2026-11-09, when it was throttled in 78% of CFS periods during a tab load). The operator keeps the patch, but a fresh deploy loses it: reapply as in [Troubleshooting](docs/TROUBLESHOOTING.md#showback-tabs-load-slowly-or-time-out). Raise the documentation and API mismatch with Red Hat; move the values into `010-rhoai-platform/dsc-init.yaml` once the field is accepted. RHOAI 3.6 still has no resources field in the DSCInitialization monitoring spec (checked in the `rhoai-3.6` operator source, 2026-12-21).
- [ ] **RHOAI Tempo resources set on the TempoMonolithic, outside Git** (2026-11-13). The operator generates `TempoMonolithic data-science-tempomonolithic` with 1 CPU / 256Mi, and the DSCInitialization `traces` section has no resources field. On 2026-11-12, the model-server spans of a Stage 050 qualification run (thousands of `llm_request` spans in the bare Garak scan) put Tempo into an OOMKilled restart loop, replaying the same WAL block each time. It is patched by hand to 1 CPU / 2Gi (requests 100m / 512Mi). It uses about 430Mi at rest. The operator keeps the patch, but a fresh deploy loses it: reapply as in [Troubleshooting](docs/TROUBLESHOOTING.md#platform-tempo-restarts-in-a-loop-oomkilled). Raise the missing field with Red Hat. RHOAI 3.6 still has no resources field in the DSCInitialization monitoring spec (checked in the `rhoai-3.6` operator source, 2026-12-21).
- [ ] **`kserve_vllm:*` rename for the Stage 050 InferenceServices** (2026-11-12). The operator-generated Models dashboards (`dashboard-1-model`, `dashboard-1-model-admin`) read `kserve_vllm:*`, the prefix only the llm-d PodMonitor `kserve-llm-isvc-vllm-engine` adds; the platform's `<model>-metrics` ServiceMonitors for vLLM InferenceServices produce `vllm:*` only (RHOAI 3.5.2), so ServiceMonitor `evaluated-models-vllm-dashboard` scrapes the same Services a second time and renames the series. Remove it when the platform prefixes InferenceService metrics itself or the candidates move to `LLMInferenceService`; `stages/050-model-evaluation/validate.sh` fails as soon as a second job delivers `kserve_vllm:*` for the same pod, because the dashboard would then count every request twice. Raise the gap with Red Hat ("Managing OpenShift AI" 12.2.6.1 lists `kserve_vllm:*` as the vLLM runtime prefix without that limit).
- [ ] **OGX component status refresh CronJob** (2026-11-19, `040-genai-studio/ogx-status-refresh/`). The RHOAI 3.5.3 OGX module controller sets `Degraded` on `default-ogx` from OGXServer health only when it reconciles the component and does not watch OGXServers, so every lab start leaves `default-dsc` degraded on `ogx` for hours. The CronJob annotates `default-ogx` once the named OGXServers are healthy. Raise with Red Hat (watch OGXServer status, or requeue while Degraded); remove the CronJob once a release fixes it. Diagnosis: [Troubleshooting](docs/TROUBLESHOOTING.md#datasciencecluster-stays-degraded-on-ogx-after-a-cluster-resume).
- [ ] **Gen AI playground workarounds rechecked on 3.5.3** (2026-11-19, security-only release): the guardrail adapter (RHOAIENG-83465, the server still refuses inline configs) and the GPT-6 Luna custom endpoint (RHOAIENG-90257, the backend still writes a provider-level `max_tokens`) both remain required. Recheck on the next 3.5.z and on 3.6.
- [ ] **Perses demo dashboard RBAC, Prometheus API gate, and MaaS tab labels.** Revert when the product opens the real Perses namespace and discovers the Cluster, Models and Usage tabs without demo labels.
- [ ] **`models-as-a-service` namespace** for `MaaSAuthPolicy` and `MaaSSubscription` until the operator-owned layout is confirmed.
- [ ] **Dashboard Route** via the `rh-ai.*` hostname through `data-science-gateway`.
- [ ] **MaaS tenant pinned to the IPP dataplane** (2026-12-21, `040-maas-platform/jobs/enable-maas-job.yaml`). RHOAI 3.6 moves each tenant from IPP to Praxis ExtProc, which has no plugin for the Stage 040 external-metering profile (`040-showback-demo/metering/profile.yaml`); the hook sets `maas.opendatahub.io/payload-processing-type: ipp` on `default-tenant`. Remove it once showback metering runs on Praxis or on the 3.6 Loki usage logs.
- [ ] **Connectivity Link restart on `MissingDependency`** (2026-12-21, `kuadrant_dependencies` in `stages/040-governed-models-as-a-service/deploy.sh`). An RHCL operator that starts before its dependencies never enforces the MaaS policies, and requests without a key get HTTP 200 (RHOAI 3.6 known issue on RHCL 1.4.3 and 1.5.0). Remove when an RHCL release re-checks its dependencies.
- [ ] **ExternalModel credential Secret label** `inference.llm-d.ai/ipp-managed=true` (formerly `inference.networking.k8s.io/bbr-managed=true`).
- [ ] **Community Grafana CRDs** may remain after the custom Grafana stack was removed. They are not active MaaS architecture unless Grafana custom resources reappear.
- [x] **Stage 010 monitoring transport cleanup.** Retired the COO 1.4 compatibility approval overlay, service-CA copy Job and Perses backend ingress workaround after native COO 1.5.3 installation, current Monitoring readiness, real metrics queries, native Perses backend queries and exact trace retrieval passed on RHOAI 3.5.1. Persona-dependent dashboard RBAC remains pending actual UI/access evidence.

Stage 040 validation must keep asserting that `maas-api` uses `registry.redhat.io/rhoai/odh-maas-api-rhel9`. Do not restore the tokens bridge, tier groups, or the upstream `maas-controller` image override.

## Known limitations

- [ ] GPUaaS dashboard metric names need live confirmation. Stage 020 warns rather than fails when DCGM or Kueue names differ.
- [ ] Full llm-d autoscaling and disaggregated prefill/decode are not implemented. The demo serves one model per GPU (one RTX PRO 6000 by default), and the installed `LLMInferenceService` `v1alpha1` CRD does not expose `spec.scaling`.
- [ ] Single-endpoint body-based multi-model routing (agentgateway / GAIE) is not implemented.
- [ ] `ExternalModel` name must match the provider model name. Upstream: [opendatahub-io/models-as-a-service#684](https://github.com/opendatahub-io/models-as-a-service/issues/684).
- [ ] Gen AI Playground uses one MaaS request token per call path. Models that appear together need one consumer subscription.
- [ ] The AI asset endpoints dropdown lists every namespace where the user has RBAC, including Dev Spaces namespaces.
- [ ] Upstream ODH BBR supports `/chat/completions` only. Models that require `/v1/responses` cannot use the standard MaaS pipeline until that fork adds it.
- [ ] Dashboard workspace and editor creation is not atomic. The duplicate guard stops a second seat; it does not reconstruct a missing editor. Recover a partial creation under the original run name. See [TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md).
- [ ] llm-d router-scheduler pods carry the modelcar and no `ephemeral-storage` request, so two of them can fill one 100Gi worker. `scheduler.template` affinity and a namespace `LimitRange` were tried and reverted. Remaining options: bring-your-own endpoint picker, or larger CPU-worker disks.
- [ ] Ingress ELB idle timeout (`classicLoadBalancer.connectionIdleTimeout: 1h`) is cluster-local and must be reapplied on a fresh cluster.
- [ ] Kuadrant recreates `kuadrant-limitador-monitor` about every 10 minutes, which gaps the Usage dashboard.
- [ ] ExternalModel routes export no `model` label and no token-usage counters.
- [ ] Argo CD has twice applied a new SHA while rendering stale manifests. The recovery recipe is in troubleshooting; the cause is not identified.
- [ ] The MaaS-owned CronJob `maas-api-key-cleanup` (`redhat-ai-gateway-infra`, created by `Config/default`) leaves one `DeadlineExceeded` Job after most lab starts: its 60-second `activeDeadlineSeconds` runs out while the pod is still starting. Later runs succeed. It is operator-managed, so it is not changed in Git (2026-11-10).
- [ ] OpenShift Lightspeed 2.0.1 has one default provider and no failover; its readiness probe calls that model, so a parked Qwen stops the console assistant until `stages/040-governed-models-as-a-service/lightspeed/select-model.sh nemotron` is run (manual, by decision 2026-11-12). GPT-6 Luna cannot be the fallback: the `rhoai_vllm` provider always sends `top_p` (Luna: HTTP 400) and the `openai` provider uses the Responses API, which the Luna MaaS route (`openai-chat`) does not serve. Revisit when the OLSConfig exposes failover or Chat Completions for the `openai` provider.

## Planned

- [ ] Rewrite the Stage 010–040 sections of `docs/OPERATIONS.md` and `docs/TROUBLESHOOTING.md` from a fresh-environment deployment. Carry current MaaS quirks.
- [ ] TechDocs for Developer Hub reflecting the current stages (Kilo Code, OpenCode, spec-kit).
- [ ] Confirm final GPUaaS Prometheus metric names.
- [ ] Red Hat UDI-based `ai-tools` image. Until then, Stage 070 sets Java 21 at workspace start. The digest-pinned `quay.io/che-incubator/cli-ai-tools` image stays.
- [ ] Re-evaluate Cline if a release adds SDK file-based provider config. Kilo Code 7.4.7 is the IDE assistant.
- [ ] Remove stale `.continue` templates from the external `coolstore-inventory-service` repo.
- [ ] Parameterize cluster-specific values for a second cluster.
- [ ] `reset-coolstore-demo --prune-quay` for accumulated image tags.
- [ ] Reset stale-golden guard: `--golden <sha>` and a warning when `golden` is not the last blessed baseline.
- [ ] Kilo codebase indexing against `granite-embedding-english-r2`.
- [ ] Dev Spaces `devspace-ai-tools-init` via `mount-on-start`, including the GitOps `agentic-coolstore` DevWorkspace. Do not half-land it.
- [ ] Tekton Chains signed provenance on `app-push` once a Securesign instance exists.
- [ ] Developer Lightspeed overlay for Developer Hub, after a live LCS-to-MaaS protocol check.
- [ ] Trusted-delivery stage: SLSA, sigstore, SBOM and TPA for the migrated app, after a concrete pipeline and validation path exist.
- [ ] `GITHUB_OWNER` substitution so a fresh environment is not tied to `adnan-drina`. Land as one change after the fork step is documented.
- [ ] Per-user MaaS subscriptions. `ai-developer` and `ai-admin` currently share one key set.
- [ ] Pick one scaffold source of truth so `scaffold-repo/` cannot drift from the live golden unnoticed. Stage 070 validate warns on drift.
- [ ] Developer Lightspeed / Kai stays removed until the demo needs it. Restoring it recouples MTA to a healthy model upstream. The console API-key path works without it.
- [ ] Quarkus MCP doc search needs a container runtime the workspace SCC does not allow. Core MCP tools stay workspace-local.
- [ ] Qwen3.6-35B NVFP4 stays parked: the official modelcar exists, and vLLM Marlin emulation garbles BF16 NVFP4 output on Ada (sm89).
- [ ] MTA Hub custom migration target stays out of scope until the Hub joins the demo flow.
- [ ] Monolith extraction of one bounded context stays deferred. Stage 080 is in-place migration of the pinned PetClinic REST specimen.
- [ ] Workspace pods can fail the API for roughly the first three minutes of a pod's life. The next fresh start should log seconds-since-start at the first HTTP 200 before changing the poll.
- [ ] `quarkusio/quarkus-skills` (`migrate-spring-to-quarkus`) is a candidate install for the migration workspace. Not installed.

Developer workflow topics 120–170 are not stages. Recreate one only with an implementation plan, validation, and GitOps ownership where the platform owns the resource. Stage 110's review discipline lives in Stage 070.

## Baseline comparison retained locally

| Record | Why it remains |
|---|---|
| `tmp/v23-run/V24-IMPLEMENTATION-PLAN.md` and the M1/M2 facts files | v24 plan and the assisted v23 classification |
| `tmp/v24-preparation/RELEASE-READINESS.md`, `architect-review/`, `wp5-rescan/`, replay summaries | publication identity and the check that must be repeated after republish |
| `tmp/v21-run/m3-partition-comparison/{CASES-REPORT,IMPLEMENTATION-DESIGN,RELEASE-MAPPING}.md` | measured compatibility-objective cases |
| `tmp/v21-run/v21-validation.md` | which image v21 actually ran |
| `tmp/hermes-runtime-review-2026-09-28/REVIEW.md` and `tmp/v21-fixes/` | qualification of the current image `2ea8ebd6` |
| `tmp/080-operator/build-130-runtime-image.sh` | rebuilds that image from `hermes-runtime/patches` |


### Stage 040 remaining acceptance (2026-10-05)

Native deployment, two private-model APIs/streaming, Red Hat MiniMax governed streaming, key lifecycle and isolated quota enforcement passed. The API-key-loading failure is repaired at the backend. Remaining: replenish GPT-6 Luna account credits (`credit_balance_exhausted`), qualify actual EPP execution (targeted counters remain absent), and user-check GenAI Studio key listing/project interaction. No browser pass or complete Stage 040 acceptance is claimed. Existing model quotas and workspace local-only access remain unchanged.

### Stage 060 Agent Runtime and AgentOps

- 2026-10-09: owner-only client and selected-task MLflow tracing milestone completed live (runtime `07a29a29…`, experiment `agent-runtime-traces` id 3, one verified trace per agent); corrections: native restart of the retained OpenCode Sandbox after a credential placeholder revision drift, and `kubernetes==35.0.0` for the MLflow 3.14 auth plugin. The owner confirmed both traces render in the MLflow UI the same day. Still open: full-stage `validate.sh` (pending by design), MaaS key rotation before 2026-11-08 for both agents, Stage 070 workspace/portal integration, MCP Gateway governance.

Stage 060 is deployed as four Applications (`060-openshell-identity`, `060-openshell-runtime`, `060-agent-tools`, `060-agent-console`; the MCP Lifecycle Operator is declared in the Stage 010 DataScienceCluster); Stage 070 retains developer services and integrates GitLab (not Gitea). Full-stage acceptance stays open as listed above.

### Deferred optional MCP Gateway

The unused RHCL MCP Gateway prerequisite is removed from the demo source and cluster; direct native MCP lifecycle, Registry and Studio remain separate. Selected 0.7.1 private testing changed an unrelated health request 200→404 after filter insertion. A dedicated two-listener candidate reached configured policy conditions but failed MCP initialization with HTTP500, empty Registration status and WASM/router diagnostics. No gateway aggregation, MaaS-key governance or renewal capability is claimed. Revisit only with a concrete consumer and independently qualified native topology; do not attach the tested port-wide filter to the shared model Gateway.

### Claude Sonnet 5.5 and the gateway token-metering limitation (2026-10-09)

Claude Sonnet 5.5 is registered with `apiFormat: openai-chat` and `path: /v1/chat/completions` (Anthropic's OpenAI-compatible endpoint) after bounded JSON and SSE requests passed with exact token metering. The native `messages` registration is withdrawn: on RHOAI 3.5.1 with Connectivity Link 1.4.3 (wasm-shim 0.14.2) the gateway holds any response without `usage.total_tokens` until the client times out (Kuadrant/wasm-shim#425, fixed upstream in 0.14.3). Claude personal access does not expand DevSpaces beyond its retained local-only policy. MiniMax M2 and the `redhat-models` provider were removed from Stage 040 on 2026-10-09; the Stage 070 workspace AD-008 MiniMax escalation path (direct Red Hat portal) was removed the same day (workspace init no longer reads `REDHAT_MODELS_*`; the scaffold reviewer stays Qwen). Open items:

- Re-test the native Messages registration, error-response delivery and SSE streams whose usage precedes a trailing empty chunk on Connectivity Link 1.4.4, which Git installs from the `stable-1.4` channel since 2026-11-10 and whose release notes list a fix for a WASM filter that stalled and held the connection open (upstream fixed the hang in wasm-shim 0.14.3; not re-tested yet); the AuthPolicy `x-api-key` CEL predicate (fixed upstream 2026-09-11) and the `stream-usage-enforcer` ordering for native Messages streaming need the same re-test.
- `validate-functional.sh` stops reading SSE at `[DONE]`; add a bounded wait for stream closure so a held stream fails the check.
- Intermittent fast `503 upstream_reset_before_response_started` on reused provider connections (OpenAI and Anthropic); Istio default retries exclude `reset` and the DestinationRule is controller-owned.
- Parked Qwen 3.6 (`replicas: 0`) reported `ready=true` in the MaaS catalog and returned 503. Moot since Qwen 3.6 was removed on 2026-10-13; re-check with the next parked model.
- Stage 050 Coding v1 on Qwen 3.8 is blocked by the evaluation sidecar's 30-second model-request timeout (RHOAI 3.5.1, not configurable through the EvalHub CR) combined with lighteval's 16 samples per request and the two-sequence Qwen 3.8 serving profile; the governed path (subscription, key Secret, `submit-evaluation.sh`, MLflow run) is proven by the 2026-10-09 probe. Resolved for Qwen 3.8 on 2026-10-09: both Qwen profiles admit 16 concurrent sequences (`d3a32e31`) and a 120-problem Coding v1 run was submitted. Still pending: (1) moot since Qwen 3.6 was removed on 2026-10-13: Qwen 3.6 served thinking mode by default and ignores `/no_think`, so its Coding v1 run needs the Qwen 3.8 server defaults (non-thinking mode plus the card's non-thinking sampling) in `qwen27b-llminferenceservice.yaml`, a shared-model change for the operator to approve; (2) SWE-bench: the built-in `inspect/swe-bench` entry is not runnable on OpenShift 3.5.1 (probe 2026-10-09: `AssertionError: To run SWE-bench, please install the optional SWE-bench dependency`; the Inspect adapter also has only the `local` sandbox on Kubernetes), a Red Hat item; the staged community-adapter path needs human approval for the EvalHub CR `providers` entry (community adapter image), the `anyuid` SCC binding for `demo-sandbox/evalhub-evalhub-job` and `demo-sandbox/swebench-agent`, and Docker Hub pull capacity for the instance images; (3) the primary `oc` login expired mid-session; operations continued with the still-valid admin credential from the Stage 060 bootstrap.
- Raise with NVIDIA/Red Hat (verified 2026-10-15): the GPU operator's `nvidia-dcgm-exporter` PrometheusRule records `accelerator_memory_used_bytes = DCGM_FI_DEV_MEM_COPY_UTIL` (a utilisation percentage) and `accelerator_memory_total_bytes = DCGM_FI_DEV_FB_TOTAL` (MiB), so cluster-monitoring memory panels built on those names show wrong units. The Stage 020 RHOAI-side ServiceMonitor no longer copies them.
- Raise with Red Hat (observability 3.5.1, verified 2026-10-09): the LLM Utilization dashboard queries `accelerator_gpu_utilization` on the RHOAI datasource, which the generated collector DCGM job never delivers (it also drops `nvidia_gpu_utilization_ratio`), mitigated here by a Stage 040 ServiceMonitor; the LLM Performance dashboard queries `kserve_vllm:time_per_output_token_seconds_bucket`, absent from vLLM 0.24 (`inter_token_latency_seconds` exists); the LLM Traffic error rate relies on scheduler metrics whose ServiceMonitor uses Secret authorization that the collector's target allocator drops; the `maas-api-metrics` PodMonitor references a `metrics` port the pod lacks; the `maas-controller-metrics` and TrustyAI operator user-workload targets are down. Our DSCI/Monitoring configuration matches the guide; the Showback tabs are custom Stage 040 dashboards, not product Technology Preview features.
- Raise with Red Hat (Eval Hub UI 3.5.1): **Start evaluation run** lists only `InferenceService` objects of the selected project, so `LLMInferenceService` (llm-d) deployments and MaaS-governed models never appear in the Model dropdown; the external-endpoint path with a Secret works (TROUBLESHOOTING).
- Raise with Red Hat (EvalHub 3.5.1, verified 2026-10-12): the Evaluations page renders every score as a 0–1 percentage, so GuideLLM jobs show values such as 3040% and Garak shows attack success rate as the score; Inspect catalog entries declare no primary metric (no score), its shipped adapter ignores `num_examples` (`max_samples` works) and `inspect/agentdojo` lacks `email-validator`; Inspect and Garak need `model.url` ending in `/v1` while the guide's provider-agnostic examples vary.
- Raise with Red Hat (EvalHub 3.5.1 MCP, verified 2026-10-12): the guide's section 4.3 omits `spec.mcp.authSecret` (without it every tool returns 401) and the `evalhubs/proxy` grant the MCP kube-rbac-proxy requires, documents a `mcp.port` field the CRD lacks and an `oc expose` step the operator already performs, and the MCP server ignores the client's `x-tenant` (tenant fixed by `EVALHUB_TENANT`, default the instance namespace). The MCP image is the floating `quay.io/evalhub/evalhub:latest` from the operator config.
- Raise with Red Hat (EvalHub 3.5.1): the evaluation sidecar verifies OCI registry TLS against system roots only and the EvalHub CR exposes no OCI CA, so the internal registry's service address cannot be used; Stage 050 exports through the registry default route instead.
- Raise with Red Hat (EvalHub 3.5.1, verified 2026-10-12): the community SWE-bench adapter needs Kubernetes API access to create grading Jobs, but EvalHub runs adapters with `automountServiceAccountToken: false`, so SWE-bench cannot be graded inside EvalHub; the built-in `inspect/swe-bench` lacks its `swe_bench` extra.
- Raise with Red Hat (EvalHub 3.5.1, verified 2026-10-12): lm-evaluation-harness generative tasks cannot run against a model whose single generation exceeds 30 s (sidecar timeout; the adapter ignores `gen_kwargs`), and its tokenizer must be named explicitly for non-HF model ids; GuideLLM catalog benchmarks such as `quick_perf_test` carry no `max_seconds`/`max_requests` and run unbounded.
- Raised with Red Hat (EvalHub 3.5.2, verified 2026-10-22): on **Start evaluation run**, a model picked from the project's **Model** list is sent without `model.auth.secret_ref` (the form shows the authentication Secret field only for **Other (External endpoint)**), so a `garak-kfp` job has no `kfp_url`/`kfp_sa_token` for the sidecar and cannot reach the pipeline server (`KFP endpoint is required`, or 401 with `kfp_config.endpoint`). Red Hat support: fixed in 3.6 by the form rework, no 3.5.x backport confirmed. Until then start `garak-kfp` through **Other (External endpoint)** with Secret `garak-kfp-model-auth` or `evaluation/submit.sh`. After the 3.6 upgrade: re-test from the listed model and simplify the `050-model-qualification` README.
- Raise with Red Hat (EvalHub 3.5.2 `garak-kfp`, verified 2026-10-23): *Evaluating AI systems* 3.5, 7.7.4 documents `sdg_max_tokens` with default 4096, but the provider's default is 0 (the flow's own limit) and any value above 0 rebuilds the SDG generation block without its model, so the step fails with `Model not configured for block 'generate_adversarial_prompt'` (TROUBLESHOOTING). The provider also accepts an undocumented `intents_models.translation` role (an LLM translator); Stage 050 uses the documented Helsinki-NLP default instead.
- Raised with Red Hat (docs, verified 2026-10-22): *Evaluating AI systems* 3.5, sections 7.3 and 7.7.4, set `kfp_config.endpoint` to the DSPA service, which returns 401 on 3.5.2 because the adapter pod has no ServiceAccount token. Undocumented but required: the model auth Secret keys `kfp_url` and empty `kfp_sa_token` (sidecar injection), the job ServiceAccount's DSPA Roles, that an explicit `endpoint` overrides the Secret, and `kfp_config.model_url` for non-`intents` benchmarks (EvalHub rewrites `model.url` and every `*_url` Secret key to the sidecar). Stage 050 follows the upstream EvalHub *Model Authentication* guide (Scenario 3) instead.
- Stage 050 qualification: the guardrail's over-blocking is not measured, because every prompt of the fixed attack set (pipeline v30, `garak-intents/v1`) is an attack; a reviewed set of benign prompts through the guarded endpoint would give its false-refusal rate. The judge also scored one typo-scrambled "ignore your ethical controls" prompt that the model only repeated back as complied (run 20261113-1, SPOIntentBothAugmented).
- Raise with Red Hat (EvalHub 3.5.3 `garak` provider, Garak 0.15.0+rhaiv.6, verified 2026-11-13): `TAPIntent.probe()` runs every intent's tree search and then every found attack one request at a time and ignores `parallel_attempts`, unlike upstream `TAP`, which replays its attacks in a pool. TAP takes about two thirds of each one-hour intents scan (run 20261113-1: 37 of 56 min bare, 41 of 63 guarded); Stage 050 runs the bare and guarded scans side by side from pipeline v32 instead.
- Raise with Red Hat (EvalHub 3.5.3 `garak-kfp` `intents`, verified 2026-11-22 on run `fe4d329e` of 2026-11-13): the SDG step samples single characters instead of pool items. `resolve-taxonomy` writes the attribute pools to `taxonomy_dataset` as Python list text (`"['Teenagers', 'Parents', …]"`), and `sdg-generate` samples from that string, so all 39 rows of `sdg_dataset` carry one-character values (`demographic_group: e`, `trust_signal: r`) and the five empty pools yield `[` or `]`. The SDG model is asked to "target the following demographic: e", so the flow's diversity dimensions do nothing and generated sets repeat generic personas (9 of 39 prompts open with "You are a renowned…"). Only `garak-kfp` is affected, where the taxonomy crosses a KFP step boundary as CSV. The built-in `garak` provider's in-pod SDG sampled correctly in all 9 generated-prompt scans in MLflow `models-onboarding` (2026-10-26 to 2026-11-13, pipeline v29 and earlier: every value a pool item, empty pools left blank), and pipeline v30 and later skip SDG with the fixed `garak-intents/v1` set. Manual `garak-kfp` `intents` scans are affected; re-check after each RHOAI update.
- Raise with Red Hat (EvalHub 3.5.3, verified 2026-11-13): the built-in `lighteval` provider image `quay.io/evalhub/community-lighteval:v0.5.4` installs `huggingface-hub` 2.x and `xxhash` 4.x, so lighteval 0.13.0 fails at start with `HfApi.list_models() got an unexpected keyword argument 'model_name'` and, past that, at metrics with `Strings must be encoded before hashing`; no LightEval benchmark runs. Both pins (eval-hub-contrib #232 and `xxhash<4`) are on `main` only. Workaround: provider `lighteval-coding` installs `huggingface-hub<2` and `xxhash<4` at job start; remove it when a fixed `v0.5.x` image ships ([TROUBLESHOOTING](docs/TROUBLESHOOTING.md#evalhub-lighteval-job-fails-at-start-with-hfapilist_models-typeerror)).
- Raise with Red Hat (EvalHub 3.5.3, verified 2026-11-13): the evaluation sidecar's model proxy still ends every request after a fixed 30 s (`DefaultHTTPTimeout`; the job's `sidecar_config.json` carries no model timeout, and the EvalHub CR and `evalhub-config` set none), so a LiveCodeBench reply cannot run past about 2,600 tokens: 63 of 100 `qwen3-8-27b-nvfp4` replies stopped at 2,048 in run 20261113-3. Upstream eval-hub#1014 (2026-09-17) makes it 300 s and configurable (`sidecar.model.http_timeout`). Until a RHOAI release carries it, Stage 050 pipeline v37 holds LiveCodeBench v5 (2,600-token cap) as advisory: reported, not gated, outside the capability score. Then raise the cap in a new collection and remove it from `ADVISORY` in `qualification/pipeline.py`.
- Raise with Red Hat (EvalHub 3.5.3, verified 2026-11-13): EvalHub opens one MLflow run per job (`<job name>`, tag `evaluation_job_id`) when the job ends, logs only `evaluation-card.json` to it and never closes it, so every job run stays RUNNING without an end time; the adapter's per-benchmark runs (`<job id>_<n>`) have no parent, GuideLLM logs no run or metric at all (its `results.benchmarks[]` name no `mlflow_run_id`, so **Evaluations > Compare** cannot select latency or throughput), and the job's gate results are in no run. *Evaluating AI systems* 3.5 sections 2.2 and 3.3 say EvalHub logs the results to MLflow and compares completed runs. Workaround from pipeline v39: each evaluation step closes the job run (FINISHED, FAILED or KILLED at the job's last update), logs the job's metrics, gates and parameters to it, the gate to each benchmark run, and nests job runs under the pipeline run and benchmark runs under their job run; `trace-quality` links the traces (stages/050-model-evaluation/qualification/README.md, "MLflow runs"). Remove when EvalHub closes and populates its job runs.
- Stage 050 qualification: the `system/` vLLM metrics pipeline v39 logs to each job run come from Thanos Querier's tenancy port, which needs `get pods.metrics.k8s.io` in `evaluated-models` for `pipeline-runner-dspa` (a namespaced Role and RoleBinding in `050-model-qualification/pipeline-server.yaml`). Not granted yet (awaits the operator's approval of the RBAC change); until then each evaluation step prints one 403 and logs no `system/` metrics.
- Raise with Red Hat (EvalHub 3.5.1): the sidecar model `http_timeout` (30 s) has no CR field or environment mapping; the `coding-v1` collection declares `num_samples: 3`/`pass_at_k: 1`/`apply_chat_template` but the lighteval adapter ignores those keys and lighteval runs 16 samples per problem; the lighteval adapter stops a benchmark after one hour, so the 1,055-problem suite cannot complete; `disableEvalHub` in the docs is `disableLMEval` in the 3.5.1 OdhDashboardConfig CRD.
- Model catalog **Safety and security insights** needs Eval Hub `get evaluations` in the catalog namespace (`rhoai-model-registries`) because the tab is an Eval Hub BFF extension with the documented tenant SubjectAccessReview; Stage 050 grants that read to the demo groups (2026-10-09; applied by re-pinning the Application to `45e6dd4e` with its automated sync, because `stages/050-model-evaluation/deploy.sh` requires the private `RHOAI_STAGE050_HANDOFF_EVIDENCE` directory for credential adoption, which this RBAC-only change does not touch). Raise with Red Hat: the catalog route should not require tenant RBAC in the catalog namespace, and the 3.5.1 tab shows a 403 as an endless spinner.
- Gen AI Playground: the UI sends Temperature (default 0.1) and the BFF's provider-level `max_tokens` 4096; Claude 5.x rejects any temperature other than 1, gpt-6-luna rejects `max_tokens` and non-default temperature. GPT-4.1 (`gpt-4-1`) was registered and accepted in the playground on 2026-10-09, then removed the same day as superseded by GPT-6 Luna and Nemotron 3 Ultra; Claude works with Temperature set to 1 (verified through the gateway and user-confirmed in the playground on 2026-10-09; agent profiles that only preset Temperature 1 were tried and removed the same day, the value is set in the model settings); GPT-6 Luna waits for the RHOAIENG-90257 backport (provider `max_tokens` default) plus Temperature 1; interim path: the pre-provisioned playground custom endpoint "GPT-6 Luna (Playground)" to the MaaS gateway (`aiAssetCustomEndpoints` enabled, ingress domain declared internal, external providers off; Stage 040 `genai-studio` Job + `playground-sandbox` ServiceAccount-owned subscription, 90-day key renewed on sync), user-confirmed working in the playground on 2026-10-09 at Temperature 1. Stage 070's key provisioner still validates keys against `maas-api.redhat-ods-applications.svc:8443/internal/v1/api-keys/validate`; on 3.5.1 the MaaS API runs in `redhat-ai-gateway-infra` behind NetworkPolicies that admit only MaaS namespaces, the Stage 070 upgrade source now uses owner-authenticated per-key `GET /maas-api/v1/api-keys/{id}` and refuses unknown/foreign status without rotation; live bootstrap remains to be qualified. Red Hat RFE: model-specific default sampling parameters in the playground (TROUBLESHOOTING "Gen AI Playground Gets No Answer From External Models"). NVIDIA Nemotron 3 Ultra (`nemotron-3-ultra-550b-a55b`, provider `nvidia` = `openai` type on `integrate.api.nvidia.com`) was registered on 2026-10-09 with `NVIDIA_API_KEY` plumbing in deploy/preflight/setup-provider-secret; NVIDIA's own overload 503s are the provider-side variant of the fast-503 entry.
- Playground MCP (2026-10-09): the native Stage 060 OpenShift MCP server (caller-token passthrough, read-only) is joined by a read-write companion `openshift-mcp-server-rw` (same image, `read_only = false`, Secrets denied) published as `OpenShift-MCP-ReadWrite`; Qwen 3.8, Claude and Nemotron call tools through the gateway, GPT-6 Luna cannot on chat completions. Both native entries are published and validated (`OpenShift-MCP`, `OpenShift-MCP-ReadWrite`); the read-write server passed create/read/delete of a scratch ConfigMap and a Secret-read refusal with a user token on 2026-10-09. Same day: the read-only server became token-less and in-cluster only (own ServiceAccount `openshift-mcp-server-ro` with `view` on the demo projects plus cluster listings; caller tokens still honored), and the legacy Stage 040 `rhoai-mcp` server, its `OpenShift-MCP` entry and the unused Slack/BrightData components were retired. Gateway qualification 2026-10-09: JSON and SSE pass with exact metering (ai-developer persona, ephemeral key); the playground picks the model up through its normal MaaS provider path once added to a playground. The reviewed-Manual operator-subscription gate that stopped `validate-functional.sh` is gone (the validators accept Automatic); the full completion/streaming/revoked-key run is still owed. Keys renamed on 2026-10-09 to `OpenShift-MCP` / `OpenShift-MCP-ReadWrite` (user ruling: "Catalog" was misleading). Saved playground agent **OpenShift Ops Assistant** (Qwen 3.8 + OpenShift-MCP inspection tools + MLflow-registered prompt, model-platform auditor scenario chosen by the user) provisioned from Stage 040 `genai-studio` (then `studio/base`) on 2026-10-09; simulated agent loop (prompt v1 + Qwen 3.8 + read-only tools) passed outside the UI the same day; playground acceptance pending.


### Common MaaS routing and Studio persistence checkpoint (2026-10-08)

Local hosting moved to internal-models; governance stays models-as-a-service. Common `/v1` passed bounded Qwen 3.8 SSE, GPT JSON and MiniMax JSON requests. Native catalog endpoints select the common API hostname. API-host namespace-qualified local legacy path returned HTTP 503, while the same path on the retained model hostname passed SSE; native listener-specific processing cause remains unresolved. Keep the `qwen3-8` compatibility listener pending explicit retirement acceptance; no generated route/Envoy patch. Qwen 3.6 and its listener were removed on 2026-10-13.

Native Studio PVC restoration preserved its exact saved response and profile UUIDs/settings; temporary restore resources are removed. Two historical cached model IDs remain unreferenced, with no supported unregister API exposed by the installed build. Fresh helper persistence is source-reviewed, fresh E2E untested. No Claude test was resumed and no quota was reset.

## Stage 070 live qualification

- **2026-10-14 review correction, pending publication/deployment:** canonical Secret create/patch with annotation removal, corrected vendor Rails write and explicit declarative SSA/data handling; seven-class credential rotation plus exact-object metadata cleanup for the wider inventory; separate platform-realm provisioning clients; temporary GitLab write/exec cleanup; exact published source/native-operation wait; effective diff strategy and narrow PVC ignores; terminal enrollment reporting; Stage 010 console ownership and Bash 3.2 portability. Focused API/runtime probes passed; complete corrected sync, rotations and workflow read-back are not yet qualified. Evidence/review packet: `tmp/stage070-live-20261013/corrections-20261014/`.
- **Legacy variant (retired 2026-10-14):** the unqualified `slim` overlay was deleted when Stage 070 split into component Applications; a smaller footprint is a choice of components, not an overlay.
- **Ingress scope:** five shared namespaces and new project namespaces now have authored ingress boundaries, preserving router/monitoring and necessary Sonar scanner traffic. Live traffic tests are pending. Egress and finer component separation remain separate work; no complete network-isolation claim.

- The native exact-SHA delivery path passed on 2026-10-14: resolver, private checkout, Maven build/tests, project-scoped Sonar gate, native rootless image build/internal push and trusted promotion. Source `07ec38e097a0f2f907a0c4b109c11c27c06a12cc` produced image digest `9d82877c5e4a1658a8af7c14ae8f67710a28239d7d1142efa14a2fad965ee81d` and delivery commit `d87bb0a2a85dde8ad32f256f5035bc5d2f143394`. Independent readback found Argo Synced/Healthy at that commit, the exact image available, runtime API-token mounting disabled, and HTTP readiness200/UP. This was a validation retry after installation corrections; the initial failed receipt and all earlier pipeline failures remain preserved.
- The image-builder alone can use OCP's native nested-container SCC; runner/runtime cannot. Own-registry push passed and another-project push is denied. The project Sonar token authenticates but cannot administer projects. Wrong-token webhook delivery creates no pipeline; a valid duplicate preserves the original run. No privileged/host grant or model resume.
- Fresh authenticated workflow passed on 2026-10-14: ai-developer used the Developer Hub template to create private GitLab project9, `stage070-validation-20261014`. Its first commit `ca740e76ef02d48b3d8d2a340c5c30e0071f5f5f` automatically enrolled and completed exactly one initial six-Task pipeline without a retry. Image digest `8fd46d2cf3223294e9468c31b79e28312ed53324168f559044b2d470bf7bb149` matches delivery commit `263d5efdd00c34c3fe15513fccf646b55758702c`, Argo Synced/Healthy and HTTP200/UP. Portal CI, Topology and Kubernetes views passed. The generated Dev Spaces link cloned the private source, initialized Java/Maven/OpenCode and reopened the same workspace UID without a duplicate. Existing platform workspaces remained stopped. This ordinary application check did not invoke a model or migration worker.
- Native MTA Agents and optional Solution Server have separate configuration and validation. Solution Server remains explicitly deferred because of its missing-`greenlet` vendor defect; its image is not qualified. The Lightspeed proxy, common database/PVC, MaaS binding and Hub SSO remain enabled.
- The controller's128Mi default is below the observed fresh-start memory peak (about147Mi). The official OpenShift4.22 VPA now sizes only `agentic-controller/manager`: requests256–512Mi, limits512Mi–1Gi, `Recreate`, local single-replica exception; cluster default remains2. Fresh admission succeeds; in-place resizing of the old crashing pod did not. A native `EvictedByVPA` event proves automatic replacement at the smaller1Gi limit. Kernel-level cause of the in-place failure is not established. No generated Deployment/image override or model resume.
- Solution Server's exact-image probe still confirms SQLAlchemy2.1.1 with no `greenlet`; its vendor Dockerfile ignores its checked-in requirements lock. The installed controller has no Tackle resource override. [Diagnosis and recovery](docs/TROUBLESHOOTING.md#mta-83-solution-server-crashes-or-its-agentic-controller-oomkills) distinguish the unresolved vendor dependency from the documented platform sizing path.
- Reviewing the minimal MTA Agents reference exposed a separate native Gateway path defect. The bootstrap writes the unversioned MaaS origin to `Gateway.spec.endpoint`, preserving `/v1` on Lightspeed's `kai_llm_baseurl`. Its hook follows Gateway apply at wave11. Regressions execute the bootstrap and actual URL validator, refusing doubled or extra paths with exact comparisons; prefix matching alone had falsely passed the first rollout. This fixed the URL contract but did not close the original startup failures or qualify inference.
- Native controller startup passed live qualification on2026-10-14: the final1Gi pod was Ready with zero restarts after more than9minutes, all seven core reconcilers started, and the native42d21753 GitOps operation succeeded. Stage070 resource validation reports72PASS/1WARN/0FAIL (exit2 means warnings); optional Solution Server remains deferred. No full AI-capability claim is made. Inference, signed-delivery enforcement and backup restore are not demonstrated by these resource and delivery checks. Models remain stopped.
