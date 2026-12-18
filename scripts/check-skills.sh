#!/usr/bin/env bash
# Lint the skills in core/skills. Needs only bash and
# python3's standard library, and changes no file.
#
#   scripts/check-skills.sh                   every skill, then the project references
#   scripts/check-skills.sh esp-idf isaac     just these skills (references too)
#   scripts/check-skills.sh --quiet           only the problems, then a summary line
#   scripts/check-skills.sh --no-refs         skip the project reference scan
#   scripts/check-skills.sh --refs-root DIR   scan DIR instead of ~/projects
#
# A skill FAILs on:
#   - frontmatter outside the Agent Skills spec: a key other than name, description,
#     license, compatibility, metadata, allowed-tools (and Claude Code's
#     disable-model-invocation); a name that is not
#     ^[a-z0-9]+(-[a-z0-9]+)*$, is over 64 chars or is not the directory name; a
#     description that is empty, over 1024 chars, or holds < or > (skill-creator's
#     packager rejects those); compatibility over 500 chars; a metadata value that
#     is not a string; a plain value YAML would misread (": " or " #" inside)
#   - more than one SKILL.md
#   - a *.sh that fails bash -n, or a *.py that does not parse (neither is run)
#   - a scripts/*.py using argparse whose --help does not exit 0, or a scripts/*.sh
#     with a "usage:" line whose --help does not print it. These run in an empty
#     temp dir; a script with neither is only syntax-checked, never run.
#   - a bundled path SKILL.md names that does not exist: ${CLAUDE_SKILL_DIR}/<path>,
#     a backticked scripts/, references/, reference/, templates/ or assets/ path
#     when the skill has that directory, or the first column of a | File | table
#   - a file a script reads as ${SKILL_DIR}/<file> (the version pins) that is missing
#   - a skill that is a symlink to nothing, or to a file, or that is (or links into) a
#     submodule .gitmodules names that is not fetched (an empty folder); such a skill is
#     not otherwise checked, and the summary names the fix: git submodule update --init
# and warns, without failing, on __pycache__, *.pyc or .DS_Store inside a skill.
#
# Then the skill paths in the *.md files under ~/projects must resolve, since other
# repos call bundled scripts by those paths (skipped: this repo's dated reports/ and
# research_notes/, any backups/ or backup/ folder, and Claude Code's worktrees in
# .claude/worktrees/, which repeat files the scan already reads):
#   - ~/.claude/skills/<name>/<path> in core/skills. A skill installed by hand rather
#     than by this repo (HAND_INSTALLED: anatomy, a pinned clone; README, anatomy)
#     resolves in ~/.claude/skills/<name> instead, and only its <path> is checked
#     there; with the skill not installed, its paths are taken as valid.
#   - a project path .claude/skills/<name>/<path> to a skill in core/skills FAILs
#     unless the project holds that skill itself: every skill here is installed
#     globally, so the path is ~/.claude/skills/<name>/<path>. (Until 2026-12-10
#     some skills were linked into projects as <project>/.claude/skills/<name>.)
#     A project path to a skill this repo doesn't have is the project's own; skipped.
#
# On a full run (no skill names given) the plugin catalog, .claude-plugin/marketplace.json,
# is checked against what claude.ai's marketplace sync accepts, which is stricter than
# Claude Code. For each entry with a relative source: the source may not be the repo
# root (the whole repo would be the plugin, adapters/ included); the plugin folder needs
# .claude-plugin/plugin.json of the entry's name unless the entry sets "strict": false
# ("requires .claude-plugin/plugin.json or a top-level SKILL.md"); every skill path it
# lists or finds in its skills/ folder must hold SKILL.md, and every agent it lists or
# finds in agents/ must have strict-YAML frontmatter (an unquoted ': ' fails). A
# git-tracked skill in core/skills or agent in core/agents that no plugin holds FAILs,
# so a new skill reaches the claude.ai account too. Paths inside a submodule that is
# not fetched are left to the skill checks above.
#
# Exit 1 if anything failed.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export REPO_DIR

