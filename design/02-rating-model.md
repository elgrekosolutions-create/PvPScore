# Rating model (BattleScore/Rating.lua, pure Lua)

```
final = (win rate + performance) / 2          both 1500 at neutral
```

## Win rate
Each game counts with its battleground's weight (a win in a 40v40 says more than in a 10v10):

| BG | weight |
|---|---|
| Alterac Valley | 2.0 |
| Arathi Basin, Darkspear Islands | 1.3 |
| Warsong Gulch | 1.0 |
| other / unknown | 1.0 |

Per-BG wins/games come from Statistics (also read from other players) and from shared matches. The **win rate % shown
is the plain wins / games**; the weights only change the rating and its colour.
```
w     = Σ weight·wins / Σ weight·games   (Statistics + shared BGs that ended after the Statistics were read)
x     = (w − 0.5) · min(1, Σ weight·games / 100)
rate  = 1500 ± 1300 · tanh((|x| / 0.1756) ^ 1.715)      flat near 50%, steep further out
```
| games | 25% | 40% | 45% | 50% | 55% | 60% | 66% | 75% | 100% |
|---|---|---|---|---|---|---|---|---|---|
| 10 | 1469 | 1490 | | 1500 | | 1510 | 1531 | 1563 | 1650 |
| 30 | 1235 | 1437 | | 1500 | | 1563 | 1650 | 1830 | 2336 |
| 100+ | 265 | 1028 | 1350 | 1500 | 1650 | 1972 | **2400** | 2735 | 2800 |

45–55% stays within ±150 of 1500 (was ±340); 66% over 100 games is still 2400.

If the win rate comes from the game's Statistics, the tooltip marks it with a blue `*` (verified).

## Match score
For each player, against their own BG:
```
D    = damage / own team damage × own team size                    1.0 = fair share of the team's damage
K    = (killing blows + 1) / (team killing blows + team size) × team size   smoothed share of the team's KBs
DK   = 0.55 · D + 0.45 · K        damage share and killing-blow share (damage alone can be padded); D alone if the team has no KBs
pool = max(enemy team damage, 0.5 × own team damage)              floor: an enemy that left can't blow H up
H    = healing / pool × own team size                              1.0 = healed back a fair share of what the enemy dealt
out  = DK + H                                                      hybrids get both; no healer anywhere = H is small for all
obj = Σ count × weight(category, BG)                      see the table below

score = ( 0.82 · log2(out)
        + 0.08 · log2((mean deaths + 1) / (deaths + 1))   [capped at +0.5: few deaths earn little]
        + 0.10 · log2((obj + 1) / (mean obj + 1))   [only if the BG has objectives] ) / Σweights
        + 0.05 if defender
each log2 term is clipped to ±2; the match score is clamped to ±1.5
```

### Stacked healers, empty boards, limits
- Healers share one pool (the enemy's damage), so three excellent healers each healing 30% all score high (≈2420 after
  10 such matches), and one healer doing all of it scores higher but capped (≈2570).
- **Balance**: match weight × (smaller team / larger team) at the end; a side with fewer than 3 players = not rated and no
  win counted (the enemy left, the board is empty). Blizzard's own Statistics still count it for the win rate.
- Largest move one match can cause on performance: ±110 for a new player, ±246 with 10 matches known (final moves half
  of that). One win moves the win rate rating by ~35.

BG size is accounted for by "× team size": healing 10% of the enemy's damage in a 40v40 is 4× a fair share; in a 10v10 it's 1×.

### Objective weights
| Category | Default | AB (529) | WSG (489) | Darkspear (2997) | AV (30) |
|---|---|---|---|---|---|
| assault | 1.0 | 1.0 | 1.0 | 1.0 | **0.4** |
| defend | 1.3 | **1.5** | 1.0 | **1.5** | **1.5** |
| capture | 1.0 | 1.0 | **2.0** | **0.3** | **0.4** |
| return | 0.7 | 0.7 | 0.8 | 0.7 | 0.7 |
| other | 0.5 | 0.5 | 0.5 | 0.5 | 0.3 |

### Defenders
Other players' positions can't be read, so the scoreboard is the evidence: a defender has at least 1 defend-type objective
(defends; in WSG also returns) and at least as many defends as assaults + captures. +0.05 to the match score, and the
tooltip shows **Defender** when 2+ of the last 10 matches were defending.

### Duration
```
weight = clamp(0.5 + 0.5 · (duration − 60 s) / 540 s, 0.5, 1)
```
2 min 0.56 · 4 min 0.67 · 6 min 0.78 · 8 min 0.89 · 10 min+ 1.00. Scoreboard totals can't be split by time, so "removing
the first minute" means the first minute adds no weight.

## Performance
```
newest 10 matches, weight_i = 0.9^age · matchWeight
avg  = Σ weight · score / Σ weight
conf = min(1, Σ matchWeight / 10)                 few or short matches = small moves
real  = 1500 + 1300 · tanh(avg / 1.2)
prior = 1500 + pull · (win rate − 1500)         virtual entry; pull = 0.4 with few games, rising to 0.8 at 100+ games
perf  = prior + (real − prior) · conf            the virtual entry fades out over the first 10 match weights
```
A match always moves performance toward what it shows, so a good match never drops anyone.
Example: 82% over 237 games (win rate 2649) estimates performance 2419, tier S (final 2534).
Estimates show only in the player browser and /bscore, in grey with a ~ (e.g. ~2419, ~S); the tooltip leaves them out. The tier letter only appears
once there is at least one real match.

## Tags (after 3+ rated matches)
- **Underdog**: performance ≥ win rate + 400 and win rate < 1500 (plays well, losing record).
- **Carried**: win rate ≥ performance + 400 and performance < 1500.

## Display
Tooltip, one line: `BattleScore: 2319 - 76% - S` (score in the ladder colour; win rate % in the colour of the win rate rating;
performance tier in the colour of the performance rating), plus **Underdog** / **Carried** when tagged.
Tiers: S ≥ 2300, A ≥ 2000, B ≥ 1750, C ≥ 1500, D ≥ 1250, E below. `/bscore` shows the full numbers.

## Colours
900 grey · 1200 white · **1500 yellow** · 1750 green · 2000 blue · 2200 purple · **2400 orange** · 2600 red, blended in between.
Split labels: "Win rate" light blue, "Performance" light green; the numbers use the ladder.

## Sample outputs
Full output in [scenarios-output.txt](scenarios-output.txt). Highlights (10v10, 15 minutes unless noted):

| Scenario | dmg % own team | heal % enemy dmg | score | after 1 BG | after 10 BGs |
|---|---|---|---|---|---|
| Top healer, both sides have healers | 2% | 32% | +1.21 | 1599 | 2493 |
| Second healer | 2% | 18% | +0.60 | 1560 | 2105 |
| Average damage dealer | 12% | 1% | +0.20 | 1522 | 1716 |
| Healer, enemy has no healer | 2% | 25% | +0.85 | 1580 | 2295 |
| Hybrid 40k dmg + 35k heal | 14% | 14% | +1.04 | 1591 | 2412 |
| Damage carry, 9 KB, 1 death | 22% | 0% | +1.19 | 1599 | 2487 |
| Weak player, 0 KB, 8 deaths | 3% | 0% | −1.61 | 1387 | 366 |
| Top healer in a 40v40 | 0% | 10% | +1.35 | 1605 | 2552 |

Backtest on the user's 27 PSH matches: their main 2249 (win rate 2079 from 26/34, performance 2420, 3 defender matches).
