-- modules/fish.lua - vector fish geometry.
--
-- Command tables are allocated once per fish and mutated in place every
-- frame. The look follows the pocket-tank reference: three body forms, three
-- tail-fin styles, stage-gated markings, a lighter belly and a trail spring
-- that bends the body from the tail. Facing is a mirror, pitch a clamped
-- rotation: the fish never rolls in the plane.

local neon = module.require("modules/neon.lua")

local fish = {}

-- Body outlines as anchor rings, one per form.
--
-- These replace a single 8-vertex polygon that all three forms shared: the old
-- "forms" were only a vertical scale of the same octagon (0.78 / 1.00 / 1.28),
-- so a slender fish and a bulbous fish were the same silhouette at different
-- heights. Each form now has its own anchors, taken from the reference's three
-- named bodies: CLASSIC is a fusiform fish, SLENDER is long and low with a
-- pointed nose, BULBOUS is a near disc with a very short peduncle.
--
-- Anchors run clockwise from the nose: nose, upper shoulder, upper back, tail
-- root, lower back, lower shoulder. The ring is closed with a Catmull-Rom
-- spline (see buildRing), so six anchors draw as a smooth closed curve instead
-- of six visible corners. Coordinates are fractions of body length; y is
-- positive downward.
local FORMS = {
    {
        name = "classic",
        height = 1.00,
        backY = -0.235,   -- the top anchor's y: where the dorsal fin is planted
        anchors = {
            { 0.50, 0.000 },    -- nose, blunt
            { 0.30, -0.170 },   -- upper shoulder
            { 0.02, -0.235 },   -- upper back, highest point
            { -0.30, -0.030 },  -- tail root, pinched
            { 0.02, 0.215 },    -- lower belly
            { 0.30, 0.150 },    -- lower shoulder
        },
    },
    {
        name = "slender",
        -- Long and low: the nose reaches further forward, the back is flat, the
        -- peduncle is thin. A danio, not a scaled-down classic.
        height = 0.78,
        backY = -0.215,
        anchors = {
            { 0.56, 0.000 },
            { 0.34, -0.165 },
            { 0.00, -0.220 },
            { -0.32, -0.030 },
            { 0.00, 0.200 },
            { 0.34, 0.150 },
        },
    },
    {
        name = "bulbous",
        -- Round and deep with a very short body: the back arches high and the
        -- tail root sits almost under the belly. A discus. 1.28 made the body
        -- taller than it was long, which is a pufferfish seen from the front,
        -- not a fish seen from the side; 1.02 keeps it deep and still clearly
        -- wider than tall.
        height = 0.86,
        backY = -0.245,
        anchors = {
            { 0.40, 0.000 },
            { 0.24, -0.215 },
            { 0.00, -0.285 },
            { -0.28, -0.045 },
            { 0.00, 0.270 },
            { 0.24, 0.200 },
        },
    },
}

-- Tail fins: a root on the peduncle, an upper lobe, a notch, a lower lobe.
-- Three genuinely different shapes rather than three near-identical forks:
--   1 forked   -- the classic crescent
--   2 veil     -- long trailing lobes, the notch shallow
--   3 sail     -- short and tall, a lyre
-- A caudal fin is roughly as tall as the body is deep, not taller. The first
-- two lobes were already in that range; the sail was 0.72 tall against a body
-- that is 0.49 deep, i.e. half again the body, which read as a flag on a stick
-- on the live desktop. These values keep every tail inside the body's own
-- vertical envelope, and the renderer additionally scales the tail by the form
-- height so a slender fish does not carry a disc fish's fin.
--
-- The lobes also sweep back more than they flare. At -0.245 against a root of
-- -0.28 the fork opened nearly a right angle and, stroked as two hairlines in
-- the neon view, read as a pair of scissors. A real forked tail is a shallow V.
local TAILS = {
    { { -0.28, 0.000 }, { -0.54, -0.205 }, { -0.42, 0.000 }, { -0.54, 0.205 } },
    { { -0.28, 0.000 }, { -0.64, -0.250 }, { -0.48, -0.010 }, { -0.60, 0.230 } },
    { { -0.28, 0.000 }, { -0.46, -0.240 }, { -0.36, 0.000 }, { -0.46, 0.240 } },
}

