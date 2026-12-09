-- nier/lib/anim.lua - keyed animated values ("moist" easing). All values are advanced once per rendered frame.
local A = {}

local exp, abs = math.exp, math.abs

local store = {}
local now, dt = 0, 1 / 60
local frame_no = 0

A.busy = false      -- true when any value moved this frame, i.e. another frame is needed
A.ambient_busy = false  -- true when only slow decorative motion is running: main.lua then asks for ~30 frames a second
A.speed = 1         -- global time scale for every animation; 0 switches them off (values snap to their targets)

function A.configure(speed) A.speed = speed end

-- Seconds since t0 on the animation clock; infinite when animations are off.
function A.age(t0)
    if A.speed <= 0 then return math.huge end
    return (now - t0) * A.speed
end

-- Call once at the start of every frame with a monotonic time in seconds.
function A.begin(t)
    local d = t - now
    if d <= 0 or d > 0.1 then d = 1 / 60 end
    now, dt = t, d
    A.busy = false
    A.ambient_busy = false
    frame_no = frame_no + 1
    if frame_no % 240 == 0 then
        for k, s in pairs(store) do
            if now - s.t > 4 then store[k] = nil end
        end
    end
end

function A.dt() return dt end
function A.now() return now end

-- Exponential approach to `target`. rate ~ 8 (slow) .. 30 (snappy). `init` is the start value of a new key.
function A.smooth(key, target, rate, init)
    local s = store[key]
    if not s then
        s = {v = init or target, vel = 0, t = now}
        store[key] = s
    end
    s.t = now
    if A.speed <= 0 then s.v = target; return target end
    local diff = target - s.v
    if abs(diff) < 0.0015 then
        s.v = target
        return target
    end
    s.v = s.v + diff * (1 - exp(-(rate or 14) * A.speed * dt))
    A.busy = true
    return s.v
end

-- Damped spring (slight overshoot = the soft "moist" settle). zeta < 1 overshoots.
function A.spring(key, target, stiffness, zeta, init)
    local s = store[key]
    if not s then
        s = {v = init or target, vel = 0, t = now}
        store[key] = s
    end
    s.t = now
    if A.speed <= 0 then s.v, s.vel = target, 0; return target end
    stiffness = stiffness or 260
    zeta = zeta or 0.72
    local c = 2 * zeta * (stiffness ^ 0.5)
    local left = dt * A.speed
    local moving = false
    while left > 0 do
        local h = left > 1 / 120 and 1 / 120 or left
        local acc = stiffness * (target - s.v) - c * s.vel
        s.vel = s.vel + acc * h
        s.v = s.v + s.vel * h
        left = left - h
    end
    if abs(target - s.v) < 0.0015 and abs(s.vel) < 0.01 then
        s.v, s.vel = target, 0
    else
        moving = true
    end
    if moving then A.busy = true end
    return s.v
end

function A.set(key, v)
    store[key] = {v = v, vel = 0, t = now}
end

function A.get(key, default)
    local s = store[key]
    if s then return s.v end
    return default
end

-- Mark that an external animation is running (e.g. a time-based loop) so the next frame is scheduled.
function A.keep_alive() A.busy = true end

-- Progress 0..1 of a one-shot animation that started at t0 (after `delay` seconds) and lasts `dur` seconds on the
-- animation clock. Frames keep coming until it has finished; with animations off it is 1 at once.
function A.prog(t0, dur, delay)
    local p = (A.age(t0) - (delay or 0)) / dur
    if p >= 1 then return 1 end
    A.busy = true
    if p <= 0 then return 0 end
    return p
end

-- Mark that slow decorative motion (standby scan, blinking lights) is running: it is drawn at a low frame rate.
function A.ambient() A.ambient_busy = true end

return A
