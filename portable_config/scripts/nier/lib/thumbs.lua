-- nier/lib/thumbs.lua - timeline preview thumbnails through the thumbfast script that is already in scripts/.
--
-- thumbfast broadcasts `thumbfast-info` (size, availability) and draws the picture itself as a bitmap overlay at
-- the coordinates we hand it (`script-message-to thumbfast thumb <time> <x> <y>`). We only reserve the space and
-- paint the card around it. Nothing is requested unless thumbfast has announced itself, so the module is inert
-- (and silent) when thumbfast is missing, disabled for the current file, or the option is off.
local utils = require('mp.utils')

local T = {}

local floor = math.floor

local enabled = true
local info = nil          -- last decoded `thumbfast-info`
local last_key = nil      -- what the last `thumb` request said
local visible = false

function T.init(o, on_info)
    enabled = o.thumbnails ~= false
    mp.register_script_message('thumbfast-info', function(json)
        local data = utils.parse_json(json or '')
        if type(data) ~= 'table' or type(data.width) ~= 'number' or type(data.height) ~= 'number' then return end
        info = data
        if visible and (data.disabled or not data.available) then visible, last_key = false, nil end
        if on_info then on_info() end
    end)
end

-- Display size of the picture thumbfast will draw, or nil when there will be none.
function T.size()
    if not enabled or not info or info.disabled or info.available == false then return nil end
    local w, h = floor(info.width + 0.5), floor(info.height + 0.5)
    if w < 8 or h < 8 then return nil end
    return w, h
end

-- Call once per frame: req = {t = seconds, x = px, y = px} while a preview should be on screen, nil otherwise.
function T.update(req)
    if req and T.size() then
        local key = string.format('%.2f|%d|%d', req.t, floor(req.x), floor(req.y))
        if key ~= last_key then
            last_key = key
            visible = true
            mp.commandv('script-message-to', 'thumbfast', 'thumb', string.format('%.3f', req.t),
                tostring(floor(req.x)), tostring(floor(req.y)))
        end
    elseif visible then
        visible, last_key = false, nil
        mp.commandv('script-message-to', 'thumbfast', 'clear')
    end
end

return T
