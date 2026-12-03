-- modules/geometry.lua - one definition for every number both views share.
--
-- The two views promise the same tank: same water line, same sand line, same
-- fish length. That promise only holds if those numbers live in one place.
-- The fish length in particular used to be `min(w, h) * 0.26` in the vector
-- renderer and `w * 0.28` in the ASCII one, which made a fish 76% wider in the
-- code view on a 4x2 card.

local geometry = {}

-- Water column: the surface sits at this fraction of the height, the sand at
-- SAND_RATIO. Both renderers and the scene mapping read these.
geometry.WATER_TOP_RATIO = 0.174
geometry.SAND_RATIO = 0.86

-- Fish body length at stage 1, relative to min(w, h). Stage scaling lives in
-- sim.stageScale so growth stages stay a simulation concern.
geometry.FISH_RATIO = 0.26

function geometry.sandTop(h)
    return (tonumber(h) or 0) * geometry.SAND_RATIO
end

function geometry.waterTop(h)
    return (tonumber(h) or 0) * geometry.WATER_TOP_RATIO
end

function geometry.fishLength(w, h, scale)
    local short = math.min(tonumber(w) or 0, tonumber(h) or 0)
    local length = short * geometry.FISH_RATIO
    if length < 16 then length = 16 end
    if length > 110 then length = 110 end
    return length * (tonumber(scale) or 1)
end

-- The code view draws a fish as a string of characters. A monospace character
-- is about 0.60 of the font size wide, so this returns the font size that makes
-- the whole string as long as the vector fish is drawn.
--
-- The vector body parameter (BODY spans +0.50 to -0.32, tail to -0.52..-0.68)
-- means a whole fish measures about 1.16x its `length` argument from nose to
-- tail tip. The ASCII string is the whole fish, so it aims at that span; aiming
-- at the bare body length made every code-view fish about 15% short.
geometry.GLYPH_ADVANCE = 0.60
geometry.FISH_SPAN = 1.16

-- Character art reads smaller than its measured size. A 9-character string at
-- the geometrically-correct length is mostly empty cell with thin strokes, so
-- next to a filled vector body of the same span it looks like a minnow. This
-- multiplier applies to the code view's fish only: the vector views are
-- unchanged, and the shared water line, sand line, fish anchor and sim
-- coordinates are all untouched. It is a rendering weight, not a position.
geometry.CODE_FISH_BOOST = 1.35

function geometry.glyphFontSize(w, h, scale, glyphChars)
    local target = geometry.fishLength(w, h, scale) * geometry.FISH_SPAN
        * geometry.CODE_FISH_BOOST
    local cells = math.max(1, tonumber(glyphChars) or 1)
    local size = target / (cells * geometry.GLYPH_ADVANCE)
    if size < 8 then size = 8 end
    if size > 56 then size = 56 end
    return size
end

return geometry
