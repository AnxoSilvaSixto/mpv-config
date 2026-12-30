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

-- Straight edges lie on whole pixels while an icon stands still, or its thin strokes would be blurred. R rounds a
-- position or a length, R1 a length of at least one pixel, and fit() a length that is centred on c: an even number of
-- pixels around a whole c, an odd one around a half. An icon that travels or changes its size keeps its exact shape
-- instead, so that it moves smoothly.
local still = true
local function R(v) return still and floor(v + 0.5) or v end
local function R1(v) return max(1, R(v)) end
local function fit(v, c)
    if not still then return v end
    local odd = c * 2 % 2
    return max(2 - odd, 2 * floor((v - odd) / 2 + 0.5) + odd)
end

function Icons.draw(c, name, cx, cy, s, col, op, extra, resizing)
    local f = Icons[name]
    if not f then return end
    still = not resizing and cx * 2 % 1 == 0 and cy * 2 % 1 == 0
    f(c, cx, cy, s, col, op or 1, extra)
end

function Icons.play(c, cx, cy, s, col, op)
    local h, w = s * 0.36, s * 0.3
    local x = R(cx - w * 0.85)
    c:poly({x, cy - h, cx + w * 1.25, cy, x, cy + h}, col, op)
end

-- The two pause bars: left and right edge of each, top, bottom
local function bars(cx, cy, s)
    local bw, bh, gap = R1(s * 0.2), fit(s * 0.62, cy), fit(s * 0.15, cx)
    local x, y = cx - gap / 2 - bw, cy - bh / 2
    return x, x + bw, x + bw + gap, x + 2 * bw + gap, y, y + bh
end

function Icons.pause(c, cx, cy, s, col, op)
    local lx0, lx1, rx0, rx1, top, bot = bars(cx, cy, s)
    c:rect(lx0, top, lx1 - lx0, bot - top, col, op)
    c:rect(rx0, top, rx1 - rx0, bot - top, col, op)
end

-- Play <-> pause morph. ex.p = 0 (play) .. 1 (pause). Two quadrilaterals: at 0 they tile the play triangle (the
-- right one has its tip doubled), at 1 they are the two pause bars, and in between every corner slides across.
function Icons.morph(c, cx, cy, s, col, op, ex)
    local p = ex and ex.p or 0
    if p <= 0.002 then return Icons.play(c, cx, cy, s, col, op) end
    if p >= 0.998 then return Icons.pause(c, cx, cy, s, col, op) end
    local h, w = s * 0.36, s * 0.3
    local x0, x1, xm = R(cx - w * 0.85), cx + w * 1.25, cx + s * 0.06      -- triangle base, tip, split line
    local f = (xm - x0) / (x1 - x0)
    local yt, yb = cy - h * (1 - f), cy + h * (1 - f)                      -- where the split meets the slanted sides
    local lx0, lx1, rx0, rx1, top, bot = bars(cx, cy, s)
    c:poly({lerp(x0, lx0, p), lerp(cy - h, top, p), lerp(xm, lx1, p), lerp(yt, top, p),
        lerp(xm, lx1, p), lerp(yb, bot, p), lerp(x0, lx0, p), lerp(cy + h, bot, p)}, col, op)
    c:poly({lerp(xm, rx0, p), lerp(yt, top, p), lerp(x1, rx1, p), lerp(cy, top, p),
        lerp(x1, rx1, p), lerp(cy, bot, p), lerp(xm, rx0, p), lerp(yb, bot, p)}, col, op)
end

-- Skip buttons: the arrow head hops one step in its direction when the pointer arrives.
function Icons.prev(c, cx, cy, s, col, op, ex)
    local x, h = R(cx + s * 0.32) - pulse(ex, 0, 0.4) * s * 0.07, fit(s * 0.58, cy)
    c:rect(R(cx - s * 0.34), cy - h / 2, R1(s * 0.11), h, col, op)
    c:poly({x, cy - h / 2, x, cy + h / 2, x - s * 0.46, cy}, col, op)
end

function Icons.next(c, cx, cy, s, col, op, ex)
    local x, h, bw = R(cx - s * 0.32) + pulse(ex, 0, 0.4) * s * 0.07, fit(s * 0.58, cy), R1(s * 0.11)
    c:rect(R(cx + s * 0.34) - bw, cy - h / 2, bw, h, col, op)
    c:poly({x, cy - h / 2, x, cy + h / 2, x + s * 0.46, cy}, col, op)
