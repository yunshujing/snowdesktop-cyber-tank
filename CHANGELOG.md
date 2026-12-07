# Changelog

## 2.0.10 — 2026-12-07

- **鱼的每个字形从两遍改一遍，代码视图终于真的下来了。** 这是整屏最后一块大头：
  一条鱼的字符画 6–11 个字符，每个都走 `glowPut`（一层淡晕 + 一层实心）。鱼是卡上
  最亮、最大的一档墨色，去掉底晕照样清楚；光晕留给体积小、真正需要它的动物和装饰。
- **之前的"验证通过"是测法错了，这里更正。** `lastError` 是**会被下一帧成功渲染清空**的，
  我原来每 10 秒读一次，几乎永远读不到单帧失败。改成每 250 ms 采样后真相出来了：
  - **2.0.6（当时已发布的版本）稳态 192/398 帧失败，约 48%**
  - 2.0.10 同样口径 **0/239**
  也就是说代码视图在这个宿主的预算下一直超，不是某一版才坏的；2.0.7–2.0.9 逐步把它
  压下来，2.0.10 才真正进到预算内。
- 196 个用例，lint / validate / quality 全绿。

## 2.0.9 — 2026-12-07

- **配额算的是 Lua 指令数，不是绘制次数——之前一直在错的地方省。** 2.0.8 把水草从
  两层改单层后，真实桌面仍然报超限，只是错误行从第一段水草挪到第二段，再挪到
  `buildFishCover`。行号一路后移说明每削一处下一处才暴露，整帧总量才是问题。
- **两处循环在白做工。** 背景散布点每帧迭代 **513 格只为画约 25 个字**——没通过
  测试的 488 格和通过的格子一样贵。改成隔行隔列采样，**140 次迭代**，散布看上去没区别。
  扫描线每帧 60 次 `draw.line`，改成每 8 px 一次即 30 次，终端质感不变。
- **空鱼缸不再算食物遮挡。** `buildFishCover` 唯一的作用是判断哪颗食被鱼挡住，可它在
  没有鱼食时也每帧为每条鱼算一遍屏幕位置与封顶尺寸。空食物列表直接返回。
- **水草 stride 3 → 4**（108 → 63 次绘制）。每第四根画一根，缝更宽，本来也更像参考图。
- 真实桌面连续 **300 秒零 `lastError`**，另加 24 次独立轮询同样干净。
- 196 个用例，lint / validate / quality 全绿。

## 2.0.8 — 2026-12-07

- **代码视图不再撞配额空白。** 水草是这一屏最大的一块字形：九根草、每根最多十五行，
  原来每行都走 `glowPut`（一层淡晕 + 一层实心），实测 392×240 下这一块每帧就要
  **190 次 `draw.text`**，正好是回调被杀的地方——`renderAscii` 在这里抛出
  `widget execution quota exceeded`，整张卡片空白。水草改成单层 `flatPut`（去掉光晕），
  代码视图 lua 开销 960 → 903 ms / 5 s。水草是背景纹理，颜色本来就是亮的那一档，
  单层照样读得出是一根发光的草。
- 196 个用例，lint / validate / quality 全绿。

## 2.0.7 — 2026-12-07

- **动物多到一定数量不再让卡片变空白。** 上一版给鱼加了绘制上限，动物一只都没加：
  `persist.load` 允许存档带每种 999 只（五种共 4995 只），创造模式又能免费买，于是
  一次回调被要求画五千只动物——比 60 条鱼严重得多，因为一只动物的图元比一条鱼还多。
  新增 `ANIMAL_DRAW_CAP = 48`：鱼和动物共用同一个配额，鱼先入场，动物按种类轮转分配，
  所以「999 只蜗牛 + 1 只螃蟹」不会画成 46 只蜗牛、一只螃蟹都没有。动物还留了
  `CRITTER_DRAW_FLOOR = 12` 个保底名额，48 条鱼的满缸不会把三只蜗牛挤没。
- **存档里几千只动物不再让加载直接崩。** 这条比绘制更早触发：每只动物都要 `newFish`
  造一张表（十几次 rng），而 `addCritter` 每次都重建整个 `animals` 列表，是 O(n²)。
  实测 **400 只读得进来、800 只 `sim.lua:1193` 配额超限**，一帧都还没画。现在批量
  加载走 `deferSync`，整轮只重建一次；构造本身的上限实测在 1500–1700 之间，所以
  `CRITTER_LIVE_CAP = 256` 兜底，超出部分不再造实体，但 **`counts` 保留玩家真正拥有的
  数量**——不然下一次自动存档就把多出来的永久写没了（400 只回来变 256 只）。卖的时候
  先扣数量、有实体才删实体，所以被截断的缸也能一路卖到零。
- **离线不再把吃食反应冻住。** `grow` / `growHold` / `excite` 只在 `step()` 里衰减，
  离线那段完全没动，而 `growDraw` 不存档、`sim.drawn` 会回退到原始 `grow`——所以哪怕
  只关一分钟，回来第一帧画的是关桌面时那个撑大的尺寸，然后整整 27 秒都挂在那儿。
  现在 `advanceOffline` 对鱼和动物都跑一遍 `relaxMeal`，并把缓动对直接落到终值（离线期间
  没有画面可插值）。
- 196 个用例，lint / validate / quality 全绿。正常鱼缸三视图逐像素零差异（0/262144）。

## 2.0.6 — 2026-12-07

- **鱼多到一定数量不再让卡片变空白。** 商店对鱼没有购买上限（200 沙币一条，
  闲置每分钟赚 1 币，一个晚上就能买到 60 条），而每条鱼约 15 次绘制调用。实测
  矢量视图在 **59 条能画、60 条直接 `widget execution quota exceeded`**，回调被
  中止、卡片全空——这是这个组件最严重的失败形态。新增 `FISH_DRAW_CAP = 48`
  绘制上限（装饰早就有 `DECOR_DRAW_CAP = 24`，鱼一直漏了）。鱼缸仍然保留每一条
  鱼：它们照常吃食、长大、存档，只是不再画出来。90 条鱼的夹具现在两个视图都能渲染。
- 185 个用例，lint / validate / quality 全绿。

## 2.0.5 — 2026-12-07

- **喂食终于能让鱼重新活泼。** 压力只在休息时下降，游泳时一直涨（吃饱了也涨
  0.0008/s），所以任何鱼缸大约 2.6 小时后必然撞到 `stress > 7.5` 的休息阈值，
  然后永久停在 36–40% 时间休息、移动速度只剩 0.03 的状态。喂食只降低 hunger、
  不降 stress，于是「越养越呆」。现在每咬一口食也降 0.25 压力（`MEAL_CALM`），
  一次投喂撒 3–5 片就能把鱼从阈值拉回来。实测：存档原样 36% 休息，喂一次 8%，
  喂食并摸一下 0%。
- 183 个用例，lint / validate / quality 全绿。

## 2.0.4 — 2026-12-07

- **休息不再两秒一起卧。** 压力在游泳时涨（饥饿时 0.004/s）、休息时降（0.006/s），
  稳态就是 40% 时间在休息——鱼正好停在 7.5 这个触发线上时，每两步就在休息和活动之间
  翻一次。实测饥饿状态 120 秒内翻了 58 次，读起来是抽搐不是歇着。新增
  `STRESS_REST_EXIT = 7.45`：进入休息还是 `stress > 7.5`，但躺下之后要降到 7.45 才起。
  同样 40% 的休息占比，起卧次数 58 → 10，单次休息从 2 秒变成 10 秒。
- 181 个用例，lint / validate / quality 全绿。

## 2.0.3 — 2026-12-07

- **吃食不再一卡一卡。** 咬到一口时仿真把 `grow`（+26%）和 `excite`（+35%）
  同时拉到峰值，绘制尺寸在两帧之间跳了 61%，连吃四口就是四次跳。现在渲染读
  一对缓动值（`sim.drawn`），在 0.1 秒内追上仿真值：60 fps 下每帧最多
  4.7 px，半秒内到位。仿真真值不变，hold 与回缩曲线也不变。三视图共用这一对
  值，动物和鱼一致。
- 179 个用例，lint / validate / quality 全绿。

## 2.0.2 — 2026-12-07

两轮全量审计后的修复。第一轮找出配额、存档、越界三类问题，第二轮针对第一轮
的补丁再审，又找出五处——其中两处是补丁自己引入的。176 个用例，lint、
validate、quality 全绿。

- **喂食时不再撞执行配额。** `drawFood` 原本对每颗鱼食 × 每条鱼重算一遍鱼的
  屏幕位置与封顶尺寸，23 条鱼 + 24 颗鱼食就中止回调、卡片空白。新增
  `buildFishCover()` 每帧建一份缓存，矢量与代码视图共用，实测阈值 23 → 40 条。
- **存档读不出来时不覆盖。** `persist.load` 对版本不符或结构损坏的存档返回
  nil，`setup` 把原值移到 `save.unreadable` 并暂停写入，直到玩家买 / 卖 /
  重置才恢复。之前是「读不出 → 造新缸 → 30 秒后覆盖唯一存档」的静默清空。
- **吃食膨胀与 hold 进存档。** `grow`/`growHold`/`excite` 三个字段原本不写，
  重启正好落在 2.5 秒 hold 里时，刚吃饱的鱼会从 1.26× 弹回 1.0×。
- **动物包围盒按绘制代码重算。** 霓虹描边半宽也要算进去（章鱼 up 0.99 = 弧心
  0.10 + 半径 0.78 + 描边/2 0.11），声明小了 `fitScale` 缩完仍然出界。
- **代码视图的动物按水柱夹取，不再按整张卡。** 这是第二轮发现的问题：
  `fitScale` 用的是 `h`，而矢量路径对游动动物用的是 `sandTop`，同一只喂撑的
  海马在代码视图会画到沙线以下。现在两边共用 `scene.critterBox()`。实测
  沙线以下的亮像素 906 → 134。
- **代码视图的鱼长按真实几何重算。** `FISH_SPANS` 原本六个值比
  `nose + |tip|` 高 0.02–0.04，注释却写着「read off fish.lua」。改为实测值，
  测试也改成从 `fish.update` 的 extent 反推，改 `fish.lua` 会直接失败。
- **提示计数不再泄漏。** 一条带数量的提示（「3 条鱼长大了」）之后再来一条不带
  数量的提示，`toastCount` 残留旧值，会把一个 `{0}` 传给没有占位符的字符串。
- **隐藏重试预算在成功后复位。** 之前只在可见事件时清零，第二次长时间隐藏
  拿到的重试次数比第一次少。
- **小卡防护。** 商店行高 < 14 px、面板内容宽 <= 0 时提前返回，不再画零尺寸。
- **装饰绘制上限。** 合法存档最多 4 × 999 组装饰，绘制侧封顶 24 组，买卖与
  计数不受影响。

## 2.0.1 追加 — 2026-12-03

同版本内的展示层补齐，不改组件版本号：只动预览图、README 和仓库元数据，
包内容与 2.0.1 已发布的一致。

