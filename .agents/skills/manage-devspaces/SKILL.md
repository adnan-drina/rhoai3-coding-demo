---
name: manage-devspaces
metadata:
  author: rhoai3-coding-demo
  version: 1.3.2
  platform-family: "rhoai"
  platform-baseline: "repo"
  ocp-baseline: "repo"
  skill-group: "Demo Environment"
description: >-
  Manage OpenShift Dev Spaces workspaces for the RHOAI coding demo. Use when
  creating, deleting, recreating, debugging, or updating DevWorkspace resources
  in wksp-* namespaces, or when troubleshooting workspace startup failures,
  OOM crashes, or DevWorkspace configuration. Do NOT use for general cluster
  troubleshooting (use rhoai-troubleshoot), GPU/model resource lifecycle
  actions (use manage-resources), or GitOps manifest review (use
  review-gitops-change).
---

# Managing Dev Spaces Workspaces

## Environment

- **CheCluster**: `devspaces` in `openshift-devspaces` (open-vsx.org, 1200s timeout, no-idle, `pvcStrategy: per-workspace`, 20Gi `gp3-csi`; see `070-devspaces/checluster.yaml`)
- **GitOps DevWorkspaces**: `coolstore-inventory-service` in `wksp-ai-developer` and `wksp-ai-admin` only (Stage 070 catalog seat). Persona namespaces `wksp-kubeadmin`, `wksp-ai-admin`, and `wksp-ai-developer` stay GitOps-owned.
- **Factory workspaces**: Stages 120 and 140 create per-run DevWorkspaces from RHDH templates (`agentic-quarkus-scaffold`, `migrate-with-mta`; the Stage 130 `app-migration` template is parked). Those destfiles live in the cloned repo; GitOps does not pre-create the CRs. Both destfiles set `controller.devfile.io/storage-type: per-workspace` so they can run beside `coolstore-inventory-service` without multi-attaching the per-user RWO `claim-devworkspace`.
- **Retired standing seats** (do not recreate): `getting-started-ai-coding`, `agentic-coolstore` (renamed `coolstore-inventory-service` on 2026-10-19), `mca-coolstore`.
- **Cloned repos**:
  - `https://github.com/adnan-drina/coolstore-inventory-service.git` — Stage 070 `coolstore-inventory-service` project
  - Stage 120 and 140 factory repos are published per run; the parked Stage 130 template also clones the legacy URL as `/projects/legacy`
- **Extensions**: Kilo Code 7.4.8 via `DEFAULT_EXTENSIONS` on `coolstore-inventory-service`. MTA Core and Java 8.3.3 plus Language Support for Java are baked into the Stage 140 workspace image (`stages/140-mta-assisted-migration/workspace-image/`, named by the `migrate-with-mta` devfile).
- **GitOps**: Managed by Argo CD `070-devspaces` with a repair hook (no Replace on DevWorkspaces)
- **AI tool selection**: Stage 070 `coolstore-inventory-service` is Kilo Code. Factory destfiles (Stages 120 and 140) select the tooling for that stage.
- **Manifests**: `gitops/stages/070-advanced-app-platform/070-devspaces/workspaces.yaml` (namespaces + RBAC), `agentic-workspace.yaml` (Stage 070 seats)

## Key Behaviors Learned

### DevWorkspace CR vs Repo Devfile

GitOps-created DevWorkspaces use the **inline CR spec only**. The `devfile.yaml` in the cloned repo is ignored. All commands, events, components, and resource limits must be defined inline in the DevWorkspace CR.

Factory (RHDH) workspaces use the **repo destfile** stamped at create time.

### Workspace Trust (Che Code)

Workspace Trust is off because the VS Code server starts with `--disable-workspace-trust`. `070-devspaces/che-code-workspace-trust.yaml` puts two `mount-on-start` ConfigMaps in each `wksp-*` namespace:

- `che-code-trust-env` sets `VSCODE_NODEJS_RUNTIME_DIR=/etc/che-code-trust`, which the Che Code launcher uses to find `node`.
- `che-code-trust-launcher` mounts the `/etc/che-code-trust/node` wrapper (mode 0755). It runs the real `node` from the directory the launcher selected and adds the flag only to `out/server-main.js`.

Settings do not work: Code - OSS reads `security.workspace.trust.enabled` only from browser user settings, ignores it in Machine settings, and never passes `product.json` `configurationDefaults` to the web workbench (checked on Che Code 1.128.1). `vscode-editor-configurations` `product.json` sets `trustedExtensionPublishers` (`redhat`, `kilocode`, `konveyor`) so extension installs skip the **Trust publisher** dialog. Both take effect only after a workspace stop/start. Check with `ps -eo args | grep '[s]erver-main'` in the workspace.

