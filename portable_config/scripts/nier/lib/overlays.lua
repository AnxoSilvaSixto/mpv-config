-- nier/lib/overlays.lua - transient layers: idle screen, pause flash, buffering, tooltips, timeline hover tip.
local U = require('lib/util')
local Font = require('lib/font')
local Icons = require('lib/icons')
local S = require('lib/state')
local Thumbs = require('lib/thumbs')

local Ov = {}

local floor, max, min = math.floor, math.max, math.min
local upper = string.upper

-- Shared bits --------------------------------------------------------------------------------------------

local function diamond_outline(c, cx, cy, r, t, col, op)
    c:line(cx, cy - r, cx + r, cy, t, col, op)
    c:line(cx + r, cy, cx, cy + r, t, col, op)
    c:line(cx, cy + r, cx - r, cy, t, col, op)
    c:line(cx - r, cy, cx, cy - r, t, col, op)
end

-- Section heading: small diamond, letter-spaced label, hairline with end tick.
function Ov.heading(ctx, x, y, w, label, col)
    local c, P, px, fs = ctx.c, ctx.P, ctx.px, ctx.fs
    col = col or P.ink
    c:diamond(x + px(4), y, px(3.5), col, 1)
    local tw = c:text(x + px(14), y, upper(label), {font = 'semibold', size = fs(12), color = col, sp = px(2.2)})
    local lx = floor(x + px(14) + tw + px(10) + 0.5)
    if x + w - lx > px(6) then
        c:rect(lx, U.edge(y - ctx.line / 2), x + w - lx - px(4), ctx.line, col, 0.45)
        c:rect(x + w - ctx.line, y - px(3), ctx.line, px(6), col, 0.45)
    end
end

-- Idle screen ---------------------------------------------------------------------------------------------
-- The standby screen boots like a piece of equipment powering up (boot_animation): a CRT beam, the paper unrolling
-- from the middle, brackets and rules drawing themselves, text typed or flickered in, the emblem drawn edge by edge.
-- Afterwards (ambient_motion) a radar ring leaves the emblem now and then, a scan line sweeps down the screen and
-- the cursor and the SYSTEM light blink. When a file starts the screen closes like a CRT switching off.

local version_text

local BOOT = 2.5            -- seconds the start-up sequence takes (at animation = 1)
local idle_st = {on = false, shown = false, t_in = 0, t_out = nil}

-- Typewriter: opacity of the i-th character, `cps` characters a second after t0.
local function typed(age, t0, cps)
    return function(i) return U.seg((age - t0) * cps, i - 1, i) end
end

-- Letters that flicker on one after another (the same pattern every frame for the same moment).
local function flicker(age, t0, step, life)
    return function(i)
        local d = age - (t0 + (i - 1) * step)
        if d < 0 then return 0 end
        if d < life then return (U.hash(floor(d * 60) + i * 7.31) > 0.45) and 1 or 0.12 end
        return 1
    end
end

-- A diamond outline that draws itself edge by edge, clockwise from the top corner (p = 0..1).
local function diamond_draw(c, cx, cy, r, t, col, op, p)
    if p >= 1 then return diamond_outline(c, cx, cy, r, t, col, op) end
    if p <= 0 then return end
    local pts = {cx, cy - r, cx + r, cy, cx, cy + r, cx - r, cy, cx, cy - r}
    local e = p * 4
    for i = 0, 3 do
        local f = e - i
        if f <= 0 then break end
        if f > 1 then f = 1 end
        local x1, y1, x2, y2 = pts[2 * i + 1], pts[2 * i + 2], pts[2 * i + 3], pts[2 * i + 4]
        c:line(x1, y1, x1 + (x2 - x1) * f, y1 + (y2 - y1) * f, t, col, op)
    end
end

