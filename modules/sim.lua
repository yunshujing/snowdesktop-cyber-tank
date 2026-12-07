-- modules/sim.lua - the pocket tank, host-free.
--
-- A clean-room port of the published pocket-tank design: five drives
-- (hunger, energy, stress, curiosity) and two personality traits
-- (bold, social), seven goals, four growth stages, a sand-dollar
-- economy and a small shop. No transformer: the on-device model in the
-- original picks one goal token per decision, and the same behaviour is
-- expressed here as thresholds plus a seeded random roll.
--
-- Coordinates are normalised: x in [0,1] left to right, y in [0,1] top to
-- bottom inside the tank interior. Time is seconds.

local rng = module.require("modules/rng.lua")

local sim = {}

-- Forward declaration: newTank() ends with syncUnlocks(), and the body lives
-- further down next to the shop code that owns it.
local syncUnlocks

sim.HUNGER_PER_S = 0.010
sim.HUNGER_BOLD_PER_S = 0.002
sim.HUNGER_DART_PER_S = 0.004
sim.ENERGY_DRAIN = 0.0022
sim.ENERGY_REST = 0.035
sim.STRESS_UP = 0.0008
sim.STRESS_HUNGRY = 0.004
sim.STRESS_DOWN = 0.006
-- Where a resting fish is allowed to get up again. Entering rest is `stress >
-- 7.5` above; leaving it has to be lower, or a fish sitting on the line
-- flickers in and out of rest every couple of steps. This is a 0.05 band, which
-- is about eight seconds of rest at STRESS_DOWN (0.006/s) -- long enough that
-- the animal reads as resting rather than twitching, short enough that a hungry
-- tank does not look asleep. Measured: the longest continuous rest in a six-hour
-- starve run was 10 s, and the flips dropped 58 -> 10 over 120 s.
sim.STRESS_REST_EXIT = 7.45
sim.CURIO_UP = 0.0012

sim.MAX_FOOD = 24
sim.FOOD_SINK = 0.02
sim.FOOD_LIFE = 60          -- real seconds, not sim seconds: see the decay in step()
sim.HUNGER_FLOOR = 7.5
sim.MEAL_GROWTH = 0.26
-- Stress relief per bite. Small on purpose: a burst of 3-5 pellets takes a
-- comfortable fish most of the way back from the rest threshold, without a
-- single pellet undoing several minutes of accumulated stress.
sim.MEAL_CALM = 0.25
sim.MAX_BUBBLE = 24

sim.STAGE_JUV = 2 * 3600
sim.STAGE_ADULT = 12 * 3600
sim.STAGE_ELDER = 96 * 3600
sim.NIGHT_GROWTH = 0.25
sim.DAY_HOURS = 15          -- 07:00-22:00
sim.NIGHT_HOURS = 9
sim.OFFLINE_GROWTH = (sim.DAY_HOURS + sim.NIGHT_HOURS * sim.NIGHT_GROWTH)
    / (sim.DAY_HOURS + sim.NIGHT_HOURS)
sim.OFFLINE_CAP = 7 * 24 * 3600

-- Sand dollars are paid on a clock, not on a meal.
--
-- The old rule paid 1 SD per meal, gated by MEAL_GAP = 300 s: it was paced by
-- time but *earned* by eating, so a tank nobody fed earned nothing at all and
-- the rate depended on how often the player clicked. It is now one coin per
-- SD_PERIOD of sim time, unconditionally, which is what "一分钟一个币" means:
-- the clock runs whether the fish are eating, sleeping or being ignored.
sim.SD_PERIOD = 60
sim.SD_MEAL = 1
sim.SD_START = 100
-- What reaching a stage pays. Stage 1 is the fry you start with, so the table
-- is indexed by (stage - 1): 5 to juvenile, 10 to adult, 25 to elder.
sim.SD_STAGE = { 5, 10, 25 }

function sim.stagePay(stage)
    stage = math.floor(tonumber(stage) or 1)
    return sim.SD_STAGE[stage - 1] or 0
end
sim.SD_TRUST = 15
sim.PET_COOLDOWN = 30

-- Chasing. A pellet is a sprinter's goal, not an amble: the fish picks it up
-- the instant one is in the water, turns hard toward it, and picks up pace with
-- the distance the way the reference does (PACE_K_FOOD 0.6 -> up to 1.6x).
sim.CHASE_SPEED = 0.16         -- base speed while a pellet is the target
sim.CHASE_K = 1.1              -- distance bonus, so a far pellet is a dash
sim.CHASE_NEAR = 0.05          -- no bonus inside this distance
sim.CHASE_FAR = 0.45           -- full bonus from here out
sim.CHASE_TURN = 9             -- heading turn rate while chasing
-- The meal reaction, shared by every animal in the tank. A fish and a critter
-- differ in how they get around and what shape they are drawn as; the reaction
-- to a pellet -- swell, excitement pulse, hold, bite cadence -- is one function
-- so the two can never drift apart. Before this the fish grew and held while a
-- critter only pulsed, which is why the animals looked like they were not
-- really eating.
function sim.reactToMeal(animal)
    animal.excite = sim.MEAL_EXCITE
    animal.grow = (animal.grow or 0) + sim.MEAL_GROWTH
    animal.growHold = sim.GROW_HOLD
    animal.biteWait = sim.BITE_INTERVAL
    -- A meal is the only thing that brings stress down besides resting, and
    -- resting alone cannot keep up: a fed fish still gains 0.0008/s, so every
    -- tank reaches the 7.5 rest threshold after about two and a half hours and
    -- sits at a 40% rest duty cycle for the rest of its life -- feeding it
    -- dropped hunger but never the stress, so it never got lively again. One
    -- bite now relieves a little stress too, which is what makes feeding the
    -- tank visibly change its behaviour.
    animal.stress = math.max(0, (animal.stress or 0) - sim.MEAL_CALM)
end

-- The size an animal is *drawn* at, as opposed to the size it is. `grow` and
-- `excite` jump to their new values on the bite frame, which is correct for the
-- simulation -- a pellet is either eaten or not -- but painting that jump moved
-- the drawn size 61% between two consecutive frames (+26% swell and +35% pulse
-- landing together), and four pellets were four such jumps. It read as a
-- stutter, not as swallowing.
--
-- So the renderers read this pair instead: the same two numbers, eased toward
-- the simulation over MEAL_RISE. A bite now swells in over ~0.3 s, and the hold
-- and taper that follow are unchanged because they are the sim values' shape,
-- just followed with a short lag.
--
-- Falls back to the sim pair when no eased value exists yet, so a save loaded
-- mid-swell opens at its real size instead of animating up from zero.
function sim.drawn(animal)
    if not animal then return 0, 0 end
    return animal.growDraw or animal.grow or 0,
        animal.exciteDraw or animal.excite or 0
end

-- Advance the eased pair toward the simulation. Real seconds, like the rest of
-- the reaction: a swell is a thing the eye watches, not a thing the tank's
-- speed setting should stretch.
local function easeDrawn(animal, realDt)
    if realDt <= 0 then return end
    local grow = animal.grow or 0
    local excite = animal.excite or 0
    if animal.growDraw == nil then animal.growDraw = grow end
    if animal.exciteDraw == nil then animal.exciteDraw = excite end
    local k = 1 - math.exp(-realDt / sim.MEAL_RISE)
    animal.growDraw = animal.growDraw + (grow - animal.growDraw) * k
    animal.exciteDraw = animal.exciteDraw + (excite - animal.exciteDraw) * k
    -- Snap the tail so the fields do not carry an asymptote forever.
    if math.abs(grow - animal.growDraw) < 1e-4 then animal.growDraw = grow end
    if math.abs(excite - animal.exciteDraw) < 1e-4 then
        animal.exciteDraw = excite
    end
end

-- The same decay every animal runs, so the swell eases on one clock. `dt` is
-- real seconds. Returns nothing; mutates the animal.
--
-- The hold gates both parts of the reaction, not just the swell. The excite
-- pulse used to start fading on the frame of the bite over a 0.9 s clock, and
-- since the pulse is the biggest single change a pellet makes (+35% vector,
-- +75% ASCII against +26% for the swell) that fade was the one the eye read:
-- the fish jumped and then snapped back to its base size in under a second.
-- Both numbers now sit behind the same hold and then taper, so a meal reads as
-- one reaction that eases rather than two that finish at different times.
function sim.relaxMeal(animal, realDt)
    realDt = math.max(0, realDt or 0)
    easeDrawn(animal, realDt)
    local hold = animal.growHold or 0
    if hold > 0 then
        -- The hold is a countdown, not a gate on the whole step: whatever real
        -- time is left after it expires belongs to the taper. Swallowing the
        -- remainder would make every hold end one step late and put a visible
        -- plateau after the timer had already read zero.
        animal.growHold = math.max(0, hold - realDt)
        realDt = math.max(0, realDt - hold)
        if realDt <= 0 then return end
    end
    if (animal.excite or 0) > 0 then
        animal.excite = math.max(0, animal.excite - realDt / sim.EXCITE_DECAY)
    end
    if (animal.grow or 0) > 0 then
        animal.grow = animal.grow * math.exp(-realDt / sim.GROW_DECAY)
        if animal.grow < 0.002 then animal.grow = 0 end
    end
