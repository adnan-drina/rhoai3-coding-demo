# stages/: the workshop path

Constraints on every change under this directory: the stage scripts and the stage READMEs. A stage's own `AGENTS.md` (Stage 130 has one) adds to this file. The skill `project-demo-stage-authoring` creates or renumbers a stage, and `project-documentation-authoring` holds the writing guidance for READMEs.

Run `scripts/validate-stage-flow.sh` after every change here. It checks what a script can decide: that a stage has a `validate.sh`, that no other script sits at a stage's top level, that every task subfolder has a `README.md`, shell syntax, and that no script calls the `argocd` CLI.

This file does not apply to `scaffold-repo/` trees, to image build contexts, or to scripts embedded in GitOps components. Those run in a workspace or in the cluster.

## Stage scripts

- A stage has one `deploy.sh` (GitOps stages only) and one `validate.sh`. Each is complete: `deploy.sh` alone deploys the whole stage, and `validate.sh` alone validates it. A stage without `deploy.sh` is workflow-only and owns no Argo CD Application.
- A variant of deploying or validating the stage is an option of those two scripts, for example `deploy.sh --component NAME` for a component that the script deploys on its own.
- A stage action that is neither (generating demo load, resetting the demo, rotating a credential, building an image, a qualification run) is a task script in a subfolder named after the task. The subfolder has a short `README.md` that says when to run each script, and the stage README links it. Example: `stages/070-advanced-app-platform/demo-reset/`.
- `scripts/` holds only `lib.sh`, `stage-apps.sh` and `validate-stage-flow.sh`. Do not add a file there: a check that several stages share is a function in `scripts/lib.sh`.
- Every script has a reason to exist. Remove a retired script; Git history keeps it.

## Shell only

- Write bash with `oc`, `jq`, `curl`, `git` and `ruby`. Read cluster state with `oc ... -o json | jq`, build JSON with `jq -n`, and turn YAML into JSON with `yaml_json` from `scripts/lib.sh`.
- Python only where nothing else can do it: the Stage 050 Kubeflow pipeline, and a check that exercises Python content (a scaffold's own self-tests, or a program that runs inside a migration workspace). Never Python for JSON, YAML, HTTP or text checks.

## Shape

- Start from a neighbouring script. The header comment says what the script does and what it changes, or "read-only", and gives a `Usage:` line. Then come `set -euo pipefail`, the `source` of `scripts/lib.sh`, argument parsing, and `load_env` and `check_oc_logged_in` before the first `oc` call.
- `deploy.sh` runs its read-only preflight first (`stage-apps.sh select`, `preflight` and the stage's own prerequisites), then the first write, then the waits and the stage's runtime setup. Applications are applied and synced only through `scripts/stage-apps.sh`. A script holds no default repository URL.
- `validate.sh` is read-only. It reports through `check`, `record` and `validation_summary`, checks every component with `check_stage_applications`, and exits 0 for pass, 1 for fail and 2 for ready but pending.
- A task script says in its header what it changes and whether it is safe to rerun. It uses the same guard and never repeats a step of `deploy.sh`.

## Secrets in scripts

- Never print a Secret value, and never pass one as a command argument: it shows in `ps`. Pipe Secret JSON from `oc` into `jq`, give a value to `jq` through its environment (`$ENV.NAME`), and give a token to `curl` through `--config -`.
- Use no `--arg` or `--argjson` and no here-string with a Secret value. A form body with credentials uses `jq -j` piped to `curl --data-binary @-`.
- A real credential comes from `.env` through `load_env`. Never commit one.

## Proof

- A changed check is proven against the live cluster: the same passes and failures as before, and a negative probe that makes exactly the intended check fail.
- A changed deploy step is proven read-only first, then idempotently once it is on the tracked branch.
- Without a cluster, say so: "Not validated against a live cluster. Static review only."

## Stage READMEs

- A stage README teaches why the capability matters, what the stage adds, and how Red Hat products and open source make it work. Its readers are architects, platform engineers and developer experience teams. It is not a runbook: deployment order and script behaviour go to `docs/OPERATIONS.md`, symptoms and recovery to `docs/TROUBLESHOOTING.md`, open work to `BACKLOG.md`.
- A platform stage (010 to 070) uses these headings in this order: `## Why This Matters`, `## Architecture`, `## Demo` (optional), `## What This Stage Adds`, `## What To Notice And Why It Matters`, `## How Red Hat And Open Source Make It Work`, `## Trust Boundaries`, `## Red Hat Products Used`, `## Open Source Projects To Know` (when the stage introduces upstream projects), `## Deploy And Validate`, `## References`, `## Next Stage`.
- A workflow stage (110 and later) is a hands-on exercise: `## What You'll Do`, one `## Step N: <action>` per step, `## Wrap-up`, `## Red Hat Products Used`, `## Open Source Projects To Know`, `## References`, `## Next Stage` (`## Previous Stage` on the last stage).
- A stage-specific section goes before `## References`.
- Name each Red Hat product by its official name and say what it does in the stage. For product behaviour, link the official documentation section at the doc map's version (`.agents/references/red-hat-doc-map.yaml`). Link it; do not paste it.
- State trust boundaries exactly. A private local model keeps prompts and code inside the OpenShift platform boundary. A governed external model is centrally controlled, but the external provider still processes the prompts. Never write that all AI traffic is private when an external model is present. Never claim regulatory compliance: say that the architecture supports the controls.
- A stage keeps its own implementation architecture in its directory (Stage 130: `stages/130-ai-autonomous-migration/SOLUTION-ARCHITECTURE.md`). It is not the workshop architecture: do not lift it into `docs/` or the repository root.
- When a stage changes, check the root `README.md`, `docs/OPERATIONS.md`, `docs/TROUBLESHOOTING.md`, `BACKLOG.md`, the GitOps manifests and the stage scripts for the same change.
