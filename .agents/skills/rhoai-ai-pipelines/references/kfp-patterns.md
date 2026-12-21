# KFP pipeline patterns

How this repo writes its one Kubeflow pipeline (KFP v2): the Stage 050 qualification pipeline. Read this before you
edit `stages/050-model-evaluation/qualification/pipeline.py` or propose a second pipeline. The pipeline server, runs
and the official sections are in the skill's `SKILL.md`.

## Layout

| What | Where in Git |
|---|---|
| Components and the `@dsl.pipeline` function | `stages/050-model-evaluation/qualification/pipeline.py` |
| Compiler call for Kubernetes-native manifests (`kubernetes_manifest_format=True`, `KubernetesManifestOptions`) | `stages/050-model-evaluation/qualification/compile.py` |
| Compiled `Pipeline` and `PipelineVersion`. Never edit them by hand | `gitops/stages/050-model-evaluation/050-model-qualification/pipeline/agentic-coding-model-qualification.yaml` |
| Sync waves and sync options of the two kinds | `gitops/stages/050-model-evaluation/050-model-qualification/pipeline/kustomization.yaml` |
| What each step judges, and why | `stages/050-model-evaluation/qualification/README.md` |

Python in stage code is allowed only for this pipeline (`stages/AGENTS.md`, "Shell only"). A second pipeline changes
that rule first.

## SDK and images

- Compile with the SDK versions named in the `compile.py` docstring. Every task installs the compiling SDK version,
  so it must be one that the runtime image's package index offers.
- `base_image` is always set and pinned by digest: `RUNTIME_IMAGE` in `pipeline.py`, the pipeline runtime image the
  product ships (imagestream `runtime-minimal` in `redhat-ods-applications`).
- `packages_to_install` pins exact versions (`EVALHUB_CLI`). `pip_index_urls` replaces the default index
  (`PIP_INDEX`), because the default index has only older releases of that package. The task then needs egress to
  the index it names.

## Components

- Components are hermetic: imports and helpers sit inside the function body. A module constant reaches a component
  only as a parameter.
- Every input and output is typed. A result the dashboard shows is an output artifact: `dsl.Output[dsl.Dataset]` for
  the results ledger, `dsl.Output[dsl.HTML]` and `dsl.Output[dsl.Metrics]` for the report.
- A component checks its inputs first and fails with a `RuntimeError` that says what to fix.
- No credential is a parameter. A task uses the pod's runner ServiceAccount token and the service CA ConfigMap
  mounted with `kubernetes.use_config_map_as_volume` (`SERVICE_CA_CONFIGMAP`). A Secret is passed by name only
  (`TENANT_SECRET`), for the evaluation job to read.
- What the tasks call is granted to the runner ServiceAccount in Git, next to the server: the RoleBindings in
  `gitops/stages/050-model-evaluation/050-model-qualification/pipeline-server.yaml`. The registry NetworkPolicy that
  RHOAI 3.5 needed was removed for 3.6 (`docs/TROUBLESHOOTING.md`, "Qualification `validate` Or `verdict` Step Times
  Out Calling The Model Registry").

## Task wiring

- One named component per step: `_named` deep-copies the component and sets `component_spec.name`. Never use
  `set_display_name`: the dashboard looks up a step's logs and inputs by its task key, which must equal the label.
- A step name starts with a letter. Argo Workflows rejects a task name that begins with a digit.
- The graph is a chain. Each step takes the results ledger (one dataset) of the step before it and hands on its
  own. The two risk scans both extend the ledger of the step before them and run side by side; `trace-quality`
  joins their ledgers. Only the last step, `report`, publishes result artifacts.
- Why a chain: the dashboard draws every output artifact as a node. An artifact that the next step consumes sits on
  the chain. An artifact that no step consumes hangs off the side, and several of them make the graph zig-zag.
- An optional step takes a `skip_*` parameter and ends early in its place. Do not use `dsl.If` for it: a later
  step cannot depend on a step inside `dsl.If`.
- `_small` sets the same three things on every task: caching off (the steps read live state, and the server has
  caching on), CPU and memory requests and limits, and the service CA mount.
- Every evaluation job a step submits carries the tag `run=<pipeline run id>`, and `verdict` reads only the jobs in
  this run's ledger. A verdict never mixes the results of two runs.
- Keep the source ASCII-only: the server's default database stores the spec in a `latin1` column.
  `LC_ALL=C grep -nP '[^\x00-\x7F]' pipeline.py` must print nothing.

## Publish

- A changed pipeline gets a new version name (`python compile.py v<N>`). Never recompile under an existing name.
- The `PipelineVersion` syncs one wave after its `Pipeline`, because the version webhook needs the pipeline. Both
  carry `SkipDryRunOnMissingResource=true`. The version also carries `ServerSideApply=true`: a large compiled spec
  does not fit the annotation that a client-side apply writes.
- After the deploy, delete the previous `PipelineVersion` by hand (`SKILL.md`, Procedure).

## Checklist

- [ ] Docstring: purpose, graph, run parameters, how to compile.
- [ ] Base image pinned by digest; packages pinned.
- [ ] Components hermetic, typed, with input checks.
- [ ] One named component per step, no `set_display_name`, names start with a letter.
- [ ] `_small` on every task.
- [ ] No credential parameter; runner access granted in Git.
- [ ] ASCII-only source; new version name; previous version deleted after the deploy.
