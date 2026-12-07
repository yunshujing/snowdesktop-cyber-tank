-- main.lua - Cyber Tank (赛博鱼缸), a SnowDesktop API v2 widget.
-- snowwidget: allow-full-surface-content
--
-- One simulation, two views: a vector tank and an ASCII tank. The scene
-- geometry is shared between them (same water line, sand line, fish length,
-- decor anchors), so switching views never resizes the tank.

local sim = module.require("modules/sim.lua")
local fish = module.require("modules/fish.lua")
local ascii = module.require("modules/ascii.lua")
local persist = module.require("modules/persist.lua")
local rng = module.require("modules/rng.lua")
local scene = module.require("modules/scene.lua")
local driver = module.require("modules/driver.lua")
local color = module.require("modules/color.lua")
local decor = module.require("modules/decor.lua")
local scale = module.require("modules/scale.lua")
local geometry = module.require("modules/geometry.lua")
local neon = module.require("modules/neon.lua")
local safe = module.require("modules/safe.lua")

local MONO = resource.font("mono")

local KEY = "lua_widget.pocket_tank."
local SAVE_KEY = "save"
local SAVE_MS = 30000
-- Three views, one simulation. `mode` is the single user-facing choice; the
-- renderer's art direction is derived from it rather than being a second
-- setting the user has to reconcile. The old pair (mode=graphics|ascii plus
-- appearance=classic|neon) produced four combinations, one of which was
-- meaningless, and nothing on the settings page said which option belonged to
-- which view.
local MODE_LIVELY = "lively"     -- vector, painted
local MODE_NEON = "neon"         -- vector, line art on a lit ground
local MODE_CODE = "code"         -- character art
local MODES = { MODE_LIVELY, MODE_NEON, MODE_CODE }
local SPEEDS = { "1", "4", "16" }

local function isCode(mode) return mode == MODE_CODE end
local function isNeon(mode) return mode == MODE_NEON end

-- Map anything in storage onto one of the three modes. A save from 1.6 or
-- earlier carries mode=graphics|ascii and a separate appearance, so both are
-- consulted once and then the old key is ignored forever.
--
-- Deliberately not using oneOf(): this runs before oneOf is defined, and a
-- helper called above its own definition is nil at call time. The membership
-- test is three comparisons, which is cheaper than that bug.
local function isKnownMode(value)
    return value == MODE_LIVELY or value == MODE_NEON or value == MODE_CODE
end

local function resolveMode(storedMode, storedAppearance)
    if isKnownMode(storedMode) then return storedMode end
    if storedMode == "ascii" then return MODE_CODE end
    if storedMode == "graphics" then
        if storedAppearance == "neon" then return MODE_NEON end
        return MODE_LIVELY
    end
    -- No usable mode in storage: an explicit neon appearance still wins.
    if storedAppearance == "neon" then return MODE_NEON end
    return MODE_LIVELY
end

-- One background layer, shared by all three views.
--
-- `host` is transparent -- the host material shows through untouched. Every
-- other entry is a single theme colour. There is no night dimming, no per-view
-- scrim, no separate code theme, and no lit-box grey in neon: the theme colour
-- and the opacity setting are the whole background model. That is deliberate.
-- The previous stack had four things that could darken or replace the
-- background (night shade, water alpha, code scrim, neon ground tint), which
-- meant a change had to be made in three places and the views disagreed about
-- what "deep" looked like.
local BACKGROUNDS = {
    host = { transparent = true },
    deep = { color = 0x0D3A44 },
    twilight = { color = 0x1A2440 },
    lagoon = { color = 0x2E7D8C },
    kelp = { color = 0x1E4A3A },
    reef = { color = 0x2A5A6E },
    black = { color = 0x05080A },
    custom = { custom = true },
}

-- The floor is scenery, not background: it stays put whatever the background
-- opacity is, and one sand tone serves every theme because the fill is shaded
-- down to a near-black silhouette anyway.
local SAND_BASE = 0x7A6A42

-- Code-view ink that several draw sites share. Only the fields with a reader
-- live here; the wave/sand/plant tones were removed with the draws that used
-- them (the code view derives its own from the theme now).
local INK = {
    bubble = 0x7DD3FC,
    food = 0xFBBF24,
    spark = 0xFDE68A,
    impact = 0xFFFFFF,
}

-- The authored anchor of each drawn decor item. Critters are not here: they
-- live in `tank.critters` and the renderer reads their simulated position.
local DECOR = {
    castle = { x = 0.50 },
    coral = { x = 0.78 },
    rock = { x = 0.20 },
}

local ITEM_NAME = {
    plant = "item_plant",
    snail = "item_snail",
    coral = "item_coral",
    castle = "item_castle",
    urchin = "item_urchin",
    crab = "item_crab",
    seahorse = "item_seahorse",
    octopus = "item_octopus",
    fish = "item_fish",
    rock = "item_rock",
}

local function text(key, ...)
    return l10n.tr(KEY .. key, ...)
end

local function setting(key, fallback)
    local value = storage.get(key)
    if type(value) == "string" and value ~= "" then return value end
    return fallback
end

-- The host stores a bool setting as a number (1/0) in the widget storage, not
-- as a Lua boolean: `settings.get` reports `true` but `storage.get` hands back
-- `1`. Without the numeric branch a bool setting reads as its fallback every
-- time, which is why the old stats badge never turned on from the settings page
-- and why creative mode looked broken on the live host while every unit test
-- passed.
local function settingBool(key, fallback)
    local value = storage.get(key)
    if type(value) == "boolean" then return value end
    if type(value) == "number" then return value ~= 0 end
    if value == "true" or value == "1" then return true end
    if value == "false" or value == "0" then return false end
    return fallback
end

local function settingNumber(key, fallback, low, high)
    local value = tonumber(storage.get(key)) or fallback
    if low and value < low then value = low end
    if high and value > high then value = high end
    return value
end

local function settingColor(key, fallback)
    local value = storage.get(key)
    if type(value) == "number" then return math.floor(value) end
    if type(value) == "string" then
        local hex = value:match("^#?(%x%x%x%x%x%x)$")
        if hex then return tonumber(hex, 16) end
        local number = tonumber(value)
        if number then return math.floor(number) end
    end
    return fallback
end

local function oneOf(value, list, fallback)
    for index = 1, #list do
        if list[index] == value then return value end
    end
    return fallback
end

local function clamp(value, low, high)
    if value < low then return low end
    if value > high then return high end
    return value
end

local function isNight(now)
    local parts = time.parts(now)
    local hour = parts and parts.hour or 12
    return hour >= 22 or hour < 7
end

local shade = color.shade

local function mixColor(a, b, t)
    local ar, ag, ab = math.floor(a / 65536) % 256, math.floor(a / 256) % 256, a % 256
    local br, bg2, bb = math.floor(b / 65536) % 256, math.floor(b / 256) % 256, b % 256
    local r = math.floor(ar + (br - ar) * t + 0.5)
    local g = math.floor(ag + (bg2 - ag) * t + 0.5)
    local bl = math.floor(ab + (bb - ab) * t + 0.5)
    return r * 65536 + g * 256 + bl
end

local measureCache = {}
local measureCount = 0
-- A bounded cache. Keys include the value being measured, so a counter that
-- keeps growing ("12", "13", ...) mints a new key per value; without a cap the
-- table grows for the life of the widget. Dropping it wholesale is fine --
-- a measurement costs one host call.
local MEASURE_LIMIT = 512

local function measure(value, size, font)
    local key = value .. "|" .. string.format("%.1f", size)
    if font then key = key .. "|mono" end
    local hit = measureCache[key]
    if hit then return hit.width, hit.height end
    local result = draw.measureText(value, size, 0, false, font)
    if measureCount >= MEASURE_LIMIT then
        measureCache = {}
        measureCount = 0
    end
    measureCache[key] = result
    measureCount = measureCount + 1
    return result.width, result.height
end

-- Settings, grouped by *what the option belongs to*, because the flat list was
-- the actual complaint: eleven fields in one column, with "code theme" and
-- "water opacity" sitting next to each other and nothing saying that one only
-- affects the code view and the other only the vector views. Each group names
-- the view it applies to in its own label, so an option's owner is readable
-- before its description is.
local settings = {
    groups = {
        {
            id = "view",
            label = l10n.tr("lua_widget.pocket_tank.group_view"),
            description = l10n.tr("lua_widget.pocket_tank.group_view_help"),
            defaultExpanded = true,
        },
        {
            id = "scene",
            label = l10n.tr("lua_widget.pocket_tank.group_scene"),
            description = l10n.tr("lua_widget.pocket_tank.group_scene_help"),
            defaultExpanded = true,
        },
        {
            id = "misc",
            label = l10n.tr("lua_widget.pocket_tank.group_misc"),
            defaultExpanded = true,
        },
    },
    fields = {
        -- The one choice that decides which view you are looking at.
        --
        -- The storage key is `view`, not `mode`. A save from 1.6 has
        -- `mode = "graphics"`, and the host validates a stored select value
        -- against this field's options at load time -- before setup() runs --
        -- so reusing the old key made the widget refuse to load with
        -- invalidSelection. A new key means the host finds nothing to
        -- validate; setup() then reads the legacy keys once and migrates.
        {
            key = "view",
            group = "view",
            label = l10n.tr("lua_widget.pocket_tank.settings_mode"),
            description = l10n.tr("lua_widget.pocket_tank.settings_mode_help"),
            type = "select",
            default = MODE_LIVELY,
            options = MODES,
            optionLabels = {
                l10n.tr("lua_widget.pocket_tank.mode_lively"),
                l10n.tr("lua_widget.pocket_tank.mode_neon"),
                l10n.tr("lua_widget.pocket_tank.mode_code"),
            },
        },
        {
            key = "speed",
            group = "view",
            label = l10n.tr("lua_widget.pocket_tank.settings_speed"),
            description = l10n.tr("lua_widget.pocket_tank.settings_speed_help"),
            type = "select",
            default = "1",
            options = SPEEDS,
            optionLabels = {
                l10n.tr("lua_widget.pocket_tank.speed_1"),
                l10n.tr("lua_widget.pocket_tank.speed_4"),
                l10n.tr("lua_widget.pocket_tank.speed_16"),
            },
        },
        -- Background, colour and opacity. One set, all three views: the code
        -- view reads exactly these now, so there is no `showWhen` hiding them
        -- and nothing to keep in sync between views.
        {
            key = "background",
            group = "scene",
            label = l10n.tr("lua_widget.pocket_tank.settings_background"),
            description = l10n.tr("lua_widget.pocket_tank.settings_background_help"),
            type = "select",
            default = "deep",
            options = { "host", "deep", "twilight", "lagoon", "kelp", "reef",
                "black", "custom" },
            optionLabels = {
                l10n.tr("lua_widget.pocket_tank.bg_host"),
                l10n.tr("lua_widget.pocket_tank.bg_deep"),
                l10n.tr("lua_widget.pocket_tank.bg_twilight"),
                l10n.tr("lua_widget.pocket_tank.bg_lagoon"),
                l10n.tr("lua_widget.pocket_tank.bg_kelp"),
                l10n.tr("lua_widget.pocket_tank.bg_reef"),
                l10n.tr("lua_widget.pocket_tank.bg_black"),
                l10n.tr("lua_widget.pocket_tank.bg_custom"),
            },
        },
        {
            key = "bgColor",
            group = "scene",
            label = l10n.tr("lua_widget.pocket_tank.settings_bgcolor"),
            description = l10n.tr("lua_widget.pocket_tank.settings_bgcolor_help"),
            type = "color",
            default = 0x0E3A4E,
            showWhen = { key = "background", operator = "equals",
                value = "custom" },
        },
        {
            key = "waterAlpha",
            group = "scene",
            label = l10n.tr("lua_widget.pocket_tank.settings_wateralpha"),
            description = l10n.tr("lua_widget.pocket_tank.settings_wateralpha_help"),
            type = "range",
            default = 100,
            min = 0,
            max = 100,
            step = 5,
        },
        {
            key = "creative",
            group = "misc",
            label = l10n.tr("lua_widget.pocket_tank.settings_creative"),
            description = l10n.tr("lua_widget.pocket_tank.settings_creative_help"),
            type = "bool",
            default = false,
        },
    },
}

-- The sand-dollar figure as the UI prints it. Creative mode means the balance
-- is unlimited, so it reads as the infinity glyph everywhere the balance is
-- shown -- the shop header, the context menu -- and the price column simply
-- falls out of "can I afford it", which is always yes. One function, so the
-- two surfaces can never disagree about whether the tank is infinite or not.
local function sandLabel(model)
    if model.tank.creative then return "\u{221E}" end
    return tostring(math.floor(model.tank.sd))
end

-- Writes the tank to its one storage slot. While `saveBlocked` is set the write
-- is skipped: `setup` found a save it could not read, moved the original to
-- `save.unreadable`, and started a fresh tank. Overwriting the live key now
-- would destroy the only copy of the old tank before the player ever saw it.
local function saveNow(model)
    if model.saveBlocked then return end
    model.tank.lastSeen = time.now()
    storage.set(SAVE_KEY, persist.save(model.tank))
end

local function requestSim(model)
    local ok, err = animation.requestFrame("sim")
    if not ok then
        if err == "reducedMotion" or err == "previewUnavailable" then
            model.reduced = true
        elseif err == "hidden" then
            -- A hidden widget retries, but not forever. `schedule.after` replaces
            -- by id, so this never stacks -- the problem was that nothing ever
            -- stopped it: while the widget stayed hidden the timer re-armed
            -- itself on every fire and ran for the life of the instance, once
            -- per `whenHidden` throttle window (5 s), which is 720 host events
            -- an hour for a tank nobody is looking at. A handful of attempts
            -- covers a host that is merely mid-transition; past that the
            -- visibility event is what brings the driver back, so the chain
            -- simply stops.
            model.hiddenRetries = (model.hiddenRetries or 0) + 1
            if model.hiddenRetries <= sim.HIDDEN_RETRY_LIMIT then
                schedule.after("driverRetry", 1500)
            end
        end
    else
        -- A successful frame refills the budget, so a second long hide later in
        -- the instance's life gets the same handful of attempts as the first
        -- instead of the leftovers from the first one.
        model.hiddenRetries = 0
    end
    return ok
end

-- Every entry point that can legitimately restart the animation (view change,
-- visibility return, unpause, boot retry) comes through here, and each one gets
-- the same chance to clear a stale `reduced` flag. The flag used to be set
-- once and never cleared, so turning the system's reduce-motion preference back
-- off left the tank frozen until the widget was restarted.
local function startDriver(model)
    if isCode(model.mode) then
        animation.cancelFrame("sim")
        return
    end
    if model.paused then return end
    local wasReduced = model.reduced
    model.reduced = false
    if not requestSim(model) and wasReduced then
        -- The refusal is retried on every entry point, so a host that still
        -- says "reducedMotion" re-sets the flag on the next call.
        model.reduced = true
    end
