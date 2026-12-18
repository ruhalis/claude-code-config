#!/usr/bin/env bash
# Stop hook for this repo (wired in .claude/settings.json). In a cloud session,
# Claude can't stop until scripts/check.sh passes: exit 2 sends it back with the
# failures on stderr. Exit 1 would only show an error and let it stop.
#
# Local sessions skip it: hooks run outside any sandbox, and locally the
# orchestrator sends checks to the verifier. Project threads in claude.ai don't
# read .claude/settings.json at all; CI on the PR covers those.

[ "${CLAUDE_CODE_REMOTE:-}" = "true" ] || exit 0
cd "${CLAUDE_PROJECT_DIR:-.}" || { echo "on-stop: no project dir" >&2; exit 2; }

# Nothing of this session's to check: clean tree, HEAD already on origin/main.
if [ -z "$(git status --porcelain 2>/dev/null || echo x)" ] &&
   git merge-base --is-ancestor HEAD origin/main 2>/dev/null; then
    exit 0
fi

# One counter and log per project, so the test in check.sh can't touch a real run's.
key=$(pwd | cksum | cut -d' ' -f1)
log="${TMPDIR:-/tmp}/check-$key.log"
tries="${TMPDIR:-/tmp}/check-$key.tries"

if bash scripts/check.sh > "$log" 2>&1 < /dev/null; then
    rm -f "$tries"
    exit 0
fi

# Still failing after three tries: let Claude stop, and say so.
echo try >> "$tries"
if [ "$(wc -l < "$tries" | tr -d ' ')" -gt 3 ]; then
    rm -f "$tries"
    echo '{"systemMessage": "scripts/check.sh is still failing after three tries"}'
    exit 0
fi

echo "scripts/check.sh failed:" >&2
tail -n 80 "$log" | tail -c 8000 >&2
echo "If a check is wrong or you can't reach something, don't work around it. Say what's blocking you." >&2
# Keep stdout non-empty: an empty stdout with a "no such file" stderr reads as a missing script.
echo "Checks failed"
exit 2
