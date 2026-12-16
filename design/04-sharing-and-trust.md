# Sharing and trust

## Protocol (Comm.lua, prefix `PvPScore1`, protocol 1)
| Message | Sent | Content |
|---|---|---|
| `have` | GUILD and PARTY/RAID, 10 s after login and after leaving a BG; `/pvps sync` | ids of the newest 40 matches |
| `want` | WHISPER back | up to 10 ids we have neither stored nor folded |
| `match` | WHISPER | t, map, name, dur, winner, players (scoreboard only; receivers compute every rating) |
Payload: LibSerialize → LibDeflate → addon-channel encoding. Never sent inside a battleground or in combat.
`/pvps share off` disables it entirely.

## Identity
- **Match id** = map : winner : hash(players) : ΣKB : Σdeaths : Σdamage : Σhealing. Every client that saw the same
  scoreboard computes the same id, so a match from five friends counts once (each is recorded as a confirmation).
- **Group key** = map : hash(players). Two different ids with the same group key ending within 5 minutes are **two
  versions of one game**: a conflict. Repeated games with the same players are always further apart than that.

## Rules (Store.AddMatch)
1. Shape: types, team 0/1, numbers 0..1e9, ≤ 80 players, winner 0/1/nil. Malformed → strike.
2. **Plausibility**: duration 1 min to 4 h; 1–40 per team; KB ≤ 300 per player; team KB ≤ enemy deaths + 10; team healing
   ≤ 3 × enemy damage + 100k per player; objective counts 0..100. Implausible → strike.
3. **The sender must be in the scoreboard** (name part matches a player). Otherwise → strike.
4. ≤ 50 shared matches per sender per day.
5. Conflicts:
   - Our own version (or the PSH import) always wins. A sender who contradicts it gets a strike.
   - If our own record arrives after a shared version, the shared one goes to `disputes` and its senders get a strike.
   - Between friends' versions, the one confirmed by more unblocked senders counts; a tie means **neither counts**
     (`disputed`) until someone breaks it.
6. **3 strikes = blocked**: their messages are ignored, and matches only they vouched for stop counting (kept, not deleted).

## Threats and what covers them
| Threat | Covered by |
|---|---|
| Inflating a friend / own score with invented matches | must be in the match (3), plausibility (2), daily limit (4), conflicts with other witnesses (5) |
| Editing a real match (more healing, more KB) | different id → conflict with other witnesses; loses against our own record and against the majority |
| SavedVariables edited by hand or by an AI agent, then shared | same as above: data has to agree with what other players' clients recorded; a lone source counts only until contradicted |
| Flooding | daily limit, ≤ 10 per want, BULK priority, only out of combat |
| Spoofed sender name | the game sets the sender of addon messages; it can't be forged |

## Known limits
- No signatures: a client can't prove a scoreboard is real. A group of colluding players who all send the same fake match
  would win the majority. Mitigation for later: weight matches by how many **independent** witnesses (different guilds)
  confirmed them, and count matches we saw ourselves above everything else.
- A sole witness's match counts until contradicted. Option: count single-source shared matches at half weight.
- Statistics read from other players come straight from the game and can't be faked by a sender (they're never shared).
