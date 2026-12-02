---
name: ocp-image-registry-and-mirroring
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: ocp
  skill-group: "OpenShift Platform"
description: >
  Use when changing the internal image registry or an in-cluster build: the
  imageregistry Config default route, the Stage 050 OCI export pusher, a
  BuildConfig, ImageStream or image pull Role in Stages 040 and 060, the Stage
  070 registry precondition, or a build or an image pull that fails.
---

# Image registry, image streams and builds

Repo decisions for the internal registry, image streams and BuildConfig builds.
Component records: `gitops/stages/050-model-evaluation/050-oci-export/README.md`,
`gitops/stages/060-agent-runtime-and-agentops/060-openshell-runtime/README.md` and
`gitops/stages/040-governed-models-as-a-service/040-showback-demo/metering/build/README.md`.
The build steps for people are in
`stages/060-agent-runtime-and-agentops/images/README.md`. In the table, `rt/` means
`gitops/stages/060-agent-runtime-and-agentops/060-openshell-runtime/`.

## When to use

- A change touches `image-registry-default-route.yaml`, the OCI export component, a
  `buildconfig.yaml`, an `imagestream.yaml` or an image pull Role.
- A build fails, a push to the internal registry is refused, or a sandbox or a Job
  cannot pull its image.
- A new in-cluster image build is proposed.

## Repo decisions

| Decision | Path in Git | Official section |
|---|---|---|
| The internal registry, its storage and its Managed state belong to the provisioned cluster. Git declares one field, `spec.defaultRoute`, as a partial Config with `Prune=false,Delete=false` | `gitops/stages/010-openshift-ai-platform-foundation/010-rhoai-platform/image-registry-default-route.yaml` | [Image Registry Operator][operator], [Exposing the registry][expose] |
| The route exists for Stage 050: its evaluation sidecar trusts only public roots, and the route serves the ingress certificate. In-cluster clients use the service address | same file (comment) | [Exposing the registry][expose] |
| Stage 050 pushes evaluation results with a dedicated pusher ServiceAccount bound to `system:image-builder`. A hook composes the registry Secret from its token. The ImageStream is not in Git: the first push creates it | `gitops/stages/050-model-evaluation/050-oci-export/oci-export.yaml` | [Accessing the registry][access] |
| Stage 070 refuses to deploy unless the registry is Managed, Available and on persistent storage | `stages/070-advanced-app-platform/deploy.sh` | [Setting up and configuring the registry][setup] |
| Stage 060 runtime images are binary Docker builds, started by hand by a task script, never by a trigger. The script builds the commit the runtime Application is Synced at | `rt/images/buildconfig.yaml`, `rt/hermes-images/buildconfig.yaml`, `stages/060-agent-runtime-and-agentops/images/build-opencode.sh`, `stages/060-agent-runtime-and-agentops/images/build-hermes.sh` | [Binary (local) source][binary], [Basic build operations][basic-ops] |
| The Stage 040 showback metering image is a Docker build from Git at a pinned commit. It starts at creation and from a Sync hook when its inputs change | `gitops/stages/040-governed-models-as-a-service/040-showback-demo/metering/build/buildconfig.yaml`, `gitops/stages/040-governed-models-as-a-service/040-showback-demo/metering/build/start-build-job.yaml` | [Build strategies][strategies] |
| Each BuildConfig sets its own `completionDeadlineSeconds`, or none; the reason is a comment in the file | the three `buildconfig.yaml` files | [Understanding BuildConfigs][buildconfigs] |
| A Stage 060 output tag is a handle, not a pin: the sandbox templates pin the digest that the build printed. The Stage 040 Deployment follows its tag through the `image.openshift.io/triggers` annotation | `stages/060-agent-runtime-and-agentops/sandboxes/opencode/template.json`, `stages/060-agent-runtime-and-agentops/sandboxes/hermes/template.json`, `gitops/stages/040-governed-models-as-a-service/040-showback-demo/metering/deployment.yaml` | [Managing build output][output], [Image streams with Kubernetes resources][is-k8s] |
| The Stage 060 ImageStreams carry `Delete=false,Prune=false`, so a sync never removes a built image | `rt/images/imagestream.yaml`, `rt/hermes-images/imagestream.yaml` | [Managing image streams][imagestreams] |
| A pull is granted per stream: `get` on `imagestreams/layers` with one `resourceNames` entry, bound to the sandbox ServiceAccount | `rt/images/image-pull-role.yaml`, `rt/hermes-images/image-pull-role.yaml` | [Accessing the registry][access] |
| Stage 070 application images are built by Tekton into the internal registry of their project, not by a BuildConfig | `gitops/stages/070-advanced-app-platform/070-pipelines/project-pipeline/imagestream.yaml` | [Managing image streams][imagestreams] |

