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
  OPERATOR-MIN    operator version on a policy line in a SKILL.md that is in
                  the minor of a scripts/lib.sh OPERATOR_POLICY entry but is
                  not its minimum (a stale copy)
  COPIED-MIN      the same, but the copy is current (report only: name
                  OPERATOR_POLICY instead of copying the value)
  HERMES-PIN      a Hermes link in a skill or rule that is not at the pinned
                  tag (the rolling docs site, or another ref of
                  NousResearch/hermes-agent), or hermes-version / hermes-tag
                  frontmatter that differs from the Stage 130 runtime pin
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
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SKILLS = Path(".agents/skills")
RULES = Path(".agents/rules")
AGENTS = Path("AGENTS.md")
REPORT_ONLY = {"NO-ROUTING", "ORPHAN", "COPIED-MIN"}
# (file, path) pairs that name a path in some other repository, not this one.
DEAD_PATH_IGNORE = {
    # TechDocs layout of a catalog component repository (mkdocs.yml + docs/).
    (".agents/skills/rhdh-techdocs/SKILL.md", "docs/index.md"),
}
# Repo-relative paths worth checking: they start with a top-level entry.
PATH_RE = re.compile(
    r"(?<![\w./-])((?:gitops|stages|scripts|docs|\.agents)/[A-Za-z0-9_./-]+"
    r"|(?:README|BACKLOG|AGENTS)\.md|env\.example)")
BACKTICK_RE = re.compile(r"`([a-z0-9]+(?:-[a-z0-9]+)+)`")
RULE_PATH_RE = re.compile(r"\.agents/rules/[A-Za-z0-9_.-]+\.md")
LIB_SH = Path("scripts/lib.sh")
POLICY_RE = re.compile(r"^OPERATOR_POLICY='(\{.*?\})'", re.S | re.M)
# A version written within KEYWORD_WINDOW characters after one of these words,
# before the next "|", ";" or ")", is a copied minimum ("minimum `3.5.1`", "minima: rhcl 1.4.4, authorino ...").
MIN_KEYWORD_RE = re.compile(r"\bminim(?:um|ums|a)\b|\bat least\b", re.I)
KEYWORD_WINDOW = 60
HERMES_DOCKERFILE = Path("stages/130-ai-autonomous-migration/hermes-runtime/build-recipe/Dockerfile")
HERMES_README = Path("stages/130-ai-autonomous-migration/hermes-runtime/README.md")
HERMES_VERSION_RE = re.compile(r"^ARG HERMES_VERSION=(\S+)", re.M)
HERMES_TAG_RE = re.compile(r"tag `(v[0-9.]+)`")
HERMES_LINK_RE = re.compile(
    r"https://(?:hermes-agent\.nousresearch\.com/docs|github\.com/NousResearch/hermes-agent/(?:blob|tree)/([^/\s)]+)"
    r"|raw\.githubusercontent\.com/NousResearch/hermes-agent/([^/\s)]+))")
VERSION_RE = re.compile(r"(?<![\w.-])(\d+)\.(\d+)\.\d+(?:-\d+)?(?![\w.])")
# Paths and Markdown links are not package names or versions (`gitops/stages/...`).
NOT_PROSE_RE = re.compile(r"`[^`]*/[^`]*`|\[[^\]]*\](?:\([^)]*\)|\[[^\]]*\])")
# How a line names an OPERATOR_POLICY package; a skill's metadata.product is
# the fallback when the line names none.
PACKAGE_ALIASES = {
    "rhods-operator": r"rhods|RHOAI|OpenShift AI",
    "openshift-gitops-operator": r"gitops",
    "odf-operator": r"\bODF\b|odf-operator|Data Foundation",
    "cluster-observability-operator": r"\bCOO\b|cluster-observability|Cluster Observability",
    "opentelemetry-product": r"opentelemetry|OpenTelemetry",
    "tempo-product": r"tempo|Tempo",
    "nfd": r"\bnfd\b|Node Feature Discovery",
    "gpu-operator-certified": r"gpu-operator|GPU Operator",
    "kueue-operator": r"kueue|Kueue",
    "leader-worker-set": r"leader-worker-set|Leader Worker Set|\bLWS\b",
    "rhcl-operator": r"\brhcl\b|rhcl-operator|Connectivity Link",
    "authorino-operator": r"authorino|Authorino",
    "dns-operator": r"dns-operator|DNS Operator",
    "limitador-operator": r"limitador|Limitador",
    "servicemeshoperator3": r"servicemesh|Service Mesh",
    "agent-sandbox-operator": r"agent-sandbox|Agent Sandbox",
    "devspaces": r"devspaces|Dev Spaces",
}
PRODUCT_PACKAGE = {"rhoai": "rhods-operator", "rhcl": "rhcl-operator",
                   "odf": "odf-operator", "ocp_devspaces": "devspaces"}


