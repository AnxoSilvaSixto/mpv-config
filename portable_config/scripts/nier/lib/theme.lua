-- nier/lib/theme.lua - colour palettes. 'day' is the warm-beige look with dark taupe ink; 'night' is the inverse.
local T = {}

-- Pale Signal. Low-chroma linen and carbon. Red marks position or a limit.
local palettes = {
    day = {
        paper = 'e4e0cd', paper2 = 'cbc7b5', paper3 = 'b7b2a1',
        ink = '383832', ink2 = '515149', mute = '676659', veil = '1c201f',
        accent = 'a5442c', ok = '526455', warn = '926136',
    },
    night = {
        paper = '2b2c29', paper2 = '454640', paper3 = '55564e',
        ink = 'e2deca', ink2 = 'cbc6b4', mute = 'b4af9f', veil = '101212',
        accent = 'ff9874', ok = 'a9c1ad', warn = 'edb88d',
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