end

local function toast(model, key, count)
    model.toastKey = key
    -- Cleared, not left at the previous value: a plain key raised after a
    -- counted one would otherwise reach the render site still carrying the old
    -- count and hand `l10n.tr` an argument its string has no `{0}` for.
    model.toastCount = count or nil
    -- Wall-clock, not sim time: a toast raised while paused (reset and pause
    -- both do it) would never expire, because `tank.t` stops advancing.
    model.toastUntil = time.now() + 3000
end

local function feedAt(model, x, y)
    local nowMs = time.now()
    if nowMs - (model.lastFeedMs or 0) < 250 then return end
    local ok, reason = sim.feed(model.tank, x, y)
    if not ok and reason == "full" then
        toast(model, "toast_feed_full")
    end
    model.lastFeedMs = nowMs
end

local function setup(_context)
    if storage.get("driverState") ~= nil then storage.remove("driverState") end
    local now = time.now()
    local seed = (now % 100000) + 1
    local tank
    local saved = storage.get(SAVE_KEY)
    if type(saved) == "table" then
        tank = persist.load(saved, rng.new(seed))
        if tank then
            local offline = persist.offlineSeconds(saved.lastSeen, now)
            sim.advanceOffline(tank, offline)
        end
    end
    -- A save that exists but does not load is not the same as no save at all.
    -- `persist.load` returns nil for a version it does not understand and for a
    -- save whose fish array is empty or malformed, and `setup` used to fall
    -- through to a brand new tank either way -- then `saveNow` overwrote the
    -- only copy of the player's tank 30 seconds later, silently, with no toast
    -- and no backup slot. Bumping `persist.VERSION` without a migration would
    -- have wiped every existing save that way.
    --
    -- So when a save is present but unreadable, keep it: move it aside under a
    -- second key and stop autosaving until the player acts. A tank they can see
    -- and a save they can still recover beats a fresh tank that destroys the
    -- old one. `saveBlocked` is cleared by any explicit save-worthy action
    -- (buying, selling, feeding, resetting), so the widget recovers on its own
    -- once the player decides the new tank is the one they want.
    local saveBlocked = false
    if not tank and saved ~= nil then
        storage.set(SAVE_KEY .. ".unreadable", saved)
        saveBlocked = true
        tank = sim.newTank(seed)
    end
    if not tank then tank = sim.newTank(seed) end

    -- Creative mode does exactly one thing: purchases are free. It does not
    -- pre-fill the tank. Unlocking the whole roster on switch-on meant the
    -- animals appeared before they were bought, the counts started at their
    -- caps, and the shop's + and - buttons had nothing left to do.
    tank.creative = settingBool("creative", false)

    local model = {
        tank = tank,
        -- New key first; the legacy pair is only consulted when `view` is
        -- absent, which is the one-time migration path.
        mode = resolveMode(setting("view", nil) or setting("mode", nil),
            setting("appearance", nil)),
        speed = tonumber(setting("speed", "1")) or 1,
        -- Derived, never stored: the art direction is a function of the mode,
        -- so the two can never disagree.
        appearance = isNeon(resolveMode(setting("view", nil)
            or setting("mode", nil), setting("appearance", nil)))
            and "neon" or "classic",
        background = oneOf(setting("background", "deep"),
            { "host", "deep", "twilight", "lagoon", "kelp", "reef", "black",
                "custom" }, "deep"),
        bgColor = settingColor("bgColor", 0x0E3A4E),
        waterAlpha = settingNumber("waterAlpha", 100, 0, 100),
        paused = false,
        reduced = false,
        shopOpen = false,
        saveBlocked = saveBlocked,
        night = isNight(now),
        confirmReset = 0,
        lastFeedMs = 0,
        lastAdvanceMs = now,
        lastFrameMs = now,
        toastKey = nil,
        toastUntil = 0,
        plants = {},
    }

    -- Kelp bed. The reference grows tall, thin blades in two clusters with a
    -- clear lane of open water between them; that silhouette is the tank.
    model.plants = {}
    local bed = {
        -- x, height fraction, depth
        { 0.030, 0.52, 0.30 }, { 0.058, 0.74, 0.10 }, { 0.082, 0.60, 0.22 },
        { 0.105, 0.86, 0.00 }, { 0.128, 0.50, 0.30 }, { 0.152, 0.68, 0.12 },
        { 0.178, 0.92, 0.00 }, { 0.202, 0.58, 0.24 }, { 0.226, 0.78, 0.06 },
        { 0.250, 0.44, 0.34 }, { 0.274, 0.66, 0.16 }, { 0.298, 0.54, 0.28 },
        { 0.330, 0.30, 0.36 },
        { 0.640, 0.26, 0.36 }, { 0.672, 0.48, 0.28 }, { 0.700, 0.70, 0.14 },
        { 0.726, 0.42, 0.30 }, { 0.752, 0.84, 0.02 }, { 0.778, 0.56, 0.22 },
        { 0.804, 0.74, 0.08 }, { 0.830, 0.46, 0.32 }, { 0.856, 0.88, 0.00 },
        { 0.882, 0.62, 0.18 }, { 0.908, 0.50, 0.28 }, { 0.934, 0.72, 0.10 },
        { 0.962, 0.56, 0.22 }, { 0.988, 0.40, 0.34 },
    }
    for index = 1, #bed do
        model.plants[index] = {
            x = bed[index][1],
            h = bed[index][2],
            depth = bed[index][3],
            phase = index * 0.83,
        }
    end
    for index = 1, #model.plants do
        local blade = {}
        for step = 1, 8 do
            blade[step] = { op = step == 1 and "move" or "line", x = 0, y = 0 }
        end
        model.plants[index].cmds = blade
    end

    model.sandCmds = {
        { op = "move", x = 0, y = 0 },
        { op = "line", x = 0, y = 0 },
        { op = "line", x = 0, y = 0 },
        { op = "line", x = 0, y = 0 },
        { op = "line", x = 0, y = 0 },
        { op = "line", x = 0, y = 0 },
        { op = "line", x = 0, y = 0 },
        { op = "line", x = 0, y = 0 },
        { op = "close" },
    }

    startDriver(model)
    schedule.after("driverBoot", 800)
    schedule.every("tick", 100, { whenHidden = "pause" })
    schedule.every("autosave", SAVE_MS, { whenHidden = "pause" })
    schedule.every("clock", 60000, { whenHidden = "pause" })
    return model
end

-- The background, as one value plus one opacity.
--
-- Returns the single theme colour (nil when the background is transparent) and
-- the sand tone. There is no second stop and no night shade: the caller draws
-- exactly one gradient from the colour, and the opacity setting is the only
-- thing between the scene and the wallpaper.
local function bgColor(model)
    local theme = BACKGROUNDS[model.background] or BACKGROUNDS.deep
    if theme.transparent then return nil, SAND_BASE end
    local color = theme.custom and model.bgColor or theme.color
    return color or BACKGROUNDS.deep.color, SAND_BASE
end

local function fishLength(w, h, stage)
    return geometry.fishLength(w, h, sim.stageScale(stage))
end

-- ---------------------------------------------------------------------------
-- Vector scene
-- ---------------------------------------------------------------------------

local function drawWater(model, w, h, themeColor, sandColor)
    -- One layer: the theme colour at the chosen opacity, and nothing else.
    --
    -- What used to be here and why it is gone:
    --   * night shading -- it darkened the background by 45-55% on a clock
    --     schedule, so the same theme looked like two different colours
    --     depending on the hour, and it had to be re-applied in every view.
    --   * a separate neon ground (lit grey box + glass band) -- it replaced the
    --     chosen theme with a grey slab, so "background" did nothing in neon.
    --   * glow discs, light shafts, vignette, caustics, surface sheen -- all
    --     additional layers on top of the background, each with its own alpha.
    -- The ask was one layer: transparent, or a theme colour, with an opacity
    -- slider. That is what this draws.
    local alpha = clamp(model.waterAlpha / 100, 0, 1)
    local neonMode = model.appearance == "neon"
    if themeColor and alpha > 0 then
        -- A gentle vertical falloff, not a flat fill: a flat rectangle reads as
        -- a UI panel, and the falloff is what makes it read as water. Both
        -- stops come from the one theme colour, so it is still one layer.
        local top = themeColor
        local bottom = shade(themeColor, -0.38)
        local mid = mixColor(top, bottom, 0.55)
        draw.gradientRect(0, 0, w, h * 0.6, top, mid, "vertical", 0, alpha)
        draw.gradientRect(0, h * 0.6, w, h * 0.4, mid, bottom, "vertical", 0,
            alpha)
    end

    local sandH = h * 0.14
    local base = h - sandH
    local cmd = model.sandCmds
    cmd[1].x, cmd[1].y = 0, h
    cmd[2].x, cmd[2].y = 0, base + sandH * 0.10
    cmd[3].x, cmd[3].y = w * 0.18, base - sandH * 0.05
    cmd[4].x, cmd[4].y = w * 0.42, base + sandH * 0.13
    cmd[5].x, cmd[5].y = w * 0.66, base - sandH * 0.07
    cmd[6].x, cmd[6].y = w * 0.84, base + sandH * 0.08
    cmd[7].x, cmd[7].y = w, base - sandH * 0.02
    cmd[8].x, cmd[8].y = w, h
    -- cmd[9] used to repeat (w, h), which emitted a zero-length line in a path
    -- that is drawn every frame. `close` already returns to the start point.
    -- The floor is scenery, not background: it is drawn at full strength in
    -- every view and at every opacity, because it is what the plants and
    -- critters stand on. A nearly black silhouette, as in the reference.
    if not neonMode then
        draw.path(cmd, { fillColor = shade(sandColor, -0.80), alpha = 0.94 })
        for index = 1, 14 do
            local px = ((index * 0.137) % 1) * w
            local py = h - sandH * (0.12 + ((index * 0.41) % 1) * 0.72)
            local r = math.max(0.8, h * (0.0035 + (index % 3) * 0.0018))
            local tone = index % 3 == 0 and shade(sandColor, -0.46)
                or shade(sandColor, -0.88)
            draw.circle(px, py, r, tone, 0.45)
        end
    end

    -- Sand lip: the only line the floor gets, and the one place the two views
    -- differ, because neon draws the seabed as a bright polyline rather than a
    -- filled band.
    local lip = shade(sandColor, 0.02)
    if neonMode then
        local edges = {
            { 0, base + sandH * 0.10, w * 0.18, base - sandH * 0.05 },
            { w * 0.18, base - sandH * 0.05, w * 0.42, base + sandH * 0.13 },
            { w * 0.42, base + sandH * 0.13, w * 0.66, base - sandH * 0.07 },
            { w * 0.66, base - sandH * 0.07, w * 0.84, base + sandH * 0.08 },
            { w * 0.84, base + sandH * 0.08, w, base - sandH * 0.02 },
        }
        for index = 1, #edges do
            local e = edges[index]
            for step = 2, 1, -1 do
                draw.line(e[1], e[2], e[3], e[4], 1 + step * 2.2, neon.FLOOR,
                    0.06 * (3 - step))
            end
            draw.line(e[1], e[2], e[3], e[4], 1.2, neon.FLOOR, 0.9)
        end
    else
        draw.line(0, base + sandH * 0.10, w * 0.18, base - sandH * 0.05, 1,
            lip, 0.20)
        draw.line(w * 0.18, base - sandH * 0.05, w * 0.42, base + sandH * 0.13,
            1, lip, 0.20)
        draw.line(w * 0.42, base + sandH * 0.13, w * 0.66, base - sandH * 0.07,
            1, lip, 0.20)
        draw.line(w * 0.66, base - sandH * 0.07, w * 0.84, base + sandH * 0.08,
            1, lip, 0.20)
        draw.line(w * 0.84, base + sandH * 0.08, w, base - sandH * 0.02, 1,
            lip, 0.20)
    end
end