def hermes_pin(root: Path) -> tuple[str, str]:
    """(version, tag) of the Stage 130 Hermes runtime, or empty strings."""
    version = tag = ""
    if (root / HERMES_DOCKERFILE).exists():
        m = HERMES_VERSION_RE.search((root / HERMES_DOCKERFILE).read_text(encoding="utf-8"))
        version = m.group(1) if m else ""
    if (root / HERMES_README).exists():
        m = HERMES_TAG_RE.search((root / HERMES_README).read_text(encoding="utf-8"))
        tag = m.group(1) if m else ""
    return version, tag


def hermes_links(text: str, tag: str) -> list[str]:
    """Hermes links that are not at the pinned tag."""
    bad = []
    for m in HERMES_LINK_RE.finditer(text):
        ref = m.group(1) or m.group(2)
        if ref is None or ref != tag:
            bad.append(m.group(0))
    return bad


def policy_minimums(lib_text: str) -> dict[str, str]:
    """Package -> minimum version from OPERATOR_POLICY in scripts/lib.sh."""
    m = POLICY_RE.search(lib_text)
    return {k: v[1] for k, v in json.loads(m.group(1)).items()} if m else {}


def operator_copies(text: str, product: str, minimums: dict[str, str]) -> list[tuple[str, str, str, bool]]:
    """(package, copied, policy, current) for each minimum version copied into text.

    The package is the nearest one the line names before the version whose
    minor matches, else the only policy package in that minor, else the
    skill's product.
    """
    out = []
    for line in text.splitlines():
        line = NOT_PROSE_RE.sub(lambda m: " " * len(m.group(0)), line)
        seen: set[int] = set()
        for kw in MIN_KEYWORD_RE.finditer(line):
            stop = re.compile(r"[|;)]").search(line, kw.end())
            end = min(kw.end() + KEYWORD_WINDOW, stop.start() if stop else len(line))
            for vm in VERSION_RE.finditer(line, kw.end(), end):
                if vm.start() in seen:
                    continue
                seen.add(vm.start())
                ver, minor = vm.group(0), [vm.group(1), vm.group(2)]
                def fits(k: str) -> bool:
                    return k in minimums and minimums[k].split(".")[:2] == minor
                named = sorted(((m.end(), k) for k, rx in PACKAGE_ALIASES.items()
                                for m in re.finditer(rx, line[:vm.start()])), reverse=True)
                in_minor = [k for k in minimums if fits(k)]
                pkg = next((k for _, k in named if fits(k)), "")
                if not pkg and len(in_minor) == 1:
                    pkg = in_minor[0]
                if not pkg and fits(PRODUCT_PACKAGE.get(product, "")):
                    pkg = PRODUCT_PACKAGE[product]
                if not pkg:
                    continue
                out.append((pkg, ver, minimums[pkg], minimums[pkg] == ver))
    return out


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
        lib = self.root / LIB_SH
        minimums = policy_minimums(lib.read_text(encoding="utf-8")) if lib.exists() else {}
        on_disk = sorted(p.name for p in skills_dir.iterdir() if p.is_dir()) if skills_dir.is_dir() else []
        h_version, h_tag = hermes_pin(self.root)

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
            product = fm.get("metadata.product", "")
            for pkg, ver, want, current in operator_copies(text, product, minimums):
                if current:
                    self.add("COPIED-MIN", where, f"{pkg} {ver}: name OPERATOR_POLICY in {LIB_SH} instead")
                else:
                    self.add("OPERATOR-MIN", where, f"{pkg} {ver} but {LIB_SH} OPERATOR_POLICY says {want}")
            if h_tag:
                for link in hermes_links(text, h_tag):
                    self.add("HERMES-PIN", where, f"{link}: link Hermes docs at tag {h_tag}")
                for key, want in (("metadata.hermes-version", h_version), ("metadata.hermes-tag", h_tag)):
                    if fm.get(key) and want and fm[key] != want:
                        self.add("HERMES-PIN", where, f"{key} is {fm[key]} but the runtime pin is {want}")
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
            rule_text = rule.read_text(encoding="utf-8", errors="replace")
            for path in self.dead_paths(rel, rule_text):
                self.add("DEAD-PATH", str(rel), path)
            if h_tag:
                for link in hermes_links(rule_text, h_tag):
                    self.add("HERMES-PIN", str(rel), f"{link}: link Hermes docs at tag {h_tag}")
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
