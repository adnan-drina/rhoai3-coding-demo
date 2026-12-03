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

Read `stages/AGENTS.md` and `.agents/rules/missing.md`.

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


    def test_links_in_a_skill_reference_are_checked(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / inv.HERMES_DOCKERFILE).parent.mkdir(parents=True)
            (root / inv.HERMES_DOCKERFILE).write_text("ARG HERMES_VERSION=0.20.5\n")
            (root / inv.HERMES_README).write_text("tag `v2026.8.19`\n")
            ref = root / ".agents/skills/hermes-x/references/hooks.md"
            ref.parent.mkdir(parents=True)
            (ref.parent.parent / "SKILL.md").write_text(skill("hermes-x"))
            ref.write_text("[a](https://github.com/NousResearch/hermes-agent/blob/main/website/docs/x.md)\n")
            i = inv.Inventory(root)
            i.run()
            self.assertEqual([w for c, w, _ in i.findings if c == "HERMES-PIN"],
                             [".agents/skills/hermes-x/references/hooks.md"])


class InventoryTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.write("AGENTS.md", AGENTS)
        self.write("stages/AGENTS.md", "Use `project-good`. See `docs/REAL.md`.\n")
        self.write("docs/REAL.md", "x\n")
        self.write("scripts/lib.sh", POLICY)
        self.write(".agents/skills/project-good/SKILL.md", skill("project-good", body="See `docs/REAL.md`.\n"))
        self.write(".agents/skills/project-unlisted/SKILL.md",
                   skill("project-unlisted", group="", description="Use when x.",
                         body="Run `scripts/gone.sh` and `stages/NNN-name/deploy.sh`.\n"))
        self.write(".agents/skills/wrong-folder/SKILL.md",
                   skill("other-name", body="| Channel `stable-3.5`, minimum `3.5.0` |\n"))
        (self.root / ".agents/skills/empty").mkdir(parents=True)
        (self.root / ".claude").mkdir()
        (self.root / ".claude/skills").symlink_to("../.agents/skills")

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
                         {"UNLISTED", "NO-GROUP", "DEAD-PATH", "ORPHAN"})
        self.assertIn(("DEAD-PATH", "project-unlisted", "scripts/gone.sh"), findings)
        self.assertIn("NAME-MISMATCH", self.codes_for(findings, "wrong-folder"))
        self.assertIn(("OPERATOR-MIN", "wrong-folder",
                       "rhods-operator 3.5.0 but scripts/lib.sh OPERATOR_POLICY says 3.5.1"), findings)
        self.assertIn(("NO-SKILL-MD", ".agents/skills/empty", "folder has no SKILL.md"), findings)
        self.assertIn(("GHOST", "AGENTS.md", "skill 'project-gone' has no folder"), findings)
        self.assertIn(("RULE-GHOST", "AGENTS.md", ".agents/rules/missing.md: the rules directory is not used"), findings)
        self.assertEqual(self.codes_for(findings, ".agents/rules"), set())
        self.write(".agents/rules/README.md", "Index.\n")
        self.write(".agents/skills/project-good/references/notes.md", "See `.agents/rules/<family>.md`.\n")
        _, findings = self.run_inventory()
        self.assertEqual(self.codes_for(findings, ".agents/rules"), {"RULE-GHOST"})
        self.assertIn("RULE-GHOST", self.codes_for(findings, ".agents/skills/project-good/references/notes.md"))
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
        self.write("AGENTS.md", AGENTS.replace(", `project-gone`", "").replace(" and `.agents/rules/missing.md`", ""))
        self.write(".agents/skills/project-good/SKILL.md",
                   skill("project-good", body="| Channel `stable-3.5`, minimum `3.5.1` |\n"))
        with contextlib.redirect_stdout(io.StringIO()) as buf:
            self.assertEqual(inv.main(["--root", str(self.root)]), 0, buf.getvalue())
        self.assertIn("COPIED-MIN=1", buf.getvalue())


