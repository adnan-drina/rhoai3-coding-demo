#!/usr/bin/env python3
"""Unit tests for skill-inventory.py. Run: python3 .agents/tools/skill-inventory.test.py"""
from __future__ import annotations

import contextlib
import csv
import importlib.util
import io
import tempfile
import textwrap
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("skill_inventory", HERE / "skill-inventory.py")
inv = importlib.util.module_from_spec(spec)
spec.loader.exec_module(inv)

AGENTS = """\
# AGENTS.md

Read `.agents/rules/project.md` and `.agents/rules/missing.md`.

## Shared Skills

| Group | Prefix | Skills | Purpose |
|-------|--------|--------|---------|
| Project | `project-*` | `project-good`, `project-gone` | Governance |

### Product documentation links
"""


def skill(name: str, *, group: str = "Project Structure",
          description: str = "Use when testing. Do NOT use for prod.", body: str = "") -> str:
    lines = ["---", f"name: {name}", "metadata:", "  version: 1.0.0"]
    if group:
        lines.append(f'  skill-group: "{group}"')
    lines += ["description: >"] + [f"  {part}" for part in textwrap.wrap(description, 40)]
    return "\n".join(lines) + "\n---\n\n" + body


class FrontmatterTest(unittest.TestCase):
    def test_folded_description_line_with_colon_is_continuation(self):
        text = "---\nname: x\ndescription: >\n  Use for governance:\n  limits. Do NOT use for y.\nmetadata:\n  skill-group: G\n---\n"
        fm = inv.frontmatter(text)
        self.assertEqual(fm["description"], "Use for governance: limits. Do NOT use for y.")
        self.assertEqual(fm["metadata.skill-group"], "G")
        self.assertNotIn("governance", fm)

    def test_metadata_children_and_quotes(self):
        fm = inv.frontmatter('---\nname: x\nmetadata:\n  docs-version: "3.5"\n  product: rhoai\n---\n')
        self.assertEqual(fm["metadata.docs-version"], "3.5")
        self.assertEqual(fm["metadata.product"], "rhoai")

    def test_no_frontmatter(self):
        self.assertEqual(inv.frontmatter("# title\n"), {})


class CleanPathTest(unittest.TestCase):
    def test_placeholders_globs_and_prefixes_are_skipped(self):
        for raw in ("stages/NNN-name/deploy.sh", "stages/NNN-name/TASK/NAME.sh",
                    "gitops/stages/040-x/obc-", "gitops/*.yaml", "stages/<stage>/x", "docs/..."):
            self.assertIsNone(inv.clean_path(raw), raw)

    def test_trailing_punctuation_and_anchor(self):
        self.assertEqual(inv.clean_path("docs/OPERATIONS.md#deploy)."), "docs/OPERATIONS.md")


POLICY = """OPERATOR_POLICY='{
  "rhods-operator": ["stable-3.5", "3.5.1"], "rhcl-operator": ["stable-1.4", "1.4.4"],
  "authorino-operator": ["stable", "1.4.3"], "kueue-operator": ["stable-v1.4", "1.4.2"],
  "tempo-product": ["stable", "0.22.0-2"]}'
"""


class OperatorCopiesTest(unittest.TestCase):
    def setUp(self):
        self.minimums = inv.policy_minimums(POLICY)

    def copies(self, line, product=""):
        return inv.operator_copies(line, product, self.minimums)

    def test_policy_parsed(self):
        self.assertEqual(self.minimums["rhcl-operator"], "1.4.4")

    def test_nearest_named_package_and_list(self):
        self.assertEqual(self.copies("Qualified minima: rhcl 1.4.3, authorino 1.4.3"),
                         [("rhcl-operator", "1.4.3", "1.4.4", False),
                          ("authorino-operator", "1.4.3", "1.4.3", True)])

    def test_unique_minor_then_product_fallback(self):
        self.assertEqual(self.copies("| fail-closed: minimum `0.22.0-1` |"),
                         [("tempo-product", "0.22.0-1", "0.22.0-2", False)])
        # 1.4 is ambiguous (rhcl, authorino, kueue): the skill's product decides.
        self.assertEqual(self.copies("(qualified minimum 1.4.4)", "rhcl"),
                         [("rhcl-operator", "1.4.4", "1.4.4", True)])
        self.assertEqual(self.copies("(qualified minimum 1.4.4)", "ocp"), [])

    def test_history_paths_and_links_are_not_copies(self):
        for line in ("| 1.4.3 | fixes | superseded by 1.4.4 | [1.4.3][z143] |",
                     "Native Messages responses hang on Connectivity Link 1.4.3",
                     "minimum in `OPERATOR_POLICY` | [1.4.4][z144] |",
                     "minimum installed (`gitops/stages/x/subscription.yaml`) 3.5.1 |",
                     "The policy minimum is in `lib.sh`; never qualify 1.4.0"):
            self.assertEqual(self.copies(line, "rhcl"), [], line)


