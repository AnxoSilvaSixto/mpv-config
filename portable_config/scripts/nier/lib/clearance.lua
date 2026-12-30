-- Reserve the controller height only on players with a separate, transient margin.
-- Leave authored layout, bitmap subtitles and manually repositioned text alone.
local S = require('lib/state')
local U = require('lib/util')
local C = {}
local prop = 'sub-margin-y-offset'
local plain = {subrip=true, srt=true, mov_text=true, text=true, webvtt=true, microdvd=true}
local ceil,max,min = math.ceil,math.max,math.min
local owned, yielded, last, visible = nil,false,nil,false
local prefs, widths = {}, {}
-- Text rendered by libass may wrap even without explicit line breaks. Store an
-- estimate in em units so a resize only needs to recheck the line lengths.
local function measure(_,text)
    widths={}
    if text and text~='' then
        local n,w=1,0
        for cp in U.utf8(text) do
            if cp==10 then
                widths[n]=w
                n,w=n+1,0
                if n>6 then break end
            elseif cp==32 then w=w+0.31
            elseif cp>=0x2e80 then w=w+1.02
            elseif cp>=65 and cp<=90 then w=w+0.67
            else w=w+0.52 end
            if w>512 then break end
        end
        if n<=6 then widths[n]=w end
    end
end

function C.release()
    if owned and mp.get_property_number(prop)==owned then
        mp.set_property_number(prop,0)
    end
    owned,yielded,last,visible=nil,false,nil,false
end

function C.init(refresh)
    if mp.get_property_number(prop)==nil then return end
    C.available=true
    for _,key in ipairs({'sub-margin-y','sub-pos','sub-align-y','sub-visibility',
        'sub-font-size','sub-margin-x','sub-scale','sub-scale-by-window','sub-scale-with-window','sub-use-margins'}) do
        mp.observe_property(key,'native',function(_,v)
            prefs[key]=v
            last=nil
            refresh()
        end)
    end
    mp.observe_property('sub-text','string',function(key,text)
        if visible then measure(key,text); refresh() end
    end)
    mp.register_event('end-file',C.release)
    mp.register_event('shutdown',C.release)
end

function C.update(ctx,layout)
    if not C.available then return end
    local plain_sub=S.sub and plain[S.sub.codec] and prefs['sub-visibility']~=false
        and prefs['sub-align-y']=='bottom' and prefs['sub-pos']==100
    -- When Protect subtitles already lifts the controls and cards, leave the text at its authored height.
    local show=ctx.o.subtitle_clearance and not layout.lifted and plain_sub and not S.idle and not ctx.modal
        and (ctx.t_bottom==1 or ctx.vis_bottom>0.15)
    if not show then
        if visible then C.release() end
        return
    end
    if not visible then measure(nil,mp.get_property('sub-text','')) end
    visible=true
    local H,px=ctx.H,ctx.px
    local edge=H-layout.bottom.y+px(11)
    local height=H
    if prefs['sub-scale-by-window']==false then
        height=max(1,H-max(0,S.mt or 0)-max(0,S.mb or 0))
    end
    if prefs['sub-scale-with-window']==false then height=720 end
    if prefs['sub-use-margins']==false then edge=edge-max(0,S.mb or 0) end
    local target=max(0,ceil(edge*720/height)-(prefs['sub-margin-y'] or 34))
    if target~=last and not yielded then
        local cur=mp.get_property_number(prop)
        -- A script or user that has already claimed this offset takes precedence.
        if cur~=(owned or 0) then
            yielded,owned=true,nil
        elseif cur~=target and mp.set_property_number(prop,target) then
            owned=target>0 and target or nil
        end
        last=target
    end
    if owned and #widths>0 then
        local line=(prefs['sub-font-size'] or 38)*(prefs['sub-scale'] or 1)*height/720
        local usable=max(1,ctx.W-2*(prefs['sub-margin-x'] or 25)*height/720)
        local lines=0
        for _,w in ipairs(widths) do lines=lines+max(1,ceil(w*line/(usable*0.91))) end
        ctx.caption_top=layout.bottom.y-px(15)-ceil(line*1.31*min(6,lines))
    end
end

return C
