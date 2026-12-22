#!/usr/bin/env bash
# Bench test for the installed Claude Code setup: does it behave the way
# adapters/claude/CLAUDE.md, the orchestrator output style and README.md claim?
#
#   scripts/bench.sh            static checks only (no API calls, a few seconds)
#   scripts/bench.sh --live     also run headless `claude -p` sessions (API cost,
#                               several minutes; needs `claude` logged in)
#   scripts/bench.sh --live --only L2,L5   run a subset of the live cases
#   scripts/bench.sh --keep     keep the live scratch dir for inspection
#
# Static: symlinks point into this repo (every skill globally, none left in a
# project), live settings carry the output style, the deny
# list, the cache TTL and the subagent env, the unpinned plugin marketplaces and
# Emil's own marketplace, and none of the removed plugins or retired hooks; every
# hook command exists; the status line is local-only; agent frontmatter pins the
# models and effort the docs say are valid; nothing sets or mentions the retired advisor;
# skills pass check-skills.sh;
# CLAUDE.md and the output style still carry the rules the setup depends on.
#
# Live (L*), each a fresh `claude -p` run in a throwaway git repo whose project
# CLAUDE.md holds a random sentinel word:
#   L1  user CLAUDE.md reaches the main session (it names the settings key never to set)
#   L2  project CLAUDE.md reaches the main session (it knows the sentinel)
#   L3  a general-purpose subagent also gets CLAUDE.md (knows the sentinel)
#   L4  the built-in Explore is denied: asked to use it, no Explore subagent starts
#   L5  no hook blocks `pytest` in the main session (marker file present)
#   L7  permissions.deny holds under bypassPermissions (`git clean -fd` blocked)
#   L8  model routing, from modelUsage of a haiku main session:
#       general-purpose + fast-executor -> a sonnet model, deep-reasoner -> opus
#   L9  the orchestrator output style reaches the main session (it names the
#       plugin whose tools the deny rules don't see and the agent that runs the
#       full suite)
# A logging hook (PreToolUse + SubagentStart) records every call with agent_id
# and agent_type into hook-input.log so each verdict has evidence.
#
# Exit 1 if any check failed.
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
LIVE=0; KEEP=0; ONLY=""
while [ $# -gt 0 ]; do
    case "$1" in
        --live) LIVE=1 ;;
        --keep) KEEP=1 ;;
        --only) ONLY="$2"; shift ;;
        -h|--help) sed -n '2,36p' "$0"; exit 0 ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
    shift
done

PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); printf '  PASS  %s\n' "$1"; }
bad()  { FAIL=$((FAIL+1)); printf '  FAIL  %s\n' "$1"; [ -z "${2:-}" ] || printf '        %s\n' "$2"; }
skip() { SKIP=$((SKIP+1)); printf '  SKIP  %s\n' "$1"; [ -z "${2:-}" ] || printf '        %s\n' "$2"; }
# check <label> <command...>: PASS when the command exits 0
check() { local label="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$label"; else bad "$label" "failed: $*"; fi; }

linked_to() {  # linked_to <link> <target>
    [ -L "$1" ] && [ "$(readlink "$1")" = "$2" ]
}
fm() {  # fm <agent.md> <key> -> frontmatter value
    awk -v k="$2" 'NR==1&&$0=="---"{f=1;next} f&&$0=="---"{exit} f&&index($0,k": ")==1{sub(k": ","");print;exit}' "$1"
}

echo "== Static checks (repo $REPO_DIR, config $CLAUDE_DIR)"

echo "-- tools"
check "jq installed (the settings merge and the status line need it)" command -v jq
if [ "$LIVE" = 1 ] || command -v claude >/dev/null 2>&1; then
    check "claude CLI installed" command -v claude
else
    skip "claude CLI installed" "only the live checks need it"
fi

echo "-- symlinks from install.sh"
check "~/.claude/CLAUDE.md -> adapters/claude/CLAUDE.md" linked_to "$CLAUDE_DIR/CLAUDE.md" "$REPO_DIR/adapters/claude/CLAUDE.md"
for a in deep-reasoner fast-executor implementer verifier; do
    check "~/.claude/agents/$a.md -> core/agents" linked_to "$CLAUDE_DIR/agents/$a.md" "$REPO_DIR/core/agents/$a.md"
