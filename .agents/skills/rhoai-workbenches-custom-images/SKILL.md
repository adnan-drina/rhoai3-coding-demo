---
name: rhoai-workbenches-custom-images
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: rhoai
  docs-version: "3.5"
  skill-group: "RHOAI Platform"
description: >
  Use when someone proposes a custom OpenShift AI workbench image or a
  Git-managed workbench for this demo: building one (USER 1001), registering an
  ImageStream in redhat-ods-applications, a Notebook CR, importing an image in
  the dashboard (Settings, Workbench images), showing or hiding pre-installed
  images, disableBYONImageStream, or making the image work behind Gateway API
  path routing (NB_PREFIX, /api culling endpoints, NGINX, "no route matched").
  Not deployed in this demo. Do NOT use for project workbench lifecycle (use
  rhoai-project-workflows), Dev Spaces images (use manage-devspaces) or MaaS
  Gateway work (use rhoai-maas-governance).
---

# RHOAI Workbenches and Custom Images

Thin skill: repo decisions and pitfalls here, product behavior in the linked
OpenShift AI 3.5 sections.

**Not deployed in this demo.** Git holds no `ImageStream` for workbenches, no
`Notebook` CR and no `disableBYONImageStream` setting; no image has been
imported. The Workbenches component is `Managed`
(`gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/datasciencecluster.yaml`)
and users create project workbenches from the pre-installed images.

## When to use

