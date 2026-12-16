# Sharing and trust

## Protocol (Comm.lua, prefix `PvPScore1`, protocol 1)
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

## Calm-time job queue (no lag, nothing in combat)
Every sync step runs as a job on one queue (Comm.Job): encoding and sending, decoding and storing a received
message, announcing, and the recompute after received matches.
- Nothing runs in combat (`InCombatLockdown`, `UnitAffectingCombat("player")`) or within **10 s after combat** ends.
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