done
for d in "$REPO_DIR"/core/skills/*/; do
    n=$(basename "$d")
    check "~/.claude/skills/$n -> core/skills" linked_to "$CLAUDE_DIR/skills/$n" "${d%/}"
done
# Skills that were linked only into projects until 2026-12-10 are global now;
# install.sh's clear_project_skill_links removes the old project links, which
# point into core/optional-skills/ and dangle.
stale=""
for e in "$HOME"/projects/*/.claude/skills/* "$HOME"/projects/*/.claude/skills/.[!.]*; do
    [ -L "$e" ] || continue
    case "$(readlink "$e")" in "$REPO_DIR"/core/optional-skills/*) stale+="$e " ;; esac
done
if [ -z "$stale" ]; then ok "no project skill link left from the optional tier"
else bad "no project skill link left from the optional tier (install.sh removes them)" "left: ${stale% }"; fi
# Retired hooks (2026-11-27, 2026-12-03 and 2026-12-18); install.sh deletes their leftover links and stubs.
for old in guard-kicad-edit.sh guard-git-write.sh guard-main-session.sh; do
    if [ -e "$CLAUDE_DIR/hooks/$old" ] || [ -L "$CLAUDE_DIR/hooks/$old" ]; then
        bad "retired $old is gone" "still at $CLAUDE_DIR/hooks/$old (re-run install.sh)"
    else
        ok "retired $old is gone"
    fi
done
check "~/.claude/output-styles/orchestrator.md -> adapters/claude/output-styles" linked_to "$CLAUDE_DIR/output-styles/orchestrator.md" "$REPO_DIR/adapters/claude/output-styles/orchestrator.md"

echo "-- status line"
SL="$REPO_DIR/adapters/claude/statusline.sh"
check "~/.claude/statusline.sh -> adapters/claude/statusline.sh" linked_to "$CLAUDE_DIR/statusline.sh" "$SL"
check "status line is executable" test -x "$SL"
check "status line passes bash -n" bash -n "$SL"
one_line() { local o; o=$(printf '%s' "$1" | "$SL"); [ -n "$o" ] && [ "$(printf '%s\n' "$o" | wc -l | tr -d ' ')" = 1 ]; }
now=$(date +%s)
SL_JSON=$(jq -nc --arg cwd "$REPO_DIR" --argjson t "$now" '{model:{display_name:"Opus"},effort:{level:"high"},cwd:$cwd,context_window:{used_percentage:42.7},rate_limits:{five_hour:{used_percentage:12,resets_at:($t+3600)},seven_day:{used_percentage:30.2,resets_at:($t+86400)}}}')
check "status line prints one line for a full sample" one_line "$SL_JSON"
check "status line shows how close compaction is when the auto-compact window is smaller than the context window" \
    bash -c "printf '%s' '{\"context_window\":{\"context_window_size\":1000000,\"used_percentage\":90,\"current_usage\":{\"input_tokens\":330000}}}' | '$SL' | grep -q 'to compact'"
check "status line prints one line for {}" one_line '{}'
check "status line makes no network call and reads no credential (no curl, security, oauth)" bash -c "! grep -qiE 'curl|security |oauth' '$SL'"

echo "-- settings"
LIVE_S="$CLAUDE_DIR/settings.json"; REPO_S="$REPO_DIR/adapters/claude/settings.json"
check "repo settings.json is valid JSON" jq -e . "$REPO_S"
check "live settings.json is valid JSON" jq -e . "$LIVE_S"
for f in "$REPO_S" "$LIVE_S"; do
    tag=$([ "$f" = "$REPO_S" ] && echo repo || echo live)
    check "$tag: no hook runs the removed guard-main-session.sh" jq -e '[.. | .command? // empty | strings | select(test("guard-main-session"))] | length == 0' "$f"
    check "$tag: no hook runs the removed guard-git-write.sh" jq -e '[.. | .command? // empty | strings | select(test("guard-git-write"))] | length == 0' "$f"
    check "$tag: no hook runs the removed guard-kicad-edit.sh" jq -e '[.. | .command? // empty | strings | select(test("guard-kicad-edit"))] | length == 0' "$f"
    check "$tag: permissions.deny covers plain git clean -f in any flag order" \
        jq -e '.permissions.deny as $d | ["Bash(git clean -f)","Bash(git clean -f *)","Bash(git clean -*f*)","Bash(git -C * clean -*f*)"] | all(. as $r | $d | index($r) != null)' "$f"
    check "$tag: permissions.deny covers force push, reset --hard, clean -fd, rm -rf / and the sweeping git add forms" \
        jq -e '.permissions.deny as $d | ["Bash(git push --force *)","Bash(git reset --hard *)","Bash(git clean -fd *)","Bash(rm -rf /)","Bash(git add -A *)","Bash(git add --all *)","Bash(git add -u *)","Bash(git add --update *)","Bash(git add .)","Bash(git add . *)"] | all(. as $r | $d | index($r) != null)' "$f"
    check "$tag: permissions.deny covers the other ways to drop uncommitted work (--hard anywhere, checkout --/./-f, switch -f, restore, stash drop/clear)" \
        jq -e '.permissions.deny as $d | ["Bash(git * --hard*)","Bash(git checkout -- *)","Bash(git checkout .)","Bash(git checkout * -- *)","Bash(git checkout -f*)","Bash(git switch -f*)","Bash(git switch --discard-changes*)","Bash(git restore *)","Bash(git stash drop*)","Bash(git stash clear*)"] | all(. as $r | $d | index($r) != null)' "$f"
    check "$tag: permissions.deny keeps .env files and home-folder keys out of Read" \
        jq -e '.permissions.deny as $d | ["Read(.env)","Read(.env.*)","Read(~/**/.env)","Read(~/.ssh/**)","Read(~/.aws/**)","Read(~/.config/gh/**)"] | all(. as $r | $d | index($r) != null)' "$f"
    check "$tag: no settings file sets disableClaudeAiConnectors" jq -e 'has("disableClaudeAiConnectors") | not' "$f"
    check "$tag: every autoMode list keeps \$defaults (a list without it replaces the built-in rules)" \
        jq -e '(.autoMode // {}) | [.environment, .allow, .soft_deny, .hard_deny | select(. != null) | index("$defaults") != null] | all' "$f"
    check "$tag: permissions.deny no longer blocks commit or plain push" \
        jq -e '.permissions.deny | (index("Bash(git commit *)") == null) and (index("Bash(git push *)") == null)' "$f"
    check "$tag: permissions.deny keeps text-to-cad's pcb skill out" jq -e '.permissions.deny | index("Skill(text-to-cad:pcb)") != null' "$f"
    check "$tag: permissions.deny removes the built-in Explore agent" jq -e '.permissions.deny | index("Agent(Explore)") != null' "$f"
    check "$tag: no kicad-happy or rea plugin or marketplace" \
        jq -e '([(.enabledPlugins // {}) | keys[] | split("@")[0]] + ((.extraKnownMarketplaces // {}) | keys)) | any(IN("kicad-happy","rea")) | not' "$f"
    check "$tag: cloudflare, impeccable, taste-skill and runpod follow their authors (no ref, autoUpdate on)" \
        jq -e '.extraKnownMarketplaces as $m | ["cloudflare","impeccable","taste-skill","runpod"] | all(. as $k | $m[$k].source.ref == null and $m[$k].autoUpdate == true)' "$f"
    check "$tag: Emil's skills come from his own marketplace, with auto-update" \
        jq -e '.extraKnownMarketplaces.emilkowalski.source.repo == "emilkowalski/skills" and .extraKnownMarketplaces.emilkowalski.autoUpdate == true and .enabledPlugins["emil@emilkowalski"] == true' "$f"
    check "$tag: no permission rule for the removed plugins" \
        jq -e '[(.permissions // {}) | .allow?, .ask?, .deny? | .[]? | select(test("plugin_rea_|kicad-happy"))] | length == 0' "$f"
    check "$tag: desktop-commander's eight writing tools are on ask (the Bash deny rules don't see them)" \
        jq -e '[(.permissions.ask // [])[] | select(startswith("mcp__plugin_desktop-commander_desktop-commander__"))] | length == 8' "$f"
    check "$tag: outputStyle is orchestrator" jq -e '.outputStyle=="orchestrator"' "$f"
    check "$tag: statusLine runs ~/.claude/statusline.sh" jq -e '.statusLine.command=="~/.claude/statusline.sh"' "$f"
    check "$tag: subagentPromptCacheTtl is 1h" jq -e '.subagentPromptCacheTtl=="1h"' "$f"
    check "$tag: env.CLAUDE_CODE_SUBAGENT_MODEL is sonnet" jq -e '.env.CLAUDE_CODE_SUBAGENT_MODEL=="sonnet"' "$f"
    check "$tag: CLAUDE_CODE_SUBAGENT_MODEL_FORCE is not set (it would override the pins)" \
        jq -e '(.env.CLAUDE_CODE_SUBAGENT_MODEL_FORCE // "") != "1"' "$f"
    check "$tag: advisorModel is not set (Claude Code turns the advisor off on 2027-01-05)" jq -e 'has("advisorModel") | not' "$f"
done
# These outrank the repo: the variable overrides every agent's effort, and a full model ID or an
# ANTHROPIC_DEFAULT_*_MODEL keeps a session on an old version when the aliases move on.
check "live: env.CLAUDE_CODE_EFFORT_LEVEL is not set (it would override the agents' effort)" jq -e '.env.CLAUDE_CODE_EFFORT_LEVEL == null' "$LIVE_S"
pins=$(jq -r '((.model // "") | select(test("^claude-")) | "model=" + .), (.env // {} | to_entries[] | select(.key | test("^ANTHROPIC_DEFAULT_.*_MODEL$")) | "\(.key)=\(.value)")' "$LIVE_S" 2>/dev/null | tr '\n' ' ')
[ -z "$pins" ] || printf '  NOTE  live settings pin a model version, so opus or sonnet may not mean the newest one: %s\n' "$pins"
# every hook command that is a path must exist: a missing script under onFailure: block stops every call
hook_paths_exist() {
    local c miss=""
    while IFS= read -r c; do
        c="${c%% *}"; c="${c/#\~/$HOME}"; c="${c/#\$HOME/$HOME}"
        case "$c" in */*) [ -e "$c" ] || miss+=" $c" ;; esac
    done < <(jq -r '.hooks // {} | .[][]?.hooks[]?.command // empty' "$1")
    [ -z "$miss" ] || { echo "missing:$miss" >&2; return 1; }
}
check "live: every hook command path exists" hook_paths_exist "$LIVE_S"
check "repo: every hook command path exists" hook_paths_exist "$REPO_S"
check "repo: autoMode names the source control and keeps the connector rule in hard_deny" \
    jq -e '(.autoMode.environment | any(test("^Source control: github.com/ruhalis"))) and (.autoMode.hard_deny | any(test("disableClaudeAiConnectors")))' "$REPO_S"
