---
name: review-gitops-change
metadata:
  author: rhoai3-coding-demo
  version: 3.0.1
  skill-group: "GitOps & Manifests"
description: >
  Use when reviewing a change under gitops/, an Argo CD Application or a
  stage manifest, or auditing the manifests of one stage: the gates to run,
  then what they cannot check (references between resources, security-sensitive
  kinds, a MaaS bypass, official alignment, BACKLOG.md workarounds).
---

# Review a GitOps change

A read-only review of manifests, Argo CD Applications and Kustomize structure. The constraints are in `gitops/AGENTS.md` and in root `AGENTS.md` ("Security posture"). This skill does not repeat them: it gives the order of the review and the checks that no gate makes. Do not change files while you review.

## Inputs

- The changed files (`git diff --name-only main...HEAD`), or the stage for an audit.
- Whether a live cluster is available. If it is, apply the cluster guard in root `AGENTS.md` first.

## 1. Gates first

```bash
scripts/validate-stage-flow.sh                      # offline: layout, Application names, labels and placement, component READMEs, disjoint renders, no hook Job patching the shared DSC or dashboard configuration, repeated YAML keys, sync options, shell syntax
scripts/stage-apps.sh check-static NNN              # offline, one stage only: components disjoint, their union equals the stage kustomization
python3 .agents/tools/check-doc-links.py --report   # documentation link versions in READMEs and skills
oc kustomize gitops/stages/NNN-slug/NNN-<component> | oc apply --dry-run=server -f -   # live: the API server accepts each object; nothing is written
stages/NNN-slug/validate.sh                         # live, read-only: exit 0 pass, 1 fail, 2 ready but pending
```

Report a gate failure as a finding. Do not check by hand what a gate proved.

## 2. What no gate checks

### Structure

- Every manifest file of a component folder is listed in its `kustomization.yaml`. A file that no `kustomization.yaml` lists passes every gate and deploys nothing: compare `git ls-files` of the folder with the `resources` lists.
- A renamed resource, a changed namespace, a changed `source.path` or an object that moves to another Application is a move, not an edit. The review stops there and the change follows `gitops-move-applications`.
- Sync waves still put an operator before its custom resources.
- An object that another stage reads is still there under its name: `git grep` the name in the other stages' manifests and in `stages/*/validate.sh`.
- An Application that lacks automated sync does not gain it, and its `syncPolicy` matches a neighbour of the same stage.

### References between resources

- A Service selector equals the labels of the Pod template, and its `targetPort` is a container port.
- A ConfigMap, Secret or ServiceAccount named in a volume, in `envFrom` or in `serviceAccountName` is an object in Git, or one that an operator or a hook Job creates and the component README names.
- The backend of a Route or an HTTPRoute is an existing Service.
- Labels match the other manifests of the same component.

### Security-sensitive kinds

List every changed object of these kinds, with what changed: Role, ClusterRole and their bindings; ServiceAccount; a SecurityContextConstraints grant; NetworkPolicy and AdminNetworkPolicy; AuthPolicy, RateLimitPolicy and TokenRateLimitPolicy; Gateway, HTTPRoute and EnvoyFilter; Secret and any credential reference; an external model; an MCP server.

Judge each against root `AGENTS.md` ("Security posture") and `gitops/AGENTS.md` ("Secrets and hook Jobs"). The posture is simple on purpose: report the finding, and do not ask for hardening that the posture excludes.

### MaaS and model access

- Does a consumer reach a model without MaaS? `gitops/AGENTS.md` ("Operator-owned state") excludes it. An exception needs its reason in the component README.
- Does the change alter model routing, gateway behaviour, a subscription, or which group reaches which model? Name the consumers it affects.
- Does it move the boundary between private and external models? Then `## Trust Boundaries` of the stage README changes in the same change.

### Alignment with official documentation

1. Print the product versions with `python3 .agents/tools/check-doc-links.py --versions`. Find the skill that owns the kind in the table below, or in the routes of `.agents/references/red-hat-doc-map.yaml`.
2. Read the section that skill links, through the documentation MCP server. A product skill holds decisions and links, not field lists.
3. Check `apiVersion` and each top-level `spec` field: on a live cluster with `oc explain <kind>.spec`, otherwise against the section. Mark what you could not confirm as "not confirmed".
4. A Subscription channel changes in one commit with `OPERATOR_POLICY` in `scripts/lib.sh`, and it equals the pin of the doc map.
5. A new image is pinned by digest or tag, never `latest`, and the manifest or the component README names its source.

| Kind | Skill |
|---|---|
| DataScienceCluster, DSCInitialization, OdhDashboardConfig | `rhoai-dsci-dsc-configuration` |
| HardwareProfile, Kueue queues and flavors | `rhoai-kueue-workload-management` |
| InferenceService, ServingRuntime | `rhoai-model-deployment` |
| LLMInferenceService | `rhoai-distributed-inference-llmd` |
| ModelRegistry | `rhoai-model-registry` |
| DataSciencePipelinesApplication | `rhoai-ai-pipelines` |
| MaaS objects, Gateway policies | `rhoai-maas-governance`, `rhcl-configure` |
| Application, AppProject, the Argo CD instance | `ocp-gitops-operator` |

### Workarounds and documents

- Read `BACKLOG.md` ("Workarounds still required", "Known limitations") for an entry on each object the change touches. Workaround code that looks redundant is not a finding.
- A change that removes a workaround needs the platform gap confirmed closed on a live cluster. A release note or a documentation page alone is not evidence. The entry leaves `BACKLOG.md` in the same change, and the commit message holds the evidence.
- A change that adds a workaround needs a `BACKLOG.md` entry: what it does, why, the files, the condition that removes it. A comment at the code names the entry.
- A change of an operator channel or a product version: check each workaround entry of that product again.
- For the documents the change needs, use `project-documentation-authoring`.

## Output

```markdown
## GitOps review

### Gates
- <each command and its result>

### Findings
- <file>: <finding> (structure, reference, security, alignment)

### Security-sensitive changes
- <the objects and what changed, or "None">

### MaaS or model access
- <the effect and the consumers, or "None">

### Official alignment
- <aligned, misaligned or not confirmed, with the section read>

### Workarounds and documents
- <the BACKLOG.md entries and the documents to update, or "None">

### Validation
- <commands run, or "Not validated against a live cluster. Static review only.">
```

Risk and rollback are written with `prepare-pr-summary`.

## Related skills

`gitops-move-applications`, `rhoai-troubleshoot` (a fault on the live cluster), `project-documentation-authoring`, `prepare-pr-summary`.