end

-- Seek buttons: the two arrow heads chase each other.
function Icons.seek_back(c, cx, cy, s, col, op, ex)
    local h = s * 0.27
    local d1, d2 = -pulse(ex, 0, 0.4) * s * 0.07, -pulse(ex, 0.07, 0.4) * s * 0.07
    local x1, x2 = R(cx) + d1, R(cx + s * 0.32) + d2
    c:poly({x1, cy - h, x1, cy + h, x1 - s * 0.32, cy}, col, op)
    c:poly({x2, cy - h, x2, cy + h, x2 - s * 0.32, cy}, col, op)
end

function Icons.seek_fwd(c, cx, cy, s, col, op, ex)
    local h = s * 0.27
    local d1, d2 = pulse(ex, 0.07, 0.4) * s * 0.07, pulse(ex, 0, 0.4) * s * 0.07
    local x1, x2 = R(cx - s * 0.32) + d1, R(cx) + d2
    c:poly({x1, cy - h, x1, cy + h, x1 + s * 0.32, cy}, col, op)
    c:poly({x2, cy - h, x2, cy + h, x2 + s * 0.32, cy}, col, op)
end

-- extra = {level = 0..3, muted = bool}
function Icons.volume(c, cx, cy, s, col, op, ex)
    ex = ex or {}
    local t = stroke(s)
    local x = R(cx - s * 0.44)
    local bw, bh, cw, ch = R(s * 0.15), fit(s * 0.26, cy), R(s * 0.4), s * 0.66         -- box and cone
    c:rect(x, cy - bh / 2, bw, bh, col, op)
    c:poly({x + bw, cy - bh / 2, x + cw, cy - ch / 2, x + cw, cy + ch / 2, x + bw, cy + bh / 2}, col, op)
    if ex.muted then
        c:line(cx + s * 0.06, cy - s * 0.2, cx + s * 0.44, cy + s * 0.2, t * 1.3, col, op)
        c:line(cx + s * 0.06, cy + s * 0.2, cx + s * 0.44, cy - s * 0.2, t * 1.3, col, op)
    else
        local level = ex.level or 3
        for i = 1, 3 do
            local h = fit(s * (0.14 + 0.15 * i), cy) * (1 + 0.22 * pulse(ex, (i - 1) * 0.07, 0.38))
            c:rect(R(cx + s * 0.06) + (i - 1) * R(s * 0.15), cy - h / 2, R1(s * 0.085), h, col, level >= i and op or op * 0.28)
        end
    end
end

function Icons.subtitles(c, cx, cy, s, col, op, ex)
    local t = stroke(s)
    local w, h = fit(s * 0.86, cx), fit(s * 0.6, cy)
    local x, y = cx - w / 2, cy - h / 2
    c:frame(x, y, w, h, t, col, op)
    -- two caption lines with the same gap to the frame, to each other and between their words; they write themselves
    -- again, left to right, when the pointer arrives
    local gap = R1(s * 0.07)
    local lx, lw = x + t + gap, w - 2 * (t + gap)
    local y2 = y + h - 2 * t - gap
    local y1 = y2 - t - gap
    local a, b = R(lw * 0.36), R(lw * 0.6)
    c:rect(lx, y1, a * grow(ex, 0, 0.18), t, col, op)
    c:rect(lx + a + gap, y1, (lw - a - gap) * grow(ex, 0.1, 0.22), t, col, op)
    c:rect(lx, y2, b * grow(ex, 0.2, 0.22), t, col, op)
    c:rect(lx + b + gap, y2, (lw - b - gap) * grow(ex, 0.32, 0.16), t, col, op)
end

function Icons.audio(c, cx, cy, s, col, op, ex)
    local hs = {0.26, 0.58, 0.88, 0.5, 0.3}
    local bw, gap = fit(s * 0.1, cx), R1(s * 0.07)
    for i, k in ipairs(hs) do
        local h = fit(s * k * 0.86, cy) * (1 + 0.22 * pulse(ex, (i - 1) * 0.06, 0.4))
        c:rect(cx - bw / 2 + (i - 3) * (bw + gap), cy - h / 2, bw, h, col, op)
    end
end

