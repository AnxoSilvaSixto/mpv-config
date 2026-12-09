-- nier/lib/theme.lua - colour palettes. 'day' is the warm-beige look with dark taupe ink; 'night' is the inverse.
local T = {}

local palettes = {
    day = {
        paper = 'dcd8c0',   -- panel surface
        paper2 = 'd1cdb7',  -- recessed / alternate surface
        paper3 = 'bab5a1',  -- mid tone (hard shadows, disabled fills)
        ink = '454138',     -- text, rules, selection bars
        ink2 = '5c5849',    -- softer ink
        mute = '857f6e',    -- secondary text
        veil = '211f1a',    -- scrim behind menus (dark warm brown; the UI panels sit on top of it)
        accent = 'c4563f',  -- alerts, close hover
        ok = '4f8446',      -- positive state
        warn = 'b8923a',    -- search match, cache
    },
    night = {
        paper = '3d3a31',
        paper2 = '35322a',
        paper3 = '2a2822',
        ink = 'dcd8c0',
        ink2 = 'c9c5ae',
        mute = '9b957f',
        veil = '0b0a08',
        accent = 'e0735a',
        ok = '7fae6f',
        warn = 'd1a94a',
    },
}

-- name: 'day' | 'night'; overrides: {key = 'rrggbb'}
function T.palette(name, overrides)
    local base = palettes[name] or palettes.day
    local p = {}
    for k, v in pairs(base) do p[k] = v end
    for k, v in pairs(overrides or {}) do
        if p[k] and type(v) == 'string' and v:match('^%x%x%x%x%x%x$') then p[k] = v:lower() end
    end
    return p
end

T.names = {'day', 'night'}
T.keys = {'paper', 'paper2', 'paper3', 'ink', 'ink2', 'mute', 'veil', 'accent', 'ok', 'warn'}

return T