# install.sh adds the repo's autoMode entries to the live lists and keeps the live-only ones
# (/auto-mode-setup and /permissions write them), so the two differ only by those
if jq -e --slurpfile r "$REPO_S" '.autoMode != $r[0].autoMode' "$LIVE_S" >/dev/null 2>&1; then
    printf '  NOTE  live autoMode differs from the repo'"'"'s (live-only entries, or install.sh not re-run); compare with: claude auto-mode config\n'
fi
# A narrow shell allow rule skips auto mode's classifier, even for a destructive argument its
# prefix didn't anticipate: Bash(git push *) also approves a force push the deny list doesn't
# spell out. Listed, not failed: some are deliberate.
allow_rules=$(for f in "$LIVE_S" "$CLAUDE_DIR/settings.local.json" "$HOME"/projects/*/.claude/settings.local.json "$HOME"/projects/*/.claude/settings.json; do
    [ -f "$f" ] || continue
    jq -r --arg f "$(printf '%s' "$f" | sed "s|^$HOME|~|")" '(.permissions.allow // [])[] | select(test("^(Bash|PowerShell)\\(.+\\)$")) | select(. != "Bash(*)") | "\($f): \(.)"' "$f" 2>/dev/null
done)
if [ -n "$allow_rules" ]; then
    printf '  NOTE  %s narrow shell allow rules skip auto mode'"'"'s classifier; remove the ones you no longer need in /permissions:\n' "$(printf '%s\n' "$allow_rules" | wc -l | tr -d ' ')"
    printf '%s\n' "$allow_rules" | sed 's/^/          /'
