# BattleScore changelog

## Unreleased
- Player browser: class colours for everyone (the class is now remembered when you see a player), and a
  per-battleground breakdown in the details: record, win %, what it's worth and team size.
- Colours: grey < white < green < yellow (1500, average) < blue < purple < orange < red. Green now means a bit
  below average.
- Scanner and player browser: each player shows their record per battleground (WSG, AB, DI, AV), each coloured
  like a score by what that record is worth.
- Scanner: clicking a player to target them now works with the default key-down setting.
- Scanner: players drop off the list when they haven't been nearby for 5 minutes (gone into a dungeon, battleground
  or elsewhere); group members drop off as soon as they enter an instance.
- Scanner: after a /reload or login it keeps scanning minimized; the first minimap right-click shows it
  (it used to scan with no window, and the first right-click stopped it).
- Scanner: click a player to target them (right-click still opens the player menu).

## 0.2.0
**Scanner (new)**
- Switch it on and it reads the players around you (out of combat, one per second) and lists everyone at or above a
  minimum score (option, default 1800) in a resizable window.
- Each player has Whisper, Invite and Inspect buttons; right-click for the normal player menu.
- Minimize keeps scanning and brings the window back when someone new is found; closing it stops the scan.
- Stops by itself in battlegrounds, arenas and dungeons. Score updates are batched, so busy cities don't stutter.
- `/bscore scan` opens it, `/bscore scan on|off` switches it.

**Win rate rating rethought**
- One player is 1 of 10 in WSG but 1 of 40 in AV. A win rate above 50% in AV therefore says more about a player,
  but each AV game is weaker evidence. 60% over 100 AVs now rates like 60% over 100 WSGs, and losing AVs no longer
  drags down a strong WSG record. Short records move a bit more than before (7/10 = 1774).

**Minimap button**
- Left-click: players. Right-click: start the scanner, show it again if minimized, or stop it.
- Shift-click: options. Shift-right-click: hide the button.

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
