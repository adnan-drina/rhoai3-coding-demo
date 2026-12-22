#!/usr/bin/env bash
# Stage 060: the four component Applications, each deployed by this script tracking GIT_REPO_BRANCH (default main) after
# its own read-only preflight (060 components sync manually by design, gitops/AGENTS.md):
#   060-openshell-identity  Keycloak realm import, then the OpenShift broker, the four OpenShell clients of the RHOAI 3.6
#                           OIDC procedure and the two curated personas (ai-admin administrator, ai-developer user)
#   060-openshell-runtime   the Agent Sandbox operator, the ai-agents project and its PostgreSQL, then the documented RHOAI
#                           3.6 OpenShell installer (gateway and dashboard Helm releases) and the workspaces opencode
#                           (ai-developer as user) and hermes
#   060-agent-console       dashboard AgentOps visibility and read-only discovery roles
#   060-agent-tools         the two native OpenShift MCP servers, registered in the MLflow MCP registry once the
#                           Application has created their namespace, and activated once they run (Gen AI Studio
#                           publishing is Stage 040's)
# Credentials stay in memory, pipes and owner-only temporary files that the installer and the CLI read; they never
# appear in arguments or output. The runtime step needs the documented workstation tools on PATH: helm (3.17.3 or later),
# uv, kubectl, openssl, curl and the release-matched OpenShell CLI (installer.json cliVersion).
# Usage: stages/060-agent-runtime-and-agentops/deploy.sh [--revision REF] [--component NAME]
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
source "$REPO_ROOT/scripts/lib.sh"
ref="" COMPONENT=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --revision) ref="${2:?}"; shift 2 ;;
    --component) COMPONENT="${2:?}"; shift 2 ;;
    *) sed -n 's/^# Usage: //p' "$0" >&2; exit 1 ;;
  esac