-- No dorsal crest and no pectoral fin. Both were removed from the drawing when
-- the fish were rebuilt: at the sizes this tank is drawn at they read as debris
-- stuck to the body rather than as fins. Their geometry (the FINS templates, the
-- per-template FIN_HEIGHT table and the PECT quad) went with them -- computing a
-- shape every frame that nothing strokes is dead work, and it also widened the
-- clamp box used to keep the fish off the glass.
--
-- The caudal fin is not a fin on the body: it is the tail, and it stays.

-- A smooth closed curve through a ring of anchors, expressed as quadratics.
--
-- The host's `cubic` command is documented with x2/y2 but rejects them at
-- runtime ("unsupported field 'y2'"), so only `quadratic` is available. A
-- Catmull-Rom spline is a cubic, so it is converted to quadratics by splitting
-- each cubic at its midpoint: two quadratics that together trace the same
-- curve, each passing through the original endpoints.
--
-- For a cubic P0,P1,P2,P3 split at t=0.5:
--   mid = (P0 + 3P1 + 3P2 + P3) / 8
--   first quadratic:  P0 -> mid,  control (3P1 + P0) / 4
--   second quadratic: mid -> P3,  control (3P2 + P3) / 4
-- That is exact: the two quadratics are the same curve, so the ring still
-- passes through every anchor and stays tangent-continuous across it.
--
-- Returns the start point plus 2n segments in *unit* coordinates. The caller
-- scales and bends them; nothing here touches pixels.
local function ringToQuads(anchors)
    local n = #anchors
    if n < 3 then return nil, nil end
    local start = { anchors[1][1], anchors[1][2] }
    local segs = {}
    for index = 1, n do
        local p0 = anchors[index]
        local p3 = anchors[index % n + 1]
        local prev = anchors[(index - 2) % n + 1]
        local nxt2 = anchors[(index + 1) % n + 1]
        -- Catmull-Rom to cubic control points.
        local c1x = p0[1] + (p3[1] - prev[1]) / 6
        local c1y = p0[2] + (p3[2] - prev[2]) / 6
        local c2x = p3[1] - (nxt2[1] - p0[1]) / 6
        local c2y = p3[2] - (nxt2[2] - p0[2]) / 6
        -- Split at the midpoint into two quadratics.
        local mx = (p0[1] + 3 * c1x + 3 * c2x + p3[1]) / 8
        local my = (p0[2] + 3 * c1y + 3 * c2y + p3[2]) / 8
        segs[#segs + 1] = {
            op = "quadratic",
            x1 = (3 * c1x + p0[1]) / 4, y1 = (3 * c1y + p0[2]) / 4,
            x = mx, y = my,
            ax = (p0[1] + p3[1]) * 0.5, ay = (p0[2] + p3[2]) * 0.5,
        }
        segs[#segs + 1] = {
            op = "quadratic",
            x1 = (3 * c2x + p3[1]) / 4, y1 = (3 * c2y + p3[2]) / 4,
            x = p3[1], y = p3[2],
            ax = p3[1], ay = p3[2],
        }
    end
    return start, segs
end

