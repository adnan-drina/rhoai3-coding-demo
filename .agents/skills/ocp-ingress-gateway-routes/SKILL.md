---
name: ocp-ingress-gateway-routes
metadata:
  author: rhoai3-coding-demo
  version: 3.0.0
  product: ocp
  skill-group: "OpenShift Platform"
description: >
  Use when changing external access: the Stage 040 Gateway
  maas-default-gateway (listeners, TLS Secret, load balancer timeout, internal
  Service, AdminNetworkPolicy), a Route manifest, the default IngressController
  certificate or timeout, or when the MaaS endpoint is unreachable or cuts
  streams.
---

# OpenShift ingress, Routes and Gateway API

Repo decisions for the MaaS gateway and for Routes. The component record is
`gitops/stages/040-governed-models-as-a-service/040-gateway-governance/README.md`.
In the table, `gateway/` means
`gitops/stages/040-governed-models-as-a-service/040-gateway-governance/gateway/`.

## When to use

- A change touches the `gateway/` folder or a `kind: Route` manifest.
- The MaaS endpoint is unreachable, answers on the wrong host, or cuts long streams.
- The default ingress certificate or the ingress load balancer changes.
- A new model namespace, port or external provider must be reachable from the gateway.

## Repo decisions

| Decision | Path in Git | Official section |
|---|---|---|
| One Gateway API `Gateway`, `maas-default-gateway` in `openshift-ingress`, on the GatewayClass that OpenShift AI creates. The MaaS and KServe controllers generate the HTTPRoutes; none is in Git | `gateway/gateway.yaml` | [Configuring Gateway API][gw], [Enabling Gateway API][gw-enable] |
| One listener for the API and further listeners for model hostnames; the reason for a separate model listener is a comment in the file. Each listener admits routes only from the namespaces it lists, and only when they carry the label `maas-gateway-access` | `gateway/gateway.yaml` (`spec.listeners`) | [Gateway listeners][gw-listeners] |
| Listener hostnames are placeholders in Git. The stage deploy reads the default ingress domain and passes a Kustomize patch to the Application, so Git stays cluster-neutral | `stages/040-governed-models-as-a-service/deploy.sh` | [Gateway listeners][gw-listeners] |
| Listeners terminate TLS with the cluster's cert-manager wildcard Secret, in the Gateway's own namespace (no ReferenceGrant). The deploy refuses unless IngressController `default` uses the same Secret | `gateway/gateway.yaml`, `stages/040-governed-models-as-a-service/deploy.sh` | [Edge TLS for HTTPRoutes][gw-edge], [Replacing the default ingress certificate][ingress-cert] |
| The gateway load balancer gets a longer idle timeout through `spec.infrastructure.annotations`. The official section documents the field; the AWS annotation is the repo's choice | `gateway/gateway.yaml` | [Gateway address assignment][gw-address] |
| Service `maas-gateway-internal` has a fixed ClusterIP, so in-cluster clients map the public hostname to it and keep SNI and host matching. Its consumers copy the address | `gateway/service-maas-gateway-internal.yaml` | none: repo measurement, recorded in the manifest |
| Gateway proxy resources come from the ConfigMap named by `spec.infrastructure.parametersRef` | `gateway/configmap-maas-gateway-resources.yaml` | none: the ingress book does not describe `parametersRef` |
| The gateway pod boundary is an AdminNetworkPolicy, because NetworkPolicies cannot narrow the Ingress Operator's allow-all policy. A second NetworkPolicy lets only this gateway reach payload processing | `gateway/adminnetworkpolicy-maas-gateway.yaml`, `gateway/networkpolicy-payload-processing-maas-gateway.yaml` | [Admin network policy][anp] |
| Routes are edge-terminated with redirect and the default router certificate. One exception: the OpenShell gateway Route is passthrough, so TLS stays end to end | `git grep -l -E "^kind: Route$" -- gitops`; `gitops/stages/060-agent-runtime-and-agentops/060-openshell-runtime/access/route.yaml` | [Edge route][route-edge] |
| A Route that carries long streams sets the annotation `haproxy.router.openshift.io/timeout`; the reason is a comment in each file | `git grep -n haproxy.router.openshift.io/timeout -- gitops` | [Route timeouts][route-timeout] |
| The idle timeout of the default router's load balancer is a cluster-local step for people, not GitOps | `docs/OPERATIONS.md` ("Bootstrap") | [Classic Load Balancer timeouts on AWS][elb] |

