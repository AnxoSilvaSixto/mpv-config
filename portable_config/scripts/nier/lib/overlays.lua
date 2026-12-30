-- nier/lib/overlays.lua - transient layers: idle screen, pause flash, buffering, tooltips, timeline hover tip.
local U = require('lib/util')
local Font = require('lib/font')
local Icons = require('lib/icons')
local S = require('lib/state')
local Thumbs = require('lib/thumbs')

local Ov = {}

local floor, max, min = math.floor, math.max, math.min
local upper = string.upper

-- Shared bits --------------------------------------------------------------------------------------------

local Signal = require('lib/signal')
local Bloom = require('lib/bloom')

-- Section heading: small diamond, letter-spaced label, hairline with end tick.
function Ov.heading(ctx, x, y, w, label, col)
    local c, P, px, fs = ctx.c, ctx.P, ctx.px, ctx.fs
    col = col or P.ink
    c:diamond(x + px(4), y, px(3.5), col, 1)
    local tw = c:text(x + px(14), y, upper(label), {font = 'semibold', size = fs(12), color = col, sp = px(2.2)})
    local lx = floor(x + px(14) + tw + px(10) + 0.5)
    if x + w - lx > px(6) then
        c:rect(lx, U.edge(y - ctx.line / 2), x + w - lx - px(4), ctx.line, col, 0.45)
        c:rect(x + w - ctx.line, y - px(3), ctx.line, px(6), col, 0.45)
    end
end

-- Idle screen ---------------------------------------------------------------------------------------------
-- Pale Signal | paper shutter, two actionable entries and the engraved dial.
local BOOT = 0.96
local idle_st = {on = false, shown = false, t_in = 0, t_out = nil}

-- Typewriter: opacity of the i-th character, `cps` characters a second after t0.
local function typed(age, t0, cps)
    return function(i) return U.seg((age - t0) * cps, i - 1, i) end
end

-- the brighter of paper and ink: the colour of the CRT beam against the black window behind the screen
local function brightness(hex)
    return tonumber(hex:sub(1, 2), 16) + tonumber(hex:sub(3, 4), 16) + tonumber(hex:sub(5, 6), 16)
end

-- the brighter of paper and ink (day: paper, night: ink)
function Ov.bright(P)
    return brightness(P.paper) >= brightness(P.ink) and P.paper or P.ink
end

