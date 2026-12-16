# PvPScore — notes

GearScore-style PvP rating on players. Everything is read out of combat.

## Model (Rating.lua, pure Lua) — v2, agreed 2026-12-16
- final = (win rate + performance) / 2; both 1500 at neutral. Colour ladder: 900 grey, 1200 white, 1500 yellow,
  1750 green, 2000 blue, 2200 purple, 2400 orange (gladiator), 2600 red.
- Win rate = 1500 + 1300·tanh((w' − 0.5) / 0.188), w' = 0.5 + (w − 0.5)·min(1, games/100). 66% of 100 → 2400.
  wins/games = Statistics (won/played) + shared BGs after the Statistics were read.
- Match score per player:
  D = damage / own team damage × team size; H = healing / ENEMY team damage × team size (1.0 = fair share).
  out = D + H (hybrids get both; works with no healers on either side).
  score = 0.6·log2(out) + 0.15·log2((kb+1)/(mean+1)) + 0.15·log2((meanDeaths+1)/(deaths+1))
          + 0.1·log2((obj+1)/(meanObj+1)) [if the BG has objectives]; each term clipped ±2.
  Match weight = min(1, duration/10 min), floor 0.2.
- Performance = 1500 + 1300·tanh(avg/1.2)·min(1, Σweights/10); avg over the newest 10 matches, weight 0.9^age.
- `tools\bin\lua5.1.exe tools\scenarios.lua` prints sample outputs.

## Data (Store.lua, schema 2)
- Source of truth: db.stats (Statistics), db.matches (scoreboards), db.summaries (folded matches). db.players is derived.
- Over 300 matches the oldest are folded into per-player summaries {n, w, t1, last 10 scores}: same rating, ids kept
  in db.folded so they can't be re-added. Summaries keep scores computed with the formula at fold time.
- Match id = map:winner:hash(players):ΣKB:Σdeaths:Σdmg:Σheal, identical on every client that saw the scoreboard.
- v1 → v2 migration: kept Statistics, dropped derived numbers (rebuilt from matches).

## Sharing (Comm.lua)
AceComm prefix PvPScore1, LibSerialize + LibDeflate. have (recent 40 ids) → GUILD / PARTY / RAID after login and
when leaving a BG; want (≤10 missing) and match by whisper. Matches validated, stored with src = sender.
`/pvps share off` disables. Not yet: BNet friends, trust filtering per source.

## Dev seed
`tools\bin\lua5.1.exe tools\backtest.lua "<WTF>\SavedVariables\PvPStatsHistory.lua" data\PvPScore\DevSeed.lua`
→ match records + own Statistics, appended to the installed Build.lua by deploy.bat (dev only), imported once per id.
Backtest 2026-12-16: Athrana 2248 (win rate 2079 from 26/34, performance 2418). Winner prediction from past matches
is worse than a coin flip (log loss 0.94): team averages are dominated by healers and by the user's own duo.
Fine for a player score; not a match predictor.

## To confirm in game
- Other players' Statistics via achievement comparison. Tooltip, character/inspect label positions.
- PVP_MATCH_COMPLETE args, C_PvP.GetActiveMatchDuration. Addon messages to GUILD/WHISPER on Forever.
