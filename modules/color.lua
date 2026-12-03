-- modules/color.lua - colour helpers shared by both views.
--
-- shade() is the original main.lua helper, moved here so the night pass can
-- dim every object with one call. dim() leaves daytime colours untouched and
-- multiplies the RGB channels by (1 - amount) at night.

local color = {}

function color.shade(value, factor)
    local r = math.floor(value / 65536) % 256
    local g = math.floor(value / 256) % 256
    local b = value % 256
    if factor >= 0 then
        r = r + (255 - r) * factor
        g = g + (255 - g) * factor
        b = b + (255 - b) * factor
    else
        r = r * (1 + factor)
        g = g * (1 + factor)
        b = b * (1 + factor)
    end
    return math.floor(r + 0.5) * 65536 + math.floor(g + 0.5) * 256
        + math.floor(b + 0.5)
end

function color.dim(value, night, amount)
    if not night then return value end
    return color.shade(value, -(amount or 0.45))
end

return color
