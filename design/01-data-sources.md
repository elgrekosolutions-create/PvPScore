# Data sources (WoW Forever, Midnight client)

| Data | API | Status |
|---|---|---|
| Own BGs played / won | `GetStatistic(839)`, `GetStatistic(840)` | **Confirmed** (PvP Stats & History, Forever 1.60.1) |
| Per-BG statistics (own) | WSG 52/105, AB 55/51, AV 53/49, Darkspear 64179/64176 (played/won) | Confirmed by PSH; not used yet |
| Others' BGs played / won | `SetAchievementComparisonUnit(unit)` → `INSPECT_ACHIEVEMENT_READY` → `GetComparisonStatistic(id)` | **To confirm**. Needs inspect range, out of combat |
| End-of-match scoreboard | `C_PvP.GetScoreInfo(i)`: name, faction, killingBlows, honorableKills, deaths, damageDone, healingDone, classToken, talentSpec, roleAssigned, stats[] | **Confirmed readable once the match is complete** (PSH: 0 secret values over 27 matches). Secret during the match |
| Objective columns | `C_PvP.GetMatchPVPStatColumns()`: pvpStatID, name, tooltip | Confirmed (see below) |
| Winner | `GetBattlefieldWinner()` (0 Horde, 1 Alliance) | Confirmed by PSH |
| Duration | `C_PvP.GetActiveMatchDuration()`, fallback `PVP_MATCH_COMPLETE` argument, fallback our own timer | To confirm |
| Positions of other players | `UnitPosition` / map pins | Not used: restricted in instances, and we only read after the match. Defenders come from the scoreboard (02) |
| Combat log | `COMBAT_LOG_EVENT_UNFILTERED` | **Blocked** on Forever. Never register it |

## Objective columns seen (PSH data)
| BG | Map id | Columns |
|---|---|---|
| Arathi Basin | 529 | 122 Bases Assaulted, 123 Bases Defended |
| Warsong Gulch | 489 | 42 Flag Captures, 44 Flag Returns |
| Darkspear Islands | 2997 | 1026 Flag Captures, 1027 Bases Assaulted, 1028 Bases Defended |
| Alterac Valley | 30 | not recorded yet. Expected: Graveyards/Towers Assaulted/Defended, Mines Captured, Leaders Killed, Secondary Objectives |

Columns are classified **by name** (`defend` / `assault` / `return` / `captur` / other), so AV and new BGs work without an id table.

## Names
The scoreboard gives `"Name-Surname"` (on Forever the realm part is the character's surname). Your own line may lack the
surname; it's completed with `ns.Util.FullName("player")`. Player keys are `"Name-Surname"`.
