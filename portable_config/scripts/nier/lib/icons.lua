-- nier/lib/icons.lua - angular vector icons drawn with canvas primitives (no icon font needed).
-- Every icon: Icons.<name>(canvas, cx, cy, size, color, opacity, extra); `size` is the icon box in px.
local U = require('lib/util')

local Icons = {}

local floor, max, sin, cos, pi = math.floor, math.max, math.sin, math.cos, math.pi

local function stroke(s) return max(1, floor(s * 0.085 + 0.5)) end

-- Hover micro-motions. The caller (hud.lua) hands in ex.age = seconds since the pointer arrived and ex.k = the
-- smoothed hover amount 0..1; both are nil for a still icon. pulse() is a one-shot 0 -> 1 -> 0 swell that starts
-- `delay` seconds after the pointer arrived and lasts `dur`.
local function pulse(ex, delay, dur)
    local age = ex and ex.age
    if not age then return 0 end
    return U.bump(U.seg(age, delay, delay + dur))
end

-- 0 -> 1 growth with the same timing, for parts that draw themselves in.
local function grow(ex, delay, dur)
    local age = ex and ex.age
    if not age then return 1 end
    return U.ease.out_cubic(U.seg(age, delay, delay + dur))
end

local function lerp(a, b, k) return a + (b - a) * k end

function Icons.draw(c, name, cx, cy, s, col, op, extra)
    local f = Icons[name]
    if f then f(c, cx, cy, s, col, op or 1, extra) end
end

function Icons.play(c, cx, cy, s, col, op)
    local h, w = s * 0.36, s * 0.3
    c:poly({cx - w * 0.85, cy - h, cx + w * 1.25, cy, cx - w * 0.85, cy + h}, col, op)
end

function Icons.pause(c, cx, cy, s, col, op)
    local bw, bh, gap = s * 0.2, s * 0.62, s * 0.15
    c:rect(cx - gap / 2 - bw, cy - bh / 2, bw, bh, col, op)
    c:rect(cx + gap / 2, cy - bh / 2, bw, bh, col, op)
end

-- Play <-> pause morph. ex.p = 0 (play) .. 1 (pause). Two quadrilaterals: at 0 they tile the play triangle (the
-- right one has its tip doubled), at 1 they are the two pause bars, and in between every corner slides across.
function Icons.morph(c, cx, cy, s, col, op, ex)
    local p = ex and ex.p or 0
    if p <= 0.002 then return Icons.play(c, cx, cy, s, col, op) end
    if p >= 0.998 then return Icons.pause(c, cx, cy, s, col, op) end
    local h, w = s * 0.36, s * 0.3
    local x0, x1, xm = cx - w * 0.85, cx + w * 1.25, cx + s * 0.06      -- triangle base, tip, split line
    local f = (xm - x0) / (x1 - x0)
    local yt, yb = cy - h * (1 - f), cy + h * (1 - f)                      -- where the split meets the slanted sides
    local bw, bh, gap = s * 0.2, s * 0.62, s * 0.15
    local lx0, lx1, rx0, rx1 = cx - gap / 2 - bw, cx - gap / 2, cx + gap / 2, cx + gap / 2 + bw
    local top, bot = cy - bh / 2, cy + bh / 2
    c:poly({lerp(x0, lx0, p), lerp(cy - h, top, p), lerp(xm, lx1, p), lerp(yt, top, p),
        lerp(xm, lx1, p), lerp(yb, bot, p), lerp(x0, lx0, p), lerp(cy + h, bot, p)}, col, op)
    c:poly({lerp(xm, rx0, p), lerp(yt, top, p), lerp(x1, rx1, p), lerp(cy, top, p),
        lerp(x1, rx1, p), lerp(cy, bot, p), lerp(xm, rx0, p), lerp(yb, bot, p)}, col, op)
end

-- Skip buttons: the arrow head hops one step in its direction when the pointer arrives.
function Icons.prev(c, cx, cy, s, col, op, ex)
    local d = -pulse(ex, 0, 0.4) * s * 0.07
    c:rect(cx - s * 0.34, cy - s * 0.29, s * 0.11, s * 0.58, col, op)
    c:poly({cx + s * 0.32 + d, cy - s * 0.3, cx + s * 0.32 + d, cy + s * 0.3, cx - s * 0.14 + d, cy}, col, op)
