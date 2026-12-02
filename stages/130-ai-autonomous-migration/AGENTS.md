# Stage 130: AI-Autonomous Migration

Constraints on every change under this directory and on the dest-init generator, which lives in `gitops/stages/070-advanced-app-platform/070-devspaces/maas-api-key-provisioning.yaml`. The skill `hermes-kanban` (`.agents/skills/hermes-kanban/`) says how to work on the runtime. `README.md` is the walkthrough for people. Git history holds who ruled what in which run.

Words used here: a *dest* is the migration workspace one run creates. The *golden* is the scaffold in `scaffold-repo/quarkus-migration-scaffold/`; `.hermes/` below is its `.hermes/`. *K2* is the `pre_tool_call` hook (`.hermes/kernel/pre_tool_call.sh`). *K4* is the card mint (`.hermes/kernel/k4_mint.py`).

## These files instruct another agent

`AGENTS.md`, `SOUL.md` and `SKILL.md` files under `scaffold-repo/` are deliverables. They instruct the workspace agent inside a dest, not you. Edit them as product text. They state the worker protocol once (scaffold `AGENTS.md`, "Native worker protocol"): which card ends with which terminator, and which profile runs it. Do not restate it elsewhere, and change it together with K2.

## Change the golden, never a run

- Fix the golden or the dest-init generator, then publish it (Stage 070 deploy). Never edit a live workspace, its profile YAML, its hook or its board to make a run pass: the next run would not have the fix.
- Never complete, unblock or re-create a card by hand to get past a gate. Never run `hermes kanban daemon --force`: it races the dispatcher for claims.
- After every card spawn, read `hermes kanban log <task_id>` in the same turn. A `running` or `done` row is not observation.
- The golden pin `planner.activation` in `.hermes/pins.json` stays `not-activated`. Changing it needs the user's go-ahead. A worker never edits that block.

## The fence (K2) and the managed scope

- Never widen `K2_ALLOW_ROOT`. It is the dest tree plus `/projects/legacy`. When a tool or skill needs another path, move the path inside a grant: derived output goes under the dest tree.
- K2 denies opaque command construction (a decoded or computed path) on every command, before any other test. It does not deny a transparent command for naming no path (`mvn -q verify`, `git status`) when the working directory is inside a grant. A `NAME=value` assignment and `/dev/null`, `/dev/stdout`, `/dev/stderr` are not access. Do not add an allowlist of command names: a decoder that is not on the list still passes. Checked by `.hermes/kernel/k2_selftest.py` and the ordering check in `validate.sh`.
- K2 and the managed scope guard against accident. They are not containment: dest-init relocates the managed directory to the PVC, where the workspace user can rewrite the pins and the hook. The pinned-key count of `hermes doctor` shows precedence only. Enforcement would be a root-owned `/etc/hermes` in the image, which is not built. Do not ask dest-init to `chown` to root, and do not write that either one contains the agent.
- `security.tirith_enabled: false` stays pinned by dest-init, and nothing prepends the base `$HERMES_HOME/bin` to `PATH`. Keep `assert-no-fence-evasion` in the M4 pre-verdict run: it fails on encoded execution, not on narration. Both are checked by `validate.sh`.
- A golden skill declares the path classes it touches and never instructs a path that K2 refuses. dest-init fails closed on a declared path outside a grant, so the worker does not find out mid-run.
- A disabled toolset or an unusable `skills.external_dirs` entry must refuse by name. A silent skip lets a worker report a result it never produced.

## Homes

- `HERMES_HOME` is the profile boundary and `HOME` is the OS home. A dest has three: the base `HERMES_HOME` (`/projects/modernized/.hermes/home`), each profile's `HERMES_HOME` below it, and the OS `HOME`. Name which one you mean in dest-init, and never merge them.
- A check that means the workspace user's home calls `human_home()` (`.hermes/lib/human_home.py`). `Path.home()` inside a profile worker is the profile's home. `skills.external_dirs` lists the project skills and `/home/user/.hermes/skills` as read roots: do not retarget it at a profile home, and do not grant writes there.
- `SOUL.md` is per profile home. dest-init creates a profile with `--no-alias`, never `--clone`.

## Cards and gates

- Never seat M2 PLAN or M4 on `orchestrator`: that profile has no file, terminal or skills toolset.
- K4 mints the card graph from the typed partition (`.hermes/kernel/k4_convert.py`). It is deterministic code. No `kanban decompose`, no `kanban swarm`, no `--goal`, and no card whose job is to create cards. A story carries its skills, its retry limit and `--workspace dir:/projects/modernized` from K4.
- No manual approval between cards: the native dispatcher claims a minted card when its parents are done. Holding a phase is a new decision by the user, never a restored default.
- Code checks a mechanical fact (exec bit, digest, schema, count, test result). A judgement moves to a skill and a model only when a deterministic check validates its output.
- A gate must not turn green because the worker withdrew, softened or wrote the thing it checks. A receipt written after the fact is not a gate run. When a bound gate did not run or exited non-zero, the card ends with `kanban_block`, and K2 refuses `kanban_complete`.
- Exit criteria are a floor. When a story cannot meet its acceptance inside its writable files, the ending is `kanban_block`, which is a legal result. A story's writable files must cover what its acceptance needs. Compiling is not running: a toolchain claim needs a test that ran.
- M4 reads test results (the surefire reports), not test sources, and never deletes unread evidence. Its card body names no verdict (`assert-m4-card-body.py`). The domain oracles (G1 to G4 and the HTTP oracles) stay scripts.
- `ensure_cli` proves a CLI can run, not that its file exists: each resolved path passes `kantra-assert-exec` or the probe falls through to the next. Checked by `validate.sh`.
- A card body holds what the worker needs: no operator notes, no secrets. Board rows are durable.
- The board protocols and their status are in `OUTCOME-BOARD-CONTRACT.md`. The board is cooperative control: nothing claims tamper resistance.