exec python3 - "$@" <<'PY'
import argparse
import ast
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(os.environ["REPO_DIR"])
SKILLS = REPO / "core" / "skills"
HOME = Path.home()
SPEC_KEYS = ["name", "description", "license", "compatibility", "metadata", "allowed-tools"]
# Claude Code's own keys, allowed because these skills are for Claude Code only.
CLAUDE_KEYS = ["disable-model-invocation"]
NAME_RE = re.compile(r"[a-z0-9]+(-[a-z0-9]+)*")
NOT_PACKAGED = {"__pycache__", "node_modules"}

ap = argparse.ArgumentParser(prog="check-skills.sh", description="Lint core/skills.")
ap.add_argument("skills", nargs="*", help="skill directory names (default: all)")
ap.add_argument("-q", "--quiet", action="store_true", help="print only problems and a summary")
ap.add_argument("--no-refs", action="store_true", help="skip the project reference scan")
ap.add_argument("--refs-root", default=str(HOME / "projects"), help="default: ~/projects")
args = ap.parse_args()


def tilde(p):
    s = str(p)
    return "~" + s[len(str(HOME)):] if s == str(HOME) or s.startswith(str(HOME) + os.sep) else s


# ---- a YAML subset: enough for SKILL.md frontmatter, not a YAML parser ----

KEY_RE = re.compile(r"([^\s:#][^:]*?)\s*:(?:\s+(.*))?$")
NOT_STR = [  # plain values YAML reads as something other than a string
    ("null", r"~|null|Null|NULL"),
    ("bool", r"true|True|TRUE|false|False|FALSE|yes|Yes|YES|no|No|NO|on|On|ON|off|Off|OFF"),
    ("int", r"[-+]?[0-9][0-9_]*|0o[0-7]+|0x[0-9a-fA-F]+"),
    ("float", r"[-+]?([0-9][0-9_]*)?\.[0-9][0-9_]*([eE][-+]?[0-9]+)?|[-+]?[0-9][0-9_]*\."
              r"|[-+]?\.(inf|Inf|INF)|\.(nan|NaN|NAN)"),
    ("date", r"[0-9]{4}-[0-9]{1,2}-[0-9]{1,2}([Tt ].*)?"),
]


def dedent(lines):
    ind = min(len(l) - len(l.lstrip()) for l in lines if l.strip())
    return [l[ind:] for l in lines]


def node(first, cont):
    """(value, type) for the text after 'key:' plus its indented continuation lines."""
    if first == "":
        if not any(l.strip() for l in cont):
            return None, "null"
        lines = dedent(cont)
        head = next(l for l in lines if l.strip())
        if head.startswith("- ") or head.strip() == "-":
            return lines, "list"
        return mapping(lines), "map"
    if first[0] in "|>":
        if not re.fullmatch(r"[|>]([-+]?[1-9]?|[1-9][-+])(\s+#.*)?", first):
            raise ValueError(f"bad block scalar header {first!r}")
        lines = dedent(cont) if any(l.strip() for l in cont) else []
        text = "\n".join(lines)
        if first[0] == ">":
            text = re.sub(r"(?<=[^\n])\n(?=[^\n])", " ", text)
        return text.rstrip("\n"), "str"
    text = " ".join(x for x in [first] + [l.strip() for l in cont] if x)
    m = re.fullmatch(r'"((?:[^"\\]|\\.)*)"\s*(#.*)?', text)
    if m:
        esc = {"n": "\n", "t": "\t"}
        return re.sub(r"\\(.)", lambda e: esc.get(e.group(1), e.group(1)), m.group(1)), "str"
    m = re.fullmatch(r"'((?:[^']|'')*)'\s*(#.*)?", text)
    if m:
        return m.group(1).replace("''", "'"), "str"
    if text[0] in "\"'":
        raise ValueError("quoted value does not end with its quote")
    if text[0] == "[":
        return text, "list"
    if text[0] == "{":
        return text, "map"
    if text[0] in "&*!%@`":
        raise ValueError(f"a plain value cannot start with {text[0]}; quote it")
    if ": " in text or text.endswith(":"):
        raise ValueError("plain value holds ': ', which YAML reads as a nested key; quote it or use >")
    if " #" in text:
        raise ValueError("plain value holds ' #', which YAML reads as a comment; quote it")
    for typ, rx in NOT_STR:
        if re.fullmatch(rx, text):
            return text, typ
    return text, "str"


