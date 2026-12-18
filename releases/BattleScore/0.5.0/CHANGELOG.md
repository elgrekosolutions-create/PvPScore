## 0.5.0
- Names in the player browser, scanner and /bscore now show as in game ("Name Surname" instead of "Name-Surname"); searching with a space works too.
- Player browser: point at a player to see their details (no click needed). Moving or scrolling quickly doesn't load every player you pass; details load when the cursor rests on one.
- Enemy-faction players are now scored on their match performance alone. Their Statistics can't be read, so their win rate (from only a game or two) was pulling their score toward 1500.
- Battleground panel (team averages, top left) is now off by default. Turn it on in the options: "Show team scores in battlegrounds".
- Battleground panel: the names under each team's average are now labelled "best:" (that team's three highest-scored players you have data for).
- Smoother: reading a player's Statistics (hover, target or scanner) no longer recalculates every score at once, which could cause a short hitch each time; hovering the same player again within a minute doesn't read them again.

