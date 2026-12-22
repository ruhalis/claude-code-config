#!/usr/bin/env bash
# Installs over a live settings file that already has its own entries, in a throwaway HOME, and
# checks what the merge keeps, adds and drops. check.sh installs only into an empty HOME, where
# the file is copied, so it never runs the merge. Not part of check.sh yet. Needs jq.
set -uo pipefail
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOME_T="$(mktemp -d "${TMPDIR:-/tmp}/merge-test.XXXXXX")"
trap 'rm -rf "$HOME_T"' EXIT
F="$HOME_T/.claude/settings.json"; fail=0
mkdir -p "$HOME_T/.claude"
cat > "$F" <<'J'
{ "model": "opus", "theme": "dark", "advisorModel": "fable", "skipAutoPermissionPrompt": true,
  "modelSettings": { "claude-opus-5-5": { "effortLevel": "medium" }, "claude-opus-5-6": { "effortLevel": "high" } },
  "autoMode": { "allow": ["$defaults", "live-only entry"],
    "soft_deny": ["$defaults", "Pushing to a remote needs a request to push in this conversation. A request to commit is not one"] },
  "enabledPlugins": { "rea@rea": true } }
J
cat > "$HOME_T/.claude/keybindings.json" <<'J'
{ "bindings": [ { "context": "Confirmation", "bindings": { "y": "confirm:yes", "n": "confirm:no", "ctrl+y": "confirm:yes" } } ] }
J
HOME="$HOME_T" "$REPO_DIR/install.sh" claude > "$HOME_T/log" 2>&1 || { cat "$HOME_T/log"; echo "FAIL  install.sh"; exit 1; }
t() { if jq -e "$2" "$F" > /dev/null; then echo "PASS  $1"; else echo "FAIL  $1"; fail=1; fi; }
t "keeps the live model and theme" '.model == "opus" and .theme == "dark"'
t "keeps a level saved on the machine" '.modelSettings["claude-opus-5-6"].effortLevel == "high" and .modelSettings["claude-opus-5-5"].effortLevel == "medium"'
t "adds a model only the repo names" '.modelSettings["claude-fable-5-2"].effortLevel == "high"'
t "keeps live-only autoMode entries and adds the repo's" '(.autoMode.allow | index("live-only entry") != null) and (.autoMode.allow | length > 2)'
t "drops the retired push rule" '[.autoMode.soft_deny[] | select(startswith("Pushing to a remote needs"))] | length == 0'
t "drops retired keys and plugins" '(has("advisorModel") or has("skipAutoPermissionPrompt") or (.enabledPlugins | has("rea@rea"))) | not'
F="$HOME_T/.claude/keybindings.json"
t "unbinds y and n in dialogs, keeps Enter, Esc and a live-only key" '[.bindings[] | select(.context == "Confirmation") | .bindings] | length == 1 and (.[0] | has("y") and .y == null and has("n") and .n == null and .enter == "confirm:yes" and .escape == "confirm:no" and .["ctrl+y"] == "confirm:yes")'
exit $fail
