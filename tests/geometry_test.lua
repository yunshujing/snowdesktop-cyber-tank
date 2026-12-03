local geometry = module.require("modules/geometry.lua")
local sim = module.require("modules/sim.lua")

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
    ["the sand and water lines are one definition"] = function()
        near(geometry.sandTop(240), 240 * 0.86, 1e-9, "sand line")
        near(geometry.waterTop(240), 240 * 0.174, 1e-9, "water top")
    end,

    ["fish length scales off the short side"] = function()
        -- A wide, short card must not grow a longer fish than a square one.
        near(geometry.fishLength(392, 240), 240 * 0.26, 1e-9, "4x2")
        near(geometry.fishLength(240, 392), 240 * 0.26, 1e-9, "rotated")
    end,

    ["fish length keeps the stage scale"] = function()
        local base = geometry.fishLength(392, 240)
        near(geometry.fishLength(392, 240, 2), base * 2, 1e-9, "double scale")
    end,

    ["fish length is clamped at both ends"] = function()
        near(geometry.fishLength(20, 20), 16, 1e-9, "tiny card floor")
        near(geometry.fishLength(2000, 2000), 110, 1e-9, "huge card ceiling")
    end,

    ["the glyph size is a real pixel number, not just its own formula"] = function()
        -- One hand-computed case: a 392x240 card, stage 1, 9 characters.
        -- body = min(392,240) * 0.26 = 62.4 (inside the 16..110 clamp),
        -- target = 62.4 * 1.16 * 1.35 = 97.7184,
        -- size = 97.7184 / (9 * 0.60) = 18.096.
        local font = geometry.glyphFontSize(392, 240, 1, 9)
        near(font, 18.096, 1e-3, "hand-computed glyph font size")
        -- And it really is a font size: the string's drawn width is the target.
        near(9 * font * geometry.GLYPH_ADVANCE, 97.7184, 1e-3,
            "string width equals the target")
    end,

    ["the code view string is the boosted vector body length"] = function()
        -- Both views agree on the *anchor* and on the water/sand lines; the
        -- code view then draws its fish larger, because a character string at
        -- the geometrically-correct size reads smaller than a filled body. The
        -- string's pixel width is cells * fontSize * advance, and it must equal
        -- body length * FISH_SPAN * CODE_FISH_BOOST.
        for _, size in ipairs({ { 392, 240 }, { 192, 240 }, { 492, 488 } }) do
            local w, h = size[1], size[2]
            for stage = 1, 4 do
                local scale = sim.stageScale(stage)
                local body = geometry.fishLength(w, h, scale)
                    * geometry.FISH_SPAN * geometry.CODE_FISH_BOOST
                local cells = 9
                local font = geometry.glyphFontSize(w, h, scale, cells)
                local drawn = cells * font * geometry.GLYPH_ADVANCE
                -- Clamping at 8/56 can only make the string longer than the
                -- body when the body is very small, so allow that direction.
                if font > 8 and font < 56 then
                    near(drawn, body, 1e-6,
                        string.format("%dx%d stage %d", w, h, stage))
                else
                    truthy(drawn >= body - 1e-6, "clamped string is not shorter")
                end
            end
        end
    end,

    ["the code view draws its fish larger than the vector view"] = function()
        -- The complaint was that code-mode animals read as too small. The boost
        -- is the fix, and it must be a rendering-only factor: the vector length
        -- itself must not move.
        local w, h = 392, 240
        local cells = 9
        local font = geometry.glyphFontSize(w, h, 1, cells)
        local drawn = cells * font * geometry.GLYPH_ADVANCE
        local vectorSpan = geometry.fishLength(w, h, 1) * geometry.FISH_SPAN
        truthy(drawn > vectorSpan * 1.2, "code fish is visibly larger")
        near(geometry.fishLength(w, h, 1), h * 0.26, 1e-9,
            "vector length unchanged")
    end,

    ["glyph font size stays inside the readable band"] = function()
        truthy(geometry.glyphFontSize(20, 20, 1, 9) >= 8, "not unreadably small")
        truthy(geometry.glyphFontSize(2000, 2000, 4, 9) <= 56, "not absurdly big")
    end,
}