end

function Icons.next(c, cx, cy, s, col, op, ex)
    local d = pulse(ex, 0, 0.4) * s * 0.07
    c:rect(cx + s * 0.23, cy - s * 0.29, s * 0.11, s * 0.58, col, op)
    c:poly({cx - s * 0.32 + d, cy - s * 0.3, cx - s * 0.32 + d, cy + s * 0.3, cx + s * 0.14 + d, cy}, col, op)
end

-- Seek buttons: the two arrow heads chase each other.
function Icons.seek_back(c, cx, cy, s, col, op, ex)
    local h = s * 0.27
    local d1, d2 = -pulse(ex, 0, 0.4) * s * 0.07, -pulse(ex, 0.07, 0.4) * s * 0.07
    c:poly({cx + s * 0.0 + d1, cy - h, cx + s * 0.0 + d1, cy + h, cx - s * 0.32 + d1, cy}, col, op)
    c:poly({cx + s * 0.32 + d2, cy - h, cx + s * 0.32 + d2, cy + h, cx + s * 0.0 + d2, cy}, col, op)
end

function Icons.seek_fwd(c, cx, cy, s, col, op, ex)
    local h = s * 0.27
    local d1, d2 = pulse(ex, 0.07, 0.4) * s * 0.07, pulse(ex, 0, 0.4) * s * 0.07
    c:poly({cx - s * 0.32 + d1, cy - h, cx - s * 0.32 + d1, cy + h, cx + s * 0.0 + d1, cy}, col, op)
    c:poly({cx + s * 0.0 + d2, cy - h, cx + s * 0.0 + d2, cy + h, cx + s * 0.32 + d2, cy}, col, op)
end

-- extra = {level = 0..3, muted = bool}
function Icons.volume(c, cx, cy, s, col, op, ex)
    ex = ex or {}
    local t = stroke(s)
    local x0 = cx - s * 0.44
    c:rect(x0, cy - s * 0.13, s * 0.15, s * 0.26, col, op)
    c:poly({x0 + s * 0.15, cy - s * 0.13, x0 + s * 0.4, cy - s * 0.33, x0 + s * 0.4, cy + s * 0.33, x0 + s * 0.15, cy + s * 0.13}, col, op)
    if ex.muted then
        c:line(cx + s * 0.06, cy - s * 0.2, cx + s * 0.44, cy + s * 0.2, t * 1.3, col, op)
        c:line(cx + s * 0.06, cy + s * 0.2, cx + s * 0.44, cy - s * 0.2, t * 1.3, col, op)
    else
        local level = ex.level or 3
        for i = 1, 3 do
            local bh = s * (0.14 + 0.15 * i) * (1 + 0.22 * pulse(ex, (i - 1) * 0.07, 0.38))
            c:rect(cx + s * 0.06 + (i - 1) * s * 0.15, cy - bh / 2, s * 0.085, bh, col, level >= i and op or op * 0.28)
        end
    end
end

function Icons.subtitles(c, cx, cy, s, col, op, ex)
    local t = stroke(s)
    local w, h = s * 0.86, s * 0.6
    c:frame(cx - w / 2, cy - h / 2, w, h, t, col, op)
    local lx = cx - w / 2 + s * 0.13
    -- the caption lines write themselves again, left to right, when the pointer arrives
    c:rect(lx, cy - h * 0.02, s * 0.24 * grow(ex, 0, 0.18), t, col, op)
    c:rect(lx + s * 0.31, cy - h * 0.02, s * 0.37 * grow(ex, 0.1, 0.22), t, col, op)
    c:rect(lx, cy + h * 0.2, s * 0.4 * grow(ex, 0.2, 0.22), t, col, op)
    c:rect(lx + s * 0.47, cy + h * 0.2, s * 0.21 * grow(ex, 0.32, 0.16), t, col, op)
end

function Icons.audio(c, cx, cy, s, col, op, ex)
    local hs = {0.26, 0.58, 0.88, 0.5, 0.3}
    local bw, gap = s * 0.1, s * 0.07
    local total = #hs * bw + (#hs - 1) * gap
    for i, k in ipairs(hs) do
        local h = s * k * 0.86 * (1 + 0.22 * pulse(ex, (i - 1) * 0.06, 0.4))
        c:rect(cx - total / 2 + (i - 1) * (bw + gap), cy - h / 2, bw, h, col, op)
    end
