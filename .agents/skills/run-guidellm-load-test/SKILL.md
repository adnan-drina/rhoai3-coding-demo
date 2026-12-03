---
name: run-guidellm-load-test
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  skill-group: "Demo Environment"
description: >
  Use when running a GuideLLM latency or throughput test against a
  MaaS-published model through the Stage 050 EvalHub guidellm provider
  (stages/050-model-evaluation/evaluation/submit.sh): a benchmark, a capacity
  knee, or a rerun with another rate, profile or token shape.
---

# Run a GuideLLM load test

GuideLLM runs as an EvalHub job in the tenant `evaluated-models`. `stages/050-model-evaluation/evaluation/submit.sh` submits it; the dashboard's Evaluations page does the same. The job reaches the model through the MaaS gateway with the key of the `model-qualification` subscription (Secret `evalhub-model-auth-maas`), so the load is metered and shows in MaaS usage like any other consumer.

## Before a run

- `submit.sh` runs the cluster guard itself (root `AGENTS.md`, "OpenShift Safety Guard"). Who can run it and what it changes: `stages/050-model-evaluation/evaluation/README.md`.
- Stage 050 is deployed: the Secret above exists in the tenant.
- The target model is running. Resume a parked model with `manage-resources`, then run the Stage 040 `validate.sh`.
- Start with one short run. Raise the rate or the duration only when the user asks: the load counts against the token budget of the subscription (`gitops/stages/040-governed-models-as-a-service/040-model-access/model-qualification-access.yaml`) and competes with developer traffic on the same GPU.

## Fixed shapes: the two collections

| Collection | Measures | Definition in Git |
|---|---|---|
| `agentic-coding-latency-v1` | Time to first token with one request in flight | `gitops/stages/050-model-evaluation/050-evaluation-content/edd/agentic-coding-latency-v1.yaml` |
| `agentic-coding-throughput-v2` | Output tokens per second with several requests in flight | `gitops/stages/050-model-evaluation/050-evaluation-content/edd/agentic-coding-throughput-v2.yaml` |

The request shape, the bound and the pass threshold are the `parameters` and `pass_criteria` of each file. They are two collections because EvalHub runs the benchmarks of one collection in parallel, and latency must not be measured under saturation.

```bash
stages/050-model-evaluation/evaluation/submit.sh \
  --model-name publishers/internal-models/models/qwen3-8-27b \
  --collection agentic-coding-latency-v1 --wait
```

## Custom shape: one `guidellm` benchmark

Copy the `parameters` block of a collection into a JSON file outside the repo and change what the test needs: `profile`, `rate`, the bound, `data` (the token shape).

- **Always bound the run with `max_seconds` or `max_requests`.** Catalog entries such as `quick_perf_test` carry no bound and run until stopped.
- `rate` is required for the `concurrent` and `constant` profiles.
- `processor` is the tokenizer that sizes the synthetic prompts. The collections use one that the Qwen models share.
- Keep one request inside the sidecar's request limit and the job inside the adapter's limit. Both are in `stages/050-model-evaluation/README.md`.

```bash
stages/050-model-evaluation/evaluation/submit.sh \
  --model-name publishers/internal-models/models/qwen3-8-27b \
  --model-url "https://$(oc get gateway maas-default-gateway -n openshift-ingress \
      -o jsonpath='{.spec.listeners[?(@.name=="api")].hostname}')/v1" \
  --provider guidellm --benchmark concurrent \
  --parameters /path/to/guidellm.parameters.json --dry-run
```

- Drop `--dry-run` to submit. `--dry-run` and `--status` change nothing. Every submit creates a new EvalHub job.
- A single benchmark needs a base URL that ends in `/v1`, hence `--model-url`. For a collection, `submit.sh` adds it.
- The default URL is the gateway's `api` listener. A model on a listener of its own needs that listener's hostname; the model table in `gitops/stages/040-governed-models-as-a-service/040-local-models/README.md` says which.
- A single benchmark gets a verdict only from a threshold in the provider catalog or from `--threshold`. Without either, read the numbers.

## Capacity knee

Repeat the `concurrent` benchmark with a rising `rate`. Compare total tokens per second and mean time to first token across the runs. The knee is the rate where time to first token jumps while tokens per second flatten.

## Evidence

- `stages/050-model-evaluation/evaluation/submit.sh --status JOB_ID --wait` prints each benchmark's verdict on its primary metric and threshold.
- The numbers are in the EvalHub job, not in MLflow: GuideLLM logs no run or metric there, and the job's run in experiment `models-onboarding` holds only the evaluation card (`BACKLOG.md`).
- Report the model, profile, rate, bound and token shape, the accelerator (`submit.sh` tags the run with the GPU product of the serving node), mean time to first token, inter-token latency, and total and output tokens per second. Never print the API key.
- To keep a result on the model, link it from the registry version with `stages/050-model-evaluation/evaluation/record.sh`.

A run that does not start: `docs/TROUBLESHOOTING.md#guidellm-load-test-does-not-run`.

## Related skills

| Skill | Use it for |
|---|---|
| `manage-resources` | Resuming the GPU worker and the model before a run |
| `rhoai-evaluation` | Quality benchmarks, collections, the qualification pipeline |
| `rhoai-maas-governance` | The subscription, its key and its token limits |
| `rhoai-troubleshoot` | A job or a model that fails for another reason |
