-- nier/lib/state.lua - cached mpv properties the UI needs. Observers only store values and call `notify(kind)`.
local U = require('lib/util')

local S = {
    w = 0, h = 0, aspect = 16 / 9,
    mx = -1, my = -1, mouse_in = false, mouse_moved_at = 0,
    pos = 0, dur = 0, percent = 0,
    pause = false, idle = true, eof = false, seeking = false,
    fullscreen = false, maximized = false, ontop = false,
    vol = 100, vol_max = 130, mute = false, speed = 1,
    tracks = {}, chapters = {}, playlist = {}, pl_pos = 0, pl_count = 0,
    path = nil, filename = '', media_title = '', title = '', metadata = {},
    buffering = false, cache_ranges = {}, cache_end = nil,
    loop_file = false, loop_pl = false, ab_a = nil, ab_b = nil, shuffle = false,
    video = nil, audio = nil, sub = nil, sub2 = nil,
    has_video = false, audio_only = false, is_image = false,
    display_fps = 60, dpi = 1,
    seekable = false,
    n_video = 0, n_audio = 0, n_sub = 0,
    command_list = {},
    properties = {},
}

local notify = function() end

local function prop(name, kind, fn)
    mp.observe_property(name, kind, function(_, v)
        fn(v)
    end)
end

local function refresh_tracks()
    local v, a, s, s2 = nil, nil, nil, nil
    local n_video, n_audio, n_sub = 0, 0, 0
    for _, t in ipairs(S.tracks) do
        if t.type == 'video' then
            n_video = n_video + 1
            if t.selected then v = t end
        elseif t.type == 'audio' then
            n_audio = n_audio + 1
            if t.selected then a = t end
        elseif t.type == 'sub' then
            n_sub = n_sub + 1
            if t.selected then
                if t['main-selection'] == 1 then s2 = t else s = s or t end   -- 0 = primary slot, 1 = secondary
            end
        end
    end
    S.video, S.audio, S.sub, S.sub2 = v, a, s, s2
    S.n_video, S.n_audio, S.n_sub = n_video, n_audio, n_sub
    local has_real_video = false
    for _, t in ipairs(S.tracks) do
        if t.type == 'video' then
            if not t.albumart then has_real_video = true end
        end
    end
    S.has_video = has_real_video
    S.audio_only = (not has_real_video) and (n_audio > 0) and S.path ~= nil
    S.is_image = false
    if v and v.image and not v.albumart and (S.dur or 0) <= 0.1 then S.is_image = true end
end

local function refresh_title()
    local title = S.media_title
    if (title == nil or title == '') and S.path then title = U.basename(S.path) end
    S.title = title or ''
end

