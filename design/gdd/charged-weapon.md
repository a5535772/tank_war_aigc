# Charged Weapon (充能武器 / 激光炮)

> **Status**: Revised (post /design-review third review, 2026-08-05 — D.7 pacing table arithmetic corrected (102→112, 100→110 weakpoint), process_physics_priority contradiction resolved (component runs at priority 0 only; input latched in _unhandled_input during input phase, not at -50; ADR-0011 synced). Prior second-review fixes: SegmentShape2D+margin replaced with CapsuleShape2D (ADR-0011), barrel-chain feedback_profile propagation, LASER_BEAM hit-stop exemption, muzzle-wall threshold registered.)
> **Author**: user + design-system skill (systems-designer, economy-designer, art-director, qa-lead, godot-specialist, performance-analyst, ux-designer consulted; full reviews 2026-08-04 and 2026-08-05)
> **Last Updated**: 2026-08-05
> **Implements Pillar**: Pillar 2 (爆炸即反馈), Pillar 3 (主动进攻胜过被动生存), Pillar 5 (易上手可精通)
> **System #**: 3 (MVP / Gameplay, Feature layer)
> **Prototype evidence**: `prototypes/feel-loop-concept/REPORT.md` (PROCEED, 2026-08-04)

## Overview

充能武器是玩家的**爆发性大招**：一门在能量充满（100 点）时才能释放的**瞬时穿透激光炮**。玩家通过激进战斗——Duang 弹反（+70）、主炮/冲撞击杀（+10~30 + 连击）、连锁爆炸——积攒能量，能量满时右键释放一道沿炮塔瞄准方向的高能光束，瞬间穿透一条直线上的所有敌人、引爆沿途爆炸物，并在终点造成范围爆炸。它是战斗节奏的"兑现"一拍：平时用主炮和 Duang 攒能、制造机会，满能时用激光清场。**注意：激光自身击杀不产能**（见 Core Rule 7），产能来自主炮/Duang/冲撞。

充能武器采用**满充专用**模型（非分级）：能量低于 100 时无法释放，激光只有一种满强度形态。这保证每次释放都是明确的"大招时刻"，与 Duang 弹反那 85ms 的金色一闪形成爽感层次——弹反是瞬时的、进攻性的英雄时刻，激光是随后冷静、强大、持续的战果展示。原型验证：弹反成功→能量涨到 70→再补一次弹反或击杀→右键一道激光穿过敌群和油桶连锁爆炸，这个"攒→爆"循环让玩家感到"战得越疯、火力越猛"。

设计上，充能武器**不抢 Duang 的风头**：视觉用冷色玩家蓝（`#1E5AFF`）而非 Duang 的金色，峰值亮度约为弹反闪光的 65%，无全屏闪光、无 hit-stop，150ms 渐入而非瞬时爆发。它的满足感来自"清场构图"（一线穿透多敌+连锁爆炸），而不是单次命中的冲击。资源接口遵循 Resources #13：释放前查 `get_current_energy()≥100`，释放时 `try_consume_energy(100)`；本 GDD 采用满充专用模型，**取代 resources.md 中"20–100 分级充能"的旧设定**（完成后需修订 resources.md 并跑 `/consistency-check`）。

## Player Fantasy

玩家是一台**攒着怒火、一旦倾泻就横扫战场的重装兵器**。能量是坦克战斗过热的怒火——战得越疯，火力越猛；满能量就该轰出去泄压，而不是囤着不用。充能满时炮管亮起冷蓝色辉光、嗡鸣声抬高，你知道下一发光束能把眼前的一切切成两半。

激光要让玩家感到：

- **兑现奖励**：激光不是随机捡到的道具，而是你前面一连串激进操作（冲进火网、精准弹反、连续击杀）挣来的回报。按下右键那一刻是"我的运营见效了"。
- **清场构图的满足**：光束一线贯穿多个敌人、引爆油桶、连锁爆炸——你不是在打一个目标，而是在**画一条毁灭线**，把敌人引到一条线上再一扫而空是一种技术表达。
- **冷静的强大**：与 Duang 的爆发、金属、金色不同，激光是持续、稳定、冷色的高能输出。它不喧哗，但你能感到它的分量——"这一发下去，这条线上没有东西能站着"。
- **节奏的主动权**：你决定什么时候引爆这一发——是现在清掉眼前的群敌，还是再等一秒把更多敌人/油桶引到线上？这个"再等一个敌人进射线"的贪念是核心决策。

参考锚点：《DOOM》式攒够资源释放大招的爆发感、经典《坦克大战》吃道具后清屏的爽感、科幻坦克充能炮的蓄力释放。但激光是**高频小大招**（原型约 5–8 秒一发，靠弹反加速），不是一关一次的终极技能。

最该锚定的玩家时刻：**一次漂亮弹反后能量到 70，你边打边靠近一群敌人和油桶，再补一发击杀让能量满 100——炮管蓝光骤亮，你转身把准星拉过敌群，右键，一条冷蓝光束瞬间贯穿三个敌人、点燃两个油桶，连锁爆炸清掉半屏。你看着一地残骸，能量归零，然后立刻冲向下一波——因为你知道下一次弹反又能快速攒回来。**

## Detailed Design

### Core Rules

1. **释放资格与输入相位**：玩家按下充能键（默认右键；手柄默认右扳机 RT/R2，可重映射）时，输入在 `_unhandled_input` 锁存 `fire_latch`，**整个资格检查→消耗→命中结算束在随后的 `_physics_process`（`process_physics_priority = 0`）同一物理帧内原子完成**（不在 input 相位直接改状态，遵循 ADR-0007：输入读取 -50、gameplay 0、Resources 结算 +1000）。系统查 `resources.get_current_energy(player_id) ≥ LASER_FIRE_COST(100)`。不足则不释放，播放"未充满"提示，不消耗。
2. **满充消耗**：满足资格时调 `resources.try_consume_energy(player_id, LASER_FIRE_COST)` 全额扣除（一次性扣 100）。`try_consume_energy` 内部二次校验余额（调用方无需处理检查/消耗之间的竞态）；若返回 false 则中止发射、无任何副作用并记录结构化警告。
3. **瞬发定向（hitscan）**：激光从炮塔口沿当前炮塔瞄准方向**瞬时**发射，不是飞行物。发射瞬间方向锁定为单位 `aim_dir`（零向量/NaN 时回退到坦克当前朝向）；发射后玩家可继续移动/瞄准，不锁控制。
4. **ID 分配**：发射束起点调一次 `CombatEventBus.allocate_action_id()`，整次发射（光束命中 + 终点爆炸）共享该 `action_id`。**光束 DIRECT 伤害使用 `batch_id = -1`（非批次普通攻击）**；终点爆炸的 `batch_id` 由 Explosions #5 分配（激光通过 `override_batch_id`/注入契约要求其单独成批，**不与光束 DIRECT 击杀共批**），避免 Resources 把光束穿透击杀误判为"同一爆炸批次"而错发连锁爆炸 +5/杀。
5. **结算顺序（同一物理帧内，帧原子）**：
   1. **墙体射线**：沿方向对墙体层做 `PhysicsRayQueryParameters2D`（`hit_from_inside=true` 处理炮口贴墙），得到墙命中点；无墙则终点为起点+方向×`LASER_MAX_RANGE`(1500px)。
   2. **确定光束段**：`[fire_origin, beam_end]`。若 `beam_length < LASER_MUZZLE_WALL_THRESHOLD_PX`（默认 4px，已注册跨系统常量），**不执行后续查询、不生成终点爆炸实体**，视觉退化为炮口闪光（见 Edge Cases / AC-08）。
   3. **光束命中查询**：沿光束段做一次 **`CapsuleShape2D`（radius = LASER_WIDTH/2 = 13px，height = beam_length，旋转至炮塔瞄准方向并平移到段中央）** 物理查询（由 ADR-0011 冻结；Godot 4.6 中 `Shape2D.margin` 是接触分离 epsilon 而非形状膨胀，**不能**用 `SegmentShape2D`+margin 模拟厚光束——此为 2026-08-05 复审修正），mask = ENEMIES | PROJECTILES | EXPLOSIVES，`exclude = [player.get_rid(), 炮口 Area2D 的 RID（如有）]`。**每个存活敌人受光束伤害恰好一次**（`BEAM_DMG`=65），无限穿透、无衰减、无数量上限。若 ADR-0011 验收 spike 发现极端长宽比胶囊有 broadphase 问题，回退到原型已验证的手动点到线段距离检测（`prototypes/feel-loop-concept/scripts/main.gd:389-398`）。
   4. **油桶查询**：段内所有油桶立即引爆，调用 `b.trigger_explosion(instigator=player, action_id=action_id)`，连锁/衰减/生命周期由 Explosions #5 拥有（激光不递归计算连锁）。
   5. **弹体交互**：段内**普通可弹反炮弹（橙，`parriable=true`）被摧毁**（激光清弹效用，不反弹、不转火）；不可弹反的紫色重弹（`parriable=false`）被激光穿过、不受影响。
   6. **终点爆炸**：在 `beam_end` 产生一次范围爆炸（`ENDPOINT_RADIUS`=200px，中心伤害 50，经 F-7 衰减），可伤害敌人、引爆油桶；**不伤害玩家本人**（Damage Resolution CR-1 自伤关闭，见 OQ-1）。
6. **伤害结算**：光束伤害以 `damage_type=DIRECT`、`explosion_distance_factor=1.0`、`is_weakpoint=false` 提交；终点爆炸以 `damage_type=EXPLOSION` 提交，距离系数由 Explosions #5 经 F-7 计算。两者都通过 `DamageableComponent2D.take_damage()` 提交，`instigator=player`（玩家根节点，非激光组件，以正确判友军）、`source=self`、`hit_position=enemy.global_position`、`action_id=action_id`、`feedback_profile=FEEDBACK_PROFILE_LASER_BEAM(=4)`。
7. **激光击杀不产能（关键经济规则）**：Resources #13 **不**为激光造成的击杀/伤害发放任何能量，也不将其计入连击——通过识别 `DamageEvent.feedback_profile == LASER_BEAM`（或对应 weapon_type）过滤。激光是纯粹的"兑现/泄压"动作，产能来自主炮、Duang、冲撞；这打断"激光→击杀→能量→激光"的正反馈循环，保证 5–8 秒一发的节奏（见 D.7）。
8. **不与 Duang 冲突**：激光是 hitscan，**不能被弹反**（无飞行时间）；终点爆炸是 AoE，可被 Duang 无敌帧挡住伤害（触发金色 Tier C）。激光销毁橙弹、Duang 反弹橙弹是不同动词（清除 vs 转化+产能），不互相取代。
9. **发射节奏**：发射后能量归零（溢出区间扣 100 后保留余额），需重新攒能。原型/经济验算目标节奏约 5–8 秒一发；这是"高频小大招"，不是一关一次的终极技能。

### States and Transitions

激光本身无充能进度条（满才放），其状态由能量驱动：

