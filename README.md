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

Close mpv and run `updater.bat`. The updater stages the v3 build, hdr-toys, thumbfast and anime-build changes. It reapplies local transforms and runs startup and playlist checks before replacing any managed files. A checked-out file with unreviewed Git changes or a local edit to a previously installed update can stop promotion. Review the named file and preserve any edits before retrying.

Changes are backed up under `portable_config/cache/update-rollback/<id>/`. Each snapshot contains the previous managed set, its updater metadata when present and `manifest.json` with before and after hashes. The updater verifies startup again and saves version state last. It restores completed replacements on failure. The update log records the snapshot location. Snapshots can include large binaries. Retain the last working set when archiving older backups.

If recovery is interrupted, close mpv and review the log and manifest before retrying. In a separate copy, restore the changed paths from the matching snapshot, including `tools/update-state.json` under `portable_config`. Files absent from the before map were new in the update. Move those aside only if they still match the after hashes. Check all restored hashes and rerun the tests. Keep personal settings and watch history separate from recovery.

Optional logon task:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File C:\mpv\portable_config\tools\Register-MpvAutoupdate.ps1
```

Re-running updates the task in place. If Windows denies the update because the existing task needs elevation, run the same command from an elevated PowerShell.

## Check

Run from the root of a portable test copy with both v3 executables present. The synthetic checks disable refresh switching, private UI state and resume saves. Recovery checks use temporary copies and simulated launch failures.

```powershell
powershell -NoProfile -File .\portable_config\tools\Audit-MpvEnvironment.ps1 -RequireRuntime -FailOnLfsPointer
powershell -NoProfile -File .\portable_config\tools\Test-MpvPlayback.ps1
powershell -NoProfile -File .\portable_config\tools\Test-MpvRecovery.ps1
```

## Playback controls

- `Alt+H` compares the HDR shader chain with native tone mapping on PQ or HLG material. `Alt+C` compares clean scaling while keeping HDR conversion. Repeat the shortcut to restore the saved settings. Switching files clears the comparison.
- `Alt+Q` changes scaling. Under **Diagnostics > Quality**, adjust debanding strength or grain separately, or recall the original preset. `Alt+D` toggles debanding. `Alt+N` and `Alt+Shift+N` enable and disable denoising.
- Right-click or press `MENU` and open **Diagnostics > Live playback details** for the selected shaders, reported GPU passes, timing and drop counters.
- **Diagnostics > Timing** exposes the experimental rate matrix and the video sync switch. The trial starts off. Automatic matching remains enabled in `script-opts/changerefresh.conf`. Use `--script-opts-append=changerefresh-auto=no` for a fixed-rate trial. `F10` matches the video and `Ctrl+F10` requests restoration after automatic matching.
- Trial integer requests are 120 Hz for 23.976, 29.97, 30, 59.94, 60 and 120 fps, 144 Hz for 24 fps, 75 Hz for 25 fps and 100 Hz for 50 fps. Check the measured rate on your monitor. If an abnormal exit leaves a different rate, select 165 Hz in Windows **Settings > System > Display > Advanced display**.

## Sources

[mpv](https://mpv.io) / [manual](https://mpv.io/manual/master/) — [thumbfast](https://github.com/po5/thumbfast) — [hdr-toys](https://github.com/natural-harmonia-gropius/hdr-toys) — [ArtCNN](https://github.com/Artoriuz/ArtCNN)