function Ov.idle(ctx)
    local A = ctx.A
    local want = ctx.idle and true or false
    if want and not idle_st.on then
        idle_st.on, idle_st.shown, idle_st.t_in, idle_st.t_out = true, true, ctx.now, nil
    elseif not want and idle_st.on then
        idle_st.on, idle_st.t_out = false, ctx.now
    end

    local boot = ctx.o.boot_animation and A.speed > 0
    local a, shutter, age = 1, 1, math.huge
    local amb = A.speed > 0 and A.age(idle_st.t_in) or nil          -- seconds on the screen; nil = no animation at all
    if boot then
        if not idle_st.shown then return end
        age = amb
        shutter = U.ease.out_expo(U.seg(age, 0.06, 0.36))              -- the paper unrolls from the middle
        if idle_st.t_out then
            local p = A.prog(idle_st.t_out, 0.32)
            if p >= 1 then idle_st.shown, idle_st.t_out = false, nil; return end
            shutter = shutter * (1 - U.ease.in_cubic(p))               -- and rolls back up when a file starts
        end
        if age < BOOT then A.keep_alive() end
    else
        idle_st.shown = false
        a = A.smooth('idle', want and 1 or 0, 9)
        if a < 0.01 then return end
    end

    local c, P, px, fs, line, W, H = ctx.c, ctx.P, ctx.px, ctx.fs, ctx.line, ctx.W, ctx.H
    local ease, seg = U.ease, U.seg
    c:push_a(a)

    -- CRT beam: a bright line that opens into the screen
    if boot and age < 0.46 then
        local bp = ease.out_cubic(seg(age, 0, 0.12))
        local fade = 1 - seg(age, 0.3, 0.46)
        c:rect(W / 2 - W * bp / 2, H / 2 - line, W * bp, line * 2, Ov.bright(P), fade)
    end
    local clipped = shutter < 0.999
    if clipped then
        local hs = H * shutter
        if hs < 1 then c:pop_a(); return end
        c:clip_push(0, (H - hs) / 2, W, hs)
    end

    c:rect(0,0,W,H,P.paper,1)
    if ctx.o.grid then c:grid(0,0,W,H,max(5,px(10)),1,P.ink,ctx.o.grid_opacity*0.62*seg(age,0.12,0.45)) end
    if ctx.o.scanlines then c:scan(0,0,W,H,max(2,px(3)),1,P.ink,0.032) end
    local m=px(26)
    local compact=W<px(740) or H<px(400) or W/H<1.38
    local scale=min(W/1120,H/632)
    local wide=not compact
    local title_s=wide and scale or min(W/530,H/456)
    local x=wide and floor(W*0.109) or floor((W-377*title_s)/2)
    local cy=floor(H*0.48)
    local function em(n) return n*title_s/Font.em_per_fs('regular') end
    local backdrop=A.smooth('idle:backdrop',ctx.modal and 0 or 1,18,1,0.12)
    local ambient=amb and ctx.o.ambient_motion and not ctx.modal
    local pulse=ambient and (amb%24)/24 or nil
    -- The only ambient movement is one small satellite in the dial.
    if ambient and wide then ctx.wake(1/12) end
    local op=seg(age,0.14,0.50)
    if ctx.o.vignette>0 then c:vignette(0,0,W,H,ctx.o.vignette*0.45,P.veil) end
    if wide then
        local size=min(H*0.84,W*0.445)
        Bloom.draw(ctx,floor(W*0.708-size/2),floor(H*0.508-size/2),size,seg(age,0.23,0.85)*(0.18+0.82*backdrop),pulse)
    end
    c:push_a(op*backdrop)
    Signal.rule(c,m,m,W-2*m,ctx.scale,P.ink,0.75,1)
    Signal.rule(c,m,H-m,W-2*m,ctx.scale,P.ink,0.75,-1)
    local left=m+px(14)
    if H>px(310) then
        local ty=m+px(38)
        Signal.seal(c,left+px(10),ty,px(12),P.ink,1)
        c:text(left+px(33),ty,'MPV   /   MEDIA PLAYER',{font='semibold',size=fs(12),sp=ctx.scale*2.35,
            color=P.ink,max_w=W-px(250)})
        local base=H-m-px(31)
        if W>px(410) then
            c:text(left,base,'DROP A FILE TO PLAY',{font='medium',size=fs(11.5),sp=ctx.scale*1.95,color=P.ink2,max_w=W*0.54})
            if ctx.o.clock then
                c:text(W-left,base,os.date('%H:%M'),{font='medium',size=fs(14),sp=ctx.scale*1.8,color=P.ink,an=6})
            end
        end
    end
    c:pop_a()
    local rise=ease.out_cubic(seg(age,0.11,0.72))
    local ts=title_s
    c:push_t(x,cy+(1-rise)*ts*15)
    c:push_a(rise*backdrop)
    Signal.endbar(c,ts*9,-ts*78,-1,ts*1.25,P.ink,1)
    c:text(27*ts,-78*ts,'STANDBY',{font='semibold',size=em(13),sp=ts*4.3,color=P.ink2})
    local word='NIER'
    local space=ts*26
    local title_fs=em(72)
    local span=Font.width('light',word,title_fs,space)
    c:text(-4*ts,-21*ts,word,{font='light',size=title_fs,sp=space,color=P.ink,
        ops=age<0.92 and typed(age,0.2,28) or nil})
    -- Two terminal bars echo the repeat sign in the transport.
    c:rect(0,26*ts,span-24*ts,max(1,ts),P.ink,0.6)
    c:diamond(span-24*ts,26*ts,3.6*ts,P.accent,1)
    c:rect(span-13*ts,19*ts,max(1,ts),14*ts,P.ink,0.88)
    c:rect(span-8*ts,19*ts,max(1,ts*3),14*ts,P.ink,1)
    local w,h=span*0.78,41*ts
    local function entry(i,id,label,icon)
        local y=(53+50*(i-1))*ts
        local level=seg(age,0.36+0.07*i,0.68+0.07*i)
        local key='idle:'..id
        local hover=ctx.hover_id==key
        local active=ctx.standby_row==i
        local k=A.smooth('idle:k:'..id,active and 1 or 0,26)
        local sink=ctx.press_id==key and 2*ts or 0
        c:push_a(level)
        c:push_t(sink,(1-level)*6*ts+sink)
        if ctx.o.shadows then c:rect(4*ts,y+4*ts,w,h,P.ink,0.21*k) end
        c:rect(0,y,w,h,P.paper2,1)
        c:rect(-6*ts,y,max(1,ts*2),h,P.ink,k)
        local mid=y+h/2
        c:poly({-21*ts,mid-7*ts,-11*ts,mid,-21*ts,mid+7*ts},P.ink,k)
        local function linework(fg,chosen)
            local ix=22*ts
            Icons.draw(c,icon,ix,mid,18*ts,fg,1)
            c:text(46*ts,mid,label,{font='medium',size=em(16.5),color=fg,sp=ts*0.85,valign='mixed'})
            if chosen and not hover then
                local dx=w-ts*23
                -- Return key. A mouse press still has a right-pointing arrow.
                c:poly({dx+6*ts,mid-6*ts,dx+8*ts,mid-6*ts,dx+8*ts,mid+2*ts,
                    dx-3*ts,mid+2*ts,dx-3*ts,mid+6*ts,dx-9*ts,mid+ts,dx-3*ts,mid-4*ts,dx-3*ts,mid,dx+6*ts,mid},fg,1)
            else
                Icons.draw(c,'chevron',w-ts*(21-(hover and 3 or 0)),mid,15*ts,fg,1,'r')
            end
        end
        if k<0.999 then linework(P.ink,false) end
        if k>0.001 then
            c:clip_push(0,y,w*k,h)
            c:rect(0,y,w,h,P.ink,1)
            linework(P.paper,true)
            c:clip_pop()
        end
        if want and not ctx.modal then
            c:hit(0,y,w,h,key,{on_click=function() Ov.open_menu(id) end})
        end
        c:pop_t()
        c:pop_a()
    end
    entry(1,'browse','Open file','folder')
    entry(2,'interface','Interface','sliders')
    c:pop_a()
    c:pop_t()
    if clipped then c:clip_pop() end
    c:pop_a()