- **加了预览画廊。** 另外三个组件都带 `previews/` 目录和 `previewGallery`
  数组，这个只有一张封面，所以列表页比它们空。新增代码视图、霓虹视图的
  4×2 与生动视图的 5×4 三张，封面换成内容饱满的 4×2。
- **画廊图展示满缸。** 预览夹具渲染的是空缸——两条鱼加一片水草，静态图里
  看着像张空白卡片。画廊从一份临时副本渲染，那份副本的 setup 把缸填满
  （五条鱼、五只动物、水草、珊瑚、城堡、礁石），三个视图都有东西可看。
  临时副本只用于渲染，发布的包没有改动。
- **README 改成其他组件的结构** —— 功能 / 安装 / 设置项 / 兼容性 /
  实现要点 / 开发 / 设计来源 / 第三方资源 / License，预览图、非官方声明、
  仓库与工坊同步说明都放在开头。之前那份英文条目式和其他三个仓库不一致。
- 仓库元数据：topics `aquarium, desktop-widget, lua, snowdesktop,
  snowdesktop-widget, windows`，homepage 指向工坊页面。
- 无代码改动；168 测试、lint、validate 全绿。

## 2.0.1 — 2026-12-03

- **The workshop blurb now carries the repo link.** The description the
  workshop page shows is the widget's own locale string, so the source URL
  lives there rather than in the store form. Both locales now end with the
  repo link, and the English text no longer says "pocket fish tank" -- it still
  had the old name after the 2.0.0 rename.
- No code change; 168 tests, lint and validate green.

## 2.0.0 — 2026-12-03

The widget is published as **赛博鱼缸 / Cyber Tank**, and the version line is
reset to 2.0.0 for the public release. Nothing about the tank changed in this
entry -- it is the 1.18.3 build under a new name.

- **Renamed.** `name` and both locale names now read 赛博鱼缸 (zh) / Cyber Tank
  (en). The internal `slug` stays `pocket-tank`: it is the identity the host
  binds the live instance and its storage to, so changing it would orphan every
  existing save. The gallery, the workshop page and the repo all use the new
  display name.
- **Version reset to 2.0.0.** The host requires SemVer, so `2.0` alone is
  rejected; 2.0.0 is the release marker. The full 1.x history is kept below --
  nothing was squashed.
- No code change. 168 tests, lint, validate and quality all green on the same
  tree as 1.18.3.

## 1.18.3 — 2026-12-03

Final audit pass over `main.lua`, `modules/` and `widget.json`. Four defects
found, all in the animal layer; module layering, localisation and feature
declarations were already clean and are unchanged.

- **Three critter envelopes under-declared what the draw code reaches.** The
  clamp shrinks an animal until its *declared* box fits, so an under-declared
  edge stays outside the glass even after the shrink. Re-derived from the draw
  code: seahorse `up` 1.60 → 1.71 (crown 1.30 + sway 0.10 + core/2 0.31),
  snail `up` 1.95 → 2.11 (capR 0.39 + neck 0.72 + shell 1.00), snail `right`
  2.15 → 2.31 (head + stalks + face + sway + eye). Measured at 8x on a 392×240
  card before the fix: snail and seahorse both reached row 0, 42 px above the
  water line.
- **An exact fit centred an asymmetric animal instead of aligning it.**
  `fitScale` sizes an animal so its span equals the box, but the multiplier is
  a float, so the re-multiplied span landed 0.0064 px over. Without an epsilon
  on the too-big test that hair took the "too big, centre it" branch, and
  centring an envelope that reaches 2.11 up but only 0.45 down put 163 px of
  snail shell above the water line. `clampBox` now carries a scaled epsilon, so
  a near-exact fit falls through to the per-edge clamps. Measured after: snail
  top at 42 (water line 41.8), bottom at 240, zero pixels outside.
- **The vector view hid pellets by an uncapped size.** The code view already
  capped the cover radius by the wall rule; the vector view did not, so a fish
  swollen past the card hid a patch wider than the fish painted over it. Both
  now call one `scene.fishDrawSize`, so the drawn size and the cover size cannot
  drift apart -- the formula had been copy-pasted three times.
- **Code-view critters ignored feeding.** The vector paths scale a critter by
  `critterScale`; the code view drew every critter at the bare grid size, so a
  snail that had just eaten looked identical to an idle one in that view alone.
  The glyph size now carries the same multiplier, and the sand lift uses the
  scaled character height (it used the base height, so a swollen critter sank
  back onto the sand line as it grew).
- Tests: 168 (was 166). New: `an exact fit aligns the long side instead of
  centring` (verified to fail with the epsilon removed -- it reports the
  measured `top = -22.5`), `fishDrawSize is the one wall cap both views read`.

Audited and found already correct: module dependency graph is acyclic (9 leaf
modules, `scene→geometry`, `sim→rng`, `fish→neon`, `persist→sim`); every one of
the 17 declared features is used; localisation has 63 keys per language, zero
missing, zero unused, zh and en aligned; every settings field default matches
its model fallback; all 35 files pass validate. `safe.alpha` / `radius` /
`sweep` are exercised only by tests -- kept and documented as deliberate
defensive guards, not dead code.

## 1.18.2 — 2026-12-03

Two regressions from the 1.18.1 audit, both the same shape: the reaction was
described in the simulation and the renderer drew something else.

- **A meal's full size now holds before it eases.** The `grow` swell already sat
  behind `GROW_HOLD`, but the excite pulse -- the larger half of the visible
  reaction, +35% vector and +75% ASCII against the swell's +26% -- started
  fading on the frame of the bite and was gone in 0.9 s. The fish jumped and
  snapped back to its base size inside a second, which is what "the delay is
  gone" looked like. `sim.relaxMeal` now gates both halves behind the one hold
  and only then tapers, and the hold spends only the time it has left so a hold
  that expires mid-step does not push the taper a step late. Fish and critters
  share the function, so both hold.
- **The glass caps the drawn size, not just the position.** `scene.clampBox`
  re-centred an animal that had grown wider than the card and left the body at
  full size, so both flanks hung outside the glass while the middle looked
  right. The new `scene.fitScale` returns the multiplier that makes a
  silhouette fit its box, and every draw path applies it before painting: the
  five critters via `clampCritter`'s third return, the vector fish in
  `drawOneFish`, and the code-view glyph block (which re-measures the font
  after shrinking so the clamp works against the real block). The food-cover
  test in the code view uses the same capped size, or a swollen fish hid a
  wider patch than it drew. `grow` in the simulation is untouched -- the fish is
  still fed and still full, it is drawn at the size the tank can hold.
- Tests: 166 (was 163). New: `a meal holds its full size before the reaction
  eases`, `a critter holds its reaction on the same clock as a fish`, `the wall
  caps the drawn size, not just the position`, `a clampCritter result is a
  silhouette that fits the card`. The old `eating makes the fish excited, then
  settles` encoded the snap-back as correct and is replaced.

Measured on a 392x240 card: a fish forced to 12x base size covers 68787 px
spanning x 0..391 and y 0..231 before the fix, and 26605 px spanning x 0..352
and y 8..174 after, with zero pixels outside the card in either the vector or
the code view.

## 1.18.1 — 2026-12-03

Full audit of `main.lua`, `modules/` and `widget.json`. Six defects fixed; the
module layering was already clean and is unchanged.

- **Default speed never actually applied.** The settings field still declared
  `default = "4"` while the model fell back to `"1"`. The host writes the
  field's default into storage on first load, so the model default never ran and
  a fresh install still opened at 4x. The field, the model fallback and the
  preview data now all say `1`.
- **Critters swelled less than fish.** `critterScale` hard-coded `0.30` for the
  excite pulse while `scale.EXCITE_VECTOR` is `0.35` -- the module exists
  precisely so that number cannot drift. It now delegates to
  `scale.fishSize(1, grow, excite, false)`.
- **The code view hid pellets by the wrong size.** Its food-cover test used the
  bare fish length, ignoring growth and the excite pulse, while the vector path
  passed `scale.fishSize(...)`. A swollen fish left pellets poking out of its own
  body in the code view only.
- **The code view placed critters by a second offset.** It called
  `scene.toScreen` and then applied its own `sandTop - ch * 0.9`, bypassing
  `scene.critterAnchor` and the shared `scene.CRITTER_DROP` table -- so the same
  snail sat at a different height here than in lively/neon. All five critter
  paths now go through `critterAnchor`.
- **Offline time ignored every critter.** `sim.advanceOffline` walked
  `tank.fish` only, so after a day away every snail, crab and seahorse came back
  exactly as hungry and as tired as when the desktop closed, while the fish
  beside them had gone hungry. Covered by a new test, and confirmed to fail
  without the fix.
- **Dead code removed:** `tank.night` (initialised, never written, never read --
  night state lives on `model.night`) and `sim.hitGlass` (only the tests called
  it; the real scar is armed inside `move`). The wall test now drives `sim.move`
  instead of the removed helper, so it exercises the production path.

## 1.18.0 — 2026-12-03

The code view is the 1.16.3 character art again, and the glyph glow is two
passes instead of four so it fits the host's execution quota. Default speed is
1x.

- **The code view is reverted to the 1.16.3 original.** The 1.17.x port of
  cyber-aquarium's animal strings looked worse, not better: the fish read as a
  flat coloured bar, the bed lost its `Y` tips and `/\` forks, and the crab
  became an unreadable blob. `modules/ascii.lua` and its tests are back;
  `modules/cyberascii.lua` and `cyberascii_test.lua` are gone. The fish strings
  are `><~~~'o>` and `><(((((*o>`, the bed is `|` stems with `Y` tips and `/`
  `\` side forks, and the critters are the single-glyph and three-row blocks
  this view shipped with.
- **`glowPut` draws two passes, not four.** This is the actual cause of
  `widget execution quota exceeded`. Every glyph in this view was stamped four
  times -- a 0.34 underlay, two 1 px side copies at 0.22, then the core -- so
  the bed, the fish and the critters all cost 4x what they look like. Host
  1.0.19 tightened the per-callback execution quota and four passes crossed it
  on the live desktop: the view died on every frame and the card went blank.
  Two passes (one faint underlay, one crisp core) keeps the glow and fits the
  budget. Measured on the live host: four passes fails within seconds, two
  passes stays clean.
- **Default speed is 1x** (was 4x), in both the model and the preview data.

The 1.17.2 plant-bed thinning is gone with the port: the 1.16.3 bed is back at
every third blade, which is where it started.

## 1.17.2 — 2026-12-03

Fix the code view aborting the host with `widget execution quota exceeded`.

The host had stored the real error against the widget's own save:

```
main.lua:1593: widget execution quota exceeded
  in local 'put' -> in 'renderAscii'
