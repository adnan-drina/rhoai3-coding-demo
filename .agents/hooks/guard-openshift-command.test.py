"""Offline tests for the command guard: verb detection, the git checks, and the wiring of all three tools."""
import importlib.util
import json
import re
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("guard", HERE / "guard-openshift-command.py")
guard = importlib.util.module_from_spec(spec)
spec.loader.exec_module(guard)
REPO = HERE.parents[1]
MATCHER = re.compile(json.loads((REPO / ".cursor/hooks.json").read_text())
                     ["hooks"]["beforeShellExecution"][0]["matcher"])
SCRIPT = ".agents/hooks/guard-openshift-command.py"

MUTATING = [
    "oc patch application x -n openshift-gitops --type merge -p '{}'",
    "oc --request-timeout=10s patch application x",
    "oc -n demo-sandbox delete pod x",
    "kubectl --context prod --namespace a apply -f x.yaml",
    "cd repo && /usr/local/bin/oc scale deploy x --replicas=0",
    "oc --kubeconfig /tmp/k -n a annotate ns a x=y",
]
READ_ONLY = [
    "oc get pods -A",
    "oc -n demo-sandbox get pods",
    "oc --request-timeout=10s logs deploy/x",
    "oc whoami --show-server",
    "echo patch the doc about oc usage",
    "kubectl -n a describe pod delete-me",
]


class Guard(unittest.TestCase):
    def test_mutating_commands_with_global_options_are_detected(self):
        for command in MUTATING:
            self.assertTrue(guard.mutating_oc(command), command)
            self.assertTrue(MATCHER.search(command), "Cursor matcher misses: " + command)

    def test_read_only_commands_pass(self):
        for command in READ_ONLY:
            self.assertFalse(guard.mutating_oc(command), command)


SIGNOFF = [
    'git commit -s -m "fix"',
    "git commit --signoff -m fix",
    "git -C repo commit -asm fix",
    "cd repo && git commit -m fix -s",
]
NO_SIGNOFF = [
    'git commit -m "explain the -s flag"',
    "git commit -S -m gpg-signed",
    "git commit --no-signoff -m fix",
    "git log -s --oneline",
    "git commit -F - <<'EOF'\nNever run git commit -s here.\nEOF",
    "echo 'git commit -s'",
]
FORCED_MAIN = [
    "git push --force origin main",
    "git push -f origin HEAD:main",
    "git push origin +main",
    "git push --force-with-lease origin feature:refs/heads/main",
]


class GitGuard(unittest.TestCase):
    def test_signoff(self):
        for command in SIGNOFF:
            self.assertTrue(guard.git_signoff(command), command)
            self.assertTrue(MATCHER.search(command), "Cursor matcher misses: " + command)
        for command in NO_SIGNOFF:
            self.assertFalse(guard.git_signoff(command), command)

    def test_forced_push_to_main(self):
        for command in FORCED_MAIN:
            self.assertTrue(guard.forced_push_to_main(command), command)
            self.assertTrue(MATCHER.search(command), "Cursor matcher misses: " + command)
        for command in ("git push origin main", "git push --force origin feature/x",
                        "git push origin --delete old-branch", "git commit -m 'git push -f origin main'"):
            self.assertFalse(guard.forced_push_to_main(command, "main"), command)

    def test_forced_push_without_refspec_follows_the_current_branch(self):
        for command in ("git push -f", "git push --force origin", "git push -f origin HEAD"):
            self.assertTrue(guard.forced_push_to_main(command, "main"), command)
            self.assertFalse(guard.forced_push_to_main(command, "refactor/x"), command)


class GuardSettings(unittest.TestCase):
    def test_a_worktree_without_env_uses_the_main_checkout(self):
        with tempfile.TemporaryDirectory() as tmp:
            main, worktree = Path(tmp) / "main", Path(tmp) / "worktree"
            main.mkdir()
            worktree.mkdir()
            (main / ".env").write_text("RHOAI_EXPECTED_API_SERVER=api.main.example\nOTHER=x\n")
            self.assertEqual(guard.guard_settings(worktree, main), {"RHOAI_EXPECTED_API_SERVER": "api.main.example"})
            (worktree / ".env").write_text('RHOAI_EXPECTED_API_SERVER="api.own.example"\n')
            self.assertEqual(guard.guard_settings(worktree, main), {"RHOAI_EXPECTED_API_SERVER": "api.own.example"})
            self.assertEqual(guard.guard_settings(Path(tmp) / "none", None), {})


class Wiring(unittest.TestCase):
    """The guard blocks, so every tool's wiring file must call it before a shell command runs."""

    def test_each_tool_runs_the_guard_before_shell_commands(self):
        cursor = json.loads((REPO / ".cursor/hooks.json").read_text())["hooks"]["beforeShellExecution"]
        self.assertIn(SCRIPT, cursor[0]["command"])
        for rel in (".claude/settings.json", ".codex/hooks.json"):
            groups = json.loads((REPO / rel).read_text())["hooks"]["PreToolUse"]
            commands = [h["command"] for g in groups if g.get("matcher") == "Bash" for h in g["hooks"]]
            self.assertTrue(any(SCRIPT in c for c in commands), rel)


if __name__ == "__main__":
    unittest.main()