end

-- Pause / play flash --------------------------------------------------------------------------------------

local flash = {t0 = -10, kind = 'pause'}

function Ov.flash(kind, now) flash.t0, flash.kind = now, kind end

function Ov.pause_flash(ctx)
    local age = ctx.A.age(flash.t0)
    local life = 0.54
    if age < 0 or age > life then return end
    ctx.A.keep_alive()
    local c, P, px = ctx.c, ctx.P, ctx.px
    local fancy = ctx.o.flourish
    local p = age / life
    local op = (1 - p) ^ 1.6
    local pop = U.ease.out_back(min(1, age / 0.28))
    local size = px(67) * (0.7 + 0.3 * pop)
    local cx, cy = ctx.W / 2, ctx.H / 2
    if fancy then
        -- two diamond rings spread out from behind the tile and a scan line crosses the screen
        for i = 0, 1 do
            local rp = U.seg(age, 0.04 + i * 0.12, 0.6 + i * 0.12)
            if rp > 0 and rp < 1 then
                c:diamond_ring(cx, cy, size * (0.62 + 0.95 * U.ease.out_cubic(rp)), ctx.line * 2, P.ink, 0.5 * (1 - rp))
            end
        end
        local sp = U.seg(age, 0, 0.35)
        if sp < 1 then
            local half = ctx.W / 2 * U.ease.out_expo(sp)
            c:rect(cx - half, cy - ctx.line / 2, half * 2, ctx.line, P.ink, 0.5 * (1 - sp))
        end
    end
    c:push_a(op)
    local inv = fancy and (1 - U.seg(age, 0, 0.14)) or 0           -- the tile starts inked and settles to paper
    if ctx.o.shadows then c:rect(cx - size / 2 + px(5), cy - size / 2 + px(5), size, size, P.ink, 0.25) end
    c:rect(cx - size / 2, cy - size / 2, size, size, U.mix(P.paper, P.ink, inv), 0.96)
    c:frame(cx - size / 2, cy - size / 2, size, size, ctx.line * 2, P.ink, 1)
    if fancy then
        -- the icon morphs from the opposite state into the new one
        local m = U.ease.out_cubic(U.seg(age, 0.02, 0.32))
        Icons.draw(c, 'morph', cx, cy, size * 0.62, U.mix(P.ink, P.paper, inv), 1, {p = flash.kind == 'pause' and m or (1 - m)}, true)
    else
        Icons.draw(c, flash.kind, cx, cy, size * 0.62, P.ink, 1, nil, true)
    end
    local grow = px(24) * U.ease.out_cubic(min(1, age / 0.5))
    local bs = size + px(14) + grow
    c:brackets(cx - bs / 2, cy - bs / 2, bs, bs, px(12), ctx.line, P.ink, 0.9)
    c:pop_a()
