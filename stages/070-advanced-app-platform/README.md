# Stage 070: Advanced Application Platform

> **Release status, 2026-10-14:** The fresh private-project → pipeline → deployment → reopened workspace journey passed, along with both-persona SSO, TechDocs, native MTA controller startup, TAS validation-artifact signing and isolated GitLab database/repository restoration. Full qualification remains partial: models are stopped; AI workflows, signed-image promotion, full service recovery and the portal CD view are unqualified. Optional Solution Server remains disabled for its vendor dependency defect. See [current qualification](../../BACKLOG.md#stage-070-live-qualification).

**Correction package:** deployment refuses stage source that is not on the tracked branch and waits for its complete native operation. Credential writers avoid storing payloads in apply annotations; downstream identity jobs use platform-realm service accounts, with temporary GitLab bootstrap authority removed at the end of the operation. Namespace ingress policies preserve router, monitoring and required Sonar traffic. The reviewed corrections are published and deployed, including the official MTA 8.3.1 patch. All seven approved credential rotations and the 43 security checks pass. The operator uses Sonar’s existing HTTPS Route while scanners retain the internal service address. The current database storage class, application identities and permissions are preserved. A repeated full native reconciliation preserved the replacements. The exact broker logout callback now passes positive and negative checks. Native OAuth renewal followed by normal workspace stop/start restores private Git access while preserving its identity, storage and clean source; uninterrupted Git credential hot refresh remains unqualified.

## Why This Matters

Private models help protect source code, but developers also need a reliable route from an approved project to a tested application. This stage connects self-service, private source control, managed workspaces, modernization and delivery. Platform teams own the shared services and credentials; developers work in their own repositories and project namespaces.

[Red Hat Developer Hub](https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10) provides the software catalog and templates. [OpenShift Dev Spaces](https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.31) provides the workspace. OpenShift Pipelines and Argo CD carry an approved change through quality checks into a deployment reconciled from Git.

## Architecture

```text
Existing platform: OpenShift · Keycloak · NooBaa · MaaS · internal registry
                                    |
Stage 070: Developer Hub -> private GitLab project -> Dev Spaces workspace
                                    |
                          per-project Tekton pipeline
                                    |
                  compile/test -> SonarQube gate -> image digest
                                    |
                       platform-owned GitLab delivery repo
                                    |
                         Argo CD -> application namespace

MTA Hub + native Agents (Gateway → MaaS)
        + Developer Lightspeed proxy (separate; Solution Server deferred)
                         -> governed MaaS access
TAS: persistent signing services; signed delivery remains to be qualified
```

- New in this stage: GitLab CE, developer workspaces, the portal, delivery tooling, SonarQube and MTA with its AI components.
- Reused: the existing Keycloak service, NooBaa, MaaS and internal image registry. Stage 060 remains the owner of the installed Agent Sandbox controller.
- Source, delivery configuration and shared platform configuration have separate permissions. GitLab runs without a second container registry or GitLab runners; Tekton is the build engine.

## Demo

Open Developer Hub from the application menu of the OpenShift console and sign in as `ai-developer`. Sign-in goes through the Keycloak `platform` realm, so the account is the one used for OpenShift.

In the catalog, open the **Coolstore Inventory Service** component. Its page brings the state of the project into one place: Topology and Kubernetes views of the workload, the Tekton pipeline runs on the CI tab, the Argo CD deployment on the CD tab and the platform documentation on the Docs tab. The catalog also lists the service's API, the `coolstore` system and the private code model that MaaS serves.

**Self-service** offers two templates: **New Quarkus app**, used in Stage 120, and **Migrate with MTA**, used in Stage 140. Each creates a private GitLab repository and asks the platform to enroll it; enrollment gives the project its namespace, pipeline and Argo CD application. The application launcher in the header links to SonarQube, Dev Spaces and GitLab.

Notice what a developer cannot do: register or delete catalog entities, or add a template. Entities and templates come only from the reviewed platform catalog. For general navigation of the portal, see [Navigate Red Hat Developer Hub on your first day](https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html-single/navigate_red_hat_developer_hub_on_your_first_day/index#overview-of-the-onboarding-workflow_purpose-and-structure-of-rhdh).

## What This Stage Adds

- **Shared platform sign-in.** OpenShift AI, Dev Spaces and Argo CD retain their native OpenShift login. Developer Hub, GitLab, MTA and TAS retain their application identities in the `platform` realm, which delegates directly to the existing base `sso` realm. SonarQube uses its supported SAML integration directly with that base realm. The retained application realm preserves existing subjects, memberships and roles; it does not introduce another SSO deployment or password store.
- **Private GitLab workflows.** Templates create private repositories and request platform enrollment of their immutable first commit. Project-bound webhooks trigger only that project's main-branch builds.
- **Managed development.** Dev Spaces 3.31 uses one persistent volume per workspace, authenticated GitLab access, explicit source allowlists and retained migration worker identities. The MTA image contains verified 8.3 tools and editor extensions.
- **Developer Hub 1.10.8.** Catalog, templates and TechDocs come from one pinned GitLab platform revision. Kubernetes, Topology, Tekton and Argo integrations make the project's delivery visible in the portal.
- **GitOps delivery.** Pipelines 1.24 checks out an exact commit, builds/tests, enforces the SonarQube gate and pushes to the internal registry. Promotion writes the image digest into a platform-owned delivery repository and waits for Argo and the deployment to agree.
- **Modernization with AI.** MTA 8.3.4 configures native Hub Agents through a Gateway and owner-bound MaaS subscription. The Developer Lightspeed proxy is separate; optional Solution Server is disabled pending its vendor dependency correction, with its database retained. OpenShift VPA sizes only the agentic controller memory without editing its operator-owned Deployment. Startup and inference are separate checks; [current qualification](../../BACKLOG.md#stage-070-live-qualification) records the controller startup recovery, deferred Solution Server defect and completed developer workflow. Models remain stopped until the operator authorizes validation.
- **Persistent shared services.** GitLab CE 19.4.2 and SonarQube Community Build 26.9 use dedicated PostgreSQL services. TAS 1.5.0 retains signing roots and service data. GitLab object storage uses six scoped NooBaa claims.

The reference [OpenShift Developer Days project](https://github.com/rhpds/ocp-dev-days-rdshw-gitops) informs the integration patterns. Product versions, credential boundaries and deployment checks are reviewed independently. Chart-based services are rendered during authoring into ordinary checked-in resources; deployment uses Kustomize, with no Helm runtime.

### Components

Each component is its own Argo CD Application with its own folder and README. `deploy.sh` deploys them one at a time in this order: sync waves order hooks only inside one Application, and later components' hooks need the earlier ones.

| Order | Application | What it owns |
|---|---|---|
| 1 | [`070-namespaces`](../../gitops/stages/070-advanced-app-platform/070-namespaces/README.md) | Every Stage 070 namespace (`Prune=false`) |
| 2 | [`070-identity`](../../gitops/stages/070-advanced-app-platform/070-identity/README.md) | Platform Keycloak clients and scoped provisioner identities |
| 3 | [`070-devspaces`](../../gitops/stages/070-advanced-app-platform/070-devspaces/README.md) | Dev Spaces, persona workspaces, workspace model access |
| 4 | [`070-pipelines`](../../gitops/stages/070-advanced-app-platform/070-pipelines/README.md) | Pipelines, Trusted Artifact Signer, build namespace, project enrollment |
| 5 | [`070-sonarqube`](../../gitops/stages/070-advanced-app-platform/070-sonarqube/README.md) | SonarQube and its database |
| 6 | [`070-mta`](../../gitops/stages/070-advanced-app-platform/070-mta/README.md) | MTA with Hub Agents and the Developer Lightspeed proxy |
| 7 | [`070-gitlab`](../../gitops/stages/070-advanced-app-platform/070-gitlab/README.md) | GitLab and the integration hub that wires it into the other components |
| 8 | [`070-rhdh`](../../gitops/stages/070-advanced-app-platform/070-rhdh/README.md) | Developer Hub, its generated catalog and templates |

Application migration needs every component, including the full MTA stack.

## What To Notice And Why It Matters

A developer portal is different from a place where developers can change the platform. Show the **Coolstore Inventory Service** page, where one view holds the workload, its pipeline runs, its deployment and its documentation. Then show what `ai-developer` cannot do: register or delete a catalog entity, or add a template. Self-service stays inside what the platform team reviewed.

A webhook can request a build of its own project; it cannot provision one. A template files an enrollment request, and the project's namespace, pipeline and Argo CD application come from reviewed platform code. Promotion writes an image digest into a platform-owned delivery repository only after the SonarQube gate passes, so what runs is what passed the gate.

Developer coding happens in Dev Spaces workspaces, not in OpenShift AI workbenches. Workbenches are for notebook and data work (Stage 010). A workspace carries what a developer needs for delivery: governed model access through Models-as-a-Service, authenticated access to the private GitLab and the route into the project pipeline.

A configured signing service is not signed delivery. Trusted Artifact Signer runs and has signed and verified a validation artifact, but the ordinary pipeline does not sign images yet. Say so when you show it.

## How Red Hat And Open Source Make It Work

Red Hat Developer Hub is the entry point. Its catalog and templates come from one reviewed platform repository in the private GitLab. A template creates a repository and requests enrollment; a platform coordinator answers with a namespace, a Tekton pipeline and an Argo CD application. OpenShift Dev Spaces opens that repository in a workspace that reaches models only through Models-as-a-Service.

OpenShift Pipelines builds and tests an exact commit, SonarQube gates it, and OpenShift GitOps deploys the digest that promotion records. Migration Toolkit for Applications adds analysis and AI-assisted fixes; its Hub Agents and its Developer Lightspeed proxy call the same governed models. The existing Red Hat build of Keycloak brokers sign-in for the applications that keep their own identities.

Support status differs by part. In MTA 8.3 the Developer Lightspeed proxy and the optional Solution Server are Technology Preview and the native Hub Agents are Developer Preview; the Solution Server stays disabled. GitLab CE and SonarQube Community Build are upstream components outside Red Hat product support. Image signing with Trusted Artifact Signer is not yet part of the ordinary pipeline.

## Trust Boundaries

Only the trusted base-identity bootstrap holds the existing master administration credential. Application configuration jobs use separate service identities restricted to the retained `platform` realm; MTA still needs realm-wide role/user administration there for its existing setup. This is narrower than master administration, not per-client or per-user isolation. Temporary GitLab integration bindings exist during a native full sync and are deleted by its success/failure cleanup hook. A control-plane interruption can still require operator cleanup.

Ingress policies cover the five shared service namespaces and newly provisioned project namespaces. Same-namespace, OpenShift router and monitoring traffic is allowed; Sonar additionally accepts scanner traffic from approved workspace/build/project namespaces on port 9000. Egress is unchanged. These rules do not establish complete tenant isolation.

GitLab publisher, enrollment, catalog, clone and delivery identities have separate credentials. A webhook can request a build, not provision a project. Project delivery uses a restricted AppProject with no cluster or RBAC kinds. Platform-pinned project setup uses a separate AppProject; the enrollment coordinator can create namespaces and constrained Applications. Only the image-build Task receives the build SCC and registry push permission; the operator’s blanket pipeline-SA RBAC is disabled. Runtime workloads receive no API token. Migration workers retain their existing restricted identities and run-control contract; no existing migration run is reset or upgraded by this release.

The ordinary delivery contract requires a passing quality gate and an exact internal image digest. A configured TAS service is not proof of signed delivery. A validation artifact was signed and attested through TAS and verified against its configured identity, issuer, digest and predicate type. Wrong identity/issuer and tampered content were refused. This does not qualify container-image signing in the ordinary pipeline or a blocking signed-promotion policy; those remain separate. GitLab CE and SonarQube Community Build are upstream components, separate from Red Hat product support.

## Red Hat Products Used

| Product | Role |
|---|---|
| Red Hat Developer Hub | Catalog, TechDocs and project templates |
| Red Hat OpenShift Dev Spaces | Managed IDE and workspace lifecycle |
| Red Hat OpenShift Pipelines | Builds, tests and quality-gated delivery |
| Red Hat Trusted Artifact Signer | Signing services and trust-root lifecycle |
| Migration Toolkit for Applications | Analysis, Developer Lightspeed and migration services |
| Red Hat build of Keycloak | Reused platform identity broker |
| OpenShift / OpenShift Data Foundation | GitOps, registry, storage, RBAC and NooBaa |

## Open Source Projects To Know

GitLab CE hosts the private source repositories and the platform-owned delivery repositories. SonarQube Community Build is the quality gate of every project pipeline. Both have their own version and support boundaries, separate from Red Hat product support.

The Red Hat products of this stage build on upstream projects whose resource kinds appear in the manifests: Backstage (Developer Hub), Eclipse Che (Dev Spaces), Tekton (OpenShift Pipelines), Argo CD (OpenShift GitOps), Konveyor (Migration Toolkit for Applications) and Sigstore (Trusted Artifact Signer).

## Deploy And Validate

Review the complete published and pending release diff before publishing and deploying. Keep the models stopped during platform installation.

```bash
./stages/070-advanced-app-platform/validate.sh --static
./stages/070-advanced-app-platform/deploy.sh
./stages/070-advanced-app-platform/validate.sh
```

Static checks need `oc` (for `oc kustomize`), `jq`, `ruby` and Git. Live deployment uses the repository's cluster guard. [Operations](../../docs/OPERATIONS.md#stage-070-gitlab-release) contains deployment order, credentials, lifecycle and acceptance. [Troubleshooting](../../docs/TROUBLESHOOTING.md#stage-070-gitlab-project-enrollment-is-pending) covers refusal and recovery.

Stage actions are task scripts, each described in its folder's README: [`demo-reset/`](demo-reset/README.md) (reset Coolstore to its baseline, remove a template-created project), [`credentials/`](credentials/README.md) (rotate one integration credential), [`workspace-image/`](workspace-image/README.md) and [`tools-image/`](tools-image/README.md) (build the shared images).

Source: [Stage 070 component folders](../../gitops/stages/070-advanced-app-platform/) and [Applications](../../gitops/applications/) (`070-*.yaml`). The root platform Application retains its GitHub bootstrap source; project tooling, owned goldens, catalog and delivery use GitLab. A full platform-root cutover is a separate reviewed step.

## References

- [Dev Spaces 3.31 administration](https://docs.redhat.com/en/documentation/red_hat_openshift_dev_spaces/3.31)
- [RHDH 1.10 Tekton configuration](https://docs.redhat.com/en/documentation/red_hat_developer_hub/1.10/html/configuring_dynamic_plugins/enable-the-tekton-plugin_configuring-dynamic-plugins)
- [Pipelines 1.24 security](https://docs.redhat.com/en/documentation/red_hat_openshift_pipelines/1.24/html-single/securing_openshift_pipelines/index)
- [MTA 8.3 documentation](https://docs.redhat.com/en/documentation/migration_toolkit_for_applications/8.3)
- [GitLab OpenShift deployment guidance](https://docs.gitlab.com/charts/installation/cloud/openshift/)
- [Keycloak identity brokering](https://docs.redhat.com/en/documentation/red_hat_build_of_keycloak/26.4/html/server_administration_guide/identity_broker)
- [SonarQube Community Build: Keycloak SAML](https://docs.sonarsource.com/sonarqube-community-build/instance-administration/authentication/saml/how-to-set-up-keycloak)

## Next Stage

[Stage 110: AI-Assisted Development](../110-ai-assisted-development/README.md) starts the developer workflow in the governed workspace and delivers through this stage's pipeline.
