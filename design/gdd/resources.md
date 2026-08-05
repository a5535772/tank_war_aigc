# Resources (资源系统) — System #13

> **Status**: Revised (post-review, pending approval)
> **Author**: User + Claude (`/design-system`, lean mode; `/design-review`, full mode)
> **Last Updated**: 2026-08-04 (synced with Armor Counter #4 and Charged Weapon #3: Duang reward 20→70 with per-extra-reflect scaling, free parry stock, full-charge-only laser model; old 20–100 tiered charge removed)
> **Implements Pillar**: Pillar 3 (主动进攻胜过被动生存) — rewards aggressive play, kills, weakpoint hits, and chain explosions; fuels Duang counter and charged weapon usage

## Overview

资源系统是《钢铁怒火：突击核心》进攻激励闭环的核心枢纽，负责管理战斗中玩家通过击杀、弱点命中、连锁爆炸、Duang弹反和冲撞碾压获得的"怒火能量"资源，为装甲反冲（Duang）和充能武器提供消耗。系统完全服务于Pillar 3（主动进攻胜过被动生存）：玩家越激进地冲入敌群、连续命中、弹反炮弹、引爆连锁爆炸，获得的资源就越多，能释放的充能攻击和反冲次数就越多，形成"越打越强、越强越爽"的正向循环，完全没有被动挨打就能获得资源的机制。

双人模式下两名玩家独立追踪自身资源，连锁爆炸/队友击杀共享少量助攻资源，鼓励合作推进而不是抢人头。系统通过CombatEventBus订阅聚合的战斗事件计算资源奖励，不干涉战斗逻辑本身，作为纯事件驱动的经济层运行。所有资源数值通过Config外部化，支持热重载调优，资源变化事件广播给VFX/Audio/HUD系统提供即时反馈（能量收集特效、音效、UI充能动画）。

## Player Fantasy

你驾驶坦克冲入敌群的时候，每一发命中、每一次炸飞敌人、每一次弹反炮弹、每一场连锁爆炸都在给你的炮管充能——你能看到怒火能量槽在屏幕下方越涨越满，闪着橙红色的光，金属充能的嗡鸣声越来越响，你知道等能量满了那一下轰出去的充能炮能把面前所有东西都炸成碎片。资源不是让你"省着用"的蓝条，是**鼓励你打得更疯的战利品**：你越敢往人堆里冲、越敢贴脸开炮、越敢用Duang弹反对面的炮弹，能量涨得越快。

你不会因为躲在掩体后面打黑枪获得满额能量，也不会因为挨打获得资源——能量永远是进攻的奖励。弹反成功那一下能量涌进来的感觉，和命中弱点炸碎敌人装甲那一下的能量跳字，是和爆炸反馈本身一样爽的奖励，而不是一个需要刻意去看的UI数字。双人模式下队友炸飞敌人你也能分到一点能量，你们一起冲的时候两个人的充能速度都更快，不会因为抢人头搞得两个人都憋不出大招。

核心感觉是"战得越疯，火力越猛"——资源系统是你和战斗节奏之间的正反馈循环，而不是一个需要精打细算的管理系统。概念上采用"引擎过载" framing：能量是坦克战斗过热的怒火，不是储备的弹药；满能量就应该轰出去泄压，而不是囤着不用。视觉上采用残骸吸入表现：击杀敌人后金属碎片被吸入坦克核心的充能动画，强化"吞噬敌人强化自己"的爽感。

## Detailed Design

### Core Types
```gdscript
enum EnergySource { DUANG_PARRY, RAM_KILL, CHAIN_EXPLOSION_KILL, CLOSE_RANGE_KILL, WEAKPOINT_KILL, NORMAL_KILL, WEAKPOINT_HIT, NORMAL_DAMAGE }
enum CombatEnergyState { IN_COMBAT, OUT_OF_COMBAT }
enum EnergyBand { NORMAL, OVERFLOW }
```

### Core Rules

**CR-1 — 能量获取规则**：能量获取完全基于进攻行为，**绝对不提供受击/被动防御奖励**，所有来源按风险/回报梯度排序，单次事件仅取最高优先级奖励不累加。弱点命中奖励（7）对同一目标有2秒独立冷却，防止单目标刷能。

> **激光击杀不产能（硬规则，Charged Weapon #3 CR-7，2026-08-04 设计审查）**：`DamageEvent.feedback_profile == FEEDBACK_PROFILE_LASER_BEAM(4)` 的伤害/击杀事件一律不发放任何能量、不计连击、不触发助攻能量——包括激光直接引爆油桶造成的连锁击杀（instigator 仍为发射激光的玩家）。这打断"激光→击杀→返能→激光"正反馈循环，保证 5–8 秒一发的节奏。产能只来自主炮、Duang、冲撞、普通爆炸。能量获取来源见下表：
| 来源 | 基础能量值 | 触发条件 | 优先级 |
|------|-----------|----------|--------|
| Duang成功弹反 | 70 | `armor_counter_succeeded`事件触发时；首发+70，同按下内每多反弹1发+10，单次封顶100（公式见 Armor Counter #4 D.3） | 1（最高） |
| DashRam冲撞击杀 | 30 | entity_died且damage_type=RAM | 2 |
| 连锁爆炸额外奖励 | +5/击杀 | 同一爆炸击杀≥2敌人时每个击杀额外加5 | 额外修正（不参与基础优先级） |
| 近距离击杀 | 20 | 击杀时玩家与敌人距离 < CLOSE_RANGE_THRESHOLD（默认150px） | 4 |
| 弱点命中击杀 | 20 | entity_died且is_weakpoint=true | 5 |
| 普通击杀 | 10 | entity_died且无特殊条件 | 6 |
| 弱点命中（未击杀） | 5 | damage_taken且is_weakpoint=true且final_damage>0；同一目标每2秒冷却 | 7 |
| 普通伤害（未击杀） | 1 | damage_taken且final_damage>0 | 8（最低） |

**CR-2 — 连击奖励系统**：连续击杀在2.5秒窗口内触发连击乘数，放大能量获取：
| 连击数 | 能量乘数 | 反馈等级 |
|--------|---------|----------|
| 1（单杀） | 1.0x | 无 |
| 2（双杀） | 1.2x | 小字弹出 |
| 3（三杀） | 1.5x | 大字弹出+专属音效 |
| 4+（超杀） | 2.0x | 全屏特效+重音反馈 |
- 连击窗口：最后一次击杀后2.5秒内产生新击杀则保持连击
- 同一爆炸同时击杀多个敌人直接按击杀数计连击，无窗口限制；各击杀按`target_id`升序逐个应用递增的连击乘数（击杀1用1.0x，击杀2用1.2x，击杀3用1.5x……），不允许所有击杀统一套用最终倍率
- 连击乘数应用于基础能量值：先按最高优先级取基础值，再加连锁爆炸额外奖励（+5/击杀），再乘连击乘数，最后向下取整
- 应用顺序：`final_energy = int(floor((base_energy + chain_explosion_bonus) × combo_mult × upgrade_energy_bonus_mult))`

**CR-3 — 脱战衰减机制**：停止进攻后能量缓慢衰减，鼓励持续推进：
- 初始能量：玩家首次加入/首次出生拥有20点初始能量（不足以立即释放满充激光，需先进攻攒能；开局自带1发免费Duang stock保证反击手段，由 Armor Counter #4 管理）；死亡后的重生能量遵循CR-7保留规则
- 脱战判定：连续6秒内没有任何能量获取事件 → 进入衰减状态
- 衰减速率：每秒损失当前能量的8%（使用浮点余数累加器逐帧计算，确保帧率无关）
- 衰减下限：能量衰减至0点停止（龟缩不保留任何免费能量）
- 衰减中断：产生任何能量获取事件立即停止衰减，重置脱战计时器

**CR-4 — 能量消耗规则**：能量用于两个核心主动技能，消耗时向下取整：
| 技能 | 消耗能量 | 规则 |
|------|---------|------|
| Duang装甲反冲（付费） | 30 | 无免费stock时必须全额支付才能启动，按下即扣、弹反失败不返还；免费stock弹反不消耗能量（stock机制由 Armor Counter #4 拥有） |
| 充能武器（激光，满充专用） | 100 | 能量≥100才能释放，一次性全额扣除100；非分级、无低阶释放 |
- 释放后扣除100；若释放时能量>100（溢出），溢出余额保留，满100释放则归零
- 充能武器不再有"1秒充能=20能量"的分级线性模型（旧20–100分级设定已废弃，由 Charged Weapon #3 满充专用模型取代）
- 强化系统可修改消耗/获取数值，以Config值为准

**CR-5 — 能量上限与溢出机制**：
- 基础能量上限：100点
- 溢出上限：150点（可临时超过基础上限）
- 溢出衰减：超过100的部分以20点/秒快速衰减，无论当前是否在战斗中
- 若OVERFLOW与OUT_OF_COMBAT同时成立：先应用固定溢出衰减，再以衰减后的能量计算8%脱战衰减；两个余数累加器独立维护
- 超过150点的能量直接丢弃
- 能量≥100时触发"引擎过载"视觉状态（炮管发光、能量槽满溢动画）

**CR-6 — 双人模式助攻系统**：
- 两名玩家完全独立追踪自身能量池，互不干扰
- 助攻判定：队友击杀发生在同一相机视野范围内
- 助攻奖励：击杀者实际获得能量的30%（向下取整）发放给队友；助攻能量保底1点（若计算值<1则给1）
- 助攻能量不触发助攻者的连击计数
- 连锁爆炸击杀所有符合视野条件的玩家都获得助攻奖励

**CR-7 — 玩家死亡/重生规则**：
- 玩家死亡时保留当前能量，但不超过20点：`retained = min(current_energy, 20)`
- 连击计数器归零，脱战计时器重置，溢出余数清零
- 重生后初始能量为`retained`（最少0，最多20）
- 死亡不会导致能量增加（当`current_energy < 20`时，死亡后保留原值，不提升到20）

**CR-8 — 公开测试接口**（服务于Test Infrastructure #27契约）：
- 系统为Autoload单例，必须实现`_test_reset()`方法：清空所有玩家能量池、连击计数器、脱战计时器、溢出余数累加器和玩家槽位映射，恢复ConfigReader为生产默认值
- 支持ConfigReader注入：`test_inject_config(reader: ConfigReader)`允许测试使用MockConfigProvider提供配置值
- `_test_advance_time(delta_seconds)`内部以固定`1/120s`子步推进，保证一次推进大时间段与逐物理帧推进结果等价；生产运行仍使用实际物理帧`delta`

**公开接口**：资源系统为Autoload单例，实现以下接口：
```gdscript
func try_consume_energy(player_id: int, amount: int) -> bool:  # amount<=0或未知player_id返回false
func get_current_energy(player_id: int) -> int:  # 未知player_id安全返回0
func get_energy_percentage(player_id: int) -> float:  # current/base_energy_cap，0.0~max_overflow/base_cap
func register_player(player_id: int) -> bool:  # 已存在返回false；新玩家初始化为starting_energy
func unregister_player(player_id: int) -> bool:  # 未知ID返回false；删除全部对应状态
func test_inject_config(reader: ConfigReader) -> void:  # 仅测试调用
func _test_advance_time(delta_seconds: float) -> void:  # 仅测试调用，delta<0时拒绝且不改变状态
func _test_reset() -> void:  # Test Infrastructure CR-6a要求
```

**公开信号**（均在状态更新完成后发射）：
```gdscript
signal energy_gained(player_id: int, amount: int, new_energy: int, source: EnergySource, action_id: int)
signal energy_spent(player_id: int, amount: int, new_energy: int, reason: StringName)
signal combo_updated(player_id: int, combo_count: int, combo_mult: float)
signal energy_state_changed(player_id: int, in_combat: bool, is_overflowing: bool)
```

### States and Transitions
能量状态为两个正交维度（战斗状态 × 能量等级），非互斥三态机：
| 维度 | 状态 | 进入条件 | 行为 |
|------|------|----------|------|
| 战斗 | **IN_COMBAT** | 产生任何能量获取事件，脱战计时器<6秒 | 正常计算能量获取，暂停衰减，连击窗口计时 |
| 战斗 | **OUT_OF_COMBAT** | 连续6秒无能量获取事件 | 能量每秒衰减8%，下限0，连击数归零 |
| 能量等级 | **NORMAL** | 能量≤100 | 标准能量显示，无溢出衰减 |
| 能量等级 | **OVERFLOW** | 能量>100 | 溢出部分以20点/秒衰减至100点 |

> 状态转换：任意获取事件→IN_COMBAT；6秒无获取→OUT_OF_COMBAT；能量>100→OVERFLOW（叠加在战斗状态上）；能量≤100→退出OVERFLOW。

### CombatEventBus Event Contract
Resources不直接遍历或连接分布式`DamageableComponent2D`。跨战斗系统事件通过`CombatEventBus` Autoload汇总；该总线位于`ConfigCatalog`之后、所有事件发布者/订阅者之前注册。Resources在自身`_ready()`连接总线，不依赖DamageableComponent生成顺序。

**实现前置**：必须接受ADR-0004 (CombatEventBus)，并将事件发布契约传播至Damage Resolution (#12)、Armor Counter (#4)和Explosions (#5) GDD；ADR-0004接受前Resources实现被阻塞。

| 事件 | 必需载荷 | 用途 |
|------|----------|------|
| `combat_damage_resolved` | `event: DamageEvent`（含`action_id, target_id, instigator_player_id, instigator_position, final_damage, damage_type, is_weakpoint, is_killing_blow`） | 普通/弱点命中能量；同目标弱点冷却 |
| `combat_entity_died` | `event: DamageEvent`（含`action_id, batch_id, target_id, instigator_player_id, instigator_position, damage_type, is_weakpoint, hit_position`） | 击杀类型、近距离、连击和批量击杀 |
| `armor_counter_succeeded` | `action_id, player_id, reflected_projectile_id` | Duang成功奖励并与同一action击杀去重 |
| `player_lifecycle_changed` | `player_id, state`（JOINED/LEFT/DIED/RESPAWNED） | 创建、销毁或重置玩家资源状态 |

- `action_id`标识同一玩家行为链；Duang成功及其弹回炮弹击杀共享同一`action_id`，Resources在物理帧末仅发放该链最高优先级基础奖励。`action_id`由CombatEventBus.allocate_action_id()全局分配，同一帧内不同发布者/玩家不会碰撞。
- `batch_id`标识同一爆炸的全部击杀；非批量行为使用`-1`。同一批次按`target_id`升序逐个结算连击。
- `DamageEvent.instigator_player_id`是稳定玩家槽位（非Godot实例ID）；`instigator_position`和`hit_position`是结算时快照，用于近距离判定。
- 助攻资格不由Damage计算。Resources通过注入的`AssistEligibilityProvider`查询符合视野/相机条件的队友；未来Local Co-op/Camera GDD拥有具体判定。
- 总线同步发布`combat_damage_resolved(event)`，若击杀再发布`combat_entity_died(event)`；Resources缓存当前物理帧事件，并在自身`_physics_process`（`process_physics_priority = +1000`，晚于所有默认优先级 gameplay 发布者；见 ADR-0007/ADR-0010）中统一排序结算，避免发布者节点顺序改变收益。禁止使用`call_deferred`路由同帧战斗事件。
- 重复的`(action_id, target_id, event_kind)`在同一帧仅处理一次；处理后缓存清空。

### Interactions with Other Systems
| 系统 | 方向 | 接口/数据流 | 所有者 |
|------|------|-------------|--------|
| **ADR-0004 (CombatEventBus)** | 战斗事件→资源 | 订阅全局聚合事件并按`action_id`/`batch_id`在物理帧末确定性结算 | CombatEventBus只路由不可变事件，资源规则由本系统拥有 |
| **Damage Resolution (#12)** | 伤害→事件总线→资源 | `DamageableComponent2D`向CombatEventBus发布伤害/死亡事件；Resources不直接连接组件信号 | 伤害系统提供完整事件载荷，不计算资源奖励 |
| **Config (#26)** | Config→资源 | 所有能量值、乘数、时间窗口、阈值通过Config外部化，支持依赖注入测试 | 资源系统读取Config配置 |
| **Armor Counter (#4) / Duang** | 资源→反冲/反冲→资源 | Duang系统调用`try_consume_energy(30)`判定是否可释放（无免费stock时）；弹反成功后发送`armor_counter_succeeded`事件，Resources发放首发70、每多反弹1发+10、单按封顶100（公式见 Armor Counter #4 D.3） | 消耗和奖励规则由资源系统定义，stock机制由Duang系统拥有 |
| **Charged Weapon (#3)** | 资源→充能武器 | 充能武器系统调用`get_current_energy()`查询≥100，调用`try_consume_energy(100)`全额消耗释放 | 满充专用模型（非分级），消耗阈值100由武器系统定义，资源系统只负责数值判定 |
| **Upgrades (#6)** | 升级→资源 | 升级系统提供`upgrade_energy_bonus_mult`乘数修改能量获取速率 | 资源系统应用乘数，不定义升级效果 |
| **VFX (#24) / Audio (#23) / HUD (#18)** | 资源→反馈 | 订阅`energy_gained`/`energy_spent`/`combo_updated`事件播放特效、音效、更新UI能量条和连击提示 | 反馈表现由下游系统实现 |
| **Local Co-op (#7)** | 双人→资源 | 玩家加入/离开事件创建/销毁对应player_id的能量池；队友击杀时发放助攻奖励 | 资源系统维护多玩家独立状态 |
| **Test Infrastructure (#27)** | 资源→测试 | 提供可注入接口覆盖所有Config参数，支持手动时间推进测试衰减和连击逻辑 | 所有计算逻辑为纯函数便于单元测试 |

## Formulas
所有浮点计算最终转换为int时使用`int(floor(...))`避免精度问题，所有计算按物理帧delta_time缩放保证帧率无关。

### 击杀能量计算公式
```
base_energy = int(按击杀类型查表取最高优先级基础值)  # 不累加
chain_bonus = (5 if 连锁爆炸击杀 else 0)             # 累加到基础值
combo_mult = 按连击数查表取乘数
final_energy = int(floor((base_energy + chain_bonus) * combo_mult * upgrade_energy_bonus_mult))
new_energy = min(current_energy + final_energy, MAX_ENERGY_OVERFLOW)
```
**Variables:**
| Variable | Symbol | Type | Range | Description |
|----------|--------|------|-------|-------------|
| 基础能量 | `base_energy` | int | 10–30 | 击杀类型对应的最高优先级基础奖励值 |
| 连击乘数 | `combo_mult` | float | 1.0–2.0 | 2.5秒窗口内连续击杀的乘数 |
| 升级加成 | `upgrade_energy_bonus_mult` | float | 1.0–3.0 | 强化系统提供的能量获取加成，默认1.0 |
| 溢出上限 | `MAX_ENERGY_OVERFLOW` | int | 150 | 能量最大可到150 |

**Output Range:** `final_energy`为10到210；`new_energy`为0到150。Example: 近距离弱点击杀(20) × 三杀乘数(1.5) = 30能量；四连击中的冲撞击杀(30) × 2.0 × 满升级3.0 = 180，最终能量池clamp到150。

### 助攻能量计算公式
```
assist_energy = max(1, int(floor(killer_final_energy * ASSIST_ENERGY_RATIO)))  # 仅在符合助攻条件时计算
```
**Variables:**
| Variable | Symbol | Type | Range | Description |
|----------|--------|------|-------|-------------|
| 击杀者最终能量 | `killer_final_energy` | int | 1–150 | 击杀者该次实际获得的能量值（含所有乘数） |
| 助攻比例 | `ASSIST_ENERGY_RATIO` | float | 0.3 | 助攻获得能量比例 |

**Output Range:** 1到45。Example: 队友获得30能量击杀 → 获得9点助攻能量；击杀者仅获1点时，符合条件的队友获得保底1点。

### 脱战衰减公式（每秒计算，使用浮点余数累加器保证帧率无关）
```
# 每帧累积衰减量，跨帧携带余数
decay_fraction += current_energy * ENERGY_DECAY_RATE_PER_SEC * delta
decay_amount = int(floor(decay_fraction))
decay_fraction -= decay_amount

new_energy = max(current_energy - decay_amount, MINIMUM_ENERGY_AFTER_DECAY)
```
**Variables:**
| Variable | Symbol | Type | Range | Description |
|----------|--------|------|-------|-------------|
| 当前能量 | `current_energy` | int | 0–150 | 衰减前能量 |
| 每秒衰减率 | `ENERGY_DECAY_RATE_PER_SEC` | float | 0.08 | 每秒衰减8%当前能量 |
| 衰减下限 | `MINIMUM_ENERGY_AFTER_DECAY` | int | 0 | 衰减不会低于0点 |
| 衰减余数 | `decay_fraction` | float | 0–1 | 跨帧携带的浮点余数，初始化为0，脱战期间每帧更新 |

**Output Range:** 0到current_energy。

**帧率一致性验证**：30/60/120 FPS下，同一初始能量、同一持续时间的衰减结果差值≤1点（由余数累加器保证）。

### 溢出衰减公式（每帧计算，使用浮点余数累加器）
```
if current_energy > BASE_ENERGY_CAP:
    overflow_decay_fraction += OVERFLOW_DECAY_PER_SEC * delta
    overflow_decay = int(floor(overflow_decay_fraction))
    overflow_decay_fraction -= overflow_decay
    new_energy = max(current_energy - overflow_decay, BASE_ENERGY_CAP)
else:
    new_energy = current_energy
    overflow_decay_fraction = 0.0  # 不再溢出时清空余数
```
**Variables:**
| Variable | Symbol | Type | Range | Description |
|----------|--------|------|-------|-------------|
| 基础上限 | `BASE_ENERGY_CAP` | int | 100 | 能量基础上限 |
| 溢出衰减速率 | `OVERFLOW_DECAY_PER_SEC` | int | 20/秒 | 溢出部分每秒衰减20点 |

**Output Range:** BASE_ENERGY_CAP到current_energy。

## Edge Cases
- **如果能量已满（100点）时获得能量**：能量可以溢出到最高150点，溢出部分快速衰减，不浪费激进进攻获得的奖励。
- **如果两个独立击杀在同一帧发生**：按`action_id`、`target_id`升序逐个结算；每个击杀使用结算时对应的连击倍率，结果不依赖信号到达顺序。
- **如果玩家在脱战衰减中获得能量**：立即停止衰减，重置6秒脱战计时器，连击数从新事件按规则重新开始（衰减中连击已归零）。
- **如果Duang弹反同时击杀敌人**：共享同一`action_id`，优先触发Duang奖励（首发70能量，多反弹递增加10/封顶100，见 Armor Counter #4 D.3），不叠加击杀基础奖励。
- **如果玩家能量不足30点尝试Duang**：`try_consume_energy`返回false，Duang系统收到失败结果不触发反冲，播放"能量不足"提示反馈。
- **如果双人模式下两个玩家同时参与击杀同一敌人**：击杀归属`event.instigator_player_id`；其他玩家是否获得助攻由`AssistEligibilityProvider`依据相机/视野规则判定。
- **如果升级增加了能量获取乘数**：乘数仅对升级后获得的能量生效，不追溯已获得的能量。
- **如果玩家死亡**：保留`min(current_energy, 20)`，不会因死亡增加能量；连击、计时器和衰减余数重置。
- **如果连锁爆炸击杀多个敌人**：同一`batch_id`内按`target_id`升序结算；每个击杀在最高优先级基础值上额外+5，再逐个应用1.0/1.2/1.5/2.0连击倍率。
- **如果玩家在能量溢出状态下消耗能量**：统一从当前总能量扣除；数值效果等同于优先消耗100点以上的溢出部分。
- **如果普通伤害同时触发弱点命中**：取弱点命中奖励（5能量），不叠加普通伤害1能量；同一目标2秒冷却内后续弱点命中不发能量。
- **如果助攻奖励计算结果小于1**：符合助攻条件时保底发放1点；导致能量超过150时clamp到150。
- **如果收到重复战斗事件**：同帧相同`(action_id, target_id, event_kind)`只处理一次；`action_id`全局唯一，不同玩家/发布者不会碰撞。
- **如果player_id未知或amount≤0**：查询安全返回0；消费/注销返回false且不发射信号。

## Dependencies

### 硬依赖（系统无法工作）
| 依赖 | 性质 | 接口 |
|------|------|------|
| **Config (#26)** | 硬 | 所有能量数值、乘数、时间窗口、阈值通过ConfigReader读取，支持MockConfigProvider注入测试 |
| **Damage Resolution (#12)** | 硬 | `DamageableComponent2D`向CombatEventBus发布同一只读DamageEvent实例（含action_id、batch_id、伤害类型、弱点、玩家槽位和目标ID） |
| **ADR-0004 (CombatEventBus)** | 硬 | 全局聚合不可变战斗事件；必须在Resources实现前接受，并传播到事件发布方GDD |

### 软依赖（增强功能，缺失则功能降级）
| 依赖 | 性质 | 接口 |
|------|------|------|
| **Armor Counter (#4) / Duang** | 软 | 无免费stock时消耗30能量触发反冲；反冲成功发送事件，首发奖励70、多反弹递增加10、封顶100（见 #4 D.3） |
| **Charged Weapon (#3)** | 软 | 满100能量释放充能激光，一次性消耗100（满充专用，非分级） |
| **Local Co-op (#7)** | 软 | 玩家加入/离开时创建/销毁对应能量池，队友击杀时发放30%助攻奖励 |
| **Upgrades (#6)** | 软 | 提供`upgrade_energy_bonus_mult`乘数修改能量获取速率 |
| **VFX (#24) / Audio (#23) / HUD (#18)** | 软 | 订阅能量变化、连击更新事件播放反馈、更新UI显示 |
| **Test Infrastructure (#27)** | 软 | 提供可注入接口和时间控制能力支持单元测试 |

### 被依赖
所有主动技能系统（Duang、充能武器）都依赖资源系统提供能量查询和消耗接口；反馈系统依赖资源事件提供玩家战斗表现的信号。
**预留扩展点**：支持未来新增能量获取来源（处决、环境击杀、成就奖励）和更多能量消耗技能，无需修改核心逻辑。

## Tuning Knobs
所有参数通过Config外部化，位于`config/resources.tres`（自定义`ResourcesConfig` Resource类型）。编辑器/Debug构建支持受控热重载；Release构建使用启动时加载的只读配置，不进行运行中热重载。
| 参数名 | 类型 | 默认值 | 安全范围 | 影响 | 过高风险 | 过低风险 |
|--------|------|--------|----------|------|----------|----------|
| `base_energy_cap` | int | 100 | 50–200 | 基础能量上限 | 技能太容易攒满，充能武器/Duang使用过于频繁 | 技能攒得太慢，玩家用不出几次大招，奖励感不足 |
| `max_energy_overflow` | int | 150 | 100–250 | 能量溢出上限 | 溢出太多，玩家长时间保持满能量，降低技能释放决策成本 | 溢出奖励不足，多杀/连杀的额外奖励感弱 |
| `energy_duang_parry_reward` | int | 70 | 20–100 | Duang成功弹反首发奖励能量（权威定义见 Armor Counter #4 D.3） | 弹反奖励过高，玩家只靠弹反就能无限放技能 | 弹反奖励不足，风险回报不成正比，没人愿意用Duang |
| `energy_duang_extra_reflect_bonus` | int | 10 | 5–20 | 同一次按下内每多反弹1发的额外能量 | 多弹场合能量爆炸 | 冲进交叉火力无额外奖赏 |
| `energy_duang_max_reward_per_action` | int | 100 | 70–100 | 单次Duang按下的能量奖励封顶 | — | 封顶过低、多反无意义 |
| `duang_free_stock_recharge_sec` | float | 5.0 | 2.0–15.0 | 免费弹反stock充能时间（上限1发，SoR3式安全网；stock机制由 Armor Counter #4 拥有） | 弹反几乎永久免费 | 安全网卡壳、新手不敢进攻 |
| `energy_ram_kill_reward` | int | 30 | 15–50 | DashRam冲撞击杀奖励 | 冲撞奖励过高，玩家全程冲撞不用开炮 | 冲撞奖励不足，鼓励激进冲阵的效果不够 |
| `energy_chain_explosion_bonus` | int | 5 | 0–15 | 连锁爆炸每个击杀额外奖励 | 连锁爆炸奖励过高，炸桶流过于OP | 连锁爆炸奖励不足，鼓励聚怪炸群的效果不够 |
| `energy_close_range_kill_reward` | int | 20 | 10–30 | 近距离击杀（<150px）奖励 | 贴脸奖励过高，玩家全程贴脸不开炮 | 贴脸奖励不足，鼓励激进近战的Pillar3效果不够 |
| `energy_weakpoint_kill_reward` | int | 20 | 10–30 | 弱点命中击杀奖励 | 弱点奖励过高，玩家只打弱点效率太高 | 弱点奖励不足，打弱点的正向反馈不够 |
| `energy_normal_kill_reward` | int | 10 | 5–20 | 普通击杀基础奖励 | 普通击杀能量太多，整体能量获取过快 | 普通击杀能量太少，正常清场能量攒太慢 |
| `energy_weakpoint_hit_reward` | int | 5 | 2–10 | 弱点命中未击杀奖励 | 擦边弱点给太多能量 | 弱点擦边无奖励，鼓励瞄弱点的反馈不足 |
| `energy_normal_damage_reward` | int | 1 | 0–3 | 普通命中未击杀奖励 | 打小兵蹭能量太快 | 普通命中无奖励，持续输出的能量反馈不足 |
| `combo_window_ms` | int | 2500 | 1500–4000 | 连击计数窗口时间 | 窗口太长，随便打都能保持连击 | 窗口太短，很难打出高连击，奖励感不足 |
| `combo_2_multiplier` | float | 1.2 | 1.1–1.5 | 双杀能量乘数 | 双杀奖励太高，节奏过快 | 双杀奖励不足，连杀没感觉 |
| `combo_3_multiplier` | float | 1.5 | 1.2–2.0 | 三杀能量乘数 | 三杀奖励过高 | 三杀奖励不足，多杀爽感不够 |
| `combo_4plus_multiplier` | float | 2.0 | 1.5–3.0 | 四杀以上能量乘数 | 超杀奖励过高，连锁秒群后连续放大招 | 超杀奖励不足，最高连击爽感不够 |
| `out_of_combat_timeout_ms` | int | 6000 | 3000–10000 | 脱战判定时间（无能量获取后多久开始衰减） | 脱战判定太长，玩家长时间不打也不掉能量 | 脱战判定太短，稍微停顿一下就开始掉能量 |
| `energy_decay_rate_per_sec` | float | 0.08 | 0.02–0.2 | 脱战每秒衰减当前能量比例 | 衰减太快，玩家躲一下掩体能量就没了 | 衰减太慢/无衰减，玩家可以屯满能量打Boss，违背打时用的设计意图 |
| `minimum_energy_after_decay` | int | 0 | 0–20 | 脱战衰减保留的最低能量 | 最低能量太高，龟缩仍保留免费技能资源 | 固定为0时无风险；出生/重生可用性由`starting_energy`单独保障 |
| `starting_energy` | int | 20 | 0–40 | 玩家加入/首次出生时的初始能量 | 初始资源过高，无需进攻即可使用高成本技能 | 初始资源过低，新玩家开局无法体验任何能量消费 |
| `weakpoint_reward_cooldown_ms` | int | 2000 | 500–5000 | 同一目标非致死弱点奖励冷却 | 冷却过长，精准命中缺少即时回报 | 冷却过短，高血量目标成为充电宝 |
| `overflow_decay_per_sec` | int | 20 | 10–50 | 溢出能量每秒衰减值 | 溢出衰减太慢，玩家长时间保持超上限能量 | 溢出衰减太快，连杀的溢出奖励还没用就没了 |
| `duang_energy_cost` | int | 30 | 20–50 | Duang装甲反冲消耗能量 | Duang消耗太低，无限弹反 | Duang消耗太高，用不出来 |
| `charged_weapon_full_cost` | int | 100 | 100–150 | 充能激光释放消耗（满充专用，唯一阈值；非分级）。必须 ≥ `base_energy_cap`(100) 且 ≤ 溢出上限(150)，否则违背满充专用或永远无法释放 | 满充太容易、激光过频 | 满充太难憋出来，失去高频小大招节奏 |
| `assist_energy_ratio` | float | 0.3 | 0.1–0.5 | 双人模式助攻获得的能量比例 | 助攻奖励太高，躺赢也能满能量 | 助攻奖励太低，双人合作没有收益感 |
| `close_range_threshold_px` | float | 150 | 80–250 | 近距离判定距离阈值（像素） | 近距离阈值太大，中距离也算贴脸 | 阈值太小，几乎拿不到近距离奖励 |

## Acceptance Criteria

### 自动化GUT测试（Logic/Integration，BLOCKING）
组件支持Config依赖注入和手动时间推进，所有测试可独立运行无需依赖其他系统：
- **AC-Res-01**：GIVEN 玩家0能量，WHEN 玩家成功Duang弹反1发敌弹同时击杀敌人，THEN 获得70能量（Duang首发奖励，见 Armor Counter #4 D.3），不叠加击杀基础奖励，仅取最高优先级奖励。
- **AC-Res-02**：GIVEN 玩家0能量，WHEN 用DashRam击杀敌人，THEN 获得30能量（冲撞击杀奖励），不获得普通击杀10能量。
- **AC-Res-03**：GIVEN 玩家0能量，WHEN 命中敌人弱点但未击杀（冷却内），THEN 获得5能量（弱点命中奖励），不获得普通伤害1能量。
- **AC-Res-04**：GIVEN 玩家0能量，WHEN 近距离弱点击杀敌人，THEN 获得20能量（最高优先级弱点/近距离击杀奖励），不叠加多来源奖励（20+20+10）。
- **AC-Res-05**：GIVEN 玩家0能量、连击窗口清空，WHEN 击杀1个敌人（基础10能量），THEN 获得10能量（10×1.0），连击数=1。
- **AC-Res-06**：GIVEN 玩家0能量，WHEN 2.5秒内击杀2个敌人（每个10基础能量），THEN 第一个击杀+10能量连击=1，第二个击杀+12能量（10×1.2）连击=2，总能量=22。
- **AC-Res-07**：GIVEN 玩家0能量，WHEN 2.5秒内击杀3个敌人，THEN 第三个击杀应用1.5x乘数。
- **AC-Res-08**：GIVEN 玩家0能量，WHEN 2.5秒内击杀5个敌人，THEN 第4、5个击杀均应用2.0x乘数。
- **AC-Res-09**：GIVEN 玩家0能量，WHEN 单次爆炸同时击杀4个敌人（同一batch_id），按`target_id`升序结算，THEN 击杀1用1.0x、击杀2用1.2x、击杀3用1.5x、击杀4用2.0x，且每个击杀额外+5连锁爆炸奖励，总能量=int(floor((10+5)×1.0)) + int(floor((10+5)×1.2)) + int(floor((10+5)×1.5)) + int(floor((10+5)×2.0))=15+18+22+30=85。
- **AC-Res-10**：GIVEN T=0时玩家击杀1个敌人连击=1，WHEN 2.6秒内无击杀后再击杀1个敌人，THEN 连击重置为1，应用1.0x乘数。
- **AC-Res-11**：GIVEN 玩家100能量处于战斗状态，WHEN `_test_advance_time(6.0)`且无任何能量获取事件，THEN 进入衰减状态，每秒减少当前能量的8%。
- **AC-Res-12**：GIVEN 玩家50能量进入衰减状态，WHEN 使用`_test_advance_time(120.0)`推进120秒，THEN 能量降至0点，不会低于0。
- **AC-Res-13**：GIVEN 玩家50能量处于衰减中，WHEN 中途获得1点普通伤害能量，THEN 衰减立即停止，6秒脱战计时器重置，能量变为51（该帧不应用衰减）。
- **AC-Res-14**：GIVEN 玩家有29能量，WHEN 尝试激活Duang，THEN `try_consume_energy`返回false，能量保持29，Duang不触发。
- **AC-Res-15**：GIVEN 玩家有99能量，WHEN 尝试释放充能激光（满充专用，阈值100），THEN 激光不发射，能量保持99。
- **AC-Res-16**：GIVEN 玩家刚好100能量，WHEN 释放充能激光，THEN 能量减少100（全额消耗，归零）；GIVEN 玩家140能量，WHEN 释放，THEN 能量变为40（溢出余额保留）。
- **AC-Res-17**：GIVEN 玩家有140能量，WHEN 从Duang弹反获得20能量，THEN 能量变为150（达到溢出上限），多余10点能量丢弃。
- **AC-Res-18**：GIVEN 玩家有140能量（溢出40点），WHEN 使用`_test_advance_time(2.0)`推进2秒，THEN 溢出能量衰减40点（使用浮点余数累加器，30/60/120FPS下结果一致），能量变为100点。
- **AC-Res-19**：GIVEN 双人模式下玩家1击杀敌人获得30能量，THEN 玩家2获得9点助攻能量（`max(1, floor(30×0.3))=9`），玩家2连击数不增加。
- **AC-Res-20**：GIVEN 玩家0能量，WHEN 受到敌人攻击伤害，THEN 能量保持0（受击无任何能量奖励）。
- **AC-Res-21**：GIVEN 玩家0能量，WHEN 连续命中间一弱点10次（每次间隔1秒），THEN 第1、3、5、7、9次获得5能量（共25），第2、4、6、8、10次因2秒冷却不发能量，累计≤25而非50。
- **AC-Res-22**：GIVEN 玩家30能量（无免费stock），WHEN 付费成功Duang弹反1发，THEN 净+40能量（−30消耗+70奖励=80），验证付费弹反成功是净产能（盈亏平衡成功率≈30%，见 Armor Counter #4 D.6）；GIVEN 玩家150能量，WHEN 连续付费成功弹反，THEN 每次净+40但被clamp在150溢出上限。
- **AC-Res-23**：GIVEN 玩家15能量，WHEN 死亡，THEN 复活后能量为15（min(15,20)=15，不增加）。GIVEN 玩家5能量死亡，THEN 复活后能量为5（不提升到20）。
- **AC-Res-24**：GIVEN 玩家崩坏时能量0，WHEN 未调用`register_player`即查询`get_current_energy(99)`，THEN 安全返回0。
- **AC-Res-25**：GIVEN 玩家20初始能量，WHEN 调用`_test_reset()`，THEN 所有玩家能量清空、连击归零、计时器归零，且可重新注入ConfigReader。
- **AC-Res-26**：GIVEN 衰减/溢出公式在30/60/120FPS delta下使用`_test_advance_time()`，WHEN 同一初始能量同一持续时间，THEN 结果差值≤1点（浮点余数累加器保证帧率无关）。
- **AC-Res-27**：GIVEN 充能激光（`feedback_profile=FEEDBACK_PROFILE_LASER_BEAM(4)`）击杀任意数量敌人，WHEN Resources 结算战斗事件，THEN 这些击杀发放 0 能量、连击数不增加、不产生助攻能量（包括激光直接引爆油桶的连锁击杀）。主炮/冲撞/Duang 造成的击杀仍正常产能。

### 手动手感验证（Visual/Feel，ADVISORY）
- **AC-Feel-01**：击杀敌人后能量获取反馈在50ms（3帧@60fps）内触发，能量条平滑动画到新值耗时200-300ms，无卡顿或跳变。（验证方式：集成测试使用物理帧计数，非墙钟时间）
- **AC-Feel-02**：连击达到2/3/4+杀时有明显差异化的音视频反馈，4+杀超杀有全屏特效和重音反馈，提供明确的巅峰爽感。
- **AC-Feel-03**：Duang弹反成功获得70能量时有明显的能量涌入感：能量条大幅跳动、充能音效播放，奖励感与弹反风险匹配。
- **AC-Feel-04**：能量超过100进入溢出状态时有明显视觉区分（不同颜色、发光效果），溢出能量衰减过程清晰可见。
- **AC-Feel-05**：脱战5.5秒后开始出现微妙的视觉/音频提示即将进入衰减，衰减开始时是温和的推进提示而非惩罚性的"扣能量"惊吓。

### 实现完成条件
- [ ] 资源系统Autoload单例实现完整，支持多玩家独立能量池
- [ ] ADR-0004 (CombatEventBus) 已接受，Damage Resolution/Armor Counter/Explosions事件契约已传播
- [ ] 所有能量获取/消耗/衰减/连击逻辑正确实现（含 AC-Res-27 激光击杀不产能），27个自动化测试稳定通过
- [ ] `_test_reset()`、ConfigReader注入和`_test_advance_time()`测试接口完成
- [ ] 所有信号正确发射，VFX/Audio/HUD系统可订阅
- [ ] 所有Config参数外部化，支持热重载调优
- [ ] AC-Feel-01~05设计师签核通过

## Visual/Audio Requirements
- 能量获取：金属碎片吸入坦克核心的粒子特效，音效随获取能量大小变化（普通击杀清脆响、Duang/超杀低沉轰鸣）
- 连击升级：不同等级连击有不同颜色的弹出数字（白→黄→橙→红）和音效
- 引擎过载：能量≥100时炮管持续发出橙红色辉光，充能嗡鸣声随能量满溢变大
- 溢出衰减：溢出能量条有闪烁动画，提示玩家尽快使用
- 能量不足：尝试消耗能量不足时播放轻微"咔咔"音效和能量条红色闪烁提示

## UI Requirements
- HUD底部居中显示能量条，基础100点为蓝色，溢出部分为橙红色，明显区分
- 连击数在能量条上方弹出显示，超杀时放大加粗
- 能量条上方显示当前充能等级（0/1/2/3/满充）
- 双人模式下两个玩家的能量条分别在屏幕底部左右两侧独立显示

## Open Questions
- 处决/环境击杀等未来新增击杀类型的能量奖励值待后续设计补充
- 强化系统中能量相关的具体升级效果待升级系统设计时定义
- Boss战是否有特殊能量获取规则待Boss战GDD定义
- 分屏模式下助攻判定的"同一相机视野"规则待Camera #15 GDD定义时同步更新
- `charged_weapon_full_cost`与`base_energy_cap`已在 Charged Weapon #3 确认为满充专用模型（阈值=消耗=100，非分级）；若未来 Upgrades #6 引入"80即可释放"等变体，再回溯解耦