class BudgetTest(unittest.TestCase):
    """Size budgets, run references, machine paths, version copies, hook parity and the skills link."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.saved = {k: getattr(inv, k) for k in (
            "ROOT_MAX_LINES", "ROOT_MAX_CHARS", "DESC_MAX_CHARS", "DESC_TOTAL_MAX_CHARS", "SCOPED_MAX_FILES")}
        self.write("AGENTS.md", "# AGENTS.md\n\n## Shared Skills\n\n| Group | Prefix | Skills |\n|---|---|---|\n"
                                "| Project | `project-*` | `project-one`, `project-two` |\n")
        self.write(".agents/skills/project-one/SKILL.md", skill("project-one", description="Use when one."))
        self.write(".agents/skills/project-two/SKILL.md", skill("project-two", description="Use when two."))
        (self.root / ".claude").mkdir()
        (self.root / ".claude/skills").symlink_to("../.agents/skills")

    def tearDown(self):
        for key, value in self.saved.items():
            setattr(inv, key, value)
        self.tmp.cleanup()

    def write(self, rel: str, text: str) -> None:
        path = self.root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    def findings(self, code: str) -> list[tuple[str, str]]:
        i = inv.Inventory(self.root)
        i.run()
        return [(where, message) for c, where, message in i.findings if c == code]

    def test_root_agents_size(self):
        self.assertEqual(self.findings("AGENTS-SIZE"), [])
        inv.ROOT_MAX_LINES = 3
        self.assertEqual([w for w, _ in self.findings("AGENTS-SIZE")], ["AGENTS.md"])
        inv.ROOT_MAX_LINES, inv.ROOT_MAX_CHARS = 1000, 10
        self.assertEqual(len(self.findings("AGENTS-SIZE")), 1)

    def test_scoped_agents_size_and_count(self):
        self.write("gitops/AGENTS.md", "x\n" * inv.SCOPED_MAX_LINES)
        self.write("stages/AGENTS.md", "x\n" * inv.SCOPED_MAX_LINES)
        self.write("stages/130-x/AGENTS.md", "x\n" * inv.STAGE_SCOPED_MAX_LINES)
        self.write("stages/130-x/scaffold-repo/app/AGENTS.md", "x\n" * 500)  # a deliverable, not harness text
        self.assertEqual(self.findings("SCOPED-SIZE"), [])
        self.write("gitops/AGENTS.md", "x\n" * (inv.SCOPED_MAX_LINES + 1))
        self.write("stages/130-x/AGENTS.md", "x\n" * (inv.STAGE_SCOPED_MAX_LINES + 1))
        self.assertEqual([w for w, _ in self.findings("SCOPED-SIZE")], ["gitops/AGENTS.md", "stages/130-x/AGENTS.md"])
        inv.SCOPED_MAX_FILES = 2
        self.assertIn(("AGENTS.md", "3 scoped AGENTS.md files > 2"), self.findings("SCOPED-SIZE"))

    def test_scoped_agents_dead_path(self):
        self.write("gitops/AGENTS.md", "See `scripts/gone.sh`.\n")
        self.assertEqual(self.findings("DEAD-PATH"), [("gitops/AGENTS.md", "scripts/gone.sh")])

    def test_description_budgets(self):
        self.assertEqual(self.findings("DESC-LONG") + self.findings("DESC-TOTAL"), [])
        inv.DESC_MAX_CHARS = 5
        self.assertEqual(len(self.findings("DESC-LONG")), 2)
        inv.DESC_MAX_CHARS, inv.DESC_TOTAL_MAX_CHARS = 1000, 20
        self.assertEqual(self.findings("DESC-LONG"), [])
        self.assertEqual([w for w, _ in self.findings("DESC-TOTAL")], [".agents/skills"])

    def test_run_reference_pattern(self):
        for text in ("Operator `122315ZO`", "AMEND 112249ZA item 1", "(Operator `E-20260825T083840ZO` GAP 4)",
                     "seen on dest-14", "Operator 151500Z ruled"):
            self.assertTrue(inv.RUN_REF_RE.search(text), text)
        for text in ("dest-init fails closed", "created 20260825T083840Z", "the dest Hermes runtime", "Stage 130"):
            self.assertIsNone(inv.RUN_REF_RE.search(text), text)

    def test_run_refs_and_local_paths_in_guidance(self):
        self.write("AGENTS.md", (self.root / "AGENTS.md").read_text() + "\nOpen /Users/someone/Sandbox. Operator `122315ZO`.\n")
        self.write(".agents/skills/project-one/references/notes.md", "Measured on dest-4.\n")
        self.write("stages/130-x/AGENTS.md", "Card t_1 on dest-10.\n")
        self.assertEqual(self.findings("RUN-REF"), [
            (".agents/skills/project-one/references/notes.md", "dest-4"),
            ("AGENTS.md", "122315ZO"), ("stages/130-x/AGENTS.md", "dest-10")])
        self.assertEqual(self.findings("LOCAL-PATH"), [("AGENTS.md", "/Users/someone")])
        self.assertEqual(inv.REPORT_ONLY & {"RUN-REF", "LOCAL-PATH", "VERSION-COPY"}, set())

    def test_version_copy(self):
        self.write("AGENTS.md", (self.root / "AGENTS.md").read_text()
                   + "\n| RHOAI | `rhoai-*` | Thin skills on RHOAI 3.5 |\nStage 130 uses MTA.\n")
        self.write(".agents/skills/project-one/SKILL.md",
                   skill("project-one", description="Use for Migration Toolkit for Applications 8.3 analysis."))
        found = self.findings("VERSION-COPY")
        self.assertEqual([w for w, _ in found], [".agents/skills/project-one/SKILL.md", "AGENTS.md:9"])
        self.assertIn("RHOAI 3.5", found[1][1])

    def test_hook_parity(self):
        guard = ".agents/hooks/guard.py"
        self.write(".cursor/hooks.json", '{"hooks": {"beforeShellExecution": [{"command": "python3 %s"}],'
                                         ' "afterFileEdit": [{"command": ".agents/hooks/lint.sh"}]}}' % guard)
        self.assertEqual([w for w, _ in self.findings("HOOK-PARITY")], [".claude/settings.json", ".codex/hooks.json"])
        nested = ('{"hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": '
                  '[{"type": "command", "command": "python3 %s"}]}]}}' % guard)
        self.write(".claude/settings.json", nested)
        self.write(".codex/hooks.json", nested)
        self.assertEqual(self.findings("HOOK-PARITY"), [])  # lint.sh does not block: one tool is enough
        self.write(".codex/hooks.json", "[]")
        self.assertIn((".codex/hooks.json", "not a JSON object with a hooks mapping"), self.findings("HOOK-PARITY"))

    def test_skills_link(self):
        link = self.root / ".claude/skills"
        self.assertEqual(self.findings("SKILLS-LINK"), [])
        self.assertNotIn("SKILLS-LINK", inv.REPORT_ONLY)
        link.unlink()
        link.mkdir()  # a copied folder is not the shared catalogue
        self.assertEqual([w for w, _ in self.findings("SKILLS-LINK")], [".claude/skills"])
        link.rmdir()
        self.assertIn("not a symbolic link", self.findings("SKILLS-LINK")[0][1])
        self.write("docs/x.md", "x\n")
        link.symlink_to("../docs")
        self.assertEqual(self.findings("SKILLS-LINK"), [(".claude/skills", "links to ../docs, not to ../.agents/skills")])


if __name__ == "__main__":
    unittest.main()
