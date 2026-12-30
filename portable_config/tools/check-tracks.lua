-- Run the real selector on synthetic tracks in this script's own Lua context.
-- No user overrides, track selections or timers are shared with the player.
local path=mp.command_native({'expand-path','~~/scripts/track-selector.lua'})
local loaded
local values={alang='jpn,ja,es-ES,es,spa,es-419,eng,en',slang='es-ES,es,spa,es-419,en,eng,jpn,ja,und',
              path='fixture.mkv',filename='fixture.mkv'}
mp.register_event=function(event,fn) if event=='file-loaded' then loaded=fn end end
mp.register_script_message=function() end
mp.observe_property=function() end
mp.command_native=function(a) assert(a[1]=='expand-path');return '' end
mp.add_timeout=function(_,fn) fn();return {kill=function() end} end
mp.get_property=function(k,default) return values[k] or default end
mp.get_property_native=mp.get_property
mp.get_property_number=function(k,default) return tonumber(values[k]) or default end
mp.set_property=function(k,v) values[k]=v end
mp.set_property_number=mp.set_property
mp.get_opt=function() return nil end
dofile(path)
local function check(audio,subs,aid,sid)
    local list={{id=1,type='video'}}
    for i,lang in ipairs(audio) do list[#list+1]={id=i,type='audio',lang=lang} end
    for i,lang in ipairs(subs) do list[#list+1]={id=i,type='sub',lang=lang} end
    values['track-list'],values.aid,values.sid=list,0,1
    loaded()
    assert(values.aid==aid and values.sid==sid,('Expected %s/%s, got %s/%s'):format(aid,sid,values.aid,values.sid))
end
check({'es-419','spa','es-ES'},{'en'},3,'no')
check({'es-419','spa'},{'en'},2,'no')
check({'es-ES'},{'en'},1,'no')
check({'es-ES','jpn'},{'es-419','spa','es-ES'},2,3)
check({'eng'},{'es-419','spa'},1,2)
mp.msg.info('TRACK_TEST_PASS')
