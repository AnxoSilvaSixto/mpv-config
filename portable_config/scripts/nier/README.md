# nier for mpv

A NieR-inspired version of your existing Lua interface. Use this folder at `portable_config/scripts/nier`. Keep the NierUI fonts in `portable_config/fonts`, your `script-opts/nier.conf` with `enabled=yes`, and `scripts/thumbfast.lua` for timeline pictures.

## Using the interface

- Move the mouse to show the controls. Click the flower beside the title to open Chapters, Playlist or System, depending on the file. The title text remains a window drag area.
- Click or drag on the timeline to seek. Wheel over it to step through the video. Click the time at the right to switch between total and remaining time.
- In wider windows the language codes beside subtitles and audio identify the selected tracks. A number means the track has no recognized language tag. OFF means the track is disabled or subtitles are hidden.
- A thumbnail carries the chapter number, title and a progress mark. In a small window a compact text preview takes its place. The number underlined with a diamond in Chapters marks the current chapter, even when you browse a different one.
- Right-click or use the Menu key to open System. The command list comes from the `#!` comments in your input.conf. Arrow keys move the selection. Enter activates it. Esc goes back. Type to filter and use Ctrl+Backspace to clear.
- The System panel shows playback status and active tracks when space permits. The diamond in a list identifies the active option. The dark or light selection bar follows your pointer or keyboard.
- Interface changes last for this process unless **Remember interface choices** is on. Set `theme=night` in your existing nier.conf to start in Night. Set `animation=0` to skip transitions or `ambient_motion=no` to stop the dial marker and pause blink.
- With no media loaded, Up and Down switch between Open file and Interface. Enter opens the selection. These bindings disengage when playback begins. The narrow standby layout keeps the actions and omits the large flower.
- Setting `enabled=no` disables the interface and leaves mpv's stock controller available on restart. A pre-change backup of the previous nier folder can be restored from outside the scripts directory if preferred.

## Playback and local data

Under **Interface > Playback**, toggle subtitle clearance, Protect subtitles and live playback details independently.
**Subtitle clearance** lifts plain text subtitles above the controls while they are visible using mpv's [temporary vertical margin](https://mpv.io/manual/master/#options-sub-margin-y-offset). An existing nonzero offset takes priority. ASS, SSA, bitmap subtitles and manually repositioned text keep their placement.
**Protect subtitles** lifts the controls and episode cards during subtitle cues or for bitmap tracks, and reserves a matching lower band for media cards. It preserves the subtitle file's authored positions. When both are on, Protect subtitles takes precedence and plain text stays at its authored height.

**Remember interface choices** and **Continue Watching** start off. Enable them separately.
Menu opt-ins and saved appearance choices use `~~/nier-preferences.json`. Continue Watching stores up
to 20 local video paths, durations and positions in `~~/nier-continue.json`. It removes titles in their
final minute. The selected entry can request a temporary thumbnail from a separate local player.
Turn off **History previews** to avoid that read. **Clear list** and turning off Continue Watching
remove the list and preserve mpv resume files. Set `private_mode=yes` to bypass these two files for a
session without erasing them.

## Integration

```
script-message-to nier menu <main|subtitles|audio|video|chapters|playlist|editions|speed|audio-device|keybinds|browse|browse-subtitle|interface|diagnostics|continue>
script-message-to nier display-mode <width> <height> <rate>
```

The media bundle reads the numeric visibility value `user-data/nier-hud` to position Skip and Up Next, and `user-data/nier-reserve` to keep cards clear of protected subtitles. The display-mode message shows a toast. The existing guard handles script failures. No game assets or installed fonts are required beyond your existing portable fonts.

The drawing modules are `lib/signal.lua` for the seal, rules and rings, and `lib/bloom.lua` for the standby illustration. The two palettes live in `lib/theme.lua`. Subtitle clearance is in `lib/clearance.lua`; diagnostics, local preferences and Continue Watching are in `lib/diagnostics.lua` and `lib/library.lua`. The animation scheduler and event wiring are in `main.lua`. Keep the OFL license beside this file.
