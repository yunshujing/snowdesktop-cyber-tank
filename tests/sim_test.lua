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
    ["creates a tank with two fish and some bubbles"] = function()
        local tank = sim.newTank(7)
        same(#tank.fish, 2, "fish count")
        same(tank.sd, sim.SD_START, "starting balance")
        truthy(#tank.bubbles >= 4, "preview bubbles")
        truthy(tank.rng ~= nil, "rng")
    end,

    ["maps age to four growth stages"] = function()
        same(sim.stageFor(0), 1, "fry")
        same(sim.stageFor(sim.STAGE_JUV), 2, "juvenile")
        same(sim.stageFor(sim.STAGE_ADULT), 3, "adult")
        same(sim.stageFor(sim.STAGE_ELDER), 4, "elder")
        truthy(sim.stageScale(4) > sim.stageScale(1), "elder is larger")
    end,

    ["picks rest when energy is low"] = function()
        local tank = sim.newTank(3)
        local f = tank.fish[1]
        f.energy = 1.0
        local goal = sim.chooseGoal(f, tank, false)
        same(goal, "rest", "rest goal")
    end,

    ["picks food when hungry and food exists"] = function()
        local tank = sim.newTank(3)
        local f = tank.fish[1]
        f.hunger = 9
        f.energy = 8
        f.stress = 0
        sim.feed(tank, f.x, f.y)
        local goal = sim.chooseGoal(f, tank, false)
        same(goal, "seek_food", "food goal")
    end,

    ["seeks food even when only mildly hungry"] = function()
        local tank = sim.newTank(3)
        local f = tank.fish[1]
        f.hunger = 4
        f.energy = 8
        f.stress = 0
        sim.feed(tank, 0.5, 0.5)
        same(sim.chooseGoal(f, tank, false), "seek_food", "food is attractive")
    end,

    ["eats food, stays hungry and pays nothing per meal"] = function()
        -- Sand dollars are no longer a meal reward: the tank earns on a clock,
        -- one coin per SD_PERIOD of sim time, whether or not anything is eaten.
        -- A meal still feeds, grows and excites, so the rest of this assertion
        -- is the eating contract.
        local tank = sim.newTank(3)
        local f = tank.fish[1]
        f.hunger = 8
        f.x, f.y = 0.5, 0.5
        local before = tank.sd
        sim.feed(tank, 0.5, 0.5)
        local foodBefore = #tank.food
        sim.step(tank, 0.001, { night = false })
        truthy(#tank.food < foodBefore, "some food was eaten")
        truthy(f.hunger >= sim.HUNGER_FLOOR, "fish stays hungry")
        truthy((f.grow or 0) > 0, "fish grew from the meal")
        truthy((f.excite or 0) > 0, "fish is excited")
        same(tank.sd, before, "a meal itself pays no coin")
    end,

    ["one coin per minute of sim time, eaten or not"] = function()
        local tank = sim.newTank(3)
        tank.fish = {}
        local before = tank.sd
        -- 90 s in 1 s steps: one coin, with 30 s banked toward the next.
        for _ = 1, 90 do sim.step(tank, 1, { night = false }) end
        same(tank.sd, before + 1, "one coin after 90 s")
        near(tank.sdClock, 30, 1e-6, "the remainder carries over")
        for _ = 1, 30 do sim.step(tank, 1, { night = false }) end
        same(tank.sd, before + 2, "the second coin at 120 s")
        near(tank.sdClock, 0, 1e-6, "clock resets to zero")
    end,

    ["a huge step is clamped and still pays its period"] = function()
        -- step() clamps dt to one sim second, so a hostile or buggy caller
        -- cannot fast-forward the economy. The coin clock is a carry, so a
        -- clamped step still pays exactly what one second is worth.
        local tank = sim.newTank(3)
        tank.fish = {}
        local before = tank.sd
        sim.step(tank, 150, { night = false })
        same(tank.sd, before, "a clamped step is one second, no coin yet")
        near(tank.sdClock, 1, 1e-6, "one second banked")
    end,

    ["offline time earns at the same rate"] = function()
        local tank = sim.newTank(3)
        tank.fish = {}
        local before = tank.sd
        sim.advanceOffline(tank, 600)
        same(tank.sd, before + 10, "ten minutes is ten coins")
    end,

    ["hunger rises with time and caps at ten"] = function()
        local tank = sim.newTank(3)
        local f = tank.fish[1]
        f.hunger = 0
        f.goal = "rest"
        f.bold = 0.2
        for _ = 1, 60 do sim.step(tank, 1, { night = false }) end
        near(f.hunger, 0.6, 0.05, "one minute of hunger")
        f.hunger = 9.99
        for _ = 1, 60 do sim.step(tank, 1, { night = false }) end
        same(f.hunger, 10, "hunger cap")
    end,

    ["stage up pays the growth reward"] = function()
        local tank = sim.newTank(3)
        local f = tank.fish[1]
        f.age = sim.STAGE_JUV - 0.5
        f.hunger = 0
        f.energy = 8
        local before = tank.sd
        sim.step(tank, 1, { night = false })
        same(f.stage, 2, "juvenile reached")
        -- The table is indexed by (stage - 1): reaching stage 2 pays 5.
        same(tank.sd, before + 5, "juvenile pays 5")
    end,

    ["stage payouts are 5 10 25 by stage"] = function()
        same(sim.stagePay(1), 0, "the fry you start with pays nothing")
        same(sim.stagePay(2), 5, "juvenile")
        same(sim.stagePay(3), 10, "adult")
        same(sim.stagePay(4), 25, "elder")
        same(sim.stagePay(5), 0, "out of range pays nothing")
    end,

    ["the two starting fish do not overlap"] = function()
        for seed = 1, 40 do
            local tank = sim.newTank(seed)
            local a, b = tank.fish[1], tank.fish[2]
            local d = math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
            truthy(d >= 0.28, "seed " .. seed .. " spawn distance " .. d)
        end
    end,

    ["fish rest at night when they are tired"] = function()
        local tank = sim.newTank(71)
        local rested = 0
        for index = 1, #tank.fish do
            local f = tank.fish[index]
            f.energy = 3
            f.goalAge = 9
            for _ = 1, 40 do
                if sim.chooseGoal(f, tank, true) == "rest" then
                    rested = rested + 1
                    break
                end
            end
        end
        truthy(rested > 0, "at least one tired fish chose rest at night")
    end,

    ["a resting fish stays down at night until it recovers"] = function()
        local tank = sim.newTank(74)
        local f = tank.fish[1]
        f.energy = 3
        f.goal = "rest"
        f.goalAge = 9
        local rests = 0
        for _ = 1, 20 do
            if sim.chooseGoal(f, tank, true) == "rest" then rests = rests + 1 end
        end
        same(rests, 20, "rest is sticky while the fish is tired")
        f.energy = 8
        f.goal = "explore"
        -- A recovered fish in daylight goals is not forced back into rest by
        -- the sticky branch above.
        f.goalAge = 0
        same(sim.chooseGoal(f, tank, false) == "rest", false,
            "a rested fish stays up in the day")
    end,

    ["petting raises trust, then cools down"] = function()
        local tank = sim.newTank(3)
        local f = tank.fish[1]
        f.trust = 3
        tank.t = 100
        local ok = sim.pet(tank, 1)
        truthy(ok, "first pet")
        near(f.trust, 3.5, 1e-6, "trust gain")
        local again = sim.pet(tank, 1)
        same(again, false, "cooldown")
    end,

    ["shop rejects only a poor purchase"] = function()
        -- There is no cap and no one-off: the only refusal left is the price.
        -- A fresh tank is not in creative mode, so the check runs.
        local ok, reason
        local tank = sim.newTank(3)
        tank.sd = 10
        ok, reason = sim.buy(tank, "plant")
        same(ok, false, "poor")
        same(reason, "poor", "poor reason")
        tank.sd = 100000
        truthy(sim.buy(tank, "rock"), "decor purchase")
        truthy(sim.buy(tank, "rock"), "a second rock")
        truthy(sim.buy(tank, "plant"), "first plant")
        truthy(sim.buy(tank, "plant"), "a second plant")
        same(sim.itemCount(tank, "rock"), 2, "two rocks counted")
        same(sim.itemCount(tank, "plant"), 2, "two plants counted")
        for _ = 1, 12 do
            truthy(sim.buy(tank, "fish"), "fish purchase")
        end
        same(#tank.fish, 14, "twelve fish on top of the starting two")
    end,

    ["many of one critter spawn spread out, not stacked"] = function()
        -- With no cap a kind can be bought many times; the spawn point used to
        -- be a modulo onto a 0.45-wide window, so the fourth snail landed on
        -- the first. The golden-ratio step keeps every copy apart.
        local tank = sim.newTank(60)
        tank.sd = 1000000
        for _ = 1, 8 do sim.buy(tank, "snail") end
        local xs = {}
        for index = 1, #tank.critters do
            xs[#xs + 1] = tank.critters[index].x
        end
        table.sort(xs)
        local closest = 9
        for index = 2, #xs do
            closest = math.min(closest, xs[index] - xs[index - 1])
        end
        truthy(#xs == 8, "eight snails")
        truthy(closest > 0.03,
            "no two spawn on the same point, closest gap "
                .. string.format("%.3f", closest))
    end,

    ["decor stacks to a real count, not a flag"] = function()
        -- Decor used to be a bare boolean: three rocks still reported one and
        -- the shop's count column never moved past 1. `counts` is the source
        -- of truth for decor too now.
        local tank = sim.newTank(59)
        tank.sd = 100000
        for n = 1, 4 do
            truthy(sim.buy(tank, "rock"), "rock " .. n)
            same(sim.itemCount(tank, "rock"), n, "count after " .. n)
        end
        truthy(tank.unlocks.rock, "unlocked")
        -- Selling one drops the count but keeps the unlock until zero.
        sim.sell(tank, "rock")
        same(sim.itemCount(tank, "rock"), 3, "three left")
        truthy(tank.unlocks.rock, "still unlocked")
        sim.sell(tank, "rock")
        sim.sell(tank, "rock")
        same(sim.itemCount(tank, "rock"), 1, "one left")
        sim.sell(tank, "rock")
        same(sim.itemCount(tank, "rock"), 0, "none left")
        truthy(not tank.unlocks.rock, "the unlock cleared at zero")
        local refund, reason = sim.sell(tank, "rock")
        same(refund, 0, "nothing to sell")
        same(reason, "none", "none reason")
    end,

    ["every decor kind counts, including the sea grass"] = function()
        -- The renderer asks `itemCount` how many copies to draw for rock,
        -- castle, coral and plant. A kind whose count never moves would be
        -- drawn once however many were bought -- which is exactly what the sea
        -- grass did before the renderer learned to read its count.
        local tank = sim.newTank(59)
        tank.sd = 1000000
        for _, id in ipairs({ "plant", "rock", "castle", "coral" }) do
            same(sim.itemCount(tank, id), 0, id .. " starts at zero")
            truthy(sim.buy(tank, id), id .. " bought")
            truthy(sim.buy(tank, id), id .. " bought twice")
            same(sim.itemCount(tank, id), 2, id .. " counts two")
        end
    end,

    ["a critter can be bought without limit"] = function()
        -- The shop's + button is the same purchase repeated, and there is no
        -- ceiling: every click is one more live animal.
        local tank = sim.newTank(51)
        tank.sd = 1000000
        for n = 1, 6 do
            truthy(sim.buy(tank, "snail"), "purchase " .. n)
            same(sim.itemCount(tank, "snail"), n, "count after " .. n)
            same(#tank.critters, n, "one live animal per purchase")
        end
        -- And itemCap reports "unlimited", not a number to compare against.
        truthy(sim.isUnlimited(sim.itemCap("snail")), "no cap on a critter")
        truthy(sim.isUnlimited(sim.itemCap("fish")), "no cap on fish")
        truthy(sim.isUnlimited(sim.itemCap("rock")), "no cap on decor")
    end,

    ["selling refunds half and removes one animal"] = function()
        local tank = sim.newTank(52)
        tank.sd = 100000
        sim.buy(tank, "crab")
        sim.buy(tank, "crab")
        local before = tank.sd
        local price = sim.shopItem("crab").price
        local refund = sim.sell(tank, "crab")
        same(refund, math.floor(price * sim.SELL_RATIO), "half refund")
        same(tank.sd, before + refund, "the balance grew by the refund")
        same(sim.itemCount(tank, "crab"), 1, "one left")
        same(#tank.critters, 1, "the animal was removed from the tank")
        truthy(tank.unlocks.crab, "still unlocked while one remains")
        sim.sell(tank, "crab")
        truthy(not tank.unlocks.crab, "the last sale clears the unlock")
    end,

    ["a sold fish stops ticking at once"] = function()
        -- sim.sell removed the fish from tank.fish but left it in the derived
        -- animals list, so it kept swimming and could eat a pellet until the
        -- next step's stale-list guard rebuilt the list.
        local tank = sim.newTank(54)
        tank.sd = 0
        local sold = tank.fish[#tank.fish]
        truthy(sim.sell(tank, "fish") > 0, "the fish sold")
        same(#tank.fish, 1, "one fish left")
        same(#tank.animals, 1, "the derived list shrank with it")
        truthy(tank.animals[1] ~= sold, "the sold fish is not in the list")
        local x = sold.x
        sim.step(tank, 0.1, { night = false })
        same(sold.x, x, "the sold fish did not move")
    end,

    ["a same-length swap of the fish list is noticed"] = function()
        -- The stale-list guard compared lengths only, so replacing the one
        -- fish with a different fish left the old object ticking.
        local tank = sim.newTank(55)
        tank.fish = { tank.fish[1] }
        sim.step(tank, 0.05, { night = false })
        local replacement = sim.newFish(tank.rng)
        replacement.x = 0.2
        tank.fish = { replacement }
        sim.step(tank, 0.05, { night = false })
        truthy(tank.animals[1] == replacement,
            "the derived list points at the new fish")
    end,

    ["a critter's graze replaces the bite wait, it does not stack"] = function()
        -- eat() checks graze before biteWait, so with both set the waits ran
        -- serially: 1.2 + 0.55 = 1.75 s between critter bites instead of 1.2.
        local tank = sim.newTank(56)
        tank.fish = {}
        local snail = sim.addCritter(tank, "snail")
        snail.x, snail.y = 0.5, 0.90
        tank.food = {
            { x = 0.5, y = 0.90, life = 60, size = 1 },
            { x = 0.5, y = 0.90, life = 60, size = 1 },
        }
        sim.step(tank, 0.05, { night = false })
        same(#tank.food, 1, "first bite")
        same(snail.biteWait, 0, "the generic wait was cleared")
        near(snail.graze, sim.CRITTER_GRAZE, 1e-9, "the graze holds")
        -- Run exactly CRITTER_GRAZE of sim time (step clamps dt at 1 s, so
        -- two steps), then one more: the second pellet goes now, not
        -- BITE_INTERVAL later.
        sim.step(tank, 1.0, { night = false })
        sim.step(tank, 0.2, { night = false })
        same(#tank.food, 1, "still inside the graze")
        sim.step(tank, 0.05, { night = false })
        same(#tank.food, 0, "second bite after one graze, not graze + bite")
    end,

    ["a fish on a snail does not leave them overlapping"] = function()
        -- A floor critter's half of the separation push was clamped away by
        -- its band, so a fish parked on a snail left the pair inside minD and
        -- re-pushed every step: the snail jittered. The fish now takes the
        -- whole push when the snail cannot move.
        local tank = sim.newTank(57)
        tank.fish = { tank.fish[1] }
        tank.critters = {}
        local f = tank.fish[1]
        local snail = sim.addCritter(tank, "snail")
        f.x, f.y = 0.5, 0.90
        f.goal = "rest"
        snail.x, snail.y = 0.5, 0.90
        sim.syncUnlocks(tank)
        for _ = 1, 30 do sim.step(tank, 0.05, { night = false }) end
        local dx, dy = f.x - snail.x, f.y - snail.y
        local gap = math.sqrt(dx * dx + dy * dy)
        truthy(gap >= sim.CRITTER_SPACING - 0.02,
            "the pair separated, gap " .. string.format("%.3f", gap))
    end,

    ["decor sells like everything else and the last fish stays"] = function()
        -- Decor has a count now, so it can be sold back one at a time like any
        -- other item.
        local tank = sim.newTank(53)
        tank.sd = 100000
        sim.buy(tank, "rock")
        sim.buy(tank, "rock")
        local price = sim.shopItem("rock").price
        local refund = sim.sell(tank, "rock")
        same(refund, math.floor(price * sim.SELL_RATIO), "half refund for decor")
        same(sim.itemCount(tank, "rock"), 1, "one rock left")
        truthy(tank.unlocks.rock, "the last rock keeps the unlock")
        while #tank.fish > 1 do
            truthy(sim.sell(tank, "fish") > 0, "a spare fish sells")
        end
        refund, reason = sim.sell(tank, "fish")
        same(refund, 0, "the last fish does not sell")
        same(reason, "last", "last fish reason")
        same(#tank.fish, 1, "the tank keeps a fish")
    end,

    ["two water critters do not shadow each other"] = function()
        -- The reported symptom: the seahorse and the octopus sit together. Two
        -- causes, both fixed: both spawned at the same x because the spread was
        -- derived from a per-kind count that is zero for the first of every
        -- species, and both rested five hundredths apart. Now they run the
        -- fish's own movement, so with one pellet in the tank they both go for
        -- it -- which is correct, a fish would too. What must hold is that
        -- they never overlap: the separation pass keeps a critter-spacing
        -- between them, measured at 0.138 against a 0.14 radius.
        local tank = sim.newTank(77)
        tank.fish = {}
        local sea = sim.addCritter(tank, "seahorse")
        local oct = sim.addCritter(tank, "octopus")
        truthy(math.abs(sea.x - oct.x) > 0.20,
            "they do not spawn on the same spot, gap "
                .. string.format("%.3f", math.abs(sea.x - oct.x)))
        truthy(math.abs(sea.y - oct.y) > 0.15,
            "they rest at different depths")
        local minGap = 9
        for _ = 1, 4 do
            tank.food = { { x = 0.5, y = 0.5, life = 60, size = 1 } }
            tank.foodRev = (tank.foodRev or 0) + 1
            for _ = 1, 60 do
                sim.step(tank, 0.1, { night = false })
                local dx, dy = sea.x - oct.x, sea.y - oct.y
                minGap = math.min(minGap, math.sqrt(dx * dx + dy * dy))
            end
        end
        truthy(minGap >= sim.CRITTER_SPACING - 0.005,
            "separation holds, min gap " .. string.format("%.3f", minGap))
        truthy(minGap < sim.CRITTER_SPACING * 2,
            "and it is not a coincidence: they came close, min gap "
                .. string.format("%.3f", minGap))
    end,

    ["creative mode is only free prices, it does not pre-fill the tank"] = function()
        -- The switch means one thing: purchases cost nothing. It used to also
        -- unlock the whole roster on switch-on, which put every animal in the
        -- tank before it was bought and left the shop's + and - buttons with
        -- nothing to change.
        local tank = sim.newTank(58)
        tank.creative = true
        same(sim.itemCount(tank, "crab"), 0, "no crab before buying one")
        same(sim.itemCount(tank, "castle"), 0, "no castle before buying one")
        same(#tank.critters, 0, "the critter list starts empty")
        truthy(not tank.unlocks.crab, "not unlocked just by switching on")
        truthy(sim.buy(tank, "crab"), "buying in creative mode works")
        same(sim.itemCount(tank, "crab"), 1, "exactly one after one purchase")
        same(tank.sd, sim.SD_START, "and it cost nothing")
    end,

    ["creative mode buys without sand dollars"] = function()
        local tank = sim.newTank(4)
        tank.creative = true
        tank.sd = 0
        local ok = sim.buy(tank, "castle")
        truthy(ok, "free purchase succeeds at zero balance")
        same(tank.sd, 0, "nothing was charged")
        truthy(tank.unlocks.castle, "unlocked")
        -- There is no fish cap any more, in creative or out of it.
        for _ = 1, 8 do
            ok = sim.buy(tank, "fish")
            truthy(ok, "creative fish purchase")
        end
        same(#tank.fish, 10, "eight fish on top of the starting two")
        local buys, reason = sim.buy(tank, "fish")
        truthy(buys, "still buying")
        -- Turning creative off restores the economy. What was bought stays.
        tank.creative = false
        tank.sd = 10
        buys, reason = sim.buy(tank, "seahorse")
        same(buys, false, "priced path rejects a small balance")
        same(reason, "poor", "poor reason")
        truthy(tank.unlocks.castle, "earlier purchases persist")
    end,

    ["offline catch-up is capped and never kills"] = function()
        local tank = sim.newTank(3)
        local f = tank.fish[1]
        f.age = 0
        f.hunger = 0
        local before = tank.t
        local applied = sim.advanceOffline(tank, 30 * 24 * 3600)
        same(applied, sim.OFFLINE_CAP, "capped seconds")
        same(tank.t, before + sim.OFFLINE_CAP, "clock advanced")
        same(f.hunger, 10, "hungry but alive")
        truthy(f.stage >= 2, "grew while away")
    end,

    ["offline time feeds the critters too"] = function()
        local tank = sim.newTank(3)
        local c = sim.addCritter(tank, "snail")
        c.hunger = 0
        c.energy = 0
        sim.advanceOffline(tank, 600)
        -- The same ten-minute walk a fish gets. Before this, offline time only
        -- walked tank.fish, so a snail came back exactly as hungry and as
        -- tired as when the desktop was closed, next to fish that had not.
        near(c.hunger, 6.0, 0.05, "a critter gets hungry while away")
        truthy(c.energy > 0, "and recovers a little energy")
    end,

    -- Offline time has to digest the meal too. `grow`, `growHold` and `excite`
    -- are only aged inside step(), so an absence of any length left them frozen
    -- at whatever the last bite set. Because `growDraw` is not persisted,
    -- `sim.drawn` falls back to the raw `grow`, so the first frame after a week
    -- away painted a 2.4x fish that then sat swollen for the whole hold plus the
    -- decay tail -- 27 seconds of a fish twice its size.
    ["offline time relaxes the meal reaction"] = function()
        local tank = sim.newTank(9)
        local f = tank.fish[1]
        sim.reactToMeal(f)
        f.growDraw = nil
        f.exciteDraw = nil
        truthy((f.grow or 0) > 0, "the meal armed the swell")
        sim.advanceOffline(tank, 86400)
        same(f.grow, 0, "a day away digests the swell")
        same(f.growHold, 0, "and the hold")
        same(f.excite, 0, "and the pulse")
        local grow, excite = sim.drawn(f)
        same(grow, 0, "the first frame after a week draws at rest")
        same(excite, 0, "with no stale pulse")
    end,

    -- Even a short absence has to clear it: the hold is 2.5 s, so a tank hidden
    -- for a minute came back mid-reaction and stayed there.
    ["a short absence also relaxes the meal reaction"] = function()
        local tank = sim.newTank(10)
        local c = sim.addCritter(tank, "snail")
        sim.reactToMeal(c)
        sim.advanceOffline(tank, 60)
        same(c.grow, 0, "a minute away digests the swell")
        same(c.excite, 0, "and the pulse")
    end,

    ["a meal holds its full size before the reaction eases"] = function()
        -- The regression: the excite pulse -- the biggest part of the visible
        -- reaction at +35% vector / +75% ASCII against the swell's +26% -- used
        -- to start fading on the frame of the bite and was gone in 0.9 s. The
        -- fish jumped and snapped back. Both halves of the reaction now sit
        -- behind GROW_HOLD and only then taper.
        --
        -- Driven through relaxMeal directly, with the food cleared: stepping
        -- the tank lets the fish keep biting, and every bite re-arms the hold,
        -- which is correct behaviour but hides the decay being tested.
        local tank = sim.newTank(3)
        local f = tank.fish[1]
        f.hunger = 8
        f.x, f.y = 0.5, 0.5
        sim.feed(tank, 0.5, 0.5)
        sim.step(tank, 0.001, { night = false, realDt = 0.001 })
        truthy(f.excite > 0.9, "excited after a meal")
        truthy(f.grow > 0, "the meal added growth")
        tank.food = {}
        tank.foodRev = (tank.foodRev or 0) + 1
        local grown, pulse = f.grow, f.excite
        -- One second in: still inside the 2.5 s hold, so nothing has moved.
        sim.relaxMeal(f, 1)
        near(f.excite, pulse, 1e-9, "the pulse holds through the first second")
        near(f.grow, grown, 1e-9, "and the swell holds with it")
        -- Run out the rest of the hold; still full at the boundary.
        sim.relaxMeal(f, 1.4)
        near(f.excite, pulse, 1e-9, "still full at the end of the hold")
        near(f.grow, grown, 1e-9, "swell untouched too")
        -- Past the hold the pulse now eases over EXCITE_DECAY rather than
        -- snapping: half a time constant leaves it well above zero.
        sim.relaxMeal(f, 0.45)
        truthy(f.excite > 0.3 and f.excite < 0.9,
            "the pulse tapers instead of snapping, got " .. tostring(f.excite))
        -- And it does eventually settle.
        sim.relaxMeal(f, 3)
        truthy(f.excite < 0.05, "settles once the taper finishes")
    end,

    ["separates two fish that sit on the same spot"] = function()
        local tank = sim.newTank(3)
        local a, b = tank.fish[1], tank.fish[2]
        a.x, a.y = 0.5, 0.5
        b.x, b.y = 0.5, 0.5
        a.goal, b.goal = "rest", "rest"
        for _ = 1, 30 do sim.step(tank, 0.1, { night = false }) end
        local dx, dy = a.x - b.x, a.y - b.y
        truthy(math.sqrt(dx * dx + dy * dy) > 0.04, "fish moved apart")
    end,

    ["bubbles rise and food sinks"] = function()
        local tank = sim.newTank(3)
        local bubble = tank.bubbles[1]
        local y0 = bubble.y
        sim.feed(tank, 0.5, 0.1)
        local food = tank.food[1]
        local fy0 = food.y
        sim.step(tank, 1, { night = false })
        truthy(bubble.y < y0, "bubble rose")
        truthy(food.y > fy0, "food sank")
    end,

    ["explore retargets after arrival instead of parking"] = function()
        local tank = sim.newTank(1)
        local f = tank.fish[1]
        f.goal = "explore"
        f.goalAge = 99
        f.energy, f.hunger, f.stress = 8, 0, 0
        f.curiosity, f.social, f.bold = 5, 0, 0.5
        local startX, startY = f.x, f.y
        local lastX, lastY = f.exploreX, f.exploreY
        local changes, moved = 0, 0
        for _ = 1, 60 do
            sim.step(tank, 1, { night = false })
            if f.exploreX ~= lastX or f.exploreY ~= lastY then
                changes = changes + 1
                lastX, lastY = f.exploreX, f.exploreY
            end
            local dx, dy = f.x - startX, f.y - startY
            local distance = math.sqrt(dx * dx + dy * dy)
            if distance > moved then moved = distance end
        end
        truthy(changes >= 3, "ambient target re-rolled: " .. changes
        .. " moved " .. string.format("%.2f", moved))
        truthy(moved > 0.10, "fish travelled")
    end,

    ["arrival cooldown throttles retargeting"] = function()
        local tank = sim.newTank(8)
        tank.fish[2] = nil
        local f = tank.fish[1]
        f.goal = "explore"
        f.x, f.y = 0.5, 0.5
        f.exploreX, f.exploreY = f.x, f.y
        f.retargetAt = tank.t + 0.8
        sim.move(f, tank, 0.1, false)
        same(f.retargetAt, 0.8, "no reroll inside cooldown")
        tank.t = f.retargetAt + 0.01
        f.x, f.y = f.exploreX, f.exploreY
        sim.move(f, tank, 0.1, false)
        truthy(f.retargetAt > tank.t, "rerolls after cooldown")
    end,

    ["a meal leaves the fish hungry and growing"] = function()
        local tank = sim.newTank(6)
        local f = tank.fish[1]
        f.hunger = 5.5
        f.energy = 8
        f.x, f.y = 0.5, 0.5
        sim.feed(tank, 0.5, 0.5)
        sim.step(tank, 0.001, { night = false })
        truthy(f.hunger >= sim.HUNGER_FLOOR, "meal did not satisfy the fish")
        truthy((f.grow or 0) > 0, "meal added growth")
    end,

    ["eating arms the swell hold, and a second bite re-arms it"] = function()
        -- Every hold test used to set `growHold` by hand, so deleting the line
        -- in `reactToMeal` that arms it left the whole suite green.
        local tank = sim.newTank(6)
        tank.fish[2] = nil
        local f = tank.fish[1]
        f.hunger = 6
        f.energy = 8
        f.x, f.y = 0.5, 0.5
        f.biteWait = 0
        sim.feed(tank, 0.5, 0.5)
        sim.step(tank, 0.001, { night = false })
        near(f.growHold, sim.GROW_HOLD, 1e-9, "the first bite arms the hold")
        -- Burn most of the hold. The remaining flakes are cleared first, or
        -- the fish keeps biting and re-arming what this step is meant to spend.
        tank.food = {}
        tank.foodRev = (tank.foodRev or 0) + 1
        sim.step(tank, 1.0, { night = false })
        sim.step(tank, 1.0, { night = false })
        truthy(f.growHold < sim.GROW_HOLD - 1.5, "the hold ran down")
        f.biteWait = 0
        f.x, f.y = 0.5, 0.5
        sim.feed(tank, 0.5, 0.5)
        sim.step(tank, 0.001, { night = false })
        near(f.growHold, sim.GROW_HOLD, 1e-9, "the second bite re-arms it")
    end,

    ["an unswollen animal is not scarred by the wall"] = function()
        -- The scar is gated on `grow > 0.02`: an animal that merely walks into
        -- its band edge while calm must not flash sparks. Removing the gate
        -- left every other scar test green, because they all set grow.
        local tank = sim.newTank(6)
        tank.fish[2] = nil
        local f = tank.fish[1]
        f.grow = 0
        f.bump = 0
        f.atWall = false
        f.goal = "explore"
        f.x, f.y = 0.96, 0.5
        f.exploreX, f.exploreY = 0.99, 0.5
        sim.move(f, tank, 0.1, false)
        truthy(f.atWall, "it reached the wall")
        near(f.bump, 0, 1e-9, "a calm animal takes no scar")
    end,

    ["inspect_reef targets a point a floor animal can reach"] = function()
        -- The target was hard-coded at y ~ 0.78 while the sand band starts at
        -- 0.80, so a snail picked the reef and slid along the band edge
        -- forever. Every reachable goal must be inside the animal's own band.
        local tank = sim.newTank(6)
        tank.fish = {}
        local snail = sim.addCritter(tank, "snail")
        local band = sim.CRITTER_BAND.snail
        snail.goal = "inspect_reef"
        -- Sample the target across a full phase of its sine so a value that is
        -- only sometimes inside the band does not slip through.
        for step = 0, 24 do
            tank.t = step * 1.3
            local _, ty = sim.targetFor(snail, tank)
            truthy(ty >= band.min - 1e-9 and ty <= band.max + 1e-9,
                "target y " .. ty .. " is inside the sand band at t=" .. tank.t)
        end
    end,

    ["offline growth pays every stage crossed, not just the last"] = function()
        -- A fry that comes back as an elder crosses juvenile, adult and elder.
        -- Online that pays 5 + 10 + 25; the offline path used to pay only 25.
        local tank = sim.newTank(81)
        -- One fish, so the ladder is paid once and the arithmetic is exact.
        local f = tank.fish[1]
        tank.fish = { f }
        f.age = 0
        f.stage = 1
        -- The coin clock pays SD_MEAL per SD_PERIOD on top of the ladder, so
        -- zero it and start from a known balance to isolate the stage pay.
        tank.sdClock = 0
        local before = tank.sd
        local seconds = sim.OFFLINE_CAP
        sim.advanceOffline(tank, seconds)
        same(f.stage, 4, "the fish is an elder")
        local coins = math.floor(seconds / sim.SD_PERIOD) * sim.SD_MEAL
        local expected = sim.stagePay(2) + sim.stagePay(3) + sim.stagePay(4)
        same(tank.sd - before, coins + expected,
            "coins plus the full 5 + 10 + 25 ladder")
    end,

    ["a feed click scatters several flakes"] = function()
        local tank = sim.newTank(6)
        sim.feed(tank, 0.5, 0.5)
        truthy(#tank.food >= 3 and #tank.food <= 5, "burst of 3-5 flakes")
        local moving = false
        for i = 1, #tank.food do
            if math.abs(tank.food[i].vx or 0) > 0 then moving = true end
        end
        truthy(moving, "flakes drift on their own")
    end,

    ["feeding growth holds, then relaxes"] = function()
        -- The hold: for GROW_HOLD after the last bite the swell does not shrink
        -- at all. 2.5 s is longer than a short feeding visit, so a burst looks
        -- full-size while the animal is still at the food.
        local tank = sim.newTank(6)
        local f = tank.fish[1]
        f.grow = 1
        f.growHold = sim.GROW_HOLD
        -- Exactly the hold, in half-second steps: still full at the end.
        local steps = math.floor(sim.GROW_HOLD / 0.5 + 0.5)
        for _ = 1, steps do
            sim.step(tank, 0.5, { night = false, realDt = 0.5 })
        end
        near(f.grow, 1, 1e-9,
            "the whole hold keeps the swell, got " .. tostring(f.grow))
        -- Hold exhausted: the exponential decay now runs. One more second of
        -- real time multiplies by exp(-1/GROW_DECAY).
        for _ = 1, 2 do
            sim.step(tank, 0.5, { night = false, realDt = 0.5 })
        end
        near(f.grow, math.exp(-1 / sim.GROW_DECAY), 1e-9,
            "decay starts after the hold")
        -- Four more seconds on top of the one already elapsed: exp(-5/6) is
        -- about 0.43, so the swell is well under half but still tapering --
        -- which is the point of the longer time constant.
        for _ = 1, 8 do
            sim.step(tank, 0.5, { night = false, realDt = 0.5 })
        end
        truthy(f.grow < 0.5, "relaxed after the hold expired")
        truthy(f.grow > 0, "still tapering, not snapped to zero")
    end,

    ["a meal at the floor keeps its full swell for the whole hold"] = function()
        -- The regression the brief was about: eat while pressed against the
        -- sand band and the swell used to be cleared on the frame it grew, so
        -- the animal never looked bigger. It must hold its size for GROW_HOLD
        -- even when the band clamps it every step.
        local tank = sim.newTank(61)
        local f = tank.fish[1]
        f.x, f.y = 0.5, 0.90          -- hard against the sand band floor
        f.goal = "explore"
        f.exploreX, f.exploreY = 0.5, 0.90
        f.grow = 1.2
        f.growHold = sim.GROW_HOLD
        -- Two seconds of real time, well inside the 2.5 s hold.
        for _ = 1, 20 do
            sim.step(tank, 0.1, { night = false, realDt = 0.1 })
        end
        near(f.grow, 1.2, 1e-9,
            "the swell survived the floor clamp, got " .. tostring(f.grow))
    end,

    ["a resting animal on the sand is not permanently scarred"] = function()
        -- A floor critter is pressed against the top of its band on every
        -- frame of a walk along the sand. A clamp that re-armed the scar each
        -- time left the animal wearing a white scar forever. The scar arms on
        -- the transition into the wall, not on every frame spent against it.
        local tank = sim.newTank(6)
        local c = sim.addCritter(tank, "snail")
        c.grow = 1.0
        c.growHold = sim.GROW_HOLD
        c.bump = 0
        c.atWall = false
        for _ = 1, 30 do
            c.y = sim.BAND_SAND.max + 0.05
            sim.move(c, tank, 0.1, false)
        end
        truthy(c.atWall, "pressed against the band edge")
        near(c.y, sim.BAND_SAND.max, 1e-9, "clamped onto the edge")
        truthy((c.bump or 0) > 0, "the first press arms the scar")
        c.bump = 0
        for _ = 1, 30 do
            c.y = sim.BAND_SAND.max + 0.05
            sim.move(c, tank, 0.1, false)
        end
        near(c.bump, 0, 1e-9,
            "thirty more frames against the edge do not re-arm it")
    end,

    ["a swollen animal that swims into the wall scars once"] = function()
        local tank = sim.newTank(6)
        tank.fish[2] = nil
        local f = tank.fish[1]
        f.grow = 1.0
        f.growHold = sim.GROW_HOLD
        f.bump = 0
        f.atWall = false
        f.goal = "explore"
        f.x, f.y = 0.96, 0.5
        f.exploreX, f.exploreY = 0.99, 0.5
        sim.move(f, tank, 0.1, false)
        truthy((f.bump or 0) > 0, "the wall arms the scar")
        f.bump = 0
        sim.move(f, tank, 0.1, false)
        near(f.bump, 0, 1e-9, "still at the wall, no second scar")
        f.x = 0.5
        f.exploreX, f.exploreY = 0.5, 0.5
        sim.move(f, tank, 0.1, false)
        truthy(not f.atWall, "back in the open")
        f.x = 0.96
        f.exploreX = 0.99
        sim.move(f, tank, 0.1, false)
        truthy((f.bump or 0) > 0, "a new impact arms it again")
    end,

    ["the glass arms the scar but does not cut the swell short"] = function()
        -- The wall used to clear the growth, which made a meal eaten near an
        -- edge look like it had not happened. It arms the visual scar now and
        -- leaves the swell alone: the hold is the brief, and the decay after
        -- it is the only exit.
        --
        -- Driven through sim.move rather than a helper: the scar is armed by
        -- the clamp inside move, and a test that called a standalone setter
        -- could pass while the real path stayed broken.
        local tank = sim.newTank(6)
        local f = tank.fish[1]
        f.grow = 1.5
        f.growHold = sim.GROW_HOLD
        f.atWall = false
        f.x, f.y = 0.02, 0.5          -- outside the glass on the left
        f.bump = 0
        sim.move(f, tank, 0.1, false)
        truthy(f.x >= 0.05, "pushed back inside the glass")
        near(f.grow, 1.5, 1e-9, "the swell is untouched")
        near(f.growHold, sim.GROW_HOLD, 1e-9, "the hold is untouched")
        truthy(f.bump > 0, "bump armed")
    end,

    ["growth is unbounded across meals"] = function()
        -- One bite per BITE_INTERVAL, so a meal needs the bite to be ready.
        -- Each iteration clears the wait and re-centres the food; eight bites
        -- must stack eight times with no cap.
        local tank = sim.newTank(6)
        local f = tank.fish[1]
        f.hunger = 9
        f.x, f.y = 0.5, 0.5
        for _ = 1, 8 do
            tank.t = (tank.t or 0) + 1
            f.biteWait = 0
            sim.feed(tank, 0.5, 0.5)
            for i = #tank.food, 1, -1 do
                tank.food[i].x, tank.food[i].y = 0.5, 0.5
            end
            sim.step(tank, 0.001, { night = false })
        end
        truthy((f.grow or 0) >= 8 * sim.MEAL_GROWTH - 0.01,
            "growth accumulated without a cap")
    end,

    ["a burst is eaten one bite at a time, not all at once"] = function()
        -- The regression this guards: eat() used to sweep every pellet inside
        -- the radius in a single frame, so a 4-pellet burst vanished in 0.19 s
        -- and feeding never looked like eating. One bite per interval means the
        -- burst takes several steps to clear.
        local tank = sim.newTank(11)
        tank.fish = { tank.fish[1] }
        local f = tank.fish[1]
        f.hunger = 9
        f.x, f.y = 0.5, 0.4
        tank.food = {}
        for i = 1, 4 do
            tank.food[i] = { x = 0.5, y = 0.4, life = 1e9, size = 1 }
        end
        local before = #tank.food
        sim.step(tank, 0.05, { night = false })
        truthy(#tank.food >= before - 1,
            "one step took at most one pellet, took "
                .. (before - #tank.food))
        -- Four pellets at one bite per BITE_INTERVAL: 4 * 0.55 s of sim time,
        -- plus slack. The fish stays on top of the pile the whole way.
        for _ = 1, 60 do sim.step(tank, 0.05, { night = false }) end
        same(#tank.food, 0, "the burst is finished after the bite intervals")
    end,

    -- Critters. Every animal in the tank now eats from the same food pool with
    -- the same rule; these tests cover the shared behaviour, not a snail-only
    -- path. Helper: pull one critter out of the tank by kind.
    ["a critter walks toward food from any depth"] = function()
        -- The pellet is in mid-water. A floor animal is not supposed to climb
        -- for it -- that is the ceiling's job -- so the depth test belongs to a
        -- water-column animal, which is the one whose whole behaviour is
        -- "take the pellet wherever it falls".
        local tank = sim.newTank(31)
        tank.fish = {}
        local sea = sim.addCritter(tank, "seahorse")
        sea.x, sea.y = 0.20, 0.40
        -- A pellet below the animal but above the settle line: it has to dive
        -- for it, which is the axis a floor-only tick never used.
        tank.food[1] = { x = 0.60, y = 0.70, life = 60, size = 1 }
        local y0 = sea.y
        for _ = 1, 20 do sim.step(tank, 0.1, { night = false }) end
        truthy(sea.x > 0.20 + 0.005, "it moved toward the pellet")
        truthy(sea.y > y0, "it dropped toward the pellet")
    end,

    ["a floor critter ignores a pellet above its band"] = function()
        -- The other half of the same rule: a snail must NOT swim into the water
        -- column. Before the bands existed it climbed to any pellet and then
        -- stayed there, hovering mid-tank with nothing to eat.
        local tank = sim.newTank(33)
        tank.fish = {}
        local snail = sim.addCritter(tank, "snail")
        snail.x, snail.y = 0.20, 0.87
        tank.food[1] = { x = 0.60, y = 0.20, life = 60, size = 1 }
        for _ = 1, 40 do sim.step(tank, 0.1, { night = false }) end
        local band = sim.CRITTER_BAND.snail
        truthy(snail.y >= band.min - 1e-9,
            "the snail stayed inside its band, got " .. tostring(snail.y))
        truthy(snail.y > 0.80,
            "the snail is still on the sand, got " .. tostring(snail.y))
    end,

    ["a critter turns around at the edge"] = function()
        -- Through the fish's move(): the clamp is the same water-column one a
        -- fish uses, and the turn is a real heading change. An animal parked on
        -- an explore point it cannot reach sits on the clamp for one retarget
        -- cooldown (0.8 s), then picks a new point inside the tank and swims
        -- for it -- which is a leftward heading here.
        local tank = sim.newTank(32)
        tank.fish = {}
        local snail = sim.addCritter(tank, "snail")
        snail.x = 0.95
        snail.heading = 0
        snail.face = 1
        snail.goal = "explore"
        snail.goalAge = 10
        snail.exploreX = 0.98
        snail.exploreY = snail.y
        snail.retargetAt = 0
        local maxX = 0
        for _ = 1, 120 do
            sim.step(tank, 0.1, { night = false })
            maxX = math.max(maxX, snail.x)
        end
        truthy(maxX <= 0.95 + 1e-9, "it never left the water, reached "
            .. tostring(maxX))
        truthy(snail.x < 0.95 - 0.01,
            "it left the edge, now at " .. tostring(snail.x))
    end,

    ["a critter eats a pellet and reacts"] = function()
        local tank = sim.newTank(33)
        tank.fish = {}
        local snail = sim.addCritter(tank, "snail")
        snail.x, snail.y = 0.50, 0.90
        tank.food[1] = { x = 0.505, y = 0.90, life = 60, size = 1 }
        sim.step(tank, 0.1, { night = false })
        truthy(#tank.food == 0, "the pellet is gone")
        truthy(snail.graze > 0, "it stopped to graze")
        truthy(snail.excite > 0, "it reacted to the meal")
    end,

    ["an unbought critter does not exist at all"] = function()
        -- The list used to be a fixed pool with one dormant slot per kind, and
        -- buying a snail pushed a second live snail next to the dormant one, so
        -- one purchase drew two animals. The list now only ever holds animals
        -- the tank owns, which makes "inert" the wrong word: there is nothing
        -- there to tick.
        local tank = sim.newTank(34)
        tank.fish = {}
        same(#tank.critters, 0, "a fresh tank holds no critters")
        tank.food[1] = { x = 0.50, y = 0.90, life = 60, size = 1 }
        for _ = 1, 10 do sim.step(tank, 0.1, { night = false }) end
        truthy(#tank.food == 1, "nothing ate the pellet")
        local snail = sim.addCritter(tank, "snail")
        truthy(snail ~= nil, "buying one adds it")
        same(#tank.critters, 1, "exactly one animal for one purchase")
    end,

    ["every critter eats from the same pool"] = function()
        -- The whole point of the rework: crab and urchin are not decoration.
        -- The seahorse and octopus join them: they float higher, so the pellet
        -- is placed at their own depth rather than on the sand.
        local all = { "snail", "crab", "urchin", "seahorse", "octopus" }
        for _, kind in ipairs(all) do
            local tank = sim.newTank(35)
            tank.fish = {}
            local critter = sim.addCritter(tank, kind)
            truthy(critter ~= nil, kind .. " exists in the tank")
            local floorY = critter.band.rest
            critter.x, critter.y = 0.50, floorY
            tank.food[1] = { x = 0.505, y = floorY, life = 60, size = 1 }
            sim.step(tank, 0.1, { night = false })
            truthy(#tank.food == 0, kind .. " did not eat")
            truthy(critter.excite > 0, kind .. " did not react")
        end
    end,

    ["a critter holds its reaction on the same clock as a fish"] = function()
        -- relaxMeal is shared, so the hold has to hold for critters too. This
        -- is the assertion that would catch a future split back into two
        -- clocks: a critter's pulse must still be full a second after a meal.
        local tank = sim.newTank(9)
        local c = sim.addCritter(tank, "snail")
        c.excite = 0
        c.grow = 0
        c.growHold = 0
        sim.reactToMeal(c)
        local pulse = c.excite
        truthy(pulse > 0.9, "the meal set a full pulse")
        sim.relaxMeal(c, 1)
        near(c.excite, pulse, 1e-9, "the critter's pulse holds too")
        sim.relaxMeal(c, 2)
        truthy(c.excite < pulse, "and eases after the hold")
    end,

    ["water-column critters drift higher than floor critters"] = function()
        -- The seahorse and octopus live in the water column; the snail, crab and
        -- urchin stay on the sand. One table drives the clamp, so a new kind
        -- only needs its own entry. The resting lines also differ between the
        -- two swimmers, which is what kept them off each other's depth.
        truthy(sim.CRITTER_BAND.seahorse.rest < sim.CRITTER_BAND.snail.min,
            "seahorse rests above the sand entirely")
        truthy(math.abs(sim.CRITTER_BAND.seahorse.rest
            - sim.CRITTER_BAND.octopus.rest) > 0.15,
            "the two swimmers rest at different depths")
        same(sim.CRITTER_BAND.snail, sim.CRITTER_BAND.crab,
            "floor kinds share one band")
        -- And the tick actually honours it: a seahorse never sinks to the sand.
        local tank = sim.newTank(41)
        tank.fish = {}
        local sea = sim.addCritter(tank, "seahorse")
        for _ = 1, 120 do sim.step(tank, 0.1, { night = false }) end
        truthy(sea.y <= sim.CRITTER_BAND.seahorse.max + 1e-6,
            "seahorse stays inside its band, got " .. tostring(sea.y))
    end,

    ["the shop sells ten items with unique ids"] = function()
        same(#sim.SHOP, 10, "ten shop entries")
        local seen = {}
        for index = 1, #sim.SHOP do
            local item = sim.SHOP[index]
            truthy(not seen[item.id], "duplicate id " .. tostring(item.id))
            seen[item.id] = true
            truthy(item.price > 0, "a price is set for " .. item.id)
        end
        truthy(seen.seahorse and seen.octopus, "the new species are for sale")
    end,

    ["the chase pace rises with the distance"] = function()
        truthy(sim.chasePace(0) == 1, "beside the pellet it is base speed")
        truthy(sim.chasePace(sim.CHASE_NEAR) == 1, "no bonus at the near mark")
        local far = sim.chasePace(sim.CHASE_FAR)
        truthy(math.abs(far - (1 + sim.CHASE_K)) < 1e-9, "full bonus far out")
        local mid = sim.chasePace((sim.CHASE_NEAR + sim.CHASE_FAR) * 0.5)
        truthy(mid > 1 and mid < far, "halfway is between the two")
        truthy(sim.chasePace(9) == far, "beyond the far mark it caps")
    end,

    ["a fresh pellet interrupts a held goal at once"] = function()
        local tank = sim.newTank(41)
        local f = tank.fish[1]
        f.goal = "explore"
        f.goalAge = 0.2          -- well inside the 2.5 s hold
        f.energy = 8
        sim.feed(tank, 0.5, 0.3)
        sim.step(tank, 0.05, { night = false })
        truthy(f.goal == "seek_food", "it switched on the first step")
    end,

    ["a hungry fish reaches a pellet in a couple of seconds"] = function()
        local tank = sim.newTank(42)
        local f = tank.fish[1]
        f.goal = "explore"
        f.goalAge = 0.2
        f.energy = 8
        f.x, f.y = 0.15, 0.30
        tank.fish[2] = nil
        tank.food[1] = { x = 0.85, y = 0.35, life = 60, size = 1 }
        local steps = 0
        while #tank.food > 0 and steps < 300 do
            sim.step(tank, 0.05, { night = false })
            steps = steps + 1
        end
        truthy(#tank.food == 0, "the pellet was eaten")
        -- 300 steps would be 15 sim-seconds; the old 0.10 px/s walk took far
        -- longer than this, so the bound is what proves the chase.
        truthy(steps * 0.05 <= 2.6,
            "reached it inside 2.6 s, took " .. (steps * 0.05))
    end,

    ["takeEvents drains the queue"] = function()
        local tank = sim.newTank(72)
        tank.events[#tank.events + 1] = { kind = "stage", stage = 2 }
        tank.events[#tank.events + 1] = { kind = "trust" }
        local events = sim.takeEvents(tank)
        same(#events, 2, "both events handed over")
        same(events[1].kind, "stage", "order kept")
        same(#tank.events, 0, "the queue is empty afterwards")
    end,

    ["a long feed run does not grow the event queue"] = function()
        -- 240 steps at dt=0.05 is 12 sim seconds with a feed every 2 s: the
        -- queue must still be bounded afterwards. The run is this long and no
        -- longer because the widget sandbox gives each test case a fixed
        -- instruction budget, and a bite cadence now lets pellets accumulate
        -- toward MAX_FOOD -- a 600-step version of this test exhausted the
        -- sandbox before it reached its assertion, which tests the harness
        -- rather than the queue.
        local tank = sim.newTank(73)
        tank.fish = { tank.fish[1] }
        local f = tank.fish[1]
        f.hunger = 9
        for i = 1, 240 do
            if i % 40 == 0 then sim.feed(tank, f.x, f.y) end
            sim.step(tank, 0.05, { night = false })
            if i % 10 == 0 then sim.takeEvents(tank) end
        end
        truthy(#tank.events <= 10,
            "queue stays bounded, was " .. #tank.events)
    end,

    ["stage and trust events map to their toasts"] = function()
        same(sim.eventToastKey("stage"), "toast_stage", "stage toast")
        same(sim.eventToastKey("trust"), "toast_trust", "trust toast")
        same(sim.eventToastKey("meal"), nil, "a meal is too frequent to toast")
        same(sim.eventToastKey("buy"), nil, "buying toasts from the handler")
        same(sim.eventToastKey("nonsense"), nil, "unknown kinds are ignored")
    end,

    ["food keeps its lifetime at any speed"] = function()
        -- The pellet clock runs on real time. Two runs with the same real
        -- elapsed time must leave the same number of pellets behind, whatever
        -- the sim speed.
        local function leftover(speed)
            local tank = sim.newTank(80)
            tank.fish = {}
            sim.feed(tank, 0.5, 0.3)
            local n = #tank.food
            local realEach = 0.05
            for _ = 1, 400 do           -- 20 real seconds
                sim.step(tank, realEach * speed,
                    { realDt = realEach, night = false })
            end
            return n, #tank.food
        end
        local n1, left1 = leftover(1)
        local _, left16 = leftover(16)
        truthy(left1 > 0 and left16 > 0, "pellets survive 20 real seconds")
        same(left1, left16, "the same number is left at 1x and 16x")
        truthy(n1 > 0, "food was actually dropped")
    end,

    ["offline growth is day-weighted, not night-only"] = function()
        local tank = sim.newTank(81)
        local f = tank.fish[1]
        f.age = 0
        sim.advanceOffline(tank, 8 * 3600)
        local expected = 8 * 3600 * sim.OFFLINE_GROWTH
        truthy(math.abs(f.age - expected) < 1e-6, "weighted factor applied")
        truthy(f.age > 8 * 3600 * sim.NIGHT_GROWTH,
            "daytime away time counts for more than night")
    end,

    ["fish and critters compete for the same pellet"] = function()
        -- Replaces the old water/sand partition. Both animals now see every
        -- pellet; the one nearer to a given pellet takes it. Nothing is
        -- reserved, and neither animal is filtered out by depth.
        local tank = sim.newTank(82)
        tank.fish = { tank.fish[1] }
        local f = tank.fish[1]
        f.hunger = 9
        f.x, f.y = 0.50, 0.40
        local snail = sim.addCritter(tank, "snail")
        snail.x, snail.y = 0.22, 0.90
        -- One pellet beside the fish in mid-water, one beside the snail on the
        -- sand. Each animal should take the nearer one.
        tank.food = {
            { x = 0.52, y = 0.42, life = 60, size = 1 },
            { x = 0.23, y = 0.90, life = 60, size = 1 },
        }
        for _ = 1, 10 do sim.step(tank, 0.05, { night = false }) end
        same(#tank.food, 0, "both pellets were eaten")
        truthy((f.grow or 0) > 0, "the fish ate one")
        truthy(snail.graze > 0 or snail.excite > 0, "the snail ate the other")
    end,

    ["a fish eats a pellet that has settled"] = function()
        -- The old rule was the opposite: a settled pellet was invisible to
        -- fish so the slower snail could win a meal. Food is food now, so a
        -- hungry fish on the sand eats it.
        local tank = sim.newTank(83)
        tank.fish = { tank.fish[1] }
        local f = tank.fish[1]
        f.hunger = 9
        f.x, f.y = 0.50, 0.84
        tank.food = { { x = 0.50, y = 0.84, life = 60, size = 1 } }
        -- One step is enough: food preempts every other goal and the fish is
        -- already on top of the pellet. The pulse decays over 1.6 s, so a
        -- 20-step run would have burned it off before the assertion.
        sim.step(tank, 0.05, { night = false })
        same(#tank.food, 0, "the settled pellet was eaten")
        truthy((f.excite or 0) > 0, "the fish reacted to it")
        truthy((f.grow or 0) > 0, "it took the meal's growth")
    end,

    -- The bite is instantaneous in the simulation -- a pellet is eaten or it is
    -- not -- but painting that instant moved the drawn size 61% between two
    -- consecutive frames: +26% swell and +35% pulse landing on the same frame.
    -- Four pellets read as four jumps, which is what "eating looks stuttery"
    -- was. The renderers now read an eased pair; the sim keeps the real one.
    ["the drawn swell catches the sim over a few frames, not one"] = function()
        local tank = sim.newTank(11)
        local f = tank.fish[1]
        f.hunger = 9
        f.x, f.y = 0.5, 0.5
        tank.food = { { x = 0.5, y = 0.5, life = 60, size = 1 } }
        tank.foodRev = (tank.foodRev or 0) + 1

        -- The frame the pellet is eaten: the sim jumps, the drawing does not.
        -- `relaxMeal` runs before the eat in the same step, so the eased pair
        -- spends exactly one frame at its old value -- that one-frame lag is
        -- the price of easing, and it is invisible at 60 fps.
        local before = select(1, sim.drawn(f))
        sim.step(tank, 1 / 60, { night = false, realDt = 1 / 60 })
        truthy(f.grow > 0, "the sim took the meal")
        local afterOne = select(1, sim.drawn(f))
        truthy(afterOne < f.grow * 0.5, string.format(
            "one frame must not carry half the swell: sim %.4f, drawn %.4f",
            f.grow, afterOne))
        -- The next frame starts moving, and by a fraction, not a jump.
        sim.step(tank, 1 / 60, { night = false, realDt = 1 / 60 })
        local afterTwo = select(1, sim.drawn(f))
        truthy(afterTwo > afterOne, "the second frame starts the swell")
        truthy(afterTwo - afterOne < f.grow * 0.5,
            "and it moves in a fraction, not a jump")

        -- Half a second of frames: it converges (0.5 s is five time constants).
        for _ = 1, 30 do
            sim.step(tank, 1 / 60, { night = false, realDt = 1 / 60 })
        end
        local growDraw, exciteDraw = sim.drawn(f)
        near(growDraw, f.grow, 0.02, "the swell has caught the sim")
        near(exciteDraw, f.excite, 0.02, "and so has the pulse")
    end,

    -- The eased pair must never overshoot the simulation, or a bite would read
    -- as the animal swelling past its own meal and settling back.
    ["the drawn swell never passes the simulation"] = function()
        local tank = sim.newTank(12)
        local f = tank.fish[1]
        f.grow, f.growHold, f.excite = 0.4, sim.GROW_HOLD, 1
        for _ = 1, 120 do
            sim.relaxMeal(f, 1 / 60)
            local growDraw, exciteDraw = sim.drawn(f)
            truthy(growDraw <= (f.grow or 0) + 1e-9,
                "drawn grow must not exceed sim grow")
            truthy(exciteDraw <= (f.excite or 0) + 1e-9,
                "drawn excite must not exceed sim excite")
        end
    end,

    -- A save loaded mid-swell opens at the size it was, not animating up from
    -- zero: `growDraw` is not persisted, so the accessor falls back to the sim
    -- pair until the first step writes it.
    ["a load mid-swell draws at its real size on the first frame"] = function()
        local tank = sim.newTank(13)
        local f = tank.fish[1]
        f.grow, f.excite = 0.78, 0.5
        -- No growDraw/exciteDraw yet, exactly as after a load.
        local growDraw, exciteDraw = sim.drawn(f)
        near(growDraw, 0.78, 1e-9, "the swell is the saved one")
        near(exciteDraw, 0.5, 1e-9, "and so is the pulse")
    end,

    -- A starving fish parked on the rest line used to stand up and lie down
    -- every couple of seconds: stress climbs at STRESS_HUNGRY while swimming
    -- and falls at STRESS_DOWN while resting, so it oscillated across 7.5.
    -- Measured on the live tank's exact state, twelve flips in twenty-four
    -- seconds -- the animal read as twitching, not resting. The hysteresis
    -- below the entry point turns the same duty cycle into a few long rests.
    ["a resting fish does not stand up the step it dips under the line"] = function()
        local tank = sim.newTank(31)
        local f = tank.fish[1]
        -- The live save's values: hunger pinned at the floor, stress just
        -- above the rest trigger.
        f.hunger, f.energy, f.stress = 10, 10, 7.49
        local flips, prev = 0, f.goal
        for _ = 1, 120 do
            sim.step(tank, 0.5, { night = false, realDt = 0.5 })
            if prev ~= f.goal and (f.goal == "rest" or prev == "rest") then
                flips = flips + 1
            end
            prev = f.goal
        end
        truthy(flips <= 8, string.format(
            "sixty seconds of hunger must not flicker rest/active: %d flips",
            flips))
        -- And the fish does still rest: the hysteresis is a band, not a lock.
        truthy(f.stress <= 7.5 + 1e-9, "stress came back off the ceiling")
    end,

    -- The band has to be below the entry point, or it never applies.
    ["the rest exit sits below the rest trigger"] = function()
        truthy(sim.STRESS_REST_EXIT < 7.5,
            "a fish enters rest above 7.5 and leaves below it")
        -- The band width is what sets how long one rest lasts, so pin it rather
        -- than just asserting "narrow enough": the comment on the constant claims
        -- a 0.05 band (~8 s at STRESS_DOWN 0.006/s), and a value that drifted to
        -- 7.4 would give 17 s rests -- a tank that reads as asleep.
        local band = 7.5 - sim.STRESS_REST_EXIT
        near(band, 0.05, 1e-9, "the band is the documented 0.05")
        local restSeconds = band / sim.STRESS_DOWN
        truthy(restSeconds >= 5 and restSeconds <= 12, string.format(
            "one rest lasts about 8 s, got %.1f", restSeconds))
    end,

    -- Feeding used to lower only hunger, never stress. A fed fish still gains
    -- 0.0008/s, so every tank reached the 7.5 rest threshold after about two
    -- and a half hours and stayed there -- a single feed could not make it
    -- lively again, because stress was untouched. Each bite now relieves a
    -- little, so one feed click visibly changes what the tank does.
    ["a meal relieves the stress that put a fish down"] = function()
        local tank = sim.newTank(32)
        local f = tank.fish[1]
        -- The live save's exact state: past the rest trigger.
        f.hunger, f.stress = 10, 7.49
        sim.reactToMeal(f)
        truthy(f.stress < 7.49, "one bite relieves some stress")
        truthy(f.stress > 7.49 - 1, "but a single bite is not a reset")
        -- A feed click scatters several pellets: the burst clears the band.
        sim.reactToMeal(f)
        sim.reactToMeal(f)
        truthy(f.stress <= sim.STRESS_REST_EXIT, string.format(
            "three bites drop below the rest exit: %.3f vs %.2f",
            f.stress, sim.STRESS_REST_EXIT))
    end,

    -- And the relief runs through the real path, not only the helper: a pellet
    -- actually eaten in the tank has to lower stress too.
    ["eating a pellet in the tank relieves stress"] = function()
        local tank = sim.newTank(33)
        tank.fish = { tank.fish[1] }
        local f = tank.fish[1]
        f.hunger, f.energy, f.stress = 9, 10, 7.0
        f.x, f.y = 0.5, 0.5
        tank.food = { { x = 0.5, y = 0.5, life = 60, size = 1 } }
        tank.foodRev = (tank.foodRev or 0) + 1
        sim.step(tank, 0.5, { night = false, realDt = 0.5 })
        same(#tank.food, 0, "the pellet was eaten")
        truthy(f.stress < 7.0, "and the meal took stress off, got "
            .. tostring(f.stress))
    end,

    -- The shop has no purchase cap and a fish costs 200 sand dollars while an
    -- idle tank earns one a minute, so sixty fish is an evening's work. Measured
    -- against the host's per-callback execution quota the vector view died at
    -- sixty -- the callback aborted and the card went blank. The renderer now
    -- stops at FISH_DRAW_CAP; the tank keeps every fish.
    ["the draw cap sits below the count that kills the callback"] = function()
        -- 59 rendered, 60 aborted, measured on the real preview budget. The
        -- shipping host budget is narrower, so the cap keeps a margin.
        truthy(sim.FISH_DRAW_CAP < 59, string.format(
            "the cap must stay under the measured failure point: %d",
            sim.FISH_DRAW_CAP))
        truthy(sim.FISH_DRAW_CAP >= 30,
            "but it must not truncate a tank a player plausibly builds")
    end,

    -- And owning more than the cap is still legal: the simulation runs every
    -- fish, only the drawing stops.
    ["a tank can hold more fish than the renderer draws"] = function()
        local tank = sim.newTank(41)
        tank.sd = 1000000
        while #tank.fish < sim.FISH_DRAW_CAP + 10 do sim.buy(tank, "fish") end
        truthy(#tank.fish > sim.FISH_DRAW_CAP,
            "the tank holds more than the cap")
        -- Every one of them still ticks.
        local before = {}
        for index = 1, #tank.fish do before[index] = tank.fish[index].hunger end
        sim.step(tank, 0.5, { night = false, realDt = 0.5 })
        local moved = 0
        for index = 1, #tank.fish do
            if tank.fish[index].hunger > before[index] then moved = moved + 1 end
        end
        same(moved, #tank.fish, "every fish, drawn or not, is still simulated")
    end,

    -- Critters had no draw cap at all. `persist.load` accepts 999 of each of the
    -- five kinds and creative mode sells them free, so a legal save could ask
    -- one callback for five thousand animals -- the same quota death the fish
    -- cap exists to prevent, and worse, because a critter costs more primitives
    -- than a fish.
    ["the critter roster fits the same ceiling as the fish"] = function()
        local tank = sim.newTank(43)
        tank.creative = true
        for index = 1, 60 do sim.buy(tank, "snail") end
        local drawnFish, perKind = sim.planDraw(tank)
        local total = drawnFish
        for _, n in pairs(perKind) do total = total + n end
        same(total, sim.ANIMAL_DRAW_CAP,
            "the roster spends the whole ceiling and not one animal more")
        truthy((perKind.snail or 0) < 60,
            "sixty snails cannot all be drawn in one callback")
    end,

    -- Every species stays visible when one kind dominates. Filling the roster in
    -- list order gave all 46 critter slots to the kind bought first: a save with
    -- 999 snails and one crab drew 46 snails and no crab, which reads as a
    -- broken tank rather than a full one.
    ["a dominant kind does not crowd out the others"] = function()
        local tank = sim.newTank(47)
        tank.creative = true
        for index = 1, 100 do sim.buy(tank, "snail") end
        sim.buy(tank, "crab")
        sim.buy(tank, "octopus")
        local _, perKind = sim.planDraw(tank)
        truthy((perKind.snail or 0) > 0, "the many are drawn")
        same(perKind.crab, 1, "the one crab is drawn")
        same(perKind.octopus, 1, "the one octopus is drawn")
    end,

    -- Fish are admitted first, so a fish-only tank draws exactly what it drew
    -- before the shared ceiling existed.
    ["a fish-only tank draws its full fish cap"] = function()
        local tank = sim.newTank(44)
        tank.sd = 1000000
        while #tank.fish < sim.FISH_DRAW_CAP do sim.buy(tank, "fish") end
        local drawnFish, perKind = sim.planDraw(tank)
        same(drawnFish, sim.FISH_DRAW_CAP, "every fish under the cap is drawn")
        same(next(perKind), nil, "and no critter is invented")
    end,

    -- A tank full of fish must still show its critters. With fish admitted
    -- first and no floor, 48 fish took every slot and three snails vanished from
    -- a tank that still owned them.
    ["a full fish tank still shows its critters"] = function()
        local tank = sim.newTank(48)
        tank.creative = true
        while #tank.fish < sim.FISH_DRAW_CAP do sim.buy(tank, "fish") end
        sim.buy(tank, "snail")
        sim.buy(tank, "crab")
        local drawnFish, perKind = sim.planDraw(tank)
        same(perKind.snail, 1, "the snail is drawn")
        same(perKind.crab, 1, "the crab is drawn")
        truthy(drawnFish >= sim.FISH_DRAW_CAP - sim.CRITTER_DRAW_FLOOR,
            "and the fish keep their cap minus the critter floor")
    end,

    -- The overflow is a drawing limit, not a simulation one: a save carrying
    -- more critters than the ceiling still ticks all of them.
    ["a tank can hold more critters than the renderer draws"] = function()
        local tank = sim.newTank(45)
        tank.creative = true
        for index = 1, 70 do sim.buy(tank, "crab") end
        local _, perKind = sim.planDraw(tank)
        truthy((perKind.crab or 0) < 70,
            "the roster drops crabs past the ceiling")
        local before = {}
        for index = 1, #tank.critters do
            before[index] = tank.critters[index].hunger
        end
        sim.step(tank, 0.5, { night = false, realDt = 0.5 })
        local moved = 0
        for index = 1, #tank.critters do
            if tank.critters[index].hunger > before[index] then
                moved = moved + 1
            end
        end
        same(moved, #tank.critters,
            "every critter, drawn or not, is still simulated")
    end,

    -- The roster is stable across frames for a tank that is not changing: an
    -- animal that flickered in and out as the planner ran would read as a
    -- stutter, not a cap.
    ["the same tank plans the same roster twice"] = function()
        local tank = sim.newTank(46)
        tank.creative = true
        for index = 1, 30 do sim.buy(tank, "urchin") end
        for index = 1, 30 do sim.buy(tank, "fish") end
        local fishA, kindA = sim.planDraw(tank)
        local fishB, kindB = sim.planDraw(tank)
        same(fishA, fishB, "fish count holds")
        for kind, n in pairs(kindA) do
            same(kindB[kind], n, "kind count holds: " .. tostring(kind))
        end
    end,

}
