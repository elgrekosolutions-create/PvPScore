# Rating model (BattleScore/Rating.lua, pure Lua)

```
final = (win rate + performance) / 2          both 1500 at neutral
```

## Win rate
One player is 1/team size of their team, so they move the win rate by about skill / team size. A gap from 50% in a big
battleground therefore means **more** (60% in AV is very good), but every game is the same coin-flip noise, so a big
battleground gives **less evidence per game** (decision 38; replaces the per-BG weights of decision 16).

| BG | team size | scale s = size / 10 | evidence per game = 1 / s² |
|---|---|---|---|
| Warsong Gulch, other / unknown | 10 | 1.0 | 1 |
| Arathi Basin, Darkspear Islands | 15 | 1.5 | 0.44 |
| Alterac Valley | 40 | 4.0 | 0.0625 |

Per-BG wins/games come from Statistics (also read from other players) and from shared matches. The **win rate % shown
is the plain wins / games**; the model only changes the rating and its colour.
```
skill_b = (wins_b / games_b − 0.5) · s_b                 per BG, in WSG terms
N       = Σ games_b / s_b²                               evidence, in WSG games
skill   = Σ (games_b / s_b) · (win%_b − 0.5) / N         evidence-weighted average
x       = skill · k(N) / k(100),  k(N) = τ² / (τ² + 0.25 / N),  τ = 0.10    statistical pull toward 50%
rate    = 1500 ± 1300 · tanh((|x| / 0.1756) ^ 1.715)
```
WSG-only records (games = N):

| games | 25% | 40% | 45% | 50% | 55% | 60% | 66% | 75% | 100% |
|---|---|---|---|---|---|---|---|---|---|
| 10 | 1105 | 1415 | 1474 | 1500 | 1526 | 1585 | 1688 | 1895 | 2506 |
| 30 | 538 | 1247 | 1422 | 1500 | 1578 | 1753 | 2040 | 2462 | 2795 |
| 100 | 265 | 1028 | 1350 | 1500 | 1650 | 1972 | **2400** | 2735 | 2800 |

Mixed records:

| record | rating |
|---|---|
| AV 60/100 | 1972 (= WSG 60/100) |
| AV 55/100 | 1650 |
| AV 60/300 | 2653 |
| WSG 17/22, AV 4/13, DI 0/1 (58% plain) | 2200 |
| AV 15/47, AB 3/10, WSG 4/7, DI 1/2 (35% plain) | 1087 |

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
900 grey · 1150 white · 1350 green · **1500 yellow** · 1800 blue · 2100 purple · **2400 orange** · 2700 red, blended in between (decision 39).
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

Backtest on the user's 27 PSH matches: their main win rate 2474 from DI 11/16, AB 12/12, WSG 3/6 (was 2079 from 26/34, performance 2420, 3 defender matches).
