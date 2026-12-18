# BattleScore changelog

## 0.5.1
- Sync: the same kind of problem from a friend now counts against them only once (a bug repeating on a batch of matches can no longer block them); blocking takes three different kinds of bad data.
- Sync: a shared match that doesn't list its sender is now just ignored, without counting against them, so a name mix-up can never block a friend again.
- Sync now shares Statistics (lifetime battleground win rate, total and per battleground) for every player you have read, not just matches. Your own reads always win, and shared numbers are replaced as soon as you read that player yourself. Shared ones are marked "shared by" in the details.
- Sync: friends who were wrongly blocked by the old name bug (their matches were refused as "not in the match") are unblocked when you log in, and the matches that were refused can be shared again.

## 0.5.0
- Names in the player browser, scanner and /bscore now show as in game ("Name Surname" instead of "Name-Surname"); searching with a space works too.
- Player browser: point at a player to see their details (no click needed). Moving or scrolling quickly doesn't load every player you pass; details load when the cursor rests on one.
- Enemy-faction players are now scored on their match performance alone. Their Statistics can't be read, so their win rate (from only a game or two) was pulling their score toward 1500.
- Battleground panel (team averages, top left) is now off by default. Turn it on in the options: "Show team scores in battlegrounds".
- Battleground panel: the names under each team's average are now labelled "best:" (that team's three highest-scored players you have data for).
- Smoother: reading a player's Statistics (hover, target or scanner) no longer recalculates every score at once, which could cause a short hitch each time; hovering the same player again within a minute doesn't read them again.

## 0.4.0
- Sync: a friend whose version of a match differs from yours is no longer struck again every time they announce it (this could block an honest friend after three announces).
- Sync only shares matches from the last month.
- Sync pauses in dungeons, raids and scenarios (as well as in combat), and spreads its work out more so it can't cause stutter.
- Sync: players named "Name Surname" by some clients and "Name-Surname" by others are now one player, so shared matches add to their real score instead of starting a separate 1500 record. Matches already received are fixed when you log in.
- Sync: no longer reacts to your own guild messages.
- Scanner: now keeps running inside battlegrounds (out of combat only; the start gates are the best moment), so you get Statistics for the players you play with. It still stops in arenas and dungeons.
- Scanner: inside a battleground each player is read only once; once you leave, they can be read again.

## 0.3.1
- Scanner: turns friendly nameplates on when it starts if they are off (it can only see players with a nameplate). It also checks your target, mouseover and focus, and no longer misses nameplates that were already showing.
- Scanner: players are no longer skipped when you hover other players while it scans; the window shows how many it has read.

## 0.3.0
**Scanner**
- Click a player to target them; right-click still opens the player menu.
- Whisper, Invite and the menu use the game's own "Name Surname" form, so they reach the right player.
- Each player shows their record per battleground (WSG, AB, DI, AV).
- Players drop off the list when they haven't been nearby for 5 minutes (gone into a dungeon, battleground or
  elsewhere); group members drop off as soon as they enter an instance.
- After a /reload or login it keeps scanning minimized; the first minimap right-click shows it.

**Player browser**
- Class colours for everyone: the class is now remembered whenever you see a player.
- The details show a per-battleground breakdown: record, win %, what it's worth and team size.

**Colours**
- New order: grey < white < green < yellow (1500, average) < blue < purple < orange < red. Green now means a bit
  below average. Per-battleground records are coloured by what they're worth, like scores.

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
