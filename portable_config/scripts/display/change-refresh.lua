-- Match one display at a time. Keep fractional source rates until the final
-- integer Win32 mode request. Trial mappings are opt-in per session.
local msg = require 'mp.msg'
local function default_helper_script()
    local dir = mp.get_script_directory()
    if dir then return dir:gsub('\\', '/')..'/../../tools/Set-RefreshRate.ps1' end
    return (mp.get_property('config-dir') or '.'):gsub('\\', '/')..'/tools/Set-RefreshRate.ps1'
end
local options = {
    helper_script = default_helper_script(),
    rates='24;25;30;50;59;60;144;165', measured='', mappings='', trial=false,
    trial_rates='', trial_mappings='',
    auto=false, pause=3, bdepth='32', estimated_fps=false,
    detect_display_resolution=true, original_width=2560, original_height=1440,
    original_rate=0, UHD_adaptive=false, UHD_threshold=1440,
    UHD_width=3840, UHD_height=2160, osd_output=true
}
local function pairs_of(s)
    local list = {}
    for pair in s:gmatch('[^;]+') do
        local a,b = pair:match('^([%d%.]+)%-([%d%.]+)$')
        a,b = tonumber(a),tonumber(b)
        if a and a > 0 and b and b > 0 then list[a]=b end
    end
    return list
end
local function number(v) return type(v)=='number' and v==v and v>0 and v<100000 end
local function findValidRate(fps)
    if not number(fps) then return nil end
    local allow, map = {}, {}
    local function include(list)
        for token in list:gmatch('[^;]+') do
            local a,b=token:match('^([%d%.]+)%-(%d+)$')
            local hz=tonumber(b or token)
            if number(hz) and hz%1==0 then
                allow[hz]=true
                if tonumber(a) then map[tonumber(a)]=hz end
            end
        end
    end
    include(options.rates)
    if options.trial then include(options.trial_rates) end
    for a,b in pairs(pairs_of(options.mappings)) do map[a]=b end
    if options.trial then
        for a,b in pairs(pairs_of(options.trial_mappings)) do map[a]=b end
    end
    local chosen, distance = nil,0.005
    for source,hz in pairs(map) do
        if allow[hz] and math.abs(source-fps)<distance then
            chosen,distance=hz,math.abs(source-fps)
        end
    end
    if chosen then return chosen end
    local measured = pairs_of(options.measured)
    local best, error_rate
    for hz in pairs(allow) do
        local actual = measured[hz] or hz
        local multiple = math.floor(actual/fps+0.5)
        if multiple>=1 then
            local err=math.abs(actual/(fps*multiple)-1)
            if err<=0.0015 and (not best or err < error_rate-0.00005
                or (math.abs(err-error_rate)<=0.00005 and hz>best)) then
                best,error_rate=hz,err
            end
        end
    end
    return best -- no useful match, leave the current mode alone
end

local function getDisplayResolution()
    if not options.detect_display_resolution then return options.original_width,options.original_height end
    return mp.get_property_number('display-width'),mp.get_property_number('display-height')
end
local function display()
    local names = mp.get_property_native('display-names') or {}
    if #names~=1 then return nil end -- display-fps may refer to a different display
    if not names[1]:match('DISPLAY%d+$') then return nil end
    return names[1]
end

local original,applied,pending,resume,quitting
local function say(s)
    if options.osd_output and not quitting then mp.osd_message(s) end
end
local function finish_pause()
    if resume then
        resume:kill()
        resume=nil
        if not quitting and mp.get_property_bool('pause') then mp.set_property_bool('pause',false) end
    end
