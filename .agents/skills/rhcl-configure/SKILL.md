---
name: rhcl-configure
metadata:
  author: rhoai3-coding-demo
  version: 4.0.0
  product: rhcl
  skill-group: "Connectivity Link"
description: >
  Use when reading or debugging the Kuadrant layer on maas-default-gateway: the
  AuthPolicy and TokenRateLimitPolicy objects the MaaS controller generates, a
  response held open or a 503 from the gateway filter, policies not enforced,
  or a proposal to write a Kuadrant policy into Git.
---

# Connectivity Link policies on the MaaS Gateway

Connectivity Link (Kuadrant) is here only as the policy layer of Models-as-a-Service. Its policies on `maas-default-gateway` are generated; none is in Git. The Gateway is `gitops/stages/040-governed-models-as-a-service/040-gateway-governance/` (Application `040-gateway-governance`); its `README.md` explains the design for people.

## When to use

- A call through the MaaS Gateway is held open, gets a 503 from the gateway itself, or is not metered.
- A generated `AuthPolicy` or `TokenRateLimitPolicy` is not accepted or not enforced.
- Someone proposes a Kuadrant policy, or an edit of a generated one.

## Repo decisions

| Decision | Where in Git | Official section |
|---|---|---|
| Connectivity Link only enforces what MaaS decides: API-key authentication and token limits on `maas-default-gateway` | `gitops/stages/040-governed-models-as-a-service/040-maas-operators/README.md` (Why) | [About Connectivity Link][about] |
| Git holds no Kuadrant policy kind. The MaaS controller generates the gateway `AuthPolicy` and the `TokenRateLimitPolicy` objects from the MaaS objects | same README (Objects not in Git) | [Token-based rate limiting][trlp]; MaaS objects: skill `rhoai-maas-governance` |
| A limit is a token limit of a `MaaSSubscription`, never a hand-written rate-limit policy | `gitops/stages/040-governed-models-as-a-service/040-model-access/` | [How token rate limiting works][trlp-how] |
| Every external model is registered with `apiFormat: openai-chat`, so each response carries the `usage.total_tokens` that the token policy reads | `gitops/stages/040-governed-models-as-a-service/040-external-models/` (`README.md`, API format) | [How token rate limiting works][trlp-how] |
| The Gateway fails closed: a call without a valid key is refused. The deny comes from the generated policies, not from a default policy in Git | `stages/040-governed-models-as-a-service/validate.sh` (functional check) | [Default deny AuthPolicy][authdeny] |
| The Gateway listeners terminate TLS with the cert-manager ingress certificate. Git has no Kuadrant TLS or DNS policy | `gitops/stages/040-governed-models-as-a-service/040-gateway-governance/gateway/gateway.yaml` | skill `ocp-ingress-gateway-routes` |

## Procedure

1. Inspect, read-only:

   ```bash
   oc get authpolicy,tokenratelimitpolicy -A
   oc get tokenratelimitpolicy <name> -n <namespace> -o jsonpath='{.status.conditions}'
   oc get gateway maas-default-gateway -n openshift-ingress -o jsonpath='{.status.conditions}'
   oc get pods -n kuadrant-system
   ```

   A healthy policy reports `Accepted` and `Enforced`; the Gateway reports `Accepted` and `Programmed`.
2. Prove the path with requests; conditions alone do not prove it:

   ```bash
   ./stages/040-governed-models-as-a-service/validate.sh --functional   # refused without a key, a completion with usage, a stream
   ./stages/040-governed-models-as-a-service/validate.sh --quota        # the gateway answers 429 on an exhausted budget
   ```

3. To change who may call a model or how much, change the MaaS objects (skill `rhoai-maas-governance`), never the generated policies: the controller overwrites them.
4. A hand-written policy needs a decision in the `040-gateway-governance` README first. Take its kind and API version from the [deploy guide][deploy] and check the schema with `oc explain`.
5. Match a symptom to its runbook in `docs/TROUBLESHOOTING.md`:

| Symptom | Runbook anchor | First thing to know |
|---|---|---|
| Headers and body arrive, the connection never closes | `#maas-gateway-holds-a-response-open-until-the-client-times-out` | The filter waits for `usage.total_tokens` (first pitfall) |
| 503 on every path after a cluster start, `wasm_fail_stream` in the gateway log | `#maas-gateway-returns-503-on-every-path-after-a-cluster-resume` | The gateway did not fetch the filter; restart the gateway Deployment |
| 429 | `#maas-gateway-returns-429` | An exhausted token budget of the subscription |
| New policies are not enforced, the Kuadrant controller restarts | `#kuadrant-operator-controller-restarts-until-probes-time-out` | Operator resources: skill `rhcl-install` |
| One `MaaSAuthPolicy` stays not ready after several MaaS objects changed | `#a-maasauthpolicy-stays-not-ready-after-a-conflict` | The generated `AuthPolicy` is current; only the status is stale |
| Usage views show zeros or gaps | `#usage-dashboard-shows-zeros-or-gaps-limitador-podmonitor-churn` | The monitors: skill `rhcl-install` |
| The gateway proxy is near its memory limit | `#maas-gateway-approaches-its-memory-limit` | Proxy resources are in `gateway/configmap-maas-gateway-resources.yaml` |
| The Gateway is not reachable | `#maas-gateway-is-not-reachable` | Listener, route or policy not ready |
| An external model stream resets | `#external-model-streaming-resets-through-the-maas-gateway-connection-reset-by-server` | Payload processing, not Connectivity Link |
| Every call to one local model hangs, then 503 without an upstream host | `#qwen-calls-through-maas-hang-then-return-503` | Two models on one listener, not Connectivity Link |

## Pitfalls

- A response without OpenAI `usage.total_tokens` (a native Anthropic Messages body, an error body, some SSE streams) was held open until the client timed out. The repo observed this on Connectivity Link 1.4.3, and `OPERATOR_POLICY` in `scripts/lib.sh` no longer admits that release. The 1.4.4 [release notes][relnotes] list a fix for connections that the WASM filter held open. The repo has not re-tested the three cases on it (open item in `BACKLOG.md`). Until that test passes, keep every external model on `openai-chat`.
- Green conditions are not proof. After a cluster start the Gateway and its policies looked healthy while the filter refused every request. Check with a request.
- A disconnect after an exact duration points at a timeout in the path, not at the model. Compare the duration with each configured timeout: the client's, the load balancer idle timeout (an annotation in `gateway/gateway.yaml`), and the filter's Authorino timeout (`AUTH_SERVICE_TIMEOUT` in the `rhcl-operator` Subscription).
- `docs/TROUBLESHOOTING.md#maas-gateway-times-out-on-every-path-rhcl-14x-drift` is a historical rollback. Do not apply it: skill `rhcl-install`.
- The official troubleshooting guide of Connectivity Link covers only its MCP gateway, which the repo does not deploy. MaaS Gateway failures are in `docs/TROUBLESHOOTING.md`.

## Official documentation

| Topic | Section |
|---|---|
| What Connectivity Link provides | [About Connectivity Link][about] |
| Token limits | [Token-based rate limiting][trlp], [How token rate limiting works][trlp-how] |
| Default deny | [Default deny AuthPolicy][authdeny] |
| Policy kinds and API versions | [Deploy guide][deploy] |
| Fixes per release | [Release notes][relnotes] |

## Related skills

`rhcl-install` (operators, update, the observability switch), `rhoai-maas-governance` (subscriptions, keys, 401 and 403), `ocp-ingress-gateway-routes` (the Gateway and its listeners), `rhoai-troubleshoot` (model serving behind the gateway).

[about]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/red_hat_connectivity_link/index#about-connectivity-link_rhcl-introduction
[deploy]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/deploy_red_hat_connectivity_link/index
[authdeny]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/deploy_red_hat_connectivity_link/index#proc-set-default-auth-policy_rhcl-config-deploy-gateway-policies
[trlp]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/deploy_red_hat_connectivity_link/index#con-about-token-based-rate-limiting_rhcl-config-deploy-gateway-policies
[trlp-how]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/deploy_red_hat_connectivity_link/index#rhcl-token-rate-limiting_rhcl-config-deploy-gateway-policies
[relnotes]: https://docs.redhat.com/en/documentation/red_hat_connectivity_link/1.4/html-single/release_notes/index#rhcl-relnotes-about_rhcl-release-notes
