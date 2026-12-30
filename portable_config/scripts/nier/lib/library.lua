-- Optional local preferences and Continue Watching. Nothing is written by default.
local utils = require 'mp.utils'
local U = require 'lib/util'
local M = {}
local opts, entries, current, previous, suppressed
local function expand(s) return mp.command_native({'expand-path','~~/'..s}) end
local prefs = expand('nier-preferences.json')
local history = expand('nier-continue.json')
local keys = {'theme','animation','scanlines','grid','shadows','flourish','ambient_motion',
    'avoid_subtitles','subtitle_clearance','playback_details','history_previews'}

local function read(path)
    local f = io.open(path,'rb')
    if not f then return {} end
    local text = f:read(1024*1024)
    f:close()
    local t = text and utils.parse_json(text)
    return type(t)=='table' and t or {}
end
local function write(path,t)
    local raw = utils.format_json(t)
    local f,err = io.open(path,'wb')
    if not f or not raw then
        if f then f:close() end
        mp.msg.warn('NieR settings unavailable '..tostring(err))
        mp.osd_message('Cannot save local settings')
        return
    end
    local ok = f:write(raw)
    if not f:close() or not ok then mp.osd_message('Could not save local settings') end
end
local function forget(path)
    if not os.remove(path) and utils.file_info(path) then
        mp.osd_message('Could not remove local data. Check file permissions.')
    end
end
local function local_file(p)
    return type(p)=='string' and p:match('^%a:[/\\]') and not p:find('%c')
end
local function save_preferences()
    if opts.private_mode then return end
    if not opts.remember_choices and not opts.continue_watching then
        forget(prefs)
        return
    end
    local data = {remember_choices=opts.remember_choices, continue_watching=opts.continue_watching}
    if opts.remember_choices then
        for _,k in ipairs(keys) do data[k]=opts[k] end
    end
    write(prefs,data)
end

-- Generate one temporary preview only when the viewer highlights a local item.
-- The main player's thumbfast overlay uses id 42. Never seek the main player.
local shown, task, request, wait, generation = false,nil,nil,nil,0
local function remove_preview()
    if shown then mp.commandv('overlay-remove','63'); shown=false end
end
function M.hide()
    if not request and not shown then return end
    request=nil
    generation=generation+1
    if wait then wait:kill(); wait=nil end
    if task then mp.abort_async_command(task); task=nil end
    remove_preview()
end
function M.preview(item,x,y,w,h)
    if not opts.continue_watching or not opts.history_previews or not item or not item.entry then
        return M.hide()
    end
    local e=item.entry
    local id = table.concat({e.path,x,y,w,h},'|')
    if id==request then return end
    M.hide()
    request=id
    local token=generation
    wait=mp.add_timeout(0.35,function()
        wait=nil
        local exe=expand('../mpv.exe')
        local path=expand(('nier-preview-%d-%d.bgra'):format(utils.getpid(),token))
        local filter='scale=240:134:force_original_aspect_ratio=decrease,pad=240:134:(ow-iw)/2:(oh-ih)/2,format=bgra'
        task=mp.command_native_async({name='subprocess',playback_only=false,capture_stdout=true,capture_stderr=true,
            args={exe,'--no-config','--load-scripts=no','--no-terminal','--no-audio','--no-sub','--no-ytdl',
                  '--no-resume-playback','--no-save-position-on-quit','--frames=1','--start='..math.floor(e.pos),
                  '--vf=lavfi=['..filter..']','--ovc=rawvideo','--of=rawvideo','--o='..path,'--',e.path}},
            function(ok,res)
                if token==generation then
                    task=nil
                    if ok and res and res.status==0 and (utils.file_info(path) or {}).size==128640 then
                        local _,err=mp.command_native({'overlay-add',63,x,y,path,0,'bgra',240,134,960,w,h})
                        shown=not err
                    end
                end
                os.remove(path)
            end)
    end)
end

function M.clear()
    M.hide()
    entries={}
    suppressed=true -- do not recreate history while the current video is still playing
    forget(history)
end

