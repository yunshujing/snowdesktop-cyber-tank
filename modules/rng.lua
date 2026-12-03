-- modules/rng.lua - deterministic LCG.
--
-- Pure: no host APIs, so `snowwidget test` can drive the whole simulation
-- from fixed seeds and previews never flicker between runs.

local rng = {}

local MOD = 2147483648

function rng.new(seed)
    local s = math.floor(tonumber(seed) or 1) % MOD
    if s <= 0 then s = s + (MOD - 1) end
    return { s = s }
end

function rng.next(r)
    r.s = (1103515245 * r.s + 12345) % MOD
    return r.s / MOD
end

function rng.range(r, low, high)
    return low + (high - low) * rng.next(r)
end

function rng.int(r, low, high)
    return math.floor(rng.range(r, low, high + 1))
end

function rng.pick(r, list)
    if #list == 0 then return nil end
    return list[rng.int(r, 1, #list)]
end

function rng.chance(r, probability)
    return rng.next(r) < probability
end

return rng
