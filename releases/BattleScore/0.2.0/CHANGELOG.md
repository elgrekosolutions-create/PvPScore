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

