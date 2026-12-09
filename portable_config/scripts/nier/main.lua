-- nier/main.lua - a vector-drawn, NieR-flavoured on-screen interface for mpv.
--
-- Everything is drawn as ASS vector shapes into one OSD overlay and driven by our own input sections, so there
-- is no icon font, no bitmap asset and no dependency on uosc. The script is inert until `enabled=yes` is set in
-- script-opts/nier.conf (see that file for every option).
local Opts = require('lib/opts')
local o = Opts.load()

if not o.enabled then
    mp.msg.verbose('nier: installed but disabled - set enabled=yes in script-opts/nier.conf to use it')
    return
end

-- From here on every callback registered with mpv runs under a guard (see lib/guard.lua): mpv would otherwise end the
-- whole script at the first Lua error, leaving no interface at all. `give_back` (defined at the end) is the orderly
-- retreat for when errors keep coming.
local Guard = require('lib/guard')
local give_back
Guard.install(function() give_back() end)

local U = require('lib/util')
local Theme = require('lib/theme')
local Font = require('lib/font')
local G = require('lib/gfx')
local A = require('lib/anim')
A.configure(o.animation)
local S = require('lib/state')
local I = require('lib/input')
local HUD = require('lib/hud')
local Ov = require('lib/overlays')
local Menu = require('lib/menu')
local Data = require('lib/menus_data')
local Toast = require('lib/toast')
local Thumbs = require('lib/thumbs')
local Fx = require('lib/fx')

local floor, max, min = math.floor, math.max, math.min

local P = Theme.palette(o.theme, Opts.parse_pairs(o.colors))
local control_names = Opts.parse_list(o.controls)

local ui = {
    act_until = 0,            -- the HUD is held up until this time (pointer movement, key presses...)
    show_total = false,       -- right-hand timeline label: remaining (false) or total (true)
    scrub = {active = false, t = 0},
    last_pause = nil,
    file_loaded_at = mp.get_time(),
    hud_on = false,           -- the bottom panel is (nearly) fully shown
    prev = {},                -- values toasts compare against
    px = -1, py = -1,         -- last pointer position that counted as movement
    live = false,             -- something on screen depends on playback time
}

-- Overlay --------------------------------------------------------------------------------------------------

local overlay = mp.create_osd_overlay('ass-events')
overlay.z = 100
local overlay_on = false
local last_data, last_w, last_h

local function present(data, w, h)
    if data == last_data and w == last_w and h == last_h then return end
    last_data, last_w, last_h = data, w, h
    overlay.res_x, overlay.res_y = w, h
    overlay.data = data
    overlay:update()
    overlay_on = true
end

local function clear_overlay()
    if overlay_on then
        overlay:remove()
        overlay_on = false
        last_data = nil
    end
end

-- Scheduler ------------------------------------------------------------------------------------------------------

local timer
local want_at          -- time of the next frame that has been asked for
local last_render = 0
local render

local cost = 0          -- smoothed wall time one render() takes (building the frame and handing it to mpv)
local wake_d           -- smallest delay any drawing code asked for during this frame (ctx.wake), then forgotten

-- Never ask for frames faster than the display (or fps_limit) allows, nor faster than one frame can be produced:
-- on a slow machine the interface then degrades to a lower frame rate instead of flooding the player.
local function frame_interval()
    local fps = o.fps_limit > 0 and o.fps_limit or S.display_fps
    return max(1 / U.clamp(fps, 20, 240), cost * 1.5)
end

local function arm(at)
    local delay = max(0, at - mp.get_time())
    if not timer then
        timer = mp.add_timeout(delay, function() want_at = nil; render() end)
    else
        timer:kill()
        timer.timeout = delay
        timer:resume()
    end
end

-- Ask for a frame `delay` seconds from now (never closer than one frame interval after the previous one).
local function request_render(delay)
    local at = max(mp.get_time() + (delay or 0), last_render + frame_interval())
    if want_at and want_at <= at then return end
    want_at = at
    arm(at)
end

local function poke(seconds)
    local t = mp.get_time() + (seconds or o.hud_timeout)
    if t > ui.act_until then ui.act_until = t end
end

-- Visibility ---------------------------------------------------------------------------------------------------

