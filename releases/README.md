# Releases

One folder per released version, created by `release.bat PvPScore`:

```
releases/PvPScore/<version>/
  PvPScore-<version>.zip   <- upload to CurseForge / Wago (top-level folder: PvPScore/)
  CHANGELOG.md             <- paste into the CurseForge "changelog" field
  manifest.txt             <- version, build id, git commit, file list
```

Release folders are committed so every shipped build can be re-uploaded. Never edit or overwrite one:
bump `## Version:` in the .toc and release again.