def mapping(lines):
    out, i = {}, 0
    while i < len(lines):
        line = lines[i]
        if not line.strip() or line.lstrip().startswith("#"):
            i += 1
            continue
        if line[0] in " \t":
            raise ValueError(f"unexpected indentation at {line.strip()[:40]!r}")
        m = KEY_RE.match(line)
        if not m:
            raise ValueError(f"not 'key: value': {line.strip()[:40]!r}")
        key, first = m.group(1), (m.group(2) or "").strip()
        j = i + 1
        while j < len(lines) and (not lines[j].strip() or lines[j][0] in " \t"):
            j += 1
        if key in out:
            raise ValueError(f"duplicate key {key}")
        try:
            out[key] = node(first, lines[i + 1:j])
        except ValueError as e:
            raise ValueError(f"{key}: {e}") from None
        i = j
    return out


def frontmatter(text):
    lines = text.split("\n")
    if lines[0].rstrip() != "---":
        raise ValueError("SKILL.md does not open with a --- line")
    end = next((i for i in range(1, len(lines)) if lines[i].rstrip() == "---"), None)
    if end is None:
        raise ValueError("no closing --- line")
    return mapping(lines[1:end])


# ---- per-skill checks ----

def packaged(rel):
    """True if skill-creator's packager would include rel."""
    if any(p in NOT_PACKAGED for p in rel.parts[:-1]):
        return False
    return not (len(rel.parts) > 1 and rel.parts[0] == "evals")


def check_frontmatter(skill, text, fail):
    try:
        fm = frontmatter(text)
    except ValueError as e:
        fail(f"frontmatter: {e}")
        return
    for key in fm:
        if key not in SPEC_KEYS + CLAUDE_KEYS:
            fail(f"frontmatter: {key} is not a spec key (allowed: {', '.join(SPEC_KEYS + CLAUDE_KEYS)})")
    for key in ("name", "description"):
        if key not in fm:
            fail(f"frontmatter: no {key}")
    for key in ("name", "description", "license", "compatibility", "allowed-tools"):
        if key in fm and fm[key][1] != "str":
            fail(f"frontmatter: {key} must be a string, YAML reads it as {fm[key][1]}")
    name = fm.get("name", (None, ""))[0]
    if isinstance(name, str):
        if not NAME_RE.fullmatch(name) or len(name) > 64:
            fail(f"frontmatter: name {name!r} is not lowercase-hyphenated or is over 64 chars")
        if name != skill:
            fail(f"frontmatter: name {name!r} is not the directory name {skill!r}")
    desc = fm.get("description", (None, ""))[0]
    if isinstance(desc, str):
        n = len(desc.strip())
        if not 1 <= n <= 1024:
            fail(f"frontmatter: description is {n} chars (1-1024)")
        if "<" in desc or ">" in desc:
            fail("frontmatter: description holds < or >, which skill-creator's packager rejects")
    comp = fm.get("compatibility", (None, ""))[0]
    if isinstance(comp, str) and not 1 <= len(comp.strip()) <= 500:
        fail(f"frontmatter: compatibility is {len(comp.strip())} chars (1-500)")
    if "metadata" in fm:
        value, typ = fm["metadata"]
        if typ != "map":
            fail(f"frontmatter: metadata must be a string-to-string map, YAML reads it as {typ}")
        else:
            for k, (_, t) in value.items():
                if t != "str":
                    fail(f"frontmatter: metadata.{k} is {t}, must be a string (quote it)")


def bundled_paths(root, text):
    """Paths relative to the skill directory that SKILL.md names."""
    found = re.findall(r"\$\{CLAUDE_SKILL_DIR\}/([\w./-]+)", text)
    fence = table = False
    for line in text.split("\n"):
        s = line.strip()
        if s.startswith("```") or s.startswith("~~~"):
            fence = not fence
            continue
        if fence:
            continue
        if s.startswith("|"):
            first = s.strip("|").split("|")[0].strip()
            if re.fullmatch(r"Files?", first):
                table = True
            elif table and re.fullmatch(r"`[^`\s<>*]+`", first):
                found.append(first[1:-1])
        else:
            table = False
        # only for dirs the skill has: `reference/x.js` may be a project path
        found += [p for p in re.findall(r"`((?:scripts|references|reference|templates|assets)/[^`\s<>*]+)`", line)
                  if (root / p.split("/")[0]).is_dir()]
    return sorted({p.rstrip(".,;:") for p in found})


