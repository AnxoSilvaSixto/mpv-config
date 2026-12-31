-- plate.lua - a card in nier's look for the two prompts of this folder ("Up next" and "Skip").
-- Positions are those of a 1920x1080 picture; edges land on whole pixels of the window. The colours are the ones nier
-- gives mpv's own messages, so a card follows the theme in use.
local M = {}

-- "#AARRGGBB" of an mpv option as ASS "BBGGRR"; the fallback is used while nier does not style mpv's messages
local function colour(option, fallback)
    local a, r, g, b = mp.get_property(option, ""):match("^#(%x%x)(%x%x)(%x%x)(%x%x)$")
    if not a or a == "00" then r, g, b = fallback:match("^(%x%x)(%x%x)(%x%x)$") end
    return b .. g .. r
end

local function text(x, y, align, font, size, spacing, col, str)
    str = str:gsub("\\", "\\\239\187\191"):gsub("[{}]", "\\%0")
    return ("{\\rDefault\\an%d\\pos(%g,%g)\\bord0\\shad0\\q2\\fn%s\\fs%g\\fsp%g\\1c&H%s&}%s\n"):format(align, x, y, font, size, spacing, col, str)
end

-- Breaks a text into at most `rows` lines of `width`; the last one ends in an ellipsis if the text goes on. mpv itself
-- measures the lines, so every script fills the card. Call it once for a text, not for every frame.
local probe = mp.create_osd_overlay("ass-events")
probe.res_x, probe.res_y, probe.hidden, probe.compute_bounds = 1920, 1080, true, true

