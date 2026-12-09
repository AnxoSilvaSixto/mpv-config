-- nier/lib/browser.lua - a small file browser menu (open media / load a subtitle file).
local mp_utils = require('mp.utils')
local U = require('lib/util')
local S = require('lib/state')

local B = {}

local types = {}
local last_dir
local is_windows = package.config:sub(1, 1) == '\\'

local function ext_set(list)
    local set = {}
    for ext in (list or ''):gmatch('[^,%s]+') do set[ext:lower()] = true end
    return set
end

function B.init(o)
    types.media = ext_set(o.video_types .. ',' .. o.audio_types .. ',' .. o.image_types)
    types.subtitle = ext_set(o.subtitle_types)
end

-- Paths ------------------------------------------------------------------------------------------------------

local function norm(path)
    path = path:gsub('\\', '/')
    if #path > 1 and not path:match('^%a:/$') then path = path:gsub('/+$', '') end
    if path:match('^%a:$') then path = path .. '/' end
    return path
end

local function join(dir, name)
    if dir:sub(-1) == '/' then return dir .. name end
    return dir .. '/' .. name
end

-- Parent directory. nil: `dir` is a root with nothing above it. false: the level above is the list of drives
-- (Windows, at a drive root such as C:/).
local function parent_of(dir)
    if dir == '/' then return nil end
    if dir:match('^%a:/$') then
        if is_windows then return false end
        return nil
    end
    local up = dir:match('^(.*)/[^/]*$')
    if up == nil then return nil end
    if up == '' then return '/' end
    if up:match('^%a:$') then return up .. '/' end
    return up
end

local function is_url(p) return p:match('^%a[%w+.-]*://') ~= nil end

local function start_dir()
    local path = S.path
    if path and path ~= '' and not is_url(path) then
        local abs = path
        if not (path:match('^%a:[/\\]') or path:sub(1, 1) == '/' or path:sub(1, 2) == '\\\\') then
            local wd = mp.get_property('working-directory')
            if wd and wd ~= '' then abs = mp_utils.join_path(wd, path) end
        end
        local d = U.dirname(norm(abs))
        if d and d ~= '' then
            local info = mp_utils.file_info(d)
            if info and info.is_dir then return norm(d) end
        end
    end
    if last_dir then return last_dir end
    local home = mp.command_native({'expand-path', '~/'})
    if type(home) == 'string' and home ~= '' then return norm(home) end
    return is_windows and 'C:/' or '/'
end

local function natural_key(name)
    return (name:lower():gsub('%d+', function(d)
        if #d > 12 then return d end
        return ('0'):rep(12 - #d) .. d
    end))
end

local function sorted(names)
    local keyed = {}
    for i, n in ipairs(names) do keyed[i] = {natural_key(n), n} end
    table.sort(keyed, function(a, b) return a[1] < b[1] end)
    for i, k in ipairs(keyed) do names[i] = k[2] end
    return names
end

local function drives()
    local out = {}
    for code = 65, 90 do
        local letter = string.char(code) .. ':/'
        local info = mp_utils.file_info(letter)
        if info and info.is_dir then out[#out + 1] = letter end
    end
    return out
end

-- Definition ------------------------------------------------------------------------------------------------------

-- mode: 'media' | 'subtitle'
function B.def(mode)
    local sub = mode == 'subtitle'
    -- the title becomes the current folder (see build); the small line above it says what this picker is for
    local def = {id = 'browse-' .. mode, title = sub and 'Load subtitle' or 'Open', kicker = sub and 'Load subtitle' or 'Open file',
        search = true, focus = 'first', empty = sub and 'No subtitle files here' or 'Nothing playable here'}
    local dir = start_dir()
    local wanted = types[mode] or types.media

    local function go(to)
        return function(item, frame)
            dir = to
            if to then last_dir = to end
        end
    end

    def.build = function()
        local items = {}
        if dir == nil then   -- the drive list
            def.title = 'This PC'
            for _, d in ipairs(drives()) do
                items[#items + 1] = {id = 'drive:' .. d, title = d, icon = 'folder', keep_open = true, reset = true,
                    action = go(d), details = {{'DRIVE', d}}}
            end
            return items
        end
        def.title = (dir:match('([^/]+)/?$')) or dir
        local up = parent_of(dir)
        if up ~= nil then
            items[#items + 1] = {id = '..', title = '..', hint = 'Parent', icon = 'folder', keep_open = true, reset = true,
                action = go(up or nil), details = {{'FOLDER', dir}}}
        end
        local dirs = mp_utils.readdir(dir, 'dirs') or {}
        local files = mp_utils.readdir(dir, 'files') or {}
        for _, name in ipairs(sorted(dirs)) do
            if name:sub(1, 1) ~= '.' then
                local full = join(dir, name)
                items[#items + 1] = {id = 'd:' .. name, title = name, icon = 'folder', keep_open = true, reset = true,
                    action = go(full), details = {{'FOLDER', full}}}
            end
        end
        local playable = {}
        for _, name in ipairs(files) do
            if wanted[U.ext(name)] then playable[#playable + 1] = name end
        end
        local with_size = #playable <= 400
        for _, name in ipairs(sorted(playable)) do
            local full = join(dir, name)
            local ext = U.ext(name):upper()
            local item = {id = 'f:' .. name, title = U.strip_ext(name), icon = 'file', hint = ext,
                details = {{'FILE', name}, {'FOLDER', dir}}}
            if with_size then
                local info = mp_utils.file_info(full)
                if info and info.size then
                    item.hint = ext .. ' \194\183 ' .. U.human_size(info.size)
                    item.details[#item.details + 1] = {'SIZE', U.human_size(info.size)}
                end
            end
            item.search = name
            if mode == 'subtitle' then
                item.action = function() mp.commandv('sub-add', full, 'select') end
            else
                item.action = function()
                    last_dir = dir
                    mp.commandv('loadfile', full, 'replace')
                end
            end
            items[#items + 1] = item
        end
        return items
    end
    return def
end

return B
