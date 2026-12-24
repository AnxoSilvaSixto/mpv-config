-- nier/lib/gfx.lua - immediate-mode canvas that emits ASS events (vector shapes + text) and collects hit regions.
-- One Canvas is built per frame; shapes with identical colour/opacity/clip are merged into a single event.
local U = require('lib/util')
local Font = require('lib/font')

local G = {}
G.__index = G

local floor, fmt, abs = math.floor, string.format, math.abs
local concat = table.concat

-- colour 'rrggbb' -> ASS 'BBGGRR'
local color_cache = {}
local function bgr(hex)
    local c = color_cache[hex]
    if not c then
        c = (hex:sub(5, 6) .. hex:sub(3, 4) .. hex:sub(1, 2)):upper()
        color_cache[hex] = c
    end
    return c
end

-- opacity 0..1 -> ASS alpha 'XX' (00 opaque, FF transparent)
local alpha_cache = {}
local function alpha(op)
    if op == nil or op >= 1 then return '00' end
    if op <= 0 or op ~= op then return 'FF' end     -- NaN (a broken animation value) draws nothing instead of raising in %02X
    local a = floor((1 - op) * 255 + 0.5)
    local s = alpha_cache[a]
    if not s then s = fmt('%02X', a); alpha_cache[a] = s end
    return s
end

local function n(v)
    local r = floor(v + 0.5)
    if abs(v - r) < 0.005 then return fmt('%d', r) end
    return fmt('%.2f', v)
end

G.bgr, G.alpha, G.n = bgr, alpha, n

function G.new(w, h)
    return setmetatable({w = w, h = h, out = {}, count = 0, hits = {}, batch = nil, clip = '', clip_stack = {},
        tx = 0, ty = 0, mul = 1, t_stack = {}, mul_stack = {}, cliprect = nil}, G)
end

local function push(self, s)
    local c = self.count + 1
    self.count = c
    self.out[c] = s
end

function G:flush()
    local b = self.batch
    if b then
        for i = 1, #b do push(self, b.head .. concat(b[i].parts, ' ') .. '{\\p0}') end
        self.batch = nil
    end
end

-- Append a drawing command string with the box x0,y0,x1,y1 to the current batch (starting a new batch when the style
-- changes). libass fills a bitmap for the whole box of a drawing and mpv copies all of them again for every changed
-- frame, so the four thin sides of a frame in one drawing cost as much as a filled panel. Shapes far apart therefore
-- become drawings of their own. Boxes that overlap stay together, because translucent colour would add up where shapes
-- cross, and so do boxes with a common side, because a seam would show there while they move by fractions of a pixel.
-- The translation of push_t() is not part of the numbers but goes into \pos: while a bar slides its drawings stay the
-- same, libass finds their bitmaps in its cache, and all parts move by the same fraction of a pixel.
local WASTE = 30000        -- this many empty pixels cost about as much as one more drawing

