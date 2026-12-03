local neon = module.require("modules/neon.lua")
local fish = module.require("modules/fish.lua")

local function near(actual, expected, tolerance, label)
    if math.abs(actual - expected) > tolerance then
        error(string.format("%s: expected %s, got %s", label,
            tostring(expected), tostring(actual)), 2)
    end
end

local function truthy(value, label)
    if not value then error(label, 2) end
end

local function falsy(value, label)
    if value then error(label, 2) end
end

local function same(actual, expected, label)
    if actual ~= expected then
        error(string.format("%s: expected %s, got %s", label,
            tostring(expected), tostring(actual)), 2)
    end
end

return {
    ["the core stroke is a ratio of the fish length with a floor"] = function()
        near(neon.coreStroke(100), 5.0, 1e-9, "100 px fish")
        -- Literal, not CORE_MIN against itself: the floor is the value that
        -- keeps a zero-thickness stroke (a host abort) impossible.
        near(neon.coreStroke(0), 1.8, 1e-9, "degenerate fish")
        near(neon.coreStroke(nil), 1.8, 1e-9, "missing length")
        truthy(neon.coreStroke(0) > 0, "the core is always positive")
    end,

    ["the halo widens and fades outward"] = function()
        local layers = neon.halo(4)
        near(#layers, neon.HALO_STEPS, 0, "layer count")
        -- Widest and faintest first, so the sum reads as a falloff.
        for index = 2, #layers do
            truthy(layers[index].thickness < layers[index - 1].thickness,
                "each layer is narrower than the one before it")
            truthy(layers[index].alpha > layers[index - 1].alpha,
                "each layer is brighter than the one before it")
        end
        truthy(layers[1].thickness > 4, "the widest layer is outside the core")
    end,

    ["the ghost offset scales with the fish"] = function()
        local dx, dy = neon.ghostOffset(100)
        near(dx, 100 * neon.GHOST_DX, 1e-9, "x")
        near(dy, 100 * neon.GHOST_DY, 1e-9, "y")
        -- Down-left, which is where a front-pane reflection lands.
        truthy(dx < 0 and dy > 0, "offset points down and to the left")
    end,

    ["the ghost is dimmer at night"] = function()
        truthy(neon.ghostAlpha(true) < neon.ghostAlpha(false),
            "night ghost is fainter than the day one")
    end,

    ["blade width shrinks with depth and never reaches zero"] = function()
        local nearBlade = neon.bladeWidth(240, 0)
        local farBlade = neon.bladeWidth(240, 0.36)
        truthy(farBlade < nearBlade, "far blades are thinner")
        truthy(neon.bladeWidth(20, 1) >= neon.BLADE_MIN,
            "a tiny card still gets a visible blade")
    end,

    ["the neon palette never repeats inside one tank"] = function()
        -- Six inks, six fish: no two neighbours share a colour.
        local seen = {}
        for index = 1, #neon.FISH do
            local ink = neon.fishInk(index)
            falsy(seen[ink], "two fish share an ink at index " .. index)
            seen[ink] = true
        end
    end,

    ["fish ink is stable for a given index"] = function()
        -- Index 3 must land on slot 3 of the palette, not merely equal itself.
        near(neon.fishInk(3), neon.FISH[3 % #neon.FISH + 1], 0,
            "index 3 takes the fourth slot")
        near(neon.fishInk(0), neon.FISH[1], 0, "index zero wraps to the first")
        truthy(neon.fishInk(1) ~= neon.fishInk(2),
            "neighbouring fish get different inks")
    end,

    ["the kelp keep pattern is deterministic and sparse"] = function()
        local kept = 0
        for index = 1, 27 do
            local keep = neon.keepBlade(index)
            -- The pattern is "one in BLADE_KEEP, starting at the first": assert
            -- the actual arithmetic, not the call against itself.
            same(keep, (index - 1) % neon.BLADE_KEEP == 0,
                "verdict at blade " .. index)
            if keep then kept = kept + 1 end
        end
        -- One in three: the photograph's bed is sparse, and a dense one hides
        -- the fish.
        truthy(kept >= 8 and kept <= 10,
            "kept " .. kept .. " of 27 blades, expected about 9")
    end,

    ["the appearance setting never touches the simulation"] = function()
        -- The whole point of making neon an appearance rather than a mode is
        -- that the tank behind it is the same tank. Two renders of one fish
        -- must leave its state untouched, and the two renderers must agree on
        -- every number the sim owns.
        local f = {
            color = 0x00FFFF, stage = 3, form = 2, fin = 2, mark = 2,
            heading = 0.3, phase = 1.1, pitch = 0.2,
        }
        fish.update(f, 80, 90, 50)
        local before = {
            x = f.x, y = f.y, px = f.px, py = f.py, psize = f.psize,
            stage = f.stage, color = f.color, phase = f.phase,
        }
        local fake = { path = function() end, line = function() end,
            circle = function() end, arc = function() end }
        fish.draw(fake, f, 1, false, "classic")
        fish.draw(fake, f, 1, false, "neon")
        for key, value in pairs(before) do
            if f[key] ~= value then
                error("drawing mutated f." .. key, 2)
            end
        end
        -- Both renderers read the one geometry table `fish.update` fills, and
        -- neither rebuilds it: the table object must be the same one captured
        -- before the two draws.
        local body = f._body
        fish.draw(fake, f, 1, false, "classic")
        fish.draw(fake, f, 1, false, "neon")
        truthy(rawequal(f._body, body), "the body table was not rebuilt")
    end,

    ["an unknown appearance falls back to classic"] = function()
        -- oneOf() in main.lua guards the setting; the renderer must also be
        -- safe when handed a stale or corrupt value.
        local calls = 0
        local fake = { path = function() calls = calls + 1 end,
            line = function() end, circle = function() end,
            arc = function() end }
        local f = { color = 0x39FF14, stage = 1, form = 1, fin = 1,
            mark = 1, heading = 0, phase = 0, pitch = 0 }
        fish.update(f, 50, 50, 30)
        fish.draw(fake, f, 1, false, "plaid")
        truthy(calls > 0, "an unknown appearance still draws something")
    end,

    ["the neon draw path never fills the body"] = function()
        -- The classic renderer fills the body; the neon one must not, or the
        -- fish reads as a hole punched in the lit ground.
        --
        -- The tail is the one exception: a caudal fin is a membrane, and two
        -- stroked lines at +-41 degrees read as thorns. The tail gets a faint
        -- fill (alpha <= 0.35) so the fork reads as one fin. Anything opaque
        -- on the body is still a bug.
        local calls = {}
        local fake = {}
        local function record(name)
            return function(...)
                calls[#calls + 1] = { name = name, args = { ... } }
            end
        end
        fake.path = record("path")
        fake.line = record("line")
        fake.circle = record("circle")
        fake.arc = record("arc")
        local f = {
            color = 0x39FF14, stage = 4, form = 1, fin = 1, mark = 1,
            heading = 0, phase = 0, pitch = 0,
        }
        fish.update(f, 100, 100, 60)
        fish.draw(fake, f, 1, false, "neon")
        truthy(#calls > 0, "the neon renderer drew something")
        -- The body table is the one fish.update fills at f._body; a fill using
        -- it would be the opaque mask this test guards against.
        for index = 1, #calls do
            local call = calls[index]
            if call.name == "path" then
                local cmds, options = call.args[1], call.args[2]
                if options and options.fillColor and cmds == f._body then
                    error("the neon renderer filled the body", 2)
                end
                -- No fill anywhere may be near-opaque.
                if options and options.fillColor then
                    local a = options.alpha or 1
                    if a > 0.35 then
                        error("a neon fill is too opaque: " .. a, 2)
                    end
                end
            end
        end
    end,
}