function M.wrap(str, font, size, width, rows)
    local function fits(s)
        probe.data = text(0, 0, 7, font, size, 0.3, "FFFFFF", s)
        local r = probe:update()
        return not (r and r.x1) or r.x1 - r.x0 <= width
    end
    local lines = {}
    while str ~= "" and #lines < rows do
        if fits(str) then lines[#lines + 1] = str; break end
        local more = #lines == rows - 1 and "…" or ""
        local ends = {}                                         -- last byte of each character
        for at, c in str:gmatch("()([^\128-\191][\128-\191]*)") do ends[#ends + 1] = at + #c - 1 end
        local lo, hi = 1, math.max(1, #ends - 1)
        while lo < hi do
            local mid = math.ceil((lo + hi) / 2)
            if fits(str:sub(1, ends[mid]) .. more) then lo = mid else hi = mid - 1 end
        end
        local line = str:sub(1, ends[lo])
        if more == "" and str:sub(#line + 1, #line + 1) ~= " " then line = line:match("^(.*%S)%s") or line end
        str = str:sub(#line + 1):gsub("^%s*%-?%s+", "")         -- a dash between two parts is not needed at the break
        lines[#lines + 1] = line:gsub("%s+%-?$", "") .. more
    end
    return lines
end

-- o = {y1 = lower edge (the card grows upwards), icon = "next" | "skip", label, value = right end of the first row,
--      key = key cap in front of it, lines = {{text, font, size}, ...}, meter = {left, of}, hover = true while the
--      pointer is over it (ink and paper change places)}
-- Returns the ASS events and the upper edge.
M.x0, M.x1 = 1450, 1850
M.text_width = 316

-- Lower edges of the cards on the 1920x1080 canvas. nier publishes user-data/nier-hud (0..1), the exact visibility
-- of its bottom panel: 1 while it is up (cards sit above it), 0 while it is hidden (cards near the bottom edge).
-- Skip shares Up Next's baseline when it is alone and stacks above it with skip_gap while both are showing.
M.skip_y1, M.next_y1 = 920, 920
M.low_y1 = 1035                      -- lower edge near the bottom edge while the HUD is hidden (5 px shadow -> 40 px margin)
M.skip_gap = 45                      -- Skip lower edge to Up Next upper edge (shadow leaves 40 px)
M.next_height = nil                  -- height of the Up Next card while it is on screen, set by Up_Next.lua

function M.hud_vis()
    local v = mp.get_property_native('user-data/nier-hud')
    if type(v) ~= 'number' then return 0 end
    return math.max(0, math.min(1, v))
end

function M.reserve()
    local v = mp.get_property_number('user-data/nier-reserve', 0)
    if type(v) ~= 'number' then return 0 end
    return math.max(0, math.min(360, v))
end

-- A card rides nier's bottom panel visibility: same frames, same curve, same animation speed.
function M.card_y(shown, hidden)
    local v = M.hud_vis()
    return hidden + (shown - hidden) * v - M.reserve()
end

function M.card(o)
    local ink, paper = colour("osd-color", "454138"), colour("osd-back-color", "dcd8c0")
    if o.hover then ink, paper = paper, ink end
    local w, h = mp.get_osd_size()
    local px, py = 1920 / math.max(1, w or 1920), 1080 / math.max(1, h or 1080)     -- one pixel of the window
    local out = {}
    local function X(v) return math.floor(v / px + 0.5) * px end
    local function Y(v) return math.floor(v / py + 0.5) * py end
    local function shape(col, alpha, points)
        out[#out + 1] = ("{\\rDefault\\an7\\pos(0,0)\\bord0\\shad0\\1c&H%s&\\1a&H%s&\\p1}m %s{\\p0}\n"):format(col, alpha, points)
    end
    local function box(x0, y0, x1, y1, col, alpha)
        shape(col, alpha or "00", ("%g %g l %g %g %g %g %g %g"):format(x0, y0, x1, y0, x1, y1, x0, y1))
    end
    local function write(...) out[#out + 1] = text(...) end

    local height = 48 + (o.meter and 14 or 0) + (o.lines and 8 or 0)
    for _, l in ipairs(o.lines or {}) do height = height + l[3] * 1.25 end
    local x0, x1, y0, y1 = X(M.x0), X(M.x1), Y(o.y1 - height), Y(o.y1)
    local lx, ly = math.max(1, math.floor(1 / px + 0.5)) * px, math.max(1, math.floor(1 / py + 0.5)) * py   -- hairline
    local d = X(5)
    box(x0 + d, y1, x1 + d, y1 + Y(5), ink, "CC")
    box(x1, y0 + Y(5), x1 + d, y1, ink, "CC")
    box(x0, y0, x1, y1, paper, "0F")
    for i, a in ipairs({"19", "C7"}) do                          -- double frame
        local dx, dy = X((i - 1) * 4), Y((i - 1) * 4)
        local l, t, r, b = x0 + dx, y0 + dy, x1 - dx, y1 - dy
        box(l, t, r, t + ly, ink, a)
        box(l, b - ly, r, b, ink, a)
        box(l, t + ly, l + lx, b - ly, ink, a)
        box(r - lx, t + ly, r, b - ly, ink, a)
    end
    box(x0, y0, X(M.x0 + 48), y1, ink)
    local cx, cy = M.x0 + 24, y0 + 24
    shape(paper, "00", ("%g %g l %g %g %g %g"):format(cx - 9, cy - 9, cx + 4, cy, cx - 9, cy + 9))
    if o.icon == "next" then box(X(cx + 5), cy - 9, X(cx + 5) + 2 * lx, cy + 9, paper)
    else shape(paper, "00", ("%g %g l %g %g %g %g"):format(cx + 1, cy - 9, cx + 14, cy, cx + 1, cy + 9)) end

    local left, right = M.x0 + 66, M.x1 - 18
    write(left, cy, 4, "NierUI SemiBold", 21, 2.4, ink, o.label:upper())
    if o.value then
        write(right, cy, 6, "NierUI Medium", 25, 0.6, ink, tostring(o.value))
        right = right - 40
    end
    if o.key then
        local kx = X(right - #o.key * 11 - 16)
        box(kx, Y(cy - 11), X(right), Y(cy + 11), ink)
        write((kx + right) / 2 + 0.6, cy, 5, "NierUI SemiBold", 17, 1.2, paper, o.key:upper())
    end
    local y = y0 + 48
    for _, l in ipairs(o.lines or {}) do
        write(left, y + l[3] * 0.6, 4, l[2], l[3], 0.3, ink, l[1])
        y = y + l[3] * 1.25
    end
    if o.meter then
        local n = o.meter[2]
        local step = (M.x1 - 18 - left + 3) / n
        for i = 0, n - 1 do
            box(X(left + i * step), Y(y1 - 18), X(left + (i + 1) * step - 3), Y(y1 - 12), ink, i < o.meter[1] and "00" or "D9")
        end
    end
    return table.concat(out), y0
end

return M
