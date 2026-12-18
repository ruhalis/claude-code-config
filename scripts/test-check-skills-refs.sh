#!/usr/bin/env bash
# Cases for the project reference scan in scripts/check-skills.sh. Builds a fake
# ~/projects in a throwaway HOME, runs the scan on it and checks which references
# fail. Changes nothing outside its temp dir.
#
#   scripts/test-check-skills-refs.sh
#
# Exit 1 if a case is wrong.
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/refs-test.XXXXXX")"
trap 'rm -rf "$T"' EXIT
P="$T/projects"

put() {  # put <file under P> <text>
    mkdir -p "$(dirname "$P/$1")"
    printf '%s\n' "$2" > "$P/$1"
}

# must FAIL: stale paths
put aquila/docs/F.md        'see .claude/skills/isaac/SKILL.md'
put renee/CLAUDE.md         'see .claude/skills/led-animation/'
put other/ghost.md          'old ~/.claude/skills/ghost/x'
put other/missing.md        'old ~/.claude/skills/isaac/nope.py'
put aquila/figs/bad.md      'run `~/.claude/skills/anatomy/nope.mjs`'
# must pass: anatomy is installed by hand, not in core/skills
put aquila/figs/README.md   'uses ~/.claude/skills/anatomy and ~/.claude/skills/anatomy/kit/'
# skipped: worktrees and backups repeat files the scan already reads
put aquila/.claude/worktrees/wt/docs/F.md 'see .claude/skills/isaac/SKILL.md'
put aquila/diploma/backups/old/README.md  'see .claude/skills/pcb-design/SKILL.md'
put other/backup/x.md                     'see .claude/skills/motor-bench/'
mkdir -p "$T/.claude/skills/anatomy/kit"

out="$(HOME="$T" "$REPO_DIR/scripts/check-skills.sh" --quiet --refs-root "$P" 2>&1)"
bad=0
expect() {  # expect <yes|no> <file>: whether a FAIL line names the file
    if printf '%s\n' "$out" | grep -q "FAIL: ~/projects/$2:"; then got=yes; else got=no; fi
    [ "$got" = "$1" ] || { echo "wrong: $2 failed=$got, wanted $1"; bad=1; }
}
expect yes aquila/docs/F.md
expect yes renee/CLAUDE.md
expect yes other/ghost.md
expect yes other/missing.md
expect yes aquila/figs/bad.md
expect no  aquila/figs/README.md
expect no  aquila/.claude/worktrees/wt/docs/F.md
expect no  aquila/diploma/backups/old/README.md
expect no  other/backup/x.md
printf '%s\n' "$out" | grep -q "5 of 7 skill paths" || { echo "wrong count line"; bad=1; }

# with anatomy not installed, its paths cannot be checked and pass
rm -rf "$T/.claude/skills/anatomy"
out="$(HOME="$T" "$REPO_DIR/scripts/check-skills.sh" --quiet --refs-root "$P" 2>&1)"
expect no aquila/figs/bad.md

if [ "$bad" = 1 ]; then
    printf '%s\n' "$out"
    exit 1
fi
echo "check-skills reference cases: ok"