## Procedure

1. On an operator-owned object, declare only the field the repo needs, with
   `Prune=false,Delete=false`.
2. For a Stage 060 runtime image: change the build context under
   `stages/060-agent-runtime-and-agentops/images/` and, for a new version, the output
   tag of the BuildConfig. Commit and publish. Then (OpenShift Safety Guard of root
   `AGENTS.md` first):

   ```bash
   ./stages/060-agent-runtime-and-agentops/deploy.sh --component 060-openshell-runtime
   stages/060-agent-runtime-and-agentops/images/build-opencode.sh   # or build-hermes.sh
   ```

   Put the printed digest into the sandbox template in a reviewed change.
3. For the showback metering image, change the pinned commit or the patches in Git.
   The Sync hook starts the build.
4. Validate with the stage that owns the object: `./stages/050-model-evaluation/validate.sh`
   or `./stages/060-agent-runtime-and-agentops/validate.sh`.

## Pitfalls

- A binary build has no source to rebuild from. A sync, or `oc start-build` without
  `--from-dir`, does not reproduce the image.
- A new Stage 060 build does not change a running sandbox. Only a template change that
  uses the new digest does.
- A `ConfigChange` trigger fires only when the BuildConfig is created. This is why the
  showback build has a hook.
- The pusher token of Stage 050 is long-lived. Rotation is in the OCI export README.
- Do not grant a privileged SCC to make a Docker build pass
  ([Securing builds by strategy][securing]).
- A Healthy Application does not prove that a later Job can pull its image: a node
  image cache hides an invalid tag until the node is replaced. See
  `docs/TROUBLESHOOTING.md#stage-070-jobs-cannot-pull-ose-cli-after-a-restart`.
- A Red Hat registry outage stalls project provisioning:
  `docs/TROUBLESHOOTING.md#red-hat-registry-outage-starves-scaffolded-project-provisioning`.
- A build refused in Stage 070:
  `docs/TROUBLESHOOTING.md#stage-070-internal-registry-build-refuses`.

## Official documentation

| Topic | Section |
|---|---|
| Registry | [Image Registry Operator][operator], [Setting up and configuring the registry][setup], [Accessing the registry][access], [Exposing the registry][expose] |
| Image streams | [Managing image streams][imagestreams], [Image streams with Kubernetes resources][is-k8s] |
| Builds | [Understanding BuildConfigs][buildconfigs], [Binary (local) source][binary], [Build strategies][strategies], [Managing build output][output], [Basic build operations][basic-ops], [Securing builds by strategy][securing] |

## Related skills

- `ocp-pipelines-cicd`: Tekton image builds and the Stage 070 project pipeline.
- `rhoai-evaluation`: the evaluation jobs that push to the OCI export.
- `ocp-authentication-identity-providers`: Role, ServiceAccount and SCC grant rules.
- `rhoai-model-deployment`: model images and how they are pulled.

[operator]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/registry/index#configuring-registry-operator
[setup]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/registry/index#setting-up-and-configuring-the-registry
[access]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/registry/index#accessing-the-registry
[expose]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/registry/index#securing-exposing-registry
[imagestreams]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/images/index#managing-image-streams
[is-k8s]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/images/index#using-imagestreams-with-kube-resources
[buildconfigs]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/builds_using_buildconfig/index#understanding-buildconfigs
[binary]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/builds_using_buildconfig/index#builds-binary-source_creating-build-inputs
[strategies]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/builds_using_buildconfig/index#build-strategies
[output]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/builds_using_buildconfig/index#managing-build-output
[basic-ops]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/builds_using_buildconfig/index#basic-build-operations
[securing]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/builds_using_buildconfig/index#securing-builds-by-strategy
