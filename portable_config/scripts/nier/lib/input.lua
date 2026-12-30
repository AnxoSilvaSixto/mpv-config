-- nier/lib/input.lua - pointer hit-testing, hover-gated mouse bindings, drag/click dispatch, modal keyboard capture.
--
-- Mouse bindings live in our own input sections that are only enabled while the pointer is over something
-- interactive (or while a menu is open). Everywhere else clicks, drags and the wheel reach mpv / other scripts
-- untouched, which is what keeps `window-dragging`, skip-intro buttons and user key bindings working.
local S = require('lib/state')
local Fx = require('lib/fx')

local I = {
    hits = {},         -- hit regions of the last rendered frame: {x0,y0,x1,y1,id,p}
    hover = nil,       -- hit under the pointer (nil when none)
    press = nil,       -- {hit, x, y, t} while the left button is held
    modal = nil,       -- {on_key, on_text, on_wheel, on_back} while a menu owns the keyboard
}

local app = {request_render = function() end}
local sections = {}
local batch                -- section commands collected by together()

local function define(name, content)
    mp.commandv('define-section', name, content, 'force')
end

local function send(...)
    if batch then batch[#batch + 1] = table.concat({...}, ' ') else mp.commandv(...) end
end

local function enable(name, flags)
    local s = sections[name]
    if s and s.enabled and s.flags == flags then return end
    sections[name] = {enabled = true, flags = flags}
    send('enable-section', name, flags)
end

local function disable(name)
    local s = sections[name]
    if not s or not s.enabled then return end
    s.enabled = false
    send('disable-section', name)
end

-- Run fn and hand every section change it makes to mpv as one command. Each call on its own waits for a turn of the
-- player's main loop, and opening a menu makes seven of them right before its first frame.
local function together(fn)
    batch = {}
    local ok, err = pcall(fn)
    local all = table.concat(batch, ';')
    batch = nil
    if all ~= '' then mp.command(all) end
    if not ok then error(err, 0) end
end

-- Hit testing ------------------------------------------------------------------------------------

function I.set_hits(hits)
    I.hits = hits
    I.refresh()
end

function I.hit_at(x, y)
    local hits = I.hits
    for i = #hits, 1, -1 do
        local r = hits[i]
        if x >= r.x0 and x < r.x1 and y >= r.y0 and y < r.y1 and not r.p.pass then return r end
    end
    return nil
end

-- Gating -----------------------------------------------------------------------------------------

-- mpv refuses to drag the window while ANY enabled section lacks `allow-vo-dragging`: a section covers the whole
-- window unless told otherwise, whether or not it binds a mouse button. So only sections that really own the
-- left button (hover-gated `nier-lmb` over a control, the modal menu) may drop the flag; the ones that stay on all
-- the time (right click, menu key) must keep it or the window could never be dragged again.
local NO_DRAG = 'allow-hide-cursor'
local DRAG_OK = 'allow-hide-cursor+allow-vo-dragging'

function I.update_gate()
    local over = I.hover
    local press_hit = I.press and I.press.hit
    local lmb_flags
    if I.modal then
        lmb_flags = NO_DRAG
    elseif press_hit then
        lmb_flags = press_hit.p.window_drag and DRAG_OK or NO_DRAG
    elseif I.press then
        lmb_flags = nil
    elseif over then
        lmb_flags = over.p.window_drag and DRAG_OK or NO_DRAG
    end
    if lmb_flags then enable('nier-lmb', lmb_flags) else disable('nier-lmb') end

    local wheel = I.modal ~= nil or (over ~= nil and over.p.on_wheel ~= nil)
    if wheel then enable('nier-wheel', NO_DRAG) else disable('nier-wheel') end
end

-- Recompute what is under the pointer (call after the pointer moved or the layout changed).
function I.refresh()
    local over = nil
    if S.mouse_in and S.mx >= 0 then over = I.hit_at(S.mx, S.my) end
    local changed = (over and over.id) ~= (I.hover and I.hover.id)
    I.hover = over
    I.update_gate()
    return changed
end

function I.on_mouse_move()
    local changed = I.refresh()
    local p = I.press
    if p and p.hit and p.hit.p.on_drag then
        p.hit.p.on_drag(S.mx, S.my)
        changed = true
    end
    return changed
end

-- Handlers ---------------------------------------------------------------------------------------

local function fresh_pointer()
    local pos = mp.get_property_native('mouse-pos')
    if type(pos) == 'table' and pos.x then S.mx, S.my, S.mouse_in = pos.x, pos.y, pos.hover == true end
    return S.mx, S.my
end

local function finish_press(x, y)
    local p = I.press
    I.press = nil
    if p and p.hit then
        local pr = p.hit.p
        if pr.on_up then pr.on_up(x, y) end
        local h2 = I.hit_at(x, y)
        if h2 and h2.id == p.hit.id and pr.on_click then pr.on_click(x, y) end
    end
    I.refresh()
end

local function on_lmb(e)
    local ev = e.event
    local x, y = fresh_pointer()
    if ev == 'down' or ev == 'press' then
        local h = I.hit_at(x, y)
        I.press = {hit = h, x = x, y = y, t = mp.get_time()}
        -- tell the drawing code where and when a control was pressed (click ripples, timeline ping)
        if h and h.id then Fx.mark('tap', I.press.t, {id = h.id, x = x, y = y}) end
        if h and h.p.on_down then h.p.on_down(x, y) end
        if ev == 'press' then finish_press(x, y) end
    elseif ev == 'up' then
        finish_press(x, y)
    end
    app.request_render()
end

local function on_wheel(dir)
    fresh_pointer()
    if I.modal and I.modal.on_wheel then
        I.modal.on_wheel(dir)
    else
        local h = I.hit_at(S.mx, S.my)
        if h and h.p.on_wheel then h.p.on_wheel(dir, h) end
    end
    app.request_render()
end

local function on_rmb(e)
    if e.event == 'down' then return end
    if I.modal then
        if I.modal.on_back then I.modal.on_back() end
    elseif app.on_right_click then
        app.on_right_click()
    end
    app.request_render()
end

local KEYS = {
    {'UP', 'up'}, {'DOWN', 'down'}, {'LEFT', 'left'}, {'RIGHT', 'right'}, {'ENTER', 'enter'}, {'KP_ENTER', 'enter'},
    {'ESC', 'esc'}, {'BS', 'bs'}, {'DEL', 'del'}, {'PGUP', 'pgup'}, {'PGDWN', 'pgdwn'}, {'HOME', 'home'},
    {'END', 'end'}, {'TAB', 'tab'}, {'KP_UP', 'up'}, {'KP_DOWN', 'down'}, {'KP_LEFT', 'left'}, {'KP_RIGHT', 'right'},
    {'ctrl+f', 'find'}, {'ctrl+BS', 'clear'}, {'MBTN_BACK', 'esc'},
}

-- opts: {right_click = 'menu'|'none', menu_key = 'MENU'|'', on_right_click = fn, on_menu_key = fn, request_render = fn}
-- This section is present only while no file is loaded. It sits below the exclusive menu.
local idle_keys = false
function I.standby(active)
    idle_keys=active
    if active and not I.modal then enable('nier-standby',DRAG_OK) else disable('nier-standby') end
end

function I.init(a)
    app = a
    local lines = {}

    mp.add_key_binding(nil,'standby_move',function() a.standby(false) end)
    mp.add_key_binding(nil,'standby_enter',function() a.standby(true) end)
    define('nier-standby', 'UP script-binding nier/standby_move\nDOWN script-binding nier/standby_move\nENTER script-binding nier/standby_enter\nKP_ENTER script-binding nier/standby_enter')
    mp.add_key_binding(nil, 'lmb', on_lmb, {complex = true})
    define('nier-lmb', 'MBTN_LEFT script-binding nier/lmb\nMBTN_LEFT_DBL script-binding nier/lmb')

    mp.add_key_binding(nil, 'wheel_up', function() on_wheel(-1) end)
    mp.add_key_binding(nil, 'wheel_down', function() on_wheel(1) end)
    define('nier-wheel', 'WHEEL_UP script-binding nier/wheel_up\nWHEEL_DOWN script-binding nier/wheel_down')

    if a.right_click ~= 'none' then
        mp.add_key_binding(nil, 'rmb', on_rmb, {complex = true})
        define('nier-rmb', 'MBTN_RIGHT script-binding nier/rmb')
        enable('nier-rmb', DRAG_OK)
    end

    if a.menu_key and a.menu_key ~= '' then
        mp.add_key_binding(nil, 'menu_key', function() if a.on_menu_key then a.on_menu_key() end end)
        define('nier-menukey', a.menu_key .. ' script-binding nier/menu_key')
        enable('nier-menukey', DRAG_OK)
    end

    for _, k in ipairs(KEYS) do
        local name, action = k[1], k[2]
        local bind = 'k_' .. name:gsub('[^%w]', '_')
        mp.add_key_binding(nil, bind, function(e)
            if e.event == 'up' or not I.modal then return end
            if I.modal.on_key then I.modal.on_key(action, e) end
            app.request_render()
        end, {complex = true, repeatable = true})
        lines[#lines + 1] = name .. ' script-binding nier/' .. bind
    end
    mp.add_key_binding(nil, 'k_text', function(e)
        if e.event == 'up' or not I.modal then return end
        local t = e.key_text
        if t and t ~= '' and I.modal.on_text then I.modal.on_text(t) end
        app.request_render()
    end, {complex = true, repeatable = true})
    lines[#lines + 1] = 'any_unicode script-binding nier/k_text'
    define('nier-modal', table.concat(lines, '\n'))
end

-- Capture the keyboard (menus). `handlers`: on_key(action, e), on_text(str), on_wheel(dir), on_back().
function I.set_modal(handlers)
    I.modal = handlers
    together(function()
        if handlers then
            -- an exclusive section silences every section enabled before it, so our mouse sections are switched
            -- off here and come back (above it) from update_gate()
            disable('nier-standby'); disable('nier-lmb'); disable('nier-wheel'); disable('nier-rmb'); disable('nier-menukey')
            enable('nier-modal', 'allow-hide-cursor+exclusive')
            if app.right_click ~= 'none' then enable('nier-rmb', DRAG_OK) end
            if app.menu_key and app.menu_key ~= '' then enable('nier-menukey', DRAG_OK) end
        else
            disable('nier-modal')
            I.standby(idle_keys)
        end
        I.update_gate()
    end)
end

-- Drop every section (used on shutdown / when the UI is disabled at runtime).
function I.release_all()
    for name in pairs(sections) do disable(name) end
end

return I