end

function Icons.video(c, cx, cy, s, col, op)
    local t = stroke(s)
    local w, h = s * 0.86, s * 0.6
    c:frame(cx - w / 2, cy - h / 2, w, h, t, col, op)
    c:poly({cx - s * 0.08, cy - s * 0.15, cx + s * 0.18, cy, cx - s * 0.08, cy + s * 0.15}, col, op)
end

function Icons.menu(c, cx, cy, s, col, op, ex)
    local t = max(2, stroke(s) + 1)
    local w = s * 0.72
    c:rect(cx - w / 2, cy - s * 0.24 - t / 2, w, t, col, op)
    c:rect(cx - w / 2, cy - t / 2, w * (0.62 + 0.38 * (ex and ex.k or 0)), t, col, op)   -- the short bar reaches out
    c:rect(cx - w / 2, cy + s * 0.24 - t / 2, w, t, col, op)
end

local function corner(c, x, y, sx, sy, arm, t, col, op)
    -- L shape with its corner at (x,y); arms extend towards -sx / -sy
    c:rect(sx > 0 and x - arm or x, sy > 0 and y - t or y, arm, t, col, op)
    c:rect(sx > 0 and x - t or x, sy > 0 and y - arm or y, t, arm, col, op)
end

function Icons.fullscreen(c, cx, cy, s, col, op, ex)
    local t = max(2, stroke(s) + 1)
    local a, arm = s * 0.4, s * 0.24
    local k = ex and ex.k or 0
    if ex and ex.exit then
        a = a - s * 0.045 * k           -- corners move towards each other
        for _, sx in ipairs({-1, 1}) do
            for _, sy in ipairs({-1, 1}) do
                corner(c, cx + sx * (a - arm), cy + sy * (a - arm), -sx, -sy, arm, t, col, op)
            end
        end
    else
        a = a + s * 0.045 * k           -- corners push outwards
        for _, sx in ipairs({-1, 1}) do
            for _, sy in ipairs({-1, 1}) do corner(c, cx + sx * a, cy + sy * a, sx, sy, arm, t, col, op) end
        end
    end
end

-- extra = {one = bool}
function Icons.loop(c, cx, cy, s, col, op, ex)
    local t = stroke(s)
    local w = s * 0.78
    local y1, y2 = cy - s * 0.17, cy + s * 0.17
    local ah = s * 0.13
    local d = pulse(ex, 0, 0.45) * s * 0.07      -- the two arrows slide past each other
    c:rect(cx - w / 2 + d, y1 - t / 2, w - s * 0.12, t, col, op)
    c:poly({cx + w / 2 - s * 0.2 + d, y1 - ah, cx + w / 2 + d, y1, cx + w / 2 - s * 0.2 + d, y1 + ah}, col, op)
    c:rect(cx - w / 2 + s * 0.12 - d, y2 - t / 2, w - s * 0.12, t, col, op)
    c:poly({cx - w / 2 + s * 0.2 - d, y2 - ah, cx - w / 2 - d, y2, cx - w / 2 + s * 0.2 - d, y2 + ah}, col, op)
    if ex and ex.one then c:rect(cx - t / 2, cy - s * 0.09, t, s * 0.18, col, op) end
end

function Icons.shuffle(c, cx, cy, s, col, op)
    local t = stroke(s)
    local w = s * 0.78
    local y1, y2 = cy - s * 0.2, cy + s * 0.2
    c:line(cx - w / 2, y1, cx - w * 0.08, y1, t, col, op)
    c:line(cx - w * 0.08, y1, cx + w * 0.16, y2, t, col, op)
    c:line(cx + w * 0.16, y2, cx + w / 2 - s * 0.14, y2, t, col, op)
    c:line(cx - w / 2, y2, cx - w * 0.08, y2, t, col, op)
    c:line(cx - w * 0.08, y2, cx + w * 0.16, y1, t, col, op)
    c:line(cx + w * 0.16, y1, cx + w / 2 - s * 0.14, y1, t, col, op)
    local ah = s * 0.12
    c:poly({cx + w / 2 - s * 0.2, y1 - ah, cx + w / 2, y1, cx + w / 2 - s * 0.2, y1 + ah}, col, op)
    c:poly({cx + w / 2 - s * 0.2, y2 - ah, cx + w / 2, y2, cx + w / 2 - s * 0.2, y2 + ah}, col, op)
