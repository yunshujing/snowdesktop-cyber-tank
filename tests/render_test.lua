local scale = module.require("modules/scale.lua")
local scene = module.require("modules/scene.lua")

local function truthy(value, label)
    if not value then error(label, 2) end
end

local function near(actual, expected, tolerance, label)
    if math.abs(actual - expected) > tolerance then
        error(string.format("%s: expected %s, got %s", label,
            tostring(expected), tostring(actual)), 2)
    end
end

return {
    -- scale.fishSize -------------------------------------------------------

    ["a calm fish draws at its base size"] = function()
        near(scale.fishSize(60, 0, 0, false), 60, 1e-9, "vector base")
        near(scale.fishSize(60, 0, 0, true), 60, 1e-9, "ascii base")
    end,

    ["feeding growth stacks without a ceiling"] = function()
        near(scale.fishSize(60, 1.0, 0, false), 120, 1e-9, "one meal doubles")
        near(scale.fishSize(60, 2.5, 0, false), 210, 1e-9, "growth is linear")
        truthy(scale.fishSize(60, 5.0, 0, false)
            > scale.fishSize(60, 2.5, 0, false), "bigger growth is bigger")
    end,

    ["excitement uses the per-view weight"] = function()
        near(scale.fishSize(100, 0, 1, false), 135, 1e-9, "vector +35%")
        near(scale.fishSize(100, 0, 1, true), 175, 1e-9, "ascii +75%")
        near(scale.fishSize(100, 0, 0.5, true), 137.5, 1e-9,
            "excitement is linear")
    end,

    ["grow and excite compound on top of each other"] = function()
        near(scale.fishSize(100, 0.5, 1, false), 185, 1e-9,
            "1.5 base times 1.35 pulse")
    end,

    ["hostile inputs fall back instead of exploding"] = function()
        near(scale.fishSize(nil, nil, nil, false), 0, 1e-9, "no base")
        near(scale.fishSize(60, -3, -1, false), 60, 1e-9,
            "negative growth and excite clamp to zero")
        near(scale.fishSize(60, 0, 5, false), 81, 1e-9,
            "excite clamps to one")
    end,

    -- scene.coversFood -----------------------------------------------------

    ["food under the fish body is hidden"] = function()
        truthy(scene.coversFood(100, 100, 100, 100, 60), "dead centre")
        truthy(scene.coversFood(110, 100, 100, 100, 60),
            "inside the cover radius")
    end,

    ["food outside the fish body stays visible"] = function()
        truthy(not scene.coversFood(130, 100, 100, 100, 60),
            "past the cover radius")
        truthy(not scene.coversFood(100, 100, 100, 100, 0),
            "a zero-size fish covers nothing")
    end,

    ["a grown fish hides a wider patch"] = function()
        local fry, grown = 20, 80
        truthy(not scene.coversFood(120, 100, 100, 100, fry),
            "outside a fry's reach")
        truthy(scene.coversFood(120, 100, 100, 100, grown),
            "inside a grown fish's reach")
    end,

    ["the cover radius is the documented ratio"] = function()
        local size = 100
        local edge = size * scene.COVER_RATIO
        truthy(scene.coversFood(100 + edge - 0.5, 100, 100, 100, size),
            "just inside")
        truthy(not scene.coversFood(100 + edge + 0.5, 100, 100, 100, size),
            "just outside")
    end,

    -- scene.fishBehindBed ---------------------------------------------------

    ["a low fish draws behind the near blades"] = function()
        truthy(scene.fishBehindBed(0.80, "back"), "deep fish joins the back pass")
        truthy(not scene.fishBehindBed(0.80, "front"),
            "and skips the front pass")
    end,

    ["a fish in the open water draws in front of the bed"] = function()
        truthy(scene.fishBehindBed(0.30, "front"), "high fish joins the front")
        truthy(not scene.fishBehindBed(0.30, "back"),
            "and skips the back pass")
    end,

    ["every fish lands in exactly one layer"] = function()
        for _, y in ipairs({ 0, 0.3, 0.599, 0.6, 0.61, 0.9, 1 }) do
            local back = scene.fishBehindBed(y, "back")
            local front = scene.fishBehindBed(y, "front")
            truthy(back ~= front, "exactly one pass draws y=" .. y)
        end
    end,

    ["the split sits at the documented depth"] = function()
        truthy(not scene.fishBehindBed(scene.BED_DEPTH_Y - 0.001, "back"),
            "just above the line is open water")
        truthy(scene.fishBehindBed(scene.BED_DEPTH_Y, "back"),
            "on the line it is behind the bed")
    end,
}
