#!/bin/bash
# Session start hook: report the cluster login so the agent knows which cluster the guard will compare against.
# Wired in .cursor/hooks.json (sessionStart) and .claude/settings.json (SessionStart).
# Fail open. Never block the session. Drain stdin (the tool sends JSON).
# No GNU timeout / bash 4 `wait -n` — those are missing on macOS /bin/bash 3.2.
cat >/dev/null || true
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
python3 - "$ROOT" <<'PY' || echo '{"additional_context":""}'
import json
import os
import subprocess
import sys

root = sys.argv[1]
lines = []

try:
    who = subprocess.run(
        ["oc", "whoami"], capture_output=True, text=True, timeout=5
    )
    if who.returncode == 0 and who.stdout.strip():
        srv = subprocess.run(
            ["oc", "whoami", "--show-server"],
            capture_output=True,
            text=True,
            timeout=5,
        )
        server = (srv.stdout or "").strip() or "(server unknown)"
        lines.append(f"Cluster: {server} (logged in as {who.stdout.strip()})")
    else:
        lines.append(
            "WARNING: Not logged in to OpenShift. Run 'oc login' before cluster operations."
        )
except Exception:
    lines.append(
        "WARNING: Not logged in to OpenShift. Run 'oc login' before cluster operations."
    )

context = "\n".join(lines) + "\n"
# One object, two shapes: additional_context (Cursor) and hookSpecificOutput (Claude Code).
print(json.dumps({"additional_context": context,
                  "hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext": context}}))
PY
