-- nier/lib/fx.lua - timestamps of one-shot events that several modules animate from (a pointer press, a pause toggle).
-- Whoever causes the event calls Fx.mark(); whoever draws it asks Fx.get() and measures the age on the animation clock.
local Fx = {}

local marks = {}

-- name: event name; t: time (mp.get_time()); data: any small table describing the event
function Fx.mark(name, t, data)
    marks[name] = {t = t, data = data or {}}
end

-- {t = ..., data = ...} of the latest event with that name, or nil
function Fx.get(name)
    return marks[name]
end

return Fx
