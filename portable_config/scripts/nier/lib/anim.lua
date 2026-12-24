-- nier/lib/anim.lua - keyed animated values ("moist" easing). All values are advanced once per rendered frame.
local A = {}

local exp, abs, max = math.exp, math.abs, math.max

local store = {}
local now, dt = 0, 1 / 60
local lead = 0          -- half a display refresh, see A.begin
local frame_no = 0

A.busy = false      -- true when any value moved this frame, i.e. another frame is needed
A.ambient_busy = false  -- true when only slow decorative motion is running: main.lua then asks for ~30 frames a second
A.speed = 1         -- global time scale for every animation; 0 switches them off (values snap to their targets)

function A.configure(speed) A.speed = speed end

-- Seconds since t0 on the animation clock; infinite when animations are off.
function A.age(t0)
    if A.speed <= 0 then return math.huge end
    return (now - t0 + lead) * A.speed
end

-- Call once at the start of every frame with a monotonic time in seconds and the length of one display refresh. The
-- first frame after a rest moves on by one refresh, and one-shot animations are taken at the middle of the refresh the
-- frame stays on screen: the picture that answers a key press then already moves. At 24 Hz the next one is 42 ms away.
function A.begin(t, refresh)
    refresh = refresh or 1 / 60
    local d = t - now
    if d <= 0 or d > max(0.1, 2.5 * refresh) then d = refresh end
    now, dt, lead = t, d, refresh / 2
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
-- `past` (about 0.2) aims that far beyond the target and stops on it. Without it the last few percent of a fade take as
-- long as all the rest: a dozen refreshes at 24 Hz in which only a ghost of the shape hangs in the picture.
function A.smooth(key, target, rate, init, past)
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
    local aim = past and (diff > 0 and target + past or target - past) or target
    s.v = s.v + (aim - s.v) * (1 - exp(-(rate or 14) * A.speed * dt))
    if past and (s.v - target) * diff >= 0 then s.v = target end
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
