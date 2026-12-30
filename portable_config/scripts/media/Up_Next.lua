-- =================================================================================
-- MPV-PC: "UP NEXT" INTERACTIVE (v4.0 — card in nier's look)
-- Owned locally (no upstream sync): palette uses the same NieR colour tokens as
-- the interface; geometry is fixed 1920x1080 ASS coords and drops towards the bottom
-- edge while nier's HUD is hidden; poll 10Hz early-outs when playlist-count==1.
-- Re-check by hand occasionally (no updater coverage).
-- =================================================================================

local mp = require 'mp'
local plate = require './plate'

local opts = {
    enabled      = true,
    trigger_time = 10,
}

local state = {
    is_visible    = false,
    mouse_bound   = false,
    next_filename = nil,
    lines         = nil,     -- name and episode of the next file, broken into the lines of the card
    last_ass      = nil,
    top           = 0,       -- upper edge of the card on screen while it is visible
    bottom        = 0,       -- lower edge of the card on screen while it is visible
    seconds       = 0,       -- countdown shown on the card
    hover         = false    -- pointer over the card
}

-- Modern mpv overlay API to completely eliminate flickering
local upnext_overlay = mp.create_osd_overlay("ass-events")
upnext_overlay.res_x = 1920
upnext_overlay.res_y = 1080

function get_smart_details(filename, title)
    local display = nil

    if filename and filename ~= "" then
        display = filename:match("([^/\\]+)$") or filename
    end
    
    if (not display or display == "") and title and title ~= "" then
        display = title
    end

    if display then
        display = display:gsub("%.%w+$", "") 
        display = display:gsub("^%[%s*.-%s*%]%s*", "")
        display = display:gsub("%b[]", "")
        display = display:gsub("%b()", "")
        display = display:gsub("[%s._-][0-9]*[pP][%s._-]", " ")
        display = display:gsub("[%s._-][0-9]*[kK][%s._-]", " ")
        display = display:gsub("[%s._-][xX][2]6[45]", " ")
        display = display:gsub("[%s._-][hH][2]6[45]", " ")
        display = display:gsub("[%s._-][hH][eE][vV][cC]", " ")
        display = display:gsub("[%s._-][aA][vV]1", " ")
        display = display:gsub("[%s._-][fF][lL][aA][cC][%w%.]*", " ")
        display = display:gsub("[%s._-][aA][aA][cC][%w%.]*", " ")
        display = display:gsub("[%s._-][dD][dD][pP]?[%w%.]*", " ")
        display = display:gsub("[%s._-][aA][cC]3", " ")
        display = display:gsub("[%s._-][dD][tT][sS]", " ")
        display = display:gsub("[%s._-][tT][rR][uU][eE][hH][dD]", " ")
        display = display:gsub("[%s._-][bB]lu[rR]ay", " ")
        display = display:gsub("[%s._-][bB][dD][rR][iI][pP]", " ")
        display = display:gsub("[%s._-][wW][eE][bB].*", "")
        display = display:gsub("[%s._-][hH][dD][tT][vV]", " ")
        display = display:gsub("[%s._-][0-9]+[%s-]*[bB]it", " ")
        display = display:gsub("[._]", " ")
        display = display:gsub("%s*%-[A-Za-z0-9_]+%s*$", "")
        display = display:gsub("%-$", "")
    end

    if display then
        display = display:gsub("^%s+", ""):gsub("%s+$", "")
        display = display:gsub("%s+", " ")
    else
        display = "Unknown"
    end

    local name, ep = display:match("^(.*)%s+-%s+(.*)$")
    return name or display, ep or ""
end

local function paint(ass_text)
    if state.last_ass ~= ass_text then
        state.last_ass = ass_text
        if ass_text == "" then
            upnext_overlay:remove()
        else
            upnext_overlay.data = ass_text
            upnext_overlay:update()
        end
    end
end

local function check_mouse_hover()
    if not state.is_visible then return false end
    local mx, my = mp.get_mouse_pos()
    local osd_w, osd_h = mp.get_osd_size()
    if not osd_w or osd_w == 0 then return false end
    local scale_x = 1920 / osd_w
    local scale_y = 1080 / osd_h
    local tx, ty = mx * scale_x, my * scale_y
    if tx > plate.x0 and tx < plate.x1 and ty > state.top and ty < state.bottom then return true end
    return false
end

local function card_lines(show_name, show_ep)
    local lines = {}
    local function add(text, font, size, rows)
        for _, line in ipairs(plate.wrap(text, font, size, plate.text_width, rows)) do lines[#lines + 1] = {line, font, size} end
    end
    add(show_name, "NierUI Medium", 27, 2)
    add(show_ep, "NierUI", 21, 1)
    return lines
end

local function paint_card()
    local y1 = plate.card_y(plate.next_y1, plate.low_y1)
    local ass
    ass, state.top = plate.card{y1 = y1, icon = "next", label = "Up next", value = state.seconds, lines = state.lines,
        meter = {state.seconds, opts.trigger_time}, hover = state.hover}
    state.bottom = y1
    plate.next_height = state.bottom - state.top
    paint(ass)
end

local function draw_ui(seconds, is_hovering)
    state.seconds, state.hover = seconds, is_hovering
    paint_card()
end

local function hide()
    if state.is_visible then paint(""); state.is_visible = false end
    plate.next_height = nil
    state.next_filename = nil
    if state.mouse_bound then mp.remove_key_binding("click_next"); state.mouse_bound = false end
end

local function click_action()
    if state.is_visible and check_mouse_hover() then
        mp.command("playlist-next")
        hide()
    end
end

local function on_tick()
    if not opts.enabled then return end

    local time_pos = mp.get_property_number("time-pos")
    if not time_pos or time_pos < 5 then hide() return end    -- also after a jump back or when the file loops

    local time_remaining = mp.get_property_number("time-remaining")
    local pos = mp.get_property_number("playlist-pos")
    local count = mp.get_property_number("playlist-count")

    if not time_remaining or not pos or not count then hide() return end

    if time_remaining <= opts.trigger_time and (pos + 1) < count then
        if not state.next_filename then
            state.next_filename = mp.get_property("playlist/" .. (pos + 1) .. "/filename")
            state.lines = card_lines(get_smart_details(state.next_filename, mp.get_property("playlist/" .. (pos + 1) .. "/title")))
        end
        
        local seconds = math.floor(time_remaining)
        local is_hovering = check_mouse_hover()
        
        draw_ui(seconds, is_hovering)
        state.is_visible = true

        if is_hovering and not state.mouse_bound then
            mp.add_forced_key_binding("MBTN_LEFT", "click_next", click_action)
            state.mouse_bound = true
        elseif not is_hovering and state.mouse_bound then
            mp.remove_key_binding("click_next")
            state.mouse_bound = false
        end
    else
        hide()
    end
end

mp.register_script_message("toggle-state", function(val)
    opts.enabled = (val == "true")
    if not opts.enabled then hide() end
end)

-- nier publishes its bottom panel's visibility frame by frame while it animates; follow it on those same frames.
local function redraw_card()
    if state.is_visible then
        paint_card()
        local hover=check_mouse_hover()
        if hover~=state.hover then state.hover=hover; paint_card() end
    end
end
mp.observe_property("user-data/nier-hud", "native", redraw_card)
mp.observe_property("user-data/nier-reserve", "native", redraw_card)

mp.add_periodic_timer(0.1, on_tick)

mp.register_event("file-loaded", hide)
