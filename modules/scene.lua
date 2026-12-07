-- modules/scene.lua - the single mapping between sim coordinates and pixels.
--
-- Fish and food share toScreen(): x spans 0.05..0.95 of the width and y
-- spans the 0.10..0.90 water column, ending exactly on the sand line.
-- Bubbles use toSurface(): x is the full width and y is measured down to the
-- sand line. fromScreen() is the exact inverse of toScreen(), used to turn a
-- pointer click back into a food position.

local geometry = module.require("modules/geometry.lua")

local scene = {}

local function finite(value, fallback)
    value = tonumber(value)
    if value == nil or value ~= value or value == math.huge
        or value == -math.huge then
        return fallback
    end
    return value
end

function scene.toScreen(x, y, w, h, sandTop)
    x = finite(x, 0.5)
    y = finite(y, 0.5)
    w = finite(w, 0)
    h = finite(h, 0)
    sandTop = finite(sandTop, geometry.sandTop(h))
    local sx = w * (0.05 + 0.90 * x)
    local t = (y - 0.10) / 0.80
    local base = geometry.waterTop(h)
    local sy = base + (sandTop - base) * t
    return sx, sy
end

function scene.fromScreen(px, py, w, h, sandTop)
    w = finite(w, 0)
    h = finite(h, 0)
    sandTop = finite(sandTop, geometry.sandTop(h))
    local sx = finite(px, w * 0.5)
    local x = w > 0 and (sx / w - 0.05) / 0.90 or 0.5
    local base = geometry.waterTop(h)
    local denom = sandTop - base
    local t = denom ~= 0 and ((finite(py, h * 0.5) - base) / denom) or 0
    local y = 0.10 + t * 0.80
    return x, y
end

function scene.toSurface(x, y, w, sandTop)
    return finite(w, 0) * finite(x, 0.5), finite(sandTop, 0) * finite(y, 0.5)
end

-- Where a floor animal's body sits relative to the sand line, as a fraction of
-- the card height. A snail's foot hangs below the sand line (it is standing on
-- it, not buried in it), an urchin and a crab sit just above it. These are
-- shape offsets, not position: the horizontal position and the animal's own
-- y still come from the simulation. They used to be spelled inline in each of
-- three draw functions plus a fourth value in the code view, so the same snail
-- landed at a different height in each view.
scene.CRITTER_DROP = {
    snail = 0.052,
    urchin = -0.008,
    crab = -0.006,
}

-- One drawing envelope per animal, in multiples of its own size argument, as
-- the four distances from the draw anchor to the edge of the silhouette. Both
-- the draw code and the edge clamp read this table, so "how big is it drawn"
-- and "how far is it pushed back from the glass" cannot drift apart. A fish
-- already had this via the extents fish.update writes; the five critters had
-- nothing, which is why a fed animal could poke its spines through the card.
--
-- The values are measured off the draw code, not guessed. Several were too
-- small and the clamp believed them: `fitScale` shrinks an animal until its
-- *declared* box fits, so an under-declared edge stays outside the glass even
-- after the shrink. At 8x the snail and the seahorse drew past the top edge.
--
--   seahorse up   = crown 1.30 + sway 0.10 + core/2 0.31 = 1.71  (was 1.60)
--   snail    up   = capR 0.39 + neck 0.72 + shell 1.00   = 2.11  (was 1.95)
--   snail    right= head 1.15 + stalks 0.56 + face 0.26
--                   + sway 0.12 + eye 0.22             = 2.31  (was 2.15)
--
-- A second pass then found the same class of error in the *neon* branch, where
-- the body is stroked rather than filled: a stroke is centred on its path, so
-- it reaches half its own width past the geometry the classic fill stops at.
-- Those half-widths were never in the table, so a neon octopus drew 0.14 size
-- above the water line and a neon snail 0.08 above plus 0.09 below the card.
-- The numbers below now cover both branches, taking whichever reaches further:
--
--   octopus up   = arc centre 0.10 + radius 0.78 + stroke/2 0.11 = 0.99
--                  (classic filled circle stops at 0.83)
--   snail   up   = classic 2.06; neon adds shell stroke/2 0.13  = 2.19
--   snail   down = classic 0.42; neon cap arc adds core/2 0.15   = 0.57
--   snail   left = classic 1.44; neon adds core/2 0.15          = 1.59
--   crab    up   = dome radius 1.00 + stroke/2 0.12             = 1.12
--   seahorse left= crown 0.16 + snout 0.62 + stroke/2 0.14      = 0.93
--   urchin  all  = spine 2.10 + spineW/2 0.08 at the small-bodyR
--                  floor, where the 1.0 px minimum dominates   = 2.26
--
-- The neon halo is still excluded: it is a deliberately faint bloom (0.10
-- alpha) outside the body, not part of the silhouette the clamp has to hold.
scene.CRITTER_EXTENT = {
    seahorse = { left = 0.93, right = 0.95, up = 1.71, down = 1.50 },
    octopus = { left = 1.30, right = 1.30, up = 0.99, down = 1.75 },
    snail = { left = 1.59, right = 2.31, up = 2.19, down = 0.57 },
    urchin = { left = 2.26, right = 2.26, up = 2.26, down = 2.26 },
    crab = { left = 2.30, right = 2.30, up = 1.12, down = 1.45 },
}