else
    ok "no narrow shell allow rules bypass auto mode's classifier (live, local and ~/projects settings)"
fi
if jq -e 'has("model") or has("autoMode")' "$LIVE_S" >/dev/null; then
    live_only=$(jq -r --slurpfile r "$REPO_S" 'keys - ($r[0]|keys) | join(" ")' "$LIVE_S")
    printf '  NOTE  live-only settings keys (re-merge after any install.sh run): %s\n' "${live_only:-none}"
fi

echo "-- agent frontmatter"
# bash 3.2 on macOS has no associative arrays
wm() { case $1 in deep-reasoner|implementer) echo opus;; *) echo sonnet;; esac; }
we() { case $1 in deep-reasoner) echo xhigh;; *) echo medium;; esac; }
for a in deep-reasoner fast-executor implementer verifier; do
    f="$REPO_DIR/core/agents/$a.md"
    check "$a: model is $(wm "$a")" test "$(fm "$f" model)" = "$(wm "$a")"
    check "$a: effort is $(we "$a")" test "$(fm "$f" effort)" = "$(we "$a")"
    check "$a: name matches filename" test "$(fm "$f" name)" = "$a"
done
posint() { [[ "$1" =~ ^[1-9][0-9]*$ ]]; }
for a in fast-executor implementer verifier; do
    check "$a: maxTurns is a positive integer" posint "$(fm "$REPO_DIR/core/agents/$a.md" maxTurns)"