end

-- Persistent PAUSED tag --------------------------------------------------------------------------------------

-- Small tag in the top-left corner while paused and the HUD is away (the full HUD would sit on top of the subtitles).
local tag = {on = false, t0 = 0}

function Ov.pause_tag(ctx)
    local want = ctx.o.pause_indicator and S.pause and not S.idle and not S.eof and ctx.vis_top < 0.3
    if want and not tag.on then
        tag.t0 = ctx.now
        if ctx.A.get('pause_tag', 0) < 0.02 then ctx.A.set('pause_tag:x', 0) end      -- in from the edge every time
    end
    tag.on = want and true or false
    -- the title bar comes in over the same corner: the tag is gone before two texts could be read through each other
    local a = ctx.A.smooth('pause_tag', want and 1 or 0, 14) * (1 - min(1, ctx.vis_top / 0.3))
    if a < 0.02 then return end
    local c, P, px, fs, line = ctx.c, ctx.P, ctx.px, ctx.fs, ctx.line
    local fancy = ctx.o.flourish
    local age = fancy and ctx.A.age(tag.t0) or math.huge
    local label = 'PAUSED'
    local f, sp = fs(12.5), px(3)
    local bs = px(30)
    local w, h = bs + px(16) + Font.width('semibold', label, f, sp) + px(14), bs
    if fancy then w = w + px(14) end                                  -- room for the light at the end
    local x, y = px(20) - (1 - a) * px(14), px(20)
    if fancy then
        -- springs in from the left edge and overshoots a little before it settles
        x = px(20) - (1 - ctx.A.spring('pause_tag:x', want and 1 or 0, 230, 0.6, 0)) * px(46)
    end
    local inked = fancy and (1 - U.seg(age, 0.05, 0.3)) or 0         -- the tag lands inked and settles to paper
    c:push_a(a)
    if ctx.o.shadows then c:rect(x + px(3), y + px(3), w, h, P.ink, 0.22) end
    c:rect(x, y, w, h, U.mix(P.paper, P.ink, inked), 0.96)
    c:rect(x + bs + px(3),y,line,h,P.ink,0.7)
    c:rect(x, y, bs, h, P.ink, 1)
    Icons.draw(c, 'morph', x + bs / 2, y + h / 2, px(17), P.paper, 1, {p = fancy and U.ease.out_cubic(U.seg(age, 0.05, 0.35)) or 1})
    c:text(x + bs + px(16), y + h / 2, label, {font = 'semibold', size = f, color = U.mix(P.ink, P.paper, inked), sp = sp,
        ops = (fancy and age < 0.6) and function(i) return U.seg((age - 0.15) * 24, i - 1, i) end or nil})
    if fancy then
        -- a small light blinks at the end of the tag while ambient motion is on, and just stays lit otherwise
        local on = true
        if ctx.o.ambient_motion and ctx.A.speed > 0 and age ~= math.huge then
            local ph = age % 1.1
            on = ph < 0.6
            ctx.wake(((on and 0.6 or 1.1) - ph) / ctx.A.speed + 0.01)
        end
        c:diamond(x + w - px(14), y + h / 2, px(3.2), U.mix(P.ink, P.paper, inked), on and 0.9 or 0.2)
    end
    c:pop_a()
end

-- Buffering ---------------------------------------------------------------------------------------------------

