local scene = module.require("modules/scene.lua")
local geometry = module.require("modules/geometry.lua")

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
    ["maps fish and food through the shared screen formula"] = function()
        local x, y = scene.toScreen(0.5, 0.10, 400, 250, 215)
        near(x, 200, 0.2, "x at 0.5")
        near(y, 43.5, 0.2, "y at 0.10")
        local _, y80 = scene.toScreen(0.5, 0.80, 400, 250, 215)
        near(y80, 193.6, 0.2, "y at 0.80")
        local _, y84 = scene.toScreen(0.5, 0.84, 400, 250, 215)
        near(y84, 202.1, 0.2, "y at 0.84")
        local _, y90 = scene.toScreen(0.5, 0.90, 400, 250, 215)
        near(y90, 215, 0.2, "y at 0.90 lands on the sand")
    end,

    ["maps bubbles against the sand line"] = function()
        local x, y = scene.toSurface(0.5, 0.04, 400, 215)
        near(x, 200, 0.2, "bubble x")
        near(y, 8.6, 0.2, "bubble y")
        local _, bottom = scene.toSurface(0.5, 1.0, 400, 215)
        near(bottom, 215, 0.2, "bubble bottom")
    end,

    ["inverts the screen mapping for pointer clicks"] = function()
        local x, y = scene.toScreen(0.30, 0.42, 400, 250, 215)
        local rx, ry = scene.fromScreen(x, y, 400, 250, 215)
        near(rx, 0.30, 1e-9, "round-trip x")
        near(ry, 0.42, 1e-9, "round-trip y")
    end,

    ["fish and food share one centre at the same sim point"] = function()
        -- A real parity check: one simulation point, mapped through the same
        -- function the fish renderer and the food renderer both call. The two
        -- calls must agree to the last bit, and the sand line must be reached
        -- exactly at y = 0.90 -- that is the contract the three views rely on.
        local cases = {
            { 0.10, 0.10 }, { 0.50, 0.40 }, { 0.90, 0.80 }, { 0.50, 0.90 },
        }
        for _, point in ipairs(cases) do
            local fishX, fishY = scene.toScreen(point[1], point[2],
                400, 250, 215)
            local foodX, foodY = scene.toScreen(point[1], point[2],
                400, 250, 215)
            near(fishX, foodX, 0, "x agrees at " .. point[1])
            near(fishY, foodY, 0, "y agrees at " .. point[2])
        end
        local _, atSand = scene.toScreen(0.5, 0.90, 400, 250, 215)
        near(atSand, 215, 1e-9, "y = 0.90 lands exactly on the sand line")
        local _, atSurface = scene.toScreen(0.5, 0.10, 400, 250, 215)
        near(atSurface, 250 * 0.174, 1e-9, "y = 0.10 lands on the water line")
    end,

    ["the corner round-trips stay exact"] = function()
        -- The pointer feed path depends on this: a click at the edge of the
        -- water maps back to the edge of the sim range, not somewhere inside.
        local cases = {
            { 0.0, 0.10 }, { 1.0, 0.10 }, { 0.0, 0.90 }, { 1.0, 0.90 },
        }
        for _, point in ipairs(cases) do
            local sx, sy = scene.toScreen(point[1], point[2], 400, 250, 215)
            local rx, ry = scene.fromScreen(sx, sy, 400, 250, 215)
            near(rx, point[1], 1e-9, "corner x " .. point[1])
            near(ry, point[2], 1e-9, "corner y " .. point[2])
        end
    end,

    ["a floor animal's anchor sits on the sand, not on the sim point"] = function()
        -- The drop is a shape offset: a snail's foot hangs below the sand line
        -- it stands on, an urchin and a crab sit just above it. All three read
        -- the same table, so the three views cannot disagree about the height.
        for kind, drop in pairs(scene.CRITTER_DROP) do
            local _, y = scene.critterAnchor(kind, 0.5, 0.5, 400, 250, 215)
            near(y, 215 + 250 * drop, 1e-9,
                kind .. " lands at sandTop + h * drop")
        end
        -- A water animal has no drop: its anchor is the plain screen mapping.
        local _, wy = scene.critterAnchor("seahorse", 0.5, 0.5, 400, 250, 215)
        local _, sy = scene.toScreen(0.5, 0.5, 400, 250, 215)
        near(wy, sy, 1e-9, "a water animal uses the shared mapping unchanged")
    end,

    ["a clamp keeps a grown animal inside its box"] = function()
        -- The bug this guards: a fed animal is drawn at 1 + grow + 0.3 * excite
        -- times its base size, and its envelope is a multiple of that size. On
        -- a 392x240 card a fully fed urchin (grow 2.0) has spines 2.2 * bodyR
        -- out, which used to land below the card edge. A fed seahorse used to
        -- be pushed up over the water line instead of back into the column.
        local w, h, sandTop = 392, 240, 240 * 0.86
        local waterTop = 240 * 0.174
        local grow = 2.0
        local scale = 1 + grow
        for kind, ext in pairs(scene.CRITTER_EXTENT) do
            local size = 12
            -- Anchor at the far corner of the sim range, the worst case.
            local ax, ay = scene.critterAnchor(kind, 0.95, 0.90, w, h, sandTop)
            local x, y = scene.clampCritter(kind, ax, ay, size * scale, w, h,
                sandTop)
            local left = x - ext.left * size * scale
            local right = x + ext.right * size * scale
            local top = y - ext.up * size * scale
            local bottom = y + ext.down * size * scale
            truthy(left >= -1e-9, kind .. " left edge inside the card")
            truthy(right <= w + 1e-9, kind .. " right edge inside the card")
            truthy(top >= waterTop - 1e-9,
                kind .. " top edge below the water line")
            -- A floor animal may hang its foot past the sand line, but never
            -- past the card; a water animal stays above the sand line.
            local limit = scene.CRITTER_DROP[kind] and h or sandTop
            truthy(bottom <= limit + 1e-9,
                kind .. " bottom edge inside its box")
        end
    end,

    ["a clamp leaves an animal that already fits exactly where it was"] = function()
        local x, y = scene.clampBox(200, 100, 20, 20, 20, 20, 400, 0, 215)
        near(x, 200, 1e-9, "x untouched")
        near(y, 100, 1e-9, "y untouched")
    end,

    ["a box smaller than the animal centres it instead of inverting"] = function()
        -- A pathological extent must not produce a negative-size box or a
        -- position outside the card; it centres, the way the fish clamp does.
        local x, y = scene.clampBox(10, 10, 400, 400, 400, 400, 400, 0, 240)
        near(x, 200, 1e-9, "centred horizontally")
        near(y, 120, 1e-9, "centred vertically")
    end,

    ["the wall caps the drawn size, not just the position"] = function()
        -- The regression: clampBox alone re-centred an animal that had grown
        -- wider than the card and left it drawn at full size, so both flanks
        -- hung outside the glass while the middle looked fine. The fix is a
        -- size multiplier, and it has to be exactly the one that makes the
        -- silhouette fit -- not merely "smaller".
        local w, sandTop = 392, 240 * 0.86
        -- A silhouette twice the card wide and comfortably inside its height.
        local left, right, up, down = 392, 392, 30, 30
        local k = scene.fitScale(left, right, up, down, w, 0, sandTop)
        near(k, 0.5, 1e-9, "halved to fit the width")
        near((left + right) * k, w, 1e-9, "the fitted span is exactly the card")
        -- Height is the binding constraint when width is not.
        local kh = scene.fitScale(20, 20, sandTop, sandTop, w, 0, sandTop)
        near(kh, 0.5, 1e-9, "halved to fit the height")
        -- An animal that already fits is left at its own size.
        near(scene.fitScale(20, 20, 20, 20, w, 0, sandTop), 1, 1e-9,
            "a fitting animal is not shrunk")
    end,

    ["a clampCritter result is a silhouette that fits the card"] = function()
        -- The end-to-end version of the rule above, through the function the
        -- renderers actually call: whatever size comes back, drawing the
        -- animal at it must leave every edge inside the card. This is the
        -- assertion that would have caught the regression.
        local w, h, sandTop = 392, 240, 240 * 0.86
        local waterTop = 240 * 0.174
        for kind, ext in pairs(scene.CRITTER_EXTENT) do
            -- Deliberately far too big: grow 6 is six meals stacked.
            local size = 40
            local ax, ay = scene.critterAnchor(kind, 0.5, 0.9, w, h, sandTop)
            local x, y, drawSize = scene.clampCritter(kind, ax, ay, size, w, h,
                sandTop)
            truthy(drawSize <= size, kind .. " is never enlarged by the clamp")
            local left = x - ext.left * drawSize
            local right = x + ext.right * drawSize
            local top = y - ext.up * drawSize
            local bottom = y + ext.down * drawSize
            truthy(left >= -1e-6, kind .. " left edge inside the card")
            truthy(right <= w + 1e-6, kind .. " right edge inside the card")
            truthy(top >= waterTop - 1e-6,
                kind .. " top edge below the water line")
            local limit = scene.CRITTER_DROP[kind] and h or sandTop
            truthy(bottom <= limit + 1e-6,
                kind .. " bottom edge inside its box")
        end
    end,

    ["an exact fit aligns the long side instead of centring"] = function()
        -- The regression this pins: fitScale sizes an animal so its span equals
        -- the box, but the multiplier is a float, so the re-multiplied span
        -- lands a few thousandths over. Without an epsilon on the too-big test
        -- that hair took the "too big, centre it" branch -- and centring an
        -- asymmetric envelope (the snail is 2.11 up, 0.45 down) put 163 px of
        -- shell above the water line on a 240 px card while the box was
        -- exactly its height. Measured before the fix: top = -22.5 on a card
        -- whose water line is 41.8.
        local w, h = 392, 240
        local sandTop = h * 0.86
        local waterTop = h * 0.174
        local cases = {
            { "snail", 11.76 * 8 }, { "seahorse", 13.328 * 8 },
            { "octopus", 11.76 * 8 }, { "urchin", 6.272 * 8 },
            { "crab", 7.448 * 8 },
        }
        for _, c in ipairs(cases) do
            local kind, size = c[1], c[2]
            local ax, ay = scene.critterAnchor(kind, 0.5, 0.86, w, h, sandTop)
            local x, y, ds = scene.clampCritter(kind, ax, ay, size, w, h,
                sandTop)
            local e = scene.CRITTER_EXTENT[kind]
            truthy(x - e.left * ds >= -1e-6, kind .. " left inside")
            truthy(x + e.right * ds <= w + 1e-6, kind .. " right inside")
            truthy(y - e.up * ds >= waterTop - 1e-6,
                kind .. " top below the water line, got "
                .. tostring(y - e.up * ds))
            local limit = scene.CRITTER_DROP[kind] and h or sandTop
            truthy(y + e.down * ds <= limit + 1e-6, kind .. " bottom inside")
        end
    end,

    -- The declared envelope has to cover what the draw code actually reaches,
    -- in BOTH branches. The classic branch fills a silhouette; the neon branch
    -- strokes the same outline, and a stroke is centred on its path, so it
    -- reaches half its own width past where the fill stops. That half-width was
    -- missing from four of the five animals, so `fitScale` shrank a neon
    -- octopus until its *declared* box fitted and the painted arc still cleared
    -- the water line by 8.9 px.
    --
    -- This test restates each animal's furthest reach as arithmetic taken from
    -- the draw code, so it fails when the table drifts below the painting --
    -- which the "silhouette fits the card" test above cannot do, because that
    -- one compares the table against itself.
    ["the declared envelope covers what the draw code reaches"] = function()
        -- Octopus mantle: classic is a filled circle at y-0.05 with radius
        -- 0.78; neon is an arc centred at y-0.10 with the same radius and a
        -- stroke of max(1.4, 0.22*size), which adds half that width.
        local octClassic = 0.05 + 0.78
        local octNeon = 0.10 + 0.78 + (0.22 / 2)
        truthy(scene.CRITTER_EXTENT.octopus.up >= octNeon,
            string.format("octopus up %.2f must cover the neon arc %.3f",
                scene.CRITTER_EXTENT.octopus.up, octNeon))
        truthy(scene.CRITTER_EXTENT.octopus.up >= octClassic,
            "and the classic circle")

        -- Snail: shell centre is capR(0.39) + 0.72 above the foot, radius 1.00,
        -- plus bob 0.05. Neon strokes the shell with max(1.4, 0.26*size) and
        -- the foot caps with core = max(1.6, 0.30*size).
        local snailUpClassic = 0.39 + 0.72 - 0.05 + 1.00
        local snailUpNeon = snailUpClassic + (0.26 / 2)
        local snailDownClassic = 0.39 * 0.92 + (0.78 * 0.16) / 2
        local snailDownNeon = 0.39 + (0.30 / 2)
        local snailLeftClassic = 1.05 + 0.39
        local snailLeftNeon = snailLeftClassic + (0.30 / 2)
        local s = scene.CRITTER_EXTENT.snail
        truthy(s.up >= snailUpNeon, string.format(
            "snail up %.2f must cover the neon shell %.3f", s.up, snailUpNeon))
        truthy(s.up >= snailUpClassic, "and the classic shell")
        truthy(s.down >= snailDownNeon, string.format(
            "snail down %.2f must cover the neon cap %.3f",
            s.down, snailDownNeon))
        truthy(s.down >= snailDownClassic, "and the classic foot shadow")
        truthy(s.left >= snailLeftNeon, string.format(
            "snail left %.2f must cover the neon tail %.3f",
            s.left, snailLeftNeon))
        truthy(s.left >= snailLeftClassic, "and the classic tail")

        -- Crab: the dome is an arc of radius 1.00 bodyR stroked with
        -- max(1.2, 0.24*bodyR).
        local crabUp = 1.00 + (0.24 / 2)
        truthy(scene.CRITTER_EXTENT.crab.up >= crabUp, string.format(
            "crab up %.2f must cover the neon dome %.3f",
            scene.CRITTER_EXTENT.crab.up, crabUp))

        -- Seahorse: with face = -1 the snout is the furthest left point, at
        -- crown 0.16 + snout 0.62, stroked with core*0.46 where core is
        -- max(2.2, 0.62*size).
        local seaLeft = 0.16 + 0.62 + (0.62 * 0.46) / 2
        truthy(scene.CRITTER_EXTENT.seahorse.left >= seaLeft, string.format(
            "seahorse left %.2f must cover the snout %.4f",
            scene.CRITTER_EXTENT.seahorse.left, seaLeft))

        -- Urchin: spines reach 2.10 radii and the neon spine stroke is
        -- max(1.0, 0.16*bodyR). At the 3.2 px floor the 1.0 px minimum
        -- dominates, so the half-width in radii is largest there.
        local urchinAtFloor = 2.10 + (1.0 / 2) / 3.2
        truthy(scene.CRITTER_EXTENT.urchin.up >= urchinAtFloor, string.format(
            "urchin %.2f must cover the spines at the small-body floor %.3f",
            scene.CRITTER_EXTENT.urchin.up, urchinAtFloor))
    end,

    -- The code view shrinks a critter's glyph block until it fits, and it used
    -- to fit against the whole card. That let a fed seahorse or octopus paint
    -- rows below the sand line while the vector views pushed the same animal
    -- back up into the water -- one animal, two boxes. `scene.critterBox` is now
    -- the single answer both paths read.
    ["a critter's box is the water column for a swimmer and the card for a foot"] =
        function()
        local w, h = 392, 240
        local sandTop = geometry.sandTop(h)
        local waterTop = geometry.waterTop(h)

        -- The two swimmers stop at the sand line: their art has no feet.
        for _, kind in ipairs({ "seahorse", "octopus" }) do
            local top, bottom = scene.critterBox(kind, h, sandTop)
            near(top, waterTop, 1e-9, kind .. " box top is the water line")
            near(bottom, sandTop, 1e-9,
                kind .. " box bottom is the sand line, not the card edge")
        end
        -- The three floor animals may hang their feet below the sand.
        for _, kind in ipairs({ "snail", "urchin", "crab" }) do
            local top, bottom = scene.critterBox(kind, h, sandTop)
            near(top, waterTop, 1e-9, kind .. " box top is the water line")
            near(bottom, h, 1e-9, kind .. " box bottom is the card edge")
        end

        -- And the fit really does change: a block that overflows the water
        -- column but still fits the card is shrunk for a swimmer and left alone
        -- for a floor animal, because only the floor animal's box reaches the
        -- card edge.
        local blockW, blockH = 40, (sandTop - waterTop) + 10
        local seaTop, seaBottom = scene.critterBox("seahorse", h, sandTop)
        local snailTop, snailBottom = scene.critterBox("snail", h, sandTop)
        local seaFit = scene.fitScale(blockW, 0, 0, blockH, w,
            seaTop, seaBottom)
        local snailFit = scene.fitScale(blockW, 0, 0, blockH, w,
            snailTop, snailBottom)
        truthy(seaFit < 1, "a swimmer's over-tall block is shrunk to the water")
        near(snailFit, 1, 1e-9, "the same block fits a floor animal's card")
    end,

    ["fishDrawSize is the one wall cap both views read"] = function()
        local w, sandTop = 392, 240 * 0.86
        -- A fish that already fits is left alone.
        near(scene.fishDrawSize(40, 0.58, 0.58, 0.34, 0.34, w, sandTop),
            40, 1e-9, "a fitting fish is unchanged")
        -- A fish far wider than the card is capped so its silhouette fits.
        -- Whichever axis binds first wins: a 2000 px fish is 2320 wide but 1360
        -- tall against a 206 px water column, so height is the binding
        -- constraint here, not width.
        local big = scene.fishDrawSize(2000, 0.58, 0.58, 0.34, 0.34, w,
            sandTop)
        truthy(big * 0.34 * 2 <= sandTop + 1e-6, "the capped height fits")
        truthy(big * 0.58 * 2 <= w + 1e-6, "the capped width fits")
        truthy(big < 2000, "and it is smaller than it asked to be")
        -- It never grows a fish.
        truthy(scene.fishDrawSize(10, 0.58, 0.58, 0.34, 0.34, w, sandTop)
            <= 10, "never enlarges")
    end,
}