local function commit()
    if not opts.continue_watching or suppressed or not current then return end
    local e=current
    if not e.dur or e.dur<=0 or not e.pos then return end
    local done=e.dur-e.pos<=60
    if not done and e.pos<1 then return end
    for i=#entries,1,-1 do
        if entries[i].path:lower()==e.path:lower() then table.remove(entries,i) end
    end
    if not done then table.insert(entries,1,{path=e.path,pos=e.pos,dur=e.dur}) end
    while #entries>20 do table.remove(entries) end
    if #entries>0 then write(history,entries) else forget(history) end
    previous=mp.get_time()
end
local function sample(force)
    if not current or suppressed or not opts.continue_watching then return end
    local pos=mp.get_property_number('time-pos')
    local dur=mp.get_property_number('duration')
    if not pos or not dur or dur<=0 then return end
    local done=dur-pos<=60
    local crossed=current.done~=done
    current.pos,current.dur,current.done=pos,dur,done
    if force or crossed or (not done and mp.get_time()-previous>=15) then commit() end
end
local function loaded()
    current,previous,suppressed=nil,0,false
    if not opts.continue_watching or mp.get_property_bool('demuxer-via-network')
        or not mp.get_property_native('current-tracks/video')
        or mp.get_property_bool('current-tracks/video/image') then return end
    local path=mp.get_property('path')
    if not path or path:find('://',1,true) or path=='-' then return end
    path=mp.command_native({'normalize-path',path})
    if local_file(path) then current={path=path} end
end

function M.setting(key)
    if opts.private_mode then return end
    if key=='continue_watching' then
        if opts.continue_watching then loaded(); sample(true)
        else M.clear(); current=nil end
    elseif key=='history_previews' then M.hide() end
    if key=='remember_choices' or key=='continue_watching' or opts.remember_choices then save_preferences() end
end
function M.init(o)
    opts,entries=o,{}
    if opts.private_mode then
        opts.continue_watching,opts.remember_choices=false,false
        return
    end
    local values=read(prefs)
    for _,k in ipairs({'remember_choices','continue_watching'}) do
        if type(values[k])=='boolean' then opts[k]=values[k] end
    end
    if opts.remember_choices then
        for _,k in ipairs(keys) do
            local v=values[k]
            if type(v)==type(opts[k]) and (type(v)=='boolean' or
                (k=='theme' and (v=='day' or v=='night')) or
                (k=='animation' and v>=0 and v<=4)) then opts[k]=v end
        end
    end
    if opts.continue_watching then
        for _,e in ipairs(read(history)) do
            if type(e)=='table' and local_file(e.path) and type(e.pos)=='number' and type(e.dur)=='number'
                and e.pos>=1 and e.dur-e.pos>60 and #entries<20 then entries[#entries+1]=e end
        end
    end
    mp.register_event('file-loaded',loaded)
    mp.register_event('playback-restart',function() sample(true) end)
    mp.register_event('end-file',function(ev)
        if current and ev.reason=='eof' and current.dur then current.pos=current.dur end
        commit()
        current=nil
    end)
    mp.register_event('shutdown',function() commit(); M.hide() end)
    mp.observe_property('pause','bool',function(_,v) if v then sample(true) end end)
    mp.observe_property('time-pos','number',function(_,t)
        if current and t and not suppressed then
            local dur=current.dur
            if not dur or current.done~=(dur-t<=60) or (not current.done and mp.get_time()-previous>=15) then
                sample(false)
            else current.pos=t end
        end
    end)
end

function M.rows()
    if not opts.continue_watching then
        return {{title='Enable in Interface',submenu='interface',description='Local history is off.'}}
    end
    local items={}
    for i,e in ipairs(entries) do
        local record=e
        items[#items+1]={id=e.path,title=U.basename(e.path),entry=e,
            hint=('%d%%'):format(math.floor(e.pos*100/e.dur)),
            details={{'Resume',U.time(e.pos)},{'Duration',U.time(e.dur)}},
            action=function() mp.commandv('loadfile',record.path,'replace','-1','start='..math.floor(record.pos)) end}
    end
    if #items>0 then
        items[#items+1]={separator=true}
        items[#items+1]={title='Clear list',description='Resume points in watch_later are preserved.',
            keep_open=true,reset=true,action=M.clear}
    end
    return items
end
return M
