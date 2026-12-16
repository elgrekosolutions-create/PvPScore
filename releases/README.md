# Releases

`next/` (gitignored) is rebuilt on every deploy: a zip of the current code plus the changelog's `## Unreleased`
section, ready to upload. Released versions get their own folder, created by `release.bat BattleScore bump`:

```
releases/BattleScore/<version>/
  BattleScore-<version>.zip   <- upload to CurseForge / Wago (top-level folder: BattleScore/)
  CHANGELOG.md             <- paste into the CurseForge "changelog" field
  manifest.txt             <- version, build id, git commit, file list
```

Release folders are committed so every shipped build can be re-uploaded. Never edit or overwrite one:
bump `## Version:` in the .toc and release again.
