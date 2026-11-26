#!/usr/bin/env python3
"""Inventory shared agent guidance and report drift against AGENTS.md.

Reads every skill under .agents/skills/, every rule under .agents/rules/ and
AGENTS.md, and reports:

  NO-SKILL-MD     skill folder without SKILL.md
  NAME-MISMATCH   frontmatter name differs from the folder name
  NO-GROUP        skill lacks metadata.skill-group
  NO-DESCRIPTION  skill lacks a description
  UNLISTED        skill on disk that the AGENTS.md "Shared Skills" table omits
  GHOST           skill named in the AGENTS.md "Shared Skills" table with no folder
  RULE-UNLISTED   rule file that AGENTS.md never names
  RULE-GHOST      rule path in AGENTS.md with no file
  DEAD-PATH       repo path in a SKILL.md or rule that does not exist
  NO-ROUTING      description without a "Do NOT use" clause (report only)
  ORPHAN          skill that no rule, skill, doc map, README or doc names;
                  the AGENTS.md table alone does not count (report only)

Default exit status is 1 when a finding is not report-only; --report always
exits 0. --csv PATH writes one row per skill (generated on demand, not
committed: line counts change with every edit). --budget prints the size of
the always-loaded guidance (AGENTS.md plus rules).

Usage:
  skill-inventory.py [--report] [--code CODE,...] [--csv PATH] [--budget]
"""
from __future__ import annotations

import argparse
import csv
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SKILLS = Path(".agents/skills")
RULES = Path(".agents/rules")
AGENTS = Path("AGENTS.md")
REPORT_ONLY = {"NO-ROUTING", "ORPHAN"}
# (file, path) pairs that name a path in some other repository, not this one.
DEAD_PATH_IGNORE = {
    # TechDocs layout of a catalog component repository (mkdocs.yml + docs/).
    (".agents/skills/rhdh-techdocs-manage/SKILL.md", "docs/index.md"),
}
# Repo-relative paths worth checking: they start with a top-level entry.
PATH_RE = re.compile(
    r"(?<![\w./-])((?:gitops|stages|scripts|docs|\.agents)/[A-Za-z0-9_./-]+"
    r"|(?:README|BACKLOG|AGENTS)\.md|env\.example)")
BACKTICK_RE = re.compile(r"`([a-z0-9]+(?:-[a-z0-9]+)+)`")
RULE_PATH_RE = re.compile(r"\.agents/rules/[A-Za-z0-9_.-]+\.md")
# Files whose mention of a skill makes it "reachable".
REFERENCE_GLOBS = [
    ".agents/skills/*/SKILL.md", ".agents/skills/*/references/*.md",
    ".agents/rules/*.md", ".agents/README.md", ".agents/references/*.yaml",
    "README.md", "docs/*.md", "stages/*/README.md",
    "gitops/stages/*/*/README.md",
]


def frontmatter(text: str) -> dict[str, str]:
    """Return top-level and metadata.* scalar fields; folded description joined."""
    if not text.startswith("---"):
        return {}
    end = text.find("\n---", 3)
    if end < 0:
        return {}
    fields: dict[str, str] = {}
    key = None          # field that continuation lines append to
    in_mapping = False  # inside a top-level mapping such as metadata:
    for line in text[3:end].splitlines():
        if not line.strip():
            continue
        top = re.match(r"^([A-Za-z0-9_-]+):\s*(.*)$", line)
        if top:
            name, value = top.groups()
            value = value.strip()
            if not value:
                in_mapping, key = True, None
                prefix = name
                continue
            in_mapping = False
            key = name
            fields[key] = "" if value in (">", "|", ">-", "|-") else value.strip("\"'")
            continue
        child = re.match(r"^\s+([A-Za-z0-9_-]+):\s*(.*)$", line)
        if in_mapping and child:
            key = f"{prefix}.{child.group(1)}"
            fields[key] = child.group(2).strip().strip("\"'")
        elif key:
            fields[key] = (fields[key] + " " + line.strip()).strip()
    return fields


