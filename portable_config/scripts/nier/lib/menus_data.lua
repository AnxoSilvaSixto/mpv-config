-- nier/lib/menus_data.lua - what goes into the menus: the `#!` menu from input.conf and the pickers
-- (subtitles, audio, video, chapters, playlist, speed, audio output, key bindings, files).
local U = require('lib/util')
local S = require('lib/state')
local Browser = require('lib/browser')

local D = {}

local opts
local defs = {}
local Library = require('lib/library')
defs.diagnostics = function()
    if opts.playback_details then return require('lib/diagnostics')() end
    return {title='Playback details',items={{title='Enable in Interface',submenu='interface'}}}
end
defs.continue = function()
    return {id='continue',title='Continue Watching',empty='No unfinished videos',build=Library.rows}
end

function D.init(o)
    opts = o
    Browser.init(o)
end

function D.get(name)
    local make = defs[name]
    if make then return make() end
    return nil
end

-- Track naming ---------------------------------------------------------------------------------------------------

local LANG = {
    eng = 'English', en = 'English', jpn = 'Japanese', ja = 'Japanese', spa = 'Spanish', es = 'Spanish',
    fre = 'French', fra = 'French', fr = 'French', ger = 'German', deu = 'German', de = 'German',
    ita = 'Italian', it = 'Italian', por = 'Portuguese', pt = 'Portuguese', rus = 'Russian', ru = 'Russian',
    chi = 'Chinese', zho = 'Chinese', zh = 'Chinese', kor = 'Korean', ko = 'Korean', ara = 'Arabic', ar = 'Arabic',
    hin = 'Hindi', hi = 'Hindi', tur = 'Turkish', tr = 'Turkish', pol = 'Polish', pl = 'Polish',
    dut = 'Dutch', nld = 'Dutch', nl = 'Dutch', swe = 'Swedish', sv = 'Swedish', nor = 'Norwegian', no = 'Norwegian',
    dan = 'Danish', da = 'Danish', fin = 'Finnish', fi = 'Finnish', cze = 'Czech', ces = 'Czech', cs = 'Czech',
    hun = 'Hungarian', hu = 'Hungarian', gre = 'Greek', ell = 'Greek', el = 'Greek', heb = 'Hebrew', he = 'Hebrew',
    tha = 'Thai', th = 'Thai', vie = 'Vietnamese', vi = 'Vietnamese', ind = 'Indonesian', id = 'Indonesian',
    ukr = 'Ukrainian', uk = 'Ukrainian', rum = 'Romanian', ron = 'Romanian', ro = 'Romanian', bul = 'Bulgarian',
    bg = 'Bulgarian', hrv = 'Croatian', hr = 'Croatian', srp = 'Serbian', sr = 'Serbian', slv = 'Slovenian',
    sl = 'Slovenian', cat = 'Catalan', ca = 'Catalan', glg = 'Galician', gl = 'Galician', baq = 'Basque',
    eus = 'Basque', eu = 'Basque', und = 'Undetermined', mul = 'Multiple languages', zxx = 'No linguistic content',
}

local CODEC = {
    subrip = 'SRT', ass = 'ASS', ssa = 'SSA', webvtt = 'VTT', hdmv_pgs_subtitle = 'PGS', dvd_subtitle = 'VobSub',
    dvb_subtitle = 'DVB', mov_text = 'TX3G', eac3 = 'E-AC3', truehd = 'TrueHD', mpeg2video = 'MPEG-2',
    mpeg4 = 'MPEG-4', h264 = 'H.264', hevc = 'HEVC', pcm_s16le = 'PCM', pcm_s24le = 'PCM',
}

local function lang_name(code)
    if not code or code == '' then return nil end
    return LANG[code:lower()] or code:upper()
end

local function codec_name(c)
    if not c or c == '' then return nil end
    return CODEC[c:lower()] or c:upper()
end

local function channels_text(t)
    local layout, n = t['demux-channels'], t['demux-channel-count']
    if layout and layout ~= '' and not layout:find('^unknown') then
        local l = layout:gsub('%(.-%)', '')
        if l == 'stereo' then return '2.0' elseif l == 'mono' then return '1.0' end
        return l
    end
    if n then return n == 1 and 'Mono' or (n == 2 and '2.0' or (n .. ' ch')) end
    return nil
