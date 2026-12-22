# Evaluation content (`050-evaluation-content`)

This Application holds the evaluation definitions EvalHub serves: four versioned `agentic-coding-*` collections (the
evaluation-driven development criteria for coding models) and two custom providers (`inspect-coding`,
`lighteval-coding`). The qualification pipeline (`050-model-qualification`) and jobs submitted from the dashboard or the EvalHub REST
API consume it through `050-evalhub`. Criteria change more often than the service, so they are a separate Application.

| | |
|---|---|
| Argo CD Application | `050-evaluation-content` ([manifest](../../../applications/050-evaluation-content.yaml)) |
| Deployed by | [`stages/050-model-evaluation/deploy.sh`](../../../../stages/050-model-evaluation/deploy.sh) (deploy-order 4; every Stage 050 Application tracks the same ref: the branch `GIT_REPO_BRANCH`, or the `--revision` ref) |
| Validated by | [`validate.sh`](../../../../stages/050-model-evaluation/validate.sh) (Synced and Healthy at the stage revision); EvalHub start-up validates the ids (see How). No content-specific check. |
| Sync | Automated, `prune` and `selfHeal`. Server-Side Diff by annotation; `RespectIgnoreDifferences=true`, `SkipDryRunOnMissingResource=true`. |
| Depends on | `050-evalhub` (lists every id in its CR); Stage 040 MaaS (models under test). |
| Used by | `050-evalhub`; the qualification pipeline steps 1 to 4 (`latency-v1`, `throughput-v2`, `livecodebench-v5` from pipeline v37, advisory, `python-tasks-v1`; its risk assessment step is a built-in `garak` `intents` job, not a collection); jobs submitted from **Develop & train → Evaluations** or the EvalHub REST API, or `stages/050-model-evaluation/evaluation/submit.sh`. |

## Why

EvalHub supports adding system-owned providers and collections as ConfigMaps labelled with
`trustyai.opendatahub.io/evalhub-{provider,collection}-type: system` and `-name: <id>`; the TrustyAI operator discovers them
by label and mounts them once the id is listed in the `EvalHub` CR [1]. Collections carry pass criteria and weights per
benchmark, so a collection is a versioned qualification gate [1]. Changing a gate means adding a new `-vN` collection,
which keeps older results comparable.

The custom provider reuses the built-in Inspect adapter image with different limits: a 1,024-token cap (512 until 2026-11-13), eight connections
and three retries so samples stay inside the evaluation sidecar's 30-second model request limit. The risk
assessment uses the built-in `garak` provider's `intents` benchmark as a single job, not a collection; the
`garak-coding` provider and the `security-*-v2` collections were retired on 2026-10-23. The superseded LiveCodeBench
v3 and v4 collections and the staged community SWE-bench provider (no built-in path, and its grading could not run
inside EvalHub) were removed with the RHOAI 3.6 baseline; Git history keeps them.

## What

### `edd/` (collections and bounded providers)

All objects are ConfigMaps in `redhat-ods-applications`, wave 10.

