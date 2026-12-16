# PvPScore — notes

GearScore-style PvP rating on players. Everything is read out of combat.

## Model (Rating.lua, pure Lua)
- final = team + perf. Base 1500 = yellow. Colour ladder: 900 grey, 1200 white, 1500 yellow, 1700 green,
  1900 blue, 2100 purple, 2300 orange, 2500 red (interpolated).
- team = Seed(BG won, BG played from Statistics) + Elo deltas from shared BGs.
  Seed pulls toward 50% with 20 phantom games; spread ±400. Elo K 6 → 24 over the first 40 known games.
- perf = moving offset (±300 cap). Per match score from output (damage share + healing share),
  killing blows, deaths and objectives (sum of the BG's own stat columns), each against the match mean.
  Weight = duration (full at 10 min) × size (n/(n+10)). First match moves 1/8 of the way.
- Split shown in tooltip: "Win rate" (light blue) and "Performance" (green/red).

## Data sources
- Own statistics: GetStatistic(839 played, 840 won). Confirmed on Forever 1.60.1 by PvP Stats & History.
- Others: SetAchievementComparisonUnit + GetComparisonStatistic on mouseover/target. NOT yet confirmed in game.
- Scoreboard: C_PvP.GetScoreInfo after PVP_MATCH_COMPLETE (numbers readable after the end; PSH saw 0 secrets).

## Dev seed
`tools\bin\lua5.1.exe tools\backtest.lua "<WTF>\SavedVariables\PvPStatsHistory.lua" data\PvPScore\DevSeed.lua`
deploy.bat appends data/<Addon>/DevSeed.lua to the installed Build.lua (dev installs only). Imported once per seed id;
existing players are never overwritten.
Backtest 2026-12-16: 27 matches, 628 players (56 seen twice+). Winner prediction 67% / log loss 0.676 (mostly from
the user's own strong record, not real signal yet). Performance repeat correlation 0.60 over 113 pairs.

## To confirm in game
- Comparison statistics for other players arrive (mouse over someone nearby, /pvps with them targeted).
- Tooltip lines; character/inspect window label position (anchored bottom-left of CharacterModelScene / InspectModelFrame).
- PVP_MATCH_COMPLETE args and C_PvP.GetActiveMatchDuration on Forever.

## Open
- Sharing ratings between users (AceComm), settings panel, nameplate display.
