-- modules/neon.lua - the neon art direction, as numbers.
--
-- The reference is a Pepper's-ghost cube: a real LED panel shining through an
-- acrylic block. Two measurements, and the second one changed the design:
--
--   whole photograph   median 27, p90 111, 55% near black
--   tank interior only median 60, p90 135, 12% near black, 6.5% above 150
--
-- The first number says "bright lines on black". The second says the opposite:
-- inside the cube the field is a *lit grey box* (100-130 luminance in the upper
-- half, dropping to 32 below the mid line), because the acrylic catches room
-- light and the LED strip. Cropping out the dark background outside the cube is
-- what exposed it. A neon drawing on a black rectangle looks like a wireframe
-- on a void; the photograph looks like an object because it has that grey body.
--
-- The draw API has no additive blending, so the bloom is faked with concentric
-- strokes at low alpha rather than real light accumulation. That is why the
-- peak (p90) lands below the photograph while the shape language matches.
-- Everything here is pure so the renderer and the tests agree on one set.

local neon = {}

-- There is no neon ground any more. The neon view used to paint its own lit
-- grey box (three measured stops, a specular band, a glass tint) over the
-- background setting, which meant "background" did nothing in neon and a
-- background change had to be made twice. All three views now share one
-- background layer: a theme colour at a chosen opacity. The ink table below is
-- what is left of the art direction -- the colours the lines are drawn in.

-- Six saturated inks. A neon tank reads as neon because every colour is at the
-- top of its range against black, not because any one of them is bright.
neon.FISH = {
    0x39FF14, 0x00FFFF, 0xFF2FD6, 0xFFB000, 0x7CFF4F, 0x00E5FF,
}

neon.FLOOR = 0xFF9A2E
neon.KELP = { 0x39FF14, 0x2FE07A, 0x00E5A0, 0x7CFF4F }
-- Creature inks: the photograph's snail and crab are as saturated as its fish,
-- so a beige snail and a maroon crab read as leftovers from the painted view.
neon.SNAIL = 0xFFC24A
neon.CRAB = 0xFF6B5A
neon.URCHIN = 0xB47CFF
neon.CORAL = 0xFF7A9A
neon.ROCK = 0x8A8A94
neon.CASTLE = 0x9AA6B8
neon.SEAHORSE = 0xFFC24A
neon.OCTOPUS = 0xFF5C8A

neon.CORE_RATIO = 0.050
neon.CORE_MIN = 1.8
-- Two halo layers, not four. Each layer is drawn on top of the previous, so the
-- alphas sum: at four layers of 0.045 the total was 0.45, and on a pointed
-- shape -- the nose, the mouth, the fork tips -- every layer piles into the
-- same few pixels and the point reads as a glowing blob rather than as a line.
-- Two layers of 0.055 sum to 0.165, which is a visible bloom without a hotspot.
neon.HALO_STEPS = 2
-- How far each halo layer reaches, as a multiple of the core stroke. 1.8 put the
-- outermost layer at core * 8.2 -- on an 80 px fish that is a 36 px stroke,
-- which spills ~18 px past a pointed shape and read as a spike on the fork.
-- 0.42 puts the widest layer at core * 1.84 (about 8 px), which is bloom that
-- stays inside the silhouette.
neon.HALO_SPREAD = 0.42
neon.HALO_ALPHA = 0.055
-- The photograph's blades are hairlines: 2-4 px on a 232 px tall tank, i.e.
-- about 1.3%. The old 1.25% plus a 2.1x halo came out as thick neon noodles.
neon.BLADE_RATIO = 0.0080
neon.BLADE_MIN = 1.4
neon.BLADE_HALO_ALPHA = 0.05
neon.BLADE_HALO_SPREAD = 0.75

-- How solid the caudal fin reads. A forked tail stroked as pure line art looks
-- like two thorns at +-41 degrees -- the geometry is right, the reading is not.
-- This fill gives the fin mass so the notch reads as one membrane. Kept well
-- under 0.5 so the lit ground still shows through it.
neon.TAIL_FILL = 0.30
-- The second image: light arriving off the front pane, offset down-left and
-- dimmed. Kept small on purpose -- at -0.075/+0.060 the double cleared the tail
-- by several pixels and read as a *second fish tail*, which is what put the
-- apparent X behind every fish. A reflection is a fraction of the object's own
-- size, not a visibly displaced copy.
neon.GHOST_DX = -0.035
neon.GHOST_DY = 0.028
neon.GHOST_ALPHA = 0.22
neon.GHOST_ALPHA_NIGHT = 0.14

-- The photograph's tank holds four or five thin blades at the two edges and a
-- wide open middle; the classic bed's 27 blades read as a forest and crowd the
-- fish out. Keeping one blade in three opens the water back up.
neon.BLADE_KEEP = 3

-- Stroke width of the bright core, in pixels, for a fish of the given length.
function neon.coreStroke(length)
    local size = tonumber(length) or 0
    local core = size * neon.CORE_RATIO
    if core < neon.CORE_MIN then core = neon.CORE_MIN end
    return core
end

-- The halo is a fixed number of concentric strokes. Each one is wider than the
-- last and fainter, so the sum reads as a soft falloff. Returned in the order
-- they must be drawn: widest and faintest first.
function neon.halo(core)
    local width = tonumber(core) or neon.CORE_MIN
    -- A zero or negative core would multiply down to a zero-thickness stroke,
    -- which the host aborts on. `coreStroke` already floors it, but this
    -- function is public and must not depend on its caller having done so.
    if width ~= width or width < neon.CORE_MIN then width = neon.CORE_MIN end
    local layers = {}
    for step = neon.HALO_STEPS, 1, -1 do
        layers[#layers + 1] = {
            thickness = width * (1 + step * neon.HALO_SPREAD),
            alpha = neon.HALO_ALPHA * (neon.HALO_STEPS + 1 - step),
        }
    end
    return layers
end

-- The second image: light arriving off the front pane, offset down-left and
-- dimmed. Scaled off the fish length so it holds at every card size.
function neon.ghostOffset(length)
    local size = tonumber(length) or 0
    return size * neon.GHOST_DX, size * neon.GHOST_DY
end

function neon.ghostAlpha(night)
    if night then return neon.GHOST_ALPHA_NIGHT end
    return neon.GHOST_ALPHA
end

-- A kelp blade's stroke width. Far blades are thinner than near ones, which is
-- the only depth cue a flat neon line gets.
function neon.bladeWidth(h, depth)
    local height = tonumber(h) or 0
    local level = tonumber(depth) or 0
    local width = height * (neon.BLADE_RATIO - level * 0.0022)
    if width < neon.BLADE_MIN then width = neon.BLADE_MIN end
    return width
end

-- Which ink a fish gets. Deterministic off the fish's own colour index so the
-- palette swap never shuffles a fish's identity between frames.
function neon.fishInk(index)
    local slot = (tonumber(index) or 1) % #neon.FISH + 1
    return neon.FISH[slot]
end

-- A blade survives only if its index lands on the keep pattern. Deterministic,
-- so the bed never flickers between frames or between the two depth passes.
function neon.keepBlade(index)
    local i = tonumber(index) or 1
    return i % neon.BLADE_KEEP == 1
end

return neon
