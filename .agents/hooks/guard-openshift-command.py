#!/usr/bin/env python3
"""Command guard for agent shells.

Blocks a mutating oc/kubectl command or a stage deploy.sh unless the logged-in
API server is the one this project's .env names, and blocks two git actions
AGENTS.md forbids: a commit with -s/--signoff and a forced push to main.

Reads the tool's hook payload (JSON with a "command" string anywhere in it)
on stdin. A block prints the reason on stderr and exits 2, which Claude Code,
Codex and Cursor all treat as "deny"; the JSON on stdout is Cursor's own shape.
Wired in .claude/settings.json (Claude Code, and Cursor) and .codex/hooks.json.
"""

import json
import os
import re
import subprocess
import sys
from pathlib import Path
from typing import Any, Iterable, Optional


COMMAND_KEYS = {"cmd", "command", "shellCommand", "shell_command"}
MUTATING_VERBS = {"apply", "create", "delete", "patch", "replace", "scale", "adm", "annotate", "label", "rollout",
                  "edit", "expose", "set"}
CLIENT = re.compile(r"(?:^|[\s;&|(`$])(?:\S*/)?(?:oc|kubectl)(?=\s)")
# Global options that take a separate value (`-n demo`, `--context x`); `--opt=value` needs no lookahead.
VALUE_OPTIONS = {"-n", "--namespace", "--context", "--kubeconfig", "--server", "-s", "--as", "--as-group",
                 "--request-timeout", "--cluster", "--user", "--token", "--certificate-authority", "-v", "--v",
                 "--loglevel", "--cache-dir", "--tls-server-name"}


def mutating_oc(text: str) -> bool:
    """True when an oc/kubectl invocation's verb (the first word after any global options) modifies the cluster."""
    for match in CLIENT.finditer(text):
        words = text[match.end():].split()
        i = 0
        while i < len(words) and words[i].startswith("-"):
            i += 2 if (words[i] in VALUE_OPTIONS and "=" not in words[i]) else 1
        if i < len(words) and words[i].strip(";&|)'\"") in MUTATING_VERBS:
            return True
    return False
MUTATING_SCRIPT = re.compile(r"(?:^|\s)(?:\./)?[^\s;]*deploy\.sh\b")
HEREDOC = re.compile(r"<<-?\s*(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\1")
QUOTED = re.compile(r"'[^']*'|\"(?:\\.|[^\"\\])*\"")
SEPARATOR = re.compile(r"&&|\|\||[;|&]")
# git options before the subcommand that take a separate value.
GIT_VALUE_OPTIONS = {"-C", "-c", "--git-dir", "--work-tree", "--namespace", "--exec-path"}
MAIN_REFS = {"main", "refs/heads/main"}


def git_invocations(text: str) -> Iterable[list[str]]:
    """Subcommand and arguments of each git call. Heredoc bodies and quoted strings are not commands."""
    delimiter = ""
    for line in text.splitlines():
        if delimiter:
            if line.strip() == delimiter:
                delimiter = ""
            continue
        heredoc = HEREDOC.search(line)
        if heredoc:
            delimiter = heredoc.group(2)
        line = QUOTED.sub(" _ ", line)
        line = re.sub(r"['\"].*$", " _ ", line)  # an unterminated quote runs past the end of the line
        for part in SEPARATOR.split(line):
            words = part.split()
            for i, word in enumerate(words):
                if word == "git" or word.endswith("/git"):
                    args = words[i + 1:]
                    while args and args[0].startswith("-"):
                        args = args[2 if args[0] in GIT_VALUE_OPTIONS else 1:]
                    if args:
                        yield args
                    break


def short_flag(option: str, letter: str) -> bool:
    return option.startswith("-") and not option.startswith("--") and letter in option[1:]


def git_signoff(text: str) -> bool:
    """True for `git commit` with -s or --signoff (also inside a cluster such as -asm)."""
    return any(args[0] == "commit" and any(a == "--signoff" or short_flag(a, "s") for a in args[1:])
               for args in git_invocations(text))


def forced_push_to_main(text: str, current_branch: str = "") -> bool:
    """True for a forced `git push` whose target is main, named or implied by the current branch."""
    for args in git_invocations(text):
        if args[0] != "push":
            continue
        options = [a for a in args[1:] if a.startswith("-")]
        refspecs = [a for a in args[1:] if not a.startswith("-")][1:]  # the first positional is the remote
        forced = (any(o == "--force" or o.startswith(("--force-with-lease", "--force-if-includes"))
                      or short_flag(o, "f") for o in options)
                  or any(r.startswith("+") for r in refspecs))
        if not forced:
            continue
        targets = {r.lstrip("+").split(":")[-1] for r in refspecs}
        if targets & MAIN_REFS or (current_branch == "main" and (not refspecs or "HEAD" in targets)):
            return True
    return False


def current_branch() -> str:
    try:
        return subprocess.check_output(["git", "branch", "--show-current"], text=True, timeout=3).strip()
    except Exception:
        return ""