local function targets(now)
    local menu = Menu.is_open()
    local recent = now < ui.act_until
    local hover = I.hover ~= nil
    local pressing = I.press ~= nil or ui.scrub.active
    local wanted
    if S.idle then
        wanted = recent or hover or menu or o.hud_always
        local top = (o.top_bar ~= 'never') and (wanted or o.top_bar == 'always')
        return top and 1 or 0, 0
    end
    wanted = o.hud_always or menu or pressing or recent or hover
        or (o.hud_show_on_pause and S.pause) or S.audio_only
    local bottom = wanted and 1 or 0
    local top
    if o.top_bar == 'never' then top = 0
    elseif o.top_bar == 'always' then top = 1
    else top = bottom end
    return top, bottom
end

local function compute_scale()
    local base = S.fullscreen and o.scale_fullscreen or o.scale
    local fit = U.clamp(min(S.w / 1180, S.h / 640), 0.62, 1)
    local dpi = 1
    if o.dpi_aware then
        local d = mp.get_property_native('display-hidpi-scale')
        if type(d) == 'number' and d >= 1 and d <= 4 then dpi = d end
    end
    return base * fit * dpi
end

-- One frame ----------------------------------------------------------------------------------------------------------

local function slide_rate(key, target)
    return target > A.get(key, 0) and 16 or 9
end

local function build_frame()
    local now = mp.get_time()
    A.begin(now)
    last_render = now

    if S.w < 2 or S.h < 2 then
        clear_overlay()
        Thumbs.update(nil)
        I.set_hits({})
        return
    end

    local W, H = S.w, S.h
    local scale = compute_scale()
    local function px(v) return floor(v * scale + 0.5) end
    local fs_k = scale * o.font_scale / Font.em_per_fs('regular')
    local function fs(v) return v * fs_k end

    local t_top, t_bottom = targets(now)
    local c = G.new(W, H)
    wake_d = nil

    -- a theme change cross-fades the palette instead of switching it
    local Pnow = P
    if ui.theme_from then
        local p = o.flourish and A.prog(ui.theme_t0, 0.45) or 1
        if p >= 1 then
            ui.theme_from = nil
        else
            Pnow = {}
            for _, k in ipairs(Theme.keys) do Pnow[k] = U.mix(ui.theme_from[k], P[k], p) end
        end
    end

    ui.shown_P = Pnow
    local ctx = {
        c = c, now = now, W = W, H = H, scale = scale, px = px, fs = fs, line = max(1, floor(scale + 0.5)),
        P = Pnow, o = o, A = A,
        wake = function(d) if not wake_d or d < wake_d then wake_d = d end end,     -- "draw again in d seconds"
        t_bottom = t_bottom,
        press_id = I.press and I.press.hit and I.press.hit.id or nil,
        hover_id = I.hover and I.hover.id or nil,
        mx = S.mouse_in and S.mx or nil, my = S.my,
        idle = S.idle and o.idle_screen,
        vis_top = A.smooth('vis_top', t_top, slide_rate('vis_top', t_top), 0),
        vis_bottom = A.smooth('vis_bottom', t_bottom, slide_rate('vis_bottom', t_bottom), 0),
        scrub = ui.scrub,
        show_total = ui.show_total,
        toggle_total = function() ui.show_total = not ui.show_total end,
        control_names = control_names,
    }
    ctx.prog_vis = (o.progress_line and not S.idle and not Menu.is_open()) and (1 - min(1, ctx.vis_bottom * 1.6)) or 0

    local L = HUD.layout(ctx)
    Ov.idle(ctx)
    HUD.progress_line(ctx, L)
    HUD.top_bar(ctx, L)
    HUD.bottom_panel(ctx, L)
    Ov.pause_tag(ctx)
    Ov.pause_flash(ctx)
    Ov.buffering(ctx)
    Ov.timeline_tip(ctx)
    Ov.tooltip(ctx)
    if o.toasts then Toast.draw(ctx) end
    Menu.draw(ctx)

    present(c:finish(), W, H)
    I.set_hits(c.hits)
    cost = cost * 0.8 + (mp.get_time() - now) * 0.2
    ui.live = ctx.vis_bottom > 0.01 or ctx.prog_vis > 0.01 or ctx.vis_top > 0.01
    ui.hud_on = ctx.vis_bottom > 0.5

    -- hover changed because the layout moved under a still pointer: draw once more with the new state
    local hid = I.hover and I.hover.id or nil
    if hid ~= ctx.hover_id then A.keep_alive() end

    -- what happens next
    if A.busy then
        request_render(0)
    elseif A.ambient_busy then
        request_render(1 / 30)         -- slow decorative motion (standby scan, blinking lights) needs no more than this
    else
        local d
        if now < ui.act_until then d = ui.act_until - now + 0.02 end
        if ui.live and o.clock and ctx.vis_top > 0.01 then
            local minute = 60 - (os.time() % 60) + 0.05
            if not d or minute < d then d = minute end
        end
        local td = Toast.deadline()
        if td and (not d or td - now + 0.02 < d) then d = td - now + 0.02 end
        if wake_d and (not d or wake_d < d) then d = wake_d end
        if d then request_render(d) end
    end
