# Cyber Tank · 赛博鱼缸

An unofficial SnowDesktop widget: a tiny fish tank that swims, grows and saves
up sand dollars. One tank, three views — **lively** (painted), **neon** (line
art) and **code** (ASCII characters).

Inspired by [pocket-tank](https://github.com/mediacutlet/pocket-tank) (the
ESP32-S3 fish tank) and [pocket-reef](https://github.com/gmchenn-sys/pocket-reef)
(the ASCII variant). This is an original Lua implementation for SnowDesktop;
it is not affiliated with either project.

## What it does

- **Three views** — Lively (a 27-blade kelp bed in two clusters with an open
  lane, procedural fish with three body forms, forked tails, a pale belly and a
  darker back), Neon (the same scene as line
  art) and Code (character art on the same background, neon cyan / green / amber
  ink with a halo behind every glyph, a kelp band rooted at the floor,
  `><(((o>` fish strings drawn larger than the vector fish so they read at the
  same weight). All three share the water line, sand line, fish anchor and decor
  anchors, so the tank does not resize when you switch.
- **Three views, one tank** — lively, neon and code are rendering branches over
  one simulation: the fish, growth, feeding, critters and saves are identical in
  all three. The lively view is a painted tank; neon redraws it as line art with
  hair-thin bright outlines, a narrow halo, transparent fish bodies with a gill
  arc, a dim offset double standing in for the front pane's reflection, a sparse
  kelp bed and one amber polyline for the seabed; the code view draws the same
  scene as characters, with `><(((o>` fish strings, mirrored seahorse and
  octopus blocks, and a glyph halo. Front to back there are three layers —
  **background** (theme colour + opacity), **environment** (sand, plants, decor,
  bubbles) and **animals** (fish, food, critters) — and switching views changes
  only how the environment and animal layers are rendered, never what they do.
- **Fish with drives** — hunger, energy, stress and curiosity, plus bold and
  social traits. Seven goals: seek food, follow a friend, inspect the reef,
  visit bubbles, explore, rest, dart play.
- **Growth** — fry → juvenile → adult → elder (2 h / 12 h / 96 h of lit time;
  night growth is 0.25×). Fish never die.
- **Sand dollars** — the tank earns **1 SD per minute of sim time**, whether or
  not anything is eaten; offline time earns at the same rate. Stage-ups pay an
  extra 5/10/25, full trust pays 15. The shop sells sea grass, a snail, coral, a
  castle, a sea urchin, a strawberry crab, a seahorse, an octopus, a rock and an
  extra fish. Every row has a `+` and a `−` and there is no ceiling: any item
  can be bought without limit. Selling pays back half the price; the tank
  always keeps at least one fish. It opens as a host
  side panel (`widget.openPanel`) — its own window beside the card, so ten rows
  get readable height. A click outside the panel dismisses it; the click itself
  is consumed by the dismissal.
- **Curved fish, three real shapes** — the body is a closed quadratic curve
  through six anchors (Catmull-Rom spline, split at the midpoint into
  quadratics), not an octagon, so there is no visible corner on any edge. The
  three forms carry their own anchors — spindle, dart and disc — rather than one
  outline at three heights. There are three tail shapes and no other fins: the
  dorsal crest and the pectoral fin were removed, because at this size they read
  as debris stuck to the body rather than as fins. Every fish is wider than it is
  tall at every stage, the tail stays inside the body's own vertical envelope,
  and `fish.update` reports the half-extents it actually drew so the renderer
  clamps against the real silhouette rather than a constant.
- **Feeding** — a click scatters 3–5 flakes with their own drift and wobble;
  fish are kept hungry and a pellet preempts whatever goal they were on, so
  they turn toward it on the next step. A chase sprints: base speed rises with
  the distance to the pellet, and the fish turns harder than it does while
  cruising. One pellet is eaten per bite, with a short interval between bites,
  so a burst is chewed through over a couple of seconds instead of vanishing on
  the first frame. Each pellet adds temporary feeding growth that stacks while
  the fish keeps eating — it can swell until it fills the tank and bumps the
  glass — then relaxes back to normal over a few seconds once the food is gone.
  Every bite re-arms the excitement puff (+35% vector, +75% ASCII) and the
  faster tail beat; food is drawn under the fish so no pellet is left floating
  in front of the enlarged body.
- **Interaction** — click the water to drop food, click a fish to pet it
  (trust +, 30 s cooldown), and right-click for the component menu: current
  sand dollars and fish count, feed, shop, switch view, pause, reset. There is
  no persistent bottom bar and no overlay badge: the numbers live in the
  context-menu header and the shop panel header.
- **Creative mode** — a settings toggle that does one thing: the sand-dollar
  balance is infinite. It reads `∞` in the shop header and the context menu,
  purchases cost nothing, and nothing else changes — the tank is not pre-filled,
  so the shop's `+` and `−` still work and the counts still mean something.
  Off, the normal economy resumes and anything already bought stays bought.
  The settings toggle is the source of truth; the save carries a copy only for
  forward compatibility.
- **Animals** — snail, crab, sea urchin, seahorse and octopus are drawn from
  hand-written primitives in `main.lua`, and they run the fish's own movement
  code: one tick, one list (`tank.animals`), the same chase speed, turn rate,
  bite interval and goal hold as the fish. The only difference is the band each
  one may move in — the sand for the three walkers, the water column for the
  two swimmers — and a 0.55× speed multiplier. Each animal carries its own
  drawing envelope (`scene.CRITTER_EXTENT`), so a fed one is pushed back inside
  the tank instead of growing through the glass, and all three views share one
  anchor table (`scene.CRITTER_DROP`) plus the shared sim→pixel mapping. The
  neon view strokes the same shapes as outline and halo instead of filling
  them.
- **Feeding swell** — each pellet adds growth and re-arms a 2.5 s hold, so an
  animal that keeps eating keeps growing. Recovery starts only after the hold
  expires; pressing into a wall arms the impact scar and leaves the swell to
  its own decay.
- **Backgrounds** — one layer, shared by all three views: transparent (the host
  material or wallpaper shows through untouched), deep sea, twilight, lagoon,
  kelp forest, reef, black, or a custom color, with one opacity control. There
  is no separate code-view scrim and no night dimming of the background — the
  theme colour and the opacity slider are the whole model, so the three views
  can never disagree about what a theme looks like.
- **Depth** — the kelp bed draws in two passes with the fish between them, so a
  fish low in the water swims behind the near blades instead of always sitting
  on top of the whole bed.
- **Day and night** — 22:00–07:00 dims the sand, plants, decor, bubbles, food
  and fish, and slows the fish. The background itself is not dimmed: it is the
  theme colour you chose at the opacity you chose, at every hour. Tired fish
  settle into rest at night and stay down until their energy recovers.
- **Decor** — bought items actually appear: castle, branching coral, rock,
  urchin and strawberry crab. The neon view draws all of them as line art.
- **Critters** — a bought snail, crab, urchin, seahorse or octopus is a live
  animal, not a sticker: it is built by the same `newFish` as a fish and runs
  the same tick — hunger, energy, goals, rest, the night slowdown, the chase
  turn. They compete for the same food as the fish; whichever animal reaches a
  pellet first gets it. The one difference is the band: floor critters (snail,
  crab, urchin) own the sand (y 0.80–0.90, resting exactly on the sand line)
  and a swimming critter (seahorse, octopus) owns the water column
  (y 0.10–0.84). A floor animal does not see a pellet still sinking; it waits
  for the flake to land.
- **Persistence** — fish, age, trust, unlocks and balance survive restarts;
  offline time is applied on launch (capped at 7 days).
- **Speed** — 1× / 4× / 16× in the component settings (default 1×).
- **No model** — the original's 14M transformer only picked goal tokens; here
  the same behaviour is a threshold policy plus a seeded random roll.

## Install

1. Build the package: `snowwidget pack . cyber-tank.snowwidget` (see below).
2. SnowDesktop → 组件管理 → 从文件安装 → pick the `.snowwidget`.
3. Add 赛博鱼缸 from the component gallery.

The widget needs no network, no permissions and no external helper.

## Build and test

Toolchain: `snowwidget` from the SnowDesktop distribution directory
(`<SnowDesktop>\distribution\snowwidget.exe`).

```powershell
snowwidget lint .
snowwidget test .
snowwidget preview . out-4x2.png --columns 4 --rows 2 --locale zh-CN --canvas-size 512 --padding 24
snowwidget preview . out-code.png --columns 4 --rows 2 --locale zh-CN --storage view=code
snowwidget quality .
snowwidget validate .
snowwidget pack . cyber-tank.snowwidget
```

Live iteration: copy the package to
`<SnowDesktop>\data\widgets\dev\pocket-tank` and let the host hot-reload it.

## Layout

- Default 4×2, minimum 2×2, maximum 5×4.
- Cards narrower than 260 px thin the kelp bed (every other blade, 0.72 scale)
  so the water does not turn into a hedge. Nothing else changes with width.
- The shop is not in the card. It opens from the right-click menu as a host side
  panel at 380 × 420, laid out against whatever content box the host grants.

## Files

| Path | Purpose |
| --- | --- |
| `main.lua` | widget definition, renderers, events, menu, persistence wiring |
| `modules/sim.lua` | drives, goals, growth, economy, shop (pure) |
| `modules/fish.lua` | vector fish geometry: spline body, tails, eyes |
| `modules/ascii.lua` | code-view character art: fish glyphs, critter blocks, bubbles (pure) |
| `modules/persist.lua` | versioned save/load and offline catch-up (pure) |
| `modules/scene.lua` | shared sim-to-pixel scene mapping (pure) |
| `modules/geometry.lua` | the one definition of water line, sand line, fish length |
| `modules/neon.lua` | the neon art direction as numbers: strokes, halos, ghost offset, ground stops (pure) |
| `modules/safe.lua` | draw-argument guards: thickness, alpha, radius, sweep (pure) |
| `modules/scale.lua` | fish draw size from growth and excitement (pure) |
| `modules/driver.lua` | frame/tick time bookkeeping and substeps (pure) |
| `modules/decor.lua` | decor geometry, castle proportions (pure) |
| `modules/color.lua` | shade and night-dim helpers (pure) |
| `modules/rng.lua` | deterministic LCG |
| `tests/` | 168 pure tests (`snowwidget test`) |
| `assets/fonts/JetBrainsMono-Regular.ttf` | bundled monospace face, SIL OFL 1.1 |

## Credits

- Simulation design and constants: [pocket-tank](https://github.com/mediacutlet/pocket-tank)
  (PolyForm Noncommercial License 1.0.0). No source code was copied; the Lua
  implementation is clean-room from the published design.
- ASCII aquarium idea: [pocket-reef](https://github.com/gmchenn-sys/pocket-reef)
  (MIT).
- Code-view glyph style: [ASCII-Aquarium](https://github.com/POWER-PILL/ASCII-Aquarium)
  (design reference only; that repository ships no license file, so no code or
  data table was copied. The `><(((o>` form is folk ASCII art that predates it.
  Our glyphs are generated from a three-entry species table, not lifted from
  its literal string array).
- Font: [JetBrains Mono](https://github.com/JetBrains/JetBrainsMono), SIL Open
  Font License 1.1 (`assets/fonts/OFL.txt`).

## License

MIT. See `LICENSE`.
