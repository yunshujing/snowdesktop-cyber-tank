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
}