DRY_RUN = re.compile(r"--dry-run(?:=|\s)")
INLINE_EXPECTED = re.compile(r"\b(RHOAI_EXPECTED_API_SERVER|RHOAI_EXPECTED_CLUSTER)=([^\s;]+)")
INLINE_ALLOW = re.compile(r"\bRHOAI_ALLOW_UNGUARDED_CLUSTER=(true|1|yes)\b", re.I)


def command_values(value: Any) -> Iterable[str]:
    if isinstance(value, dict):
        for key, item in value.items():
            if key in COMMAND_KEYS and isinstance(item, str):
                yield item
            else:
                yield from command_values(item)
    elif isinstance(value, list):
        for item in value:
            yield from command_values(item)


def read_command_text() -> str:
    try:
        payload = json.load(sys.stdin)
    except Exception:
        return ""
    text = "\n".join(command_values(payload))
    if text.lstrip().startswith("*** Begin Patch"):
        return ""
    return text


def read_guard_from_env_file(repo_root: Path) -> dict[str, str]:
    result = {}
    env_file = repo_root / ".env"
    if not env_file.exists():
        return result

    for raw_line in env_file.read_text(encoding="utf-8", errors="ignore").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        key = key.strip()
        if key not in {
            "RHOAI_EXPECTED_API_SERVER",
            "RHOAI_EXPECTED_CLUSTER",
            "RHOAI_ALLOW_UNGUARDED_CLUSTER",
            "KUBECONFIG",
        }:
            continue
        result[key] = value.strip().strip('"').strip("'")
    return result


def main_checkout_root() -> Optional[Path]:
    """Root of the main checkout when this is a linked worktree (its untracked .env lives there)."""
    try:
        common = subprocess.check_output(
            ["git", "rev-parse", "--path-format=absolute", "--git-common-dir"], text=True, timeout=3).strip()
    except Exception:
        return None
    return Path(common).parent if common.endswith("/.git") else None


def guard_settings(*roots: Optional[Path]) -> dict[str, str]:
    """Guard keys from the first of these checkouts that has a .env."""
    for root in roots:
        if root and (root / ".env").exists():
            return read_guard_from_env_file(root)
    return {}


def current_api_server(kubeconfig: str = "") -> str:
    env = os.environ.copy()
    if kubeconfig:
        env["KUBECONFIG"] = kubeconfig
    try:
        completed = subprocess.run(
            ["oc", "whoami", "--show-server"],
            check=False,
            capture_output=True,
            text=True,
            timeout=8,
            env=env,
        )
    except Exception:
        return ""
    if completed.returncode != 0:
        return ""
    return completed.stdout.strip()


def block(message: str) -> None:
    payload = {
        "continue": False,
        "permission": "deny",
        "user_message": message,
        "agent_message": message,
    }
    print(json.dumps(payload))
    print(message, file=sys.stderr)
    sys.exit(2)


def main() -> int:
    command_text = read_command_text()
    if not command_text:
        return 0

    if git_signoff(command_text):
        block("Blocked: AI agents must not add Signed-off-by trailers (AGENTS.md). Commit without -s or --signoff.")
    if forced_push_to_main(command_text, "main") and forced_push_to_main(command_text, current_branch()):
        block("Blocked: never force-push to main (AGENTS.md).")

    oc_mutating = mutating_oc(command_text)
    mutating = oc_mutating or bool(MUTATING_SCRIPT.search(command_text))
    if oc_mutating and DRY_RUN.search(command_text):
        mutating = False
    if not mutating:
        return 0

    repo_root = Path.cwd()
    try:
        repo_root = Path(
            subprocess.check_output(
                ["git", "rev-parse", "--show-toplevel"], text=True, timeout=3
            ).strip()
        )
    except Exception:
        pass

    file_guard = guard_settings(repo_root, main_checkout_root())
    inline_expected = ""
    inline_match = INLINE_EXPECTED.search(command_text)
    if inline_match:
        inline_expected = inline_match.group(2).strip('"').strip("'")

    expected = (
        inline_expected
        or os.environ.get("RHOAI_EXPECTED_API_SERVER")
        or os.environ.get("RHOAI_EXPECTED_CLUSTER")
        or file_guard.get("RHOAI_EXPECTED_API_SERVER")
        or file_guard.get("RHOAI_EXPECTED_CLUSTER")
        or ""
    )
    allow_unguarded = (
        INLINE_ALLOW.search(command_text)
        or os.environ.get("RHOAI_ALLOW_UNGUARDED_CLUSTER", "").lower() in {"true", "1", "yes"}
        or file_guard.get("RHOAI_ALLOW_UNGUARDED_CLUSTER", "").lower() in {"true", "1", "yes"}
    )

    if not expected and not allow_unguarded:
        block(
            "Blocked OpenShift mutation: set RHOAI_EXPECTED_API_SERVER in this project's .env "
            "before running deployment or resource-management commands."
        )

    server = current_api_server(file_guard.get("KUBECONFIG", ""))
    if expected and not server:
        block("Blocked OpenShift mutation: unable to verify current oc API server.")
    if expected and expected not in server:
        block(
            "Blocked OpenShift mutation: current oc API server does not match "
            "RHOAI_EXPECTED_API_SERVER for this project."
        )

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
