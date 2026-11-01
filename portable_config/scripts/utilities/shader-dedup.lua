-- shader-dedup.lua - keep the shader chain stable across playlist files.
--
-- Why: Res-* and Colorspace-* both append to glsl-shaders with
-- profile-restore=copy. auto_profiles restores in apply order, and a later
-- profile's backup already contains the earlier profile's appends, so every
-- new file re-adds the resolution shaders (7 -> 9 -> 11 -> 13 ...).
--
-- profile-restore=copy snapshots whole option values, so it cannot express
-- "undo this append". Deduping once at playback-restart (after profiles have
-- applied, before the first frame) keeps the chain at its intended length.
-- Do not move this to file-loaded: profiles are still being applied there.
local msg = require 'mp.msg'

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
