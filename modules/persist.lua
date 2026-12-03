-- modules/persist.lua - versioned save/load for the tank.
--
-- Pure: the caller hands in the RNG, so tests and previews stay
-- deterministic. `storage.set` happens in main.lua from events only.

local sim = module.require("modules/sim.lua")

local persist = {}

persist.VERSION = 1

local function num(value, fallback, low, high)
    value = tonumber(value)
    if value == nil or value ~= value or value == math.huge
        or value == -math.huge then
        return fallback
    end
    if low and value < low then value = low end
    if high and value > high then value = high end
    return value
end

local function asGoal(value)
    for index = 1, #sim.GOALS do
        if sim.GOALS[index] == value then return value end
    end
    return nil
end

function persist.save(tank)
    local fish = {}
    for index = 1, #tank.fish do
        local f = tank.fish[index]
        fish[index] = {
            x = f.x, y = f.y, heading = f.heading,
            hunger = f.hunger, energy = f.energy, stress = f.stress,
            curiosity = f.curiosity,
            bold = f.bold, social = f.social,
            trust = f.trust, stage = f.stage, age = f.age,
            goal = f.goal, goalAge = f.goalAge,
            speed = f.speed,
            -- The ambient wander target. A critter already keeps its own, so
            -- leaving the fish's out meant every fish re-rolled where it was
            -- heading on load while the critters did not.
            exploreX = f.exploreX, exploreY = f.exploreY,
            color = f.color, form = f.form, fin = f.fin,
            mark = f.mark, phase = f.phase,
            petCooldown = f.petCooldown or 0,
            trustPaid = f.trustPaid and true or false,
        }
    end

    local unlocks = {}
    for id, owned in pairs(tank.unlocks) do
        if owned then unlocks[#unlocks + 1] = id end
    end
    table.sort(unlocks)

    -- How many of each item the tank holds. `unlocks` stays in the save so an
    -- older build can still read the file, but `counts` is what the current one
    -- restores: without it every critter came back as exactly one.
    local counts = {}
    if type(tank.counts) == "table" then
        for id, n in pairs(tank.counts) do
            n = math.floor(tonumber(n) or 0)
            if n > 0 then counts[id] = n end
        end
    end

    -- Critters keep their place on the sand across a restart. Before this they
    -- reset to their spawn point, so a snail you had watched walk to the right
    -- end was back in the middle next launch.
    -- Critters run the same tick as fish, so they carry the same live state
    -- and it is all worth keeping: hunger, energy, the held goal, the explore
    -- point. Only the fields that exist on every animal are written, so a
    -- critter and a fish go through the same serializer.
    local critters = {}
    if type(tank.critters) == "table" then
        for index = 1, #tank.critters do
            local c = tank.critters[index]
            critters[index] = {
                kind = c.kind, x = c.x, y = c.y,
                heading = c.heading, phase = c.phase, face = c.face,
                hunger = c.hunger, energy = c.energy, stress = c.stress,
                curiosity = c.curiosity,
                -- `bold` drives the hunger rate and the dart-play roll;
                -- `social` drives follow-friend. Both are simulation inputs, so
                -- leaving them out re-rolled a critter's personality on every
                -- launch while a fish kept its own.
                bold = c.bold, social = c.social,
                goal = c.goal, goalAge = c.goalAge,
                speed = c.speed,
                exploreX = c.exploreX, exploreY = c.exploreY,
            }
        end
    end

    return {
        version = persist.VERSION,
        sd = tank.sd,
        t = tank.t,
        lastSeen = tank.lastSeen or 0,
        sdClock = tank.sdClock or 0,
        -- Written for forward compatibility only: the settings toggle is the
        -- source of truth, and `setup` re-applies it after `load`, so a stale
        -- field in the save can never turn creative mode on by itself.
        creative = tank.creative and true or false,
        fish = fish,
        unlocks = unlocks,
        counts = counts,
        critters = critters,
    }
end

function persist.load(save, r)
    if type(save) ~= "table" then return nil end
    if tonumber(save.version) ~= persist.VERSION then return nil end
    if type(save.fish) ~= "table" or #save.fish == 0 then return nil end

    local tank = sim.newTank(1)
    tank.rng = r
    tank.sd = num(save.sd, sim.SD_START, 0, 1000000)
    tank.t = num(save.t, 0, 0, 1e12)
    tank.lastSeen = num(save.lastSeen, 0, 0, 1e15)
    -- Clamped below one period so a hostile save cannot cash in a burst on the
    -- next step; a save without it starts at zero.
    -- Strictly below one period: a save at exactly SD_PERIOD would pay a
    -- coin on the first step after load, which is the "burst" the clamp exists
    -- to stop.
    tank.sdClock = num(save.sdClock, 0, 0, sim.SD_PERIOD - 1e-6)
    -- Creative mode predates none of the older saves: a save without the field
    -- was not in creative, so `== true` is the right read (the trustPaid
    -- pattern). No version bump needed.
    tank.creative = save.creative == true
    tank.fish = {}

    -- No cap: however many fish the save holds are the fish the tank has.
    local count = #save.fish
    for index = 1, count do
        local src = save.fish[index]
        if type(src) == "table" then
            local f = sim.newFish(r)
            -- The sim's own ranges, not a wider generic pair: a fish saved at
            -- y = 0.05 used to load above the water line for one frame.
            f.x = num(src.x, f.x, 0.05, 0.95)
            f.y = num(src.y, f.y, sim.BAND_WATER.min, sim.BAND_WATER.max)
            f.heading = num(src.heading, f.heading, -100, 100)
            f.hunger = num(src.hunger, f.hunger, 0, 10)
            f.energy = num(src.energy, f.energy, 0, 10)
            f.stress = num(src.stress, f.stress, 0, 10)
            f.curiosity = num(src.curiosity, f.curiosity, 0, 10)
            f.bold = num(src.bold, f.bold, 0, 1)
            f.social = num(src.social, f.social, 0, 1)
            f.trust = num(src.trust, f.trust, 0, 10)
            f.stage = math.floor(num(src.stage, f.stage, 1, 4))
            f.age = num(src.age, f.age, 0, 1e9)
            f.goalAge = num(src.goalAge, 0, 0, 1e9)
            f.goal = asGoal(src.goal) or f.goal
            f.speed = num(src.speed, f.speed, 0.02, 0.30)
            f.color = math.floor(num(src.color, f.color, 0, 0xFFFFFF))
            f.form = math.floor(num(src.form, f.form, 1, #sim.FORMS))
            f.fin = math.floor(num(src.fin, f.fin, 1, 3))
            f.mark = math.floor(num(src.mark, f.mark, 1, 4))
            f.exploreX = num(src.exploreX, f.exploreX, 0.05, 0.95)
            f.exploreY = num(src.exploreY, f.exploreY, sim.BAND_WATER.min,
                sim.BAND_WATER.max)
            f.phase = num(src.phase, f.phase, 0, 100)
            f.petCooldown = num(src.petCooldown, 0, 0, 1e9)
            f.trustPaid = src.trustPaid == true
            tank.fish[#tank.fish + 1] = f
        end
    end
    if #tank.fish == 0 then return nil end

    tank.unlocks = {}
    if type(save.unlocks) == "table" then
        for index = 1, #save.unlocks do
            local id = save.unlocks[index]
            if type(id) == "string" then tank.unlocks[id] = true end
        end
    end

    -- Counts first: they are the source of truth for how many critters to
    -- rebuild. A save written before counts existed has `unlocks` only, and one
    -- unlocked critter meant one animal -- that is the fallback.
    --
    -- `addCritter` enforces the cap by reading `counts`, so the loop below
    -- must start from an empty count book and fill it as it goes: the wanted
    -- totals are stashed here, the book is reset, and each add re-increments.
    local wanted = {}
    if type(save.counts) == "table" then
        for id, n in pairs(save.counts) do
            if type(id) == "string" then
                -- The shop has no cap, so the loader cannot lean on itemCap
                -- any more. This bound is a corruption guard, not a game
                -- rule: a hand-edited save asking for 1e9 critters would hang
                -- the loader long before it finished.
                local count = math.floor(num(n, 0, 0, 999))
                if count > 0 then wanted[id] = count end
            end
        end
    else
        for index = 1, #sim.SHOP do
            local item = sim.SHOP[index]
            if item.kind == "critter" and tank.unlocks[item.id] then
                wanted[item.id] = 1
            end
        end
    end
    -- Decor counts are the real number now (N rocks draw N rocks), so they
    -- copy over as-is rather than collapsing to a 0/1 flag.
    tank.counts = {}
    if type(save.counts) == "table" then
        for id, n in pairs(save.counts) do
            local item = sim.shopItem(id)
            if item and item.kind == "decor" then
                local count = math.floor(num(n, 0, 0, 999))
                if count > 0 then tank.counts[id] = count end
            end
        end
    else
        -- An old save has decor as booleans in `unlocks` only.
        for index = 1, #sim.SHOP do
            local item = sim.SHOP[index]
            if item.kind == "decor" and tank.unlocks[item.id] then
                tank.counts[item.id] = 1
            end
        end
    end

    -- Rebuild the live critter list from the save rather than patching the
    -- spawn slots: the tank can hold two or three of one kind now, and the old
    -- by-kind map could only ever restore the first.
    --
    -- `addCritter` is the only constructor, so the list is built through it and
    -- the saved state is overlaid afterwards. That keeps the band, speed and
    -- spacing tables in one place. A save with no `critters` array at all (or
    -- fewer entries than `counts` says) still materialises every counted
    -- animal -- the missing ones just start at their spawn point.
    local byKind = {}
    if type(save.critters) == "table" then
        for index = 1, #save.critters do
            local src = save.critters[index]
            if type(src) == "table" and type(src.kind) == "string" then
                byKind[src.kind] = byKind[src.kind] or {}
                local list = byKind[src.kind]
                list[#list + 1] = src
            end
        end
    end
    for index = 1, #sim.SHOP do
        local item = sim.SHOP[index]
        if item.kind == "critter" then
            local want = wanted[item.id] or 0
            local saved = byKind[item.id] or {}
            for n = 1, want do
                local src = saved[n]
                local c = sim.addCritter(tank, item.id)
                if c then
                    if type(src) == "table" then
                        -- Clamp to the band this kind actually lives in, not a
                        -- generic water-column range: a snail saved at y = 0.10
                        -- used to load mid-water for one frame before the first
                        -- step clamped it onto the sand.
                        local band = sim.CRITTER_BAND[item.id]
                            or sim.BAND_WATER
                        c.x = num(src.x, c.x, 0.05, 0.95)
                        c.y = num(src.y, c.y, band.min, band.max)
                        c.phase = num(src.phase, c.phase, 0, 1000)
                        c.hunger = num(src.hunger, c.hunger, 0, 10)
                        c.energy = num(src.energy, c.energy, 0, 10)
                        c.stress = num(src.stress, c.stress, 0, 10)
                        c.curiosity = num(src.curiosity, c.curiosity, 0, 10)
                        c.bold = num(src.bold, c.bold, 0, 1)
                        c.social = num(src.social, c.social, 0, 1)
                        c.goalAge = num(src.goalAge, 0, 0, 1e9)
                        c.goal = asGoal(src.goal) or c.goal
                        c.speed = num(src.speed, c.speed, 0.02, 0.30)
                        c.exploreX = num(src.exploreX, c.exploreX, 0.05, 0.95)
                        c.exploreY = num(src.exploreY, c.exploreY, 0.05, 0.95)
                        -- `face` is the mirror the renderer reads. A save from
                        -- before the unified tick has `heading` in {-1, 1} and
                        -- no `face`, so that sign is the facing; anything else
                        -- keeps the spawn facing.
                        local face = tonumber(src.face)
                        if face == 1 or face == -1 then
                            c.face = face
                        else
                            local h = tonumber(src.heading)
                            if h == 1 or h == -1 then c.face = h end
                        end
                        c.heading = (c.face == -1) and math.pi or 0
                    end
                end
            end
        end
    end
    -- addCritter owns tank.critters and tank.counts, so there is nothing to
    -- assign back: the loop above built the list through it.
    -- `unlocks` is derived from `counts` everywhere the renderer looks; rebuild
    -- it here so a load and a purchase agree about what is in the tank.
    sim.syncUnlocks(tank)
    tank.events = {}
    return tank
end

function persist.offlineSeconds(lastSeenMs, nowMs)
    lastSeenMs = tonumber(lastSeenMs) or 0
    nowMs = tonumber(nowMs) or 0
    if nowMs <= lastSeenMs then return 0 end
    return math.min((nowMs - lastSeenMs) / 1000, sim.OFFLINE_CAP)
end

return persist
