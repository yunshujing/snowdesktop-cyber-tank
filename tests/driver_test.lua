local driver = module.require("modules/driver.lua")

local function same(actual, expected, label)
    if actual ~= expected then
        error(string.format("%s: expected %s, got %s", label,
            tostring(expected), tostring(actual)), 2)
    end
end

local function near(actual, expected, tolerance, label)
    if math.abs(actual - expected) > tolerance then
        error(string.format("%s: expected %s, got %s", label,
            tostring(expected), tostring(actual)), 2)
    end
end

local function state(overrides)
    local value = {
        speed = 1,
        paused = false,
        lastAdvanceMs = 1000,
        lastFrameMs = 1000,
    }
    for key, item in pairs(overrides or {}) do value[key] = item end
    return value
end

return {
    ["paused driver never advances"] = function()
        local s = state({ paused = true })
        same(driver.onFrame(s, 1300, 300), 0, "paused frame")
        same(driver.onTick(s, 1300, false), 0, "paused tick")
        same(driver.onTick(s, 1300, true), 0, "paused graphics tick")
    end,

    ["ascii tick advances one tenth and marks the clock"] = function()
        local s = state()
        near(driver.onTick(s, 1300, false), 0.1, 1e-9, "ascii tick")
        same(s.lastAdvanceMs, 1300, "ascii tick clock")
    end,

    ["graphics tick only fills a stalled frame gap"] = function()
        local s = state()
        same(driver.onTick(s, 1200, true), 0, "200ms gap")
        local s2 = state()
        near(driver.onTick(s2, 1300, true), 0.3, 1e-9, "300ms gap")
        same(s2.lastAdvanceMs, 1300, "fallback clock")
    end,

    ["frame does not re-step time a tick already consumed"] = function()
        local s = state({ lastAdvanceMs = 2000, lastFrameMs = 1000 })
        same(driver.onFrame(s, 2000, 300), 0, "tick already ran")
        local s2 = state()
        near(driver.onFrame(s2, 1300, 300), 0.3, 1e-9, "frame owns the gap")
    end,

    ["substeps split sim and real time proportionally"] = function()
        local steps = driver.substeps(1.6, 0.1, 0.5)
        same(#steps, 4, "step count")
        local simSum, realSum = 0, 0
        for index = 1, #steps do
            near(steps[index].sim, 0.4, 1e-9, "sim slice")
            simSum = simSum + steps[index].sim
            realSum = realSum + steps[index].real
        end
        near(simSum, 1.6, 1e-9, "sim total")
        near(realSum, 0.1, 1e-9, "real total")
    end,

    ["reset clears both clocks to now"] = function()
        local s = state()
        driver.reset(s, 5000)
        same(s.lastAdvanceMs, 5000, "advance clock")
        same(s.lastFrameMs, 5000, "frame clock")
    end,
}
