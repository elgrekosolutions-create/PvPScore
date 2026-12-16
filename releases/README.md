# Releases

One folder per released version, created by `release.bat BattleScore`:

```
releases/BattleScore/<version>/
  BattleScore-<version>.zip   <- upload to CurseForge / Wago (top-level folder: BattleScore/)
  CHANGELOG.md             <- paste into the CurseForge "changelog" field
  manifest.txt             <- version, build id, git commit, file list
```

Release folders are committed so every shipped build can be re-uploaded. Never edit or overwrite one:
bump `## Version:` in the .toc and release again.
