-- nier/lib/menu.lua - modal menu engine: a stack of list panels with type-to-search, an inverted selection bar,
-- an info column and keyboard / mouse navigation. What goes into the menus lives in lib/menus_data.lua.
--
-- Menu definition: {id, title, items | build(frame) -> items, search = true, empty = 'text', focus = 'active'}
-- Item: {title, hint, description, details = {{label, value}...}, icon, active, separator, disabled, submenu,
--        command, action(item, frame), keep_open, search, on_delete(item, frame), id}
local U = require('lib/util')
local Font = require('lib/font')
local G = require('lib/gfx')
local Icons = require('lib/icons')
local A = require('lib/anim')
local S = require('lib/state')
local I = require('lib/input')
local HUD = require('lib/hud')
local Ov = require('lib/overlays')

local Signal = require('lib/signal')
local Library = require('lib/library')
local Menu = {}

local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min
local upper = string.upper

local stack = {}        -- open frames, the last one is on screen
local closing = false
local serial = 0        -- bumped whenever menus are pushed/replaced, see activate()
local uid = 0
local provider          -- menus_data: get(name) -> definition
local opts
local request_render = function() end
local nav_at = -10      -- last keyboard / wheel navigation, so a resting pointer does not steal the selection
local pulse = {t0 = -10, uid = nil}   -- the last activation: the selection bar blinks (see Menu.draw)
local close_at = 0      -- a close that waits for the activation pulse: the menu stays drawn until this time

function Menu.init(p, o, req)
    provider, opts = p, o
    request_render = req or request_render
end

-- Frames --------------------------------------------------------------------------------------------------------

local function selectable(it)
    return it ~= nil and not it.separator and not it.disabled
end

local function first_selectable(view, from, dir)
    local n = #view
    if n == 0 then return 1 end
    local i = from
    for _ = 1, n do
        if i < 1 then i = n elseif i > n then i = 1 end
        if selectable(view[i]) then return i end
        i = i + dir
    end
    return from < 1 and 1 or (from > n and n or from)
end

