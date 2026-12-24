# mpv portable config

Portable mpv for Windows. Tuned for RTX 5080 / 1440p165 / Ryzen 7 5700X. Reference only, not universal.

## Layout

```
C:\mpv\
├── mpv.exe / mpv.com             # supplied by updater, never committed
├── portable_config/              # must keep this name, beside mpv.exe
│   ├── mpv.conf                  # main config, includes profiles/*.conf
│   ├── hdr-toys.conf             # auto-generated, never edit
│   ├── input.conf                # key bindings (Alt+h HDR, Alt+q quality)
│   ├── scripts/                  # nier UI + thumbfast + owned helpers
│   ├── script-opts/              # nier, thumbfast, refresh options
│   ├── shaders/                  # hdr-toys + upscalers (some Git LFS)
│   └── tools/                    # updater + audit
├── updater.bat                   # sole updater entry point
└── mpv-register.bat              # file associations (admin, re-run after move)
```

Binaries, `cache/`, logs, state, and `track-selector-overrides.json` are ignored. Never commit secrets.

The default interface is the NieR:Automata-style UI in `portable_config/scripts/nier`; it is enabled in `script-opts/nier.conf`. See `portable_config/scripts/nier/README.md` for options, menus and the rollback path.

## Update

Double-click `updater.bat`, or:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File C:\mpv\portable_config\tools\Update-MpvEnvironment.ps1
```

Updates mpv (x86_64-v3), hdr-toys, thumbfast, anime-build scripts. Never touches `mpv.conf`, `input.conf`, or `script-opts/`. Local patches are re-applied by the updater. Rollback: only `mpv.exe` is backed up, as `portable_config\cache\mpv.previous.exe` (close mpv and copy it over `mpv.exe`). Restore tracked files with `git checkout -- <path>` and leave `tools/update-state.json` alone (deleting an entry makes the next run overwrite your restore). Older `mpv.exe` builds are not in git: reinstall a release by hand.

Optional logon task:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File C:\mpv\portable_config\tools\Register-MpvAutoupdate.ps1
```

Re-running updates the task in place. If Windows denies the update because the existing task needs elevation, run the same command from an elevated PowerShell.

## Check

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File C:\mpv\portable_config\tools\Audit-MpvEnvironment.ps1
C:\mpv\mpv.com --version
```

`Alt+h` drops hdr-toys shaders for native tone-mapping comparison. Full clip/bench suite lives separately in `mpv-config-tests` (run `run-all.ps1` next to this repo).

## Sources

[mpv](https://mpv.io) / [manual](https://mpv.io/manual/master/) — [thumbfast](https://github.com/po5/thumbfast) — [hdr-toys](https://github.com/natural-harmonia-gropius/hdr-toys) — [ArtCNN](https://github.com/Artoriuz/ArtCNN)
