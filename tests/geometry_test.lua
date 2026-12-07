local geometry = module.require("modules/geometry.lua")
local sim = module.require("modules/sim.lua")
local fish = module.require("modules/fish.lua")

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
        -- target = 62.4 * 1.14 * 1.35 = 96.0336,
        -- size = 96.0336 / (9 * 0.60) = 17.784.
        local font = geometry.glyphFontSize(392, 240, 1, 9)
        near(font, 17.784, 1e-3, "hand-computed glyph font size")
        -- And it really is a font size: the string's drawn width is the target.
        near(9 * font * geometry.GLYPH_ADVANCE, 96.0336, 1e-3,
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

    -- One constant could only match one of the nine silhouettes. The old
    -- FISH_SPAN = 1.16 was the classic-plus-long-tail case, so the code view
    -- drew a bulbous fish at 135% of its vector body and a slender one at 94%:
    -- the same fish at two sizes depending on which view was up.
    --
    -- The table is measured here rather than restated, so a change to the body
    -- anchors or the tail lobes in `fish.lua` breaks this test instead of
    -- letting table and drawing drift apart in silence. `fish.update` reports
    -- extentLeft + extentRight, which is exactly the painted nose-to-tip span.
    ["each silhouette aims the code view at its own span"] = function()
        local function paintedSpan(form, fin)
            -- The tail's horizontal wag is `cos(phase) * 0.025`, so the widest
            -- frame is phase 0 and the narrowest is pi. Two samples catch both
            -- ends of the beat without spending the callback's call budget on
            -- a full sweep.
            local widest = 0
            for _, phase in ipairs({ 0, math.pi }) do
                local f = { form = form, fin = fin, stage = 1, phase = phase }
                fish.update(f, 0, 0, 1)
                local span = f.extentLeft + f.extentRight
                if span > widest then widest = span end
            end
            return widest
        end

        for form = 1, #sim.FORMS do
            local name = sim.FORMS[form]
            for fin = 1, 3 do
                local span = geometry.fishSpan(name, fin)
                local painted = paintedSpan(form, fin)
                -- The table is the nominal body; the painted span adds the tail
                -- wag. Assert both that the table is close to the drawing and
                -- that it never exceeds it, so the glyph block cannot be aimed
                -- past the fish it stands for.
                near(span, painted, 0.03, string.format(
                    "%s fin %d: the table tracks the painted span", name, fin))
                truthy(span <= painted + 1e-9, string.format(
                    "%s fin %d: the table does not overshoot the drawing",
                    name, fin))
            end
        end

        -- The two extremes the comment names, so the spread stays real.
        near(geometry.fishSpan("bulbous", 3), 0.86, 1e-9, "the shortest")
        near(geometry.fishSpan("slender", 2), 1.20, 1e-9, "the longest")
        -- An unknown form or fin falls back rather than erroring.
        near(geometry.fishSpan("nope", 1), geometry.FISH_SPAN, 1e-9,
            "unknown form falls back")
        near(geometry.fishSpan("classic", 9), geometry.FISH_SPAN, 1e-9,
            "out-of-range fin falls back")

        -- And the font size follows it: a shorter silhouette gets a smaller
        -- font for the same cell count, so the string stays the same length as
        -- the body it stands for.
        local w, h = 392, 240
        local short = geometry.glyphFontSize(w, h, 1, 9, 0.86)
        local long = geometry.glyphFontSize(w, h, 1, 9, 1.20)
        truthy(short < long, "a shorter silhouette gets a smaller font")
        near(9 * short * geometry.GLYPH_ADVANCE,
            geometry.fishLength(w, h, 1) * 0.86 * geometry.CODE_FISH_BOOST,
            1e-6, "the string matches the short body")
        near(9 * long * geometry.GLYPH_ADVANCE,
            geometry.fishLength(w, h, 1) * 1.20 * geometry.CODE_FISH_BOOST,
            1e-6, "the string matches the long body")
    end,
}