-- the brighter of paper and ink: the colour of the CRT beam against the black window behind the screen
local function brightness(hex)
    return tonumber(hex:sub(1, 2), 16) + tonumber(hex:sub(3, 4), 16) + tonumber(hex:sub(5, 6), 16)
end

-- the brighter of paper and ink (day: paper, night: ink)
function Ov.bright(P)
    return brightness(P.paper) >= brightness(P.ink) and P.paper or P.ink
end

function Ov.idle(ctx)
    local A = ctx.A
    local want = ctx.idle and true or false
    if want and not idle_st.on then
        idle_st.on, idle_st.shown, idle_st.t_in, idle_st.t_out = true, true, ctx.now, nil
    elseif not want and idle_st.on then
        idle_st.on, idle_st.t_out = false, ctx.now
    end

    local boot = ctx.o.boot_animation and A.speed > 0
    local a, shutter, age = 1, 1, math.huge
    local amb = A.speed > 0 and A.age(idle_st.t_in) or nil          -- seconds on the screen; nil = no animation at all
    if boot then
        if not idle_st.shown then return end
        age = amb
        shutter = U.ease.out_expo(U.seg(age, 0.06, 0.36))              -- the paper unrolls from the middle
        if idle_st.t_out then
            local p = A.prog(idle_st.t_out, 0.32)
            if p >= 1 then idle_st.shown, idle_st.t_out = false, nil; return end
            shutter = shutter * (1 - U.ease.in_cubic(p))               -- and rolls back up when a file starts
        end
        if age < BOOT then A.keep_alive() end
    else
        idle_st.shown = false
        a = A.smooth('idle', want and 1 or 0, 9)
        if a < 0.01 then return end
    end

    local c, P, px, fs, line, W, H = ctx.c, ctx.P, ctx.px, ctx.fs, ctx.line, ctx.W, ctx.H
    local ease, seg = U.ease, U.seg
    local pop = function(t) return ease.out_back(t) end
    c:push_a(a)

    -- CRT beam: a bright line that opens into the screen
    if boot and age < 0.46 then
        local bp = ease.out_cubic(seg(age, 0, 0.12))
        local fade = 1 - seg(age, 0.3, 0.46)
        c:rect(W / 2 - W * bp / 2, H / 2 - line, W * bp, line * 2, Ov.bright(P), fade)
    end
    local clipped = shutter < 0.999
    if clipped then
        local hs = H * shutter
        if hs < 1 then c:pop_a(); return end
        c:clip_push(0, (H - hs) / 2, W, hs)
    end

    c:rect(0, 0, W, H, P.paper, 1)
    if ctx.o.grid then c:grid(0, 0, W, H, px(24), line, P.ink, 0.06 * seg(age, 0.2, 0.6)) end

    -- screen furniture: corner brackets, inset frame, ruler along the bottom
    local m = px(22)
    local bl = px(48) * ease.out_cubic(seg(age, 0.25, 0.7))
    if bl > 0.5 then c:brackets(m, m, W - 2 * m, H - 2 * m, bl, line * 2, P.ink, 0.9) end
    local m2 = m + px(9)
    local fp = ease.out_cubic(seg(age, 0.35, 0.8))
    local m2e = m2 + (1 - fp) * px(46)                                   -- the frame grows out from the middle
    c:frame(m2e, m2e, W - 2 * m2e, H - 2 * m2e, line, P.ink, 0.16 * fp)
    local rw = W - 2 * (m + px(60))
    if rw > px(100) and H / 2 > px(285) then          -- in a very low window the hints reach down to it
        c:ticks(m + px(60), H - m - px(8), rw * ease.out_cubic(seg(age, 0.45, 1.0)), px(12), px(4), line, P.ink, 0.35, -1, 5, px(8))
    end

    -- the light on the SYSTEM label and the cursor blink once everything is up (see ambient below)
    local blink_on, wake = true, nil
    local ambient = amb and ctx.o.ambient_motion and amb >= BOOT
    if ambient then
        local ph = amb % 1.1
        blink_on = ph < 0.6
        wake = ((blink_on and 0.6 or 1.1) - ph) / A.speed + 0.01
    end

    -- header strip
    local ty = m + px(26)
    local hx = m + px(22)
    c:text(hx, ty, 'SYSTEM', {font = 'semibold', size = fs(12.5), color = P.ink, sp = px(3),
        ops = age < 1.2 and typed(age, 0.5, 26) or nil})
    c:diamond(hx + px(86), ty, px(3) * pop(seg(age, 0.8, 1.05)), P.ink, (ambient and not blink_on) and 0.22 or 0.6)
    c:text(hx + px(100), ty, os.date('%H:%M'), {font = 'medium', size = fs(12.5), color = P.ink2, sp = px(2),
        ops = age < 1.4 and typed(age, 0.85, 22) or nil})
    if not version_text then
        local v = mp.get_property('mpv-version') or ''
        version_text = upper(v ~= '' and v or 'mpv')
    end
    c:text(W - m - px(22), ty, version_text, {font = 'regular', size = fs(12), color = P.mute, sp = px(2), an = 6,
        ops = age < 2.2 and typed(age, 0.7, 30) or nil})

    -- emblem: nested diamonds, measuring ticks, centre dot (generic geometry)
    local cx, cy = W / 2, H / 2 - px(46)
    local r = px(112)
    diamond_draw(c, cx, cy, r, line * 2, P.ink, 0.92, ease.out_cubic(seg(age, 0.55, 1.1)))
    diamond_draw(c, cx, cy, r * 0.8, line, P.ink, 0.5, ease.out_cubic(seg(age, 0.7, 1.2)))
    diamond_draw(c, cx, cy, r * 0.56, line, P.ink, 0.34, ease.out_cubic(seg(age, 0.85, 1.3)))
    c:diamond(cx, cy, px(11) * pop(seg(age, 1.05, 1.35)), P.ink, 1)
    local vs = pop(seg(age, 1.1, 1.4))
    local arm = ease.out_cubic(seg(age, 1.2, 1.5))
    for _, d in ipairs({{0, -1}, {1, 0}, {0, 1}, {-1, 0}}) do
        local vx, vy = cx + d[1] * r, cy + d[2] * r
        c:rect(vx - px(4) * vs, vy - px(4) * vs, px(8) * vs, px(8) * vs, P.ink, 1)
        local a0 = r + px(12)
        local a1 = a0 + px(16) * arm
        if d[1] ~= 0 then
            c:rect(d[1] > 0 and (cx + a0) or (cx - a1), cy - line, a1 - a0, line * 2, P.ink, 0.55)
        else
            c:rect(cx - line, d[2] > 0 and (cy + a0) or (cy - a1), line * 2, a1 - a0, P.ink, 0.55)
        end
    end
    local hl = px(230)
    local rl = (hl - r - px(30)) * ease.out_cubic(seg(age, 1.3, 1.7))
    c:rect(cx - r - px(30) - rl, U.edge(cy - line / 2), rl, line, P.ink, 0.4)
    c:rect(cx + r + px(30), U.edge(cy - line / 2), rl, line, P.ink, 0.4)
    local es = pop(seg(age, 1.65, 1.9))
    c:diamond(cx - hl, cy, px(3.5) * es, P.ink, 0.7)
    c:diamond(cx + hl, cy, px(3.5) * es, P.ink, 0.7)

    -- ambient: a radar ring leaves the emblem every few seconds, a scan line sweeps the screen now and then
    if ambient then
        local function later(d) if not wake or d < wake then wake = d end end
        local k = amb - 3.2
        if k >= 0 then
            local rp = k % 6.5
            if rp < 2.4 then
                local p = rp / 2.4
                c:diamond_ring(cx, cy, r * (0.5 + 1.9 * ease.out_cubic(p)), line * 1.5, P.ink, 0.28 * (1 - p) ^ 1.5)
                A.ambient()
            else
                later((6.5 - rp) / A.speed + 0.01)
            end
        else
            later(-k / A.speed + 0.01)
        end
        k = amb - 7
        if k >= 0 then
            local sp = k % 13
            if sp < 2.6 then
                local y = m + (H - 2 * m) * ease.in_out_quad(sp / 2.6)
                c:rect(m, y - px(18), W - 2 * m, px(18), P.ink, 0.03)
                c:rect(m, y, W - 2 * m, line, P.ink, 0.15)
                A.ambient()
            else
                later((13 - sp) / A.speed + 0.01)
            end
        else
            later(-k / A.speed + 0.01)
        end
    end

    -- title block
    local ly = cy + r + px(62)
    local tp = ease.out_cubic(seg(age, 1.0, 1.9))                         -- the letters close up as they appear
    c:text(cx, ly, 'STANDBY', {font = 'light', size = fs(46), color = P.ink, sp = px(18) + (1 - tp) * px(16), an = 5,
        ops = age < 2.0 and flicker(age, 1.0, 0.08, 0.2) or nil})
    local sy = ly + px(48)
    local rp = ease.out_cubic(seg(age, 1.4, 1.8))
    c:rect(cx - px(150) * rp, sy - px(16), px(300) * rp, line, P.ink, 0.4)
    local sub, sub_f, sub_sp = 'NO MEDIA LOADED', fs(14), px(5)
    c:text(cx, sy, sub, {font = 'regular', size = sub_f, color = P.mute, sp = sub_sp, an = 5,
        ops = age < 2.4 and typed(age, 1.5, 28) or nil})
    -- block cursor after the last typed letter; it keeps blinking afterwards when ambient motion is on
    if age > 1.45 and (age < 2.2 or (ambient and blink_on)) then
        local n_typed = min(U.utf8_len(sub), max(0, floor((age - 1.5) * 28)))
        local full = Font.width('regular', sub, sub_f, sub_sp)
        local cur_x = cx - full / 2 + Font.width('regular', U.utf8_sub(sub, n_typed), sub_f, sub_sp) + px(3)
        c:rect(floor(cur_x + 0.5), sy - px(7), px(7), px(14), P.ink, 0.8)
    end

    -- hints
    local hy = sy + px(50)
    local hint_fs, hint_sp = fs(12.5), px(2)
    local hints = {{'RIGHT CLICK', 'MENU'}, {'DROP A FILE', 'PLAY'}}
    local total, widths = 0, {}
    for i, h in ipairs(hints) do
        local w1 = floor(Font.width('semibold', h[1], hint_fs, hint_sp) + 0.5) + px(18)      -- whole pixels: sharp blocks
        local w2 = floor(Font.width('regular', h[2], hint_fs, hint_sp) + 0.5)
        widths[i] = {w1, w2}
        total = total + w1 + px(12) + w2
    end
    total = total + px(44) * (#hints - 1)
    local hxx = floor(cx - total / 2)
    for i, h in ipairs(hints) do
        local w1, w2 = widths[i][1], widths[i][2]
        local hp = ease.out_cubic(seg(age, 1.9 + (i - 1) * 0.18, 2.3 + (i - 1) * 0.18))
        if hp > 0.01 then
            c:push_t(0, (1 - hp) * px(8))
            c:rect(hxx, hy - px(13), w1 * hp, px(26), P.ink, 1)                     -- the ink block wipes in
            c:text(hxx + w1 / 2, hy, h[1], {font = 'semibold', size = hint_fs, color = P.paper, sp = hint_sp, an = 5,
                op = seg(hp, 0.4, 1)})
            c:text(hxx + w1 + px(12), hy, h[2], {font = 'regular', size = hint_fs, color = P.ink2, sp = hint_sp,
                op = seg(hp, 0.3, 1)})
            c:pop_t()
        end
        hxx = hxx + w1 + px(12) + w2 + px(44)
    end

    if clipped then c:clip_pop() end
    c:pop_a()
    if wake then ctx.wake(wake) end
end

-- Pause / play flash --------------------------------------------------------------------------------------

local flash = {t0 = -10, kind = 'pause'}

function Ov.flash(kind, now) flash.t0, flash.kind = now, kind end

function Ov.pause_flash(ctx)
    local age = ctx.A.age(flash.t0)
    local life = 0.85
    if age < 0 or age > life then return end
    ctx.A.keep_alive()
    local c, P, px = ctx.c, ctx.P, ctx.px
    local fancy = ctx.o.flourish
    local p = age / life
    local op = (1 - p) ^ 1.6
    local pop = U.ease.out_back(min(1, age / 0.28))
    local size = px(104) * (0.7 + 0.3 * pop)
    local cx, cy = ctx.W / 2, ctx.H / 2
    if fancy then
        -- two diamond rings spread out from behind the tile and a scan line crosses the screen
        for i = 0, 1 do
            local rp = U.seg(age, 0.04 + i * 0.12, 0.6 + i * 0.12)
            if rp > 0 and rp < 1 then
                c:diamond_ring(cx, cy, size * (0.62 + 0.95 * U.ease.out_cubic(rp)), ctx.line * 2, P.ink, 0.5 * (1 - rp))
            end
        end
        local sp = U.seg(age, 0, 0.35)
        if sp < 1 then
            local half = ctx.W / 2 * U.ease.out_expo(sp)
            c:rect(cx - half, cy - ctx.line / 2, half * 2, ctx.line, P.ink, 0.5 * (1 - sp))
        end
    end
    c:push_a(op)
    local inv = fancy and (1 - U.seg(age, 0, 0.14)) or 0           -- the tile starts inked and settles to paper
    if ctx.o.shadows then c:rect(cx - size / 2 + px(5), cy - size / 2 + px(5), size, size, P.ink, 0.25) end
    c:rect(cx - size / 2, cy - size / 2, size, size, U.mix(P.paper, P.ink, inv), 0.96)
    c:frame(cx - size / 2, cy - size / 2, size, size, ctx.line * 2, P.ink, 1)
    if fancy then
        -- the icon morphs from the opposite state into the new one
        local m = U.ease.out_cubic(U.seg(age, 0.02, 0.32))
        Icons.draw(c, 'morph', cx, cy, size * 0.62, U.mix(P.ink, P.paper, inv), 1, {p = flash.kind == 'pause' and m or (1 - m)}, true)
    else
        Icons.draw(c, flash.kind, cx, cy, size * 0.62, P.ink, 1, nil, true)
    end
    local grow = px(46) * U.ease.out_cubic(min(1, age / 0.5))
    local bs = size + px(14) + grow
    c:brackets(cx - bs / 2, cy - bs / 2, bs, bs, px(20), ctx.line * 2, P.ink, 0.9)
    c:pop_a()
end

-- Persistent PAUSED tag --------------------------------------------------------------------------------------

-- Small tag in the top-left corner while paused and the HUD is away (the full HUD would sit on top of the subtitles).
local tag = {on = false, t0 = 0}

function Ov.pause_tag(ctx)
    local want = ctx.o.pause_indicator and S.pause and not S.idle and not S.eof and ctx.vis_top < 0.3
    if want and not tag.on then
        tag.t0 = ctx.now
        if ctx.A.get('pause_tag', 0) < 0.02 then ctx.A.set('pause_tag:x', 0) end      -- in from the edge every time
    end
    tag.on = want and true or false
    -- the title bar comes in over the same corner: the tag is gone before two texts could be read through each other
    local a = ctx.A.smooth('pause_tag', want and 1 or 0, 14) * (1 - min(1, ctx.vis_top / 0.3))
    if a < 0.02 then return end
    local c, P, px, fs, line = ctx.c, ctx.P, ctx.px, ctx.fs, ctx.line
    local fancy = ctx.o.flourish
    local age = fancy and ctx.A.age(tag.t0) or math.huge
    local label = 'PAUSED'
    local f, sp = fs(12.5), px(3)
    local bs = px(34)
    local w, h = bs + px(16) + Font.width('semibold', label, f, sp) + px(14), bs
    if fancy then w = w + px(14) end                                  -- room for the light at the end
    local x, y = px(20) - (1 - a) * px(14), px(20)
    if fancy then
        -- springs in from the left edge and overshoots a little before it settles
        x = px(20) - (1 - ctx.A.spring('pause_tag:x', want and 1 or 0, 230, 0.6, 0)) * px(46)
    end
    local inked = fancy and (1 - U.seg(age, 0.05, 0.3)) or 0         -- the tag lands inked and settles to paper
    c:push_a(a)
    if ctx.o.shadows then c:rect(x + px(3), y + px(3), w, h, P.ink, 0.22) end
    c:rect(x, y, w, h, U.mix(P.paper, P.ink, inked), 0.96)
    c:frame(x, y, w, h, line, P.ink, 0.95)
    c:rect(x, y, bs, h, P.ink, 1)
    Icons.draw(c, 'morph', x + bs / 2, y + h / 2, px(17), P.paper, 1, {p = fancy and U.ease.out_cubic(U.seg(age, 0.05, 0.35)) or 1})
    c:text(x + bs + px(16), y + h / 2, label, {font = 'semibold', size = f, color = U.mix(P.ink, P.paper, inked), sp = sp,
        ops = (fancy and age < 0.6) and function(i) return U.seg((age - 0.15) * 24, i - 1, i) end or nil})
    if fancy then
        -- a small light blinks at the end of the tag while ambient motion is on, and just stays lit otherwise
        local on = true
        if ctx.o.ambient_motion and ctx.A.speed > 0 and age ~= math.huge then
            local ph = age % 1.1
            on = ph < 0.6
            ctx.wake(((on and 0.6 or 1.1) - ph) / ctx.A.speed + 0.01)
        end
        c:diamond(x + w - px(14), y + h / 2, px(3.2), U.mix(P.ink, P.paper, inked), on and 0.9 or 0.2)
    end
    c:pop_a()
end

-- Buffering ---------------------------------------------------------------------------------------------------

function Ov.buffering(ctx)
    local want = S.buffering and not S.idle
    local a = ctx.A.smooth('buffering', want and 1 or 0, 10, nil, not want and 0.2 or nil)
    if a < 0.02 then return end
    ctx.A.keep_alive()
    local c, P, px, fs = ctx.c, ctx.P, ctx.px, ctx.fs
    local label = 'BUFFERING'
    local f, sp = fs(13), px(3)
    local tw = Font.width('semibold', label, f, sp)
    local w, h = px(54) + floor(tw + 0.5) + px(26), px(42)
    local x, y = floor((ctx.W - w) / 2), floor((ctx.H - h) / 2)
    c:push_a(a)
    if ctx.o.shadows then c:rect(x + px(4), y + px(4), w, h, P.ink, 0.22) end
    c:rect(x, y, w, h, P.paper, 0.96)
    c:frame(x, y, w, h, ctx.line, P.ink, 0.95)
    local phase = (ctx.now * 2.2) % 4
    for i = 0, 2 do
        local d = (phase - i) % 4
        local k = d < 1 and (1 - d) or 0
        local s = px(8)
        c:rect(x + px(16) + i * px(12), U.edge(y + (h - s) / 2), s, s, P.ink, 0.25 + 0.75 * k)
    end
    c:text(x + px(54), y + h / 2, label, {font = 'semibold', size = f, color = P.ink, sp = sp})
    c:pop_a()
end

-- Tooltips -------------------------------------------------------------------------------------------------------

local tip = {id = nil, t0 = 0, last = nil, was = false, t_show = 0, seen = -10, quick = false}

-- unfold (0..1, nil = fully open): the chip grows out from its middle and the text is revealed with it
local function chip(ctx, cx, anchor_y, text, below, alpha, unfold)
    local c, P, px, fs = ctx.c, ctx.P, ctx.px, ctx.fs
    local f, sp = fs(12), px(1.6)
    text = upper(text)
    local tw = Font.width('medium', text, f, sp)
    local w, h = floor(tw + 0.5) + px(22), px(26)
    local x = floor(U.clamp(cx - w / 2, px(16), ctx.W - px(16) - w) + 0.5)
    local y = below and (anchor_y + px(8)) or (anchor_y - px(8) - h)
    local we = (unfold and unfold < 1) and max(1, w * unfold) or w
    local xe = x + (w - we) / 2
    c:push_a(alpha)
    if ctx.o.shadows then c:rect(xe + px(3), y + px(3), we, h, P.ink, 0.22) end
    c:rect(xe, y, we, h, P.ink, 1)
    if we < w then c:clip_push(xe, y, we, h) end
    c:text(x + w / 2, y + h / 2, text, {font = 'medium', size = f, color = P.paper, an = 5, sp = sp})
    if we < w then c:clip_pop() end
    c:pop_a()
end

-- Button label that appears after the pointer rests on a control for a moment. While one is up the next control shows
-- its own at once: the label then follows the pointer along the row instead of leaving and coming back.
function Ov.tooltip(ctx)
    local A = ctx.A
    local t = ctx.tip
    local id = t and t.id or nil
    if id ~= tip.id then
        tip.id, tip.t0, tip.quick = id, ctx.now, id ~= nil and ctx.now - tip.seen < 0.25
    end
    local show = t ~= nil and (tip.quick or ctx.now - tip.t0 > 0.32)
    if t and not show then ctx.wake(max(0, 0.32 - (ctx.now - tip.t0)) + 0.005) end      -- the end of the wait needs a frame
    if show then
        if not tip.was then
            tip.t_show = tip.quick and -10 or ctx.now
            if tip.quick then A.set('tip', 1) end
        end
        tip.seen = ctx.now
        tip.last = t
        -- above the panel, not above the button: there it would hide the timeline and the time next to it
        if not t.below and ctx.bottom_top then t.y = min(t.y, ctx.bottom_top) end
    end
    tip.was = show
    local a = A.smooth('tip', show and 1 or 0, 22, nil, not show and 0.2 or nil)
    if a < 0.02 then return end
    local l = tip.last
    if l then
        chip(ctx, l.x, l.y, l.text, l.below, a, ctx.o.flourish and U.ease.out_cubic(A.prog(tip.t_show, 0.2)) or nil)
    end
end

-- Hover read-out above the timeline: time under the pointer and the chapter it falls into. With thumbfast available
-- it grows into a card around the preview picture (thumbfast draws the picture itself, on top of the well left here).
local tl_last

local function chapter_at(t)
    local found
    for _, ch in ipairs(S.chapters) do
        if ch.time <= t + 0.001 then found = ch.title else break end
    end
    if found == '' then found = nil end
    return found
end

function Ov.timeline_tip(ctx)
    local tl = ctx.tl_hover
    if tl then tl_last = tl end
    local a = ctx.A.smooth('tltip', tl and 1 or 0, 28)
    if a < 0.02 or not tl_last then
        if not tl then tl_last = nil end
        Thumbs.update(nil)
        return
    end
    local c, P, px, fs, line = ctx.c, ctx.P, ctx.px, ctx.fs, ctx.line
    local dur = S.dur or 0
    local time_txt = U.time(tl_last.t, dur >= 3600)
    local chapter = chapter_at(tl_last.t)
    local f1, f2 = fs(16), fs(12)
    local sp1, sp2 = px(1), px(1.4)
    local w1 = Font.width('semibold', time_txt, f1, sp1)

    local pw, ph = Thumbs.size()
    local pad, cap = px(9), px(32)
    local card = false
    if pw then
        local cw, chh = pw + pad * 2, pad + ph + px(6) + cap
        card = cw <= ctx.W - px(16) and tl_last.top - px(8) - chh >= px(76)
    end

    if card then
        local w, h = pw + pad * 2, pad + ph + px(6) + cap
        local x = floor(U.clamp(tl_last.x - w / 2, px(16), ctx.W - px(16) - w))        -- never wider out than the panel
        local y = floor(tl_last.top - px(8) - h)
        ctx.tip_box = {x = x, y = y, w = w, h = h}
        local wx, wy = x + pad, y + pad
        c:push_a(a)
        if ctx.o.shadows then c:rect(x + px(4), y + px(4), w, h, P.ink, 0.22) end
        c:rect(x, y, w, h, P.paper, 1)
        c:frame(x, y, w, h, line, P.ink, 0.95)
        -- the well is dark in both themes: until the picture arrives a light one would flash in the night theme
        local light = Ov.bright(P)
        c:rect(wx, wy, pw, ph, light == P.paper and P.ink or P.paper3, 1)
        c:hatch(wx, wy, pw, ph, px(12), line, light, 0.08, 0)
        c:brackets(wx - px(4), wy - px(4), pw + px(8), ph + px(8), px(9), line, P.ink, 0.8)
        local ty = wy + ph + px(6) + cap / 2
        c:text(x + pad, ty, time_txt, {font = 'semibold', size = f1, color = P.ink, sp = sp1})
        local avail = w - pad * 2 - w1 - px(18)
        if chapter and avail > px(40) then
            local ch_txt = Font.fit('regular', upper(chapter), f2, avail, sp2)
            c:text(x + w - pad, ty, ch_txt, {font = 'regular', size = f2, color = P.mute, an = 6, sp = sp2})
        end
        local nx = floor(U.clamp(tl_last.x, x + px(14), x + w - px(14)))
        c:rect(nx - px(5), y + h, px(10), line, P.paper, 1)
        c:pop_a()
        -- the picture is a bitmap that cannot fade: only ask for it once the card around it is solid
        if tl and a > 0.85 then
            Thumbs.update({t = tl_last.t, x = wx, y = wy})
        else
            Thumbs.update(nil)
        end
        return
    end

    Thumbs.update(nil)
    local ch_txt = chapter and Font.fit('regular', upper(chapter), f2, px(300), sp2) or nil
    local w2 = ch_txt and Font.width('regular', ch_txt, f2, sp2) or 0
    local w = floor(max(w1, w2) + 0.5) + px(26)
    local h = ch_txt and px(52) or px(32)
    local x = floor(U.clamp(tl_last.x - w / 2, px(16), ctx.W - px(16) - w))
    local y = tl_last.top - px(8) - h
    ctx.tip_box = {x = x, y = y, w = w, h = h}
    c:push_a(a)
    if ctx.o.shadows then c:rect(x + px(4), y + px(4), w, h, P.ink, 0.22) end
    c:rect(x, y, w, h, P.paper, 1)
    c:frame(x, y, w, h, line, P.ink, 0.95)
    c:rect(U.edge(x + (w - px(10)) / 2), y + h, px(10), line, P.paper, 1)
    c:text(x + w / 2, y + (ch_txt and px(18) or h / 2), time_txt, {font = 'semibold', size = f1, color = P.ink, an = 5, sp = sp1})
    if ch_txt then
        c:text(x + w / 2, y + px(37), ch_txt, {font = 'regular', size = f2, color = P.mute, an = 5, sp = sp2})
    end
    c:pop_a()
end

return Ov
