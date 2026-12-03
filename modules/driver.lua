-- modules/driver.lua - pure time bookkeeping for the tank driver.
--
-- One simulation is driven by frames in the lively view, by the 100 ms
-- schedule tick in the ASCII view (and as the reduced-motion fallback), and
-- by a stalled-frame fallback. The three paths share lastAdvanceMs so the
-- same real interval can never be stepped twice.

local driver = {}

local function number(value, fallback)
    value = tonumber(value)
    if value == nil or value ~= value or value == math.huge
        or value == -math.huge then
        return fallback
    end
    return value
end

local function clamp(value, low, high)
    if value < low then return low end
    if value > high then return high end
    return value
end

function driver.onFrame(state, nowMs, deltaMs)
    if state.paused then return 0 end
    nowMs = number(nowMs, 0)
    local last = number(state.lastAdvanceMs, nowMs)
    local delta = clamp(number(deltaMs, 0), 0, 1000)
    local gap = nowMs - last
    if gap < 0 then gap = 0 end
    local realMs = math.min(delta, gap)
    state.lastAdvanceMs = nowMs
    state.lastFrameMs = nowMs
    return realMs / 1000 * number(state.speed, 1)
end

function driver.onTick(state, nowMs, frameDriven)
    if state.paused then return 0 end
    nowMs = number(nowMs, 0)
    local speed = number(state.speed, 1)
    if not frameDriven then
        -- ASCII and reduced-motion: the schedule tick is the only clock.
        state.lastAdvanceMs = nowMs
        return 0.1 * speed
    end
    local lastAdvance = number(state.lastAdvanceMs, nowMs)
    local lastFrame = number(state.lastFrameMs, nowMs)
    if nowMs - lastAdvance >= 250 and nowMs - lastFrame >= 250 then
        local real = math.min((nowMs - lastAdvance) / 1000, 0.5)
        state.lastAdvanceMs = nowMs
        return real * speed
    end
    return 0
end

function driver.substeps(simSeconds, realSeconds, maxStep)
    simSeconds = number(simSeconds, 0)
    if simSeconds <= 0 then return {} end
    realSeconds = math.max(0, number(realSeconds, 0))
    maxStep = number(maxStep, 0.5)
    if maxStep <= 0 then maxStep = 0.5 end
    local count = math.max(1, math.ceil(simSeconds / maxStep - 1e-9))
    local simEach = simSeconds / count
    local realEach = realSeconds / count
    local out = {}
    for index = 1, count do
        out[index] = { sim = simEach, real = realEach }
    end
    return out
end

function driver.reset(state, nowMs)
    nowMs = number(nowMs, 0)
    state.lastAdvanceMs = nowMs
    state.lastFrameMs = nowMs
end

return driver
