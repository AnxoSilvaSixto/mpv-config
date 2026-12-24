-- nier/lib/hud.lua - the persistent interface: top bar, ruler timeline, control strip, progress line.
local U = require('lib/util')
local Font = require('lib/font')
local Icons = require('lib/icons')
local Act = require('lib/actions')
local S = require('lib/state')
local Fx = require('lib/fx')

local H = {}

local floor, max, abs = math.floor, math.max, math.abs

local ctx_menu   -- assigned below: opens a named menu through H.open_menu

-- Shared building blocks ---------------------------------------------------------------------------

-- Smoothed hover amount 0..1 of a control. The second result is the time in seconds (animation clock) since the
-- pointer arrived, while it is over the control or still fading out; icons play their one-shot micro-motion from it.
local hov_t0, hov_was = {}, {}

local function hover_of(ctx, id)
    local on = ctx.hover_id == id
    if on and not hov_was[id] then hov_t0[id] = ctx.now end
    hov_was[id] = on
    local k = ctx.A.smooth('h:' .. id, on and 1 or 0, 24)
    local age
    if hov_t0[id] and (on or k > 0.01) then age = ctx.A.age(hov_t0[id]) end
    return k, age
end
H.hover_of = hover_of

-- Flat beige panel: hard offset shadow, faint grid, double hairline frame, corner studs.
function H.panel(ctx, x, y, w, h, o)
    o = o or {}
    local c, P, px = ctx.c, ctx.P, ctx.px
    local line = ctx.line
    if ctx.o.shadows and o.shadow ~= false then
        c:rect(x + px(4), y + px(4), w, h, P.ink, 0.2)
    end
    c:rect(x, y, w, h, o.fill or P.paper, o.opacity or ctx.o.panel_opacity)
    if ctx.o.grid and o.grid ~= false then
        c:clip_push(x, y, w, h)
        c:grid(x, y, w, h, px(12), line, P.ink, ctx.o.grid_opacity)
        c:clip_pop()
    end
    if ctx.o.scanlines then
        c:clip_push(x, y, w, h)
        c:scan(x, y, w, h, max(2, px(3)), max(1, line), P.ink, 0.05)
        c:clip_pop()
    end
    c:frame(x, y, w, h, line, P.ink, 0.9)
    local inset = px(4)
    if w > px(30) and h > px(20) then c:frame(x + inset, y + inset, w - 2 * inset, h - 2 * inset, line, P.ink, 0.22) end
    local st = px(5)
    c:rect(x - line, y - line, st, st, P.ink, 1)
    c:rect(x + w - st + line, y - line, st, st, P.ink, 1)
    c:rect(x - line, y + h - st + line, st, st, P.ink, 1)
    c:rect(x + w - st + line, y + h - st + line, st, st, P.ink, 1)
end

-- Recessed surface (timeline track, meter segments). It is a tint over the panel, not a colour of its own: an opaque
-- light fill would shine through as a row of bars while the panel under it fades.
function H.recess(ctx, x, y, w, h)
    local P = ctx.P
    if ctx.recess_of ~= P then
        local a, b = U.lum(P.paper), U.lum(P.paper2)
        ctx.recess_of = P
        ctx.recess_col = b <= a and '000000' or 'ffffff'
        ctx.recess_op = b <= a and (a > 0 and 1 - b / a or 0) or (b - a) / (255 - a)
    end
    ctx.c:rect(x, y, w, h, ctx.recess_col, ctx.recess_op)
end

-- How many segments a volume meter has: one per `steps[n]` per cent, the finest that needs no more than `most`. All of
-- them divide 100, so 100 % ends exactly on a segment and a wheel notch moves by whole or half ones.
function H.segments(steps, most, other)
    for _, s in ipairs(steps) do
        local n = (S.vol_max or 130) / s
        if n % 1 == 0 and n <= most then return n end
    end
    return other
end

-- One segment of a volume meter filled up to `frac` (0..1), in ink below `red` and in the accent colour above it.
function H.level(ctx, x, y, w, h, frac, red)
    local c, P = ctx.c, ctx.P
    if frac <= 0.02 then return end
    local top, ink = floor(h * frac + 0.5), floor(h * math.min(frac, red) + 0.5)
    c:rect(x, y + h - ink, w, ink, P.ink, 1)
    c:rect(x, y + h - top, w, top - ink, P.accent, 1)
end

