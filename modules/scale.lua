-- modules/scale.lua - one place that answers "how big is this fish drawn".
--
-- Feeding growth stacks without a ceiling, excitement adds a short pulse, and
-- the two views weight the pulse differently. Both renderers ask this module so
-- the number can never drift between them.

local scale = {}

-- How much of the excitement pulse each view shows. The code view needs a
-- bigger kick because a glyph string is a coarser shape than a vector body.
-- The vector value is what a bite reads as on the desktop: 0.20 was barely
-- visible next to the swell itself, so the pulse is now 0.35 and the two
-- compound instead of one hiding the other.
scale.EXCITE_VECTOR = 0.35
scale.EXCITE_ASCII = 0.75

function scale.fishSize(base, grow, excite, ascii)
    base = tonumber(base) or 0
    grow = math.max(0, tonumber(grow) or 0)
    excite = math.max(0, math.min(1, tonumber(excite) or 0))
    local k = ascii and scale.EXCITE_ASCII or scale.EXCITE_VECTOR
    return base * (1 + grow + k * excite)
end

return scale