| State | 含义 | 进入 | 退出 |
|---|---|---|---|
| `CHARGING` | 能量 < 100 | 默认；任何消耗后 | 能量到 100 → READY |
| `READY` | 能量 ≥ 100，炮管蓝光/嗡鸣提示 | 能量满 | 按下释放 → FIRING；受伤不丢能量 |
| `FIRING` | 同一物理帧内完成结算+生成光束视觉 | READY 时按下（锁存于 `_unhandled_input`，执行于 `_physics_process(0)`） | 帧结束 → CHARGING（能量扣 100，保留溢出余额） |

**READY 瞬态提示**：能量从 <100 跨入 ≥100 的瞬间，播放一次 1.5s、亮度=Duang 闪光 60% 的就绪脉冲 + 白色核心点 + 手柄轻震 100ms；随后持续 idle 辉光维持 25% 亮度（不抢 Duang 风头，但保证"刚充满"那一刻明确可感知，见 H.3）。

视觉光束停留 0.22s（`BEAM_VISUAL_DURATION`，以物理帧计数：60FPS 下 13 帧，非墙钟 Timer），但伤害在发射帧一次性结算，不逐帧造成伤害。视觉为独立的一次性世界节点（`LaserBeamEffect`，非玩家子节点），0.22s 后 `queue_free()`，玩家死亡/切关不撕裂。

### Interactions with Other Systems