done
load_env
ref="${ref:-${GIT_REPO_BRANCH:-main}}"
check_oc_logged_in
require_env GIT_REPO_URL "reviewed Stage 060 source repository"
assert_required_env
STAGE_APPS="$REPO_ROOT/scripts/stage-apps.sh"
GITOPS=gitops/stages/060-agent-runtime-and-agentops
REVISION=$("$STAGE_APPS" select 060 --ref "$ref" --repo-url "$GIT_REPO_URL")
W=$(mktemp -d)
trap 'while read -r p; do kill "$p" 2>/dev/null || true; done <"$W/pids"; rm -rf "$W"' EXIT
: >"$W/pids"
fail() { log_error "$*"; exit 1; }
get() { oc --request-timeout=15s get "$@" --ignore-not-found -o json; }
# Apply one component pinned to the revision, start its sync (an unchanged render gets no automatic operation), wait.
reconcile() {
  "$STAGE_APPS" apply 060 --app "$1" --revision "$REVISION" --repo-url "$GIT_REPO_URL"
  "$STAGE_APPS" sync 060 --app "$1"
  "$STAGE_APPS" wait 060 --app "$1" --revision "$REVISION" --repo-url "$GIT_REPO_URL" --timeout "$2"
}
# An existing component must not be mid-operation when this deploy starts.
idle() {
  local app
  app=$(get applications.argoproj.io "$1" -n openshift-gitops)
  [[ -z "$app" ]] || jq -e '.operation == null and (.status.operationState.phase // "") != "Running"
    and (.status.operationState.phase // "") != "Terminating"' <<<"$app" >/dev/null || fail "$1 has an operation in progress"
}

# ── Keycloak admin API ────────────────────────────────────────────────────────
KC_BASE="" KC_TOKEN=""
keycloak_base() {
  local route
  route=$(get route keycloak -n keycloak)
  jq -e '.spec.tls.termination == "reencrypt"' <<<"$route" >/dev/null || fail "Keycloak route must be reencrypt"
  KC_BASE="https://$(jq -r '.spec.host' <<<"$route")"
  # The bootstrap administrator Secret must belong to the environment Keycloak.
  get secret keycloak-initial-admin -n keycloak | jq -e --arg uid "$(oc --request-timeout=15s get keycloak keycloak -n keycloak -o jsonpath='{.metadata.uid}')" \
    'any(.metadata.ownerReferences[]?; .uid == $uid and .kind == "Keycloak")' >/dev/null || fail "Foreign identity bootstrap owner"
}
kc_login() {
  KC_TOKEN=$(oc --request-timeout=15s get secret keycloak-initial-admin -n keycloak -o json |
    jq -j '.data | "grant_type=password&client_id=admin-cli&username=\(.username | @base64d | @uri)&password=\(.password | @base64d | @uri)"' |
    curl -s --max-time 15 --data-binary @- "$KC_BASE/realms/master/protocol/openid-connect/token" | jq -r '.access_token // empty')
  [[ -n "$KC_TOKEN" ]] || fail "Keycloak administrator login failed"
}
# kc METHOD PATH [optional]: an admin API call (request body on stdin for POST/PUT); prints the response body.
# A 404 is empty output when optional. Redirects are not followed.
kc() {
  local method=$1 path=$2 status body=() data="" attempt
  # A request body stays in memory and is replayed once if the short-lived administrator token has to be renewed.
  [[ "$method" == GET ]] || { data=$(cat); body=(-H 'Content-Type: application/json' --data-binary @-); }
  for attempt in 1 2; do
    status=$(printf '%s' "$data" | curl -s --max-time 15 --max-filesize 2097152 -X "$method" \
      --config <(printf 'header = "Authorization: Bearer %s"\n' "$KC_TOKEN") \
      ${body[@]+"${body[@]}"} -D "$W/kc.headers" -o "$W/kc.body" -w '%{http_code}' "$KC_BASE$path") || status=000
    [[ "$status" == 401 && $attempt == 1 ]] || break
    kc_login
  done
  if [[ "$status" == 404 && "${3:-}" == optional ]]; then return 0; fi
  [[ "$status" =~ ^2 ]] || fail "Identity API status $status ($method ${path%%\?*})"
  cat "$W/kc.body"
}
realm() { kc GET "/admin/realms/openshell$1" "${2:-}"; }
MARKER=rhoai3-coding-demo BROKER=openshell-broker

# ── 060-openshell-identity ────────────────────────────────────────────────────
# One gateway in project ai-agents. The client IDs follow the RHOAI 3.6 OIDC procedure for that namespace: the gateway
# API client (the access-token audience), the confidential dashboard client and the public CLI client. openshell-bootstrap
# is this script's confidential service-account client: it holds the administrator role and manages the workspaces
# through the CLI's client-credentials mode. Secrets of the dashboard and bootstrap clients live in keycloak/openshell-auth.
NS=ai-agents
API_CLIENT="openshell-api-$NS" DASHBOARD_CLIENT="openshell-dashboard-$NS" CLI_CLIENT="openshell-cli-$NS" BOOTSTRAP_CLIENT=openshell-bootstrap
ADMIN_ROLE=openshell-admin USER_ROLE=openshell-user
CLIENTS="$API_CLIENT $DASHBOARD_CLIENT $CLI_CLIENT $BOOTSTRAP_CLIENT"
dashboard_url() { echo "https://dashboard-$NS.$(oc --request-timeout=15s get ingresses.config.openshift.io cluster -o jsonpath='{.spec.domain}')"; }
# Read-only: everything the setup would touch is absent or carries this demo's marker and exact credentials.
identity_preflight() {
  local name uid users user id seed runtime oauth confidential="{}" broker="" exists_realm
  exists_realm=$(realm "" optional)
  if [[ -n "$exists_realm" ]]; then
    jq -e --arg m "$MARKER" '.attributes["openshell-managed"] == $m' <<<"$exists_realm" >/dev/null || fail "Foreign openshell realm"
    realm /roles/default-roles-openshell/composites | jq -e --arg a "$ADMIN_ROLE" 'all(.[]; .name != $a)' >/dev/null || fail "Administrative default role"
    for name in $CLIENTS; do
      users=$(realm "/clients?clientId=$name")
      jq -e --arg m "$MARKER" 'length <= 1 and all(.[]; .attributes["openshell-managed"] == $m)' <<<"$users" >/dev/null || fail "Foreign client $name"
      [[ "$name" == "$BOOTSTRAP_CLIENT" || "$name" == "$DASHBOARD_CLIENT" ]] && confidential=$(jq -c --arg n "$name" --argjson u "$users" '.[$n] = $u' <<<"$confidential")
    done
    broker=$(realm /identity-provider/instances/openshift-v4 optional)
    [[ -z "$broker" ]] || jq -e --arg b "$BROKER" --arg m "$MARKER" '.providerId == "openshift-v4" and .config.clientId == $b
      and .config["openshell-managed"] == $m' <<<"$broker" >/dev/null || fail "Foreign broker"
    for name in ai-admin ai-developer; do
      uid=$(oc --request-timeout=15s get user "$name" -o jsonpath='{.metadata.uid}')
      users=$(realm "/users?username=$name&exact=true")
      jq -e 'length <= 1' <<<"$users" >/dev/null || fail "Ambiguous user $name"
      [[ $(jq length <<<"$users") == 1 ]] || continue
      jq -e --arg m "$MARKER" --arg u "$uid" '.[0].attributes["openshell-managed"] == [$m] and .[0].attributes["openshift-uid"] == [$u]' <<<"$users" >/dev/null ||
        fail "Foreign user $name"
      id=$(jq -r '.[0].id' <<<"$users")
      [[ $(realm "/users/$id/groups" | jq length) == 0 ]] || fail "Unexpected group role grants for $name"
      [[ "$name" == ai-admin ]] || realm "/users/$id/role-mappings/realm/composite" | jq -e --arg a "$ADMIN_ROLE" 'all(.[]; .name != $a)' >/dev/null ||
        fail "Administrative grant for $name"
      [[ $(realm "/users/$id/credentials" | jq length) == 0 ]] || fail "Unexpected local credentials for $name"
      realm "/users/$id/federated-identity" | jq -e --arg u "$uid" --arg n "$name" '. == [] or . == [{identityProvider: "openshift-v4", userId: $u, userName: $n}]' \
        >/dev/null || fail "Foreign broker identity for $name"
    done
  fi
  seed=$(get keycloakrealmimport openshell-realm -n keycloak)
  [[ -z "$seed" ]] || jq -e --arg m "$MARKER" '.metadata.deletionTimestamp == null and (.metadata.ownerReferences // [] | length) == 0
    and .spec.keycloakCRName == "keycloak" and .spec.realm.attributes["openshell-managed"] == $m' <<<"$seed" >/dev/null || fail "Foreign or terminating realm import"
  oauth=$(get oauthclient "$BROKER")
  [[ -z "$oauth" ]] || jq -e '.metadata.deletionTimestamp == null and (.metadata.ownerReferences // [] | length) == 0
    and .metadata.labels["app.kubernetes.io/managed-by"] == "openshell-identity"' <<<"$oauth" >/dev/null || fail "Foreign OAuthClient $BROKER"
  runtime=$(oc --request-timeout=15s get secret openshell-auth -n keycloak --ignore-not-found -o name)
  if [[ -n "$runtime" ]]; then
    # Credential values are compared inside jq; nothing is printed.
    get secret openshell-auth -n keycloak | jq -e --argjson seed "${seed:-null}" '.metadata as $m
      | $m.deletionTimestamp == null and ($m.ownerReferences // [] | length) == 0 and $m.labels["app.kubernetes.io/managed-by"] == "openshell-identity"
      and $seed != null and $m.annotations["demo.rhoai.io/realm-import-uid"] == $seed.metadata.uid
      and ((.data | keys) - ["dashboard-client-secret"]) == ["bootstrap-client-secret", "broker-client-secret"] and all(.data[]; (@base64d | length) >= 32)' \
      >/dev/null || fail "Foreign or invalid openshell-auth credentials"
    if [[ -n "$oauth" ]]; then
      jq -n -e --slurpfile s <(get secret openshell-auth -n keycloak) --slurpfile o <(get oauthclient "$BROKER") \
        '$o[0].secret == ($s[0].data["broker-client-secret"] | @base64d) and $o[0].metadata.annotations["demo.rhoai.io/realm-import-uid"]
          == $s[0].metadata.annotations["demo.rhoai.io/realm-import-uid"]' >/dev/null || fail "Partial or mismatched OAuth credentials"
    fi
    for name in "$BOOTSTRAP_CLIENT" "$DASHBOARD_CLIENT"; do
      [[ $(jq --arg n "$name" '.[$n] | length' <<<"$confidential") == 1 ]] || continue
      jq -n -e --slurpfile s <(get secret openshell-auth -n keycloak) --arg key "$([[ $name == "$BOOTSTRAP_CLIENT" ]] && echo bootstrap || echo dashboard)-client-secret" \
        --slurpfile c <(realm "/clients/$(jq -r --arg n "$name" '.[$n][0].id' <<<"$confidential")/client-secret") \
        '$c[0].value == ($s[0].data[$key] | @base64d)' >/dev/null || fail "Client credential rotation refused ($name)"
    done
  else
    [[ -z "$oauth" && -z "$broker" && $(jq '[.[] | length] | add // 0' <<<"$confidential") == 0 ]] || fail "Partial credential-bearing identity state; rotation refused"
  fi
  log_success "Identity preflight: no foreign or partial identity state"
}
# Configure the broker, clients and curated personas; idempotent and never rotates credentials.
identity_setup() {
  local candidate status import_uid profile missing name uid users id old client found roles bootstrap ra dashboard
  # A native offline realm import can leave the master administrator's composite cache stale (upstream #45966):
  # one supported cache refresh, only after this demo's exact import completed.
  candidate=$(realm "")
  if ! jq -e '(.attributes // {} | length) > 0 or .id != null' <<<"$candidate" >/dev/null; then
    status=$(curl -s --max-time 15 -o /dev/null -w '%{http_code}' --config <(printf 'header = "Authorization: Bearer %s"\n' "$KC_TOKEN") \
      "$KC_BASE/admin/realms/openshell/roles" || echo 000)
    [[ "$status" == 200 || "$status" == 403 ]] || fail "Identity API status $status (GET roles)"
    if [[ "$status" == 403 ]]; then
      get keycloakrealmimport openshell-realm -n keycloak | jq -e --arg m "$MARKER" '.metadata.annotations["argocd.argoproj.io/tracking-id"]
        == "060-openshell-identity:k8s.keycloak.org/KeycloakRealmImport:keycloak/openshell-realm" and .spec.keycloakCRName == "keycloak"
        and .spec.realm.attributes["openshell-managed"] == $m and any(.status.conditions[]?; .type == "Done" and .status == "True")' >/dev/null ||
        fail "Realm import is not this demo's completed import; cache refresh refused"
      id=$(kc GET "/admin/realms/master/users?username=$(oc --request-timeout=15s get secret keycloak-initial-admin -n keycloak -o json |
        jq -r '.data.username | @base64d | @uri')&exact=true" | jq -r 'if length == 1 then .[0].id else "" end')
      [[ -n "$id" ]] && kc GET "/admin/realms/master/users/$id/role-mappings/realm/composite" | jq -e 'any(.[]; .name == "admin")' >/dev/null ||
        fail "Effective master admin required for cache recovery"
      kc POST /admin/realms/master/clear-realm-cache </dev/null >/dev/null
      kc_login
      log_info "Native master cache refreshed once; identity guards retained"
    fi
  fi
  identity_preflight
  realm "" | jq -e --arg m "$MARKER" '.attributes["openshell-managed"] == $m and .registrationAllowed == false and .editUsernameAllowed == false' \
    >/dev/null || fail "Realm settings differ"
  realm /authentication/flows | jq -e 'any(.[]; .alias == "openshell-prelinked-only")' >/dev/null || fail "Pre-linked-only flow missing"
  realm /authentication/flows/openshell-prelinked-only/executions | jq -e 'length == 1 and .[0].providerId == "deny-access-authenticator"
    and .[0].requirement == "REQUIRED"' >/dev/null || fail "Pre-linked-only flow differs"
  # Native User Profile discards undeclared attributes; declare only the two administrator-owned fields.
  ATTRIBUTES='[{"name":"openshell-managed","permissions":{"view":["admin"],"edit":["admin"]},"multivalued":false},
               {"name":"openshift-uid","permissions":{"view":["admin"],"edit":["admin"]},"multivalued":false}]'
  profile=$(realm /users/profile)
  jq -e --argjson want "$ATTRIBUTES" '. as $p | all($want[]; . as $d | [$p.attributes[]? | select(.name == $d.name)] as $e
    | ($e | length) <= 1 and (($e | length) == 0 or ($d | to_entries | all(. as $kv | $e[0][$kv.key] == $kv.value))))' <<<"$profile" >/dev/null ||
    fail "Foreign ownership of a user profile field"
  missing=$(jq -c --argjson want "$ATTRIBUTES" '. as $p | [$want[] | . as $d | select(all($p.attributes[]?; .name != $d.name))]' <<<"$profile")
  [[ "$missing" == "[]" ]] || jq -c --argjson add "$missing" '.attributes += $add' <<<"$profile" | realm_write PUT /users/profile
  realm /users/profile | jq -e --argjson want "$ATTRIBUTES" '. as $p | all($want[]; . as $d | any($p.attributes[]?; . as $x | $d | to_entries | all(. as $kv | $x[$kv.key] == $kv.value)))' \
    >/dev/null || fail "User profile readback differs"
  import_uid=$(oc --request-timeout=15s get keycloakrealmimport openshell-realm -n keycloak -o jsonpath='{.metadata.uid}')
  # Credentials: reuse this setup's own Secret, or create one (the broker OAuthClient must not exist without it).
  if [[ -n "$(oc --request-timeout=15s get secret openshell-auth -n keycloak --ignore-not-found -o name)" ]]; then
    get secret openshell-auth -n keycloak | jq -e --arg uid "$import_uid" '.metadata.annotations["demo.rhoai.io/realm-import-uid"] == $uid' >/dev/null ||
      fail "openshell-auth belongs to another realm import"
    # An identity from before the RHOAI 3.6 installer has no dashboard client yet: add only its credential.
    get secret openshell-auth -n keycloak | jq -e '.data | has("dashboard-client-secret")' >/dev/null ||
      get secret openshell-auth -n keycloak | DASHBOARD_SECRET=$(openssl rand -base64 48 | tr '+/' '-_' | tr -d '=\n') jq -c '[{op: "test", path: "/metadata/resourceVersion", value: .metadata.resourceVersion},
        {op: "add", path: "/data/dashboard-client-secret", value: ($ENV.DASHBOARD_SECRET | @base64)}]' |
      oc --request-timeout=15s patch secret openshell-auth -n keycloak --type=json --patch-file=/dev/stdin >/dev/null || fail "Could not add the dashboard credential"
  else
    [[ -z "$(get oauthclient "$BROKER")" ]] || fail "Partial foreign credential state"
    BROKER_SECRET=$(openssl rand -base64 48 | tr '+/' '-_' | tr -d '=\n') BOOTSTRAP_SECRET=$(openssl rand -base64 48 | tr '+/' '-_' | tr -d '=\n') \
      DASHBOARD_SECRET=$(openssl rand -base64 48 | tr '+/' '-_' | tr -d '=\n') \
      jq -n --arg uid "$import_uid" '{apiVersion: "v1", kind: "Secret", type: "Opaque",
        metadata: {name: "openshell-auth", namespace: "keycloak", labels: {"app.kubernetes.io/managed-by": "openshell-identity", "demo.rhoai.io/stage": "060"},
          annotations: {"demo.rhoai.io/realm-import-uid": $uid}},
        stringData: {"broker-client-secret": $ENV.BROKER_SECRET, "bootstrap-client-secret": $ENV.BOOTSTRAP_SECRET,
          "dashboard-client-secret": $ENV.DASHBOARD_SECRET}}' |
      oc --request-timeout=15s create -f - >/dev/null || fail "Could not create openshell-auth"
  fi
  # The OpenShift OAuthClient for the broker: create with the stored secret, or patch only its non-secret fields.
  REDIRECT="$KC_BASE/realms/openshell/broker/openshift-v4/endpoint"
  old=$(get oauthclient "$BROKER")
  if [[ -n "$old" ]]; then
    jq -n -e --slurpfile s <(get secret openshell-auth -n keycloak) --argjson o "$old" --arg uid "$import_uid" '$o.metadata as $m
      | ($m.ownerReferences // [] | length) == 0 and $m.deletionTimestamp == null and $m.labels["app.kubernetes.io/managed-by"] == "openshell-identity"
      and $m.annotations["demo.rhoai.io/realm-import-uid"] == $uid and $o.secret == ($s[0].data["broker-client-secret"] | @base64d)' >/dev/null ||
      fail "Broker OAuthClient is foreign or its credential differs (rotation refused)"
    jq -c --arg r "$REDIRECT" '[{op: "test", path: "/metadata/uid", value: .metadata.uid}, {op: "test", path: "/metadata/resourceVersion", value: .metadata.resourceVersion},
      {op: "add", path: "/redirectURIs", value: [$r]}, {op: "add", path: "/grantMethod", value: "prompt"},
      {op: "add", path: "/scopeRestrictions", value: [{literals: ["user:info"]}]}]' <<<"$old" |
      oc --request-timeout=15s patch oauthclient "$BROKER" --type=json --patch-file=/dev/stdin >/dev/null || fail "Could not update $BROKER"
  else
    get secret openshell-auth -n keycloak | jq -c --arg b "$BROKER" --arg r "$REDIRECT" --arg uid "$import_uid" '{apiVersion: "oauth.openshift.io/v1",
      kind: "OAuthClient", metadata: {name: $b, labels: {"app.kubernetes.io/managed-by": "openshell-identity", "demo.rhoai.io/stage": "060"},
        annotations: {"demo.rhoai.io/realm-import-uid": $uid}}, secret: (.data["broker-client-secret"] | @base64d),
      redirectURIs: [$r], grantMethod: "prompt", scopeRestrictions: [{literals: ["user:info"]}]}' |
      oc --request-timeout=15s create -f - >/dev/null || fail "Could not create $BROKER"
  fi
  # The Keycloak identity provider brokering OpenShift logins (secret from the stored credential, through stdin).
  old=$(realm /identity-provider/instances/openshift-v4 optional)
  [[ -z "$old" ]] || jq -e --arg b "$BROKER" '.providerId == "openshift-v4" and .config.clientId == $b' <<<"$old" >/dev/null || fail "Foreign broker"
  get secret openshell-auth -n keycloak | jq -c --arg server "$(oc --request-timeout=15s whoami --show-server)" --arg b "$BROKER" --arg m "$MARKER" '{alias: "openshift-v4",
    displayName: "OpenShift", providerId: "openshift-v4", enabled: true, trustEmail: false, storeToken: false, addReadTokenRoleOnCreate: false,
    firstBrokerLoginFlowAlias: "openshell-prelinked-only", config: {baseUrl: $server, clientId: $b,
      clientSecret: (.data["broker-client-secret"] | @base64d), defaultScope: "user:info", syncMode: "IMPORT", "openshell-managed": $m}}' |
    if [[ -n "$old" ]]; then realm_write PUT /identity-provider/instances/openshift-v4; else realm_write POST /identity-provider/instances; fi
  # The realm import is create-only: a realm imported before the RHOAI 3.6 role names gets the administrator role here.
  [[ -n "$(realm "/roles/$ADMIN_ROLE" optional)" ]] || jq -n -c --arg a "$ADMIN_ROLE" '{name: $a}' | realm_write POST /roles
  roles=$(jq -n --argjson u "$(realm "/roles/$USER_ROLE")" --argjson a "$(realm "/roles/$ADMIN_ROLE")" '{user: $u, admin: $a}')
  # Clients as the RHOAI 3.6 Keycloak procedure registers them: the API client (no flows, the audience only), the dashboard
  # (confidential, standard flow, PKCE S256, the dashboard callback) and the CLI (public, standard flow, PKCE S256, loopback
  # redirect). The dashboard, CLI and bootstrap access tokens carry the API client ID as audience.
  dashboard=$(dashboard_url)
  for client in $CLIENTS; do
    found=$(realm "/clients?clientId=$client")
    jq -e --arg m "$MARKER" 'length <= 1 and all(.[]; .attributes["openshell-managed"] == $m)' <<<"$found" >/dev/null || fail "Foreign client $client"
    get secret openshell-auth -n keycloak | jq -c --arg c "$client" --arg m "$MARKER" --arg api "$API_CLIENT" --arg dash "$DASHBOARD_CLIENT" \
      --arg cli "$CLI_CLIENT" --arg url "$dashboard" '{clientId: $c, enabled: true, protocol: "openid-connect", fullScopeAllowed: true,
        directAccessGrantsEnabled: false, implicitFlowEnabled: false}
      + (if $c == $api then {} else {protocolMappers: [{name: "openshell-gateway-audience", protocol: "openid-connect", protocolMapper: "oidc-audience-mapper",
          consentRequired: false, config: {"included.client.audience": $api, "id.token.claim": "false", "access.token.claim": "true",
            "introspection.token.claim": "true"}}]} end)
      + if $c == $api then {publicClient: true, standardFlowEnabled: false, serviceAccountsEnabled: false,
          attributes: {"oauth2.device.authorization.grant.enabled": "false", "openshell-managed": $m}}
        elif $c == $dash then {publicClient: false, standardFlowEnabled: true, serviceAccountsEnabled: false, secret: (.data["dashboard-client-secret"] | @base64d),
          rootUrl: $url, baseUrl: $url, redirectUris: ["\($url)/oauth2/callback"], webOrigins: [$url],
          attributes: {"pkce.code.challenge.method": "S256", "post.logout.redirect.uris": "\($url)/*", "oauth2.device.authorization.grant.enabled": "false",
            "openshell-managed": $m}}
        elif $c == $cli then {publicClient: true, standardFlowEnabled: true, serviceAccountsEnabled: false, redirectUris: ["http://127.0.0.1/*"],
          attributes: {"pkce.code.challenge.method": "S256", "oauth2.device.authorization.grant.enabled": "false", "openshell-managed": $m}}
        else {publicClient: false, standardFlowEnabled: false, serviceAccountsEnabled: true, secret: (.data["bootstrap-client-secret"] | @base64d),
          attributes: {"openshell-managed": $m}} end' |
      if [[ $(jq length <<<"$found") == 1 ]]; then realm_write PUT "/clients/$(jq -r '.[0].id' <<<"$found")"; else realm_write POST /clients; fi
    [[ "$client" == "$BOOTSTRAP_CLIENT" ]] && bootstrap=$(realm "/clients/$(realm "/clients?clientId=$client" | jq -r '.[0].id')/service-account-user" | jq -r '.id')
  done
  jq -c '[.admin]' <<<"$roles" | realm_write POST "/users/$bootstrap/role-mappings/realm"
  # Curated personas: pre-linked to their OpenShift identities, no local credentials. ai-admin holds the administrator
  # role, ai-developer the user role. The dashboard requires a verified email address; the personas get a reserved
  # example.com address (demo values, no mail is sent).
  for name in ai-admin ai-developer; do
    uid=$(oc --request-timeout=15s get user "$name" -o jsonpath='{.metadata.uid}')
    [[ -n "$uid" ]] || fail "OpenShift user $name has not logged in yet"
    users=$(realm "/users?username=$name&exact=true")
    if [[ $(jq length <<<"$users") == 0 ]]; then
      jq -n -c --arg n "$name" --arg m "$MARKER" --arg u "$uid" '{username: $n, enabled: true, email: "\($n)@example.com", emailVerified: true,
        attributes: {"openshell-managed": [$m], "openshift-uid": [$u]}}' | realm_write POST /users
      users=$(realm "/users?username=$name&exact=true")
    fi
    jq -e --arg m "$MARKER" --arg u "$uid" 'length == 1 and .[0].attributes["openshell-managed"] == [$m] and .[0].attributes["openshift-uid"] == [$u]' \
      <<<"$users" >/dev/null || fail "Foreign or ambiguous user $name"
    id=$(jq -r '.[0].id' <<<"$users")
    jq -e --arg n "$name" '.[0].email == "\($n)@example.com" and .[0].emailVerified == true' <<<"$users" >/dev/null ||
      jq -c --arg n "$name" '.[0] | .email = "\($n)@example.com" | .emailVerified = true' <<<"$users" | realm_write PUT "/users/$id"
    LINK=$(jq -n -c --arg u "$uid" --arg n "$name" '{identityProvider: "openshift-v4", userId: $u, userName: $n}')
    case "$(realm "/users/$id/federated-identity" | jq -r --argjson l "$LINK" 'if . == [] then "none" elif . == [$l] then "linked" else "foreign" end')" in
      none) realm_write POST "/users/$id/federated-identity/openshift-v4" <<<"$LINK" ;;
      linked) ;;
      *) fail "Foreign federation link for $name" ;;
    esac
    [[ $(realm "/users/$id/credentials" | jq length) == 0 ]] || fail "Password/credential enrollment is not permitted for $name"
    [[ $(realm "/users/$id/groups" | jq length) == 0 ]] || fail "Unexpected group role grants for $name"
    if [[ "$name" == ai-admin ]]; then
      jq -c '[.admin]' <<<"$roles" | realm_write POST "/users/$id/role-mappings/realm"
    else
      realm "/users/$id/role-mappings/realm/composite" | jq -e --arg a "$ADMIN_ROLE" 'all(.[]; .name != $a)' >/dev/null || fail "Administrative grant for $name"
      jq -c '[.user]' <<<"$roles" | realm_write POST "/users/$id/role-mappings/realm"
    fi
  done
  # Broker-only realm: personas are pre-linked to immutable OpenShift identities, so the default user profile's required
  # names must not stop their first login with an update-profile form.
  ra=$(realm /authentication/required-actions/VERIFY_PROFILE)
  if jq -e '.enabled != false' <<<"$ra" >/dev/null; then
    jq -c '.enabled = false | .defaultAction = false' <<<"$ra" | realm_write PUT /authentication/required-actions/VERIFY_PROFILE
  fi
  realm /authentication/required-actions/VERIFY_PROFILE | jq -e '.enabled == false' >/dev/null || fail "Verify Profile required action still enabled"
  log_success "Identity: realm openshell, clients $CLIENTS, ai-admin $ADMIN_ROLE and ai-developer $USER_ROLE; unknown broker logins denied"
}
realm_write() { kc "$1" "/admin/realms/openshell$2" >/dev/null; }

