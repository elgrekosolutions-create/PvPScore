# Architecture

```
BattleScore/
  BattleScore.toc
  Core.lua        namespace, event bus (ns:On / ns:Fire, internal events ID_*), Queue, Ticker, FullName
  Build.lua       build stamp; dev installs get ns.devInstall and the dev seed appended by deploy.bat
  Util/Secret.lua the only place that touches possibly-secret values
  Log.lua         ring buffer in BattleScoreDB.log (1500 lines dev, 200 release), chat echo on dev installs
  Rating.lua      all math, no WoW globals (tests and tools load it directly)
  Store.lua       saved data, trust rules, folding, recomputation
  Stats.lua       Statistics: own (GetStatistic) and others (achievement comparison)
  Match.lua       end-of-BG scoreboard → match record
  Comm.lua        sharing with guild / party (AceComm + LibSerialize + LibDeflate)
  Config.lua      user options (BattleScoreDB.profile), ID_CONFIG_CHANGED
  Display.lua     tooltip (short / wide), character / inspect window label
  BGFrame.lua     battleground panel: team averages, best known players
  Browser.lua     player browser window
  Options.lua     AceConfig options window (General, Auto sync, Developer on dev installs)
  Minimap.lua     minimap button (left: browser, right: options)
  Slash.lua       /bscore
tools/
  backtest.lua    replay PSH matches, report, write data/BattleScore/DevSeed.lua
  scenarios.lua   sample outputs of the model
  log.lua         print the in-game log from the SavedVariables file
tests/BattleScore/run.lua  offline tests on the mock client
```

## Saved data (BattleScoreDB, schema 2)
| Field | Content | Kind |
|---|---|---|
| `stats[key]` | `{ w, g, t }` BGs won / played from Statistics, read at time t | source |
| `matches[id]` | `{ id, gk, t, map, name, dur, winner, src, seen, disputed, players = { {key, team, dmg, heal, kb, deaths, o = {category = n}, class} } }` | source |
| `summaries[key]` | `{ n, w, t1, last = { {s, w, t, def} ×≤10 } }`: stands in for folded matches | source |
| `folded[id]` | time: ids already folded (can't be re-added) | bookkeeping |
| `peers[sender]` | `{ strikes, last, day, count }` | trust |
| `disputes` | last 50 shared versions replaced by our own record | audit |
| `players[key]` | `{ team, perf, final, wins, games, pn, defs, verified, tag }` | **derived**, rebuilt by Recalc |

## Recomputation
`Store.Recalc` → `Rating.Recalc(stats, summaries, matches)`: starts from summaries, replays live matches in time order
(skipping disputed ones and ones only vouched for by blocked senders), then adds Statistics. It runs at load, after
each match, after Statistics arrive, and (debounced) after shared matches arrive.

## Folding (never just delete)
Above 300 stored matches the oldest are folded: each player's summary gets +games / +wins and the match's score in
`last` (only the newest 10 kept, the same as the performance window). Tests confirm that a folded history gives exactly the
same rating as the full one. Caveat: folded scores are frozen with the formula of the day they were folded.

## Migrations
- v1 → v2: kept Statistics; dropped v1's derived numbers (rebuilt from matches); dev seed re-imported as matches.
- Fields added since v2 (peers, disputes, gk, o) are filled in at load; older records with `obj` instead of `o` still work.

## Logging and debugging (dev installs)
- `ns.Log(cat, fmt, ...)`: categories error, load, tooltip, stats, match, comm, store, ui. Arguments go through
  `Secret.Describe`, so a log line can never trip on a secret value. Repeated identical lines are throttled (2 s).
- Dev installs echo error, load, stats, match, comm and tooltip to chat by default; `/bscore debug off|on|<category>` changes that.
- `/bscore log [n]` in game; `tools\bin\lua5.1.exe tools\log.lua [n] [category]` reads it from disk after /reload.
- At load: missing modules are reported (a file that failed to load is otherwise silent), plus whether the tooltip hooks
  and the character window label were installed.
- Event-handler errors go to the log with a short stack.