end

sim.GOAL_KEEP = 2.5            -- s a chosen goal is held against a new pick

-- Feeding. One rule for every animal in the tank: a pellet in the water is the
-- best thing that has ever happened, there is no cooldown, and reaching it
-- triggers a reaction. Fish and critters share this radius and this reaction;
-- the only difference is how each one gets around.
sim.EAT_RADIUS = 0.062         -- close enough to take a pellet
sim.EAT_REACH_GROW = 0.18      -- a swollen animal reaches a little further
sim.MEAL_EXCITE = 1            -- the reaction starts at full phase
-- One pellet per bite, and one bite per interval. `eat()` used to sweep every
-- pellet inside the radius in a single frame, so a 4-pellet burst vanished in
-- 0.19 s -- the food disappeared without the fish ever appearing to eat it.
-- A bite cadence turns the same burst into ~2 s of visible feeding, and each
-- bite re-arms the swell, which is what a feeding animal looks like.
sim.BITE_INTERVAL = 0.55       -- sim seconds between bites
-- Recovery is not immediate. The swell holds at full size for this many real
-- seconds after the last bite before the exponential decay starts, so a short
-- burst does not shrink while the animal is still looking at the food. A bite
-- re-arms the hold, so a continuous feast keeps the animal at its biggest size
-- until it is pressed into a wall, which arms the scar. 2.5 s is the middle of
-- the requested 2-3 s window: long enough to read as "it is still full", short
-- enough that a single pellet's swell has faded by the time the next one is
-- likely to land.
sim.GROW_HOLD = 2.5            -- real seconds the swell holds after a bite
-- Exponential time constant of the swell's recovery, in real seconds. At 2.5
-- the fish was back to normal inside a second, which read as a snap; at 6 the
-- taper is visible over ten seconds without feeling slow.
sim.GROW_DECAY = 6.0
-- How long the drawn swell and pulse take to catch up with the simulation
-- after a bite, in real seconds. This is the fix for "eating looks stuttery":
-- the bite itself is instantaneous in the sim, and painting it directly moved
-- the drawn size 61% in one frame. 0.10 s puts the whole rise inside about
-- 0.3 s, which reads as a swallow instead of a jump.
sim.MEAL_RISE = 0.10
-- How long the excitement pulse lasts, in real seconds. One constant for fish
-- and critters: the two used to decay on different clocks (0.9 s real for a
-- fish, 1.6 s of *sim* time for a critter), so at 16x a critter's reaction was
-- over in a tenth of a second while a fish's lasted nearly a second.
sim.EXCITE_DECAY = 0.9
-- How many times the renderer re-asks for a frame after the host answers
-- "hidden", before it stops and waits for the visibility event instead. The
-- retry used to be unconditional, so a widget left hidden re-armed the timer on
-- every fire for the life of the instance: one host event per `whenHidden`
-- throttle window (5 s), 720 an hour, for a tank nobody is looking at. A few
-- attempts cover a host that is only mid-transition.
sim.HIDDEN_RETRY_LIMIT = 4
-- How many copies of one decor kind the renderer paints, whatever the count is.
-- The shop has no purchase cap on purpose, and `persist.load` lets a save carry
-- 999 of each, so an uncapped render loop can be asked for 4 x 999 draw groups
-- a frame -- past the host's per-callback execution quota, which has already
-- killed this widget once. The player keeps every copy they bought; only the
-- drawing stops, and by then another rock is indistinguishable on the sand.
sim.DECOR_DRAW_CAP = 24
-- How many fish the renderer draws, whatever the tank holds. The shop has no
-- purchase cap (200 sand dollars a fish, and an idle tank earns one a minute,
-- so sixty fish is reachable in an evening), and every fish costs about fifteen
-- draw calls. Measured against the host's per-callback execution quota, the
-- vector view dies somewhere between 59 and 60 fish -- the callback aborts and
-- the card goes blank, which is the worst failure this widget has. The player
-- keeps every fish they bought and the simulation still runs all of them; only
-- the drawing stops, exactly like DECOR_DRAW_CAP.
sim.FISH_DRAW_CAP = 48
-- The shared ceiling on animals drawn in one frame, fish and critters together.
-- The quota is spent per callback, not per species: 48 fish plus a few hundred
-- critters costs the same as 48 fish plus a few hundred fish, and the measured
-- kill point was 60 fish. Fish are capped at FISH_DRAW_CAP, critters had no cap
-- at all -- `persist.load` accepts 999 of each of the five kinds, and creative
-- mode sells them free -- so a legal save could ask for five thousand animals
-- and blank the card. Animals are admitted in list order until this ceiling;
-- past it the simulation keeps running every one of them and only the drawing
-- stops, the same trade DECOR_DRAW_CAP makes. The ceiling equals FISH_DRAW_CAP
-- so a fish-only tank is never drawn smaller than it was before this existed.
sim.ANIMAL_DRAW_CAP = 48
-- How many live critters the tank may hold at once, all kinds together. This is
-- not a shop rule -- the shop still sells without limit, and `counts` keeps the
-- full number the player owns. It is a construction ceiling: every animal is a
-- table built through `newFish` (a dozen rng draws plus derived fields), and
-- `persist.load` runs that construction inside one callback. Measured against
-- the host's per-callback quota, constructing died between 1500 and 1700 animals;
-- a legal save carries 999 of each of five kinds. Past this ceiling the loader
-- builds this many live animals and keeps the rest in `counts`, so the shop and
-- the balance stay correct and only the number of bodies on the sand is capped.
sim.CRITTER_LIVE_CAP = 256
-- How many critter slots the renderer keeps for critters when fish would
-- otherwise spend the whole ceiling. A full tank of 48 fish left zero slots, so
-- a tank with 48 fish and three snails drew no snails at all -- animals vanished
-- from a tank that still owns them. Small on purpose: it covers a plausible
-- mixed tank without starving the fish of their own cap.
sim.CRITTER_DRAW_FLOOR = 12

-- Deal `budget` bodies across kinds, one per kind per pass, so a kind that
-- dominates the count cannot crowd the others out of the frame. `totals` maps
-- kind to how many exist; `order` is the first-seen order, which keeps the
-- split stable frame to frame. Writes into `out` (cleared first) so the caller
-- can reuse one table across frames -- this runs every frame, and a fresh table
-- per frame is allocation the host's quota counts.
function sim.allocateRoundRobin(budget, totals, order, out)
    out = out or {}
    for kind in pairs(out) do out[kind] = nil end
    local left = budget
    local round = 0
    while left > 0 do
        local dealt = false
        for index = 1, #order do
            if left <= 0 then break end
            local kind = order[index]
            if round < (totals[kind] or 0) then
                out[kind] = (out[kind] or 0) + 1
                left = left - 1
                dealt = true
            end
        end
        if not dealt then break end
        round = round + 1
    end
    return out
end

