#!/bin/bash
# Session start hook: report the cluster login so the agent knows which cluster the guard will compare against.
# Wired in .claude/settings.json (SessionStart), which Cursor also runs.
# Fail open. Never block the session. Drain stdin (the tool sends JSON).
# macOS /bin/bash 3.2 has no GNU timeout: oc's own --request-timeout bounds each call.
cat >/dev/null || true

user=$(oc --request-timeout=5s whoami 2>/dev/null)
if [[ -n "$user" ]]; then
    server=$(oc --request-timeout=5s whoami --show-server 2>/dev/null)
    context="Cluster: ${server:-(server unknown)} (logged in as $user)"
else
    context="WARNING: Not logged in to OpenShift. Run 'oc login' before cluster operations."
fi

# One object, two shapes: additional_context (Cursor) and hookSpecificOutput (Claude Code).
jq -cn --arg c "$context" \
    '{additional_context: $c, hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $c}}' \
    2>/dev/null || echo '{"additional_context":""}'
exit 0
