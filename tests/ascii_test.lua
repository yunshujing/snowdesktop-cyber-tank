local ascii = module.require("modules/ascii.lua")

local function same(actual, expected, label)
    if actual ~= expected then
        error(string.format("%s: expected %s, got %s", label,
            tostring(expected), tostring(actual)), 2)
    end
end

local function truthy(value, label)
    if not value then error(label, 2) end
end

return {
    ["mirrors the fish glyph by direction"] = function()
        local right = ascii.fishGlyph(3, true)
        local left = ascii.fishGlyph(3, false)
        truthy(right:sub(1, 1) == ">", "right starts with >")
        truthy(left:sub(1, 1) == "<", "left starts with <")
        truthy(right:find("o", 1, true) ~= nil, "right has an eye")
        truthy(#right >= 5 and #right <= 14, "glyph stays under a quarter tank width")
    end,

    ["grows the glyph with the stage"] = function()
        truthy(#ascii.fishGlyph(4, true) > #ascii.fishGlyph(1, true),
            "elder glyph is longer")
    end,

    ["varies the body with the fish form"] = function()
        local classic = ascii.fishGlyph(3, true, 1)
        local slender = ascii.fishGlyph(3, true, 2)
        local bulbous = ascii.fishGlyph(3, true, 3)
        truthy(classic ~= slender and slender ~= bulbous, "forms differ")
        truthy(slender:find("~", 1, true) ~= nil, "slender uses tildes")
        truthy(#bulbous > #classic, "bulbous is wider")
    end,

    ["clamps the column into the grid"] = function()
        same(ascii.column(0, 10), 1, "left edge")
        same(ascii.column(1, 10), 10, "right edge")
        same(ascii.column(0.55, 10), 6, "middle")
        same(ascii.column(-1, 10), 1, "underflow")
        same(ascii.column(9, 10), 10, "overflow")
    end,

    ["picks a bubble glyph by size"] = function()
        same(ascii.bubbleGlyph(0.010), "O", "big")
        same(ascii.bubbleGlyph(0.006), "o", "medium")
        same(ascii.bubbleGlyph(0.004), ".", "small")
    end,
}
