# PvPScore — notes

Working name. Shows a GearScore-style PvP rating (MMR) on players. All reads happen out of combat.

## Design (agreed 2026-12-16)
1. **Seed MMR** from the player's statistics: battleground win/loss only.
   - Source (to verify in game): achievement comparison (`SetAchievementComparisonUnit` +
     `GetComparisonStatistic`) after `INSPECT_ACHIEVEMENT_READY`; needs inspect range, out of combat.
   - Candidate statistic IDs: Battlegrounds played / won (look up and confirm with /dump, don't guess).
2. **Adjust MMR** when we share a BG with them: at match end read the scoreboard and convert their stats
   into an MMR change.
   - Source (to verify): `UPDATE_BATTLEFIELD_SCORE` / `PVP_MATCH_COMPLETE`, `C_PvP.GetScoreInfo(i)`
     (name, faction, kills, deaths, HKs, damage, healing, objective stats), `GetBattlefieldWinner`.
   - Open risk: whether scoreboard fields are secret values on Forever. Route through `ns.Secret`.
3. Store per-player records in SavedVariables keyed by `ns.Util.FullName`.

## Open questions
- Seed formula (win rate + sample-size confidence, e.g. Bayesian prior toward 1500).
- Performance → MMR mapping (team result vs. personal stats, normalise per BG/role, healer vs. DPS).
- Display: tooltip line, colour bands like GearScore, nameplates/target frame?
- Share ratings between addon users (AceComm) or keep local only?