function Ov.buffering(ctx)
    local want = S.buffering and not S.idle
    local a = ctx.A.smooth('buffering', want and 1 or 0, 10, nil, not want and 0.2 or nil)
    if a < 0.02 then return end
    ctx.A.keep_alive()
    local c, P, px, fs = ctx.c, ctx.P, ctx.px, ctx.fs
    local label = 'BUFFERING'
    local f, sp = fs(13), px(3)
    local tw = Font.width('semibold', label, f, sp)
    local w, h = px(54) + floor(tw + 0.5) + px(26), px(42)
    local x, y = floor((ctx.W - w) / 2), floor((ctx.H - h) / 2)
    c:push_a(a)
    if ctx.o.shadows then c:rect(x + px(4), y + px(4), w, h, P.ink, 0.22) end
    c:rect(x, y, w, h, P.paper, 0.96)
    c:frame(x, y, w, h, ctx.line, P.ink, 0.95)
    local phase = (ctx.now * 2.2) % 4
    for i = 0, 2 do
        local d = (phase - i) % 4
        local k = d < 1 and (1 - d) or 0
        local s = px(8)
        c:rect(x + px(16) + i * px(12), U.edge(y + (h - s) / 2), s, s, P.ink, 0.25 + 0.75 * k)
    end
    c:text(x + px(54), y + h / 2, label, {font = 'semibold', size = f, color = P.ink, sp = sp})
    c:pop_a()
end

-- Tooltips -------------------------------------------------------------------------------------------------------

local tip = {id = nil, t0 = 0, last = nil, was = false, t_show = 0, seen = -10, quick = false}

-- unfold (0..1, nil = fully open): the chip grows out from its middle and the text is revealed with it
local function chip(ctx, cx, anchor_y, text, below, alpha, unfold)
    local c, P, px, fs = ctx.c, ctx.P, ctx.px, ctx.fs
    local f, sp = fs(12), ctx.scale*1.35
    text = Font.fit('medium',upper(text),f,ctx.W-px(54),sp)
    local tw = Font.width('medium', text, f, sp)
    local w, h = floor(tw + 0.5) + px(22), px(26)
    local x = floor(U.clamp(cx - w / 2, px(16), ctx.W - px(16) - w) + 0.5)
    if not below and ctx.caption_top then anchor_y=min(anchor_y,ctx.caption_top) end
    local y = below and (anchor_y + px(8)) or max(px(4),anchor_y - px(8) - h)
    local we = (unfold and unfold < 1) and max(1, w * unfold) or w
    local xe = x + (w - we) / 2
    c:push_a(alpha)
    if ctx.o.shadows then c:rect(xe + px(3), y + px(3), we, h, P.veil, 0.3) end
    c:rect(xe, y, we, h, P.ink, 1)
    if we < w then c:clip_push(xe, y, we, h) end
    c:text(x + w / 2, y + h / 2, text, {font = 'medium', size = f, color = P.paper, an = 5, sp = sp})
    if we < w then c:clip_pop() end
    if we > px(14) then
        local tx = U.clamp(cx,xe+px(6),xe+we-px(6))
        local ty = below and y or y+h
        c:poly({tx-px(4),ty,tx+px(4),ty,tx,ty+(below and -1 or 1)*px(4)}, P.ink,1)
    end
    c:pop_a()
end

-- Button label that appears after the pointer rests on a control for a moment. While one is up the next control shows
-- its own at once: the label then follows the pointer along the row instead of leaving and coming back.
function Ov.tooltip(ctx)
    local A = ctx.A
    local t = ctx.tip
    -- Avoid leaving a stale button label inside the preview bitmap.
    if ctx.tl_hover or ctx.tip_box then
        tip.id,tip.last,tip.was=nil,nil,false
        A.set('tip',0)
        return
    end
    local id = t and t.id or nil
    if id ~= tip.id then
        tip.id, tip.t0, tip.quick = id, ctx.now, id ~= nil and ctx.now - tip.seen < 0.25
    end
    local show = t ~= nil and (tip.quick or ctx.now - tip.t0 > 0.32)
    if t and not show then ctx.wake(max(0, 0.32 - (ctx.now - tip.t0)) + 0.005) end      -- the end of the wait needs a frame
    if show then
        if not tip.was then
            tip.t_show = tip.quick and -10 or ctx.now
            if tip.quick then A.set('tip', 1) end
        end
        tip.seen = ctx.now
        tip.last = t
        -- above the panel, not above the button: there it would hide the timeline and the time next to it
        if not t.below and ctx.bottom_top then t.y = min(t.y, ctx.bottom_top) end
    end
    tip.was = show
    local a = A.smooth('tip', show and 1 or 0, 22, nil, not show and 0.2 or nil)
    if a < 0.02 then return end
    local l = tip.last
    if l then
        chip(ctx, l.x, l.y, l.text, l.below, a, ctx.o.flourish and U.ease.out_cubic(A.prog(tip.t_show, 0.2)) or nil)
    end