| Name | Id | Benchmarks (provider) | Used by |
|---|---|---|---|
| `evalhub-collection-agentic-coding-latency-v1` | `agentic-coding-latency-v1` | interactive TTFT, 8,000/256 tokens, one session (`guidellm`) | pipeline step 1 |
| `evalhub-collection-agentic-coding-throughput-v2` | `agentic-coding-throughput-v2` | same, fixed 64 requests (`guidellm`) | pipeline step 2 |
| `evalhub-collection-agentic-coding-livecodebench-v5` | `agentic-coding-livecodebench-v5` | LiveCodeBench v6 (`lighteval-coding`), 2,600-token cap, the most the sidecar's 30 s request limit allows (v4's 2,048 cut 63 of 100 replies off) | pipeline step 3 from v37, advisory |
| `evalhub-collection-agentic-coding-python-tasks-v1` | `agentic-coding-python-tasks-v1` | MBPP, HumanEval (`inspect-coding`) | pipeline step 4 |
| `evalhub-provider-inspect-coding` | provider `inspect-coding` | `inspect/humaneval`, `inspect/mbpp`; image `quay.io/evalhub/community-inspect` pinned by digest, `INSPECT_EVAL_MAX_TOKENS=1024`, `MAX_CONNECTIONS=8`, `MAX_RETRIES=3` | python-tasks-v1 |
| `evalhub-provider-lighteval-coding` | provider `lighteval-coding` | `lcb:codegeneration_v6`; the built-in `quay.io/evalhub/community-lighteval:v0.5.4` image pinned by digest, its entrypoint installing `huggingface-hub<2` and `xxhash<4` before the adapter starts (the image's newer majors break lighteval 0.13.0, see [TROUBLESHOOTING](../../../../docs/TROUBLESHOOTING.md#evalhub-lighteval-job-fails-at-start-with-hfapilist_models-typeerror)) | livecodebench-v5 |

### `s3-test-data/` (EvalHub test-data credentials)

| Kind | Name | Namespace | Purpose |
|---|---|---|---|
| ServiceAccount, Role, RoleBinding | `evalhub-s3-test-data-provisioner` | `evaluated-models` | Read the tenant bucket's credentials, write the test-data Secret (wave 12) |
| Role, RoleBinding | `evalhub-s3-test-data-provisioner-route-reader` | `openshift-storage` | Read the object-storage Route `s3` |
| Job (Sync hook) | `provision-evalhub-s3-test-data` | `evaluated-models` | Compose `evalhub-s3-test-data` from the `evaluation-models-workbench` bucket claim (wave 13) |

### Objects not in Git

| Object | Created by |
|---|---|
| Built-in provider ConfigMaps | TrustyAI operator |
| Secret `evaluated-models/evalhub-s3-test-data` | The `provision-evalhub-s3-test-data` hook |

## How

**Ordering.** All ConfigMaps sync at wave 10 [3]. The `EvalHub` CR in `050-evalhub`
references these ids; if this Application has not synced yet, the new EvalHub pod fails start-up validation while the old
pod keeps serving.

**Id rules.** Collection and provider ids are 36 characters or fewer: EvalHub 1.0 validates them at start-up and one invalid
id keeps the new pod from starting (`edd/kustomization.yaml`).

**Sizing choices (from the collection comments).** Limits measured on RHOAI 3.5.3 (2026-11-13): the evaluation sidecar
ends each model request after a fixed 30 seconds (`DefaultHTTPTimeout` of the sidecar's model proxy; the job's
`sidecar_config.json` carries no model timeout, and `sidecar.eval_hub.http_timeout` in `evalhub-config` applies only to
the sidecar's calls to EvalHub; upstream eval-hub#1014 makes it 300 s and configurable); `lighteval-coding` sends one
LiveCodeBench request per problem with one sample, one request at a time (on 3.5.1 it sent 16 samples per request); a single
request runs at about 104 output tokens/s and each of eight concurrent Inspect requests at about 50; the LightEval adapter
stops a benchmark after 3,600 seconds. LiveCodeBench v5 therefore uses `num_examples: 100`, a code-only system prompt and
`max_new_tokens: 2600` (at most about 28 seconds per request, at most about 47 minutes for the 100 problems; v4's 2,048
still cut 63 of 100 replies off in run 20261113-3, so the pipeline holds LiveCodeBench as advisory from v37), and Inspect a
1,024-token cap (about 20 seconds per request). The 512-token caps sized on 3.5.1 cut 77 of 100 LiveCodeBench and 22 of
666 Python task replies off in run 20261113-2: `qwen3-8-27b-nvfp4` reasons in prose before the code, so most LiveCodeBench
replies ended before any code. The qualification verdict holds a result as not valid when more than 5% of its replies stop
at the cap (`CUT_OFF_BUDGET`, pipeline v33). Inspect benchmarks are bounded by `max_samples` because the shipped adapter ignores
`num_examples`; LiveCodeBench runs alone in its own collection so no other benchmark's requests compete with it.

**Secrets.** EvalHub reads external test data, here the Garak attack prompt set of the qualification pipeline's risk-assessment scans, from S3 through a credential Secret [1]. The hook writes `evalhub-s3-test-data` from the tenant's own bucket claim and points it at the public object-storage Route, because the EvalHub init container trusts system roots only. No credential is in Git.

## Validation

`validate.sh` requires the Application Synced and Healthy at the stage revision. There is no check that each collection
loads; a failed load shows as an EvalHub pod that does not become ready, which `stages/050-model-evaluation/validate.sh` catches through
the EvalHub Deployment check.

By hand:

```bash
oc get configmap -n redhat-ods-applications -l trustyai.opendatahub.io/evalhub-collection-type=system
oc get configmap -n redhat-ods-applications -l trustyai.opendatahub.io/evalhub-provider-type=system
```

## Alignment with official guidance

| Topic | Official guidance (link) | This repository | Status |
|---|---|---|---|
| Custom providers | ConfigMap with type/name labels, discovered by the operator, id in `spec.providers` [1] | Three providers, ids listed in `050-evalhub` | Aligned |
| Custom collections | ConfigMap with type/name labels, id in `spec.collections`; pass criteria and weights [1] | Four collections | Aligned |
| ConfigMap namespace | Guide says "Operator namespace" in the introduction and "EvalHub custom resource namespace" in the procedure [1] | Operator namespace `redhat-ods-applications`, where the built-in provider ConfigMaps live | Aligned (doc is inconsistent; behaviour verified on the cluster) |
| Image provenance | Red Hat registry images or a documented exception | `inspect-coding` and `lighteval-coding` use `quay.io/evalhub` community images pinned by digest | Deviation (justified: the operator's own built-in `inspect` and `lighteval` providers use `quay.io/evalhub/community-*:v0.5.4` on 3.5.3) |
| Kueue for evaluation jobs | Route evaluation jobs through Kueue [1][2]; EvalHub Kueue integration is Technology Preview in 3.6 | Tenant uses `lq-cpu-default` (in `050-model-qualification`) | Aligned (Technology Preview) |
| Reproducible inputs | Pinned versions | Adapter images pinned by digest; the datasets are fetched by name at run time | Partial (dataset revision not pinned) |
| Argo CD | Server-Side Diff by annotation [4] | Annotation present | Aligned |

## References

1. Evaluate AI system quality (Route evaluation jobs through Kueue, Add a custom provider by using a ConfigMap, Add a collection by using a ConfigMap), Red Hat OpenShift AI Self-Managed 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/develop-header_rhoai_3_evaluate_ai_system_quality
2. Manage workloads at scale (Kueue), Red Hat OpenShift AI 3.6. https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/administer-managing_workloads_with_kueue
3. Sync phases and waves, Argo CD (upstream). https://argo-cd.readthedocs.io/en/stable/user-guide/sync-waves/
4. Diff strategies (Server-Side Diff), Argo CD (upstream). https://argo-cd.readthedocs.io/en/stable/user-guide/diff-strategies/
