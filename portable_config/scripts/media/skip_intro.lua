-- !!! AUTO-MANAGED by Update-MpvEnvironment.ps1 !!!
-- Synced from upstream Chinna95P/mpv-anime-build (scripts/skip_intro.lua) with a card in nier's look; manual edits will be LOST.
-- [[
--    FILENAME: skip_intro.lua
--    VERSION:  v2.2 (Performance Fix - Cached Chapters)
--    AUTHOR:   mpv-anime-build
--    DESC:     Comprehensive detection for OP/ED/PV/Intro/Avant in ENG/JPN/ROMAJI.
-- ]]

local mp = require("mp")
local plate = require './plate'
local opts = {
    enabled = true,
    skip_key = "ENTER",
    timeout = 6
}

-- [COMPREHENSIVE PATTERN MATCHING]
-- (Kept exactly as you had it)
local categories = {
    {
        label = "OP",
        keywords = {
            "opening", " op ", "♪ OP" , "♪OP" , "^op$", "op%d", "theme song", "main theme",
            "オープニング", "オープニングテーマ", "OPテーマ", "主題歌",
            "ncop", "creditless op", "creditless opening"
        }
    },
    {
        label = "ED",
        keywords = {
            "ending", " ed ", "♪ ED" , "♪ED" , "^ed$", "ed%d", "credits", "outro", "end roll",
            "エンディング", "エンディングテーマ", "EDテーマ", "結び",
            "nced", "creditless ed", "creditless ending"
        }
    },
    {
        label = "PV",
        keywords = {
            "preview", " pv ", "^pv$", "pv%d", "trailer", "next episode",
            "予告", "次回予告", "特報", "プロモーション",
            "jikai", "yokoku"
        }
    },
    {
        label = "Intro",
        keywords = {
            "intro", "introduction", "prologue", "cold open",
            "アバン", "アバンタイトル", "序章", "前説"
        }
    }
}

local state = {
    key_bound = false,
    mouse_bound = false,
    active_label = nil,
    is_skipping = false,
    timer = nil,
    current_chapter_idx = -1,
    remaining_seconds = 0,
    -- [FIX] Added cache variable
    cached_chapters = nil
}

local function get_chapter_label(title)
    if not title then return nil end
    local title_lower = title:lower()
    for _, category in ipairs(categories) do
        for _, keyword in ipairs(category.keywords) do
            if title_lower:find(keyword) or title:find(keyword) then
                return category.label
            end
        end
    end
    return nil
end

local function paint_canvas(ass_text)
    mp.set_osd_ass(1920, 1080, ass_text)
end

-- A card in nier's look (plate.lua). It rides nier's bottom panel animation (user-data/nier-hud, 0..1):
-- just above the panel while it is up, near the bottom edge while it is hidden, and above Up Next whenever
-- that card is showing.
local function skip_y1()
    local y = plate.card_y(plate.skip_y1, plate.low_y1)
    if plate.next_height then
        local top = plate.card_y(plate.next_y1, plate.low_y1) - plate.next_height
        y = math.min(y, top - plate.skip_gap)
    end
    return y
end

local function clear_card()
    state.visible = false
    state.y1 = nil
    mp.set_osd_ass(1920, 1080, "")
end

local function draw_button(label, remaining, is_hovering)
    state.visible = true
    state.y1 = skip_y1()
    paint_canvas((plate.card{y1 = state.y1, icon = "skip", label = "Skip " .. label, key = opts.skip_key, value = remaining, hover = is_hovering}))
end

local function draw_feedback(label)
    paint_canvas((plate.card{y1 = state.y1 or skip_y1(), icon = "skip", label = "Skipped " .. label}))
end

local function skip_action()
    state.is_skipping = true
    mp.command("no-osd add chapter 1")

    draw_feedback(state.active_label or "Chapter")

    if state.key_bound then
        mp.remove_key_binding("skip-intro-action")
        state.key_bound = false
    end
    if state.mouse_bound then
        mp.remove_key_binding("mouse-skip-action")
        state.mouse_bound = false
    end

    if state.timer then state.timer:kill() end
    state.timer = mp.add_timeout(2.0, function()
        state.is_skipping = false
        clear_card()
    end)
