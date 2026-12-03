-- modules/ascii.lua - character-art helpers for the code view.
--
-- Pure string math. The renderer in main.lua draws one string per row with a
-- bundled monospace font; fish are separate strings positioned in pixel space
-- so their tail wave can offset each character independently.

local ascii = {}

-- Species strings follow the ASCII-Aquarium reference: a mirrored jaw at the
-- head, a run of body characters, a fin tick, and the eye at the head end.
-- Stage widens the body run; form picks the body character and the tail shape.
local SPECIES = {
    { body = "(", close = ")", fin = "", tail = ">", extra = 0 },
    { body = "~", close = "~", fin = "'", tail = ">", extra = 0 },
    { body = "(", close = ")", fin = "*", tail = ">", extra = 2 },
}

function ascii.fishGlyph(stage, right, form)
    local pick = SPECIES[math.max(1, math.min(3, tonumber(form) or 1))]
    local run = math.max(2, math.min(6, (tonumber(stage) or 1) + 2))
        + pick.extra
    if right then
        return "><" .. string.rep(pick.body, run) .. pick.fin .. "o>"
    end
    return "<o" .. pick.fin .. string.rep(pick.close, run) .. "><"
end

function ascii.bubbleGlyph(radius)
    radius = tonumber(radius) or 0.006
    if radius > 0.008 then return "O" end
    if radius > 0.005 then return "o" end
    return "."
end

-- Multi-row character art for the two water-column animals. A seahorse and an
-- octopus have no single-character silhouette, so they are drawn as small
-- blocks of text positioned at the animal's live coordinates.
--
-- The seahorse is an S: crown, snout, chest, and a tail that curls forward.
-- `face` mirrors the rows so the animal points where it swims. Mirroring is
-- done by reversing each row and swapping the paired brackets, which keeps the
-- art readable in both directions without a second table.
local SEAHORSE_RIGHT = {
    " ^^  ",
    " (o- ",
    " )|  ",
    "  |  ",
    " (|  ",
    "  \\_ ",
    "  (o)",
}

local MIRROR = {
    ["("] = ")", [")"] = "(",
    ["/"] = "\\", ["\\"] = "/",
    ["<"] = ">", [">"] = "<",
    ["["] = "]", ["]"] = "[",
    ["{"] = "}", ["}"] = "{",
}

local function mirrorRow(row)
    local out = {}
    for index = #row, 1, -1 do
        local ch = row:sub(index, index)
        out[#out + 1] = MIRROR[ch] or ch
    end
    return table.concat(out)
end

function ascii.seahorseArt(face)
    if (face or 1) >= 0 then return SEAHORSE_RIGHT end
    local out = {}
    for index = 1, #SEAHORSE_RIGHT do
        out[index] = mirrorRow(SEAHORSE_RIGHT[index])
    end
    return out
end

-- The octopus: a dome, two eyes, and two rows of arms. Fixed orientation --
-- an octopus has no front to point at, so it is not mirrored.
local OCTOPUS_ART = {
    " /^^\\ ",
    "|(oo)|",
    " \\__/ ",
    " /\\/\\ ",
}

function ascii.octopusArt()
    return OCTOPUS_ART
end

-- Column for a normalised x in [0,1], 1-based and clamped.
function ascii.column(x, cols)
    cols = math.max(1, math.floor(cols or 1))
    local col = math.floor((tonumber(x) or 0) * cols) + 1
    if col < 1 then return 1 end
    if col > cols then return cols end
    return col
end

-- Impact burst for the code view. A fish that has just been shoved off the
-- glass throws a three-character scar along the edge it hit, plus an arrow
-- pointing back into the water. Pure: returns the cells to draw and lets the
-- renderer own the font and colours.
--
--   bump   remaining impact strength, 0..1; below the floor nothing is drawn
--   cx,cy  fish centre in pixels
--   w      tank width, sandTop the floor line
--   cw,ch  cell size
--
-- Each cell is { glyph, x, y, alpha, kind } where kind is "impact" for the
-- scar and "spark" for the arrow.
ascii.BUMP_FLOOR = 0.05

function ascii.burstCells(bump, cx, cy, w, sandTop, cw, ch)
    local cells = {}
    bump = tonumber(bump) or 0
    if bump <= ascii.BUMP_FLOOR then return cells end
    w = math.max(1, tonumber(w) or 1)
    sandTop = math.max(1, tonumber(sandTop) or 1)
    cw = math.max(1, tonumber(cw) or 1)
    ch = math.max(1, tonumber(ch) or 1)
    cx = tonumber(cx) or w * 0.5
    cy = tonumber(cy) or sandTop * 0.5

    local dLeft, dRight = cx, w - cx
    local dTop, dBottom = cy, sandTop - cy
    local nearest = math.min(dLeft, dRight, dTop, dBottom)
    local alpha = bump * 0.9

    -- Scar: "*#*" laid along the edge, centred on the fish.
    local scarX, scarY, horizontal
    local arrowGlyph, arrowX, arrowY
    if nearest == dLeft then
        scarX, scarY, horizontal = 0, cy, true
        arrowGlyph, arrowX, arrowY = ">", cw, cy
    elseif nearest == dRight then
        scarX, scarY, horizontal = w - cw, cy, true
        arrowGlyph, arrowX, arrowY = "<", w - cw * 2, cy
    elseif nearest == dTop then
        scarX, scarY, horizontal = cx, 0, false
        arrowGlyph, arrowX, arrowY = "v", cx, ch
    else
        scarX, scarY, horizontal = cx, sandTop - ch, false
        arrowGlyph, arrowX, arrowY = "^", cx, sandTop - ch * 2
    end

    for k = 1, 3 do
        local glyph = (k == 2) and "#" or "*"
        local x, y
        if horizontal then
            x, y = scarX, scarY - ch + (k - 1) * ch
        else
            x, y = scarX - cw + (k - 1) * cw, scarY
        end
        cells[#cells + 1] = { glyph = glyph, x = x, y = y, alpha = alpha,
            kind = "impact" }
    end
    cells[#cells + 1] = { glyph = arrowGlyph, x = arrowX, y = arrowY,
        alpha = alpha * 0.9, kind = "spark" }
    return cells
end

return ascii