local function refilter(f)
    local q = f.query:lower()
    if q == '' then
        f.view = f.items
    else
        local v = {}
        for _, it in ipairs(f.items) do
            if not it.separator then
                local hay = ((it.title or '') .. ' ' .. (it.hint or '') .. ' ' .. (it.search or '')):lower()
                if hay:find(q, 1, true) then v[#v + 1] = it end
            end
        end
        f.view = v
    end
    f.sel = first_selectable(f.view, U.clamp(f.sel or 1, 1, max(1, #f.view)), 1)
end

local function rebuild(f, keep)
    local cur = keep and f.view and f.view[f.sel] or nil
    local def = f.def
    f.items = def.build and (def.build(f) or {}) or (def.items or {})
    -- Every row gets a key of its own for the state it keeps between frames. Titles alone do not do: the key bindings
    -- list has one row per key, so a command with three keys is there three times under the same name.
    local seen = {}
    for _, it in ipairs(f.items) do
        if not it.separator then
            local k = it.id or it.title or ''
            seen[k] = (seen[k] or 0) + 1
            it.row_key = seen[k] == 1 and k or (k .. '\0' .. seen[k])
        end
    end
    refilter(f)
    if cur then
        for i, it in ipairs(f.view) do
            if it.row_key and it.row_key == cur.row_key then f.sel = i; break end
        end
    end
end

local function new_frame(def, dir)
    -- A stationary pointer must not override the active track or chapter on entry.
    nav_at=mp.get_time()
    uid = uid + 1
    local f = {def = def, uid = uid, sel = 1, scroll = 0, query = '', born = mp.get_time(), dir = dir or 1,
        items = {}, view = {}, rows = 8, hints = {}, q_t0 = -10}
    rebuild(f, false)
    if def.focus ~= 'first' then
        for i, it in ipairs(f.view) do
            if it.active and selectable(it) then f.sel = i; break end
        end
    end
    f.scroll = max(0, f.sel - 4)
    -- the selection bar drops in from above the first rows when the frame opens
    A.set('menu:bar:' .. f.uid, f.sel - ((opts and opts.flourish) and 1.6 or 0))
    A.set('menu:scroll:' .. f.uid, f.scroll)
    return f
end

local function resolve(def)
    if type(def) == 'string' then def = provider and provider.get(def) or nil end
    return def
end

-- Open / close ---------------------------------------------------------------------------------------------------------

local handlers  -- set below

function Menu.is_open() return #stack > 0 and not closing end

function Menu.open(def)
    def = resolve(def)
    if not def then return end
    serial = serial + 1
    local f = new_frame(def, 1)
    if #stack == 0 or closing then
        stack = {f}
        closing = false
        close_at = 0
        I.set_modal(handlers)
    else
        stack[#stack + 1] = f
    end
    request_render()
end

-- Replace everything with a fresh menu (used by the HUD buttons so they never stack on a stale menu).
function Menu.show(def)
    def = resolve(def)
    if not def then return end
    serial = serial + 1
    stack = {new_frame(def, 1)}
    if closing or not I.modal then
        closing = false
        close_at = 0
        I.set_modal(handlers)
    end
    request_render()
end

function Menu.close()
    if #stack == 0 or closing then return end
    Library.hide()
    closing = true
    close_at = 0
    I.set_modal(nil)
    request_render()
end

function Menu.toggle(name)
    if Menu.is_open() then Menu.close() else Menu.open(name or 'main') end
end

function Menu.back()
    local f = stack[#stack]
    if not f then return end
    if f.query ~= '' then
        f.query = ''
        refilter(f)
    elseif #stack > 1 then
        stack[#stack] = nil
        local prev = stack[#stack]
        prev.born, prev.dir = mp.get_time(), -1
        nav_at=prev.born
        serial = serial + 1
    else
        Menu.close()
    end
    request_render()
end

-- Rebuild dynamic menus after the player state changed (tracks, chapters, playlist...).
function Menu.refresh()
    for _, f in ipairs(stack) do
        if f.def.build then rebuild(f, true) end
    end
    request_render()
end

local function activate(f, item)
    if not selectable(item) then return end
    local before = serial
    pulse.t0, pulse.uid = mp.get_time(), f.uid
    if item.submenu then
        Menu.open(item.submenu)
        return
    end
    if item.action then
        local ok, err = pcall(item.action, item, f)
        if not ok then mp.msg.warn('nier menu action failed: ' .. tostring(err)) end
    end
    if item.command then mp.command(item.command) end
    if serial ~= before then return end      -- the action opened another menu
    if item.keep_open then
        if f.def.build then
            if item.reset then      -- navigated somewhere else (file browser): start from the top
                f.query = ''
                rebuild(f, false)
                f.sel = first_selectable(f.view, 1, 1)
                f.scroll = 0
                A.set('menu:scroll:' .. f.uid, 0)
                A.set('menu:bar:' .. f.uid, f.sel)
                nav_at = mp.get_time()
            else
                rebuild(f, true)
            end
        end
    else
        Menu.close()
        -- keep the menu on screen for a moment so the selection bar's blink is seen before it folds away
        if closing and opts and opts.flourish and A.speed > 0 then close_at = mp.get_time() + 0.14 end
    end
end

-- Navigation -----------------------------------------------------------------------------------------------------------

local function ensure_visible(f)
    local rows = f.rows or 8
    if f.sel - 1 < f.scroll then f.scroll = f.sel - 1
    elseif f.sel > f.scroll + rows then f.scroll = f.sel - rows end
    f.scroll = U.clamp(f.scroll, 0, max(0, #f.view - rows))
end

local function move(f, dir, wrap)
    local n = #f.view
    if n == 0 then return end
    local i = f.sel + dir
    if wrap then
        if i < 1 then i = n elseif i > n then i = 1 end
    else
        i = U.clamp(i, 1, n)
    end
    local step = dir > 0 and 1 or -1
    local j = first_selectable(f.view, i, step)
    -- a page move that finds nothing selectable up to the end it was heading for (a heading in the first or last
    -- row, as in the Interface menu) must not wrap round to the other end: it settles on the nearest row the other way
    if not wrap and ((step > 0 and j < i) or (step < 0 and j > i)) then j = first_selectable(f.view, i, -step) end
    f.sel = j
    nav_at = mp.get_time()
    ensure_visible(f)
end

local function jump(f, i, dir)
    f.sel = first_selectable(f.view, U.clamp(i, 1, max(1, #f.view)), dir)
    nav_at = mp.get_time()
    ensure_visible(f)
end

handlers = {
    on_key = function(action)
        local f = stack[#stack]
        if not f or closing then return end
        if action == 'up' then move(f, -1, true)
        elseif action == 'down' then move(f, 1, true)
        elseif action == 'pgup' then move(f, -(f.rows - 1), false)
        elseif action == 'pgdwn' then move(f, f.rows - 1, false)
        elseif action == 'home' then jump(f, 1, 1)
        elseif action == 'end' then jump(f, #f.view, -1)
        elseif action == 'enter' then activate(f, f.view[f.sel])
        elseif action == 'esc' then Menu.back()
        elseif action == 'left' then if f.query == '' then Menu.back() end
        elseif action == 'right' then
            local it = f.view[f.sel]
            if it and it.submenu then activate(f, it) end
        elseif action == 'bs' then
            if f.query ~= '' then
                f.query = U.utf8_pop(f.query)
                f.q_t0 = mp.get_time()
                refilter(f)
                ensure_visible(f)
            else
                Menu.back()
            end
        elseif action == 'clear' then
            f.query = ''
            refilter(f)
        elseif action == 'del' then
            local it = f.view[f.sel]
            if it and it.on_delete then
                it.on_delete(it, f)
                if f.def.build then rebuild(f, true) end
            end
        end
    end,
    on_text = function(t)
        local f = stack[#stack]
        if not f or closing or f.def.search == false or not opts.menu_type_to_search then return end
        if f.query == '' and t == ' ' then return end
        f.query = f.query .. t
        f.q_t0 = mp.get_time()
        refilter(f)
        f.scroll = 0
        ensure_visible(f)
    end,
    on_wheel = function(dir)
        local f = stack[#stack]
        if not f or closing then return end
        f.scroll = U.clamp(f.scroll + dir * 3, 0, max(0, #f.view - f.rows))
        -- keep the selection inside the visible window
        if f.sel - 1 < f.scroll then f.sel = first_selectable(f.view, f.scroll + 1, 1)
        elseif f.sel > f.scroll + f.rows then f.sel = first_selectable(f.view, f.scroll + f.rows, -1) end
        nav_at = mp.get_time()
    end,
    on_back = function() Menu.back() end,
}

-- Drawing ----------------------------------------------------------------------------------------------------------------

local function line_height(size) return size * Font.em_per_fs('regular') * 1.5 end

-- The info column is laid out first (a list of text commands and its height) so the panel can hug its content.
local function info_layout(ctx, f, dw)
    local P, px, fs = ctx.P, ctx.px, ctx.fs
    local cmds = {}
    local function text(x, y, str, o) cmds[#cmds + 1] = {x = x, y = y, str = str, o = o} end
    local item = f.view[f.sel]
    local x, y, w = px(26), px(16), dw - px(46)
    if item and not item.separator then
        if item.number or item.track_id then
            local prefix=item.number and 'CHAPTER' or 'TRACK'
            local tag=string.format('%s  %02d',prefix,item.number or item.track_id)
            text(x,y+px(6),tag,{font='semibold',size=fs(10.75),sp=ctx.scale*1.6,color=P.mute,max_w=w*0.52})
            if item.active then
                text(x+w,y+px(6),item.number and 'CURRENT' or 'SELECTED',
                    {font='semibold',size=fs(10.75),sp=ctx.scale*1.45,an=6,color=P.ink,max_w=w*0.46})
            end
            y=y+px(21)
        end
        local tsz = fs(18)
        local lines = G.wrap('medium', item.title or '', tsz, w, 0, 3)
        local lh = line_height(tsz)
        for k, ln in ipairs(lines) do
            text(x, y + (k - 0.5) * lh, ln, {font = 'medium', size = tsz, color = P.ink, valign = 'mixed'})
        end
        y = floor(y + #lines * lh + 0.5) + px(10)
        -- Show the actual choices and shortcuts for branches parsed from input.conf.
        if type(item.submenu)=='table' and item.submenu.items then
            local entries=item.submenu.items
            local count=0
            local step=max(px(27),line_height(fs(13.5)))
            cmds[#cmds+1]={rule=true,x=x,y=y,w=w}
            y=y+px(9)
            local limit=max(2,min(7,floor((ctx.H-px(390))/step)))
            for _,e in ipairs(entries) do
                if not e.separator and count<limit then
                    local name=(e.title or ''):gsub('%s*%b()','')
                    local hint=e.hint or ''
                    local mid=y+step/2
                    local key_w=min(w*0.43,Font.width('medium',hint,fs(11),ctx.scale)+px(12))
                    if hint~='' then
                        cmds[#cmds+1]={key=true,x=x+w-key_w,y=mid,w=key_w,h=max(px(19),fs(15))}
                        text(x+w-key_w/2,mid,hint,{size=fs(11),font='medium',color=P.ink,an=5,
                            sp=ctx.scale,max_w=key_w-px(10)})
                    else
                        key_w=0
                    end
                    text(x,mid,name,{size=fs(14),color=P.ink2,max_w=w-key_w-px(10),valign='mixed'})
                    y=y+step
                    count=count+1
                end
            end
            if count<#entries then
                text(x,y+step/2,'+ '..(#entries-count)..' MORE',{font='semibold',size=fs(11),color=P.mute,sp=ctx.scale})
                y=y+step
            end
            return cmds,floor(y+px(15))
        end
        local rows = {}
        if not item.track_id and item.hint and item.hint ~= '' then rows[#rows + 1] = {item.key_label or 'Value', item.hint} end
        for _, d in ipairs(item.details or {}) do rows[#rows + 1] = d end
        local about = item.description ~= '' and item.description
        if #rows > 0 or about then cmds[#cmds + 1] = {rule = true, x = x, y = y, w = w} end
        y = y + px(14)
        local lsz, vsz = fs(11), fs(13.5)
        for _, r in ipairs(rows) do
            text(x, y + px(8), upper(r[1]), {font = 'semibold', size = lsz, color = P.mute, sp = ctx.scale*1.1, max_w = px(96)})
            local vl = G.wrap('regular', tostring(r[2]), vsz, w - px(100), 0, 2)
            for k, ln in ipairs(vl) do
                text(x + px(100), y + px(8) + (k - 1) * line_height(vsz) * 0.9, ln,
                    {font = 'regular', size = vsz, color = P.ink2, valign = 'mixed'})
            end
            y = y + max(px(22), #vl * line_height(vsz) * 0.9 + px(4))
        end
        if item.span and S.dur>0 and item.span[2] and item.span[2]>item.span[1] then
            local l=U.clamp(item.span[1]/S.dur,0,1)
            local t=U.clamp(item.span[2]/S.dur,l,1)
            y=y+px(11)
            cmds[#cmds+1]={span=true,x=x,y=y,w=w,from=l,to=t}
            y=y+px(23)
            local hours=S.dur>=3600
            text(x,y,U.time(0,hours),{font='medium',size=fs(11),color=P.mute,sp=ctx.scale*0.6})
            text(x+w,y,U.time(S.dur,hours),{font='medium',size=fs(11),color=P.mute,sp=ctx.scale*0.6,an=6})
            y=y+px(6)
        end
        if about then
            if #rows > 0 then y = y + px(6) end
            local dsz = fs(14.5)
            local dl = G.wrap('regular', about, dsz, w, 0, 6)
            for k, ln in ipairs(dl) do
                text(x, y + (k - 0.5) * line_height(dsz), ln, {font = 'regular', size = dsz, color = P.ink2, valign = 'mixed'})
            end
            y = y + #dl * line_height(dsz)
        end
    else
        if f.query~='' then
            text(x,y+px(8),'SEARCH',{font='semibold',size=fs(11),color=P.mute,sp=ctx.scale*1.6})
            text(x,y+px(36),'Press Esc to show all entries.',{size=fs(14),color=P.ink,max_w=w,valign='mixed'})
            y=y+px(48)
        else
            text(x,y+px(10),f.def.empty or 'No selection',{size=fs(14),color=P.ink2,max_w=w})
            y=y+px(24)
        end
    end
    return cmds, floor(y + 0.5) + px(16)
end

-- Main menu only. The status card reads the active file and tracks from the player.
local function status(ctx,x,y,w,h,alpha)
    local c,P,px,fs = ctx.c,ctx.P,ctx.px,ctx.fs
    ctx.playback_status=true
    local left,right = x+px(20),x+w-px(20)
    local dy = px(19)
    HUD.panel(ctx,x,y,w,h)
    c:rect(x,y,w,px(38),P.ink,1)
    c:push_a(alpha)
    Icons.draw(c,S.pause and 'pause' or 'play',left+px(5),y+dy,px(13),P.paper,1)
    c:text(left+px(22),y+dy,S.eof and 'END' or (S.pause and 'PAUSED' or 'PLAYING'),
        {font='medium',size=fs(12),sp=px(2),color=P.paper,max_w=w*0.32})
    local stamp=U.time(S.pos or 0,S.dur>=3600)..(S.dur>0 and ('   /   '..U.time(S.dur)) or '')
    c:text(right,y+dy,stamp,{an=6,font='medium',size=fs(12),color=P.paper,sp=ctx.scale*0.8,max_w=w*0.5})
    c:text(left,y+px(64),S.title~='' and S.title or 'Untitled',
        {font='medium',size=fs(20),color=P.ink,max_w=right-left,valign='mixed'})
    local bar=y+px(88)
    c:rect(left,bar,right-left,px(3),P.ink,0.22)
    if S.dur>0 then
        local pos=(right-left)*U.clamp(S.pos/S.dur,0,1)
        c:rect(left,bar,pos,px(3),P.ink,1)
        c:diamond(left+pos,bar+px(1.5),px(5),P.paper,1)
        c:diamond(left+pos,bar+px(1.5),px(3.5),P.accent,1)
    end
    local function row(i,label,value)
        local cy=y+px(115+26*i)
        c:text(left,cy,label,{font='semibold',size=fs(10.75),sp=ctx.scale*1.6,color=P.mute,max_w=w*0.30})
        c:text(right,cy,value,{font='medium',size=fs(13.5),color=P.ink,an=6,max_w=w*0.55,valign='mixed'})
    end
    local chapter=HUD.chapter_at(S.pos)
    row(0,'CHAPTER',chapter and chapter~='' and chapter or (#S.chapters>0 and tostring(mp.get_property_number('chapter',-1)+1) or '—'))
    if S.n_audio==0 and S.video then
        local v=S.video
        local detail=upper(v.codec or 'Video'):gsub('^H264$','H.264'):gsub('^HEVC$','H.265')
        if v['demux-w'] and v['demux-h'] then
            detail=detail..'   /   '..v['demux-w']..'\195\151'..v['demux-h']
        end
        row(1,'VIDEO',detail)
    else
        row(1,'AUDIO',S.audio and provider.track_name(S.audio) or 'Off')
    end
    row(2,'SUBTITLES',S.sub and (S.sub_hidden and 'Hidden' or provider.track_name(S.sub)) or (S.n_sub>0 and 'Off' or '—'))
    c:pop_a()
end

local function draw_info(ctx,cmds,dx,py,dw,dh,alpha,slide)
    local c,P,px,line=ctx.c,ctx.P,ctx.px,ctx.line
    HUD.panel(ctx,dx,py,dw,dh)
    c:clip_push(dx,py,dw,dh)
    c:rect(dx,py,px(4),dh,P.ink,0.96)
    c:rect(dx+px(7),py,line,dh,P.ink,0.7)
    c:push_t(slide,0)
    c:push_a(alpha)
    for _,cmd in ipairs(cmds) do
        if cmd.span then
            local h=px(5)
            local x,y=dx+cmd.x,py+cmd.y
            local from,to=x+cmd.w*cmd.from,x+cmd.w*cmd.to
            c:rect(x,y,cmd.w,h,P.ink,0.22)
            if #S.chapters<80 then
                for _,ch in ipairs(S.chapters) do
                    local t=ch.time and ch.time/S.dur
                    if t and t>0 and t<1 then
                        c:rect(x+cmd.w*t,y-h/2,ctx.line,h*2,P.ink,0.42)
                    end
                end
            end
            c:rect(from,y,max(1,to-from),h,P.ink,1)
            c:diamond(from,y+h/2,h*1.25,P.paper,1)
            c:diamond(from,y+h/2,h*0.86,P.accent,1)
            c:rect(to,y-h/2,ctx.line,h*2,P.ink,1)
        elseif cmd.key then
            local x,y=dx+cmd.x,py+cmd.y-cmd.h/2
            c:rect(x,y,cmd.w,cmd.h,P.ink,0.085)
            c:rect(x,y+cmd.h-line,cmd.w,line,P.ink,0.36)
        elseif cmd.rule then
            c:rect(dx+cmd.x,py+cmd.y,cmd.w,line,P.ink,0.38)
        else
            c:text(dx+cmd.x,py+cmd.y,cmd.str,cmd.o)
        end
    end
    c:pop_a()
    c:pop_t()
    c:clip_pop()
end

local function chip(ctx, x, cy, key, label)
    local c, P, px, fs = ctx.c, ctx.P, ctx.px, ctx.fs
    local ksz, ksp = fs(10.5), px(1.2)
    x = floor(x + 0.5)
    local kw = floor(Font.width('semibold', key, ksz, ksp) + 0.5) + px(14)
    c:rect(x, U.edge(cy - px(10)), kw, px(20), P.ink, 1)
    c:text(x + kw / 2, cy, key, {font = 'semibold', size = ksz, color = P.paper, sp = ksp, an = 5})
    local lw = c:text(x + kw + px(8), cy, label, {font = 'regular', size = fs(11), color = P.ink2, sp = px(1.4)})
    return kw + px(8) + lw + px(20)
end

local function finalize()
    stack = {}
    closing = false
    close_at = 0
end

-- The soft dark edge around an open menu is a blur as large as the window and by far the dearest thing to draw: about
-- 25 ms at 1440p, four refreshes at 165 Hz, in the middle of the first menu's opening. libass keeps what it has drawn,
-- so nier shows the edge ahead of time, too faint to be seen, for the first half second after the window got its size.
local warm_ups, warm_w, warm_h, warm_end = 3, 0, 0, 0       -- the first sizes only, or dragging the window's edge would stutter

function Menu.warm_up(ctx)
    if warm_ups > 0 and (ctx.W ~= warm_w or ctx.H ~= warm_h) then
        warm_ups, warm_w, warm_h, warm_end = warm_ups - 1, ctx.W, ctx.H, ctx.now + 0.5
    end
    if ctx.now < warm_end then ctx.c:vignette(0, 0, ctx.W, ctx.H, min(ctx.o.vignette, 0.005), '000000') end
end

function Menu.draw(ctx)
    if #stack == 0 then return end
    local target = (closing and ctx.now >= close_at) and 0 or 1
    local p = ctx.A.smooth('menu:open', target, target == 1 and 10 or 12.5, 0, target == 0 and 0.1 or nil)
    if closing and target == 1 then ctx.A.keep_alive() end       -- holding for the activation pulse
    if closing and p < 0.015 then
        finalize()
        return
    end
    local f = stack[#stack]
    local c, P, px, fs, line, W, H, o = ctx.c, ctx.P, ctx.px, ctx.fs, ctx.line, ctx.W, ctx.H, ctx.o
    local live = not closing
    if live and f.def.live_interval then
        if not f.sample_due or ctx.now>=f.sample_due then
            rebuild(f,true)
            f.sample_due=ctx.now+f.def.live_interval
        end
        ctx.wake(math.max(0.01,f.sample_due-ctx.now))
    end

    -- veil: with flourish it is drawn out from the middle, together with the line the panel unfolds from
    local fancy = o.flourish
    local vw = fancy and W * U.ease.out_cubic(U.clamp(p / 0.5, 0, 1)) or W
    c:clip_push((W - vw) / 2, 0, vw, H)          -- a clip cuts the finished bitmap, a rectangle of another width is a new one
    c:rect(0, 0, W, H, P.veil, o.veil_opacity * p)
    c:clip_pop()
    -- Blurring the dark edge takes libass longer than the whole rest of the menu, and it has to do so again at most
    -- openings. So the edge comes last, once the panels stand still, instead of holding up the first frame.
    local edge = ctx.A.smooth('menu:edge', target == 1 and p > 0.9 and 1 or 0, 12.5, 0, target == 0 and 0.1 or nil)
    c:vignette(0, 0, W, H, o.vignette * edge, '000000')
    local bright=Ov.bright(P)
    if o.grid then c:grid(0,0,W,H,max(5,px(12)),1,bright,o.grid_opacity*0.49*p) end
    if W>px(560) and H>px(405) then
        local m=px(22)
        Signal.rule(c,m,m,W-2*m,ctx.scale,bright,0.55*p,1)
        Signal.rule(c,m,H-m,W-2*m,ctx.scale,bright,0.55*p,-1)
    end
    if live then c:hit(0, 0, W, H, 'menu:veil', {on_click = Menu.close}) end

    -- geometry
    local rowH = px(o.menu_item_height)
    local panelW = min(px(o.menu_width), W - px(24))
    local descW = (o.menu_description and W >= panelW + px(420)) and min(px(360), floor(panelW * 0.86)) or 0
    local gap = descW > 0 and px(26) or 0
    local groupW = panelW + gap + descW
    local gx = floor((W - groupW) / 2)
    local head_h, foot_h = px(60), px(45)
    local search_t = f.query ~= '' and px(46) or 0
    local search_h = fancy and ctx.A.smooth('menu:sh:' .. f.uid, search_t, 20, search_t, 1) or search_t
    local avail = H - px(94) - head_h - foot_h - search_t
    local rows = max(f.query~='' and 1 or 2, min(#f.view, floor(avail / rowH)))
    if #f.view == 0 then rows = 2 end
    f.rows = rows
    ensure_visible(f)
    -- the list height follows the number of rows smoothly (typing in the search field, another menu): the panel
    -- grows and shrinks around its middle instead of jumping
    local rows_s = fancy and ctx.A.smooth('menu:rows:' .. stack[1].uid, rows, 16, rows) or rows
    local body_h = rows_s * rowH
    local panelH = head_h + search_h + body_h + foot_h
    local py = floor((H - panelH) / 2)
    local summary = (not S.idle and descW>0 and f.def.id=='main' and panelH>=px(386) and f.query=='') and px(194) or 0
    local offset = summary>0 and summary+px(18) or 0
    -- hover selects, unless the keyboard (or wheel) moved the selection more recently than the pointer
    local hid = ctx.hover_id
    if live and hid and hid:sub(1, 9) == 'menu:row:' and S.mouse_moved_at > nav_at then
        local i = tonumber(hid:sub(10))
        if i and f.view[i] and selectable(f.view[i]) then f.sel = i end
    end

    local info_cmds, info_h
    if descW > 0 then
        local want
        info_cmds, want = info_layout(ctx, f, descW)
        -- a short list must not cut the details off: the column may be taller than the list, down to the window's edge
        info_h = ctx.A.smooth('menu:infoh:' .. stack[1].uid, U.clamp(want, px(80), max(px(80), H - py - offset - px(44))), 18, nil, 1)
    end
    local groupH = max(panelH, offset+(info_h or 0))

    local pw2=math.min(descW,px(260))
    local ph2=math.floor(pw2*134/240)
    local y2=py+offset+math.floor(info_h or 0)+px(12)
    if live and f.def.id=='continue' and p>0.97 and descW>0 and y2+ph2<H-px(12) then
        Library.preview(f.view[f.sel],gx+panelW+gap,y2,pw2,ph2)
    else Library.hide() end

    -- Only a click outside the panels dismisses this menu. Real rows take precedence.
    if live then
        c:hit(gx,py,panelW,panelH,'menu:paper',{})
        if descW>0 then
            if summary>0 then c:hit(gx+panelW+gap,py,descW,summary,'menu:status',{}) end
            c:hit(gx+panelW+gap,py+offset,descW,info_h,'menu:details',{})
        end
    end

    -- unfold animation: a line grows sideways, then opens vertically
    local pw = U.ease.out_cubic(U.clamp(p / 0.45, 0, 1))
    local ph = U.ease.out_cubic(U.clamp((p - 0.12) / 0.88, 0, 1))
    local cw = floor(groupW * pw)
    local ch = max(line * 2, floor(panelH * ph))
    local cx0 = gx + floor((groupW - cw) / 2)
    local cy0 = py + floor((panelH - ch) / 2)
    local gh = ch + (groupH - panelH) * ph          -- the same window for the info column, down to its own lower edge
    local content_a = U.clamp((p - 0.3) / 0.5, 0, 1)

    if o.shadows then
        c:clip_push(cx0,cy0,cw+px(6),gh+px(6))
        c:rect(gx+px(5),py+px(5),panelW,panelH,P.veil,0.38)
        c:clip_pop()
    end
    c:clip_push(cx0,cy0,cw,ch)
    HUD.panel(ctx,gx,py,panelW,panelH,{shadow=false})

    -- content transition when navigating between frames
    local age = ctx.A.age(f.born)
    local tt = U.clamp(age / 0.24, 0, 1)
    local e = U.ease.out_cubic(tt)
    if tt < 1 or (fancy and age < 0.7) then ctx.A.keep_alive() end
    c:push_t((1 - e) * px(28) * f.dir, 0)
    c:push_a(content_a * (0.25 + 0.75 * e))

    -- A dark running head, with one control for stepping back up the tree.
    local hcy = py+(head_h-px(8))/2
    local depth=#stack
    local tx=gx+px(53)
    c:rect(gx,py,panelW,head_h-px(8),P.ink,1)
    if depth>1 then
        local id='menu:back'
        local k=HUD.hover_of(ctx,id)
        local w=head_h-px(8)
        c:rect(gx,py,w,w,P.paper,k*0.18)
        Icons.draw(c,'chevron',gx+w/2-px(3)*k,hcy,px(22),P.paper,1,'l')
        if live then c:hit(gx,py,w,w,id,{on_click=Menu.back}) end
        tx=gx+w+px(5)
    else
        Signal.seal(c,gx+px(26),hcy,px(13),P.paper,1)
    end
    local n_sel,rank=0,0
    for i,it in ipairs(f.view) do
        if selectable(it) then
            n_sel=n_sel+1
            if i<=f.sel then rank=n_sel end
        end
    end
    local counter=string.format('%02d  /  %02d',rank,n_sel)
    local cw_txt=c:text(gx+panelW-px(19),hcy,counter,{font='medium',size=fs(12),color=P.paper,sp=ctx.scale*1.35,an=6})
    local title=f.def.id=='main' and 'SYSTEM' or upper(f.def.title or '')
    local tmax=panelW-(tx-gx)-cw_txt-px(32)
    local tops
    if fancy and age<0.7 then tops=function(i) return U.seg((age-0.045)*60,i-1,i) end end
    local kicker=f.def.kicker or (depth>1 and stack[depth-1].def.title or nil)
    if kicker and upper(kicker)==title then kicker=nil end
    if kicker then
        c:text(tx,hcy-px(10),upper(kicker),{font='medium',size=fs(10),color=P.paper,op=0.76,sp=px(2),max_w=tmax})
        c:text(tx,hcy+px(9),title,{font='medium',size=fs(15),color=P.paper,sp=ctx.scale*2.35,max_w=tmax,ops=tops})
    else
        c:text(tx,hcy,title,{font='medium',size=fs(19),color=P.paper,sp=ctx.scale*3.4,max_w=tmax,ops=tops})
    end

    -- search field
    local ly = py + head_h + search_h
    if search_h > 0 then
        local sy = py + head_h
        HUD.recess(ctx, gx + px(10), sy + px(6), panelW - px(20), search_h - px(12))
        c:frame(gx + px(10), sy + px(6), panelW - px(20), search_h - px(12), line, P.ink, 0.35)
        Icons.draw(c, 'search', gx + px(30), sy + search_h / 2, px(18), P.ink, 1)
        local qw = c:text(gx + px(48), sy + search_h / 2, Font.query(f.query,fs(15),panelW-px(150)), {font = 'medium', size = fs(15), color = P.ink,
            max_w = panelW - px(150), valign = 'mixed'})
        local cur_on = true
        if fancy and o.ambient_motion and ctx.A.speed > 0 then
            -- solid while typing, blinking when left alone
            local since = ctx.now - f.q_t0
            local blink_ph = since % 1.1
            cur_on = since < 0.4 or blink_ph < 0.65
            ctx.wake(((blink_ph < 0.65) and 0.65 or 1.1) - blink_ph + 0.01)
        end
        if cur_on then c:rect(floor(gx + px(48) + qw + px(3)), U.edge(sy + search_h / 2) - px(9), line * 2, px(18), P.ink, 1) end
        c:text(gx + panelW - px(22), sy + search_h / 2, string.format('%d FOUND', #f.view),
            {font = 'regular', size = fs(10.5), color = P.mute, sp = px(1.5), an = 6})
    end

    -- list
    local rx, rw = gx + px(22), panelW - px(40)
    local top = ctx.A.smooth('menu:scroll:' .. f.uid, f.scroll, 20, f.scroll)
    local bar_row = ctx.A.spring('menu:bar:' .. f.uid, f.sel, 640, 0.8, f.sel)
    c:clip_push(gx, ly, panelW, body_h)
    local first, last = max(1, floor(top) + 1), min(#f.view, ceil(top + rows) + 1)

    -- remember when a row's value or active mark changed so the change can animate (value roll, diamond pop);
    -- a row that is seen for the first time never animates
    if fancy then
        for i = first, last do
            local item = f.view[i]
            if not item.separator then
                local key = item.row_key or i
                local rec = f.hints[key]
                local act = item.active and true or false
                if not rec then
                    f.hints[key] = {text = item.hint, active = act, t0 = -10, a0 = -10}
                else
                    if rec.text ~= item.hint then rec.prev, rec.text, rec.t0 = rec.text, item.hint, ctx.now end
                    if rec.active ~= act then rec.active, rec.a0 = act, ctx.now end
                end
            end
        end
    end

    -- entrance of row i: the rows slide in one after another when a frame opens
    local function row_in(i)
        if not fancy or age > 0.8 then return 1 end
        local d = min(0.3, (i - first) * 0.03)
        return U.ease.out_cubic(U.seg(age, d, d + 0.22))
    end

    -- Quiet backing strips, with a square marker on each command.
    for i=first,last do
        if not f.view[i].separator then
            local sy=ly+(i-1-top)*rowH
            c:rect(rx,sy+px(2),rw,rowH-px(4),P.ink,0.084*row_in(i))
        end
    end
    local function draw_rows(col_title, col_hint, col_sep, register)
        local function hint_o(op)
            return {font = 'regular', size = fs(12), color = col_hint, op = op, sp = px(1.2), an = 6, max_w = rw * 0.42}
        end
        for i = first, last do
            local item = f.view[i]
            local y = ly + (i - 1 - top) * rowH
            local cy = y + rowH / 2
            if item.separator then
                if item.title and item.title ~= '' then
                    Ov.heading(ctx, rx + px(8), cy, rw - px(16), item.title, col_sep)
                else
                    c:rect(rx + px(14), U.edge(cy - line / 2), rw - px(28), line, col_sep, 0.35)
                end
            else
                -- the hit region is registered before the slide offset, so it sits where the row ends up
                if register and live then
                    c:hit(rx, y, rw, rowH, 'menu:row:' .. i, {on_click = function() activate(f, f.view[i]) end})
                end
                local ra = row_in(i)
                if ra < 1 then c:push_a(ra); c:push_t((1 - ra) * px(14), 0) end
                local dim = item.disabled and 0.4 or 1
                local right = rx + rw - px(16)
                -- rows lean to the right as the selection bar passes over them
                local lean = fancy and px(5) * max(0, 1 - math.abs(i - bar_row)) or 0
                if item.submenu then
                    Icons.draw(c, 'chevron', right - px(6) + lean * 0.6, cy, px(18), col_title, dim, 'r')
                    right = right - px(26)
                end
                local rec = fancy and f.hints[item.row_key or i] or nil
                if item.hint and item.hint ~= '' then
                    local hp = (rec and rec.prev) and ctx.A.prog(rec.t0, 0.25) or 1
                    local hw
                    if hp < 1 then
                        -- a changed value rolls: the old one rises out while the new one comes up from below
                        local re = U.ease.out_cubic(hp)
                        c:clip_push(rx, y, rw, rowH)
                        c:text(right, cy - px(12) * re, upper(rec.prev), hint_o(dim * (1 - re)))
                        hw = c:text(right, cy + px(12) * (1 - re), upper(item.hint), hint_o(dim * re))
                        c:clip_pop()
                    else
                        hw = c:text(right, cy, upper(item.hint), hint_o(dim))
                    end
                    right = right - hw - px(16)
                end
                local ax = rx + px(19) + lean
                if item.number then
                    local num=string.format('%02d',item.number)
                    local colour=item.active and col_title or col_hint
                    c:text(ax,cy,num,{font='semibold',size=fs(11.5),sp=ctx.scale,an=5,
                        color=colour,op=dim,max_w=px(33)})
                    if item.active then c:diamond(ax,cy+px(11),px(3),col_title,dim) end
                elseif item.active then
                    local r = px(6)
                    if rec then r = r * U.ease.out_back(ctx.A.prog(rec.a0, 0.3)) end      -- pops in when it becomes active
                    c:diamond(ax,cy,r,col_title,dim)
                elseif not item.icon then
                    c:rect(ax-px(4),cy-px(4),px(8),px(8),col_title,0.72*dim)
                end
                if item.icon then Icons.draw(c, item.icon, ax, cy, px(19), col_title, dim) end
                -- the same room for every row, so a long title is not cut at another letter once it is selected
                local room = right - rx - px(39) - (fancy and px(5) or 0)
                c:text(rx + px(39) + lean, cy, item.title or '', {font = item.active and 'medium' or 'regular', size = fs(16),
                    color = col_title, op = dim, max_w = room, narrow = 0.95, valign = 'mixed'})
                if ra < 1 then c:pop_t(); c:pop_a() end
            end
        end
    end

    if #f.view == 0 then
        c:text(gx + panelW / 2, ly + rowH, upper(f.query ~= '' and 'No results' or (f.def.empty or 'Nothing here')),
            {font = 'regular', size = fs(13), color = P.mute, sp = px(3), an = 5})
    end
    -- ink pass, then the same rows again in paper colour, clipped to the moving selection bar
    draw_rows(P.ink, P.mute, P.ink, true)
    local sel_item = f.view[f.sel]
    if sel_item and selectable(sel_item) then
        local by = ly + (bar_row - 1 - top) * rowH + px(2)
        local barH = rowH-px(4)
        -- the bar wipes in from the left when the frame opens, with a fine inset rule on activation
        local bw = rw * (fancy and U.ease.out_cubic(U.seg(age, 0.1, 0.42)) or 1)
        local pa = 0
        if fancy and pulse.uid == f.uid then
            pa = 1 - U.seg(ctx.A.age(pulse.t0), 0, 0.22)
            if pa > 0 then ctx.A.keep_alive() end
            pa = pa * pa
        end
        local on_bar = P.paper
        if bw > 0.5 then
            if o.shadows then c:rect(rx+px(3),by+px(3),bw,barH,P.ink,0.23) end
            c:rect(rx, by, bw, barH, U.mix(P.ink, P.paper, 0.1*pa), 1)
            if pa > 0.02 then c:frame(rx+line*2,by+line*2,max(1,bw-line*4),barH-line*4,line,P.paper,pa) end
            c:clip_push(rx, by, bw, barH)
            draw_rows(on_bar, U.mix(P.paper, P.ink, 0.08), on_bar, false)
            c:clip_pop()
            local mcy = by+barH/2
            c:rect(rx-px(5),by,px(2),barH,P.ink,1)
            c:poly({rx-px(17),mcy-px(7),rx-px(8),mcy,rx-px(17),mcy+px(7)},P.ink,1)
        end
    end
    c:clip_pop()

    -- scrollbar
    if #f.view > rows then
        local sx = gx + panelW - px(10)
        local th = body_h - px(12)
        c:rect(sx, ly + px(6), line * 2, th, P.ink, 0.2)
        local thumb_h = max(px(24), th * rows / #f.view)
        local frac = (#f.view - rows) > 0 and U.clamp(top / (#f.view - rows), 0, 1) or 0
        c:rect(sx - line, ly + px(6) + (th - thumb_h) * frac, line * 4, thumb_h, P.ink, 1)
    end

    -- footer
    local fy = py + panelH - foot_h + px(4)
    c:rect(gx + px(14), fy, panelW - px(28), line, P.ink, 0.3)
    local fcy = fy + foot_h / 2 + px(1)
    local fx = gx + px(18)
    if n_sel>0 then fx = fx + chip(ctx, fx, fcy, 'ENTER', 'SELECT') end
    if fx < gx+panelW-px(113) then fx = fx + chip(ctx, fx, fcy, 'ESC', f.query~='' and 'CLEAR' or (depth > 1 and 'BACK' or 'CLOSE')) end
    if f.query=='' and f.def.search ~= false and o.menu_type_to_search and fx < gx + panelW - px(150) then
        chip(ctx, fx, fcy, 'TYPE', 'SEARCH')
    end

    c:pop_a()
    c:pop_t()
    c:clip_pop()

    if descW > 0 then
        c:clip_push(cx0, cy0, cw+px(6), gh+px(6))
        if summary>0 then status(ctx,gx+panelW+gap,py,descW,summary,content_a*e) end
        local ia = 1                       -- the text fades up again whenever the selection moves to another row
        if fancy then
            if f.info_sel ~= f.sel then f.info_sel, f.info_t0 = f.sel, ctx.now end
            ia = 0.3 + 0.7 * ctx.A.prog(f.info_t0, 0.18)
        end
        draw_info(ctx, info_cmds, gx + panelW + gap, py+offset, descW, info_h, content_a * (0.25 + 0.75 * e) * ia,
            (1 - e) * px(28) * f.dir)
        c:clip_pop()
    end
end

return Menu