-- Button plate: hard shadow, ink that wipes in from the left while the pointer is over it, a press sink, lock-on
-- brackets and a tap ripple. Returns a state table for H.tone (what sits on the plate) and H.plate_end.
-- o = {fill = always inked, enabled, color = ink colour (default P.ink), shadow = false, brackets = false}
-- With flourish=no the plate is the plain v1 one: it fades to ink and nothing else moves.
function H.plate(ctx, id, x, y, w, h, o)
    o = o or {}
    local c, P, px, A = ctx.c, ctx.P, ctx.px, ctx.A
    local enabled = o.enabled ~= false
    local fancy = ctx.o.flourish
    local hov, age = hover_of(ctx, id)
    if not enabled then hov, age = 0, nil end
    local st = {id = id, x = x, y = y, w = w, h = h, k = hov, age = age, enabled = enabled, fancy = fancy,
        color = o.color or P.ink, brackets = o.brackets ~= false, sink = 0}
    local inkw = w
    if fancy then
        local on = enabled and ctx.hover_id == id
        inkw = o.fill and w or w * A.smooth('w:' .. id, on and 1 or 0, on and 15 or 13, nil, not on and 0.15 or nil)
        st.inkw = inkw
        if enabled then st.sink = A.smooth('p:' .. id, (ctx.press_id == id and ctx.hover_id == id) and 1 or 0, 40) end
    else
        st.inv = max(enabled and hov or 0, o.fill and 1 or 0)
    end
    -- the shadow stays put while the plate sinks into it
    if ctx.o.shadows and enabled and hov > 0.01 and o.shadow ~= false then
        local off = px(3) * hov * (1 - st.sink)
        c:rect(x + off, y + off, inkw, h, P.ink, 0.25 * hov)
    end
    if fancy then
        local d = px(2) * st.sink
        if d > 0.05 then c:push_t(d, d); st.pushed = true end
        if inkw > 0.5 then c:rect(x, y, inkw, h, st.color, 1) end
    elseif st.inv > 0.01 then
        c:rect(x, y, w, h, st.color, st.inv)
    end
    return st
end

-- Draw what sits on a plate in the right colour: fn(colour). While the ink is still wiping across, the content is
-- drawn twice: paper coloured over the ink, ink coloured beside it.
function H.tone(ctx, st, fn)
    local P, c = ctx.P, ctx.c
    if not st.fancy then
        fn(U.mix(P.ink, P.paper, st.inv))
        return
    end
    local iw = st.inkw
    if iw <= 0.5 then
        fn(P.ink)
    elseif iw >= st.w - 0.5 then
        fn(P.paper)
    else
        c:clip_push(st.x, st.y, iw, st.h); fn(P.paper); c:clip_pop()
        c:clip_push(st.x + iw, st.y, st.w - iw, st.h); fn(P.ink); c:clip_pop()
    end
end

-- Finish a plate: lock-on brackets, the diamond ripple of a click, and undo the press sink.
function H.plate_end(ctx, st)
    local c, P, px, A = ctx.c, ctx.P, ctx.px, ctx.A
    if st.fancy and st.enabled then
        local k = st.k
        if st.brackets and k > 0.02 then
            local e = px(2.5) + px(5) * (1 - k)           -- the four corners close in on the plate
            c:brackets(st.x - e, st.y - e, st.w + 2 * e, st.h + 2 * e, px(6), ctx.line, P.ink, k)
        end
        local tap = Fx.get('tap')
        if tap and tap.data.id == st.id then
            local p = A.prog(tap.t, 0.5)
            if p > 0 and p < 1 then
                c:clip_push(st.x, st.y, st.w, st.h)
                c:diamond_ring(st.x + st.w / 2, st.y + st.h / 2, st.w * (0.2 + 0.9 * U.ease.out_cubic(p)),
                    ctx.line * 1.5, P.paper, 0.7 * (1 - p))
                c:clip_pop()
            end
        end
    end
    if st.pushed then c:pop_t() end
end

-- Square icon button. o = {on_click, on_wheel, label, fill, active, enabled, extra, icon_scale}
function H.button(ctx, id, x, y, size, icon, o)
    o = o or {}
    local c, px = ctx.c, ctx.px
    local enabled = o.enabled ~= false
    x, y = floor(x + 0.5), floor(y + 0.5)
    local st = H.plate(ctx, id, x, y, size, size, {fill = o.fill, enabled = enabled})
    local ex = o.extra
    if st.fancy and enabled then
        -- the icon plays a short motion of its own when the pointer arrives (icons.lua)
        ex = ex or {}
        ex.k = st.k
        if st.age and st.age < 1.2 then ex.age = st.age; ctx.A.keep_alive() end
    end
    H.tone(ctx, st, function(col)
        Icons.draw(c, icon, x + size / 2, y + size / 2, size * (o.icon_scale or 0.54), col, enabled and 1 or 0.3, ex)
        if o.active then c:rect(floor(x + (size - px(8)) / 2 + 0.5), y + size - px(5), px(8), ctx.line * 2, col, 1) end
    end)
    H.plate_end(ctx, st)
    if enabled then
        c:hit(x, y, size, size, id, {on_click = o.on_click, on_wheel = o.on_wheel, label = o.label})
        if st.k > 0.5 and o.label then ctx.tip = {id = id, text = o.label, x = x + size / 2, y = y} end
    end