end

local function track_name(t)
    local lang = lang_name(t.lang)
    local title = t.title
    if title and title ~= '' then
        if lang and not title:lower():find(lang:lower(), 1, true) and #title <= 40 then
            return lang .. ' \194\183 ' .. title
        end
        return title
    end
    return lang or (t.type:sub(1, 1):upper() .. t.type:sub(2) .. ' ' .. t.id)
end

D.track_name = track_name

local function track_hint(t)
    local p = {}
    local codec = codec_name(t.codec)
    if codec then p[#p + 1] = codec end
    if t.type == 'audio' then
        local ch = channels_text(t)
        if ch then p[#p + 1] = ch end
    elseif t.type == 'video' and t['demux-w'] and t['demux-h'] then
        p[#p + 1] = t['demux-w'] .. '\195\151' .. t['demux-h']
    end
    if t.forced then p[#p + 1] = 'Forced' end
    if t.external then p[#p + 1] = 'Ext' end
    return table.concat(p, ' \194\183 ')
end

local function track_details(t)
    local d = {}
    if t.lang and t.lang ~= '' then d[#d + 1] = {'Language', lang_name(t.lang) .. ' (' .. t.lang .. ')'} end
    if t.title and t.title ~= '' then d[#d + 1] = {'Title', t.title} end
    if t.codec then d[#d + 1] = {'Codec', codec_name(t.codec)} end
    if t.type == 'audio' then
        local ch = channels_text(t)
        if ch then d[#d + 1] = {'Channels', ch} end
        if t['demux-samplerate'] then d[#d + 1] = {'Sample rate', string.format('%.1f kHz', t['demux-samplerate'] / 1000)} end
    elseif t.type == 'video' then
        if t['demux-w'] and t['demux-h'] then d[#d + 1] = {'Size', t['demux-w'] .. ' \195\151 ' .. t['demux-h']} end
        if t['demux-fps'] then d[#d + 1] = {'Frame rate', string.format('%.3f fps', t['demux-fps'])} end
    end
    local flags = {}
    if t.default then flags[#flags + 1] = 'Default' end
    if t.forced then flags[#flags + 1] = 'Forced' end
    if t.external then flags[#flags + 1] = 'External' end
    if #flags > 0 then d[#d + 1] = {'Flags', table.concat(flags, ', ')} end
    if t.external and t['external-filename'] then d[#d + 1] = {'File', U.basename(t['external-filename'])} end
    return d
end

-- Track pickers --------------------------------------------------------------------------------------------------------

local function track_items(kind, prop, can_be_off)
    local items = {}
    local any_active = false
    for _, t in ipairs(S.tracks) do
        if t.type == kind then
            local tr = t
            local active = t.selected and t['main-selection'] ~= 1
            if active then any_active = true end
            items[#items + 1] = {
                id = kind .. ':' .. t.id, title = track_name(t), hint = track_hint(t), active = active,
                track_id = t.id, details = track_details(t),
                action = function() mp.set_property_native(prop, tr.id) end,
            }
        end
    end
    if can_be_off then
        table.insert(items, 1, {id = kind .. ':off', title = 'Off', active = not any_active,
            action = function() mp.set_property(prop, 'no') end})
    end
    return items
end

defs.subtitles = function()
    return {id = 'subtitles', title = 'Subtitles', empty = 'No subtitle tracks', build = function()
        local items = track_items('sub', 'sid', true)
        items[#items + 1] = {separator = true}
        if S.n_sub > 1 then
            items[#items + 1] = {id = 'sub2', title = 'Secondary subtitle', hint = S.sub2 and track_name(S.sub2) or 'Off',
                submenu = 'subtitles2', icon = 'subtitles'}
        end
        items[#items + 1] = {id = 'sub-load', title = 'Load subtitle file\226\128\166', submenu = 'browse-subtitle', icon = 'folder'}
        return items
    end}
end

defs.subtitles2 = function()
    return {id = 'subtitles2', title = 'Secondary subtitle', empty = 'No subtitle tracks', build = function()
        local items = {}
        local any = false
        for _, t in ipairs(S.tracks) do
            if t.type == 'sub' then
                local tr = t
                local active = t.selected and t['main-selection'] == 1
                if active then any = true end
                items[#items + 1] = {id = 'sub2:' .. t.id, title = track_name(t), hint = track_hint(t), active = active,
                    track_id = t.id, details = track_details(t), action = function() mp.set_property_native('secondary-sid', tr.id) end}
            end
        end
        table.insert(items, 1, {id = 'sub2:off', title = 'Off', active = not any,
            action = function() mp.set_property('secondary-sid', 'no') end})
        return items
    end}
end

defs.audio = function()
    return {id = 'audio', title = 'Audio tracks', empty = 'No audio tracks', build = function()
        return track_items('audio', 'aid', true)
    end}
end

defs.video = function()
    return {id = 'video', title = 'Video tracks', empty = 'No video tracks', build = function()
        return track_items('video', 'vid', false)
    end}
end

-- Chapters / playlist / editions -------------------------------------------------------------------------------------------

defs.chapters = function()
    return {id = 'chapters', title = 'Chapters', empty = 'No chapters', build = function()
        local items = {}
        local cur = mp.get_property_number('chapter', -1)
        local hours = (S.dur or 0) >= 3600
        for i, ch in ipairs(S.chapters) do
            local finish = S.chapters[i+1] and S.chapters[i+1].time or S.dur
            local details = {}
            if finish and finish>ch.time then
                details = {{'End',U.time(finish,hours)},{'Duration',U.time(finish-ch.time)}}
            end
            items[#items + 1] = {
                id = 'ch:' .. i, number = i, title = (ch.title and ch.title ~= '') and ch.title or ('Chapter ' .. i),
                hint = U.time(ch.time, hours), active = (cur == i - 1), key_label = 'Start', details=details, span={ch.time,finish},
                action = function() mp.set_property_number('chapter', i - 1) end,
            }
        end
        return items
    end}
end

defs.playlist = function()
    return {id = 'playlist', title = 'Playlist', empty = 'Playlist is empty', build = function()
        local items = {}
        local width = #tostring(#S.playlist) > 2 and 3 or 2
        for i, e in ipairs(S.playlist) do
            local name = e.title
            if not name or name == '' then
                name = U.strip_ext(U.basename(e.filename or ''))
                if name == '' then name = e.filename or ('Item ' .. i) end
            end
            items[#items + 1] = {
                id = 'pl:' .. i .. ':' .. tostring(e.id or ''), title = name, hint = string.format('%0' .. width .. 'd', i),
                active = e.current or e.playing or false, key_label = 'Position', details = {{'File', e.filename or ''}},
                search = e.filename,
                action = function() mp.commandv('playlist-play-index', tostring(i - 1)) end,
                on_delete = function() mp.commandv('playlist-remove', tostring(i - 1)) end,
            }
        end
        return items
    end}
end

defs.editions = function()
    return {id = 'editions', title = 'Editions', empty = 'No editions', build = function()
        local items = {}
        local list = mp.get_property_native('edition-list') or {}
        local cur = mp.get_property_number('current-edition', -1)
        for _, e in ipairs(list) do
            local id = e.id
            items[#items + 1] = {id = 'ed:' .. id, title = (e.title and e.title ~= '') and e.title or ('Edition ' .. (id + 1)),
                active = id == cur, action = function() mp.set_property_number('edition', id) end}
        end
        return items
    end}
end

-- Speed / audio output / key bindings -----------------------------------------------------------------------------------------

defs.speed = function()
    return {id = 'speed', title = 'Playback speed', search = false, build = function()
        local items = {}
        local presets = {0.25, 0.5, 0.75, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3, 4}
        local cur = S.speed or 1
        local found = false
        for _, v in ipairs(presets) do
            if math.abs(cur - v) < 0.0005 then found = true end
        end
        if not found then presets[#presets + 1] = cur; table.sort(presets) end
        for _, v in ipairs(presets) do
            local value = v
            items[#items + 1] = {id = 'sp:' .. v, title = string.format('%.2f\195\151', v), active = math.abs(cur - v) < 0.0005,
                hint = v == 1 and 'Normal' or nil, action = function() mp.set_property_number('speed', value) end}
        end
        return items
    end}
end

defs['audio-device'] = function()
    return {id = 'audio-device', title = 'Audio output', empty = 'No devices', build = function()
        local items = {}
        local cur = mp.get_property('audio-device')
        for _, d in ipairs(mp.get_property_native('audio-device-list') or {}) do
            local name = d.name
            items[#items + 1] = {id = 'ad:' .. name, title = (d.description and d.description ~= '') and d.description or name,
                active = name == cur, key_label = 'Device', hint = name == 'auto' and 'Auto' or nil,
                details = {{'Name', name}}, search = name,
                action = function() mp.set_property('audio-device', name) end}
        end
        return items
    end}
end

-- A key in readable form. mpv writes Shift+s as a capital "S"; the hints are drawn in capitals, where that would look
-- the same as a plain "s", so the Shift is spelled out ("Ctrl+S" -> "Ctrl+Shift+S").
local function key_text(k)
    if not k:lower():find('shift+', 1, true) then
        k = k:gsub('[%w_]+', function(t) if #t == 1 and t:find('%u') then return 'Shift+' .. t end end)
    end
    k = k:gsub('Shift%+(Ctrl%+)', '%1Shift+'):gsub('Shift%+(Alt%+)', '%1Shift+')      -- mpv names Shift first
    return (k:gsub('(%w)_(%w)', '%1 %2'))        -- "KP_ADD" -> "KP ADD", but the key "_" stays
end

defs.keybinds = function()
    return {id = 'keybinds', title = 'Key bindings', empty = 'No bindings', build = function()
        local items, seen = {}, {}
        for _, b in ipairs(mp.get_property_native('input-bindings') or {}) do
            local cmd, key = b.cmd, b.key
            if cmd and key and cmd ~= 'ignore' and not cmd:find('^script%-binding nier/') and not key:find('^MOUSE_MOVE')
                and key ~= 'any_unicode' and not seen[key .. '\0' .. cmd] then
                seen[key .. '\0' .. cmd] = true
                local c = cmd
                -- the `#!` / `#@` markers of input.conf menu lines are not part of the title
                local label = b.comment and b.comment:gsub('^[%s!@#]+', '') or ''
                if label == '' then label = cmd:gsub('%s+', ' ') end
                items[#items + 1] = {title = label, hint = key_text(key), key_label = 'Key', search = cmd,
                    details = {{'Command', cmd}, {'Section', b.section or 'default'}},
                    action = function() mp.command(c) end}
            end
        end
        table.sort(items, function(a, b)
            local x, y = a.title:lower(), b.title:lower()
            if x ~= y then return x < y end
            return a.hint < b.hint
        end)
        return items
    end}
end

defs.browse = function() return Browser.def('media') end
defs['browse-subtitle'] = function() return Browser.def('subtitle') end

-- Interface: live switches for the look of this UI. Saving is optional. -------------

D.on_setting = function() end      -- main.lua installs the real handler (palette rebuild etc.)

defs.interface = function()
    return {id = 'interface', title = 'Interface', build = function()
        local items = {}
        local function choice(title, key, value, desc)
            items[#items + 1] = {title = title, active = opts[key] == value, description = desc, keep_open = true,
                action = function() D.on_setting(key, value) end}
        end
        local function toggle(title, key, desc)
            local v = opts[key]
            local on = v == true or (type(v) == 'number' and v > 0)
            items[#items + 1] = {title = title, active = on, hint = on and 'ON' or 'OFF', description = desc, keep_open = true,
                action = function() D.on_setting(key, not on) end}
        end
        items[#items+1]={separator=true,title='Playback'}
        if require('lib/clearance').available then
            toggle('Subtitle clearance','subtitle_clearance','Lift plain subtitles above the controls while they are visible. Styled ASS and image subtitles keep their placement.')
        end
        toggle('Live playback details','playback_details','Sample player properties while Diagnostics is open.')
        toggle('Protect subtitles','avoid_subtitles','Lift the controls and episode cards during subtitle cues.')
        if not opts.private_mode then
            toggle('Remember interface choices','remember_choices','Store appearance and UI choices locally.')
            toggle('Continue Watching','continue_watching','Keep up to 20 local video paths and positions. Turning this off clears the list only.')
            if opts.continue_watching then
                toggle('History previews','history_previews','Read a preview of the selected video while browsing the list.')
                items[#items+1]={title='Continue Watching list',submenu='continue'}
            end
        end
        items[#items + 1] = {separator = true, title = 'Theme'}
        choice('Day', 'theme', 'day', 'Warm paper with charcoal lettering.')
        choice('Night', 'theme', 'night', 'Charcoal with warm ivory lettering.')
        items[#items + 1] = {separator = true, title = 'Effects'}
        toggle('Scanlines', 'scanlines', 'Fine horizontal lines on panels.')
        toggle('Grid', 'grid', 'Faint grid on panels and behind menus.')
        toggle('Hard shadows', 'shadows', 'Offset shadows under panels.')
        toggle('Animation', 'animation', 'Springs, fades and the menu unfold.')
        toggle('Flourish', 'flourish', 'Animate buttons, selection marks and lettering.')
        toggle('Ambient motion', 'ambient_motion', 'Orbiting marker on standby and blinking light when paused.')
        return items
    end}
end

-- input.conf `#!` menu --------------------------------------------------------------------------------------------------------------

-- One line about each built-in menu, for the info card beside the list
local ABOUT = {
    subtitles = 'The subtitle tracks of this file.',
    audio = 'The audio tracks of this file.',
    chapters = 'The chapters of this file.',
    browse = 'Look through your folders and open a video.',
    ['audio-device'] = 'Choose the device that plays the audio.',
    keybinds = 'Search shortcuts by key or action. Press Enter to run one.',
    interface = 'Theme, subtitle clearance and optional local settings.',
}

-- Native menu targets: a `script-message-to nier menu <id>` entry in input.conf's `#!` lines opens the matching
-- submenu instead of showing a raw command in the item details.
local PREFIXES = {'no%-osd', 'osd%-auto', 'osd%-bar', 'osd%-msg', 'osd%-msg%-bar', 'async', 'sync', 'raw',
    'expand%-properties', 'repeatable', 'nonrepeatable'}

local function native_for(cmd)
    local c = cmd
    local changed = true
    while changed do
        changed = false
        for _, p in ipairs(PREFIXES) do
            local rest = c:match('^' .. p .. '%s+(.*)$')
            if rest then c = rest; changed = true end
        end
    end
    local menu = c:match('^script%-message%-to%s+nier%s+menu%s+([%w%-]+)%s*$')
    return menu and {submenu = menu, description = ABOUT[menu]} or nil
end

local function read_input_conf()
    local path = mp.get_property('input-conf') or ''
    if path == '' then path = '~~/input.conf' end
    path = mp.command_native({'expand-path', path})
    if type(path) ~= 'string' or path == '' then return nil end
    local f = io.open(path, 'rb')
    if not f then return nil end
    local text = f:read('*a')
    f:close()
    return text
end

local function key_label(key)
    if not key or key == '' then return nil end
    return key_text(key):upper()
end

-- "key command #! Menu > Submenu > Title"; a leading "#" in place of the key means "no key".
local function parse_menu(text)
    local root = {title = 'System', entries = {}, index = {}}
    local found = 0
    for line in (text .. '\n'):gmatch('([^\n]*)\n') do
        line = line:gsub('\r$', '')
        local before, title = line:match('^(.-)%s*#!%s*(.-)%s*$')
        if before and title ~= '' then
            before = before:match('^%s*(.-)%s*$')
            local key, cmd
            if before:sub(1, 1) == '#' then
                key, cmd = '', (before:gsub('^#+%s*', ''))
            else
                key, cmd = before:match('^(%S+)%s+(.+)$')
            end
            if cmd and cmd ~= '' then
                local path = {}
                for _, seg in ipairs(U.split(title, '>')) do path[#path + 1] = U.trim(seg) end
                local leaf = table.remove(path)
                local node = root
                for _, name in ipairs(path) do
                    local child = node.index[name]
                    if not child then
                        child = {title = name, entries = {}, index = {}}
                        node.index[name] = child
                        node.entries[#node.entries + 1] = {node = child}
                    end
                    node = child
                end
                local item
                if leaf == '---' then
                    item = {separator = true}
                else
                    local klabel = key_label(key)
                    -- the key is the hint, which the info column already lists as "Key": no second row for it
                    item = {title = leaf, hint = klabel, key_label = 'Key', details = {}}
                    local nat = native_for(cmd)
                    if nat then
                        item.submenu, item.action, item.description = nat.submenu, nat.action, nat.description
                    else
                        item.command = cmd
                        item.details[#item.details + 1] = {'Command', cmd}
                    end
                end
                node.entries[#node.entries + 1] = {item = item}
                found = found + 1
            end
        end
    end
    return root, found
end

local function node_def(node)
    local items = {}
    for _, e in ipairs(node.entries) do
        if e.node then
            local sub = node_def(e.node)
            local names = {}
            for _, it in ipairs(sub.items) do
                if not it.separator then names[#names + 1] = (it.title:gsub('%s*%b()', '')) end      -- without remarks in brackets
            end
            items[#items + 1] = {title = e.node.title, submenu = sub, key_label = 'Items', hint = nil,
                details = {{'Entries', tostring(#names)}}, description = table.concat(names, ', ') .. '.'}
        else
            items[#items + 1] = e.item
        end
    end
    return {title = node.title, items = items}
end

local function builtin_items()
    local items = {
        {title = 'Open file\226\128\166', icon = 'folder', submenu = 'browse'},
        {title = 'Playlist', icon = 'playlist', submenu = 'playlist', hint = S.pl_count > 1 and tostring(S.pl_count) or nil},
        {title = 'Chapters', icon = 'chapters', submenu = 'chapters'},
        {title = 'Subtitles', icon = 'subtitles', submenu = 'subtitles'},
        {title = 'Audio tracks', icon = 'audio', submenu = 'audio'},
        {title = 'Video tracks', icon = 'video', submenu = 'video'},
        {title = 'Playback speed', submenu = 'speed', hint = string.format('%.2f\195\151', S.speed or 1)},
        {title = 'Audio output', submenu = 'audio-device'},
        {separator = true},
        {title = 'Screenshot', command = 'screenshot', hint = 'S'},
        {title = 'Fullscreen', command = 'cycle fullscreen', hint = 'F'},
        {title = 'Key bindings', submenu = 'keybinds'},
        {title = 'Interface', submenu = 'interface'},
        {separator = true},
        {title = 'Quit', command = 'quit', hint = 'Q'},
    }
    return items
end

local function extras()
    local items = {{separator = true, title = 'Player'}}
    -- no icon here: none of the other rows of this menu has one
    if S.pl_count > 1 then items[#items + 1] = {title = 'Playlist', submenu = 'playlist', hint = tostring(S.pl_count), key_label = 'Files'} end
    items[#items + 1] = {title = 'Playback speed', submenu = 'speed', hint = string.format('%.2f\195\151', S.speed or 1), key_label = 'Now'}
    items[#items + 1] = {title = 'Audio output', submenu = 'audio-device', description = ABOUT['audio-device']}
    items[#items + 1] = {title = 'Key bindings', submenu = 'keybinds', description = ABOUT.keybinds}
    items[#items + 1] = {title = 'Interface', submenu = 'interface', description = ABOUT.interface}
    return items
end

defs.main = function()
    local text = read_input_conf()
    local def
    if text then
        local root, found = parse_menu(text)
        if found > 0 then
            def = node_def(root)
            if opts.menu_extras then
                for _, it in ipairs(extras()) do def.items[#def.items + 1] = it end
            end
        end
    end
    if not def then def = {title = 'Menu', items = builtin_items()} end
    if opts.continue_watching then
        table.insert(def.items,1,{title='Continue Watching',submenu='continue',description='Unfinished local videos'})
    end
    -- Keep input.conf order, titles and actions intact, including custom entries.
    local symbols = {
        subtitles='subtitles', audio='audio', chapters='chapters', playlist='playlist',
        video='video', browse='folder', speed='speed', ['audio-device']='volume',
        keybinds='keys', interface='sliders', ['audio tracks']='audio',
        ['video tracks']='video', ['open file']='folder', diagnostics='scope',
        continue='playlist',
    }
    for _,it in ipairs(def.items) do
        if not it.separator and not it.icon then
            it.icon = symbols[it.submenu] or symbols[(it.title or ''):lower()]
        end
    end
    def.id = 'main'
    def.focus = 'first'
    return def
end

return D
