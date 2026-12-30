-- nier/lib/opts.lua - option defaults. The same keys (with comments) live in script-opts/nier.conf.
local options = require('mp.options')
local U = require('lib/util')

local O = {}

local defaults = {
    -- master switch: the script does nothing at all unless this is yes
    enabled = false,

    playback_details = true, avoid_subtitles = true,
    remember_choices = false, continue_watching = false,
    history_previews = true, private_mode = false,

    -- look
    theme = 'day',                    -- day | night
    colors = '',                      -- palette overrides, e.g. "paper=dcd8c0,ink=454138"
    dpi_aware = true,                 -- multiply the scale by the display's DPI scale when mpv reports one
    scale = 1.1,
    scale_fullscreen = 1.4,
    font_scale = 1,
    panel_opacity = 0.94,
    veil_opacity = 0.62,
    grid = true,
    grid_opacity = 0.07,
    vignette = 0.3,                   -- 0 = off
    scanlines = false,
    shadows = true,                   -- hard offset shadows under panels
    animation = 1,                    -- speed multiplier, 0 = no animation
    flourish = true,                  -- extra motion on top of fades and slides: ink wipes, brackets, ripples, rings
    ambient_motion = true,            -- slow decorative motion that keeps running (standby radar ring, blinking lights)
    boot_animation = true,            -- startup sequence of the standby screen and its closing transition
    fps_limit = 0,                    -- 0 = follow the display refresh rate

    -- HUD
    hud_timeout = 2.4,                -- seconds the HUD stays after the pointer stops moving
    hud_show_on_pause = false,        -- off: pausing to read a subtitle must not cover it with the panel
    pause_indicator = true,           -- small PAUSED tag in the corner while paused and the HUD is hidden
    hud_always = false,
    top_bar = 'auto',                 -- auto | always | never
    window_buttons = 'auto',          -- auto | always | never   (minimise / maximise / close)
    clock = true,
    progress_line = true,             -- thin line along the bottom edge while the HUD is hidden
    controls = 'menu,gap,subtitles,audio,speed,space,prev,play,next,space,volume,loop,fullscreen',
    timeline_ticks = true,
    timeline_chapters = true,
    timeline_cache = true,
    timeline_wheel_seek = 5,          -- seconds per wheel notch over the timeline, 0 = off
    volume_step = 5,
    subtitle_clearance = true,        -- raise plain text above the control strip while it is visible
    thumbnails = true,                -- thumbfast preview above the timeline

    -- notifications
    toasts = true,                    -- own notifications for volume, speed, tracks...
    osd_style = true,                 -- restyle mpv's built-in OSD text (show-text) to match
    idle_screen = true,

    -- menus
    right_click = 'menu',             -- menu | none
    menu_key = 'MENU',
    menu_type_to_search = true,
    menu_description = true,
    menu_extras = true,               -- append Playlist / Speed / Audio output / Key bindings to your input.conf menu
    menu_item_height = 40,
    menu_width = 460,

    -- file browser
    video_types = '3g2,3gp,asf,avi,avif,flv,m2ts,m4v,mkv,mov,mp4,mpeg,mpg,mts,ogm,ogv,rm,rmvb,ts,vob,webm,wmv,y4m',
    audio_types = 'aac,ac3,aiff,ape,au,cue,dsf,dts,flac,m4a,mid,midi,mka,mp3,mp4a,oga,ogg,opus,spx,tak,tta,wav,weba,wma,wv',
    image_types = 'apng,avif,bmp,gif,j2k,jp2,jfif,jpeg,jpg,jxl,mj2,png,svg,tga,tif,tiff,webp',
    subtitle_types = 'aqt,ass,gsub,idx,jss,lrc,mks,pgs,pjs,psb,rt,sbv,slt,smi,sub,sup,srt,ssa,ssf,ttxt,txt,usf,vt,vtt',
}

O.defaults = defaults

function O.load()
    local o = {}
    for k, v in pairs(defaults) do o[k] = v end
    options.read_options(o, 'nier')
    -- sanitise
    local function oneof(key, list)
        for _, v in ipairs(list) do if o[key] == v then return end end
        o[key] = defaults[key]
    end
    oneof('theme', {'day', 'night'})
    oneof('top_bar', {'auto', 'always', 'never'})
    oneof('window_buttons', {'auto', 'always', 'never'})
    oneof('right_click', {'menu', 'none'})
    o.scale = U.clamp(U.num(o.scale, 1.1), 0.5, 4)
    o.scale_fullscreen = U.clamp(U.num(o.scale_fullscreen, 1.4), 0.5, 4)
    o.font_scale = U.clamp(U.num(o.font_scale, 1), 0.5, 2)
    o.panel_opacity = U.clamp(U.num(o.panel_opacity, 0.94), 0.2, 1)
    o.veil_opacity = U.clamp(U.num(o.veil_opacity, 0.62), 0, 1)
    o.grid_opacity = U.clamp(U.num(o.grid_opacity, 0.07), 0, 0.5)
    o.vignette = U.clamp(U.num(o.vignette, 0.3), 0, 1)
    o.animation = U.clamp(U.num(o.animation, 1), 0, 4)
    o.fps_limit = U.clamp(U.num(o.fps_limit, 0), 0, 1000)
    o.hud_timeout = U.clamp(U.num(o.hud_timeout, 2.4), 0.3, 60)
    o.timeline_wheel_seek = U.clamp(U.num(o.timeline_wheel_seek, 5), 0, 600)
    o.volume_step = U.clamp(U.num(o.volume_step, 5), 1, 25)
    o.menu_item_height = U.clamp(U.num(o.menu_item_height, 40), 24, 80)
    o.menu_width = U.clamp(U.num(o.menu_width, 460), 280, 900)
    return o
end

-- "a=b,c=d" -> {a = 'b', c = 'd'}
function O.parse_pairs(str)
    local out = {}
    for _, part in ipairs(U.split(str or '', ',')) do
        local k, v = part:match('^%s*([%w_]+)%s*=%s*(%S+)%s*$')
        if k then out[k] = v end
    end
    return out
end

-- "a,b,c" -> {'a','b','c'} (trimmed, empty entries dropped)
function O.parse_list(str)
    local out = {}
    for _, part in ipairs(U.split(str or '', ',')) do
        part = U.trim(part)
        if part ~= '' then out[#out + 1] = part end
    end
    return out
end

return O