end

local function fmt_chapter_at(t)
    local title
    for _, ch in ipairs(S.chapters) do
        if ch.time <= t + 0.001 then title = ch.title else break end
    end
    return title
end
H.chapter_at = fmt_chapter_at

-- Layout ---------------------------------------------------------------------------------------------

function H.layout(ctx)
    local px, W, Hh = ctx.px, ctx.W, ctx.H
    local L = {}
    L.m = px(16)
    L.pad = px(14)
    L.bottom = {x = L.m, w = W - 2 * L.m, h = px(94)}
    L.bottom.y = Hh - L.m - L.bottom.h
    L.top = {x = L.m, y = L.m, w = W - 2 * L.m, h = px(46)}
    L.bs = px(38)
    return L
end

-- Top bar --------------------------------------------------------------------------------------------

local function window_buttons_visible(ctx)
    local mode = ctx.o.window_buttons
    if mode == 'never' then return false end
    if mode == 'always' then return true end
    return (not S.fullscreen) and (mp.get_property_native('border') == false)
end

local tb = {title = nil, t0 = 0, shown = false}     -- the title types itself in; see H.top_bar

function H.top_bar(ctx, L)
    local c, P, px, fs = ctx.c, ctx.P, ctx.px, ctx.fs
    local vis = ctx.vis_top
    if vis <= 0.01 then tb.shown = false; return end
    if not tb.shown then tb.shown, tb.t0 = true, ctx.now end
    local fancy = ctx.o.flourish
    c:push_a(vis)
    c:push_t(0, -(1 - vis) * px(26))
    local t = L.top
    H.panel(ctx, t.x, t.y, t.w, t.h)
    c:hit(t.x, t.y, t.w, t.h, 'top', {window_drag = true})

    -- status block (playing / paused): the icon morphs between the two shapes, and the block blinks to paper for a
    -- moment when the state flips
    local bh = t.h
    local paused = S.pause or S.idle
    local flash = 0
    local pm = Fx.get('pause')
    if fancy and pm then
        flash = 1 - ctx.A.prog(pm.t, 0.45)
        flash = flash * flash
    end
    c:rect(t.x, t.y, bh, bh, U.mix(P.ink, P.paper, flash), 1)
    local icol = U.mix(P.paper, P.ink, flash)
    if S.idle then
        Icons.draw(c, 'diamond', t.x + bh / 2, t.y + bh / 2, bh * 0.26, icol, 1)
    else
        local target = paused and 1 or 0
        Icons.draw(c, 'morph', t.x + bh / 2, t.y + bh / 2, bh * 0.42, icol, 1, {p = fancy and ctx.A.smooth('pp:top', target, 18) or target})
    end

    -- right cluster: window buttons, clock, counter
    local right = t.x + t.w
    if window_buttons_visible(ctx) then
        local bs = bh
        local items = {
            {'win:close', 'close', Act.close, 'CLOSE', true},
            {'win:max', S.maximized and 'restore' or 'max', Act.maximize, S.maximized and 'RESTORE' or 'MAXIMISE'},
            {'win:min', 'min', Act.minimize, 'MINIMISE'},
        }
        for _, it in ipairs(items) do
            right = right - bs
            local id = it[1]
            local st = H.plate(ctx, id, right, t.y, bs, bs, {color = it[5] and P.accent or P.ink, shadow = false, brackets = false})
            local ex
            if st.fancy then
                ex = {k = st.k}
                if st.age and st.age < 1.2 then ex.age = st.age; ctx.A.keep_alive() end
            end
            H.tone(ctx, st, function(col) Icons.draw(c, it[2], right + bs / 2, t.y + bs / 2, bs * 0.46, col, 1, ex) end)
            H.plate_end(ctx, st)
            c:hit(right, t.y, bs, bs, id, {on_click = it[3]})
            if st.k > 0.5 then ctx.tip = {id = id, text = it[4], x = right + bs / 2, y = t.y + bs, below = true} end
        end
        c:rect(right - px(1), t.y + px(10), ctx.line, bh - px(20), P.ink, 0.35)
        right = right - px(14)
    else
        right = right - px(14)
    end

    local small = fs(14)
    local sp = px(1.2)
    if ctx.o.clock then
        local clock = os.date('%H:%M')
        local w = Font.width('medium', clock, small, sp)
        c:text(right, t.y + bh / 2, clock, {font = 'medium', size = small, color = P.ink2, an = 6, sp = sp})
        right = right - w - px(18)
    end
    if S.pl_count > 1 then
        local cnt = string.format('%02d / %02d', S.pl_pos + 1, S.pl_count)
        local w = Font.width('medium', cnt, small, sp)
        c:text(right, t.y + bh / 2, cnt, {font = 'medium', size = small, color = P.ink, an = 6, sp = sp})
        right = right - w - px(18)
    end

    -- title (+ current chapter)
    local tx = t.x + bh + px(16)
    local maxw = right - tx
    local title = S.idle and 'STANDBY' or (S.title ~= '' and S.title or 'UNTITLED')
    local ch = (not S.idle) and fmt_chapter_at(S.pos or 0) or nil
    -- the title types itself in when it changes and whenever the bar appears
    local ops
    if fancy then
        if title ~= tb.title then tb.title, tb.t0 = title, ctx.now end
        local len = U.utf8_len(title)
        local typed = ctx.A.age(tb.t0) * max(55, len / 0.6)     -- characters per second; a long name takes no longer than 0.6 s
        if typed < len + 1 then
            ctx.A.keep_alive()
            ops = function(i) return U.seg(typed, i - 1, i) end
        end
    end
    local tprops = {font = 'medium', size = fs(18), color = P.ink, sp = px(0.4), max_w = maxw, ops = ops}
    if ch and ch ~= '' and maxw > px(200) then
        c:text(tx, t.y + bh / 2 - px(8), title, tprops)
        c:text(tx, t.y + bh / 2 + px(11), string.upper(ch), {font = 'regular', size = fs(12), color = P.mute, sp = px(1.6), max_w = maxw})
    else
        c:text(tx, t.y + bh / 2, title, tprops)
    end
    c:pop_t()
    c:pop_a()