deploy_identity() {
  idle 060-openshell-identity
  "$STAGE_APPS" preflight 060 --repo-url "$GIT_REPO_URL" --app 060-openshell-identity
  keycloak_base; kc_login
  identity_preflight
  reconcile 060-openshell-identity 300
  oc --request-timeout=15s wait keycloakrealmimport/openshell-realm -n keycloak --for=condition=Done --timeout=300s
  identity_setup
}

# ── 060-openshell-runtime ─────────────────────────────────────────────────────
# Argo CD owns the Agent Sandbox operator, the ai-agents project, its PostgreSQL, the agent images and the MaaS
# subscriptions. The gateway and the dashboard are the two Helm releases of the documented RHOAI 3.6 installer, pinned
# with checksums in installer.json; the RHOAI operator does not manage them.
# Ref: https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/install-openshell_installing-openshell
RUNTIME_PATH="$GITOPS/060-openshell-runtime"
PINS="$REPO_ROOT/$RUNTIME_PATH/installer.json"
DB_SECRET=openshell-db-credentials
# The database credentials: reuse this script's own Secret, or create one before the database first starts.
db_credentials() {
  local uri_jq deadline=$((SECONDS + 300))
  uri_jq='def uri($u; $p; $d): "postgresql://\($u | @uri):\($p | @uri)@openshell-db.ai-agents.svc.cluster.local:5432/\($d | @uri)?sslmode=disable";'
  until [[ $(oc --request-timeout=10s get namespace "$NS" -o jsonpath='{.status.phase}' 2>/dev/null) == Active ]]; do
    (( SECONDS < deadline )) || fail "Namespace $NS did not become Active"
    sleep 5
  done
  if [[ -n "$(oc --request-timeout=15s get secret "$DB_SECRET" -n "$NS" --ignore-not-found -o name)" ]]; then
    get secret "$DB_SECRET" -n "$NS" | jq -e "$uri_jq"'.metadata as $m | (.data | map_values(@base64d)) as $d
      | ($m.ownerReferences // [] | length) == 0 and $m.deletionTimestamp == null and ($m.annotations["argocd.argoproj.io/tracking-id"] // "") == ""
      and ($d["database-password"] // "") != "" and $d["database-uri"] == uri($d["database-user"]; $d["database-password"]; $d["database-name"])' >/dev/null ||
      fail "$DB_SECRET is foreign or its URI does not match the demo database; no values changed"
  else
    [[ -z "$(oc --request-timeout=15s get pvc data-openshell-db-0 -n "$NS" --ignore-not-found -o name)" ]] ||
      fail "Existing OpenShell database storage lacks its Secret; restore the original credentials"
    PASSWORD=$(openssl rand -hex 24) jq -n --arg ns "$NS" --arg name "$DB_SECRET" "$uri_jq"'{apiVersion: "v1", kind: "Secret", type: "Opaque",
      metadata: {name: $name, namespace: $ns, labels: {"app.kubernetes.io/part-of": "rhoai3-coding-demo", "app.kubernetes.io/name": $name,
        "app.kubernetes.io/component": "database", "demo.rhoai.io/stage": "060"}},
      stringData: {"database-user": "openshell", "database-password": $ENV.PASSWORD, "database-name": "openshell",
        "database-uri": uri("openshell"; $ENV.PASSWORD; "openshell")}}' | oc --request-timeout=15s create -f - >/dev/null || fail "Could not create $DB_SECRET"
    log_info "OpenShell database credentials created"
  fi
}
# The documented installer, run from a private temporary directory: the pinned files are verified against
# installer.json, and the release example configuration gets only this cluster's values. Secret values reach the
# installer as owner-only files, as its configuration requires.
install_openshell() {
  local dir="$W/installer" src commit file issuer helm_version
  for tool in helm uv kubectl openssl curl base64; do command -v "$tool" >/dev/null || fail "The OpenShell installer needs $tool on PATH"; done
  helm_version=$(helm version --template '{{.Version}}' | sed 's/^v//')
  [[ "$(printf '%s\n%s\n' "$(jq -r '.helmMinimum' "$PINS")" "$helm_version" | sort -V | head -1)" == "$(jq -r '.helmMinimum' "$PINS")" ]] ||
    fail "helm $helm_version is older than $(jq -r '.helmMinimum' "$PINS")"
  mkdir -m 700 "$dir"
  src=$(jq -r '.source | sub("^https://github.com/"; "https://raw.githubusercontent.com/")' "$PINS") commit=$(jq -r '.commit' "$PINS")
  while IFS= read -r file; do
    curl -fsSL --max-time 60 "$src/$commit/$file" -o "$dir/$(basename "$file")" || fail "Could not download $file"
    [[ $(shasum -a 256 "$dir/$(basename "$file")" | cut -d' ' -f1) == $(jq -r --arg f "$file" '.files[$f]' "$PINS") ]] || fail "Checksum mismatch for $file"
  done < <(jq -r '.files | keys[]' "$PINS")
  keycloak_base
  issuer="$KC_BASE/realms/openshell"
  curl -s --max-time 15 "$issuer/.well-known/openid-configuration" | jq -e --arg i "$issuer" '.issuer == $i' >/dev/null || fail "Issuer discovery mismatch"
  (umask 077
    oc --request-timeout=15s get secret "$DB_SECRET" -n "$NS" -o json | jq -j '.data["database-uri"] | @base64d' >"$dir/gateway-db-uri.txt"
    oc --request-timeout=15s get secret openshell-auth -n keycloak -o json | jq -j '.data["dashboard-client-secret"] | @base64d' >"$dir/dashboard-client-secret.txt"
    oc --request-timeout=15s get configmap default-ingress-cert -n openshift-config-managed -o jsonpath='{.data.ca-bundle\.crt}' >"$dir/ingress-ca.crt"
    jq --arg ns "$NS" --arg i "$issuer" --arg dash "$DASHBOARD_CLIENT" --arg api "$API_CLIENT" --arg cli "$CLI_CLIENT" \
      '.namespace = $ns | .oidc.issuer = $i | .oidc.client_id = $dash | .oidc.audience = $api | .oidc.cli_client_id = $cli' \
      "$dir/$(basename "$(jq -r '.config' "$PINS")")" >"$dir/config.json")
  [[ -s "$dir/gateway-db-uri.txt" && -s "$dir/dashboard-client-secret.txt" && -s "$dir/ingress-ca.crt" ]] || fail "Installer inputs are incomplete"
  (cd "$dir" && uv run --no-project --python 3.12 --script install.py --config config.json --namespace "$NS") || fail "The OpenShell installer failed"
  rm -f "$dir/gateway-db-uri.txt" "$dir/dashboard-client-secret.txt"
  for name in openshell openshell-dashboard; do
    oc --request-timeout=15s rollout status "deployment/$name" -n "$NS" --timeout=300s >/dev/null || fail "Deployment $name did not roll out"
  done
  log_success "OpenShell gateway and dashboard installed in $NS (installer $commit)"
}
# The two workspaces (gateway objects in the one gateway, not projects), through the release-matched CLI and the
# bootstrap client's client-credentials login in a private temporary profile: opencode with ai-developer as user, and
# hermes with ai-admin as administrator. No sandbox, provider or model changes.
workspaces_setup() {
  local cli=${RHOAI_STAGE060_OPENSHELL_CLI:-openshell} home="$W/cli" host secret
  command -v "$cli" >/dev/null && "$cli" --version 2>/dev/null | grep -Fq "$(jq -r '.cliVersion' "$PINS")" ||
    fail "Install OpenShell CLI $(jq -r '.cliVersion' "$PINS") on PATH or set RHOAI_STAGE060_OPENSHELL_CLI"
  host=$(oc --request-timeout=15s get configmap openshell-installer -n "$NS" -o jsonpath='{.data.gateway-host}')
  [[ -n "$host" ]] || fail "Installer state has no gateway host"
  mkdir -p -m 700 "$home/openshell/gateways/$NS/mtls"
  (umask 077
    oc --request-timeout=15s get secret openshell-client-tls -n "$NS" -o jsonpath='{.data.ca\.crt}' | base64 -d >"$home/openshell/gateways/$NS/mtls/ca.crt"
    oc --request-timeout=15s get configmap default-ingress-cert -n openshift-config-managed -o jsonpath='{.data.ca-bundle\.crt}' >"$home/ingress-ca.crt")
  secret=$(oc --request-timeout=15s get secret openshell-auth -n keycloak -o json | jq -r '.data["bootstrap-client-secret"] | @base64d')
  ocli() { XDG_CONFIG_HOME="$home" SSL_CERT_FILE="$home/ingress-ca.crt" OPENSHELL_OIDC_CLIENT_SECRET="$secret" "$cli" "$@" 2>/dev/null; }
  ocli gateway add --name "$NS" --oidc-issuer "$KC_BASE/realms/openshell" --oidc-client-id "$BOOTSTRAP_CLIENT" --oidc-audience "$API_CLIENT" \
    "https://$host:443" >/dev/null || fail "Could not register the gateway in the private CLI profile"
  listed() { ocli --gateway "$NS" "$@" -o json | jq -e -c 'if (.next_page_token // "") != "" then error("more than one page") else . end' ||
    fail "Workspace inventory failed or exceeds one page (errors suppressed)"; }
  # workspace NAME PERSONA ROLE: the workspace exists with this demo's labels and PERSONA is a member with ROLE.
  workspace() {
    local ws=$1 persona=$2 role=$3 id
    id=$(realm "/users?username=$persona&exact=true" | jq -r --arg m "$MARKER" 'if length == 1 and .[0].attributes["openshell-managed"] == [$m] then .[0].id else "" end')
    [[ -n "$id" ]] || fail "Managed identity $persona is absent"
    case "$(listed workspace list | jq -r --arg w "$ws" '[.workspaces[]? | select(.name == $w)]
        | if length == 0 then "absent" elif .[0].labels["app.kubernetes.io/part-of"] == "rhoai3-coding-demo" then "ours" else "foreign" end')" in
      absent) ocli --gateway "$NS" workspace create --name "$ws" --label app.kubernetes.io/part-of=rhoai3-coding-demo --label "demo.rhoai.io/agent=$ws" >/dev/null ||
        fail "Could not create workspace $ws" ;;
      ours) ;;
      *) fail "Foreign workspace $ws; takeover refused" ;;
    esac
    case "$(listed workspace member list --workspace "$ws" | jq -r --arg id "$id" --arg r "$role" '[.members[]? | select(.subject == $id)]
        | if length == 0 then "none" elif .[0].role == $r then "ours" else "different" end')" in
      none) ocli --gateway "$NS" workspace member add --workspace "$ws" --subject "$id" --role "$role" >/dev/null || fail "Could not add $persona to $ws" ;;
      ours) ;;
      *) fail "$persona has another role in workspace $ws; rewriting refused" ;;
    esac
  }
  keycloak_base; kc_login
  workspace opencode ai-developer user
  workspace hermes ai-admin admin
  rm -rf "$home"
  log_success "Workspaces opencode (ai-developer, user) and hermes (ai-admin, admin) in gateway $NS"
}