```

Line 1593 was the kelp blade's `put`. 1.17.1 had raised the code view's draw
volume with three changes that were not asked for, and together they crossed the
host's per-callback execution budget on a live tank:

- **The bed is thinned again.** 1.17.1 drew all 27 blades, every one haloed on
  its top 40%. A glyph cell is far coarser than a vector stroke, so that was a
  solid wall of draws. Back to every third blade (every sixth below 260 px), the
  density this view has always used.
- **The cell size is back to `clamp(h / 18, 8, 14)`.** 1.17.1 used `h / 24`,
  which made the cells smaller, the row count larger and every blade taller in
  glyphs. The smaller cell multiplied the density change.
- **The halo is on the tip cell only.** Three draws per glyph for the whole upper
  40% of every blade bought a glow the tip already carries.

The blade height is back to the pixel formula (`h * plant.h / ch`), and the sway
is continuous again: `cyber.plantCell` rounds its offset to whole cells, so a
leaning blade drew as a one-cell staircase. The column is fractional and the
bend glyph (`(`, `)`) is read off the same sway, so position and glyph agree.

Measured on the same 4x2 card in the code view, empty tank: 356 draw calls per
frame and 3.03 ms of Lua callback time before, 139 calls and 1.54 ms after
(1.15.0 was 325 calls and 3.26 ms). With the live tank's contents (2 fish, 6
critters, 9 decor) it is 244 calls at 4x2 and 343 at 5x4, against 589 at 5x4
when it aborted. The fish, crab and critter art ported from cyber-aquarium is
untouched; only the plant bed's density, height and sway change.

## 1.17.1 — 2026-12-03

Put the code view back inside the tank's own design: one coordinate system, our
environment, and only the animal patterns from the reference.

- **One anchor for all three views again.** 1.17.0 gave the code view its own
  `columnOf(f.x)` mapping while the vector views used `scene.toScreen`, so the
  same fish sat in two different places depending on which view was up. Every
  animal, pellet and bubble now goes through `scene.toScreen` (or
  `scene.toSurface` for bubbles) first and lands on a cell second; the grid is
  how this view draws, not where the tank is.
- **The environment is ours again.** 1.17.0 also thinned the kelp bed to every
  other blade and added the reference's side shoots -- neither was asked for.
  All 27 blades are drawn again, at the same anchors the vector views use, with
  no side branches. Only the sway formula stays ported.
- **The font is sized from the height again.** 1.17.0 derived it from the width
  to force ~55 columns, which made narrow cards and wide cards disagree; it is
  back to `clamp(h / 24, 9, 14)` like the vector views derive their fish.
- The background, the sand row and the HUD stay untouched: one theme, one
  opacity, no imported sky.
- Dead code removed: `cyber.column`, `cyber.surfaceGlyph`, `cyber.dustCell`,
  `cyber.hudText`, `cyber.CELL_RATIO` and five unused palette entries had no
  callers left after the anchor change.

## 1.17.0 — 2026-12-03

- **The code view's animals are ported from cyber-aquarium.** The fish bodies
  (`><>`, `><(((·>`, `><°>`, `><@((>`), their three colour styles (clown bands,
  duo, rainbow), the crab's `_/(_^_)\_` with its raised claws and folded legs,
  and the plant bed's bending stems now come from PanXingcheng01/cyber-aquarium
  (MIT). The old single-character fish and the two hard-coded critter blocks are
  gone with modules/ascii.lua.
- **The background and the HUD are not touched.** The code view keeps the
  tank's own single background layer -- one theme plus one opacity in all three
  views -- and the reference's water tint, geometric sand, frame and `SAT AVG`
  row are deliberately not imported.

## 1.16.3 — 2026-12-03

- **The shop's value column is a count, always.** It used to print the item's
  price whenever the count was zero, so a row sold back to nothing read "40" or
  "180" in the same glyphs a count of forty would use — after a reset every row
  looked stocked. The column now prints the count (`0`, `1`, …) and the price
  moved to a dim `· 40` note beside the name, clear of the plus square.

## 1.16.2 — 2026-12-03

The lively view's animals are hand-drawn again, and a fed animal can no longer
be drawn through the glass.

- **The five critters are back to hand-written primitives.** 1.12.0 replaced
  them with a pure-geometry module (`animals.lua`), which smoothed the seahorse
  spine into quadratics and rounded every animal into a vector mascot. The
  module is gone; the snail's capsule foot and drifting three-arc shell, the
  seahorse's polyline spine with its tube snout and fluttering dorsal fan, the
  octopus's six tapered arms, the urchin's twelve equal spines over a filled
  dome, and the crab's shell-plus-claws are drawn from `draw.line` /
  `draw.circle` / `draw.arc` / `draw.path` again. Each still carries its own
  neon branch, so the two vector views share one draw body.
- **A grown animal stays inside the tank.** `drawOneFish` had always clamped a
  fish by its measured extents; the five critters had nothing, so at
  `grow = 2.0` an urchin's spines reached y ≈ 245 on a 240 px card and a crab's
  claw reached x ≈ 397 on a 392 px card. Each animal now carries a drawing
  envelope (`scene.CRITTER_EXTENT`) and every draw path runs through one
  `scene.clampCritter`, which pushes the whole silhouette back inside the water
  line, the card sides, and either the sand line (the two swimmers) or the card
  edge (the three walkers, whose feet deliberately hang below the sand).
- **One anchor for all three views.** The sand offsets used to be four separate
  numbers — `+h*0.052` for the snail, `-h*0.014` for the urchin, `-h*0.012` for
  the crab, and `sandTop - ch*0.9` in the code view — so the same snail sat at a
  different height in each view. They now live in one table
  (`scene.CRITTER_DROP`) and one `scene.critterAnchor`; the code view keeps its
  own one-character lift because a glyph has no feet, which is the same kind of
  shape offset the vector views apply, not a second position rule.
- The code view's critter glyph blocks are clamped inside the card too, the
  same draw-only rule as the vector path — nothing is written back to the
  simulation, so the flicker the fish clamp already fixed cannot come back
  through a critter.

## 1.16.1 — 2026-12-03

An audit pass over every file: fifteen behaviour fixes, the dead code they were
hiding behind, and the tests that were passing for no reason.

- **The code view's night is darker than its day again.** The 1.16.0
  brightening lifted the night sand and plant tones past their daytime values,
  so 07:00 made the floor get darker. Night values are now below day's:
  sand `0x4A3B0C` vs `0x57450F`, plants `0x0F5C2B` / `0x1B7A42` / `0x6FAF84`
  vs `0x15803D` / `0x22C55E` / `0xD9FBE5`.
- **The octopus's arm wave no longer mixes coordinate spaces.** The flutter was
  `wave * (c.y - y) / size`, where `c.y` is a module-space offset and `y` is a
  world pixel — the difference is the octopus's screen depth, so the arms
  wobbled by ~15 px instead of ~1 px and the amount changed with where it sat.
  It now measures from the arm's own root, which `animals.octopus()` already
  returned and nobody used.
- **Reset no longer turns off creative mode.** `sim.newTank` starts a plain
  tank; the reset path replaced the tank without re-applying the setting, so an
  infinite balance silently became finite.
- **`reduced` can be cleared.** The reduced-motion flag was set once and never
  cleared, so turning the system preference back off left the tank frozen until
  the widget restarted. Every entry point that restarts the driver now tries
  again and only re-sets the flag if the host still refuses.
- **The code view draws every decor copy.** It gated on the `unlocks` boolean
  and drew one glyph, so three rocks read as three rocks in lively and one `#`
  here. It now loops `counts` at the same anchors.
- **The bought sea grass honours its count in all three views.** It was two
  fixed fronds however many were bought, and in the neon view the keep pattern
  culled both because their indices fall outside it. The count is now a loop
  and a paid blade is exempt from the thinning.
- **The seahorse's dorsal fin flutters.** The value was computed and never
  applied.
- **`inspect_reef` is reachable for floor animals.** The target sat at y ≈ 0.78
  while the sand band starts at 0.80, so a snail picked the reef and slid along
  the band edge forever. The target is clamped into the animal's own band.
- **Offline growth pays every stage it crosses.** A fry that came back as an
  elder collected only the last stage's 25 instead of 5 + 10 + 25, and a save
  whose `stage` was ahead of its `age` was silently downgraded.
- **Separation resolves sideways when both bands absorb the push.** The sand
  band is 0.10 tall and the critter spacing is 0.14, so two sand critters at the
  same x could never separate. The push rate also rose to 12/s so a pair
  actively chasing one pellet settles at the spacing instead of a few
  thousandths short.
- **The stale-list guard compares the whole list.** A same-length replacement in
  the middle (`fish[2]` swapped for a new object) slipped past the endpoint
  check and the old fish kept ticking. A zero-fish tank also stopped rebuilding
  `animals` every frame.
- **`sim.sell` refunds only a real removal.** It ignored `removeCritter`'s
  return, so a count with no matching critter could mint sand dollars.
- **Critter personality survives a save.** `bold` (hunger rate, dart play) and
  `social` (follow a friend) were not serialised, so a snail was a different
  animal every launch while a fish kept its own. `boredom` and `lazy` were
  removed: both were written and never read by any behaviour.
- **Saved positions clamp to the sim's own ranges.** Fish used `[0.02, 0.98]`
  and critters `[0.10, 0.98]`, so a hostile save could put a fish above the
  water line or a snail mid-water for one frame. Fish also keep their wander
  target now, like critters already did.
- **Dead code removed:** `LEGACY_MODES`, the unused `INK`/`DECOR` fields, the
  `mode.toggle` branch nothing emitted, `CHASE_EAT_RADIUS`, `CRITTER_CLAIM`
  (whose comment described a mechanism that did not exist), `tank.night`,
  `tank.seed`, `f.meals`, `chooseGoal`'s unused priority, a redundant unlock
  write in `buy`, `animals.quad`'s unused start parameters, a duplicate sand
  vertex, a dead `sway` local, and two dead locale keys.
- **Guards closed:** the kelp halo thickness now goes through
  `safe.thickness`; `neon.halo` floors a zero core; `safe.thickness` and
  `safe.radius` reject infinity; the measure cache is bounded.
- **Tests:** 177. Eleven assertions that could not fail were rewritten
  (self-comparisons, algebraic identities, unreachable branches), and the gaps
  that let the bugs above through are covered: the bite re-arming `GROW_HOLD`,
  the wall scar's `grow` gate, decor count parity between the three views,
  `inspect_reef` reachability for a floor animal, and the offline stage ladder.

## 1.16.0 — 2026-12-03

The painted animals are back, the glass stops scarring a resting snail, and the
code view is readable.

- **The lively view draws the vector animals again.** 1.14.0 replaced every
  fish and critter with a flat PNG sprite; 1.15.0 kept them. The sprites are
  gone — `SPRITE`, `drawSprite`, `fishSprite`, `SPRITE_SCALE` and the 20 image
  resources are deleted, `assets/animals/` is removed, and `fish.draw` plus the
  five `animals.lua` builders paint the tank again, in both the lively and the
  neon view. This is the 1.13.0 shape, not a new one: the same geometry, the
  same palettes, the same sway and bob.
- **The fish keeps its body inside the glass again.** 1.15.0 replaced the
  extents-based draw inset with a flat 2%-of-width margin, so a fish could swim
  to the wall and have half its body clipped by the edge. The inset is back —
  `halfW`/`halfH` from the measured `extentLeft/Right/Up/Down` — and it is
  still draw-only, so the 1.15.0 flicker fix holds: nothing is written back
  into `f.x` / `f.y`.
- **The impact scar arms once per impact.** 1.15.0 set `f.bump` inside
  `sim.move` whenever the band clamp bit on a swollen animal. A floor critter
  is pressed against the top of its band on every frame of a walk, so it wore a
  permanent white scar. `move` now tracks `f.atWall` and arms the scar only on
  the transition into the wall; the clamp itself never touches the swell, so
  the 2.5 s hold from 1.15.0 is unchanged.
- **The code view is brighter.** Night used to drop the whole glyph layer to
  0.5 alpha, which on the dark ground left the fish and the weed barely
  legible. `glow` is 0.82 at night and 1.0 by day; the halo copies are 0.34 /
  0.22 instead of 0.28 / 0.18; the night inks for the critters, plants, food,
  bubbles and sand are lifted toward their daytime values instead of being
  dimmed into the background. (The sand and plant tones overshot and landed
  above their daytime values; 1.16.1 corrects that.)
- Tests: 164. New: `a resting animal on the sand is not permanently scarred`,
  `a swollen animal that swims into the wall scars once`.

## 1.15.0 — 2026-12-02

The swell holds, the shop has no ceiling, and the fish stopped flickering.

- **The eating swell holds for 2.5 s before it starts to shrink.**
  `GROW_HOLD` 2.0 → 2.5 (the middle of the 2-3 s window). The hold was already
  correct in `relaxMeal`; what broke it was the renderer: the draw clamp called
  `sim.hitGlass` on any fish drawn near an edge, so a meal eaten near the sand
  or the glass cleared the swell on the very frame it grew.
- **Rendering no longer moves the animal.** `drawOneFish` clamped against the
  drawn sprite box and wrote the result back into `f.x` / `f.y`, then
  re-derived `f.heading` from the clamped screen point and called `hitGlass`.
  A grown fish was pushed toward the middle, lost its swell to `hitGlass`,
  shrank, the push released, and the cycle ran at frame rate -- the flicker.
  The clamp is now a small screen-space inset applied to the draw position
  only; nothing is written back, and `hitGlass` moved into `sim.move`, where a
  real band clamp is the only thing that ends a swell. The ASCII view had the
  same write-back and got the same fix.
- **The shop has no cap.** `itemCap` returns an infinite sentinel and the
  `+` button is always live; the count column prints the bare number instead
  of `n/cap`. Every item — fish, critters, decor — can be bought without limit.
  `MAX_FISH` and `ITEM_CAP` are gone.
- **Decor has a real count.** It used to be a bare boolean in `unlocks`, so
  three rocks still reported one and the shop's count never moved past 1.
  `counts[id]` is now the source of truth for decor too: N rocks draw N rocks,
  spread along the sand on a fixed pitch, and decor can be sold back one at a
  time like anything else.
- **Many of one critter spawn spread out.** The spawn point was a modulo onto
  a 0.45-wide window, so the fourth snail landed on the first. A golden-ratio
  step gives a low-discrepancy spread for any count.
- `persist` keeps decor counts as numbers (an old save with only booleans still
  restores one each), and the loader's corruption guard is a fixed 999 rather
  than the cap it used to lean on.
- Tests: 162. New: `decor stacks to a real count, not a flag`,
  `many of one critter spawn spread out, not stacked`, `decor counts survive a
  save`, `a meal at the floor keeps its full swell for the whole hold`; `shop rejects only a poor purchase` and `a critter can be bought
  without limit` replace the old cap assertions.

## 1.14.0 — 2026-12-02

Every animal is a fish with a different sprite and a different band, and the
animals are pictures now.

- **One movement code for everything.** The five critters used to have their own
  tick: a straight-line walk, a sign-flip heading, no goals, no turning, no
  rest, no night. They now run the fish's own `move` / `eat` / `chooseGoal` /
  `retarget` through the same `sim.step` loop over one list, `tank.animals`,
  with the same constants — `CHASE_SPEED`, `chasePace`, `EAT_RADIUS`,
  `BITE_INTERVAL`, the goal hold, the night slowdown. A critter is built by
  `sim.newFish` and then given three tables: its `band` (where it may go), its
  `speed` (fish speed × 0.55) and its `spacing`. Nothing in the tick reads
  `kind` to decide behaviour.
- **The band is the whole difference.** `foodNearFor` filters pellets to the
  animal's own band, so a snail does not see a flake still sinking and a fish
  sees everything; `retarget` draws every ambient point inside the band; the
  clamp at the end of `move` is the band. `BAND_SAND` is 0.80–0.90 with
  `rest = 0.90`, which `scene.toScreen` maps exactly onto the sand line —
  before, a resting snail floated 4% of the water column above the sand.
- **One derived list, kept honest.** `syncUnlocks` rebuilds `tank.animals`
  (fish then critters) from the two source arrays on every add and remove, and
  `sim.step` rebuilds it when the length or either end slot disagrees. It used
  to be patched in three places, and `sim.sell("fish")` did not patch it at
  all — the sold fish kept swimming and could eat on the next step.
- **Separation is one pass per step.** Every pair is visited once and pushed
  apart symmetrically, instead of each animal walking the whole list. When a
  side's half of the push is clamped away by its band (a snail on the sand
  under a fish), the other side takes the whole push, so the pair does not sit
  inside the radius and re-push every step.
- **A critter's graze replaces the bite wait.** Both were set and the graze
  gate runs first, so the two waits ran serially: 1.75 s between bites instead
  of the 1.2 s `CRITTER_GRAZE` names.
- **The animals are flat vector pictures.** Ten sprites (five fish, snail,
  crab, urchin, seahorse, octopus) authored as SVG paths and shipped as 256px
  transparent PNGs under `assets/animals`, declared as `image` resources and
  drawn with `draw.imageFit` through one `drawSprite`. Facing is a pre-mirrored
  `_l` copy, since the host has no flip flag. The neon view keeps its line art
  (outline plus halo is that view's language) and every sprite draw falls back
  to the vector path if the resource fails, so an animal is never missing.
- **The sprite's box drives the clamp.** The lively view clamps against
  `SPRITE_SCALE × size / 2` on both axes, not the vector fish's extents: the
  picture was overhanging the sand and the water line by twice the margin.
- **Creative mode means the sand dollars are infinite.** `sandLabel` prints `∞`
  for the balance in the shop header and the context menu; the price column
  prints the real price (it is what the thing costs with creative off) and
  `affordable` is simply always true. The write-only `model.creative` copy is
  gone.
- **A toast raised while paused now expires.** `toastUntil` was on sim time,
  which stops when paused; it is on `time.now()` now.
- **Code view maps critters like the vector views.** It used `state.y * h`
  while the vector views went through `scene.toScreen`, so a seahorse was in
  two different places depending on the view. Both use `toScreen` now.
- Fixes from the audit: `persist` clamps `sdClock` strictly below one period
  (a save at exactly 60 paid a coin on the first step after load);
  `nearestFish` is computed only on the one branch that can reach it.
- Tests: 158. New: `a sold fish stops ticking at once`, `a same-length swap of
  the fish list is noticed`, `a critter's graze replaces the bite wait, it does
  not stack`, `a fish on a snail does not leave them overlapping`, `a save at
  exactly one coin period does not pay on load`.

## 1.13.0 — 2026-12-02

The shop can add and remove animals, the panel loses its dead band, and the two
water animals stop living in each other's shadow.

- **Every animal has a count, and the shop can change it.** `tank.counts` is the
  source of truth for how many of each item the tank holds; `unlocks[id]` is now
  derived (`count > 0`) and is rebuilt in one place, `sim.syncUnlocks`. Each row
  has a `+` square (buy one) and a `−` square (sell one) with separate action
  ids, so a click near the minus can never add by accident. `ITEM_CAP.critter`
  is 3, fish stay capped by `MAX_FISH`, decor stays one. The right-hand column
  shows `n/cap` once you own any, the price before that, and ∞ in creative mode.
- **Selling pays half and has two refusals.** `sim.sell` refunds
  `floor(price × SELL_RATIO)`. Decor cannot be sold (scenery has no half state)
  and the last fish cannot be sold (the save loader rejects an empty tank).
  Both report a reason and both get a toast.
- **The count survives a restart.** `persist` saves and loads `counts`, and
  rebuilds the live critter list from it rather than patching a fixed pool. A
  save written before counts existed falls back to "one unlocked critter = one
  animal", which is what it meant.
- **One purchase is one animal.** `tank.critters` was a fixed five-slot pool
  with one dormant slot per kind, so buying a snail pushed a second live snail
  next to the dormant one and the renderer drew both. The list now starts empty
  and only ever holds animals the tank owns.
- **The panel's blank band is gone.** The header advance was a guess
  (`headerSize × 1.8`); `draw.text` lays out on the font's line box, which is
  taller than the point size, so the rule and the first row were pushed down.
  The header is measured now, and the gap equals the padding.
- **The seahorse and the octopus no longer cluster.** Three separate causes:
  both spawned at x=0.15 because the spread was derived from a per-kind count
  that is zero for the first of every species (now a per-kind
  `CRITTER_SPAWN_OFFSET`); both rested at 0.40 and 0.45, five hundredths apart
  in a 0.74-tall band (now 0.34 and 0.58); and both targeted the same pellet
  forever, because each picked the nearest one independently (now a critter
  skips a pellet another critter has a better claim on, `CRITTER_CLAIM = 0.10`).
  Measured before: min gap 0.126 against a 0.14 spacing, shared target 360/360
  frames. After: min gap 0.27, shared target 38/360.
- **The fish have no fins at all.** The dorsal crest and the pectoral fin were
  removed from the drawing in 1.12.x; their geometry stayed behind, computed
  every frame and never stroked, and it widened the clamp box. The `FINS`
  templates, `FIN_HEIGHT`, `PECT`, `f._crest`, `f._pect` and `f.crest` are gone.
  The caudal fin is the tail, not a fin on the body, and it stays.
- **Creative mode is only free prices.** It used to also unlock the whole roster
  on switch-on, which put every animal in the tank before it was bought and left
  the shop's buttons with nothing to change. Removed.
- **The dead `pulse` locals are gone.** Five critter draw paths each computed
  `state.excite` and then called `critterScale(state)`, which reads it again.
- Tests: 153. New: `a critter can be bought three times, then the cap holds`,
  `selling refunds half and removes one animal`, `decor cannot be sold and the
  last fish stays`, `two water critters do not shadow each other`,
  `creative mode is only free prices, it does not pre-fill the tank`,
  `critter counts survive a save, three of a kind included`,
  `a save with unlocks but no counts restores one of each`.

## 1.12.2 — 2026-12-02

Neon stops glowing, the swell eases, and every critter eats.

- **The neon halo was a hotspot, not a bloom.** Four layers of 0.045 alpha sum
  to 0.45, and on a pointed shape — the nose, the mouth, the fork tips — every
  layer piles into the same few pixels. Two layers of 0.055 sum to 0.165, and
  the widest is now core × 1.84 instead of core × 3.2, so the outline reads as
  a line with a glow rather than as a lit blob. `CORE_RATIO` 0.055 → 0.050.
- **Critters could not eat.** The resting line was used as a hard movement
  clamp, so the seahorse sat at 0.40 and the octopus at 0.45 while every pellet
  settled at 0.84 — measured, a feed click on a seahorse-only tank left all four
  pellets untouched. Replaced by two bands: `CRITTER_BAND.floor` (0.72–0.87,
  snail/crab/urchin) and `CRITTER_BAND.water` (0.10–0.84, seahorse/octopus).
  `CRITTER_FLOOR` is now only the line an animal drifts back to when idle.
- **Critters no longer stick to the wall.** The heading was only ever set while
  chasing, so an animal with nothing to eat walked into the margin and jittered
  there for the rest of the session. The clamp now flips the heading.
- **Critters no longer stay where they climbed.** The no-food branch only moved
  x, so an animal that rose for a pellet stayed up there forever. It now drifts
  back to its own resting line.
- **The swell eases instead of snapping.** `GROW_DECAY = 6.0` real seconds
  (was a literal 2.5), so half the size after ~4 s and a visible taper over ten.
- **A bite is bigger.** `MEAL_GROWTH` 0.18 → 0.26 per pellet; the excitement
  pulse goes 0.20 → 0.35 (vector) and 0.55 → 0.75 (code view).
- **The caudal fin is a shallow V, not scissors.** The lobes swept back less
  than they flared, so stroked as two hairlines they read as a pair of blades.
- Tests: 147. New: `a floor critter ignores a pellet above its band`.

## 1.12.1 — 2026-12-02

The fish were vertical. They are horizontal again.

- **The form height was applied twice.** `fish.update` passes every anchor to
  `world()` already multiplied by the form's height, and `world()` multiplied by
  it again. The factor was therefore squared: the slender form (0.78) came out
  39% flatter than designed and the disc form (1.28) 64% taller. Measured
  whole-fish height per body length, before: 0.42–1.55. After: 0.43–0.62.
- **The dorsal fin had grown into a sail.** The stage ladder was 0.22 / 0.45 /
  0.85 on top of a further 1.6x, so an elder's crest stood 54% of its body
  length above its back — taller than the body was deep. The fish read as a
  vertical sail with a fish attached. The ladder is now 0.05 / 0.13 / 0.19 of
  body length (a real dorsal fin measures 10–20%), normalised per template so a
  stage means the same thing for all three, with a per-template height
  multiplier (`FIN_HEIGHT`) keeping a low ridge a ridge and a sail a sail.
- **The crest is planted on the body's own back line**, read from the ring that
  was just built rather than from the unscaled `form.backY`. The old value left
  the fin floating above the back on every form shorter than 1.0.
- **The disc form is no longer taller than it is long.** `height` 1.28 → 0.86.
- **The glass-impact guard only fires on real growth.** Both renderers called
  `sim.hitGlass` on any clamp, and a fish resting on the sand is clamped every
  frame by definition. That re-armed the impact scar 60×/s (the white sparks
  never faded) and zeroed the swell of a fish that had not grown at all (a fish
  fed at the floor could never swell). Now `grow > 0.02` gates the call.
- **The neon tick at the nose is gone.** The body ring ended with a `close`
  command, and the host stroked that closing edge. The start point was computed
  with a hard-coded bend weight of 0.7 while the last segment used its own
  weight, so the two ends of the ring did not meet and the `close` edge drew the
  gap as a vertical bar off the fish's nose. The start now uses the same weight,
  and the ring closes with an explicit zero-length `line` instead of `close`.
- **The pectoral fin is a fan, not a tick.** Three points made a 0.12-deep
  triangle, which stroked in neon collapsed into a vertical hairline floating
  off the chin. Four points give it a leading and a trailing edge.
- **The renderer clamps against the measured fish, not a constant.**
  `fish.update` now reports its own half-extents (`extentLeft/Right/Up/Down`,
  as fractions of body length) and `drawOneFish` clamps with those. The old
  0.58 / 0.34 pair was wrong for all three forms in both directions.
- Tests: 146. New: `every form stays wider than it is tall` (the silhouette
  contract, which would have caught the sail), and `the measured extents bound
  the drawn fish`.

## 1.12.0 — 2026-12-02

The badge is gone, creative mode is a real setting, the swell holds, and every
critter is redrawn from vector geometry.

- **The stats badge is removed entirely.** `showStats`, `drawStats`, both call
  sites, the settings field, the `misc`-group locale strings and the
  `previewData.storage` default are all gone. Sand dollars and the fish count
  live in the right-click menu header and the shop panel header, which is where
  they already were; the optional top-left overlay was the only thing drawing a
  second copy of them. The `misc` settings group stays — creative mode now
  lives there.
- **Creative mode replaces the debug flag.** `sim.DEBUG_INFINITE_SD` is deleted;
  the state is `tank.creative`, driven by a real settings toggle and persisted
  with the save (`save.creative`, read as `== true` so older saves load as
  non-creative without a version bump). On: purchases cost nothing, prices
  render as `∞`, and setup unlocks every non-fish item. Off: the normal economy
  resumes and everything already bought stays bought. Measured: creative tank
  at 0 SD buys a castle for 0; the same tank with creative off and 0 SD returns
  `"poor"`.
- **The feeding swell holds for 2 s before recovering.** Growth used to decay
  from the instant of the bite, so a short burst started shrinking while the
  fish was still at the food. `sim.GROW_HOLD = 2.0` real seconds now sit between
  the last bite and the first decay, and every bite re-arms the hold — a fish
  that keeps eating keeps its size. Measured: `grow` is exactly 1.0 after 2 s of
  real time, and `exp(-1/2.5)` one second later.
- **The glass ends the swell.** `sim.hitGlass(f)` clears `grow` and `growHold`
  together and arms the bump. Both renderers call it where they previously set
  `f.bump = 0.4`, i.e. the moment the drawn body no longer fits and the fish is
  pushed back. A continuous feast therefore grows the fish until it touches a
  wall, and the wall is where the growth stops — that is the only exit from an
  unlimited run, so no arbitrary numeric cap is needed.
- **Every critter is redrawn from a new pure-geometry module.** `modules/animals.lua`
  builds the snail, crab, urchin, seahorse and octopus as quadratic command
  tables in a local unit frame; `main.lua` only transforms and paints them. The
  construction follows flat-vector illustration practice:
  - Snail — a 2.5-whorl tightening spiral (radius ×0.52 per whorl, centres
    drifting toward the coil), a wavy-soled foot reaching a third of its length
    past the shell, two eye stalks plus a shorter feeler pair.
  - Crab — a wide dome (2:1 width to height), three legs per side each with a
    real elbow kink, asymmetric claws at different heights with a pincer notch,
    eyes on short stalks.
  - Urchin — a small dome (about 45 % of the silhouette) with 14 spines
    alternating long and short (1.55× vs 0.80×), plus a face on the lower half.
  - Seahorse — an S spine through five anchors, a tube snout as long as the
    head, three coronet bumps, and a 1.5-turn tail spiral whose outer circle
    starts where the spine ends.
  - Octopus — a gumdrop mantle widest below the middle, four arms fanned wide
    so each is its own silhouette, alternating curl chirality, tapering strokes.
- **A transform bug the redraw exposed.** The world-transform helpers mutated
  the geometry tables in place, so the neon path — which strokes the same spine
  three times for its two halo passes plus the core — applied the offset three
  times and drew the last pass three body-widths off. All four helpers now
  return a fresh list.
- **Path commands carry only `op/x/y/x1/y1`.** The host rejects any other field
  on a `draw.path` command (`unsupported field 'ax'`); the module keeps its
  annotations out of what it hands the renderer.
- Tests: 144 (was 133). New: creative-mode economics, the growth hold and its
  expiry, `hitGlass`, the creative flag round-tripping through a save, and a
  whole `animals_test.lua` pinning the spiral tightening, the foot overhang, the
  leg elbow, claw asymmetry, spine alternation, the S-spine bow, arm taper and
  curl alternation, and the unit envelopes.

## 1.11.1 — 2026-12-02

The shop is a side panel now, and the old in-card page is gone.

- **`widget.openDialog` → `widget.openPanel`.** A dialog is centred, paints a
  scrim and isolates desktop input; that is a modal, not a side panel, and it
  was the wrong surface for a shop. A panel is the clipboard widget's surface:
  its own window beside the card, normal row heights, no scrim. Requested at
  380 × 420, laid out against the panel's own `layout.contentWidth/contentHeight`
  — the request is a hint the host clamps, so the callback reads what it got.
  Measured on the live host: `popupWidgetId` stays empty (a panel is not in the
  popup queue), the panel sits to the right of the card with no dimming, and the
  ten rows come out ~30 px each.
- **The in-card shop page is deleted.** `renderShop` drew a 0.55 scrim over the
  tank with a centred 340 × 250 panel and its own `×`, which squeezed ten rows
  into ~19 px each and was a second, clipped copy of the same list. One surface
  now: the panel. Three locale keys went with it (`shop_title_stats`,
  `shop_close`, `close_glyph`) — nothing else referenced them.
- **No duplicate title.** The host's panel chrome already shows 商店 and the
  close button, so the body header carries only `沙币 N · M 条鱼`. The panel
  callback deliberately does not draw a close button; the author rule is not to
  duplicate a host action.
- **`widget.panel` replaces `widget.dialog`** in `requiredFeatures`. No
  `view.surface.panel` — the callback draws immediately and returns nothing, so
  the declarative-tree feature is not needed.
- **The card stays live while the shop is open.** `tank.water` was already
  unconditional after the 1.11.0 fix; the reason changed from "the host may
  close the dialog behind our back" to "a panel does not own the card". Note
  what the host actually does: a click outside the panel dismisses it *without*
  passing the click through, so feeding does not happen on that first click.
  Measured — the tank's pale-pixel count was identical before and after.
- **A full tank now says so.** `sim.buy` returns `"full"` past `MAX_FISH` and
  the handler only special-cased `"poor"`, so clicking 新鱼 in a full tank did
  nothing at all. New `toast_full` (鱼缸满了 / Tank is full).
- **Reset closes the panel.** The shop shows live tank state; a reset left it
  open against a tank that no longer existed.
- Tests: 130, unchanged. No test covers the surface layer — `snowwidget test`
  only loads `modules/*` — so this release was verified on the live host.
- Still `sim.DEBUG_INFINITE_SD = true` for this build.

## 1.11.0 — 2026-12-02

The body redrawn as curves, two new animals, and the shop moved to a host dialog.

- **The fish body is a closed curve now, not an octagon.** It was eight straight
  `line` commands — at the default ~62 px length each edge spans ~20 px, so the
  corner was visible on every fish. `draw.path` has always supported curves; the
  renderer now emits `move` + twelve `quadratic` + `close`. The anchors go
  through a Catmull-Rom spline, are converted to cubics, then split at t=0.5 into
  two quadratics each — the exact conversion, so the drawn curve is the spline,
  not an approximation of it.
  `cubic` is documented in the type library but the host rejects `x2`/`y2` at
  runtime with `unsupported field 'y2'`, so only `quadratic` is emitted.
- **Three genuinely different silhouettes.** The old "forms" were one octagon
  scaled vertically 0.78 / 1.00 / 1.28, which is one shape at three heights.
  Each form now carries its own six anchors and its own back line. Measured
  bounding-box aspect: **1.78 / 3.44 / 0.75** — spindle, dart, disc.
- **Tails and crests are chosen independently.** `f.fin` used to index both
  `TAILS` and `FINS`, so there were three pairs, not nine. `f.crest` is new and
  random per fish; the save carries it and derives it from `fin` for old saves.
  Each of the three tails (forked / veil / sail) and three crests is a different
  shape, planted on the form's own back line so crest height differs per form —
  measured tops **96.40 / 88.62 / 98.99**.
- **Eyes are three layers.** Rim, pupil pushed toward the nose, and a highlight
  offset up and back. Two circles read as a dot on a fish; three read as an eye.
- **Seahorse and octopus.** Both are shop critters (160 / 180 SD) and appear in
  all three views: vector body, neon line art, and multi-row glyph block. They
  reuse the existing critter tick — find food, move, eat, react — with only a
  speed constant and a per-kind floor added; the shared behaviour is untouched.
  Water-column critters (`seahorse`, `octopus`) are allowed up to y=0.35 while
  the floor critters stay at 0.87, so they hover instead of walking the sand.
- **Neon covers every animal.** Crab, urchin, coral, rock and castle were still
  painted in colour under the neon view while `neon.CRAB/URCHIN/CORAL/ROCK/CASTLE`
  sat defined and unreferenced. All five are line art now, using the existing
  thin-core-plus-halo treatment.
- **The shop is a host dialog.** Ten rows squeezed into the card's height left
  each row a few pixels tall. `widget.openDialog` gives it a centred surface
  with its own input routing; the in-card panel stays as the fallback for hosts
  without `widget.dialog`, and `model.shopDialog` records which surface owns the
  rows so the two never paint the same list.
- **The card keeps its context menu while the shop is open.** `tank.water` was
  registered only when the shop was closed. When the host closed the dialog on
  its own — Escape, outside click — the model still said open, the region was
  skipped, and the right-click menu was gone with no way back. The region is
  unconditional now; the host already blocks desktop input behind a dialog, so
  the gate bought nothing.
- **`sim.DEBUG_INFINITE_SD = true`** for this build: purchases are free, prices
  render as `∞`, and `setup` unlocks every non-fish item so the roster is
  visible at once. One flag, one edit to turn off before publishing.
- Tests: 130. New: closed-curve body (no straight edge), three distinct
  silhouettes by aspect, crest/tail independence, ten shop items with unique
  ids, water-column vs floor critters, plus the sand-dollar clock tests carried
  from 1.10.0.

## 1.10.0 — 2026-12-02

Income on a clock, code animals at full size, and the spine line removed.

- **Sand dollars are earned per minute, not per meal.** The old rule paid 1 SD
  per meal behind a `MEAL_GAP = 300` gate: paced by time, but *earned* by
  eating, so an unfed tank earned nothing and the rate depended on how often
  the player clicked. It is now `SD_PERIOD = 60` sim seconds, one coin per
  period, unconditionally, with the remainder carried over so a clamped or
  coarse step cannot round income away. Offline time earns at the same rate —
  closing the widget is not a way to lose coins. `lastMeal` is gone from the
  save; `sdClock` replaces it, clamped below one period on load so a hostile
  save cannot cash in a burst.
  Measured: `t=60 sd=101`, `t=120 sd=102`, `t=180 sd=103`, with no fish and no
  feeding.
- **Code-view animals are 35% larger.** A 9-character string at the
  geometrically-correct length is mostly empty cell with thin strokes, so next
  to a filled vector body of the same span it read as a minnow. New
  `geometry.CODE_FISH_BOOST = 1.35` scales the code view's font only; the vector
  length, the shared water/sand lines and every sim coordinate are untouched.
  The font ceiling rose 40 → 56 to give the boost room on large cards.
- **No spine line in the neon fish.** It ran shoulder to tail root down the
  middle of the body and read as a bone stitched through the fish rather than as
  anatomy: on a line drawing the body is already an outline, so an interior axis
  has nothing to describe. The gill arc stays — a short stroke behind the head
  reads as a feature, not a bisection.
- **Three layers, stated explicitly.** Background (theme colour + opacity),
  environment (sand, plants, decor, bubbles), animals (fish, food, critters).
  Switching views changes only how the environment and animal layers are
  rendered; the simulation, coordinates and behaviour are one shared state. This
  was already true after 1.9.0 — this release writes it down in the README so
  the contract is readable before the code is.
- Tests: 125. Replaced the meal-reward test with four income-clock tests
  (per-minute rate, carried remainder, clamped step, offline rate) and split the
  geometry contract into "string equals boosted span" plus "code fish is
  visibly larger, vector length unchanged".

## 1.9.0 — 2026-12-02

Feeding is a cadence, and the background is one layer.

Two complaints, one shared cause: too many things acting at once.

- **A feed burst vanished in 0.19 s.** `eat()` swept *every* pellet inside the
  radius in a single frame, so a 4-pellet burst went 4 → 3 → 1 → 0 across three
  frames — the food disappeared without the fish appearing to eat it, which is
  exactly what "fish still can't eat continuously" looks like. Eating is now one
  pellet per bite with `BITE_INTERVAL = 0.55` sim seconds between bites, and each
  bite re-arms the swell. Measured: the same 4-pellet burst now takes ~2.2 s and
  the fish visibly chews through it.
- **A fish parked after its last bite.** `chooseGoal` could return the fish's
  current goal, which was `seek_food`; with no pellets left `targetFor` fell back
  to a fixed point and the 2.5 s goal hold kept the fish sitting on it. A
  `seek_food` goal with no food now becomes `explore`, and `seek_food` is
  excluded from the hold on both sides.
- **The nearest-pellet scan was O(n) three times per fish per step.** Once a bite
  cadence let pellets accumulate, a full tank (24) blew the widget instruction
  quota on a long run. `chooseGoal` only needs *whether* food exists (now O(1));
  `targetFor` and `eat` share one cached scan, throttled by `FOOD_SCAN_GAP` and
  invalidated by `tank.foodRev` the instant the list changes. Critters get the
  same throttle.
- **One background layer.** `BACKGROUNDS` is now a single colour per theme (or
  `transparent`), `palette()` is gone, and `waterAlpha` is the opacity of that
  one layer in all three views. Deleted with it: night shading (which darkened
  the same theme differently depending on the hour), the neon lit-grey ground
  and glass band (which replaced the chosen theme with a grey slab), the glow
  discs, light shafts, vignette, caustics and surface sheen (all extra layers
  over the background), `codeScrim`, `codePalette()` and the whole `code`
  settings group.
- **Verified rather than eyeballed.** Lively and neon now sample *identical*
  background pixels: (12,55,64) / (11,49,57) / (9,42,49) at 15/45/75% height.
  Code differs by one unit per channel — the scanline pass, which is the only
  thing it adds. `waterAlpha=0` and `background=host` produce byte-identical
  pixels, so 0 really is transparent and there is no hidden second layer.
  `waterAlpha=40` on lagoon reads (38,70,89) against (12,55,64) at full.
- **Settings page.** Four groups became three: View, Background, Other. The
  Background group holds theme, custom colour and opacity and now applies to the
  code view too, so nothing on the page is view-specific except the view switch
  itself.
- Tests: 121. Added "a burst is eaten one bite at a time, not all at once";
  removed the ground-band tiling test with the ground it described.

## 1.8.0 — 2026-12-02

One background, one plant bed, one set of animals. The views differ only in how
they draw.

The complaint was a pale strip across the top of both vector views, and behind
it a real architectural problem: the code view had its own background table, its
own plant list and its own colour constants, so any scene change had to be made
twice and the views drifted apart.

- **The pale strip was a hard-edged rect.** `draw.rect(0, 0, w, h * 0.06, ...)`
  at a flat alpha put a straight horizontal edge across the water at 14 px on a
  240 px card. Measured: rows 0-13 sat at (20,64,74) and row 14 dropped to
  (13,58,65) — a visible seam. It is now six strips with a falling alpha, so the
  sheen fades out. Verified: the same sample now reads (19,65,73) → (13,57,65)
  with no step.
- **The code view's ground is the same background.** `CODE_THEMES` (its own
  black / blue / purple plus an "auto" mode that picked by hour) is deleted.
  `codePalette()` now takes `palette(model)` — the one function the vector views
  use — and darkens it. Picking "lagoon" now gives lagoon in all three views:
  measured (42,117,128) in lively and (23,64,72) in code, the same hue at a
  lower luminance. The `codeTheme` setting is gone with it.
- **The code view's ground is the same gradient.** It drew ten flat bands, which
  put nine hard seams across the background — the code view's own version of the
  pale strip. It now draws the same two-stop vertical gradient the vector views
  use, with the scanlines kept on top because those are what make it read as a
  terminal.
- **The code view's seaweed is the same bed.** It had a seven-clump table of its
  own; the two beds never matched. It now walks `model.plants` — the 27-blade
  bed the vector views draw — stepping every third plant (every sixth on a
  narrow card) because a glyph column is far coarser than a stroke. Move or add
  a blade and all three views follow.
- **What is still per-view, on purpose:** how a thing is drawn. A fish is a
  vector body in one view and a `><(((o>` string in another; a snail is a spiral
  of arcs or an `@`. Everything about *where it is and what it is doing* —
  position, heading, growth, hunger, the feeding swell, the critter list, the
  plant bed, the background — is one shared state read by all three.
- Tests: 121. The geometry and scene contracts already covered the shared
  coordinate system; this version removes the last three places the code view
  kept its own copy of the scene.

## 1.7.0 — 2026-12-02

Three views, one switch, and the feeding reaction is just size.

- **One `mode` setting instead of two.** `mode=graphics|ascii` plus a separate
  `appearance=classic|neon` produced four combinations, one of which was
  meaningless, and nothing on the settings page said which option belonged to
  which view. It is now one select: **Lively / Neon / Code**. The art direction
  is derived from the mode (`isNeon(mode)`), so the two can never disagree, and
  `appearance` is gone from the model and from storage.
  - Old saves migrate: `graphics` + `appearance=neon` becomes `neon`,
    `graphics` alone becomes `lively`, `ascii` becomes `code`.
- **The settings page is grouped by owner.** Eleven fields in one column was
  the actual complaint — "code theme" sat next to "water opacity" with nothing
  saying one only affects the code view and the other only the vector views.
  Four groups now, each labelled with the view it applies to:
  *View and time* (mode, speed), *Background (Lively / Neon)* (background,
  custom colour, water opacity), *Code view* (theme, scrim), *Other* (stats
  badge). `background` is hidden in the code view, where it does nothing.
- **The context menu names all three views** with a check on the current one,
  instead of a single "switch to X" entry that required knowing what the other
  one was called.
- **The feeding reaction is the swell and nothing else.** Rings, the flash and
  the spray of sparks are gone from all three views. They read as fish food
  orbiting the animal rather than as the animal reacting, which is exactly the
  complaint. What remains is the size: a fed animal swells and settles back on
  the same `excite` clock in every view.
  - `modules/excite.lua` is deleted. It only ever produced the visuals that
    were removed; the swell comes from `f.excite` decaying in `sim.step` and
    being fed to `scale.fishSize()`, which every renderer already calls. Its ten
    tests went with it (131 → 121).
- **The storage key changed to `view`, and that is load-bearing.** Reusing
  `mode` for the new three-value select made the widget refuse to load on any
  existing install: the host validates a stored select value against the
  field's options *before* `setup()` runs, so the old `mode = "graphics"` failed
  with `invalidSelection` and the migration code never got a chance. The field
  is now `view` (three values), and `setup()` reads the legacy `mode` /
  `appearance` pair once when `view` is absent. Verified on the live desktop:
  the widget loads with its old storage untouched and comes up in neon.
- Tests: 121. The suite still covers the size path (`excitement uses the
  per-view weight`, `grow and excite compound`), the critters eating and
  reacting, and the geometry contract.

## 1.6.0 — 2026-12-02

Every animal eats, and eating is a reaction.

- **Food is food.** The water/sand partition is gone. It existed only because
  the fish were 16-34x faster and starved the snail, so the fix at the time was
  to give the snail its own private pantry. That is now replaced by a fair
  contest: one food pool, every animal sees every pellet, the nearest one wins.
  A fish will take a pellet off the sand if it gets there first.
- **Critters are alive.** The snail used to be the only creature with state.
  The crab and the urchin were painted at fixed coordinates and never moved.
  All three now share one `tank.critters` list and one tick: find the nearest
  pellet anywhere in the tank, walk to it on both axes, eat it, react to it.
  The only per-animal difference is walk speed (snail 0.010, crab 0.016,
  urchin 0.007 width/s), which is what makes a crab feel quicker than a snail
  without giving them separate brains.
- **No cooldown on hunger for food.** A pellet preempts every goal except total
  exhaustion, and there is no post-meal lockout.
- **The reaction is a curve, not a linear fade.** `modules/excite.lua` owns the
  timing: a decaying oscillation that starts at 1.30x size on the bite frame,
  swings just under normal once, and is pinned back to exactly normal at the
  end. Two expanding rings and a short flash run on the same clock, in all
  three renderers. The old effect was three static crosses and a linear shrink,
  which read as a size change rather than as delight.
  - Caught by a test: the first version branched into a rise and a settle at a
    fixed phase and the two branches did not meet — the curve jumped by 0.30 of
    a body length at the seam. Rewritten as one continuous expression.
- **One simulation, three renderers.** Lively (classic), neon, and code all read
  the same `sim` state and the same `excite` curve. `appearance` picks the
  vector art direction; `mode` picks vector vs character art. Nothing about an
  animal's behaviour depends on which one you are looking at.
- **Critter positions persist.** A snail you watched walk to the right end was
  back in the middle after a restart. `persist` now saves each critter's x, y,
  heading, phase and meal count, keyed by kind so an old save without the array
  still loads.
- **The forked tail reads as a fin, not as two thorns.** Stroked as pure line
  art the neon tail was two spikes at +-41 degrees. The geometry was correct —
  that is exactly what `TAILS` defines — but a line drawing of a fork looks like
  thorns. A 0.30 fill gives it mass.
- **The halo was 8.2 core wide.** `HALO_SPREAD` was 1.8, so the outermost bloom
  layer was 36 px on an 80 px fish — wider than the tail is tall. On any pointed
  shape it spilled ~18 px past the tip. Measured: the drawn fish spanned 136 px
  against 77.5 px of real geometry. At 0.55 the widest layer is 3.2 core and
  stays inside the silhouette. Small fins also get an absolute cap.
- **A render-order bug that every gate missed.** `drawDecor` and `drawSnail`
  called `critterState` and `drawExciteRings`, both defined further down the
  file. Lua resolves locals at call time, so those were `nil`; the moment a save
  had a crab, urchin or snail unlocked the widget threw on every frame and the
  host paused it with "the component stopped after repeated errors". Lint does
  not resolve locals, the 131 tests never render, and the preview save has no
  decor unlocked — so the only symptom was a paused card on the live desktop.
  Both helpers now sit above their first caller, and
  `.tank-test/order_check.py` asserts the invariant across all 47 local
  functions in main.lua.
- **The code view crashed too.** When `tank.snail` was replaced by
  `tank.critters`, two renderers kept reading the old field. The vector one was
  found first; the code view had its own copy of the same read, so switching to
  it with a snail bought threw on the first frame and paused the widget again.
  Both now read `critterState`, and the code view finally places the crab and
  urchin at their live positions instead of fixed coordinates.
  `.tank-test/field_check.py` now asserts that every `tank.X` read has a write
  somewhere; it was verified against the reintroduced bug before being trusted.
- Tests: 131, adding the excite curve (peak at the bite, overshoot, continuity,
  ring expansion and fade, hostile input), critter movement and eating for all
  three kinds, the unbought-critter no-op, and a rewrite of the two tests that
  asserted the old water/sand partition — they encoded the behaviour this
  version removes.

## 1.5.0 — 2026-12-02

A second art direction, and the settings page stops lying.

The reference for this version was a photograph of a physical Pepper's-ghost
cube: an LED panel under an acrylic block. Measuring it changed the design
twice, and the second measurement is the one that mattered:

| crop | median | p90 | near black | above 150 |
| --- | ---: | ---: | ---: | ---: |
| whole photograph | 27 | 111 | 55% | — |
| tank interior only | 60 | 135 | 12% | 6.5% |

The first row says "bright lines on black". The second says the opposite: the
inside of the cube is a *lit grey box*, because the acrylic catches the room
light. Cropping out the dark background around the cube is what exposed it, and
it is why the first three neon attempts looked like wireframes on a void
instead of like an object.

- **`appearance` setting: classic / neon.** Not a new mode. The simulation,
  geometry, interaction, persistence and the ASCII view are untouched; only the
  vector renderer branches. Verified pixel-identical: a classic render before
  and after this change has an empty image diff.
- **The neon ground is a lit box, not a black field.** Three gradient stops —
  grey at the lid, lighter on the specular band at mid height, near black below
  — reproduce the photograph's vertical profile. Transparent mode skips the box
  entirely, because a grey slab over a wallpaper has nothing to be a reflection
  of; only the lit lines belong on a transparent tank.
- **Fish are transparent line art.** Outline, halo, gill, spine and tail rays,
  with no body fill. A dark fill against the lit ground read as a hole punched
  in the tank — the first attempt looked like a sleep mask.
- **The forked tail is stroked as four segments, not one path.** The tail
  command table walks root → lobe → notch → lobe → root, which crosses itself;
  filled that reads as a fork, stroked it drew a bowtie through the middle of
  the fish.
- **A dim offset double** behind each fish stands in for the front pane's
  reflection. The path API has no offset option, so the ghost is a rebuilt,
  shifted copy of the command tables.
- **The kelp bed thins to one blade in three.** The photograph keeps four or
  five blades at the two edges and a wide open middle; 27 blades read as a
  forest and pushed the fish out of the glass.
- **The floor is one bright amber polyline**, not a lit sand band. Pebble grain,
  arcs and caustics are skipped in neon: the photograph's seabed is a black void
  with a line drawn across it.
- **Settings are now filtered by what actually applies.** `codeTheme` and
  `codeScrim` only appear in the code view; `appearance` only in the lively
  view; `bgColor` only when the background is custom; `waterAlpha` is hidden on
  the transparent background, where it does nothing. All four use
  `showWhen`, which both the 1.0.17 and 1.0.19 runtimes support.
- **The background setting works in neon.** It used to be read and then
  ignored: the neon ground was hard-coded grey. `palette()` now mixes 20% of the
  chosen background's hue into the grey stops, so deep, lagoon, black and a
  custom colour all render differently in neon. Verified by sampling the ground
  colour: deep (61,70,78), lagoon (67,82,90), black (61,62,68).
- **A crash the preview could never have caught.** The neon snail passed `0` as
  `draw.arc`'s sixth argument. That argument is the stroke thickness and the
  host fails fast on zero (`0xC0000409`), so the desktop aborted once per frame.
  The preview never showed it because the preview save has no snail unlocked
  while the live save does — five minutes of crash loop before the log named the
  exit code. `modules/safe.lua` now clamps thickness, alpha, radius and sweep
  before any draw call, and every arc in the file goes through it.
- **The neon snail is line art too.** Filled beige body, filled shell and filled
  eye dots read as a sticker pasted on the lit ground. It is now stroked:
  capsule foot, open shell circle with the spiral visible, ring head, ring eyes,
  in the same amber as the floor.
- **Dead locale strings removed.** `hud_sd`, `shop_buy` and `settings_hud` were
  declared but never referenced by any code path. `preview_intro` looks unused
  from Lua but is referenced by `previewData.introductionKey` in the manifest,
  so it stays — that one was caught before shipping.
- **`sim.SNAIL_FLOOR_Y` removed**: written, never read.
- Tests: 103 → 121, covering the stroke ratio and its floor, the halo falloff
  order, the ghost offset direction, blade width by depth, a six-ink palette
  that never repeats, the deterministic sparse kelp pattern, the ground band
  tiling, the appearance setting never mutating simulation state, an unknown
  appearance falling back to classic, the neon path never filling a body, and
  the four draw-argument guards (thickness, alpha, radius, sweep) that keep a
  zero from reaching the host.

What this cannot reproduce: the photograph's peak brightness comes from real
light accumulating in an acrylic block. The draw API has no additive blending
(`blend`, `additive`, `lighter`, `composite` all return zero matches in the
contract; `draw.shadow` was tested and produced a grey box, not a bloom), so the
halo is concentric strokes at low alpha. The result is a 2D neon illustration,
not a glowing 3D cube.

## 1.4.0 — 2026-12-02

One tank, one set of numbers, and the two eaters finally have their own food.

- **Both views now draw the same fish.** `modules/geometry.lua` owns the water
  line, the sand line, the fish length and the glyph sizing. The vector view
  used `min(w, h) * 0.26` while the code view used `w * 0.28`, which made a
  code-view fish 76% longer than a vector one on a 4x2 card. Measured nose to
  tail after the fix: 4x2 1.02x, 2x2 1.05x, 5x4 1.02x.
- The code view also aims its glyph string at the vector fish's full span
  (1.16x the body parameter, nose to tail tip) instead of just the body, so
  the two silhouettes line up rather than merely being close.
- **A pellet's clock runs in real time.** It used sim time, so at 16x a pellet
  that should last a minute was gone in under four seconds. Two runs with the
  same real elapsed time now leave the same number of pellets, whatever the
  speed.
- **Offline growth is day-weighted.** It used the night factor (0.25) for all
  away time; a day is 15 h of full growth and 9 h at 0.25, so the weighted
  factor is 0.719. Eight daytime hours away used to count as two.
- **Fish and the snail split the food.** A pellet that has settled on the sand
  is no longer a fish target — the snail was 16 to 34 times slower and never
  won a meal in a stocked tank. Fish take what is still in the water, the snail
  takes what has settled.
- **Each fish keeps its swim speed across restarts** (`persist` v1 gained a
  `speed` field with a clamped default for old saves).
- Food is hidden under the fish body in the code view too; the vector view
  already did this and the ASCII one let pellets show through the glyphs.
- The stats badge uses the same monospace face in both views.
- README and CHANGELOG corrected where they claimed a shop background and a
  20% resale that were never implemented.
- Tests: 92 → 103, adding the geometry contract, glyph-to-body equivalence,
  speed-invariant food lifetime, day-weighted offline growth, the fish/snail
  food split, and speed persistence.

## 1.3.1 — 2026-12-02

The black lines across the code view.

- The ASCII ground drew ten bands of `ceil(h / 10) + 1` pixels, so every band
  overlapped the next by exactly one row. With the scrim on (alpha 0.4675 at
  the default 55) that overlap row was composited twice and came out darker:
  nine black lines, one per band seam, at 24 px intervals on a 240 px card.
  Measured on the live desktop: 10 dark rows before, 0 after.
- Bands now tile on integer boundaries (`floor(h*band/bands)` to
  `floor(h*(band+1)/bands)`), so no row is painted twice. Verified at 2x2,
  4x2 and 5x4, on both the transparent and the opaque background.

## 1.3.0 — 2026-12-02

The audit's Round 1: five defects, no new features.

- **Stage rewards were off by one.** `SD_STAGE = {5, 10, 25}` was indexed by
  `stage` (2..4), so a juvenile paid 10, an adult 25, and an elder paid
  **nothing** (`nil or 0`). There is now one `sim.stagePay(stage)` indexed by
  `stage - 1`. The old test asserted `SD_STAGE[2]`, i.e. it encoded the bug;
  it now asserts the documented 5/10/25.
- **The event queue never drained.** `tank.events` was appended to on every
  meal, stage-up, full-trust and purchase, and `sim.takeEvents` existed but was
  never called — roughly 150 KB a day at 16x, and the two moments a player
  should see (`长大了！`, `信任满级`) were written into it and never shown. The
  frame/tick loop now drains it, and `sim.eventToastKey` maps stage and trust
  events to their toasts. Verified on the live desktop: the banner appears.
- **Night rest was a dead branch.** It required `hunger < 5` while the tank
  floors hunger at 7.5, so no fish ever rested at night. The condition now
  keys off energy, and a resting fish stays down until it recovers — otherwise
  the 50% roll flipped it in and out of rest every step.
- **The two starting fish spawned on top of each other** about two thirds of
  the time (independent 0.25–0.75 / 0.30–0.65 draws, separation only applies
  once the sim steps). They now start on opposite sides of the open lane.
- **Dead code removed:** `fish.hit`, `sim.totalStage`, the never-passed
  `timeScale` option, the write-only `f.urgency`, and the write-only
  `snail.meals`.
- Tests: 85 → 92, adding the stage payout table, a 40-seed spawn-distance
  check, night rest reachability and stickiness, the event drain, and the
  event-to-toast mapping.

## 1.2.2 — 2026-12-02

Fish actually chase a pellet now. Three things were holding them back.

- **A pellet could not interrupt a goal.** `step` held any chosen goal for 2.5 s
  (`keep = f.goalAge < 2.5 and f.goal ~= "rest"`), so a fish that had just
  picked "explore" ignored fresh food until its goal aged out. Food now
  preempts the hold on the first step.
- **Chasing was slower than idling.** `seek_food` used a flat 0.10, while a
  playful dart used 0.20. Chasing now starts at `CHASE_SPEED = 0.16` and gains
  up to `1 + CHASE_K` with the distance (smoothstep between `CHASE_NEAR` and
  `CHASE_FAR`), the same shape as the reference's `PACE_K_FOOD`.
- **Turning was the cruising rate.** Heading eased at `dt * 4`, which made a
  pellet behind the fish a long arc. Chasing now turns at `dt * 9`.
- The eat radius moved from 0.05 to `CHASE_EAT_RADIUS = 0.062` so a fast pass
  still connects.
- Tests: 82 → 85, adding the pace curve, the goal interrupt, and an end-to-end
  chase that must reach a pellet 0.70 away inside 2.6 s.
- Measured time-to-pellet on the sim clock (was: a flat 0.10 for any distance,
  plus up to 2.5 s of ignoring the pellet):

  | distance | before | after |
  | --- | --- | --- |
  | 0.15 | ~1.5 s | 0.52 s |
  | 0.30 | ~3.0 s | 1.18 s |
  | 0.50 | ~5.0 s | 1.82 s |
  | 0.70 | ~7.0 s | 2.40 s |
  | 0.90 | ~9.0 s | 3.00 s |

## 1.2.1 — 2026-12-02

The snail was a picture, not an animal.

- **Why it never moved:** it had no state at all. The renderer read a constant
  `DECOR.snail.x = 0.63` every frame, and `sim.lua` had no snail field, no tick
  and no persistence. Nothing could change, so nothing did.
- **Why it was tiny:** the sprite was two circles and a line with a radius of
  `h * 0.012` — 2.9 px on a 240 px card, a 5.8 px blob. The reference sprite is
  37x19 px on a 448 px tank, i.e. about 5% of the width; ours was 1.5%.
- **Why it never ate:** there was no eating code. The reference snail grazes an
  algae film; this tank has no algae, so it now cleans the sand instead — it
  walks to pellets that have settled and eats them.
- Fixes: `tank.snail` state (x, heading, phase, graze, meals) with a floor walk,
  edge turns, and a graze pause; `sim.snailTick` gated on the snail being
  bought; width-relative sprite with a capsule foot, neck, eye stalks and a
  three-arc spiral shell that holds up at 2x2. The ASCII view tracks the same
  position instead of a fixed column. Crab and urchin were rescaled the same
  way — they were specks for the same `h`-relative reason.
- Tests: 77 → 82, covering the walk, the edge turn, eating a settled pellet,
  ignoring a floating one, and staying inert until bought.

## 1.2.0 — 2026-12-02

Transparency, depth, and a code audit pass.

- **Code view is genuinely transparent.** The transparent background used to
  paint a near-opaque dark film (0.35–0.96 alpha driven by the water-opacity
  slider), so the host material never showed through. There is now a
  `codeScrim` setting: 0 draws no ground at all — a real transparent terminal
  over the host material or wallpaper — and higher values lay down the terminal
  ground up to 0.85 alpha. Default is 55: at 35 a bright wallpaper competed
  with the fish, which the live desktop shot showed. The scatter field belongs to the ground and is
  skipped entirely at 0.
- **Depth in the kelp bed.** The bed draws in two passes and the fish are
  sandwiched between them: a fish in the lower water column swims behind the
  near blades, a fish in the open water stays in front of the whole bed. The
  split lives in `scene.fishBehindBed` with a documented threshold, so it is
  testable instead of a literal inside the renderer.
- **The sand floor reads as a silhouette.** Sampled off the reference
  screenshot, its floor sits around (11, 36, 19) — nearly black. The old fill
  was five times brighter, which is what made the scene look flat next to the
  source. Fill, pebble grain, arcs and caustics all moved into the dark range.
- **Duplicate sand-edge lines removed.** Two five-segment line runs were drawn
  at identical coordinates in different colours; only the lip remains.
- **Dead code removed:** `model.rays` (written, never read), `ascii.surfaceRows`
  and `ascii.plantGlyph` (unreferenced since the top wave row was dropped), and
  the test that asserted the removed `surfaceRows`.
- **New pure modules with tests:** `modules/scale.lua` (fish draw size, so the
  two renderers can never disagree on the growth/excitement formula),
  `scene.coversFood` (the food-hiding radius), `ascii.burstCells` (the ASCII
  collision scar). Tests went 59 → 77.

## 1.1.0 — 2026-12-02

Look pass against the two source tanks, plus a legibility fix for the code
view.

- Code view: near-black ground with a sparse character scatter, saturated
  neon ink (cyan water, green kelp, amber food, white impacts), a neon halo
  behind every glyph, a full kelp band grown from the floor, and fish strings
  lengthened to the reference species shapes. The muted greens that made the
  first pass read as washed out are gone.
- Code view no longer draws a sand band; the floor is bare with a faint
  scatter, matching ASCII-Aquarium.
- Code view always lays down its own ground. On the transparent setting the
  ground follows the water-opacity slider (0.35 to 0.96 alpha) instead of
  disappearing, which is what made the neon glyphs unreadable over a bright
  wallpaper.
- Lively view: a 27-blade kelp bed in two clusters with an open lane between
  them, S-curved blades with a light tip, a central light halo, two faint
  light shafts, caustic dapple on the sand, pebble grain, a sand lip, and a
  thin edge vignette.
- Fish: deeper forked tails, a dorsal crest from the fry stage, a two-tone
  body (pale belly, darker back), a body outline and tail-edge lines, and a
  saturated tropical palette.
- Narrow cards thin the kelp bed so the fish stay visible.

- One shared scene mapping for fish, food and bubbles; a click drops food at
  the clicked point and a 250 ms guard prevents double pellets.
- Frame and tick drivers share one clock, pause stops both views, and large
  speed steps are split into fixed substeps; reset clears the stale clocks.
- Fish use facing plus a clamped pitch instead of an in-plane roll; ambient
  targets re-roll on arrival and a meal switches a satisfied fish off food.
- Castle geometry scales from the tank width; night dims every scene object
  in both views; growth stages gate fins, crest and markings with corrected
  proportions.

## 1.0.0 — 2026-12-01

First public version.

- Two views over one simulation with identical scene geometry: a vector tank
  and an ASCII tank.
- Fish drives (hunger, energy, stress, curiosity, boredom), traits (bold,
  social, lazy), seven goals, four growth stages and trust.
- Three fish body forms, three fin styles, markings, adult crest and a lighter
  belly; night dimming; fish seek and eat food at low hunger.
- Sand-dollar economy, eight shop items, meal / stage / trust rewards.
- Click the water to feed, click a fish to pet it, right-click menu (stats,
  feed, shop, switch view, pause, reset). No persistent bottom bar; stats live
  in the menu, settings and an optional badge.
- Background themes (transparent/host, deep, twilight, lagoon, kelp, reef,
  black, custom color), adjustable water opacity, host material support.
- Code view rebuilt with its own art direction: terminal banding, scanlines,
  character sand, sparse seaweed and decor; four code themes (black/blue/
  purple/auto sky).
- Feeding excitement: a short +20% puff, faster tail beat and sparkles after
  a meal (ASCII: larger glyph + `*`), settling back in under a second.
- Feeding rework: fish stay hungry; each click scatters 3–5 drifting flakes;
  every pellet adds temporary growth that stacks while eating (up to filling
  the tank and bumping the glass), then relaxes back within a few seconds;
  food renders under the fish so no leftover pellet sits in front of the body.
  ASCII collisions use a `*#*` / arrow character burst.
- Day/night dimming and slower night growth; offline catch-up capped at 7 days.
- Bought decor is visible (castle, coral, rock, urchin, snail, crab, grass).
- Versioned structured save in widget storage.
- Settings: display mode, time speed, background, custom color, water opacity,
  stats badge.
- Bundled JetBrains Mono for the ASCII view (SIL OFL 1.1).