class HermesPinTest(unittest.TestCase):
    TAG = "v2026.8.19"

    def test_links_off_the_tag_are_reported(self):
        text = ("[a](https://github.com/NousResearch/hermes-agent/blob/v2026.8.19/website/docs/x.md) "
                "[b](https://github.com/NousResearch/hermes-agent/blob/main/website/docs/x.md) "
                "[c](https://hermes-agent.nousresearch.com/docs/user-guide/features/kanban) "
                "[d](https://raw.githubusercontent.com/NousResearch/hermes-agent/v2026.8.3/x.pdf)")
        bad = inv.hermes_links(text, self.TAG)
        self.assertEqual(len(bad), 3)
        self.assertFalse(any(self.TAG in b for b in bad))

    def test_pin_read_from_runtime_files(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / inv.HERMES_DOCKERFILE).parent.mkdir(parents=True)
            (root / inv.HERMES_DOCKERFILE).write_text("FROM x\nARG HERMES_VERSION=0.20.5\n")
            (root / inv.HERMES_README).write_text("| Hermes base | `NousResearch/hermes-agent`, tag `v2026.8.19`, version `0.20.5` |\n")
            self.assertEqual(inv.hermes_pin(root), ("0.20.5", self.TAG))
            self.assertEqual(inv.hermes_pin(root / "nowhere"), ("", ""))


class InventoryTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.write("AGENTS.md", AGENTS)
        self.write(".agents/rules/project.md", "Use `project-good`. See `docs/REAL.md`.\n")
        self.write(".agents/rules/orphan-rule.md", "Nothing.\n")
        self.write(".agents/rules/README.md", "Index.\n")
        self.write("docs/REAL.md", "x\n")
        self.write("scripts/lib.sh", POLICY)
        self.write(".agents/skills/project-good/SKILL.md", skill("project-good", body="See `docs/REAL.md`.\n"))
        self.write(".agents/skills/project-unlisted/SKILL.md",
                   skill("project-unlisted", group="", description="Use when x.",
                         body="Run `scripts/gone.sh` and `stages/NNN-name/deploy.sh`.\n"))
        self.write(".agents/skills/wrong-folder/SKILL.md",
                   skill("other-name", body="| Channel `stable-3.5`, minimum `3.5.0` |\n"))
        (self.root / ".agents/skills/empty").mkdir(parents=True)

    def tearDown(self):
        self.tmp.cleanup()

    def write(self, rel: str, text: str) -> None:
        path = self.root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    def run_inventory(self):
        i = inv.Inventory(self.root)
        i.run()
        return i, {(c, w.split("/")[-2] if w.endswith("/SKILL.md") else w, m) for c, w, m in i.findings}

    def codes_for(self, findings, where):
        return {c for c, w, _ in findings if w == where}

    def test_findings(self):
        i, findings = self.run_inventory()
        self.assertEqual(self.codes_for(findings, "project-good"), set())
        self.assertEqual(self.codes_for(findings, "project-unlisted"),
                         {"UNLISTED", "NO-GROUP", "NO-ROUTING", "DEAD-PATH", "ORPHAN"})
        self.assertIn(("DEAD-PATH", "project-unlisted", "scripts/gone.sh"), findings)
        self.assertIn("NAME-MISMATCH", self.codes_for(findings, "wrong-folder"))
        self.assertIn(("OPERATOR-MIN", "wrong-folder",
                       "rhods-operator 3.5.0 but scripts/lib.sh OPERATOR_POLICY says 3.5.1"), findings)
        self.assertIn(("NO-SKILL-MD", ".agents/skills/empty", "folder has no SKILL.md"), findings)
        self.assertIn(("GHOST", "AGENTS.md", "skill 'project-gone' has no folder"), findings)
        self.assertIn(("RULE-GHOST", "AGENTS.md", ".agents/rules/missing.md does not exist"), findings)
        self.assertIn("RULE-UNLISTED", self.codes_for(findings, ".agents/rules/orphan-rule.md"))
        self.assertEqual(self.codes_for(findings, ".agents/rules/README.md"), set())
        self.assertEqual(len(i.rows), 3)

    def test_exit_status_and_csv(self):
        out = self.root / "inv.csv"
        with contextlib.redirect_stdout(io.StringIO()) as buf:
            self.assertEqual(inv.main(["--root", str(self.root), "--csv", str(out)]), 1)
            self.assertEqual(inv.main(["--root", str(self.root), "--report"]), 0)
        self.assertIn("failing=", buf.getvalue())
        with out.open(encoding="utf-8") as fh:
            rows = list(csv.DictReader(fh))
        good = next(r for r in rows if r["skill"] == "project-good")
        self.assertEqual((good["in_agents_table"], good["referenced_by"], good["dead_paths"]), ("True", "1", "0"))

    def test_report_only_findings_do_not_fail(self):
        for name in ("project-unlisted", "wrong-folder"):
            for p in (self.root / ".agents/skills" / name).iterdir():
                p.unlink()
            (self.root / ".agents/skills" / name).rmdir()
        (self.root / ".agents/skills/empty").rmdir()
        self.write("AGENTS.md", AGENTS.replace(", `project-gone`", "").replace(" and `.agents/rules/missing.md`", "")
                   + "\n`.agents/rules/orphan-rule.md`\n")
        self.write(".agents/skills/project-good/SKILL.md", skill("project-good", description="Use when x."))
        with contextlib.redirect_stdout(io.StringIO()) as buf:
            self.assertEqual(inv.main(["--root", str(self.root)]), 0, buf.getvalue())
        self.assertIn("NO-ROUTING=1", buf.getvalue())


if __name__ == "__main__":
    unittest.main()
