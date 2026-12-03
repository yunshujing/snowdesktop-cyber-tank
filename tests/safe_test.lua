local safe = module.require("modules/safe.lua")

local function near(actual, expected, tolerance, label)
    if math.abs(actual - expected) > tolerance then
        error(string.format("%s: expected %s, got %s", label,
            tostring(expected), tostring(actual)), 2)
    end
end

local function truthy(value, label)
    if not value then error(label, 2) end
end

return {
    ["a zero thickness is raised to the minimum"] = function()
        -- draw.arc's sixth argument must be positive. Zero makes the host abort
        -- the process (0xC0000409), which cannot be caught: it took the live
        -- desktop down once per frame while a snail was unlocked.
        --
        -- The literal is deliberate. Asserting `== safe.MIN_THICKNESS` would
        -- pass even if MIN_THICKNESS were lowered to 0, which is the exact
        -- crash this file exists to prevent.
        near(safe.thickness(0), 0.5, 1e-9, "zero")
        near(safe.thickness(-4), 0.5, 1e-9, "negative")
        truthy(safe.thickness(0) > 0, "a stroke width is always positive")
    end,

    ["a missing or hostile thickness still yields a usable width"] = function()
        near(safe.thickness(nil), 0.5, 1e-9, "nil")
        near(safe.thickness("wide"), 0.5, 1e-9, "not a number")
        local nan = 0 / 0
        near(safe.thickness(nan), 0.5, 1e-9, "NaN")
        near(safe.thickness(math.huge), safe.MAX_THICKNESS, 1e-9,
            "infinity is bounded, not passed through")
        near(safe.thickness(-math.huge), 0.5, 1e-9, "negative infinity")
    end,

    ["a real thickness passes through unchanged"] = function()
        near(safe.thickness(2.5), 2.5, 1e-9, "ordinary width")
        near(safe.thickness(1.4), 1.4, 1e-9, "small width")
    end,

    ["alpha is clamped into the unit range"] = function()
        near(safe.alpha(0.5), 0.5, 1e-9, "in range")
        near(safe.alpha(2), 1, 1e-9, "above one")
        near(safe.alpha(-1), 0, 1e-9, "below zero")
        near(safe.alpha(nil), 1, 1e-9, "nil")
    end,

    ["a radius is never negative"] = function()
        near(safe.radius(-3), 0, 1e-9, "negative")
        near(safe.radius(nil), 0, 1e-9, "nil")
        near(safe.radius(12), 12, 1e-9, "positive")
    end,

    ["a radius rejects infinity"] = function()
        truthy(safe.radius(math.huge) < math.huge,
            "infinity is bounded, not passed through")
        truthy(safe.radius(1e9) < math.huge, "an absurd radius is bounded")
    end,

    ["a sweep is non-zero and at most one turn"] = function()
        near(safe.sweep(0), 1, 1e-9, "zero sweep")
        near(safe.sweep(720), 360, 1e-9, "over a turn")
        near(safe.sweep(-720), -360, 1e-9, "over a turn backwards")
        near(safe.sweep(180), 180, 1e-9, "ordinary sweep")
    end,
}
