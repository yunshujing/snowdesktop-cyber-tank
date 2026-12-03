local color = module.require("modules/color.lua")

local function same(actual, expected, label)
    if actual ~= expected then
        error(string.format("%s: expected %s, got %s", label,
            tostring(expected), tostring(actual)), 2)
    end
end

local function channels(value)
    return math.floor(value / 65536) % 256, math.floor(value / 256) % 256,
        value % 256
end

return {
    ["daylight leaves colours untouched"] = function()
        same(color.dim(0xFFFFFF, false), 0xFFFFFF, "white")
        same(color.dim(0x3F8656, false), 0x3F8656, "green")
    end,

    ["night dim is the documented shade factor"] = function()
        same(color.dim(0xE07A5F, true), color.shade(0xE07A5F, -0.45),
            "night shade")
    end,

    ["night lowers every channel"] = function()
        local r, g, b = channels(color.dim(0x3F8656, true))
        local or_, og, ob = channels(0x3F8656)
        if not (r < or_ and g < og and b < ob) then
            error("channels must drop", 2)
        end
    end,

    ["a deeper amount is darker"] = function()
        local default = color.dim(0x3F8656, true)
        local deeper = color.dim(0x3F8656, true, 0.55)
        local dr, dg, db = channels(default)
        local rr, rg, rb = channels(deeper)
        if not (rr < dr and rg < dg and rb < db) then
            error("deeper dim must be darker", 2)
        end
    end,
}