### postStart Initialization

The postStart event runs the `init-ai-tools` command, which executes the centralized init script from the `devspace-ai-tools-init` ConfigMap. This script handles Kilo Code configuration, extension installation, and tool setup.

postStart `exec` commands run before git clone completes. The init script includes a wait loop to handle the race condition.

**Known issue**: postStart exec commands in GitOps-managed DevWorkspace CRs may not execute reliably. The manual fallback is to exec into the pod and run the init script manually.

### Extension Downloads in postStart

VSIX downloads from OpenVSX use CDN redirects that can time out silently. Always use `--max-time 120` (GitOps seats use `--max-time 300` with retries):

```bash
curl -fsSL --max-time 120 -o /tmp/kilo.vsix "https://open-vsx.org/api/kilocode/kilo-code/linux-x64/7.4.8/file/kilocode.kilo-code-7.4.8@linux-x64.vsix" 2>/dev/null || true
```

The MTA extension pack (`mta-vscode-extension`) does not reliably resolve its dependencies (`mta-core`, `mta-java`) from a local VSIX in Dev Spaces, which is one reason Stage 140 bakes the extensions into its workspace image instead of downloading them at start.

### Project Order Matters for MTA

The MTA Konveyor Core extension warns "Multi-root workspaces are not supported! Only the first workspace folder will be analyzed." Stage 130 factory destfiles put `legacy` first so analysis targets the migration source.

### Memory Requirements

The default tooling container memory (~1152Mi) is insufficient for VS Code + Kilo Code + MTA + Java/Maven. Current seats:

- **coolstore-inventory-service**: 6Gi limit / 2Gi request
- **Stage 130 factory destfile**: 12Gi limit / 2Gi request for MTA analysis and the harness

```yaml
components:
  - name: tooling-container
    container:
      memoryLimit: 6Gi
      memoryRequest: 2Gi
      cpuLimit: "2"
      cpuRequest: 500m
```

### ArgoCD ServerSideDiff Issues

Earlier demo revisions used `Replace=true` for nested DevWorkspace changes. Current GitOps does not use `Replace=true` on DevWorkspaces because controller-assigned IDs are immutable. Instead, a repair hook removes stale annotations and lets Argo CD patch the spec while ignoring only `/spec/started`.

```yaml
annotations:
  argocd.argoproj.io/sync-options: SkipDryRunOnMissingResource=true
```

### Operator Reconciliation

The Dev Spaces operator reconciles DevWorkspaces. Manual `oc apply` changes may be reverted. To update a GitOps workspace spec:

1. Disable ArgoCD auto-sync
2. Stop the workspace (`spec.started: false`)
3. Delete the DevWorkspace CR
4. Delete the namespace PVC only if no other workspace in that namespace still needs it (`claim-devworkspace` is per-user and shared)
5. Apply the new CR from GitOps
6. Re-enable ArgoCD auto-sync
7. For `coolstore-inventory-service`, restore the GitLab origin before starting it, because Git holds a placeholder (next section)

### Recreated seats clone from a placeholder origin

`agentic-workspace.yaml` sets the project origin to `https://gitlab.pending.invalid/rhoai-workloads/coolstore-inventory-service.git`. The `070-gitlab` bootstrap (`bootstrap-scm.py`) replaces it with the GitLab mirror URL once, on a stopped seat, and `070-devspaces` ignores `/spec/template/projects/0/git/remotes/origin`, so a later sync never reverts it. A recreated seat therefore keeps the placeholder and its `project-clone` init container fails with `Could not resolve host: gitlab.pending.invalid` (the workspace still reaches Running with an empty `/projects`). Patch the origin on the stopped seat, as the bootstrap does, instead of rerunning the whole bootstrap.

Deleting the last DevWorkspace in a `wksp-*` namespace makes the DevWorkspace operator remove `claim-devworkspace` itself, so the explicit PVC delete may find nothing.

## Common Operations

### Recreate the Stage 070 catalog seat (clean slate)

First confirm nothing unpushed is lost (`git status -sb` and `git stash list` in `/projects/coolstore-inventory-service`).