deploy_runtime() {
  check_operator_policy "$REPO_ROOT/$RUNTIME_PATH/operator"
  [[ -n "$(oc --request-timeout=15s get secret openshell-auth -n keycloak --ignore-not-found -o name)" ]] ||
    fail "Deploy 060-openshell-identity first (the dashboard and bootstrap clients)"
  idle 060-openshell-runtime
  "$STAGE_APPS" preflight 060 --repo-url "$GIT_REPO_URL" --app 060-openshell-runtime
  "$STAGE_APPS" apply 060 --app 060-openshell-runtime --revision "$REVISION" --repo-url "$GIT_REPO_URL"
  "$STAGE_APPS" sync 060 --app 060-openshell-runtime
  db_credentials
  "$STAGE_APPS" wait 060 --app 060-openshell-runtime --revision "$REVISION" --repo-url "$GIT_REPO_URL" --timeout 900
  check_operator_policy "$REPO_ROOT/$RUNTIME_PATH/operator" --wait 900
  install_openshell
  workspaces_setup
}

# ── 060-agent-console ─────────────────────────────────────────────────────────
deploy_console() {
  get applications.argoproj.io 060-openshell-runtime -n openshift-gitops | jq -e --arg repo "$GIT_REPO_URL" --arg path "$RUNTIME_PATH" '.metadata.deletionTimestamp == null
    and .status.health.status == "Healthy" and .status.sync.status == "Synced" and .spec.source.repoURL == $repo and .spec.source.path == $path' >/dev/null ||
    fail "The OpenShell runtime must be deployed and healthy first"
  get crd sandboxes.agents.x-k8s.io | jq -e 'any(.status.conditions[]?; .type == "Established" and .status == "True")' >/dev/null ||
    fail "Native Sandbox CRD is not established"
  get odhdashboardconfig odh-dashboard-config -n redhat-ods-applications | jq -e '.spec.dashboardConfig.agentOps == true' >/dev/null ||
    fail "The dashboard AgentOps view must be on (Stage 010 declares it)"
  [[ -n "$(get namespace "$NS")" ]] || fail "Project $NS is missing"
  "$STAGE_APPS" preflight 060 --repo-url "$GIT_REPO_URL" --app 060-agent-console
  reconcile 060-agent-console 300
  "$SCRIPT_DIR/validate.sh" --component 060-agent-console
}

