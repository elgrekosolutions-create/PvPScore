# BattleScore changelog

## 0.1.3
- Win rate rating rethought: one player is 1 of 10 in WSG but 1 of 40 in AV, so a win rate above 50% in AV means
  more, but each AV game is weaker evidence. 60% over 100 AVs now rates like 60% over 100 WSGs; losing AVs no longer
  drags down a strong WSG record. Short records move a bit more than before (7/10 = 1774).
- Scanner: switch it on and it reads the players around you (out of combat, one per second) and lists the ones at or
  above a minimum score (option, default 1800) in a resizable window with Whisper, Invite and Inspect buttons and
  the normal player menu on right-click. `/bscore scan`.
- Closing the scanner window stops the scan; minimize keeps scanning and reopens the window when it finds someone new.
- Minimap right-click while minimized shows the scanner again; the next right-click stops it.
- The scanner stops by itself in battlegrounds, arenas and dungeons.
- Scanner reads are batched into one score update every few seconds, so busy areas don't stutter.
- Minimap button: left-click players, right-click start/stop the scanner, shift-click options,
  shift-right-click hide the button.

## 0.1.2
First release of **BattleScore**. A GearScore-style PvP score for players, built from battleground results.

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
- Minimap button (the WSG flag with a gold 1500): left-click for the player browser, right-click for options.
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
