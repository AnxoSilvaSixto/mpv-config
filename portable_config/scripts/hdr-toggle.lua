-- One reversible comparison at a time. Never carry a snapshot into a new file.
local hdr_keys = {'glsl-shaders', 'tone-mapping', 'gamut-mapping-mode', 'target-prim', 'target-trc'}
local clean_keys = {'glsl-shaders', 'scale', 'cscale', 'dscale', 'deband'}
local saved
local function property(k) return mp.get_property_native(k) end
local function put(k,v)
    local ok, err = mp.set_property_native(k,v)
    if not ok then mp.msg.error('Cannot set '..k..' '..tostring(err)) end
    return ok
end
local function state(mode)
    mp.set_property('user-data/comparison', mode or 'off')
end
state()
local function restore()
    if not saved then return true end
    local good = true
    for _,k in ipairs(saved.keys) do
        if not put(k,saved.values[k]) then good = false end
    end
    if good then saved = nil; state() end
    return good
end
local optional = {['~~/shaders/nlmeans.glsl']=true}
for _,p in ipairs(property('profile-list') or {}) do
    if p.name:match('^Res%-') then
        for _,v in ipairs(p.options or {}) do
            if v.key == 'glsl-shaders-append' or v.key == 'glsl-shader' then optional[v.value]=true end
        end
    end
end
local function compare(mode)
    if saved then
        local same = saved.mode == mode
        if not restore() then return mp.osd_message('Comparison restore failed. See log.') end
        if same then return mp.osd_message('Original picture restored') end
    end
    if not property('video-params/w') then return mp.osd_message('Open a video first') end
    local hdr = mode == 'native'
    local trc = property('video-params/gamma')
    if hdr and trc ~= 'pq' and trc ~= 'hlg' then
        return mp.osd_message('HDR comparison needs a PQ or HLG video')
    end
    local keys = hdr and hdr_keys or clean_keys
    local before = {}
    for _,k in ipairs(keys) do
        before[k] = property(k)
        if before[k] == nil then return mp.osd_message('Unavailable option '..k) end
    end
    local keep = {}
    for _,p in ipairs(before['glsl-shaders']) do
        local is_hdr = p:lower():gsub('\\','/'):find('/hdr-toys/',1,true)
        if not ((hdr and is_hdr) or (not hdr and optional[p])) then keep[#keep+1] = p end
    end
    if hdr and #keep == #before['glsl-shaders'] then
        return mp.osd_message('No hdr-toys chain is active')
    end
    local target = hdr and {
        ['tone-mapping']='spline', ['gamut-mapping-mode']='auto',
        ['target-prim']='bt.709', ['target-trc']='bt.1886'
    } or {scale='spline36',cscale='ewa_lanczossharp',dscale='hermite',deband=false}
    target['glsl-shaders'] = keep
    saved = {keys=keys, values=before, mode=mode}
    state(mode)
    for _,k in ipairs(keys) do
        if not put(k,target[k]) then
            restore()
            return mp.osd_message('Could not start comparison')
        end
    end
    mp.osd_message(hdr and 'Native HDR mapping  /  Alt+H restores' or 'Clean comparison  /  Alt+C restores')
end

local function native() compare('native') end
mp.add_key_binding('Alt+h', 'hdr-toggle', native)
mp.register_script_message('toggle', native)
mp.register_script_message('disable', function()
    if not saved or saved.mode ~= 'native' then native() end
end)
mp.register_script_message('clean',function() compare('clean') end)
mp.register_script_message('restore', restore)
mp.add_hook('on_unload', 10, function()
    restore()
    saved = nil
    state()
end)
