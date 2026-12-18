# Sharing and trust

## Protocol (Comm.lua, prefix `BattleScore1`, protocol 1)
Four auto sync boxes in the options: **party**, **friends**, **guild**, **battleground**. Every message carries its box
(`ch`). The receiver drops it unless (1) its own box is ticked and (2) the sender really is in that group: in the
party/raid, on the friends list, in the guild, or in the same battleground (instance chat, or in our last match). For
broadcast channels the box must match the channel (GUILD = guild, PARTY/RAID = party, INSTANCE_CHAT = bg). Replies go back
under the same box, so a box only ever syncs when both sides ticked it.

| Message | Sent | Content |
|---|---|---|
| `have` | GUILD, PARTY/RAID, WHISPER to up to 25 online friends: 10 s after login and after leaving a BG. INSTANCE_CHAT right after a match ends. Also "Sync now" | box, ids of the newest 40 matches |
| `want` | WHISPER back | box, up to 10 ids we have neither stored nor folded |
| `match` | WHISPER | box, t, map, name, dur, winner, players (scoreboard only; receivers compute every rating) |
Payload: LibSerialize, then LibDeflate, then addon-channel encoding. Nothing is sent in combat.
Only matches from the **last 30 days** are offered, sent or taken (older ones are ignored, no strike).
A shared version refused for good (conflict lost, implausible, sender not in it) is remembered in `refused` (pruned
after 40 days): never asked for again and never struck twice, so an honest friend who keeps their own version and
announces it again is not blocked.

## Calm-time job queue (no lag, nothing in combat)
Every sync step runs as a job on one queue (Comm.Job): encoding and sending, decoding and storing a received
message, announcing, and the recompute after received matches.
- Nothing runs in combat (`InCombatLockdown`, `UnitAffectingCombat("player")`), within **10 s after combat** ends, or in
  a dungeon, raid or scenario (battlegrounds and arenas are fine).
- Encoding (the compression) happens inside the send job, so a reply of 10 matches is 10 spaced jobs, not one spike.
- At most **one job every 0.15 s**, so a burst of 40 messages spreads over ~6 s instead of one frame.
- Received matches trigger one batched recompute 5 s after the last one (then waits for calm like the rest).
- Queue capped at 200 jobs; a job taking > 8 ms is logged with its duration.
- Incoming messages during combat are only size and rate checked and parked (≤ 64, ≤ 512 KB) until calm.
- Bandwidth: AceComm sends at BULK priority through ChatThrottleLib, behind all normal chat.

## Identity
- **Match id** = map : winner : hash(players) : ΣKB : Σdeaths : Σdamage : Σhealing. Every client that saw the same
  scoreboard computes the same id, so a match from five friends counts once (each is recorded as a confirmation).
- **Group key** = map : hash(players). Two different ids with the same group key ending within 5 minutes are **two
  versions of one game**: a conflict. Repeated games with the same players are always further apart than that.

## Flood protection (Comm.Receive, from WhatTheDamage's Share)
| Limit | Value |
|---|---|
| Encoded message size | 16 KB (a real match message is 2–6 KB) |
| Decompressed size | 64 KB (no zip bombs) |
| Per sender, per 10 min | 40 messages, 160 KB; past that blocked until /reload |
| All senders, per 10 min | 300 messages |
| Decode queue | 64 messages or 512 KB, decoded one per frame, paused in combat |
| Strings | player key ≤ 64, class ≤ 20, BG name ≤ 64, ≤ 8 objective categories |
| Lists | ≤ 40 ids per have, ≤ 10 per want, ≤ 80 players per match |

## Rules (Store.AddMatch)
1. Shape: types, team 0/1, numbers 0..1e9, ≤ 80 players, winner 0/1/nil. Malformed → strike.
2. **Hard limits** (a shared match failing these is refused, with a strike): duration 1 min to 4 h; 1–40 per team;
   KB and deaths ≤ 500 per player; objective counts 0..200.

   **Consistency** (KB ≤ 1.3 × enemy deaths + 10; team healing ≤ 2 × enemy damage + one typical player's output per
   player) is **only used to decide conflicts**, never to refuse. It holds when the board shows everyone who played,
   but in a long match (a 2-hour AV) players rotate and leavers take their deaths and damage off the board, so an honest
   board can fail it. All 26 complete real PSH boards pass it.

   **Scaled to the match, not fixed numbers** (the scoreboard has no levels, so this covers every level bracket and
   gear level): "typical" = the median player's damage + healing (one inflated line can't move it); the tick
   tolerance is 3% of a value or 2% of typical; the inflation check prices a KB / objective / death at the match's
   damage per killing blow.
