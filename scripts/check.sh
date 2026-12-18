#!/usr/bin/env bash
# The checks a change to this repo must pass before it is merged. CI runs this on
# every PR (.github/workflows/check.yml, Ubuntu and macOS), and the Stop hook in
# .claude/hooks/on-stop.sh runs it at the end of a cloud session. It runs from a
# fresh clone, changes nothing in the repo or in ~/.claude, and takes about 20 s.
#
#   scripts/check.sh
#
# Needs bash (3.2 is enough), git, jq and python3. Checks:
#   shell      every tracked shell script passes bash -n
#   json       every tracked JSON file parses
#   connectors no tracked settings file sets disableClaudeAiConnectors (the
#              scheduled claude -p jobs in ~/projects/renee need the connectors)
#   skills     scripts/check-skills.sh --quiet --no-refs
#   isaac      the isaac skill's checker tests
#   pcb        the pcb-design skill's offline self-test
#   install    install.sh claude into a throwaway HOME, then scripts/bench.sh
#              (static) against that install: links, merged settings, the deny
#              list, agent pins and the guard hook's synthetic cases
#   stop-hook  .claude/hooks/on-stop.sh exits 0 on a pass and outside the cloud,
#              2 on a failure, and lets Claude stop after three failed tries
#
# Left to run by hand: scripts/bench.sh --live (headless claude -p sessions, API
# cost) and the agent-rows mod tests (they need Claude Code's mod test runner).
#
# Prints PASS or FAIL per check, the output of each failure, then the list of
# failures. Exit 1 if any check failed.
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_DIR" || exit 1
WORK="$(mktemp -d "${TMPDIR:-/tmp}/repo-check.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

FAILED=""
run() {  # run <name> <command...>: PASS when the command exits 0
    local name="$1" out="$WORK/$1.out"; shift
    if "$@" > "$out" 2>&1 < /dev/null; then
        printf 'PASS  %s\n' "$name"
    else
        printf 'FAIL  %s\n' "$name"
        tail -n 40 "$out" | sed 's/^/      /'
        FAILED="$FAILED $name"
    fi
}

for tool in git jq python3; do
    command -v "$tool" >/dev/null 2>&1 || { echo "check.sh needs $tool" >&2; exit 1; }
done

shell_syntax() {
    local f bad=0
    while IFS= read -r f; do
        case "$f" in
            *.sh) ;;
            *) head -n 1 "$f" | grep -qE '^#!.*(bash|/sh)' || continue ;;
        esac
        bash -n "$f" || { echo "bash -n failed: $f"; bad=1; }
    done < <(git ls-files)
    return $bad
}

json_parses() {
    local f bad=0
    while IFS= read -r f; do
        jq -e . "$f" > /dev/null || { echo "invalid JSON: $f"; bad=1; }
    done < <(git ls-files '*.json')
    return $bad
}

no_connector_kill_switch() {
    local hits
    hits=$(git ls-files '*.json' | xargs grep -l '"disableClaudeAiConnectors"' 2>/dev/null)
    [ -z "$hits" ] || { echo "sets disableClaudeAiConnectors: $hits"; return 1; }
}

install_and_bench() {
    local home="$WORK/home"
    mkdir -p "$home"
    HOME="$home" ./install.sh claude || { echo "install.sh claude failed"; return 1; }
    HOME="$home" scripts/bench.sh
}

stop_hook() {
    local hook="$REPO_DIR/.claude/hooks/on-stop.sh" proj="$WORK/stop-proj" rc i
    mkdir -p "$proj/scripts"
    expect() {  # expect <code> <remote> <label>
        CLAUDE_CODE_REMOTE="$2" CLAUDE_PROJECT_DIR="$proj" TMPDIR="$WORK" bash "$hook" > "$WORK/stop.out" 2> "$WORK/stop.err" < /dev/null
        rc=$?
        [ "$rc" = "$1" ] || { echo "$3: exit $rc, wanted $1"; cat "$WORK/stop.err"; return 1; }
    }
    printf 'exit 1\n' > "$proj/scripts/check.sh"
    expect 0 "" "outside the cloud, a failing check" || return 1
    printf 'echo ok\n' > "$proj/scripts/check.sh"
    expect 0 true "passing check" || return 1
    printf 'echo "fixture-failure" >&2; exit 1\n' > "$proj/scripts/check.sh"
    for i in 1 2 3; do
        expect 2 true "failing check, try $i" || return 1
        grep -q fixture-failure "$WORK/stop.err" || { echo "try $i: the failure output is not on stderr"; return 1; }
    done
    expect 0 true "fourth failed try" || return 1
    grep -q systemMessage "$WORK/stop.out" || { echo "fourth try: no systemMessage"; return 1; }
}

run shell      shell_syntax
run json       json_parses
run connectors no_connector_kill_switch
run skills     scripts/check-skills.sh --quiet --no-refs
run isaac      python3 core/skills/isaac/scripts/test_check_isaac_code.py
run pcb        bash core/skills/pcb-design/scripts/selftest.sh
run install    install_and_bench
run stop-hook  stop_hook

if [ -n "$FAILED" ]; then
    echo
    echo "Failed:$FAILED"
    exit 1
fi
echo
echo "All checks passed."
