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
-- The string is the whole fish, nose to tail tip, so it aims at that span
-- rather than at the bare body length -- aiming at the length made every
-- code-view fish about 15% short.
--
-- That span is not one number. The three body forms and three tail shapes give
-- nine silhouettes, and a single constant could only ever match one of them:
-- nose-to-tip runs from 0.860 (bulbous with the short tail) to 1.200 (slender
-- with the long one). `FISH_SPAN` is the classic-plus-long-tail case, 1.14, so a
-- bulbous fish was drawn 135% of its vector body and a slender one 94% -- the
-- same fish, two sizes, depending on which view was up. `fishSpan(form, fin)`
-- now returns the real figure and the caller passes it in.
geometry.GLYPH_ADVANCE = 0.60
geometry.FISH_SPAN = 1.14

-- Nose-to-tail-tip span of a silhouette, in units of the `length` argument, as
-- a function of the body form and tail shape. Read off `fish.lua`: the nose is
-- `anchors[1].x` and the tail tip is the furthest TAILS vertex, so each value is
-- simply `nose + |tip|`:
--
--   classic  nose 0.50 + tips 0.54/0.64/0.46 -> 1.04/1.14/0.96
--   slender  nose 0.56 + same tips          -> 1.10/1.20/1.02
--   bulbous  nose 0.40 + same tips          -> 0.94/1.04/0.86
--
-- Two terms are deliberately left out. `fish.update` wags the tail by up to
-- `cos(phase) * 0.025` and stretches it by 1.22 at stage 4, so the painted span
-- runs at most ~0.06 longer than these figures. Both sit far under the 1.35
-- `CODE_FISH_BOOST` applied on top, and aiming at the nominal body keeps the
-- glyph block a stable size instead of pulsing with the tail beat.
geometry.FISH_SPANS = {
    classic = { 1.04, 1.14, 0.96 },
    slender = { 1.10, 1.20, 1.02 },
    bulbous = { 0.94, 1.04, 0.86 },
}

function geometry.fishSpan(form, fin)
    local row = geometry.FISH_SPANS[form]
    if not row then return geometry.FISH_SPAN end
    local index = math.floor(tonumber(fin) or 1)
    if index < 1 or index > #row then return geometry.FISH_SPAN end
    return row[index]
end

-- Character art reads smaller than its measured size. A 9-character string at
-- the geometrically-correct length is mostly empty cell with thin strokes, so
-- next to a filled vector body of the same span it looks like a minnow. This
-- multiplier applies to the code view's fish only: the vector views are
-- unchanged, and the shared water line, sand line, fish anchor and sim
-- coordinates are all untouched. It is a rendering weight, not a position.
geometry.CODE_FISH_BOOST = 1.35

function geometry.glyphFontSize(w, h, scale, glyphChars, span)
    local reach = tonumber(span) or geometry.FISH_SPAN
    local target = geometry.fishLength(w, h, scale) * reach
        * geometry.CODE_FISH_BOOST
    local cells = math.max(1, tonumber(glyphChars) or 1)
    local size = target / (cells * geometry.GLYPH_ADVANCE)
    if size < 8 then size = 8 end
    if size > 56 then size = 56 end
    return size
end

return geometry
