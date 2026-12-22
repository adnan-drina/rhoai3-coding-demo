# Platform Baseline

This file states where the demo's product targets live and how they change. It does not list versions.

## Product versions

Each product has one documentation version, tied to the Git pin that selects it (Subscription channel
or the operator policy minimum). Both live in
[`.agents/references/red-hat-doc-map.yaml`](../.agents/references/red-hat-doc-map.yaml). Print them with:

```bash
python3 .agents/tools/check-doc-links.py --versions
```

`.agents/tools/check-doc-links.py` fails when a pin and the map disagree, and when a skill or a
component README links to another documentation version. Upgrade a product by changing its pin, its
`docs_version` and its skills in one change, working from
`check-doc-links.py --upgrade <family>` (pin, links, reviewed routes and version-specific statements). Products with no Git pin (for example
OpenShift Lightspeed, which the environment provisioner installs) carry the reason in the map. OpenShift itself is
installed outside Git; the map ties its documentation version to the Node Feature Discovery operator policy in
`scripts/lib.sh`, because NFD ships one minor per OpenShift minor.

The live cluster inventory and the fresh-environment contract are in
[OPERATIONS](OPERATIONS.md#fresh-environment-baseline-2026-10-05).

## Version match rule

Use the official Red Hat documentation version that the map gives for the product, never `latest` or another
version. The exception is a product Red Hat publishes only unversioned (the map records it, for example
`1-latest`). Record any other exception in the skill or document that needs it.

## Lifecycle policy

- Operators follow the Subscription channel set in Git, with `Automatic` approval and no `startingCSV`. One exception
  while it lasts: MTA is held at `mta-operator.v8.3.4` (Manual approval, `startingCSV`, an allowlist hook; `BACKLOG.md`
  "MTA held at 8.3.4"). The operator policy check (`check_operator_policy` in `scripts/lib.sh`) holds the minimum installed versions.
- ODF follows the OpenShift minor version (`stable-5.0` on OpenShift 5.0), as the ODF update guidance requires.
- The baseline pins product documentation and operator lifecycle policy only. It does not pin generated operand
  images, copied CSV content or operator-created Deployments. If an operand is incompatible with the installed
  operator or CRD, change the Subscription policy or a documented CR field, not the generated fields.

## ODF demo storage intent

The demo starts with the minimum ODF footprint needed by RHOAI:

- Standalone Multicloud Object Gateway (MCG/NooBaa) for S3-compatible object storage used by model artifacts,
  AI Pipelines, MLflow, evaluation evidence and other RHOAI object-store integrations.
- `ObjectBucketClaim` resources for project-scoped buckets and their generated ConfigMaps and Secrets.
- A full ODF StorageCluster (Ceph block and file) only as an explicit decision, when the demo needs ODF RWO/RWX
  PVCs beyond the cluster's own storage classes.

## Source hierarchy

1. Official Red Hat product documentation at the map's version.
2. Official Red Hat articles, blogs and product messaging, for narrative and examples.
3. The maintainer's local Red Hat research notes (outside this repository), read-only research input.
4. The repo's implementation, scripts and READMEs.
5. Live schema checks such as `oc explain` and `oc get crd`.

Official documentation is the source of truth for supported configuration. Do not invent CR fields, API
versions, annotations or operator settings.

## Skill metadata policy

Product skills carry `metadata.product`; the version lives only in the map and in each link. They link to versioned
official sections instead of copying them. Author them with `project-red-hat-doc-skill-authoring`.
