# nier

A standalone on-screen interface for mpv in the style of the NieR:Automata UI: flat beige paper panels, dark ink,
hard offset shadows, a faint grid, a ruler-style timeline, inverted selection bars, diamonds and letter-spaced
capitals. It draws everything itself (vector shapes through mpv's ASS overlay) and **does not depend on another
UI script**.

It is the **default interface**: `script-opts/nier.conf` ships `enabled=yes`.

## What you get

- Top bar (title, chapter, clock, window buttons), ruler timeline with chapter diamonds / cache hatch / hover
  preview (thumbfast pictures when available), control row (menu, tracks, speed, transport, volume blocks, loop,
  fullscreen).
- A modal menu engine: unfold animation, spring selection bar, submenus, type-to-search, mouse + keyboard.
  Built from the trailing `#!` comments of your `input.conf`, plus Playlist, Speed, Audio output, Key
  bindings and an Interface submenu (live Day/Night theme and effect toggles).
- Native pickers: subtitles (primary + secondary), audio, video, chapters, editions, playlist, audio devices, key
  bindings, and a file browser (Open file / Load subtitle; Windows drive list).
- Notification cards for volume, speed, tracks, loop and display mode changes; mpv's own on-screen text restyled to match; a standby
  screen when no file is loaded; a PAUSED tag; a thin progress line when the HUD is hidden.
- Motion: ink wipes and lock-on brackets on hover, a small movement per icon, press and click ripples, a HUD that builds
  up piece by piece, a pause / resume flash, menus that unfold and slide, cards that roll their numbers, a theme
  cross-fade, and a boot sequence on the standby screen (see "Motion").
- Day and night themes, optional scanlines, adjustable scale (window / fullscreen / DPI aware), animation speed.

## Turn it on / off

Before you do, the honest risks:

- It takes over `MBTN_RIGHT` (menu), the `MENU` key and hover-gated mouse buttons through its own input sections;
  `input.conf` also maps those two buttons to `nier menu` as a fallback, and the script sets `osc=no`.
- It is enabled by default. To go back to mpv's stock OSC, set `enabled=no` in `script-opts/nier.conf` and restart
  mpv; the script then does nothing at all.
- Tested on Linux (mpv 0.37) and on Windows (mpv 0.42.0-269, Vulkan / gpu-next); the six fixes found by the first
  Windows test were re-verified on Windows, and the default standalone setup was re-run on Windows (see
  "Verification").

It is already enabled. After editing `script-opts/nier.conf`, restart mpv.
Disable / roll back: set `enabled=no` (or delete this folder) and restart mpv. Nothing is written to disk by the
script; the Interface menu changes are live only.

Safety net: mpv ends a script at the first uncaught Lua error, which would leave you with no interface at all (the
stock OSC is switched off while nier is on). So every callback nier registers runs under a guard
(`lib/guard.lua`): a failure is logged as `[e] nier: error in ...` and that one frame or event is skipped. If five
failures pile up within ten seconds, nier switches itself off for the session: it releases the keyboard and mouse,
removes its overlay and hands the screen back to the stock OSC. If you ever see those lines, send the log.

## Using it

Mouse: hover shows the HUD; click buttons; wheel over the timeline seeks, over the volume changes volume; click the
right-hand time label to switch remaining / total; drag the top bar, or the video itself, to move the window
(mpv's `window-dragging`; not while a menu is open, and not when the press starts on a control); right click opens
the menu. Over the video itself your normal `input.conf` bindings still apply. The play button at the end of a file
(`keep-open`) starts it again from the beginning.

Menu keys: Up/Down (wraps), PgUp/PgDn, Home/End, Enter, Right (open submenu), Left / Backspace / Esc (back),
Del (remove, where it makes sense), Ctrl+Backspace (clear search), any printable key starts a search. While a menu
is open it captures the keyboard completely (exclusive section) so `f`, `space` etc. do not leak through.

Script messages:

```
script-message-to nier menu <main|subtitles|audio|video|chapters|playlist|editions|speed|audio-device|keybinds|browse|browse-subtitle|interface>
script-message-to nier display-mode <width> <height> <rate>
```

`script-message-to nier menu <id>` entries in the `#!` lines of your `input.conf` (`subtitles`, `audio`, `video`,
`chapters`, `playlist`, `audio-device`, `editions`, `browse`, `keybinds`) open the matching native menu when they
appear as menu items. `display-mode` shows a notification card for the new display resolution and refresh rate
(`change-refresh` sends it after switching modes).

## Motion

Everything that moves is time-based, so it takes the same time at 24, 60 and 165 Hz, and is drawn by the same single
overlay.

- Buttons: ink wipes in from the left under the pointer with lock-on corner brackets, the tooltip unfolds, and each icon
  does a small movement of its own (arrows hop, the fullscreen corners breathe, the close X turns a quarter turn, the
  menu bars stagger). Pressing sinks the plate into its shadow; a click sends a diamond ripple through it.
- HUD: the bars fade and slide in, the title types itself, the control row builds from left to right, the timeline
  thickens under the pointer and shows a tick magnifier, the playhead swells while dragged, and a click on the timeline
  sends out a diamond ping.
- Pause / resume: a plate with a morphing play / pause glyph, an expanding diamond ring and a flash line; the PAUSED tag
  springs in from the left edge and types its label.
- Menus: the screen darkens with a sweep, the panels unfold from a line and their rows fade in one after another, the
  selection bar slides between rows and inverts, the info panel cross-fades, a submenu eases the panel to its new
  size, the search field grows, and closing collapses the panel to a line. Picking an entry pulses the bar and rolls
  the value hint to its new text; a pick that closes the menu holds it for a beat first.
- Notification cards unfold, their numbers roll and their meter eases. A theme change cross-fades the whole palette.
- Standby screen: a short boot sequence (frame, emblem, typed labels, a light), then now and then a radar ring and a
  scan sweep. The sequence closes like a screen switching off when a file starts.

Options (all in `script-opts/nier.conf`; `flourish` and `ambient_motion` are also toggles in Menu > Interface):

- `animation`: speed. 0 turns all motion off, flourishes included: everything snaps to its end state.
- `flourish`: the wipes, brackets, ripples, letter reveals and flash rings. `no` keeps only the plain fades and slides.
- `ambient_motion`: the standby ring and sweep and the blinking lights. The ring and sweep ask for up to 30 frames a
  second while they travel, the blinks only when they flip; `no` leaves them still so the idle interface redraws
  nothing.
- `boot_animation`: the standby start-up sequence and its closing transition.

## Options

Every option is documented in `script-opts/nier.conf` (it lists them all with their defaults).

## Layout

```
scripts/nier/
  main.lua            entry: options gate, scheduler, render(), mpv event wiring
  lib/opts.lua        option defaults and parsing/clamping
  lib/theme.lua       day/night palettes
  lib/gfx.lua         ASS canvas: rects, frames, paths, clips, grid, scanlines, hatch, vignette, text
  lib/font.lua        text metrics (generated tables in lib/metrics.lua)
  lib/anim.lua        smoothing, springs, timing helpers, global speed switch
  lib/fx.lua          one-shot event marks (tap, pause) shared by the input and drawing code
  lib/icons.lua       vector icons (the font has no arrows or shapes) and their hover movements
  lib/state.lua       player state mirrored from mpv properties
  lib/guard.lua       error guard: a failing callback is logged and skipped, repeated failures switch the UI off cleanly
  lib/input.lua       mouse/keyboard sections, hit testing, hover
  lib/hud.lua         top bar, timeline, controls, progress line
  lib/overlays.lua    standby screen (boot sequence, radar ring), pause tag/flash, buffering, tooltips, timeline hover card
  lib/toast.lua       notification cards
  lib/menu.lua        modal menu engine
  lib/menus_data.lua  menu definitions (input.conf parser, track/chapter/playlist/... pickers, Interface)
  lib/browser.lua     file browser
  lib/thumbs.lua      thumbfast client
  lib/actions.lua     small command helpers
  NierUI-OFL.txt      licence of the fonts below (kept here, not in fonts/: libass tries to load every file in
                      fonts/ as a font and logs an error for a text file)
fonts/nierui-*.ttf    Noto Sans subsets renamed "NierUI" (SIL OFL 1.1, see scripts/nier/NierUI-OFL.txt)
script-opts/nier.conf options
```

## Design notes

- No game assets: the emblem on the standby screen and all icons are generic geometry drawn in code, and the
  interface never prints game or character names.
- Fonts live in `fonts/` (mpv's portable config font directory) so libass finds them without installing anything.
  They are Noto Sans subsets: Latin plus the punctuation the UI uses. Arrows and shapes are drawn as vectors.
- Input sections: mpv refuses to drag the window while any enabled section lacks `allow-vo-dragging`, because a
  section covers the whole window whether or not it binds a mouse button. Sections that stay on (right click, menu key)
  therefore carry it; only the hover-gated one over a control and the open menu drop it. (`define-section` /
  `enable-section` are marked "deprecated, except for mpv-internal uses" in mpv's manual; they work on 0.37 and
  0.42, but a future mpv could remove them.)
- The overlay is one `osd-overlay` of `ass-events`, resolution = window pixels, and is only re-sent when its text
  changes. Frames are counted in whole refreshes of the display from the moment they were due, so a late timer never
  adds up to a skipped refresh. `fps_limit` and slow machines lower the pace to every second, third, ... refresh.
  While nothing plays, mpv redraws on request only and lets a request that comes less than one refresh after the last
  one wait for another; the pace is then counted from one hand-over to the next.
- Motion asks for frames only while something moves; once an animation has settled the overlay is left alone. Frames
  drawn per second were counted against the first version: HUD standing still, pointer on a button or on the timeline,
  an idle menu and the standby screen after its sequence are the same as before. The additions are the PAUSED tag's
  blinking light (about 2 a second) and `ambient_motion` on the standby screen (up to 30 a second while the ring or
  sweep travels, about 60 % of the time in the sandbox). `ambient_motion=no` brings both back to zero.
- Subtitles can sit under the bottom panel while the HUD is up. That is why the HUD hides after a short delay and
  `hud_show_on_pause` is off by default (a small PAUSED tag shows instead).
- The file browser's "This PC" level (Windows) probes the drive letters A: to Z: one by one; an offline network
  drive can make that one view wait for Windows to give up on it.

## Verification

Done (Linux sandbox, mpv 0.37, Xvfb with software GL): every file compiles on Lua 5.1 and LuaJIT; luacheck shows no
undefined or accidental globals; the script loads and stays silent when disabled; headless `--idle=once` run, run
with a file and `--vo=null`, run with out-of-range option values (clamped; a value of the wrong *type* is reported
and ignored by mpv's own option parser, as for any script), and the enabled run all log no `[e]` /
`[fatal]` / Lua error; screenshots reviewed for HUD, menu and pickers, toasts, standby, pause tag, night theme, small
window, fullscreen, thumbnail card (against a mock of thumbfast's protocol), and the full HUD/menu set. The error guard was fault-injected on a scratch copy (a failing property observer, key handler and render:
each contained and logged; the repeated render fault tripped the breaker, nier shut down cleanly, the stock OSC came
back and mpv kept playing).

The motion was reviewed frame by frame in slow motion (`animation=0.25` plus timed screen grabs): the standby boot
sequence, HUD arrival and control-row cascade, hover wipes and icon movements, press and click ripples, timeline hover
and ping, pause / resume flash and tag, toasts, menu open / navigation / submenu / search / close, the theme
cross-fade, toggle feedback and a pick-and-close. The ten-scenario windowed run, the fault injection, the option
variants (`animation=4`, then `flourish`, `boot_animation` and `ambient_motion` off one at a time and all together) and
a headless A/B on a copy of the repo config (nier enabled: no new `[e]` / `[fatal]` / Lua error line against the
baseline) were repeated on this version and came out clean.

Windows test (real portable config, mpv 0.42.0-269-gafd386480, Vulkan / gpu-next, 2560x1440 at 165 Hz, 1280x720
window): boot animation, standby, HUD and top bar, timeline seek / drag, thumbfast preview, menus (button, `MENU`,
right click), pickers, external subtitle load, audio track and speed changes, and the theme toggle worked, with no
Lua error, `[fatal]` or crash in any run. The first Windows test found six problems: window dragging
blocked (two always-on input sections lacked `allow-vo-dragging`), no way up from a drive root in the file browser,
the key shown twice in the info panel of `input.conf` entries, the play button doing nothing at the end of a file, the
licence text in `fonts/` making libass log an error, and the subtitle picker looking like the media picker. All six
were reproduced in the sandbox where that is possible, fixed, and then re-verified on that Windows setup: dragging
moved the window from both the top bar and the video; `C:/` now goes up to the `This PC` drive list; the info panel
shows `KEY` once; the play button restarts playback after `eof-reached`; the fixed logs contain no memory-font
error (the old log had `Error opening memory font 'NierUI-OFL.txt'`); and the subtitle picker shows `LOAD SUBTITLE`
where the media picker shows `OPEN FILE`.

Default-setup pass (nier enabled, no other UI script installed): `Audit-MpvEnvironment.ps1` reports
`0 error(s), 0 warning(s)` in the installed tree and no errors in the worktree; headless startup and a windowed
HUD/menu run log no `[e]`, `[fatal]`, Lua or font errors. Setting `enabled=no` leaves the stock OSC in place, so
the interface can be turned off without another UI script installed.

Not done: newer mpv builds, display scaling above 100 %, and sustained 165 Hz behaviour. The motion was judged
from slow-motion stills in the sandbox; the Windows tester reported it running without problems but gave no opinion
on timing or feel at full speed. Please run the two repo checks from `AGENTS.md` once after enabling it and send the
log if anything prints.