# ── MCP registry (MLflow) ─────────────────────────────────────────────────────
# RHOAI 3.5 has no Register action in the MCP catalog; the MCP Servers registry is MLflow's (workspace mcp-servers).
# Each entry in 060-agent-tools/catalog-source.json `registry_servers` becomes one registry server with version
# registry_version: registered as a draft once the Application has synced (the workspace is namespace mcp-servers),
# then given its access endpoint and activated once the servers run. Existing content is never overwritten; a difference stops the deployment.
CATALOG_PIN="$REPO_ROOT/$GITOPS/060-agent-tools/catalog-source.json"
REGISTRY_API=/mlflow/api/3.0/mlflow/mcp-servers
# registry_open: port-forward to the MLflow service (Stage 050) and trust its service CA. Returns 1 when MLflow is absent.
registry_open() {
  [[ -n "${MLFLOW_PORT:-}" ]] && return 0
  [[ -n "$(get mlflows.mlflow.opendatahub.io mlflow)" ]] || return 1
  oc --request-timeout=15s get configmap service-ca -n openshift-config-managed -o jsonpath='{.data.ca-bundle\.crt}' >"$W/service-ca.crt"
  oc port-forward -n redhat-ods-applications svc/mlflow :8443 >"$W/mlflow-forward.log" 2>&1 &
  echo $! >>"$W/pids"
  for _ in $(seq 1 30); do
    MLFLOW_PORT=$(sed -n 's/^Forwarding from 127\.0\.0\.1:\([0-9]*\).*/\1/p' "$W/mlflow-forward.log" | head -1)
    [[ -n "$MLFLOW_PORT" ]] && return 0
    sleep 1
  done
  fail "MLflow port-forward did not start"
}
# registry METHOD PATH [BODY]: one authenticated registry call; prints the HTTP status, body in $W/registry.json.
registry() {
  printf 'header = "Authorization: Bearer %s"\n' "$(oc whoami -t)" |
    curl --config - -s --max-time 30 --resolve "mlflow.redhat-ods-applications.svc:$MLFLOW_PORT:127.0.0.1" \
      --cacert "$W/service-ca.crt" -H 'X-MLFLOW-WORKSPACE: mcp-servers' -H 'Content-Type: application/json' \
      -X "$1" ${3:+--data "$3"} -o "$W/registry.json" -w '%{http_code}' \
      "https://mlflow.redhat-ods-applications.svc:$MLFLOW_PORT$REGISTRY_API$2" || echo 000
}
# Registry server name, URL-encoded for a path segment.
registry_path() { jq -rn --arg n "$1" '$n | @uri'; }
register_mcp_servers() {
  local version source entry name description server_json path code
  registry_open || { log_warn "MLflow (Stage 050) is absent; MCP registry entries deferred until this component is redeployed"; return 0; }
  version=$(jq -r '.registry_version' "$CATALOG_PIN")
  # Version provenance: the catalog identity and source revision (the native field holds at most 512 characters).
  source=$(jq -cS '{catalog, source_revision}' "$CATALOG_PIN")
  (( ${#source} <= 512 )) || fail "MCP registry provenance exceeds 512 characters"
  while IFS= read -r entry; do
    name=$(jq -r '.name' <<<"$entry"); description=$(jq -r '.description' <<<"$entry")
    path=$(registry_path "$name")
    code=$(registry GET "/$path")
    if [[ "$code" == 404 ]]; then
      code=$(registry POST "" "$(jq -nc --arg n "$name" --arg d "$description" '{name: $n, description: $d}')")
      [[ "$code" == 200 || "$code" == 201 ]] || fail "MCP registry server $name creation failed (HTTP $code)"
    elif [[ "$code" != 200 ]]; then
      fail "MCP registry server $name unreadable (HTTP $code)"
    fi
    jq -e --arg n "$name" --arg d "$description" '(.mcp_server // .) | .name == $n and .description == $d' "$W/registry.json" >/dev/null ||
      fail "MCP registry server $name exists with other content; not overwritten"
    server_json=$(jq -c --argjson e "$entry" '{name: $e.name, version: .registry_version, title: $e.title, description: $e.description,
      repository: {url: .source_repository, source: "github"},
      packages: [{registryType: "oci", identifier: .image, transport: {type: "streamable-http"}}],
      _meta: {"demo.rhoai.io/catalog-provenance": {catalog, source_revision, image, deployment: $e.server}}}' "$CATALOG_PIN")
    code=$(registry GET "/$path/versions/$(registry_path "$version")")
    if [[ "$code" == 404 ]]; then
      code=$(registry POST "/$path/versions" "$(jq -nc --argjson j "$server_json" --arg s "$source" \
        '{server_json: $j, source: $s, status: "draft", tools: []}')")
      [[ "$code" == 200 || "$code" == 201 ]] || fail "MCP registry version $name $version creation failed (HTTP $code)"
    elif [[ "$code" != 200 ]]; then
      fail "MCP registry version $name $version unreadable (HTTP $code)"
    fi
    jq -e --argjson j "$server_json" --arg s "$source" '(.mcp_server_version // .) | .server_json == $j and .source == $s' \
      "$W/registry.json" >/dev/null || fail "MCP registry version $name $version exists with other content; not overwritten"
  done < <(jq -c '.registry_servers[]' "$CATALOG_PIN")
  log_success "MCP registry: $(jq -r '[.registry_servers[].name] | join(", ")' "$CATALOG_PIN") at version $version"
}
# After the servers run: each registry server gets its one access endpoint and its version becomes active.
activate_mcp_registry() {
  local version entry name server url path code state
  registry_open || return 0
  version=$(jq -r '.registry_version' "$CATALOG_PIN")
  while IFS= read -r entry; do
    name=$(jq -r '.name' <<<"$entry"); server=$(jq -r '.server' <<<"$entry"); path=$(registry_path "$name")
    case "$(jq -r '.endpoint' <<<"$entry")" in
      mcpserver) url=$(get mcpservers.mcp.x-k8s.io "$server" -n mcp-servers | jq -r '.status.address.url // ""') ;;
      route) url="https://$(get route "$server" -n mcp-servers | jq -r '.spec.host // ""')/mcp" ;;
    esac
    [[ "$url" =~ ^https?://[a-z0-9.-]+(:[0-9]+)?/mcp$ ]] || fail "No serving address for MCP server $server"
    [[ $(registry GET "/$path/endpoints") == 200 ]] || fail "MCP registry endpoints of $name unreadable"
    jq -e --arg u "$url" --arg v "$version" '[.mcp_access_endpoints // [] | .[] | select(.url != $u or .server_version != $v)] | length == 0' \
      "$W/registry.json" >/dev/null || fail "MCP registry server $name has another access endpoint; not overwritten"
    if ! jq -e --arg u "$url" 'any(.mcp_access_endpoints // [] | .[]; .url == $u)' "$W/registry.json" >/dev/null; then
      code=$(registry POST "/$path/endpoints" "$(jq -nc --arg u "$url" --arg v "$version" \
        '{server_version: $v, url: $u, transport_type: "streamable-http"}')")
      [[ "$code" == 200 || "$code" == 201 ]] || fail "MCP registry endpoint for $name failed (HTTP $code)"
    fi
    [[ $(registry GET "/$path/versions/$(registry_path "$version")") == 200 ]] || fail "MCP registry version $name unreadable"
    state=$(jq -r '(.mcp_server_version // .) | .status' "$W/registry.json")
    if [[ "$state" != active ]]; then  # the native API rejects active -> active
      code=$(registry PATCH "/$path/versions/$(registry_path "$version")" '{"status": "active"}')
      [[ "$code" == 200 ]] || fail "MCP registry version $name activation failed (HTTP $code)"
    fi
  done < <(jq -c '.registry_servers[]' "$CATALOG_PIN")
  log_success "MCP registry: both servers active with their access endpoints"
}

# ── 060-agent-tools ───────────────────────────────────────────────────────────
deploy_agent_tools() {
  get datasciencecluster.v3.datasciencecluster.opendatahub.io default-dsc | jq -e '.spec.components.mcplifecycleoperator.managementState == "Managed"' >/dev/null ||
    fail "The MCP Lifecycle Operator must be Managed in the DataScienceCluster (Stage 010 declares it)"
  get odhdashboardconfig odh-dashboard-config -n redhat-ods-applications | jq -e '.spec.dashboardConfig.mcpCatalog == true' >/dev/null ||
    fail "The MCP Catalog must be on (Stage 010 declares it)"
  # The operator, its API and its workload follow the DataScienceCluster by minutes.
  local deadline=$((SECONDS + 300))
  until "$SCRIPT_DIR/validate.sh" --component mcp-lifecycle >/dev/null 2>&1; do
    (( SECONDS < deadline )) || { "$SCRIPT_DIR/validate.sh" --component mcp-lifecycle || true; fail "Native MCP Lifecycle Operator not ready"; }
    sleep 5
  done
  idle 060-agent-tools
  "$STAGE_APPS" preflight 060 --repo-url "$GIT_REPO_URL" --app 060-agent-tools
  # Never adopt an existing native Service implicitly: a Service without its MCPServer is foreign.
  for name in openshift-mcp-server openshift-mcp-server-rw; do
    [[ -n "$(get mcpservers.mcp.x-k8s.io "$name" -n mcp-servers 2>/dev/null)" || -z "$(get service "$name" -n mcp-servers 2>/dev/null)" ]] ||
      fail "Existing Service $name cannot be adopted implicitly"
  done
  # The MLflow workspace maps 1:1 to namespace mcp-servers, which this Application creates: register after the sync.
  reconcile 060-agent-tools 600
  register_mcp_servers
  activate_mcp_registry
  "$SCRIPT_DIR/validate.sh" --component 060-agent-tools
}

case "$COMPONENT" in
  "") deploy_identity; deploy_runtime; deploy_console; deploy_agent_tools ;;
  060-openshell-identity) deploy_identity ;;
  060-openshell-runtime) deploy_runtime ;;
  060-agent-console) deploy_console ;;
  060-agent-tools) deploy_agent_tools ;;
  *) fail "Unknown component $COMPONENT" ;;
esac
log_success "Stage 060 ${COMPONENT:-components} reconciled at ${REVISION}; persona handshake and agent lifecycle remain explicit acceptance steps."
