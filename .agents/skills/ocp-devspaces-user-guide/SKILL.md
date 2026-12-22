---
name: ocp-devspaces-user-guide
metadata:
  author: rhoai3-coding-demo
  version: 3.0.1
  product: ocp_devspaces
  skill-group: "OpenShift Platform"
description: >
  Use when changing or recreating what runs inside a Dev Spaces workspace: the
  coolstore-inventory-service DevWorkspaces, a Developer Hub template devfile,
  factory links, DEFAULT_EXTENSIONS, mounted Secrets and ConfigMaps, the
  postStart tool bootstrap, or a workspace that starts without its tools.
---

# Dev Spaces workspaces and devfiles

What runs inside a workspace: the standing DevWorkspaces of `070-devspaces` and the devfiles of the Developer Hub templates. A file named below without a folder is in `gitops/stages/070-advanced-app-platform/070-devspaces/`; `templates/` stands for `gitops/stages/070-advanced-app-platform/070-rhdh/templates/`. To recreate a workspace, follow `stages/070-advanced-app-platform/demo-reset/README.md`.

## When to use

- A change touches `agentic-workspace.yaml`, a template `skeleton/devfile.yaml`, `che-code-workspace-trust.yaml`, or a Secret or ConfigMap that mounts into workspaces (MaaS credentials, model profiles, tool bootstrap).
- A workspace starts without its tools, extensions, project clone or model credentials, or has to be recreated.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| One standing DevWorkspace `coolstore-inventory-service` (the seat) per persona project (`wksp-ai-developer`, `wksp-ai-admin`), declared stopped. Stage 110 opens it from the Developer Hub component link, not from a factory URL | `agentic-workspace.yaml` | [Devfile in Dev Spaces][devfile] |
| A seat runs its inline spec only: commands, events, components and limits. The `devfile.yaml` in the cloned repository is ignored | `agentic-workspace.yaml` | [Devfile in Dev Spaces][devfile] |
| Every other workspace is created at demo time from a Developer Hub template: Stage 120 `agentic-quarkus-scaffold`, Stage 130 `app-migration`, Stage 140 `migrate-with-mta`. It runs the `devfile.yaml` the template stamps into the project repository. Git declares no DevWorkspace for it | `templates/<template>/skeleton/devfile.yaml` | [Start from a Git URL][fromurl] |
| A template's workspace link is a factory URL that ends in `?revision=main&existing=<name>`, so reopening finds the workspace instead of creating a suffixed copy | `templates/<template>/template.yaml` (`devspacesUrl`) | [Existing workspace name][existing] |
| Each template devfile sets the attribute `controller.devfile.io/storage-type: per-workspace`, which is also the CheCluster default | `templates/<template>/skeleton/devfile.yaml` | [Persistent storage][pvc] |
| The seat's Git origin is an `.invalid` placeholder in Git. The `070-gitlab` hub patches the GitLab URL onto a stopped seat, and `070-devspaces` ignores that field | `agentic-workspace.yaml`; `gitops/applications/070-devspaces.yaml`; `gitops/stages/070-advanced-app-platform/070-gitlab/bootstrap-scm.py` | — |
| Kilo Code: the seat's postStart command downloads the VSIX and `DEFAULT_EXTENSIONS` loads it. Migration workspaces load MTA VSIX files that are baked into their image | `agentic-workspace.yaml`; `templates/app-migration/skeleton/devfile.yaml`; `templates/migrate-with-mta/skeleton/devfile.yaml` | [Pre-install extensions][defext] |
| MaaS credentials: Secret `workspace-maas-credentials`, mounted as environment variables. Each persona project has its own Secret, key owner and key Job | `maas-keys/base/maas-key-provisioner.yaml`, overlays `maas-keys/developer` and `maas-keys/admin` | [Mount Secrets][secrets] |
| Model profile table: ConfigMap `migration-model-profiles`, mounted as a file with `mount-on-start` | `kustomization.yaml` (`configMapGenerator`), `model-profiles.json` | [Mount ConfigMaps][configmaps] |
| Tool bootstrap: postStart runs `init-ai-tools.sh` from the ConfigMap `devspace-ai-tools-init` in `wksp-ai-developer` (Kilo Code, OpenCode, the Stage 130 Hermes worker). Read `stages/130-ai-autonomous-migration/AGENTS.md` before editing it | `maas-api-key-provisioning.yaml` | [Customize workspace components][components] |
| Models are reached with governed MaaS keys, not through the product's AI-provider registration | `maas-keys/`; Stage 040 subscription `devspaces-coding-models` | [AI assistants][ai] |
| Workspace Trust is off: a `mount-on-start` launcher wrapper starts the VS Code server with `--disable-workspace-trust`, and `product.json` trusts the platform's extension publishers | `che-code-workspace-trust.yaml`, `vscode-editor-configurations.yaml` | — |
| A new DevWorkspace that sets the variable `MIGRATION_RUN_NAME` must be named exactly that value (a ValidatingAdmissionPolicy on CREATE). One migration run cannot get a second, suffixed workspace | `migration-workspace-name-policy.yaml`, `migration-workspace-name-binding.yaml` | — |
| DevWorkspaces are not synced with `Replace=true`: the workspace ID that the controller assigns is immutable. Argo CD patches the spec and ignores `spec.started` and the fields Dev Spaces injects; each workspace declares only `argocd.argoproj.io/sync-options: SkipDryRunOnMissingResource=true` | `agentic-workspace.yaml`; `ignoreDifferences` in `gitops/applications/070-devspaces.yaml` | — |

