# Explosions / Chain Reactions (爆炸与连锁反应)

> **Status**: Revised (2026-08-05 — /design-review #2: F.2 rewritten as distance-keyed priority queue (was recursive DFS contradicting BFS prose); damage handoff now passes raw distance+radius to #12 (F-7 fully owned by #12, factor-only handoff could not distinguish inner-ring min-1 boundary); single frozen trigger_explosion signature; barrels are HP-less tactical obstacles with explicit trigger mechanism; photosafety ACs; audio clipping/time_scale/laser-cold profile; particle alive-count budget; VFX queues across frames instead of downgrading. ADR-0013 required.)
> **Author**: user + design-system skill
> **Last Updated**: 2026-08-05
> **Implements Pillar**: Pillar 2 (爆炸即反馈), Pillar 3 (主动进攻胜过被动生存)
> **System #**: 5 (MVP / Gameplay)

## Overview

Explosions (#5) 是《钢铁怒火》的范围伤害与连锁反应系统，也是"爆炸即反馈"支柱（Pillar 2）的主要载体。系统负责爆炸物（MVP 为爆炸桶/炸药罐）的触发、空间查询、伤害分发与连锁传播：当爆炸桶被玩家武器直接命中、被激光段内引爆、或被另一次爆炸波及，它在一个物理帧内对半径内所有可伤害实体做一次 `intersect_shape` 查询，把**原始距离与爆炸半径**传给 Damage Resolution (#12) 结算，并立即按距源头近→远的顺序触发半径内其他爆炸桶形成连锁。系统本身**不计算伤害**——F-7 距离衰减纯函数、内外圈、保底 1 伤和最终扣血全部归 #12；系统只拥有"查谁、传什么几何、怎么连锁、什么时候爆"。

爆炸是玩家把敌人聚堆后的兑现奖励：引敌到油桶旁、一炮/一弹反/一束激光引爆、连环爆炸清屏。每次爆炸都产生强烈反馈（震屏、hit-stop、碎片、焦痕、音效），且连锁爆炸的 instigator 始终继承最初触发者（Damage Resolution CR-1），保证玩家引爆的桶不会误伤队友或自己。系统还承载 Approved 系统 #3/#4 的硬契约：激光必须能向爆炸传入独立批次和 `feedback_profile_override=LASER_BEAM` 并向整链传播，确保激光引发的爆炸击杀正确地不产能（见 Charged Weapon OQ-9 / ADR-0011）。

## Player Fantasy

你是战场的爆破指挥官。敌人扎堆躲在油桶后面以为有掩护——你一炮打穿掩体引爆桶，火光一跳，旁边的桶跟着炸成一串，火球、碎片、车身横飞，半个屏幕的敌人在连锁爆炸里蒸发。屏幕在抖，金属在响，你看着一连串殉爆一路烧到敌群深处，知道这一团火是你亲手点的。爆炸不是偶然的场面话，是你**故意摆的局**：把敌人引到爆炸物旁、用弹反或激光当引线、在正确的瞬间兑现。强反馈、即时、可读——每一次爆炸都让你觉得"这炮值了"。

核心情绪：**支配感和兑现感**（我布的局炸了）+ **感官冲击**（屏幕真的在抖）。连锁要让高手能打出"一串三"的精彩连环，新手随便开一炮也能炸出爽感。

## Detailed Design

### Core Rules

1. **爆炸物（MVP：爆炸桶）**：场景中挂载 `Explosive` 组件的**静态战术实体——无 HP、不可摧毁**（不在 `"damageable"` 组，不挂载 DamageableComponent）。桶配置 `base_damage`、`explosion_radius`、`chain_radius`、`max_chain_depth`。桶在以下情况触发，进入引爆并在**当前物理帧内**完成结算与连锁：
   - 玩家主炮子弹、Duang 反弹弹、或冲撞（RAM）的命中检测识别到 `EXPLOSIVES` 层的桶时，由武器/移动系统**直接调用** `trigger_explosion()`（桶不通过 `take_damage` 受伤，因此没有"伤害 >0"判定——命中即引爆）；
   - 激光（#3）段内桶查询命中桶时调用 `trigger_explosion()`；
   - 被另一次玩家连锁爆炸在连锁半径内波及（经 F.2 优先队列，见规则 7）。
   - 敌人来源的伤害不引爆标准桶（规则 9）。
2. **触发即原子结算**：`trigger_explosion(instigator, position, config, action_id=-1, override_batch_id=-1, feedback_profile_override=-1, instigator_position=Vector2.ZERO)` 在一个 `_physics_process`（priority 0）内完成：查询→伤害分发→连锁入队→视觉/音效请求。**伤害永远不在多帧间延迟**（视觉可以跨帧排队，见 V.2，伤害不延迟）。该签名由 ADR-0013 冻结；`-1` 哨兵表示"无外部注入，由 #5 自行分配/使用默认"。
3. **空间查询归 #5**：用 `PhysicsDirectSpaceState2D.intersect_shape`（`CircleShape2D` 半径=explosion_radius，`collide_with_areas=true`、`collide_with_bodies=true`，mask=ENEMIES|EXPLOSIVES|PLAYERS）查询命中实体。#5 唯一负责这个查询和外圈接触识别；**禁止 Damage Resolution 重复查物理空间**（Damage Resolution CR：爆炸查询所有权）。
4. **原始几何交给 #12**：对每个命中目标，计算目标到爆炸中心的原始距离 `distance`，调用 `target.take_damage(base_damage, instigator, source=爆炸物节点, damage_type=EXPLOSION, hit_position=target.global_position, action_id, batch_id, explosion_distance=distance, explosion_radius=explosion_radius, feedback_profile=override or FEEDBACK_PROFILE_EXPLOSION)`。本次协调修改在 #12 CR-6 `take_damage()` 签名**新增两个形参**：`explosion_distance: float = -1.0`（`-1`=非爆炸伤害，忽略衰减）与 `explosion_radius: float = 0.0`。**#12 独占 F-7**：用 `explosion_radius × EXPLOSION_INNER_RATIO` 算 inner_radius、算 factor、判内外圈、应用内圈保底 1 伤与 1px epsilon、判无敌/友军/自伤。#5 只传几何，绝不自己算 factor 或伤害（此前"只传 factor"的交接无法区分 `d=inner_radius` 应保底 1 伤与 `d=inner_radius+1` 应 0 伤——两者 factor 都是 0）。该签名变更为 #5+#12 协调修改，在 ADR-0013 冻结。
5. **外圈涟漪**：在 `inner_radius < d ≤ explosion_radius`（外圈 20%，inner_radius 由 #12 计算）的目标，#12 给 0 伤害 + Tier B；#5 仍为其生成外圈涟漪视觉，但不触发连锁（连锁只看连锁半径，见规则 7）。
6. **instigator 链继承**：连锁爆炸的 `instigator` 永远是**最初触发者**（不是中间爆炸桶）。玩家主炮打爆 A 桶→A 引爆 B 桶→B 击杀敌人，该击杀 instigator=玩家，正确计玩家击杀/友军免伤/产能归属（Damage Resolution CR-1）。
7. **连锁规则（核心，距源头优先队列）**：爆炸在连锁半径（d ≤ chain_radius，默认 = inner_radius，可独立配置）内命中其他 `Explosive` 时，把它们加入同一帧的连锁**最小堆优先队列**，按"距最初源头欧氏距离升序、平局按 `instance_id` 升序"出堆：
   - 每个被连锁的桶用**它自己的 config** 爆炸（`base_damage`/`explosion_radius`/`chain_radius` 各自独立），但共享原始 `instigator`、`action_id`、`feedback_profile_override`、`instigator_position` 快照（供双人助攻判定）。
   - **深度上限用源头桶的 `max_chain_depth` 封顶全链**（不逐桶用各自的 max，避免弱桶拦不住深链的不可预测行为）；源头 depth=0，守卫 `depth > source_max_chain_depth`，允许 depth 0..source_max 共 source_max+1 跳（MVP 默认 4，最多 5 跳含源头）。
   - `batch_id`：每次爆炸分配独立 `batch_id`（同一桶的范围伤害共享一个 batch；不同桶不同 batch），供 Resources 正确计算"同批次多杀 +5/杀"连击。仅**源头爆炸**使用注入的 `override_batch_id`（激光终点）；所有连锁子桶 `override_batch_id=-1` 自行分配。
   - **硬总数上限** `max_total_explosions_per_chain`（MVP 默认 32）：无论深度/分支，一条连锁的爆炸总数不超过此值；优先队列保证被裁掉的永远是**距源头最远**的桶，它们仍可被后续单独命中引爆。**被上限纳入的桶全部爆炸并造成全额伤害，上限只裁剪超出部分，不裁剪已纳入爆炸的伤害。**
   - 同帧已爆炸的桶标记 visited（以 `instance_id` 为键），且必须在任何 `take_damage`/副作用之前置位，防同步重入双爆。
8. **触发来源契约**：玩家来源系统引爆桶都调用规则 2 的统一签名（`override_batch_id=-1`、`feedback_profile_override=-1` 表示由 #5 分配/默认）：
   - 主炮/反弹弹/冲撞：命中桶时由武器/移动系统调用，`instigator=开火/冲撞玩家`，`feedback_profile=FEEDBACK_PROFILE_EXPLOSION(2)`，`action_id` 由该行为分配；反弹弹走正常 EXPLOSION profile（反弹弹是合法玩家进攻，击杀正常产能）。
   - 激光（#3 硬契约）：激光段内桶 + 终点爆炸，必须传入 `action_id=<激光的 action_id>`、`override_batch_id`（终点爆炸独立成批，不与光束 DIRECT 共批；段内桶传 -1 由 #5 自行分配）、**`feedback_profile_override=FEEDBACK_PROFILE_LASER_BEAM(4)`**；#5 必须把这个 override **传播到该爆炸及其触发的每一级连锁击杀**，使 Resources 按 feedback_profile 过滤——激光直接/连锁引爆的击杀一律不产能、不计连击、不发助攻（Charged Weapon Core Rule 7、AC-Charged-28、AC-Exp-15）。这是硬契约，不靠 instigator 推断。
   - 敌人来源的弹体/爆炸/冲撞不调用 `trigger_explosion()`（标准桶不响应，见规则 9）。
   - `action_id < 0` 时由 #5 在源头调 `CombatEventBus.allocate_action_id()`（除非外部注入，如激光）。
9. **可触发桶的伤害来源（Pillar 3 硬约束）**：标准爆炸桶**只被玩家来源引爆**——玩家主炮、玩家反弹弹（Duang）、玩家激光、玩家冲撞（RAM）、以及玩家触发的连锁爆炸（instigator 为玩家）。敌人发射的弹体、敌人的爆炸、敌人冲撞命中标准桶时，**不引爆**：弹体按其自身规则被桶的 `EXPLOSIVES` 碰撞体**阻挡/消耗**，同时播放火花 + 桶身轻微晃动反馈，向玩家表明"这桶对敌人火力免疫"，但桶**不受伤、不毁血、不销毁**（无 HP）。这防止"躲桶后等敌人自己开炮炸队友"的零操作被动打法，强制玩家主动点燃（服务 Pillar 3）。敌人互爆桶作为 post-MVP 的**视觉区分变体**（如红色敌用桶，有独立 HP 与引爆规则）由 Enemy AI (#11) / Destructible Env (#16) 定义，不在 MVP 标准桶内。0 伤害外圈涟漪不引爆（连锁只认连锁半径内，保证可预测）。
10. **不查询墙后（遮挡）**：intersect_shape 返回墙后目标，但 #5 对每个候选做一次从爆炸中心到目标的 raycast（mask=WALLS）；若有静态墙体完全遮挡则不伤害（沿用 Damage Resolution 的隔墙判定）。**可破坏环境（Destructible Env #16）与爆炸的交互推迟到 #16 GDD 设计时决定**——MVP 的 F.1 查询 mask 与 F.3 遮挡 mask 均不包含可破坏物层；可破坏墙被爆炸波及后的伤害/遮挡/掉落契约由 #16 拥有，届时再以协调修改纳入（见 OQ-2）。本 GDD 不在 MVP 冻结该契约。
11. **性能（硬上限）**：单次爆炸一次 `intersect_shape` + 最多 `max_raycasts_per_explosion`（默认 8）次遮挡 raycast（按距爆炸中心由近及远排序，只对最近的候选做遮挡检查，更远的候选视为不遮挡直接结算）。连锁在同一帧内，但受三层硬上限约束：`max_chain_depth`（默认 4，跳数）、`max_total_explosions_per_chain`（默认 32，总爆炸数，优先队列按距源头近→远出堆，超出不爆）、`max_total_raycasts_per_frame`（默认 256，跨所有爆炸共享，超出的候选跳过遮挡检查）。**伤害永不被性能上限裁剪**——只有查询工作量（raycast）和视觉表现可被裁剪。VFX（粒子/碎片/焦痕）对象池化，不在伤害帧做重型实例化；视觉效果按 V.2 **跨帧排队**而非降级播放。

### States and Transitions

爆炸物（Explosive 组件）状态机：

| State | 含义 | 进入 | 退出/转移 |
|---|---|---|---|
| `IDLE` | 可被触发 | 初始；关卡生成 | 被玩家武器/激光命中，或被玩家连锁爆炸在连锁半径内波及 → `EXPLODING`（敌人来源不触发，规则 9） |
| `EXPLODING` | 本帧结算中（查询/伤害/连锁入队） | 触发 | **进入本帧立即禁用碰撞形状**（`collision_layer=0`，使其他爆炸的 intersect_shape 不再命中本桶，靠 visited 双保险）；结算完成 → `DETONATED`（同帧） |
| `DETONATED` | 已爆，VFX 已请求，碰撞已禁用 | 结算完成 | world-parented VFX 独立播放，桶节点在同帧末尾 `queue_free()`；不再被触发（visited） |

爆炸本身是一帧的瞬时事件，无持续状态；视觉/音效由独立的 world-parented `ExplosionEffect.tscn` 节点承载（类似 LaserBeamEffect），不阻塞伤害，也不依赖桶节点存活（位置/半径在 `queue_free` 前快照）。

### Interactions with Other Systems

| 系统 | 方向 | 接口契约 |
|---|---|---|
| **Damage Resolution (#12)** | 出 | #5 查询命中后调 `take_damage(EXPLOSION, explosion_distance, explosion_radius, action_id, batch_id, feedback_profile)`；#12 独占 F-7 衰减/内外圈/保底/无敌/友军/自伤。#5 不重复查询、不自己算 factor。 |
| **Charged Weapon (#3)** | 入 | 激光调用 `trigger_explosion(instigator, position, config, action_id, override_batch_id, feedback_profile_override=LASER_BEAM)` 引爆段内桶和终点；#5 把 override 传播到整链。 |
| **Armor Counter (#4)** | 入 | 反弹弹（instigator=弹反玩家）命中桶即引爆，走正常 EXPLOSION profile（反弹弹击杀正常产能）；爆炸 AoE **不可弹反**（#4 已声明）。 |
| **Primary Weapon (#2)** | 入 | 子弹命中检测识别 `EXPLOSIVES` 层时调用 `trigger_explosion()`（而非对桶 `take_damage`）；子弹携带 instigator/action_id。 |
| **Tank Movement (#1)** | 入/出 | 冲撞（RAM）命中桶可引爆；爆炸对玩家/敌人的击退由 #12 计算原始力、移动系统积分。 |
| **Destructible Env (#16)** | 出（推迟） | 可破坏墙与爆炸的伤害/遮挡/掉落契约**推迟到 #16 GDD 设计**（#16 未启动）；MVP 的 F.1/F.3 mask 不含可破坏物层，不冻结该契约（见 OQ-2、Core Rule 10）。 |
| **Enemy AI (#11)** | 出 | 敌人被爆炸伤害/击杀走 #12 信号；敌弹被桶阻挡/消耗（规则 9）；敌人携带的爆炸桶也是 Explosive（post-MVP 变体）。 |
| **VFX (#24)/Audio (#23)** | 出 | 订阅爆炸事件（位置、半径、内圈命中数、连锁深度、profile）；**VFX(#24)/Camera 是屏震聚合点**：每帧收集所有爆炸的 shake 请求取最大值，向 Camera 发一次（不叠加）；播放火球/碎片/焦痕/爆炸声；外圈涟漪单独视觉。 |
| **HUD (#18)** | 出 | 连击/多杀提示由 Resources 经 CombatEventBus 驱动，#5 不直接管 UI。 |
| **Local Co-op (#7)** | 出 | instigator 归属决定友军免伤；P1/P2 引爆的桶都不伤到对方（#12 已保证）。 |
| **CombatEventBus (ADR-0004)** | 双向 | 源头爆炸前 `allocate_action_id()`（除非外部注入，如激光）、每次爆炸 `allocate_batch_id()`；爆炸内击杀经 #12 发布 `combat_entity_died`，带 batch_id 供 Resources 算连击。**重入契约：CombatEventBus 订阅者禁止在事件回调中同步调用 `trigger_explosion()`；任何爆炸触发必须 `call_deferred` 到下一物理帧，以防遍历中污染 visited/优先队列/帧 raycast 预算。** |
| **Config (#26)** | 入 | 所有爆炸数值（radius/damage/chain_radius/chain_depth/屏震/粒子预算）外部化到 `explosions.tres`。 |

## Formulas

爆炸距离衰减**不在 #5 定义**——#5 只把原始 `distance` 和该桶的 `explosion_radius` 传给 #12，由 #12 的 F-7 `explosion_distance_factor`（内圈 80% 线性衰减、外圈无伤害、1px epsilon、内圈保底 1 伤）独占计算。#5 只负责命中查询、连锁传播和遮挡。

### F.1 爆炸命中查询

The explosion hit query uses the Godot 4.6 object-based query API (`PhysicsShapeQueryParameters2D`), with `collide_with_bodies=true` so body-based damageables (CharacterBody2D/StaticBody2D tanks) are hit, and `exclude` as an `Array[RID]` (NOT Node references). Barrels are static bodies on the EXPLOSIVES layer but have NO DamageableComponent.

```
# Cached per-component (see Performance): CircleShape2D reused, only radius mutated.
shape.radius = explosion_radius
params := PhysicsShapeQueryParameters2D.new()
params.shape = shape
params.transform = Transform2D(0.0, position)
params.collision_mask = ENEMIES | EXPLOSIVES | PLAYERS
params.collide_with_areas = true
params.collide_with_bodies = true
params.exclude = [explosive_node.get_rid()]
hits = space_state.intersect_shape(params)

ray_budget = min(max_raycasts_per_explosion, remaining_frame_ray_budget)
# intersect_shape returns an Array of Dictionaries with keys collider/rid/shape.
# It does NOT return collision point/normal, so use target.global_position.
# Sort: distance ascending, then instance_id ascending (deterministic tie-break).
candidates = sort hits by (distance(position, h.collider.global_position), h.collider.get_instance_id())
for i, h in enumerate(candidates):
    var target: Node2D = h.collider
    d = max(position.distance_to(target.global_position), 0.0)
    # Only the closest ray_budget candidates get an occlusion raycast; farther
    # targets are assumed visible (prevents raycast storms in dense rooms).
    var occluded := false
    if i < ray_budget:
        remaining_frame_ray_budget -= 1
        occluded = is_occluded(position, target, explosive_node)                    # F.3
    if occluded: continue
    if target.is_in_group("explosive") and d ≤ chain_radius \
       and target.get_instance_id() not in visited:
        chain_queue.enqueue(target)                                                  # 连锁半径
    if target.is_in_group("damageable"):
        target.take_damage(
            base_damage,
            instigator = original_instigator, source = explosive_node,
            damage_type = EXPLOSION,
            hit_position = target.global_position,
            action_id = action_id, batch_id = batch_id,
            explosion_distance = d,                       # RAW geometry — #12 owns F-7
            explosion_radius = explosion_radius,          # RAW geometry — #12 computes inner_radius
            feedback_profile = feedback_profile_override if feedback_profile_override >= 0 \
                               else FEEDBACK_PROFILE_EXPLOSION)
```

> **No DamageableComponent on barrels**: F.1 only calls `take_damage` on hits in the `"damageable"` group. An Explosive barrel has no DamageableComponent, so it takes no damage but can still be enqueued for chaining (inner-ring propagation does not require damageability). This resolves the earlier contradiction where F.1 unconditionally dereferenced `h.damageable`.

**Variables:**

| Variable | Symbol | Type | Range | Description |
|----------|--------|------|-------|-------------|
| 爆炸半径 | explosion_radius | float | 16–512 px | 总有效范围（内圈 80% + 外圈 20%）；传给 #12 |
| 内圈半径 | inner_radius | float | = explosion_radius × 0.8 | 有伤害区，**由 #12 F-7 计算**（#5 不持有此值） |
| 连锁半径 | chain_radius | float | 0–256 px | 能引爆下一桶的最大距离，默认 = inner_radius；可独立配置 |
| 基础伤害 | base_damage | int | ≥0 | 爆炸中心满伤（距离 0） |
| 距离 | d | float | ≥0 | 目标到爆炸中心像素距离（原始值，传给 #12） |
| 每爆遮挡预算 | max_raycasts_per_explosion | int | 0–∞，默认 8 | 最近的 N 个候选做遮挡 raycast，更远的视为可见 |
| 帧遮挡预算 | remaining_frame_ray_budget | int | 0–256（默认） | 单帧跨所有爆炸共享的 raycast 上限 |

**Output Range:** 0 到 base_damage（经 #12），内圈任何非无敌非友军命中至少 1 伤，外圈 0 伤 + Tier B 涟漪。

### F.2 连锁传播（距源头优先队列，同帧）

Ordering is critical: `visited` is set BEFORE any side effect (prevents re-entrant double-detonation); `batch_id` is allocated/injected BEFORE F.1 runs (F.1 uses it); the depth guard uses the SOURCE barrel's `max_chain_depth`; the priority queue guarantees global nearest-to-source-first so the total cap cuts the farthest barrels.

```
detonate(source_explosive, instigator, action_id, override_batch_id,
         feedback_profile_override, instigator_position):
    source_pos = source_explosive.global_position
    source_max_depth = source_explosive.max_chain_depth     # caps WHOLE chain
    chain.visited = {}                                       # instance_id -> true
    chain.exploded_count = 0
    # min-heap keyed by (distance_from_source, instance_id, node, depth)
    pq = min_heap()
    pq.push((0, source_explosive.get_instance_id(), source_explosive, 0))
    while pq not empty and chain.exploded_count < max_total_explosions_per_chain:
        (dist, id, explosive, depth) = pq.pop()
        if id in chain.visited: continue
        if depth > source_max_depth: continue                # depth guard (source's max)
        chain.visited[id] = true                             # BEFORE any side effect
        chain.exploded_count += 1
        # batch_id: ONLY the source explosion uses the external override (laser endpoint);
        # every chained barrel self-allocates.
        batch_id = override_batch_id if (override_batch_id >= 0 and chain.exploded_count == 1) \
                   else CombatEventBus.allocate_batch_id()
        run F.1 hit query for explosive                     # uses batch_id; collects chain_queue
        for next_barrel in chain_queue:
            nid = next_barrel.get_instance_id()
            if nid in chain.visited: continue
            ndist = source_pos.distance_to(next_barrel.global_position)
            pq.push((ndist, nid, next_barrel, depth + 1))
```

**Variables:**

| Variable | Symbol | Type | Range | Description |
|----------|--------|------|-------|-------------|
| 连锁半径 | chain_radius | float | 0–256 px | 默认 = inner_radius；F.1 用它（非 inner_radius）判定连锁 |
| 源头最大连锁深度 | source_max_chain_depth | int | 0–8 | 用**源头桶**的 max_chain_depth 封顶全链；depth=0..source_max 共 source_max+1 跳，MVP 默认 4 |
| 当前深度 | depth | int | 0..source_max | 每跳 +1；源头 depth=0；守卫为 `depth > source_max_chain_depth` |
| 连锁总上限 | max_total_explosions_per_chain | int | 1–∞，默认 32 | 一条连锁的爆炸总数硬上限，优先队列保证裁掉最远的桶 |
| 批次 ID | batch_id | int | >0 或外部注入 | 仅源头用 `override_batch_id`（≥0，激光终点）；其余每次 `allocate_batch_id()` |
| 覆盖批次 | override_batch_id | int | -1=自分配, ≥0=外部 | 仅激光终点源头爆炸注入独立批次 |
| 触发者位置 | instigator_position | Vector2 | 世界坐标 | 最初触发者位置快照，全链共享，供双人助攻判定（#13） |

**Output Range:** 连锁爆炸数 0..min(可达桶数, max_total_explosions_per_chain=32)，受 depth 与总数双重钳制；同帧完成，不跨帧（伤害）。

**规则：**
- 每跳用**下一个桶自己的** `base_damage`/`explosion_radius`/`chain_radius`，不继承上一桶数值——但 `instigator`、`action_id`、`feedback_profile_override`、`instigator_position`、源头 `max_chain_depth` 全程透传。
- `depth` 从源头 0 起算，守卫 `depth > source_max_chain_depth` 允许 depth 0..source_max（source_max=4 → 最多 5 跳含源头；AC-Exp-07 验证 depth=2 时 A/B/C 爆）。
- 已 visited（以 `instance_id` 为键）的桶不重复爆（防止桶两两互引成环，且防同帧 `queue_free` 导致的 Node 引用失效）。
- 激光注入的 `feedback_profile_override=LASER_BEAM` 传播到**每一级连锁和它们的击杀**，是 #3 经济正确性的关键。
- 激光终点源头爆炸传 `override_batch_id`（独立成批）；所有连锁子桶 -1（各自分配）。
- 连锁共享原始 `action_id` 是安全的：Resources 按 `(action_id, target_id, event_kind)` 去重，不同桶命中不同 target 不会被误去重。
- **遍历顺序是全局距源头近→远**（最小堆，平局 instance_id 升序），不是递归深度优先；这保证 `max_total_explosions_per_chain` 裁剪最远的桶、"前 N 个 VFX"选择确定、AC 可复现。

**Example:** 玩家主炮打爆桶 A（radius 120，damage 50，chain_radius=96，depth=0），A 连锁半径内有桶 B（radius 100，damage 40）和一个敌人；B 连锁半径内有桶 C（damage 30）。结算：A 对敌人 0–50 伤（按距离）、引爆 B；B 引爆 C；C 无连锁半径内桶，链结束。3 次爆炸，3 个独立 batch_id，共享玩家 instigator、instigator_position 和主炮 action_id；若源头是激光（override_batch_id=激光终点批次, feedback_profile_override=LASER_BEAM），则 3 次爆炸的击杀全部带 LASER_BEAM profile、不产能，仅源头终点爆炸使用注入的 batch_id。

### F.3 遮挡判定

Uses `PhysicsRayQueryParameters2D` with `Array[RID]` excludes (Godot 4.6 — passing Nodes silently fails).

```
is_occluded(origin, target, explosive_node):
    query = PhysicsRayQueryParameters2D.create(origin, target.global_position, WALLS)
    query.exclude = [explosive_node.get_rid(), target.get_rid()]
    query.collide_with_areas = false
    query.collide_with_bodies = true
    return space_state.intersect_ray(query) is not empty
```

- 只遮挡**静态 WALLS 层**；可破坏环境（Destructible Env #16）在 MVP 不参与爆炸遮挡/伤害，其交互推迟到 #16 GDD（见 OQ-2 / Core Rule 10）。
- 爆炸不因遮挡而中断连锁——遮挡只影响"这一个目标是否受伤"，被墙挡住的桶若在另一爆炸的连锁半径内仍会被那一爆引爆（注意：被遮挡的桶如果是 F.1 的命中候选且被跳过，它就不会进 chain_queue；连锁传播依赖的是无遮挡的桶间视线，符合"爆炸绕过墙角但不穿墙伤人"的直觉）。
- raycast 受 F.1 的 `max_raycasts_per_explosion` / `max_total_raycasts_per_frame` 预算约束；超预算的远候选不做遮挡检查、直接结算。

**Example:** 桶在墙后，玩家在墙另一侧打爆另一个桶；intersect_shape 返回墙后桶，但 raycast 见墙→不对桶造成伤害、不把它加入连锁队列。若有桶在墙的同一侧，则正常连锁。

## Edge Cases

- **如果两个爆炸同一帧命中同一目标**：伤害全额叠加，不设上限（鼓励聚怪炸群，Damage Resolution 已规定）；hit-stop 取最大值不叠加；**击退力向量求和**（每个爆炸的击退向量来自 #12 F-9，求和后由 #12 clamp 到玩家位移上限）。
- **如果连锁成环（A 引 B、B 引 A）**：visited 集合保证每个桶每帧只爆一次；B 爆时 A 已 visited，不再回爆。
- **如果连锁深度耗尽但还有桶**：剩下的桶不爆（被 `depth > source_max_chain_depth` 钳制）；它们仍可被后续单独命中引爆。
- **如果连锁总数耗尽但还有桶**：优先队列已爆 `max_total_explosions_per_chain`(32) 个，后续桶不爆（被总数硬上限钳制，裁掉的是距源头最远的）；它们仍可被后续单独命中引爆。被纳入的 32 个全部造成全额伤害，不裁剪伤害。
- **如果爆炸中心在墙内/贴墙**：raycast 遮挡正常工作；explosion_radius 不被墙裁剪，墙后目标被遮挡但同象限目标正常受伤。
- **如果玩家引爆的桶波及另一玩家（双人）**：instigator=玩家，#12 友军判定→0 伤害 + Tier C 推开，不造成误伤；连锁爆炸同样继承 instigator 和 instigator_position（供助攻判定）。
- **如果爆炸波及玩家自己**：自伤关闭（Damage Resolution CR-1），0 伤害但有推开力；鼓励贴脸激进打法（Pillar 3）。
- **如果 0 伤害外圈命中桶**：不引爆桶（连锁只认 d ≤ chain_radius，外圈 d > inner_radius ≥ chain_radius 默认），只触发涟漪视觉 + Tier B。
- **如果桶在 EXPLODING 同帧再次受伤/被命中**：visited（instance_id 键）在任何副作用前置位，拦截重入，只结算一次；碰撞同帧禁用（States 表）双保险。
- **如果敌人炮弹/爆炸/冲撞命中标准桶**：**不引爆**（Pillar 3，Core Rule 9）；弹体被桶碰撞阻挡/消耗，播放火花+桶晃动反馈；桶无 HP、不受伤、不销毁。标准桶只响应玩家来源。
- **如果 instigator 在连锁结算前被 queue_free**：CombatEventBus 信号用实例 ID 而非 Node 引用；无效 instigator 视为 null（非友军），不崩溃（沿用 #12 is_instance_valid 规则）。visited 用 instance_id 也不受影响。
- **如果 Explosive 没有 DamageableComponent（MVP 所有桶都是如此）**：F.1 只对 `"damageable"` 组目标提交伤害；无 DamageableComponent 的 Explosive 仍可被连锁半径内的爆炸波及而引爆（不提交伤害）。
- **如果激光引爆桶**：该爆炸及其全部连锁击杀带 `feedback_profile=LASER_BEAM`，Resources 据此发放 0 能量/连击/助攻（#3 硬契约）；终点源头爆炸使用激光注入的 override_batch_id，连锁子桶各自分配 batch 但 profile 全为 LASER_BEAM；视觉仍是正常爆炸（但音频用冷色 laser-explosion profile，见 V.4）。
- **如果反弹弹引爆桶**：instigator=弹反玩家，profile=EXPLOSION，击杀正常产能（反弹弹是玩家合法进攻）。
- **如果爆炸在 Dying 实体上**：#12 忽略伤害、不重复死亡流程；爆炸查询可返回 Dying 实体但 take_damage 幂等。
- **如果配置了负/零 radius 或 damage**：Config 加载时 radius clamp 到 EPSILON、chain_radius clamp 到 ≥0（0=不连锁）、damage clamp 到 0（沿用 #12 防除零/负伤规则）；零伤害爆炸只出视觉不造成伤害。
- **如果同屏爆炸过多**：伤害全部结算不裁剪；raycast 受 `max_total_raycasts_per_frame` 预算约束（超预算的远候选跳过遮挡检查）；**VFX 跨帧排队**（V.2，每帧最多 `max_concurrent_explosions` 个完整特效，其余排到后续帧，不降级）；屏幕震动由 VFX/Camera 每帧取最强一次、命中音 ≤6 叠（沿用 #12 max_concurrent_hit_sounds）、爆炸轰鸣独立 ≤4 叠且每层衰减。
- **如果连锁中两个爆炸同帧命中同一目标**：伤害全额叠加（#12 已规定）；同帧多爆的处理顺序由优先队列距源头近→远、平局 instance_id 升序确定（确定性，不依赖物理查询返回顺序），保证自动化测试可复现。
- **如果 CombatEventBus 订阅者在回调中尝试触发爆炸**：被重入契约禁止（Interactions 表）；必须 `call_deferred` 到下一物理帧，以防遍历中污染链状态。

## Dependencies

### 上游依赖（本系统依赖它们）

| 系统 | 硬度 | 数据接口 |
|---|---|---|
| **Damage Resolution (#12)** | 硬 | `take_damage(EXPLOSION, explosion_distance, explosion_radius, action_id, batch_id, feedback_profile)`；#12 独占 F-7 距离衰减纯函数、内外圈、保底 1 伤、无敌/友军/自伤。#5 只做空间查询、只传原始几何。 |
| **CombatEventBus (ADR-0004)** | 硬 | `allocate_action_id()`/`allocate_batch_id()`；爆炸内击杀经 #12 发布 `combat_entity_died`。 |
| **Config (#26)** | 硬 | 爆炸数值从 `explosions.tres` 读取。 |
| **Tank Movement (#1)** | 软 | 冲撞可引爆桶；击退力由 #12 算出、移动系统积分。 |

### 下游依赖（它们依赖本系统）

| 系统 | 硬度 | 数据接口 |
|---|---|---|
| **Charged Weapon (#3)** | 硬 | `trigger_explosion(instigator, position, config, action_id, override_batch_id, feedback_profile_override=LASER_BEAM, instigator_position)`；#5 必须把 override 传播到整链。 |
| **Armor Counter (#4)** | 软 | 反弹弹命中桶正常引爆；爆炸 AoE 不可弹反（#4 声明）。 |
| **Primary Weapon (#2)** | 软 | 子弹命中检测识别 `EXPLOSIVES` 层即调用 `trigger_explosion()`（非 take_damage）；携带 instigator/action_id。 |
| **Destructible Env (#16)** | 软 | 爆炸调用可破坏物 `damage(amount, position)`；#16 拥有破坏/掉落。 |
| **Enemy AI (#11)** | 软 | 敌人被爆炸伤害走 #12；敌弹被桶阻挡消耗；敌携桶是 post-MVP Explosive 变体。 |
| **VFX (#24) / Audio (#23)** | 硬 | 订阅爆炸事件（位置、半径、内圈命中数、连锁深度、profile）；VFX/Camera 聚合屏震。 |

### 双向一致性检查

- **Damage Resolution (#12)**：#12 独占 F-7、内外圈、explosion_distance/explosion_radius 契约一致 ✅；#5 不重复查询物理空间的所有权规则一致 ✅。**本次修订要求 #12 CR-6 `take_damage()` 签名新增 `explosion_distance: float = -1.0` 与 `explosion_radius: float = 0.0` 两个形参**（#5 只传原始几何，factor 由 #12 计算），使 #5 不必自己算 factor、#12 能正确判定内圈保底 1 伤——这是 #5+#12 协调修改，由 ADR-0013 冻结；#12 现有 prose（行 201）声称爆炸查询所有权与 factor 归属，本次修订让签名与 prose 一致。
- **Charged Weapon (#3)**：action_id 透传、override_batch_id 仅源头独立成批、feedback_profile_override=LASER_BEAM 整链传播——本 GDD Core Rule 8 + F.2 已固化 ✅。
- **Armor Counter (#4)**：爆炸不可弹反、反弹弹（玩家来源）正常引爆桶——一致 ✅。
- **Pillar 3（敌弹不引爆）**：标准桶无 HP、只响应玩家来源、敌弹被阻挡消耗加视觉反馈（Core Rule 9），与 game-concept Pillar 3「主动进攻胜过被动生存」一致 ✅。
- **Destructible Env (#16)**：交互推迟到 #16 GDD，MVP 不冻结契约（Core Rule 10、OQ-2）——避免在 #16 未设计时提前冻结错误接口 ✅。

## Tuning Knobs

所有数值通过 Config (#26) 外部化，运行时可调。MVP 默认值供原型使用。

| 旋钮 | 符号 | 默认 | 安全范围 | 过高的后果 | 过低的后果 |
|---|---|---|---|---|---|
| 桶爆炸半径 | explosion_radius | 120px | 48–256 | 全屏炸、遮挡失效 | 炸不到聚堆敌人 |
| 桶基础伤害 | base_damage | 50 | 10–200 | 桶伤害碾压主炮 | 引爆无意义 |
| 内圈比例 | EXPLOSION_INNER_RATIO | 0.8 | 0.5–0.95 | 外圈太薄 | 伤害区过大、外圈涟漪无意义（真相源 #12） |
| 连锁半径 | chain_radius | =inner_radius | 0–256 | 全屏连锁 | 桶连不起来（F.1 用它判定连锁，0=不连锁） |
| 最大连锁深度 | max_chain_depth | 4（源头值封顶全链） | 0–8 | 连锁不可控/性能尖峰 | 没有"一串三"爽感 |
| **单链总爆炸上限** | max_total_explosions_per_chain | 32 | 8–128 | 单帧爆炸过多掉帧 | 大连锁被砍（优先队列裁最远；被纳入的桶全伤害） |
| **每爆遮挡射线** | max_raycasts_per_explosion | 8 | 0–32 | raycast 风暴 | 远目标不查遮挡（默认可见） |
| **单帧总遮挡射线** | max_total_raycasts_per_frame | 256 | 32–1024 | 单帧 raycast 超预算 | 更多目标跳过遮挡检查 |
| 屏震幅度 | shake_magnitude | ±5px | 0–12 | 晕动症/可读性差 | 爆炸没分量 |
| 屏震时长 | shake_duration | 300ms | 100–600 | 打断节奏 | 无感 |
| 命中停顿 | hitstop_ms | 60ms | 0–120 | 卡顿 | 爆炸不够重（注：爆炸走 #12 全局 0.8x，非 Duang 全冻；仅爆炸造成击杀或命中≥2敌人时触发全局慢镜） |
| **每帧新完整 VFX 上限** | max_concurrent_explosions | 8 | 3–24 | 单帧 VFX 尖峰 | 连锁 VFX 排队太久（**此值门控每帧新启动的完整 VFX 数**，超出排到下一帧，不降级） |
| **最大同时存活粒子** | max_alive_particles | 1024 | 256–4096 | GPU/fill-rate 超预算 | 特效单薄（按全战场所有爆炸 VFX 合计，非每帧发射数） |
| **焦痕池上限** | max_scorch_decals | 32 | 8–128 | 显存/draw call 泄漏 | 战场不留痕（LRU 回收，MultiMeshInstance2D 合批） |
| 遮挡射线开关 | occlusion_raycast | true | bool | 关闭→隔墙炸 | 开启→边缘误判 |

**旋钮交互：**
- `explosion_radius` × `chain_radius` 共同决定连锁覆盖；chain_radius 可独立于伤害半径调紧/调松（默认=inner_radius），两者同调大时警惕全屏炸。
- `max_chain_depth`（跳数）与 `max_total_explosions_per_chain`（总数）是双重硬保险，共同防止桶阵分支爆炸失控；性能预算上总数上限优先（它直接约束 intersect_shape 次数）。
- 桶伤害应**显著高于**单发主炮（鼓励用桶）但**低于**满蓄激光（激光是终极兑现）；在 #2 Primary Weapon 设计时冻结比例（建议 barrel = MAIN_GUN × ~1.67），当前 50 为占位。
- 屏震由 VFX/Camera 每帧取所有爆炸请求的最大值（不叠加）；hit-stop 遵循 #12 合并规则（同帧取最强，不叠加）。
- raycast 上限把单帧物理查询开销控制在预算内；intersect_shape 开销随重叠体数变化，需在 vertical slice 用真实密度 profiling（4.6.3 spike，见 ADR-0013），不能假设恒为 0.02ms。

## Visual/Audio Requirements

> 视觉锚点：高清像素重装烟火（art bible §1–3）。爆炸是 Pillar 2 的核心反馈，权重高于主炮命中、低于 Duang 金色全冻（Duang 是全游戏最高感官权重一拍）。坦克轮廓始终清晰，反馈优先于装饰。

### V.1 爆炸 VFX 时间轴（单次，~500ms）

| 时刻 | 时长 | 效果 | 规格 |
|---|---|---|---|
| 0ms | 1–2 帧 | 中心闪光 | 亮白→橙，≤8px 核心，Additive 但受全局 additive 亮度上限约束（不淹没坦克轮廓）；触发 hit-stop（仅击杀/多杀时全局慢镜） |
| 0–250ms | 250ms | 火球扩张 | 从 0 扩张到 explosion_radius，橙→红→暗烟，像素粒子（SDF 圆或离散帧尺寸，避免亚像素缩放糊化） |
| 0–300ms | 300ms | 金属碎片 | 混合方案：≤16 片小 RigidBody2D（3–6px，带碰撞，银灰+橙色，200–400px/s，对象池）+ 其余 GPU 粒子（无碰撞）；刚体碎片全局同帧 ≤16 |
| 0–400ms | 400ms | 烟雾 | 灰褐烟团上升，低透明度，不遮挡坦克轮廓 |
| 0ms 起 | 持续 | 焦痕贴花 | 深色圆形焦痕留在地面，~0.8×radius，淡出数秒；从 `max_scorch_decals`(32) MultiMesh 池分配，LRU 回收 |
| 0–300ms | — | 外圈涟漪 | 每个爆炸一个扩散环（在 explosion_radius 处向外），无伤害，视觉提示"差点命中"；非每目标一个 |

### V.2 连锁爆炸可读性

- 伤害同帧结算，但**视觉按深度轻微错开**（每跳延迟 30–50ms），让玩家眼睛能读出"炸成一串"；视觉 stagger 总时长 ≤300ms（深度 4 约 120–200ms，留余量）。
- 连锁深度 ≥2 时，每跳火球色调略向品红/亮偏移（**不向纯白偏移**，避免与玩家受击闪白、Duang 金色冲突）、音高略升，强化"越连越猛"。
- 连锁计数浮字（"×3 CHAIN"，见 UI）。
- **VFX 跨帧排队（不降级）**：连锁所有爆炸的伤害都在同帧全额结算；VFX 请求按 F.2 爆序收集到队列，由 VFX(#24) 每帧最多启动 `max_concurrent_explosions`(8) 个**完整**火球/碎片/焦痕，其余排到后续帧（配合视觉 stagger，正常连锁不会同帧超 8 个；等距桶阵才排队）。**没有"单帧闪光降级"**——兑现时刻的每个爆炸最终都播完整特效。总粒子受 `max_alive_particles`(1024) 约束（同时存活数，非每帧发射数），draw call 通过全局 `GPUParticles2D(local_coords=false)` + `MultiMeshInstance2D`（焦痕/碎片）合批控制在 ≤16（不含飘字）。
- VFX 节点（`ExplosionEffect.tscn`）world-parented、对象池化，在伤害/连锁结算完成后的同帧末尾批量申请（仅记录请求+位置快照），不在伤害遍历中实例化（避免单帧 hitch）。

### V.3 屏震与命中停顿

- 屏震：±5px/300ms（可配），FastNoiseLite FBm（pink/1/f 近似）；Duang 期间屏震暂停（沿用 #4）。**VFX(#24)/Camera 是聚合点**：每帧收集所有爆炸的 shake 请求取最大值，发一次给 Camera，不叠加。
- Hit-stop：爆炸**造成至少 1 次击杀或命中 ≥2 敌人**时触发 **0.8x 全局慢镜 60ms**（Damage Resolution CR-3 既有全局 hit-stop 档），不是 Duang 的 0 全冻；单目标擦边伤害不触发全局慢镜。同帧多爆取最大值不叠加。
- 低血量/大爆炸可加额外屏幕闪光，但受全局 additive 亮度上限约束，不得淹没坦克轮廓。

### V.4 音频（分层）

| 层 | 方向 | 混音 |
|---|---|---|
| 低频轰鸣 | **80–160Hz**（不用 60–120Hz，笔记本/桌面扬声器可重现）+ 240–480Hz 谐波层保证小喇叭可听 | 基线 **-12dB**，提供重量 |
| 金属破碎 | 2–4kHz 碎裂噪声，50ms 起音 | -8dB |
| 连锁音 | 每跳音调 +1 半音，**cap +5 半音**（深度>4 保持），强化递进 | -10dB，**≤4 同时**（新触发切断最远的） |
| 外圈涟漪 | 短促"噗"，仅外圈接触时 | -18dB，**≤2/爆炸**（最近 2 个接触点） |

- 同帧多爆炸：命中音按 `max_concurrent_hit_sounds`（#12，默认 6）裁剪；低频轰鸣独立上限 `max_concurrent_explosion_booms=4`（不与命中音共享配额），**每层叠加 -3dB 能量衰减**（4 层 = -12 - 3 - 3 - 3 = -21dB 等效，不削波），并经**硬限幅器 ceiling -3dBFS**；优先级：近玩家 > 多杀 > 远。**Duang 触发时所有爆炸 boom 侧链 duck -18dB / 150ms 恢复**，突出 Duang 最高权重。
- **爆炸 SFX 一律 `ignore_time_scale = true`**：0.8x hit-stop 与 Duang `time_scale=0` 不改变爆炸音的音高/时长；Duang 全冻期间对在播爆炸音做低通扫频（2kHz→800Hz→2kHz）表达"时间凝固"而非暂停/爆音。
- **激光引发的爆炸用独立冷色 audio profile**：切掉 <120Hz 低频，主能量 200–800Hz + 2kHz 电离谐波，基线比普通爆炸低 6dB，冷调混响尾——与激光冷蓝视觉一致，且"不抢 Duang 风头"；不带额外能量音效。
- 同帧多 boom 的 10ms 去相位间隔避免波峰叠加；音频与 VFX stagger 同步。

### V.5 性能与无障碍

- 粒子/碎片对象池化、shape/查询参数按 radius 缓存复用（勿每次爆炸新建 CircleShape2D/PhysicsShapeQueryParameters2D，exclude RID 数组也复用清空）；单次完整爆炸 ≤30 粒子发射、≤2 draw call。
- 三层硬上限保证 60FPS：`max_total_explosions_per_chain=32`、`max_raycasts_per_explosion=8`、`max_total_raycasts_per_frame=256`；VFX 用 `max_alive_particles`(1024) + `max_scorch_decals`(32) 约束 GPU/显存。**intersect_shape 真实开销需 vertical slice profiling（ADR-0013 spike），1.66ms 仅为占位估算。**
- "减少动效"选项：屏震降至 ≤1px、火球不扩张只闪一帧（≤60% 亮度）、**关闭焦痕、关闭 RigidBody2D 碎片、烟雾粒子数减半、hit-stop ≤20ms**（沿用 #3/#4 无障碍规则并补齐遗漏项）。
- **光敏（硬安全规格）**：任意 100ms 滑动窗口内全屏闪光 ≤3 次（≤10Hz，远低于 3–30Hz 风险带）；单次闪光 ≤85% 亮度、≤85ms；连锁 stagger 不得产生周期性高频闪烁；提供"关闭所有全屏闪光"开关。

📌 **Asset Spec** — Visual/Audio requirements are defined. After the art bible §5–9 are approved, run `/asset-spec system:explosions` to produce per-asset descriptions (registry IDs, sample-pool sizes, 2D panning, attenuation curves, priority values, hex colors).

## UI Requirements

Explosions 不拥有独立屏幕，只提供战斗反馈层元素：

| UI 元素 | 内容 | 位置/形态 |
|---|---|---|
| 连锁计数（可选） | "×N CHAIN" 浮字，深度 ≥2 时出现 | 世界空间最后一跳爆炸点上方，300ms 淡出 |
| 多杀/连击 | 由 Resources (#13) 经 CombatEventBus 驱动，#5 不直接发 | HUD 战斗反馈层 |
| 伤害数字 | 每个命中目标的伤害飘字 | 由 #12/HUD 拥有，#5 只传数据 |

- 不阻断操作、不用模态。
- 双人模式：连锁浮字颜色/位置归属于 instigator 派系，避免混淆。

> 📌 UX Flag — Explosions: contributes transient combat feedback to the HUD. The HUD UX spec (`design/ux/hud.md`, created via `/ux-design hud`) owns layout; stories cite the UX spec, not this GDD directly.

## Acceptance Criteria

### 逻辑/集成（可自动化测试）

- **AC-Exp-01（触发即爆）** GIVEN 一个爆炸桶，WHEN 被玩家主炮子弹/反弹弹/冲撞直接命中（命中检测到 EXPLOSIVES 层）或被激光段内查询到，THEN 该桶在当帧进入 EXPLODING 并完成结算。
- **AC-Exp-02（范围查询）** GIVEN 爆炸半径 120、内圈 96（#12 计算）、基础伤害 50，三个敌人分别在 0/60/110px，WHEN 爆炸，THEN #5 向每个目标调 `take_damage(EXPLOSION, explosion_distance=<d>, explosion_radius=120)`：0px 受 50 伤、60px 受 18 伤（50×(1−60/96)=18.75→floor=18）、110px 受 0 伤害 + Tier B 涟漪（factor/保底/内外圈全部由 #12 计算）。
- **AC-Exp-03（伤害归 #12）** GIVEN 任意爆炸，WHEN 结算，THEN #5 只做 intersect_shape + 遮挡 raycast 并传原始 `explosion_distance`+`explosion_radius`，最终扣血/factor/无敌/友军/自伤/保底全部由 Damage Resolution 处理；#5 不自行计算 factor 或扣血。
- **AC-Exp-04（连锁半径）** GIVEN 桶 A 爆炸，桶 B 在 A 的 chain_radius 内但在 inner_radius 外（chain_radius 配为 > inner_radius），桶 C 在 chain_radius 外，WHEN A 结算，THEN B 被引爆（连锁认 chain_radius）、C 不被引爆。默认 chain_radius=inner_radius 时连锁只认内圈。
- **AC-Exp-05（同帧连锁）** GIVEN A→B→C 三个桶互相在连锁半径内，WHEN A 被引爆，THEN 三桶在同一物理帧全部爆炸（优先队列，不跨帧伤害；通过测试缝 `exploded_frame_ids` 验证三桶帧号一致）。
- **AC-Exp-06（visited 防环）** GIVEN A 和 B 互相在对方连锁半径内，WHEN A 爆，THEN B 爆一次、A 不被 B 重新引爆；visited 以 instance_id 为键，在任何 take_damage 前置位。
- **AC-Exp-07（深度钳制，源头封顶）** GIVEN **源头桶** `max_chain_depth=2` 且存在 A(depth0)→B→C→D 四桶链（即使 B/C 自己的 max_chain_depth 更大），WHEN A 爆，THEN A、B、C 爆（depth 0/1/2，均通过 `depth > source_max_chain_depth=2` 守卫），D 不爆（depth 3 > 2）。
- **AC-Exp-08（各桶独立 config）** GIVEN A(damage 50) 连锁 B(damage 20)，WHEN 结算，THEN A 的目标受 A 配置伤害、B 的目标受 B 配置伤害，不沿用 A 的数值；instigator/action_id/feedback_profile_override/instigator_position 全链共享。
- **AC-Exp-09（instigator 链继承）** GIVEN 玩家主炮打爆 A，A 连锁 B 击杀敌人，WHEN 结算，THEN 所有击杀的 instigator=玩家、instigator_player_id=玩家槽位（正确计玩家击杀/友军免伤/产能/助攻），不是桶 A/B。
- **AC-Exp-10（独立 batch_id）** GIVEN 一次连锁 N 个桶，WHEN 结算，THEN 每个桶的范围伤害有各自独立 batch_id（子桶 override_batch_id=-1 自分配），但共享原始 action_id；仅激光终点源头爆炸使用注入的 override_batch_id。
- **AC-Exp-11（遮挡）** GIVEN 敌人在静态墙后、桶在墙前，WHEN 桶爆，THEN raycast（Array[RID] exclude）见墙→敌人不受伤害；墙同侧敌人正常受伤。遮挡 raycast 受每爆 8 条/帧 256 条预算约束，超预算的远候选不查遮挡直接结算。
- **AC-Exp-12（自伤关闭）** GIVEN 玩家在自己引爆的爆炸中心（distance 0），WHEN 结算，THEN 玩家受 0 伤害，仅受推开力。
- **AC-Exp-13（友军免伤）** GIVEN P1 引爆的爆炸波及 P2，WHEN 结算，THEN P2 受 0 伤害 + Tier C 推开。
- **AC-Exp-14（0 伤外圈不引爆）** GIVEN 桶 B 在 A 外圈（d > inner_radius ≥ 默认 chain_radius），WHEN A 爆，THEN B 不爆（外圈涟漪无伤害不触发）。
- **AC-Exp-15（激光契约：profile 传播）** GIVEN 激光引爆桶 A 并连锁 B、C，WHEN Resources 结算这些爆炸的击杀，THEN 每一次爆炸及其击杀的 `DamageEvent.feedback_profile == FEEDBACK_PROFILE_LASER_BEAM(4)`（由 #5 传播 override，非按 instigator 推断），因此发放 0 能量/连击/助攻。
- **AC-Exp-16（激光终点独立批次）** GIVEN 激光发射，WHEN 结算，THEN 光束 DIRECT 伤害 batch_id=-1、终点源头爆炸有独立 batch_id（通过 override_batch_id 注入），二者不共批；连锁子桶各自分配 batch。
- **AC-Exp-17（反弹弹引爆正常产能）** GIVEN Duang 反弹弹打爆桶并击杀，WHEN 结算，THEN profile=EXPLOSION、instigator=弹反玩家，该击杀正常产能（与激光不同）。
- **AC-Exp-18（同帧多爆叠加与确定性排序）** GIVEN 两个爆炸同帧命中同一敌人、各 20 伤，WHEN 结算，THEN 敌人共受 40 伤害（全额叠加，无上限），hit-stop 取最大值；遍历按距源头近→远、平局 instance_id 升序确定序，不依赖 intersect_shape 返回顺序（测试可复现）。
- **AC-Exp-19（敌弹不引爆标准桶）** GIVEN 敌人发射的弹体/敌人的爆炸/敌人冲撞命中标准爆炸桶，WHEN 结算，THEN 桶**不引爆**（Pillar 3：标准桶只响应玩家来源）；弹体被桶碰撞阻挡/消耗、播放火花+桶晃动反馈，桶无 HP 不受伤不销毁。
- **AC-Exp-20（连锁总数硬上限 + 最远裁剪）** GIVEN 一个**分支**桶阵：源头 S 近处 A(50px) 有 30 个子代，另有 B/C/D/E/F 在 51px 无子代，使可达桶数 > `max_total_explosions_per_chain`(32)，WHEN 连锁结算，THEN 恰好 32 个桶爆炸（优先队列保证 B-F 等距源头更近的桶全部纳入，被裁的是距源头最远的）、全部造成全额伤害，其余不爆；伤害不被裁剪，仅查询数量被钳制。
- **AC-Exp-21（零/负配置 clamp）** GIVEN 桶配置 radius≤0、damage<0 或 chain_radius<0，WHEN Config 加载，THEN radius clamp 到 EPSILON、damage clamp 到 0、chain_radius clamp 到 ≥0（0=不连锁）（沿用 #12 防除零/负伤规则）；零伤害爆炸只出视觉不造成伤害。
- **AC-Exp-22（instigator 中途失效）** GIVEN instigator 在连锁结算中被 queue_free，WHEN 后续桶结算，THEN 不崩溃，instigator_id=-1 视为非友军正常结算（沿用 #12 is_instance_valid）。
- **AC-Exp-23（Dying 实体幂等）** GIVEN 爆炸命中已 Dying 实体，WHEN 结算，THEN #12 忽略伤害、不重复死亡流程、触发 Tier B；take_damage 幂等。
- **AC-Exp-24（无 DamageableComponent 的 Explosive）** GIVEN 一个无 DamageableComponent 的 Explosive（MVP 所有桶如此）在连锁半径内，WHEN 被爆炸波及，THEN 它仍可被连锁引爆（F.1 不要求其有 damageable 即可入队），但不对其提交 take_damage。
- **AC-Exp-25（F.1 Godot 4.6 API）** GIVEN 实现爆炸查询，WHEN 代码审查/4.6.3 spike，THEN 使用 `PhysicsShapeQueryParameters2D` 对象（非位置参数）、`collide_with_bodies=true`、`exclude` 为 `Array[RID]`（`.get_rid()`，非 Node）；遮挡 raycast 同样用 RID exclude。
- **AC-Exp-26（action_id 去重安全）** GIVEN 一条连锁的多次爆炸共享 action_id 但命中不同 target，WHEN Resources 去重，THEN 各 target 的击杀分别结算（去重键为 `(action_id, target_id, event_kind)`，非仅 action_id），不被误去重。
- **AC-Exp-27（桶无 HP 战术实体）** GIVEN 标准爆炸桶，WHEN 检查组件，THEN 桶不挂载 DamageableComponent、不在 `"damageable"` 组、无 current_health；敌人持续射击桶任意时长，桶不销毁、不爆炸（仅播放阻挡反馈）。
- **AC-Exp-28（距源头优先队列，非 DFS）** GIVEN 分支桶阵中一个近源头但深的分支与多个更近的兄弟桶，WHEN 连锁，THEN 爆炸顺序严格按距源头欧氏距离升序（平局 instance_id 升序），不出现"先耗尽某深分支再回兄弟"的 DFS 行为。
- **AC-Exp-29（碰撞同帧禁用）** GIVEN 桶进入 EXPLODING，WHEN 同帧另一爆炸做 intersect_shape，THEN 该桶因 `collision_layer=0` 不被返回（visited 双保险），不会被二次连锁。
- **AC-Exp-30（签名冻结）** GIVEN 任意调用方，WHEN 调用 `trigger_explosion`，THEN 签名为 `(instigator, position, config, action_id=-1, override_batch_id=-1, feedback_profile_override=-1, instigator_position=Vector2.ZERO)`；`-1` 哨兵表示无外部注入；不存在其他变体签名。
- **AC-Exp-31（击退向量求和）** GIVEN 两个爆炸同帧命中同一敌人，WHEN #12 计算击退，THEN 两个爆炸的击退力向量求和后再 clamp（非取最大、非各自独立位移）。

### 操作与视觉/音频/安全（人工验证，ADVISORY）

- **AC-Exp-32** GIVEN 一次爆炸，THEN 火球/碎片/焦痕/屏震按 V.1 播放，坦克轮廓始终清晰（additive 不过曝）。
- **AC-Exp-33** GIVEN 深度 ≥2 的连锁，THEN 视觉按跳轻微错开（30–50ms，总时长 ≤300ms），玩家能读出"炸成一串"，且伤害仍同帧；所有爆炸最终都播完整 VFX（跨帧排队，无单帧闪光降级）。
- **AC-Exp-34** GIVEN "减少动效"开启，THEN 屏震 ≤1px、hit-stop ≤20ms、无焦痕、无刚体碎片、烟雾减半、闪光 ≤60% 亮度。
- **AC-Exp-35（光敏）** GIVEN 任意连锁（含 32 桶极端），THEN 任意 100ms 窗口全屏闪光 ≤3 次、单次 ≤85% 亮度/≤85ms、无周期性高频闪烁；"关闭全屏闪光"开关生效。
- **AC-Exp-36（音频不削波）** GIVEN 4 个爆炸轰鸣同帧叠加，THEN 经每层 -3dB 衰减 + 硬限幅 -3dBFS 后无削波；Duang 触发时 boom 侧链 duck。
- **AC-Exp-37（激光爆炸冷色音）** GIVEN 激光引爆的爆炸，THEN 音频用冷色 profile（<120Hz 切掉、200–800Hz、-6dB），与普通暖色爆炸可听区分。

### 测试缝（实现时必须提供）

参照 charged-weapon.md 的测试缝模式，组件须暴露以下确定性测试入口（GUT 注入用，不进入 release 输入路径）：

| 测试缝 | 用途 | 支撑 AC |
|---|---|---|
| `PhysicsQueryWrapper` 可注入 | 预设 intersect_shape / raycast 命中与遮挡结果，不依赖真实关卡几何；对测试隐藏 CircleShape2D/RID 细节 | 02/04/11/25 |
| `exploded_ids`（按爆顺序的 instance_id 数组） | 断言哪些桶爆了、距源头优先顺序 | 05/06/07/20/28 |
| `exploded_frame_ids`（桶→物理帧号） | 断言同帧结算（伤害） | 05 |
| `damage_events`（替身记录每次 take_damage 的 amount/damage_type/explosion_distance/explosion_radius/action_id/batch_id/feedback_profile/instigator_id） | 断言原始几何交接、批次、profile、instigator | 02/03/08/09/10/15/16/17/18/26 |
| `visited`（只读 instance_id 集合） | 断言防环/不重复爆 | 06/29 |
| `current_chain_depth` / `chain_exploded_count` | 断言深度/总数钳制 | 07/20 |
| `raycast_count`（本帧遮挡 raycast 数） | 断言 raycast 预算 | 11/20 |
| `vfx_request_order`（VFX 请求顺序+排队帧号） | 断言跨帧排队不降级 | 33 |
| 确定性 `advance_physics_frames(n)` | 推进物理帧，验证原子性与同帧结算/VFX 排队 | 05/33 |
| Config 注入（radius/damage/chain_radius/max_chain_depth/各上限） | 边界值测试（0/负/最大/分支） | 21 |
| CombatEventBus 可注入替身 | 预设 allocate_action_id/batch_id 返回值，不依赖真实 autoload | 10/16/26 |

## Open Questions

| # | 问题 | 负责人 | 目标解决时机 |
|---|---|---|---|
| OQ-1 | **敌人死亡是否殉爆**？MVP 只做无 HP 爆炸桶；若敌人携带桶/死亡爆炸，需在 Enemy AI (#11) 定义（可能为有 HP 红色敌用桶变体）。 | game-designer | Enemy AI #11 |
| OQ-2 | **可破坏墙**与爆炸的交互（爆炸伤害墙、遮挡、墙碎后二次爆炸/掉落）**推迟到 Destructible Env (#16) GDD 设计**；MVP 不冻结该契约，F.1/F.3 mask 不含可破坏物层（2026-08-05 复审裁定）。 | game-designer | #16 GDD |
| OQ-3 | **连锁深度/半径/总数默认值**（MVP 暂定 depth=4 / chain_radius=inner_radius / total=32）需 vertical slice 调参验证"一串三"爽感 vs 全屏失控/性能；intersect_shape 真实开销需 profiling。 | systems-designer | vertical slice |
| OQ-4 | ✅ **已解决（2026-08-05 复审）**：标准爆炸桶**只被玩家来源伤害引爆**，敌人弹体/爆炸/冲撞不引爆（Pillar 3：禁止"躲桶后等敌人自炸"的被动打法）。桶为无 HP 战术实体，敌弹被阻挡消耗加火花反馈。敌人互爆桶作为 post-MVP 视觉区分变体（红色敌用桶）由 Enemy AI #11 / #16 定义。 | game-designer | 已解决 |
| OQ-5 | **冲击波推开玩家/敌人的力度曲线**是否与距离衰减挂钩，还是固定力——移交移动系统/Damage Resolution F-9 时确定。 | gameplay-programmer | 实现期 |
| OQ-6 | **终点爆炸贴墙时半径是否被墙裁剪**（当前实现不裁剪，只遮挡目标）——vertical slice 验证可读性。 | game-designer | vertical slice |
| OQ-7 | **`chain_id` 跨桶经济递进**：economy-designer 建议新增贯穿全链的 chain_id 驱动连击倍率递进；creative-director 裁定 post-MVP（"一串三"幻想由 VFX 递进+"×N CHAIN"浮字承担，避免扰动刚稳定的 #13 经济）。验证标准：vertical slice 若实测连锁经济感空洞再加。 | economy-designer / game-designer | post-MVP / vertical slice |
