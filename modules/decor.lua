-- modules/decor.lua - pure decor geometry.
--
-- Coordinates are relative to the piece's ground point (0, 0): x grows right,
-- y grows down, so every outline vertex has y <= 0. drawCastle() only adds
-- the world offset.

local decor = {}

function decor.castle(w, halfRatio)
    w = tonumber(w) or 0
    if w < 0 then w = 0 end
    local half = w * (tonumber(halfRatio) or 0.19)
    local s = half / 18
    local function point(x, y)
        return { x = x * s, y = y * s }
    end
    local points = {
        point(-18, 0), point(-18, -16), point(-12, -16), point(-12, -26),
        point(-5, -26), point(-5, -16), point(5, -16), point(5, -26),
        point(12, -26), point(12, -16), point(18, -16), point(18, 0),
    }
    return {
        s = s,
        half = half,
        width = 36 * s,
        height = 26 * s,
        points = points,
        door = { x = -4 * s, y = -9 * s, width = 8 * s, height = 9 * s,
            radius = 3 * s },
        pole = { x = 0, y1 = -26 * s, y2 = -38 * s,
            width = math.max(1, s * 1.2) },
        flag = {
            { x = 0, y = -38 * s },
            { x = 10 * s, y = -34 * s },
            { x = 0, y = -30 * s },
        },
    }
end

return decor