## Procedure

1. Change the manifest or the devfile in Git. Argo CD patches a seat's spec in place; stop and open the seat to apply it. A template devfile is part of the `070-rhdh` catalog bundle, which the catalog Job checks against the GitLab mirror before it publishes (skill `rhdh-develop`). A project that exists keeps the devfile in its repository.
2. Validate. The cluster guard in root `AGENTS.md` comes first.

   ```bash
   ./stages/070-advanced-app-platform/validate.sh --static
   ./stages/070-advanced-app-platform/validate.sh   # checks that both seats clone from GitLab
   ```

   For a template devfile, also run the `validate.sh` of the stage that uses the template.
3. Inspect a workspace read-only. The bootstrap writes its output to `/projects/.platform/poststart.log` on the workspace volume.

   ```bash
   oc get devworkspace -n wksp-ai-developer
   oc get devworkspace coolstore-inventory-service -n wksp-ai-developer -o jsonpath='{.status.phase} {.status.message}{"\n"}'
   oc get secret workspace-maas-credentials -n wksp-ai-developer -o jsonpath='{.metadata.labels}{"\n"}'
   ```

## Pitfalls

- A `mount-to-devworkspace` Secret or ConfigMap without `mount-on-start` restarts the running workspaces of its project when it changes ([Mount Secrets][secrets]). In `070-devspaces`, `migration-model-profiles` and the `che-code-trust-launcher` and `che-code-trust-env` ConfigMaps carry the annotation; so do the per-run objects that the migration-run provisioner in `070-pipelines` writes. `workspace-maas-credentials` and `devspace-ai-tools-init` do not carry it: a key or init-script change can restart running workspaces (component README, Alignment table, "Mounted credentials").
- A `mount-on-start` object and `vscode-editor-configurations` reach a workspace only at its next start. Stop and open it after a change.
- A seat that Argo CD recreates holds the placeholder origin again. Started like that, it reaches Running with an empty `/projects` (the clone fails on `gitlab.pending.invalid`), and the `070-gitlab` hub refuses to repoint a started seat, so its next sync fails. Restore the origin on the stopped seat as the demo-reset README describes.
- postStart commands run before the project clone finishes. The seat's command waits for the `.git` folder; keep that wait in a new command.
- The seat's postStart command falls back silently when it cannot read `devspace-ai-tools-init` from the API server: the workspace reaches Running without its tools, and `poststart.log` gets no new entry. Stop and open the workspace, or run the `init-ai-tools` command by hand in its terminal.
- Workspace Trust cannot be switched off with a setting. Code - OSS reads `security.workspace.trust.enabled` only from the browser's user settings. Detail and the check: `docs/TROUBLESHOOTING.md#workspace-opens-in-restricted-mode-or-asks-to-trust-authors-or-publishers`.
- `vscode-editor-configurations` applies to every workspace of the project. Do not recommend Kilo Code there, or the template workspaces install it too. A workspace's own extensions go in its `DEFAULT_EXTENSIONS`.
- A VSIX download from Open VSX can hang on a redirect. Give `curl` a `--max-time` and retries and test that the file is not empty, as the seat's command does. Extensions that depend on each other, such as the MTA pack, do not resolve reliably from VSIX files downloaded at start: bake them into the workspace image (skill `mta-vscode`).
- The default memory of the tooling container is too small for the IDE with Kilo Code or MTA and a Java build. Set `memoryLimit` in the DevWorkspace or the devfile, within the CheCluster `containerResourceCaps`.
- Maven commands in a workspace pass `-ntp`. On an empty Maven cache the download output crashed the workspace terminal: `docs/TROUBLESHOOTING.md#workspace-task-terminal-dies-and-quarkus-dev-mode-never-starts`.
- MTA analyzes only the first workspace folder. Read `mta-vscode` before changing the projects or volumes of a migration devfile.
- The seat's UDI image is older than the operator's minor (component README, Alignment table, "Tooling image").
- Symptoms with a recovery in `docs/TROUBLESHOOTING.md`: `#red-hat-openshift-dev-spaces-workspace-does-not-start`, `#kilo-code-is-missing-from-a-dev-spaces-workspace`, `#factory-creates-a-suffixed-duplicate-workspace`, `#pipeline-or-workspace-pods-evicted-for-ephemeral-storage`.

