# Handover: BattleScore (WoW Forever addon)

For an agent taking over this project. Read this, then `CLAUDE.md` (workspace + API rules) and
`design/00-overview.md` (every product decision, numbered). State as of 2026-12-16, release 0.1.0.

## What it is
A GearScore-style PvP number on players for **WoW Forever** (modern Retail/Midnight client, `## Interface: 16001`).
`final = (win rate rating + performance rating) / 2`, both 1500 at neutral; 1500 shows yellow.
- **Win rate rating**: the game's Statistics (BGs played/won, per BG) for you and nearby players, weighted by BG
  (AV 2.0, AB/Darkspear 1.3, WSG 1.0), plus shared BGs after the read. 66% over 100 games = 2400.
- **Performance rating**: end-of-match scoreboard, each player against their own BG; last 10 matches, newest
  weighted most. No data = an estimate leaning toward the win rate (shown in the browser only).
- Displays: tooltip line, character/inspect window label, BG panel, player browser, options window, minimap button.
- Optional sync of BG results between addon users (party/friends/guild/bg boxes, both sides must tick).

## Where things are
| Path | What |
|---|---|
| `BattleScore/` | the addon (only this folder ships). Module per file, `local _, ns = ...` |
| `BattleScore/Rating.lua` | ALL math, no WoW globals (tests and tools load it directly). Tunables in `R.cfg` |
| `BattleScore/Store.lua` | SavedVariables schema 2, trust/conflict rules, folding, `St.Recalc` |
| `BattleScore/Stats.lua` | Statistics reads (own: `GetStatistic`; others: achievement comparison) |
| `BattleScore/Match.lua` | scoreboard read at `PVP_MATCH_COMPLETE` |
| `BattleScore/Comm.lua` | sync protocol, flood limits, calm-time job queue |
| `BattleScore/Display.lua`, `Browser.lua`, `BGFrame.lua`, `Options.lua`, `Minimap.lua`, `Config.lua`, `Slash.lua`, `Log.lua` | UI, options, logging |
| `tests/BattleScore/run.lua` | 159 offline tests on the mock client (`tools/sim/wowmock.lua`) |
| `design/` | 00 overview/decisions, 01 data sources, 02 rating model, 03 architecture, 04 sharing/trust, 05 roadmap, todo |
| `design/scenarios-output.txt` | sample outputs; regenerate with `tools\bin\lua5.1.exe tools\scenarios.lua` |
| `tools/backtest.lua` | replays the user's PvP Stats & History data; writes `data/BattleScore/DevSeed.lua` |
| `tools/log.lua` | prints the in-game log from the account SavedVariables |
| `changelogs/BattleScore.md`, `releases/BattleScore/0.1.0/` | release notes, released zip (never overwrite) |

## How to work (the user expects this every time)
1. Change code, then **`test.bat BattleScore deploy`** (syntax, luacheck, tests, then copy into the game).
   Run batch files from bash as `cmd.exe //c "e:\\projects\\BattleScore\\test.bat BattleScore deploy"`.
2. The user types `/reload` in game and reports back, often with screenshots.
3. Add a test for every rule change; update `design/` (append a numbered row to `design/00-overview.md`,
   and the formula/table in `02-rating-model.md` or `04-sharing-and-trust.md`).
4. Commit with a short message (end with the co-author line), and push (`origin` = private GitHub repo
   `elgrekosolutions-create/BattleScore`, branch `master`).
5. Rating changes: re-run `tools/scenarios.lua > design/scenarios-output.txt` and the backtest (below).

Debugging in game: dev deploys log everything. Ask the user to `/reload` (that writes SavedVariables), then
`tools\bin\lua5.1.exe tools\log.lua 200 [category]` (categories: error, load, tooltip, stats, match, comm, store, ui).
Raw data: `E:\World of Warcraft\_forever_\WTF\Account\<account>\SavedVariables\BattleScore.lua` (BattleScoreDB).

Backtest / dev seed:
`tools\bin\lua5.1.exe tools\backtest.lua "E:/World of Warcraft/_forever_/WTF/Account/<account>/SavedVariables/PvPStatsHistory.lua" data/BattleScore/DevSeed.lua`
`deploy.bat` appends that seed to the installed Build.lua (dev only; `release.bat` never includes it).

Changelog: add each user-visible change under `## Unreleased` in `changelogs/BattleScore.md` as you go. Every deploy
refreshes `releases/BattleScore/next/` (zip + Unreleased notes, gitignored).
Release (only when the user uploads): `release.bat BattleScore bump [patch|minor|major]`, commit,
`git tag BattleScore-v<version>`, `git push origin <tag>`, `gh release create`, add a fresh `## Unreleased`.

## Rules that bit us (keep them)
- **Secret values**: route every possibly-secret API read through `ns.Secret` (`S.Num`, `S.Str`, `S.Bool`, `S.Call`).
  No combat log. Scoreboard numbers are readable only after the match ends.
- Names are keys: `"Name-Surname"` (Forever's realm part is the surname); use `ns.Util.FullName(unit)`.
- Never use flat numbers in checks: scale with the match (`R.Scale`: median player output, damage per KB). Level brackets.
- Cross-team consistency (KB vs enemy deaths, healing vs enemy damage) **never refuses** a match (long AVs rotate
  players); it only decides conflicts. Hard limits (duration, team size, per-player maxima) do refuse.
- Conflicting versions of one BG: foreign loses, then inconsistent, then the one that inflates more; tie keeps ours.
  Small damage/healing differences (DoT/HoT ticks after the end) are the same match.
- Learned data is never deleted: old matches fold into per-player summaries; migrations are versioned and announced.
- Sync never runs in combat or within 10 s after it; one job per 0.15 s (Comm.Job).
- Tooltip: draw nothing without data, leave out unknown parts, no estimates, add the line when data arrives late.
- Under 10 games the win rate shows as wins/games, not a percentage.
- Before validating a rule, check it against the user's real boards (backtest data) — two rules were wrong on real data.

## User preferences
- Short, direct answers; numbers and tables to verify logic ("show me sample outputs").
- They decide product rules; offer a recommendation with a table of effects, then implement what they pick.
- Options must never change the algorithm (display and sharing only).
- Mid-turn messages are common: fold them into the current work.

## Open items (design/todo.md)
- Confirm in game: BG-box sync via INSTANCE_CHAT after a match; have/want/match between two users.
- Per-row scores on the Blizzard scoreboard (needs `/fstack` output of a scoreboard row).
- AV objective column names (not recorded yet; classification is by name so it should work).
- `/bscore trust` view for strikes/blocked peers/disputes; whether single-source shared matches get half weight.
- Before going public: ask the Forever team about reading other players' Statistics (achievement comparison is
  a public API, but Forever hides the Compare button); strip real player names from `design/` docs.
- Not done: GitHub release page, CurseForge/Wago upload.
