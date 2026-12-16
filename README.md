# BattleScore (WoW Forever)

A GearScore-style PvP score for every player, from battleground win rate and scoreboard performance.
The addon is in [BattleScore/](BattleScore/); design and decisions are in [design/](design/00-overview.md);
release notes in [changelogs/BattleScore.md](changelogs/BattleScore.md).

## Workspace
This repo was created from the WoW Forever addon skeleton:

    test.bat BattleScore [deploy]   syntax + lint + offline tests (tests/BattleScore/run.lua), optionally deploy to the game
    deploy.bat BattleScore          copy into _forever_\Interface\AddOns (dev build: logging, dev seed)
    release.bat BattleScore         build releases\BattleScore\<version>\ zip for CurseForge/Wago

Tools (run from the repo root):

    tools\bin\lua5.1.exe tools\scenarios.lua      sample outputs of the rating model (design/scenarios-output.txt)
    tools\bin\lua5.1.exe tools\backtest.lua "<WTF>\SavedVariables\PvPStatsHistory.lua" data\BattleScore\DevSeed.lua
                                                  backtest on PvP Stats & History data + dev seed for deploys
    tools\bin\lua5.1.exe tools\log.lua [n] [cat]  the in-game log from the SavedVariables (after /reload)

Set `WOW_ADDONS` if the game is not at `E:\World of Warcraft\_forever_\Interface\AddOns`.
See CLAUDE.md for the Forever/Midnight API rules.
