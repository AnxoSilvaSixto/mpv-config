-- Separate mpv Lua context. Replace every display and process interaction
-- before loading the production selector. Never call the Windows helper here.
local path=mp.command_native({'expand-path','~~/scripts/display/change-refresh.lua'})
local native,number,bool=mp.get_property_native,mp.get_property_number,mp.get_property_bool
local screen,rate,fps,paused,calls='DISPLAY1',165,24000/1001,false,0
local observed,delay
mp.register_event=function() end
mp.register_script_message=function() end
mp.add_key_binding=function() end
mp.observe_property=function(k,_,fn) if k=='pause' then observed=fn end end
mp.add_timeout=function(_,fn)
    delay=fn
    return {kill=function() delay=nil end}
end
mp.get_property_native=function(k,...)
    if k=='display-names' then return {screen} end
    return native(k,...)
end
mp.get_property_number=function(k,...)
    if k=='display-fps' then return rate end
    if k=='container-fps' then return fps end
    if k=='display-width' then return 2560 end
    if k=='display-height' then return 1440 end
    return number(k,...)
end
mp.get_property_bool=function(k,...)
    if k=='pause' then return paused end
    if k=='current-tracks/video/image' or k=='current-tracks/video/albumart' then return false end
    return bool(k,...)
end
mp.set_property_bool=function(k,v)
    assert(k=='pause')
    paused=v
    observed('pause',paused)
end
mp.command_native=function(a)
    if a.name=='subprocess' then
        calls=calls+1
        for i,k in ipairs(a.args) do if k=='-Rate' then rate=tonumber(a.args[i+1]) end end
        return {status=0,stdout='Simulated mode change'}
    end
    if a[1]=='expand-path' then return path end
    error('Unexpected native call')
end
local selector=dofile(path)
local o=selector.options
o.osd_output=false
o.estimated_fps=false
o.pause=3
o.detect_display_resolution=true
o.UHD_adaptive=false
for _,v in ipairs({{24000/1001,24,120},{24,144,144},{25,50,75},{30000/1001,30,120},
                     {30,60,120},{50,50,100},{60000/1001,59,120},{60,60,120},{120,144,120}}) do
    o.trial=false
    assert(selector.select(v[1])==v[2],'baseline '..v[1])
    o.trial=true
    assert(selector.select(v[1])==v[3],'trial '..v[1])
end
o.trial=false
selector.match()
assert(rate==24 and calls==1 and paused and delay)
selector.match()
assert(calls==1,'redundant switch')
mp.set_property_bool('pause',false)
mp.set_property_bool('pause',true)
assert(not delay,'manual pause must cancel automatic resume')
selector.revert()
assert(rate==165 and paused and calls==2)
o.mappings=''
o.rates='25-75;100;165'
assert(selector.select(25)==75 and not selector.select(0))
mp.msg.info('REFRESH_TEST_PASS')
