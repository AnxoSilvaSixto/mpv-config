-- Runs only from Test-MpvPlayback.ps1. Sources come from the bundled avdevice.
local clips = {
    sd={'720x480','bt709','ArtCNN_C4F16.glsl CfL_Prediction.glsl SSimSuperRes.glsl'},
    hd={'1280x720','bt709','ArtCNN_C4F32.glsl CfL_Prediction.glsl'},
    full={'1920x1080','bt709','ravu-zoom-ar-r4.hook CfL_Prediction.glsl'},
    wide={'1920x1080','bt2020-10','ravu-zoom-ar-r4.hook CfL_Prediction.glsl bt1886_inv.glsl jedypod.glsl bt1886.glsl'},
    native={'2560x1440','bt709','CfL_Prediction.glsl SSimDownscaler.glsl','mitchell'},
    hlg={'1280x720','arib-std-b67','clip_both.glsl hlg_inv.glsl astra.glsl jedypod.glsl bt1886.glsl'},
    pq={'1920x1080','smpte2084','clip_both.glsl pq_inv.glsl astra.glsl jedypod.glsl bt1886.glsl'},
    uhd={'3840x2160','smpte2084','clip_both.glsl pq_inv.glsl astra.glsl jedypod.glsl bt1886.glsl','mitchell'}
}
local order={'sd','hd','wide','hd','pq','full','native','hlg','uhd','hd','wide',
             'sd','native','full','wide','native','hlg','hd','pq','uhd','sd','full',
             'uhd','hd','sd','pq','full'}
local function fail(s)
    mp.msg.error('Playback test failed '..s)
    mp.commandv('quit',1)
end
local function chain()
    local t={}
    for _,p in ipairs(mp.get_property_native('glsl-shaders') or {}) do
        t[#t+1]=p:match('[^\\/]+$') or p
    end
    return table.concat(t,' ')
end
-- Hold the last SDR frame and let each conditional profile settle before
-- checking that the independent controls did not change unrelated settings.
local function controls()
    mp.set_property_bool('pause',true)
    local base=chain()
    local function send(name) mp.commandv('script-message-to','quality_toggle',name) end
    local function key(k) mp.commandv('keypress',k) end
    local function num(k) return mp.get_property_number(k) end
    local function deband() return mp.get_property_bool('deband') end
    local function quality(scale,strength,grain)
        return mp.get_property('dscale')==scale and num('deband-threshold')==strength
               and num('deband-grain')==grain
    end
    local normal=num('deband-threshold')
    local steps={
        function() send('toggle-strength');return true end,
        function()
            if not quality('hermite',48,0) then return false end
            send('toggle-grain');return true
        end,
        function()
            if not quality('hermite',48,48) then return false end
            send('legacy');return true
        end,
        function()
            if not quality('ewa_lanczos',48,48) then return false end
            send('legacy');return true
        end,
        function()
            if not quality('hermite',normal,0) or not deband() then return false end
            key('Alt+n');key('Alt+d');return true
        end,
        function()
            if deband() or chain()~='nlmeans.glsl '..base then return false end
            key('Alt+c');return true
        end,
        function()
            if deband() or chain()~='' then return false end
            key('Alt+c');return true
        end,
        function()
            if deband() or chain()~='nlmeans.glsl '..base then return false end
            key('Alt+Shift+n');key('Alt+d');return true
        end,
        function() return deband() and chain()==base and quality('hermite',normal,0) end
    }
    local function run(i)
        if not steps[i]() then return fail('picture control step '..i..' '..chain()) end
        if i<#steps then mp.add_timeout(.18,function() run(i+1) end)
        else mp.msg.info('PLAYBACK_TEST_PASS');mp.commandv('quit',0) end
    end
    run(1)
end
local at=0
local function verify(i)
    local clip=clips[order[i]]
    local scale=i==23 and 'ewa_lanczos' or clip[4] or 'hermite'
    if mp.get_property_number('playlist-pos')~=i-1 or mp.get_property('dscale')~=scale
        or chain()~=clip[3] or mp.get_property_number('deband-grain')~=0 then
        return fail(('%d %s %s %s'):format(i,order[i],tostring(mp.get_property('dscale')),chain()))
    end
    if i==26 and (mp.get_property('target-trc')~='pq' or mp.get_property('tone-mapping')~='clip') then
        return fail('HDR comparison did not restore')
    end
    mp.msg.info('CHECKED '..i..' '..order[i])
    if i==#order then controls() end
end

mp.register_event('playback-restart',function()
    local i=mp.get_property_number('playlist-pos',-1)+1
    if i==at then return end
    if i~=at+1 or not order[i] then return fail('unexpected playlist index '..i) end
    at=i
    if i==23 or i==24 then
        mp.add_timeout(.06,function() mp.commandv('keypress','Alt+q') end)
    elseif i>=26 then
        local key=i==26 and 'Alt+h' or 'Alt+c'
        mp.add_timeout(.08,function() mp.commandv('keypress',key) end)
        mp.add_timeout(.25,function()
            if chain()~='' then return fail(key..' failed to remove optional chain') end
            if i==26 and mp.get_property('tone-mapping')~='spline' then return fail('native mapping') end
            mp.commandv('keypress',key)
        end)
        if i==26 then
            mp.add_timeout(.55,function() mp.commandv('keypress','Alt+c') end)
            mp.add_timeout(.71,function()
                if chain()~=clips.pq[3] or mp.get_property('target-trc')~='pq' then
                    return fail('clean comparison lost HDR conversion')
                end
                -- Leave clean mode active to exercise restoration on unload.
            end)
        end
    end
    mp.add_timeout(i>=26 and .47 or .19,function() verify(i) end)
end)
mp.add_timeout(.1,function()
    for i,name in ipairs(order) do
        local c=clips[name]
        local sdr=c[2]=='bt709'
        local tag=sdr and 'bt709' or 'bt2020'
        local space=sdr and 'bt709' or 'bt2020nc'
        local u=('av://lavfi:color=size=%s:rate=24:duration=%s,format=yuv420p10le,setparams=color_primaries=%s:color_trc=%s:colorspace=%s')
            :format(c[1],i>=26 and '1.1' or '0.45',tag,c[2],space)
        mp.commandv('loadfile',u,i==1 and 'replace' or 'append')
    end
end)