function S.init(on_notify)
    notify = on_notify or notify
    local props = mp.get_property_native('property-list') or {}
    local have = {}
    for _, p in ipairs(props) do have[p] = true end
    S.properties = have
    for _, c in ipairs(mp.get_property_native('command-list') or {}) do S.command_list[c.name] = true end

    prop('osd-dimensions', 'native', function(v)
        if type(v) == 'table' then
            S.w, S.h, S.aspect = v.w or 0, v.h or 0, v.aspect or (16 / 9)
            S.ml, S.mt, S.mr, S.mb = v.ml or 0, v.mt or 0, v.mr or 0, v.mb or 0
        end
        notify('size')
    end)
    prop('display-fps', 'native', function(v)
        S.display_fps = (type(v) == 'number' and v == v and v >= 20 and v <= 1000) and v or 60
    end)
    prop('display-hidpi-scale', 'native', function(v)
        S.dpi = (type(v) == 'number' and v >= 1 and v <= 4) and v or 1
        notify('size')
    end)
    prop('mouse-pos', 'native', function(v)
        if type(v) == 'table' then
            local moved = v.x ~= S.mx or v.y ~= S.my
            S.mx, S.my, S.mouse_in = v.x or -1, v.y or -1, v.hover == true
            if moved then S.mouse_moved_at = mp.get_time() end
        end
        notify('mouse')
    end)
    prop('time-pos', 'number', function(v) S.pos = v or 0; notify('time') end)
    prop('duration', 'number', function(v) S.dur = v or 0; notify('duration') end)
    prop('percent-pos', 'number', function(v) S.percent = v or 0 end)
    prop('pause', 'bool', function(v) S.pause = v == true; notify('pause') end)
    prop('idle-active', 'bool', function(v) S.idle = v == true; notify('idle') end)
    prop('eof-reached', 'bool', function(v) S.eof = v == true; notify('eof') end)
    prop('seeking', 'bool', function(v) S.seeking = v == true; notify('seek') end)
    prop('seekable', 'bool', function(v) S.seekable = v == true end)
    prop('fullscreen', 'bool', function(v) S.fullscreen = v == true; notify('size') end)
    prop('window-maximized', 'bool', function(v) S.maximized = v == true; notify('window') end)
    prop('ontop', 'bool', function(v) S.ontop = v == true; notify('window') end)
    prop('volume', 'number', function(v) S.vol = v or 0; notify('volume') end)
    prop('volume-max', 'number', function(v) S.vol_max = v or 100 end)
    prop('sub-visibility', 'bool', function(v) S.sub_hidden = v == false; notify('tracks') end)
    prop('mute', 'bool', function(v) S.mute = v == true; notify('volume') end)
    prop('speed', 'number', function(v) S.speed = v or 1; notify('speed') end)
    -- Leave authored positions alone. Track text cues and reserve a band for bitmap tracks.
    for _,prefix in ipairs({'','secondary-'}) do
        local slot=prefix
        prop(slot..'sub-visibility','bool',function(v) S[slot..'visible']=v; notify('size') end)
        prop(slot..'sub-text','string',function(v)
            local on=v~=nil and v~=''
            if S[slot..'cue']~=on then S[slot..'cue']=on; notify('size') end
        end)
    end
    prop('track-list', 'native', function(v)
        S.tracks = type(v) == 'table' and v or {}
        refresh_tracks(); notify('tracks')
    end)
    prop('chapter-list', 'native', function(v)
        S.chapters = type(v) == 'table' and v or {}
        notify('chapters')
    end)
    prop('playlist', 'native', function(v)
        S.playlist = type(v) == 'table' and v or {}
        notify('playlist')
    end)
    prop('playlist-pos', 'number', function(v) S.pl_pos = v or -1; notify('playlist') end)
    prop('playlist-count', 'number', function(v) S.pl_count = v or 0; notify('playlist') end)
    prop('path', 'string', function(v) S.path = v; refresh_title(); refresh_tracks(); notify('path') end)
    prop('filename', 'string', function(v) S.filename = v or ''; refresh_title() end)
    prop('media-title', 'string', function(v) S.media_title = v or ''; refresh_title(); notify('path') end)
    prop('metadata', 'native', function(v) S.metadata = type(v) == 'table' and v or {}; notify('path') end)
    prop('paused-for-cache', 'bool', function(v) S.buffering = v == true; notify('buffering') end)
    prop('demuxer-cache-state', 'native', function(v)
        local r = {}
        if type(v) == 'table' then
            for _, rg in ipairs(v['seekable-ranges'] or {}) do
                if rg.start and rg['end'] then r[#r + 1] = {rg.start, rg['end']} end
            end
            S.cache_end = v['cache-end']
        end
        S.cache_ranges = r
        notify('cache')
    end)
    prop('loop-file', 'native', function(v) S.loop_file = (v ~= false and v ~= 'no'); notify('loop') end)
    prop('loop-playlist', 'native', function(v) S.loop_pl = (v ~= false and v ~= 'no'); notify('loop') end)
    prop('ab-loop-a', 'number', function(v) S.ab_a = v; notify('loop') end)
    prop('ab-loop-b', 'number', function(v) S.ab_b = v; notify('loop') end)
    prop('shuffle', 'bool', function(v) S.shuffle = v == true; notify('loop') end)
end

function S.subtitle_space()
    local function needs(tr,slot)
        if not tr or S[slot..'visible']==false then return false end
        local codec=(tr.codec or ''):lower()
        return S[slot..'cue'] or codec:find('pgs') or codec:find('dvd') or codec:find('dvb')
    end
    return needs(S.sub,'') or needs(S.sub2,'secondary-')
end

function S.has_cmd(name) return S.command_list[name] == true end
function S.has_prop(name) return S.properties[name] == true end

return S
