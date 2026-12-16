# Architecture

```
PvPScore/
  PvPScore.toc
  Core.lua        namespace, event bus (ns:On / ns:Fire, internal events ID_*), Queue, Ticker, FullName
  Build.lua       build stamp; dev installs get ns.devInstall and the dev seed appended by deploy.bat
  Util/Secret.lua the only place that touches possibly-secret values
  Rating.lua      all math, no WoW globals (tests and tools load it directly)
  Store.lua       saved data, trust rules, folding, recomputation
  Stats.lua       Statistics: own (GetStatistic) and others (achievement comparison)
  Match.lua       end-of-BG scoreboard → match record
  Comm.lua        sharing with guild / party (AceComm + LibSerialize + LibDeflate)
  Display.lua     tooltip lines, character / inspect window label
  Slash.lua       /pvps
tools/
  backtest.lua    replay PSH matches, report, write data/PvPScore/DevSeed.lua
  scenarios.lua   sample outputs of the model
tests/PvPScore/run.lua  offline tests on the mock client
```

## Saved data (PvPScoreDB, schema 2)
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