3. **The sender must be in the scoreboard** (name part matches a player, "Name Surname" and "Name-Surname" alike).
   Otherwise the match is ignored: **no strike** and not refused (0.5.1). Faking only works with yourself on the
   scoreboard, so a match without its sender is far more likely a name quirk than an attack (before 0.4 a space-form
   sender name struck and blocked honest friends this way; schema 4 forgave those strikes).
4. ≤ 50 shared matches per sender per day.
5. Two versions of the same battleground (same map and players, ending within 5 minutes):
   - **Within tolerance = the same match.** DoTs and HoTs keep ticking after the end, so clients reading the
     scoreboard a few seconds apart see slightly different damage and healing. If the winner, players, killing blows,
     deaths and objectives are identical and damage and healing differ by at most 3% or 2% of a typical player's output,
     it's a confirmation: no conflict and no strike. The near-duplicate's id is remembered as an alias.
   - **Otherwise one version is removed**, in this order:
     1. a **foreign** (shared) version loses to a local one (our own scoreboard or the PSH import);
     2. an **inconsistent** version (fails the consistency checks above) loses to a consistent one;
     3. the version that **inflates more** loses: per player, how much higher its damage + healing + (match damage per KB) ×
        (killing blows + objectives − deaths) is than in the other version, summed. A winner flipped to the
        sender's own team counts as a huge gain. Shares aren't used here, because inflating one player shrinks
        everyone else's share, which would make the honest version look like a gain.
     4. a tie keeps the version we already had.
   - The removed version goes to `disputes` (audit, last 50) and its sender (and anyone who confirmed it) gets a strike.
6. **3 strikes = blocked**: their messages are ignored, and matches only they vouched for stop counting (kept, not deleted).
   Strikes count once per KIND of problem per sender (0.5.1): a batch failing the same check, or a bug repeating in a
   loop, is one strike, so blocking takes three different kinds of bad data.

## Threats and what covers them
| Threat | Covered by |
|---|---|
| Inflating a friend / own score with invented matches | must be in the match (3), plausibility (2), daily limit (4), conflicts with other witnesses (5) |
| Editing a real match (more healing, more KB) | different id → conflict with other witnesses; loses against our own record and, between shared versions, the one that inflates more is removed |
| SavedVariables edited by hand or by an AI agent, then shared | same as above: data has to agree with what other players' clients recorded; a lone source counts only until contradicted |
| Flooding | daily limit, ≤ 10 per want, BULK priority, only out of combat |
| Spoofed sender name | the game sets the sender of addon messages; it can't be forged |

## Known limits
- No signatures: a client can't prove a scoreboard is real. A group of colluding players who all send the same fake match
  would win the majority. Mitigation for later: weight matches by how many **independent** witnesses (different guilds)
  confirmed them, and count matches we saw ourselves above everything else.
- A sole witness's match counts until contradicted. Option: count single-source shared matches at half weight.
- Statistics read from other players come straight from the game and can't be faked by a sender (they're never shared).

## Shared Statistics (0.5.1)
Statistics (battlegrounds won/played, total and per BG) are the strongest signal and tiny to send, so each announce
also sends a `stats` message: up to 120 entries we read ourselves in the last month, newest first. Anyone's, not only
the sender's own: a fake entry can only last until someone reads that player in game.
- Our own read always wins and is never replaced by a shared one; a shared entry only replaces an older shared one,
  and never with fewer games.
- Shared entries are never counted as "read" (`Stats.Recent`), so the scanner and hover still read the player for
  real and replace them.
- Only first-hand reads are sent: shared entries are never passed on (no rumour chains).
- Sanity: wins <= games, each BG's games <= the total, counts below 100000, known BG keys only, no entry about the
  receiver, not older than a month. Bad entries are dropped without a strike.
- Shown as "Statistics shared by <name>" in the details.