def run(cmd, cwd):
    env = dict(os.environ, PYTHONDONTWRITEBYTECODE="1")
    try:
        r = subprocess.run(cmd, cwd=cwd, env=env, stdin=subprocess.DEVNULL,
                           capture_output=True, text=True, timeout=20)
        return r.returncode, r.stdout + r.stderr
    except subprocess.TimeoutExpired:
        return None, "timed out after 20 s"


def check_skill(skill, root):
    """-> (status, summary, [(level, message)])"""
    problems = []
    fail = lambda m: problems.append(("FAIL", m))
    warn = lambda m: problems.append(("warn", m))
    md = root / "SKILL.md"
    if not md.is_file():
        fail("no SKILL.md")
        return "FAIL", "", problems
    text = md.read_text(errors="replace")
    check_frontmatter(skill, text, fail)

    files = sorted(p for p in root.rglob("*") if p.is_file())
    rels = [p.relative_to(root) for p in files]
    extra = [r for r in rels if r.name == "SKILL.md" and packaged(r) and r != Path("SKILL.md")]
    if extra:
        fail(f"more than one SKILL.md: {', '.join(map(str, extra))}")

    parsed = 0
    for p, r in zip(files, rels):
        if not packaged(r):
            continue
        if p.suffix == ".sh":
            code, out = run(["bash", "-n", str(p)], root)
            parsed += 1
            if code != 0:
                fail(f"{r}: bash -n: {out.strip().splitlines()[0] if out.strip() else code}")
        elif p.suffix == ".py":
            parsed += 1
            try:
                ast.parse(p.read_bytes(), filename=str(r))
            except SyntaxError as e:
                fail(f"{r}:{e.lineno}: does not parse: {e.msg}")

    helped = 0
    scripts = root / "scripts"
    with tempfile.TemporaryDirectory() as tmp:
        for p in sorted(scripts.glob("*")) if scripts.is_dir() else []:
            if not p.is_file():
                continue
            src = p.read_text(errors="replace")
            if p.suffix == ".py" and "argparse" in src:
                code, out = run([sys.executable, "-B", str(p), "--help"], tmp)
                helped += 1
                if code != 0:
                    tail = out.strip()[-120:]
                    fail(f"scripts/{p.name} --help exited {code}" + (f": {tail}" if tail else ""))
            elif p.suffix == ".sh" and re.search(r"\busage:", src, re.I):
                code, out = run(["bash", str(p), "--help"], tmp)
                helped += 1
                if not re.search(r"\busage:", out, re.I):
                    fail(f"scripts/{p.name} --help printed no usage: line (exit {code})")

    paths = bundled_paths(root, text)
    for rel in paths:
        if not (root / rel).exists():
            fail(f"SKILL.md names {rel}, which does not exist")

    pins = set()
    for p in sorted(scripts.glob("*")) if scripts.is_dir() else []:
        if p.is_file():
            for rel in re.findall(r"\$\{?SKILL_DIR\}?/([\w.-][\w./-]*)", p.read_text(errors="replace")):
                pins.add(rel)
                if not (root / rel).exists():
                    fail(f"scripts/{p.name} reads {rel}, which does not exist")

    for p, r in zip(files, rels):
        if p.name == ".DS_Store" or (p.suffix == ".pyc" and "__pycache__" not in r.parts):
            warn(f"stray {r} (git skips it; safe to delete)")
    for d in sorted(root.rglob("__pycache__")):
        warn(f"stray {d.relative_to(root)}/ (git skips it; safe to delete)")

    summary = f"{parsed} files parsed, {helped} --help runs, {len(paths)} bundled paths, {len(pins)} read by scripts"
    status = "FAIL" if any(l == "FAIL" for l, _ in problems) else "warn" if problems else "ok"
    return status, summary, problems


# ---- references from other repos ----