end
mp.observe_property('pause','bool',function(_,v)
    -- A manual resume cancels ownership even if the viewer later pauses again.
    if v==false and resume then resume:kill(); resume=nil end
end)
local function changeRefresh(name,w,h,hz,restoring)
    if not name or not number(w) or not number(h) or not number(hz) or hz%1~=0 then return false end
    local measured=pairs_of(options.measured)
    local actual=mp.get_property_number('display-fps',0)
    local expected=measured[hz] or hz
    if display()==name and mp.get_property_number('display-width')==w
        and mp.get_property_number('display-height')==h
        and (math.abs(actual-expected)<0.02 or (applied==hz and math.abs(actual-expected)<0.15)) then
        return true,false
    end
    if not restoring and options.pause>0 and not mp.get_property_bool('pause') then
        mp.set_property_bool('pause',true)
        resume=mp.add_timeout(options.pause,finish_pause)
    end
    local result,err=mp.command_native({
        name='subprocess', playback_only=false, detach=quitting==true,
        capture_stdout=not quitting,capture_stderr=not quitting,
        args={'powershell.exe','-NoProfile','-ExecutionPolicy','Bypass','-File',options.helper_script,
            '-Width',tostring(w),'-Height',tostring(h),'-Rate',tostring(hz),
            '-DeviceName',name,'-BitDepth',options.bdepth}
    })
    if not result or (not quitting and result.status~=0) then
        finish_pause()
        msg.warn('Refresh request failed '..tostring(err or (result and result.stderr)))
        say('Refresh unavailable  /  '..hz..' Hz')
        return false
    end
    if not quitting then
        msg.info(result.stdout or '')
        applied=hz
        if options.osd_output and mp.get_property_native('user-data/nier-hud')~=nil then
            mp.commandv('script-message-to','nier','display-mode',tostring(w),tostring(h),tostring(hz))
        else say(w..'x'..h..'  '..hz..' Hz') end
    end
    return true,true
end
local function cancel()
    if pending then pending:kill(); pending=nil end
end
local function revertRefresh()
    cancel()
    finish_pause()
    if not original then return true end
    if not changeRefresh(original.name,original.w,original.h,original.hz,true) then return false end
    original,applied=nil,nil
    return true
end
local function matchVideo()
    cancel()
    local name=display()
    if not name then return end
    local fps=mp.get_property_number(options.estimated_fps and 'estimated-vf-fps' or 'container-fps')
    if not number(fps) or fps<1 or mp.get_property_bool('current-tracks/video/image')
        or mp.get_property_bool('current-tracks/video/albumart') then return end
    local hz=findValidRate(fps)
    if not hz then return end
    local w,h=getDisplayResolution()
    if not number(w) or not number(h) then return end
    if original and original.name~=name and not revertRefresh() then return end
    local old=options.original_rate
    if old==0 then old=math.floor(mp.get_property_number('display-fps',0)+0.5) end
    if not number(old) then return end
    local before=original or {name=name,w=w,h=h,hz=old}
    if options.UHD_adaptive then
        if mp.get_property_number('dheight',0)>=options.UHD_threshold then
            w,h=options.UHD_width,options.UHD_height
        else w,h=before.w,before.h end
    end
    local ok,changed=changeRefresh(name,w,h,hz,false)
    if ok and changed then original=before end
end
local function schedule()
    cancel()
    if options.auto then pending=mp.add_timeout(0.5,matchVideo) end
end
require('mp.options').read_options(options,'changerefresh',function() schedule() end)
mp.add_key_binding('F10','match-refresh',matchVideo)
mp.add_key_binding('Ctrl+F10','revert-refresh',revertRefresh)
mp.add_key_binding(nil,'set-default-refresh',function() original=nil; applied=nil; say('Current mode accepted') end)
mp.add_key_binding(nil,'toggle-fps-type',function()
    options.estimated_fps=not options.estimated_fps
    say(options.estimated_fps and 'Estimated fps' or 'Container fps')
end)
mp.register_script_message('toggle-trial',function()
    options.trial=not options.trial
    say(options.trial and 'Refresh trial ON' or 'Refresh trial OFF')
    if options.auto then schedule() end
end)
mp.register_script_message('change-refresh',function(w,h,r,index)
    local name=display()
    if index and index:match('^%d+$') then name='\\\\.\\DISPLAY'..(tonumber(index)+1) end
    changeRefresh(name,tonumber(w),tonumber(h),tonumber(r),false)
end)
mp.register_event('file-loaded',schedule)
mp.register_event('end-file',function() cancel();finish_pause() end)
mp.register_event('shutdown',function() quitting=true;revertRefresh() end)
-- Returning the selector also lets the isolated tests exercise the production code.
return {select=findValidRate, options=options, match=matchVideo, revert=revertRefresh}