end

-- A failing frame must neither leave a stale picture with dead hit regions on screen nor stop the frame loop: it is
-- logged and counted (lib/guard.lua), the overlay is cleared and another attempt follows shortly.
render = function()
    local ok, err = pcall(build_frame)
    if ok then return end
    Guard.fail('render', err)
    pcall(clear_overlay)
    pcall(I.set_hits, {})
    if not Guard.tripped() then request_render(0.5) end
end

-- State changes ---------------------------------------------------------------------------------------------------------

local upper = string.upper

-- notifications for changes that happen right after a file loaded (track auto-selection, ...) are noise
local function ready() return S.path ~= nil and mp.get_time() - ui.file_loaded_at > 1.5 end

local function on_notify(kind)
    local now = mp.get_time()
    if kind == 'mouse' then
        local moved = S.mx ~= ui.px or S.my ~= ui.py
        ui.px, ui.py = S.mx, S.my
        local changed = I.on_mouse_move()
        if S.mouse_in then
            if moved then poke() end
        else
            ui.act_until = min(ui.act_until, now + 0.35)
        end
        if moved or changed then request_render(0) end
    elseif kind == 'time' then
        if ui.live then request_render(0.1) end
    elseif kind == 'pause' then
        if ui.last_pause ~= nil and ui.last_pause ~= S.pause and S.path and not S.idle
            and now - ui.file_loaded_at > 0.6 then
            Ov.flash(S.pause and 'pause' or 'play', now)
            Fx.mark('pause', now, {paused = S.pause})
            poke()
        end
        ui.last_pause = S.pause
        request_render(0)
    elseif kind == 'seek' then
        if S.seeking and not ui.scrub.active and now - ui.file_loaded_at > 1.2 then poke(min(o.hud_timeout, 1.6)) end
        request_render(0.05)
    elseif kind == 'volume' then
        if ready() then
            if ui.hud_on or not o.toasts then poke(min(o.hud_timeout, 1.6)) else Toast.volume(S) end
        end
        request_render(0)
    elseif kind == 'speed' then
        if ready() and o.toasts and ui.prev.speed ~= nil and ui.prev.speed ~= S.speed then
            Toast.show('speed', 'Speed', {text = string.format('%.2f\195\151', S.speed), icon = 'speed'})
        end
        ui.prev.speed = S.speed
        if Menu.is_open() then Menu.refresh() end
        request_render(0)
    elseif kind == 'loop' then
        if ready() and o.toasts then
            local mode = S.loop_file and 'File' or (S.loop_pl and 'Playlist' or 'Off')
            if ui.prev.loop ~= nil and ui.prev.loop ~= mode then
                Toast.show('loop', 'Loop', {text = upper(mode), icon = 'loop'})
            end
            if ui.prev.shuffle ~= nil and ui.prev.shuffle ~= S.shuffle then
                Toast.show('shuffle', 'Shuffle', {text = S.shuffle and 'ON' or 'OFF', icon = 'shuffle'})
            end
        end
        ui.prev.loop = S.loop_file and 'File' or (S.loop_pl and 'Playlist' or 'Off')
        ui.prev.shuffle = S.shuffle
        request_render(0)
    elseif kind == 'window' then
        if ready() and o.toasts and ui.prev.ontop ~= nil and ui.prev.ontop ~= S.ontop then
            Toast.show('ontop', 'Always on top', {text = S.ontop and 'ON' or 'OFF', icon = 'pin'})
        end
        ui.prev.ontop = S.ontop
        request_render(0)
    elseif kind == 'tracks' then
        if ready() and o.toasts then
            local function changed(key, tr) return ui.prev[key] ~= nil and ui.prev[key] ~= (tr and tr.id or 0) end
            if changed('sub', S.sub) then
                Toast.show('sub', 'Subtitles', {text = S.sub and upper(Data.track_name(S.sub)) or 'OFF', icon = 'subtitles'})
            end
            if changed('audio', S.audio) then
                Toast.show('audio', 'Audio', {text = S.audio and upper(Data.track_name(S.audio)) or 'OFF', icon = 'audio'})
            end
        end
        ui.prev.sub = S.sub and S.sub.id or 0
        ui.prev.audio = S.audio and S.audio.id or 0
        if Menu.is_open() then Menu.refresh() end
        request_render(0)
    elseif kind == 'cache' then
        if ui.live then request_render(0.25) end
    else
        if (kind == 'chapters' or kind == 'playlist' or kind == 'path') and Menu.is_open() then
            Menu.refresh()
        end
        request_render(0)
    end
