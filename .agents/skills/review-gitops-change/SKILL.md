---
name: review-gitops-change
metadata:
  author: rhoai3-coding-demo
  version: 2.0.0
  platform-family: "rhoai"
  platform-baseline: "repo"
  ocp-baseline: "repo"
  skill-group: "GitOps & Manifests"
description: >
  Review a change under gitops/, an Argo CD Application or any OpenShift YAML
  in this repo: run the mechanical gates, then check what they cannot
  (cross-resource references, labels, security-sensitive kinds, MaaS bypass,
  alignment with the official Red Hat docs, BACKLOG workarounds, docs to
  update) and write PR-ready findings. Also use for a periodic manifest or
  doc-alignment audit of a stage. Do NOT use for README writing (use
  project-documentation-authoring) or live troubleshooting (use
  rhoai-troubleshoot or inspect-cluster).
---

# Review GitOps Change

Read-only review of manifests, Argo CD Applications and Kustomize structure.
The constraints live in `gitops/AGENTS.md` (layout, Applications, hook Jobs)
and root `AGENTS.md` (security posture); this skill does not restate
them. Do not modify files while reviewing.

## Inputs

- Changed files (`git diff --name-only`), or the stage for an audit.
- Whether a live cluster is available (then follow the safety guard in
  `AGENTS.md`).

## 1. Mechanical gates first

```bash
scripts/validate-stage-flow.sh            # names, labels, placement, READMEs, disjoint renders, delegations, sync options, parse
scripts/stage-apps.sh check-static NNN    # one stage: components disjoint, union == stage kustomization
python3 .agents/tools/check-doc-links.py --report   # docs.redhat.com link versions in READMEs and skills
kustomize build gitops/stages/NNN-name/ | oc apply --dry-run=server -f -   # live cluster only
```

Report gate failures as findings and do not re-check by hand what a gate
already proved.

## 2. What the gates cannot check

### Cross-resource consistency

- Service selectors match the Pod template labels exactly; Service
  `targetPort` matches a container port.
- ConfigMap, Secret and ServiceAccount names in volumes, `envFrom` and
  `serviceAccountName` resolve to resources in Git (or a documented
  operator-created object).
- Route and HTTPRoute backends point to existing Services.
- Resource names are unchanged (a rename breaks Argo CD tracking) and
  namespaces are explicit.
- Labels match the other manifests of the same component, and an Application
  keeps the labels and annotations `gitops/AGENTS.md` names.

### Security-sensitive changes

Flag and describe any change to: Role, ClusterRole and their bindings;
ServiceAccount permissions; NetworkPolicy and AdminNetworkPolicy; AuthPolicy,
RateLimitPolicy and TokenRateLimitPolicy; Gateway, HTTPRoute, EnvoyFilter;
Secrets and credential references; external models; MCP servers; SCC grants.
Apply the posture in root `AGENTS.md` and `gitops/AGENTS.md` (no `privileged`, no `hostPath`,
`DEMO VALUES ONLY` header, no real credentials). This is a demo with a simple
documented security posture: flag, do not demand extra hardening.

### MaaS and model access

- Does the change bypass MaaS for model access? Only with a documented reason.
- Does it change model routing, gateway behaviour or the private vs external
  trust boundary?
- Are external-model credentials kept out of Git?

### Alignment with official documentation

1. Find the product's `docs_version` in
   `.agents/references/red-hat-doc-map.yaml` and the skill that owns the
   resource kind (table below, or the map's routes).
2. Read the pinned section through the Red Hat Documentation MCP
   (`redhat_docs_search`, `redhat_docs_fetch`). Product skills are thin and
   hold no field lists.
3. Check `apiVersion` and each top-level spec field: on a live cluster with
   `oc explain <kind>.spec`, otherwise against the section. Mark anything you
   could not confirm.
4. Subscription channel and minimum: the channel in Git and the
   `OPERATOR_POLICY` entry in `scripts/lib.sh` move together with the map.
5. Images come from `registry.redhat.io` or an approved source and are pinned
   (tag or digest; no `:latest`).

| Resource | Owning skill |
|---|---|
| DataScienceCluster, DSCInitialization | `rhoai-dsci-dsc-configuration` |
| HardwareProfile | `rhoai-kueue-workload-management` |
| InferenceService | `rhoai-model-deployment` |
| LLMInferenceService | `rhoai-distributed-inference-llmd` |
| ServingRuntime | `rhoai-model-serving-platform` |
| ModelRegistry | `rhoai-model-registry` |
| DataSciencePipelinesApplication | `rhoai-ai-pipelines` |
| MaaS objects, Gateway policies | `rhoai-maas-governance`, `rhcl-configure` |
| Kueue queues and flavors | `rhoai-kueue-workload-management` |

### Workarounds and documentation

- Check `BACKLOG.md` for workarounds the change touches. Removing one needs
  the platform gap confirmed resolved; adding one needs a BACKLOG entry.
- Does the change need `docs/OPERATIONS.md`, `docs/TROUBLESHOOTING.md`, the
  component README or the stage README updated?

## Output

```markdown
## GitOps review

### Gates
- [each command and its result]

### Findings
- [KIND] file: finding (cross-resource, label, security, alignment)

### Security-sensitive changes
- [list, or "None"]

### MaaS or model-access impact
- [impact, or "No MaaS impact"]

### Official alignment
- [aligned / misaligned / not confirmed, with the section read]

### Workarounds and docs
- [BACKLOG items and docs to update, or "None"]

### Validation
- [commands run, or "Not validated against a live cluster. Static review only."]

### Risk and rollback
- [Low/Medium/High with the reason; how to revert]
```

## Never

- Approve a security-sensitive change without flagging it.
- Accept a MaaS bypass without a documented reason.
- Claim validation passed without evidence.
- Remove workaround documentation without confirming the gap is resolved.

## Related skills

`gitops-move-applications`, `inspect-cluster`, `update-demo-docs`,
`prepare-pr-summary`.