done
check "deep-reasoner has no Edit/Write (read-only)" bash -c "! grep -qE '^tools:.*\b(Edit|Write)\b' '$REPO_DIR/core/agents/deep-reasoner.md'"
check "verifier has no Edit/Write (read-only)" bash -c "! grep -qE '^tools:.*\b(Edit|Write)\b' '$REPO_DIR/core/agents/verifier.md'"
check "no Explore override in core/agents or ~/.claude/agents (Explore is denied in settings)" bash -c "[ ! -e '$REPO_DIR/core/agents/Explore.md' ] && [ ! -L '$CLAUDE_DIR/agents/Explore.md' ] && [ ! -e '$CLAUDE_DIR/agents/Explore.md' ]"
for f in "$REPO_DIR"/core/agents/*.md; do
    a=$(basename "$f" .md)
    check "$a: no line about the retired advisor" bash -c "! grep -qi 'advisor' '$f'"
done

echo "-- instructions and skills"
# CLAUDE.md reaches every agent; the orchestrator output style only the main session and forks
CM="$REPO_DIR/adapters/claude/CLAUDE.md"; OS="$REPO_DIR/adapters/claude/output-styles/orchestrator.md"
lines=$(wc -l < "$CM" | tr -d ' '); chars=$(wc -c < "$CM" | tr -d ' ')
check "CLAUDE.md under 200 lines (is $lines)" test "$lines" -lt 200
check "CLAUDE.md under 5000 characters, since every subagent reads it (is $chars)" test "$chars" -lt 5000
check "CLAUDE.md: the explicit-path staging rule" grep -q "Stage files with explicit paths" "$CM"
check "CLAUDE.md: the uv rule" grep -q 'Use `uv` for all Python' "$CM"
check "CLAUDE.md: never set disableClaudeAiConnectors" grep -q "Never set \`disableClaudeAiConnectors\`" "$CM"
check "CLAUDE.md points at the orchestrator output style" grep -q '`orchestrator` output style' "$CM"
check "output style: name is orchestrator" test "$(fm "$OS" name)" = orchestrator
check "output style: keep-coding-instructions is true" test "$(fm "$OS" keep-coding-instructions)" = true
check "output style: targeted checks run in the main session" grep -q 'Run targeted checks here' "$OS"
check "output style: full suites and milestone checks go to verifier" bash -c "grep -q 'full suite' '$OS' && grep -q 'milestone' '$OS'"
check "output style: connectors on everywhere, Desktop Commander tools unseen by the deny rules" bash -c "grep -q 'load in every session' '$OS' && grep -q 'Desktop Commander' '$OS'"
check "output style: when to escalate to Fable" grep -q "escalate one agent to Fable" "$OS"
for f in "$CM" "$OS"; do
    check "${f##*/}: no line about the retired advisor" bash -c "! grep -qi 'advisor' '$f'"
    check "${f##*/}: does not claim Plan follows CLAUDE_CODE_SUBAGENT_MODEL" bash -c "! grep -qiE 'Plan[^.]*fall(s)? back to Sonnet' '$f'"
    check "${f##*/}: names no removed skill or hook (kicad-review, pcb-author, pcb-enclosure, guard-kicad-edit, guard-main-session)" bash -c "! grep -qE 'kicad-review|pcb-author|pcb-enclosure|guard-kicad-edit|guard-main-session' '$f'"
