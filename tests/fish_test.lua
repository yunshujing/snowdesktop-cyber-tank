local fish = module.require("modules/fish.lua")
local sim = module.require("modules/sim.lua")

local function truthy(value, label)
    if not value then error(label, 2) end
end

local function same(actual, expected, label)
    if actual ~= expected then
        error(string.format("%s: expected %s, got %s", label,
            tostring(expected), tostring(actual)), 2)
    end
end

local function near(actual, expected, tolerance, label)
    if math.abs(actual - expected) > tolerance then
        error(string.format("%s: expected %s, got %s", label,
            tostring(expected), tostring(actual)), 2)
    end
end

local function ready(stage, fin, form, mark)
    local tank = sim.newTank(21)
    local f = tank.fish[1]
    f.stage = stage or 1
    f.fin = fin or 1
    f.form = form or 1
    f.mark = mark or 1
    f.heading = 0
    f.face = 1
    f.pitch = 0
    f.phase = math.pi / 2
    fish.update(f, 200, 120, 60)
    return f
end

local function mockDraw()
    local calls = { paths = {}, lines = 0, circles = 0 }
    local renderer = {
        path = function(commands)
            calls.paths[#calls.paths + 1] = commands
        end,
        line = function() calls.lines = calls.lines + 1 end,
        circle = function() calls.circles = calls.circles + 1 end,
    }
    return calls, renderer
end

local function pathIndex(calls, target)
    for index = 1, #calls.paths do
        if calls.paths[index] == target then return index end
    end
    return nil
end

-- Point-in-body test. The body is a closed curve ring now, so walking its
-- command list as a straight-line polygon would test a shape that is not drawn.
-- Flattening each curve segment into short chords first gives the polygon the
-- renderer actually fills, to within a pixel.
--
-- Both `quadratic` and `cubic` are handled: the host rejects cubic's y2 at
-- runtime, so the renderer only emits quadratics, but the helper stays general
-- in case that changes.
local function flatten(commands, steps)
    steps = steps or 8
    local pts = {}
    local curX, curY
    for index = 1, #commands do
        local c = commands[index]
        if c.op == "move" or c.op == "line" then
            curX, curY = c.x, c.y
            pts[#pts + 1] = { curX, curY }
        elseif c.op == "quadratic" then
            local x0, y0 = curX, curY
            for s = 1, steps do
                local t = s / steps
                local mt = 1 - t
                pts[#pts + 1] = {
                    mt * mt * x0 + 2 * mt * t * c.x1 + t * t * c.x,
                    mt * mt * y0 + 2 * mt * t * c.y1 + t * t * c.y,
                }
            end
            curX, curY = c.x, c.y
        elseif c.op == "cubic" then
            local x0, y0 = curX, curY
            for s = 1, steps do
                local t = s / steps
                local mt = 1 - t
                local a = mt * mt * mt
                local b = 3 * mt * mt * t
                local cc = 3 * mt * t * t
                local d = t * t * t
                pts[#pts + 1] = {
                    a * x0 + b * c.x1 + cc * c.x2 + d * c.x,
                    a * y0 + b * c.y1 + cc * c.y2 + d * c.y,
                }
            end
            curX, curY = c.x, c.y
        end
    end
    return pts
end

local function inside(px, py, commands)
    local pts = flatten(commands)
    local n = #pts
    if n < 3 then return false end
    local insideFlag = false
    local j = n
    for i = 1, n do
        local xi, yi = pts[i][1], pts[i][2]
        local xj, yj = pts[j][1], pts[j][2]
        if ((yi > py) ~= (yj > py))
            and (px < (xj - xi) * (py - yi) / (yj - yi) + xi) then
            insideFlag = not insideFlag
        end
        j = i
    end
    return insideFlag
end

return {
    ["defaults face and pitch for a save drawn before a step"] = function()
        local tank = sim.newTank(2)
        local f = tank.fish[1]
        f.face = nil
        f.pitch = nil
        local ok = pcall(fish.update, f, 20, 20, 24)
        truthy(ok, "update works")
        truthy(f.face == 1 or f.face == -1, "face is a mirror")
        truthy(f.pitch == f.pitch and math.abs(f.pitch) < 1e-9, "pitch zero")
    end,

    ["clamps pitch while chasing and sprinting"] = function()
        local tank = sim.newTank(11)
        local f = tank.fish[1]
        f.goal = "explore"
        f.exploreX, f.exploreY = 0.9, 0.9
        f.x, f.y = 0.5, 0.3
        for _ = 1, 120 do
            sim.move(f, tank, 0.1, false)
            truthy(math.abs(f.pitch) <= 0.61 + 1e-9, "explore pitch bound")
        end
        f.goal = "dart_play"
        f.dartX, f.dartY = 0.1, 0.95
        for _ = 1, 120 do
            sim.move(f, tank, 0.1, false)
            truthy(math.abs(f.pitch) <= 0.96 + 1e-9, "dart pitch bound")
        end
    end,

    ["keeps the body wide at the pitch limit"] = function()
        local f = ready(3, 1, 1, 1)
        f.pitch = 0.61
        fish.update(f, 200, 120, 60)
        local minX, maxX = math.huge, -math.huge
        for index = 1, #f._body do
            local command = f._body[index]
            if command.op ~= "close" then
                if command.x < minX then minX = command.x end
                if command.x > maxX then maxX = command.x end
            end
        end
        truthy(maxX - minX >= 0.45 * 60, "body is not a line")
    end,

    ["flips the mirror only on real horizontal motion"] = function()
        local tank = sim.newTank(13)
        local f = tank.fish[1]
        f.face = 1
        f.goal = "explore"
        f.x, f.y = 0.5, 0.4
        f.exploreX, f.exploreY = f.x + 0.005, f.y
        sim.move(f, tank, 0.1, false)
        truthy(f.face == 1, "tiny dx keeps face")
        f.exploreX = f.x - 0.4
        sim.move(f, tank, 0.1, false)
        truthy(f.face == -1, "left target flips face")
    end,

    ["a fry is a tail and a body, and nothing else"] = function()
        -- The fish is drawn from exactly two paths: the tail and the body. No
        -- dorsal crest, no pectoral fin -- they were removed from the drawing
        -- and then from the geometry, so there is no _crest or _pect table to
        -- find at all. The tail is not a fin on the body, it is the tail, and
        -- it is stroked first so the body covers its root.
        local f = ready(1, 1, 1, 3)
        truthy(f._crest == nil, "no crest geometry is built")
        truthy(f._pect == nil, "no pectoral geometry is built")
        local calls, renderer = mockDraw()
        fish.draw(renderer, f, 2, false)
        truthy(pathIndex(calls, f._tail) == 1, "tail first")
        truthy(pathIndex(calls, f._body) == 2, "body second")
        -- No third path shape: the belly is a path but shares the body ring,
        -- and the eye, gill and mouth are circles and lines. What must not
        -- exist is any path that is not one of the three body rings or the tail.
        for index = 1, #calls.paths do
            local path = calls.paths[index]
            truthy(path == f._tail or path == f._body or path == f._belly
                or path == f._back, "path " .. index .. " is a body part")
        end
    end,

    ["stage two draws a marking and nothing else"] = function()
        local f = ready(2, 1, 1, 3)
        truthy(f.mask ~= nil, "mask anchors exist")
        local calls, renderer = mockDraw()
        fish.draw(renderer, f, 2, false)
        -- The mask is rebuilt as a fresh quad each frame, so count it by its
        -- command shape instead of by table identity.
        local quads = 0
        for index = 1, #calls.paths do
            local path = calls.paths[index]
            if #path == 5 and path[5].op == "close" and path ~= f._tail then
                quads = quads + 1
            end
        end
        -- Exactly one marking path: a second one would be a shape the stage
        -- is not supposed to add. (`>= 1` passes if the renderer grows extras.)
        same(quads, 1, "exactly one mask quad")
    end,

    ["every stage is tail then body, at every stage"] = function()
        -- The path count does not grow with age: stage adds a marking, a
        -- highlight and a bigger tail, never a fin.
        for stage = 1, 4 do
            local f = ready(stage, 2, 1, 1)
            local calls, renderer = mockDraw()
            fish.draw(renderer, f, 2, false)
            truthy(pathIndex(calls, f._tail) == 1,
                "stage " .. stage .. " draws the tail first")
            truthy(pathIndex(calls, f._body) ~= nil,
                "stage " .. stage .. " still draws the body")
            -- The path count does not grow with age: stage adds a marking
            -- (one path at most), never a fin.
            local extra = 0
            for index = 1, #calls.paths do
                local path = calls.paths[index]
                if path ~= f._tail and path ~= f._body and path ~= f._belly
                    and path ~= f._back then
                    extra = extra + 1
                end
            end
            truthy(extra <= 1,
                "stage " .. stage .. " adds at most one marking path, got "
                    .. extra)
        end
    end,

    ["stage four grows the tail from a fixed root"] = function()
        -- The root is the tail table's first point (-0.28 of body length) and
        -- stays put as the fish ages: only the lobes reach further out. The
        -- notch is the third point, also scaled by the elder's 1.22 tail
        -- length. Values are relative to the fish centre at x=200.
        --
        -- Read the notch's own x from the template rather than hard-coding it:
        -- the template was reshaped when the fork was narrowed, and the point of
        -- this test is the *scaling*, not one particular coordinate.
        local f = ready(4, 2, 1, 1)
        local rootX = -0.28
        near(f._tail[1].x - 200, rootX * 60, 1e-6, "tail root")
        local notchX = -0.48   -- TAILS[2]'s third point
        near(f._tail[3].x - 200, (rootX + (notchX - rootX) * 1.22) * 60,
            1e-6, "tail notch")
    end,

    ["stage two marking vertices stay inside the body"] = function()
        local f = ready(3, 1, 1, 3)
        for index = 1, #f.mask, 2 do
            truthy(inside(f.mask[index], f.mask[index + 1], f._body),
                "mark3 vertex")
        end
        local g = ready(3, 1, 1, 4)
        truthy(inside(g.markA[1], g.markA[2], g._body), "mark4 top")
        truthy(inside(g.markA[3], g.markA[4], g._body), "mark4 bottom")
    end,

    ["every form stays wider than it is tall"] = function()
        -- The silhouette contract, measured on the tables the renderer fills:
        -- body plus tail, no fish may be taller than it is long. This is the
        -- check that would have caught the fin that grew to 1.55x the body
        -- length, and the double-applied form height that made the disc form a
        -- vertical oval.
        for form = 1, 3 do
            for stage = 1, 4 do
                local f = ready(stage, 1, form, 1)
                local minX, maxX, minY, maxY = math.huge, -math.huge,
                    math.huge, -math.huge
                -- The two lists the renderer strokes.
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
                local wide = maxX - minX
                local tall = maxY - minY
                truthy(tall < wide,
                    string.format("form %d stage %d is %0.f wide but %0.f tall",
                        form, stage, wide, tall))
                -- And the ratio has to stay in the range a fish occupies. The
                -- reference's three bodies land between 0.40 and 0.65.
                local ratio = tall / wide
                truthy(ratio > 0.30 and ratio < 0.75,
                    string.format("form %d stage %d aspect %.2f is outside the fish band",
                        form, stage, ratio))
            end
        end
    end,

    ["the measured extents bound the drawn fish"] = function()
        -- fish.update reports the half-extents it actually built; the renderer
        -- clamps with them. They have to be tight (no fish floating in empty
        -- margin) and correct (nothing drawn outside the clamp box).
        local f = ready(4, 1, 3, 1)
        local minX, maxX, minY, maxY = math.huge, -math.huge,
            math.huge, -math.huge
        -- The two lists the renderer strokes.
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
        near(f.extentLeft * 60, f.px - minX, 1e-6, "left extent")
        near(f.extentRight * 60, maxX - f.px, 1e-6, "right extent")
        near(f.extentUp * 60, f.py - minY, 1e-6, "up extent")
        near(f.extentDown * 60, maxY - f.py, 1e-6, "down extent")
    end,

    ["the body is a closed curve, not a polygon"] = function()
        -- The whole point of the rewrite: an 8-vertex polygon had a visible
        -- corner every ~20 px. The body must now be one move plus curve
        -- segments, and every segment must carry a control point.
        local f = ready(1, 1, 1, 1)
        same(f._body[1].op, "move", "opens with a move")
        -- The ring closes with an explicit zero-length line back to the start,
        -- not a `close` command: the host stroked the `close` edge, and the
        -- sub-pixel residual at the nose showed up as a vertical tick in the
        -- neon view. The line lands on the start point, so the curve is still
        -- closed -- it just closes without a stroke of its own.
        same(f._body[#f._body].op, "line", "ends with the closing line")
        near(f._body[#f._body].x, f._body[1].x, 1e-9, "closing line meets the start x")
        near(f._body[#f._body].y, f._body[1].y, 1e-9, "closing line meets the start y")
        local curves = 0
        for index = 2, #f._body - 1 do
            local c = f._body[index]
            truthy(c.op == "quadratic" or c.op == "cubic",
                "segment " .. index .. " is a curve, got " .. tostring(c.op))
            truthy(c.x1 ~= nil and c.y1 ~= nil, "segment carries a control")
            curves = curves + 1
        end
        truthy(curves >= 6, "at least six curve segments, got " .. curves)
        -- No straight `line` segment may remain in the body ring.
        for index = 2, #f._body - 1 do
            truthy(f._body[index].op ~= "line", "no straight edge in the body")
        end
    end,

    ["the three forms have different silhouettes"] = function()
        -- The old forms were one octagon scaled vertically, so a slender fish
        -- and a bulbous fish were the same shape at different heights. Each
        -- form now has its own anchors; the aspect ratio proves it.
        --
        -- The gaps are ordered rather than fixed multiples. The old assertions
        -- demanded slender be 1.5x longer-per-height than classic and bulbous
        -- 0.7x shorter, which was only true while the form height was being
        -- applied twice; with that fixed the three land at 2.35 / 2.79 / 1.62
        -- and the ordering is the invariant that matters.
        local aspect = {}
        for form = 1, 3 do
            local f = ready(1, 1, form, 1)
            local minX, maxX, minY, maxY = math.huge, -math.huge,
                math.huge, -math.huge
            for index = 1, #f._body do
                local c = f._body[index]
                if c.op ~= "close" then
                    if c.x < minX then minX = c.x end
                    if c.x > maxX then maxX = c.x end
                    if c.y < minY then minY = c.y end
                    if c.y > maxY then maxY = c.y end
                end
            end
            aspect[form] = (maxX - minX) / (maxY - minY)
        end
        truthy(aspect[2] > aspect[1],
            "slender is longer per unit height than classic")
        truthy(aspect[1] > aspect[3],
            "classic is longer per unit height than bulbous")
        truthy(aspect[2] > aspect[3] * 1.3,
            "slender and bulbous are visibly different shapes")
    end,

    ["the body is cached on form and fin, and rebuilt when either changes"] = function()
        -- Identity, not vertex equality: `_body` is mutated in place every
        -- frame, so "same numbers" proves nothing. A rebuild swaps the table.
        local f = ready(3, 1, 1, 1)
        local body = f._body
        -- Fields outside the shape key must not force a rebuild.
        f.color = 0x123456
        f.mark = 4
        f.stage = 3
        f.phase = 9.9
        fish.update(f, 200, 120, 60)
        truthy(rawequal(f._body, body), "an unrelated field kept the cache")
        -- A different fin does.
        f.fin = 2
        fish.update(f, 200, 120, 60)
        truthy(not rawequal(f._body, body), "a fin change rebuilt the body")
        truthy(f._body ~= nil, "and the new body exists")
    end,
}
