-- nier/lib/util.lua - small helpers (Lua 5.1 / 5.2 / LuaJIT compatible: no bit ops, no goto, no utf8 library)
local U = {}

local floor = math.floor

function U.clamp(v, lo, hi)
    if v < lo then return lo elseif v > hi then return hi end
    return v
end

function U.round(v) return floor(v + 0.5) end

-- Move an edge that lies exactly between two pixels, as the centre of an odd length does, onto the pixel above, or a
-- thin line there would be two pixels wide and pale. Other fractions belong to something in motion and stay.
function U.edge(v) return v % 1 == 0.5 and v - 0.5 or v end

function U.lerp(a, b, t) return a + (b - a) * t end
function U.is_nan(v) return v ~= v end
function U.num(v, fallback)
    if type(v) ~= 'number' or v ~= v then return fallback end
    return v
end

-- Mean of the three channels of a hex colour, 0..255.
function U.lum(hex)
    return (tonumber(hex:sub(1, 2), 16) + tonumber(hex:sub(3, 4), 16) + tonumber(hex:sub(5, 6), 16)) / 3
end

-- Linear mix of two 'rrggbb' colours, t = 0 -> a, t = 1 -> b.
local mix_cache = {}
function U.mix(a, b, t)
    if t <= 0 then return a elseif t >= 1 then return b end
    local q = floor(t * 32 + 0.5)
    local key = a .. b .. q
    local hit = mix_cache[key]
    if hit then return hit end
    t = q / 32
    local out = {}
    for i = 1, 5, 2 do
        local x = tonumber(a:sub(i, i + 1), 16)
        local y = tonumber(b:sub(i, i + 1), 16)
        out[#out + 1] = string.format('%02x', floor(x + (y - x) * t + 0.5))
    end
    hit = table.concat(out)
    mix_cache[key] = hit
    return hit
end

-- Easing curves, t in 0..1
U.ease = {
    linear = function(t) return t end,
    out_cubic = function(t) t = 1 - t; return 1 - t * t * t end,
    out_quint = function(t) t = 1 - t; return 1 - t * t * t * t * t end,
    in_out_cubic = function(t)
        if t < 0.5 then return 4 * t * t * t end
        t = -2 * t + 2
        return 1 - t * t * t / 2
    end,
    out_back = function(t)
        local c1 = 1.70158
        local c3 = c1 + 1
        t = t - 1
        return 1 + c3 * t * t * t + c1 * t * t
    end,
    in_cubic = function(t) return t * t * t end,
    out_quad = function(t) return 1 - (1 - t) * (1 - t) end,
    in_out_quad = function(t)
        if t < 0.5 then return 2 * t * t end
        t = -2 * t + 2
        return 1 - t * t / 2
    end,
    out_expo = function(t)
        if t >= 1 then return 1 end
        return 1 - 2 ^ (-10 * t)
    end,
}

-- Progress of the span [a, b] (b > a) at time t, clamped to 0..1. An infinite t (animations off) gives 1.
function U.seg(t, a, b)
    local p = (t - a) / (b - a)
    if p <= 0 then return 0 elseif p >= 1 then return 1 end
    return p
end

-- One-shot 0 -> 1 -> 0 pulse over p = 0..1 (0 outside).
function U.bump(p)
    if p <= 0 or p >= 1 then return 0 end
    return math.sin(math.pi * p)
end

-- Deterministic pseudo-random number in [0, 1) from any number (flicker patterns need the same answer every frame).
function U.hash(v)
    local s = math.sin(v * 12.9898 + 78.233) * 43758.5453
    return s - floor(s)
end

-- UTF-8 -----------------------------------------------------------------------------------------

-- for cp, pos, len in U.utf8(str) do ... end
function U.utf8(str)
    local i, n = 1, #str
    return function()
        if i > n then return nil end
        local c = str:byte(i)
        local cp, len
        if c < 0x80 then
            cp, len = c, 1
        elseif c >= 0xF0 and c < 0xF8 then
            cp = (c % 8) * 0x40000 + ((str:byte(i + 1) or 0) % 64) * 0x1000
                + ((str:byte(i + 2) or 0) % 64) * 0x40 + ((str:byte(i + 3) or 0) % 64)
            len = 4
        elseif c >= 0xE0 and c < 0xF0 then
            cp = (c % 16) * 0x1000 + ((str:byte(i + 1) or 0) % 64) * 0x40 + ((str:byte(i + 2) or 0) % 64)
            len = 3
        elseif c >= 0xC0 and c < 0xE0 then
            cp = (c % 32) * 0x40 + ((str:byte(i + 1) or 0) % 64)
            len = 2
        else
            cp, len = 0xFFFD, 1
        end
        local pos = i
        i = i + len
        return cp, pos, len
    end
end

function U.utf8_len(str)
    local n = 0
    for _ in U.utf8(str) do n = n + 1 end
    return n
end

-- Cut `str` after `count` characters.
function U.utf8_sub(str, count)
    if count <= 0 then return '' end
    local n = 0
    for _, pos, len in U.utf8(str) do
        n = n + 1
        if n == count then return str:sub(1, pos + len - 1) end
    end
    return str
end

-- Remove the last character.
function U.utf8_pop(str)
    local last = 0
    for _, pos in U.utf8(str) do last = pos end
    if last == 0 then return '' end
    return str:sub(1, last - 1)
end

-- Text / ASS -------------------------------------------------------------------------------------

-- Make text safe for an ASS event: no override blocks, no escapes, single line.
function U.ass_escape(str)
    if not str or str == '' then return '' end
    str = str:gsub('[\1-\8\11\12\14-\31\127]', '')     -- control characters (keep \t \n \r); NUL cannot occur in mpv strings
    str = str:gsub('\\', '\\\239\187\191')             -- backslash + ZWNBSP so libass does not see an escape
    str = str:gsub('{', '\\{'):gsub('}', '\\}')
    str = str:gsub('[\r\n]+', ' '):gsub('\t', ' ')
    return str
end

function U.trim(s) return (s:gsub('^%s+', ''):gsub('%s+$', '')) end
function U.starts(s, p) return s:sub(1, #p) == p end
function U.ends(s, p) return p == '' or s:sub(-#p) == p end
function U.lower(s) return s:lower() end

function U.split(str, sep, plain)
    local out, pos = {}, 1
    if str == nil or str == '' then return out end
    while true do
        local a, b = str:find(sep, pos, plain ~= false)
        if not a then out[#out + 1] = str:sub(pos); break end
        out[#out + 1] = str:sub(pos, a - 1)
        pos = b + 1
    end
    return out
end

-- "H:MM:SS" / "MM:SS" (tabular digits, so the width of the label stays stable).
function U.time(sec, force_hours)
    sec = U.num(sec, 0)
    local neg = sec < 0
    if neg then sec = -sec end
    sec = floor(sec)
    local h = floor(sec / 3600)
    local m = floor((sec % 3600) / 60)
    local s = sec % 60
    local out
    if h > 0 or force_hours then out = string.format('%d:%02d:%02d', h, m, s)
    else out = string.format('%02d:%02d', m, s) end
    return neg and ('-' .. out) or out
end

function U.human_size(bytes)
    bytes = U.num(bytes, 0)
    local units = {'B', 'KB', 'MB', 'GB', 'TB'}
    local i = 1
    while bytes >= 1024 and i < #units do bytes = bytes / 1024; i = i + 1 end
    if i == 1 then return string.format('%d %s', bytes, units[i]) end
    return string.format('%.1f %s', bytes, units[i])
end

-- Tables -----------------------------------------------------------------------------------------

function U.copy(t)
    local o = {}
    for k, v in pairs(t) do o[k] = v end
    return o
end

function U.index_of(list, value)
    for i = 1, #list do if list[i] == value then return i end end
    return nil
end

function U.set(list)
    local s = {}
    for i = 1, #list do s[list[i]] = true end
    return s
end

U.unpack = table.unpack or unpack

-- Path -------------------------------------------------------------------------------------------

function U.basename(path)
    path = path:gsub('[/\\]+$', '')
    return path:match('([^/\\]*)$') or path
end

function U.dirname(path)
    local d = path:match('^(.*)[/\\][^/\\]*$')
    return d
end

function U.ext(path)
    return (path:match('%.([^./\\]+)$') or ''):lower()
end

function U.strip_ext(name)
    return (name:gsub('%.[^./\\]+$', ''))
end

return U