end

-- Keyframe seeks while the handle is dragged, at most one every 50 ms (the last position is never dropped).
function H.drag_seek(scrub)
    local now = mp.get_time()
    if now - (scrub.last_seek or 0) >= 0.05 then
        scrub.last_seek = now
        Act.seek_to(scrub.t, 'absolute+keyframes')
    elseif not scrub.timer then
        scrub.timer = mp.add_timeout(0.05, function()
            scrub.timer = nil
            if scrub.active then
                scrub.last_seek = mp.get_time()
                Act.seek_to(scrub.t, 'absolute+keyframes')
            end
        end)
    end
end

-- Timeline ---------------------------------------------------------------------------------------------

local TICK_STEPS = {1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600, 7200}

local function tick_plan(dur, w, px)
    local want_major = px(72)
    local major = TICK_STEPS[#TICK_STEPS]
    for _, s in ipairs(TICK_STEPS) do
        if s / dur * w >= want_major then major = s; break end
    end
    local minor = major / 5
    if major == 15 then minor = 5 elseif major == 1800 or major == 900 then minor = major / 3 end
    return major, minor
end

-- The ruler under the timeline stays empty from gap0 to gap1.
function H.timeline(ctx, L, x, cy, w, gap0, gap1)
    local c, P, px, fs = ctx.c, ctx.P, ctx.px, ctx.fs
    local dur = S.dur or 0
    local has_dur = dur > 0
    local scrub = ctx.scrub
    local holding = scrub.active or (scrub.hold_until and ctx.now < scrub.hold_until)
    if holding and not scrub.active then ctx.A.keep_alive() end
    local pos = holding and scrub.t or (S.pos or 0)
    if has_dur then pos = U.clamp(pos, 0, dur) end
    local line = ctx.line
    local lab_fs, lab_sp = fs(16.5), px(0.8)
    local sample = (dur >= 3600) and '0:00:00' or '00:00'
    local lw = Font.width('medium', sample, lab_fs, lab_sp) + px(2)
    local rw = Font.width('medium', '-' .. sample, lab_fs, lab_sp) + px(2)

    -- labels
    local elapsed = has_dur and U.time(pos, dur >= 3600) or U.time(S.pos or 0)
    c:text(x, cy, elapsed, {font = 'medium', size = lab_fs, color = P.ink, sp = lab_sp})
    local right_txt = has_dur and ((ctx.show_total and U.time(dur, dur >= 3600)) or ('-' .. U.time(dur - pos, dur >= 3600))) or '--:--'
    c:text(x + w, cy, right_txt, {font = 'medium', size = lab_fs, color = P.ink2, sp = lab_sp, an = 6})
    c:hit(x + w - rw, cy - px(14), rw, px(28), 'tl:total', {on_click = function() ctx.toggle_total() end})

    local x0, x1 = floor(x + lw + px(16) + 0.5), floor(x + w - rw - px(16) + 0.5)       -- whole pixels keep the edges sharp
    local tw = x1 - x0
    if tw < px(40) then return x0, x1 end
    local fancy = ctx.o.flourish
    local tl_hov = hover_of(ctx, 'tl')
    local th = px(8) + (fancy and px(3) * tl_hov or 0)         -- the track thickens while the pointer is over it
    local ty = floor(cy - th / 2 - px(2))
    -- track
    H.recess(ctx, x0, ty, tw, th)
    -- hatch for cached ranges beyond the playhead
    if has_dur and ctx.o.timeline_cache then
        local fx = x0 + tw * (pos / dur)
        for _, r in ipairs(S.cache_ranges) do
            local a = x0 + tw * U.clamp(r[1] / dur, 0, 1)
            local b = x0 + tw * U.clamp(r[2] / dur, 0, 1)
            a = max(a, fx)
            if b - a > 1 then c:hatch(a, ty + line, b - a, th - 2 * line, px(4), max(1, line), P.ink, 0.5) end
        end
    end
    -- progress fill
    local fx = has_dur and (x0 + tw * (pos / dur)) or x0
    if fx > x0 then c:rect(x0, ty, fx - x0, th, P.ink, 1) end
    -- chapter notches in the track and diamonds above it
    if has_dur and ctx.o.timeline_chapters then
        for _, ch in ipairs(S.chapters) do
            if ch.time > 0.5 and ch.time < dur - 0.5 then
                local cx = floor(x0 + tw * (ch.time / dur))       -- notch and diamond share the playhead's centre
                c:rect(cx - line, ty, line * 2, th, P.paper, 1)
                c:diamond(cx, ty - px(8), px(3.5), (ch.time <= pos) and P.ink or P.mute, 1)
            end
        end
    end
    c:frame(x0, ty, tw, th, line, P.ink, 0.95)
    -- ruler
    if has_dur and ctx.o.timeline_ticks then
        local major, minor = tick_plan(dur, tw, px)
        local step_px = minor / dur * tw
        if step_px >= px(4) then
            local every = max(1, floor(major / minor + 0.5))
            local ty0 = ty + th + px(4)
            c:ticks(x0, ty0, tw, step_px, px(3), line, P.ink, 0.55, 1, every, px(7), gap0, gap1)
            -- the ticks near the pointer grow towards it, like a magnifier sliding along the ruler: only the part
            -- below the normal tick is added, so the rest of the ruler stays one cached batch
            local pmx = ctx.mx
            if fancy and tl_hov > 0.01 and pmx then
                local reach = px(90)
                local i0 = max(0, math.ceil((pmx - reach - x0) / step_px))
                local i1 = math.min(floor((pmx + reach - x0) / step_px), floor(tw / step_px + 0.01))
                for i = i0, i1 do
                    local f = 1 - abs(x0 + i * step_px - pmx) / reach
                    local more = px(6) * f * f * tl_hov
                    local tx = floor(x0 + i * step_px + 0.5)
                    if more > 0.5 and not (gap0 and tx >= gap0 and tx <= gap1) then
                        c:rect(tx, ty0 + ((i % every == 0) and px(7) or px(3)), line, more, P.ink, 0.55)
                    end
                end
            end
        end
    end
    -- hover guide
    local mx = ctx.mx
    local over = ctx.hover_id == 'tl' or scrub.active
    if has_dur and over and mx then
        local gx = U.clamp(mx, x0, x1)
        c:dashes(floor(gx), ty - px(16), th + px(34), line, px(3), px(3), P.ink, 0.55, true)
        ctx.tl_hover = {x = gx, t = U.clamp((gx - x0) / tw, 0, 1) * dur, top = ty - px(18)}
    end
    -- playhead
    if has_dur then
        local drag = fancy and ctx.A.smooth('tl:drag', scrub.active and 1 or 0, 30) or 0
        local hw = 2 * (floor(px(9) / 2 + 0.5) + tl_hov * line + drag * 2 * line)     -- the handle swells while it is dragged
        c:rect(floor(fx) - line, ty - px(11), line * 2, th + px(26), P.ink, 1)
        c:rect(floor(fx) - hw / 2, ty - px(20), hw, hw, P.ink, 1)
        c:rect(floor(fx) - hw / 2 + line * 2, ty - px(20) + line * 2, hw - line * 4, hw - line * 4, P.paper, 1)
    end

    -- a click on the timeline sends a diamond ping out from the clicked point
    local tap = Fx.get('tap')
    if fancy and has_dur and tap and tap.data.id == 'tl' and tap.data.x then
        local p = ctx.A.prog(tap.t, 0.55)
        if p > 0 and p < 1 then
            c:diamond_ring(tap.data.x, ty + th / 2, px(5) + px(26) * U.ease.out_cubic(p), line * 1.5, P.ink, 0.6 * (1 - p))
        end
    end

    -- interaction
    local function t_at(px_x)
        return U.clamp((px_x - x0) / tw, 0, 1) * dur
    end
    if has_dur and S.seekable ~= false then
        c:hit(x0 - px(8), cy - px(18), tw + px(16), px(38), 'tl', {
            on_down = function(mx_) scrub.active = true; scrub.t = t_at(mx_); H.drag_seek(scrub) end,
            on_drag = function(mx_) if scrub.active then scrub.t = t_at(mx_); H.drag_seek(scrub) end end,
            on_up = function(mx_)
                if scrub.active then
                    scrub.t = t_at(mx_)
                    scrub.active = false
                    scrub.hold_until = mp.get_time() + 0.4   -- keep showing the target until mpv catches up
                    Act.seek_to(scrub.t, 'absolute+exact')
                end
            end,
            on_wheel = function(dir)
                if ctx.o.timeline_wheel_seek > 0 then Act.seek_by(-dir * ctx.o.timeline_wheel_seek) end
            end,
        })
    end
    return x0, x1
end

-- Controls --------------------------------------------------------------------------------------------------

local function speed_text() return string.format('%.2f\195\151', S.speed or 1) end

-- Control definitions: name -> function(ctx, L) -> {w = px, draw = function(x, cy)} | nil
local CONTROLS = {}

local function simple(name, icon, id, label, click, cond, extra_fn, active_fn, wheel)
    CONTROLS[name] = function(ctx, L)
        if cond and not cond() then return nil end
        return {w = L.bs, draw = function(x, cy)
            H.button(ctx, id, x, cy - L.bs / 2, L.bs, type(icon) == 'function' and icon() or icon, {
                label = type(label) == 'function' and label() or label, on_click = click,
                extra = extra_fn and extra_fn() or nil, active = active_fn and active_fn() or false, on_wheel = wheel,
            })
        end}
    end
end

simple('menu', 'menu', 'btn:menu', 'MENU', function() ctx_menu('main') end)
simple('subtitles', 'subtitles', 'btn:subtitles', 'SUBTITLES', function() ctx_menu('subtitles') end,
    function() return S.n_sub and S.n_sub > 0 end, nil, function() return S.sub ~= nil end)
simple('audio', 'audio', 'btn:audio', 'AUDIO', function() ctx_menu('audio') end, function() return S.n_audio and S.n_audio > 1 end)
simple('video', 'video', 'btn:video', 'VIDEO', function() ctx_menu('video') end, function() return S.n_video and S.n_video > 1 end)
simple('chapters', 'chapters', 'btn:chapters', 'CHAPTERS', function() ctx_menu('chapters') end, function() return #S.chapters > 0 end)
simple('playlist', 'playlist', 'btn:playlist', 'PLAYLIST', function() ctx_menu('playlist') end, function() return S.pl_count > 1 end)
simple('seek_back', 'seek_back', 'btn:seek_back', 'BACK 10 S', function() Act.seek_by(-10) end)
simple('seek_fwd', 'seek_fwd', 'btn:seek_fwd', 'FORWARD 10 S', function() Act.seek_by(10) end)
simple('shuffle', 'shuffle', 'btn:shuffle', 'SHUFFLE', function() Act.shuffle() end, function() return S.pl_count > 1 end,
    nil, function() return S.shuffle end)
simple('ontop', 'pin', 'btn:ontop', 'KEEP ON TOP', function() Act.ontop() end, nil, nil, function() return S.ontop end)
simple('fullscreen', 'fullscreen', 'btn:fullscreen', function() return S.fullscreen and 'EXIT FULLSCREEN' or 'FULLSCREEN' end,
    function() Act.fullscreen() end, nil, function() return {exit = S.fullscreen} end)
simple('loop', 'loop', 'btn:loop', function()
    return S.loop_file and 'LOOP: FILE' or (S.loop_pl and 'LOOP: PLAYLIST' or 'LOOP: OFF')
end, function() Act.loop_cycle() end, nil, function() return {one = S.loop_file} end, function() return S.loop_file or S.loop_pl end)

local function skip_control(name, icon, fn_ok, fn)
    CONTROLS[name] = function(ctx, L)
        local ok = fn_ok()
        return {w = L.bs, draw = function(x, cy)
            H.button(ctx, 'btn:' .. name, x, cy - L.bs / 2, L.bs, icon, {
                label = name == 'prev' and 'PREVIOUS' or 'NEXT', on_click = fn, enabled = ok,
            })
        end}
    end
end
skip_control('prev', 'prev', Act.can_prev, Act.prev)
skip_control('next', 'next', Act.can_next, Act.next)

CONTROLS.play = function(ctx, L)
    local size = ctx.px(46)
    return {w = size, draw = function(x, cy)
        -- the icon is the action on offer (play while paused, pause while playing) and morphs between the two
        local target = (S.pause or S.eof or S.idle) and 0 or 1
        H.button(ctx, 'btn:play', x, cy - size / 2, size, 'morph', {
            fill = true, on_click = function() Act.toggle_pause() end, label = (S.pause or S.eof) and 'PLAY' or 'PAUSE',
            icon_scale = 0.5, extra = {p = ctx.o.flourish and ctx.A.smooth('pp:btn', target, 18) or target},
        })
    end}
end

CONTROLS.speed = function(ctx, L)
    local px, fs, P, c = ctx.px, ctx.fs, ctx.P, ctx.c
    local txt = speed_text()
    local f, sp = fs(16), px(0.6)
    local w = Font.width('medium', '0.00\195\151', f, sp) + px(26)
    return {w = w, draw = function(x, cy)
        local id = 'btn:speed'
        local h = L.bs
        local y = floor(cy - h / 2 + 0.5)
        local st = H.plate(ctx, id, x, y, w, h)
        local changed = math.abs((S.speed or 1) - 1) > 0.001
        H.tone(ctx, st, function(col)
            if col == P.ink and not changed then col = P.ink2 end
            c:text(x + w / 2, cy, txt, {font = 'medium', size = f, color = col, an = 5, sp = sp})
            if changed then c:rect(x + px(8), y + h - px(5), w - px(16), ctx.line * 2, col, 1) end
        end)
        H.plate_end(ctx, st)
        c:hit(x, y, w, h, id, {
            on_click = function() ctx_menu('speed') end,
            on_wheel = function(dir) Act.speed_by(-dir * 0.05) end,
            label = 'SPEED',
        })
        if st.k > 0.5 then ctx.tip = {id = id, text = 'SPEED', x = x + w / 2, y = y} end
    end}
end

CONTROLS.volume = function(ctx, L)
    local px, P, c = ctx.px, ctx.P, ctx.c
    local n, bw, gap = H.segments({10, 20, 25, 50}, 15, 12), px(7), px(3)
    local sw = n * bw + (n - 1) * gap
    local w = L.bs + px(6) + sw
    return {w = w, draw = function(x, cy)
        local level = S.mute and 0 or (S.vol <= 0 and 0 or (S.vol < 34 and 1 or (S.vol < 67 and 2 or 3)))
        H.button(ctx, 'btn:mute', x, cy - L.bs / 2, L.bs, 'volume', {
            label = S.mute and 'UNMUTE' or 'MUTE', on_click = function() Act.mute() end,
            extra = {level = level, muted = S.mute or S.vol <= 0},
            on_wheel = function(dir) Act.volume_by(-dir * ctx.o.volume_step) end,
        })
        local sx = x + L.bs + px(6)
        local vmax = S.vol_max or 130
        local fancy = ctx.o.flourish
        local target = (S.mute and 0 or S.vol / vmax) * n
        local filled = fancy and ctx.A.smooth('vol:fill', target, 20) or target     -- the meter fills and drains smoothly
        local hov = hover_of(ctx, 'vol')
        local bh = px(18)
        for i = 1, n do
            local bx = sx + (i - 1) * (bw + gap)
            local frac = U.clamp(filled - (i - 1), 0, 1)
            local red = U.clamp(100 / vmax * n - (i - 1), 0, 1)         -- the part of this bar above 100 % is red
            -- bars near the pointer rise a little: a soft wave follows the pointer along the slider
            local lift = 0
            if fancy and ctx.mx and hov > 0.01 then
                local d, reach = abs(bx + bw / 2 - ctx.mx), px(52)
                if d < reach then lift = (1 - d / reach) ^ 2 * px(7) * hov end
            end
            local by, bhh = floor(cy - bh / 2 + 0.5) - lift / 2, bh + lift
            H.recess(ctx, bx, by, bw, bhh)
            if fancy then
                H.level(ctx, bx, by, bw, bhh, frac, red)
            elseif frac >= 0.5 then
                c:rect(bx, by, bw, bhh, red < 0.5 and P.accent or P.ink, 1)
            end
            c:frame(bx, by, bw, bhh, ctx.line, P.ink, 0.6 + 0.3 * hov)
        end
        local function vol_at(mx_) return U.clamp((mx_ - sx) / sw, 0, 1) * vmax end
        c:hit(sx - px(4), cy - bh, sw + px(8), bh * 2, 'vol', {
            on_down = function(mx_) Act.volume_set(vol_at(mx_)) end,
            on_drag = function(mx_) Act.volume_set(vol_at(mx_)) end,
            on_wheel = function(dir) Act.volume_by(-dir * ctx.o.volume_step) end,
        })
        c:text(sx + sw + px(10), cy, string.format('%03d', floor(S.vol + 0.5)), {
            font = 'medium', size = ctx.fs(13), color = P.ink2, sp = px(1), an = 4,
        })
    end, w_extra = px(44)}
end

ctx_menu = function(name)
    if H.open_menu then H.open_menu(name) end
end

-- 0..1 build-up of the control row. It follows the bottom panel's target (not its fast fade) over about half a
-- second, so the row can assemble itself control by control; a reversal part-way carries on from where it was.
local casc = {v = 1, v0 = 1, target = nil, t0 = 0}

local function build_progress(ctx)
    local target = ctx.t_bottom or 1
    if target ~= casc.target then
        casc.v0, casc.target, casc.t0 = casc.v, target, ctx.now
    end
    casc.v = casc.v0 + (target - casc.v0) * ctx.A.prog(casc.t0, 0.45)
    return casc.v
end

-- Lay the control row out: a list of the controls with their places (x, w), and the play button among them.
local function arrange(ctx, L, x, w)
    local items, play = {}, nil
    local fixed, spaces = 0, 0
    for _, name in ipairs(ctx.control_names) do
        if name == 'gap' then
            items[#items + 1] = {gap = true, w = ctx.px(10)}
            fixed = fixed + ctx.px(10)
        elseif name == 'space' then
            items[#items + 1] = {space = true, w = 0}
            spaces = spaces + 1
        elseif CONTROLS[name] then
            local it = CONTROLS[name](ctx, L)
            if it then
                it.w = it.w + (it.w_extra or 0)
                items[#items + 1] = it
                if name == 'play' then play = it end
                fixed = fixed + it.w + ctx.px(4)
            end
        end
    end
    -- no gap after the last control: the row ends at the right edge as it starts at the left one
    local tail = items[#items]
    if tail and tail.draw then fixed = fixed - ctx.px(4) end
    local free = max(0, w - fixed)
    local each = spaces > 0 and (free / spaces) or 0
    -- two flexible spaces put what lies between them in the middle of the panel, not in the middle of what the two
    -- sides leave over: the play button stays put when a file has no audio or subtitle button
    local first = each
    if spaces == 2 then
        local part, width = 1, {0, 0, 0}
        for _, it in ipairs(items) do
            if it.space then part = part + 1 else width[part] = width[part] + it.w + (it.gap and 0 or ctx.px(4)) end
        end
        first = U.clamp((w - width[2] + ctx.px(4)) / 2 - width[1], 0, free)
        each = free - first
    end
    local row, cx = {}, x
    for _, it in ipairs(items) do
        if it.space then
            cx = cx + first
            first = each
        elseif it.gap then
            cx = cx + it.w
        else
            it.x, it.fits = floor(cx + 0.5), cx + it.w <= x + w + 1
            row[#row + 1] = it
            cx = cx + it.w + ctx.px(4)
        end
    end
    return row, play and play.fits and play or nil
end

function H.controls(ctx, row, cy)
    local c = ctx.c
    local build = ctx.o.flourish and build_progress(ctx) or 1
    for i, it in ipairs(row) do
        if it.fits then
            -- each control rises into place a little after the one before it (and leaves in reverse order);
            -- its hit region exists from the first frame
            local vi = 1
            if build < 1 then
                local from = (i - 1) / #row * 0.5
                vi = U.ease.out_cubic(U.seg(build, from, from + 0.5))
            end
            if vi < 1 then
                c:push_a(vi)
                c:push_t(0, (1 - vi) * ctx.px(8))
                it.draw(it.x, cy)
                c:pop_t()
                c:pop_a()
            else
                it.draw(it.x, cy)
            end
        end
    end
end

-- Bottom panel ------------------------------------------------------------------------------------------------

function H.bottom_panel(ctx, L)
    local c, px = ctx.c, ctx.px
    local vis = ctx.vis_bottom
    if vis <= 0.01 then return end
    c:push_a(vis)
    c:push_t(0, (1 - vis) * px(30))
    local b = L.bottom
    H.panel(ctx, b.x, b.y, b.w, b.h)
    c:hit(b.x, b.y, b.w, b.h, 'bottom', {})
    local ix, iw = b.x + L.pad + px(6), b.w - 2 * (L.pad + px(6))
    local row1 = b.y + L.pad + px(14)
    local row2 = b.y + b.h - L.pad - px(20)
    -- the play button is the tallest control: ticks above it would stand on it and touch its corner marks
    local row, play = arrange(ctx, L, ix, iw)
    H.timeline(ctx, L, ix, row1, iw, play and play.x - px(8), play and play.x + play.w + px(8))
    H.controls(ctx, row, row2)
    ctx.bottom_top = b.y
    c:pop_t()
    c:pop_a()
end

-- Thin progress line at the bottom edge while the HUD is hidden.
function H.progress_line(ctx, L)
    local c, P, px = ctx.c, ctx.P, ctx.px
    local a = ctx.prog_vis
    if a <= 0.01 or not S.dur or S.dur <= 0 then return end
    local h = px(3)
    local y = ctx.H - h
    c:push_a(a)
    c:rect(0, y, ctx.W, h, P.paper, 0.55)
    c:rect(0, y, ctx.W * U.clamp((S.pos or 0) / S.dur, 0, 1), h, P.ink, 1)
    c:rect(0, y - ctx.line, ctx.W, ctx.line, P.paper, 0.7)
    c:pop_a()
end

return H