# group 1: what comes before .claude/skills/ on the same path (empty for a relative path)
REF_RE = re.compile(r"((?:[^\s`'\"()\[\]<>|,;]*/)?)\.claude/skills/([\w.-]+)((?:/[\w.@+-]*)*)")
# a home form ending the prefix, after whatever stands in front of it: SCRIPT=~/, --x=$HOME/, **~/, $PATH:~/
HOME_RE = re.compile(r"(?:(?:^|(?<=[^\w./~-]))(?:~|/Users/[^/]+|/home/[^/]+)|\$HOME|\$\{HOME\})/$")
# a project path ending the prefix, absolute or from home: ~/p/, $HOME/p/, ${HOME}/p/, /Users/me/p/, --x=~/p/
PROJ_RE = re.compile(r"(?:^|(?<=[^\w./~-]))((?:~|\$HOME|\$\{HOME\})?/.+)$")
PRUNE = {".git", "node_modules", ".venv", "venv", "__pycache__", "build", "managed_components"}
PRUNE_PATHS = {REPO / "reports", REPO / "research_notes"}  # dated notes, not live references
PRUNE_COPIES = {"backups", "backup"}  # dated copies of files the scan reads in place
# Global skills this repo does not hold: installed by hand into ~/.claude/skills/<name>.
HAND_INSTALLED = {"anatomy"}  # a pinned clone of wheresryan22/anatomy (README, anatomy)


def pruned(dirpath, d):
    """True for a folder the reference scan skips."""
    if d in PRUNE or d in PRUNE_COPIES or Path(dirpath, d) in PRUNE_PATHS:
        return True
    # Claude Code's worktrees, <project>/.claude/worktrees/<name>: checkouts of the project
    return d == "worktrees" and os.path.basename(dirpath) == ".claude"


def scan_refs(root, names):
    ok, bad = 0, []
    files = set()
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = sorted(d for d in dirnames if not pruned(dirpath, d))
        for fn in sorted(filenames):
            if not fn.endswith(".md"):
                continue
            p = Path(dirpath) / fn
            try:
                lines = p.read_text(errors="replace").split("\n")
            except OSError:
                continue
            for n, line in enumerate(lines, 1):
                for m in REF_RE.finditer(line):
                    prefix, name, rest = m.groups()
                    ref = m.group(0).rstrip(".")
                    rest = rest.rstrip(".").strip("/")
                    if name.startswith(".") or name == "synced":
                        continue
                    at = f"{tilde(p)}:{n} {ref}"
                    if HOME_RE.search(prefix):  # the global skills folder
                        if name in HAND_INSTALLED and name not in names:
                            files.add(p)
                            inst = HOME / ".claude" / "skills" / name
                            if rest and inst.is_dir() and not (inst / rest).exists():
                                bad.append(f"{at}: no {rest} in {tilde(inst)}")
                            else:
                                ok += 1
                            continue
                        if name not in names:
                            bad.append(f"{at}: no core/skills/{name}")
                            continue
                    elif name in names:  # a project's own skills folder, naming a skill of this repo
                        # the project: the path's own prefix, else the top folder of the file under the
                        # scan root; unknown for a shell expression such as $(git rev-parse ...)/.
                        # This repo's files describe the layout and name no project.
                        pm = PROJ_RE.search(prefix)
                        proj = (Path(os.path.expanduser(re.sub(r"^\$(?:HOME|\{HOME\})(?=/)", "~", pm.group(1)).rstrip("/")))
                                if pm else root / p.relative_to(root).parts[0] if not prefix else None)
                        if proj is None or not proj.is_dir() or proj.resolve() == REPO.resolve():
                            continue
                        own = proj / ".claude" / "skills" / name
                        if own.exists() and not str(own.resolve()).startswith(str(REPO.resolve()) + os.sep):
                            continue  # the project's own skill of the same name
                        bad.append(f"{at}: {name} is a global skill, linked only as ~/.claude/skills/{name}/; "
                                   f"use that path")
                        continue
                    else:
                        continue  # the project's own skill, not this repo's
                    files.add(p)
                    base = SKILLS / name
                    if rest and not (base / rest).exists():
                        bad.append(f"{at}: no {rest} in {base.relative_to(REPO)}")
                    else:
                        ok += 1
    return ok, bad, len(files)


# ---- main ----

def skill_dirs(base):
    """Skill folders, and every symlink beside them, dangling or not: a link that points at
    nothing is a skill that will not load, so it must reach check_link, not vanish."""
    if not base.is_dir():
        return {}
    return {d.name: d for d in base.iterdir() if (d.is_dir() or d.is_symlink()) and not d.name.startswith(".")}


