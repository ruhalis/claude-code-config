# claude-code-config

Personal agent configuration for **Claude Code**, installed from one source of truth — plus the **VS Code** extension set.

```bash
git clone https://github.com/ruhalis/claude-code-config ~/projects/claude-code-config
cd ~/projects/claude-code-config
./install.sh
```

```bash
./install.sh                     # every tool detected on this machine
./install.sh claude              # one tool
./install.sh claude vscode       # several
./install.sh vscode              # merge VS Code settings, install missing extensions
./install.sh skills              # only the skills
./install.sh all                 # both, detected or not
./install.sh --dry-run all       # print the plan, change nothing
```

**Updating another machine:** `git pull`, then `./install.sh` before opening a Claude Code session. A session reads its hooks at start, so restart any session that was open during the update. `install.sh` also deletes what earlier installs left for the retired hooks (`~/.claude/hooks/guard-kicad-edit.sh`, removed 2026-11-27, `guard-git-write.sh`, removed 2026-12-03, and `guard-main-session.sh`, removed 2026-12-18); it removes only a link or its own no-op stub, and reports any other file at those paths. The settings merge drops the main-session guard's `PreToolUse` entry from the live `settings.json` and keeps any other hook there. It likewise removes the project links the old optional tier left (`<project>/.claude/skills/<name>` pointing into `core/optional-skills/`, under `~/projects`), with their `.git/info/exclude` lines, since those skills are now global, and the checkouts the retired submodules leave behind after a pull (`core/skills/anatomy`, `core/vendor/emilkowalski-skills`). If `core/skills/anatomy` is the clone an earlier `install.sh` made there, it is moved to `~/.claude/skills/anatomy` (or removed, if a copy is already installed there); see [anatomy](#anatomy) for the pin. After the first pull past 2026-12-10, also install Emil Kowalski's plugin, which replaced his submodule: `claude plugin marketplace add emilkowalski/skills`, then `claude plugin install emil@emilkowalski`. If `anatomy@ruhalis` was installed from the short-lived PR #8 setup, remove it with `claude plugin uninstall anatomy@ruhalis` (the settings merge already drops it and the `ruhalis` marketplace from `settings.json`), or anatomy loads twice.

## Layout

```
core/                  source of truth: agents and skills; also the ruhalis-core plugin root (.claude-plugin/plugin.json)
  agents/*.md            the specialists, in Claude's format
  skills/*/              SKILL.md skills written here, all installed globally: esp-idf, rl-advisor, shopping, human-voice, isaac, led-animation, motor-bench, pcb-design, deep-research (third-party skills are plugins from their authors, not files here: see Sources)
  skills/deep-research/  gitignored local copy (see below)
  skills/shopping/       read-only personal shopper for Kazakhstan: store reads (scripts/listing.py), landed cost in KZT, Artifact comparison pages (written for Claude Code: uses Agent and Artifact)
  skills/human-voice/    on request, writes or rewrites decks, landing pages, emails, posts and docs so they read as written by a person: structure rules from StoryScope (arXiv 2604.03136), surface tells from four studies and Wikipedia's guide, scripts/tells.py checker, never invents facts; English only
adapters/
  claude/                CLAUDE.md + output-styles/ + statusline.sh + settings.json + keybindings.json + mods/ + bin/clangd
  claude-ai/             project-instructions.md: the CLAUDE.md rules rewritten for Claude Projects cloud threads, pasted by hand
  vscode/                extensions.txt — extension IDs to install; settings.json — user settings (merged)
.claude-plugin/marketplace.json   the "ruhalis" plugin marketplace that puts core/ skills and agents on the claude.ai account
.claude/               this repo's own project settings: the Stop hook (hooks/on-stop.sh) and deny rules that keep Claude from editing the checks
.github/workflows/     check.yml: scripts/check.sh on every PR and push to main, on Ubuntu and macOS
CLAUDE.md              rules for working in this repo (not installed anywhere)
scripts/               check.sh, bench.sh, check-skills.sh, test-check-skills-refs.sh, cleanup.sh
```

## What lands where

| | Claude Code |
| --- | --- |
| Instructions | `~/.claude/CLAUDE.md` (symlink to `adapters/claude/CLAUDE.md`): the rules for every agent |
| Output style | `~/.claude/output-styles/orchestrator.md` (symlink to `adapters/claude/output-styles/orchestrator.md`), selected by `"outputStyle": "orchestrator"` in `settings.json`: the main session's rules. The folder is not swept, so styles of your own stay |
| Agents | `~/.claude/agents/*.md` |
| Skills | `~/.claude/skills/` |
| Settings | `settings.json` (merged copy) |
| Keybindings | `keybindings.json` (merged copy) |
| Status line | `~/.claude/statusline.sh` (symlink to `adapters/claude/statusline.sh`): model (effort), folder@branch, context %, 5-hour and 7-day usage with reset times. It reads only the JSON Claude Code pipes to it; no network call, no credential. It replaced a third-party submodule that read the login token to fetch usage; that one's "extra usage" segment has no replacement |
| clangd wrapper | `~/.local/bin/clangd` (symlink to `adapters/claude/bin/clangd`; `~/.local/bin` must come before `/usr/bin` on `PATH`; a clangd already at that path that is not this link is left alone with a warning). The `clangd-lsp` plugin starts the first `clangd` on `PATH` with a fixed command line, so the wrapper picks the binary by workspace: with an ESP-IDF project (`sdkconfig` or `sdkconfig.defaults` up to three levels down) it runs Espressif's clangd from `~/.espressif/tools/esp-clang` with `--query-driver` for the cross compilers and the system compilers; anywhere else, or without esp-clang, the system clangd unchanged. The project still needs a `.clangd` that removes the GCC-only `-f*`/`-m*` flags and one `idf.py build` for `build/compile_commands.json` |
| Subagent rows | `~/.claude/mods/agent-rows` (symlink to `adapters/claude/mods/agent-rows`): a mod whose `AgentRow` render hook makes the agent list show `type model effort · task · tokens` per running subagent, loaded through `CLAUDE_CODE_PLUGIN_DIRS` in the `env` of settings.json. It replaced the `subagentStatusLine` setting, which Claude Code deprecated in favour of mods; check it with `claude plugin validate` and `claude plugin test` on the folder |

