---
name: mta-vscode
metadata:
  author: rhoai3-coding-demo
  version: 4.0.0
  product: mta
  skill-group: "Application Modernization"
description: >
  Use when changing or debugging the MTA tools in Dev Spaces migration
  workspaces: the Stage 070 and Stage 140 workspace images and their
  artifacts.lock.json (mta-cli, VSIX files, analyzer binary),
  DEFAULT_EXTENSIONS, the .code-workspace settings, or the Hub connection of
  the app-migration devfile.
---

# MTA tools in migration workspaces

Two workspace kinds carry MTA tools. Both run Che Code in Dev Spaces.

| Workspace | Image built in | Template under `gitops/stages/070-advanced-app-platform/070-rhdh/templates/` |
|---|---|---|
| Stage 130 migration workspace | `stages/070-advanced-app-platform/workspace-image/` | `app-migration/` |
| Stage 140 Migrate with MTA | `stages/140-mta-assisted-migration/workspace-image/` | `migrate-with-mta/` |

## When to use

- A lock file, `Dockerfile` or `build.sh` of a workspace image changes, or an MTA version in an image moves.
- An extension is missing, shows no Java analysis provider, cannot start, or cannot reach the Hub.
- A skeleton `devfile.yaml` or `.code-workspace` of one of the two templates changes.

## Repo decisions

Both images:

| Decision | Where in Git | Official section |
|---|---|---|
| Every MTA download is pinned by SHA-256 in the image's lock file and stays outside Git. `build.sh` verifies the files, builds, and checks the image from the inside | each folder's `artifacts.lock.json`, `build.sh`, `README.md` | [Install the extension][install], [Install the CLI from a .zip][zip] |
| The two images and the operator carry different MTA versions. Each pin moves with its own build and its own check | the two lock files; operator: skill `mta-install` | — |
| Extensions load from the baked files through `DEFAULT_EXTENSIONS`, with the Red Hat Java extension before the MTA Java extension. A start does not use the extension registry | each `Dockerfile`, each skeleton `devfile.yaml` | skill `ocp-devspaces-user-guide` |

Stage 130 workspace (Stage 070 image, `app-migration`):

| Decision | Where in Git | Official section |
|---|---|---|
| The image replaces only the MTA tools of its parent image: `mta-cli` and the extension pack with Core and Java. `verify-image.py` proves the hashes, the Java external provider, the analyzer bundle, `mta-cli version` and Java 21 | `stages/070-advanced-app-platform/workspace-image/Dockerfile`, `verify-image.py` | [Install the CLI from a .zip][zip] |
| postStart writes the editor settings into `/projects/.code-workspace`: the `Standard` launch mode of the Java language server, GenAI on, Hub authentication by OIDC | `app-migration/skeleton/devfile.yaml` | [IDE settings][ide], [Hub OIDC][oidc] |
| `HUB_URL` is the catalog annotation `rhoai3.redhat.com/mta-hub-url`. The template refuses a missing or non-HTTPS value. TLS verification stays on and profile sync is on | `app-migration/template.yaml`, `app-migration/skeleton/devfile.yaml` | [Hub OIDC][oidc], [Hub profile analysis][profile] |
| The devfile sets `JVM_MAX_MEM` below the container memory limit. Without it a containerless analysis can hang | `app-migration/skeleton/devfile.yaml` | [Containerless mode][containerless] |
| The analysis invocation belongs to the scaffold skill `scan-with-mta`: targets, the custom ruleset with its canary, never `--source`, the receipt, the kantra fallback. Change it there. That file instructs the workspace agent, and `stages/130-ai-autonomous-migration/AGENTS.md` governs edits to it | `stages/130-ai-autonomous-migration/scaffold-repo/quarkus-migration-scaffold/.hermes/skills/analysis/scan-with-mta/SKILL.md` | [analyze options][flags] |

Stage 140 workspace (Stage 140 image, `migrate-with-mta`):

| Decision | Where in Git | Official section |
|---|---|---|
| The image holds Core and the Java extension only, not the extension pack, plus the analyzer RPC binary of the same version | `stages/140-mta-assisted-migration/workspace-image/Dockerfile`, `artifacts.lock.json` | [Install the extension][install], [Analyzer RPC binary][rpc] |
| The settings are committed in the project's own `.code-workspace`: the `Standard` launch mode, the analyzer path, GenAI agent mode. No postStart command edits them | `migrate-with-mta/skeleton/.code-workspace` | [IDE settings][ide] |
| Git sets the analyzer path as `mta-core.analyzerPath`, and the validator checks that name. How that differs from the guide: `stages/140-mta-assisted-migration/README.md` ("Step 4: Open the workspace") | same file, `stages/140-mta-assisted-migration/validate.sh` | [Analyzer RPC binary][rpc] |
| The project repository is the only workspace folder and is writable | `migrate-with-mta/skeleton/devfile.yaml`, `.code-workspace` | — |
| There is no Hub connection. Model access is agent mode on the developer's MaaS key (skill `mta-lightspeed`). The analysis profile is rendered for the target picked in the template | `migrate-with-mta/template.yaml`, `migrate-with-mta/skeleton/.konveyor/profiles/migration-target/profile.yaml` | [Profile settings][profiles] |

