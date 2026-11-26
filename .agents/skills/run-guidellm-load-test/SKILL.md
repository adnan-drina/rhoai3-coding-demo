---
name: run-guidellm-load-test
metadata:
  author: rhoai3-coding-demo
  version: 2.0.0
  platform-family: "rhoai"
  platform-baseline: "repo"
  ocp-baseline: "repo"
  skill-group: "Demo Environment"
description: >
  Run an on-demand GuideLLM latency or throughput test against a
  MaaS-published model through the Stage 050 EvalHub `guidellm` provider.
  Use when the user asks to benchmark a private model, generate MaaS
  traffic, compare model latency or throughput, find a model's capacity
  knee, or rerun a GuideLLM test with different rate, profile or token
  settings. Do NOT use for Stage 020/030 GPU recovery (use
  resume-gpu-demo), qualifying a candidate model end to end (use
  rhoai-model-evaluation), quality benchmarks such as LiveCodeBench (use
  rhoai-evaluation), or broad cluster troubleshooting (use
  rhoai-troubleshoot).
---

# Run GuideLLM Load Test

GuideLLM runs as an EvalHub job in the **Evaluated Models** tenant
(`evaluated-models`), submitted with
`stages/050-model-evaluation/evaluation/submit.sh` or from **Develop & train →
Evaluations**. The job reaches the model through the MaaS gateway with the
`model-qualification` subscription key in Secret `evalhub-model-auth-maas`, so
the load is metered and shows in MaaS usage like any other consumer. The former
Stage 040 wrapper script was removed on 2026-10-14.

## Preconditions

- Load the environment and pass the cluster guard (`load_env`,
  `check_oc_logged_in` from `scripts/lib.sh`); `submit.sh` runs the guard itself.
- Run as the installation administrator: `submit.sh` reads the EvalHub Route
  and the model's pods, which `rhods-admins` members cannot read.
- Stage 050 is deployed: `oc get secret evalhub-model-auth-maas -n evaluated-models`.
- The target model is running. The production model `qwen3-8-27b` is often
  parked; resume it with `stages/020-gpu-infrastructure-private-ai/deploy.sh --gpus 1`
  and wait for Stage 030 validation before a large run.

## Fixed shapes: the qualification collections

Two native collections carry reviewed GuideLLM definitions (Git:
`gitops/stages/050-model-evaluation/050-evaluation-content/edd/`):

| Collection | Shape | Gate |
|---|---|---|
| `agentic-coding-latency-v1` | `concurrent`, rate 1, 120 s, 8,000 prompt / 256 output tokens | mean TTFT ≤ 2,000 ms |
| `agentic-coding-throughput-v2` | `throughput`, 8 in flight, 64 requests, same shape | output tokens/s ≥ 60 |

```bash
stages/050-model-evaluation/evaluation/submit.sh \
  --model-name publishers/internal-models/models/qwen3-8-27b \
  --collection agentic-coding-latency-v1 --wait
```

## Custom shapes: one `guidellm` benchmark

Write the benchmark parameters to a JSON file outside the repo, with the same
fields the collections use, and submit the single benchmark. Always bound the
run with `max_seconds` or `max_requests`: catalog entries such as
`quick_perf_test` carry no bound and run until stopped.

```json
{
  "profile": "concurrent",
  "rate": 8,
  "max_seconds": 120,
  "data": "prompt_tokens=8000,output_tokens=256",
  "processor": "RedHatAI/Qwen3.8-27B-INT4",
  "request_type": "chat_completions"
}
```

```bash
stages/050-model-evaluation/evaluation/submit.sh \
  --model-name publishers/internal-models/models/qwen3-8-27b \
  --model-url "https://$(oc get gateway maas-default-gateway -n openshift-ingress \
      -o jsonpath='{.spec.listeners[?(@.name=="api")].hostname}')/v1" \
  --provider guidellm --benchmark concurrent \
  --parameters /path/to/guidellm.parameters.json --dry-run
```

Drop `--dry-run` to submit. GuideLLM needs the `/v1` base URL (collections add
it automatically; a single benchmark does not). `rate` is required for the
`concurrent` and `constant` profiles. To find a capacity knee, repeat with
rising `rate` (for example 6, 12, 16, 24) and compare total tokens/s and mean
TTFT; the knee sits where TTFT jumps while tokens/s flattens.

## Evidence to capture

- `submit.sh --status JOB_ID --wait` prints each benchmark's verdict on its
  primary metric and threshold.
- The job run in MLflow experiment `models-onboarding`: GuideLLM logs no
  adapter run, so compare runs by selecting their job runs.
- Report the model, profile, rate, bound and token shape, the accelerator
  (`submit.sh` tags the run with the GPU node), mean TTFT, inter-token latency
  and total and output tokens/s. Never print the API key.
- To keep a result on the model, link it from the registry version with
  `stages/050-model-evaluation/evaluation/record.sh`.

## Safety notes

- Start small (one short run) and raise rate or duration only when the user
  asks. The load counts against the `model-qualification` subscription's
  token budget and competes with developer traffic on the same GPU.
- Each submission creates a new EvalHub job; `--status` and `--dry-run`
  change nothing.

Run sizing limits (the sidecar's 30 s per request, the adapter's one hour)
are in the Stage 050 README; failure modes are in docs/TROUBLESHOOTING.md
"GuideLLM Load Test Does Not Run".
