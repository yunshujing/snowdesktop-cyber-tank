-- modules/safe.lua - draw-argument guards.
--
-- The host validates draw arguments strictly and fails fast (0xC0000409, an
-- immediate process abort) rather than raising a Lua error. A bad argument
-- therefore cannot be caught by pcall: it takes the whole desktop down, once
-- per frame, for as long as the bad call keeps being reached.
--
-- That is exactly what happened when a zero was passed as draw.arc's thickness
-- in the neon snail: the preview never unlocked a snail, so the preview was
-- clean, while the live save crashed every frame.
--
-- Anything the API requires to be positive goes through here first.

local safe = {}

safe.MIN_THICKNESS = 0.5
safe.MAX_THICKNESS = 512

-- A stroke width the host will accept. Non-numeric input falls back to the
-- minimum instead of propagating nil into an arithmetic expression. Infinity is
-- rejected too: the comment promises a finite value and an infinite width is
-- exactly the kind of argument the host aborts on.
function safe.thickness(value)
    local width = tonumber(value)
    if not width then return safe.MIN_THICKNESS end
    if width ~= width then return safe.MIN_THICKNESS end -- NaN
    if width < safe.MIN_THICKNESS then return safe.MIN_THICKNESS end
    if width > safe.MAX_THICKNESS then return safe.MAX_THICKNESS end
    return width
end

-- An alpha in [0, 1]. The host rejects anything outside that range.
--
-- `thickness` is the only guard the renderers call on a live path today; the
-- three below are here because the same host abort applies to them and a future
-- call site must not have to remember the rule. They are covered by
-- `safe_test` rather than by production call sites -- keeping them is the point
-- of the module, so "no caller" is not dead code here.
function safe.alpha(value)
    local a = tonumber(value)
    if not a then return 1 end
    if a ~= a then return 1 end
    if a < 0 then return 0 end
    if a > 1 then return 1 end
    return a
end

-- A radius the host will accept: finite and non-negative.
function safe.radius(value)
    local r = tonumber(value)
    if not r then return 0 end
    if r ~= r then return 0 end
    if r < 0 then return 0 end
    if r > 1e6 then return 1e6 end
    return r
end

-- Whether an arc sweep is legal: non-zero, at most one full turn.
function safe.sweep(value)
    local s = tonumber(value)
    if not s then return 1 end
    if s ~= s then return 1 end
    if s == 0 then return 1 end
    if s > 360 then return 360 end
    if s < -360 then return -360 end
    return s
end

return safe