# NNN anywhere, or an all-caps directory segment (TASK/). Not all-caps file
# names: docs/OPERATIONS.md and BACKLOG.md are real paths.
PLACEHOLDER_RE = re.compile(r"NNN|(?:^|/)[A-Z][A-Z_]{2,}/")


def clean_path(raw: str) -> str | None:
    """Strip trailing punctuation; skip globs, placeholders, prefixes and ellipses.

    Placeholders are template segments such as ``NNN-name`` or ``TASK/NAME.sh``;
    a path ending in ``-`` is a name prefix cut off before a glob or backtick.
    """
    if "..." in raw:
        return None
    path = raw.rstrip(".,:;)").split("#", 1)[0]
    if any(c in path for c in "*<>{}$"):
        return None
    if path.endswith("-") or PLACEHOLDER_RE.search(path):
        return None
    return path


class Inventory:
    def __init__(self, root: Path):
        self.root = root
        self.findings: list[tuple[str, str, str]] = []
        self.rows: list[dict[str, object]] = []

    def add(self, code: str, where: str, message: str) -> None:
        self.findings.append((code, where, message))

    def exists(self, path: str) -> bool:
        return (self.root / path.rstrip("/")).exists()

    def agents_text(self) -> str:
        p = self.root / AGENTS
        return p.read_text(encoding="utf-8") if p.exists() else ""

    def agents_table_skills(self, text: str) -> set[str]:
        """Skill names in the third column of the Shared Skills table."""
        section = text.split("## Shared Skills", 1)
        if len(section) < 2:
            return set()
        body = re.split(r"\n#{2,3} ", section[1], maxsplit=1)[0]
        names: set[str] = set()
        for line in body.splitlines():
            cells = [c.strip() for c in line.strip().strip("|").split("|")]
            if len(cells) >= 3 and not set(cells[2]) <= set("-: "):
                names.update(BACKTICK_RE.findall(cells[2]))
        return names

    def dead_paths(self, rel: Path, text: str) -> list[str]:
        dead = []
        for raw in PATH_RE.findall(text):
            path = clean_path(raw)
            if (path and (str(rel), path) not in DEAD_PATH_IGNORE
                    and not self.exists(path) and path not in dead):
                dead.append(path)
        return dead

    def reference_text(self) -> dict[Path, str]:
        files: dict[Path, str] = {}
        for pattern in REFERENCE_GLOBS:
            for p in sorted(self.root.glob(pattern)):
                files[p.relative_to(self.root)] = p.read_text(encoding="utf-8", errors="replace")
        return files

    def run(self) -> None:
        agents = self.agents_text()
        table = self.agents_table_skills(agents)
        refs = self.reference_text()
        skills_dir = self.root / SKILLS
        on_disk = sorted(p.name for p in skills_dir.iterdir() if p.is_dir()) if skills_dir.is_dir() else []

        for name in on_disk:
            folder = SKILLS / name
            skill_md = self.root / folder / "SKILL.md"
            if not skill_md.exists():
                self.add("NO-SKILL-MD", str(folder), "folder has no SKILL.md")
                continue
            text = skill_md.read_text(encoding="utf-8", errors="replace")
            fm = frontmatter(text)
            where = str(folder / "SKILL.md")
            if fm.get("name") != name:
                self.add("NAME-MISMATCH", where, f"name is {fm.get('name') or 'missing'!r}")
            if not fm.get("metadata.skill-group"):
                self.add("NO-GROUP", where, "no metadata.skill-group")
            desc = fm.get("description", "")
            if not desc:
                self.add("NO-DESCRIPTION", where, "no description")
            elif "do not use" not in desc.lower():
                self.add("NO-ROUTING", where, "description has no 'Do NOT use' clause")
            if name not in table:
                self.add("UNLISTED", where, "missing from the AGENTS.md Shared Skills table")
            dead = self.dead_paths(folder / "SKILL.md", text)
            for path in dead:
                self.add("DEAD-PATH", where, path)
            needle = re.compile(rf"(?<![a-z0-9-]){re.escape(name)}(?![a-z0-9-])")
            referenced_by = [str(p) for p, body in refs.items()
                             if not str(p).startswith(f"{folder}/") and needle.search(body)]
            if not referenced_by:
                self.add("ORPHAN", where, "only the AGENTS.md table names it")
            files = [p for p in (self.root / folder).rglob("*") if p.is_file() and "__pycache__" not in p.parts]
            self.rows.append({
                "skill": name,
                "group": fm.get("metadata.skill-group", ""),
                "product": fm.get("metadata.product", fm.get("metadata.platform-family", "")),
                "docs_version": fm.get("metadata.docs-version", ""),
                "version": fm.get("metadata.version", ""),
                "skill_md_lines": text.count("\n") + 1,
                "files": len(files),
                "description_chars": len(desc),
                "routing_clause": "do not use" in desc.lower(),
                "in_agents_table": name in table,
                "referenced_by": len(referenced_by),
                "dead_paths": len(dead),
            })

        for name in sorted(table - set(on_disk)):
            self.add("GHOST", str(AGENTS), f"skill {name!r} has no folder")

        rules_dir = self.root / RULES
        for rule in sorted(rules_dir.glob("*.md")) if rules_dir.is_dir() else []:
            rel = rule.relative_to(self.root)
            if rule.name != "README.md" and str(rel) not in agents:
                self.add("RULE-UNLISTED", str(rel), "AGENTS.md never names this rule")
            for path in self.dead_paths(rel, rule.read_text(encoding="utf-8", errors="replace")):
                self.add("DEAD-PATH", str(rel), path)
        for path in sorted(set(RULE_PATH_RE.findall(agents))):
            if not self.exists(path):
                self.add("RULE-GHOST", str(AGENTS), f"{path} does not exist")

    def budget(self) -> list[tuple[str, int, int]]:
        out = []
        for p in [self.root / AGENTS, *sorted((self.root / RULES).glob("*.md"))]:
            if p.exists():
                t = p.read_text(encoding="utf-8", errors="replace")
                out.append((str(p.relative_to(self.root)), t.count("\n") + 1, len(t.split())))
        return out

    def write_csv(self, path: Path) -> None:
        if not self.rows:
            return
        with path.open("w", newline="", encoding="utf-8") as fh:
            writer = csv.DictWriter(fh, fieldnames=list(self.rows[0]))
            writer.writeheader()
            writer.writerows(self.rows)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--root", type=Path, default=ROOT)
    parser.add_argument("--report", action="store_true", help="report only; always exit 0")
    parser.add_argument("--code", help="comma-separated finding codes to show (default all)")
    parser.add_argument("--csv", type=Path, help="write the per-skill inventory to this path")
    parser.add_argument("--budget", action="store_true", help="print always-loaded guidance size")
    args = parser.parse_args(argv)

    inv = Inventory(args.root.resolve())
    inv.run()
    codes = set(args.code.split(",")) if args.code else None
    shown = [f for f in inv.findings if codes is None or f[0] in codes]
    for code, where, message in shown:
        print(f"{code:<15} {where}: {message}")

    counts: dict[str, int] = {}
    for code, _, _ in inv.findings:
        counts[code] = counts.get(code, 0) + 1
    failing = sum(n for c, n in counts.items() if c not in REPORT_ONLY)
    summary = " ".join(f"{c}={n}" for c, n in sorted(counts.items())) or "none"
    print(f"skills={len(inv.rows)} findings: {summary} failing={failing}")

    if args.budget:
        total_lines = total_words = 0
        for name, lines, words in inv.budget():
            print(f"  {lines:>5} lines {words:>6} words  {name}")
            total_lines += lines
            total_words += words
        print(f"  {total_lines:>5} lines {total_words:>6} words  total (AGENTS.md is always loaded; rules on demand)")
    if args.csv:
        inv.write_csv(args.csv)
        print(f"wrote {len(inv.rows)} rows to {args.csv}")
    return 0 if args.report or failing == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
