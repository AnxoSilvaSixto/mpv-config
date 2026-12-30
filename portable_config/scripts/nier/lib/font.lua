-- nier/lib/font.lua - text measuring from the generated advance tables (lib/metrics.lua).
-- libass sizes text so that one em = fs * em_per_fs pixels; advances are in 1/1000 em.
local U = require('lib/util')
local metrics = require('lib/metrics')

local F = {}

local adv = {}      -- adv[key][codepoint] = advance (1/1000 em)
local cache = {}    -- cache[key][string] = summed advance (1/1000 em) and glyph count
local counts = {}   -- counts[key] = number of strings in cache[key] (kept apart so no measured string can collide with it)
local COUNT_CAP = 4000

for key, m in pairs(metrics) do
    local t = {}
    for _, run in ipairs(m.runs) do
        for cp = run[1], run[2] do t[cp] = run[3] end
    end
    adv[key] = t
    cache[key] = {}
    m.runs = nil
end

F.metrics = metrics

-- Width of a glyph the UI font does not have (the real glyph comes from a fallback font chosen by libass).
local function fallback_advance(cp)
    if cp < 0x20 then return 0 end
    if (cp >= 0x0300 and cp <= 0x036F) or (cp >= 0x200B and cp <= 0x200F) or cp == 0xFEFF then return 0 end
    if (cp >= 0x2E80 and cp <= 0xA4CF)           -- CJK, kana, bopomofo, yi
        or (cp >= 0xAC00 and cp <= 0xD7AF)       -- hangul
        or (cp >= 0xF900 and cp <= 0xFAFF)       -- compatibility ideographs
        or (cp >= 0xFE30 and cp <= 0xFE6F)
        or (cp >= 0xFF00 and cp <= 0xFF60)       -- full-width forms
        or (cp >= 0xFFE0 and cp <= 0xFFE6)
        or (cp >= 0x1F000 and cp <= 0x1FAFF)     -- emoji and symbols
        or (cp >= 0x20000 and cp <= 0x3FFFF) then
        return 1000
    end
    if cp >= 0xFF61 and cp <= 0xFF9F then return 500 end   -- half-width katakana
    return 600
end

-- Sum of advances for `str` in 1/1000 em, plus the glyph count.
local function measure(key, str)
    local c = cache[key]
    local hit = c[str]
    if hit then return hit[1], hit[2] end
    local a = adv[key] or adv.regular
    local total, n = 0, 0
    for cp in U.utf8(str) do
        total = total + (a[cp] or fallback_advance(cp))
        n = n + 1
    end
    if (counts[key] or 0) > COUNT_CAP then cache[key] = {}; c = cache[key]; counts[key] = 0 end
    counts[key] = (counts[key] or 0) + 1
    c[str] = {total, n}
    return total, n
end

function F.family(key) return (metrics[key] or metrics.regular).family end
function F.em_per_fs(key) return (metrics[key] or metrics.regular).em_per_fs end

-- Pixel width of `str` at font size `fs` (ASS \fs) with letter spacing `spacing` (ASS \fsp, px per glyph).
function F.width(key, str, fs, spacing)
    if not str or str == '' then return 0 end
    local total, n = measure(key, str)
    return total / 1000 * fs * F.em_per_fs(key) + (spacing or 0) * n
end

-- Longest prefix of `str` that fits `max_w`, with an ellipsis when something was cut. Returns text, width.
function F.fit(key, str, fs, max_w, spacing)
    local w = F.width(key, str, fs, spacing)
    if w <= max_w then return str, w end
    local ell = '\226\128\166'   -- U+2026
    local ell_w = F.width(key, ell, fs, spacing)
    if max_w <= ell_w then return '', 0 end
    local a = adv[key] or adv.regular
    local scale = fs * F.em_per_fs(key) / 1000
    local sp = spacing or 0
    local acc, cut = 0, 0
    for cp, pos, len in U.utf8(str) do
        local step = (a[cp] or fallback_advance(cp)) * scale + sp
        if acc + step + ell_w > max_w then break end
        acc = acc + step
        cut = pos + len - 1
    end
    if cut == 0 then return ell, ell_w end
    local head = str:sub(1, cut):gsub('%s+$', '')
    return head .. ell, F.width(key, head .. ell, fs, spacing)
end

-- Show the insertion point at the end of long, potentially multilingual queries.
function F.query(str, fs, max_w)
    local w = F.width('medium',str,fs)
    if w <= max_w then return str end
    local ell = '\226\128\166'
    local room = max_w - F.width('medium',ell,fs)
    local factor = fs * F.em_per_fs('medium') / 1000
    for cp, pos, len in U.utf8(str) do
        w = w - (adv.medium[cp] or fallback_advance(cp))*factor
        if w <= room then return ell .. str:sub(pos + len) end
    end
    return ell
end

-- Vertical offset (in fs units, usually a small negative number) to ADD to the y of a centre-aligned
-- (\an4/\an5/\an6) text line so the capital letters (mode 'cap'), lower-case body ('x') or a mix ('mixed')
-- look optically centred on y.
function F.valign(key, mode)
    local m = metrics[key] or metrics.regular
    local line = m.ascent + m.descent
    local base = m.ascent / line                          -- baseline from the top of the line box, in fs
    local cap = m.cap / line
    local xh = m.xheight / line
    if mode == 'x' then return 0.5 - base + xh / 2 end
    if mode == 'mixed' then return 0.5 - base + (cap * 0.65 + xh * 0.35) / 2 end
    return 0.5 - base + cap / 2
end

return F