end

local function check_mouse_hover()
    local mx, my = mp.get_mouse_pos()
    local osd_w, osd_h = mp.get_osd_size()
    if not osd_w or osd_w == 0 then return false end
    local scale_x = 1920 / osd_w
    local scale_y = 1080 / osd_h
    local target_x = mx * scale_x
    local target_y = my * scale_y
    local y1 = state.y1 or skip_y1()
    if target_x > plate.x0 and target_x < plate.x1 and target_y > y1 - 48 and target_y < y1 then
        return true
    end
    return false
end

-- [FIX] New Function: Reads chapters once per file
local function update_chapter_cache()
    state.cached_chapters = mp.get_property_native("chapter-list")
    state.is_skipping = false
    state.current_chapter_idx = -1
    if state.key_bound then mp.remove_key_binding("skip-intro-action"); state.key_bound = false end
    if state.mouse_bound then mp.remove_key_binding("mouse-skip-action"); state.mouse_bound = false end
    clear_card()
end

local function on_tick()
    if not opts.enabled then return end
    if state.is_skipping then return end

    -- [FIX] Safety check: Don't run if video hasn't actually started
    -- This prevents the "infinite wait" at 00:00
    local time = mp.get_property_number("time-pos")
    if not time or time < 0.5 then return end

    local current = mp.get_property_number("chapter")
    if current == nil then
        clear_card()
        state.current_chapter_idx = -1
        return
    end

    -- [FIX] Use the CACHED list instead of asking MPV every 0.1s
    local list = state.cached_chapters
    if not list or not list[current+1] then return end

    local title = list[current+1].title
    local label = get_chapter_label(title)

    if label then
        if current ~= state.current_chapter_idx then
            state.current_chapter_idx = current
            state.remaining_seconds = opts.timeout
        end

        local is_paused = mp.get_property_bool("pause")
        if not is_paused then
            state.remaining_seconds = state.remaining_seconds - 0.1
        end

        if state.remaining_seconds > 0 then
            local is_hovering = check_mouse_hover()
            state.active_label = label
            draw_button(label, math.ceil(state.remaining_seconds), is_hovering)

            if is_hovering and not state.mouse_bound then
                mp.add_forced_key_binding("MBTN_LEFT", "mouse-skip-action", skip_action)
                state.mouse_bound = true
            elseif not is_hovering and state.mouse_bound then
                mp.remove_key_binding("mouse-skip-action")
                state.mouse_bound = false
            end

            if not state.key_bound then
                mp.add_forced_key_binding(opts.skip_key, "skip-intro-action", skip_action)
                state.key_bound = true
            end
        else
            clear_card()
            if state.key_bound then mp.remove_key_binding("skip-intro-action"); state.key_bound = false end
            if state.mouse_bound then mp.remove_key_binding("mouse-skip-action"); state.mouse_bound = false end
        end

    else
        state.current_chapter_idx = -1
        clear_card()
        if state.key_bound then mp.remove_key_binding("skip-intro-action"); state.key_bound = false end
        if state.mouse_bound then mp.remove_key_binding("mouse-skip-action"); state.mouse_bound = false end
    end
end

mp.register_script_message("toggle-state", function(val)
    opts.enabled = (val == "true")
    if not opts.enabled then
        clear_card()
        state.is_skipping = false
        state.current_chapter_idx = -1
        if state.key_bound then mp.remove_key_binding("skip-intro-action"); state.key_bound = false end
        if state.mouse_bound then mp.remove_key_binding("mouse-skip-action"); state.mouse_bound = false end
    end
end)

-- nier publishes its bottom panel's visibility frame by frame while it animates; follow it on those same frames.
local function redraw_skip()
    if not state.visible or state.is_skipping then return end
    state.y1 = skip_y1()
    draw_button(state.active_label, math.ceil(state.remaining_seconds), check_mouse_hover())
end
mp.observe_property("user-data/nier-hud", "native", redraw_skip)
mp.observe_property("user-data/nier-reserve", "native", redraw_skip)

mp.add_periodic_timer(0.1, on_tick)

-- [FIX] Trigger cache update on load
mp.register_event("file-loaded", update_chapter_cache)