## Procedure

1. Change the Gateway, Service or policy in Git. Hostnames come from the deploy script,
   never from an edited manifest.
2. For a new listener, add it in `gateway/gateway.yaml` with a placeholder hostname and
   check that the patch built in the stage `deploy.sh` covers it.
3. For a new upstream of the gateway, add an allow rule to `maas-gateway-boundary`
   first.
4. Before changing the fixed ClusterIP, find its copies:
   `git grep -n maas-gateway-internal -- gitops stages`.
5. Run `scripts/validate-stage-flow.sh`, then deploy and validate (OpenShift Safety
   Guard of root `AGENTS.md` first):

   ```bash
   ./stages/040-governed-models-as-a-service/deploy.sh
   ./stages/040-governed-models-as-a-service/validate.sh
   ```

   The validation probes the boundary from every gateway pod: needed destinations
   open, others blocked.

## Pitfalls

- Rules of the AdminNetworkPolicy are evaluated in the order written. An allow rule
  placed after the deny rules never matches.
- Traffic from outside the cluster arrives from node addresses. No ingress rule of the
  policy can name them; the operator's allow-all policy admits it.
- A response held open and then cut: a load balancer idle timeout on the public path.
  This is why in-cluster clients use the internal Service. See
  `docs/TROUBLESHOOTING.md#maas-gateway-holds-a-response-open-until-the-client-times-out`.
- A listener without the cluster domain, or a route that is not admitted:
  `docs/TROUBLESHOOTING.md#maas-gateway-is-not-reachable`.
- Proxy memory pressure in long sessions:
  `docs/TROUBLESHOOTING.md#maas-gateway-approaches-its-memory-limit`.
- Read listener conflicts on the Gateway status, not on the HTTPRoute alone
  ([Gateway status][gw-status]).

## Official documentation

| Topic | Section |
|---|---|
| Gateway API | [Configuring Gateway API][gw], [Enabling Gateway API][gw-enable], [Gateway listeners][gw-listeners], [Gateway address assignment][gw-address], [Edge TLS for HTTPRoutes][gw-edge], [Gateway status][gw-status] |
| Routes | [Edge route][route-edge], [Route timeouts][route-timeout] |
| Ingress Controller | [Classic Load Balancer timeouts on AWS][elb], [Replacing the default ingress certificate][ingress-cert] |
| Network policy | [Admin network policy][anp] |

## Related skills

- `rhoai-maas-governance`: MaaS subscriptions, keys and model routes behind the gateway.
- `rhcl-configure`: AuthPolicy and rate limit policies attached to the gateway.
- `rhoai-distributed-inference-llmd`: the model services whose routes the listeners admit.
- `rhoai-dsci-dsc-configuration`: platform certificates and trust bundles.

[gw]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/ingress_and_load_balancing/index#configuring-gateway-api
[gw-enable]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/ingress_and_load_balancing/index#enable-gateway-api_understand-gateway-api
[gw-listeners]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/ingress_and_load_balancing/index#controlling-incoming-traffic-gateway-listeners
[gw-address]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/ingress_and_load_balancing/index#assigning-network-addresses-gateways
[gw-edge]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/ingress_and_load_balancing/index#securing-client-connections-edge-tls_securing-httproutes
[gw-status]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/ingress_and_load_balancing/index#verifying-gateway-infrastructure-status
[route-edge]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/ingress_and_load_balancing/index#nw-ingress-creating-an-edge-route-with-a-custom-certificate_securing-routes
[route-timeout]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/ingress_and_load_balancing/index#nw-configuring-route-timeouts_configuring-routes
[elb]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/ingress_and_load_balancing/index#nw-configuring-elb-timeouts-aws-classic_configuring-ingress-cluster-traffic-aws
[ingress-cert]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/security_and_compliance/index#replacing-default-ingress
[anp]: https://docs.redhat.com/en/documentation/openshift_container_platform/4.22/html-single/network_security/index#ovn-k-anp
