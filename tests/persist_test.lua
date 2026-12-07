local persist = module.require("modules/persist.lua")
local rng = module.require("modules/rng.lua")
local sim = module.require("modules/sim.lua")

local function same(actual, expected, label)
    if actual ~= expected then
        error(string.format("%s: expected %s, got %s", label,
            tostring(expected), tostring(actual)), 2)
    end
end

local function truthy(value, label)
    if not value then error(label, 2) end
end

local function near(actual, expected, tolerance, label)
    if math.abs(actual - expected) > tolerance then
        error(string.format("%s: expected %s, got %s", label,
            tostring(expected), tostring(actual)), 2)
    end
end

return {
    ["round-trips a tank through save and load"] = function()
        local tank = sim.newTank(11)
        tank.sd = 321
        tank.lastSeen = 123456
        tank.fish[1].x = 0.25
        tank.fish[1].hunger = 7.5
        tank.fish[1].stage = 3
        tank.fish[1].goal = "inspect_reef"
        tank.fish[1].form = 3
        tank.fish[1].fin = 3
        tank.fish[1].mark = 4
        sim.addCritter(tank, "snail")
        tank.unlocks.castle = true
        tank.counts.castle = 1
        tank.creative = true

        local save = persist.save(tank)
        local loaded = persist.load(save, rng.new(1))
        truthy(loaded ~= nil, "load result")
        same(loaded.sd, 321, "balance")
        same(loaded.lastSeen, 123456, "last seen")
        same(#loaded.fish, #tank.fish, "fish count")
        near(loaded.fish[1].x, 0.25, 1e-9, "fish x")
        near(loaded.fish[1].hunger, 7.5, 1e-9, "fish hunger")
        same(loaded.fish[1].stage, 3, "fish stage")
        same(loaded.fish[1].goal, "inspect_reef", "fish goal")
        same(loaded.fish[1].form, 3, "fish form")
        same(loaded.fish[1].fin, 3, "fish fin")
        same(loaded.fish[1].mark, 4, "fish mark")
        truthy(loaded.unlocks.snail, "snail unlock")
        truthy(loaded.unlocks.castle, "castle unlock")
        truthy(loaded.creative, "creative flag survives the round trip")
    end,

    ["a save without the creative field was not creative"] = function()
        local tank = sim.newTank(5)
        local save = persist.save(tank)
        save.creative = nil
        local loaded = persist.load(save, rng.new(1))
        truthy(loaded ~= nil, "load result")
        truthy(not loaded.creative, "defaults to false")
    end,

    ["critter counts survive a save, three of a kind included"] = function()
        -- Without `counts` in the save every critter came back as exactly one,
        -- so a tank with three crabs reopened with one.
        local tank = sim.newTank(5)
        tank.sd = 100000
        for _ = 1, 3 do sim.buy(tank, "crab") end
        sim.buy(tank, "snail")
        local save = persist.save(tank)
        local loaded = persist.load(save, rng.new(1))
        truthy(loaded ~= nil, "load result")
        same(sim.itemCount(loaded, "crab"), 3, "three crabs restored")
        same(sim.itemCount(loaded, "snail"), 1, "one snail restored")
        local crabs, snails = 0, 0
        for index = 1, #loaded.critters do
            if loaded.critters[index].kind == "crab" then
                crabs = crabs + 1
            elseif loaded.critters[index].kind == "snail" then
                snails = snails + 1
            end
        end
        same(crabs, 3, "three live crabs")
        same(snails, 1, "one live snail")
        truthy(loaded.unlocks.crab and loaded.unlocks.snail, "unlocks rebuilt")
    end,

    ["a save with unlocks but no counts restores one of each"] = function()
        -- The upgrade path: older saves have no `counts` field, and one unlock
        -- meant one animal.
        local tank = sim.newTank(6)
        local save = persist.save(tank)
        save.counts = nil
        save.unlocks = { "snail", "castle" }
        save.critters = {}
        local loaded = persist.load(save, rng.new(1))
        truthy(loaded ~= nil, "load result")
        same(sim.itemCount(loaded, "snail"), 1, "the unlock becomes one snail")
        truthy(loaded.unlocks.castle, "decor unlock kept")
    end,

    ["decor counts survive a save"] = function()
        -- A save from before counts existed has decor as booleans in
        -- `unlocks`; the loader turns each into one. A current save carries
        -- the real number.
        local tank = sim.newTank(7)
        tank.sd = 100000
        for _ = 1, 3 do sim.buy(tank, "rock") end
        local loaded = persist.load(persist.save(tank), rng.new(1))
        truthy(loaded ~= nil, "load result")
        same(sim.itemCount(loaded, "rock"), 3, "three rocks restored")
        truthy(loaded.unlocks.rock, "unlock restored")

        -- Old-format: counts absent, unlocks carries the boolean.
        local save = persist.save(tank)
        save.counts = nil
        save.unlocks = { "rock", "castle" }
        local old = persist.load(save, rng.new(1))
        truthy(old ~= nil, "old save loads")
        same(sim.itemCount(old, "rock"), 1, "one rock from the boolean")
        same(sim.itemCount(old, "castle"), 1, "one castle from the boolean")
    end,

    ["a save at exactly one coin period does not pay on load"] = function()
        -- The clamp was inclusive, so sdClock = 60 paid out the instant the
        -- next step ran: one free coin per reload for a save at the boundary.
        local tank = sim.newTank(5)
        local save = persist.save(tank)
        save.sdClock = sim.SD_PERIOD
        local loaded = persist.load(save, rng.new(1))
        truthy(loaded ~= nil, "load result")
        truthy(loaded.sdClock < sim.SD_PERIOD,
            "the clock landed strictly below one period, got "
                .. tostring(loaded.sdClock))
    end,

    ["rejects a different save version"] = function()
        local tank = sim.newTank(5)
        local save = persist.save(tank)
        save.version = persist.VERSION + 1
        same(persist.load(save, rng.new(1)), nil, "future version")
    end,

    ["rejects a save with no fish"] = function()
        local tank = sim.newTank(5)
        local save = persist.save(tank)
        save.fish = {}
        same(persist.load(save, rng.new(1)), nil, "empty fish")
    end,

    ["clamps hostile field values on load"] = function()
        local tank = sim.newTank(5)
        local save = persist.save(tank)
        save.fish[1].hunger = 999
        save.fish[1].x = -5
        save.fish[1].y = 99
        save.fish[1].trust = -3
        save.fish[1].goal = "not-a-goal"
        local loaded = persist.load(save, rng.new(1))
        same(loaded.fish[1].hunger, 10, "hunger clamp")
        -- The clamps are the sim's own ranges, so a hostile position lands
        -- inside the water column instead of above it for one frame.
        same(loaded.fish[1].x, 0.05, "x clamp is the sim's left edge")
        same(loaded.fish[1].y, sim.BAND_WATER.max, "y clamp is the band")
        same(loaded.fish[1].trust, 0, "trust clamp")
        truthy(loaded.fish[1].goal ~= "not-a-goal", "goal fallback")
    end,

    ["a hostile critter position lands inside its own band"] = function()
        local tank = sim.newTank(5)
        sim.addCritter(tank, "snail")
        local save = persist.save(tank)
        save.critters[1].y = 0.10
        local loaded = persist.load(save, rng.new(5))
        local band = sim.CRITTER_BAND.snail
        truthy(loaded.critters[1].y >= band.min
            and loaded.critters[1].y <= band.max,
            "snail y is inside the sand band, got " ..
                tostring(loaded.critters[1].y))
    end,

    ["a critter keeps its bold and social across a save"] = function()
        local tank = sim.newTank(5)
        local c = sim.addCritter(tank, "crab")
        c.bold = 0.91
        c.social = 0.13
        local loaded = persist.load(persist.save(tank), rng.new(5))
        near(loaded.critters[1].bold, 0.91, 1e-9, "bold survives")
        near(loaded.critters[1].social, 0.13, 1e-9, "social survives")
    end,

    ["a fish keeps its wander target across a save"] = function()
        local tank = sim.newTank(5)
        tank.fish[1].exploreX = 0.31
        tank.fish[1].exploreY = 0.44
        local loaded = persist.load(persist.save(tank), rng.new(5))
        near(loaded.fish[1].exploreX, 0.31, 1e-9, "exploreX survives")
        near(loaded.fish[1].exploreY, 0.44, 1e-9, "exploreY survives")
    end,

    ["a fish keeps its swim speed across a save"] = function()
        local tank = sim.newTank(9)
        tank.fish[1].speed = 0.077
        local loaded = persist.load(persist.save(tank), rng.new(9))
        near(loaded.fish[1].speed, 0.077, 1e-9, "speed survives the round trip")
    end,

    ["caps offline seconds at seven days"] = function()
        same(persist.offlineSeconds(0, 1000), 1, "one second")
        same(persist.offlineSeconds(1000, 1000), 0, "no time travel")
        same(persist.offlineSeconds(0, sim.OFFLINE_CAP * 1000 * 2),
            sim.OFFLINE_CAP, "capped")
    end,

    -- The save gained three fields, so the schema stayed at VERSION 1: an
    -- existing save has none of them and must still load, with the reaction
    -- simply absent. Bumping the version would have made `load` return nil for
    -- every save in the wild, which is the wipe `setup` now guards against.
    ["an old save without the reaction fields still loads"] = function()
        local tank = sim.newTank(5)
        local save = persist.save(tank)
        -- Strip the three fields the old serializer never wrote.
        for _, f in ipairs(save.fish) do
            f.grow, f.growHold, f.excite = nil, nil, nil
        end
        for _, c in ipairs(save.critters or {}) do
            c.grow, c.growHold, c.excite = nil, nil, nil
        end
        local loaded = persist.load(save, rng.new(2))
        truthy(loaded, "an old save still loads")
        same(loaded.fish[1].grow, 0, "grow defaults to zero")
        same(loaded.fish[1].growHold, 0, "growHold defaults to zero")
        same(loaded.fish[1].excite, 0, "excite defaults to zero")
    end,

    -- The swell and its hold are the visible half of a meal, and neither was
    -- written to the save: a restart inside the 2.5 s hold snapped a just-fed
    -- fish from 1.26x back to 1.0x and took the +35% excite pulse with it.
    -- Autosave runs every 30 s and again on hide and dispose, so that window
    -- was easy to land in.
    ["a fish keeps its swell and hold across a save"] = function()
        local tank = sim.newTank(5)
        local f = tank.fish[1]
        f.grow = 1.75
        f.growHold = 2.0
        f.excite = 0.5
        local loaded = persist.load(persist.save(tank), rng.new(3))
        local g = loaded.fish[1]
        near(g.grow, 1.75, 1e-9, "grow survives")
        near(g.growHold, 2.0, 1e-9, "growHold survives")
        near(g.excite, 0.5, 1e-9, "excite survives")
    end,

    ["a critter keeps its swell and hold across a save"] = function()
        local tank = sim.newTank(5)
        local c = sim.addCritter(tank, "snail")
        c.grow = 0.52
        c.growHold = 1.25
        c.excite = 0.25
        local loaded = persist.load(persist.save(tank), rng.new(3))
        local found
        for index = 1, #loaded.critters do
            if loaded.critters[index].kind == "snail" then
                found = loaded.critters[index]
            end
        end
        truthy(found, "the snail came back")
        near(found.grow, 0.52, 1e-9, "grow survives")
        near(found.growHold, 1.25, 1e-9, "growHold survives")
        near(found.excite, 0.25, 1e-9, "excite survives")
    end,

    -- `exploreY` is where `targetFor` steers. It was clamped to the generic
    -- [0.05, 0.95] while `c.y` used the kind's own band, so a save carrying a
    -- mid-water wander target loaded a snail with exploreY = 0.20: it steered at
    -- a point it could never reach and `move` pinned it to the band ceiling,
    -- hovering above the sand for the whole goal hold.
    ["a critter wander target loads inside its own band"] = function()
        local tank = sim.newTank(5)
        sim.addCritter(tank, "snail")
        sim.addCritter(tank, "seahorse")
        local save = persist.save(tank)
        -- A save written by a build whose critters used the fish's
        -- water-column retarget.
        save.critters[1].exploreY = 0.20
        save.critters[2].exploreY = 0.95
        local loaded = persist.load(save, rng.new(4))
        for index = 1, #loaded.critters do
            local c = loaded.critters[index]
            local band = sim.CRITTER_BAND[c.kind]
            truthy(c.exploreY >= band.min and c.exploreY <= band.max,
                string.format(
                    "%s exploreY %.4f is outside its band [%.2f, %.2f]",
                    c.kind, c.exploreY, band.min, band.max))
        end
    end,

    -- `phase` is an animation clock that `sim.move` increments and never wraps,
    -- so it grows without bound -- a live save carried 6793 and 5903. The old
    -- [0, 100] clamp truncated it on every launch, and because every fish came
    -- back with the same clamped value they all started in perfect unison.
    ["a large animation phase survives a save"] = function()
        local tank = sim.newTank(5)
        local f = tank.fish[1]
        f.phase = 6793.59
        local c = sim.addCritter(tank, "snail")
        c.phase = 6453.81
        local loaded = persist.load(persist.save(tank), rng.new(6))
        near(loaded.fish[1].phase, 6793.59, 1e-9, "a fish keeps its phase")
        local found
        for index = 1, #loaded.critters do
            if loaded.critters[index].kind == "snail" then
                found = loaded.critters[index]
            end
        end
        truthy(found, "the snail came back")
        near(found.phase, 6453.81, 1e-9, "a critter keeps its phase")
    end,

    -- A save may legally carry 999 of each of the five critter kinds, and every
    -- animal is a table built with a dozen rng draws. Measured against the
    -- host's per-callback quota, constructing that many died between 1500 and
    -- 1700 and blanked the card on load. The loader now builds at most
    -- CRITTER_LIVE_CAP bodies.
    ["a save with thousands of critters loads a capped number of bodies"] =
        function()
        local tank = sim.newTank(31)
        -- Build the save directly: buying 4995 through the shop would hit the
        -- same construction cost in the test as in the loader.
        local counts, critters = {}, {}
        local kinds = { "snail", "urchin", "crab", "seahorse", "octopus" }
        for _, kind in ipairs(kinds) do
            counts[kind] = 999
            for n = 1, 999 do
                critters[#critters + 1] = { kind = kind, x = 0.5, y = 0.5 }
            end
        end
        local save = persist.save(tank)
        save.counts = counts
        save.critters = critters
        save.unlocks = kinds
        local loaded = persist.load(save, rng.new(1))
        truthy(loaded ~= nil, "the save still loads")
        same(#loaded.critters, sim.CRITTER_LIVE_CAP,
            "bodies stop at the construction ceiling")
        -- Ownership is not capped. `counts` is what the player owns and it is
        -- what the next autosave writes, so truncating it here would lose the
        -- excess permanently -- a tank owning 4995 would come back as 256 and
        -- stay there. The two books differ by design: counts is ownership,
        -- tank.critters is what exists on screen.
        local total = 0
        for _, kind in ipairs(kinds) do
            same(sim.itemCount(loaded, kind), 999, "owned count survives")
            total = total + sim.itemCount(loaded, kind)
        end
        same(total, 4995, "nothing the player bought is lost")
    end,

    -- Selling must still work for a tank whose bodies were capped. Decrementing
    -- the count while there is no body left to remove is the only reading that
    -- does not strand the player with animals they own and cannot sell.
    ["a capped tank can still sell down to nothing"] = function()
        local tank = sim.newTank(32)
        tank.creative = true
        for index = 1, 4 do sim.addCritter(tank, "snail", true) end
        sim.syncUnlocks(tank)
        -- Ownership above the bodies, exactly what a capped load produces.
        tank.counts.snail = 10
        for index = 1, 6 do
            truthy(sim.sell(tank, "snail") > 0, "a phantom sale still refunds")
        end
        same(sim.itemCount(tank, "snail"), 4, "count is down to the bodies")
        for index = 1, 4 do
            truthy(sim.sell(tank, "snail") > 0, "a real sale refunds")
        end
        same(sim.itemCount(tank, "snail"), 0, "nothing left owned")
        same(#tank.critters, 0, "nothing left on the sand")
        same(sim.sell(tank, "snail"), 0, "an empty tank sells nothing")
    end,

    -- The ceiling has to sit under the measured construction failure and above
    -- a tank a player could plausibly fill by hand.
    ["the live critter cap sits under the construction failure point"] =
        function()
        truthy(sim.CRITTER_LIVE_CAP < 1500, string.format(
            "construction died near 1600, so the cap must stay below it: %d",
            sim.CRITTER_LIVE_CAP))
        truthy(sim.CRITTER_LIVE_CAP >= 100,
            "but a real tank must fit under it")
    end,
}