end

function Icons.min(c, cx, cy, s, col, op)
    local t = max(2, stroke(s))
    c:rect(cx - s * 0.28, cy + s * 0.14, s * 0.56, t, col, op)
end

function Icons.max(c, cx, cy, s, col, op)
    local t = max(1, stroke(s))
    c:frame(cx - s * 0.27, cy - s * 0.27, s * 0.54, s * 0.54, t, col, op)
end

function Icons.restore(c, cx, cy, s, col, op)
    local t = max(1, stroke(s))
    local q = s * 0.42
    c:frame(cx - s * 0.3, cy - s * 0.12, q, q, t, col, op)
    c:rect(cx - s * 0.12, cy - s * 0.3, q, t, col, op)
    c:rect(cx - s * 0.12 + q - t, cy - s * 0.3, t, q - s * 0.18 + t, col, op)
end

function Icons.close(c, cx, cy, s, col, op, ex)
    local t = max(2, stroke(s) + 0.6)
    local a = s * 0.26
    -- a quarter turn when the pointer arrives; an X looks the same after 90 degrees, so it lands seamlessly
    local ang = ex and ex.age and (pi / 2) * U.ease.out_cubic(U.seg(ex.age, 0, 0.38)) or 0
    local ca, sa = cos(ang) * a, sin(ang) * a
    c:line(cx - ca + sa, cy - sa - ca, cx + ca - sa, cy + sa + ca, t, col, op)
    c:line(cx - ca - sa, cy - sa + ca, cx + ca + sa, cy + sa - ca, t, col, op)
end

-- extra = 'l' | 'r' | 'u' | 'd'
function Icons.chevron(c, cx, cy, s, col, op, dir)
    local t = max(2, stroke(s) + 0.4)
    local a = s * 0.2
    if dir == 'l' then
        c:line(cx + a * 0.6, cy - a * 1.4, cx - a * 0.7, cy, t, col, op); c:line(cx - a * 0.7, cy, cx + a * 0.6, cy + a * 1.4, t, col, op)
    elseif dir == 'u' then
        c:line(cx - a * 1.4, cy + a * 0.6, cx, cy - a * 0.7, t, col, op); c:line(cx, cy - a * 0.7, cx + a * 1.4, cy + a * 0.6, t, col, op)
    elseif dir == 'd' then
        c:line(cx - a * 1.4, cy - a * 0.6, cx, cy + a * 0.7, t, col, op); c:line(cx, cy + a * 0.7, cx + a * 1.4, cy - a * 0.6, t, col, op)
    else
        c:line(cx - a * 0.6, cy - a * 1.4, cx + a * 0.7, cy, t, col, op); c:line(cx + a * 0.7, cy, cx - a * 0.6, cy + a * 1.4, t, col, op)
    end
end

function Icons.chapters(c, cx, cy, s, col, op, ex)
    local t = stroke(s)
    for i = -1, 1 do
        local y = cy + i * s * 0.24
        local d = pulse(ex, (i + 1) * 0.07, 0.35) * s * 0.06
        c:rect(cx - s * 0.36, y - s * 0.04, s * 0.08, s * 0.08, col, op)
        c:rect(cx - s * 0.2 + d, y - t / 2, s * 0.56, t, col, op)
    end
end

function Icons.playlist(c, cx, cy, s, col, op, ex)
    local t = stroke(s)
    for i = -1, 1 do
        c:rect(cx - s * 0.38, cy + i * s * 0.24 - t / 2, i == 1 and s * 0.3 or s * 0.52, t, col, op)
    end
    local d = pulse(ex, 0, 0.4) * s * 0.06
    c:poly({cx + s * 0.12 + d, cy + s * 0.1, cx + s * 0.38 + d, cy + s * 0.24, cx + s * 0.12 + d, cy + s * 0.38}, col, op)
end

function Icons.file(c, cx, cy, s, col, op)
    local t = stroke(s)
    local w, h, f = s * 0.56, s * 0.76, s * 0.2
    local x, y = cx - w / 2, cy - h / 2
    c:rect(x, y, w - f, t, col, op); c:rect(x, y, t, h, col, op)
    c:rect(x, y + h - t, w, t, col, op); c:rect(x + w - t, y + f, t, h - f, col, op)
    c:line(x + w - f, y, x + w, y + f, t, col, op)