-- The screen anchor for one animal: the shared sim->pixel mapping, plus the
-- kind's own drop onto the sand. Every view calls this, so a critter is in the
-- same place whichever view is up.
function scene.critterAnchor(kind, x, y, w, h, sandTop)
    local px, py = scene.toScreen(x, y, w, h, sandTop)
    local drop = scene.CRITTER_DROP[kind]
    if drop then
        py = finite(sandTop, geometry.sandTop(finite(h, 0))) + finite(h, 0) * drop
    end
    return px, py
end

-- Push a drawn animal back inside a box. Draw-only: the caller passes its draw
-- anchor and the four pixel distances from that anchor to the silhouette edge,
-- and the simulation position is untouched. Writing the clamp back into the
-- state was what made a grown fish flicker.
--
-- The box is given explicitly because the two callers disagree on it. A fish
-- is kept above the sand line (top 0, bottom sandTop) so it never swims into
-- the floor; a sand critter belongs on the sand, so its box bottom is the card
-- edge h, not sandTop. The envelope is asymmetric because a snail's eye stalks
-- reach further than its tail.
function scene.clampBox(px, py, left, right, up, down, w, top, bottom)
    px = finite(px, 0)
    py = finite(py, 0)
    left = math.max(0, finite(left, 0))
    right = math.max(0, finite(right, 0))
    up = math.max(0, finite(up, 0))
    down = math.max(0, finite(down, 0))
    w = finite(w, 0)
    top = finite(top, 0)
    bottom = finite(bottom, w)
    -- The too-big test carries an epsilon, and that matters. fitScale sizes the
    -- animal so its span equals the box, but the multiplier is a float, so the
    -- re-multiplied span lands a few thousandths over -- the snail at 8x came
    -- back 0.0064 px too tall. Without the epsilon that hair took the "too big,
    -- centre it" branch, and centring an *asymmetric* envelope (2.11 up, 0.45
    -- down) then put 163 px of shell above the water line while the box was
    -- exactly its height. A near-exact fit must fall through to the per-edge
    -- clamps, which align the long side flush.
    local eps = 1e-6 * math.max(1, w, bottom - top)
    if left + right > w + eps then
        px = w * 0.5
    elseif px - left < 0 then
        px = left
    elseif px + right > w then
        px = w - right
    end
    if up + down > (bottom - top) + eps then
        py = (top + bottom) * 0.5
    elseif py - up < top then
        py = top + up
    elseif py + down > bottom then
        py = bottom - down
    end
    return px, py
end

-- How much a drawn size must shrink so the silhouette fits its box. The four
-- distances are per unit of the size being scaled, so the answer is a plain
-- multiplier.
--
-- clampBox alone could not do this job: when an animal grew wider than the
-- card it re-centred the anchor and left the body at full size, so both flanks
-- hung outside the glass while the middle looked fine. The wall is supposed to
-- stop the growth, which means the drawn size has to be capped, not just the
-- position. Returns 1 when the animal already fits.
function scene.fitScale(left, right, up, down, w, top, bottom)
    left = math.max(0, finite(left, 0))
    right = math.max(0, finite(right, 0))
    up = math.max(0, finite(up, 0))
    down = math.max(0, finite(down, 0))
    local spanX = left + right
    local spanY = up + down
    local boxW = math.max(0, finite(w, 0))
    local boxH = math.max(0, finite(bottom, 0) - finite(top, 0))
    local k = 1
    if spanX > 0 and boxW > 0 and spanX > boxW then
        k = math.min(k, boxW / spanX)
    end
    if spanY > 0 and boxH > 0 and spanY > boxH then
        k = math.min(k, boxH / spanY)
    end
    return k
