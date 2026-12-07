# 赛博鱼缸 — SnowDesktop 组件

一个 [SnowDesktop](https://snowdesktop.com/) 桌面组件：一个会自己游动、长大、攒沙币的小水族箱。**一个鱼缸，三种视图** —— 生动（矢量绘制）、霓虹（线稿）、代码（字符画）。三种视图共用同一份仿真，鱼和动物的行为与存档完全一致，切换视图只换画法。

<p align="center"><img src="preview.png" width="420" alt="赛博鱼缸预览"></p>

> 非官方组件，与 pocket-tank / pocket-reef 均无隶属关系。英文名「Cyber Tank」。

> **仓库与工坊已同步到 2.0.10。** 本仓库的 Release 与 [Steam 创意工坊](https://steamcommunity.com/sharedfiles/filedetails/?id=3850023438) 发布的是同一个 `.snowwidget` 包。

## 功能

- **三视图一鱼缸**：生动 / 霓虹 / 代码是同一份仿真的三条渲染分支。水线、沙线、鱼锚点、装饰锚点三个视图共用，所以切换视图时鱼缸不会跳位。
- **有驱动力的鱼**：饥饿、体力、压力、好奇四项驱动，加胆大与合群两项性格；七种目标——找食、跟随伙伴、查看礁石、看气泡、探索、休息、撒欢冲刺。
- **成长**：幼鱼 → 少年 → 成年 → 长老（亮灯时间 2h / 12h / 96h，夜间成长 0.25×）。鱼不会死，饥饿只会慢慢掉信任。
- **沙币经济**：每分钟仿真时间赚 1 沙币，离线时间同样计。升级奖励 5 / 10 / 25，满信任奖 15。商店 10 种商品，无上限，卖出退一半，至少留一条鱼。
- **喂食**：点击水面撒 3–5 片。鱼会抢食，一片一口、有间隔，所以一波食要几秒才吃完。连续进食会持续膨胀，撑到撞墙为止。
- **吃食反应**：每口食加膨胀并重置 2.5 秒 hold；hold 期间大小不变，之后指数回缩。兴奋脉冲（矢量 +35%、代码 +75%）与膨胀共用同一个 hold，所以不会咬完立刻缩回原样。
- **撞墙卡尺寸**：吃撑的动物碰到缸壁时，绘制尺寸被裁到刚好装下，不会把半个身子画出玻璃外。仿真里的 `grow` 不变——鱼还是满的，只是按缸能装下的尺寸画。
- **动物**：蜗牛、草莓蟹、海胆、海马、章鱼跑和鱼同一套移动代码——一个 tick、一个列表、同样的追食速度与咬食间隔。区别只在活动带：三只底栖走沙地，两只游动走水柱，速度 ×0.55。
- **背景**：透明（宿主材质）/ 深海 / 暮色 / 泻湖 / 海藻林 / 珊瑚礁 / 纯黑 / 自定义色，一条透明度滑杆，三个视图共用。代码视图没有单独底色。
- **昼夜**：22:00–07:00 压暗沙地、水草、装饰、气泡、食物和鱼，并放慢鱼速；背景本身不压暗。
- **创造模式**：购买免费，价格显示 ∞。不会预填鱼缸，商店的加减号照常可用。
- **存档**：鱼、年龄、信任、解锁、余额跨重启保留；离线时间上限 7 天。
- **深度**：水草分两遍绘制，鱼夹在中间，所以低处的鱼会游到近处水草后面。
- **中英双语**，跟随系统深浅色。

## 安装

### 从文件安装（推荐）

1. 到本仓库的 [Releases](../../releases) 下载最新的 `cyber-tank.snowwidget`。
2. SnowDesktop → **设置 → 组件 → 从文件安装…**，选择该文件。
3. 添加后即可使用；组件不联网、不申请任何权限。

也可以在 [Steam 创意工坊](https://steamcommunity.com/sharedfiles/filedetails/?id=3850023438) 直接订阅。

### 作为开发组件

把仓库内容（`widget.json`、`main.lua`、`modules/`、`assets/`、`tests/`）放进：

```
<SnowDesktop 安装目录>\data\widgets\dev\pocket-tank\
```

开发版清单版本高于已安装版时，可在 **设置 → 组件 → 技术详情 → 安装到“已安装”** 把当前开发快照写入已安装来源，再按需启用或停用开发版。

## 设置项

| 设置 | 默认 | 说明 |
| --- | --- | --- |
| 显示模式 | 生动 | 生动 / 霓虹 / 代码三选一 |
| 时间速度 | 1× | 1× / 4× / 16×，加速整个鱼缸的时间 |
| 背景主题 | 深海 | 透明 / 深海 / 暮色 / 泻湖 / 海藻林 / 珊瑚礁 / 纯黑 / 自定义色 |
| 自定义背景色 | `#0E3A4E` | 仅在背景主题选「自定义颜色」时生效 |
| 背景透明度 | 100 | 背景层整体不透明度，0 为完全透明 |
| 创造模式 | 关 | 购买免费、价格显示 ∞；关闭后恢复沙币计费 |

## 兼容性

- SnowDesktop 1.0.17.0 及以上（API v2）。
- 需要的组件能力：`draw.immediate`、`draw.advanced`、`animation.frame`、`schedule.basic`、`interaction.region`、`interaction.pointerActions`、`interaction.contextMenu`、`resource.package`、`module.package`、`layout.relativeUnits`、`lifecycle.model`、`lifecycle.event`、`l10n.basic`、`widget.context`、`widget.panel`。
- 可选能力：`settings.changeEvent`（有则设置改动即时生效）。
- 无网络域、无权限。
- 默认 4×2，最小 2×2，最大 5×4。卡片窄于 260 px 时水草减半绘制，避免糊成一片。

## 实现要点

- **一份仿真，三条渲染分支**：`modules/sim.lua` 只有一份鱼缸状态和一次 `sim.step` tick；`tank.animals` 是派生列表（鱼在前、动物在后），每条动物跑同一套饥饿 / 体力 / 目标 / 移动 / 进食序列。没有任何地方读 `kind` 决定行为，只有创建时给的 band、speed、spacing 不同。
- **绘制期夹取，绝不写回**：位置和尺寸的夹取只作用于绘制坐标。早期版本把夹取结果写回 `f.x`/`f.y`，导致渲染器接管了仿真位置——撑大的鱼被推向中央、丢失膨胀、缩小、推力消失，这个循环以帧率运行，就是「鱼移动闪现」和「放大立即回缩」的真因。
- **尺寸夹取而非仅位置夹取**：`scene.fitScale()` 返回让轮廓塞进框的倍率，`scene.fishDrawSize()` 把它和鱼的实测包围盒封装成一个函数，矢量绘制、代码绘制、两处食物遮挡测试全部读同一个数。只夹位置会让撑大的鱼居中但两翼仍在缸外。
- **包围盒必须≥实际绘制**：`scene.CRITTER_EXTENT` 的数值按绘制代码逐项算出，且霓虹分支的描边半宽也要算进去（章鱼 up 0.99 = 弧心 0.10 + 半径 0.78 + 描边/2 0.11；蜗牛 up 2.19 = 经典 2.06 + 壳描边/2 0.13）。`fitScale` 按声明值缩放，声明小了缩完仍然出界。
- **浮点容差**：`fitScale` 让跨度等于盒子，但倍率是浮点，重乘后可能超出千分之几像素。`clampBox` 的「太大就居中」判据带 epsilon，否则这点误差会让非对称包围盒的长边被推出 163 px。
- **代码视图配额**：宿主 1.0.19 收紧了单次回调执行配额。`glowPut` 每个字形原本压 4 次 `draw.text`（一层晕 + 两片侧影 + 核心），越线后每帧被中止。降到 2 次（一层淡晕 + 一层实心核心）后稳定。
- **食物遮挡每帧只算一次**：`drawFood` 原本对每颗鱼食 × 每条鱼重算一遍鱼的屏幕位置与封顶尺寸，23 条鱼 + 24 颗鱼食就会撞配额、卡片空白。现在 `buildFishCover()` 每帧建一份缓存，矢量与代码视图共用，阈值实测从 23 条升到 40 条。
- **绘制名额一张表，鱼和动物共用**：宿主按回调算配额，不分物种——48 条鱼加几百只动物和 48 条鱼加几百条鱼一样贵。`sim.planDraw()` 每帧算一次名额（鱼先入场，动物按种类轮转，动物留 12 个保底），三处鱼循环、食物遮挡缓存、代码视图全读同一份，否则各算各的就会漂移。超出名额的动物照常游动吃食存档，只是不画。
- **加载是一次构造，不是 N 次**：`addCritter` 原本每次都重建整个 `animals` 列表，`persist.load` 恢复 N 只就是 N 次 O(N) 重建。实测 400 只读得进来、800 只配额超限、一帧未画。批量加载改走 `deferSync` 后整轮只同步一次；单次购买仍然立刻同步。
- **零厚度会崩宿主**：`draw.arc` 的线宽传 0 会让宿主 `0xC0000409` 直接终止进程。所有弧线都过 `safe.thickness()`。
- **离线性**：`advanceOffline` 走鱼也走动物——只走 `tank.fish` 会让蜗牛回来时和关桌面时一样饿。升级奖励按跨越的每一级分别发，不是只发最后一级；多条鱼同时升级时合并成一条带数量的提示，不会互相覆盖。
- **存档读不出来时不覆盖**：`persist.load` 对版本不符或结构损坏的存档返回 nil，`setup` 会把原值移到 `save.unreadable` 并暂停写入，直到玩家买 / 卖 / 重置才恢复——避免「读不出 → 造新缸 → 30 秒后覆盖唯一存档」的静默清空。

## 开发

用 SnowDesktop 自带的 `snowwidget` CLI 校验：

```powershell
snowwidget lint    .
snowwidget test    .      # 196 个用例：仿真、几何、绘制、存档、驱动
# 目录封面：保留真实 4×2 比例，512 方形画布居中，48 px 留白
snowwidget preview . preview.png --columns 4 --rows 2 --canvas-size 512 --padding 48 --locale zh-CN --storage "view=lively"
snowwidget quality .
snowwidget pack    . cyber-tank.snowwidget
```

### 结构

```
main.lua                组件生命周期、三套渲染、输入、右键菜单、商店面板
modules/sim.lua         驱动力、目标、成长、经济、商店（纯函数）
modules/fish.lua        矢量鱼几何：样条身体、尾巴、眼睛
modules/ascii.lua       代码视图字符画：鱼字形、动物字符块、气泡
modules/persist.lua     版本化存档与离线补算（纯函数）
modules/scene.lua       仿真坐标到像素的共享映射、包围盒、夹取（纯函数）
modules/geometry.lua    水线、沙线、鱼长的唯一定义
modules/neon.lua        霓虹美术方向：描边、光晕、重影偏移、地面停靠点
modules/safe.lua        绘制参数守卫：线宽、透明度、半径、弧度
modules/scale.lua       从成长与兴奋算绘制尺寸
modules/driver.lua      帧 / tick 计时与子步拆分
modules/decor.lua       装饰几何、城堡比例
modules/color.lua       明暗与夜间压暗
modules/rng.lua         确定性 LCG
tests/                  snowwidget 单元测试
```

## 设计来源

- 仿真设计与常数参考 [pocket-tank](https://github.com/mediacutlet/pocket-tank)（PolyForm Noncommercial License 1.0.0）。未复制源码，Lua 实现依据公开设计独立完成。
- ASCII 水族箱构思参考 [pocket-reef](https://github.com/gmchenn-sys/pocket-reef)（MIT）。
- 代码视图字形风格参考 [ASCII-Aquarium](https://github.com/POWER-PILL/ASCII-Aquarium)（该仓库无许可证文件，仅作设计参考，未复制代码或数据表）。

## 第三方资源

- `assets/fonts/JetBrainsMono-Regular.ttf` — JetBrains Mono, Copyright 2020 The JetBrains Mono Project Authors，
  SIL Open Font License 1.1，许可证全文见 `assets/fonts/OFL.txt`。

## License

[MIT](LICENSE) © Yskye