end

-- Hover read-out above the timeline: time under the pointer and the chapter it falls into. With thumbfast available
-- it grows into a card around the preview picture (thumbfast draws the picture itself, on top of the well left here).
local tl_last

-- The preview, chapter picker and title use the very same chapter boundaries.
function Ov.timeline_tip(ctx)
    local tl=ctx.tl_hover
    if tl then tl_last=tl end
    local a=ctx.A.smooth('tltip',tl and 1 or 0,32,nil,not tl and 0.23 or nil)
    if a<0.02 or not tl_last then
        if not tl then tl_last=nil end
        Thumbs.update(nil)
        return
    end
    local c,P,px,fs,line=ctx.c,ctx.P,ctx.px,ctx.fs,ctx.line
    local at,dur=tl_last.t,S.dur or 0
    local stamp=U.time(at,dur>=3600)
    local title,index,from,finish=Signal.chapter(S,at)
    local delta=at-(S.pos or 0)
    local label=index>0 and (title~='' and title or ('Chapter '..index)) or
        ((delta>=0 and '+' or '-')..U.time(math.abs(delta)))
    local max_y=min(tl_last.top,ctx.caption_top or ctx.H)-px(8)
    local pw,ph=Thumbs.size()
    local pad=px(6)
    local cap=max(px(35),floor(fs(15)*1.3))
    local ts,sp=fs(15),ctx.scale*0.7
    local tw=Font.width('semibold',stamp,ts,sp)+px(23)
    local has_pic=pw and pw+pad*2<=ctx.W-px(35) and max_y-ph-cap-pad*2>px(76)
    local label_fs=fs(14)
    local natural=Font.width('medium',label,label_fs,0)+tw+px(36)+(index>0 and px(44) or 0)
    local w=has_pic and pw+pad*2 or min(ctx.W-px(36),max(px(150),min(px(357),natural)))
    local h=cap+(has_pic and (ph+pad*2) or 0)
    local x=floor(U.clamp(tl_last.x-w/2,px(18),ctx.W-px(18)-w))
    local y=max(px(5),floor(max_y-h))
    local row=y+h-cap
    local ty=row+cap/2
    ctx.tip_box={x=x,y=y,w=w,h=h}
    c:push_a(a)
    if ctx.o.shadows then c:rect(x+px(4),y+px(4),w,h,P.veil,0.44) end
    c:rect(x,y,w,h,P.paper,1)
    c:frame(x,y,w,h,line,P.ink,0.62)
    if has_pic then
        local wx,wy=x+pad,y+pad
        c:rect(wx,wy,pw,ph,P.veil,1)
        if tl and a>0.85 then
            Thumbs.update({t=at,x=wx,y=wy})
        else
            Thumbs.update(nil)
        end
        -- A small index below the picture measures progress through the hovered chapter.
        if finish>from then
            c:rect(wx,wy+ph,pw,px(2),P.ink,0.22)
            c:rect(wx,wy+ph,pw*U.clamp((at-from)/(finish-from),0,1),px(2),P.accent,1)
        end
    else
        Thumbs.update(nil)
    end
    if tw+px(32)>w then tw=w end
    c:rect(x,row,tw,cap,P.ink,1)
    c:text(x+tw/2,ty,stamp,{font='semibold',size=ts,sp=sp,color=P.paper,an=5,max_w=tw-px(6)})
    local tx=x+tw+px(12)
    if index>0 and w-tw>px(136) then
        local code=string.format('%02d',index)
        local width=c:text(tx,ty,code,{font='semibold',size=fs(12.5),sp=ctx.scale,color=P.ink2})
        tx=tx+width+px(10)
        c:rect(tx,ty-px(7),line,px(14),P.ink,0.46)
        tx=tx+px(11)
    end
    if tx+px(12)<x+w then
        c:text(tx,ty,label,{font='medium',size=label_fs,color=P.ink,max_w=x+w-tx-px(12),valign='mixed'})
    end
    local pointer=floor(U.clamp(tl_last.x,x+px(9),x+w-px(9)))
    c:diamond(pointer,y+h,px(5),P.ink,1)
    c:diamond(pointer,y+h,px(2.6),P.paper,1)
    c:pop_a()
end

return Ov
