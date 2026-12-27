--[[
    This script calls a PowerShell helper (Set-RefreshRate.ps1, using the real Win32 display API directly —
    no third-party tool) to change the refresh rate of the display the mpv window is currently open in
    This was written because I could not get autospeedwin to work :(

    The script uses a hotkey by default, but can be setup to run on startup, see the options below for more details

    If the display does not support the specified resolution or refresh rate it will silently fail
    If the video refresh rate does not match any on the whitelist it will pick the next highest.
    If the video fps is higher tha any on the whitelist it will pick the highest available
    The whitelist is specified via the script-opt 'rates'. Valid rates are separated via semicolons, do not include spaces and list in asceding order.
        Example:    script-opts=changerefresh-rates="23;24;30;60"

    You can also set a custom display rate for individual video rates using a hyphen:
        Example:    script-opts=changerefresh-rates="23;24;25-50;30;60"
    This will change the display to 23, 24, and 30 fps when playing videos in those same rates, but will change the display to 50 fps when
    playing videos in 25 Hz

    The script will keep track of the original refresh rate of the monitor and revert when either the
    correct keybind is pressed, or when mpv exits. The original rate needs to be included on the whitelist and follows
    custom rate rules (i.e. if the monitor was originally 25Hz and the whitelist contains "25-50", then it will revert to 50)

    The script is able to find the current resolution of the monitor and will always use those dimensions when switching refresh rates,
    however I have an UHD mode (option is UHD_adaptive) hardcoded to use a resolution of 3840x2160p for videos with a height of > 1440 pixels.

    It is possible to disable automatic resolution detection and use manual values (see options below).
    The detection is done via switching to fullscreen mode and grabbing the resolution of the OSD, so it can be disabled if one finds it annoying.

    The keybind to switch refresh rates is f10 by default, but this can be changed by setting different script bindings in input.conf. All of the valid keybinds,
    their names, and their defaults are at the bottom of this script file

    You can also send refresh change commands directly using script messages:
        script-message change-refresh [width] [height] [rate] [display]

    Display stands for the display number (starting from 0) which is printed to the console when the display is changed.
    Leaving out this argument will auto-detect the currently used monitor, like the usual behaviour.

    These script messages completely bypass the whitelist and rate associations and are sent to Set-RefreshRate.ps1 directly, so make sure you send a valid integer.
    They are also completely independant from the usual automatic reversion system, so you'll have to handle that yourself.

    Note that if the mpv window is lying across multiple displays it may not save the original refresh rate of the correct display

    See below for the full options list, don't change the defaults manually, use script opts.
]]--

msg = require 'mp.msg'
utils = require 'mp.utils'
require 'mp.options'

-- Resolve the helper from mpv's active config directory so the portable tree
-- can be moved without changing this vendored script.
local function default_helper_script()
    -- Prefer the script's own directory (always available, CWD-independent):
    -- this file lives in scripts/display/, the helper in tools/.
    local ok, script_dir = pcall(mp.get_script_directory)
    if ok and script_dir and script_dir ~= '' then
        return script_dir:gsub('\\', '/') .. '/../../tools/Set-RefreshRate.ps1'
    end
    local config_dir = mp.get_property('config-dir')
    if config_dir and config_dir ~= '' then
        return config_dir:gsub('\\', '/') .. '/tools/Set-RefreshRate.ps1'
    end
    return 'tools/Set-RefreshRate.ps1'
end

--options available through --script-opts=changerefresh-[option]=value
--all of these options can be changed at runtime using profiles, the script will automatically update
local options = {
    --the location of Set-RefreshRate.ps1 (PowerShell-native, no third-party tool required)
    helper_script = default_helper_script(),

    --list of valid refresh rates, separated by semicolon, listed in ascending order
    --by adding a hyphen after a number you can set a custom display rate for that specific video rate:
    --  "23;24;25-50;60"  Will set the display to 50fps for 25fps videos
    --this whitelist also applies when attempting to revert the display, so include that rate in the list
    --Set-RefreshRate.ps1 only accepts integers (same constraint nircmd had), DO NOT use the full refresh rate, i.e. 23.976
    rates = "23;24;25;29;30;50;59;60;165",

    --change refresh automatically on startup
    auto = false,

    --duration (in seconds) of the pause when changing display modes
    --set to zero to disable video pausing
    pause = 3,

    --colour bit depth to send to Set-RefreshRate.ps1
    --you shouldn't need to change this, but it's here just in case
    bdepth = "32",

    --set whether to use the estimated fps or the container fps
    --see https://mpv.io/manual/master/#command-interface-container-fps for details
    estimated_fps = false,

    --automatically detect monitor resolution when changing refresh rates
    --will use this resolution when reverting changes
    detect_display_resolution = true,

    --default width and height to use when changing & reverting the refresh rate
    --ony used if detect_display_resolution is false
    original_width = 2560,
    original_height = 1440,

    --if this value is set to anything but zero to script will always to to revert to this rate
    --this rate bypasses the usual rates whitelist, so make sure it is valid
    --the actual original rate will be ignored
    original_rate = 0,

    --if enabled, this mode sets the monitor to the specified dimensions when the resolution of the video is greater than or equal to the threshold
    --if less than the threshold the monitor will be set to the default shown above, or to the current resolution
    --this feature is only really useful if you don't want to be upscaling video to UHD, but still want to play UHD files in native resolution
    UHD_adaptive = false,
    UHD_threshold = 1440,
    UHD_width = 3840,
    UHD_height = 2160,

    --set whether to output status messages to the osd
    osd_output = true
}

local var = {
    --saved as strings
    dname = "",
    dnumber = "",

    --saved as numbers
    current_width = 0,
    current_height = 0,
    original_width = options.original_width,
    original_height = options.original_height,
    original_fps = 0,
    new_fps = 0,
    new_width = 0,
    new_height = 0,

    --last mode this script applied: a "24 Hz" mode can report 23.97, so flooring display-fps cannot recognise it
    applied_rate = nil,
    quitting = false,

    beenReverted = true,
    rateList = {},
    rates = {}
}

--is run whenever a change in script-opts is detected
function updateOptions(changes)
    msg.verbose('updating options')
    msg.debug(utils.to_string(changes))

    --only runs the heavy commands if the rates string has been changed
    if changes == nil or changes.rates then
        msg.verbose('rates whitelist has changed')

        checkRatesString()
        updateTable()
    end

    --allow the auto option to be changed at runtime using profiles
    if changes and changes.auto and options.auto then
        mp.add_timeout(1.5, matchVideo)
    end
end
read_options(options, 'changerefresh', updateOptions)

--checks if the rates string contains any invalid characters
function checkRatesString()
    local str = options.rates

    str = str:gsub(";", '')
    str = str:gsub("%-", '')

    if str:match("%D") then
        msg.error('Rates whitelist contains invalid characters, can only contain numbers, semicolons and hyphens. Be prepared for the script to crash')
    end
end

--creates an array of valid video rates and a map of display rates to switch to
function updateTable()
    var.rates = {}
    var.rateList = {}

    msg.verbose("updating tables of valid rates")
    for rate in string.gmatch(options.rates, "[^;]+") do
        msg.debug("found option: " .. rate)
        if rate:match("-") then
            msg.debug("contains hyphen, extracting custom rates")

            local originalRate = rate:gsub("-.*$", "")
            msg.debug("-originalRate = " .. originalRate)

            local newRate = rate:gsub(".*-", "")
            msg.debug("-customRate = " .. newRate)

            originalRate = tonumber(originalRate)
            newRate = tonumber(newRate)

            --tests for nil values caused by missing rates on either side of hyphens
            if originalRate == nil and newRate == nil then
                msg.debug('-no rates found, ignoring')
                goto loopend
            end

            if originalRate == nil then
                msg.warn("missing rate before hyphen in whitelist, ignoring option")
                goto loopend
            end
            if newRate == nil then
                msg.warn("missing rate after hyphen in whitelist for option: " .. rate)
                msg.warn("ignoring and setting " .. rate .. " to " .. originalRate)
                newRate = originalRate
            end
            var.rates[originalRate] = newRate
            rate = originalRate
        else
            rate = tonumber(rate)
            var.rates[rate] = rate
        end
        table.insert(var.rateList, rate)

        ::loopend::
    end

    if #var.rateList < 1 then
        msg.warn('rate list empty, will not be able to change refresh rate')
    end
end

--saves the current resolution of the display
--this value is only stored until the changeRefresh function returns
--this function exists because the current res information is required at different points for different commands and to find
--the res the player must switch into and out of fullscreen. Doing so multiple times would be annoying, so
--this function makes sure it will only happen once, no matter which command is sent
function setCurrentRes()
    if options.detect_display_resolution and var.current_width == 0 then
        var.current_width, var.current_height = getDisplayResolution()
    elseif var.current_width == 0 then
        var.current_width, var.current_height = options.original_width, options.original_height
    end
end

--prints osd messages if the option is enabled
function osdMessage(string)
    if options.osd_output then
        mp.osd_message(string)
    end
end

--shows the applied display mode: a nier notification card when nier is running, plain OSD otherwise
local function displayModeMessage(width, height, rate)
    if var.quitting then return end
    if mp.get_property_native('user-data/nier-hud') ~= nil then
        mp.commandv('script-message-to', 'nier', 'display-mode', tostring(width), tostring(height), tostring(rate))
    elseif options.osd_output then
        mp.osd_message("Display: " .. tostring(width) .. "x" .. tostring(height) .. " " .. tostring(rate) .. " Hz")
    end
end

--calls the PowerShell helper to change the display resolution and rate
function changeRefresh(width, height, rate, display)
    rate = tostring(rate)
    width = tostring(width)
    height = tostring(height)
    display = tostring(display)

    setCurrentRes()

    --Added 2026-08-23: skip the whole display-mode change (subprocess spawn + Win32 call) when
    --already at the target mode, not just the pause below. Previously only the pause was skipped,
    --so back-to-back same-framerate episodes still spawned powershell.exe and called
    --ChangeDisplaySettingsEx for a change that does nothing.
    local display_fps = mp.get_property_number('display-fps', 0)
    if  tostring(var.current_height) == height and
        tostring(var.current_width) == width and
        (tostring(math.floor(display_fps)) == rate or
         (var.applied_rate == rate and math.abs(display_fps - tonumber(rate)) < 1))
    then
        msg.verbose('display already at target mode (' .. width .. 'x' .. height .. ' ' .. rate .. 'Hz), skipping')
        var.current_width, var.current_height = 0, 0
        return
    end

    msg.verbose('calling powershell with: ' .. options.helper_script .. " -Width " .. width .. " -Height " .. height .. " -Rate " .. rate .. " -DeviceName " .. var.dname)

    msg.info("changing display " .. var.dname .. " to " .. width .. "x" .. height .. " " .. rate .. "Hz")

    --pauses the video while the change occurs to avoid A/V desyncs
    if options.pause > 0 and not mp.get_property_bool("pause") then
        mp.set_property_bool("pause", true)
        mp.add_timeout(options.pause, function()
            mp.set_property_bool("pause", false)
        end)
    end

    local process = mp.command_native({
        name = 'subprocess',
        playback_only = false,
        args = {
            "powershell.exe",
            "-NoProfile",
            "-ExecutionPolicy", "Bypass",
            "-File", options.helper_script,
            "-Width", width,
            "-Height", height,
            "-Rate", rate,
            "-DeviceName", var.dname,
            "-BitDepth", options.bdepth
        },
        --mpv aborts attached helpers about 2 s into shutdown, which could leave the desktop at the video rate:
        --on quit let the helper outlive mpv (a detached process cannot have its output captured)
        detach = var.quitting,
        capture_stdout = not var.quitting,
        capture_stderr = not var.quitting
    })

    if (process.status ~= 0) then
        msg.warn(utils.to_string(process))
        msg.error('Error sending command')
        if process.error_string == "init" then
            msg.error('could not start powershell.exe')
        else
            msg.error('Set-RefreshRate.ps1 output: ' .. (process.stderr or process.stdout or '(none)'))
        end
        var.current_width, var.current_height = 0, 0
        return
    end

    var.applied_rate = rate
    displayModeMessage(width, height, rate)

    --clears the memory for the display resolution
    var.current_width, var.current_height = 0, 0
end

--finds the display resolution by going into fullscreen and grabbing the resolution of the OSD
--this is seemingly the easiest way to get the true screen resolution
--if detect_screen_resolution is disabled this won't be required
function getDisplayResolution()
    local isFullscreen = mp.get_property_bool('fullscreen')

    mp.set_property_bool('fullscreen', true)

    --requires a small delay for the osd to go to fullscreen
    local time = mp.get_time()
    while time + 0.1 > mp.get_time() do end

    local width, height = mp.get_osd_size()
    if type(width) ~= "number" or type(height) ~= "number" then
        msg.warn("getDisplayResolution: no OSD size (vo=null?) - skipping")
        mp.set_property_bool("fullscreen", isFullscreen)
        return nil, nil
    end

    msg.verbose('current monitor resolution = ' .. width .. 'x' .. height)

    mp.set_property_bool("fullscreen", isFullscreen)

    return width, height
end

--Finds the name of the display mpv is currently running on
--when passed display names nircmd seems to apply the command across all displays instead of just one
--so to get around this the name must be converted into an integer
--(historical: nircmd itself isn't called anymore -- see changeRefresh below, which passes
--Set-RefreshRate.ps1 the string name directly. This number now only serves this script's own
--0-based script-message API and OSD text.)
--the names are in the form \\.\DISPLAY# starting from 1, while the integers start from 0
function getDisplayDetails()
    local name = mp.get_property_native('display-names')

    --no display attached (vo=null, image/audio-only output): nothing to switch, bail out quietly
    if name == nil or #name == 0 then
        msg.verbose('no display attached, skipping refresh handling')
        return nil, nil
    end

    --the display-fps property always refers to the display with the lowest refresh rate
    --there is no way to test which display this is, so reverting the refresh when mpv is on multiple monitors is unpredictable
    --however, by default I'm just selecting whatever the first monitor in the list is
    if #name > 1 then
        msg.warn('mpv window is on multiple displays, script may revert to wrong display rate')
    end

    name = name[1]
    msg.verbose('display name = ' .. name)

    --extract the display number from \\.\DISPLAY# (handles DISPLAY10+ correctly)
    local numberMatch = name:match('DISPLAY(%d+)$')
    local number = numberMatch and (tonumber(numberMatch) - 1) or 0

    msg.verbose('display number = ' .. number)
    return name, tostring(number)
end

--chooses a width and height to switch the display to based on the resolution of the video
function getModifiedWidthHeight(width, height)
    --if UHD adaptive is disabled then it doesn't matter what the video resolution is it'll just use the current resolution
    if (options.UHD_adaptive == false) then
        setCurrentRes()
        height = var.current_height
        width = var.current_width
        goto functionend
    end
    --sets the monitor to 2160p if an UHD video is played, otherwise set to the default
    if (height < options.UHD_threshold) then
        setCurrentRes()
        height = var.current_height
        width = var.current_width
    else
        height = options.UHD_height
        width = options.UHD_width
    end

    ::functionend::
    msg.verbose("setting display to: " .. width .. "x" .. height)
    return width, height
end


--picks which whitelisted rate to switch the monitor to
function findValidRate(rate)
    msg.verbose('searching for closest valid rate to ' .. rate)

    rate = tonumber(rate)

    -- Prefer the highest whitelisted rate that is an even multiple of the
    -- content rate (e.g. true 24fps -> 144Hz, 25fps -> 50Hz, 29.97fps -> 60Hz):
    -- identical frames, perfectly even pacing, no interpolation, no VRR needed.
    -- Ratio must be near-integer (tolerance 0.003): 144/23.976 = 6.006 is
    -- correctly rejected, so fractional broadcast rates keep their fixed mode.
    local bestMultiple = nil
    for i = 1, #var.rateList, 1 do
        local r = var.rateList[i]
        if r > rate then
            local q = r / rate
            if math.abs(q - math.floor(q + 0.5)) < 0.003 then
                bestMultiple = r
            end
        end
    end
    if bestMultiple ~= nil then
        msg.verbose('even multiple found: ' .. rate .. 'fps -> ' .. bestMultiple .. 'Hz')
        var.rates[rate] = bestMultiple
        return bestMultiple
    end

    --if the rate already exists in the table then the function just returns that
    if var.rates[rate] ~= nil then
        msg.verbose(rate .. ' already in list, returning matching rate: ' .. var.rates[rate])
        return var.rates[rate]
    end

    local closestRate

    --picks either the same fps in the whitelist, or the next highest
    --if none of the whitelisted rates are higher, then it uses the highest
    for i = 1, #var.rateList, 1 do
        closestRate = var.rateList[i]
        msg.debug('comparing ' .. rate .. ' to ' .. closestRate)
        if (closestRate >= rate) then
            break
        end
    end

    if closestRate == nil then
        closestRate = 0
    end
    msg.verbose('closest rate is ' .. closestRate .. ', saving...')

    --saves the rate to reduce repeated searches
    var.rates[rate] = var.rates[closestRate]

    return closestRate
end

--executes commands to switch monior to video refreshrate
function matchVideo()
    --gets display details
    local dname, dnumber = getDisplayDetails()
    if dname == nil then
        return
    end

    --if the change is executed on a different monitor to the previous, and the previous monitor has not been been reverted
    --then revert the previous changes before changing the new monitor
    if ((var.beenReverted == false) and (var.dname ~= dname)) then
        msg.verbose('changing new display, reverting old one first')
        revertRefresh()
    end

    --records video properties
    var.new_width = mp.get_property_number('dwidth')
    var.new_height = mp.get_property_number('dheight')
    msg.verbose("video resolution = " .. tostring(var.new_width) .. "x" .. tostring(var.new_height))

    --saves either the estimated or specified fps of the video
    if (options.estimated_fps == true) then
        var.new_fps = mp.get_property_number('estimated-vf-fps', 0)
    else
        var.new_fps = mp.get_property_number('container-fps', 0)
    end
    
    --Floor is used because 23fps video has an actual framerate of ~23.9, this occurs across many video rates
    var.new_fps = math.floor(var.new_fps)

    --audio-only files, cover art and still images have no real frame rate (container-fps is 0 or a placeholder),
    --so switching the display for them only costs a pause and a pointless mode change
    if var.new_fps < 1
        or mp.get_property_bool('current-tracks/video/image', false)
        or mp.get_property_bool('current-tracks/video/albumart', false) then
        msg.verbose('no real video frame rate (audio, cover art or image), not changing the display mode')
        return
    end

    var.new_width, var.new_height = getModifiedWidthHeight(var.new_width, var.new_height)

    --picks which whitelisted rate to switch the monitor to based on the video rate
    var.new_fps = findValidRate(var.new_fps)

    --if beenReverted=true, then the current display settings may not be saved
    if (var.beenReverted == true) then
        setCurrentRes()

        --saves the actual resolution only if option set, otherwise uses the defaults
        msg.verbose('saving original resolution: ' .. var.current_width .. 'x' .. var.current_height)
        var.original_width, var.original_height = var.current_width, var.current_height

        var.original_fps = math.floor(mp.get_property_number('display-fps', 0))
        msg.verbose('saving original fps: ' .. var.original_fps)
    end

    --saves the current name and number for next time
    var.dname = dname
    var.dnumber = dnumber

    changeRefresh(var.new_width, var.new_height, var.new_fps, dnumber)
    var.beenReverted = false
end

--reverts the monitor to its original refresh rate
function revertRefresh()
    if (var.beenReverted == false) then
        msg.verbose("reverting refresh rate")

        local rate
        if options.original_rate == 0 then
            rate = findValidRate(var.original_fps)
        else
            rate = options.original_rate
        end
        changeRefresh(var.original_width, var.original_height, rate, var.dnumber)
        var.beenReverted = true
    else
        msg.verbose("aborting reversion, display has not been changed")
        osdMessage('[change-refresh] display has not been changed')
    end
end

--sets the current resolution and refresh as the default to use upon reversion
function setDefault()
    var.original_width, var.original_height = getDisplayResolution()
    if var.original_width == nil then var.original_width = options.original_width end
    if var.original_height == nil then var.original_height = options.original_height end
    var.original_fps = math.floor(mp.get_property_number('display-fps', 0))

    var.beenReverted = true

    --logging change to OSD & the console
    msg.info('set ' .. var.original_width .. "x" .. var.original_height .. " " .. var.original_fps .. "Hz as defaut display rate")
    osdMessage('Change-Refresh: set ' .. var.original_width .. "x" .. var.original_height .. " " .. var.original_fps .. "Hz as defaut display rate")
end

--toggles between using estimated and specified fps
function toggleFpsType()
    if options.estimated_fps then
        options.estimated_fps = false
        osdMessage("[Change-Refresh] now using container fps")
        msg.info("now using container fps")
    else
        options.estimated_fps = true
        osdMessage("[Change-Refresh] now using estimated fps")
        msg.info("now using estimated fps")
    end
    return
end

--runs the script automatically on startup if option is enabled
function autoChange()
    if options.auto then
        --waits until some of the required properties have been loaded before running
        msg.verbose('automatically changing refresh')
        mp.add_timeout(0.5, matchVideo)
    end
end

function scriptMessage(width, height, rate, display)
    local name
    if display == nil then
        name, display = getDisplayDetails()
    end

    if display == nil then
        msg.warn('no display attached, ignoring change-refresh message')
        return
    end

    if width == nil or height == nil or rate == nil then
        msg.warn('script message must include a width, height, and rate')
        return
    end

    msg.verbose('recieved script message: ' .. width .. ' ' .. height .. ' ' .. rate .. ' ' .. display)
    changeRefresh(width, height, rate, display)
end

updateOptions()

--tries to change current display to match video fps (the main function you'd want to use)
mp.add_key_binding("f10", "match-refresh", matchVideo)

--reverts monitor to original refreshrate
mp.add_key_binding("Ctrl+f10", "revert-refresh", revertRefresh)

--switches between using estimated and specified fps property
mp.add_key_binding("", 'toggle-fps-type', toggleFpsType)

--set the current resolution and refresh rate as the default
mp.add_key_binding("", "set-default-refresh", setDefault)

--sends a command to switch to the specified display rate
--syntax is: script-message change-refresh [width] [height] [rate] [display]
mp.register_script_message("change-refresh", scriptMessage)

--runs the script automatically on startup if option is enabled
mp.register_event('file-loaded', autoChange)

--reverts refresh on mpv shutdown
mp.register_event("shutdown", function()
    var.quitting = true
    revertRefresh()
end)