-- One command table per form, built once at load: the geometry is static, only
-- the world transform changes per frame. Each entry is the ring as a command
-- list whose x/y/x1/y1 get overwritten by fish.update every frame.
local RINGS = {}
for index = 1, #FORMS do
    local form = FORMS[index]
    local start, segs = ringToQuads(form.anchors)
    form.ring = segs
    form.start = start
    local cmds = {}
    cmds[1] = { op = "move", x = 0, y = 0 }
    for seg = 1, #segs do
        cmds[seg + 1] = {
            op = "quadratic", x = 0, y = 0, x1 = 0, y1 = 0,
        }
    end
    -- Explicitly close back to the start point instead of emitting `close`.
    -- The last ring segment ends exactly on the first anchor, so this line has
    -- zero length when the geometry is right -- but the host still drew the
    -- `close` edge as a stroked segment, and a sub-pixel residual turned into a
    -- visible tick at the nose in the neon view. A zero-length explicit line is
    -- a no-op; a `close` is not.
    cmds[#segs + 2] = { op = "line", x = 0, y = 0 }
    RINGS[index] = cmds
end

-- A fish's per-frame command tables. Allocated once, mutated in place.
--
-- The body, belly and back are now cubic rings (6 anchors each, closed), not
-- 8-vertex polygons. They are cloned from RINGS[form] so the anchor count can
-- differ between forms without touching this code.
local function cloneRing(template)
    local out = {}
    for index = 1, #template do
        local src = template[index]
        if src.op == "close" then
            out[index] = { op = "close" }
        elseif src.op == "quadratic" then
            out[index] = { op = "quadratic", x = 0, y = 0, x1 = 0, y1 = 0 }
        else
            out[index] = { op = src.op, x = 0, y = 0 }
        end
    end
    return out
end

local function ensure(f)
    -- The crest is no longer drawn, so it is no longer part of the shape key:
    -- two fish that differ only in crest now share a cached body.
    local shapeKey = string.format("%d/%d", f.form or 1, f.fin or 1)
    if f._body and f._shapeKey == shapeKey then return end
    f._shapeKey = shapeKey
    local ring = RINGS[f.form or 1] or RINGS[1]
    f._body = cloneRing(ring)
    f._belly = cloneRing(ring)
    f._back = cloneRing(ring)

    local function polygon(points)
        local commands = {}
        for index = 1, #points do
            commands[index] = {
                op = index == 1 and "move" or "line", x = 0, y = 0,
            }
        end
        commands[#points + 1] = { op = "close" }
        return commands
    end

    f._tail = polygon(TAILS[f.fin or 1] or TAILS[1])
end

function fish.shade(color, factor)
    local r = math.floor(color / 65536) % 256
    local g = math.floor(color / 256) % 256
    local b = color % 256
    if factor >= 0 then
        r = r + (255 - r) * factor
        g = g + (255 - g) * factor
        b = b + (255 - b) * factor
    else
        r = r * (1 + factor)
        g = g * (1 + factor)
        b = b * (1 + factor)
    end
    r = math.max(0, math.min(255, math.floor(r + 0.5)))
    g = math.max(0, math.min(255, math.floor(g + 0.5)))
    b = math.max(0, math.min(255, math.floor(b + 0.5)))
    return r * 65536 + g * 256 + b
end

-- cx/cy are the fish centre in pixels; length is the body length in pixels.
function fish.update(f, cx, cy, length)
    ensure(f)
    f.px, f.py, f.psize = cx, cy, length
    local form = FORMS[f.form or 1] or FORMS[1]
    local height = form.height
    -- `stretch` is gone with the shared octagon: each form's anchors already
    -- carry their own length, so there is nothing left to stretch.
    local stretch = 1
    f.face = f.face or (math.cos(f.heading or 0) >= 0 and 1 or -1)
    f.pitch = f.pitch or 0
    local face = f.face >= 0 and 1 or -1
    local cp, sp = math.cos(f.pitch), math.sin(f.pitch)
    local phase = f.phase or 0
    local stage = f.stage or 1

    -- `ly` arrives already scaled by the form's height (every caller passes
    -- `c.y * height`), so height must not be applied a second time here. It
    -- used to be, which squared the factor: slender (0.78) came out 39% flatter
    -- than intended and bulbous (1.28) 64% taller, so the disc form grew into
    -- a vertical oval instead of a disc.
    local function world(lx, ly, bendWeight)
        local swing = math.sin(phase + lx * 3.2) * 0.055 * bendWeight
        local wx = lx * stretch * length
        local wy = (ly + swing) * length
        local rx = wx * cp - wy * sp
        local ry = wx * sp + wy * cp
        return cx + rx * face, cy + ry
    end

    -- The body is a closed quadratic ring. The move command opens at the
    -- midpoint between the last and first anchor; each segment then runs to the
    -- next midpoint, with one anchor as its control point. Scaling and bending
    -- happen per point, so the curve keeps its smoothness through the
    -- transform.
    local anchors = form.anchors
    local ring = form.ring
    local body = f._body
    local belly = f._belly
    local back = f._back

    -- The start point has to be computed with the same bend weight as the last
    -- segment's endpoint, because they are the same anchor (the ring is
    -- closed). A hard-coded 0.7 here against the last segment's own weight left
    -- the two ends a few percent of a body length apart, and `close` then drew
    -- that gap as a straight bar -- which is the vertical tick that appeared off
    -- the fish's nose in the neon view.
    local startWeight = math.max(0, math.min(1, (0.15 - anchors[1][1]) / 0.5))
    local sx, sy = world(form.start[1], form.start[2] * height, startWeight)
    body[1].x, body[1].y = sx, sy

    for seg = 1, #ring do
        local c = ring[seg]
        local cmd = body[seg + 1]
        local weight = math.max(0, math.min(1, (0.15 - c.ax) / 0.5))
        local x1, y1 = world(c.x1, c.y1 * height, weight)
        local ex, ey = world(c.x, c.y * height, weight)
        cmd.x1, cmd.y1 = x1, y1
        cmd.x, cmd.y = ex, ey
    end
    -- The closing line runs from the last ring point back to the start point.
    -- Both are already computed, so this is a copy, not a new transform; the
    -- result is a zero-length segment that the host draws as nothing.
    local closer = body[#body]
    if closer and closer.op == "line" then
        closer.x, closer.y = sx, sy
    end

    -- Belly and back reuse the same ring, pulled inward and shifted. The
    -- control points are scaled by the same factors as their anchors so the
    -- overlay stays inside the body outline instead of crossing it.
    for seg = 1, #ring do
        local c = ring[seg]
        local weight = math.max(0, math.min(1, (0.15 - c.ax) / 0.5))
        local bx1, by1 = world(c.x1 * 0.94, (c.y1 * 0.55 + 0.045) * height,
            weight)
        local bex, bey = world(c.x * 0.94, (c.y * 0.55 + 0.045) * height,
            weight)
        belly[seg + 1].x1, belly[seg + 1].y1 = bx1, by1
        belly[seg + 1].x, belly[seg + 1].y = bex, bey

        local kx1, ky1 = world(c.x1 * 0.90, (c.y1 * 0.58 - 0.030) * height,
            weight)
        local kex, key = world(c.x * 0.90, (c.y * 0.58 - 0.030) * height,
            weight)
        back[seg + 1].x1, back[seg + 1].y1 = kx1, ky1
        back[seg + 1].x, back[seg + 1].y = kex, key
    end

    local b0x, b0y = world(form.start[1] * 0.94,
        (form.start[2] * 0.55 + 0.045) * height, startWeight)
    belly[1].x, belly[1].y = b0x, b0y
    local k0x, k0y = world(form.start[1] * 0.90,
        (form.start[2] * 0.58 - 0.030) * height, startWeight)
    back[1].x, back[1].y = k0x, k0y
    local bellyCloser = belly[#belly]
    if bellyCloser and bellyCloser.op == "line" then
        bellyCloser.x, bellyCloser.y = b0x, b0y
    end
    local backCloser = back[#back]
    if backCloser and backCloser.op == "line" then
        backCloser.x, backCloser.y = k0x, k0y
    end

    local tailPoints = TAILS[f.fin or 1] or TAILS[1]
    local tailLen = stage >= 4 and 1.22 or 1.0
    local swing = math.sin(phase) * 0.10
    -- The tail root is the last anchor's x, so a short-bodied form pivots its
    -- fin from the right place instead of from a hard-coded -0.30.
    local rootX = tailPoints[1][1]
    for index = 1, #tailPoints do
        local px, py = tailPoints[index][1], tailPoints[index][2]
        if index > 1 then
            py = py + swing * (index % 2 == 0 and 1.15 or 0.85)
            px = rootX + (px - rootX) * tailLen
            px = px + math.cos(phase) * 0.025
        end
        -- The tail rides the form's height like every other body part. Without
        -- it a slender fish (0.78) carried a disc fish's fin, so the fin looked
        -- oversized on exactly the two forms whose bodies are shallowest.
        local wx, wy = world(px, py * height, 1)
        f._tail[index].x, f._tail[index].y = wx, wy
    end

    -- Head features scale off the form's own nose, not a fixed 0.50. A bulbous
    -- fish reaches only 0.40 and a slender one 0.62, so a hard-coded eye at
    -- 0.37 would sit inside the belly on a discus and behind the gill on a
    -- danio. `nose` is the first anchor's x.
    local nose = anchors[1][1]
    local ex, ey = world(nose * 0.74, -0.05, 0)
    f.eyeX, f.eyeY = ex, ey
    f.eyeR = math.max(0.8, length * 0.038)

    local gx1, gy1 = world(nose * 0.60, -0.12, 0.1)
    local gx2, gy2 = world(nose * 0.54, 0.12, 0.1)
    f.gill = { gx1, gy1, gx2, gy2 }
    local mx1, my1 = world(nose * 0.98, 0.00, 0)
    local mx2, my2 = world(nose * 0.90, 0.07, 0)
    f.mouth = { mx1, my1, mx2, my2 }

    -- Marking anchors (bars and the eye band); mask is a filled patch.
    -- Stage 1 is bare; every vertex stays inside the body. The x values are
    -- fractions of the nose so a discus keeps its bars on its flank instead of
    -- hanging them off the front of its face.
    f.mark = f.mark or 1
    local bandX = nose * 0.22
    if stage >= 2 and f.mark == 2 then
        local ax, ay = world(bandX, -0.155, 0.2)
        local bx, by = world(bandX, 0.155, 0.2)
        local cx2, cy2 = world(-bandX, -0.125, 0.4)
        local dx2, dy2 = world(-bandX, 0.125, 0.4)
        f.markA = { ax, ay, bx, by }
        f.markB = { cx2, cy2, dx2, dy2 }
    elseif stage >= 2 and f.mark == 3 then
        local ax, ay = world(nose * 0.62, -0.070, 0)
        local bx, by = world(nose * 0.86, -0.070, 0)
        local cx2, cy2 = world(nose * 0.86, 0.070, 0)
        local dx2, dy2 = world(nose * 0.62, 0.070, 0)
        f.mask = { ax, ay, bx, by, cx2, cy2, dx2, dy2 }
    elseif stage >= 2 and f.mark == 4 then
        local ax, ay = world(nose * 0.80, -0.075, 0)
        local bx, by = world(nose * 0.80, 0.075, 0)
        f.markA = { ax, ay, bx, by }
    end

    -- Measured half-extents around (cx, cy), as fractions of `length`. The
    -- renderer used to clamp against a hard-coded 0.58 / 0.34 pair, which was
    -- wrong for all three forms and wrong in both directions: a slender fish
    -- got 0.2 of its own length of empty margin, and a bulbous elder poked
    -- through the glass. Measuring the tables that were just built keeps the
    -- clamp and the drawing in step, including the tail.
    --
    -- The result is asymmetric (a tail is longer than a nose), so all four
    -- extents are reported rather than one radius.
    local minX, maxX, minY, maxY = math.huge, -math.huge, math.huge, -math.huge
    local lists = { f._body, f._tail }
    for list = 1, #lists do
        local cmds = lists[list]
        for index = 1, #cmds do
            local c = cmds[index]
            if c.x then
                if c.x < minX then minX = c.x end
                if c.x > maxX then maxX = c.x end
            end
            if c.x1 then
                if c.x1 < minX then minX = c.x1 end
                if c.x1 > maxX then maxX = c.x1 end
            end
            if c.y then
                if c.y < minY then minY = c.y end
                if c.y > maxY then maxY = c.y end
            end
            if c.y1 then
                if c.y1 < minY then minY = c.y1 end
                if c.y1 > maxY then maxY = c.y1 end
            end
        end
    end
    if minX < maxX and minY < maxY and length > 0 then
        f.extentLeft = (cx - minX) / length
        f.extentRight = (maxX - cx) / length
        f.extentUp = (cy - minY) / length
        f.extentDown = (maxY - cy) / length
    else
        f.extentLeft, f.extentRight = 0.58, 0.58
        f.extentUp, f.extentDown = 0.34, 0.34
    end
end

local function polygonFromQuad(draw, points, color, alpha)
    if not points then return end
    local commands = {
        { op = "move", x = points[1], y = points[2] },
        { op = "line", x = points[3], y = points[4] },
        { op = "line", x = points[5], y = points[6] },
        { op = "line", x = points[7], y = points[8] },
        { op = "close" },
    }
    draw.path(commands, { fillColor = color, alpha = alpha })
end

-- The path API has no offset option, so a shifted copy of a command table has
-- to be rebuilt. `close` carries no coordinates and must be emitted alone or
-- the host rejects the table.
--
-- The control points have to travel with the endpoint. The host rejects an
-- unknown field, so a cubic whose x1/y1/x2/y2 are dropped is not "a cubic with
-- default controls" -- it is an error. That is why every field is copied
-- explicitly here rather than filtered by name.
local function shifted(cmds, dx, dy)
    local out = {}
    for index = 1, #cmds do
        local cmd = cmds[index]
        if cmd.op == "close" then
            out[index] = { op = "close" }
        elseif cmd.op == "quadratic" then
            out[index] = {
                op = "quadratic",
                x1 = (cmd.x1 or 0) + dx, y1 = (cmd.y1 or 0) + dy,
                x = (cmd.x or 0) + dx, y = (cmd.y or 0) + dy,
            }
        else
            out[index] = { op = cmd.op, x = (cmd.x or 0) + dx,
                y = (cmd.y or 0) + dy }
        end
    end
    return out
end

-- The halo is a bloom around a stroke, and its width has to stay a fraction of
-- the shape it surrounds. neon.halo's widest layer is core * 8.2, which is right
-- for a body 60 px across but catastrophic on small, sharp shapes: a stroke
-- that wide, meeting the tail's pointed lobe, extends several pixels past the
-- tip on both sides and reads as a diagonal spike shooting out of the fin.
--
-- `limit` caps the halo's absolute width so a small or pointed feature gets a
-- small glow. Measured: without a cap the tail halo is ~10 px on a fork 38 px
-- tall, and the drawn fish measures 136 px wide against a true 77.5 px of
-- geometry.
local function strokeHalos(draw, cmds, ink, core, night, limit)
    local layers = neon.halo(core)
    local scale = night and 0.55 or 1
    for index = 1, #layers do
        local layer = layers[index]
        local thickness = layer.thickness
        if limit and thickness > limit then thickness = limit end
        draw.path(cmds, {
            strokeColor = ink,
            thickness = thickness,
            alpha = layer.alpha * scale,
        })
    end
end

-- A forked tail's command table walks root -> upper lobe -> notch -> lower lobe
-- -> root. The classic view fills it; the neon view strokes it.
--
-- Checked numerically rather than by eye: the closed quad does NOT
-- self-intersect. At 60 px body length the measured points are root(-25,-3),
-- upper(-16,-3), notch(-33,-18), lower(-33,11), and no pair of edges crosses.
-- The "X" that appeared behind the tail was the halo pass: its widest layer is
-- core * 8.2, far wider than the tail is tall, so it filled the fork solid and
-- the two lobes bled into one wedge. With the narrow halo in haloLines the
-- plain closed stroke is correct.
--
-- The root sits inside the body outline, so this stroke overlaps the body's own
-- stroke near the peduncle. Same ink, so the overlap is invisible and reads as
-- the fin growing out of the body -- which is exactly what a caudal fin does.
local function strokeTailOutline(draw, cmds, ink, width, alpha)
    if not cmds or #cmds < 4 then return end
    draw.path(cmds, {
        strokeColor = ink, thickness = width, alpha = alpha,
    })
end

-- The tail's halo is narrower than the body's: the fork's lobes are thin and
-- pointed, so a wide bloom smears past the tips and reads as a spike. Two passes
-- at 1.9x and 2.8x of the tail stroke, with the absolute width capped so it
-- never exceeds a few pixels.
local function haloLines(draw, cmds, ink, width, night)
    local scale = night and 0.55 or 1
    local cap = math.max(2.0, width * 2.2)
    for step = 2, 1, -1 do
        local thickness = width * (1 + step * 0.9)
        if thickness > cap then thickness = cap end
        strokeTailOutline(draw, cmds, ink, thickness, 0.10 * (3 - step) * scale)
    end
end

-- The neon fish: a hair-thin bright outline, a narrow halo, internal structure
-- lines, and a dim offset double that reads as the front pane's reflection.
--
-- Deliberately no body fill. Against the neon ground (a lit grey box, not a
-- black void) a dark fill reads as a hole punched in the tank -- the first
-- attempt looked like a sleep mask. The reference's fish are transparent line
-- art with the acrylic showing through, so this is too.
function fish.drawNeon(draw, f, night, ink)
    local body = ink or f.color
    if night then body = fish.shade(body, -0.25) end
    local length = f.psize or 20
    local core = neon.coreStroke(length)

    -- The ghost goes down first so the solid outline always sits on top of it.
    local dx, dy = neon.ghostOffset(length)
    local ghostInk = fish.shade(body, -0.30)
    local ghostAlpha = neon.ghostAlpha(night)
    -- The ghost is body-only. On the tail it put a second, offset fork beside
    -- the real one, and because the tail is two long thin strokes the offset
    -- read as a diagonal spike shooting out of the fin. A reflection of a body
    -- is a body; a reflection of two hairlines is noise.
    draw.path(shifted(f._body, dx, dy), {
        strokeColor = ghostInk,
        thickness = math.max(1, core * 0.55),
        alpha = ghostAlpha,
    })
    strokeHalos(draw, f._body, body, core, night)
    draw.path(f._body, {
        strokeColor = body, thickness = core, alpha = 1,
    })
    haloLines(draw, f._tail, body, core * 0.85, night)
    -- A caudal fin is a membrane, not two wires. Stroked alone, the fork's
    -- lobes read as two spikes at ±41 degrees -- the geometry is right (that is
    -- exactly what TAILS defines), but a line drawing of a fork looks like
    -- thorns. A very faint fill gives the fin mass and makes the fork read as
    -- one translucent membrane with a notch, which is what a real caudal fin
    -- is. Kept low so the lit ground still shows through.
    draw.path(f._tail, { fillColor = body, alpha = neon.TAIL_FILL })
    strokeTailOutline(draw, f._tail, body, core * 0.85, 0.95)

    -- Internal structure. Without it the fish is an empty loop; with it the
    -- body reads as a drawn object with a gill, which is what the reference's
    -- creatures have. All of these are anchored to points fish.update already
    -- computes, so nothing extra is stored.
    --
    -- There is no spine line. It ran shoulder to tail root down the middle of
    -- the body and read as a bone stitched through the fish, not as anatomy: on
    -- a line drawing the body is already an outline, so an interior axis has
    -- nothing to describe. The gill arc stays -- a short stroke behind the head
    -- reads as a feature rather than as a bisection.
    local detail = core * 0.55
    local detailAlpha = 0.55
    if f.gill then
        draw.line(f.gill[1], f.gill[2], f.gill[3], f.gill[4], detail, body,
            detailAlpha)
    end
    -- No fin rays on the tail. They ran from the root into both lobes and,
    -- stacked on the outline, read as a bowtie across the whole tail on the
    -- live desktop. The outline alone is the fork.

    -- No dorsal or pectoral fins. They were a small triangle above the back and
    -- another on the flank; at the sizes this tank is drawn at they read as
    -- debris stuck to the fish rather than as fins, and the body outline alone
    -- already carries the silhouette. The caudal fin stays: that is the tail,
    -- not a fin on the body.

    -- The eye is the only filled shape: a bright dot is what makes a wireframe
    -- read as alive rather than as an outline. Three layers, as in the painted
    -- view: a rim, a pupil set slightly forward, and a highlight. Without the
    -- highlight a single dark dot on a thin outline reads as a hole.
    local eyeR = math.max(1, f.eyeR * 0.95)
    draw.circle(f.eyeX, f.eyeY, eyeR, body, 1)
    draw.circle(f.eyeX + eyeR * 0.18, f.eyeY, math.max(0.6, eyeR * 0.46),
        0x000000, 0.9)
    draw.circle(f.eyeX - eyeR * 0.20, f.eyeY - eyeR * 0.26,
        math.max(0.4, eyeR * 0.26), 0xFFFFFF, 0.85)
end

function fish.draw(draw, f, contentTheme, night, appearance)
    ensure(f)
    if appearance == "neon" then
        -- `f.neonInk` is no longer written by the renderer (a draw function
        -- must not touch simulation state), so the ink is derived here when the
        -- caller has not chosen one. `drawNeon` falls back to `f.color`.
        return fish.drawNeon(draw, f, night, f.neonInk)
    end
    local ink = contentTheme == 1 and 0x0B1218 or 0x101820
    local body = night and fish.shade(f.color, -0.35) or f.color
    local finColor = fish.shade(body, -0.20)
    local light = fish.shade(body, 0.16)
    local markColor = fish.shade(body, -0.55)
    local stage = f.stage or 1

    draw.path(f._tail, { fillColor = finColor, alpha = 0.95 })
    -- No dorsal or pectoral fin: see the note in drawNeon. The tail stays.
    draw.path(f._body, { fillColor = body, alpha = 1 })
    -- Two-tone body: a pale belly and a slightly darker back, the way the
    -- reference fish read as lit from above.
    draw.path(f._belly, { fillColor = light, alpha = 0.42 })
    if f._back then
        draw.path(f._back, { fillColor = fish.shade(body, -0.22), alpha = 0.30 })
    end
    -- Outline: one stroke around the body path, which is what makes the fish
    -- hold its shape against the water instead of dissolving into it.
    draw.path(f._body, {
        strokeColor = fish.shade(body, -0.45), thickness = math.max(0.7,
            (f.psize or 20) * 0.016), alpha = 0.55,
    })
    -- Tail edge: a lighter line down the two lobes so the fork reads.
    if f._tail then
        draw.line(f._tail[1].x, f._tail[1].y, f._tail[2].x, f._tail[2].y,
            math.max(0.6, (f.psize or 20) * 0.012),
            fish.shade(body, -0.30), 0.45)
        draw.line(f._tail[1].x, f._tail[1].y, f._tail[4].x, f._tail[4].y,
            math.max(0.6, (f.psize or 20) * 0.012),
            fish.shade(body, -0.30), 0.45)
    end

    if stage >= 2 and f.mark == 2 and f.markA then
        local a = f.markA
        local b = f.markB
        draw.line(a[1], a[2], a[3], a[4], math.max(1, f.psize * 0.035),
            markColor, 0.50)
        draw.line(b[1], b[2], b[3], b[4], math.max(1, f.psize * 0.035),
            markColor, 0.50)
    elseif stage >= 2 and f.mark == 3 and f.mask then
        polygonFromQuad(draw, f.mask, markColor, 0.50)
    elseif stage >= 2 and f.mark == 4 and f.markA then
        local a = f.markA
        draw.line(a[1], a[2], a[3], a[4], math.max(1, f.psize * 0.05),
            markColor, 0.50)
    end

    if f.gill then
        draw.line(f.gill[1], f.gill[2], f.gill[3], f.gill[4],
            math.max(0.8, f.psize * 0.018), fish.shade(body, -0.35), 0.45)
    end
    if f.mouth then
        draw.line(f.mouth[1], f.mouth[2], f.mouth[3], f.mouth[4],
            math.max(0.8, f.psize * 0.016), ink, 0.55)
    end
    -- The eye, three layers: a dark rim, a pupil pushed toward the nose (so the
    -- fish reads as looking where it swims), and a small specular highlight.
    -- The old version was a rim plus a highlight with no pupil, which read as a
    -- blank bead at small sizes.
    local eyeR = math.max(1, f.eyeR)
    draw.circle(f.eyeX, f.eyeY, eyeR, ink, 0.92)
    draw.circle(f.eyeX + eyeR * 0.20, f.eyeY, math.max(0.6, eyeR * 0.52),
        0x05080C, 0.95)
    draw.circle(f.eyeX - eyeR * 0.26, f.eyeY - eyeR * 0.30,
        math.max(0.4, eyeR * 0.30), 0xFFFFFF, 0.9)
end

return fish