local function drawPlant(plant, baseX, baseY, height, w, h, t, index, night,
    appearance, force)
    -- The neon bed is sparser on purpose: the photograph keeps four or five
    -- blades at the two edges and a wide open middle. Twenty-seven blades read
    -- as a forest and push the fish out of the glass. A blade the player paid
    -- for is exempt: its index is beyond the bed, so the keep pattern would
    -- have culled it and the purchase would show nothing in this view.
    --
    -- This test used to sit *after* the eight-node loop, so in neon mode 18 of
    -- the 27 blades ran two math.sin per node and then returned without
    -- drawing: 324 wasted trig calls a frame, in a callback with a documented
    -- execution quota. Hoisting it costs nothing -- the culled blades'
    -- `cmds` values are never read by anything.
    if appearance == "neon" and not force and not neon.keepBlade(index) then
        return
    end
    -- A blade is one stroked path with five points: root, two mid nodes, a
    -- knee, and the tip. The sway grows with height so the base stays planted.
    --
    -- The old `sway` local was replaced by the travelling `bow` below; it was
    -- never read after that change.
    local phase = plant.phase or 0
    local knot = math.sin(t * 1.28 + phase * 1.7) * height * 0.055
    -- Eight nodes. The offset is a travelling wave, not a bow: the blade
    -- snakes in an S, which is what kelp does and what a linear lean cannot
    -- fake.
    local cmds = plant.cmds
    local amp = height * (0.10 + 0.05 * (index % 3))
    local wave = math.sin(t * 0.9 + phase) * 0.55
    for step = 0, 7 do
        local u = step / 7
        local bow = (math.sin(phase * 2.1 + u * 5.4 + wave) - math.sin(phase * 2.1 + wave))
            * amp * u
        cmds[step + 1].x = baseX + bow + knot * u * u
        cmds[step + 1].y = baseY + height * 0.02 - height * u
    end

    local depth = plant.depth or 0
    local base = ({ 0x2E7D46, 0x3A8A4E, 0x27693C, 0x35855A })[index % 4 + 1]
    local neonMode = appearance == "neon"
    if neonMode then base = neon.KELP[index % #neon.KELP + 1] end
    if night then base = shade(base, -0.35) end
    local stroke = shade(base, depth * 0.55 - 0.12)
    local tip = shade(base, 0.42 - depth * 0.3)
    if neonMode then
        -- Thin core plus a tight halo. A wide halo turned the bed into fog;
        -- the reference keeps a crisp line with only a narrow bloom.
        local bladeW = neon.bladeWidth(h, depth)
        for step = 2, 1, -1 do
            draw.path(cmds, {
                strokeColor = base,
                -- Every stroke width in the package goes through the guard;
                -- this was the one path thickness that did not.
                thickness = safe.thickness(
                    bladeW * (1 + step * neon.BLADE_HALO_SPREAD)),
                alpha = neon.BLADE_HALO_ALPHA * (3 - step),
            })
        end
        draw.path(cmds, {
            strokeColor = stroke, thickness = safe.thickness(bladeW),
            alpha = 0.98 - depth * 0.3,
        })
    else
        draw.path(cmds, {
            strokeColor = stroke,
            thickness = safe.thickness(
                math.max(1.4, h * (0.0092 - depth * 0.0028))),
            alpha = 0.95 - depth * 0.3,
        })
    end
    -- Tip highlight: the last third is lighter, which is what reads as kelp
    -- rather than a wire.
    for step = 5, 6 do
        draw.line(cmds[step].x, cmds[step].y, cmds[step + 1].x,
            cmds[step + 1].y, math.max(0.8, h * 0.0040), tip,
            0.35 + (step - 4) * 0.22)
    end

    -- One leaf off a mid node on the outer side. In the neon view the blades
    -- are hairlines and a fanned leaf on every node turned the bed into a
    -- scribble, so the leaves go.
    if neonMode then return end
    local leaf = height * 0.14
    local side = index % 2 == 0 and 1 or -1
    draw.line(cmds[3].x, cmds[3].y, cmds[3].x + side * leaf * 0.85,
        cmds[3].y - leaf * 0.62, math.max(1.1, h * 0.0068),
        shade(base, 0.10 - depth * 0.2), 0.7)
    if index % 3 == 0 then
        draw.line(cmds[4].x, cmds[4].y, cmds[4].x - side * leaf * 0.7,
            cmds[4].y - leaf * 0.5, math.max(1, h * 0.0060),
            shade(base, 0.06 - depth * 0.2), 0.6)
    end
end

-- Where the nth copy of a decor item stands. The first copy keeps the
-- authored anchor; each further one steps sideways along the sand, wrapping
-- inside the tank, so three rocks are three rocks rather than one rock drawn
-- three times on the same pixel.
local function decorX(baseX, index, w)
    -- Copies of one decor kind spread across the sand. A fixed pitch wraps onto
    -- itself after a handful of copies (there is no cap on the count), so the
    -- position is a low-discrepancy sequence over the whole band instead: the
    -- nth copy lands at a fraction of the span that keeps successive copies
    -- apart for any count, and copy 1 keeps its authored anchor.
    if index <= 1 then return baseX end
    local lo, hi = w * 0.10, w * 0.90
    local span = hi - lo
    local u = ((index - 1) * 0.6180339887) % 1
    return lo + u * span
end

local function decorCount(model, id)
    local n = model.tank.counts and model.tank.counts[id] or 0
    return math.floor(tonumber(n) or 0)
end

-- How many of one decor kind are actually painted. The shop has no cap on
-- purpose (`sim.itemCap` returns a sentinel and a test asserts it), and
-- `persist.load` lets a save carry up to 999 of each, so a legal save can ask
-- for 4 x 999 = 3996 draw groups per frame. `drawCastle` alone allocates a
-- 13-entry command table per copy per frame, and the host's per-callback
-- execution quota already killed this widget once at 589 draw calls. The count
-- the player owns is untouched -- only the drawing stops, past the point where
-- another copy is distinguishable on the sand anyway.
local function decorDrawCount(model, id)
    return math.min(decorCount(model, id), sim.DECOR_DRAW_CAP)
end

-- One pass of the kelp bed. "back" draws the far blades, "front" the near
-- ones; the renderer sandwiches the fish between the two so a blade can cross
-- in front of a fish instead of every fish sitting on top of the whole bed.
local function drawPlants(model, w, h, sandTop, layer)
    local t = model.tank.t
    local count = #model.plants
    -- A narrow card cannot carry the full bed: the blades would hide the fish.
    -- Drop every other blade below 260 px of width and shorten the rest.
    local narrow = w < 260
    local shrink = narrow and 0.72 or 1
    for index = 1, count do
        local plant = model.plants[index]
        local depth = plant.depth or 0
        local skip = narrow and index % 2 == 0
        local isBack = depth >= 0.2
        if not skip and (layer == "back") == isBack then
            drawPlant(plant, plant.x * w, sandTop + h * depth * 0.03,
                h * plant.h * shrink, w, h, t, index, model.night,
                model.appearance)
        end
    end
    -- The shop plant is a pair of brighter fronds in the open lane, and the
    -- count is real: buying it twice draws two pairs, stepped sideways by the
    -- same low-discrepancy spread the other decor uses. `force` bypasses the
    -- neon keep pattern -- these blades are not part of the bed it thins.
    if layer == "front" then
        local first = #model.plants - 1
        for copy = 1, decorDrawCount(model, "plant") do
            local pairX = decorX(0.44 * w, copy, w)
            local pairShift = (copy - 1) * w * 0.035
            drawPlant(model.plants[first], pairX, sandTop, h * 0.40, w, h,
                t + 2 + copy, first, model.night, model.appearance, true)
            drawPlant(model.plants[first + 1], pairX + pairShift + w * 0.035,
                sandTop, h * 0.32, w, h, t + 3 + copy, first + 1,
                model.night, model.appearance, true)
        end
    end
end

local function drawCastle(w, x, baseY, night, appearance)
    local shape = decor.castle(w)
    local commands = {}
    for index = 1, #shape.points do
        local point = shape.points[index]
        commands[index] = {
            op = index == 1 and "move" or "line",
            x = x + point.x,
            y = baseY + point.y,
        }
    end
    commands[#commands + 1] = { op = "close" }
    local neonMode = appearance == "neon"
    local ink = night and shade(neon.CASTLE, -0.30) or neon.CASTLE
    local door = shape.door
    local pole = shape.pole
    local flag = shape.flag
    if neonMode then
        -- Outline only, with the door and the flag as strokes. A filled castle
        -- was the largest painted shape left in the neon view, and a grey slab
        -- that size swallows the line art in front of it.
        local core = safe.thickness(math.max(1.2, w * 0.004))
        draw.path(commands, { strokeColor = ink, thickness = core, alpha = 0.9 })
        draw.strokeRect(x + door.x, baseY + door.y, door.width, door.height,
            ink, door.radius, core, 0.8)
        draw.line(x, baseY + pole.y1, x, baseY + pole.y2, pole.width, ink, 0.85)
        draw.path({
            { op = "move", x = x + flag[1].x, y = baseY + flag[1].y },
            { op = "line", x = x + flag[2].x, y = baseY + flag[2].y },
            { op = "line", x = x + flag[3].x, y = baseY + flag[3].y },
            { op = "close" },
        }, { strokeColor = ink, thickness = core, alpha = 0.85 })
    else
        draw.path(commands, {
            fillColor = color.dim(0x9A8C74, night), alpha = 0.55,
        })
        draw.rect(x + door.x, baseY + door.y, door.width, door.height,
            color.dim(0x3A3126, night), door.radius, 0.55)
        draw.line(x, baseY + pole.y1, x, baseY + pole.y2, pole.width,
            color.dim(0x8A7C66, night), 0.7)
        draw.path({
            { op = "move", x = x + flag[1].x, y = baseY + flag[1].y },
            { op = "line", x = x + flag[2].x, y = baseY + flag[2].y },
            { op = "line", x = x + flag[3].x, y = baseY + flag[3].y },
            { op = "close" },
        }, { fillColor = color.dim(0xC85A5A, night), alpha = 0.7 })
    end
end

-- One frame's drawing roster, filled by `planAnimals` at the top of a render
-- pass. Fish and critters spend the same per-callback execution quota, so they
-- are admitted from one shared ceiling (`sim.ANIMAL_DRAW_CAP`). Past the ceiling
-- the simulation still runs every animal -- they keep swimming, eating and
-- ageing -- and only the drawing stops, which is the same trade
-- `sim.DECOR_DRAW_CAP` makes. Without this, a legal save carrying 999 of each
-- critter kind asked the renderer for five thousand animals in one callback and
-- blanked the card.
--
-- The scratch tables are reused every frame on purpose. This runs on each frame
-- of every view, and the code view already sits close to the host's
-- per-callback quota: allocating three tables a frame was enough to push the
-- live host over while the wider preview budget still passed.
local framePlan = { fish = 0, critterKind = {} }
local planScratch = { counts = framePlan.critterKind, totals = {}, order = {} }

local function planAnimals(model)
    framePlan.fish = sim.planDraw(model.tank, planScratch)
end

-- How many fish this frame draws. All three fish loops read it, so the two
-- depth layers and the food-cover cache agree on the same set.
local function fishDrawCount()
    return framePlan.fish
end

-- Every live animal of a kind, in the order they were added, trimmed to what
-- this frame's roster admitted. All five critter paths loop over this: the tank
-- can hold any number of one kind, and the first version of the count feature
-- rendered only the first, so buying a second snail changed the shop and
-- nothing in the tank.
local function critterStates(model, kind)
    local list = model.tank.critters
    if type(list) ~= "table" then return {} end
    local allowed = framePlan.critterKind[kind] or 0
    if allowed <= 0 then return {} end
    local out = {}
    for index = 1, #list do
        if list[index].kind == kind then
            out[#out + 1] = list[index]
            if #out >= allowed then break end
        end
    end
    return out
end

-- How big a critter is drawn, as a multiple of its base size. One function for
-- all five, and it reads the same two fields a fish does: `grow` is the swell
-- from eating, `excite` is the short pulse. The five call sites used to each
-- spell out `(1 + 0.30 * pulse)` and none of them read `grow` at all, so a
-- critter that ate never got bigger -- which is why the animals looked like
-- they were not really feeding.
--
-- It delegates to scale.fishSize so the excite weight cannot drift: the
-- hard-coded 0.30 here had already fallen behind the fish's 0.35, which made a
-- fed critter swell less than a fed fish. scale.fishSize(1, grow, pulse) is
-- exactly this multiplier, from the one module that owns the number.
local function critterScale(state)
    if not state then return 1 end
    -- The eased pair, so a critter's swell comes in over the same tenth of a
    -- second a fish's does instead of landing in one frame.
    local grow, pulse = sim.drawn(state)
    return scale.fishSize(1, grow, pulse, false)
end

-- The feeding reaction is size only: an animal that just ate swells for a
-- moment and settles back. There used to be rings, a flash and a spray of
-- sparks around every animal, which read as "fish food orbiting the fish"
-- rather than as the animal reacting. All of that is gone, in all three views.
--
-- The swell comes from f.excite decaying in sim.step and being fed to
-- scale.fishSize(), so it is one number the renderers already read -- there is
-- no per-view effect code left to disagree about.

-- Seahorse. A curled animal, so the whole body is one curved spine: an S from
-- the crown down to the tail, which rolls into a spiral. Drawn as a stroked
-- polyline plus a tube snout and a dorsal fin -- not a stack of circles, which
-- is what makes a seahorse read as a shrimp with a hat.
--
-- Hand-written primitives on purpose. The geometry module that replaced this
-- in 1.12 smoothed the bends with quadratics and the animal turned into a
-- vector mascot; the polyline joints are what make it look drawn.
local function drawSeahorse(model, w, h, sandTop, night, appearance)
    for _, state in ipairs(critterStates(model, "seahorse")) do
    local x, y = scene.critterAnchor("seahorse", state.x, state.y,
        w, h, sandTop)
    local phase = state.phase or 0
    local face = state.face or 1
    local size = math.max(6, w * 0.034) * critterScale(state)
    local neonMode = appearance == "neon"

    -- One envelope table feeds both the draw and the edge clamp, so a swollen
    -- animal cannot be drawn outside the box it was pushed into. The third
    -- return is the size to draw with: a seahorse fed past the card width comes
    -- back shrunk to fit, not just re-centred with its tail through the glass.
    x, y, size = scene.clampCritter("seahorse", x, y, size, w, h, sandTop)

    local body = color.dim(0xE0A94A, night)
    local belly = color.dim(0xF3CE86, night)
    local fin = color.dim(0xD9883A, night)
    if neonMode then
        local ink = night and shade(neon.SEAHORSE, -0.30) or neon.SEAHORSE
        body, belly, fin = ink, shade(ink, 0.30), shade(ink, -0.20)
    end

    -- The spine, as one continuous stroked path: crown, neck, chest, hip, and
    -- a tail that curls forward. Drawn as a single polyline rather than several
    -- line calls so the joints stay closed -- separate strokes left gaps at the
    -- bends and the animal read as a broken thread among the kelp.
    --
    -- `size` is deliberately chunky: a seahorse is a fat little animal, and a
    -- thin one disappears between blades.
    local sway = math.sin(phase * 1.6) * size * 0.10
    local pts = {
        { x + face * size * 0.16, y - size * 1.30 + sway },   -- crown
        { x + face * size * 0.40, y - size * 0.70 },          -- neck
        { x + face * size * 0.12, y - size * 0.05 },          -- chest
        { x - face * size * 0.22, y + size * 0.60 },          -- hip
        { x - face * size * 0.04, y + size * 1.10 },          -- tail base
        { x + face * size * 0.40, y + size * 1.18 },          -- tail curl
    }
    local core = math.max(2.2, size * 0.62)
    local spine = {
        { op = "move", x = pts[1][1], y = pts[1][2] },
        { op = "line", x = pts[2][1], y = pts[2][2] },
        { op = "line", x = pts[3][1], y = pts[3][2] },
        { op = "line", x = pts[4][1], y = pts[4][2] },
        { op = "line", x = pts[5][1], y = pts[5][2] },
        { op = "line", x = pts[6][1], y = pts[6][2] },
    }
    if neonMode then
        for step = 2, 1, -1 do
            draw.path(spine, { strokeColor = body,
                thickness = safe.thickness(core * (1 + step * 0.9)),
                alpha = 0.10 * (3 - step) })
        end
        draw.path(spine, { strokeColor = body, thickness = safe.thickness(core),
            alpha = 0.95 })
    else
        draw.path(spine, { strokeColor = body, thickness = safe.thickness(core),
            alpha = 0.97 })
        -- Belly highlight: a thinner line offset toward the front, so the tube
        -- reads as lit from one side instead of as a flat ribbon.
        draw.line(pts[2][1] + face * core * 0.26, pts[2][2],
            pts[4][1] + face * core * 0.26, pts[4][2],
            safe.thickness(core * 0.34), belly, 0.60)
    end

    -- Snout: a short tube angled forward and down from the crown.
    local snoutX = pts[1][1] + face * size * 0.62
    local snoutY = pts[1][2] + size * 0.26
    draw.line(pts[1][1], pts[1][2], snoutX, snoutY,
        safe.thickness(core * 0.46), body, 0.95)

    -- Dorsal fin: a small fan on the back, fluttering out of phase with the
    -- body so the animal looks like it is holding station in moving water.
    local flutter = math.sin(phase * 7.0) * size * 0.12
    local fanX = pts[3][1] - face * size * 0.32
    local fanY = pts[3][2]
    draw.line(fanX, fanY - size * 0.28, fanX - face * (size * 0.46 + flutter),
        fanY + size * 0.04, safe.thickness(core * 0.32), fin, 0.85)
    draw.line(fanX, fanY + size * 0.12, fanX - face * (size * 0.38 + flutter),
        fanY + size * 0.28, safe.thickness(core * 0.26), fin, 0.80)

    -- Eye: one dot near the crown. A seahorse's eye is almost the whole face.
    local eyeR = math.max(1, size * 0.20)
    if neonMode then
        draw.circle(pts[1][1] + face * size * 0.16, pts[1][2] + size * 0.10,
            eyeR, 0xFFFFFF, 0.92)
    else
        draw.circle(pts[1][1] + face * size * 0.16, pts[1][2] + size * 0.10,
            eyeR, 0x1A1410, 0.92)
        draw.circle(pts[1][1] + face * size * 0.16 - eyeR * 0.3,
            pts[1][2] + size * 0.10 - eyeR * 0.3, eyeR * 0.36, 0xFFFFFF, 0.85)
    end
    end
end

-- Octopus. A mantle over six arms: the arms are the animal, so each one is a
-- tapered stroke from a root on the mantle's underside, with a phase offset
-- that makes them wave in sequence instead of in unison.
local function drawOctopus(model, w, h, sandTop, night, appearance)
    for _, state in ipairs(critterStates(model, "octopus")) do
    local x, y = scene.critterAnchor("octopus", state.x, state.y,
        w, h, sandTop)
    local phase = state.phase or 0
    local face = state.face or 1
    local size = math.max(5, w * 0.030) * critterScale(state)
    local neonMode = appearance == "neon"

    x, y, size = scene.clampCritter("octopus", x, y, size, w, h, sandTop)

    local body = color.dim(0xB8607E, night)
    local arm = color.dim(0x9C4C68, night)
    local belly = color.dim(0xD98BA4, night)
    if neonMode then
        local ink = night and shade(neon.OCTOPUS, -0.30) or neon.OCTOPUS
        body, arm, belly = ink, shade(ink, -0.22), shade(ink, 0.28)
    end

    -- Arms first, so the mantle sits on top of their roots.
    local roots = { -0.70, -0.42, -0.14, 0.14, 0.42, 0.70 }
    local reach = { 0.95, 1.25, 1.10, 1.15, 1.30, 0.98 }
    local armW = math.max(1.0, size * 0.24)
    for index = 1, #roots do
        local u = roots[index]
        local wave = math.sin(phase * 2.1 + index * 0.9) * size * 0.26
        local rx = x + face * size * u * 0.75
        local ry = y + size * 0.30
        local tipX = rx + face * size * (u * 0.55) + wave
        local tipY = ry + size * reach[index]
        if neonMode then
            draw.line(rx, ry, tipX, tipY, safe.thickness(armW * 0.6), arm,
                0.90)
        else
            -- Two passes: a wider, darker base then a narrower lighter one, so
            -- the arm tapers instead of ending in a blunt stick.
            draw.line(rx, ry, (rx + tipX) * 0.5, (ry + tipY) * 0.5,
                safe.thickness(armW), arm, 0.95)
            draw.line((rx + tipX) * 0.5, (ry + tipY) * 0.5, tipX, tipY,
                safe.thickness(armW * 0.55), arm, 0.90)
        end
    end

    -- Mantle: a rounded sack, wider at the top than at the arm roots.
    local mantleR = size * 0.78
    if neonMode then
        draw.arc(x, y - size * 0.10, mantleR, 180, 360,
            safe.thickness(math.max(1.4, size * 0.22)), body, 0.95)
        draw.line(x - mantleR, y - size * 0.10, x - mantleR * 0.70,
            y + size * 0.28, safe.thickness(size * 0.20), body, 0.95)
        draw.line(x + mantleR, y - size * 0.10, x + mantleR * 0.70,
            y + size * 0.28, safe.thickness(size * 0.20), body, 0.95)
        draw.line(x - mantleR * 0.70, y + size * 0.28, x + mantleR * 0.70,
            y + size * 0.28, safe.thickness(size * 0.20), body, 0.95)
    else
        draw.circle(x, y - size * 0.05, mantleR, body, 0.97)
        -- The mantle is lit from above: a lighter cap, then a darker rim under
        -- the arm roots so it does not float.
        draw.circle(x - face * mantleR * 0.18, y - size * 0.30, mantleR * 0.55,
            belly, 0.35)
        draw.line(x - mantleR * 0.80, y + size * 0.22, x + mantleR * 0.80,
            y + size * 0.22, safe.thickness(size * 0.16),
            shade(body, -0.30), 0.55)
    end

    -- Eyes: two, wide apart, at the base of the mantle. An octopus's eyes sit
    -- where a head would be, which is what makes the mantle read as a head.
    local eyeR = math.max(1.2, size * 0.20)
    for side = -1, 1, 2 do
        local ex = x + face * mantleR * 0.40 * side
        local ey = y + size * 0.10
        if neonMode then
            draw.circle(ex, ey, eyeR, 0xFFFFFF, 0.92)
        else
            draw.circle(ex, ey, eyeR, 0xF5F0E8, 0.95)
            draw.circle(ex + face * eyeR * 0.15, ey, eyeR * 0.52, 0x1A0E12,
                0.95)
            draw.circle(ex - eyeR * 0.30, ey - eyeR * 0.32, eyeR * 0.22,
                0xFFFFFF, 0.85)
        end
    end
    end
end

-- Snail. Sized against the reference sprite: 37x19 px on a 448 px tank, so the
-- shell is about 5% of the width and the foot about 8%. Hand-written
-- primitives: a capsule foot, a raised neck with two eye stalks, and a shell
-- built from a circle plus three shrinking arcs whose centres drift, which is
-- what reads as a spiral rather than as a ring.
local function drawSnail(model, w, h, sandTop, night, appearance)
    for _, snail in ipairs(critterStates(model, "snail")) do
    local x, footY = scene.critterAnchor("snail", snail.x, snail.y,
        w, h, sandTop)
    -- The same reaction as the fish: the shell swells with grow and excite.
    local size = math.max(4.5, w * 0.030) * critterScale(snail)
    local face = snail.face or 1
    local graze = (snail.graze or 0) > 0
    local phase = snail.phase or 0
    -- A walking snail rocks slightly; a grazing one holds still.
    local bob = graze and 0 or math.sin(phase * 3.2) * size * 0.05

    -- The snail stands on the sand, so its box bottom is the card edge, not
    -- the sand line: the foot deliberately hangs a little below sandTop. The
    -- third return shrinks a swollen shell that would otherwise reach past the
    -- card edge.
    x, footY, size = scene.clampCritter("snail", x, footY, size, w, h, sandTop)

    local shell = color.dim(0xC9A26B, night)
    local shellDark = color.dim(0x8A6A42, night)
    local foot = color.dim(0xB59668, night)
    local flesh = color.dim(0xE0C49A, night)
    local neonSnail = appearance == "neon"
    if neonSnail then
        -- Same animal, neon inks. The photograph's snail is as saturated as
        -- its fish; a beige one reads as a leftover from the painted view.
        local ink = night and shade(neon.SNAIL, -0.30) or neon.SNAIL
        shell, shellDark = ink, shade(ink, -0.35)
        foot, flesh = ink, shade(ink, 0.25)
    end

    local shellR = size
    local footH = shellR * 0.78
    local capR = footH * 0.5

    -- Foot: a capsule -- one thick stroke with a round cap at each end.
    -- Drawing it as a flat path turned the body into a rectangle.
    local tailX = x - face * shellR * 1.05
    local headX = x + face * shellR * 1.15
    if neonSnail then
        -- Line art: the foot is one stroked capsule, not a filled body with a
        -- shadow under it. A filled silhouette on the lit ground reads as a
        -- sticker pasted over the scene.
        --
        -- draw.arc's sixth argument is the stroke thickness and it must be
        -- positive: passing 0 makes the host fail fast (0xC0000409), which is
        -- exactly what crashed the desktop every frame while a snail was
        -- unlocked. Every arc below carries an explicit non-zero width.
        local core = math.max(1.6, shellR * 0.30)
        draw.line(tailX, footY, headX, footY, safe.thickness(core), foot, 0.95)
        draw.arc(tailX, footY, capR, 90, 180, safe.thickness(core), foot, 0.95)
        draw.arc(headX, footY, capR, 270, 180, safe.thickness(core), foot, 0.95)
    else
        draw.line(tailX, footY, headX, footY, safe.thickness(footH), foot, 0.96)
        draw.circle(tailX, footY, capR, foot, 0.96)
        draw.circle(headX, footY, capR, foot, 0.96)
        -- A thin shadow under the foot plants it on the sand.
        draw.line(tailX, footY + capR * 0.92, headX, footY + capR * 0.92,
            math.max(0.8, footH * 0.16), color.dim(0x2A2013, night), 0.45)
    end

    -- Neck, head and the two eye stalks. A snail's head sits on a short raised
    -- neck: drawing just a circle made the stalks look like they were floating.
    local hy = footY - capR * 0.30
    local neckTop = hy - shellR * 0.55
    local neckW = math.max(1.2, shellR * 0.55)
    if neonSnail then neckW = math.max(1.2, shellR * 0.26) end
    draw.line(headX - face * shellR * 0.20, hy, headX, neckTop, neckW, flesh,
        0.96)
    if neonSnail then
        -- A head is a ring, not a disc: draw.circle would fill it and the fill
        -- is what makes the neon snail read as a sticker.
        draw.arc(headX, neckTop, math.max(1.8, shellR * 0.46), 0, 360,
            safe.thickness(math.max(1.2, shellR * 0.22)), flesh, 0.97)
    else
        draw.circle(headX, neckTop, math.max(1.8, shellR * 0.46), flesh, 0.97)
    end

    local stalkLen = shellR * 0.85
    local sway = graze and 0 or math.sin(phase * 2.4) * shellR * 0.12
    for side = -1, 1, 2 do
        local bx = headX + side * shellR * 0.20
        local by = neckTop - shellR * 0.16
        local ex = bx + face * shellR * 0.26 + sway + side * shellR * 0.16
        local ey = by - stalkLen
        -- A darker stalk, so it reads against both the light neck and the
        -- dark water behind it.
        draw.line(bx, by, ex, ey, math.max(1.1, shellR * 0.17),
            shade(shellDark, -0.05), 0.98)
        if neonSnail then
            draw.arc(ex, ey, math.max(1.4, shellR * 0.22), 0, 360,
                safe.thickness(math.max(1.0, shellR * 0.14)),
                shade(flesh, 0.3), 0.98)
        else
            draw.circle(ex, ey, math.max(1.4, shellR * 0.22),
                color.dim(0x3A2E1C, night), 0.98)
        end
    end

    -- Shell: sphere, then a spiral of three shrinking arcs whose centres drift
    -- toward the coil, which is what reads as a spiral rather than a ring.
    local sx = x - face * shellR * 0.22
    local sy = footY - capR - shellR * 0.72 + bob
    if neonSnail then
        -- An open circle plus the spiral: the fill would hide the spiral and
        -- the spiral is the whole silhouette of a snail.
        draw.arc(sx, sy, shellR, 0, 360,
            safe.thickness(math.max(1.4, shellR * 0.26)), shell, 0.99)
    else
        draw.circle(sx, sy, shellR, shell, 0.99)
        draw.circle(sx - shellR * 0.18, sy + shellR * 0.10, shellR * 0.86,
            shellDark, 0.28)
    end
    local coilX, coilY, coilR = sx + shellR * 0.10, sy - shellR * 0.06,
        shellR * 0.74
    for step = 1, 3 do
        draw.arc(coilX, coilY, coilR, 40 + step * 20, 330 + step * 10,
            safe.thickness(math.max(1.0, shellR * 0.06)),
            shade(shellDark, -0.20), neonSnail and 0.85 or 0.55)
        coilX = coilX - shellR * 0.13
        coilY = coilY + shellR * 0.10
        coilR = coilR * 0.52
    end
    if not neonSnail then
        draw.circle(sx - shellR * 0.30, sy - shellR * 0.34, shellR * 0.22,
            shade(shell, 0.45), 0.5)
    end
    end
end


local function drawDecor(model, w, h, sandTop)
    local unlocked = model.tank.unlocks
    local night = model.night
    for copy = 1, decorDrawCount(model, "rock") do
        local x = decorX(DECOR.rock.x * w, copy, w)
        if model.appearance == "neon" then
            -- Line art: a stroked arc, not a filled disc. A fill on the lit
            -- ground reads as a sticker; the neon view's whole language is
            -- outline plus halo.
            local ink = night and shade(neon.ROCK, -0.30) or neon.ROCK
            local r = math.max(3, h * 0.028)
            draw.arc(x, sandTop - h * 0.004, r, 180, 180,
                safe.thickness(math.max(1.2, r * 0.20)), ink, 0.85)
            draw.arc(x + w * 0.02, sandTop - h * 0.001, r * 0.64, 180, 180,
                safe.thickness(math.max(1.0, r * 0.16)), ink, 0.75)
        else
            draw.circle(x, sandTop - h * 0.015, h * 0.028,
                color.dim(0x5C5648, night), 0.75)
            draw.circle(x + w * 0.02, sandTop - h * 0.008, h * 0.018,
                color.dim(0x6B6252, night), 0.75)
        end
    end
    for copy = 1, decorDrawCount(model, "castle") do
        drawCastle(w, decorX(DECOR.castle.x * w, copy, w), sandTop, night,
            model.appearance)
    end
    for copy = 1, decorDrawCount(model, "coral") do
        local x = decorX(DECOR.coral.x * w, copy, w)
        local base = sandTop
        if model.appearance == "neon" then
            -- The same branching strokes, in the neon ink, with the tips as
            -- small rings rather than filled dots.
            local ink = night and shade(neon.CORAL, -0.30) or neon.CORAL
            local w1 = safe.thickness(math.max(1.2, h * 0.006))
            local w2 = safe.thickness(math.max(1.0, h * 0.005))
            draw.line(x, base, x, base - h * 0.10, w1, ink, 0.90)
            draw.line(x, base - h * 0.06, x - w * 0.025, base - h * 0.12,
                w2, ink, 0.90)
            draw.line(x, base - h * 0.05, x + w * 0.022, base - h * 0.14,
                w2, ink, 0.90)
            local tip = math.max(1.4, h * 0.007)
            draw.arc(x - w * 0.025, base - h * 0.12, tip, 0, 360,
                safe.thickness(math.max(1.0, tip * 0.55)), ink, 0.90)
            draw.arc(x + w * 0.022, base - h * 0.14, tip, 0, 360,
                safe.thickness(math.max(1.0, tip * 0.55)), ink, 0.90)
        else
            local coralColor = color.dim(0xE07A5F, night)
            draw.line(x, base, x, base - h * 0.10, math.max(1.2, h * 0.006),
                coralColor, 0.85)
            draw.line(x, base - h * 0.06, x - w * 0.025, base - h * 0.12,
                math.max(1.2, h * 0.005), coralColor, 0.85)
            draw.line(x, base - h * 0.05, x + w * 0.022, base - h * 0.14,
                math.max(1.2, h * 0.005), shade(coralColor, 0.18), 0.85)
            draw.circle(x - w * 0.025, base - h * 0.12, math.max(1, h * 0.006),
                shade(coralColor, 0.2), 0.8)
            draw.circle(x + w * 0.022, base - h * 0.14, math.max(1, h * 0.006),
                shade(coralColor, 0.28), 0.8)
        end
    end
    if unlocked.urchin then
        -- Spines radiating from a filled dome. Twelve of them, alternating long
        -- and short, which is what separates an urchin from a starburst. Sized
        -- off the tank width -- h-relative radii made the small critters shrink
        -- to specks on a wide card.
        for _, state in ipairs(critterStates(model, "urchin")) do
        local x, y = scene.critterAnchor("urchin", state.x, state.y,
            w, h, sandTop)
        local bodyR = math.max(3.2, w * 0.016) * critterScale(state)
        local neonMode = model.appearance == "neon"
        local ink = color.dim(0x9B6FB5, night)
        local spine = color.dim(0x6B4D8A, night)
        if neonMode then
            ink = night and shade(neon.URCHIN, -0.30) or neon.URCHIN
            spine = ink
        end
        -- The spines reach 2.1 radii in every direction, so that is the
        -- envelope. A fed urchin is the animal that used to poke through the
        -- floor: 2.1 * bodyR * (1 + grow) clears the sand line once grow > 0.5.
        x, y, bodyR = scene.clampCritter("urchin", x, y, bodyR, w, h, sandTop)
        -- Spines first, drawn outward from under the dome.
        local spineW = neonMode
            and safe.thickness(math.max(1.0, bodyR * 0.16))
            or math.max(0.8, bodyR * 0.14)
        for index = 0, 11 do
            local angle = index * math.pi / 6
            draw.line(x, y, x + math.cos(angle) * bodyR * 2.1,
                y + math.sin(angle) * bodyR * 2.1, spineW, spine, 0.75)
        end
        -- Dome: filled with a highlight in classic; an open ring in neon.
        if neonMode then
            draw.arc(x, y, bodyR, 0, 360,
                safe.thickness(math.max(1.2, bodyR * 0.22)), ink, 0.95)
        else
            draw.circle(x, y, bodyR, ink, 0.95)
            draw.circle(x - bodyR * 0.30, y - bodyR * 0.30, bodyR * 0.34,
                shade(ink, 0.35), 0.6)
        end
        end
    end
    if unlocked.snail then
        drawSnail(model, w, h, sandTop, night, model.appearance)
    end
    if unlocked.seahorse then
        drawSeahorse(model, w, h, sandTop, night, model.appearance)
    end
    if unlocked.octopus then
        drawOctopus(model, w, h, sandTop, night, model.appearance)
    end
    if unlocked.crab then
        -- Shell, two claws and four legs, all circles and straight lines. The
        -- wide shell plus the claws held out sideways is what makes a crab read
        -- as a crab; the legs splay down and back from under it.
        for _, state in ipairs(critterStates(model, "crab")) do
        local x, y = scene.critterAnchor("crab", state.x, state.y,
            w, h, sandTop)
        local face = state.face or 1
        local bodyR = math.max(3.6, w * 0.019) * critterScale(state)
        local neonMode = model.appearance == "neon"
        local shellColor = color.dim(0xD95F5F, night)
        local legColor = color.dim(0xB84E4E, night)
        if neonMode then
            shellColor = night and shade(neon.CRAB, -0.30) or neon.CRAB
            legColor = shellColor
        end
        -- Claws sit 1.35 body radii out and are 0.46 across, so the animal is
        -- about 2.3 radii wide; legs reach 1.35 radii down. A fed crab used to
        -- put a claw through the right wall.
        x, y, bodyR = scene.clampCritter("crab", x, y, bodyR, w, h, sandTop)
        local clawR = bodyR * 0.46
        if neonMode then
            -- Shell and claws as rings, legs as strokes: the crab was the last
            -- animal still painted in the neon view, which made it read as a
            -- sticker pasted over line art.
            local legW = safe.thickness(math.max(1.0, bodyR * 0.20))
            for leg = -1, 1, 2 do
                draw.line(x + leg * bodyR * 0.55, y + bodyR * 0.55,
                    x + leg * bodyR * 1.7, y + bodyR * 1.35, legW,
                    legColor, 0.85)
                draw.line(x + leg * bodyR * 1.0, y + bodyR * 0.35,
                    x + leg * bodyR * 2.2, y + bodyR * 0.9, legW,
                    legColor, 0.85)
            end
            draw.arc(x, y, bodyR, 0, 360,
                safe.thickness(math.max(1.2, bodyR * 0.24)), shellColor, 0.95)
            draw.arc(x - bodyR * 1.35, y - bodyR * 0.12, clawR, 0, 360,
                safe.thickness(math.max(1.1, clawR * 0.34)), shellColor, 0.95)
            draw.arc(x + bodyR * 1.35, y - bodyR * 0.12, clawR, 0, 360,
                safe.thickness(math.max(1.1, clawR * 0.34)), shellColor, 0.95)
        else
            draw.circle(x, y, bodyR, shellColor, 0.96)
            draw.circle(x - bodyR * 1.35, y - bodyR * 0.12, clawR, shellColor,
                0.96)
            draw.circle(x + bodyR * 1.35, y - bodyR * 0.12, clawR, shellColor,
                0.96)
            for leg = -1, 1, 2 do
                draw.line(x + leg * bodyR * 0.55, y + bodyR * 0.55,
                    x + leg * bodyR * 1.7, y + bodyR * 1.35,
                    math.max(0.8, bodyR * 0.18), legColor, 0.85)
                draw.line(x + leg * bodyR * 1.0, y + bodyR * 0.35,
                    x + leg * bodyR * 2.2, y + bodyR * 0.9,
                    math.max(0.8, bodyR * 0.16), legColor, 0.85)
            end
        end
        -- Eyes: two dots on the shell, no stalks. A crab's eyes sit right on
        -- the carapace; the stalks belong to the snail.
        for eye = -1, 1, 2 do
            local ex = x + face * eye * bodyR * 0.42
            local ey = y - bodyR * 0.62
            local eyeR = math.max(1, bodyR * 0.20)
            if neonMode then
                draw.arc(ex, ey, eyeR, 0, 360,
                    safe.thickness(math.max(0.9, eyeR * 0.6)),
                    shellColor, 0.95)
            else
                draw.circle(ex, ey, eyeR, color.dim(0x3A1E1E, night), 0.95)
            end
        end
        end
    end
end


-- One fish, drawn and wired for interaction. Split out of the loop so the
-- renderer can call it from two depth layers without duplicating the body.
local function drawOneFish(model, f, index, w, h, sandTop)
    local cx, cy = scene.toScreen(f.x, f.y, w, h, sandTop)
    -- Named `pulse`, not `excite`: `excite` is the module that owns the curve,
    -- and shadowing it here would make the reaction code below call a number.
    -- `sim.drawn` is the eased pair, not the raw sim values: a bite sets the
    -- sim to its peak in one step, and painting that moved the size 61% between
    -- two frames. The renderers read the eased copy; the sim keeps the real one.
    local grow, pulse = sim.drawn(f)
    local size = scale.fishSize(fishLength(w, h, f.stage), grow, pulse, false)
    -- The extents come from the geometry that was actually built last frame,
    -- not from a constant: the three forms differ by ~2x in height, the tail is
    -- longer than the nose, and a swollen fish is bigger than a calm one. A
    -- hard-coded pair either left a fish floating in empty margin or let a
    -- bulbous elder poke through the glass.
    --
    -- This inset is draw-only. It used to be written back into f.x / f.y (plus
    -- f.heading and a hitGlass call), so the renderer owned the simulation
    -- position: a grown fish was pushed toward the middle, lost its swell,
    -- shrank, the push released, and the cycle ran at frame rate -- the
    -- flicker. The simulation's own clamp lives in sim.move; nothing here
    -- touches it.
    --
    -- The wall caps the drawn size, not only the position. clampBox alone
    -- re-centred a fish that had grown wider than the card and left the body at
    -- full size, so both flanks stayed outside the glass while the middle
    -- looked right. fishDrawSize applies the multiplier that makes the
    -- silhouette fit; applying it here is what "the glass stops the growth"
    -- means in pixels. `grow` in the simulation is untouched, so the fish is
    -- still fed and still full -- it is only drawn at the size the tank holds.
    size = scene.fishDrawSize(size, f.extentLeft, f.extentRight, f.extentUp,
        f.extentDown, w, sandTop)
    local halfW = math.max(f.extentLeft or 0.58, f.extentRight or 0.58) * size
    local halfH = math.max(f.extentUp or 0.34, f.extentDown or 0.34) * size
    cx, cy = scene.clampBox(cx, cy, halfW, halfW, halfH, halfH, w, 0, sandTop)
    -- The neon palette is keyed off the fish's own colour slot, so a fish keeps
    -- the same ink for its whole life and two fish never share one by accident.
    -- Read, not stored on `f`: a draw function must not write simulation state.
    local neonInk = model.appearance == "neon" and neon.fishInk(index) or nil
    fish.update(f, cx, cy, size)
    if model.appearance == "neon" then
        fish.drawNeon(draw, f, model.night, neonInk)
    else
        fish.draw(draw, f, widget.theme().contentTheme, model.night,
            model.appearance)
    end
    if (f.bump or 0) > 0.05 then
        local left = cx < w * 0.5
        local ex = left and 1 or w - 1
        local dir = left and 1 or -1
        for k = 1, 3 do
            local ey = cy - 4 + k * 3
            draw.line(ex, ey, ex + dir * 7, ey, 1, 0xFFFFFF,
                (f.bump or 0) * 0.55)
        end
    end
    -- The feeding reaction is the swell only. The size already came from
    -- scale.fishSize() above; nothing is drawn around the fish. Rings, the
    -- flash and the spark spray that used to live here read as food orbiting
    -- the animal rather than as the animal reacting, and the brief was to drop
    -- them in every view.
    interaction.region({
        key = "fish." .. index,
        shape = { type = "circle", x = cx, y = cy, radius = size * 0.55 },
        cursor = "hand",
        events = {
            click = { id = "fish.pet", value = { index = index } },
            contextMenu = { id = "menu.open" },
        },
        accessibility = { role = "button",
            label = text("hud_fish", #model.tank.fish) },
    })
end

-- Fish low in the water swim behind the near blades; fish up in the open water
-- stay in front of the whole bed. That one split is what gives the tank depth
-- without carrying a per-fish depth field.
--
-- The loop stops at this frame's roster (`fishDrawCount`), the same kind of
-- guard as `decorDrawCount`: the shop has no purchase cap and a fish is cheap
-- enough that sixty is reachable, and sixty fish crossed the host's per-callback
-- execution quota -- the callback aborted and the card went blank. The tank
-- still holds every fish (they keep eating, growing and saving); the renderer
-- just stops painting past the roster.
local function drawFishPixels(model, w, h, sandTop, layer)
    local count = fishDrawCount()
    for index = 1, count do
        local f = model.tank.fish[index]
        if scene.fishBehindBed(f.y, layer) then
            drawOneFish(model, f, index, w, h, sandTop)
        end
    end
end

local function drawBubbles(model, w, h, sandTop)
    local count = math.min(#model.tank.bubbles, 16)
    for index = 1, count do
        local bubble = model.tank.bubbles[index]
        local bx, by = scene.toSurface(bubble.x, bubble.y, w, sandTop)
        draw.circle(bx, by, math.max(1.1, bubble.r * math.min(w, h) * 1.5),
            color.dim(0xCFEFFF, model.night), 0.22)
    end
end

-- The food-cover test needs every fish's screen position and wall-capped draw
-- size. Both were recomputed once per pellet, and a fish does not move inside
-- a frame, so a tank with 23 fish and a full pellet burst spent 552 host-side
-- size computations per frame and crossed the per-callback execution quota: the
-- render callback was aborted and the card went blank until the food expired.
-- Measured on the live host: 22 fish x 24 pellets renders, 23 x 24 aborts, and
-- 60 fish with no pellets renders fine -- so the cost is the product, not the
-- fish count. One pass per frame instead of one per pellet.
--
-- The cached position is the *painted* centre, after `clampBox`, because that is
-- where the body actually is. It used to cache the raw `toScreen` point while
-- the fish was drawn at the clamped one, so a fish swollen past its box had its
-- cover circle centred up to 156 px away from its own body: a pellet sitting
-- dead centre under the painted fish was not hidden and drew on top of it.
local fishCover = { n = 0, x = {}, y = {}, size = {} }

local function buildFishCover(model, w, h, sandTop)
    local fish = model.tank.fish
    -- Nothing to hide: the cache exists only to decide which pellets sit behind
    -- a painted body, so an empty food list makes the whole computation dead
    -- work. On a 240 px card that is a per-fish screen map plus a size solve
    -- every frame, and the live host's quota counts instructions -- this ran
    -- even when the tank had not been fed at all.
    if type(model.tank.food) ~= "table" or #model.tank.food == 0 then
        fishCover.n = 0
        return
    end
    -- Same roster as the draw loops: the cache only exists to hide pellets
    -- under painted bodies, so covering an undrawn fish would hide food under
    -- nothing.
    local n = fishDrawCount()
    fishCover.n = n
    for index = 1, n do
        local f = fish[index]
        local cx, cy = scene.toScreen(f.x, f.y, w, h, sandTop)
        -- The eased pair, same as drawOneFish: the cover circle has to match the
        -- size actually painted this frame, not the size the sim reached.
        local grow, pulse = sim.drawn(f)
        local size = scale.fishSize(fishLength(w, h, f.stage),
            grow, pulse, false)
        size = scene.fishDrawSize(size, f.extentLeft, f.extentRight,
            f.extentUp, f.extentDown, w, sandTop)
        -- The same clamp drawOneFish applies, so the cover circle and the body
        -- share one centre. One formula, two callers: this is exactly the pair
        -- drawOneFish computes a few lines below.
        local halfW = math.max(f.extentLeft or 0.58, f.extentRight or 0.58) * size
        local halfH = math.max(f.extentUp or 0.34, f.extentDown or 0.34) * size
        cx, cy = scene.clampBox(cx, cy, halfW, halfW, halfH, halfH, w, 0, sandTop)
        fishCover.x[index] = cx
        fishCover.y[index] = cy
        fishCover.size[index] = size
    end
end

local function drawFood(model, w, h, sandTop)
    for index = 1, #model.tank.food do
        local fd = model.tank.food[index]
        local fx, fy = scene.toScreen(fd.x, fd.y, w, h, sandTop)
        local hidden = false
        for fishIndex = 1, fishCover.n do
            if scene.coversFood(fx, fy, fishCover.x[fishIndex],
                fishCover.y[fishIndex], fishCover.size[fishIndex]) then
                hidden = true
                break
            end
        end
        if not hidden then
            draw.circle(fx, fy,
                math.max(1.2, math.min(w, h) * 0.009 * (fd.size or 1)),
                color.dim(0xFFD98A, model.night), 0.95)
        end
    end
end

local function renderGraphics(model, w, h)
    local themeColor, sandColor = bgColor(model)
    drawWater(model, w, h, themeColor, sandColor)
    local sandTop = geometry.sandTop(h)
    draw.pushClip(0, 0, w, h)
    drawDecor(model, w, h, sandTop)
    drawPlants(model, w, h, sandTop, "back")
    drawBubbles(model, w, h, sandTop)
    drawFishPixels(model, w, h, sandTop, "back")
    drawPlants(model, w, h, sandTop, "front")
    drawFishPixels(model, w, h, sandTop, "front")
    buildFishCover(model, w, h, sandTop)
    drawFood(model, w, h, sandTop)
    draw.popClip()
    draw.strokeRect(0.5, 0.5, w - 1, h - 1, 0xFFFFFF, 0, 1, 0.08)
end

-- ---------------------------------------------------------------------------
-- ASCII scene
-- ---------------------------------------------------------------------------

-- The code view's font size for one fish. The span argument is the real
-- nose-to-tail reach of this fish's own silhouette, so a bulbous fish is not
-- drawn at 135% of its vector body while a slender one is drawn at 94%.
local function glyphSize(w, h, stage, glyph, form, fin)
    return geometry.glyphFontSize(w, h, sim.stageScale(stage), #glyph,
        geometry.fishSpan(sim.FORMS[form or 1], fin))
end

-- The code view reads the same background and the same opacity as the two
-- vector views. There is no separate scrim and no separate palette: one theme,
-- one opacity, three views. The only thing the code view adds is the scanline
-- and scatter pass, which is what makes the ground read as a terminal rather
-- than as a dimmed photograph.
local function renderAscii(model, w, h)
    local themeColor = bgColor(model)
    local ground = clamp(model.waterAlpha / 100, 0, 1)
    if themeColor and ground > 0 then
        local top = themeColor
        local bottom = shade(themeColor, -0.38)
        local mid = mixColor(top, bottom, 0.55)
        draw.gradientRect(0, 0, w, h * 0.6, top, mid, "vertical", 0, ground)
        draw.gradientRect(0, h * 0.6, w, h * 0.4, mid, bottom, "vertical", 0,
            ground)
        -- Scanlines: what makes the ground read as a terminal. They scale with
        -- the background so a fully transparent view leaves no stipple behind.
        -- Every 8 px, not 4: the host's quota counts Lua instructions, and this
        -- loop is 60 draw.line calls a frame on a 240 px card. At 8 px it is 30
        -- and the banding is still what makes the ground read as a terminal.
        for y = 0, h - 1, 8 do
            draw.line(0, y, w, y, 1, 0x000000, 0.05 * ground)
        end
        -- Scatter field: the reference tank is black with a sparse drift of
        -- faint characters. It belongs to the ground, so a fully transparent
        -- view leaves it out rather than stippling the wallpaper.
        --
        -- Sampled on a 2x2 lattice instead of testing every cell. The old form
        -- iterated 513 cells a frame to draw about 25 characters; the host's
        -- quota counts instructions, so the 488 cells that failed the test were
        -- as expensive as the ones that passed. Walking every second row and
        -- column is 140 iterations for the same scatter, and the drift is
        -- random-looking either way.
        local dots = { ".", ",", "'", "`" }
        for row = 0, math.floor(h / 13), 2 do
            for col = 0, math.floor(w / 15), 2 do
                local n = (row * 41 + col * 29 + row * col * 13) % 41
                if n < 2 then
                    draw.text(col * 15 + (n * 6) % 12, row * 13 + (n * 9) % 10,
                        dots[(n + row) % #dots + 1], 9, 0x0F3348, 0, false,
                        true, nil, 0.5 * ground, MONO)
                end
            end
        end
    end

    local grid = clamp(h / 18, 8, 14)
    local cw, ch = measure("M", grid, MONO)
    if cw <= 0 then cw = grid * 0.6 end
    if ch <= 0 then ch = grid * 1.2 end
    local cols = math.max(8, math.floor(w / cw))
    local sandTop = geometry.sandTop(h)

    local function put(value, x, y, size, color, alpha)
        draw.text(x, y, value, size, color, 0, false, true, nil,
            alpha or 1, MONO)
    end

    draw.pushClip(0, 0, w, h)

    -- Simplified sand: two character rows and a few grains, no solid band.
    -- Night is dimmer than day, not brighter: an earlier pass lifted the night
    -- values past the daytime ones, so 07:00 made the floor get darker.
    local sandColor = model.night and 0x4A3B0C or 0x57450F
    -- The code view is a terminal, not a dim room: night used to drop the whole
    -- glyph layer to half alpha, which on a dark ground left the fish and the
    -- weed barely readable. Night still reads cooler and lower-contrast than
    -- day, but it stays legible.
    local glow = model.night and 0.82 or 1.0
    local function glowPut(value, x, y, size, color, alpha)
        -- Two passes: one faint underlay for the glow, one crisp core. This
        -- used to stamp four copies per glyph (0.34 underlay, two 1 px side
        -- copies at 0.22, then the core). Host 1.0.19 tightened the per-callback
        -- execution quota and that quadrupled cost crossed it on the live
        -- desktop: the code view died with "widget execution quota exceeded"
        -- on every frame. Halving the passes keeps the glow and fits the
        -- budget. Measured on the live host: four passes fails within seconds,
        -- two passes stays clean.
        draw.text(x, y, value, size, color, 0, false, true, nil,
            (alpha or 1) * 0.30, MONO)
        draw.text(x, y, value, size, color, 0, false, true, nil,
            alpha or 1, MONO)
    end
    -- One pass, no glow. For the kelp bed, which is the largest single block of
    -- glyphs in this view -- nine blades of up to fifteen rows each -- so its
    -- glow pass was roughly half of everything this callback drew. Measured at
    -- 392x240 it cost 190 draw.text calls a frame; the quota kills the callback
    -- inside that loop, which blanks the whole card. The bed is background
    -- texture, and a single pass still reads as a lit column of weed because
    -- the colour is already the bright one.
    local function flatPut(value, x, y, size, color, alpha)
        draw.text(x, y, value, size, color, 0, false, true, nil,
            alpha or 1, MONO)
    end
    -- No sand band: the reference floor is bare black with a faint scatter,
    -- and the blades grow straight out of it.
    for col = 1, cols, 2 do
        put(",", (col - 1) * cw, h - ch * 0.95, grid, sandColor, 0.55)
    end

    -- The vector views draw N copies of a decor item, so this view must draw N
    -- glyphs at the same anchors. It used to gate on the `unlocks` boolean,
    -- which meant three rocks showed as three rocks in lively and one "#" here.
    for copy = 1, decorDrawCount(model, "rock") do
        glowPut("#", decorX(DECOR.rock.x * w, copy, w), sandTop - ch * 1.1,
            grid, model.night and 0x6B6252 or 0x94A3B8, glow)
    end
    for copy = 1, decorDrawCount(model, "castle") do
        glowPut("[#]", decorX(DECOR.castle.x * w, copy, w) - cw,
            sandTop - ch * 2.0, grid,
            model.night and 0x8A7C66 or 0xE2E8F0, glow)
    end
    for copy = 1, decorDrawCount(model, "coral") do
        glowPut("Y", decorX(DECOR.coral.x * w, copy, w), sandTop - ch * 3.0,
            grid, model.night and 0x9A4A3A or 0xFB7185, glow)
    end
    -- Critters in the code view read the same live state as the vector view, so
    -- a snail that has walked to the right end is in the same place whichever
    -- view you are looking at. The old code read `tank.snail`, a field that no
    -- longer exists, so switching to the code view with a snail bought threw on
    -- the first frame and the host paused the widget.
    --
    -- One loop over every live critter rather than five unlock-gated blocks:
    -- the tank can hold three of a kind, and the per-kind blocks drew only the
    -- first, so two bought snails were one snail in this view.
    local CODE_CRITTER = {
        urchin = { glyph = "*", ink = 0xC084FC, dark = 0xA87FD0,
            anchor = "sand" },
        snail = { glyph = "@", ink = 0xFCD34D, dark = 0xE0B85C,
            anchor = "sand" },
        crab = { glyph = "=", ink = 0xF87171, dark = 0xE88080,
            anchor = "sand" },
        -- The two water-column animals are multi-row character art rather than
        -- a single character: a seahorse and an octopus have no one-character
        -- silhouette, and a lone letter reads as debris. Each row is placed one
        -- character height apart, and the block sits on the animal's live
        -- position so it still moves with the simulation.
        seahorse = { art = ascii.seahorseArt, ink = 0xFCD34D,
            dark = 0xE0B85C, anchor = "water" },
        octopus = { art = ascii.octopusArt, ink = 0xFF5C8A,
            dark = 0xF080A8, anchor = "water" },
    }
    for kind, spec in pairs(CODE_CRITTER) do
        local ink = model.night and spec.dark or spec.ink
        for _, state in ipairs(critterStates(model, kind)) do
            -- scene.critterAnchor is the one place that knows where a floor
            -- animal sits relative to the sand (scene.CRITTER_DROP), and the
            -- vector views already go through it. This view used to call
            -- scene.toScreen and then apply its own `sandTop - ch * 0.9`, a
            -- second offset that drifted from the shared table: the same snail
            -- sat at a different height here than in lively/neon. A glyph has
            -- no feet, so the block is lifted one character clear of whatever
            -- anchor the table gives it.
            local x, y = scene.critterAnchor(kind, state.x, state.y,
                w, h, sandTop)
            -- A fed critter swells in all three views. The vector paths get this
            -- from critterScale; this one used the bare grid, so a snail that
            -- had just eaten looked exactly the same here as an idle one --
            -- the one place the three views disagreed about the reaction. The
            -- grid is the base size, and the same multiplier applies to it.
            local scaleUp = critterScale(state)
            local g = grid * scaleUp
            local gw, gh = measure("M", g, MONO)
            if gw <= 0 then gw = g * 0.6 end
            if gh <= 0 then gh = g * 1.2 end
            -- The block's footprint, before it is placed. An art block is as wide
            -- as its longest row; a single glyph is one cell.
            local blockW, blockH
            if spec.art then
                local art = spec.art(state.face or 1)
                blockW = 0
                blockH = #art
                for row = 1, #art do
                    blockW = math.max(blockW, #art[row])
                end
            else
                blockW, blockH = 1, 1
            end
            -- The wall caps the drawn size here too, not only the position.
            -- clampBox on its own re-centred a block wider than the card and left
            -- it at full size, so a fed seahorse painted 432 px across a 392 px
            -- card -- 236 px outside the glass -- while the vector views drew the
            -- same animal at 24.7 px. Shrink the font until the block fits, then
            -- re-measure so the clamp below works against the real block.
            --
            -- The box is the same one `scene.clampCritter` hands the vector
            -- paths: the water column for a swimmer, the whole card for a floor
            -- animal. Fitting against `h` let a fed seahorse or octopus paint
            -- rows below the sand line here while the vector views pushed the
            -- same animal back up into the water.
            local waterTop, boxBottom = scene.critterBox(kind, h, sandTop)
            local fit = scene.fitScale(blockW * gw, 0, 0, blockH * gh, w,
                waterTop, boxBottom)
            if fit < 1 then
                g = g * fit
                gw, gh = measure("M", g, MONO)
                if gw <= 0 then gw = g * 0.6 end
                if gh <= 0 then gh = g * 1.2 end
            end
            -- Lift a sand animal one *scaled* character clear of its anchor. The
            -- lift used the base character height, so a swollen critter's glyph
            -- sank back onto the sand line as it grew.
            if spec.anchor == "sand" then y = y - gh * 0.9 end
            if spec.art then
                local face = state.face or 1
                local art = spec.art(face)
                -- Clamp the block inside the card, same rule as the vector
                -- path: draw-only, nothing written back to the state.
                x, y = scene.clampBox(x, y, 0, blockW * gw, 0,
                    blockH * gh, w, waterTop, boxBottom)
                for row = 1, #art do
                    local line = art[row]
                    for col = 1, #line do
                        local glyph = line:sub(col, col)
                        if glyph ~= " " then
                            glowPut(glyph, x + (col - 1) * gw,
                                y + (row - 1) * gh, g, ink, glow)
                        end
                    end
                end
            else
                local gx, gy = scene.clampBox(x, y, 0, gw, 0, gh, w,
                    waterTop, boxBottom)
                glowPut(spec.glyph, gx, gy, g, ink, glow)
            end
        end
    end

    -- Seaweed: the code view walks the same `model.plants` bed the vector views
    -- draw, so a blade exists in the same place in all three views and adding
    -- or moving one is a single edit. It used to have its own seven-clump table,
    -- which is why the two beds never matched.
    --
    -- A glyph column is far coarser than a vector stroke, so 27 blades would be
    -- a solid wall: every fourth plant is drawn, and a narrow card keeps every
    -- sixth.
    -- Night keeps every tone below its daytime value -- the brightening pass
    -- exists to make the glyph layer legible, not to invert the clock.
    local plantLow = model.night and 0x0F5C2B or 0x15803D
    local plantMid = model.night and 0x1B7A42 or 0x22C55E
    local plantTip = model.night and 0x6FAF84 or 0xD9FBE5
    local floorY = h - ch * 0.2
    -- Stride 4, not 3. At stride 3 the bed was 108 of the roughly 200
    -- draw.text calls this callback spends, and the live host killed the
    -- callback inside it. Every fourth blade still reads as a bed; the gap
    -- between clumps is wider, which is what the reference tank looks like
    -- anyway. Narrow cards keep every sixth.
    local narrow = w < 260
    local stride = narrow and 6 or 4
    for index = 1, #model.plants do
        local plant = model.plants[index]
        if index % stride == 1 then
            local height = math.max(3, math.floor(h * plant.h / ch))
            local col = ascii.column(plant.x, cols)
            for step = 0, height - 1 do
                local u = height > 1 and step / (height - 1) or 0
                local sway = math.sin(model.tank.t * 1.15 + plant.phase
                    + u * 2.6) * u * 1.8
                local x = (col - 1) * cw + sway * cw * 0.75
                local y = floorY - (step + 1) * ch
                local tint = u < 0.4 and plantLow or (u < 0.82 and plantMid
                    or plantTip)
                if step == height - 1 then
                    flatPut("Y", x, y, grid, plantTip, glow)
                else
                    flatPut("|", x, y, grid, tint, glow)
                end
                if step > 1 and (step + index) % 3 == 0 then
                    put((index % 2 == 0) and "/" or "\\", x - cw * 0.85, y,
                        grid, plantMid, 0.8)
                end
            end
        end
    end
    -- The bought sea grass, one short blade per copy, in the open lane. The
    -- vector views draw a pair of fronds per copy; this keeps the count and the
    -- general position, at character resolution.
    for copy = 1, decorDrawCount(model, "plant") do
        local px = decorX(0.44 * w, copy, w)
        local col = ascii.column(px / w, cols)
        local height = math.max(3, math.floor(h * 0.40 / ch))
        for step = 0, height - 1 do
            local u = height > 1 and step / (height - 1) or 0
            local sway = math.sin(model.tank.t * 1.15 + u * 2.6) * u * 1.4
            local x = (col - 1) * cw + sway * cw * 0.7 + copy * cw * 0.35
            local y = floorY - (step + 1) * ch
            if step == height - 1 then
                flatPut("Y", x, y, grid, plantTip, glow)
            else
                flatPut("|", x, y, grid,
                    u < 0.45 and plantLow or plantMid, glow)
            end
        end
    end
    for index = 1, math.min(#model.tank.bubbles, 12) do
        local bubble = model.tank.bubbles[index]
        local bx, by = scene.toSurface(bubble.x, bubble.y, w, sandTop)
        local glyph = ascii.bubbleGlyph(bubble.r)
        local bw, bh = measure(glyph, grid, MONO)
        put(glyph, bx - bw * 0.5, by - bh * 0.5, grid,
            model.night and 0x8FBECE or INK.bubble, 1)
    end
    -- Same rule as the vector view: a pellet under the fish body is hidden. The
    -- size has to include growth and the excite pulse, or a swollen fish leaves
    -- pellets poking out of its own body here while the vector views hide them.
    --
    -- The cover test runs against the vector length, not the glyph block, and
    -- that is deliberate: `coversFood` works in pixels and the vector length is
    -- the one pixel figure the two views already agree on, so a pellet hidden in
    -- lively is hidden here. What it does NOT cover is the ASCII excite weight
    -- (0.75 against the vector 0.35) -- at excite = 1 the test covers 1.35x while
    -- the glyphs paint at 1.75x, so a pellet just outside the cover radius can
    -- sit on a painted character. Widening it to the glyph size instead would
    -- make the code view hide pellets the vector views show, which is the worse
    -- of the two errors; the vector figure stays the shared truth.
    --
    -- `fishCover` is the same per-frame cache the vector view builds, for the
    -- same reason: recomputing every fish's size once per pellet is what crossed
    -- the callback quota. Sharing it removes the *position* drift between the
    -- two views -- one clamped centre instead of two -- not the size drift
    -- described above, which stays by design.
    buildFishCover(model, w, h, sandTop)
    for index = 1, #model.tank.food do
        local fd = model.tank.food[index]
        local fx, fy = scene.toScreen(fd.x, fd.y, w, h, sandTop)
        local hidden = false
        for fishIndex = 1, fishCover.n do
            if scene.coversFood(fx, fy, fishCover.x[fishIndex],
                fishCover.y[fishIndex], fishCover.size[fishIndex]) then
                hidden = true
                break
            end
        end
        if not hidden then
            local glyph = text("food_glyph")
            local fw, fh = measure(glyph, grid, MONO)
            put(glyph, fx - fw * 0.5, fy - fh * 0.5, grid,
                model.night and 0xE0AE3C or INK.food, 1)
        end
    end
    -- Same roster as the vector view: the code view paints two `draw.text`
    -- passes per glyph, so it is the *more* expensive of the two and needs the
    -- guard at least as much.
    for index = 1, fishDrawCount() do
        local f = model.tank.fish[index]
        local right = (f.face or 1) >= 0
        local glyph = ascii.fishGlyph(f.stage, right, f.form)
        -- The eased pair again, with the ASCII excite weight: the code view
        -- pulses harder than the vector one, so reading the raw sim values here
        -- made it the one view that still jumped.
        local grow, pulse = sim.drawn(f)
        local size = scale.fishSize(glyphSize(w, h, f.stage, glyph, f.form,
            f.fin), grow, pulse, true)
        local cx, cy = scene.toScreen(f.x, f.y, w, h, sandTop)
        local fcw = measure("M", size, MONO)
        if fcw <= 0 then fcw = size * 0.6 end
        local cw2, ch2 = measure(glyph, size, MONO)
        if cw2 <= 0 then cw2 = fcw * #glyph end
        if ch2 <= 0 then ch2 = size end
        -- The wall caps the drawn size here too, not just the position. A
        -- swollen fish whose glyph block is wider than the card used to be
        -- centred and drawn at full size, so it hung off both edges. Shrink the
        -- font until the block fits, then re-measure, so the clamp below works
        -- against the real block. `grow` is untouched: the fish is still full,
        -- it is drawn at the size the card can hold.
        local fit = scene.fitScale(cw2, 0, 0, ch2, w, 0, sandTop)
        if fit < 1 then
            size = size * fit
            fcw = measure("M", size, MONO)
            if fcw <= 0 then fcw = size * 0.6 end
            cw2, ch2 = measure(glyph, size, MONO)
            if cw2 <= 0 then cw2 = fcw * #glyph end
            if ch2 <= 0 then ch2 = size end
        end
        local wantX = cx - cw2 * 0.5
        local wantY = cy - ch2 * 0.5
        local baseX, baseY
        if cw2 >= w then
            baseX = (w - cw2) * 0.5
        else
            baseX = clamp(wantX, 0, w - cw2)
        end
        if ch2 >= sandTop then
            baseY = (sandTop - ch2) * 0.5
        else
            baseY = clamp(wantY, 0, sandTop - ch2)
        end
        -- Draw-only clamp, same rule as the vector path: the glyph block is
        -- nudged inside the card for drawing and nothing is written back. The
        -- simulation owns the position; writing it back here was the flicker.
        local amp = math.max(0.8, size * 0.07)
        for k = 1, #glyph do
            local tail = #glyph - k
            local offset = math.sin(f.phase + k * 0.55) * amp
                * (0.3 + tail * 0.22)
            -- Night dims the fish a little, not into the floor: -0.45 on a
            -- mid-tone colour put the glyph under the water gradient's own
            -- value and the fish disappeared into the ground.
            local ink = model.night and shade(f.color, -0.10) or f.color
            -- One pass per character, not two. This loop is the last big block
            -- in the code view: a fish glyph runs 6-11 characters, each one
            -- stamped twice for the glow, and the live host killed the callback
            -- right here. The fish is the one subject on the card that is
            -- already the brightest ink at the largest size, so it reads
            -- without the underlay; the glow stays on the animals and decor,
            -- which are small and need it.
            flatPut(glyph:sub(k, k), baseX + (k - 1) * fcw, baseY + offset,
                size, ink, 1)
        end
        if (f.bump or 0) > ascii.BUMP_FLOOR then
            -- ASCII impact burst: characters only, so the effect belongs to
            -- the code view instead of borrowing the vector glass sparks.
            local cells = ascii.burstCells(f.bump, baseX + cw2 * 0.5,
                baseY + ch2 * 0.5, w, sandTop, cw, ch)
            for index = 1, #cells do
                local cell = cells[index]
                put(cell.glyph, cell.x, cell.y, grid,
                    cell.kind == "impact" and INK.impact or INK.spark,
                    cell.alpha)
            end
        end
        -- The code view shows the reaction as size only, exactly like the two
        -- vector views: scale.fishSize() above already made the glyph string
        -- bigger. The character ring, the sparks and the width spread are gone
        -- with the vector rings -- one rule, three renderers.
        interaction.region({
            key = "fish." .. index,
            shape = { type = "rect", x = baseX, y = baseY - size * 0.5,
                width = fcw * #glyph, height = size * 1.5 },
            cursor = "hand",
            events = {
                click = { id = "fish.pet", value = { index = index } },
                contextMenu = { id = "menu.open" },
            },
            accessibility = { role = "button",
                label = text("hud_fish", #model.tank.fish) },
        })
    end

    draw.popClip()
end

-- ---------------------------------------------------------------------------
-- Shop
-- ---------------------------------------------------------------------------

-- The shop's rows, drawn into a band the caller owns. The panel callback is the
-- only caller now, but the split stays: the row body is a pure function of the
-- band it is handed, which is what makes it checkable without a surface.
--
-- The band is passed whole (x, y, width, height) and divided by the row count,
-- so the caller decides where the rows start and stop. Deriving the top from a
-- fraction of a panel the caller also positioned double-counted the header
-- offset and pushed the last row past the bottom edge.
local function drawShopRows(model, x, y, w, h)
    local rowH = h / #sim.SHOP
    -- A band too short to give every row its own button is not a shop. The
    -- caller already returns when the band is non-positive, but a band of a few
    -- pixels passes that test and then draws ten 14 px buttons stacked 0.32 px
    -- apart, each one 7 px above its own row, so the topmost plus covers every
    -- row's visible plus. Refuse the whole band instead: a shop with no rows is
    -- better than a shop whose buttons all hit the same spot.
    if rowH < 14 then return end
    local rowSize = clamp(rowH * 0.42, 8, 14)
    -- Button geometry: a small square at the right of every row. The "+" adds
    -- one, the "-" sells one back. They are separate regions with separate
    -- action ids, so a click near the minus can never add by accident.
    local btn = clamp(rowH * 0.62, 14, 22)
    local btnGap = btn * 0.35
    local glyph = clamp(btn * 0.62, 9, 14)
    for index = 1, #sim.SHOP do
        local item = sim.SHOP[index]
        local rowY = y + (index - 1) * rowH
        local count = sim.itemCount(model.tank, item.id)
        -- Nothing is capped: the + button is always live, and the count column
        -- prints the bare number. A fish still cannot be sold down to nothing
        -- -- the tank always keeps one.
        local canAdd = true
        local canSell = count > 0
            and (item.kind ~= "fish" or #model.tank.fish > 1)
        local affordable = model.tank.creative or model.tank.sd >= item.price
        local name = text(ITEM_NAME[item.id] or "item_plant")
        -- The value column is a count, always. It used to print the item's
        -- price whenever the count was zero, so a row you had just sold back
        -- to nothing read "40" or "180" in the same glyphs a count of forty
        -- would use -- the shop looked like it still held stock it did not.
        -- The price now sits beside the name, dim and small, where it reads as
        -- what the item costs rather than as how many you own.
        local valueText = tostring(count)
        local color = (count > 0 or affordable) and 0xEAF6FC or 0x8C6E5A
        if index % 2 == 1 then
            draw.rect(x + w * 0.04, rowY, w * 0.92, rowH,
                0xFFFFFF, 6, 0.04)
        end
        -- Right to left: minus square, value, plus square.
        local minusX = x + w * 0.93 - btn
        local valueRight = minusX - btnGap
        local valueW = measure(valueText, rowSize)
        local plusX = valueRight - valueW - btnGap - btn
        local nameX = x + w * 0.07
        draw.text(nameX, rowY + (rowH - rowSize) * 0.4, name,
            rowSize, color, 0, false, true)
        -- The price, after the name. Dropped when the row is too narrow to
        -- hold it clear of the plus square -- a truncated price is worse than
        -- no price.
        local priceText = "\u{00B7} " .. tostring(item.price)
        local priceSize = math.max(8, rowSize * 0.85)
        local priceW = measure(priceText, priceSize)
        local priceX = nameX + measure(name, rowSize) + 8
        if priceX + priceW <= plusX - btnGap then
            draw.text(priceX, rowY + (rowH - priceSize) * 0.4, priceText,
                priceSize, affordable and 0x9FB6C6 or 0x8C6E5A, 0, false, true)
        end
        draw.text(valueRight - valueW, rowY + (rowH - rowSize) * 0.4,
            valueText, rowSize, color, 0, false, true)
        local btnY = rowY + (rowH - btn) * 0.5
        -- The row body region ends where the plus square begins. On a very
        -- narrow panel that can go negative, and a negative width is not a
        -- region -- it silently swallows clicks meant for the row above.
        local rowBodyW = plusX - (x + w * 0.04) - btnGap
        if rowBodyW < 0 then rowBodyW = 0 end
        local function button(bx, sign, enabled, action)
            draw.rect(bx, btnY, btn, btn, 0xFFFFFF, 4,
                enabled and 0.10 or 0.03)
            local gw = measure(sign, glyph)
            draw.text(bx + (btn - gw) * 0.5, btnY + (btn - glyph) * 0.5,
                sign, glyph, enabled and 0xEAF6FC or 0x44525E,
                0, false, true)
            if enabled then
                interaction.region({
                    key = action.key,
                    shape = { type = "rect", x = bx, y = btnY,
                        width = btn, height = btn },
                    cursor = "hand",
                    events = { click = action.click },
                    accessibility = { role = "button", label = name },
                })
            end
        end
        button(plusX, "+", canAdd, { key = "shop.add." .. index,
            click = { id = "shop.buy", value = { id = item.id } } })
        button(minusX, "\u{2212}", canSell, { key = "shop.sub." .. index,
            click = { id = "shop.sell", value = { id = item.id } } })
        -- The body of the row adds too, so a click on the name or the price
        -- works. Its region stops before the minus square.
        if canAdd and rowBodyW > 0 then
            interaction.region({
                key = "shop.row." .. index,
                shape = { type = "rect", x = x + w * 0.04, y = rowY,
                    width = rowBodyW, height = rowH },
                cursor = "hand",
                events = { click = { id = "shop.buy",
                    value = { id = item.id } } },
                accessibility = { role = "button", label = name },
            })
        end
    end
end

-- The shop as a host side panel, the same surface the clipboard widget uses.
-- Immediate drawing, so this returns nil and the panel callback paints
-- directly -- no view.surface.panel needed. The panel is non-modal: the card
-- keeps its own hit regions and keeps running while it is up.
--
-- Read the panel's own content box here, not the card size and not the values
-- passed to widget.openPanel. The request is a hint the host clamps; the
-- callback has to lay out against what it actually got.
--
-- No shopOpen gate. The panel only exists because we asked for it, and the
-- host may deliver the first frame before the opened event (api-v2.md:279).
-- Gating on the flag would blank the body on a fast open.
local function panel(_context, model)
    local w = layout.contentWidth()
    local h = layout.contentHeight()
    if w <= 0 or h <= 0 then return end
    local pad = 14
    local bodyW = w - pad * 2
    -- A panel narrower than its own padding has no usable body. `w <= 0` alone
    -- let a 20 px content box through, and `bodyW` went negative into
    -- draw.rect and draw.line below, which the host rejects.
    if bodyW <= 0 then return end
    local headerSize = clamp(h * 0.045, 12, 16)
    -- The host's panel title bar already shows 商店 and the close button, so the
    -- body header carries only the numbers.
    local header = text("hud_stats", sandLabel(model), #model.tank.fish)
    draw.text(pad, pad, header, headerSize, 0xF4FBFF, 0, true, true)
    -- Measure the header instead of guessing its height. The old code advanced
    -- by `headerSize * 1.8`, but draw.text lays out on the font's own line box,
    -- which is taller than the point size -- so the rule and the first row were
    -- pushed down and left a band of empty panel between the header and the
    -- list. Reading the measured height keeps the gap equal to the padding.
    local _, headerH = measure(header, headerSize)
    if headerH <= 0 then headerH = headerSize * 1.4 end
    local lineY = pad + headerH + 6
    draw.line(pad, lineY, pad + bodyW, lineY, 1, 0xFFFFFF, 0.10)
    local rowsTop = lineY + 6
    local rowsH = h - rowsTop - pad
    if rowsH <= 0 then return end
    drawShopRows(model, pad, rowsTop, bodyW, rowsH)
end

-- ---------------------------------------------------------------------------
-- Render / events
-- ---------------------------------------------------------------------------

local function render(_context, model)
    local w = layout.contentWidth()
    local h = layout.contentHeight()
    if w <= 0 or h <= 0 then return end

    -- Unconditional. The panel is non-modal, so the card stays live and keeps
    -- taking feed clicks and right-clicks while the shop is up. Gating this on
    -- shopOpen also cost the menu permanently once the flag and the host
    -- disagreed -- the region was skipped and there was no way back.
    interaction.region({
        key = "tank.water",
        shape = { type = "rect", x = 0, y = 0, width = w, height = h },
        cursor = "crosshair",
        events = {
            contextMenu = { id = "menu.open" },
        },
        accessibility = { role = "group", label = text("name") },
    })

    if isCode(model.mode) then
        planAnimals(model)
        renderAscii(model, w, h)
    else
        planAnimals(model)
        renderGraphics(model, w, h)
    end

    if model.toastKey and time.now() < model.toastUntil then
        local size = clamp(h * 0.05, 9, 13)
        -- The count is only passed for the counted wording. The plain keys have
        -- no `{0}` in them, and handing `l10n.tr` an argument its string does
        -- not use is host behaviour this widget has never had to rely on.
        local label = model.toastCount
            and text(model.toastKey, model.toastCount)
            or text(model.toastKey)
        local tw, th = measure(label, size)
        local bw = tw + size * 2
        local bh = th + size * 1.1
        local bx = (w - bw) / 2
        local by = h * 0.06
        draw.rect(bx, by, bw, bh, 0x0B1B26, bh / 2, 0.92)
        draw.strokeRect(bx, by, bw, bh, 0xFFFFFF, bh / 2, 1, 0.12)
        draw.text(bx + size, by + (bh - th) / 2, label, size, 0xEAF6FC,
            0, false, true)
    end
end

local function applySettings(model, keys)
    for index = 1, #keys do
        local key = keys[index]
        if key == "view" then
            model.mode = resolveMode(setting("view", nil)
                or setting("mode", nil), setting("appearance", nil))
            model.appearance = isNeon(model.mode) and "neon" or "classic"
            startDriver(model)
        elseif key == "speed" then
            model.speed = tonumber(setting("speed", "1")) or 1
        elseif key == "background" then
            model.background = oneOf(setting("background", "deep"),
                { "host", "deep", "twilight", "lagoon", "kelp", "reef",
                    "black", "custom" }, "deep")
        elseif key == "bgColor" then
            model.bgColor = settingColor("bgColor", 0x0E3A4E)
        elseif key == "waterAlpha" then
            model.waterAlpha = settingNumber("waterAlpha", 100, 0, 100)
        elseif key == "creative" then
            -- Live switch: the tank copy follows the setting so the shop's
            -- free-purchase path flips without a reload.
            -- `tank.creative` is the one flag everything reads; there is no
            -- separate model copy to keep in step with it.
            model.tank.creative = settingBool("creative", false)
        end
    end
    widget.invalidate()
end

local function handleAction(model, id, value)
    if id == "mode.lively" or id == "mode.neon" or id == "mode.code" then
        -- The context menu switches to a named view directly.
        local mode = id:sub(6)
        if model.mode ~= mode then
            model.mode = mode
            model.appearance = isNeon(mode) and "neon" or "classic"
            storage.set("view", mode)
            startDriver(model)
            widget.invalidate()
        end
    elseif id == "shop.open" then
        -- The guard exists to stop a second openPanel while one is already up,
        -- but it also made the shop unreachable for the life of the instance if
        -- the flag ever got ahead of the host. The only clear path was the
        -- `panel/closed` event, and a panel destroyed without one -- host
        -- restart with the panel open, a visibility change, dispose -- left
        -- shopOpen true forever, so this branch returned early on every click
        -- and the menu item was inert. Closing the panel first costs nothing
        -- when none is up and recovers the flag when one is not really there.
        if model.shopOpen then
            model.shopOpen = false
            widget.closePanel()
        end
        model.shopOpen = true
        -- A side panel, not a centred dialog: ten rows do not fit the card, and
        -- a panel gets its own surface with normal row heights without drawing a
        -- scrim over the desktop or swallowing input the way a dialog does.
        --
        -- 380 x 420 leaves ~34 px per row after the header, which is readable at
        -- the panel's fixed row height. No scroll region is registered: adding
        -- one means interaction.scroll plus a clipped hit test, and ten rows do
        -- not need it yet.
        widget.openPanel({
            title = text("shop_title"),
            width = 380,
            height = 420,
        })
        widget.invalidate()
    elseif id == "shop.buy" then
        local item = type(value) == "table" and value.id or nil
        local ok, reason = sim.buy(model.tank, item)
        if ok then
            -- A purchase is a deliberate act on the tank now on screen, so it is
            -- the point where the player has accepted the new tank: from here
            -- the live slot is written again. See setup() for why it was held.
            model.saveBlocked = false
            saveNow(model)
            toast(model, "toast_buy")
        elseif reason == "poor" then
            toast(model, "toast_poor")
        end
        widget.invalidate()
    elseif id == "shop.sell" then
        local item = type(value) == "table" and value.id or nil
        local refund, reason = sim.sell(model.tank, item)
        if refund and refund > 0 then
            model.saveBlocked = false
            saveNow(model)
            toast(model, "toast_sell")
        elseif reason == "last" then
            -- Selling the last fish would leave an empty tank, which the save
            -- loader rejects anyway.
            toast(model, "toast_last_fish")
        end
        widget.invalidate()
    elseif id == "fish.pet" then
        local index = type(value) == "table" and tonumber(value.index) or 1
        local ok = sim.pet(model.tank, index)
        if not ok then toast(model, "toast_pet_cool") end
        widget.invalidate()
    elseif id == "tank.feed" then
        feedAt(model, 0.5, 0.2)
        widget.invalidate()
    elseif id == "tank.pause" then
        model.paused = not model.paused
        if model.paused then
            animation.cancelFrame("sim")
        else
            local now = time.now()
            model.lastAdvanceMs = now
            model.lastFrameMs = now
            startDriver(model)
        end
        widget.invalidate()
    elseif id == "tank.reset" then
        if model.confirmReset > 0 and time.now() <= model.confirmReset then
            model.tank = sim.newTank((time.now() % 100000) + 1)
            -- `newTank` starts a plain tank. Creative mode is a setting, not
            -- part of the tank, so it has to be re-applied or a reset silently
            -- turns infinite sand dollars back into a finite balance.
            model.tank.creative = settingBool("creative", false)
            local now = time.now()
            model.confirmReset = 0
            driver.reset(model, now)
            model.lastFeedMs = 0
            model.toastUntil = 0
            -- The panel shows live tank state. A reset leaves it open against a
            -- tank that no longer exists, so take it down with the reset.
            if model.shopOpen then
                model.shopOpen = false
                widget.closePanel()
            end
            -- A reset is the player explicitly throwing the tank away, so it is
            -- also the clearest "yes, write the new tank" -- unblock the slot.
            model.saveBlocked = false
            saveNow(model)
            toast(model, "toast_reset")
        else
            model.confirmReset = time.now() + 3000
            toast(model, "toast_reset_confirm")
        end
        widget.invalidate()
    end
end

-- Drains the tank's event queue. The queue used to grow without bound because
-- nothing consumed it, and the two moments a player should be told about (a
-- fish grew up, a fish reached full trust) were written into it and never
-- shown. Meal and buy events are dropped here: a meal is too frequent to
-- toast, and buying already toasts from the action handler.
--
-- Offline growth is the reason this counts. `advanceOffline` queues one `stage`
-- event per fish that crossed a stage, and `persist.load` clears the queue
-- before it runs, so a tank of eight fry that all grew to elder while the
-- desktop was closed arrives here with eight events in a single drain. Toasting
-- each one overwrote the same slot, so the player saw one "Grew up!" and seven
-- were silently discarded -- the reward the offline path goes to great lengths
-- to pay correctly was never communicated. Counting them says it once, with the
-- real number.
local function drainEvents(model)
    local events = sim.takeEvents(model.tank)
    local counts = {}
    local order = {}
    for index = 1, #events do
        local key = sim.eventToastKey(events[index].kind)
        if key then
            if not counts[key] then
                counts[key] = 0
                order[#order + 1] = key
            end
            counts[key] = counts[key] + 1
        end
    end
    for index = 1, #order do
        local key = order[index]
        local n = counts[key]
        -- One animal: the plain wording, and no argument -- its string has no
        -- placeholder. Several: the counted key, which does.
        if n > 1 then
            toast(model, key .. "_many", n)
        else
            toast(model, key)
        end
    end
end

local function advanceSim(model, simSeconds)
    if simSeconds <= 0 then return end
    local realSeconds = model.speed > 0 and simSeconds / model.speed or 0
    local slices = driver.substeps(simSeconds, realSeconds, 0.5)
    for index = 1, #slices do
        local slice = slices[index]
        sim.step(model.tank, slice.sim, {
            night = model.night,
            realDt = slice.real,
        })
    end
    drainEvents(model)
end

local function event(_context, model, value)
    if value.kind == "frame" and value.id == "sim" then
        if model.paused then return end
        local nowMs = time.now()
        advanceSim(model, driver.onFrame(model, nowMs, value.deltaMs or 0))
        widget.invalidate()
        if not model.paused and not isCode(model.mode)
            and not model.reduced then
            animation.requestFrame("sim")
        end
        return
    end

    if value.kind == "schedule" then
        if value.id == "tick" then
            if model.paused then return end
            local frameDriven = not isCode(model.mode)
                and not model.reduced
            advanceSim(model, driver.onTick(model, time.now(), frameDriven))
            widget.invalidate()
        elseif value.id == "autosave" then
            saveNow(model)
        elseif value.id == "clock" then
            model.night = isNight(time.now())
            widget.invalidate()
        elseif value.id == "driverBoot" or value.id == "driverRetry" then
            startDriver(model)
        end
        return
    end

    if value.kind == "visibility" then
        if value.visible then
            local now = time.now()
            model.night = isNight(now)
            model.lastAdvanceMs = now
            model.lastFrameMs = now
            -- The widget is on screen again, so the hidden-retry budget starts
            -- over; otherwise a single long hide would leave it exhausted and
            -- the next hide would get no retries at all.
            model.hiddenRetries = 0
            startDriver(model)
        else
            animation.cancelFrame("sim")
            saveNow(model)
        end
        return
    end

    if value.kind == "settings.changed" then
        applySettings(model, value.keys or {})
        return
    end

    -- The panel's close button lives in the host title bar, so the only way the
    -- model learns the shop is gone is this event. Without it shopOpen stays
    -- true and the next shop.open short-circuits on its own guard.
    if value.kind == "panel" then
        if value.action == "closed" then
            model.shopOpen = false
            widget.invalidate()
        end
        return
    end

    if value.kind == "pointer" then
        if value.targetKey == "tank.water"
            and (value.action == "up" or value.action == "click")
            and (value.button == nil or value.button == 1) then
            local w = layout.contentWidth()
            local h = layout.contentHeight()
            local sandTop = geometry.sandTop(h)
            local x, y = scene.fromScreen(value.x or w * 0.5,
                value.y or h * 0.2, w, h, sandTop)
            feedAt(model, x, y)
            widget.invalidate()
        end
        return
    end

    if value.kind == "action" then
        handleAction(model, value.id, value.value)
    end
end

local function menu(_context, model, _request)
    local pauseLabel
    if model.paused then
        pauseLabel = text("menu_resume")
    else
        pauseLabel = text("menu_pause")
    end
    -- One entry per view, with a check on the one you are in. The old single
    -- "switch to X" entry required the reader to know what the other one was
    -- called; naming all three removes the guess.
    local function view(id, key, mode)
        return {
            id = id,
            label = text(key),
            checked = model.mode == mode,
        }
    end
    return ui.menu({
        { id = "menu.stats",
            label = text("hud_stats", sandLabel(model), #model.tank.fish),
            enabled = false },
        { type = "separator" },
        { id = "tank.feed", label = text("menu_feed") },
        { id = "shop.open", label = text("menu_shop") },
        { type = "separator" },
        view("mode.lively", "mode_lively", MODE_LIVELY),
        view("mode.neon", "mode_neon", MODE_NEON),
        view("mode.code", "mode_code", MODE_CODE),
        { type = "separator" },
        { id = "tank.pause", label = pauseLabel },
        { type = "separator" },
        { id = "tank.reset", label = text("menu_reset") },
    })
end

local function dispose(_context, model, _reason)
    if model and model.tank then saveNow(model) end
end

return widget.define({
    name = l10n.tr("lua_widget.pocket_tank.name"),
    useCustomStyle = true,
    followPersonalizationDefault = true,
    bg = 0x06131C,
    border = 0xFFFFFF,
    alpha = 0.22,
    borderAlpha = 0.14,
    gradientEndA = 0.0,
    settings = settings,
    setup = setup,
    render = render,
    event = event,
    menu = menu,
    panel = panel,
    dispose = dispose,
})
