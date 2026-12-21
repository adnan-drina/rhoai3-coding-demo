---
name: ocp-web-console
metadata:
  author: rhoai3-coding-demo
  version: 4.0.0
  product: ocp
  skill-group: "OpenShift Platform"
description: >
  Use when changing the OpenShift web console: the plugin list on the Console
  resource in Stage 010 console-observability, a ConsolePlugin that an operator
  or a stage installs, the ConsoleLink menu entries of Stage 070, a console
  dashboard ConfigMap, or a plugin or menu link that is missing.
---

# OCP web console

Repo decisions for console plugins, menu links and console dashboards. The component
record is
`gitops/stages/010-openshift-ai-platform-foundation/010-console-observability/README.md`.
The monitoring `UIPlugin` in the same component belongs to `ocp-observability`.

## When to use

- A stage installs an operator that ships a `ConsolePlugin`, or removes one.
- A change touches `console-plugins.yaml`, a `consolelink.yaml`, or a ConfigMap with the
  label `console.openshift.io/dashboard`.
- A console plugin, a menu link or a console dashboard is missing.

## Repo decisions

| Decision | Path in Git | Official section |
|---|---|---|
| Git declares the complete `spec.plugins` list of `Console/cluster`. The file is the list. The official procedure appends one name by patch; the repo owns the whole field, because the list is atomic and any writer replaces it | `gitops/stages/010-openshift-ai-platform-foundation/010-console-observability/console-plugins.yaml` | [Dynamic plugins][plugins] |
| The `Console` resource carries the sync options annotation with server-side apply and no prune or delete: Git owns only this field of the cluster singleton, and never deletes it | same file | none: the reason is the comment in the file |
| The component is deployed and validated by one mode of the Stage 010 scripts, not with the stage | `gitops/applications/010-console-observability.yaml` (`demo.rhoai.io/deploy-script`) | none: repo flow |
| Every listed plugin is shipped by an operator, so a plugin needs only a list entry. The repo deploys no `ConsolePlugin`, Deployment or Service of its own and adds no community plugin outside a supported operator (GPU metrics use the DCGM console dashboard instead) | `gitops/stages/010-openshift-ai-platform-foundation/010-console-observability/console-plugins.yaml` | [Dynamic plugins][plugins] |
| Application menu links hold a placeholder `href` in Git. A hook writes the live URL, and the Application ignores `/spec/href` and `/spec/applicationMenu/imageURL` | `git grep -l -E "^kind: ConsoleLink$" -- gitops` | [Customizing the web console][customize] |
| The GPU dashboard is a console dashboard ConfigMap in `openshift-config-managed`, with the dashboard JSON kept in Git | `gitops/stages/020-gpu-infrastructure-private-ai/020-nvidia-gpu-operator/console-dashboard/` | none: NVIDIA's OpenShift procedure, see the component README |

## Procedure

1. Add or remove a plugin name in `console-plugins.yaml`. A listed plugin whose
   `ConsolePlugin` is not installed yet is skipped by the console, so the name can be
   added before the operator.
2. For a new menu link, copy an existing `consolelink.yaml`, keep the placeholder
   `href`, and add the two ignored fields to the Application.
3. Run `scripts/validate-stage-flow.sh`, then deploy and validate (OpenShift Safety
   Guard of root `AGENTS.md` first):

   ```bash
   ./stages/010-openshift-ai-platform-foundation/deploy.sh --component 010-console-observability
   ./stages/010-openshift-ai-platform-foundation/validate.sh --component 010-console-observability
   ```

   The validation compares three lists: declared in Git, installed as `ConsolePlugin`,
   enabled on the `Console` resource.

## Pitfalls

- Never `oc patch` `spec.plugins`. Self-heal reverts the patch, and a writer that
  replaces the list drops entries. See
  `docs/TROUBLESHOOTING.md#console-plugins-disappear-from-the-web-console`.
- The validation fails when an installed `ConsolePlugin` is missing from Git. A new
  operator that ships a plugin therefore needs a change to the list in the same work.
- The live `href` of a menu link differs from Git on purpose. Do not write the cluster
  URL into Git.
- Removing `console-plugins.yaml` or its Application leaves the live list as it is.

## Official documentation

| Topic | Section |
|---|---|
| Plugins | [Dynamic plugins][plugins] |
| Menu links | [Customizing the web console][customize] |

## Related skills

- `ocp-observability`: the monitoring `UIPlugin`, Perses dashboards and metrics.
- `rhoai-nvidia-gpu-accelerators`: the GPU operator component that holds the GPU
  dashboard.
- `rhdh-configure`, `mta-install`: the products behind two of the menu links.

[plugins]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/extend-develop_dynamic_plugins_con
[customize]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/extend-customize_the_web_console_con