def submodules():
    """.gitmodules paths -> fetched?  An unfetched submodule is an empty folder (a clone
    without --recurse-submodules) or none at all (a download of the repo as a zip)."""
    f = REPO / ".gitmodules"
    paths = re.findall(r"^\s*path\s*=\s*(.+?)\s*$", f.read_text(), re.M) if f.is_file() else []
    return {p: (REPO / p).is_dir() and any((REPO / p).iterdir()) for p in paths}


def in_submodule(path, subs):
    """The .gitmodules path that holds path (lexically, so a dangling link resolves too), or None."""
    target = Path(os.path.normpath(path))
    for sub in subs:
        if target == REPO / sub or (REPO / sub) in target.parents:
            return sub
    return None


FETCH = "git submodule update --init"


def check_link(root, subs):
    """FAIL lines for a skill that is a symlink to nothing or an unfetched submodule, else []."""
    sub = in_submodule(root, subs)
    if sub and not subs[sub]:
        return [("FAIL", f"submodule {sub} is not fetched")]
    if not root.is_symlink():
        return []
    dest = os.readlink(root)
    sub = in_submodule(root.parent / dest, subs)
    if sub and not subs[sub]:
        return [("FAIL", f"links into submodule {sub}, which is not fetched")]
    if not root.exists():
        return [("FAIL", f"links to {dest}, which does not exist (delete the link or fix its target)")]
    if not root.is_dir():
        return [("FAIL", f"links to {dest}, which is a file, not a skill folder")]
    return []


global_skills = skill_dirs(SKILLS)
roots = global_skills
chosen = args.skills or sorted(global_skills)
unknown = [s for s in chosen if s not in roots]
if unknown:
    sys.exit(f"check-skills: no core/skills/{unknown[0]}")

subs = submodules()
counts = {"ok": [], "warn": [], "FAIL": []}
for skill in chosen:
    problems = check_link(roots[skill], subs)
    if problems:
        status, summary = "FAIL", "not checked"
    else:
        status, summary, problems = check_skill(skill, roots[skill])
    counts[status].append(skill)
    if args.quiet and status == "ok":
        continue
    print(f"{status:<5} {skill:<24} {summary}")
    for level, msg in problems:
        print(f"        {level}: {msg}")

CATALOG = REPO / ".claude-plugin" / "marketplace.json"


def tracked(path):
    """True if git tracks path (a file, a folder with tracked files, a symlink or a submodule)."""
    out = subprocess.run(["git", "-C", str(REPO), "ls-files", "--", str(path.relative_to(REPO))],
                         capture_output=True, text=True)
    return out.returncode == 0 and bool(out.stdout.strip())