## Official documentation

| Topic | Section |
|---|---|
| Devfiles | [Devfile in Dev Spaces][devfile], [Customize workspace components][components], [Fix devfile errors][devfileerr] |
| Starting workspaces | [Start from a Git URL][fromurl], [Existing workspace name][existing] |
| Credentials and configuration | [Mount Secrets][secrets], [Mount ConfigMaps][configmaps] |
| Extensions | [Pre-install extensions][defext] |
| AI assistants (product feature, not used) | [AI assistants][ai] |
| Storage | [Persistent storage][pvc] |
| Troubleshooting | [Workspace logs (CLI)][logs], [Debug a workspace][debug], [Startup failures][startup] |

## Related skills

`ocp-devspaces-admin` (operator, CheCluster, persona projects), `mta-vscode` (MTA extensions and migration workspaces), `rhdh-develop` (templates and the catalog), `rhoai-maas-governance` (MaaS keys and subscriptions).

[devfile]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/develop-con_devfile_introduction
[components]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/develop-con_customizing_workspace_components
[devfileerr]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/troubleshoot-ref_troubleshooting_devfile_issues
[fromurl]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/get_started-proc_starting_a_workspace_from_a_git_repository_url
[existing]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/develop-ref_url_parameter_for_the_existing_workspace_name
[secrets]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/develop-proc_mounting_secrets
[configmaps]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/develop-proc_mounting_configmaps
[defext]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/extend-proc_configuring_default_extensions
[ai]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/develop-con_using_ai_assistants_in_workspaces
[pvc]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/develop-con_requesting_persistent_storage_for_workspaces
[logs]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/troubleshoot-proc_viewing_workspace_logs_in_cli_2
[debug]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/troubleshoot-proc_debugging_a_workspace
[startup]: https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.32/troubleshoot-ref_troubleshooting_workspace_startup_failures
