-- shader-dedup.lua - keep resolution profiles independent across playlist items.
local msg = require 'mp.msg'

-- profile-restore=copy saves entire options. Restoring BT.2020 SDR can bring
-- back the previous scaler chain. Restoring MaxQuality after Res-Downscale
-- can leave its downscaler active. Collect the resolution profiles' values
-- directly from mpv so res.conf stays the only list to maintain.
local shaders, downscalers = {}, {}
for _, profile in ipairs(mp.get_property_native('profile-list', {})) do
    if profile.name:match('^Res%-') then
        for _, opt in ipairs(profile.options or {}) do
            if opt.key == 'glsl-shaders-append' or opt.key == 'glsl-shader' then
                shaders[opt.value] = true
            elseif opt.key == 'dscale' then
                downscalers[opt.value] = true
            end
        end
    end
end

-- Per-file options apply to the current file only. Remember them so a
-- profile restore cannot carry them into the next playlist item.
local per_file = {}
local function note_local_shaders()
    if not mp.get_property_bool('option-info/glsl-shaders/set-locally') then return end
    for _, path in ipairs(mp.get_property_native('glsl-shaders', {})) do
        if not shaders[path] then per_file[path] = true end
    end
end
note_local_shaders()

-- Preserve the user's startup options, including command-line additions.
local initial_dscale = mp.get_property('dscale')
if mp.get_property_bool('option-info/dscale/set-locally') then
    initial_dscale = mp.get_property('option-info/dscale/default-value')
end
if not mp.get_property_bool('option-info/glsl-shaders/set-locally') then
    for _, path in ipairs(mp.get_property_native('glsl-shaders', {})) do
        shaders[path] = nil
    end
end

-- Run after auto_profiles has restored the old profiles and before the
-- next video's dimensions are known. Respect explicit per-file options.
mp.add_hook('on_load', 50, function()
    note_local_shaders()
    local current = mp.get_property('dscale')
    if initial_dscale and current ~= initial_dscale and downscalers[current]
        and not mp.get_property_bool('option-info/dscale/set-locally') then
        mp.set_property('dscale', initial_dscale)
    end

    if mp.get_property_bool('option-info/glsl-shaders/set-locally') then return end
    local list = mp.get_property_native('glsl-shaders', {})
    local keep = {}
    for _, path in ipairs(list) do
        if not shaders[path] and not per_file[path] then keep[#keep + 1] = path end
    end
    if #keep ~= #list then
        mp.set_property_native('glsl-shaders', keep)
        msg.verbose(('removed %d stale resolution shader(s)'):format(#list - #keep))
    end
end)

local function dedup()
    local list = mp.get_property_native('glsl-shaders')
    if type(list) ~= 'table' or #list < 2 then return end

    local seen, out = {}, {}
    for _, path in ipairs(list) do
        local key = tostring(path):lower()
        if not seen[key] then
            seen[key] = true
            out[#out + 1] = path
        end
    end

    if #out ~= #list then
        mp.set_property_native('glsl-shaders', out)
        msg.verbose(('shader-dedup: %d -> %d'):format(#list, #out))
    end
end

-- playback-restart, not file-loaded: all conditional profiles are active here.
mp.register_event('playback-restart', dedup)