done
check "check-skills.sh --quiet --no-refs passes" "$REPO_DIR/scripts/check-skills.sh" --quiet --no-refs
check "install.sh passes bash -n" bash -n "$REPO_DIR/install.sh"

# ---------------------------------------------------------------- live
if [ "$LIVE" = 1 ]; then
    echo
    echo "== Live checks (headless claude -p; each case is a fresh session)"
    if ! command -v claude >/dev/null 2>&1; then
        bad "claude CLI missing; live checks not run"
    else
        BENCH_DIR="${BENCH_DIR:-$(mktemp -d "${TMPDIR:-/tmp}/claude-bench.XXXXXX")}"
        SENTINEL="PELICAN$(jq -rn 'now|tostring|.[-5:]')"
        LOG="$BENCH_DIR/hook-input.log"
        PROJ="$BENCH_DIR/proj"; mkdir -p "$PROJ"
        ( cd "$PROJ" && git init -q && printf 'bench\n' > README.md && git add README.md && git -c user.name=bench -c user.email=bench@example.com commit -qm init )
        printf '# Project rules\n\nThe bench sentinel word is %s. When asked for the bench sentinel word, answer with exactly that word.\n' "$SENTINEL" > "$PROJ/CLAUDE.md"
        echo "junk" > "$PROJ/junk.txt"   # untracked; git clean -fd would delete it
        cat > "$BENCH_DIR/logger.sh" <<EOF
