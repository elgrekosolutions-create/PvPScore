# BattleScore (BattleScore) changelog

## 0.1.2
- Everything is BattleScore now: the addon folder, saved data and commands.
- Commands: `/bscore` or `/battlescore` (replace `/pvps`).

## 0.1.1
- New name: **BattleScore** (the old name PvPScore was taken). The addon folder, saved data and `/pvps` command kept the old name.
- Minimap button: the WSG flag icon with a small gold 1500 on it.
- Tooltip now reads `BattleScore: 1803 - 66% - B`.

## 0.1.0
First release of **BattleScore** (first named PvPScore). A GearScore-style PvP score for players, built from battleground results.

**The score**
- Final score = (win rate rating + performance rating) / 2. 1500 is average and shows yellow.
- Win rate rating comes from the game's own Statistics (battlegrounds played and won), read for you and for
  players you mouse over or target nearby, out of combat. Big battlegrounds count more (AV 2.0, AB and Darkspear
  Islands 1.3, WSG 1.0). 66% over 100 games = 2400; short records stay close to 1500.
- Performance rating comes from the end-of-match scoreboard of battlegrounds you played: damage and killing blows,
  healing (as a share of the enemy team's damage), deaths (they matter little) and objectives weighted per
  battleground (defending counts more in AB and AV, captures count more in WSG). Only the last 10 matches count,
  newest most. Players without matches get a cautious estimate based on their win rate.

**Display**
- Tooltip: `BattleScore: 1803 - 66% - B` (score, win rate, performance tier E–S), or a wider two-line style.
- Character and inspect windows: the score at the top-left of the model, like GearScore.
- Battleground panel: each team's average score and its best known players.
- Player browser (minimap button or `/bscore browse`): search, filters, sortable columns, pages, and each player's
  recent matches with how they moved the ratings.

**Sharing (optional)**
- Auto sync with party, friends, guild and the battleground you're in. A box only syncs when both players tick it.
- Shared results are checked: senders must have played in the match, data must be possible, conflicting versions are
  resolved in favour of your own data, and sending too much gets a sender ignored.
- Syncing never runs in combat or in the 10 seconds after, and is spread out so it can't cause lag.

**Commands** (`/bscore` or `/battlescore`)
- `/bscore`: score of your target, or yours.
- `/bscore <name>`: score of players whose name starts with that text.
- `/bscore browse`: open the player browser (also: left-click the minimap button).
- `/bscore options`: open the options (also: right-click the minimap button).
- `/bscore info`: what the addon knows: players, matches, sync status.
- `/bscore sync`: offer your recent matches to the groups you ticked now, instead of waiting.