def check_catalog(subs):
    """FAIL messages for the plugin catalog. For each entry with a relative source: the
    plugin folder must hold .claude-plugin/plugin.json of the entry's name (unless
    "strict": false), may not be the repo root, and every skill and agent it lists, or
    finds in its skills/ and agents/ folders, must exist with strict-YAML frontmatter.
    Every tracked skill in core/skills and agent in core/agents must be in a plugin."""
    import json
    rel = CATALOG.relative_to(REPO)
    if not CATALOG.is_file():
        return [f"no {rel}"]
    try:
        cat = json.loads(CATALOG.read_text())
    except ValueError as e:
        return [f"{rel} does not parse: {e}"]
    listed = {"skills": set(), "agents": set()}
    bad = []
    for entry in cat.get("plugins", []):
        src, name = entry.get("source"), entry.get("name")
        if not isinstance(src, str) or not (src == "." or src.startswith("./")):
            continue
        root = (REPO / src).resolve()
        if root == REPO.resolve():
            bad.append(f"{name}: source {src!r} makes the whole repo the plugin; claude.ai then checks"
                       " adapters/ (hooks, bin/, a nested plugin) too. Point it at the plugin's folder")
            continue
        if not root.is_dir():
            bad.append(f"{name}: source {src} is not a folder")
            continue
        manifest = root / ".claude-plugin" / "plugin.json"
        mrel = manifest.relative_to(REPO)
        if entry.get("strict", True) is not False:
            if not manifest.is_file():
                bad.append(f"{name}: no {mrel}; claude.ai rejects a relative-source plugin without"
                           " one (or without \"strict\": false on the entry)")
            else:
                try:
                    mname = json.loads(manifest.read_text()).get("name")
                except ValueError as e:
                    mname = None
                    bad.append(f"{mrel} does not parse: {e}")
                if mname is not None and mname != name:
                    bad.append(f"{name}: {mrel} names {mname!r}")
        for key in listed:
            vals = entry.get(key)
            if vals is None:
                d = root / key
                paths = (sorted(x for x in d.iterdir() if x.is_dir()) if key == "skills"
                         else sorted(d.glob("*.md"))) if d.is_dir() else []
                items = [(str(x.relative_to(REPO)), x) for x in paths]
            else:
                items = [(v, root / v) for v in ([vals] if isinstance(vals, str) else vals)]
            for v, path in items:
                sub = in_submodule(path, subs)
                if sub and not subs[sub]:
                    continue
                if key == "skills" and not (path / "SKILL.md").is_file():
                    bad.append(f"{name}: {v} holds no SKILL.md")
                elif key == "agents" and not (path.is_file() and path.suffix == ".md"):
                    bad.append(f"{name}: {v} is not an agent .md file")
                else:
                    if key == "agents":
                        try:
                            frontmatter(path.read_text())
                        except ValueError as e:
                            bad.append(f"{name}: {v} frontmatter: {e}")
                    listed[key].add(path.resolve())
    for skill, sroot in sorted(global_skills.items()):
        if tracked(sroot) and sroot.exists() and sroot.resolve() not in listed["skills"]:
            bad.append(f"core/skills/{skill} is in no plugin; add it to a plugin in {rel}")
    for agent in sorted((REPO / "core" / "agents").glob("*.md")):
        if tracked(agent) and agent.resolve() not in listed["agents"]:
            bad.append(f"core/agents/{agent.name} is in no plugin; add it to a plugin in {rel}")
    return bad


if not args.skills:
    catalog_bad = check_catalog(subs)
    if catalog_bad:
        counts["FAIL"].append("plugin catalog")
        print(f"{'FAIL':<5} {'plugin catalog':<24} {len(catalog_bad)} problem{'s' if len(catalog_bad) > 1 else ''} in .claude-plugin/marketplace.json")
        for b in catalog_bad:
            print(f"        FAIL: {b}")
    elif not args.quiet:
        print(f"{'ok':<5} {'plugin catalog':<24} every tracked skill and agent is in a plugin")

refs_note = ""
if not args.no_refs:
    root = Path(args.refs_root).expanduser()
    if not root.is_dir():
        refs_note = f"; no {tilde(root)}, references not checked"
    else:
        ok, bad, nfiles = scan_refs(root, set(global_skills))
        if bad:
            counts["FAIL"].append("project refs")
            print(f"{'FAIL':<5} {'project refs':<24} {len(bad)} of {ok + len(bad)} skill paths under {tilde(root)} do not resolve")
            for b in bad:
                print(f"        FAIL: {b}")
        elif not args.quiet:
            print(f"{'ok':<5} {'project refs':<24} {ok} skill paths in {nfiles} files under {tilde(root)} resolve")
        refs_note = f"; project refs {'FAIL' if bad else 'ok'}"

# name each unfetched submodule a chosen skill needs once, with the fix, rather than per skill
needed = sorted({sub for s in chosen for sub in (in_submodule(roots[s], subs),
                 in_submodule(roots[s].parent / os.readlink(roots[s]), subs) if roots[s].is_symlink() else None)
                 if sub and not subs[sub]})
if needed:
    print(f"check-skills: {len(needed)} submodule{'s' if len(needed) > 1 else ''} not fetched; run: {FETCH} {' '.join(needed)}")

failed = [s for s in counts["FAIL"] if s not in ("project refs", "plugin catalog")]
catalog_note = "; plugin catalog FAIL" if "plugin catalog" in counts["FAIL"] else ""
print(f"check-skills: {len(chosen)} skill{'' if len(chosen) == 1 else 's'}, {len(counts['ok'])} ok, {len(counts['warn'])} warn, "
      f"{len(failed)} FAIL{' (' + ', '.join(failed) + ')' if failed else ''}{catalog_note}{refs_note}")
sys.exit(1 if counts["FAIL"] else 0)
PY