end

function Icons.folder(c, cx, cy, s, col, op)
    local t = stroke(s)
    local w, h = s * 0.8, s * 0.56
    local x, y = cx - w / 2, cy - h / 2 + s * 0.04
    c:rect(x, y - s * 0.1, w * 0.38, t, col, op)
    c:rect(x, y - s * 0.1, t, h + s * 0.1, col, op)
    c:rect(x, y + h - t, w, t, col, op)
    c:rect(x + w - t, y, t, h, col, op)
    c:rect(x + w * 0.38, y, w * 0.62, t, col, op)
    c:line(x + w * 0.38, y - s * 0.1, x + w * 0.38 + s * 0.1, y, t, col, op)
end

function Icons.check(c, cx, cy, s, col, op)
    local t = max(2, stroke(s) + 0.6)
    c:line(cx - s * 0.26, cy + s * 0.02, cx - s * 0.08, cy + s * 0.2, t, col, op)
    c:line(cx - s * 0.08, cy + s * 0.2, cx + s * 0.28, cy - s * 0.2, t, col, op)
end

function Icons.search(c, cx, cy, s, col, op)
    local t = stroke(s) + 0.5
    local r, n = s * 0.26, 16
    local outer, inner = {}, {}
    for i = 0, n - 1 do
        local a = 2 * pi * i / n
        outer[#outer + 1] = cx - s * 0.07 + cos(a) * r
        outer[#outer + 1] = cy - s * 0.07 + sin(a) * r
        local b = -2 * pi * i / n
        inner[#inner + 1] = cx - s * 0.07 + cos(b) * (r - t)
        inner[#inner + 1] = cy - s * 0.07 + sin(b) * (r - t)
    end
    c:poly(outer, col, op)
    c:poly(inner, col, op)
    c:line(cx + s * 0.12, cy + s * 0.12, cx + s * 0.38, cy + s * 0.38, t * 1.2, col, op)
end

function Icons.pin(c, cx, cy, s, col, op, ex)
    local t = stroke(s)
    c:poly({cx - s * 0.18, cy - s * 0.36, cx + s * 0.18, cy - s * 0.36, cx + s * 0.1, cy - s * 0.04, cx - s * 0.1, cy - s * 0.04}, col, op)
    c:rect(cx - s * 0.26, cy - s * 0.04, s * 0.52, t, col, op)
    c:rect(cx - t / 2, cy, t, s * 0.34, col, op)
end

function Icons.diamond(c, cx, cy, s, col, op)
    c:diamond(cx, cy, s / 2, col, op)
end

function Icons.info(c, cx, cy, s, col, op)
    local t = max(2, stroke(s))
    c:frame(cx - s * 0.36, cy - s * 0.36, s * 0.72, s * 0.72, stroke(s), col, op)
    c:rect(cx - t / 2, cy - s * 0.04, t, s * 0.26, col, op)
    c:rect(cx - t / 2, cy - s * 0.2, t, t, col, op)
end

-- gauge: half ring + needle + pivot
function Icons.speed(c, cx, cy, s, col, op, ex)
    local t = max(2, stroke(s) + 0.6)
    local r, py, n = s * 0.4, cy + s * 0.2, 14
    local pts = {}
    for i = 0, n do
        local a = pi + pi * i / n
        pts[#pts + 1] = cx + cos(a) * r
        pts[#pts + 1] = py + sin(a) * r
    end
    for i = n, 0, -1 do
        local a = pi + pi * i / n
        pts[#pts + 1] = cx + cos(a) * (r - t)
        pts[#pts + 1] = py + sin(a) * (r - t)
    end
    c:poly(pts, col, op)
    -- the needle swings one way, then the other, and settles (rotation about the pivot)
    local swing = 0
    if ex and ex.age then
        local p = U.seg(ex.age, 0, 0.7)
        swing = sin(p * 2 * pi) * 0.5 * (1 - p)
    end
    local nx, ny = s * 0.2, -s * 0.24
    local cs, sn = cos(swing), sin(swing)
    c:line(cx, py, cx + nx * cs - ny * sn, py + nx * sn + ny * cs, t, col, op)
    c:diamond(cx, py, t * 1.1, col, op)
end

return Icons