- A notebook workflow needs packages that many workbenches share.
- Someone wants a workbench declared in Git instead of created in the dashboard.
- A one-off trial import, or a custom workbench that starts but whose page,
  assets or API calls fail in the browser.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| Pre-installed images only; developer tooling lives in Dev Spaces images (Stage 070) | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/datasciencecluster.yaml`, `stages/070-advanced-app-platform/README.md` | [Default workbench images][defaults] |
| `disableBYONImageStream` not set in `odh-dashboard-config`, so the Workbench images menu keeps its documented default (visible) | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/odhdashboardconfig.yaml` | [Enable custom images][enable] |
| No workbench objects in Git; users create workbenches in projects such as `demo-sandbox` | `gitops/stages/010-openshift-ai-platform-foundation/010-access/README.md` | [Custom workbench from a CRD][crd] |
| A lasting image belongs in Git as an ImageStream; a dashboard import is live state Argo CD does not track, for trials only | (none yet) | [Import a custom workbench image][import] |
| An image's "Hardware profile identifier" names a Stage 020 profile; never use the import row's Create profile action, profiles live in Git | `gitops/stages/020-gpu-infrastructure-private-ai/020-gpu-quotas/hardware-profiles/` | [Import a custom workbench image][import] |
| Workbench routing is product-owned; the repo adds no Route, HTTPRoute or proxy for workbenches | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/README.md` (generated objects are not in Git) | [Path-based routing][paths] |
| The platform gateway class `data-science-gateway-class` is reused by Stage 040 only for the MaaS Gateway | `gitops/stages/040-governed-models-as-a-service/040-gateway-governance/README.md` | [Gateway API migration][gw-intro] |
| Acceptance rule: a custom image serves under `NB_PREFIX` and answers `/{NB_PREFIX}/api`, `/api/kernels` and `/api/terminals` (culling); prefer the framework's base-path setting over NGINX | (review rule; no image in Git) | [Migrate][gw-migrate], [Migrate with NGINX][gw-nginx] |

## If you add a custom image

1. Build it as the docs describe ([from a default image][from-default] or
   [from your own image][from-own]); confirm it is reachable from the cluster
   and its owner supports it (Red Hat supports the import, not the contents).
2. Optional trial: import it in the dashboard ([Import][import]) and record the
   image reference and date in `docs/OPERATIONS.md`. If it stays, move it to
   Git (step 3) and delete the dashboard import so there is one owner.
3. Register it in Git as an `image.openshift.io/v1` ImageStream in
   `redhat-ods-applications` with label `opendatahub.io/notebook-image: 'true'`
   ([ImageStream CRD][is-crd]). Put it in its own component folder with an
   Argo CD Application and README (see `project-demo-stage-authoring`,
   `review-gitops-change`); do not add it to `010-rhoai-platform`, which owns
   only the platform singletons.
4. Make the image pass the acceptance rule: set its base path from `NB_PREFIX`
   ([Migrate][gw-migrate]); add the NGINX layer only when the framework cannot
   ([Migrate with NGINX][gw-nginx]). Test in a throwaway `demo-sandbox`
   workbench (port 8888 is an assumption; use the port the image serves).
5. A Git-managed workbench is a `Notebook` CR in its project
   ([Notebook CRD][nb-crd]; the 3.5 example uses `kubeflow.org/v1`). Read the
   served schema first: `oc explain notebook.spec`. Give it a hardware profile
   whose LocalQueue exists in that project (`rhoai-hardware-profiles`).
6. Validate after the OpenShift safety guard in `AGENTS.md`:

   ```bash
   oc get imagestream -n redhat-ods-applications -l opendatahub.io/notebook-image=true
   oc get notebooks.kubeflow.org -A
   oc exec -n demo-sandbox <workbench-pod> -- sh -c 'curl -s -o /dev/null -w "%{http_code}\n" "http://localhost:8888${NB_PREFIX}/api"'
   ```

## Pitfalls

- An image not built for a random UID with GID 0 fails at start; follow the
  `USER 1001` guidance in [from your own image][from-own].
- An image that ignores `NB_PREFIX` starts but loads blank or 404s: absolute
  asset URLs and redirects that drop the prefix are the usual cause.
- "No route matched" is a Gateway Controller log entry, not an application
  error; the docs do not name the controller namespace, so find it with
  `oc get pods -A | grep -i gateway` before reading logs.
- Hiding a pre-installed image is a dashboard toggle ([Hide and show images][hide]);
  3.5 stores it as the `opendatahub.io/notebook-image-hidden` annotation on the
  operator-owned ImageStream (Working on projects, "Administrator control over
  image visibility", beside [Default images][defaults]). Record a hide in
  `docs/OPERATIONS.md`; do not declare operator-owned ImageStreams in Git.
- Do not copy dashboard-generated annotations (timestamps, last activity) into Git.
- Keep private registry credentials out of Git and docs (`.env` only).

## Official documentation (OpenShift AI 3.5)

| Topic | Section |
|---|---|
| Build | [From a default image][from-default], [From your own image][from-own] |
| Import | [Import (administrator)][import], [Import (custom images chapter)][import-ci] |
| Enable and show | [Enable custom images][enable], [Hide and show images][hide], [Default images][defaults] |
| CRD path | [Custom workbench from a CRD][crd], [ImageStream CRD][is-crd], [Notebook CRD][nb-crd] |
| Gateway API routing | [Overview][gw-intro], [Path-based routing][paths], [Migrate][gw-migrate], [Migrate with NGINX][gw-nginx] |

## Related skills

`rhoai-project-workflows`, `rhoai-hardware-profiles`,
`rhoai-nvidia-gpu-accelerators`, `rhoai-dashboard-customization`,
`rhoai-data-science-ide-workflows`, `ocp-ingress-gateway-routes`, `manage-devspaces`.

[from-default]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#creating-a-custom-image-from-default-image_custom-images
[from-own]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#creating-a-custom-image-from-your-own-image_custom-images
[enable]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#enabling-custom-images_custom-images
[hide]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#hiding-and-showing-preinstalled-workbench-images_custom-images
[defaults]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/working_on_projects/index#default-workbench-images_projects
[crd]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/creating_a_workbench/index#api-workbench-overview_api-workbench
[is-crd]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/creating_a_workbench/index#api-custom-image-creating_api-workbench
[nb-crd]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/creating_a_workbench/index#api-workbench-creating_api-workbench
[import]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#importing-a-custom-workbench-image_resource-mgmt
[import-ci]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_openshift_ai/index#importing-a-custom-workbench-image_custom-images
[gw-intro]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#introducing-kubernetes-gateway-api_resource-mgmt
[paths]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#understanding-path-based-routing_resource-mgmt
[gw-migrate]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#migrating-to-kubernetes-gateway-api_resource-mgmt
[gw-nginx]: https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html-single/managing_resources/index#migrating-to-kubernetes-gateway-api-with-nginx_resource-mgmt