```bash
NS=wksp-ai-developer            # the seat to recreate
OTHER=wksp-ai-admin             # the other persona's seat, still holding the GitLab origin
oc patch application 070-devspaces -n openshift-gitops --type=json \
  -p '[{"op":"remove","path":"/spec/syncPolicy/automated"}]'
oc patch devworkspace coolstore-inventory-service -n $NS --type=merge -p '{"spec":{"started":false}}'
oc wait devworkspace/coolstore-inventory-service -n $NS --for=jsonpath='{.status.phase}'=Stopped --timeout=120s
oc delete devworkspace coolstore-inventory-service -n $NS --wait=true
# Only delete the per-user claim when no other DevWorkspace in $NS still needs it.
oc delete pvc claim-devworkspace -n $NS --ignore-not-found --wait=true
# Re-enabling auto-sync recreates the seat from Git (stopped, placeholder origin).
oc patch application 070-devspaces -n openshift-gitops --type=merge \
  -p '{"spec":{"syncPolicy":{"automated":{"prune":true,"selfHeal":true}}}}'
until oc get devworkspace coolstore-inventory-service -n $NS >/dev/null 2>&1; do sleep 10; done
# Restore the GitLab origin while the seat is stopped (what bootstrap-scm.py does).
URL=$(oc get devworkspace coolstore-inventory-service -n $OTHER \
  -o jsonpath='{.spec.template.projects[0].git.remotes.origin}')
case "$URL" in *gitlab.pending.invalid*|"") echo "no GitLab origin to copy" >&2; exit 1;; esac
oc patch devworkspace coolstore-inventory-service -n $NS --type=json \
  -p "[{\"op\":\"replace\",\"path\":\"/spec/template/projects/0/git/remotes/origin\",\"value\":\"$URL\"}]"
oc patch devworkspace coolstore-inventory-service -n $NS --type=merge -p '{"spec":{"started":true}}'
```

If the seat was already started with the placeholder, delete `/projects/project-clone-*` and `/projects/project-clone-errors.log` in the workspace, stop it, patch the origin and start it again. When both seats are recreated, take the URL from `http_url_to_repo` of `rhoai-workloads/coolstore-inventory-service` in GitLab. Verified on 2026-11-18.

### Check Workspace Health

```bash
# Status and URL
oc get devworkspace --all-namespaces -o custom-columns='NS:.metadata.namespace,NAME:.metadata.name,STATUS:.status.phase' --no-headers

# Memory usage (if running)
POD=$(oc get pods -n wksp-ai-developer --no-headers -o name | head -1)
oc exec $POD -n wksp-ai-developer -c tooling-container -- cat /sys/fs/cgroup/memory.current 2>/dev/null | awk '{printf "Current: %.0f MB\n", $1/1024/1024}'
oc exec $POD -n wksp-ai-developer -c tooling-container -- cat /sys/fs/cgroup/memory.max 2>/dev/null | awk '{printf "Limit:   %.0f MB\n", $1/1024/1024}'

# Check if Kilo Code config exists
oc exec $POD -n wksp-ai-developer -c tooling-container -- cat ~/.config/kilo/kilo.jsonc 2>/dev/null | head -5

# Check VSIX files downloaded
oc exec $POD -n wksp-ai-developer -c tooling-container -- ls -lh /tmp/*.vsix 2>/dev/null

# Check projects cloned
oc exec $POD -n wksp-ai-developer -c tooling-container -- ls /projects/ 2>/dev/null
```

### Debug Failed Workspace

```bash
NS=wksp-ai-developer
# Check failure reason
oc get devworkspace coolstore-inventory-service -n $NS -o jsonpath='{.status.message}'

# Check events
oc get events -n $NS --sort-by='.lastTimestamp' | tail -15

# Common failures:
# - "FailedMount" on claim-devworkspace → a second workspace landed on the
#   shared per-user RWO claim; factory destfiles must set
#   controller.devfile.io/storage-type: per-workspace. Do not delete
#   the shared claim while coolstore-inventory-service still needs it.
# - OOMKilled → increase memoryLimit in CR
# - postStart failed → git clone race, add wait loop
```

### Namespace Annotations

Dev Spaces requires specific annotations on workspace namespaces:

```yaml
labels:
  app.kubernetes.io/part-of: che.eclipse.org
  app.kubernetes.io/component: workspaces-namespace
annotations:
  che.eclipse.org/username: <username>  # Maps namespace to user
```

For `kube:admin`, the RoleBinding subject must use b64 encoding:

```yaml
subjects:
- apiGroup: rbac.authorization.k8s.io
  kind: User
  name: "b64:a3ViZTphZG1pbg=="
```

## Agentic Workspace

The `coolstore-inventory-service` DevWorkspace is the Stage 070 catalog entry point. It clones `adnan-drina/coolstore-inventory-service` and selects Kilo Code. Open it from Developer Hub → Coolstore Inventory Service → **Dev Spaces**, not from a factory URL. Stage 120/080 seats are separate factory workspaces.

## Users

| User | Namespace | Username annotation |
|------|-----------|-------------------|
| `kube:admin` | `wksp-kubeadmin` | `kube:admin` |
| `ai-admin` | `wksp-ai-admin` | `ai-admin` |
| `ai-developer` | `wksp-ai-developer` | `ai-developer` |