Symlinked items track repo edits live. The two copies — `settings.json` and `keybindings.json` — are copies precisely because Claude Code rewrites `settings.json` in place when you change the theme or model, and a symlink would push those edits back into the repo. Re-run `install.sh` to update them: it backs up the live file, then merges the repo over it, so the repo wins on every key it declares and the live file keeps the rest, with `model`, `modelSettings` and `effortLevel` staying as Claude Code last wrote them (the repo only seeds them when absent). `autoMode` merges list by list: each list gets the repo's entries, then the entries only the live file has, minus the retired ones `JQ_SETTINGS` names. The merge deletes only the retired keys `JQ_SETTINGS` in `install.sh` names (`subagentStatusLine`, and the plugins and marketplaces removed on 2026-11-27); remove any other key that left the repo by hand or with `/config`. If `jq` is missing, or a live file cannot be merged (invalid JSON, or a top level that is not an object), `install.sh` stops before it changes anything; it never replaces a live file it could not merge.

### Plugin updates

Each plugin updates on its own channel:

| Plugin | How it updates | Why |
| --- | --- | --- |
| `claude-plugins-official` (clangd-lsp, frontend-design, skill-creator; added 2026-11-21: pyright-lsp, claude-md-management, nvidia-skills, session-report; added back 2026-11-28: desktop-commander) | Claude Code auto-update, on by default for that marketplace. First install on a new machine: `claude plugin install <name>@claude-plugins-official` for each. The two LSP plugins only wire a server that must be on `PATH`: `clangd`, and `pyright-langserver` from `uv tool install pyright` | official marketplace. `nvidia-skills` is one router skill (`nvidia-skill-finder`) that looks NVIDIA's catalogue up over the network (`npx skills add nvidia/skills --list`) and installs nothing without approval |
| `text-to-cad` | Its own CAD server: patch releases (0.11.x) install themselves once nothing is running; minor releases wait for `cad update` or the installer again. `cad update auto off` stops it. As seen on 2026-11-21 (0.11.15), Claude Code installs the plugin as `text-to-cad@earthtojake` from the GitHub marketplace `earthtojake/text-to-cad` at the moving ref `latest` (the `earthtojake` entry in `extraKnownMarketplaces`, no `autoUpdate`); the older local catalog in `~/Library/Application Support/cad/plugin` (`text-to-cad@text-to-cad`) is no longer registered. First install, or moving to a new minor: `curl -fsSL https://texttocad.dev/install.sh \| sh -s -- --only claude --no-telemetry` | before 1.0 a minor release renames commands (0.8 to 0.11 renamed `cadgen`, skills and env vars) |
| `cloudflare` (Cloudflare skills + MCP servers, added 2026-11-15 to deploy and manage sites) | Claude Code auto-update: `"autoUpdate": true` on its `extraKnownMarketplaces` entry, no `ref`, so it follows Cloudflare's default branch. First install on a new machine: `claude plugin marketplace add cloudflare/skills`, `claude plugin install cloudflare@cloudflare`, `/reload-plugins`; the account login is per machine (browser OAuth on the first Cloudflare tool call) | installed as Cloudflare's setup prompt gives it (`developers.cloudflare.com/agent-setup/prompt.md`). Pinned to a reviewed commit until 2026-12-10, when Arlan chose to follow the author; its MCP servers act on a live account, and `execute` stays on `permissions.ask` |
| `knowledge-work-plugins` (Anthropic's `data`, `design`, `engineering` and `pdf-viewer`, added 2026-11-16; `enterprise-search`, `finance`, `legal`, `marketing`, `operations`, `product-management` and `productivity`, added 2026-11-28) | Claude Code auto-update: `"autoUpdate": true` on its `extraKnownMarketplaces` entry. First install on a new machine: `claude plugin marketplace add anthropics/knowledge-work-plugins`, then `claude plugin install <name>@knowledge-work-plugins` for each of the eleven | Anthropic's own marketplace, and the same plugins the claude.ai account sync used to deliver. An update can add a connector server to a plugin; add it to `deniedMcpServers` if it shows up in `/mcp` |
| `anthropic-agent-skills` (`document-skills`: docx, pdf, pptx, xlsx, added 2026-11-16) | Claude Code auto-update: `"autoUpdate": true` on its `extraKnownMarketplaces` entry. First install on a new machine: `claude plugin marketplace add anthropics/skills`, then `claude plugin install document-skills@anthropic-agent-skills` | Anthropic's skills repository; the plugin loads only its four document skills |
| `impeccable` and `taste-skill` (design plugins, added 2026-11-28: `impeccable` is one skill with 24 `/impeccable` commands, 5 agents and hooks on SessionStart, every Edit/Write and Stop that run its engine binary, downloaded and checked against `engine-checksums.txt`; `taste-skill` builds company websites with Node 22+ scripts and a real-browser checker) | Claude Code auto-update: `"autoUpdate": true`, no `ref`. First install on a new machine: `claude plugin marketplace add pbakaus/impeccable` and `claude plugin marketplace add Leonxlnx/taste-skill`, then `claude plugin install impeccable@impeccable` and `claude plugin install taste-skill@taste-skill` | third-party code that runs on every edit (impeccable) or drives a browser (taste-skill). Pinned to reviewed commits until 2026-12-10, when Arlan chose to follow the authors |
| `runpod` (Runpod skills plus the hosted Runpod MCP server, in `settings.json` since 2026-12-09; it was installed by hand on the Mac before) | Claude Code auto-update: `"autoUpdate": true`, no `ref`. First install on a new machine: `claude plugin marketplace add runpod/runpod-plugins-official`, then `claude plugin install runpod@runpod`; the Runpod account login is per machine | its MCP server acts on a live Runpod account that bills by the hour. Pinned to a reviewed commit until 2026-12-10, when Arlan chose to follow the author |
| `emil` (Emil Kowalski's design and animation skills; a submodule here until 2026-12-10) | Claude Code auto-update from his own marketplace, `emilkowalski/skills` (`"autoUpdate": true`). His `plugin.json` sets a `version` (1.0.0 on 2026-12-10), so an update lands when he raises it; `claude plugin update emil@emilkowalski` takes it. First install on a new machine: `claude plugin marketplace add emilkowalski/skills`, then `claude plugin install emil@emilkowalski` | the author's own marketplace. Skills are namespaced, such as `/emil:ask-emil` |
| `anatomy` (not a plugin, not in this repo; a submodule here until 2026-12-10) | manual and pinned: a clone in `~/.claude/skills/anatomy`, checked out at a fixed commit; see [anatomy](#anatomy) | rarely used, so it is installed by hand and kept off the claude.ai account; `install.sh` doesn't touch it |
| `chrome-devtools` MCP server (not a plugin, added 2026-11-21 for page measurement: performance traces, Lighthouse audits, throttling; `cloudflare:web-perf` is written around its tools) | manual and pinned: it lives in `~/.claude.json`, outside `install.sh`. First install on a new machine, and the way to move the version: `claude mcp remove --scope user chrome-devtools`, then `claude mcp add --scope user chrome-devtools -e CHROME_DEVTOOLS_MCP_NO_UPDATE_CHECKS=1 -e CHROME_DEVTOOLS_MCP_NO_USAGE_STATISTICS=1 -- npx -y chrome-devtools-mcp@1.11.0 --no-usage-statistics --no-performance-crux` | added by hand instead of the `chrome-devtools-mcp` plugin, whose fixed arguments cannot carry the two opt-outs: by default the server sends usage statistics to Google and looks trace URLs up in Google's CrUX API. It drives its own Chrome profile (`~/.cache/chrome-devtools-mcp/chrome-profile`), not the logged-in browser |

Claude Code's own updater, and with it the plugin pass, is off under `DISABLE_AUTOUPDATER=1`, `DISABLE_UPDATES=1` or `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1` unless `FORCE_AUTOUPDATE_PLUGINS=1` is also set.

The `kicad-happy` and `rea` plugins were removed on 2026-11-27 with their marketplaces and permission rules. A copy still installed on a machine is removed through `/plugin`. `desktop-commander` was removed the same day and added back on 2026-11-28 at the user's request.

### Engineering and CEO work: connectors, blocked skills, business plugins

Since 2026-11-28 Claude Code on this Mac does the CEO work as well as the engineering (it was engineering-only from 2026-11-16). Four things shape that:

- **claude.ai connectors load in every terminal session.** `~/.zshrc` (not managed by `install.sh`) no longer exports `ENABLE_CLAUDEAI_MCP_SERVERS=false`, so Gmail, Google Calendar, Linear, Drive and Claude Docs are there by default; the `claude-all` launcher is gone and `masters` is only a shortcut into `~/projects/masters`. Renee's `scripts/brief.sh` and `scripts/station.py` still pin the variable to `true` for their own `claude -p` runs. `disableClaudeAiConnectors` is not used: a `true` in any settings source wins everywhere, and it would cut Renee off.
- **Plugin connector servers are denied.** The `knowledge-work-plugins` plugins declare 91 remote connector servers (Slack, Notion, HubSpot, Snowflake, their own Gmail and Calendar and the rest) that would each try to connect at session start. `deniedMcpServers` in `settings.json` names every one as `plugin:<plugin>:<server>`; the claude.ai connectors cover mail, calendar, Linear and Drive. Delete a line to use that connector.
- **Desktop Commander's writing tools ask first.** Its `write_file`, `write_pdf`, `edit_block`, `move_file`, `create_directory`, `set_config_value`, `kill_process` and `force_terminate` are in `permissions.ask`, because the Bash deny rules do not see them.
- **Unused plugin skills are blocked, not hidden.** `skillOverrides` hides only personal skills (tested on 2.1.325: a plugin skill stays listed under either its full or its bare name), so the nine plugin skills nobody here uses are denied with `Skill(...)` rules instead: cloudflare's `basin`, `k2`, `gateway-workers`, `cloudflare-one-migrations`, `sandbox-stable`, `sandbox-next` and `sandbox-migrate-to-next`; text-to-cad's `sendcutsend` and `pcb` (kept denied on purpose: it saves boards in KiCad's nightly format). They still appear in the skill list but cannot be loaded.

The claude.ai plugins are installed from their public marketplaces instead of account sync: `data`, `design`, `engineering`, `pdf-viewer`, `enterprise-search`, `finance`, `legal`, `marketing`, `operations`, `product-management` and `productivity` (`anthropics/knowledge-work-plugins`), `document-skills` for docx, pdf, pptx and xlsx (`anthropics/skills`), and `skill-creator` and `desktop-commander` (`claude-plugins-official`). `sales` and `small-business` are left out (about 84 skills aimed at sales teams and shops). `permissions.ask` also holds Cloudflare's `execute`, which acts on the live account. `deep-research` has no public source: `core/skills/deep-research/` is a local copy of the claude.ai skill as it was downloaded in October 2026, gitignored because it is Anthropic's to publish, so a fresh clone does not have it. The `docs` skill is not restored: it only points at the Claude Docs connector, which every session now has.

## Skills

`core/skills/` is the only place skills are edited. The installed skill folders hold symlinks to them, so an edit is live the moment it's made. After adding or renaming a skill, `./install.sh skills` relinks just the skills (no settings copy) and names any global skill still missing from `~/.claude/skills/`.

Every skill is global: there is no per-project tier. Until 2026-12-10 `isaac`, `led-animation`, `motor-bench` and `pcb-design` lived in `core/optional-skills/` and were linked only into the projects a `projects.txt` named; they are in `core/skills/` now and load in every session, and `./install.sh skills` removes the old project links. Their bundled scripts are reached as `~/.claude/skills/<name>/...` (or `${CLAUDE_SKILL_DIR}` inside a SKILL.md), so a project `CLAUDE.md` that still calls `.claude/skills/<name>/...` needs the global path; `check-skills.sh` names each one.

Local Claude Code gets these skills from the symlinks; third-party skills come as plugins (see [Sources](#sources)). `settings.json` sets `syncClaudeAiSkills: false` and `syncClaudeAiPlugins: false`, so no skill or plugin from the claude.ai account loads into Claude Code. The account gets the same files another way, as plugins from this repo's marketplace: see [Claude Projects and chat](#claude-projects-and-chat). Old downloads from before the switch may still sit in `~/.claude/skills/.trash/` and `~/.claude/plugins/.trash/`; Claude Code does not load them.

```bash
scripts/check.sh                       # everything a PR must pass; CI runs it, about 20 s
scripts/check-skills.sh                # lint every skill; exit 1 on any FAIL
scripts/test-check-skills-refs.sh      # cases for check-skills' ~/projects reference scan
scripts/bench.sh                       # does the installed setup behave as claimed; --live adds claude -p runs
```

No third-party skill is copied into this repo. Until 2026-12-10 `anatomy` and Emil Kowalski's skills were pinned submodules (`core/skills/anatomy`, `core/vendor/emilkowalski-skills`); now each comes from its author and stays current: Emil's as the plugin `emil@emilkowalski` from his own marketplace, and anatomy, whose author publishes no marketplace, as a hand-installed clone in `~/.claude/skills/anatomy`, pinned for now (below). Five of Emil's skills (`ask-emil`, `learn-taste`, `pick-ui-library`, `prototype`, `review-animations`) set `disable-model-invocation: true` and load only when you type them, now as `/emil:<name>`.

- `check-skills.sh` needs only bash and python3. It lints `core/skills/`: it fails a skill whose frontmatter breaks the Agent Skills spec (a key outside `name`, `description`, `license`, `compatibility`, `metadata`, `allowed-tools` and Claude Code's `disable-model-invocation`; `name` not the directory name; `description` over 1024 characters; `compatibility` over 500; a non-string `metadata` value), a script that does not parse or whose `--help` breaks, a bundled path `SKILL.md` names that does not exist, a missing version-pin file, or a skill that is a symlink to nothing (or to a file) or sits in a submodule that was never fetched; for the last it prints the `git submodule update --init` line to run. It warns about `__pycache__` and `.DS_Store`. Last it checks the skill paths in the Markdown under `~/projects` (except this repo's dated `reports/` and `research_notes/`, any `backups/` or `backup/` folder, and Claude Code's worktrees in `.claude/worktrees/`, which only repeat files it already reads), because other repos call the bundled scripts by those paths: `~/.claude/skills/<name>/<path>` must resolve in `core/skills/` (for `anatomy`, which is installed by hand, in `~/.claude/skills/anatomy` when it is installed), and a project path `.claude/skills/<name>/<path>` to one of this repo's skills fails unless the project holds a skill of that name itself, since every skill here is installed only globally. On a full run it also checks the plugin catalog, `.claude-plugin/marketplace.json`, against claude.ai's stricter sync: a relative source may not be the repo root, the plugin folder needs `.claude-plugin/plugin.json` with the entry's name, every skill and agent it holds must exist with strict-YAML frontmatter, and every git-tracked skill in `core/skills/` and agent in `core/agents/` must be in a plugin. The header of the script lists every rule. `test-check-skills-refs.sh` builds a fake `~/projects` in a throwaway `HOME` and checks which references that scan fails (stale project paths and missing files) and which it passes or skips (`anatomy`, worktrees, backups); `check.sh` does not run it yet.
- `install.sh` runs `check-skills.sh` after any install that links skills. It only reports.
- `check.sh` is what decides a merge (see [Guard rails](#guard-rails)). From a fresh clone, with bash, git, jq and python3, it runs `bash -n` on every tracked shell script, parses every tracked JSON file, fails any that sets `disableClaudeAiConnectors`, runs `check-skills.sh --quiet --no-refs`, the isaac checker's tests and the pcb-design self-test, installs into a throwaway `HOME` and runs `bench.sh` (static) against that install, and tests the Stop hook's exit codes. It prints PASS or FAIL per check, the output of each failure and then the list of failures, and exits 1 if any failed. `bench.sh --live` and the agent-rows mod tests stay manual: one costs API calls, the other needs Claude Code's mod test runner.
- `bench.sh` checks that the install matches this README: every symlink points into the repo (every skill globally, and no project link left from the old optional tier), the live settings carry the output style, the deny list, the cache TTL and the subagent env and none of the removed plugins, every hook command exists, the status line is local-only and prints one line, the agent frontmatter pins the documented models and effort, nothing sets or mentions the retired advisor, CLAUDE.md and the output style still carry the rules the setup depends on, and the retired hooks are gone from `~/.claude/hooks` and from both settings files. It also fails a settings file whose `autoMode` list drops `"$defaults"` (which would replace Anthropic's built-in rules), notes when the live `autoMode` differs from the repo's, and lists every narrow shell allow rule (`Bash(git push *)` and the like) in `~/.claude/settings.json`, `~/.claude/settings.local.json` and the `.claude/settings*.json` of each project under `~/projects`, since such a rule skips auto mode's classifier. Without the `claude` CLI the static checks skip that line. `--live` adds eight headless `claude -p` sessions (API cost, a few minutes) in a throwaway repo whose CLAUDE.md holds a sentinel word: the main session and a general-purpose subagent must know it, the main session must know a CLAUDE.md rule and an output-style rule, an Explore subagent must not start, no hook may block `pytest` in the main session, `git clean -fd` must stay blocked under `bypassPermissions`, and `modelUsage` must show sonnet for general-purpose and fast-executor and opus for deep-reasoner. `--keep` leaves the transcripts and the hook-input log for inspection. Run it after an install or a settings change.

### Sources

Where every skill and plugin came from. Since 2026-12-10 nothing is pinned to a commit: every marketplace follows its author's default branch, except `text-to-cad` (moving `ref: latest`). How each one updates is in [Plugin updates](#plugin-updates).

| What | Source | Pinned by |
| --- | --- | --- |
| `anatomy` | https://github.com/wheresryan22/anatomy, which has no plugin marketplace | commit `1482e84` (2026-12-10), checked out by hand in `~/.claude/skills/anatomy` |
| Emil Kowalski's skills (plugin `emil@emilkowalski`: `animate`, `animate-expo`, `animation-performance`, `animation-vocabulary`, `apple-design`, `ask-emil`, `ask-sonner`, `break-ui`, `choreograph`, `emil-design-eng`, `find-animation-opportunities`, `fix-layout-shift`, `gestures`, `improve-animations`, `interrupt-ui`, `learn-taste`, `mobile-native`, `pick-ui-library`, `prototype`, `remove-animations`, `review-animations`, `write-swift`, as of 2026-12-10) | https://github.com/emilkowalski/skills, his own marketplace `emilkowalski` | the `version` in his `plugin.json` |
| `claude-plugins-official`: clangd-lsp, pyright-lsp, frontend-design, skill-creator, claude-md-management, nvidia-skills, session-report, desktop-commander | https://github.com/anthropics/claude-plugins-official | none (auto-update) |
| `knowledge-work-plugins`: data, design, engineering, pdf-viewer, enterprise-search, finance, legal, marketing, operations, product-management, productivity | https://github.com/anthropics/knowledge-work-plugins | none (auto-update) |
| `anthropic-agent-skills`: document-skills (docx, pdf, pptx, xlsx) | https://github.com/anthropics/skills | none (auto-update) |
| `cloudflare` | https://github.com/cloudflare/skills (setup prompt: https://developers.cloudflare.com/agent-setup/prompt.md) | none (auto-update) |
| `impeccable` | https://github.com/pbakaus/impeccable | none (auto-update) |
| `taste-skill` | https://github.com/Leonxlnx/taste-skill | none (auto-update) |
| `text-to-cad` (marketplace `earthtojake`) | https://github.com/earthtojake/text-to-cad, installer https://texttocad.dev/install.sh | moving `ref: latest`, plus its own updater |
| `runpod` | https://github.com/runpod/runpod-plugins-official | none (auto-update) |
| `chrome-devtools` MCP server | https://www.npmjs.com/package/chrome-devtools-mcp | version in the `claude mcp add` command under Plugin updates |
| `deep-research` | claude.ai skill, downloaded October 2026; no public source | gitignored local copy |

Written here, with no upstream: `esp-idf`, `rl-advisor`, `shopping`, `human-voice`, `isaac`, `led-animation`, `motor-bench` and `pcb-design`. `isaac` targets Isaac Lab 3.0.0 and Isaac Sim 6.2.0 (https://github.com/isaac-sim/IsaacLab, https://github.com/isaac-sim/IsaacSim), so it needs a pass when either releases.

### anatomy

`anatomy` ([wheresryan22/anatomy](https://github.com/wheresryan22/anatomy), MIT) draws detailed, interactive isometric SVG figures of physical objects. It is used rarely, so it is not part of this repo or the claude.ai account: it is a clone in `~/.claude/skills/anatomy`, local Claude Code only, pinned to a commit for now. `install.sh` sweeps `~/.claude/skills` but leaves `anatomy` alone. Install, or reinstall at the pin:

```bash
git clone https://github.com/wheresryan22/anatomy.git ~/.claude/skills/anatomy
git -C ~/.claude/skills/anatomy checkout 1482e8469b0a9e0d8cc18ea2740a01423d29ae80
```

To move the pin: `git -C ~/.claude/skills/anatomy fetch && git -C ~/.claude/skills/anatomy checkout <commit>`, then update the commit here and in Sources. It needs Node 20.10+ and Chrome to build and audit a figure. To remove it: `rm -rf ~/.claude/skills/anatomy`.

### What the skills read from a project

The skills hold workflow and boundaries; project facts live in the project, in `CLAUDE.md` (or `CLAUDE.local.md`) sections with one greppable `key: value` per line. A skill that finds its section missing works the facts out, then offers to write the section.

| Section | Read by | Keys |
|---|---|---|
| `## Boards` | esp-idf | `<board name>: <serial port>` |
| `## Motors` (optional) | motor-bench | what moves and its power, the interface and sending tool, how to recognise the program, the stop command and its confirmation, limits, user-only commands, the physical kill; without the section motor-bench asks and offers a draft |
| `## Hardware` | pcb-design | `kicad:` (the `.kicad_pro`), `pins:` (firmware pin header), `mcu:` (its reference designator), `fab:`, `note:` (the design note) |
| `## Experiments` | rl-advisor | `log:`, `run-id:`, `runs:`, `metric:`, `eval:`, `framework:` |

Keep `## Boards` short and first: esp-idf reads a fixed 12 lines after its heading. A flash or reset of a board wired to ESCs or drivers follows motor-bench as well as esp-idf. led-animation reads the free-form `CLAUDE.md` section on the renderer and the host tooling's README instead; isaac reads the project's `CLAUDE.md` first, which wins over its own version table. rl-advisor keeps a run's record where the project keeps it: a ledger for the moving state and a digest for the durable facts, found through `## Experiments` or a grep, else an entry in the template of `references/isaac-lab-log.md`.

## Claude Projects and chat

Claude reads its setup from two places, and each app reads one of them:

| | Reads | Gets from this repo |
| :- | :- | :- |
| Local Claude Code: terminal, IDE, the desktop app's Code tab, and a Projects thread run on the Mac ("Work locally") | `~/.claude` and plugins installed on the machine | everything `install.sh` links and merges |
| Claude Projects cloud threads | the claude.ai account's plugins, skills and connectors; each project repository's `CLAUDE.md` and `.claude/skills`, `agents` and `commands`; project instructions and memory | the `ruhalis` marketplace plugins and the pasted project instructions |
| Chat and Cowork in the Claude app | the claude.ai account | the `ruhalis` marketplace plugins (chat loads their skills, Cowork also their agents) |

A cloud thread doesn't read `~/.claude` or a repository's `.claude/settings.json` hooks, permission rules and `env`, and it has no locally installed plugin. Checked in a Projects thread on 2026-12-09 against [the Projects docs](https://code.claude.com/docs/en/claude-projects#what-threads-pick-up-from-your-repositories).

**The `ruhalis` marketplace.** `.claude-plugin/marketplace.json` turns this repository into a plugin marketplace with one plugin, `ruhalis-core`, whose root is `core/`: `core/.claude-plugin/plugin.json` names it, and Claude loads `core/skills/` (`esp-idf`, `human-voice`, `isaac`, `led-animation`, `motor-bench`, `pcb-design`, `rl-advisor`, `shopping`) and `core/agents/` (the four agents) by their default folder names, so the files install.sh links locally are the same ones claude.ai gets. It holds only Arlan's own skills: a third-party skill set is added from its author's marketplace, or, if it has none, kept local. Don't install `ruhalis-core` in local Claude Code: the same skills are linked there, and both copies would load. claude.ai's sync is stricter than Claude Code and shows only "1 plugin failed validation", so keep to these rules: the plugin folder needs `.claude-plugin/plugin.json` ("requires .claude-plugin/plugin.json or a top-level SKILL.md"); never use `./` as the source, which makes the whole repo the plugin, `adapters/` with its hooks, `bin/` and nested mod plugin included; nothing in `core/` may sit in a submodule or a gitignored folder; and frontmatter must be strict YAML (quote a value that holds `: `). Nothing else may go in `core/` besides skills, agents and that manifest: everything in it ships to claude.ai.

Marketplaces to add on the account, in [Customize > Plugins](https://claude.ai/customize/plugins), **Add > Add marketplace**:

| Enter | Then install | Note |
| :- | :- | :- |
| `ruhalis/claude-code-config` | `ruhalis-core` | uninstall `emil-design` and `anatomy` if an earlier sync added them |
| `emilkowalski/skills` | `emil` | optional: Emil Kowalski's own marketplace, if his skills should load in chat and cloud threads too |

Anthropic's catalog is built in, so the account needs no marketplace for Anthropic's plugins. Turn on **Sync automatically** on each added marketplace, or use **Check for updates**. Plugin skills are namespaced, such as `ruhalis-core:shopping` and `emil:animate`. claude.ai reads the repository without its submodules (as a GitHub archive does), so a relative-path entry must never point into a submodule or a gitignored folder: on 2026-12-10 the old `emil-design` and `anatomy` entries, which pointed into the submodules, failed with "2 plugins failed validation".

`isaac`, `pcb-design`, `led-animation` and `motor-bench` are in the plugin too, but their scripts need KiCad, Isaac Sim or a board, which a cloud thread lacks: in chat and cloud threads they serve for reading and planning, and runs go to a thread on the Mac.

Left out on purpose:

- `deep-research` is Anthropic's skill; the account already has it.
- `anatomy` is local only (its author has no marketplace); `adapters/claude-ai/project-instructions.md` uses it only "if it is loaded".
- `CLAUDE.md`, the output style, `settings.json`, the status line and the LSPs: chat ignores them and a cloud thread can't load them. The rules a thread needs are in `adapters/claude-ai/project-instructions.md`; paste it into each project's instructions. The Project coordinator does the orchestrator's job, so the output style has no counterpart there.
- The third-party tool plugins in `settings.json` (`cloudflare`, `runpod`, `impeccable`, `taste-skill`, `text-to-cad`) stay local. Their MCP servers act on live accounts or need a login on the Mac, `impeccable` runs its engine binary on every edit, and `text-to-cad` needs its local CAD server.

**Account plugins.** The account keeps its own set of Anthropic plugins, separate from the local marketplace installs. Remove `sales` and `small-business` there too (Customize > Plugins > the plugin > Remove), or about 84 sales and shop skills load in every chat and cloud thread.

## VS Code settings and extensions

`adapters/vscode/settings.json` holds the VS Code user settings this repo cares about (today: `workbench.secondarySideBar.defaultVisibility: hidden`, so the Chat / Claude Code side bar starts closed). `./install.sh vscode` merges it into `~/Library/Application Support/Code/User/settings.json` (`~/.config/Code/User/` on Linux) the way the Claude settings are merged: the repo wins on the keys it declares, every other live key stays, the old file goes to the backup folder, and on a fresh machine the file is simply copied. Keep the repo file plain JSON, with no comments: the merge runs through `jq`. A live file that `jq` can't parse (VS Code accepts comments and trailing commas), a symlinked one, or a live file on a machine without `jq` is left alone with a warning, never replaced. This step doesn't need the `code` CLI. Toolbar buttons hidden with a right-click are kept in VS Code's internal state database rather than `settings.json`, so they don't carry over.

`adapters/vscode/extensions.txt` lists extension IDs, one per line, `#` comments allowed. `./install.sh vscode` — or a bare `./install.sh` when VS Code is detected — installs whichever are missing in a single `code --install-extension` call, always at the latest marketplace version; nothing is pinned. Extensions already on the machine are never removed, including ones the list doesn't mention. Those are reported instead, so you can add them:

```
installed here but not in extensions.txt: publisher.name
```

To capture what you've installed since, append the new IDs from `code --list-extensions` to the file. The installer needs the `code` CLI: it looks on `PATH` first, then inside the macOS app bundle. If neither is found it warns and skips — run **Shell Command: Install 'code' command in PATH** from the Command Palette and re-run.

## Backups and safety

Anything pre-existing is backed up to `~/.agent-config-backups/<timestamp>/<tool>/`, never deleted.

**Swept** — `~/.claude/agents/` and `~/.claude/skills/` are owned by this repo. Anything not from here is backed up and removed, so after install they mirror the repo exactly. The exceptions are `~/.claude/skills/synced/` (skills Claude Code downloads from claude.ai) and `~/.claude/skills/.trash/`, which belong to Claude Code and are left alone. In a project nothing is touched except a leftover link from the old optional tier (a symlink into `core/optional-skills/`); the project's own skills stay.

Each `link` line says `new`, `exists` (already that link) or `replace`, so `--dry-run` shows what a run would change.

## Guard rails

Following [Rethinking Claude Code best practices](https://claude.dev/blog/rethinking-claude-code-best-practices/) (2026-12-16): a hard rule lives in a deny rule, the auto mode config, a hook or CI, and CLAUDE.md keeps one plain sentence of it, because auto mode and cloud threads read CLAUDE.md.

**Deny rules for what can't be undone** (`settings.json`, every project, every mode). Besides the force pushes, `git clean -f` and `rm -rf` of `~` or `/`: `git * --hard*` (also `git -C <dir> reset --hard`), `git checkout -- <path>`, `git checkout .`, `git restore`, `git stash drop` and `git stash clear`, since each drops uncommitted work for good. `git restore --staged` is caught too; unstage with `git reset -- <path>`. `Read` is denied for `.env` and `.env.*` at any depth (`.env.example`, `.sample` and `.template` stay readable) and for `~/.ssh`, `~/.aws`, `~/.config/gh` and `~/.netrc`. A Read rule stops only the Read tool, not `cat .env` or a script; a Bash rule matches only the command text, so `sh -c 'git checkout -- .'` gets past it. Both are a guard against mistakes, not a sandbox.

**Auto mode.** `autoMode` in `settings.json` tells the classifier whose GitHub is trusted and adds rules from CLAUDE.md. An allow rule lets Claude push to any branch of a repo under github.com/ruhalis, `main` included, without a request to push (since 2026-12-18; force pushes stay denied). Soft rules: pushing to anyone else's repo needs a request to push there, merging a PR needs an explicit request, flashing a board or moving a motor needs one naming the device, and a Cloudflare write needs one naming the resource and account. Setting `disableClaudeAiConnectors` is a hard deny. Every list keeps `"$defaults"`. A merge can be reverted, so it is a soft rule rather than a deny. `/auto-mode-setup` and `/permissions` write `autoMode` to the live file, so `install.sh` keeps the live file's own entries and adds the repo's to each list, dropping retired ones such as the old "pushing needs a request to push" rule. After a change, run `claude auto-mode config` to see the result and `claude auto-mode critique` for feedback. No permission allow rules ship here: a narrow one like `Bash(git push *)` skips the classifier, and `bench.sh` lists any it finds. The push allowance is an `autoMode.allow` entry instead, which the classifier still reads, so it can tell a push to your repo from one elsewhere. The sandbox (`/sandbox`) is not turned on, because it would cut off serial ports, git over SSH and writes outside the project.

**Checks that decide a merge.** `scripts/check.sh` runs in CI on every PR (`.github/workflows/check.yml`, jobs `check (ubuntu-latest)` and `check (macos-latest)`; no secrets, no condition). In a cloud Claude Code session started on this repo, the Stop hook `.claude/hooks/on-stop.sh` runs it too and exits 2 on a failure, so Claude has to fix it before it can stop; after three failed tries it lets Claude stop with a notice. It does nothing locally (the verifier runs checks there), or when the tree is clean and `HEAD` is already on `origin/main`. `.claude/settings.json` denies Claude edits to the hook, the project settings and `check.sh`; change those by hand. Projects cloud threads read neither the project settings nor the hook, so for them CI is the check, and the branch rule on `main` makes it binding: require a pull request and both `check` jobs, block force pushes, and include administrators. Required reviews don't fit a one-person repo, since GitHub doesn't let an author approve their own PR.

## Cleaning developer caches

`scripts/cleanup.sh` is opt-in and not run by `install.sh`. With no flags it only reports cache sizes. `--purge` clears the safe caches (brew, npm, uv, Xcode DerivedData, unavailable simulators). `--purge-heavy` also offers Docker images and model weights, each behind a y/N prompt unless `--yes` is given. Add `--dry-run` to print what would run.

## Agents & orchestration

The instructions come in two parts. `adapters/claude/CLAUDE.md` holds only the rules every agent follows (Git, Python, Web, Hardware, Pictures, Cloudflare, Settings). The main session's rules (what it keeps, what goes to which agent, when to escalate to Fable) are the `orchestrator` output style, `adapters/claude/output-styles/orchestrator.md`. An output style reaches the main conversation and forks but not subagents, so each subagent now reads about 3,700 characters of instructions instead of the 21,877 that CLAUDE.md held before 2026-11-27. `keep-coding-instructions: true` keeps Claude Code's own coding instructions in the system prompt next to the style.

The style makes the main session an orchestrator: it plans, decides and makes the edits whose shape is still open; it runs the targeted test, build or lint for what it just changed and fixes the failure in the same loop, and sends the full suite, long batches, benchmarks, very long output and the milestone check to verifier; design rounds that must look at their output (CAD, LED sheets, figures) stay in a session that can load the skill; and plans and design decisions stay in the main session on any model, while deep-reasoner gathers the evidence. A subagent on the same model gives no better answer and starts cold, so for a hard decision the style has Claude suggest `ultrathink` or `/effort high` instead of delegating it. Opus 5.6 runs at `medium` and Fable 5.2 at `high` (`modelSettings`). Medium is the default for both models in Claude Code, and on [FrontierCode 2.0](https://www.anthropic.com/claude-opus-5-6-and-sonnet-5-6) Opus 5.6 scores 56% at medium against 57.6% at xhigh, so implementer runs at `medium` too since 2026-12-21; deep-reasoner stays pinned at `xhigh` for long investigations. The `opus` and `sonnet` aliases mean 5.6 from Claude Code 2.1.354 on. `install.sh` seeds `modelSettings` only when it is missing; a machine that already has it needs nothing for Opus 5.6, because a level saved for Opus 5.5 doesn't carry over and 5.6 starts at medium. A subagent on Opus or Fable that has no `effort` of its own takes the saved level, which is why the agents pin theirs. Each specialist has a pinned model so nothing inherits the session model (`CLAUDE_CODE_SUBAGENT_MODEL=sonnet` covers `general-purpose`; the built-in `Plan` ignores that variable and inherits the session model):

- **deep-reasoner** (Opus at xhigh, read-only) — any investigation that spans several files or runs, complex debugging, and self-contained questions that can run in parallel. The decisions it informs stay with the main session.
- **fast-executor** (Sonnet at medium) — boilerplate, patterned edits across separate files, fixes whose shape is already decided, tests; it runs the targeted test for what it touched.
- **implementer** (Opus at medium) — a specified part that still needs judgment: a module, a feature slice or a diagnosed fix with its own files, a spec and a check. It makes the local design choices, writes and runs the targeted tests and reports what it decided. It has `Skill`, `WebSearch` and `WebFetch`, so it loads the skill the brief names and checks current API docs itself. It replaces `general-purpose` with a model override for this work, which ran at whatever effort was saved for that model.
- **verifier** (Sonnet at medium, read-only) — runs the full test suite, long batches, benchmarks and smoke tests on the orchestrator's behalf and returns pass/fail with the decisive lines; at milestones, after long unattended work or on high-stakes changes it also checks the integrated result against the acceptance criteria.

The built-in **Explore** agent is switched off with `Agent(Explore)` in `permissions.deny` (2026-11-27: about nine calls in 1,837 sessions across all repos, the last on 2026-11-09). Deleting an agent file can't remove a built-in agent, only the deny rule can; searches run in the main session, or in `deep-reasoner` when they span many files.

`isolation: "worktree"` on an Agent call branches from the pushed default branch, not from the working tree, so it only suits work that starts from there.

No hook enforces where checks run. Until 2026-12-18 a `PreToolUse` hook, `guard-main-session.sh`, denied test and build commands in the main session and sent them to verifier. It was removed because it broke the edit, test and fix loop that Anthropic's best practices call the most useful thing to give Claude: every check started a fresh subagent and came back as a summary, and the same docs now list "use subagents to protect your context window" as outdated advice for models with a 1M window. `settings.json` also carries a `permissions.deny` list (the sweeping `git add` forms `-A`, `--all`, `-u`, `--update` and `.`; force pushes in any flag order, `git reset --hard`, `git clean -f` in any flag order (`-f`, `-fd`, `-xdf`, `-d -f`, `--force`, `git -C <dir> clean -f`) and `rm -rf` of `~` or `/`, plus the rules [Guard rails](#guard-rails) lists) that applies in every permission mode and to subagents. Commits, plain pushes, merges, rebases, tags and `gh pr create` are allowed since 2026-12-03, when the git-write guard hook and its deny rules were removed. `settings.json` also sets `subagentPromptCacheTtl: "1h"` so long fan-outs keep their prompt cache, and `maxTurns` on fast-executor (60), implementer (100) and verifier (80) so a runaway run returns partial, resumable output.

The setup ships no hook of its own (the repo's own `.claude/` Stop hook runs only in cloud sessions on this repo). No hook guards KiCad or Zener board files: the earlier PCB tooling (the `kicad-review`, `pcb-author` and `pcb-enclosure` skills, the KiCad guard hook and the `kicad-happy` plugin) was removed on 2026-11-27 and rebuilt the same day as one skill, `pcb-design` (linked into aquila and athena until 2026-12-10, global since). Its protection is at the output instead of the edit: `fab_export.sh` refuses to produce an order set while ERC, DRC with schematic parity or the firmware pin diff is failing, stale or not run.
Long batches still go to verifier because their output is noise in the main thread. `deep-reasoner`, `fast-executor` and `verifier` have no `Skill` tool, so a skill that covers their work hands them its rules instead: esp-idf through its "When delegating" block, isaac through `delegate.md`; `implementer` loads the skill itself. Hardware actions (flashing, resets, motors) stay with the main session.

The advisor tool is off since 2026-12-21. Claude Code has deprecated it, [turns it off on 2027-01-05](https://code.claude.com/docs/en/advisor) for subscriptions, and recommends one strong model instead. `install.sh` removes `advisorModel` from the live settings, and `bench.sh` fails if it or an advisor rule comes back. Since 2026-12-22 a problem Opus gets wrong goes to `deep-reasoner` first and to one agent on Fable only after that, and CAD and PCB design no longer need Fable: Opus 5.6 scores above Fable 5.2 on [FrontierCode 2.0](https://www.anthropic.com/claude-opus-5-6-and-sonnet-5-6) (56% at medium, $1.35 a run, against 46% at high, $6.72), on BenchCAD 2.1 (91.4% against 83.5%) and on [Artificial Analysis's own runs](https://artificialanalysis.ai/models/comparisons/claude-opus-5-6-vs-claude-fable-5-2). No published test compares the two on PCB routing. Fable stays the pick for days of unattended work or leading many agents.

Agents are linked from `core/agents/*.md` as-is; `model:` and `effort:` in their frontmatter apply directly.