function Icons.video(c, cx, cy, s, col, op)
    local t = stroke(s)
    local w, h, x = fit(s * 0.86, cx), fit(s * 0.6, cy), R(cx - s * 0.08)
    c:frame(cx - w / 2, cy - h / 2, w, h, t, col, op)
    c:poly({x, cy - s * 0.15, x + s * 0.26, cy, x, cy + s * 0.15}, col, op)
end

function Icons.menu(c, cx, cy, s, col, op, ex)
    local t = max(2, stroke(s) + 1)
    local w, step = fit(s * 0.72, cx), R(s * 0.24)
    local x, y = cx - w / 2, R(cy - t / 2)
    c:rect(x, y - step, w, t, col, op)
    c:rect(x, y, lerp(R(w * 0.62), w, ex and ex.k or 0), t, col, op)      -- the short bar reaches out
    c:rect(x, y + step, w, t, col, op)
end

local function corner(c, x, y, sx, sy, arm, t, col, op)
    -- L shape with its corner at (x,y); arms extend towards -sx / -sy
    c:rect(sx > 0 and x - arm or x, sy > 0 and y - t or y, arm, t, col, op)
    c:rect(sx > 0 and x - t or x, sy > 0 and y - arm or y, t, arm, col, op)
end

function Icons.fullscreen(c, cx, cy, s, col, op, ex)
    local t = max(2, stroke(s) + 1)
    local a, arm, push = fit(s * 0.8, cx) / 2, R(s * 0.24), R1(s * 0.045)
    local k = ex and ex.k or 0
    if ex and ex.exit then
        a = a - push * k           -- corners move towards each other
        for _, sx in ipairs({-1, 1}) do
            for _, sy in ipairs({-1, 1}) do
                corner(c, cx + sx * (a - arm), cy + sy * (a - arm), -sx, -sy, arm, t, col, op)
            end
        end
    else
        a = a + push * k           -- corners push outwards
        for _, sx in ipairs({-1, 1}) do
            for _, sy in ipairs({-1, 1}) do corner(c, cx + sx * a, cy + sy * a, sx, sy, arm, t, col, op) end
        end
    end
end

-- extra = {one = bool}
function Icons.loop(c, cx, cy, s, col, op, ex)
    local t = stroke(s)
    local w, short, head, ah = fit(s * 0.78, cx), R(s * 0.12), R(s * 0.2), s * 0.13
    local h = fit(s * 0.34 + t, cy) - t            -- from one shaft to the other
    local d = pulse(ex, 0, 0.45) * s * 0.07        -- the two arrows slide past each other
    local x, y1, y2 = cx - w / 2, cy - h / 2, cy + h / 2
    c:rect(x + d, y1 - t / 2, w - short, t, col, op)
    c:poly({x + w - head + d, y1 - ah, x + w + d, y1, x + w - head + d, y1 + ah}, col, op)
    c:rect(x + short - d, y2 - t / 2, w - short, t, col, op)
    c:poly({x + head - d, y2 + ah, x - d, y2, x + head - d, y2 - ah}, col, op)
    if ex and ex.one then
        local bw, bh = fit(t, cx), fit(s * 0.18, cy)
        c:rect(cx - bw / 2, cy - bh / 2, bw, bh, col, op)
    end
end

function Icons.shuffle(c, cx, cy, s, col, op)
    local t = stroke(s)
    local w = s * 0.78
    local y1, y2 = R(cy - s * 0.2 - t / 2) + t / 2, R(cy + s * 0.2 - t / 2) + t / 2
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
    local w = fit(s * 0.56, cx)
    c:rect(cx - w / 2, R(cy + s * 0.14), w, t, col, op)
end

function Icons.max(c, cx, cy, s, col, op)
    local t = max(1, stroke(s))
    local w, h = fit(s * 0.54, cx), fit(s * 0.54, cy)
    c:frame(cx - w / 2, cy - h / 2, w, h, t, col, op)
end

function Icons.restore(c, cx, cy, s, col, op)
    local t = max(1, stroke(s))
    local all, off = fit(s * 0.6, cx), R(s * 0.18)
    local q, x, y = all - off, cx - all / 2, R(cy - all / 2)
    c:frame(x, y + off, q, q, t, col, op)
    c:rect(x + off, y, q, t, col, op)
    c:rect(x + off + q - t, y, t, q - off + t, col, op)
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
        local y = R(cy - t / 2) + i * R(s * 0.24)
        local d = pulse(ex, (i + 1) * 0.07, 0.35) * s * 0.06
        c:rect(R(cx - s * 0.36), y, t, t, col, op)
        c:rect(R(cx - s * 0.2) + d, y, R(s * 0.56), t, col, op)
    end