## Procedure

1. Change an MTA version in the lock file and the `Dockerfile` of that image. The Stage 070 image repeats the CLI hash and version in `verify-image.py`: change it there too.
2. Build with that folder's `build.sh`; its `README.md` gives the arguments. With `--push` it prints the new digest.
3. Record the digest in the lock file (`published_image`) and in the skeleton `devfile.yaml`. For the Stage 070 image, `git grep` the old digest: the Stage 130 scaffold and `docs/OPERATIONS.md` name it too.
4. A template change reaches Developer Hub through the catalog: sync `070-gitlab`, then `070-rhdh`. A project keeps the devfile it was created with.
5. Validate:

   ```bash
   ./stages/140-mta-assisted-migration/validate.sh                  # template, image pin, settings
   ./stages/140-mta-assisted-migration/validate.sh --project NAME   # a live workspace: extensions, Java provider
   ./stages/130-ai-autonomous-migration/validate.sh                 # the Stage 130 workspace contract
   ```

   In a workspace terminal:

   ```bash
   ls -l /opt/rhoai3/extensions/ && echo "$DEFAULT_EXTENSIONS"
   mta-cli version && readlink -f "$(command -v mta-cli)"    # Stage 070 image only
   ```

## Pitfalls

- A file that exists, or a version string, does not prove that the analyzer works. A CLI that was present but unusable once sent a run to the kantra fallback: `docs/TROUBLESHOOTING.md#stage-130-mta-receipt-is-kantra-fallback-though-overlay-mta-cli-is-821`. Prove an image with its checker, and see `docs/TROUBLESHOOTING.md#stage-070-workspace-tools-or-mta-ai-are-unavailable`.
- Without the `Standard` launch mode the Java extension registers no analysis provider: `docs/TROUBLESHOOTING.md#mta-view-shows-no-analysis-providers-are-registered`.
- A postStart command that edits `/projects/.code-workspace` races Che Code, which writes that file after postStart on a first start. Commit the settings in the project's `.code-workspace` instead, as Stage 140 does.
- MTA Core writes `.vscode/` under the first workspace folder. A read-only first folder stops it: `docs/TROUBLESHOOTING.md#mta-core-fails-to-start-with-erofs-on-the-first-folder`.
- Without the analyzer path setting MTA Core downloads the analyzer on first use, which fails in a workspace: `docs/TROUBLESHOOTING.md#mta-extension-cannot-download-the-analyzer-http-500`. Do not rename the setting to the guide's name without a test in a workspace: which name the pinned MTA Core reads is not verified from Git.
- The Stage 130 devfile's `HUB_SOLUTION_SERVER_ENABLED=true` against the disabled Solution Server: `gitops/stages/070-advanced-app-platform/070-mta/README.md` ("Alignment with official guidance", "Solution Server").
- Where a workspace gets its Hub URL, and who reads ConfigMap `mta-hub-config`: `gitops/stages/070-advanced-app-platform/070-mta/README.md` (summary table, "Used by").
- Keep Java 21 in both images, although the extension guide accepts JDK 17. The scaffold analysis script selects `JAVA_HOME_21` because the analyzer hangs on Java 17 (comment in its `mta-analyze-legacy.sh`).

## Official documentation

| Topic | Section |
|---|---|
| Extension install and analyzer | [Install the extension][install], [Analyzer RPC binary][rpc] |
| Settings and profiles | [IDE settings][ide], [Profile settings][profiles] |
| Hub connection | [Hub OIDC][oidc], [Hub profile analysis][profile] |
| CLI | [Install the CLI from a .zip][zip], [Containerless mode][containerless], [analyze options][flags] |

## Related skills

`mta-lightspeed` (model access of the extensions), `mta-install` (operator and Hub), `ocp-devspaces-user-guide` (devfiles and workspaces), `hermes-kanban` (the Stage 130 runtime).

[install]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/html-single/configuring_and_using_the_visual_studio_code_extension_for_mta/index#installing-vscode-extension_vsc-extension-guide
[rpc]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/html-single/configuring_and_using_the_visual_studio_code_extension_for_mta/index#installing-analyzer-rpc_vsc-extension-guide
[ide]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/html-single/configuring_and_using_the_visual_studio_code_extension_for_mta/index#configuring-lighstspeed-ide-settings_vsc-extension-guide
[profiles]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/html-single/configuring_and_using_the_visual_studio_code_extension_for_mta/index#configuring-profile-settings_vsc-extension-guide
[oidc]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/html-single/configuring_and_using_the_visual_studio_code_extension_for_mta/index#configure-oidc-authentication-ide-extension_vsc-extension-guide
[profile]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/html-single/configuring_and_using_the_visual_studio_code_extension_for_mta/index#analyzing-application-profiles_vsc-extension-guide
[zip]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/html-single/installing_the_migration_toolkit_for_applications/index#installing-cli-zip_installing-mta-cli
[containerless]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/html-single/using_the_migration_toolkit_for_applications_command-line_interface/index#running-the-containerless-mta-cli_analyzing-applications-mta-cli
[flags]: https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3/html-single/using_the_migration_toolkit_for_applications_command-line_interface/index#mta-cli-analyze-flags_analyzing-applications-mta-cli
