-- Sample only while this menu is visible. The menu renderer schedules the next sample.
local S = require('lib/state')
local U = require('lib/util')
local function fmt(k,pattern,factor)
    local n=mp.get_property_number(k)
    return n and string.format(pattern,n*(factor or 1)) or 'Unavailable'
end
local function size(w,h)
    local x,y=mp.get_property_number(w),mp.get_property_number(h)
    return (x and y) and ('%d x %d'):format(x,y) or 'Unavailable'
end
local function build()
    local rows={}
    local function row(title,value,description)
        rows[#rows+1]={title=title,hint=value or 'Unavailable',description=description,
                       keep_open=true,key_label='Now'}
    end
    local get=mp.get_property
    row('Source',size('video-params/w','video-params/h'),get('video-codec'))
    row('Frame rate',fmt('container-fps','%.3f fps'))
    row('Colour',get('video-params/primaries'),get('video-params/gamma'))
    row('Display',size('display-width','display-height'),get('current-vo'))
    row('Reported rate',fmt('display-fps','%.3f Hz'))
    row('Measured rate',fmt('estimated-display-fps','%.3f Hz'))
    row('Video sync',get('video-sync'))
    row('Hardware decoder',get('hwdec-current'),get('video-format'))
    row('Dropped frames',fmt('frame-drop-count','%d'),'Video output drops')
    row('Decoder drops',fmt('decoder-frame-drop-count','%d'))
    row('Mistimed',fmt('mistimed-frame-count','%d'))
    row('A/V offset',fmt('avsync','%+.1f ms',1000))
    row('Comparison',mp.get_property_native('user-data/comparison'))
    row('MaxQuality',mp.get_property_native('user-data/maxq'))
    row('Deband',get('deband'),'Grain '..fmt('deband-grain','%.0f')..' / Threshold '..fmt('deband-threshold','%.0f'))
    row('Scaling',get('scale'),'Chroma '..get('cscale','?')..' / Downscale '..get('dscale','?'))
    local paths=mp.get_property_native('glsl-shaders') or {}
    local hdr=false
    for _,p in ipairs(paths) do if p:find('hdr-toys',1,true) then hdr=true end end
    row('Tone mapping',hdr and 'hdr-toys' or get('tone-mapping'),get('target-trc'))
    rows[#rows+1]={separator=true,title='Configured shaders'}
    if #paths==0 then row('Shader list','Empty') end
    for i,p in ipairs(paths) do
        row(('%02d  %s'):format(i,U.basename(p)),nil,p)
        rows[#rows].hint=nil
    end
    local passes=S.has_prop('vo-passes') and mp.get_property_native('vo-passes/fresh')
    rows[#rows+1]={separator=true,title='GPU passes / fresh frame'}
    if type(passes)~='table' or #passes==0 then row('GPU timings','Unavailable')
    else
        for i,p in ipairs(passes) do
            row(p.desc or ('Pass '..i),p.last and ('%.3f ms'):format(p.last/1e6),p.desc)
        end
    end
    return rows
end
return function()
    return {id='diagnostics',title='Playback details',live_interval=0.5,build=build}
end
