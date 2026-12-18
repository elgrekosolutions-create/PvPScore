# BattleScore: overview and decisions

## Goal
A GearScore-style number on every player, but for PvP: how good they are in battlegrounds.
Shown in the tooltip (and the character and inspect windows), coloured like GearScore. Everything is read **out of combat**.

## Decisions (with the user, 2026-12-16)
| # | Decision |
|---|---|
| 1 | Two ratings, both **1500 at neutral**: **win rate** and **performance**. Final = (win rate + performance) / 2. |
| 2 | 1500 shows **yellow**. GearScore-style ladder above and below it (see 02). |
| 3 | Win rate comes from the game's **Statistics** (BGs won / played) and is treated as the truth. **66% over 100 games = 2400** (gladiator). |
| 4 | Few games = small moves (no lucky streaks): win rate leans toward 50% until 100 games are known. |
| 5 | Performance compares each player with **the others in the same BG**: damage, healing, killing blows, deaths, objectives, BG size, duration. |
| 6 | Healing is measured as **the share of the enemy team's damage that was healed back**, times team size. It works with no healers on either side, and hybrids get credit for damage and healing. |
| 7 | Performance uses only the **last 10 matches**, newest weighted most (gear and levels change). |
| 8 | Tooltip is one line: score - win rate % - performance tier (E..S), each in its own ladder colour. Flag players whose win rate and performance disagree a lot (**Underdog** / **Carried**). |
| 9 | The **first minute** of a match doesn't count (gates, running). Quick decisive matches still count for a fair amount (a 4-minute match weighs 0.67). |
| 10 | Objectives are weighted per BG: AB defends > assaults; WSG captures > returns; Darkspear bases like AB, flag captures little; AV captures little, defences a lot. |
| 11 | **Defenders** (mostly defend objectives) get a small bonus and a tooltip tag. |
| 12 | Everything is **recomputed from stored match history**. Old matches are folded into a summary entry per player that keeps what the rating needs, never just deleted. |
| 13 | BG results are **shared with friendly addon users** (guild, party) so scores are rebuilt from more matches. Conflicting or tampered data has to be handled (see 04). |
| 14 | Dev installs are seeded from the user's **PvP Stats & History** saved data; it was also used to backtest. |

## Documents
- [01-data-sources.md](01-data-sources.md): what the game lets us read, IDs, what's confirmed.
- [02-rating-model.md](02-rating-model.md): every formula and constant, with sample outputs.
- [03-architecture.md](03-architecture.md): modules, saved data, recomputation and folding.
- [04-sharing-and-trust.md](04-sharing-and-trust.md): protocol and the rules against bad data.
- [05-roadmap.md](05-roadmap.md) and [todo.md](todo.md).
- [scenarios-output.txt](scenarios-output.txt): output of `tools\bin\lua5.1.exe tools\scenarios.lua`.

## Later decisions
| # | Decision |
|---|---|
| 15 | Objectives stay at 10% of the match score. |
| 16 | Win rate rating weights each game by BG size: AV 2.0, AB and Darkspear 1.3, WSG 1.0. The % shown stays plain wins / games. **Replaced by 38.** |
| 17 | Dev installs log everything (Log.lua) to the SavedVariables and chat, for debugging in game. |
| 18 | Options window (AceConfig): tooltip on/off and style (short / wide), battleground panel, colour scheme, colour toggles, minimap button. **No option changes the algorithm.** |
| 19 | Auto sync boxes: party, friends, guild, battleground. A box syncs only when **both sides** ticked it, and only with someone really in that group. |
| 20 | Underdog / Carried are shown as a grey **?** after the score. |
| 21 | Player browser (from WhatTheDamage's explorer): search, filters, sortable columns, recent matches. |
| 22 | Tooltip draws nothing for players without data, leaves out unknown parts, and adds the line by itself when data arrives while hovering. |
| 23 | Damage dealers: output = 0.55 damage share + 0.45 killing-blow share + healing share (was 0.4 / 0.6: killing blows weighed too much). |
| 24 | Empty or one-sided boards (a team left) weigh by balance; under 3 players on a side = not rated. Match score clamped ±1.5. |
| 25 | Shared messages have size and rate limits like WhatTheDamage (see 04). |
| 26 | No performance data: a virtual entry 40% of the way from 1500 toward the win rate rating; it fades out over the first 10 matches, and a match always moves performance toward what it shows. |
| 27 | Deaths matter little (8%, and dying less than average earns at most +0.5 before weighting): being AFK or never taking risks must not pay. |
| 28 | Performance estimate leans harder on a well-supported win rate (40% → 80% of the way at 100+ games). Estimates show only in the player browser and /bscore (grey, ~); never in the tooltip. |
| 29 | Sync only runs in calm time: never in combat or within 10 s after it, one job per 0.15 s, batched recomputes. |
| 30 | Conflicting versions of one BG: foreign loses first, then impossible, then the one that inflates more; ties keep the one we had. Small damage/healing differences (DoT/HoT ticks after the end, ≤ 3% or 3,000) are the same match, not a conflict. |
| 31 | All flat numbers in the checks scale with the match (median player output, damage per KB), so they work in every level bracket. |
| 32 | Cross-team consistency (KB vs deaths, healing vs damage) never refuses a match, since long AVs rotate players; it only decides which version drops in a conflict. Hard limits still refuse. |
| 33 | Win rate keeps the linear pull toward 50% up to 100 games (considered a square-root version; kept the current one: a short record like 2/10 staying near average is acceptable). **Replaced by 38.** |
| 34 | Win rate curve is flat near 50% (45–55% within ±150 of 1500) and steep further out; 66% over 100 games still = 2400. |
| 35 | Character and inspect windows show a GearScore-style label (score, then win % - tier) on an overlay at the top-left of the model (the bottom row has the weapon slots); inspecting an unknown player requests their Statistics. |
| 36 | Under 10 games the win rate shows as wins/games (0/2) instead of a percentage, everywhere. |
| 37 | Scanner (off by default): out of combat, reads the Statistics of nearby players (nameplates, party, raid), one per second, not again within 60 s or while fresh (6 h). Lists players at or above a minimum score (option, default 1800) in a window with Whisper / Invite. Display only. | Closing the window stops the scan; minimize keeps scanning and reopens the window on a new find. Scanner reads share one recompute per 3 s. Runs in battlegrounds (out of combat); stops in arenas and dungeons. Within one battleground each player is read once; outside, good reads stay fresh for 6 h and others can be read again.
| 38 | Win rate by team size: one player is 1/size of the team, so the gap from 50% is scaled by size/10 (60% in AV = 0.40, in WSG = 0.10) and each BG gives games / (size/10)² of evidence. Skill = evidence-weighted average, pulled toward 50% statistically (τ = 0.10). 60% over 100 AV = 60% over 100 WSG = 1972; 66% over 100 WSG still 2400. Replaces 16 and 33. |
| 39 | Colour order: grey (900) < white (1150) < green (1350) < **yellow (1500)** < blue (1800) < purple (2100) < orange (2400) < red (2700). Green is below average, like enemy level colours. Both blended and stepped schemes use it. Per-BG records are coloured by their own win rate rating. |