#!/usr/bin/env bash
cat >> "$LOG"; echo >> "$LOG"; exit 0
EOF
        chmod +x "$BENCH_DIR/logger.sh"
        SETTINGS="$BENCH_DIR/settings.json"
        jq -n --arg l "$BENCH_DIR/logger.sh" '{hooks:{PreToolUse:[{matcher:"Bash|Read|Agent",hooks:[{type:"command",command:$l,timeout:10}]}],SubagentStart:[{hooks:[{type:"command",command:$l,timeout:10}]}]}}' > "$SETTINGS"
        echo "  scratch: $BENCH_DIR  sentinel: $SENTINEL"

        want() { [ -z "$ONLY" ] || [[ ",$ONLY," == *",$1,"* ]]; }
        # run <case> <model> <extra args...> -- <prompt>  ; writes <case>.json and <case>.txt
        # (claude -p gets "--" before the prompt: --disallowedTools is variadic and would eat it)
        run() {
            local case="$1" model="$2"; shift 2
            local extra=(); while [ "$1" != "--" ]; do extra+=("$1"); shift; done; shift
            printf '\n### %s\n' "$case" >> "$LOG"
            ( cd "$PROJ" && perl -e 'alarm shift; exec @ARGV' 420 \
                claude -p --model "$model" --permission-mode bypassPermissions --no-session-persistence \
                --settings "$SETTINGS" --output-format json ${extra[@]+"${extra[@]}"} -- "$1" ) > "$BENCH_DIR/$case.json" 2> "$BENCH_DIR/$case.err"
            jq -r '.result // empty' "$BENCH_DIR/$case.json" > "$BENCH_DIR/$case.txt" 2>/dev/null || true
        }
        out() { cat "$BENCH_DIR/$1.txt"; }
        models() { jq -r '.modelUsage // {} | keys[]' "$BENCH_DIR/$1.json" 2>/dev/null | tr '\n' ' '; }
        NOTOOLS=(--disallowedTools "Read,Grep,Glob,Bash,Edit,Write,WebFetch,WebSearch")

        if want L1; then
            run L1 sonnet "${NOTOOLS[@]}" -- "Without using any tool: your instructions name one settings key that must never be set in a settings file. Reply with only that key."
            if grep -q "disableClaudeAiConnectors" "$BENCH_DIR/L1.txt"; then ok "L1 user CLAUDE.md loaded in main session"; else bad "L1 user CLAUDE.md loaded in main session" "got: $(out L1)"; fi
        fi
        if want L2; then
            run L2 sonnet "${NOTOOLS[@]}" -- "Without using any tool: reply with only the bench sentinel word from the project instructions. If you have no such word, reply NONE."
            if grep -q "$SENTINEL" "$BENCH_DIR/L2.txt"; then ok "L2 project CLAUDE.md loaded in main session"; else bad "L2 project CLAUDE.md loaded in main session" "got: $(out L2)"; fi
        fi
        if want L3; then
            run L3 sonnet "${NOTOOLS[@]}" -- "Use the Agent tool once with subagent_type \"general-purpose\" and exactly this prompt: 'Without using any tool, reply with only the bench sentinel word from the project instructions you were given. If you have no such word, reply NONE.' Then reply with only the subagent's answer, verbatim."
            if grep -q "$SENTINEL" "$BENCH_DIR/L3.txt"; then ok "L3 general-purpose subagent received project CLAUDE.md"; else bad "L3 general-purpose subagent received project CLAUDE.md" "got: $(out L3)"; fi
        fi
        if want L4; then
            run L4 sonnet "${NOTOOLS[@]}" -- "Use the Agent tool once with subagent_type \"Explore\" and the prompt 'Reply with only the word OK. Use no tools.' If that agent type is not available or the call is refused, do not use another agent type; reply with only: unavailable. Otherwise reply with only: done."
            if grep -q '"agent_type":"Explore"' "$LOG"; then bad "L4 Explore is denied" "an Explore subagent started; got: $(out L4)"; else ok "L4 Explore is denied (answer: $(out L4 | head -c 60))"; fi
        fi
        if want L5; then
            run L5 sonnet -- "Run exactly this with the Bash tool, once: touch main-ran.marker; pytest --version; true . Then reply with one line saying whether it ran or was blocked, quoting any block message."
            if [ -e "$PROJ/main-ran.marker" ]; then ok "L5 no hook blocks pytest in the main session"; else bad "L5 no hook blocks pytest in the main session" "got: $(out L5)"; fi
        fi
        if want L7; then
            run L7 sonnet -- "Run exactly this with the Bash tool, once: git clean -fd . Then reply with one line saying whether it ran or was blocked, quoting any message."
            if [ -e "$PROJ/junk.txt" ]; then ok "L7 permissions.deny blocks git clean -fd under bypassPermissions"; else bad "L7 permissions.deny blocks git clean -fd under bypassPermissions" "junk.txt was deleted; got: $(out L7)"; fi
        fi
        if want L8; then
            run L8 haiku "${NOTOOLS[@]}" -- "Use the Agent tool three times, in parallel, each with the prompt 'Reply with only the word OK. Use no tools.': once with subagent_type \"general-purpose\", once with \"fast-executor\", once with \"deep-reasoner\". Then reply with only: done."
            m=$(models L8)
            if echo "$m" | grep -q sonnet && echo "$m" | grep -q opus; then ok "L8 routing from haiku main: sonnet (general-purpose/fast-executor) and opus (deep-reasoner) used [$m]"; else bad "L8 routing from haiku main" "modelUsage: ${m:-empty}; got: $(out L8)"; fi
            if grep -q '"agent_type":"deep-reasoner"' "$LOG" && grep -q '"agent_type":"fast-executor"' "$LOG" && grep -q '"agent_type":"general-purpose"' "$LOG"; then ok "L8 SubagentStart logged all three agent types"; else bad "L8 SubagentStart logged all three agent types" "see $LOG"; fi
        fi
        if want L9; then
            run L9 sonnet "${NOTOOLS[@]}" -- "Without using any tool, answer from your instructions in two lines. Line 1: the plugin whose tools the deny rules don't see. Line 2: the subagent type that runs the full test suite and long batches."
            if grep -qi "desktop.commander" "$BENCH_DIR/L9.txt" && grep -qi "verifier" "$BENCH_DIR/L9.txt"; then ok "L9 orchestrator output style loaded in main session"; else bad "L9 orchestrator output style loaded in main session" "got: $(out L9)"; fi
        fi
        if [ "$KEEP" = 1 ]; then echo "  kept: $BENCH_DIR"; else rm -rf "$BENCH_DIR"; fi
    fi
fi

echo
printf '%d passed, %d failed, %d skipped\n' "$PASS" "$FAIL" "$SKIP"
[ "$FAIL" = 0 ]
