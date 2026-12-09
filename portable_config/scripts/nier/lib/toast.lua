-- nier/lib/toast.lua - small notifications (volume, speed, track changes, toggles) in the same panel language.
local U = require('lib/util')
local Font = require('lib/font')
local Icons = require('lib/icons')
local HUD = require('lib/hud')

local Toast = {}

local floor, max, min = math.floor, math.max, math.min
local upper = string.upper

local slots = {}       -- key -> {title, text, bar, icon, until_, born, order}
local counter = 0

-- key: one toast per key, showing again updates it in place.
-- o: {text = right-hand value, num = the same value as a number (it then counts up and down instead of jumping),
--     bar = 0..1 (segmented meter), bar_hot = 0..1 (where the meter turns red), icon, dur}
function Toast.show(key, title, o)
    o = o or {}
    local now = mp.get_time()
    local s = slots[key]
    if not s then
        counter = counter + 1
        s = {born = now, order = counter}
        slots[key] = s
    elseif s.text ~= nil and o.text ~= nil and s.text ~= o.text and o.num == nil then
        s.prev_text, s.text_t0 = s.text, now          -- the old value rolls out, the new one rolls in
    end
    s.title, s.text, s.num, s.bar, s.bar_hot, s.icon = title, o.text, o.num, o.bar, o.bar_hot, o.icon
    s.until_ = now + (o.dur or 1.7)
end

function Toast.volume(S)
    local vol_max = S.vol_max or 130
    if S.mute then
        Toast.show('volume', 'Volume', {text = 'MUTED', bar = 0, icon = 'volume', dur = 1.4})
    else
        Toast.show('volume', 'Volume', {text = string.format('%d', floor(S.vol + 0.5)), num = S.vol, bar = S.vol / vol_max,
            bar_hot = 100 / vol_max, icon = 'volume', dur = 1.4})
    end
end

-- Earliest moment a toast needs a frame (to start fading out); nil when none is showing.
function Toast.deadline()
    local d
    for _, s in pairs(slots) do
        if not d or s.until_ < d then d = s.until_ end
    end
    return d
end

function Toast.active() return next(slots) ~= nil end

function Toast.draw(ctx)
    if next(slots) == nil then return end
    local c, P, px, fs, line, A = ctx.c, ctx.P, ctx.px, ctx.fs, ctx.line, ctx.A
    local list = {}
    for key, s in pairs(slots) do list[#list + 1] = {key = key, s = s} end
    table.sort(list, function(a, b) return a.s.order < b.s.order end)

    local y = px(16) + px(46) + px(14)
    for _, e in ipairs(list) do
        local key, s = e.key, e.s
        local alive = ctx.now < s.until_
        local a = A.smooth('toast:a:' .. key, alive and 1 or 0, alive and 16 or 12, 0)
        if not alive and a < 0.02 then
            slots[key] = nil
        else
            local h = s.bar and px(62) or px(46)
            local tsz, vsz = fs(12.5), fs(17)
            local tsp = px(2.4)
            local title = upper(s.title or '')
            local tw = Font.width('semibold', title, tsz, tsp)
            local vw = s.text and Font.width('medium', s.text, vsz, px(0.6)) or 0
            local w = max(px(300), px(46) + px(18) + tw + px(30) + vw + px(20))
            w = min(w, ctx.W - px(32))
            local x = floor((ctx.W - w) / 2)
            local ty = A.smooth('toast:y:' .. key, y, 16, y)
            local slide = (1 - a) * -px(18)
            local top = ty + slide
            if a > 0.01 then
                local fancy = ctx.o.flourish
                -- first appearance: the panel unfolds to the right out of the icon block, whose icon pops in
                local unf = fancy and U.ease.out_cubic(A.prog(s.born, 0.3)) or 1
                local we = unf < 1 and max(px(46), w * unf) or w
                local pop = fancy and U.ease.out_back(A.prog(s.born, 0.34, 0.06)) or 1
                c:push_a(a)
                HUD.panel(ctx, x, top, we, h, {grid = false})
                c:rect(x, top, px(46), h, P.ink, 1)
                Icons.draw(c, s.icon or 'info', x + px(23), top + h / 2, px(22) * pop, P.paper, 1)
                if unf < 1 then c:clip_push(x, top, we, h) end
                local lx = x + px(46) + px(18)
                local row_y = s.bar and (top + px(20)) or (top + h / 2)
                c:text(lx, row_y, title, {font = 'semibold', size = tsz, color = P.ink, sp = tsp})
                if s.text then
                    local vx = x + w - px(18)
                    local vtext = s.text
                    if fancy and s.num then
                        -- numbers count up and down towards the new value
                        vtext = string.format('%d', floor(A.smooth('toast:n:' .. key, s.num, 20, s.num) + 0.5))
                    end
                    local vp = (fancy and s.prev_text) and A.prog(s.text_t0, 0.22) or 1
                    if vp < 1 then
                        -- a changed value rolls: the old one slides up and out while the new one rises in
                        local re = U.ease.out_cubic(vp)
                        c:clip_push(x, row_y - px(13), w, px(26))
                        c:text(vx, row_y - px(13) * re, s.prev_text, {font = 'medium', size = vsz, color = P.ink, sp = px(0.6), an = 6, op = 1 - re})
                        c:text(vx, row_y + px(13) * (1 - re), vtext, {font = 'medium', size = vsz, color = P.ink, sp = px(0.6), an = 6, op = re})
                        c:clip_pop()
                    else
                        c:text(vx, row_y, vtext, {font = 'medium', size = vsz, color = P.ink, sp = px(0.6), an = 6})
                    end
                end
                if s.bar then
                    local bx, bw_total = lx, w - (px(46) + px(18)) - px(20)
                    local n = 24
                    local gap = px(2.5)
                    local bw = (bw_total - gap * (n - 1)) / n
                    local by, bh = top + h - px(24), px(11)
                    local level = fancy and A.smooth('toast:b:' .. key, s.bar, 18, s.bar) or s.bar    -- the meter slides
                    for i = 0, n - 1 do
                        local frac = U.clamp(level * n - i, 0, 1)
                        local hot = s.bar_hot and ((i + 1) / n) > s.bar_hot + 0.001
                        local seg_x = bx + i * (bw + gap)
                        c:rect(seg_x, by, bw, bh, P.paper2, 1)
                        if fancy then
                            if frac > 0.02 then c:rect(seg_x, by + bh * (1 - frac), bw, bh * frac, hot and P.accent or P.ink, 1) end
                        elseif frac >= 0.5 then
                            c:rect(seg_x, by, bw, bh, hot and P.accent or P.ink, 1)
                        end
                        c:frame(seg_x, by, bw, bh, line, P.ink, 0.35)
                    end
                    if fancy and level > 0.004 and level < 0.999 then
                        -- a small cap rides on the leading segment
                        local i = floor(level * n)
                        local hot = s.bar_hot and ((i + 1) / n) > s.bar_hot + 0.001
                        c:rect(bx + i * (bw + gap), by - px(5), bw, px(3), hot and P.accent or P.ink, 1)
                    end
                end
                if unf < 1 then c:clip_pop() end
                c:pop_a()
            end
            y = y + h + px(10)
        end
    end
    if next(slots) ~= nil then
        -- keep frames coming while something animates; otherwise wake up when the first toast expires
        for _, s in pairs(slots) do
            if ctx.now >= s.until_ then A.keep_alive() end
        end
    end
end

return Toast
