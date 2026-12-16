# WoW Forever addon workspace

    new-addon.bat MyAddon        create MyAddon\ from _template (+ tests, changelog, luacheck entry)
    test.bat MyAddon [deploy]    syntax + lint + offline sim, optionally deploy to the game
    deploy.bat MyAddon [link]    copy (or junction) into _forever_\Interface\AddOns
    release.bat MyAddon          build releases\MyAddon\<version>\ zip for CurseForge/Wago

Set `WOW_ADDONS` if the game is not at `E:\World of Warcraft\_forever_\Interface\AddOns`.
See CLAUDE.md for the Forever/Midnight API rules.