function G:path(col, op, d, extra, x0, y0, x1, y1)
    op = (op or 1) * self.mul
    if op <= 0.004 then return end
    local key = col .. '|' .. op .. '|' .. self.tx .. '|' .. self.ty .. '|' .. self.clip .. (extra or '')
    local b = self.batch
    if not b or b.key ~= key then
        self:flush()
        b = {
            key = key,
            head = fmt('{\\an7\\pos(%s,%s)\\bord0\\shad0\\3a&HFF&\\4a&HFF&\\1c&H%s&\\1a&H%s&%s%s\\p1}', n(self.tx), n(self.ty),
                bgr(col), alpha(op), self.clip, extra or ''),
        }
        self.batch = b
    end
    local home, near, waste = nil, nil, WASTE
    local area = (x1 - x0) * (y1 - y0)
    for i = #b, 1, -1 do
        local g = b[i]
        local ux0, uy0 = x0 < g.x0 and x0 or g.x0, y0 < g.y0 and y0 or g.y0
        local ux1, uy1 = x1 > g.x1 and x1 or g.x1, y1 > g.y1 and y1 or g.y1
        local ox, oy = (x1 < g.x1 and x1 or g.x1) - (x0 > g.x0 and x0 or g.x0), (y1 < g.y1 and y1 or g.y1) - (y0 > g.y0 and y0 or g.y0)
        if ox > 0 and oy > 0 or ox > -1 and oy > -1 and (ox > 8 or oy > 8) then
            if home then                                             -- the shape joins two drawings into one
                for k = 1, #home.parts do g.parts[#g.parts + 1] = home.parts[k] end
                if home.x0 < ux0 then ux0 = home.x0 end
                if home.y0 < uy0 then uy0 = home.y0 end
                if home.x1 > ux1 then ux1 = home.x1 end
                if home.y1 > uy1 then uy1 = home.y1 end
                table.remove(b, home.i)
            end
            g.x0, g.y0, g.x1, g.y1, g.i = ux0, uy0, ux1, uy1, i
            home = g
        elseif not home then
            local w = (ux1 - ux0) * (uy1 - uy0) - (g.x1 - g.x0) * (g.y1 - g.y0) - area
            if w < waste then near, waste = g, w end
        end
    end
    if not home and near then
        home = near
        if x0 < home.x0 then home.x0 = x0 end
        if y0 < home.y0 then home.y0 = y0 end
        if x1 > home.x1 then home.x1 = x1 end
        if y1 > home.y1 then home.y1 = y1 end
    end
    if home then home.parts[#home.parts + 1] = d else b[#b + 1] = {parts = {d}, x0 = x0, y0 = y0, x1 = x1, y1 = y1} end
end

-- Scopes -------------------------------------------------------------------------------------------

-- Translate everything drawn until pop_t() (also moves hit regions and clips).
function G:push_t(dx, dy)
    local st = self.t_stack
    st[#st + 1] = {self.tx, self.ty}
    self.tx, self.ty = self.tx + dx, self.ty + dy
end

function G:pop_t()
    local st = self.t_stack
    local t = st[#st]
    st[#st] = nil
    if t then self.tx, self.ty = t[1], t[2] end
end

-- Multiply the opacity of everything drawn until pop_a().
function G:push_a(m)
    local st = self.mul_stack
    st[#st + 1] = self.mul
    self.mul = self.mul * m
end

function G:pop_a()
    local st = self.mul_stack
    self.mul = st[#st] or 1
    st[#st] = nil
end

-- Clipping ---------------------------------------------------------------------------------------

function G:clip_push(x, y, w, h)
    self:flush()
    local st = self.clip_stack
    st[#st + 1] = {self.clip, self.cliprect}
    x, y = x + self.tx, y + self.ty
    local x1, y1 = x + w, y + h
    local r = self.cliprect          -- nested clips intersect
    if r then
        if x < r[1] then x = r[1] end
        if y < r[2] then y = r[2] end
        if x1 > r[3] then x1 = r[3] end
        if y1 > r[4] then y1 = r[4] end
        if x1 < x then x1 = x end
        if y1 < y then y1 = y end
    end
    self.cliprect = {x, y, x1, y1}
    self.clip = fmt('\\clip(%s,%s,%s,%s)', n(x), n(y), n(x1), n(y1))
end

function G:clip_pop()
    self:flush()
    local st = self.clip_stack
    local top = st[#st]
    st[#st] = nil
    if top then self.clip, self.cliprect = top[1], top[2] else self.clip, self.cliprect = '', nil end
end

-- Primitives -------------------------------------------------------------------------------------

function G:rect(x, y, w, h, col, op, extra)
    if w <= 0 or h <= 0 then return end
    local x2, y2 = x + w, y + h
    self:path(col, op, fmt('m %s %s l %s %s %s %s %s %s', n(x), n(y), n(x2), n(y), n(x2), n(y2), n(x), n(y2)), extra, x, y, x2, y2)
end

function G:poly(points, col, op, extra)
    local d = {}
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for i = 1, #points, 2 do
        local x, y = points[i], points[i + 1]
        d[#d + 1] = (i == 1 and 'm ' or (i == 3 and 'l ' or '')) .. n(x) .. ' ' .. n(y)
        if x < x0 then x0 = x end
        if x > x1 then x1 = x end
        if y < y0 then y0 = y end
        if y > y1 then y1 = y end
    end
    self:path(col, op, concat(d, ' '), extra, x0, y0, x1, y1)
end

function G:frame(x, y, w, h, t, col, op)
    if w <= 0 or h <= 0 then return end
    t = math.min(t, w / 2, h / 2)
    self:rect(x, y, w, t, col, op)
    self:rect(x, y + h - t, w, t, col, op)
    self:rect(x, y + t, t, h - 2 * t, col, op)
    self:rect(x + w - t, y + t, t, h - 2 * t, col, op)
end

-- Straight line of thickness t between two points (butt caps). Its corners go clockwise like those of rect() and
-- diamond(): shapes of one colour are merged into one drawing, and where two of them overlap in opposite directions the
-- non-zero fill rule leaves a hole.
function G:line(x1, y1, x2, y2, t, col, op)
    local dx, dy = x2 - x1, y2 - y1
    local len = (dx * dx + dy * dy) ^ 0.5
    if len < 0.01 then return end
    local nx, ny = -dy / len * t / 2, dx / len * t / 2
    self:poly({x1 - nx, y1 - ny, x2 - nx, y2 - ny, x2 + nx, y2 + ny, x1 + nx, y1 + ny}, col, op)
end

function G:hline(x, y, w, t, col, op) self:rect(x, y, w, t, col, op) end
function G:vline(x, y, h, t, col, op) self:rect(x, y, t, h, col, op) end

function G:diamond(cx, cy, r, col, op)
    self:poly({cx, cy - r, cx + r, cy, cx, cy + r, cx - r, cy}, col, op)
end

-- Diamond outline: outer radius r (to the corners), stroke width t. The inner diamond winds the other way, which
-- cuts the hole under the non-zero fill rule (same trick as the vignette).
function G:diamond_ring(cx, cy, r, t, col, op)
    if r <= 0.5 or t <= 0 then return end
    local ri = r - t * 1.4142
    local d = fmt('m %s %s l %s %s %s %s %s %s', n(cx), n(cy - r), n(cx + r), n(cy), n(cx), n(cy + r), n(cx - r), n(cy))
    if ri > 0.3 then
        d = d .. fmt(' m %s %s l %s %s %s %s %s %s', n(cx), n(cy - ri), n(cx - ri), n(cy), n(cx), n(cy + ri), n(cx + ri), n(cy))
    end
    self:path(col, op, d, nil, cx - r, cy - r, cx + r, cy + r)
end

-- Dashed horizontal / vertical line
function G:dashes(x, y, len, t, dash, gap, col, op, vertical)
    local pos = 0
    while pos < len do
        local d = math.min(dash, len - pos)
        if vertical then self:rect(x, y + pos, t, d, col, op) else self:rect(x + pos, y, d, t, col, op) end
        pos = pos + dash + gap
    end
end

-- Evenly spaced tick marks along a horizontal line, none from gap0 to gap1. dir = 1 ticks grow downward, -1 upward.
function G:ticks(x, y, w, step, len, t, col, op, dir, long_every, long_len, gap0, gap1)
    local i = 0
    local pos = 0
    while pos <= w + 0.01 do
        local l = len
        if long_every and long_every > 0 and i % long_every == 0 then l = long_len or len * 2 end
        local tx = math.floor(x + pos + 0.5)         -- between two pixels a hairline would come out wider and paler
        if not (gap0 and tx >= gap0 and tx <= gap1) then
            if dir < 0 then self:rect(tx, y - l, t, l, col, op) else self:rect(tx, y, t, l, col, op) end
        end
        i = i + 1
        pos = i * step
    end
end

-- Corner brackets around a rectangle (len = arm length)
function G:brackets(x, y, w, h, len, t, col, op)
    len = math.min(len, w / 2, h / 2)
    self:rect(x, y, len, t, col, op); self:rect(x, y, t, len, col, op)
    self:rect(x + w - len, y, len, t, col, op); self:rect(x + w - t, y, t, len, col, op)
    self:rect(x, y + h - t, len, t, col, op); self:rect(x, y + h - len, t, len, col, op)
    self:rect(x + w - len, y + h - t, len, t, col, op); self:rect(x + w - t, y + h - len, t, len, col, op)
end

-- Evenly spaced orthogonal grid. The drawing string is cached per geometry (the grid never changes).
local grid_cache, grid_count = {}, 0
function G:grid(x, y, w, h, step, t, col, op, ox, oy)
    if w <= 0 or h <= 0 then return end
    ox, oy = ox or 0, oy or 0
    local key = fmt('%s|%s|%s|%s|%s|%s|%s|%s', n(x), n(y), n(w), n(h), n(step), n(t), n(ox), n(oy))
    local d = grid_cache[key]
    if not d then
        local parts = {}
        local gx = x + (ox % step)
        while gx < x + w do
            parts[#parts + 1] = fmt('m %s %s l %s %s %s %s %s %s', n(gx), n(y), n(gx + t), n(y), n(gx + t), n(y + h), n(gx), n(y + h))
            gx = gx + step
        end
        local gy = y + (oy % step)
        while gy < y + h do
            parts[#parts + 1] = fmt('m %s %s l %s %s %s %s %s %s', n(x), n(gy), n(x + w), n(gy), n(x + w), n(gy + t), n(x), n(gy + t))
            gy = gy + step
        end
        d = concat(parts, ' ')
        if grid_count > 48 then grid_cache, grid_count = {}, 0 end
        grid_cache[key] = d
        grid_count = grid_count + 1
    end
    self:path(col, op, d, nil, x, y, x + w, y + h)
end

-- Fine horizontal scanlines (CRT / paper-grain texture). Cached per geometry like the grid.
local scan_cache, scan_count = {}, 0
function G:scan(x, y, w, h, step, t, col, op)
    if w <= 0 or h <= 0 then return end
    local key = fmt('%s|%s|%s|%s|%s|%s', n(x), n(y), n(w), n(h), n(step), n(t))
    local d = scan_cache[key]
    if not d then
        local parts = {}
        local gy = y + step / 2
        while gy < y + h do
            parts[#parts + 1] = fmt('m %s %s l %s %s %s %s %s %s', n(x), n(gy), n(x + w), n(gy), n(x + w), n(gy + t), n(x), n(gy + t))
            gy = gy + step
        end
        d = concat(parts, ' ')
        if scan_count > 48 then scan_cache, scan_count = {}, 0 end
        scan_cache[key] = d
        scan_count = scan_count + 1
    end
    self:path(col, op, d, nil, x, y, x + w, y + h)
end

-- 45 degree hatch clipped to a rectangle (strip thickness measured horizontally).
function G:hatch(x, y, w, h, step, t, col, op, offset)
    if w <= 0 or h <= 0 then return end
    self:clip_push(x, y, w, h)
    local k = -h - (offset or 0) % step
    while k < w do
        local x0 = x + k
        self:poly({x0, y + h, x0 + t, y + h, x0 + h + t, y, x0 + h, y}, col, op)
        k = k + step
    end
    self:clip_pop()
end

-- Raw drawing (icons): d is an ASS path in a unit box scaled by `scale`, anchored at x,y.
-- Soft darkening towards the edges: one blurred frame-shaped polygon (outer rectangle minus an inner one).
-- libass caches the blurred bitmap, so only the first frame after a size change pays for the blur.
function G:vignette(x, y, w, h, strength, col)
    if strength <= 0.004 then return end
    local short = w < h and w or h
    local inset, blur = short * 0.11, short * 0.085
    local x0, y0 = x, y
    local x1, y1 = x0 + w, y0 + h
    local bleed = blur * 2.5
    local d = fmt('m %s %s l %s %s %s %s %s %s m %s %s l %s %s %s %s %s %s',
        n(x0 - bleed), n(y0 - bleed), n(x1 + bleed), n(y0 - bleed), n(x1 + bleed), n(y1 + bleed), n(x0 - bleed), n(y1 + bleed),
        n(x0 + inset), n(y0 + inset), n(x0 + inset), n(y1 - inset), n(x1 - inset), n(y1 - inset), n(x1 - inset), n(y0 + inset))
    self:path(col or '000000', strength, d, fmt('\\blur%s', n(blur)), x0, y0, x1, y1)
    self:flush()
end

function G:shape(x, y, d, col, op, scale)
    op = (op or 1) * self.mul
    if op <= 0.004 then return end
    x, y = x + self.tx, y + self.ty
    self:flush()
    local pre = scale and scale ~= 1 and fmt('\\fscx%s\\fscy%s', n(scale * 100), n(scale * 100)) or ''
    push(self, fmt('{\\an7\\pos(%s,%s)\\bord0\\shad0\\3a&HFF&\\4a&HFF&\\1c&H%s&\\1a&H%s&%s%s\\p1}%s{\\p0}',
        n(x), n(y), bgr(col), alpha(op), self.clip, pre, d))
end

-- Text -------------------------------------------------------------------------------------------

-- Escaped text with its own opacity per character (typewriter and flicker reveals). ops(i) gives 0..1 for the i-th
-- character; `op` is the opacity of the whole text. An alpha override is only written where the value changes, and
-- hidden characters keep their place, so the layout does not move while the text appears.
local function ops_text(str, ops, op)
    local parts, last, i = {}, nil, 0
    for _, pos, len in U.utf8(str) do
        i = i + 1
        local v = U.num(ops(i), 1)
        if v < 0 then v = 0 elseif v > 1 then v = 1 end
        local a = alpha(op * v)
        if a ~= last then
            parts[#parts + 1] = '{\\1a&H' .. a .. '&}'
            last = a
        end
        parts[#parts + 1] = U.ass_escape(str:sub(pos, pos + len - 1))
    end
    return concat(parts)
end

-- o: font key (light|regular|medium|semibold), size (px), color, op, an (ASS alignment, default 4 = left/middle),
--    sp (letter spacing px), valign ('cap'|'x'|'mixed'|false), max_w (ellipsise), blur,
--    narrow (0..1: a text that is only this much too long for max_w gets narrower letters instead of an ellipsis),
--    ops (function(i) -> 0..1: opacity of the i-th character)
-- Returns the drawn width (px).
function G:text(x, y, str, o)
    if not str or str == '' then return 0 end
    local font = o.font or 'regular'
    local fs = o.size
    local sp = o.sp or 0
    local an = o.an or 4
    local scale = 1
    if o.max_w then
        local full = o.narrow and Font.width(font, str, fs, sp) or 0
        if full > o.max_w and full * o.narrow <= o.max_w then scale = o.max_w / full
        else str = Font.fit(font, str, fs, o.max_w, sp) end
    end
    local w = Font.width(font, str, fs, sp) * scale
    local op = (o.op or 1) * self.mul
    if op <= 0.004 then return w end
    x, y = x + self.tx, y + self.ty
    -- libass adds the letter spacing after every glyph, the last one included: compensate so that
    -- centred / right aligned text sits where the caller asked
    if sp ~= 0 then
        local col = (an - 1) % 3
        if col == 1 then x = x + sp / 2 elseif col == 2 then x = x + sp end
    end
    local yy = y
    if an >= 4 and an <= 6 and o.valign ~= false then yy = y + Font.valign(font, o.valign or 'cap') * fs end
    self:flush()
    push(self, fmt('{\\an%d\\pos(%s,%s)\\fn%s\\fs%s\\b0\\i0\\q2\\bord0\\shad0\\3a&HFF&\\4a&HFF&\\1c&H%s&\\1a&H%s&\\fsp%s%s%s}%s',
        an, n(x), n(yy), Font.family(font), n(fs), bgr(o.color), alpha(op), n(sp), self.clip,
        (scale < 1 and fmt('\\fscx%s', n(scale * 100)) or '') .. (o.blur and fmt('\\blur%s', n(o.blur)) or ''),
        o.ops and ops_text(str, o.ops, op) or U.ass_escape(str)))
    return w
end

-- Greedy word wrap into lines of at most max_w px (CJK breaks anywhere). Returns list of lines.
function G.wrap(font, str, fs, max_w, sp, max_lines)
    local lines = {}
    if not str or str == '' then return lines end
    for para in (str .. '\n'):gmatch('(.-)\n') do
        local line, line_w = '', 0
        local word, word_w = '', 0
        local space_w = Font.width(font, ' ', fs, sp)
        local function flush_word()
            if word == '' then return end
            if line == '' then
                line, line_w = word, word_w
            elseif line_w + space_w + word_w <= max_w then
                line, line_w = line .. ' ' .. word, line_w + space_w + word_w
            else
                lines[#lines + 1] = line
                line, line_w = word, word_w
            end
            word, word_w = '', 0
        end
        for cp, pos, len in U.utf8(para) do
            local ch = para:sub(pos, pos + len - 1)
            if ch == ' ' then
                flush_word()
            else
                local cw = Font.width(font, ch, fs, sp)
                if cp >= 0x2E80 then   -- wide characters may break anywhere
                    flush_word()
                    if line ~= '' and line_w + cw > max_w then
                        lines[#lines + 1] = line; line, line_w = '', 0
                    end
                    line, line_w = line .. ch, line_w + cw
                else
                    if word_w + cw > max_w and word ~= '' then   -- very long word: hard break
                        flush_word()
                        if line ~= '' then lines[#lines + 1] = line; line, line_w = '', 0 end
                    end
                    word, word_w = word .. ch, word_w + cw
                end
            end
        end
        flush_word()
        lines[#lines + 1] = line
    end
    if max_lines and #lines > max_lines then
        local cut = {}
        for i = 1, max_lines do cut[i] = lines[i] end
        -- the last visible line is re-fitted together with the next one so an ellipsis is guaranteed
        cut[max_lines] = (Font.fit(font, lines[max_lines] .. ' ' .. lines[max_lines + 1], fs, max_w, sp))
        lines = cut
    end
    return lines
end

-- Interaction regions ----------------------------------------------------------------------------

-- Register a hit region (later registrations are on top). `id` identifies the control; `props` is free-form.
function G:hit(x, y, w, h, id, props)
    local hits = self.hits
    x, y = x + self.tx, y + self.ty
    local x1, y1 = x + w, y + h
    local r = self.cliprect          -- a region is only interactive where it is visible
    if r then
        if x < r[1] then x = r[1] end
        if y < r[2] then y = r[2] end
        if x1 > r[3] then x1 = r[3] end
        if y1 > r[4] then y1 = r[4] end
        if x1 <= x or y1 <= y then return end
    end
    hits[#hits + 1] = {x0 = x, y0 = y, x1 = x1, y1 = y1, id = id, p = props or {}}
end

function G:finish()
    self:flush()
    return concat(self.out, '\n')
end

return G