| 系统 | 方向 | 接口契约 |
|---|---|---|
| **Resources (#13)** | 入/出 | 释放前查 `get_current_energy(player_id)≥100`，释放扣 `try_consume_energy(player_id,100)`；**激光击杀/伤害被 Resources 按 `feedback_profile=LASER_BEAM` 过滤，不发能量、不计连击**（Core Rule 7）；满充专用，resources.md 已于 2026-08-04 同步 |
| **Damage Resolution (#12)** | 出 | 光束 65 以 DIRECT、终点爆炸 50(中心)以 EXPLOSION 调 `take_damage()`；光束 `feedback_profile=FEEDBACK_PROFILE_LASER_BEAM(4)`（新增枚举）；爆炸走 F-7 衰减；`instigator=玩家根节点`正确判友军；`hit_position=enemy.global_position` |
| **Armor Counter / Duang (#4)** | 入 | Duang 成功 +70 能量是激光主要充能来源；激光销毁橙弹（清除）、Duang 反弹橙弹（转化+产能）是不同动词；激光不能被弹反，终点爆炸可被 Duang 无敌挡 |
| **Primary Weapon (#2)** | 入 | 主炮是持续伤害，激光是爆发/AoE；**主炮击杀产能、激光击杀不产能**，强制主炮/Duang/冲撞仍是推进手段；两者互补不互斥。#2 尚无 GDD，接口暂定 |
| **Explosions (#5)** | 出 | 激光引爆段内油桶并在终点产生爆炸；#5 唯一负责爆炸空间查询/遮挡/连锁；**#5 须接受激光传入的 `action_id` 并为终点爆炸独立分配/注入 `batch_id`（不与光束 DIRECT 共批）**；连锁衰减由 #5 拥有 |
| **Enemy AI (#11)** | 出 | 敌人被光束锁定/预热时可有反应（待 #11 定义）；激光摧毁普通炮弹 |
| **Tank Movement (#1)** | 入 | 发射不锁移动；起点为炮塔口，方向为炮塔朝向 |
| **VFX (#24)/Audio (#23)** | 出 | 冷蓝光束 0.22s、150ms 渐入、终点爆炸、充能就绪辉光/嗡鸣 |
| **HUD (#18)** | 出 | 能量条、100 阈值标记、"LASER READY"提示、充能动效 |
| **Local Co-op (#7)** | 出 | 每玩家独立能量；光束对友军=0 伤害；视觉可穿过队友 |
| **Config (#26)** | 入 | 所有数值外部化 |

### Public Interface（组件契约）

激光实现为挂载在玩家坦克下的 `LaserWeaponComponent`（Node2D，架构由 ADR-0011 冻结）。公开接口：

```gdscript
signal laser_fired(fire_origin: Vector2, beam_end: Vector2, action_id: int)
signal insufficient_energy(player_id: int, current: int, required: int)
signal endpoint_explosion_triggered(position: Vector2, batch_id: int)
signal laser_ready_changed(player_id: int, is_ready: bool)

func can_fire() -> bool
func get_state() -> LaserState               # CHARGING/READY/FIRING
func get_last_action_id() -> int             # 测试/反馈用
func get_beam_remaining_frames() -> int       # 物理帧计数，非墙钟
```

- 输入在 `_unhandled_input` 锁存（输入相位，先于所有 `_physics_process`，与 `process_physics_priority` 无关）；发射束在 `_physics_process(process_physics_priority=0)` 原子执行。组件唯一的 `process_physics_priority=0`（不存在 -50 输入优先级——那是 InputReader 节点的优先级，不是激光组件）。
- 物理查询通过可注入的 `PhysicsQueryWrapper`（production 调 `intersect_shape`/射线；测试注入预设命中），以支持 GUT 确定性测试。
- 光束视觉为独立一次性场景 `LaserBeamEffect.tscn`（world-parented，非玩家子节点），以物理帧计数存活 0.22s 后 `queue_free()`；玩家死亡/切关不撕裂。

## Formulas

### D.1 光束段几何（beam_segment）

发射瞬间沿炮塔瞄准方向确定光束段 `[起点, 终点]`：

```
wall_hit = raycast(fire_origin, fire_origin + aim_dir * LASER_MAX_RANGE, mask=WALLS, exclude=self)
beam_end  = wall_hit.position if wall_hit else fire_origin + aim_dir * LASER_MAX_RANGE
beam_axis = segment(fire_origin, beam_end)
capsule_radius = LASER_WIDTH / 2          # = 13px
beam_length   = distance(fire_origin, beam_end)
```

**Variables:**

| 变量 | 符号 | 类型 | 范围 | 说明 |
|---|---|---|---|---|
| 发射起点 | `fire_origin` | Vector2 | 世界坐标 | 炮塔口世界坐标，方向锁定瞬间取值 |
| 瞄准方向 | `aim_dir` | Vector2 | 单位向量 | 发射帧炮塔朝向（来自 Input 的 `mouse_aim_direction` F-3 / `aim_stick_deadzone_direction` F-5） |
| 最大射程 | `LASER_MAX_RANGE` | float | 1500 px | 无墙遮挡时的光束长度 |
| 光束宽度 | `LASER_WIDTH` | float | 26 px | 胶囊总直径 |
| 胶囊半径 | `capsule_radius` | float | 13 px | = LASER_WIDTH/2 |
| 光束终点 | `beam_end` | Vector2 | 世界坐标 | 墙命中点或最大射程点 |
| 光束长度 | `beam_length` | float | 0–1500 px | 起点贴墙时可≈0 |

**Output Range:** 光束长度 0–1500px。起点贴墙时 `beam_length≈0`，不产生有效光束（见 E 节边界）。
**Example:** 起点 (400,300)、向右、墙在 x=1000 → 终点 (1000,300)、长度 600px、半径 13px。

### D.2 光束命中查询（beam_hit_query）

沿 `beam_axis` 做一次**胶囊物理查询**（`CapsuleShape2D`，radius = `capsule_radius` = 13px，height = `beam_length`，旋转至炮塔瞄准方向并平移到光束段中央，`PhysicsDirectSpaceState2D.intersect_shape`），查询敌人、可破坏物、敌弹三层。胶囊的圆角端点与视觉光束一致。**由 ADR-0011 冻结**：Godot 4.6 中 `Shape2D.margin` 是接触分离 epsilon 而非形状膨胀，`SegmentShape2D`+margin 不会产生厚度（2026-08-05 复审修正了此前的错误方案）；若实现前的 4.6.3 spike 发现极端长宽比（1500×26，约 58:1）胶囊有 broadphase 精度问题，回退到原型已验证的手动点到线段距离检测（`prototypes/feel-loop-concept/scripts/main.gd:389-398`），两种方案对 AC 等价并由 `PhysicsQueryWrapper` 对测试隐藏。

```
query = PhysicsShapeQueryParameters2D.new()
shape = CapsuleShape2D.new()
shape.radius = capsule_radius                   # 13px = LASER_WIDTH/2
shape.height = max(beam_length, EPSILON)        # 胶囊直段长度；圆角端帽各延伸 radius
segment_center = (fire_origin + beam_end) * 0.5
query.shape = shape
# CapsuleShape2D 默认高沿本地 +Y；水平光束沿 +X，旋转 aim_dir.angle() 后居中到段中央。
# 4.6.3 spike 须确认是否需要额外 PI/2 偏移（见 ADR-0011 Engine Compatibility）。
query.transform = Transform2D(aim_dir.angle(), segment_center)
query.collision_mask = ENEMIES | PROJECTILES | EXPLOSIVES
query.exclude = [player.get_rid()] + muzzle_area_rids  # Array[RID]，含炮口 Area2D（如有）
query.collide_with_areas = true                # 敌弹/油桶可能在 Area2D 层
hits = space_state.intersect_shape(query)

enemies      = unique(collider of hits where is_enemy and is_alive())  # 按 instance_id 去重
projectiles  = unique(collider of hits where is_projectile)
barrels      = unique(collider of hits where is_explosive)
```

> **Dying 过滤**：Dying 敌人仍留在 ENEMIES 碰撞层（Damage Resolution CR-7 状态机），**在代码中按 `is_alive()` 过滤**（非碰撞层过滤）；Dead 敌人已禁用碰撞不会被查到。

**Variables:**

| 变量 | 符号 | 类型 | 范围 | 说明 |
|---|---|---|---|---|
| 命中敌人 | `enemies` | Array | 0–∞ | 按 instance_id 去重，每敌恰好受伤一次 |
| 命中弹体 | `projectiles` | Array | 0–∞ | 胶囊内所有敌弹 |
| 命中油桶 | `barrels` | Array | 0–∞ | 胶囊内所有爆炸物 |
| 光束批次 ID | `batch_id` | int | -1 | 光束 DIRECT 伤害固定 `batch_id=-1`（非爆炸批次）；终点爆炸由 Explosions #5 独立分配 batch_id；整次发射共享一个 `action_id` |

**规则：**
- 线段查询不保证返回顺序；本系统不需要"近敌先伤"，所有敌人在同一物理帧内同时结算。
- **Dying 敌人**在代码中按 `is_alive()` 过滤（Dead 已无碰撞），不进入伤害结算（沿用 Damage Resolution #12 状态机）。
- 友军（双人另一玩家）**不在此层排除**：查询会返回队友，但由 D.3 的 F-8 以 `is_friendly` 归零伤害并触发钢银 Tier C，保证视觉光束穿过队友（C 节契约）。
- **批次**：光束 DIRECT 命中以 `batch_id = -1` 提交（非爆炸批次），避免 Resources 错发连锁爆炸奖励；同一次发射共享一个 `action_id`。
- **胶囊边界**：命中判定以胶囊（13px 半径，圆角端帽）为准，敌人碰撞形状与胶囊重叠即命中（≤13px 轴距为典型情形，AC-12b 通过 `PhysicsQueryWrapper` 验证，不依赖 Godot 形状 margin 语义）。

**Output Range:** 命中数量无上限（无限穿透）。
**Example:** 光束穿过 3 敌 + 2 普通弹 + 1 油桶，其中 1 敌 Dying → `enemies=2, projectiles=2, barrels=1`。

### D.3 光束伤害（beam_damage）

> **设计决策：激光整条不吃弱点。** 激光是"清场线"而非"精准武器"，固定全额伤害；弱点瞄准的技巧表达归属主炮与 Duang 反弹弹。这保证粗光束下伤害确定、无"时灵时不灵"的弱点判定，也强化激光"冷静、稳定、强大"的手感。

对 `enemies` 中每个敌人提交一次 DIRECT 伤害：

```
final_dmg = final_damage_calculation(   # 注册表 F-8
    base_damage      = BEAM_DMG,        # = 65
    is_weakpoint     = false,           # 激光不吃弱点
    explosion_factor = 1.0,             # DIRECT，无距离衰减
    is_invulnerable  = enemy.is_invulnerable(),
    is_friendly      = enemy.is_friendly_to(player),
    self_damage      = false,
    damage_type      = DIRECT
)
enemy.take_damage(
    final_dmg,
    instigator              = player,            # 玩家根节点（在 "player" 组），非激光组件
    source                  = self,
    damage_type             = DamageType.DIRECT,
    hit_position            = enemy.global_position,   # Node2D 无 center 属性
    is_weakpoint            = false,
    knockback_override      = -1.0,
    hit_normal              = Vector2.ZERO,
    weapon_type             = WEAPON_LASER,
    action_id               = action_id,        # 整次发射共享
    batch_id                = -1,                # 光束 DIRECT = 非爆炸批次
    feedback_profile        = DamageEvent.FEEDBACK_PROFILE_LASER_BEAM,  # = 4（新增，见 Damage Resolution）
)
```

> **命中位置**：默认用 `enemy.global_position`；实现可用光束轴到敌人中心的最近点作为 `hit_position`，以获得更准的伤害数字/击退方向，但不影响伤害值。
> **激光击杀不产能**：上述事件的 `feedback_profile == LASER_BEAM`，Resources #13 据此过滤，不发放能量、不计连击（Core Rule 7）。

**Variables:**

| 变量 | 符号 | 类型 | 范围 | 说明 |
|---|---|---|---|---|
| 光束伤害 | `BEAM_DMG` | int | 65 | 每敌固定基础伤害 |
| 弱点倍率 | — | — | 不适用 | 激光恒为 `is_weakpoint=false`，`WEAKPOINT_MULTIPLIER` 不生效 |
| 最终伤害 | `final_dmg` | int | 0–999 | 经 F-8：非无敌非友军 = 65；无敌/友军 = 0 |
| 反馈档位 | `feedback_profile` | int | `FEEDBACK_PROFILE_LASER_BEAM = 4` | Damage Resolution 新增枚举值（0=CANNON,1=RAM,2=EXPLOSION,3=ENVIRONMENT,4=LASER_BEAM），供 VFX/Audio 区分激光命中反馈（冷色、无 hit-stop），并被 Resources 用于过滤激光击杀 |

**Output Range:** 0（无敌/友军）或 65（正常命中）。激光本身不可被弹反（hitscan 无飞行时间）。
**Example:** 普通敌 65；Dash 无敌敌 0 + Tier C；双人队友 0 + 钢银 Tier C；精英/Boss 同样 65（无弱点翻倍）。

### D.4 弹体与油桶交互（beam_interaction）

```
for p in projectiles:
    if p.parriable:        # 普通可弹反炮弹（橙色）
        p.destroy()        # 激光清弹
    else:                  # 不可弹反重弹（紫色）
        pass               # 穿过，不受影响
for b in barrels:
    # 连锁/衰减/生命周期归 Explosions #5；透传 action_id；爆炸批次由 #5 分配（非激光光束 batch）。
    # feedback_profile_override=LASER_BEAM：#5 必须把该 profile 传播到本次爆炸及其全部连锁击杀，
    # 使 Resources 按 Core Rule 7 过滤——激光直接引爆的油桶连锁击杀同样不产能、不计连击
    # （2026-08-05 复审修复：此前只传 action_id，爆炸 DamageEvent 会是 EXPLOSION profile，
    #  导致激光→桶杀→返能→激光的正反馈循环重新打开）。
    b.trigger_explosion(instigator=player, action_id=action_id,
                        feedback_profile_override=FEEDBACK_PROFILE_LASER_BEAM)
```

**Variables:**

| 变量 | 符号 | 类型 | 范围 | 说明 |
|---|---|---|---|---|
| 可弹反标记 | `p.parriable` | bool | true/false | 由 Enemy AI #11 在弹体上设置（Duang GDD CR-7 硬约束） |

**规则：** 普通弹销毁不反弹（激光不是 Duang，不把炮弹转火，只清除）；油桶引爆后的连锁、衰减、生命周期全部由 Explosions #5 拥有，激光只负责触发命中的那一批。

**Example:** 命中 2 橙弹 → 均销毁；1 紫弹 → 穿过继续飞；1 油桶 → 立即引爆。

### D.5 终点爆炸（endpoint_explosion）

在 `beam_end` 产生一次 EXPLOSION 伤害。激光组件**不自己做爆炸空间查询**：调用 Explosions #5 触发爆炸，由 #5 唯一负责 `intersect_shape`、墙体遮挡、外圈涟漪，并把距离系数/`action_id`/`batch_id` 透传进 `take_damage()`（Damage Resolution 爆炸查询所有权契约）。衰减**直接引用注册表 `explosion_distance_attenuation`（F-7）**，不重造公式：

```
# 由 Explosions #5 执行：
inner_radius = ENDPOINT_RADIUS * EXPLOSION_INNER_RATIO   # 200 * 0.8 = 160px
damage = explosion_distance_attenuation(
    base_damage      = ENDPOINT_DMG,     # = 50
    distance         = dist(target, beam_end),
    explosion_radius = ENDPOINT_RADIUS, # = 200
    inner_ratio      = EXPLOSION_INNER_RATIO)
# 再经 F-8 结算，damage_type=EXPLOSION；self_damage=false（玩家对自己归零）
```

> **批次契约**：终点爆炸由 Explosions #5 分配**自己的 `batch_id`**（#5 须接受激光传入的 `action_id` 与一个"使用外部批次"的注入参数/`override_batch_id`，使终点爆炸独立成批、不与光束 DIRECT 伤害共批）。这样该爆炸击杀的敌人正确获得连锁爆炸 +5/杀，而光束穿透击杀不会被错发该奖励。
>
> **能量归属契约（2026-08-05 复审新增）**：终点爆炸虽然是独立 `batch_id`，但其全部击杀的 `feedback_profile` 必须是 `LASER_BEAM`（由 #5 接受激光传入的 `feedback_profile_override=LASER_BEAM` 并传播到整链），Resources 据此**不发放任何能量（含连锁爆炸 +5/杀）、不计连击、不发助攻**。`batch_id` 独立的意义是把光束穿透击杀与终点爆炸击杀在爆炸批次逻辑上分开（光束一线穿 3 敌不应被算作"一次爆炸批次"），但两者产能都被 Core Rule 7 过滤——产能判定看 `feedback_profile`，不看 `batch_id`。Explosions #5 GDD 编写时必须固化这两个契约（`override_batch_id` + `feedback_profile_override`）。
> **贴墙**：若 `beam_length ≈ 0`，激光根本不调用 Explosions #5（不生成终点爆炸实体，见 Core Rule 5.2）。

**Variables:**

| 变量 | 符号 | 类型 | 范围 | 说明 |
|---|---|---|---|---|
| 终点中心伤害 | `ENDPOINT_DMG` | int | 50 | 爆炸中心满伤 |
| 终点半径 | `ENDPOINT_RADIUS` | float | 200 px | 总爆炸半径 |
| 内圈比例 | `EXPLOSION_INNER_RATIO` | float | 0.8 | 注册表常量（160px 内圈，160–200px 外圈仅涟漪） |

**Output Range:** 距离 0→50；80px→25；160px 内边缘→距离系数 0 但内圈保底 1；161px（内圈 + 1px epsilon）仍为 1；≥162px→0（外圈视觉涟漪）。玩家本人在任何距离都受 0 伤害（C 节 MVP 决策：自伤关闭）。
**Example:** 敌人贴终点 50 伤；半程 80px 处 25 伤；160px 处 1 伤；161px 处 1 伤（F-7 epsilon 容忍）；200px 处 0 伤+涟漪。

### D.6 资格与消耗（fire_eligibility）

单物理帧内**原子执行**：资格检查 → 消耗 → 结算。输入边缘在 `_unhandled_input` 锁存，整束在 `_physics_process(priority=0)` 执行（ADR-0007），保证 Resources 在同帧 `+1000` 优先级见到扣除。消耗失败则不发射、无副作用。

```
# _unhandled_input:
if event.is_action_pressed("laser_fire"): fire_latch = true

# _physics_process(0):
if not fire_latch: return
fire_latch = false
var pid: int = player.player_index            # 稳定玩家槽位，不是 Node
if resources.get_current_energy(pid) < LASER_FIRE_COST:   # = 100
    emit_signal("insufficient_energy", pid, resources.get_current_energy(pid), LASER_FIRE_COST)
    return INSUFFICIENT_ENERGY
if not resources.try_consume_energy(pid, LASER_FIRE_COST):
    return CONSUME_FAILED        # try_consume 内部二次校验；理论罕见
action_id = CombatEventBus.allocate_action_id()   # 整次发射一个
execute_laser_bundle(action_id)  # D.1→D.5 在同一物理帧完成
emit_signal("laser_fired", fire_origin, beam_end, action_id)
return FIRED
```

**Variables:**

| 变量 | 符号 | 类型 | 范围 | 说明 |
|---|---|---|---|---|
| 激光消耗 | `LASER_FIRE_COST` | int | 100 | 满充专用，= Resources 的 `charged_weapon_full_cost` |
| 当前能量 | `current_energy` | int | 0–150 | 含溢出（Resources 允许到 150） |

**Output Range:**
- `current_energy ≥ 100`：扣 100，发射；剩余 `current_energy − 100`（如 140→40）。
- `current_energy < 100`：不扣、不发，播放"未充满"提示。
- 能量在 100–150 溢出区间也可发射，扣 100 后保留溢出余额。

**Example:** 100→0 发射；99→99 不发射；140→40 发射。

### D.7 发射节奏分析（time_to_laser，分析结论，非运行时公式）

能量数值由 Resources #13 / Armor Counter #4 拥有，此处仅引用并分析节奏。**关键规则（Core Rule 7）：激光自身造成的击杀/伤害不产能、不计连击**——产能只来自主炮、Duang、冲撞。这保证激光是纯粹的"兑现/泄压"，不会自我喂能。

**典型到激光路径（开局初始 20 能量）：**

| 路线 | 动作序列（从初始 20 起算绝对能量） | 能量逐拍 | 估计耗时 |
|---|---|---|---|
| 高玩：免费弹反+双杀连击 | 免费 stock 弹反(+70) → 普通主炮击杀(+10) → 2.5s 内第二杀(+10×1.2=12) | 90→100→112（溢出） | ~5s |
| 高玩：冲撞攒能→付费弹反 | DashRam 冲撞击杀(+30) → 付费弹反成功(−30+70=净+40) → 普通主炮击杀(+10) | 50→90→100 | 5–7s |
| 标准：免费弹反补一杀 | 免费 stock 弹反(+70) → 任意主炮击杀(普通+10 / 弱点+20 / 冲撞+30) | 90→100(普通杀) / 110(弱点，溢出) / 120(冲撞，溢出) | 5–8s |
| 普通：主炮为主 | 连续主炮击杀（基础 10/20，连击 1.0/1.2/1.5/2.0×） | 从 20 起约 6 杀到 100 | 8–12s |
| 极限：单按多弹反 | 一次 Duang 反弹 4 发（首发 +70，每多一发 +10，封顶 100） | 从任意起点到 ≥100 | 2–3s（高风险/依赖多弹同屏） |

> 注：付费弹反按下即扣 30 能量，初始 20 不足以起手付费弹反（`try_consume_energy(30)` 必失败，见 AC-Res-14）；上表"冲撞攒能→付费弹反"路线先用一次冲撞击杀攒到 50。近距击杀与弱点击杀按 Resources 优先级**只取最高奖励 +20，不叠加**。

> 注：免费 stock 弹反 +70 后从初始 20 到 90，**只需再补 10 能量（一个普通主炮击杀）即满**，不是"补 30"。5–6s 一发是激进节奏，通过 5s stock 充能与击杀耗时共同约束；激光本身不产能，打断了"激光清场→立刻又满"的短路。

**激光频率（每分钟，目标）：** 顶级高玩 10–12 发、熟练 7.5–10 发、普通 5–7.5 发、新手 3–5 发。熟练玩家约 6–8 秒/发。

**退化策略检查：**
- 只弹反不击杀：免费 stock 给 70 到 90，仍需一个主炮击杀补 10。纯付费弹反在成功率 s 下的**净 EV** = s×(+40) + (1−s)×(−30)，令其为 0 得 **s = 30/70 ≈ 42.86%**（净 EV 盈亏平衡点）；s=30% 时净 EV = 0.3×40 + 0.7×(−30) = **−9/次**（负期望，无法无限刷）。Armor Counter #4 D.6 的 30% 是**毛收入**平衡点（s×70 = (1−s)×30，忽略成功也要付 30 成本），与净 EV 平衡点定义不同——两份文档此前混用，已于 2026-08-05 复审澄清。
- 只冲撞/只贴脸：效率低于弹反+主炮击杀组合，属被鼓励的进攻玩法而非退化。
- 只炸桶：激光可引爆油桶，但**激光直接引爆的油桶及其全部连锁击杀**都由 Explosions #5 传播 `feedback_profile=LASER_BEAM`（见 D.4/D.5 契约），Resources 据此不产能、不计连击、不发助攻——避免"激光炸桶→桶杀→返能→激光"绕过 Core Rule 7。这是硬契约，不靠 instigator 归属推断。
- 囤积满能量：战斗中基础 100 不衰减，但溢出 100–150 以 20/s 快衰（即使在战斗中），脱战 6s 后基础能量每秒衰减 8%；足以驱动"满了就放"而不过度惩罚。
- 双人助攻：各获队友**非激光**击杀的 30%（助攻比例 `ASSIST_ENERGY_RATIO=0.3`），总能量产出提升接近 30%（不是此前文案所称的 15–20%），激光频率相应温和提升；激光击杀不产生助攻能量。

**满充专用 vs 旧分级模型：** 采用满充专用（OQ-4 已于 2026-08-04 解决）——决策清晰、每发都是统一大招时刻、平衡杠杆单一（一个成本值）、归零重攒符合"装弹→击发"的武器直觉。主动权在"何时释放/把敌人引到线上"的时机决策，不在档位选择。旧的 20–100 分级模型已从 resources.md 移除。

**应注册为跨系统常量（Phase 5 写入 entities.yaml）：** `laser_max_range=1500`、`laser_width=26`、`laser_beam_damage=65`、`laser_endpoint_damage=50`、`laser_endpoint_radius=200`、`laser_fire_cost=100`、`laser_beam_visual_duration=0.22`（以上 7 个已注册），以及 `laser_peak_brightness_ratio=0.65`、`laser_fade_in_duration=0.15`、`laser_ready_glow_intensity=1.0`（VFX/Audio GDD 引用，已注册），以及 2026-08-05 复审新增的 `laser_muzzle_wall_threshold_px=4`（贴墙判定阈值，AC-08 引用）与 `explosion_boundary_epsilon_px=1.0`（F-7 边界容忍，AC-21b 引用）。

## Edge Cases

- **If 按下时能量 < 100**: 不发射、不扣能量，播放"未充满"提示（HUD 短提示 + 炮管轻微拒绝反馈）。
- **If 按下时能量恰好 = 100**: 正常发射并扣 100 至 0（边界包含）。
- **If 按下时能量在溢出区间（101–150）**: 正常发射扣 100，保留余额（如 140→40）；溢出衰减在发射后继续对余额生效。
- **If 资格检查通过但 `try_consume_energy(100)` 返回 false（理论并发/边界）**: 中止发射，无任何伤害/视觉副作用，记录结构化警告。先查后扣在同一物理帧内，正常不会发生。
- **If 发射瞬间炮塔口贴墙（光束长度 < `LASER_MUZZLE_WALL_THRESHOLD_PX`=4px）**: 终点≈起点，**不执行敌人/油桶/弹体查询、不调用 Explosions #5、不生成终点爆炸实体**；能量照常扣 100；视觉光束退化为炮口闪光（AC-08）。避免贴墙误触发出大爆炸。阈值为已注册常量（可调 2–10px）。
- **If 光束段内没有任何敌人**: 光束仍正常发射、扣能量、播视觉；胶囊内油桶照常引爆、普通弹照常清除；终点爆炸照常发生。激光的清弹/引爆/终点 AoE 价值不依赖敌人数量。
- **If 光束段边界上的敌人（碰撞形状距光束轴恰好 = 13px，胶囊半径）**: 视为命中（胶囊重叠即命中；具体边界由 ADR-0011 的查询方案决定，AC-12b 通过 `PhysicsQueryWrapper` 验证，不依赖 Godot `margin` 语义）。
- **If 同一敌人既在光束段内又在终点爆炸半径内**: 受到**两次独立伤害**——光束 65（DIRECT，batch_id=-1）+ 终点爆炸衰减伤害（EXPLOSION，独立 batch_id），分别经 F-8 结算、分别可触发各自反馈。这是把敌人引到光束终点的技术奖励，不是 bug。
- **If 敌人在墙后**: 墙射线在墙处截断光束，墙后敌人不被光束命中；终点爆炸在墙命中点产生，能否伤及墙侧敌人由 Explosions #5 的遮挡规则决定（沿用 Damage Resolution 的隔墙判定）。
- **If 激光击杀敌人**: 该击杀通过 `feedback_profile=LASER_BEAM` 标识，Resources #13 **不发放任何能量、不计入连击**（Core Rule 7）；激光直接引爆的油桶连锁击杀同样不产能。击杀的死亡反馈（爆炸/碎片/慢镜头）照常，由 Damage Resolution 拥有。
- **If 终点爆炸击杀 ≥2 敌人**: 这些击杀属于爆炸独立 batch_id，但 `feedback_profile=LASER_BEAM`（由 Explosions #5 传播），Resources 按 Core Rule 7 **不发放任何能量（含连锁 +5/杀）、不计连击**。`batch_id` 独立只用于正确区分"光束穿透"与"终点爆炸"两个批次，不影响产能过滤。
- **If 胶囊内有已死亡/Dying 敌人**: 过滤，不造成伤害、不触发反馈（沿用 Damage Resolution 三态）。
- **If 胶囊内是无敌敌人（Dash/受击/Duang 无敌帧）**: 光束伤害 = 0，触发对应 Tier C 格挡反馈（蓝色/橙色/金色/钢银），不扣血但光束视觉穿过。
- **If 胶囊内是队友（双人另一玩家）**: 光束伤害 = 0，触发钢银 Tier C 友军反馈，光束视觉正常穿过；终点爆炸同样对队友 0 伤害。
- **If 胶囊内有普通可弹反炮弹（橙）**: 立即销毁（激光清弹）；不反弹、不转火。
- **If 胶囊内有不可弹反重弹（紫）**: 激光穿过，重弹继续飞行、不受影响——这是"激光不能清一切"的克制，与 Duang 不能反重弹一致。
- **If 胶囊内油桶被引爆**: 立刻触发爆炸，连锁/衰减/油桶生命周期全部由 Explosions #5 处理；激光只负责触发命中的这一批，不递归计算连锁。
- **If 激光发射帧玩家正在移动/被击退/受击硬直中**: 只要输入被 `_unhandled_input` 接收且能量足够，下一 `_physics_process` 即发射（硬直不吞输入缓冲）；发射瞬间方向锁定为当前炮塔朝向，发射后玩家照常移动/转向，不锁控制。
- **If 激光与 Duang 在同一帧交互**: 激光是 hitscan、无飞行物，**不能被弹反**；但激光的终点爆炸是 AoE，若玩家在其 200px 半径内且处于 Duang 无敌帧，爆炸伤害 = 0 并触发金色 Tier C。
- **If 两名玩家同时发射激光且光束交叉**: 两道光束彼此穿过、互不影响；各自结算自己段内的敌人/油桶/弹体；同一敌人可能被两道激光同时命中（各 65，全额叠加）。两道激光的击杀都不产能（Core Rule 7），故无助攻能量。
- **If 玩家死亡与激光发射在同一帧**: 输入锁存于 input 相位、发射束执行于 `_physics_process(0)`。若该物理帧玩家在发射束执行前已死亡（伤害结算优先级早于 0），则不发射、能量不扣；若发射束先执行则照常结算（instigator 仍为该玩家，死亡不回收已提交伤害，助攻/连杀归属有效）。帧序遵循 ADR-0007（见 AC-05b）。
- **If 一个体积很大的敌人/Boss 被光束穿过**: 该敌人仅受伤一次（胶囊去重以 instance_id 为键），不因体型大而多段命中。
- **If 胶囊内敌人数量极多（同屏大规模）**: 无伤害次数上限，但全部在同一物理帧一次查询+一次批处理结算；性能由 VFX/爆炸的预算约束（命中反馈音效有并发上限，见 Damage Resolution `max_concurrent_hit_sounds=6`），光束伤害本身不做数量截断。
- **If 激光命中敌人弱点标记**: `is_weakpoint` 恒为 false，固定 65 伤害，不翻倍（D.3 决策）。
- **If 发射后 0.22s 视觉光束仍在屏幕上**: 视觉仅为表现，伤害已在发射帧一次性结算完毕；视觉持续期间穿过的新敌人/弹体**不受伤、不被清除**。

## Dependencies

### 上游依赖（本系统依赖它们）

| 系统 | 硬度 | 数据接口 |
|---|---|---|
| **Resources (#13)** | 硬 | 释放前查 `get_current_energy(player_id)≥100`；释放调 `try_consume_energy(player_id,100)`（`player_id` 为稳定槽位 int，不是 Node）。满充专用 `charged_weapon_full_cost=100`（分级模型已于 2026-08-04 删除）。**Resources 按 `feedback_profile=LASER_BEAM` 过滤激光事件，激光击杀不产能、不计连击。** |
| **Damage Resolution (#12)** | 硬 | 光束 65 以 DIRECT（`batch_id=-1`）、终点爆炸以 EXPLOSION（独立 batch）调 `take_damage()`，`feedback_profile=FEEDBACK_PROFILE_LASER_BEAM(4)`（本次新增枚举）、`hit_position=enemy.global_position`；F-7/F-8 结算友军=0、自伤=0、无敌帧格挡。 |
| **Tank Movement (#1)** | 硬 | 读取炮塔口世界坐标与炮塔朝向（发射起点/方向）；发射不锁移动/瞄准；`instigator=玩家根节点` 从玩家节点取（在 `"player"` 组、带 `player_index`）。 |
| **Input (#25)** | 硬 | 充能键（键鼠默认右键、手柄默认 RT/R2）边缘触发，`_unhandled_input` 锁存；瞄准方向来自 F-3 `mouse_aim_direction` / F-5 `aim_stick_deadzone_direction`；输入缓冲 F-6；可重映射。 |
| **Primary Weapon (#2)** | 软 | 主炮持续伤害产能、激光爆发不产能，互补不互斥；主炮击杀给激光充能（经 Resources）。**#2 尚无 GDD，接口暂定。** |
| **Armor Counter / Duang (#4)** | 软 | Duang 成功 +70 是激光主要加速来源；监听 `armor_counter_succeeded`（仅作节奏参考，能量实际由 Resources 发放）；激光销毁橙弹、Duang 反弹橙弹，动词不同。 |
| **Enemy AI (#11)** | 软 | 敌弹必须有 `parriable: bool`，激光据此销毁普通弹（true）、穿过重弹（false）。 |
| **Config (#26)** | 硬 | 所有数值（射程/宽度/伤害/消耗/视觉时长/VFX 目标上限）外部化到 `charged_weapon.tres`。 |
| **ADR-0004 (CombatEventBus)** | 硬 | 激光组件调 `allocate_action_id()` 一次，整次发射（光束 + 终点爆炸）共享 `action_id`；光束 `batch_id=-1`、终点爆炸独立批次。 |
| **ADR-0011 (Laser Weapon Component)** | 硬 | 冻结组件节点结构、`process_physics_priority=0`（输入在 `_unhandled_input` 锁存，非 -50）、**CapsuleShape2D 命中查询（手动点到线段距离为 fallback）**、独立 `LaserBeamEffect` 视觉场景、`PhysicsQueryWrapper` 测试缝。已 Accepted（2026-08-05）。 |

### 下游依赖（它们依赖本系统）

| 系统 | 硬度 | 数据接口 |
|---|---|---|
| **Upgrades (#6)** | 软 | 强化可修改激光行为（增伤/减耗/增宽/附加效果），经 Modifier 管线；本系统预留 modifier 插槽。 |
| **Explosions (#5)** | 硬 | 激光触发胶囊内油桶爆炸并在终点产生爆炸；爆炸查询/连锁/衰减由 #5 拥有。#5 必须接受激光传入的 `action_id`、独立 `override_batch_id`，以及 `feedback_profile_override=LASER_BEAM` 并向整链（含连锁击杀）传播，确保激光引发的爆炸不产能。 |
| **VFX (#24) / Audio (#23)** | 硬 | 订阅激光发射/命中/未充满事件，播放冷蓝光束、终点爆炸、就绪辉光/嗡鸣。 |
| **HUD (#18)** | 硬 | 显示能量条与 100 阈值、"LASER READY"、未充满提示。 |
| **Local Co-op (#7)** | 软 | 每玩家独立能量；instigator 归属保证光束对队友=0 伤害。 |

### 双向一致性检查

- **Resources (#13)**：满充专用 `charged_weapon_full_cost=100` 一致 ✅（分级模型已于 2026-08-04 删除）。Resources 已按 `feedback_profile=LASER_BEAM` 过滤激光击杀（CR-1 / AC-Res-27），不发能量/不计连击/不发助攻（Core Rule 7）✅。
- **Duang (#4)**：+70 能量契约一致 ✅；"激光不能被弹反、终点爆炸可被 Duang 无敌挡"一致 ✅；激光销毁橙弹 vs Duang 反弹橙弹是不同动词，不冲突 ✅。
- **Damage Resolution (#12)**：自伤关闭、友军=0、爆炸衰减 F-7 一致 ✅。本次修订已在 Damage Resolution 的 `DamageEvent.feedback_profile` 枚举新增 `4=LASER_BEAM`（原为 0–3）；注意反馈**档位**（TIER_A/B/C/D）仍为 4，`damage_feedback_tiers` 常量不变（4 档 ≠ 5 个 profile）。
- **Explosions (#5，未编写)**：终点爆炸的 `action_id` 透传、`batch_id` 独立分配/`override_batch_id` 注入、以及 `feedback_profile_override=LASER_BEAM` 整链传播契约必须在 #5 GDD 中固化（见 D.4/D.5）。
- **Damage Resolution hit-stop 豁免**：本次修订在 #12 CR-3 step 9 增加 `feedback_profile=LASER_BEAM` 豁免全局/局部 hit-stop，使 AC-Charged-30（`time_scale` 恒为 1.0）成立 ✅。
- **systems-index.md**：#3 审查通过后更新为 "Approved"。

## Tuning Knobs

所有数值通过 Config (#26) 外部化（`config/charged_weapon.tres`，自定义 Resource 类型）。编辑器/Debug 支持受控热重载；Release 启动时只读加载。

| 旋钮 | 符号 | 默认 | 安全范围 | 影响 | 过高风险 | 过低风险 |
|---|---|---|---|---|---|---|
| 最大射程 | `laser_max_range` | 1500 px | 800–2500 | 光束能切多远 | 横贯全屏、穿墙线太强、构图无取舍 | 打不到远处、清场线太短 |
| 光束宽度 | `laser_width` | 26 px | 12–48 | 胶囊命中直径 | 粗到无脑扫一片、无需瞄准 | 细到很难命中、挫败 |
| 光束伤害 | `laser_beam_damage` | 65 | 30–120 | 每敌固定伤害 | 一线秒 Boss、清场过强 | 激光不如主炮、不值得攒 |
| 终点爆炸伤害 | `laser_endpoint_damage` | 50 | 20–100 | 终点中心满伤 | 双倍伤害（线+爆）秒群 | 终点无存在感、不构成构图奖励 |
| 终点爆炸半径 | `laser_endpoint_radius` | 200 px | 100–350 | 终点 AoE 范围 | 全屏爆炸、激光=免费大招 | 引爆/收尾价值弱 |
| 发射消耗 | `laser_fire_cost` | 100 | 100–150 | 满充阈值（必须 ≥ `base_energy_cap=100` 且 ≤ 溢出上限 150，否则要么低于满充违背满充专用、要么永远无法发射） | 激光过频、失去大招感 | 攒太久、高频小大招变绝招 |
| 视觉光束停留 | `laser_beam_visual_duration` | 0.22 s | 0.1–0.5 | 光束视觉长度（不影响伤害帧） | 遮挡战场、拖泥带水 | 看不清、爽感不足 |
| 视觉渐入时长 | `laser_fade_in_duration` | 0.15 s | 0.05–0.3 | 光束亮起速度 | 失去"冷静持续"感、逼近瞬时闪光 | 无力、起势太慢 |
| 视觉相对亮度 | `laser_peak_brightness_ratio` | 0.65 | 0.4–0.9 | 相对 Duang 闪光的峰值亮度 | 抢 Duang 金色一闪的风头 | 激光看不见、存在感弱 |
| 就绪辉光强度 | `laser_ready_glow_intensity` | 1.0 | 0.3–2.0 | 能量满时炮管蓝辉光/嗡鸣强度 | 满屏蓝光干扰 | 玩家感知不到"就绪" |
| 贴墙判定阈值 | `laser_muzzle_wall_threshold_px` | 4 px | 2–10 | 光束长度低于此值视为炮口贴墙，不查询/不生成终爆、仍扣能量、退化为炮口闪光 | 阈值过大导致近距离正常开火被误判 | 阈值过小无法防贴墙误触大爆炸 |
| VFX 目标软上限 | `laser_max_vfx_targets` | 12 | 4–24 | 全部命中敌人受全额伤害，但仅距起点最近的 N 个播放完整命中火花/音效 | 粒子/音效过量掉帧 | 火花稀疏、命中反馈弱 |

**旋钮交互（调参注意）：**
- `laser_beam_damage` × `laser_endpoint_damage`：线上敌人吃 65（DIRECT，batch_id=-1），终点敌人再吃爆炸衰减（EXPLOSION，独立 batch_id）；把敌人引到终点可吃最高 65+50=115（玩家血量 100，但友军免伤，仅影响敌人/无 PvP）。把敌人引到终点是核心技巧，两者不要同时拉满。
- `laser_width` × `laser_max_range` 共同决定有效覆盖面积；同时调大等于降低瞄准要求，警惕"无脑扫"。
- `laser_fire_cost` 与 Resources 的能量来源（Duang +70、主炮/冲撞击杀 10–30、连击乘数；**激光击杀不产能**）共同决定 D.7 的激光频率；改成本要回到 D.7 验算"5–8 秒一发"是否仍成立。
- `laser_peak_brightness_ratio`(0.65)、`laser_fade_in_duration`(0.15s)、`laser_ready_glow_intensity`(1.0) 是为了不抢 Duang 风头而存在的跨系统硬约束，已注册到 `entities.yaml`；`laser_peak_brightness_ratio` 调过 0.8 需 art-director 复核。
- `laser_endpoint_radius` 与 `explosion_inner_ratio=0.8`（Damage Resolution）共同决定内圈伤害范围（=半径×0.8=160px；161px 经 1px epsilon 仍保底 1，≥162px 为 0）。
- VFX 目标软上限 `laser_max_vfx_targets`（建议默认 12）：所有命中敌人受全额伤害，但只有距光束起点最近的 N 个播放完整命中火花/音效，防止同屏大规模时粒子/音效爆炸（见 H.6）。

**与其他 GDD 旋钮的关系（不重复定义，指向真相源）：**
- 能量获取/衰减/连击/助攻旋钮 → Resources (#13) `resources.tres`。
- 爆炸衰减/内圈比例/击退 → Damage Resolution (#12) `damage.tres`。
- Duang 奖励 70/多反弹增量/免费 stock → Armor Counter (#4)。

## Visual/Audio Requirements

> 视觉锚点：高清像素重装烟火。**系统性权重约束（硬数值，不可违反）：激光的视觉/音频所有权重必须低于 Duang 金色一闪**——峰值亮度 = Duang 的 65%、震动幅度 = 40%、主音量低 4dB、**0ms hit-stop**、150ms 渐入。激光是"战果展示/冷静的强大/清场构图"，Duang 才是高潮（爆发、瞬时）。所有反馈遵循 art bible：清晰坦克轮廓、反馈优先于装饰、战场留痕迹、像素风无模糊滤镜。

### H.1 激光发射 VFX 时间轴（光束视觉 0.22s + 终点爆炸）

| 时刻 | 时长 | 效果 | 规格 | 优先级 |
|---|---|---|---|---|
| 持续态 | 能量=100 时 | 炮管就绪辉光 | `#1E5AFF`，4px 发光，2Hz 脉动，亮度=Duang 闪光的 25% | P1 |
| 0ms | 50ms | 炮口发射闪光 | `#6B9FFF`，18px 圆，Additive，亮度=Duang 闪光的 50%，≤3 draw call | P0 |
| 0–150ms | 150ms 渐入 | 光束本体渐显 | 12px 粗核心 + 4px 外发光，`#1E5AFF→#6B9FFF` 渐变，透明度 0%→100% | P0 |
| 150–220ms | 70ms 峰值 | 光束稳定持续 | 峰值亮度 = Duang 闪光的 65%（硬约束），无闪烁无脉动；总视觉时长由 `laser_beam_visual_duration` 控制 | P0 |
| 220ms | 短促收尾 | 光束淡出 | 透明度 100%→0，EaseOutQuad；纯视觉，伤害早已在发射帧结算 | P1 |
| 命中帧（每敌） | 80ms | 敌人命中火花 | 8px 蓝色火花环 `#6B9FFF`，每敌 ≤6 粒子，不遮挡敌人轮廓 | P1 |
| 命中帧（每橙弹） | 40ms | 清弹小火花 | 6px 小火花 `#6B9FFF`，每弹 2 粒子 | P2 |
| 终点 220ms | 200ms | 终点爆炸 | 200px 直径，`#1E5AFF→#6B9FFF→#FFF`，中心亮度=Duang 闪光的 55%，固定 16 蓝色碎片 | P0 |
| 终点 +50ms | 持续 | 终点焦痕 | 60px 蓝灰焦痕 `#4A6080`，40% 不透明度，留在战场 | P2 |

**P0 必须做对**：150ms 渐入节奏、峰值亮度严格 = Duang 的 65%、无 hit-stop、终点爆炸范围匹配 200px 伤害判定。

### H.2 激光发射音频（分层）

| 层 | 方向 | 混音 / dB | 优先级 |
|---|---|---|---|
| 释放音 | 干脆的"充能释放"，1.2kHz 正弦+失真，0ms 起音、60ms 衰减 | -5dB，不盖过 Duang clang（-2dB） | P0 |
| 嗡鸣起音 | 800Hz 方波，从 -24dB 渐起到 -6dB，150ms | 与光束渐入同步 | P0 |
| 持续嗡鸣 | 800Hz+1200Hz 双音，轻微合唱，保持 -6dB | 主光束音，**比 Duang 主冲击低 4dB** | P0 |
| 嗡鸣释放 | 800Hz 低通扫频，-6dB→-24dB，100ms 指数衰减 | 与光束收尾同步 | P1 |
| 每敌命中 | 短促"穿甲"声 2.5kHz（最多叠 6 层） | -12dB/发 | P1 |
| 终点爆炸 | 100–200Hz 低频冲击 + 高频碎片，80ms 起音、250ms 衰减 | -8dB，比 Duang 低频更短促 | P0 |

### H.3 充能就绪状态反馈（能量=100 时持续）

| 反馈 | 规格 | 约束 |
|---|---|---|
| **就绪瞬态脉冲**（能量跨入 ≥100 的瞬间） | 1.5s 脉冲：炮管辉光亮度临时抬到 Duang 闪光的 60%，炮口白色核心点（4px，色盲安全），手柄轻震 100ms | 一次性瞬态，不持续；保证"刚充满"明确可感知（此前 25% 持续辉光在混战中太弱） |
| 持续 idle 辉光 | `#1E5AFF`，4px 发光，2Hz 脉动，亮度=Duang 闪光 25% | 不遮挡坦克轮廓；持续满能 10s 后脉动自动降为常亮（光敏） |
| 持续嗡鸣 | 400Hz 正弦，**默认 -24dB**（极轻微，从 90 能量渐入到 100），设置可关 | 比 -18dB 更不烦人；双人时只播放音量较大者，不叠加 |
| HUD 联动 | 能量条满时 2Hz `#1E5AFF` 边框高亮；溢出 100–150 段橙红闪烁 | 不打断注意力 |
| 炮管指向提示（可选） | 沿炮塔方向 200px 细虚线（2px，`#1E5AFF`，50%） | 默认关，设置中开启；P2；不做强制瞄准线 |

### H.4 未充满 / 拒绝反馈

| 状态 | 视觉 | 音频 |
|---|---|---|
| 能量 <100 按右键 | 炮管短暂闪 40% `#1E5AFF`（100ms）；HUD 能量条红框闪 1 次 | 电子"咔哒" 600Hz，-14dB，120ms 衰减（比 Duang NO ENERGY 低 2dB） |
| 发射后空窗按右键 | 同上，颜色偏灰 `#8090B0` | 同上，音调降至 400Hz |

**防抖**：未充满提示有 500ms 冷却——冷却内重复按发射键只反馈一次，音量/震动随连续失败次数递减（第 1 次全量，第 2 次 50%，第 3 次起音频降至最低 15%、视觉不透明度降至 30%），避免新手连按造成听觉疲劳。**永不完全静音或隐藏反馈**——一次有效按键必须始终有可感知确认，防止玩家误以为按键/手柄失效。

### H.5 镜头震动

| 事件 | 幅度 (X/Y) | 衰减 | 模式 | 与 Duang 对比 |
|---|---|---|---|---|
| 激光发射 | ±1.6 / ±1.2px | 120ms | 1/f 噪声，**无 hit-stop** | Duang ±4/±3 → 激光 = 40% |
| 终点爆炸 | ±2.4 / ±1.8px | 180ms | 冲击衰减 | Duang ±4/±3 → 激光 = 60% |

**硬约束**：激光全程不暂停游戏时间（0ms hit-stop）。Duang 有 85ms hit-stop，激光没有——这是两者最核心的节奏区别。

### H.6 性能与无障碍

| 维度 | 规格 | 降级 |
|---|---|---|
| 粒子总数 | 炮口 6 + 终点 16 = 22 基础；**每敌命中火花仅对距起点最近的 `laser_max_vfx_targets`(默认 12) 个敌人播放，每敌 ≤6 粒子**（不是 8），单次激光总粒子硬上限 = 22 + 6×12 = 94；低配目标上限降到 5、每敌 ≤4（22+20=42）。所有命中敌人无论是否在 VFX 上限内都受全额伤害、播放伤害数字 | 低配 ≤42（命中火花目标降到 5、终点减为 8） |
| Draw call | 光束核心+外发光用单 pass shader 合为 1，炮口闪光 1，终点爆炸 1，**所有命中火花用单个全局 `GPUParticles2D(local_coords=false)` 或 `MultiMeshInstance2D`/对象池合为 1**，VFX 合计 ≤4（不含每敌飘字等 UI 伤害数字，那些由 HUD 层单独计） | 低配 ≤2（去外发光层、命中火花全关） |
| 命中音效 | 每敌"穿甲"声最多叠 6 层（沿用 Damage Resolution `max_concurrent_hit_sounds=6`，该上限为**全战斗全局共享**，非单激光），按距起点最近优先；激光释放音/持续嗡鸣不计入此上限，终爆音优先级高于穿甲音 | — |
| Hit-stop | 激光全程 0ms 全局/局部 hit-stop；Damage Resolution CR-3 step 9 已对 `feedback_profile=LASER_BEAM`（光束 DIRECT + 终点爆炸）豁免全局/局部 hit-stop，AC-Charged-30 断言 `Engine.time_scale` 恒为 1.0 | — |
| 光敏 | 峰值亮度 ≤Duang 的 65%（≈55% 绝对亮度）；持续光束无闪烁；禁 >3Hz 闪烁；就绪 2Hz 脉动在持续满能 10s 后自动降为常亮；"减少动画/高对比"选项把亮度降到 40%、外发光降到 2px、关闭脉动 | — |
| 色盲安全 | 激光不只靠颜色：宽直线(12px 核心)+外发光(4px)形状、核心上每隔 100px 一个白色节点、HUD 数字、就绪边框；色盲模式白色核心加粗到 4px、就绪辉光改白色脉动；敌人坦克轮廓线始终画在光束之上 | — |
| 坦克/敌人轮廓可见 | 光束穿过任意坦克（玩家或敌人）时，其轮廓 4px 范围内光束透明度降到 30–50%，轮廓线画在光束之上，永不遮挡 | art bible §2 第一原则 |
| 低配降级 | 关：外发光、命中火花、终点焦痕、指向虚线 | 保留 P0：光束本体 + 终点爆炸 |
| 像素风 | 硬边缘，无模糊滤镜/抗锯齿 | art bible §3 |
| 帧率确定性 | 光束视觉时长/fade-in 以**物理帧（`_physics_process`，Godot 默认固定 60Hz）**计数，不用墙钟 `Timer`：0.22s=13 物理帧、0.15s 渐入=9 物理帧（`floor(duration / physics_tick)`，余数累加器处理跨帧）。物理 tick 与渲染帧率（30/60/120 FPS）无关，因此 AC-Charged-29 的能量/伤害/命中在各渲染帧率下完全一致 | — |
| 低配节点管理 | 低配关闭的效果（外发光/命中火花/终点焦痕/指向虚线）应**不实例化或 `emitting=false` 并回收**，而非仅 `visible=false`——隐藏但仍在模拟的粒子会空耗性能 | — |

### H.7 待 VFX #24 / Audio #23 GDD 细化

本节定需求与优先级；具体粒子图、shader、音效素材在下游 GDD 完成。
- **P0（阻塞）**：光束渐入曲线、峰值亮度校准（Duang 的 65%）、0 hit-stop、终点爆炸判定匹配、释放音+嗡鸣
- **P1（必需）**：敌人命中火花、就绪辉光、拒绝反馈、镜头震动
- **P2（非 MVP）**：清弹火花、终点焦痕、指向虚线

📌 **Asset Spec** — Visual/Audio requirements are defined. After the art bible §5–9 are approved, run `/asset-spec system:charged-weapon-laser` to produce per-asset visual descriptions, dimensions, and generation prompts from this section.

## UI Requirements

充能武器不拥有独立屏幕，但状态必须在核心战斗 HUD（`design/ux/hud.md`，待建）常驻显示：

| UI 元素 | 内容 | 位置/形态 |
|---|---|---|
| **能量条** | 当前能量/100；100 处明确阈值刻线；激光释放后归零动画 | HUD 底部技能栏，与 Duang 共用能量池 |
| **溢出段（100–150）** | 能量超过 100 的部分用橙红渐变段显示（与 Resources 溢出配色一致），2Hz 闪烁 + 快衰减动画；数值显示 "当前/100"（如 127/100）；发射后从溢出余额开始回落 | 紧贴能量条 100 刻线右侧/上方；让"攒过头在流失"可读 |
| **"LASER READY" 提示** | 能量≥100 时在能量条旁/坦克上方显示就绪文字 + 蓝光高亮；跨入 100 的瞬间配合 H.3 瞬态脉冲 | 不阻断操作的瞬时/常驻轻提示 |
| **未充满提示** | 按发射键但能量<100 时，"未充满"短提示（~0.5s）+ 能量条红框闪（500ms 防抖，见 H.4） | 坦克上方飘字 / HUD 中央下，不弹模态 |
| **充能动效** | Duang +70、主炮/冲撞击杀 +N 的能量条跳变动画；满 100 时高亮脉冲 | 让弹反奖励"看得见"；**激光击杀不跳能量字**（不产能） |
| **充能武器图标** | 技能栏中激光图标；可用时高亮（与炮管世界空间辉光冗余确认），空能时灰暗 | HUD 技能栏 |

**交互要求：**
- 就绪提示必须在不看 HUD 时也能感知——炮管的世界空间蓝色辉光 + 跨入满能的瞬态脉冲/手柄震（H.3）已承担，HUD 是冗余确认。
- 未充满提示不能用模态/弹窗，只能瞬时提示，不打断操作；500ms 防抖。
- 键位显示跟随 Input #25 的当前绑定（键鼠默认右键；手柄默认右扳机 RT/R2）。手柄用摇杆瞄准时，能量满后提供可选的轻度软吸附（默认半径 30px，可在设置关闭/调节），帮助 1500px 射线的终点定位，但不强制、不显示瞄准线。
- 双人模式：P1/P2 各一套能量条（屏幕底部分居左右）；P1 冷蓝实线光束、P2 暖蓝（`#4A90FF`）点划线光束以区分交叉光束；颜色与各派系色一致。
- 激光瞄准时**不显示**强制瞄准射线（避免提前暴露/画面杂乱）；炮管方向本身就是瞄准指示。H.3 的指向虚线默认关闭。

**UX spec 依赖**：这些元素的具体布局/字号/动效在 `/ux-design hud` 时细化；本 GDD 只定义"必须显示什么"。

> 📌 UX Flag — Charged Weapon: 此系统有 HUD 需求。Pre-Production 阶段写 epics 前，必须运行 `/ux-design hud` 创建 HUD 的 UX spec。引用 UI 的 story 应 cite `design/ux/hud.md`，而非直接 cite 本 GDD。

## Acceptance Criteria

### 自动化 GUT 测试（Logic/Integration，BLOCKING）

测试位于 `tests/unit/charged_weapon/`，组件支持 Config 注入与确定性物理帧推进，可独立运行。

**资格与消耗**
- **AC-Charged-01** GIVEN 能量=99，WHEN 按发射键，THEN 不发射、能量保持 99、`laser_fired` 信号不触发、播放"未充满"提示。
- **AC-Charged-02** GIVEN 能量=100，WHEN 发射，THEN 激光发射、能量扣至 0、`laser_fired` 触发。
- **AC-Charged-03** GIVEN 能量=140（溢出），WHEN 发射，THEN 发射、能量扣至 40。
- **AC-Charged-04** GIVEN 能量=100 但 `try_consume_energy(100)` 被 mock 为失败，WHEN 发射，THEN 不发射、能量不变、无伤害/爆炸副作用。
- **AC-Charged-05** GIVEN 能量=100，WHEN 按下发射键（input 相位锁存），THEN 资格检查、能量消耗、伤害提交全部发生在**同一个 `_physics_process` 物理帧**内（通过测试缝 `last_fire_frame`、Resources `last_consume_frame`、伤害替身记录的首个伤害事件帧号三者一致验证）；若 mock `try_consume_energy` 返回失败，则伤害事件数=0、爆炸生成数=0。
- **AC-Charged-05b** GIVEN 发射束与玩家死亡判定在同一物理帧，WHEN 死亡处理先于激光组件（优先级早于 0），THEN 不发射、能量不扣；WHEN 发射束先执行，则照常结算且 instigator 仍为该玩家。

**几何**
- **AC-Charged-06** GIVEN 路径 500px 处有墙，WHEN 发射，THEN 墙射线在 500px 处截断、光束长 500px、终点爆炸在墙命中点生成。
- **AC-Charged-07** GIVEN 路径无遮挡，WHEN 发射，THEN 终点 = 起点 + 方向×1500。
- **AC-Charged-08** GIVEN 炮口贴墙（光束长度 < `laser_muzzle_wall_threshold_px`=4px），WHEN 发射，THEN 能量扣 100，但**不执行敌人/油桶/弹体查询、不调用 Explosions #5、不生成终点爆炸实体**（测试缝 `endpoint_spawn_count=0`、query_count=0），视觉退化为炮口闪光。GIVEN 光束长度 ≥4px（如 5px），THEN 正常执行查询与终爆。
- **AC-Charged-08b** GIVEN 瞄准方向为零向量/NaN，WHEN 发射，THEN 回退为坦克当前朝向，不崩溃、不产生零长度光束（除贴墙情况外正常发射）。

**命中与去重**
- **AC-Charged-09** GIVEN 光束段内有 A/B/C 三个存活敌人，WHEN 发射，THEN 三敌各受伤恰好 1 次、均为 65。
- **AC-Charged-10** GIVEN 光束段内有体型跨越线段的 Boss，WHEN 发射，THEN 仅受伤 1 次 65（按 instance_id 去重）。
- **AC-Charged-11** GIVEN 段内有 1 个 Dying 和 2 个存活敌人，WHEN 发射，THEN 仅 2 个存活敌人受伤，Dying 敌人不受伤（代码 `is_alive()` 过滤）。
- **AC-Charged-12** GIVEN 激光已发射、视觉光束剩余帧数 >0（测试缝读取），WHEN 新敌人进入光束区域，THEN 新敌人不受伤害（伤害仅发射帧结算一次）。
- **AC-Charged-12b** GIVEN 敌人碰撞形状与光束胶囊（13px 半径）在边界上重叠，WHEN 发射，THEN 视为命中受伤（通过注入 `PhysicsQueryWrapper` 预设恰好重叠/恰好不重叠两种胶囊命中结果验证，不直接断言 Godot 形状 margin 语义）；胶囊查询方案由 ADR-0011 冻结。

**伤害与豁免**
- **AC-Charged-13** GIVEN 胶囊内敌人有弱点标记且激光穿过，WHEN 结算，THEN 提交的 `is_weakpoint=false`、伤害固定 65（不吃弱点 ×2）。
- **AC-Charged-14** GIVEN 胶囊内无敌敌人，WHEN 命中，THEN 伤害=0、触发 Tier C 格挡反馈。
- **AC-Charged-15** GIVEN 胶囊内是队友（双人），WHEN 命中，THEN 伤害=0、触发钢银 Tier C 友军反馈。
- **AC-Charged-16** GIVEN 终点爆炸半径内有玩家本人，WHEN 爆炸结算，THEN 玩家受 0 伤害（自伤关闭）。

**弹体与油桶**
- **AC-Charged-17** GIVEN 胶囊内有 2 橙弹（parriable=true）+ 1 紫弹（parriable=false），WHEN 发射，THEN 2 橙弹销毁、紫弹继续飞行不受影响。
- **AC-Charged-18** GIVEN 胶囊内有油桶，WHEN 发射，THEN 油桶 `trigger_explosion` 被调用恰好 1 次（连锁由 Explosions #5 接管，激光不递归）。

**终点爆炸（F-7 衰减，base=50，radius=200，inner=160）**
- **AC-Charged-19** GIVEN 敌人在终点中心（距离 0），WHEN 爆炸，THEN 受 50 伤害。
- **AC-Charged-20** GIVEN 敌人距终点 80px，WHEN 爆炸，THEN 受 25 伤害（50×(1−80/160)）。
- **AC-Charged-21** GIVEN 敌人距终点 160px（内圈边缘），WHEN 爆炸，THEN 受 1 点保底伤害。
- **AC-Charged-21b** GIVEN 敌人距终点 161px（内圈 +1px epsilon 内），WHEN 爆炸，THEN 仍受 1 点保底；距终点 162px 及以外则受 0 伤害。
- **AC-Charged-22** GIVEN 敌人距终点 200px（外圈），WHEN 爆炸，THEN 受 0 伤害、仅视觉涟漪。
- **AC-Charged-22b** GIVEN 敌人在墙后但距终点 <200px，WHEN 爆炸，THEN 是否受伤由 Explosions #5 墙体遮挡规则决定（激光不重复判定）。
- **AC-Charged-23** GIVEN 敌人既在光束段内又在终点爆炸半径内，WHEN 发射，THEN 受两次独立伤害：65（DIRECT，batch_id=-1）+ 衰减爆炸伤害（EXPLOSION，独立 batch_id），分别经 F-8 结算。

**双人与状态**
- **AC-Charged-24** GIVEN 两玩家同帧发射、光束交叉命中同一敌人，WHEN 结算，THEN 该敌受 65×2=130 全额叠加，两道光束互不干扰；两起击杀均不产能。
- **AC-Charged-25** GIVEN READY 状态，WHEN 发射帧，THEN 状态 READY→FIRING（同帧结算）→CHARGING，且发射后玩家移动/瞄准输入正常响应、无锁定；玩家处于受击硬直/击退中仍可发射。
- **AC-Charged-26** GIVEN 一次激光发射，WHEN 检查光束 DIRECT 伤害事件，THEN 它们 `batch_id=-1` 且共享同一个 `action_id`；终点爆炸伤害事件拥有由 Explosions #5 分配的独立 `batch_id` 且共享同一 `action_id`；光束命中不会触发 Resources 连锁爆炸 +5/杀。
- **AC-Charged-27** GIVEN 激光击杀 N 个敌人，WHEN Resources 结算，THEN 这些击杀发放 0 能量、不增加连击计数、不产生助攻（按 `feedback_profile=LASER_BEAM` 过滤）。
- **AC-Charged-28** GIVEN 激光直接引爆油桶并连锁击杀敌人，WHEN Resources 结算，THEN 这些连锁击杀的 `DamageEvent.feedback_profile == FEEDBACK_PROFILE_LASER_BEAM(4)`（由 Explosions #5 传播 `feedback_profile_override`，非按 instigator 推断），因此发放 0 能量、不增连击、不发助攻。
- **AC-Charged-29** GIVEN 相同输入与物理场景分别在 30/60/120 FPS **渲染**帧率下运行（物理 tick 固定 60Hz），WHEN 发射激光，THEN 能量扣除、伤害值、命中数、action_id 完全一致；光束视觉按物理帧持续 `floor(0.22 / (1/60))=13` 物理帧、渐入 9 物理帧，余数累加器处理跨帧，与渲染帧率无关。
- **AC-Charged-30** GIVEN 激光发射与命中任意数量敌人，WHEN 监测 `Engine.time_scale`，THEN 始终 =1.0（0ms hit-stop、无子弹时间），此项为自动化断言（Damage Resolution 已对 `feedback_profile=LASER_BEAM` 豁免 hit-stop）。
- **AC-Charged-31** GIVEN 能量=50，WHEN 在 500ms 防抖冷却内连续按 3 次发射键，THEN 仅第 1 次播放全量拒绝反馈、第 2 次 50% 音量/震动、第 3 次起音频降至最低 15%（永不完全静音）、视觉不透明度最低 30%；GIVEN 等待 >500ms 后再按，THEN 恢复全量。
- **AC-Charged-32** GIVEN 能量=99，WHEN 获得 +1 能量跨入 ≥100，THEN 就绪瞬态脉冲恰好触发 1 次（测试缝 `ready_pulse_count` 验证边沿触发，非每帧重复）；GIVEN 能量保持 ≥100 不变，THEN 脉冲不重复触发，仅维持 idle 辉光。
- **AC-Charged-33** GIVEN 光束命中 20 个存活敌人、`laser_max_vfx_targets=12`，WHEN 发射，THEN 全部 20 个敌人受 65 伤害，但只有距光束起点最近的 12 个播放命中火花/音效（测试缝 `damage_target_count=20`、`vfx_target_count=12`）。

### 手动手感验证（Visual/Feel，ADVISORY）

- **AC-Feel-01** GIVEN 激光发射，THEN 冷蓝渐变光束从炮口延伸到终点，视觉停留 0.22s 后消失（设计师签核）。
- **AC-Feel-02** GIVEN 激光命中任意数量敌人，THEN 无局部/全局 hit-stop、无子弹时间（`time_scale=1.0` 的机械断言已提升为阻塞 AC-Charged-30；本条仅做设计师签核确认手感不顿）。
- **AC-Feel-03** GIVEN 激光与 Duang 在同屏/相继触发，THEN Duang 的金色闪光/clang/震屏在视觉权重上明显压过激光（亮度、音量、震幅均更高）。
- **AC-Feel-04** GIVEN 能量达到 100，THEN 炮口出现持续蓝色辉光与轻微嗡鸣；能量<100 时消失。
- **AC-Feel-05** GIVEN 能量<100 按右键，THEN 炮管蓝闪 + 能量条红框 + 电子咔哒提示，不弹模态。
- **AC-Feel-06** GIVEN 激光发射与终点爆炸，THEN 镜头震动存在但明显弱于 Duang（发射 ±1.6/±1.2px，爆炸 ±2.4/±1.8px）。
- **AC-Feel-07** GIVEN 按下发射键，THEN 光束在 ≤1 帧（16.6ms）内出现，无输入延迟感。
- **AC-Feel-08** GIVEN 光束穿过多个敌人，THEN 视觉是一条连贯光束而非分段。
- **AC-Feel-09** GIVEN 终点爆炸，THEN 爆炸视觉与 200px 伤害判定范围对齐、颜色与激光一致。

### 实现完成条件

- [ ] 激光发射组件实现，支持能量资格检查、输入锁存、物理帧原子消耗、胶囊查询去重（ADR-0011：CapsuleShape2D 首选、手动距离 fallback）
- [ ] 所有数值通过 `charged_weapon.tres` 外部化，支持注入测试；运行时 .tres 为真相源，entities.yaml 为设计期默认值
- [ ] 终点爆炸调用 Explosions #5，衰减复用 F-7，不重复物理查询；#5 接受 `action_id`/`override_batch_id`/`feedback_profile_override=LASER_BEAM` 契约并向连锁传播
- [ ] `action_id` 经 CombatEventBus 正确分配；光束 DIRECT 用 `batch_id=-1`、终点爆炸独立批次
- [ ] `feedback_profile=FEEDBACK_PROFILE_LASER_BEAM(4)` 透传到光束、终点爆炸及激光引爆的油桶连锁；Resources 据此过滤激光击杀（不产能、不计连击、不发助攻）
- [ ] BLOCKING 自动化测试（AC-Charged-01..33）稳定通过（30/60/120 FPS 渲染下物理确定性一致）
- [ ] 暴露必要测试缝（见下）；AC-Feel-01~09 设计师签核

**需要的测试缝（实现时提供）：**
- Resources：设置/读取玩家能量的测试接口（已有 `_test_reset`/`test_inject_config`；补充直接设置能量、模拟消耗失败的注入点、只读 `last_consume_frame` 物理帧号）。
- 激光组件：只读暴露发射状态、`last_action_id`、`last_fire_frame`（物理帧号）、`last_consume_frame`、光束剩余帧数（物理帧计数，非墙钟）、`endpoint_spawn_count`、`query_count`、`ready_pulse_count`（就绪脉冲边沿计数）、`vfx_target_count`/`damage_target_count`。
- CombatEventBus：可注入/读取 `action_id` 以验证整次发射共享。
- DamageableComponent2D：测试替身记录 `take_damage` 调用次数、伤害值、`is_weakpoint`、`damage_type`、`feedback_profile`、`batch_id`、`feedback_tier`、提交帧号。
- 物理查询：通过可注入 `PhysicsQueryWrapper` 预设墙射线结果（命中/距离/无墙）与胶囊命中（敌人/弹/桶列表），不依赖真实关卡几何；对测试隐藏 CapsuleShape2D/手动距离两种实现。
- 物理帧推进：确定性 `advance_physics_frames(n)` 测试缝，用于 AC-05/12/29 的帧序与视觉时长断言。

## Open Questions

| # | 问题 | 负责人 | 目标解决时机 |
|---|---|---|---|
| OQ-1 | **终点爆炸是否永远不伤玩家本人？** 本 GDD MVP 决策为关闭自伤（与 Damage Resolution 自伤规则一致）。vertical slice 实测后，若激光终爆因不伤自己导致"贴脸乱放"无风险，可评估改为近距离自伤/推开。 | game-designer | vertical slice 调参 |
| OQ-2 | **激光是否需要升级改变形态？** 满充专用基础模型只有一种激光；Upgrades (#6) 可解锁变体（增宽、减耗到 80、终点爆炸加大、连锁闪电等）。具体升级项待 #6 设计。 | game-designer / systems-designer | Upgrades #6 GDD |
| OQ-3 | **炮管指向虚线是否默认显示？** H.3 列为默认关闭的可选辅助。accessibility 测试后决定是否对新手默认开启、或作为"简单瞄准"辅助选项。 | ux-designer | UX / vertical slice |
| OQ-4 | ✅ **已解决（2026-08-04）**：`resources.md` 已修订为满充专用（删 `charged_weapon_min_cost`、确认 full_cost=100、CR-4 改满充），Duang 奖励 20→70 同步完成，`/consistency-check` 通过。 | game-designer | 已完成 |
| OQ-5 | **激光对 Boss 部位/弱点的交互**：本 GDD 激光整条不吃弱点；Boss 是否有"激光专用破坏部位"（如持续光束可切断部件）待 Boss #9 决定，MVP Boss 只需吃固定 65。 | game-designer | Boss Encounter #9 GDD |
| OQ-6 | **就绪嗡鸣的混音与可关闭性**：持续 400Hz/-24dB 嗡鸣在长时间战斗下是否烦人，需 vertical slice 实机听感验证；设置中必须可关。 | audio-director | Audio #23 GDD / vertical slice |
| OQ-7 | **激光清弹的游戏信息量**：橙弹销毁、紫弹穿过是激光与 Duang 共享的"弹种辨识"语言；需确认 VFX 上激光销毁橙弹有明确反馈（火花），避免玩家以为激光能清所有弹。 | art-director / game-designer | VFX #24 GDD |
| OQ-8 | ✅ **已解决（2026-08-04 设计审查）**：激光击杀（含激光直接引爆油桶的连锁击杀）**不产能、不计连击**，由 Resources 按 `feedback_profile=LASER_BEAM` 过滤。理由：打断"激光→击杀→返能→激光"正反馈循环，保证 5–8s 节奏；产能归属主炮/Duang/冲撞。 | game-designer / economy-designer | 已完成（本次审查） |
| OQ-9 | **爆炸批次与能量归属契约**：终点爆炸独立 `batch_id`、光束 DIRECT 用 -1；Explosions #5 GDD 编写时须固化"接受外部 `action_id` / `override_batch_id` / `feedback_profile_override=LASER_BEAM` 注入，并把 `feedback_profile_override` 向整链（含连锁击杀）传播"的接口。 | systems-designer | Explosions #5 GDD |
| OQ-10 | ✅ **已解决（2026-08-05）**：ADR-0011 已 Accepted，冻结组件节点结构、`process_physics_priority=0`（输入在 `_unhandled_input` 锁存）、**CapsuleShape2D 命中查询（手动点到线段距离为 fallback）**、独立 `LaserBeamEffect` 视觉场景、`PhysicsQueryWrapper` 测试缝。 | technical-director / godot-specialist | 已完成 |
| OQ-11 | **溢出快衰与"等敌人进线"决策的张力**：玩家幻想把"再等一秒把更多敌人/油桶引到线上"列为核心决策。**澄清（2026-08-05 第三轮审查）**：核心"引线构图"等待决策发生在 energy=100（READY 状态），此时溢出衰减不适用（衰减只对 >100 的部分生效）；玩家在 100 可等待至 6 秒脱战后才有 8%/s 基础衰减。溢出区间（100-150）是超额奖励，20/s 快衰防止囤积超额能量而非惩罚核心等待。玩家在 140 等 2 秒降到 100 仍可发射，只是失去溢出奖励。vertical slice 验证是否需要跨入 100 后 1–2s 宽限期。 | economy-designer / game-designer | vertical slice 调参 |
| OQ-12 | **贴脸终爆双倍伤害的退化风险**：把敌人引到终点可吃 65+50=115，可能鼓励"贴脸乱放"而非"引线构图"。vertical slice 观察；若成为退化打法，评估终爆伤害对已被光束命中敌人衰减或合并。 | game-designer | vertical slice 调参 |
| OQ-13 | **手柄软吸附默认值与机制**：能量满时对摇杆瞄准提供轻度磁吸（默认半径对应 1500px 处约 30px/1.1°），具体磁吸机制（炮塔转角向最近敌人微调）与默认开关待 UX spec (`design/ux/hud.md`) 与 vertical slice 确定。 | ux-designer | UX spec / vertical slice |