end

mp.register_event('file-loaded', function()
    ui.file_loaded_at = mp.get_time()
    ui.scrub.active = false
    request_render(0)
end)

-- uosc coexistence -----------------------------------------------------------------------------------------------------------

local UOSC_ELEMENTS = 'window_border,buffering_indicator,pause_indicator,top_bar,timeline,controls,volume,idle_indicator,audio_indicator'

local function takeover()
    if o.takeover_uosc then
        mp.commandv('script-message-to', 'uosc', 'disable-elements', 'nier', UOSC_ELEMENTS)
    end
end

mp.register_script_message('uosc-version', takeover)

-- Start ---------------------------------------------------------------------------------------------------------------------------

Data.init(o)
Thumbs.init(o, function() request_render(0) end)
Menu.init(Data, o, function() request_render(0) end)
HUD.open_menu = function(name) Menu.show(name) end

S.init(on_notify)
I.init({
    right_click = o.right_click,
    menu_key = o.menu_key,
    on_right_click = function() Menu.toggle('main') end,
    on_menu_key = function() Menu.toggle('main') end,
    request_render = function() request_render(0) end,
})

mp.register_script_message('menu', function(name) Menu.open(name or 'main') end)

mp.register_event('shutdown', function()
    I.release_all()
    clear_overlay()
end)

-- mpv's built-in text messages (show-text, screenshot notices...) get the same palette and font
local function style_osd()
    local function set(name, value) mp.set_property(name, tostring(value)) end   -- unknown names just fail quietly
    set('osd-font', 'NierUI Medium')
    set('osd-bold', 'no')
    set('osd-italic', 'no')
    set('osd-font-size', 30)
    set('osd-color', '#' .. P.ink)
    set('osd-back-color', '#' .. P.paper)
    set('osd-border-color', '#' .. P.paper)
    set('osd-border-size', 4)
    set('osd-shadow-offset', 0)
    set('osd-spacing', 0.8)
    set('osd-align-x', 'left')
    set('osd-align-y', 'top')
    set('osd-margin-x', 28)
    set('osd-margin-y', 80)
    if mp.get_property('osd-border-style') ~= nil then set('osd-border-style', 'opaque-box') end   -- newer mpv only
end
-- live changes from the Interface menu (nothing is written to disk)
local base_anim = o.animation > 0 and o.animation or 1
Data.on_setting = function(key, value)
    if key == 'animation' then
        o.animation = value == true and base_anim or (value == false and 0 or value)
        A.configure(o.animation)
    else
        o[key] = value
    end
    if key == 'theme' then
        ui.theme_from, ui.theme_t0 = ui.shown_P or P, mp.get_time()      -- fade from what is on screen right now
        P = Theme.palette(o.theme, Opts.parse_pairs(o.colors))
        if o.osd_style then style_osd() end
    end
    request_render(0)
end

if o.osd_style then style_osd() end

-- the stock on-screen controller would draw underneath us (uosc switches it off by itself)
local osc_before = mp.get_property('osc')
local function silence_osc()
    mp.set_property('osc', 'no')
    mp.commandv('script-message', 'osc-visibility', 'never', 'no-osd')
end
silence_osc()
mp.add_timeout(0.5, silence_osc)

-- Orderly retreat once the error guard has tripped: release the keyboard and mouse, remove the overlay and give
-- the screen back to uosc / the stock OSC. Every step is attempted on its own.
give_back = function()
    local function try(fn, ...)
        local ok, err = pcall(fn, ...)
        if not ok then mp.msg.warn('nier: clean-up step failed: ' .. tostring(err)) end
    end
    try(Menu.close)
    try(I.release_all)
    try(Thumbs.update, nil)
    try(clear_overlay)
    if o.takeover_uosc then
        try(mp.commandv, 'script-message-to', 'uosc', 'disable-elements', 'nier', '')   -- an empty list re-enables them
    end
    if osc_before == 'yes' then
        try(mp.set_property, 'osc', 'yes')
        try(mp.commandv, 'script-message', 'osc-visibility', 'auto', 'no-osd')
    end
end

takeover()
mp.add_timeout(0.6, takeover)
request_render(0)
