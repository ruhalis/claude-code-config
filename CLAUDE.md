# This repo

Arlan's Claude Code setup. `install.sh` links and merges it into `~/.claude` on his Mac; `adapters/claude/CLAUDE.md` is the global file it installs there, not the rules for working in this repo. README.md says what every piece does, so update it in the same change.

- A change is done when `bash scripts/check.sh` passes. CI runs the same script on every PR, on Ubuntu and on macOS, because the Mac has bash 3.2: no associative arrays, `mapfile` or `${var,,}` in the scripts.
- `scripts/bench.sh` checks the install on the Mac. Its `--live` mode starts paid `claude -p` sessions, so run it only when asked.
- `scripts/check.sh`, `.claude/settings.json` and `.claude/hooks/` decide what passes. Change them only when asked, and say so in the PR, since a weaker check would let anything through.
- A change to the merge in `install.sh` also needs `scripts/test-install-merge.sh`: `check.sh` installs into an empty HOME, where nothing is merged.
- Commit messages are one line, with no body and no trailers.
