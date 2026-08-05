# Armor Counter / Duang (装甲反冲)

> **Status**: Revised (post clean-session re-review 2026-08-05 — FORCE_FULL_STOP hit-stop tier added to Damage Resolution CR-3, AC-27 de-hedged, reduce-motion covers screen shake, test seams added for i-frame remaining time and reject-audio volume. Ammo refill deferred to #2; energy cap aligned to overflow 150; reflected bullets fly straight; knockback outer cutoff; 15Hz→2Hz; NO ENERGY debounce; component architecture deferred to ADR-0012.)
> **Author**: user + design-system skill (systems-designer, art-director, qa-lead consulted; full adversarial review 2026-08-05)
> **Last Updated**: 2026-08-05
> **Prototype evidence**: `prototypes/feel-loop-concept/REPORT.md` (PROCEED)
> **Implements Pillar**: Pillar 3 (主动进攻胜过被动生存), Pillar 1 (高速重装), Pillar 2 (爆炸即反馈)
> **System #**: 4 (MVP / Gameplay)

## Overview

装甲反冲（Duang）是玩家的**进攻型防反核心动作**：在敌方炮弹命中前的短暂窗口内按下，坦克释放一圈装甲冲击波，将可弹反的敌弹以增强形态反弹回最近的敌人，同时施加击退、短暂无敌和强烈的命中反馈，并返还战斗资源以延续进攻节奏。它不是防御性的"格挡伤害"，而是把危险转化为火力的转换器——玩家主动冲进敌火、精准弹反、立刻用反弹弹和充能武器反打，服务支柱 3"主动进攻胜过被动生存"。

Duang 采用**怒之铁拳 3 式资源经济**：每 5 秒自动充能一发"免费弹反"（上限 1），保证任何玩家都能稳定体验这个英雄时刻；免费弹反用完后，玩家可消耗 30 点能量提前再次弹反，能量不足则无法触发。按下即消耗（无论是否弹到东西），制造"是否值得在这发炮弹上花资源"的战术判断。弹反成功返还 70 点能量，使一次精准弹反接近一次充能激光的释放门槛，形成"弹反→攒能→激光清场"的进攻闭环；但免费弹反不直接给满能量，激光仍需经营，避免高频白送大招。（主炮弹药补满已在 2026-08-05 复审从 MVP 奖励移除，待 Primary Weapon #2 确定弹药机制后以条件性接口加回，见 OQ-8。）

在数据层，Duang 是一个状态驱动的时序系统：空闲→激活窗口→（命中则）成功结算→冷却。成功时它向战斗事件总线发布 `armor_counter_succeeded` 事件（携带 action_id、player_id、反弹弹体 id），并通过伤害结算系统对反弹目标提交伤害、对自身施加来源为 "duang" 的无敌帧；资源系统订阅该事件发放能量/弹药奖励。弹反只作用于标记为"可弹反"的敌弹；不可弹反的攻击（重弹、爆炸 AoE、近身冲撞）直接穿过冲击波，强制玩家走位而非见弹就反。

## Player Fantasy

玩家是一台**越危险越强的重装坦克**。敌人的炮弹不是要躲的威胁，而是要抢的资源——你主动冲进火网，在炮弹即将命中的一瞬砸下装甲反冲，金色冲击波炸开、金属轰鸣、画面一顿，敌弹以更快更狠的轨迹倒灌回射手。这一下不是"我成功防住了"的如释重负，而是"我把你的攻击变成了我的火力"的掌控感和力量感。

Duang 要让玩家感到：

- **进攻即防御**：最安全的位置不是掩体后，而是敌人脸上。主动冲入危险并精准反击，比远距离对炮收益更高。
- **精准的奖赏**：成功弹反是技术换来的高光，不是随机触发。0.22 秒窗口短到需要判断，但命中时的金色 hit-stop 和 clang 声明确告诉你"这一下是你打出来的"。
- **节奏的主导权**：弹反返还的能量让你能立刻接充能激光或连射，把一次防守瞬间转成清场攻势。战斗节奏由你掌握，而不是被敌人推着走。
- **有底气的冒险**：每 5 秒一发的免费弹反是你的安全网——哪怕能量见底，你也永远握有一次反击的底气，敢于持续进攻；花能量提前弹反是高手的风险投资。

参考锚点：《DOOM: The Dark Ages》盾牌防反的"把危险变成资源"闭环、《忍者龙剑传 2》招架命中的金属重击终结感、经典《坦克大战》的直观坦克题材，但节奏更快、更主动。

最该锚定的玩家时刻：**冲进一群敌炮台的交叉火力，在一发炮弹贴脸时按空格——金色一闪、画面静止 0.085 秒、炮弹倒射秒杀开火者、能量涨到 70——你立刻右键一道激光穿过剩余敌人和油桶，连锁爆炸清场。** 这一拍就是整个系统存在的理由；所有数值、反馈和后续 GDD（VFX #24、Audio #23）都为这一拍服务。

## Detailed Design

### Core Rules

1. **触发**：玩家按下 Duang 键（键鼠默认**空格**；手柄默认 **A/Cross**（南键），可在 Input #25 重映射）。系统先做资格判定：不在冷却中、不在激活窗口中，且（有一发免费弹反 stock **或** 当前能量 ≥ 30）。输入在 `_unhandled_input` 锁存边缘事件，弹反束在随后的 `_physics_process`（组件 `process_physics_priority=0`）执行（对齐 ADR-0007 与 Charged Weapon #3 模式；具体组件架构由 ADR-0012 冻结）。
2. **按下即付费（含空挥）**：
   - 若免费 stock > 0：扣除 1 发免费 stock。
   - 否则：扣除 30 点能量。
   - 付费在按下瞬间完成，**无论是否弹到东西都不退还**。能量不足且无 stock 时，Duang 不触发，播放"能量不足"反馈。
3. **激活窗口**：付费成功后进入 `ACTIVE` 状态，持续 0.22 秒（`PARRY_WINDOW`）。窗口内玩家正常移动和开火，不锁控制。
4. **360° 全周判定**：窗口期间，每帧检测以坦克为中心、半径 78px（`PARRY_RADIUS`）的圆形区域。任何**标记为可弹反**的敌方弹体进入该区域即被反弹；不可弹反攻击直接穿过。
5. **成功结算（每次按下只结算一次）**：窗口内第一次接触到可弹反弹体时触发成功：
   - 该弹体（及窗口内所有其他可弹反弹体）一律反弹。
   - 反弹弹转为玩家所属（`instigator` 改为弹反玩家节点），**瞬间锁定最近的存活敌人**，沿锁定方向直线飞出，速度 ×1.9、伤害 ×2.5、体积增大。**锁定后不再追踪、不重选目标**——若目标在飞行中死亡，反弹弹继续沿原方向直线飞行直至命中场景或寿命结束（D.4）。
   - 奖励：能量 +70（可进入溢出，上限按 Resources #13 的 `max_energy_overflow=150`；本系统的单次奖励上限 `MAX_PARRY_REWARD=100` 只约束单次 Duang 奖励额，不把总能量池钳在 100）。
   - 给玩家施加 0.3 秒无敌帧，来源 `"duang"`。
   - 触发金色环状冲击波、0.085 秒 hit-stop、clang 音效、击退环、碎片。
   - 通过 CombatEventBus 发布 `armor_counter_succeeded(action_id, player_id, reflected_projectile_ids[])`；同一 action_id 的反弹弹击杀不重复发击杀能量奖励（与 Resources 去重规则一致）。
   - **弹药补满已从 MVP 奖励中移除**：Primary Weapon (#2) 尚未确定是否使用弹药资源；待 #2 GDD 定义后，若存在弹药机制再以条件性接口形式加回（见 Dependencies 与 OQ-8）。
6. **空挥不保护**：若窗口结束未弹到任何东西，进入 `MISS`，仅触发 0.45 秒冷却；**不给无敌帧、不给奖励**。窗口期间被不可弹反攻击命中照常受伤（除非此前成功已施加 "duang" 无敌帧）。
7. **可弹反视觉标识（硬约束）**：所有可弹反的敌弹必须有统一、明确的视觉语言（颜色+形状+尾迹），让玩家在 0.22 秒窗口内能判断"这发能不能反"。参考 DOOM: The Dark Ages 的可格挡攻击配色。不可弹反攻击（重弹/爆炸/冲撞/光束）使用与之明确区分的视觉处理。具体配色在 VFX #24 与 art bible §4 中定义，但"可弹反=一眼可辨"是本系统的强制要求。

### States and Transitions

| State | 含义 | 进入条件 | 退出/转移 |
|---|---|---|---|
| `READY` | 可触发（有 stock 或能量≥30） | 初始；冷却结束；能量恢复到阈值 | 按下 → `ACTIVE`；能量不足且无 stock → `NO_ENERGY` |
| `NO_ENERGY` | 无法触发 | 按下但无 stock 且能量<30 | 能量≥30 或免费 stock 充好 → `READY` |
| `ACTIVE` | 弹反窗口开放（0.22s） | 付费成功按下 | 接触可弹反弹 → `SUCCESS`；窗口超时 → `MISS` |
| `SUCCESS` | 成功结算与无敌帧（0.3s），同时进入冷却 | 窗口内命中可弹反弹 | 无敌/反馈结束 → `COOLDOWN` |
| `MISS` | 空挥，无奖励无保护 | 窗口超时无命中 | 立即进入 `COOLDOWN` |
| `COOLDOWN` | 0.45s 内不可再次触发 | `SUCCESS` 或 `MISS` 后 | 冷却结束 → `READY` |

**并发规则**：`SUCCESS` 的 0.3s 无敌帧与 `COOLDOWN` 并行计时；免费 stock 的 5 秒充能在 stock=0 时独立计时，不受冷却/窗口/hit-stop 影响。

### Interactions with Other Systems

| 系统 | 方向 | 接口契约 |
|---|---|---|
| **Damage Resolution (#12)** | 双向 | 成功时调 `add_invulnerability(300, "duang")`（沿用注册表 `duang_invincibility_default_ms=300`）；反弹弹命中通过 `take_damage()` 结算；成功反馈走 Tier C（金色环 + clang），`block_type=2`；无敌期内被命中=0 伤害 + 推开，不延长无敌 |
| **Resources (#13)** | 双向 | 按下时若无 stock 调 `try_consume_energy(30)`；成功时发布 `armor_counter_succeeded`，Resources 给 +70 能量（首发，每多一反 +10，单次封顶 100，可进入溢出至 150）。已与 resources.md 同步（2026-08-04，`energy_duang_parry_reward` 20→70 等）。**弹药补满已从 MVP 移除（推迟到 Primary Weapon #2）**。 |
| **Tank Movement (#1)** | 入 | 弹反不中断移动/不锁控制；击退环由本系统对半径内敌人施加冲量，移动系统负责物理积分 |
| **Primary Weapon (#2)** | 出 | 反弹弹复用主武器弹体规格（速度 ×1.9、伤害 ×2.5、体积增大，instigator 改为弹反玩家）。弹药补满已从 MVP 奖励移除，待 #2 确定是否有弹药资源后再加回（条件性接口，见 OQ-8）。 |
| **Charged Weapon (#3)** | 出 | +70 能量流向充能激光门槛（100）；弹反是激光的主要加速来源 |
| **Explosions (#5)** | 入/出 | 爆炸 AoE **不可弹反**；击退环数值与爆炸击退同源但独立；反弹弹引爆油桶走爆炸系统 |
| **Enemy AI (#11)** | 入 | 敌人弹体必须标记 `parriable: bool`；普通炮台弹=true，重弹/光束/冲撞=false |
| **VFX (#24) / Audio (#23)** | 出 | 订阅成功/空挥/能量不足事件，播放金色冲击波、clang、hit-stop、UI 音效 |
| **HUD (#18)** | 出 | 显示免费 stock 状态（就绪/充能百分比）、能量、"NO ENERGY"提示 |
| **Input (#25)** | 入 | Duang 按键可重映射；支持手柄 |
| **Local Co-op (#7)** | 出 | 每玩家独立 stock/能量/冷却；反弹弹通过 instigator 归属正确识别友军，友军免伤规则沿用 Damage Resolution。两玩家金环需可区分（实线/点划或派系色相微调），具体在 VFX #24 / Co-op #7 定义 |
| **Config / Data-Driven (#26)** | 入 | 所有调参（窗口、半径、冷却、消耗、奖励、免费充能秒数）外部化到配置，不硬编码 |

## Formulas

### D.1 免费 stock 充能进度

`stock_progress = clamp(elapsed_since_consume / FREE_STOCK_RECHARGE, 0.0, 1.0)`

| 变量 | 符号 | 类型 | 范围 | 说明 |
|---|---|---|---|---|
| 距上次消耗免费 stock 的时间 | elapsed_since_consume | float | 0.0–∞ | 秒；命中/空挥都在按下时重置 |
| 免费 stock 充能时间 | FREE_STOCK_RECHARGE | float | 2.0–15.0 | 默认 5.0 秒 |
| 充能进度 | stock_progress | float | 0.0–1.0 | =1.0 时发放 1 发 stock 并重置 |

**输出范围**：0–1，上限 1 发 stock。**示例**：按下免费弹反后 t=2.5s 进度 0.5；t=5.0s 满，重新获得 stock。

### D.2 按下付费判定（按下瞬间，含空挥）

```
if free_stock > 0:        paid = "FREE";   free_stock -= 1
elif energy >= PARRY_COST: paid = "PAID";   energy -= PARRY_COST
else:                     paid = "NONE"     # 不触发，播"能量不足"
```

| 变量 | 符号 | 类型 | 范围 | 默认 | 说明 |
|---|---|---|---|---|---|
| 付费弹反能量消耗 | PARRY_COST | int | 10–80 | 30 | 无 stock 时按下扣除 |

付费在按下瞬间完成，不随成功/失败退还。

### D.3 弹反成功能量奖励（按反弹数递增）

`parry_energy_reward = min(MAX_PARRY_REWARD, PARRY_REWARD + max(0, reflected_count - 1) * PER_EXTRA_REWARD)`

`energy_after = min(MAX_ENERGY_OVERFLOW, energy_before + parry_energy_reward)`

| 变量 | 符号 | 类型 | 范围 | 默认 | 说明 |
|---|---|---|---|---|---|
| 本次反弹的可弹反弹数 | reflected_count | int | ≥1 | — | 同一按下窗口内 |
| 首发能量奖励 | PARRY_REWARD | int | 20–100 | 70 | |
| 每多反弹一发的额外奖励 | PER_EXTRA_REWARD | int | 5–20 | 10 | |
| 单次弹反能量奖励上限 | MAX_PARRY_REWARD | int | 70–100 | 100 | 仅约束单次 Duang 奖励额（见下注） |
| 能量溢出上限 | MAX_ENERGY_OVERFLOW | int | 100–250 | 150 | 真相源在 Resources #13（CR-5）；Duang 奖励可像其他能量来源一样进入 100–150 溢出段，受溢出衰减约束 |

> **单次奖励上限 vs 能量池上限**：`MAX_PARRY_REWARD=100` 约束的是"一次 Duang 按下最多发放多少奖励能量"，防止单次多弹反把能量顶到过高；它**不**把玩家总能量钳在 100。若玩家已有 90 能量并三弹反（+90），`energy_after = min(150, 180) = 150`（进入溢出段），与其他能量来源一致。

**示例**：反 1 发 `parry_energy_reward = min(100, 70)=70`；反 3 发 = `min(100, 70+20)=90`；反 5 发 = `min(100, 70+40)=100`（单次奖励封顶）。`energy_after` 再与玩家当前能量相加并以 `MAX_ENERGY_OVERFLOW=150` 为天花板；例如玩家已有 90 能量并三弹反（+90），`energy_after = min(150, 180) = 150`（进入溢出段，按 Resources CR-5 溢出衰减处理）。

### D.4 反弹弹属性（瞬间锁定）

```
target = nearest_enemy(reflected_bullet.pos)
reflected_bullet.vel = (target.pos - reflected_bullet.pos).normalized() * incoming_speed * REFLECT_SPEED_MULT
reflected_bullet.dmg = incoming_damage * REFLECT_DMG_MULT
reflected_bullet.owner = "reflected"
```

| 变量 | 符号 | 类型 | 范围 | 默认 | 说明 |
|---|---|---|---|---|---|
| 反弹速度倍率 | REFLECT_SPEED_MULT | float | 1.3–3.0 | 1.9 | 锁定后直线飞向目标，不再追踪 |
| 反弹伤害倍率 | REFLECT_DMG_MULT | float | 1.5–5.0 | 2.5 | |

**最近敌人选取**：取 `distance_squared_to(bullet.pos)` 最小的存活敌人；无敌人时沿入射方向反向直线飞出。MVP 采用瞬间锁定、无转向弧度。

**目标死亡不重选（2026-08-05 复审修正）**：锁定后反弹弹沿锁定方向直线飞行，**不再追踪、不在目标死亡时重选**。若目标在飞行中死亡，反弹弹继续沿原方向飞出，命中下一个可碰撞对象或场景后正常结算。这保证反弹轨迹可预测、玩家可学习，并消除了"锁定但又追踪"的自相矛盾。

### D.5 击退环（近处更强）

对半径 `KNOCKBACK_RING_RADIUS` **内**（`dist ≤ KNOCKBACK_RING_RADIUS`）的每个敌人施加：

```
if dist > KNOCKBACK_RING_RADIUS:
    knockback = 0
else:
    falloff = 1 - KNOCKBACK_FALLOFF * clamp(dist / KNOCKBACK_RING_RADIUS, 0, 1)
    knockback = (enemy.pos - player.pos).normalized() * MAX_KNOCKBACK * falloff
```

| 变量 | 符号 | 类型 | 范围 | 默认 | 说明 |
|---|---|---|---|---|---|
| 击退环半径 | KNOCKBACK_RING_RADIUS | float | 50–200 | 140.4（=PARRY_RADIUS×1.8） | 半径外不受任何力（外圈截断，2026-08-05 复审修正） |
| 最大击退冲量 | MAX_KNOCKBACK | float | 50–500 | 420 | 贴身敌人受此值 |
| 击退衰减系数 | KNOCKBACK_FALLOFF | float | 0.0–1.0 | 0.8 | 边缘仍留 20% 力 |

**施加方式**：Duang 组件对环内敌人直接调用移动系统的 `apply_external_force(direction, force, duration_ms=150, source=&"duang", triggers_knockback=true)`（Damage Resolution CR-6 定义的非伤害外力接口），**不**经过 `take_damage()`（击退环本身不造成伤害，见 OQ-4）。质量除法、位移上限由移动系统/Enemy AI 负责（与 Damage Resolution F-9 同源规则）。该接口的最终签名在 ADR-0012（DuangParryComponent）冻结。

**示例**：dist=0 → 420；dist=70.2（半程）→ 420×(1-0.4)=252；dist=140.4（边缘）→ 420×0.2≈84；dist=150（>半径）→ **0**（外圈截断，与 AC-Duang-14 一致）。

### D.6 能量经济平衡（分析结论，非运行时公式）

- **毛收入盈亏平衡成功率 ≈ 30%**（忽略每次尝试都要付的 30 成本）：`s × 70 = (1−s) × 30 → s = 0.30`。这是"期望奖励 ≥ 期望失败损失（不含成功成本）"的门槛线。
- **净 EV 盈亏平衡成功率 ≈ 42.86%**（含成功也要付 30）：付费弹反成功净 +40（70−30）、失败净 −30，令 `s × (+40) + (1−s) × (−30) = 0 → s = 30/70 ≈ 0.4286`。低于此成功率净亏能量。s=30% 时净 EV = 0.3×40 + 0.7×(−30) = −9/次（负期望）。2026-08-05 复审澄清此前两份文档混用了这两个定义。
- **付费弹反净收益**：成功一次净 +40 能量（70−30）。
- **到激光（100）时间参考**：开局初始 20，免费 stock 弹反 +70 到 90，再补一个普通主炮击杀 +10 即满（约 5–8 秒）；新手若净 EV 长期为负（成功率 <42.86%），仅靠免费 stock 保命、靠击杀攒能。
- **击杀能量**：按类型由 Resources 定义（普通 10、近距离/弱点 20、冲撞 30，连击另算），非单一 25。
- **防刷观察项**：免费 stock 每 5 秒白送 +70 可能被可预测弹源刷能，但从初始 20 到 90 后仍需再补 10（一个普通击杀）才能激光，MVP 接受；2026-08-05 复审决定**保持 +70 不降为 +50**（5s 单发安全网、遭遇设计抑制龟缩、降低有害新手入门）；若实测过强，通过 `FREE_STOCK_RECHARGE` 或单位时间弹反能量上限调节。

## Edge Cases

- **如果玩家在激活窗口内被不可弹反攻击命中（重弹/爆炸/冲撞/光束）**：该攻击正常造成伤害与击退，**不触发成功结算、不返还已消耗的免费 stock 或能量**；若成功结算已先发生（已施加 0.3s "duang" 无敌），则在无敌期内该攻击=0 伤害并推开。
- **如果激活窗口内同时有多个可弹反弹体进入**：全部反弹，但奖励按 D.3 递增且只结算一次（首发 70，每多一发+10，封顶 100），`armor_counter_succeeded` 只发一次、携带所有反弹弹 id。
- **如果激活窗口内没有任何弹体进入（空挥）**：进入 `MISS`，消耗不返还，无无敌帧、无奖励，仅 0.45s 冷却。
- **如果玩家无免费 stock 且能量 < 30 时按下**：不进入 `ACTIVE`，播放"能量不足"反馈（HUD 提示+轻微震动），不扣任何资源、不进冷却。
- **如果玩家在冷却期间按下**：输入被忽略，不消耗、不反馈（或仅短促"未就绪"提示），防止误触浪费。
- **如果反弹弹飞行中目标敌人死亡**：反弹弹**继续沿锁定方向直线飞出**，不重选目标（2026-08-05 复审修正，消除 D.4 与本条的矛盾）；命中下一个可碰撞对象或场景后正常结算，寿命结束则销毁。
- **如果反弹弹命中油桶/爆炸物**：按主武器弹规则引爆，触发连锁爆炸（连锁规则由 Explosions #5 拥有）。
- **如果反弹弹命中另一个玩家（本地双人）**：按友军免伤规则=0 伤害，仅施加友军推开力与钢银色 Tier C 反馈，不结算击杀能量。
- **如果玩家在 "duang" 无敌期内再次按下 Duang**：0.3s 无敌与 0.45s 冷却并行；冷却未结束则输入忽略（同一来源无敌不刷新，沿用 Damage Resolution 的"同源不堆叠"规则）。
- **如果弹反时玩家正受到击退/移动惯性中**：弹反不打断移动、不锁控制；击退环对敌人施加冲量，玩家自身移动由 Tank Movement 照常积分。
- **如果同一发弹体被两个玩家在同一帧弹反**：若两玩家 Duang 组件优先级相同（均为 0），**按 `player_index` 较小者优先获得弹体归属**（确定性 tie-break，不依赖场景树顺序）；弹体归属后正常结算，奖励各算各的，不重复发放同一弹体的反弹奖励。具体组件优先级在 ADR-0012 冻结。
- **如果 PARRY_WINDOW 内弹体在判定半径边缘快速穿过（高速弹一帧进出）**：每帧（物理帧）以 `PhysicsDirectSpaceState2D.intersect_shape`（CircleShape2D 半径 78，主方案）做覆盖查询，该查询返回查询瞬间所有与圆重叠的碰撞体——不依赖"进入事件"，因此弹体只要在某一物理帧处于圆内就会被命中。**但对于单帧位移超过 156px（直径，即 60FPS 下 ≈9360px/s）的极高速弹体，仍可能跨过圆而圆心从不在内**；Primary Weapon (#2) / Enemy AI (#11) 的弹体系统必须保证弹速低于此阈值，或在弹体自身实现 swept collision（`move_and_collide` + CCD / 帧间射线）以杜绝穿透。反弹弹（×1.9 速度）同样受此约束。该约束在 ADR-0012（DuangParryComponent）与弹体契约中固化。
- **如果弹反成功但能量已接近上限**：单次奖励先按 `MAX_PARRY_REWARD=100` 封顶，再加到当前能量上并 clamp 到 `MAX_ENERGY_OVERFLOW=150`（与 Resources CR-5 溢出机制一致）。例如玩家已有 90 能量并三弹反（+90）→ 150（进入溢出段，按 Resources 的 20/s 溢出快衰处理），**不再是"溢出丢弃"**（2026-08-05 复审修正）。超过 150 的部分丢弃。
- **如果免费 stock 充能期间玩家死亡/重试**：stock 与计时器重置为初始状态（开局 1 发可用）。
- **如果配置把 PARRY_COST 设为 0 或 PARRY_REWARD 设为 0**：0 消耗=无限付费弹反（退化为纯冷却制），0 奖励=弹反只反弹不产能；均为合法极端值，但会改变平衡，Tuning Knobs 标注其后果。

## Dependencies

### 上游依赖（本系统依赖它们）

| 系统 | 硬度 | 数据接口 |
|---|---|---|
| **Tank Movement (#1)** | 硬 | 读取玩家位置/朝向；弹反不锁控制；击退环通过物理冲量施加 |
| **Damage Resolution (#12)** | 硬 | `add_invulnerability(300,"duang")`；反弹弹 `take_damage()`；Tier C/block_type=2 反馈契约 |
| **Resources (#13)** | 硬 | 按下时 `try_consume_energy(30)`；成功事件触发 +70 能量（首发，每多一反 +10，单次封顶 100，可溢出至 150）。已同步，无待修订项。弹药机制已从 MVP 移除。 |
| **Input (#25)** | 硬 | Duang 按键（默认空格），支持重映射/手柄，带输入缓冲 |
| **Enemy AI (#11)** | 硬 | 每个敌弹必须标记 `parriable: bool`；普通弹=true，重弹/光束/冲撞=false |
| **Config / Data-Driven (#26)** | 硬 | 所有调参外部化 |

### 下游依赖（它们依赖本系统）

| 系统 | 硬度 | 数据接口 |
|---|---|---|
| **Charged Weapon (#3)** | 硬 | 弹反 +70 能量是激光的主要充能来源；监听 `armor_counter_succeeded` |
| **Primary Weapon (#2)** | 软 | 反弹弹复用弹体规格（速度 ×1.9、伤害 ×2.5、体积增大、instigator 改为弹反玩家）。弹药补满已从 MVP 移除，待 #2 确定有弹药资源后以条件性接口加回（OQ-8）。 |
| **Explosions (#5)** | 软 | 反弹弹引爆油桶；爆炸 AoE 标记为不可弹反 |
| **VFX (#24) / Audio (#23)** | 硬 | 订阅成功/空挥/能量不足事件，播放金环/clang/hit-stop |
| **HUD (#18)** | 硬 | 显示免费 stock、能量、NO ENERGY |
| **Local Co-op (#7)** | 软 | 每玩家独立 stock/能量/冷却；友军免伤 |

### 双向一致性检查（2026-08-05 复审更新）

- **Resources (#13)**：已同步 ✅。消耗 30、首发奖励 70、每多一反 +10、单次封顶 100、免费 stock 5s 充满（上限 1）；能量可溢出至 150（Resources CR-5），Duang 奖励与其他能量来源遵循相同溢出规则。`/consistency-check` 2026-08-05 通过。
- **Damage Resolution (#12)**：`duang_invincibility_default_ms=300` 注册表值与本 GDD 一致 ✅；`block_type=2` 契约一致 ✅；`add_invulnerability(300, &"duang")` 与同源不刷新规则一致 ✅；击退环走 `apply_external_force()` 非伤害路径 ✅。
- **Charged Weapon (#3)**：+70→90 + 一个普通击杀 +10→100 的 5–8s 节奏是 #3 D.7 的核心路径，已批准，不得在未回归 #3 的情况下改动 +70。
- **systems-index.md**：#4 状态在本次复审后更新为 "In Review (revised 2026-08-05)"。

## Tuning Knobs

所有数值通过 Config (#26) 外部化，运行时可调。

| 旋钮 | 符号 | 默认 | 安全范围 | 过高的后果 | 过低的后果 |
|---|---|---|---|---|---|
| 弹反窗口 | PARRY_WINDOW | 0.22s | 0.10–0.50s | 见弹就反、无技巧 | 人类反应不及、挫败 |
| 弹反半径 | PARRY_RADIUS | 78px | 50–150px | "预知未来"式弹反 | 弹体擦身而过却没反到 |
| 弹反冷却 | PARRY_COOLDOWN | 0.45s | 0.20–1.00s | 可连按无节奏 | 空挥惩罚过重不敢用 |
| 免费 stock 充能 | FREE_STOCK_RECHARGE | 5.0s | 2.0–15.0s | 弹反几乎永久免费 | 安全网卡壳、新手不敢进攻 |
| 付费消耗 | PARRY_COST | 30 | 10–80 | 乱按无代价 | 只有高玩用得起 |
| 首发奖励 | PARRY_REWARD | 70 | 20–100 | 弹反成无限产能 | 弹反净亏、没人用 |
| 每多反一发 | PER_EXTRA_REWARD | 10 | 5–20 | 多弹场合能量爆炸 | 冲进交叉火力无额外奖赏 |
| 奖励上限 | MAX_PARRY_REWARD | 100 | 70–100 | — | 封顶过低、多反无意义 |
| 反弹速度倍率 | REFLECT_SPEED_MULT | 1.9 | 1.3–3.0 | 敌人无法反应 | 容易躲、惩罚射手感弱 |
| 反弹伤害倍率 | REFLECT_DMG_MULT | 2.5 | 1.5–5.0 | 一发秒杀一切 | 反弹不如自己开炮 |
| 击退环半径 | KNOCKBACK_RING_RADIUS | 140.4px | 80–200px | 全场被推、混乱 | 贴身才击退、范围感弱 |
| 最大击退 | MAX_KNOCKBACK | 420 | 100–500 | 敌人飞出屏、丢反馈 | 命中无重量感 |
| 击退衰减 | KNOCKBACK_FALLOFF | 0.8 | 0.0–1.0 | — | 边缘0力、反馈断层 |
| 命中停顿 | HIT_STOP | 0.085s | 0.03–0.20s | 打断节奏、卡顿感 | 英雄时刻不够重 |
| Duang 无敌帧 | duang_invincibility_ms | 300 | 100–500 | 弹反=免费位移、太强 | "我明明反了还挨打" |
| 击杀能量 | （见 Resources #13） | 普通 10 / 近距·弱点 20 / 冲撞 30 | — | 击杀盖过弹反成主产能 | 非弹反玩法攒能太慢 |
| 能量上限（溢出） | MAX_ENERGY_OVERFLOW | 150 | 100–250 | 真相源在 Resources #13；Duang 奖励可进入溢出段 | 溢出过宽失去泄压压力 |

**旋钮交互（调参时注意）：**
- `PARRY_COST` × `PARRY_REWARD` 共同决定盈亏平衡成功率（D.6）：净 EV 盈亏线 s=30/70≈42.86%；改任一个都会移动技能门槛。
- `FREE_STOCK_RECHARGE` 与 `PARRY_COOLDOWN` 共同决定免费弹反节奏：冷却 < 充能才不会让免费 stock 堆积（上限 1）。运行时应把 `FREE_STOCK_RECHARGE` clamp 到 ≥EPSILON，防止坏配置导致 D.1 除零。
- `PARRY_WINDOW` 与 `PARRY_RADIUS` 共同决定有效命中面积；两者同时调大要警惕"见弹就反"。
- `REFLECT_SPEED_MULT` 与瞬间锁定共同保证"惩罚射手"；反弹弹速度受弹体系统最大速度约束（见 Edge Case 高速穿透）。
- **+70 首发奖励是已锁定决策**（2026-08-05 creative-director）：与 Charged Weapon #3 D.7 的 5–8s 激光节奏绑定。vertical slice 若实测 >80% 能量来自 Duang，优先通过把 `PARRY_REWARD` 降到 50–60 或拉长 `FREE_STOCK_RECHARGE` 调节，不要在未回归 #3 的情况下擅改。

## Visual/Audio Requirements

> 视觉锚点：高清像素重装烟火。**弹反命中那 85ms 是全游戏视觉/音频权重最高的一拍**（原型验证为"最上头"瞬间）；充能激光是奖励兑现，冷色、持续、亮度更低，绝不抢金色一闪的风头。所有反馈遵循 art bible：清晰坦克轮廓、反馈优先于装饰。

### H.1 弹反成功 VFX 时间轴（总计 ~485ms）

| 时刻 | 时长 | 效果 | 规格 |
|---|---|---|---|
| 0ms | 85ms（hit-stop，FORCE_FULL_STOP 全冻层，`Engine.time_scale=0`，见 Damage Resolution CR-3） | 全屏金色闪光 | `#FFD700`，不透明度 85%→0%，Additive；亮度封顶 85%（防光敏） |
| 0ms | 85ms | 坦克本体反应 | 瞬间放大 1.12× 并保持；叠加 35% 金色覆盖；轮廓始终清晰 |
| 0ms | 400ms | 内层冲击波环 | 半径 12→78px（精确匹配判定半径），线宽 6→2px，`#FFD700→#FFF8DC`，EaseOutExpo；内填半透明金 60%→0% |
| 0ms | 300ms | 外层击退电报环 | 半径快速扩到 140.4px（=击退环半径），低不透明度金色 30%→0%，让玩家"看见"击退范围 |
| 15ms | 250ms | 金属碎片 | 8–12 块像素碎片（3–5px），银灰为主+2 块金色，360° 随机，180–320px/s，各自旋转 |
| 50ms | 300ms | 后处理 | 对比度 +25%→0、饱和度 +30%→0；可选轻微扭曲；**永不遮挡坦克** |

**P0 优先级**：0–85ms 的金色闪光 + hit-stop 必须做对，这是英雄时刻本身。

### H.2 弹反成功音频（"clang"，分层）

| 层 | 方向 | 混音 |
|---|---|---|
| 主冲击 | 2.8kHz 高频金属 clang，方波+锯齿带金属谐振，0ms 起音、120ms 指数衰减 | **最高优先级**，-2dB，盖过其他 SFX |
| 低频 | 80–160Hz 厚重冲击提供重量，5ms 起音、200ms 衰减 | -8dB；触发时侧链压其他 SFX -4dB |
| 成功尾音 | 金色大三和弦琶音（C-E-G），40ms 起音、350ms 衰减 | -12dB，仅成功时；miss 无此层 |
| 子弹反射 | 每发反弹一个"嗖"声，按反弹数叠加（≤8 层） | -15dB/发 |

### H.3 可弹反 vs 不可弹反的视觉语言（硬约束）

玩家必须在 0.22s 内判断"能不能反"。三重冗余（不只靠颜色，色盲安全）：

| 属性 | 可弹反（普通弹） | 不可弹反（重弹/爆炸/冲撞/光束） |
|---|---|---|
| 颜色 | 亮橙 `#FF6B35` | 紫 `#D9A8FF` |
| 形状 | 圆形 8×8px，2px 白边 | **菱形/六角形** 12×12px，4px 深紫边 |
| 拖尾 | 直拖尾 8px，橙渐变 | **锯齿拖尾** 16px，紫→粉，2Hz 缓慢呼吸（2026-08-05 复审从 15Hz 降至 2Hz——15Hz 落入 3–30Hz 光敏诱发性区间，违反 WCAG 2.3.1；"减少闪烁"选项下改为静态拖尾、无脉动） |
| 发光 | 稳定 6px | 强烈 12px，随脉动变化 |
| 飞行音 | 高频"咻"(1.5–2kHz) | 低频"嗡嗡"(200–400Hz)+失真 |

### H.4 状态反馈

| 状态 | 视觉 | 音频 |
|---|---|---|
| **MISS**（空挥） | 红色暗环 0→45px/150ms，线宽3，透明度40%→0，无闪光无 hit-stop | 闷"叮"，-10dB，800Hz，80ms 衰减 |
| **NO ENERGY** | 灰色小环闪 2 次（200ms）+ 坦克轻微红闪。**500ms 防抖冷却**，冷却内重复按键只反馈一次；音量/震动按连续失败次数递减（第 1 次全量，第 2 次 50%，第 3 次起音频降至最低 15%、视觉不透明度最低 30%），但**永不完全静音或隐藏反馈**（对齐 Charged Weapon #3 H.4，防止玩家误以为按键/手柄失效） | 电子"咔哒"，-12dB，轻失真；冷却内不重复发声 |
| **免费弹反就绪** | 金色脉冲环（32–36px，2Hz，透明度 30–60%），不挡坦克；就绪瞬间一次轻"叮" | 无持续音；就绪音 -15dB |

### H.5 镜头震动

| 事件 | 幅度 | 衰减 | 模式 |
|---|---|---|---|
| 弹反成功 | ±4px(X)/±3px(Y) | 250ms | 1/f 噪声；hit-stop 85ms 期间暂停震动 |
| MISS | ±1.5/±1px | 100ms | 正弦 |
| 不可弹反命中 | ±6/±5px | 350ms | 冲击衰减 |

### H.6 性能与无障碍

- 单次弹反粒子总数 < 20；冲击波+闪光 ≤2 draw call；低配降 50% 粒子、去掉扭曲。
- **光敏**：金色闪光 ≤85% 亮度、≤85ms 时长；不可弹反拖尾脉动 ≤2Hz（2026-08-05 修正）；提供"减少闪烁/减少动效"选项（闪光换成 ≤40% 半透明金覆盖、关闭所有脉动拖尾/就绪环、85ms 全冻 hit-stop 缩短为 ≤20ms 局部闪光、**屏幕震动幅度降至 ≤1px 或关闭**——成功 ±4px、MISS ±1.5px、不可弹反命中 ±6px 均受此约束）。
- **色盲**：可/不可弹反靠形状+拖尾区分；色盲模式下所有弹体使用**双色描边**确保在任意背景上可见（可弹反=白 2px 内描边+黑 1px 外描边；不可弹反=黑 2px 内描边+白 1px 外描边），避免纯黑/纯白描边在明暗背景上消失。
- **可见性**：坦克始终保持清晰轮廓；冲击波只画在轮廓外；提供"极简 VFX"选项（只留核心闪光+环）。
- 所有 VFX 保持像素风，不用模糊滤镜（art bible §3）。

### H.7 充能激光视觉（奖励兑现，低于弹反权重）

- 冷色玩家蓝 `#1E5AFF→#6B9FFF` 渐变，**峰值亮度 = 弹反闪光的 65%**；150ms 渐入（非瞬时）；12px 粗+4px 外发光；稳定持续光束，无 hit-stop、无全屏闪光；末端小爆炸+蓝色火花；持续嗡鸣 -6dB。
- 设计意图：激光是"战果展示"（冷静、强大、持续），弹反金色一闪才是高潮（爆发、瞬时）。

### H.8 待 VFX #24 / Audio #23 GDD 细化

本节定义需求与优先级；具体粒子图、音效素材、shader 实现在 VFX #24 与 Audio #23 GDD 中完成。

📌 **Asset Spec** — Visual/Audio requirements are defined. After the art bible §5–9 are approved, run `/asset-spec system:armor-counter-duang` to produce per-asset visual descriptions, dimensions, and generation prompts from this section.

## UI Requirements

Duang 不拥有独立屏幕，但其状态必须在核心战斗 HUD（`design/ux/hud.md`，待建）中常驻显示：

| UI 元素 | 内容 | 位置/形态 |
|---|---|---|
| **免费弹反指示器** | 免费 stock 就绪（金色脉冲环/图标）或充能进度（百分比/环条） | 玩家坦克身上（世界空间金色环，H.4）+ HUD 底部技能栏的 Duang 图标 |
| **能量条** | 当前能量/100；激光阈值 100 标记；弹反 +70 的跳变动画 | HUD 技能栏，与充能武器共用能量池 |
| **Duang 可用状态** | 有免费 stock 或能量≥30 时图标高亮；两者都无时灰暗 | 技能栏图标 |
| **NO ENERGY 提示** | 按下但无法触发时，"能量不足"短提示（~0.5s） | 坦克上方飘字 / HUD 中央下，不阻断 |
| **弹反成功确认** | "DUANG!" 或金色反馈文字（可选）+ 能量跳数 | 战斗反馈层 |
| **弹反计数/连击（可选）** | 连续弹反数（用于高阶玩家反馈，非 MVP 必需） | HUD 边缘 |

**交互要求：**
- 免费 stock 就绪的视觉提示必须在不看 HUD 的情况下也能感知（世界空间金色环已承担），HUD 图标是冗余确认。
- NO ENERGY 不能用模态/弹窗，只能用瞬时提示，不打断操作。
- 能量条变化必须有明确动效（+70 大幅跳动），让弹反奖励"看得见"（Resources AC-Feel-03）。
- 可重映射提示：键位显示跟随 Input #25 的当前绑定。
- 双人模式：P1/P2 各自一套，颜色与各派系色一致。

**UX spec 依赖**：这些元素的具体布局/字号/动效在 `/ux-design hud` 时细化；本 GDD 只定义"必须显示什么"。

> 📌 UX Flag — Armor Counter / Duang: 此系统有 HUD 需求。Pre-Production 阶段在写 epics 前，必须运行 `/ux-design hud` 创建 HUD 的 UX spec。引用 UI 的 story 应 cite `design/ux/hud.md`，而非直接 cite 本 GDD。

## Acceptance Criteria

### 逻辑/集成（可自动化测试）

- **AC-Duang-01（免费 stock 按下消耗）** GIVEN 玩家有 1 发免费 stock、0 能量，WHEN 在无弹可反时按下弹反，THEN 免费 stock 扣为 0、不扣能量、窗口结束后不返还。
- **AC-Duang-02（能量付费）** GIVEN 0 免费 stock、50 能量，WHEN 按下弹反，THEN 扣 30 能量（剩 20），弹反窗口激活 220ms。
- **AC-Duang-03（能量不足）** GIVEN 0 stock、29 能量，WHEN 按下，THEN 显示 NO ENERGY、窗口不激活、不扣资源。
- **AC-Duang-04（边界：恰好 30 能量）** GIVEN 0 stock、恰好 30 能量，WHEN 按下，THEN 扣 30（剩 0）且窗口成功激活。
- **AC-Duang-05（单弹奖励）** GIVEN 0 stock、30 能量且 1 发可弹反炮弹在 70px 处，WHEN 弹反成功，THEN 该弹反弹（速度×1.9、伤害×2.5、instigator=弹反玩家节点、锁定后直线飞行不追踪），玩家 +70 能量、获得 300ms 来源 `&"duang"` 的无敌帧。（弹药补满已从 MVP 移除，见 OQ-8）
- **AC-Duang-06（三弹递增加奖励）** GIVEN 3 发可弹反炮弹在半径内，WHEN 弹反成功，THEN 3 发全反弹，玩家 +90 能量（70+10×2）。
- **AC-Duang-07（单次奖励封顶 + 可溢出）** GIVEN 玩家已有 90 能量且 5 发可弹反炮弹在半径内，WHEN 弹反成功，THEN 5 发全反弹，单次奖励额 = min(100, 70+40)=100，最终能量 = min(150, 90+100)=**150（进入溢出段，按 Resources CR-5 的 20/s 快衰处理）**。GIVEN 玩家 0 能量且 5 发全反，THEN 最终能量 = min(150, 0+100)=100。
- **AC-Duang-08（空挥 MISS）** GIVEN 1 免费 stock、0 能量，WHEN 220ms 窗口内无弹进入，THEN stock 已消耗不返还、+0 能量、0 无敌帧、施加 450ms 冷却；冷却期间再次按下输入被忽略。
- **AC-Duang-09（不可弹反在成功前命中）** GIVEN 1 stock、100 血且一发紫色重弹接近，WHEN 在窗口内、任何可弹反弹接触之前被重弹命中，THEN 受到全额伤害、stock 不返还、窗口继续到 220ms 结束。
- **AC-Duang-10（成功后无敌挡住不可弹反）** GIVEN 1 stock，一发可弹反弹与一发重弹接近，WHEN 先反弹成功触发，随后重弹在 300ms 无敌内命中，THEN 重弹伤害=0；GIVEN 重弹在成功后 350ms（无敌已过期）命中，THEN 受到全额伤害。
- **AC-Duang-11（反弹锁定最近敌人）** GIVEN 弹反成功且 100px 与 200px 处各有一敌人，WHEN 炮弹反弹，THEN 该弹瞬间锁定距**炮弹位置**最近的存活敌人（distance_squared_to 比较），沿锁定方向以 1.9× 速度直线飞行。
- **AC-Duang-12（无敌人时反向直飞）** GIVEN 弹反成功且场上 0 敌人，WHEN 炮弹反弹，THEN 沿入射方向反向直线飞出、速度 1.9×。
- **AC-Duang-12b（目标死亡不重选）** GIVEN 反弹弹已锁定敌人 A 飞行，WHEN A 在命中前死亡，THEN 反弹弹继续沿原锁定方向直线飞出，不重选目标、不追踪（2026-08-05 复审修正）。
- **AC-Duang-13（边界：恰好在 78px）** GIVEN 一发可弹反炮弹距玩家中心 = 78.0px（通过注入 `PhysicsQueryWrapper` 返回精确重叠结果），WHEN 按下弹反，THEN 该弹被纳入判定并成功反弹；GIVEN 距离 = 78.001px（注入无重叠），THEN 不被反弹。
- **AC-Duang-14（击退衰减 + 外圈截断）** GIVEN 弹反成功，敌人 A 在 50px、B 在 120px、C 在 150px，WHEN 击退环展开，THEN A 受力 420×(1-0.8×50/140.4)≈300、B≈133、C（>140.4px）**受 0 击退**；所有力通过 `apply_external_force(direction, force, duration_ms=150, source=&"duang", triggers_knockback=true)` 施加，不经 `take_damage()`。
- **AC-Duang-15（免费 stock 5 秒充能且封顶 1）** GIVEN 玩家首次出生/重生，THEN 初始 stock=1；GIVEN stock=0，WHEN 经过 5000ms，THEN stock=1；再过 5000ms 仍为 1（不累积）。
- **AC-Duang-16（双人友军免伤）** GIVEN 双人同队，WHEN P1 反弹的炮弹命中 P2，THEN P2 受 0 伤害（instigator=P1 节点，正确判友军）。
- **AC-Duang-17（多弹去重 + 载荷完整）** GIVEN 一次按下中 5 发可弹反炮弹进入，WHEN 弹反成功，THEN 仅一次能量奖励（单次奖励额 ≤100）、`armor_counter_succeeded` 仅发一次，载荷 `reflected_projectile_ids` 数组**恰好包含全部 5 个弹体 id（无遗漏、无重复）**。
- **AC-Duang-22（帧原子性）** GIVEN 1 免费 stock 或 ≥30 能量，WHEN 按下弹反键（input 相位锁存），THEN stock 扣除/能量消耗 + ACTIVE 状态进入 + 窗口启动全部发生在同一个 `_physics_process` 物理帧内（通过测试缝 `last_state_change_frame` 与 Resources `last_consume_frame` 一致验证）。
- **AC-Duang-23（无敌帧来源 + 同源不刷新）** GIVEN 弹反成功，WHEN 查询玩家无敌状态，THEN 存在来源 `&"duang"`、剩余时长 300ms；GIVEN 在剩余 150ms 时再次弹反成功（理论上冷却中不可触发，但测试直接调接口），THEN 同源无敌不延长/刷新，剩余时长继续递减至 0（沿用 Damage Resolution CR-4 同源规则）。
- **AC-Duang-24（冷却期间输入忽略）** GIVEN MISS 或 SUCCESS 进入 450ms 冷却，WHEN 冷却期间按下弹反，THEN 输入被忽略、不扣资源、窗口不激活；冷却结束后按下正常触发。
- **AC-Duang-25（NO ENERGY 信号 + 防抖）** GIVEN 0 stock、29 能量，WHEN 按下，THEN 发射 `parry_no_energy` 信号（HUD/rumble 可订阅）、窗口不激活、不扣资源；GIVEN 500ms 防抖冷却内连按 3 次，THEN 仅第 1 次播放全量反馈、第 2 次 50%、第 3 次起音频最低 15%（永不完全静音），对齐 Charged Weapon #3 H.4。
- **AC-Duang-26（同帧双人弹反确定性归属）** GIVEN P1、P2 的弹反窗口在同一物理帧覆盖同一弹体，WHEN 结算，THEN 弹体归属 `player_index` 较小者（确定性 tie-break，不依赖场景树顺序），奖励各算各的、不重复发同一弹体的反弹奖励。
- **AC-Duang-27（成功 hit-stop 全冻层 — BLOCKING）** GIVEN 弹反成功，WHEN 监测全局 hit-stop，THEN `Engine.time_scale` 被置为 **0（FORCE_FULL_STOP 全冻层，见 Damage Resolution CR-3 step 9）持续恰好 85ms 后恢复 1.0**（通过测试缝 `last_hitstop_duration_ms` 验证）；GIVEN MISS 空挥，THEN hit-stop 时长 = 0。该全冻是 hit-stop 最强档（压制同窗口内 0.8x 慢镜、不叠加不延长），**不豁免**（与 Charged Weapon #3 LASER_BEAM 豁免相反）。实现机制（`ignore_time_scale=true` 重置定时器、4.6.3 spike）由 ADR-0012 冻结。
- **AC-Duang-28（反弹弹属性）** GIVEN 可弹反子弹速度 V、伤害 D、体积 S，WHEN 弹反成功，THEN 反弹弹速度 = V×1.9、伤害 = D×2.5、体积按 H.3 增大、collision layer/mask 切换为玩家方。

### 操作与视觉/音频（人工验证，ADVISORY）

- **AC-Duang-18（成功反馈）** GIVEN 弹反成功，THEN 播放金色冲击波、clang 音效、击退环展开至 140.4px（hit-stop 85ms 已提升为 AC-Duang-27 阻塞断言）。
- **AC-Duang-19（窗口内不锁操作）** GIVEN 弹反窗口激活，WHEN 窗口期间，THEN 玩家可自由移动、瞄准、开火，无输入锁定。
- **AC-Duang-20（可/不可弹反可读性）** GIVEN 普通弹与紫色重弹同时出现，WHEN 新玩家观察，THEN 无需提示即可在 0.22s 内凭形状+颜色+拖尾（≤2Hz 呼吸，非 15Hz 脉动）区分两者；色盲模式下双色描边在明暗背景上均可见。
- **AC-Duang-21（免费就绪可感知）** GIVEN 免费 stock 就绪，WHEN 不看 HUD，THEN 玩家坦克上的金色脉冲环（2Hz，光敏安全）可让玩家感知就绪状态。

### 测试缝（实现时提供，对齐 ADR-0011 模式）

- Duang 组件：`get_free_stock()/set_free_stock(n)`、`last_state_change_frame`、`last_hitstop_duration_ms`、`get_remaining_window_frames()`、`get_invincibility_source() -> StringName`、`get_invincibility_remaining_ms(source: StringName) -> int`、`advance_physics_frames(n)`（确定性物理帧推进，用于窗口/冷却/充能计时）。
- Resources：直接设置/读取玩家能量、模拟消耗失败注入、只读 `last_consume_frame`（#13 已有）。
- 弹体：可注入工厂生成指定 `parriable` 标记、位置、速度的弹体；`PhysicsQueryWrapper` 注入预设的 78px 圆查询命中/边界结果（与 Charged Weapon 共用）。
- CombatEventBus：可观测 `armor_counter_succeeded` 信号载荷（`action_id`、`player_id`、`reflected_projectile_ids: Array[int]`）。
- DamageableComponent2D：替身记录 `add_invulnerability` 调用、`take_damage` 帧号、`apply_external_force` 调用与参数。
- Audio/Feedback：暴露 `last_no_energy_feedback_volume_normalized: float` 与 `parry_no_energy_call_count: int` 等观测缝，用于断言 AC-Duang-25 的防抖音量递减（100%/50%/15%，永不完全静音）。

## Open Questions

| # | 问题 | 负责人 | 目标解决时机 |
|---|---|---|---|
| OQ-1 | **免费 stock 是否应受战斗加速？** MVP 用线性 5 秒。vertical slice 可测"身边敌弹越多充能越快"的正反馈变体（systems-designer 方案 B），验证是否过强。 | game-designer | vertical slice 调参 |
| OQ-2 | **反弹弹是否要从"瞬间锁定"改为转向弧线？** MVP 用瞬间锁定（原型已验证惩罚射手感）。若敌人感觉没有反制空间，可改为高转向率弧线（≥8 rad/s），避免重新出现"打不回射手"。 | game-designer | Enemy AI #11 完成后 |
| OQ-3 | **完美弹反窗口是否加入？** MVP 不做（统一奖励已爽）。后期可作为精通/花式系统：窗口后段命中给纯视觉/分数奖励，不给能量（避免破坏经济）。 | game-designer | post-MVP |
| OQ-4 | **击退环是否伤害敌人？** MVP 击退环只施加冲量、不造伤害（反弹弹与激光负责伤害）。若清场感不足，可评估给环内敌人少量直接伤害。 | game-designer | vertical slice |
| OQ-5 | **不可弹反攻击的完整集合**：已定重弹/爆炸 AoE/冲撞/光束；Boss 专属攻击（持续扫束、弹幕形态）哪些可弹反哪些不可，待 Boss #9 GDD 定义。 | game-designer | Boss #9 GDD 时 |
| OQ-6 | **双人模式下两玩家同时弹反同一弹**的帧归属与视觉叠加，需在 Local Co-op #7 与物理帧序（ADR-0007）下联调。 | gameplay-programmer | Local Co-op #7 时 |
| OQ-7 | ✅ **已解决（2026-08-04）**：`resources.md` 已修订（Duang 奖励 20→70、新增 PER_EXTRA/MAX_REWARD/免费 stock 配置），`/consistency-check` 通过。 | game-designer | 已完成 |
| OQ-8 | ✅ **已解决（2026-08-05 复审）**：Duang 成功奖励中的"主炮弹药补满"从 MVP 移除。Resources #13 只追踪能量，Primary Weapon #2 尚未确定是否有弹药资源；待 #2 GDD 定义后，若存在弹药机制再以条件性接口加回（成功时调 `primary_weapon.try_refill_ammo()`，无限弹药则为 no-op）。MVP 奖励仅为 +能量 + 无敌 + 反弹弹。 | game-designer | 已完成（推迟到 #2） |
| OQ-9 | **DuangParryComponent 架构（ADR-0012）**：需冻结 `process_physics_priority=0`、检测策略（`intersect_shape` CircleShape2D 为主、手动距离为 fallback）、组件信号、`apply_external_force` 击退路径、`PhysicsQueryWrapper` 测试缝；以及 **FORCE_FULL_STOP 全冻 hit-stop 的设置/重置机制**（`Engine.time_scale=0`、`SceneTree.create_timer(0.085, ignore_time_scale=true)` 调度重置）和 4.6.3 spike 验证 `ignore_time_scale` 在 `time_scale=0` 下正常 tick、全冻与 0.8x 慢镜的合并/压制规则（见 Damage Resolution CR-3 step 9）。镜像 ADR-0011 模式。 | technical-director / godot-specialist | 实现前 |
