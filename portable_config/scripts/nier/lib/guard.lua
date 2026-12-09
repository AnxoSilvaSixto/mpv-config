-- nier/lib/guard.lua - keeps one bad frame or event from taking the whole interface down.
--
-- mpv ends a script at the first uncaught Lua error in any of its callbacks ("Lua error: ... Exiting"). For this
-- script that would mean the interface vanishing for the rest of the session, after it has already switched uosc
-- and the stock OSC off. Guard.install() therefore wraps every callback the script registers with mpv in a pcall:
-- a failure is logged (once per distinct message) and that one call is skipped. If failures keep coming (LIMIT
-- within WINDOW seconds) the breaker trips and `trip` runs once, so main.lua can release the keyboard and mouse,
-- remove the overlay and hand the screen back.
local Guard = {}

local WINDOW, LIMIT = 10, 5     -- this many failures within this many seconds trip the breaker
local MAX_LOGGED = 20           -- distinct messages printed before the log is left alone

local recent = {}               -- times of the latest failures
local logged, n_logged = {}, 0
local tripped = false
local on_trip

function Guard.tripped() return tripped end

-- Record a failure of `where`. Used by the wrappers below and directly by code that catches errors itself.
function Guard.fail(where, err)
    local msg = tostring(err)
    if not logged[msg] and n_logged < MAX_LOGGED then
        logged[msg] = true
        n_logged = n_logged + 1
        mp.msg.error('nier: error in ' .. tostring(where) .. ': ' .. msg)
    end
    local now = mp.get_time()
    recent[#recent + 1] = now
    while recent[1] and now - recent[1] > WINDOW do table.remove(recent, 1) end
    if #recent >= LIMIT and not tripped then
        tripped = true
        mp.msg.error('nier: too many errors - the interface is switched off for this session (restart mpv to try again)')
        if on_trip then
            local ok, err2 = pcall(on_trip)
            if not ok then mp.msg.error('nier: clean-up after errors failed: ' .. tostring(err2)) end
        end
    end
end

local function guarded(where, fn)
    if type(fn) ~= 'function' then return fn end
    return function(...)
        if tripped then return end
        local ok, err = pcall(fn, ...)
        if not ok then Guard.fail(where, err) end
    end
end

-- From now on, every callback this script registers with mpv runs under the guard. `trip` is called once when the
-- breaker opens. Install before anything is registered.
function Guard.install(trip)
    on_trip = trip
    local add_timeout, observe = mp.add_timeout, mp.observe_property
    local add_key, add_message, add_event = mp.add_key_binding, mp.register_script_message, mp.register_event
    mp.add_timeout = function(seconds, fn, disabled)
        return add_timeout(seconds, guarded('timer', fn), disabled)
    end
    mp.observe_property = function(name, kind, fn)
        return observe(name, kind, guarded('property ' .. tostring(name), fn))
    end
    mp.add_key_binding = function(key, name, fn, flags)
        return add_key(key, name, guarded('key binding ' .. tostring(name), fn), flags)
    end
    mp.register_script_message = function(name, fn)
        return add_message(name, guarded('message ' .. tostring(name), fn))
    end
    mp.register_event = function(name, fn)
        return add_event(name, guarded('event ' .. tostring(name), fn))
    end
end

return Guard