end

function Icons.playlist(c, cx, cy, s, col, op, ex)
    local t = stroke(s)
    for i = -1, 1 do
        c:rect(R(cx - s * 0.38), R(cy - t / 2) + i * R(s * 0.24), R(i == 1 and s * 0.3 or s * 0.52), t, col, op)
    end
    local x = R(cx + s * 0.12) + pulse(ex, 0, 0.4) * s * 0.06
    c:poly({x, cy + s * 0.1, x + s * 0.26, cy + s * 0.24, x, cy + s * 0.38}, col, op)
end

function Icons.file(c, cx, cy, s, col, op)
    local t = stroke(s)
    local w, h, f = fit(s * 0.56, cx), fit(s * 0.76, cy), R(s * 0.2)
    local x, y = cx - w / 2, cy - h / 2
    c:rect(x, y, w - f, t, col, op); c:rect(x, y, t, h, col, op)
    c:rect(x, y + h - t, w, t, col, op); c:rect(x + w - t, y + f, t, h - f, col, op)
    c:line(x + w - f, y, x + w, y + f, t, col, op)
end

function Icons.folder(c, cx, cy, s, col, op)
    local t = stroke(s)
    local w, h, tab, tw = fit(s * 0.8, cx), R(s * 0.56), R(s * 0.1), R(s * 0.3)         -- the tab: height, width
    local x, y = cx - w / 2, R(cy - h / 2 + s * 0.04)
    c:rect(x, y - tab, tw, t, col, op)
    c:rect(x, y - tab, t, h + tab, col, op)
    c:rect(x, y + h - t, w, t, col, op)
    c:rect(x + w - t, y, t, h, col, op)
    c:rect(x + tw, y, w - tw, t, col, op)
    c:line(x + tw, y - tab, x + tw + tab, y, t, col, op)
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
    local w, bw = fit(s * 0.52, cx), fit(t, cx)
    c:rect(cx - w / 2, R(cy - s * 0.04), w, t, col, op)
    c:rect(cx - bw / 2, cy, bw, s * 0.34, col, op)
end

function Icons.diamond(c, cx, cy, s, col, op)
    c:diamond(cx, cy, s / 2, col, op)
end

-- Solid pixels on a shared baseline with the other small menu icons.
function Icons.keys(c, cx, cy, s, col, op)
    local t=R1(s/14)
    local k=R1(s/5)
    local x,y=R(cx-2.5*k),R(cy-1.6*k)
    c:frame(x,y,5*k,3*k+t,t,col,op)
    for i=0,3 do c:rect(x+R(k*0.76)+i*k,y+k,R1(k*0.55),t,col,op) end
    c:rect(x+k,y+2*k,k*3,t,col,op)
end

function Icons.sliders(c, cx, cy, s, col, op)
    local w,t,d=R1(s*0.85),R1(s/14),R1(s*0.29)
    for i=-1,1 do
        local y=R(cy+i*d)
        local x=R(cx+w*(i==0 and 0.21 or -0.21))
        c:rect(R(cx-w/2),y,w,t,col,op)
        local l=R1(d*0.36)
        c:rect(x-t,y-l,t*2,2*l+t,col,op)
    end
end

function Icons.scope(c, cx, cy, s, col, op)
    local t,k=R1(s/14),R1(s*0.18)
    local base=R(cy+s*0.32)
    c:rect(R(cx-s*0.44),base,R1(s*0.88),t,col,op)
    for i,v in ipairs({0.36,0.65,0.48,0.78}) do
        local h=R1(s*v)
        c:rect(R(cx+(i-2.5)*k)-t,base-h,t*2,h-t,col,op)
    end
end

function Icons.info(c, cx, cy, s, col, op)
    local w, h, bw = fit(s * 0.72, cx), fit(s * 0.72, cy), fit(max(2, stroke(s)), cx)
    local x, y = cx - bw / 2, cy - h / 2
    c:frame(cx - w / 2, y, w, h, stroke(s), col, op)
    c:rect(x, y + R(h * 0.44), bw, R(s * 0.26), col, op)
    c:rect(x, y + R(h * 0.22), bw, bw, col, op)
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