-- Which animals one frame draws, from one shared ceiling. Returns the fish
-- count and a per-kind critter count. The renderer reads this once per pass so
-- its several loops (two depth layers, the food cover cache, the code view) all
-- paint the same set -- computing the cap independently in each loop is how
-- they drift apart.
--
-- Fish are admitted first, then critters round-robin by kind. A straight
-- list-order fill gave every slot to whichever kind was bought first: a save
-- carrying 999 snails and one crab drew 46 snails and no crab at all, which
-- reads as a broken tank rather than a full one.
--
-- Critters keep a floor. Fish filling the whole ceiling meant a tank with 48
-- fish and three snails drew no snails at all -- the animals vanished from a
-- tank that still owns them. The floor is only taken when critters exist, so a
-- fish-only tank still draws its full `FISH_DRAW_CAP`.
--
-- `scratch` carries reusable tables across frames. This runs on every frame of
-- every view, and the code view already sits near the host's per-callback
-- quota: three fresh tables a frame was enough to push it over and blank the
-- card in the live host while the wider preview budget still passed.
function sim.planDraw(tank, scratch)
    scratch = scratch or { counts = {}, totals = {}, order = {} }
    local fish = tank.fish
    local list = tank.critters
    local hasCritters = type(list) == "table" and #list > 0
    local reserve = 0
    if hasCritters then
        reserve = math.min(#list, sim.CRITTER_DRAW_FLOOR)
    end
    local fishCount = 0
    if type(fish) == "table" then
        fishCount = math.min(#fish, sim.FISH_DRAW_CAP,
            sim.ANIMAL_DRAW_CAP - reserve)
    end
    local left = sim.ANIMAL_DRAW_CAP - fishCount
    if left <= 0 or not hasCritters then return fishCount, scratch.counts end
    local totals = scratch.totals
    local order = scratch.order
    for kind in pairs(totals) do totals[kind] = nil end
    local n = 0
    for index = 1, #list do
        local kind = list[index].kind
        if kind then
            if not totals[kind] then
                totals[kind] = 0
                n = n + 1
                order[n] = kind
            end
            totals[kind] = totals[kind] + 1
        end
    end
    -- A shorter list leaves stale kind names past `n`; drop them so the
    -- round-robin does not deal bodies to a species the tank no longer has.
    for index = n + 1, #order do order[index] = nil end
    return fishCount,
        sim.allocateRoundRobin(left, totals, order, scratch.counts)
end
-- How often a fish re-answers "which pellet is nearest". A pellet drifts slowly
-- and a fish does not need a fresh answer at 60 fps; the cache is invalidated
-- immediately whenever the food list changes (tank.foodRev), so new food is
-- noticed on the next step and a half-eaten burst still retargets. Scanning
-- every step for every fish was enough to hit the widget instruction quota on
-- a long run once food started surviving long enough to pile up.
sim.FOOD_SCAN_GAP = 0.6        -- sim seconds between ambient rescans

-- Every animal in the tank, fish included, moves through the same code. The
-- only thing that differs between a snail and a fish is *where it is allowed
-- to go*: a band. A fish owns the water column; a floor animal owns the sand;
-- a swimming critter owns the column like a fish does. Bands carry both the
-- hard movement limit and the line the animal drifts back to when idle.
sim.BAND_WATER = { min = 0.10, max = 0.90, rest = 0.50 }
-- The sand band's floor is 0.90, which scene.toScreen maps exactly onto the
-- sand line -- a critter resting at band.rest stands on the sand, not above
-- it. The ceiling sits just above the pellet settle line so a floor animal
-- reaches a flake the moment it lands and never climbs for a sinking one.
sim.BAND_SAND = { min = 0.80, max = 0.90, rest = 0.90 }
sim.CRITTER_BAND = {
    snail = sim.BAND_SAND, crab = sim.BAND_SAND, urchin = sim.BAND_SAND,
    seahorse = { min = 0.10, max = 0.84, rest = 0.34 },
    octopus = { min = 0.10, max = 0.84, rest = 0.58 },
}
-- How much water two animals keep between them. Fish use one radius, the small
-- critters a tighter one, because a snail is a fifth of a fish's length.
sim.SEPARATION = 0.28
sim.CRITTER_SPACING = 0.14
-- Where the first animal of each kind is placed. The count is zero for the
-- first of every species, so a spread derived from it alone stacked the
-- seahorse and the octopus on the same spot. Each kind gets its own offset.
sim.CRITTER_SPAWN_OFFSET = {
    snail = 0.00, crab = 0.18, urchin = 0.34,
    seahorse = 0.00, octopus = 0.44,
}
-- Critters eat on the same clock as fish: EAT_RADIUS, BITE_INTERVAL and the
-- shared reaction. The one critter-only number is the pause after a meal,
-- which is what makes a snail read as slow rather than merely small.
sim.CRITTER_GRAZE = 1.2
-- A pellet stops sinking here, on the sand. The sand band's floor sits just
-- below it so a standing critter is inside reach of a settled pellet.
sim.FOOD_SETTLE_Y = 0.84

-- Saturated tropical palette, closer to the reference tank's neon fish than
-- the muted pastels the first pass used.
sim.COLORS = { 0xF59E0B, 0x38BDF8, 0x22D3A6, 0xA3E635, 0xF472B6, 0x8B7CF6 }
sim.FORMS = { "classic", "slender", "bulbous" }
sim.GOALS = {
    "seek_food", "follow_friend", "inspect_reef", "visit_bubbles",
    "explore", "rest", "dart_play",
}

sim.SHOP = {
    { id = "plant", price = 40, kind = "decor" },
    { id = "snail", price = 80, kind = "critter" },
    { id = "coral", price = 100, kind = "decor" },
    { id = "castle", price = 100, kind = "decor" },
    { id = "urchin", price = 120, kind = "critter" },
    { id = "crab", price = 140, kind = "critter" },
    { id = "seahorse", price = 160, kind = "critter" },
    { id = "octopus", price = 180, kind = "critter" },
    { id = "fish", price = 200, kind = "fish" },
    { id = "rock", price = 100, kind = "decor" },
}

-- Creative mode lives on the tank (`tank.creative`), driven by a settings
-- toggle: purchases are free, prices render as ∞, and setup unlocks the whole
-- non-fish roster. Persisted with the save; the flag belongs to the tank, not
-- to this module, so sim.buy reads it per call.

local function clamp(value, low, high)
    if value < low then return low end
    if value > high then return high end
    return value
end

local function finite(value, fallback)
    value = tonumber(value)
    if value == nil or value ~= value or value == math.huge
        or value == -math.huge then
        return fallback
    end
    return value
end

local function angleDelta(from, to)
    local d = (to - from) % (math.pi * 2)
    if d > math.pi then d = d - math.pi * 2 end
    return d
end

function sim.stageFor(age)
    if age >= sim.STAGE_ELDER then return 4 end
    if age >= sim.STAGE_ADULT then return 3 end
    if age >= sim.STAGE_JUV then return 2 end
    return 1
end

function sim.stageScale(stage)
    if stage >= 4 then return 1.08 end
    if stage == 3 then return 1.0 end
    if stage == 2 then return 0.85 end
    return 0.72
end

function sim.newFish(r)
    local f = {
        x = rng.range(r, 0.25, 0.75),
        y = rng.range(r, 0.3, 0.65),
        heading = rng.chance(r, 0.5) and 0 or math.pi,
        speed = rng.range(r, 0.05, 0.09),
        hunger = rng.range(r, 7.5, 9.5),
        energy = rng.range(r, 5, 9),
        stress = rng.range(r, 0, 2),
        curiosity = rng.range(r, 4, 8),
        bold = rng.range(r, 0.2, 0.9),
        social = rng.range(r, 0.2, 0.9),
        trust = rng.int(r, 2, 5),
        stage = 1,
        age = 0,
        goal = "explore",
        goalAge = 0,
        phase = rng.range(r, 0, math.pi * 2),
        color = rng.pick(r, sim.COLORS),
        form = rng.int(r, 1, 3),
        mark = rng.int(r, 1, 4),
        fin = rng.int(r, 1, 3),
        petCooldown = 0,
        starveT = 0,
        trustPaid = false,
        excite = 0,
        grow = 0,
        growHold = 0,
        bump = 0,
        exploreX = rng.range(r, 0.15, 0.85),
        exploreY = rng.range(r, 0.25, 0.7),
        -- Every animal carries its own band and spacing radius, so move() and
        -- retarget() never need to know what kind they are moving.
        band = sim.BAND_WATER,
        spacing = sim.SEPARATION,
    }
    return f
end

function sim.newTank(seed)
    local r = rng.new(seed)
    local tank = {
        rng = r,
        t = 0,
        sd = sim.SD_START,
        fish = {},
        food = {},
        bubbles = {},
        unlocks = {},
        -- How many of each shop item the tank holds. `unlocks[id]` stays as the
        -- derived "count > 0" flag every renderer already reads; `counts` is the
        -- source of truth so the shop can add and remove. A tank with no
        -- `counts` entry is treated as 0 for critters and 1 for decor, which is
        -- what a save written before counts existed meant.
        counts = {},
        -- Creative mode: free purchases and ∞ prices. Driven by the settings
        -- toggle, persisted with the save; false for a fresh tank.
        creative = false,
        -- Sim seconds accumulated toward the next coin. Rolls over rather than
        -- resetting, so a 16x step does not lose the remainder.
        sdClock = 0,
        lastSeen = 0,
        -- Bumped whenever the food list changes, so a cached nearest-pellet
        -- answer is dropped the moment it could point at a pellet that is gone.
        foodRev = 0,
        events = {},
        -- Every critter is a live animal with the same state shape, so one
        -- tick moves all of them. `kind` is the shop id and the unlock key.
        --
        -- The list starts empty and only ever holds animals the tank owns:
        -- `counts[id]` is the source of truth and `addCritter` is the only way
        -- in. It used to be a fixed pool with one slot per kind, which meant
        -- buying a snail pushed a second snail next to the dormant one and the
        -- renderer drew both -- two snails for one purchase, and no way to tell
        -- which was real.
        critters = {},
        -- Rebuilt by syncUnlocks: fish first, then critters. One list, one tick.
        animals = {},
    }
    tank.fish[1] = sim.newFish(r)
    tank.fish[2] = sim.newFish(r)
    -- Two independent random spawns land within the separation radius (0.28)
    -- about two thirds of the time, so the first frame shows one fish. Start
    -- them on opposite sides of the open lane instead.
    tank.fish[1].x = rng.range(r, 0.22, 0.34)
    tank.fish[2].x = rng.range(r, 0.66, 0.78)
    if tank.fish[2].y < tank.fish[1].y + 0.10 then
        tank.fish[2].y = math.min(0.62, tank.fish[1].y + 0.12)
    end
    for index = 1, 6 do
        tank.bubbles[index] = {
            x = rng.range(r, 0.1, 0.9),
            y = rng.range(r, 0.2, 0.9),
            r = rng.range(r, 0.004, 0.010),
            vy = rng.range(r, 0.04, 0.09),
        }
    end
    syncUnlocks(tank)
    return tank
end

-- Food is food. There is no water/sand split any more: a pellet is a pellet,
-- whatever depth it has drifted to, and every animal in the tank wants it.
-- The old split (fish take the water, the snail takes the sand) existed only
-- because the fish were 16-34x faster and starved the snail; the fix was a
-- fair contest, not a partition.
-- Nearest pellet, cached on the fish.
--
-- Two things made the old shape expensive: chooseGoal scanned for the nearest
-- pellet when it only needs to know *whether* any exists, and targetFor and eat
-- each scanned again. On a full tank (24 pellets) that was three O(n) passes per
-- fish per step, and a long feed run blew the widget instruction quota.
--
-- Now chooseGoal reads #tank.food (O(1)), and this helper is the single scan,
-- throttled by FOOD_SCAN_GAP and invalidated the instant the food list changes
-- (tank.foodRev), so fresh food is noticed on the very next step. It returns the
-- index too, so eat() does not have to search for the pellet it just reached.
--
-- A pellet the animal cannot reach is not food. The band is the animal's own,
-- so a snail simply does not see a flake still sinking in mid-water -- it waits
-- for it to land -- and a fish sees everything. That one filter is the whole
-- of the "floor vs water" behaviour; nothing above it knows about bands.
local function foodNearFor(f, tank)
    local cached = f.foodIdx and tank.food[f.foodIdx]
    if cached and f.foodRev == tank.foodRev
        and tank.t < (f.foodScanAt or 0) then
        return cached, f.foodIdx
    end
    local band = f.band or sim.BAND_WATER
    local best, bestD, bestIdx
    for index = 1, #tank.food do
        local fd = tank.food[index]
        if fd.y >= band.min - sim.EAT_RADIUS
            and fd.y <= band.max + sim.EAT_RADIUS then
            local dx, dy = fd.x - f.x, fd.y - f.y
            local d = dx * dx + dy * dy
            if not bestD or d < bestD then best, bestD, bestIdx = fd, d, index end
        end
    end
    f.foodIdx = bestIdx
    f.foodRev = tank.foodRev
    f.foodScanAt = tank.t + sim.FOOD_SCAN_GAP
    return best, bestIdx
end

local function nearestFish(tank, f)
    local best, bestD
    local list = tank.animals or tank.fish
    for index = 1, #list do
        local other = list[index]
        if other ~= f then
            local dx, dy = other.x - f.x, other.y - f.y
            local d = dx * dx + dy * dy
            if not bestD or d < bestD then best, bestD = other, d end
        end
    end
    return best
end

function sim.chooseGoal(f, tank, night)
    local r = tank.rng
    -- Whether food this animal can reach exists. That is the one throttled
    -- scan (foodNearFor), not a separate one: for a fish it is every pellet,
    -- for a snail only the ones inside the sand band.
    local reachable = foodNearFor(f, tank) ~= nil

    -- No cooldown, no hunger gate: any reachable pellet is the top goal. The
    -- only thing that outranks food is being too exhausted to swim to it.
    if reachable and f.energy > 0.2 then
        return "seek_food"
    end
    if f.energy < 2.5 or f.stress > 7.5 then
        return "rest"
    end
    -- Hysteresis under the stress rest. Resting drops stress at STRESS_DOWN
    -- (0.006/s) and swimming raises it at STRESS_HUNGRY (0.004/s), so a fish
    -- parked exactly on 7.5 sat down, dipped under the line on the next step,
    -- stood up, and was over it again in two more. Measured on a starving
    -- tank: twelve stand-up/sit-down cycles in twenty-four seconds, which read
    -- as twitching rather than resting. A fish already down now stays down
    -- until the stress has genuinely come off.
    if f.goal == "rest" and f.stress > sim.STRESS_REST_EXIT then
        return "rest"
    end
    -- Night rest. This used to require hunger < 5, which cannot happen: the
    -- tank floors hunger at 7.5 so the fish stay hungry. The condition is now
    -- about the fish being tired, which is what the branch was reaching for.
    -- A fish already resting stays down until its energy recovers, otherwise
    -- the 50% roll would flip it in and out of rest every step.
    if night and f.goal == "rest" and f.energy < 6.5 then
        return "rest"
    end
    if night and f.energy < 6 and rng.chance(r, 0.5) then
        return "rest"
    end
    -- The nearest neighbour is only consulted by this one branch, and it is
    -- an O(n) walk per animal per step. Computed here, on the two conditions
    -- that can reach it, rather than at the top of the function for everyone.
    if f.social > 0.62 and rng.chance(r, 0.36) then
        local friend = nearestFish(tank, f)
        local far = friend
            and ((friend.x - f.x) ^ 2 + (friend.y - f.y) ^ 2) > 0.0324
        if far then return "follow_friend" end
    end
    if f.curiosity > 6 and rng.chance(r, 0.32) then
        if rng.chance(r, 0.5) then return "inspect_reef" end
        return "visit_bubbles"
    end
    if f.bold > 0.75 and f.energy > 6 and rng.chance(r, 0.2) then
        return "dart_play"
    end
    if f.goalAge > 5.2 + rng.next(r) * 4.8 then
        return "explore"
    end
    -- A fish that finished a burst must not keep "seek_food" as its held goal:
    -- targetFor would fall back to a fixed point and the fish would park there
    -- until the next pellet. With the food gone, wandering is the honest goal.
    if f.goal == "seek_food" then return "explore" end
    return f.goal
end

-- Speed multiplier for a chase: 1 beside the pellet, rising to 1 + CHASE_K at
-- CHASE_FAR. Smoothstep, so the pickup accelerates instead of snapping.
function sim.chasePace(dist)
    dist = tonumber(dist) or 0
    if dist <= sim.CHASE_NEAR then return 1 end
    if dist >= sim.CHASE_FAR then return 1 + sim.CHASE_K end
    local u = (dist - sim.CHASE_NEAR) / (sim.CHASE_FAR - sim.CHASE_NEAR)
    return 1 + sim.CHASE_K * u * u * (3 - 2 * u)
end

-- Every ambient target is drawn inside the animal's own band, so a snail
-- never picks a resting spot in mid-water it can never reach.
local function retarget(f, tank)
    local r = tank.rng
    local band = f.band or sim.BAND_WATER
    local lo, hi = band.min, band.max
    local span = hi - lo
    if f.goal == "visit_bubbles" then
        f.bubbleX = rng.range(r, 0.2, 0.8)
        f.bubbleY = rng.range(r, lo, lo + span * 0.45)
    elseif f.goal == "rest" then
        f.restX = rng.range(r, 0.12, 0.88)
        f.restY = rng.range(r, lo + span * 0.6, hi)
    elseif f.goal == "dart_play" then
        f.dartX = rng.range(r, 0.1, 0.9)
        f.dartY = rng.range(r, lo, lo + span * 0.5)
    elseif f.goal == "explore" then
        f.exploreX = rng.range(r, 0.12, 0.88)
        f.exploreY = rng.range(r, lo, hi)
    end
end

local function targetFor(f, tank)
    local goal = f.goal
    if goal == "seek_food" then
        local fd = foodNearFor(f, tank)
        if fd then return fd.x, fd.y end
        return 0.5, 0.35
    elseif goal == "follow_friend" then
        local other = nearestFish(tank, f)
        if other then return other.x, other.y end
        return 0.5, 0.5
    elseif goal == "inspect_reef" then
        local bx = (f.x < 0.5) and 0.18 or 0.82
        -- Every ambient target is inside the animal's own band. This one was
        -- hard-coded around y = 0.78 while BAND_SAND starts at 0.80, so a
        -- floor critter picked the reef and then slid along the band edge
        -- forever, never arriving.
        local band = f.band or sim.BAND_WATER
        return bx + math.sin(tank.t * 0.25 + f.phase) * 0.035,
            clamp(0.78 + math.cos(tank.t * 0.2 + f.phase) * 0.02,
                band.min, band.max)
    elseif goal == "visit_bubbles" then
        local bx = f.bubbleX or 0.5
        local by = f.bubbleY or 0.3
        return bx + math.sin(tank.t * 0.3 + f.phase * 2) * 0.03,
            by + math.cos(tank.t * 0.25 + f.phase) * 0.02
    elseif goal == "rest" then
        return f.restX or 0.3, f.restY or 0.8
    elseif goal == "dart_play" then
        return f.dartX or 0.7, f.dartY or 0.3
    end
    return f.exploreX or 0.5, f.exploreY or 0.5
end

local function eat(f, tank, dt)
    -- One pellet per bite. A fish that has just bitten waits BITE_INTERVAL
    -- before the next one, so a cluster of flakes is chewed through over a
    -- couple of seconds instead of being deleted in one frame. The previous
    -- loop took every pellet inside the radius on the first frame: four flakes
    -- vanished in 0.19 s and the tank looked like the food had never landed.
    if (f.graze or 0) > 0 then
        f.graze = math.max(0, f.graze - dt)
        return false
    end
    if (f.biteWait or 0) > 0 then
        f.biteWait = math.max(0, f.biteWait - dt)
        return false
    end
    local radius = sim.EAT_RADIUS
        + math.min(sim.EAT_REACH_GROW, (f.grow or 0) * 0.05)
    -- Reuse the pellet targetFor already picked instead of scanning again. The
    -- fish has just moved toward it, so this is the one it is reaching for; a
    -- fresh scan here doubled the per-step cost, and a full tank (24 pellets)
    -- blew the widget instruction quota in a long run.
    local fd, fdIdx = foodNearFor(f, tank)
    if not fd then return false end
    local dx, dy = fd.x - f.x, fd.y - f.y
    if dx * dx + dy * dy >= radius * radius then return false end
    if tank.food[fdIdx] == fd then
        table.remove(tank.food, fdIdx)
    else
        for index = 1, #tank.food do
            if tank.food[index] == fd then
                table.remove(tank.food, index)
                break
            end
        end
    end
    -- The pellet just eaten is gone; bump the revision so every animal rescans.
    f.foodIdx = nil
    tank.foodRev = (tank.foodRev or 0) + 1
    f.hunger = math.max(sim.HUNGER_FLOOR, f.hunger - 4)
    f.energy = math.min(10, f.energy + 0.6)
    f.curiosity = math.min(10, f.curiosity + 0.5)
    -- The reaction: one shared call, so a fish and a critter react identically.
    sim.reactToMeal(f)
    -- A critter lingers over its meal; this is the one critter-only number.
    -- It replaces the generic bite wait rather than running after it -- the
    -- graze gate is checked first in eat(), so leaving biteWait set made the
    -- two waits serial (1.75 s) instead of the 1.2 s CRITTER_GRAZE names.
    if f.grazeTime then
        f.graze = f.grazeTime
        f.biteWait = 0
    end
    return true
end

local function move(f, tank, dt, night)
    local tx, ty = targetFor(f, tank)
    local dx, dy = tx - f.x, ty - f.y
    local dist = math.sqrt(dx * dx + dy * dy)
    local remaining = dist
    local speed = f.speed
    if f.goal == "rest" then
        speed = 0.03
    elseif f.goal == "dart_play" then
        speed = 0.20
    elseif f.goal == "seek_food" then
        speed = sim.CHASE_SPEED * sim.chasePace(dist)
    elseif f.goal == "follow_friend" then
        speed = f.speed * 1.2
    end
    if night and f.goal ~= "seek_food" then speed = speed * 0.55 end

    if dist > 0.012 then
        local step = math.min(speed * dt, dist)
        f.x = f.x + dx / dist * step
        f.y = f.y + dy / dist * step
        remaining = dist - step
        local want = math.atan(dy, dx)
        -- Chasing turns harder than cruising: a pellet behind the fish should
        -- be a swing round, not a long arc.
        local turn = f.goal == "seek_food" and sim.CHASE_TURN or 4
        f.heading = f.heading + angleDelta(f.heading, want)
            * math.min(1, dt * turn)
    end

    -- Face is a mirror, pitch a clamped rotation: no in-plane roll.
    local faceTarget = (math.abs(dx) > 0.01) and (dx > 0 and 1 or -1)
        or (f.face or 1)
    local pmax = (f.goal == "dart_play") and 0.96 or 0.61
    local wantPitch = clamp(math.atan(dy, math.abs(dx) + 1e-6), -pmax, pmax)
    f.pitch = (f.pitch or 0) + (wantPitch - (f.pitch or 0))
        * math.min(1, dt * 8)
    f.face = faceTarget

    -- Re-pick an ambient target once it has been reached; the cooldown keeps
    -- a random point under the fish from rerolling every frame. `remaining`
    -- counts arrival inside this step, before the separation push.
    if remaining <= 0.012 and tank.t >= (f.retargetAt or 0)
        and (f.goal == "explore" or f.goal == "visit_bubbles"
            or f.goal == "dart_play") then
        retarget(f, tank)
        f.retargetAt = tank.t + 0.8
    end

    -- The band is the animal's own. A fish gets the whole water column; a
    -- floor critter is clamped to the sand. Everything else in this function
    -- is identical for both. Separation is not here: it is one pass over the
    -- whole tank per step (see separate), so each pair is visited once.
    --
    -- The clamp is the movement rule and nothing else: it does not touch the
    -- swell. A floor animal rests exactly on its band's top edge, so a clamp
    -- that also armed the impact scar re-armed it every frame and the animal
    -- wore a permanent white scar. The scar is armed on the transition into
    -- the wall, once, and only for an animal that is currently swollen.
    local band = f.band or sim.BAND_WATER
    local hit = false
    if f.x < 0.05 then f.x = 0.05; hit = true
    elseif f.x > 0.95 then f.x = 0.95; hit = true end
    if f.y < band.min then f.y = band.min; hit = true
    elseif f.y > band.max then f.y = band.max; hit = true end
    if hit and not f.atWall and (f.grow or 0) > 0.02 then
        f.bump = 0.4
    end
    f.atWall = hit
    f.phase = f.phase + dt * (2.4 + speed * 12)
        * (1 + 1.6 * (f.excite or 0))
end

-- One pass over every pair, run once per step instead of once per animal.
-- The radius is the smaller of the two animals' own, so the push is
-- symmetric and a small critter keeps its small radius next to a fish. Each
-- side takes half the correction, so the pair meets in the middle.
local function separate(tank, dt)
    local list = tank.animals or tank.fish
    local n = #list
    for i = 1, n do
        local a = list[i]
        for j = i + 1, n do
            local b = list[j]
            local minD = math.min(a.spacing or sim.SEPARATION,
                b.spacing or sim.SEPARATION)
            local dx, dy = b.x - a.x, b.y - a.y
            local d2 = dx * dx + dy * dy
            if d2 < minD * minD then
                if d2 > 0.000001 then
                    local d = math.sqrt(d2)
                    -- The push rate is 12/s rather than 8/s so a pair that is
                    -- actively swimming into each other still separates fully
                    -- within one 0.1 s step (0.1 * 12 = 1.0): at 8 the pair
                    -- settled about six thousandths short of the spacing while
                    -- both chased the same pellet. At 60 fps the rate is 0.2 per
                    -- frame, which is still a smooth push, not a snap.
                    local push = (minD - d) * math.min(1, dt * 12)
                    local ux, uy = dx / d * push, dy / d * push
                    -- Each side takes half, unless its band would clamp that
                    -- half away -- then the other side takes the whole push, so
                    -- a fish hovering over a snail on the sand does not leave
                    -- the pair inside minD and re-push every step.
                    local function clampTo(animal, px, py)
                        local band = animal.band or sim.BAND_WATER
                        return clamp(px, 0.05, 0.95), clamp(py, band.min, band.max)
                    end
                    local ax, ay = clampTo(a, a.x - ux * 0.5, a.y - uy * 0.5)
                    local bx, by = clampTo(b, b.x + ux * 0.5, b.y + uy * 0.5)
                    local aMoved = math.abs(ax - a.x) + math.abs(ay - a.y)
                    local bMoved = math.abs(bx - b.x) + math.abs(by - b.y)
                    local half = math.abs(ux) + math.abs(uy)
                    -- "Fully absorbed" means the two bands ate essentially the
                    -- whole correction, not merely some of it. The threshold is
                    -- a tenth of the ideal total, so an ordinary push (each side
                    -- moving its half) never takes the sideways path and two
                    -- water critters keep resolving along the pair's axis.
                    if half > 0 and aMoved + bMoved < half * 0.1 then
                        -- Two sand critters at the same x are the case: the sand
                        -- band is only 0.10 tall and the critter spacing is
                        -- 0.14, so a purely vertical correction is impossible
                        -- and the pair would stay overlapped forever, re-pushing
                        -- every step. Push the remainder sideways instead.
                        local residual = (minD - d) * math.min(1, dt * 8) * 0.5
                        local direction = (a.x <= b.x) and 1 or -1
                        ax, ay = clampTo(a, a.x - residual * direction, a.y)
                        bx, by = clampTo(b, b.x + residual * direction, b.y)
                    elseif aMoved < half * 0.5 then
                        bx, by = clampTo(b, b.x + ux, b.y + uy)
                    elseif bMoved < half * 0.5 then
                        ax, ay = clampTo(a, a.x - ux, a.y - uy)
                    end
                    a.x, a.y = ax, ay
                    b.x, b.y = bx, by
                else
                    -- Exactly coincident: nudge apart along x by index parity.
                    a.x = a.x - 0.005
                    b.x = b.x + 0.005
                end
            end
        end
    end
end

function sim.step(tank, dt, options)
    dt = clamp(finite(dt, 0), 0, 1)
    if dt <= 0 then return end
    local night = options and options.night or false
    local realDt = options and options.realDt or dt
    tank.t = tank.t + dt

    -- `animals` is a derived list. syncUnlocks rebuilds it on every add and
    -- remove, but `tank.fish` is a plain array and anything that assigns to it
    -- directly (a test fixture, the save loader) leaves the old animals in
    -- place -- a sold fish would keep swimming. The check compares the whole
    -- list, not just its length and endpoints: a same-length replacement in the
    -- middle (fish[2] swapped for a new object) slipped past the endpoint test
    -- and the old fish kept ticking.
    local animals = tank.animals
    local nf, nc = #tank.fish, #tank.critters
    local stale = not animals or #animals ~= nf + nc
    if not stale then
        for index = 1, nf do
            if animals[index] ~= tank.fish[index] then stale = true; break end
        end
    end
    if not stale then
        for index = 1, nc do
            if animals[nf + index] ~= tank.critters[index] then
                stale = true
                break
            end
        end
    end
    if stale then syncUnlocks(tank) end

    -- The income clock. One coin per SD_PERIOD of sim time, independent of
    -- whether anything was eaten: the tank earns by existing. The remainder
    -- carries over, so a large dt pays every full period it covered instead of
    -- rounding the fraction away.
    tank.sdClock = (tank.sdClock or 0) + dt
    while tank.sdClock >= sim.SD_PERIOD do
        tank.sdClock = tank.sdClock - sim.SD_PERIOD
        tank.sd = tank.sd + sim.SD_MEAL
    end

    for index = #tank.food, 1, -1 do
        local fd = tank.food[index]
        local drift = (fd.vx or 0) + math.sin(tank.t * 2.1 + (fd.phase or 0))
            * (fd.wobble or 0)
        fd.x = clamp(fd.x + drift * dt, 0.03, 0.97)
        fd.y = fd.y + (fd.vy or sim.FOOD_SINK) * dt
        if fd.y > sim.FOOD_SETTLE_Y then fd.y = sim.FOOD_SETTLE_Y end
        -- The pellet's clock runs in real time, not sim time. At 16x a
        -- sim-second lifetime expired in under four real seconds, so food
        -- vanished almost the moment it was dropped.
        fd.life = fd.life - realDt
        if fd.life <= 0 then
            table.remove(tank.food, index)
            tank.foodRev = (tank.foodRev or 0) + 1
        end
    end

    if #tank.bubbles < sim.MAX_BUBBLE and rng.chance(tank.rng, dt * 0.7) then
        tank.bubbles[#tank.bubbles + 1] = {
            x = rng.range(tank.rng, 0.1, 0.9),
            y = 1.0,
            r = rng.range(tank.rng, 0.004, 0.010),
            vy = rng.range(tank.rng, 0.04, 0.09),
        }
    end
    for index = #tank.bubbles, 1, -1 do
        local bubble = tank.bubbles[index]
        bubble.y = bubble.y - bubble.vy * dt
        if bubble.y < 0.04 then table.remove(tank.bubbles, index) end
    end

    -- One tick, one list, one order of operations. Every animal in the tank is
    -- in `tank.animals`: fish first, then critters. Each one runs the same
    -- hunger / energy / goal / move / eat sequence with the same constants; a
    -- critter is a fish whose band is the sand and whose speed is slower.
    -- Nothing below reads `f.kind` to decide behaviour -- only the tables the
    -- critter was built with (band, speed, spacing) differ.
    for index = 1, #tank.animals do
        local f = tank.animals[index]
        f.goalAge = f.goalAge + dt
        -- Swell and excitement, on the shared clock every animal uses.
        sim.relaxMeal(f, realDt)
        if f.bump and f.bump > 0 then
            f.bump = math.max(0, f.bump - realDt * 2)
        end

        local hungerRate = sim.HUNGER_PER_S
        if f.bold > 0.6 then hungerRate = hungerRate + sim.HUNGER_BOLD_PER_S end
        if f.goal == "dart_play" then hungerRate = hungerRate + sim.HUNGER_DART_PER_S end
        f.hunger = math.min(10, f.hunger + hungerRate * dt)

        if f.goal == "rest" then
            f.energy = math.min(10, f.energy + sim.ENERGY_REST * dt)
            f.stress = math.max(0, f.stress - sim.STRESS_DOWN * dt)
        else
            f.energy = math.max(0, f.energy - sim.ENERGY_DRAIN * dt)
            local stressRate = f.hunger > 8 and sim.STRESS_HUNGRY or sim.STRESS_UP
            f.stress = math.min(10, f.stress + stressRate * dt)
        end
        f.curiosity = clamp(f.curiosity + sim.CURIO_UP * dt, 0, 10)
        if f.goal == "inspect_reef" or f.goal == "visit_bubbles" then
            f.curiosity = math.max(0, f.curiosity - 0.02 * dt)
        end

        local goal = sim.chooseGoal(f, tank, night)
        -- A pellet is an interrupt, not a suggestion. The 2.5 s goal hold used
        -- to make an animal ignore fresh food until its current goal aged out,
        -- which read as "it did not notice".
        --
        -- seek_food is excluded from the hold on both sides. Once the last
        -- pellet is gone there is no target to hold on to -- targetFor falls
        -- back to a fixed point, and the animal parked there for the rest of
        -- the hold, which looked like it had stopped swimming after a meal.
        local keep = f.goalAge < sim.GOAL_KEEP and f.goal ~= "rest"
            and f.goal ~= "seek_food" and goal ~= "seek_food"
        if goal ~= f.goal and not keep then
            f.goal = goal
            f.goalAge = 0
            retarget(f, tank)
        end

        move(f, tank, dt, night)
        eat(f, tank, dt)

        -- Only a fish grows through stages and can starve its trust away.
        -- Critters have no stage and no trust bar; they still get hungry and
        -- still rest, which is what makes them read as animals.
        if not f.kind or f.kind == "fish" then
            local growth = night and sim.NIGHT_GROWTH or 1
            f.age = f.age + dt * growth
            local stage = sim.stageFor(f.age)
            if stage > f.stage then
                f.stage = stage
                tank.sd = tank.sd + sim.stagePay(stage)
                tank.events[#tank.events + 1] = {
                    kind = "stage", stage = stage, at = tank.t,
                }
            end

            if f.hunger >= 8.5 and not night then
                f.starveT = f.starveT + dt
                if f.starveT >= 1200 then
                    f.starveT = 0
                    if f.trust > 2 then f.trust = f.trust - 1 end
                end
            else
                f.starveT = 0
            end
        end
    end

    -- Separation after every animal has moved, then the clamp again so a
    -- push never puts a floor critter outside the sand.
    separate(tank, dt)
    for index = 1, #tank.animals do
        local f = tank.animals[index]
        local band = f.band or sim.BAND_WATER
        -- A separation push that lands an animal outside its band is not a
        -- collision with the glass, so this pass re-clamps without hitGlass:
        -- a fish crowded by another fish must not lose a swell it never grew
        -- into a wall.
        f.x = clamp(f.x, 0.05, 0.95)
        f.y = clamp(f.y, band.min, band.max)
    end
end

function sim.feed(tank, x, y)
    if #tank.food >= sim.MAX_FOOD then return false, "full" end
    x = clamp(finite(x, 0.5), 0.05, 0.95)
    y = clamp(finite(y, 0.2), 0.08, 0.80)
    local r = tank.rng
    local count = rng.int(r, 3, 5)
    local spawned = 0
    for index = 1, count do
        if #tank.food >= sim.MAX_FOOD then break end
        local spread = rng.range(r, 0.018, 0.06)
        local angle = rng.range(r, 0, math.pi * 2)
        tank.food[#tank.food + 1] = {
            x = clamp(x + math.cos(angle) * spread, 0.04, 0.96),
            y = clamp(y + math.sin(angle) * spread * 0.55, 0.08, 0.82),
            vx = rng.range(r, -0.012, 0.012),
            vy = rng.range(r, 0.012, 0.032),
            wobble = rng.range(r, 0.004, 0.011),
            phase = rng.range(r, 0, math.pi * 2),
            size = rng.range(r, 0.7, 1.3),
            life = sim.FOOD_LIFE + rng.range(r, -8, 8),
        }
        spawned = spawned + 1
    end
    if spawned > 0 then tank.foodRev = (tank.foodRev or 0) + 1 end
    return spawned > 0
end

function sim.pet(tank, index)
    local f = tank.fish[index]
    if not f then return false, "none" end
    if tank.t < f.petCooldown then return false, "cooldown" end
    f.petCooldown = tank.t + sim.PET_COOLDOWN
    f.trust = math.min(10, f.trust + 0.5)
    f.stress = math.max(0, f.stress - 1.2)
    if f.trust >= 10 and not f.trustPaid then
        f.trustPaid = true
        tank.sd = tank.sd + sim.SD_TRUST
        tank.events[#tank.events + 1] = { kind = "trust", at = tank.t }
    end
    f.goal = f.bold > 0.5 and "dart_play" or "rest"
    f.goalAge = 0
    retarget(f, tank)
    return true
end

-- How many of an item the tank holds. `counts[id]` is the one number the shop
-- moves: a fish is counted by `#tank.fish`, and decor and critters both live
-- in `counts`. There is no per-item cap. Every row of the shop can be added to without
-- limit, so `itemCap` reports a sentinel that always compares greater than any
-- count; the display then prints the bare count instead of "n/cap".
sim.UNLIMITED = math.huge
-- What selling an animal back pays, as a fraction of its price. The shop is not
-- a bank: this is a part-refund for a change of mind, not a way to farm coins.
sim.SELL_RATIO = 0.5

function sim.itemCount(tank, id)
    local item = sim.shopItem(id)
    if not item then return 0 end
    if item.kind == "fish" then return #tank.fish end
    -- `counts` is the source of truth for decor and critters alike. Decor used
    -- to be a bare boolean (`unlocks[id]`), so three rocks still reported one
    -- and the shop's count column never moved past 1.
    local counts = tank.counts
    if counts and counts[id] then return counts[id] end
    -- A save from before counts existed: an unlock meant exactly one.
    return tank.unlocks[id] and 1 or 0
end

-- No purchase cap: every item can be bought without limit. `itemCap` returns a
-- sentinel that always compares greater than any count, so an existing
-- `count >= itemCap(id)` guard stays false, and the shop prints the bare count
-- rather than "n/cap". Nothing in `main.lua` calls these two -- they are the
-- machine-readable form of the rule, kept because `sim_test` asserts it, not
-- because a display site consults them.
--
-- Note the cap that does exist is on *drawing*, not on owning: the renderer
-- stops at `sim.DECOR_DRAW_CAP` copies per kind so a save carrying 999 of each
-- cannot cross the host's per-callback execution quota.
function sim.itemCap(id)
    if not sim.shopItem(id) then return 0 end
    return sim.UNLIMITED
end

function sim.isUnlimited(cap)
    return cap == sim.UNLIMITED
end

-- Rebuild every derived list from the two sources of truth, `tank.fish` and
-- `tank.critters`. `unlocks` is what the renderers gate on; `animals` is the
-- single list the tick walks, fish first then critters. Rebuilding both here,
-- after every add or remove, is what keeps them from drifting apart -- the
-- previous version patched `unlocks` in three places and the lists in two.
-- Assigned rather than declared: newTank calls it, and it is declared above.
syncUnlocks = function(tank)
    local counts = tank.counts or {}
    tank.counts = counts
    for index = 1, #sim.SHOP do
        local id = sim.SHOP[index].id
        local kind = sim.SHOP[index].kind
        if kind == "decor" then
            if (counts[id] or 0) > 0 then
                tank.unlocks[id] = true
            else
                tank.unlocks[id] = nil
            end
        elseif kind == "critter" then
            if (counts[id] or 0) > 0 then
                tank.unlocks[id] = true
            else
                tank.unlocks[id] = nil
            end
        end
    end
    local animals = {}
    for index = 1, #tank.fish do animals[#animals + 1] = tank.fish[index] end
    for index = 1, #tank.critters do
        animals[#animals + 1] = tank.critters[index]
    end
    tank.animals = animals
end
sim.syncUnlocks = syncUnlocks

-- Add one animal of a kind. It is built with exactly the same state a fish
-- has -- hunger, energy, stress, curiosity, a goal, a cached pellet -- because
-- it runs through the same tick. The three tables that differ per kind are
-- its band (where it may go), its speed and its spacing radius. Nothing else
-- about it is special.
--
-- `deferSync` exists for the loader. `syncUnlocks` rebuilds `tank.animals`,
-- which is O(n), and this used to call it on every add -- so restoring a save
-- with N critters cost N rebuilds of an N-long list. Measured against the
-- host's per-callback quota, that path died between 400 and 800 critters, long
-- before a single frame was drawn: the card went blank on load, which is the
-- worst place for it. A batch caller passes true and calls `sim.syncUnlocks`
-- once at the end; a single purchase leaves it off and pays one rebuild.
function sim.addCritter(tank, kind, deferSync)
    local r = tank.rng
    local band = sim.CRITTER_BAND[kind] or sim.BAND_WATER
    -- Spawn spread. Within a kind it is the count; across kinds it is a
    -- per-kind offset, because the count is 0 for the first of every species --
    -- which put the seahorse and the octopus both at x=0.15 and made them look
    -- welded together the moment both were bought.
    local slot = sim.itemCount(tank, kind)
    local kindOffset = sim.CRITTER_SPAWN_OFFSET[kind] or 0
    local c = sim.newFish(r)
    c.kind = kind
    c.band = band
    c.spacing = sim.CRITTER_SPACING
    c.grazeTime = sim.CRITTER_GRAZE
    -- Same speed table as the fish (rng 0.05-0.09), slowed a little: a
    -- critter is smaller than a fish, and at the same body-lengths-per-second
    -- it would cross the tank visibly faster than a fish does.
    c.speed = c.speed * 0.55
    -- Copies of one kind spread evenly across the band instead of clustering
    -- at the low end: with no cap the count can be large, and a modulo onto a
    -- 0.45-wide window stacked the fourth and fifth snail on the first two.
    -- The golden-ratio step gives a low-discrepancy spread for any count.
    local spread = ((slot + 1) * 0.6180339887) % 1
    c.x = clamp(0.12 + spread * 0.76 + kindOffset * 0.5, 0.10, 0.90)
    c.y = band.rest
    c.phase = (slot * 1.7 + kindOffset * 6) % 6.28
    c.heading = ((slot + math.floor(kindOffset * 10)) % 2 == 0) and 0 or math.pi
    c.face = c.heading == 0 and 1 or -1
    c.exploreX, c.exploreY = c.x, c.y
    tank.counts[kind] = (tank.counts[kind] or 0) + 1
    tank.critters[#tank.critters + 1] = c
    if not deferSync then syncUnlocks(tank) end
    return c
end

-- Remove one animal of a kind. The last one removes the unlock too, so the
-- renderer stops drawing it.
--
-- `counts` is the authority on what the player owns; `tank.critters` is what
-- exists on screen, and the two can differ: the loader caps how many bodies it
-- constructs (`CRITTER_LIVE_CAP`) while keeping the owned number, so a tank
-- owning 400 snails may hold 256 bodies. A sale always decrements the count and
-- removes a body when one exists -- the first 144 sales of that tank remove
-- nothing visible, the rest remove bodies. Refusing to sell would strand the
-- player with animals they own and cannot get rid of.
function sim.removeCritter(tank, kind)
    local list = tank.critters
    local count = tank.counts[kind] or 0
    if count <= 0 then return false end
    if type(list) == "table" then
        for index = #list, 1, -1 do
            if list[index].kind == kind then
                table.remove(list, index)
                break
            end
        end
    end
    tank.counts[kind] = count - 1
    syncUnlocks(tank)
    return true
end

function sim.shopItem(id)
    for index = 1, #sim.SHOP do
        if sim.SHOP[index].id == id then return sim.SHOP[index] end
    end
    return nil
end

function sim.buy(tank, id)
    local item = sim.shopItem(id)
    if not item then return false, "unknown" end
    -- Nothing is capped: the shop's + button adds another of anything, at the
    -- same price, for as long as the balance lasts.

    -- Creative mode skips the price entirely: nothing is charged, so the
    -- purchase is free and the sand-dollar balance is left untouched.
    if not tank.creative and tank.sd < item.price then
        return false, "poor"
    end
    if not tank.creative then tank.sd = tank.sd - item.price end
    if item.kind == "fish" then
        tank.fish[#tank.fish + 1] = sim.newFish(tank.rng)
    elseif item.kind == "critter" then
        sim.addCritter(tank, id)
    else
        -- Decor is placed scenery, not a live animal, but it still has a
        -- count: N rocks draw N rocks. `syncUnlocks` below derives the flag.
        tank.counts[id] = (tank.counts[id] or 0) + 1
    end
    syncUnlocks(tank)
    tank.events[#tank.events + 1] = { kind = "buy", item = id, at = tank.t }
    return true
end

-- Sell one animal back. Returns the refund, or 0 when there is nothing to sell.
-- Decor cannot be sold: it is scenery, and the price list has no half-decor
-- state to fall back to.
function sim.sell(tank, id)
    local item = sim.shopItem(id)
    if not item then return 0, "unknown" end

    if sim.itemCount(tank, id) <= 0 then return 0, "none" end
    local refund = math.floor(item.price * sim.SELL_RATIO)
    if item.kind == "fish" then
        if #tank.fish <= 1 then return 0, "last" end
        table.remove(tank.fish, #tank.fish)
        -- The sold fish was in tank.animals too; without this it kept ticking
        -- (and could eat a pellet) until the next step's stale-list guard.
        syncUnlocks(tank)
    elseif item.kind == "critter" then
        -- A count without a matching critter means the two books have already
        -- drifted; paying a refund for a removal that did not happen would let
        -- that drift mint sand dollars.
        if not sim.removeCritter(tank, id) then return 0, "none" end
    else
        -- Decor is placed scenery, not a live animal: it has a count but no
        -- entry in `critters`, so the sale is a count decrement plus the
        -- derived-list rebuild that clears the unlock at zero.
        tank.counts[id] = math.max(0, (tank.counts[id] or 1) - 1)
        syncUnlocks(tank)
    end
    tank.sd = tank.sd + refund
    tank.events[#tank.events + 1] = { kind = "sell", item = id, at = tank.t }
    return refund
end

function sim.advanceOffline(tank, seconds)
    seconds = clamp(finite(seconds, 0), 0, sim.OFFLINE_CAP)
    if seconds <= 0 then return 0 end
    -- Offline time earns at the same rate as online time. The coin clock is
    -- time-based, so an eight-hour absence is eight hours of coins; leaving it
    -- out would make closing the widget the way to lose income.
    tank.sdClock = (tank.sdClock or 0) + seconds
    while tank.sdClock >= sim.SD_PERIOD do
        tank.sdClock = tank.sdClock - sim.SD_PERIOD
        tank.sd = tank.sd + sim.SD_MEAL
    end
    for index = 1, #tank.fish do
        local f = tank.fish[index]
        f.hunger = math.min(10, f.hunger + sim.HUNGER_PER_S * seconds)
        -- Offline time is not all night. A day runs 1.0 growth for 15 h and
        -- NIGHT_GROWTH for 9 h (22:00-07:00), so the weighted factor is
        -- (15 + 9 * 0.25) / 24. Before this, coming back after eight daytime
        -- hours grew the fish as if only two had passed.
        f.age = f.age + seconds * sim.OFFLINE_GROWTH
        -- Pay every stage crossed, not just the last one. Online growth can
        -- only step one stage at a time (dt clamped to 1 s), so a fish that
        -- reached elder online collected 5 + 10 + 25. An offline jump from fry
        -- to elder paid only 25 -- fifteen coins short of "the same rate".
        --
        -- The stage only ever rises, matching step(): a hand-edited save whose
        -- `stage` is ahead of `stageFor(age)` is not silently downgraded.
        local reached = sim.stageFor(f.age)
        if reached > f.stage then
            for level = f.stage + 1, reached do
                tank.sd = tank.sd + sim.stagePay(level)
            end
            tank.events[#tank.events + 1] = {
                kind = "stage", stage = reached, at = tank.t, offline = true,
            }
            f.stage = reached
        end
        f.energy = math.min(10, f.energy + 0.0008 * seconds)
    end
    -- Critters are animals too. Offline time only walked tank.fish, so coming
    -- back after a day left every snail, crab and seahorse exactly as hungry
    -- and as tired as when the desktop was closed, while the fish beside them
    -- had all gone hungry. They have no stage and no trust, so this is the
    -- hunger/energy half of step() only.
    for index = 1, #tank.critters do
        local c = tank.critters[index]
        c.hunger = math.min(10, c.hunger + sim.HUNGER_PER_S * seconds)
        c.energy = math.min(10, c.energy + 0.0008 * seconds)
    end
    -- The meal reaction ages offline too. `grow`, `growHold` and `excite` are
    -- only aged inside step(), so an absence of any length left them frozen: a
    -- tank saved 0.4 s after a bite came back with the animal still swollen, and
    -- because `growDraw` is not persisted, `sim.drawn` fell back to the raw
    -- `grow` -- so the first frame after a week away painted a 2.4x fish that
    -- then sat swollen for the whole hold plus the decay tail. Offline time is
    -- meant to behave like online time at the same rate, and online time has
    -- been digesting that meal. `relaxMeal` is the same function step() calls,
    -- so the tail is identical; it also eases `growDraw`, which seeds the pair
    -- instead of leaving it nil.
    for index = 1, #tank.fish do
        sim.relaxMeal(tank.fish[index], seconds)
    end
    for index = 1, #tank.critters do
        sim.relaxMeal(tank.critters[index], seconds)
    end
    -- The eased pair jumps to the settled value: nothing was painted while the
    -- desktop was closed, so there is no on-screen size to interpolate from.
    -- Leaving `growDraw` at the value `easeDrawn` seeded before the decay would
    -- draw the animal at its pre-absence size on the first frame -- a small
    -- version of the same freeze this block exists to fix.
    for index = 1, #tank.fish do
        local f = tank.fish[index]
        f.growDraw, f.exciteDraw = f.grow or 0, f.excite or 0
    end
    for index = 1, #tank.critters do
        local c = tank.critters[index]
        c.growDraw, c.exciteDraw = c.grow or 0, c.excite or 0
    end
    tank.t = tank.t + seconds
    return seconds
end

-- Which events a player should be told about. Kept next to the event kinds so
-- the mapping cannot drift from what step() actually enqueues; the renderer
-- only turns the key into text.
function sim.eventToastKey(kind)
    if kind == "stage" then return "toast_stage" end
    if kind == "trust" then return "toast_trust" end
    return nil
end

function sim.takeEvents(tank)
    local events = tank.events
    tank.events = {}
    return events
end

-- Arms the visual impact scar. `move` arms the same scar on the transition
-- into a wall while the animal is swollen. The scar is the wall's only effect:
-- it used to clear the swell as well, which made any meal near an edge look
-- like it had not happened; the swell's one exit is the decay that starts
-- after GROW_HOLD.
--
-- Exposed for tests: both are pure functions of an animal and its tank.
sim.move = move
sim.targetFor = targetFor

return sim
