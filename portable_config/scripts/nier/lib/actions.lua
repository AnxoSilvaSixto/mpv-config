-- nier/lib/actions.lua - everything the UI can make mpv do, in one place.
local S = require('lib/state')
local U = require('lib/util')

local A = {}

-- With keep-open the player sits paused on the last frame, and `cycle pause` achieves nothing there: mpv sees it is
-- still at the end and pauses again at once. So at the end "play" goes back to the start first and unpauses as soon
-- as the seek has happened (unpausing in the same breath would be undone as well).
local restarting, restart_id, watching = false, 0, false

local function watch_restart()
    if watching then return end
    watching = true
    mp.observe_property('eof-reached', 'bool', function(v)
        if restarting and v ~= true then
            restarting = false
            mp.set_property_native('pause', false)
        end
    end)
end

function A.toggle_pause()
    if S.eof then
        watch_restart()
        restart_id = restart_id + 1
        local id = restart_id
        restarting = true
        mp.add_timeout(2, function() if restart_id == id then restarting = false end end)   -- the seek never cleared the end: give up
        mp.commandv('seek', '0', 'absolute')
    else
        mp.commandv('cycle', 'pause')
    end
end

-- mode: 'absolute' | 'absolute+keyframes' | 'absolute+exact'
function A.seek_to(t, mode)
    if S.dur and S.dur > 0 then t = U.clamp(t, 0, S.dur) end
    mp.commandv('seek', string.format('%.3f', t), mode or 'absolute')
end

function A.seek_by(d) mp.commandv('seek', tostring(d), 'relative') end

local function chapter_index()
    local n = 0
    for i, ch in ipairs(S.chapters) do
        if ch.time <= (S.pos or 0) + 0.25 then n = i end
    end
    return n
end

function A.can_prev() return S.pl_count > 1 or #S.chapters > 1 end
function A.can_next() return S.pl_count > 1 or #S.chapters > 1 end

-- prev/next: playlist neighbours when there is a playlist, chapters otherwise
function A.prev()
    if S.pl_count > 1 then
        mp.commandv('playlist-prev', 'weak')
    elseif #S.chapters > 1 then
        mp.commandv('add', 'chapter', '-1')
    end
end

function A.next()
    if S.pl_count > 1 then
        mp.commandv('playlist-next', 'weak')
    elseif #S.chapters > 1 then
        mp.commandv('add', 'chapter', '1')
    end
end

function A.chapter_index() return chapter_index() end

function A.volume_by(d) mp.commandv('add', 'volume', tostring(d)) end
function A.volume_set(v) mp.commandv('set', 'volume', string.format('%.0f', U.clamp(v, 0, S.vol_max or 130))) end
function A.mute() mp.commandv('cycle', 'mute') end
function A.fullscreen() mp.commandv('cycle', 'fullscreen') end
function A.minimize() mp.set_property_native('window-minimized', true) end
function A.maximize() mp.commandv('cycle', 'window-maximized') end
function A.close() mp.commandv('quit') end
function A.ontop() mp.commandv('cycle', 'ontop') end

-- off -> file -> playlist (only with a playlist) -> off
function A.loop_cycle()
    if S.loop_file then
        mp.set_property_native('loop-file', false)
        if S.pl_count > 1 then mp.set_property_native('loop-playlist', 'inf') end
    elseif S.loop_pl then
        mp.set_property_native('loop-playlist', false)
    else
        mp.set_property_native('loop-file', 'inf')
    end
end

function A.shuffle() mp.commandv('playlist-shuffle') end

function A.speed_set(v) mp.commandv('set', 'speed', string.format('%.2f', U.clamp(v, 0.1, 8))) end
function A.speed_by(d) A.speed_set((S.speed or 1) + d) end

function A.screenshot() mp.commandv('screenshot') end

return A
