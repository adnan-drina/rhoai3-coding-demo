# Stage 130: AI-Autonomous Migration with an Agent Harness

The previous stages built the AI maturity ladder one rung at a time, and both stages end with a human driving every cycle. This stage asks the next question: what has to be true for an agent to carry a whole-application migration largely on its own?

Legacy applications are not just expensive to maintain. They are an expanding attack surface. AI-powered exploit tools lower the cost of finding and weaponizing vulnerabilities in outdated frameworks, and regulations are catching up: the EU Cyber Resilience Act makes vendors accountable for the security posture of every product they ship, including the libraries and runtimes underneath it. The migration backlog is no longer a cost problem alone; it is a compliance and security deadline that most teams cannot meet with manual effort.

This demo stage answers with two complementary paths on the same governed platform: assisted modernization through Migration Toolkit for Applications turning a legacy codebase into an inventory of concrete, prioritized migration issues, and autonomous migration where an agent harness takes a legacy service end-to-end to Quarkus with evidence-grounded mechanical decomposition, bounded implementation loops, and a trusted software supply chain pipeline that enforces quality and security before anything merges.

Application domain experts remain essential. Agents handle the volume (hundreds of files, thousands of import rewrites, test scaffolding), but domain experts define what correct migration means: which business behaviors must be preserved, which integration contracts matter, where the analysis findings are real issues versus acceptable deviations. The harness encodes their judgment as guides and sensors; they improve those assets after each run rather than reviewing every line the agent writes.