end

-- The size a fish is actually drawn at after the wall caps it. Both the draw
-- path and the food-cover test need this exact number: the cover test hides a
-- pellet under the fish body, and if it used the uncapped size a fish swollen
-- past the card hid a patch wider than the fish painted there. One function so
-- the vector and code views cannot disagree about it.
--
-- `size` is the raw scale.fishSize() output; the extents are the ones
-- fish.update measured. Returns `size` unchanged when the fish already fits.
function scene.fishDrawSize(size, extLeft, extRight, extUp, extDown, w, sandTop)
    local halfW = math.max(finite(extLeft, 0.58), finite(extRight, 0.58)) * size
    local halfH = math.max(finite(extUp, 0.34), finite(extDown, 0.34)) * size
    return size * scene.fitScale(halfW, halfW, halfH, halfH, w, 0, sandTop)
end

-- The box a critter is drawn inside, per kind: the water line at the top, and
-- at the bottom the sand line for a swimmer or the card edge for a floor
-- animal. One definition, because the vector clamp and the code view's glyph
-- block both have to agree -- the code view was fitting against the whole card,
-- so a fed seahorse painted rows below the sand while the vector views pushed
-- the same animal back up.
function scene.critterBox(kind, h, sandTop)
    local floor = scene.CRITTER_DROP[kind] ~= nil
    return geometry.waterTop(finite(h, 0)),
        floor and finite(h, 0) or finite(sandTop, 0)
end

-- One call per animal: anchor, envelope, box. The box top is the water line for
-- every animal -- a grown one gets pushed back down into the water column, not
-- up over the surface, which is what a top of 0 let it do. The box bottom is
-- the sand line for a swimming animal and the card edge for a floor animal,
-- because a snail's foot deliberately hangs below the sand it stands on.
--
-- The third return is the size to draw with. When the animal has grown wider or
-- taller than its box, that is `size` shrunk by the fit multiplier, and the
-- caller must assign it back -- drawing at the original size was the bug where
-- a fed animal's flanks hung outside the glass while its middle looked fine.
-- The position is clamped against the fitted size, so the two agree.
function scene.clampCritter(kind, x, y, size, w, h, sandTop)
    local ext = scene.CRITTER_EXTENT[kind]
    if not ext then return x, y, size end
    local waterTop, bottom = scene.critterBox(kind, h, sandTop)
    local fit = scene.fitScale(ext.left * size, ext.right * size,
        ext.up * size, ext.down * size, w, waterTop, bottom)
    local drawSize = size * fit
    local px, py = scene.clampBox(x, y,
        ext.left * drawSize, ext.right * drawSize,
        ext.up * drawSize, ext.down * drawSize,
        w, waterTop, bottom)
    return px, py, drawSize
end

-- A fish hides the pellets it has swum over: the draw pass skips any flake
-- inside COVER_RATIO of the fish centre, measured against the fish's own drawn
-- size, so an enlarged fish hides a larger patch than a fry does.
scene.COVER_RATIO = 0.42

function scene.coversFood(fx, fy, fishX, fishY, size)
    local dx = finite(fx, 0) - finite(fishX, 0)
    local dy = finite(fy, 0) - finite(fishY, 0)
    local radius = finite(size, 0) * scene.COVER_RATIO
    if radius <= 0 then return false end
    return dx * dx + dy * dy < radius * radius
end

-- Depth split for the kelp bed. A fish in the lower water column is drawn
-- behind the near blades; a fish up in the open water is drawn in front of the
-- whole bed. Two layers, no per-fish depth field.
scene.BED_DEPTH_Y = 0.60

function scene.fishBehindBed(y, layer)
    local deep = (finite(y, 0.5)) >= scene.BED_DEPTH_Y
    return (layer == "back") == deep
end

return scene