The harness must be reusable from the outset. PetClinic is the current proving application: fixes must operate on measured framework capabilities and application evidence, without embedding its business assumptions in shared components. After PetClinic succeeds through the release gates, a new application will test that independence. This is a required design boundary, not a claim that portability is already demonstrated; [SAD §2.1](SOLUTION-ARCHITECTURE.md#21-specimen-independence-required-architecture-2026-09-14) defines the boundaries and checks.

## What You'll Do

**Historically demonstrated demo spine (Acts A–E):** provision a governed migration workspace → establish MTA migration evidence → **watch Hermes Kanban before dispatch** → audit with `list` / `show` / `runs` + verdict JSON. Spec Kit is **removed**. Migration is one mechanical loop (SAD v3, fix-until-green): tools compute a work list (MTA incidents, compiler diagnostics, failing tests, parity), the model fixes one file cluster per card, and a strict progress measure accepts, retains an unproven candidate, or reverts each step. It is implemented and locally fixture-tested (acceptance is a transaction over a verified candidate; every measurement records whether its tool ran) but gated: until `pins.planner.activation` is flipped by an Operator GO, dest-init mints **M1 ANALYZE only** and M2 refuses. That golden pin stays `not-activated`. Assisted v10 demonstrated toolchain execution, M2 planning, runtime parity through M4, and CI/CD/live Route deployment on an overlay beyond published golden `61ac38db` ([BACKLOG v10 readiness](../../BACKLOG.md)). That run is **assisted**, not autonomous proof. Full M5 `ACCEPT` / factory release remains open (outstanding qualifications). This assisted run does not establish clean repeatability.

Implementation architecture (design, M1–M5, governance, current implementation vs target) lives in [SOLUTION-ARCHITECTURE.md](SOLUTION-ARCHITECTURE.md). This README is the demo walkthrough. Do not copy either file into `scaffold-repo/`. Agents: consume and contribute using the SAD [§14](SOLUTION-ARCHITECTURE.md#14-documentation-and-contribution-boundaries). Bounded M5 delivery (prepare → existing `app-push` → live Route checks) is implemented; assisted v10 exercised that live path. Full M5 `ACCEPT` / factory ship is **not** claimed DEMONSTRATED while release qualifications remain.

---

## Step 1: Sign in to Developer Hub

1. Open the Developer Hub URL and sign in as `ai-developer` (OpenShift OIDC).

**What you should see:** the RHDH home screen with the catalog search bar.

---

## Step 2: Create your migration project from the template

Stage 120's template scaffolded a greenfield service from nothing. The migration template inverts the input: you bring an existing codebase.

1. Open **Self-service** and choose the **Application migration** template.
2. Provide the input the template asks for:
  - **Project name**: becomes the per-run destination repository, namespace, and workspace name (e.g. `coolstore-cart-v6`, `petclinic-rest-v2`).
  - **Legacy repository URL**: HTTPS Git URL clonable without credentials. Two demo inputs are maintained: the Coolstore **cart** service ([coolstore-cart-legacy](https://github.com/adnan-drina/coolstore-cart-legacy.git)) — small and stateless, good for a short workshop run; it ships no OpenAPI document, so M1 derives no behaviour-parity scenarios and records every entry point as unverified. The cart currently stops at M2: the golden carries only the PetClinic decision set (see BACKLOG.md, Open migration gaps) — and the **Spring PetClinic REST** service ([spring-petclinic-rest-legacy](https://github.com/adnan-drina/spring-petclinic-rest-legacy), pinned at v2.6.2), the validated showcase: a database-backed REST API with OpenAPI-generated DTOs, three alternative persistence layers, and profile-driven configuration — the shapes a real migration has to decide about. The monolith round used [mca-coolstore](https://github.com/rhpds/mca-coolstore.git).
  - **Needs database**: leave off for cart (stateless); enable for PetClinic and any legacy app that persists to a database.
3. Create, and watch the template run: fetch the migration scaffold → publish the **destination** repository → register it in the catalog (its first push bootstraps the namespace and pipeline through the platform dispatcher). The legacy code itself is **not** copied anywhere: the workspace clones it read-only at start, side by side with the destination, `/projects/legacy` next to `/projects/modernized`. There is no standing `mca-coolstore` DevWorkspace; MTA analysis runs in this factory seat. The migration contract in `migration.yaml` — packages, dest↔legacy leaf maps (`intra_package_maps`), acceptance path/shape, preserve/forbidden, `targetContract` — is **stamped by the app-migration template skeleton** from known demo presets (`coolstore-cart-legacy`, `spring-petclinic-rest-legacy`, `gs-rest-service-legacy`). These presets supply application data; they do not establish general harness support or runtime success. Unknown legacy URLs get `contract.status: undecided` rather than cart defaults. The dependency deriver applies `path_rewrites` and `intra_package_maps`, so a plan may emit a dest leaf that differs from legacy without breaking gate 3. Review the stamped contract after create; override a decided flag only when you intend to.

**What you should see:** a new catalog component for the migration **destination** (the legacy app never appears in the catalog), with links to the destination repository, Dev Spaces, and SonarQube, the same self-service pattern as stage 070, now wrapped around code that already exists.

> **Why this matters:** migration is where self-service pays off most. Nobody hand-wires analysis tooling, workspaces, and pipelines for every one of hundreds of legacy services. The template makes "start migrating this repo" a ten-second operation with every tool pre-approved by the platform team.

---

## Step 3: Analyze the legacy code with MTA

Before any agent writes a line, the supported product establishes the facts.

1. Open the workspace from the component page's **Dev Spaces** link about four minutes after the template finishes: the platform provisioner (a two-minute CronJob, after Argo CD bootstraps `<name>-dev`) creates the workspace identity `<name>-worker` first. The pre-start initializer clones `legacy/` onto a separate volume mounted read-only beside `modernized/` (your writable destination repository). Restarts verify the recorded source commit without updating it. The MTA extension pack installs on first start (1–2 minutes).
2. Click the **MTA icon** in the left Activity Bar (the Konveyor logo), then **Open Analysis Panel**. Give the panel a moment on first open: the Java language server initializes in the background (the workspace pre-configures Standard mode so the analysis provider registers without opening a `.java` file first).
3. Click **Start** (top right of the Analysis View). **Server Status** flips from `Stopped` to `Running`, which boots the analyzer engine inside the workspace. Leave **Agent Mode** off; the platform runs MTA analysis-only.
4. Click **Manage Profiles**. The legacy repository ships its own analysis profiles in `.konveyor/profiles/`; select `quarkus-profile` (Quarkus migration targets).
5. Back in the Analysis View, click **Run Analysis**. The first run downloads rulesets and scans the whole legacy tree (several minutes for a monolith; later runs are much faster as everything caches in the workspace).
6. Review the findings: the issue tree in the MTA panel, plus inline diagnostics directly in `legacy/` source files. Every finding is anchored to a rule, file, and line, with mandatory issues and effort estimates. Each run is also saved as machine-readable JSON at `legacy/.vscode/mta-core/analysis_<timestamp>.json` (the IDE path; the harness uses `migration/mta-findings.json` instead).
7. Keep the findings open. From this point on, the analysis is the **obligation checklist the agentic result must satisfy**. Completion additionally requires source-recorded runtime parity; neither a lower finding count nor the agent's claim is sufficient.

> **Expected panel state:** two informational cards are normal: *"GenAI
> functionality is disabled"* and *"Hub Configuration: No features
> enabled"*. They gate the Developer Lightspeed surface (the hub's
> Solution Server for AI remediation suggestions, and centralized Profile
> Sync), which this platform intentionally leaves off: the agent harness
> in `modernized/` is this exercise's remediation engine, and analysis
> profiles are versioned in the legacy repository (`.konveyor/profiles/`)
> instead of synced from the hub. Analysis itself needs neither.

**What you should see:** the analysis panel enumerating concrete migration issues in the legacy code, and squiggles in the legacy sources where each issue lives.

> **Console alternative:** the same analysis runs server-side in the MTA
> console (application launcher → MTA, which auto-redirects through
> **platform SSO**, the same OpenShift login as Developer Hub, with your
> MTA role resolved from the platform realm). Add the legacy repository
> to the Application Inventory, run the analysis, and open the report
> under the application's Reports tab. The in-workspace path above is the
> demo default: the findings land exactly where the agent will work.

> **Harness analysis path:** M1 uses the `mta-analysis` skill / `mta-cli`
> (kantra) and writes `migration/mta-findings.json` (plus session artifacts
> under `migration/`). The IDE panel above is for *human* exploration; the
> harness reads `migration/mta-findings.json` as migration-obligation evidence. Both paths
> use the same rulesets and targets from `migration.yaml`.

---

## Demo walkthrough (Acts A–E)

**Authority:** Research journey `source-analysis/demo-ux/20260808-e2e-demo-user-journey.md`;
Architect demo-surface decide; Deputy docs-only Stage-1 exception
`E-20260808T153444Z`. **Specimen for the prove path:** PetClinic Owner/Pet
(`petclinic-rest-v7-refac`) — pick one and stick to it.

| Act | Job | What you look at |
|-----|-----|------------------|
| **A** Arrive | Self-service workspace | RHDH → Dev Spaces; `/projects/legacy` (RO) beside `/projects/modernized` |
| **B** Grounded obligations | MTA checklist | Prefer `migration/mta-findings.json` (harness authority); IDE panel optional *human* exploration |
| **C** Plan without implementing | The work list (gated) | The plan is the tool-computed work list after a deterministic bootstrap; `decisions.yaml` is the only human input. On golden the activation pin is `not-activated`, so dest-init mints M1 ANALYZE only and M2 refuses at its first step. |
| **D** Watch the migration | Hermes Kanban | Pane A: `hermes kanban watch` **before** dispatch · Pane B: `dispatch` |
| **E** Audit close | Snapshots + verdicts | `list` / `show` / `runs <task_id>` + `migration/verdicts/*.json` — not more watching |

**Forbidden:** `outer-loop.sh`, `supervisor.sh`, `tail -f outer-loop.log`, starting
`watch` only after the run, inventing a sixth log surface.

### Act C — Plan (deterministic planner, activation-gated)

Planning is not an AI activity. M2 runs `bootstrap-destination` (a
deterministic Spring-compatibility baseline from a versioned mapping
catalog), `build-worklist` (JDK compiler diagnostics, tests, and the MTA
rescan clustered by file in a fixed order) and `admit-migration-plan`.
There is no ownership map and no capability graph: the work list is the
plan, and it is recomputed by tools after every accepted step. A missing
decision is an admission BLOCK, never an inference.

A run that decides `loop.plan_semantics: v1` also plans the known migration
responsibilities from the frozen source before any failure and seals a
semantic fingerprint of that initial plan, so equivalent pinned inputs give
the same initial plan. The golden selects it for new runs; a run keeps the
value it was created with (earlier runs stay off). It is qualified locally on
synthetic evidence, on recorded PetClinic M1 evidence, and by re-running the
M1 build and structure producers on two clean copies of the frozen source
(the MTA producer and the M2 destination analysis were not re-run); not by a
live run;
see
[§7.1 of the solution architecture](SOLUTION-ARCHITECTURE.md#71-repeatable-initial-plan-plan-semantics-v1-run-pinned).

On this revision the activation pin is `not-activated`: dest-init mints
**M1 ANALYZE** only and a hand-minted M2 refuses at
`assert-planner-activated.py`. That golden default is current. On the
workshop spine, stop after M1; do not improvise cards from prose.
Assisted v10 is a separate overlay record, not a change to this pin.

**Target result:** frozen evidence → deterministic bootstrap → work list →
admission → one loop card at a time → M4 runtime parity. See the
[solution architecture](SOLUTION-ARCHITECTURE.md#1-executive-decision).

### Act D — Watch (Track B replacement)

**Critical ordering** (Architect binding — empty watch after the run is not a defect):

```bash
cd /projects/modernized
export HERMES_HOME=/projects/modernized/.hermes/home
# terminal A — start BEFORE any create
hermes kanban watch --interval 1
# terminal B — seed M1 as a native Kanban task (no dispatch-phase wrapper)
hermes kanban create "M1 ANALYZE" \
  --skill paved-road-m1 \
  --workspace dir:/projects/modernized --json
# later phases: hermes kanban create … --parent <task_id>
# gateway-embedded dispatcher ticks; do not `kanban daemon --force`
```

Do **not** start M1 with a detached `mta-analyze-legacy.sh` — Hermes must own
M1–M5 orchestration (role, skills, `max_runtime_seconds`, recovery).

**Dashboard is not part of Acts A–E.** Operator-only Hermes dashboard (optional)
lives in `harness-refactoring/docs/DEMO-SURFACE-RUNBOOK.md` — **not** the demo
spine. Do not use Che Ports / Simple Browser for it.

Drill-down:

```bash
hermes kanban show <task_id>
hermes kanban runs <task_id>   # task_id required
hermes kanban log <task_id>
```

**Parallel pair (runs created from the current golden):** the board runs the M3
repairs one at a time, except for one pair of independent repairs that M2 selects
from the frozen plan. Those two run at the same time, each in its own git worktree
under `.worktrees/`, and each is integrated into the main tree one after the other
before review. `hermes kanban list` shows the pair as two running tasks with
`wt/` branches. Selection, isolation and integration are described in
[PARALLEL-M3-PILOT.md](PARALLEL-M3-PILOT.md).

**Honest exit of this act:** M4 **`PROVISIONAL_ACCEPT`** for Owner/Pet
(`ship=false`, kill-ratio `pending_threshold`) — not “migration finished and shipped.”

### Act E — Audit close

```bash
hermes kanban list
hermes kanban runs <task_id>
# open migration/verdicts/… — ship=false honesty
```

Optional: Stage 040 MaaS usage dashboard for the **metering** beat — not the
progress UI. Skip or label as future: factory push / Sonar green / M5 `ACCEPT`
unless observed in *this* environment.

| Surface | Maturity (live `petclinic-rest-v7-refac`, 2026-08-08) |
|---|---|
| `hermes kanban list` / `show` / `runs` / `log` | **DEMONSTRATED** |
| `hermes kanban watch` / `dispatch` | **DEMONSTRATED** (Owner/Pet) |
| `hermes dashboard` public `:9119` (`hermes-dash`) | **DEFINED** (operator appendix / runbook only; postStart best-effort, overlay `HERMES_WEB_DIST`) — **not** demo surface; not required for DEFINED→DEMONSTRATED |
| Dest named profiles `orchestrator` + `implementer` + `reviewer` | **DEFINED** in GitOps (create without `--clone`; `review_dispatch` true with reviewer). Dest-armed measurement **not** this sitting. OBJECT dest-apply dest-14. |
| Owner/Pet → M4 `PROVISIONAL_ACCEPT` | **DEMONSTRATED** |
| Owner/Pet → M5 delivery through `app-push` + live Route | **DEMONSTRATED** (assisted v10 overlay; not autonomous proof; not a full `ACCEPT`) |
| Owner/Pet → M5 full `ACCEPT` / factory | **Not** DEMONSTRATED (outstanding qualifications remain; kill-ratio pin required for `ACCEPT`; M4 `ship: false` is not the gate; clean repeatability pending v11) |

Evidence: `harness-refactoring/measurements/hermes-native-tracking/VERIFY.md`;
runbook: `harness-refactoring/docs/DEMO-SURFACE-RUNBOOK.md`.

Design (M-process, grounding, Hermes model pin, v1 leftover vs v2 target) lives
in [SOLUTION-ARCHITECTURE.md](SOLUTION-ARCHITECTURE.md). This README is the
walkthrough. Conflict rule: SAD wins for design; README wins for what you click.

---

## Step 7: The factory ships it (future / not demo spine)

> **Maturity:** **Not DEMONSTRATED** for the Owner/Pet slice in the live prove
> path. Label clearly if shown; do not imply the room will see this today.

Nothing merges on agent authority, and no human approval substitutes for the factory either.

1. After M5 (full `ACCEPT` path — **after** kill-ratio pin; a waiver cannot
   author ACCEPT),
   re-analyze migrated code; done is the Step 3 baseline resolved or the
   gate REFUSE with a remediation card.
2. Push from the workspace (Git credentials required). The report ends:
   "pushed; the factory pipeline decides."
3. Watch the project's pipeline: clone → build → SonarQube quality gate → image.
   **Red CI means autonomy failed the regulated exit**; green CI is the proof.
4. Spot-check optional. Gaps → improve guides/sensors (steering), not mid-run
   skill rewrites.

**What you should see:** findings delta recorded, tests green, quality gate
passed — pipeline as merge authority. Do not claim this exit until a slice has
actually shipped.

---

## Step 8: The bill and the retro (optional beat)

1. Open the Stage 040 MaaS usage dashboard: token consumption for Hermes
   sessions / Kanban workers on the developer key, next to earlier stages.
2. After a real slice: skim Kanban run history (`hermes kanban runs`), any
   `migration/retro-proposals.md` / debt notes, and tighten guides/skills as
   versioned repo changes (stage 070 skills-retro practice).

> **Token governance beat (MTA 8.2):** interactive sessions run on
> five-minute access tokens; automation runs on **API keys** you create in
> the MTA console (your username menu → Tokens → Create API Key), scoped
> to your role, usable by CI jobs and automation, and
> revocable instantly from the same page. Create one, show a scripted hub
> API call with it, then revoke it: governed automation credentials with a
> visible lifecycle, the same story the platform tells for model keys.

**What you should see:** the complete, attributed cost of the autonomous run on the platform dashboard, and a written record of where the harness needs to get better.

---

## Wrap-up

### What you proved

- **Analysis grounds autonomy:** MTA findings define known migration obligations; source-recorded runtime behavior defines semantic completion.
- **The harness regulates quality:** guides steered generation, sensors caught and fed back failures, and the agent iterated to green before a human ever looked.
- **Determinism where possible, explicit decisions where evidence ends:** the target planner derives ownership and the Kanban DAG mechanically; unresolved boundaries stay in a ledger until a human ADR resolves them. Agents implement admitted increments under Hermes.
- **The factory, not a person, was the merge authority:** the agent could push, but only the pipeline and its quality gate could turn that push into a trusted artifact. Humans moved up a level, from reviewing diffs to improving the harness.
- **Governance held at full autonomy:** same identity, token limits, and telemetry as every previous stage, just more visible, because agents consume more.

## Red Hat Products Used

- **[Migration Toolkit for Applications](https://developers.redhat.com/products/mta)** turns legacy code into a concrete, prioritized inventory of known migration obligations. The agent cannot define completion on its own; MTA closure is combined with source-grounded runtime parity.
- **[Red Hat Developer Hub](https://developers.redhat.com/rhdh)** makes "start migrating this repo" a ten-second self-service operation. No tickets, no hand-wiring of tooling per application.
- **[Red Hat OpenShift Dev Spaces](https://www.redhat.com/en/technologies/cloud-computing/openshift/dev-spaces)** gives each migration a preconfigured workspace with analysis tools, agent runtime, and governed model access ready from first start.
- **[Red Hat OpenShift AI](https://www.redhat.com/en/technologies/cloud-computing/openshift/openshift-ai)** governs every model request through MaaS: identity, API keys, rate limits, token budgets, and usage telemetry, so autonomous workloads stay within organizational boundaries.
- **[Red Hat OpenShift Pipelines](https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/)** is the merge authority. No agent, and no human, bypasses the quality gate. Green CI is the platform's proof, not anyone's claim.
- **[Red Hat build of Keycloak](https://access.redhat.com/products/red-hat-build-of-keycloak)** provides single sign-on across MTA, Developer Hub, and the cluster, so every action is attributed to a real identity.
- **[Red Hat OpenShift](https://www.redhat.com/en/technologies/cloud-computing/openshift)** is the foundation: runtime, identity, networking, storage, and GitOps-managed state that makes the whole platform reproducible.

## Open Source Projects To Know

- [Konveyor](https://www.konveyor.io/) is the upstream modernization community behind MTA.
- [Kantra](https://github.com/konveyor/kantra) provides CLI-based application analysis.
- [OpenRewrite](https://github.com/openrewrite/rewrite) provides deterministic, recipe-driven code transformation.
- The M1 structural inventory uses the JDK's own compiler API (`javax.lang.model` through `JavacTask`), so the pinned toolchain JDK is the extractor and no third-party analysis library is introduced; [jQAssistant](https://jqassistant.org/) optionally enriches it from bytecode. Spec Kit, the historical walkthrough's compatibility planner, is removed.
- [Hermes Agent](https://hermes-agent.nousresearch.com/docs) is the CLI-first agent harness that owns the autonomous migration loop.
- [OpenCode](https://opencode.ai/) is the coding worker inside the harness, dispatched by Hermes one bounded task at a time, and remains available interactively, carried over from stage 070.
- [Coolstore cart (legacy demo input)](https://github.com/adnan-drina/coolstore-cart-legacy) is the small, stateless Spring Boot migration target — the first specimen the harness shipped; [Spring PetClinic REST (legacy demo input)](https://github.com/adnan-drina/spring-petclinic-rest-legacy) is the database-backed validated showcase, pinned at v2.6.2 so every run migrates the same code; the [Coolstore monolith](https://github.com/rhpds/mca-coolstore) remains available for longer runs.

## Stage files and retained evidence

| Path | Purpose |
|------|---------|
| [SOLUTION-ARCHITECTURE.md](SOLUTION-ARCHITECTURE.md) | Stage architecture and proof boundaries |
| [OUTCOME-BOARD-CONTRACT.md](OUTCOME-BOARD-CONTRACT.md) | Outcome-board contract and qualification status |
| [validate.sh](validate.sh) (`--run` for one run) | Current launch and stage validation entrypoint |
| [hermes-runtime/](hermes-runtime/) | Workspace runtime patches and authority packaging helper |
| [qualification/](qualification/README.md) | Offline release qualification of the golden scaffold (`qualify-release.sh`: scaffold suites, repeatability driver, `verdict.json`) |

Previously tracked run records remain in Git history. Assisted v10 reached M4
`PROVISIONAL_ACCEPT` and a live Route; that result is not autonomous proof or
full M5 `ACCEPT`. The v23 Pet repository acceptance and the v23 M1 attachment
repair were operator-assisted. Retired version-specific preflight scripts
remain in Git history.
Use the current operations procedure for a fresh run. A local green suite
does not qualify live isolation.

## Creating a migration run

A run is created from the Developer Hub **Application migration** template and
is named by its full project name — `spring-petclinic-rest-legacy-v12` and
`orders-modernization` are equally valid; no suffix is parsed. One published
golden serves every run unedited:

| File | Written by | Holds |
|------|------------|-------|
| `run-defaults.json` | golden | budget limits, clock definition, M5 limits, model/image/runtime pins — identical for every run, configured values only |
| `run-budget.json` | factory, in the destination's initial commit | the run's name, the scaffolder task that declared it, and the defaults it binds |

The scaffolder has no clock, so the declaration carries no timestamp: the
initial commit is the declaring event and its time is the declaration time.
`planner/run_declaration.py` refuses a missing, foreign, stale or rewritten
declaration, and autostart does not mint M1 without a valid one; reopening or
restarting the workspace re-reads the same committed bytes. After creation, run
the read-only `validate.sh --run` with `WORKSPACE` set to the project name (see
[OPERATIONS](../../docs/OPERATIONS.md#stage-080-run-declaration-and-launch-preflight)).
Repeated isolation campaigns are retired; the preflight still checks the new
workspace against the released image pins, identity and source protections.

A v13+ run is governed by **run control**. Its initial-commit `run-budget.json`
declares it, and the migration-run provisioner writes the record from the
validated scaffolding push. The coding worker cannot write it:

| Where | Holds |
|-------|-------|
| `/etc/rhoai3/run-control/contract.json` (ConfigMap `<run>-run-control`, read-only) | the run, its scaffolding commit (the harness release), activation and authorization |
| `/etc/rhoai3/run-control/profile.json` | the model profile pinned for this run; the loop refuses a worker config that differs from it |
| `/projects/.platform/run-control-state/binding.json` | the write-once binding of the M1 evidence bundle digest |
| `/projects/.platform/run-control-state/requests.log` | the request ledger the Hermes pacer enforces the run's allowance from |

The workspace image carries a small patch series for the pinned Hermes
runtime (`hermes-runtime/`) that stops a worker repeating the same successful
tool call and records the halt as a failed run.

### In-workspace stops

Token budgets bound every loop, whatever its shape. The workspace enforces them
itself, so a run stops on time even when nobody is watching:

| Stop | Limit (pinned in) | Enforced by | Effect |
|------|-------------------|-------------|--------|
| `RUN_TOKEN_BUDGET_EXHAUSTED` | `run_input_token_budget` of the selected model profile (`model-profiles.json`, 12M) | `.hermes/kernel/run_budget.py`, a `pre_tool_call` hook of every worker | ends that worker run as a timed-out attempt, the same retry accounting as an exhausted iteration budget |
| `MIGRATION_TOKEN_BUDGET_EXHAUSTED` | `budget.run_input_token_budget` (`run-defaults.json`, 250M) | the same file on every dispatcher tick | blocks every running or ready card until an Operator lifts the stop |
| `MIGRATION_NO_ACCEPTED_CHECKPOINT` | `budget.no_accepted_checkpoint_minutes` (`run-defaults.json`, 240) | the same file on every dispatcher tick | blocks every running or ready card until an Operator lifts the stop |

Input tokens are the prompt tokens Hermes records per session. On a model
profile with loop escalation (Qwen 3.8), a retry after a loop halt, an
exhausted iteration budget or a run token budget starts its first
`loop_escalation.retry_start_turns` turns on the thinking profile
(`.hermes/kernel/worker_launch.py`, the dispatcher's `HERMES_BIN`). The wall
budget is declared and reported, but nothing in the workspace enforces it.


## References

| Resource                                      | Link                                                                                                                                                                 |
| --------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Harness Engineering for Coding Agents         | [https://martinfowler.com/articles/harness-engineering.html](https://martinfowler.com/articles/harness-engineering.html)                                             |
| Maintainability sensors for coding agents     | [https://martinfowler.com/articles/sensors-for-coding-agents.html](https://martinfowler.com/articles/sensors-for-coding-agents.html)                                 |
| Open blueprint for cloud-native AI agents     | [https://developers.redhat.com/articles/2026/07/20/architect-open-blueprint-cloud-native-ai-agents](https://developers.redhat.com/articles/2026/07/20/architect-open-blueprint-cloud-native-ai-agents) |
| Hermes Agent documentation                    | [https://hermes-agent.nousresearch.com/docs](https://hermes-agent.nousresearch.com/docs)                                                                             |
| Hermes Agent — configuring models             | [https://hermes-agent.nousresearch.com/docs/user-guide/configuring-models](https://hermes-agent.nousresearch.com/docs/user-guide/configuring-models)                 |
| OpenClaw documentation (compared alternative) | [https://docs.openclaw.ai/](https://docs.openclaw.ai/)                                                                                                               |
| MTA 8.3 documentation                         | [https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/](https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/) |
| OpenRewrite documentation                     | [https://docs.openrewrite.org/](https://docs.openrewrite.org/)                                                                                                       |
| MaaS code assistant quickstart                | [https://docs.redhat.com/en/learn/ai-quickstarts/rh-maas-code-assistant](https://docs.redhat.com/en/learn/ai-quickstarts/rh-maas-code-assistant)                     |


## Next Stage

[Stage 140: Application Migration with MTA](../140-mta-assisted-migration/README.md) continues the developer workflow ladder.
