# Damage Resolution (生命与伤害结算) — System #12

> **Status**: Revised (2026-08-14 — aligned F-7 falloff, explosion seam, and hit-stop/knockback prose to the shipped fuse-walk implementation per ADR-0013)
> **Author**: User + Claude (`/design-system` + `/design-review` full mode)
> **Last Updated**: 2026-08-14 (F-7 is now flat-full inner core + linear outer-ring falloff computed inside #12 from raw geometry passed by #5; `take_damage` returns `DamageEvent` and takes `explosion_distance`/`explosion_radius`; global hit-stop reserved for weakpoint/explosion, not routine kills. Prior: 2026-08-05 LASER_BEAM hit-stop exemption; 2026-07-20 CombatEventBus contract, Ram dedup, explosion-query ownership)
> **Implements Pillar**: Pillar 2 (爆炸即反馈) — every hit produces immediate, tangible feedback; Pillar 3 (主动进攻胜过被动生存) — provides event data for offense incentives, self-damage disabled to encourage aggressive play

## Overview

伤害结算系统是《钢铁怒火：突击核心》战斗反馈的核心，负责处理所有实体的生命值、伤害判定、减伤计算、无敌帧、击退触发和死亡逻辑。玩家每一次主炮命中、冲撞碾压、爆炸冲击、装甲反冲弹反，以及敌人的每一次攻击，都通过这个系统计算最终结果并触发对应反馈。
系统的核心设计目标是**"每一炮都有重量"**：玩家打中敌人时能立刻看到闪白、硬直、击退、伤害数字和金属撞击反馈，知道这一击结结实实命中了；玩家自己被击中时也有清晰的受击反馈、屏幕震动和短暂硬直，但不会像传统坦克游戏那样被打中就完全失控——配合冲刺无敌和Duang反冲窗口，玩家永远有主动反打的机会。双人模式下友军完全免伤，不会有友军火力误伤破坏合作体验。

所有伤害数值通过Config外部化，武器、冲撞、爆炸、反冲只需要提交"基础伤害+伤害来源+命中位置"，伤害系统负责计算护甲减伤、距离衰减、弱点加成、无敌帧判定，并向VFX/音频/UI/资源系统广播带完整数据的命中事件，作为进攻激励、连击计数、资源掉落等下游系统的事件枢纽。其他系统不需要重复实现伤害逻辑。

## Player Fantasy

你开炮打中敌人那一下，应该能**"看见、听见、感觉到"**：敌人车身闪白跳一下，金属撞击的闷响炸开，屏幕轻微一抖，飘出一个数字——你知道这一炮扎扎实实命中了。打中弱点、撞死小兵、引爆连锁爆炸的时候反馈更夸张，屏幕震得更厉害，碎片乱飞，你能清楚感觉到"这一下打疼了"。

你自己被击中的时候也不会像纸糊的一样被打爆——重型坦克有厚实的装甲感，被打中是"咚"的一声闷响，车身晃一下，屏幕边缘闪红，但**不会让你失去对坦克的控制**，你还能继续转向、漂移、开炮反打，甚至在正确时机按Duang把炮弹弹回去反杀。只有连续吃了太多伤害、护甲被打空的时候，才会坦克殉爆炸开成碎片，给你明确的"这波我浪了"的失败信号。

伤害系统不应该是数字跳动的数值游戏，而应该是**力量感的传递**：你打出去的每一炮都有重量，敌人的每一下攻击也有分量，但主动权永远在你手里——进攻永远比被动挨打更有收益。

## Detailed Design

### Core Types
```gdscript
enum DamageType { DIRECT, EXPLOSION, RAM, ENVIRONMENT }
enum FeedbackTier { TIER_A, TIER_B, TIER_C, TIER_D }
enum BlockType { DASH_INVULN, HIT_INVULN, DUANG_COUNTER, FRIENDLY_FIRE }

# 无敌源StringName约定（与BlockType一一对应）
const INVUL_SOURCE_DASH: StringName = "dash"
const INVUL_SOURCE_HIT: StringName = "hit"
const INVUL_SOURCE_DUANG: StringName = "duang"
const INVUL_SOURCE_FRIENDLY: StringName = "friendly"
```

### Core Rules

**CR-1 — 健康模型**：所有可伤害实体使用单一HP条模型，无护甲/护盾分层（预留护甲modifier扩展点）：
- `max_health`：最大生命值，配置在实体定义中
- `current_health`：当前生命值，初始=max_health，扣减后clamp到最小值0（不出现负HP）
- HP为0时实体死亡，触发死亡爆炸/特效/掉落
- 玩家死亡：播放0.5s殉爆动画，快速返回关卡检查点重试，不拖流程
- 双人模式：玩家P1/P2完全独立HP，友军伤害**完全关闭**，玩家子弹/爆炸/冲撞/反弹炮弹/触发的连锁爆炸对队友造成0伤害，仅保留物理推开力；环境伤害（陷阱/岩浆）对所有玩家生效
- **自伤规则**：玩家无法对自己造成伤害（自己的炮弹、自己触发的爆炸、自己的冲撞均不对自己造成伤害），冲刺无敌状态下穿过自己的爆炸完全安全，鼓励近距离激进打法（服务Pillar3）
- **连锁爆炸Instigator继承**：连锁爆炸的instigator设置为触发最初爆炸的原始实体（而非爆炸物本身），确保友军免伤规则正确生效，玩家触发的桶爆炸不会伤害队友

**CR-2 — 伤害类型**：支持4种伤害类型，各类型独立处理：
- **Direct（直接命中）**：主炮、机枪等直接碰撞伤害，全额命中无衰减，非无敌非友军命中至少造成1点伤害
- **Explosion（爆炸AOE）**：爆炸物/充能武器范围伤害：
  - 有效范围分为两部分：**内圈（80%爆炸半径）** 按距离从中心点线性衰减（满伤→1伤保底），内圈任何命中至少造成1点伤害并触发Tier A完整反馈；**外圈（剩余20%半径）** 无伤害无硬直，仅触发视觉涟漪特效
  - 范围、满伤半径、内外圈比例由爆炸源配置
- **Ram（冲撞）**：DashRam撞敌造成的伤害，只在冲刺状态下触发，同一次冲刺同一敌人只造成一次伤害。首次有效接触时：`base_damage == 0`保底1点；`base_damage < 0`视为无效输入，造成0点、触发Tier B并记录结构化警告；无敌/友军/重复dash接触仍为0伤害。
- **Environment（环境）**：撞墙、陷阱等环境伤害（撞墙默认0伤害仅硬直，陷阱伤害由关卡配置），无最小伤害

**CR-2.5 — 反馈分级体系（Feedback Tier System）**：所有命中接触按结果分为四级，只有真正未命中产生零反馈（作为所有反馈规则的统一真相源）：
| Tier | 触发条件 | 反馈内容 | 伤害/硬直 |
|------|----------|----------|-----------|
| **Tier A — 干净命中** | final_damage > 0 | 完整反馈：闪白、震屏、hit-stop、金属撞击音效、伤害数字、（敌人）硬直，强度随伤害/弱点缩放 | 全额伤害，按规则硬直 |
| **Tier B — 擦边接触** | final_damage = 0 但有物理接触（爆炸边缘、0伤害冲撞、撞墙、远距离擦弹） | 最小反馈：轻微金属"tink"声、小火花粒子效果，无闪白无震屏无伤害数字无硬直 | 0伤害，无硬直 |
| **Tier C — 格挡/无敌** | 命中时目标处于无敌帧（Dash/受击无敌/Duang反冲）或友军免伤 | 格挡反馈：金属"clang"偏转声、依成因区分的闪光特效（Dash蓝/受击橙/Duang金/友军钢银，见 CR-5）、（Duang成功）弹反视觉；无敌状态对玩家施加固定推开力，友军施加友军专属推开力 | 0伤害，无硬直 |
| **Tier D — 未命中** | 无物理接触（子弹打空、爆炸范围外） | 无任何反馈 | 0伤害 |

**CR-3 — 伤害计算顺序**：每次伤害提交按以下顺序计算：
1. **死亡判定**：目标已死亡（current_health ≤ 0 且进入Dead状态）直接返回；Dying状态下的命中仍触发Tier B擦边反馈但不扣血
2. **无敌帧判定**：目标`is_invulnerable()=true`时：
   - 伤害=0，不扣血
   - 施加固定推开力`INVULNERABLE_PUSH_FORCE`，不随伤害量变化
   - 触发Tier C格挡反馈，返回
3. **友军判定**：伤害instigator和目标都是玩家时（通过instigator追踪判定，而非直接source节点）：
   - 伤害=0，不扣血
   - 施加独立友军推开力`FRIENDLY_PUSH_FORCE`（不依赖final_damage）
   - 触发Tier C友军反馈（钢银色火花+专属thump声），返回
4. **距离衰减（F-7，#12 唯一所有者）**：#5 只把原始几何 `explosion_distance`/`explosion_radius` 传入 `take_damage()`，**绝不预算系数或重复查询物理空间**（ADR-0013）。#12 据此计算：内圈 `d ≤ explosion_radius * explosion_inner_ratio`（默认0.8）为**满伤核心**（factor=1.0）；外圈 `inner_radius < d ≤ explosion_radius` 从 1.0 线性衰减到 0.0；超出半径 factor=0（Tier B 擦边，涟漪+tink）。与早期"内圈从中心线性衰减"的草案不同——内圈现在是平坦满伤，衰减只发生在外环。
5. **弱点判定**：命中弱点标记（坦克尾部/侧面、Boss弱点）则伤害×`weakpoint_multiplier`
6. **伤害最终值**：
   - 整数，向下取整（类型转换使用`int(floor(...))`避免浮点精度问题）
   - 下限clamp到0，不允许负伤害
   - Direct 伤害非无敌非友军命中最小为1（保证每发主炮命中至少1点伤害）
   - Ram 伤害作为主动进攻动作保底1（非Direct但属于玩家主动进攻，避免0伤害无反馈）；首次有效接触 `base_damage == 0` 保底1，`base_damage < 0` 视为无效输入→0伤害+结构化警告；无敌/友军/重复dash接触仍为0
   - EXPLOSION 伤害在爆炸半径内（`explosion_factor > 0`，即内圈满伤核心 + 外环衰减带）保底1；半径外 factor=0 可到0
   - Environment 可到0
7. 扣减current_health，`current_health = max(current_health - final_damage, 0)`
8. 计算击退力（输出原始力值，mass除法归属移动系统）：
   - 击退方向：优先使用hit_normal反方向，fallback到命中点到目标中心的反方向，零向量时使用固定向上方向
   - 基础击退力：`final_damage * KNOCKBACK_PER_DAMAGE`（`final_damage` 已包含 F-7 距离衰减，不再单独乘距离系数）
   - 玩家受击：击退力 × `player_knockback_mult`（默认0.5），`triggers_knockback=false`（不触发硬直状态，保留控制权），击退位移上限≤32px（半坦克身位），防止被打飞过远
   - 敌人受击：原始击退力不除mass（移动系统负责mass计算），`triggers_knockback=true`（普通敌人触发硬直），精英/Boss可配置`knockback_resistance`减免
   - mass ≤ EPSILON的不可推动实体跳过击退（mass检查唯一归属移动系统，Damage只传递原始力值）
9. 触发反馈（**hit-stop合并规则：每个DamageableComponent独立维护50ms合并窗口，窗口内多次hit-stop取最大值不叠加，不延长窗口时长，避免连续卡顿**）：
   - final_damage > 0：Tier A完整反馈，反馈强度按**绝对伤害值**缩放（而非相对生命值比例，保证同发炮弹打小兵和Boss反馈强度一致），玩家造成的伤害反馈强度+30%（进攻鼓励）
   - final_damage = 0 且有接触：Tier B擦边反馈（小火花+tink声，可选灰色缩小伤害数字由HUD系统控制）
   - 弱点命中：额外叠加1.5倍反馈强度，橙光+脆响+放大数字
   - 反馈分级判定基于final_damage最终值（包含弱点倍率、距离衰减后），弱点命中后伤害≥1即判定为Tier A
   - **Hit-stop全局/局部规则（实现已验证手感，待 ADR 修订）**：`hitstop_started` 信号始终按本地时长发射（玩家 20–50ms、敌人 30–80ms 按绝对伤害缩放，见 CR-5）；其中**仅弱点命中和爆炸**（`is_weakpoint or damage_type == EXPLOSION`）才通过 HitStopManager 请求全局 0.8x 慢镜。**常规击杀不触发全局 hit-stop**——垂直切片验证表明主炮连杀若每次都顿帧会破坏节奏，routine kills 只发本地信号供 VFX 反应。这是对早期"爆炸/弱点/击杀触发全局"草案的刻意偏离。
   - **充能激光（LASER_BEAM）豁免（2026-08-05 复审新增）**：当 `DamageEvent.feedback_profile == FEEDBACK_PROFILE_LASER_BEAM(4)` 时——包括激光光束 DIRECT 伤害、激光终点爆炸、以及激光直接引爆油桶的连锁爆炸——**不触发任何全局或局部 hit-stop**（`hitstop_duration_ms=0`、`Engine.time_scale` 保持 1.0），即便造成击杀或爆炸。这服务于激光"冷静、持续、不抢 Duang 风头"的手感（Duang 才有 85ms hit-stop），并满足 Charged Weapon #3 的 AC-Charged-30。该豁免只针对 hit-stop，不影响伤害结算、击杀流程、Tier A/B/C 反馈或 Resources 的产能过滤
   - **装甲反冲 Duang 全冻层（FORCE_FULL_STOP，2026-08-05 复审新增）**：Armor Counter / Duang (#4) 成功时触发独立的 **`Engine.time_scale=0` 完全冻结层，持续 85ms**，是 hit-stop 体系的最强档（强度序：Duang 全冻 > 0.8x 全局慢镜 > 局部实体 hit-stop > 无/豁免）。这服务于"金色一闪、画面静止"的英雄时刻（Player Fantasy load-bearing 文案），刻意高于激光(0)与爆炸/击杀(0.8x)。**合并规则（扩展 50ms 合并窗口）**：窗口内多源 hit-stop 叠加时取**最强档**而非最大时长——Duang 全冻期间任何 0.8x 慢镜被压制（不叠加、不延长），全冻结束后**不自动恢复**被压制的慢镜（避免 Duang 延长其他 hit-stop 造成 nondeterministic reset）。实现机制（Duang 组件设置/重置 `time_scale`、用 `SceneTree.create_timer(0.085, ignore_time_scale=true)` 调度重置以免重置定时器自身被冻结、4.6.3 spike 验证 `ignore_time_scale` 在 `time_scale=0` 下正常 tick）由 ADR-0012（DuangParryComponent）冻结。该全冻不豁免、不可被 LASER_BEAM 豁免覆盖。
10. current_health ≤ 0时触发死亡流程，发射`entity_died`信号，进入Dying状态

**CR-4 — 无敌帧规则**：
无敌帧使用按来源独立计时的字典机制，`is_invulnerable()`返回任一来源激活即为true（术语"引用计数"为表述简化，实际为 per-source 定时器追踪）：
- 玩家Dash全程无敌（由移动系统管理）
- 玩家受击后有**0.3s（18帧）受击无敌**，防止连续伤害瞬秒；受击无敌有0.8s冷却时间，冷却期内再次受击不触发新的无敌帧（默认值为初始调优参数，垂直切片测试时可根据手感调整）
- Duang反冲成功后有0.3s无敌窗口，仅在实际弹反成功时触发
- **跨源独立、同源不堆叠不刷新**：不同来源（dash/hit/duang）的无敌帧可正常重叠（取最长剩余时间）；同一来源重复调用add_invulnerability不延长/刷新现有窗口，仅在当前同源窗口结束后新窗口才生效；同源判定为StringName精确匹配（区分大小写）
- 敌人默认无i-frames，连续命中全额伤害（精英/Boss可单独配置i-frames和冷却）
- 无敌状态下仍然触发物理推开（推开方向为远离伤害来源方向，避免玩家被推入进一步危险），但不扣血，触发Tier C格挡反馈
- 无敌推开力叠加有上限：多个爆炸同时命中无敌玩家时，总推开力不超过INVULNERABLE_PUSH_FORCE×2，防止被推过墙体

**CR-5 — 受击反馈**：反馈强度随绝对伤害值线性缩放（0-1倍，最大1.5倍弱点加成），所有lerp公式添加显式clamp避免异常值：
- 玩家受击（进攻方反馈强度额外×1.3，服务Pillar3）：
  - 车身闪白时长：`clamp(lerp(0.05s, 0.15s, final_damage / 30), 0.05s, 0.15s)`
  - 屏幕边缘红闪强度：随伤害量线性增加
  - 震屏幅度：`clamp(lerp(0.5, 2.0, final_damage / 50), 0.5, 2.0)`
  - Hit-stop时长：`clamp(lerp(20ms, 50ms, final_damage / 30), 20ms, 50ms)`（减速但不打断移动/开火，保持控制权；hit-stop期间输入缓存不丢失）
  - 击退位移上限32px（半车身位，避免"滑冰感"）
- 敌人受击（命中反馈强于玩家受击，服务Pillar3）：
  - 车身闪白0.1s（非弱点命中也有局部闪白，避免Boss"打墙感"）
  - 击退力按CR-3计算
  - 普通敌人：`clamp(lerp(40ms, 80ms, final_damage / 30), 40ms, 80ms)`动作中断（仅打断当前攻击，不阻止移动/AI决策）
  - 精英/Boss：仅弱点命中触发动作中断，普通命中仍触发局部闪白+10ms hit-stop+伤害数字
  - 金属撞击音效音量随伤害量缩放
  - 飘伤害数字
- 弱点命中：额外叠加1.5倍反馈强度，闪橙光、"叮"的脆响、伤害数字放大加粗
- 死亡：大爆炸、碎片飞溅、屏幕剧烈震动、0.5s慢镜头（仅敌人死亡慢镜头，玩家死亡无慢镜头直接进入重试）
- 大伤害反馈：单次伤害超过目标max_health 30%时，额外触发0.1s**目标局部慢镜头**（玩家输入不受影响）和破甲音效
- Tier C反馈差异化：
  - Dash无敌：蓝色流光+轻微"whoosh"声
  - 受击i-frame：橙色闪光+闷响
  - Duang弹反成功：金色环状冲击波+响亮"clang"声
  - 友军免伤：钢银色圆形波纹+低沉"thump"声

**CR-6 — 公开接口**：所有可伤害实体挂载`DamageableComponent2D`节点，组件在`_enter_tree()`自动加入`"damageable"`组和`"has_damageable"`标记组，`_exit_tree()`自动退出组并取消所有活跃定时器，禁止手动管理组关系，实现以下接口：
```gdscript
enum DamageType { DIRECT, EXPLOSION, RAM, ENVIRONMENT }
enum FeedbackTier { TIER_A, TIER_B, TIER_C, TIER_D }

# 伤害事件数据对象，替代多参数信号
# 使用RefCounted而非Resource：轻量级运行时数据载体，无需编辑器序列化，避免Resource共享引用导致的并发修改问题
# 规则：订阅方禁止修改DamageEvent实例属性，所有字段只读
class_name DamageEvent
extends RefCounted
var final_damage: int
var damage_type: DamageType
var is_weakpoint: bool
var hit_position: Vector2
var hit_normal: Vector2
var target_id: int = -1  # 受击实体实例ID
var instigator_id: int = -1  # 发起者实例ID，供本地诊断/非玩家来源追踪
var instigator_player_id: int = -1  # 稳定玩家槽位：-1=非玩家，0=P1，1=P2；在结算时从有效instigator.player_index捕获
var instigator_position: Vector2 = Vector2.ZERO  # 结算时快照，供近距离奖励判定；不依赖事后解析Node
var source_id: int = -1
var action_id: int = -1  # 同一行为链ID；反弹、击杀等跨事件去重
var batch_id: int = -1  # 同一爆炸批次ID；非批量行为=-1
var weapon_type: int = 0
var dash_id: int = -1  # 冲撞伤害专属：移动系统生成的唯一冲刺ID，用于ram去重
var feedback_profile: int = 0  # 反馈类型：0=CANNON主炮,1=RAM冲撞,2=EXPLOSION爆炸,3=ENVIRONMENT环境,4=LASER_BEAM充能激光，供VFX/Audio差异化反馈；LASER_BEAM 被 Resources 用于过滤——激光击杀/伤害不产能、不计连击
var is_player_target: bool
var player_index: int = -1  # 受击目标玩家槽位：-1=非玩家，0=P1，1=P2，从父节点player_index属性读取
var feedback_tier: FeedbackTier
var hitstop_duration_ms: int
var hitstop_is_global: bool = false
var is_killing_blow: bool
var block_type: BlockType = BlockType.DASH_INVULN  # TierC时有效，使用BlockType枚举保证类型安全
var explosion_distance: float = 0.0  # F-7原始几何：目标到爆炸中心的像素距离（#5传入，#12计算系数）
var explosion_radius: float = 0.0    # F-7原始几何：该桶的爆炸半径（#5传入）

func take_damage(
    amount: float,
    instigator: Node = null,  # 伤害发起者（玩家/敌人），用于友军判定，可为null
    source: Node = null,  # 直接伤害源（子弹/爆炸/碰撞体），可为null
    damage_type: DamageType,
    hit_position: Vector2,
    is_weakpoint: bool = false,
    knockback_override: float = -1.0,  # -1=使用计算值（GDScript 4.6 无? nullable语法，使用-1哨兵值）
    hit_normal: Vector2 = Vector2.ZERO,  # ZERO=通过source到hit_position方向自动计算
    weapon_type: int = 0,  # 武器类型ID，供音频/特效差异化
    dash_id: int = -1,  # 冲撞伤害专属：冲刺唯一ID，用于去重，-1=非冲撞伤害
    action_id: int = -1,  # 同一玩家行为链ID；武器/Duang/冲刺源头生成并透传
    batch_id: int = -1,  # 同一爆炸批次ID；非批量行为=-1
    feedback_profile: int = 0,  # 反馈类型，对应DamageEvent.FEEDBACK_PROFILE_*枚举
    explosion_distance: float = 0.0,  # EXPLOSION专属：#5传入原始距离，F-7在#12内计算
    explosion_radius: float = 0.0  # EXPLOSION专属：#5传入原始半径
) -> DamageEvent:  # 返回不可变事件；dead/无敌/友军/重复ram等短路返回null或Tier B/C事件

func is_invulnerable() -> bool:
func get_health() -> int:
func get_max_health() -> int:
func add_invulnerability(duration_ms: int, source: StringName) -> void:  # 创建子Timer节点管理生命周期，_exit_tree时自动清理
func remove_invulnerability(source: StringName) -> void:  # 仅用于提前取消无敌
func is_friendly_to(other: Node) -> bool:  # 默认实现：双方都在"player"组则为友军，可注入/覆盖
```
- **实现注意**：使用子`Timer`节点而非`SceneTreeTimer`管理无敌时长，确保组件退出场景树时定时器自动随节点释放，避免回调触发在僵尸组件上导致崩溃；定时器信号使用`CONNECT_ONE_SHOT`连接
- 组件通过**类型化接口**校验父节点能力：父节点需实现`apply_external_force(direction: Vector2, force: float, duration_ms: int, source: StringName, triggers_knockback: bool = false)`方法（签名与移动系统完全对齐），缺失则跳过击退；所有质量/不可推动检查由移动系统统一处理，伤害系统不做mass相关判断
- **物理帧同步**：所有伤害计算、击退力施加均在`_physics_process`中执行，避免与移动系统的物理更新产生竞态条件
- **CombatEventBus发布契约（实现前置）**：保留组件本地信号供VFX/HUD/AI等近端订阅；同时将同一个只读`DamageEvent`实例发布到CombatEventBus。固定顺序为：状态更新 → 本地`health_changed` → 本地`damage_taken` → 总线`combat_damage_resolved(event)` → 击退/Hit-stop信号 → 若击杀则本地`entity_died` → 总线`combat_entity_died(event)`。ADR-0004 (CombatEventBus)必须在实现前接受，并将此契约传播到Resources、Armor Counter和Explosions。
- **玩家槽位捕获**：结算时若`instigator`有效且具有`player_index`属性，则复制到`event.instigator_player_id`；否则为-1。Resources只消费此稳定槽位ID，不通过`instance_from_id()`猜测玩家归属。
- 伤害来源（武器、冲刺、爆炸）只需要调用`take_damage()`提交基础伤害和命中信息，不需要自己计算减伤/无敌/友军判定
- 所有Node参数在使用前必须校验`is_instance_valid()`，无效节点视为null，信号中仅传递实例ID而非Node引用避免崩溃
- instigator追踪：子弹/爆炸等投射物必须携带创建者引用作为instigator，非投射物伤害instigator规则：冲撞=冲刺实体，环境伤害=null，自伤=self；避免友军判定误判（投射物本身不是玩家节点）；连锁爆炸继承原始instigator而非爆炸物本身
- 击退方向计算优先级：hit_normal反方向 → source位置到hit_position方向 → Vector2.UP（零向量兜底）
- **激光反馈档位**：充能激光（Charged Weapon #3）提交伤害时使用`feedback_profile=FEEDBACK_PROFILE_LASER_BEAM=4`。该档位的命中/击杀事件仍正常发布到CombatEventBus并触发VFX/Audio反馈，但：(a) Resources #13按此标识过滤，**不为激光造成的击杀/伤害发放能量、不计连击、不发助攻**（包括激光直接引爆油桶的连锁击杀，由 Explosions #5 传播 `feedback_profile_override` 实现）；(b) 按 CR-3 step 9 **豁免全部全局/局部 hit-stop**（`Engine.time_scale` 恒为 1.0，满足 AC-Charged-30）。
- 组件自动防止同实体多实例挂载：`_enter_tree()`检查父节点是否在`"has_damageable"`组，有则报错销毁自身；组操作使用`call_deferred()`避免同一帧组查询的竞态条件
- **爆炸查询所有权**：Explosions (#5) 唯一负责空间发现（基于 `"damageable"`/`"explosives"` 组的距离过滤，不依赖碰撞层）、`intersect_ray` 遮挡判定和外圈接触识别；Damage Resolution 只拥有 F-7 距离衰减和最终伤害结算。#5 将**原始几何** `explosion_distance`（目标到爆心的像素距离）与 `explosion_radius`（该桶半径）连同 `action_id`/`batch_id` 一起传入 `take_damage()`，由 #12 计算系数——**禁止** #12 预算/接收 `explosion_distance_factor` 或重复查询物理空间（ADR-0013 单向接缝）。
- **Ram冲撞去重（唯一正确性所有者）**：Damage Resolution以`(dash_id, target_id)`为键维护`recent_ram_sources`字典，条目固定500ms TTL自动过期；同一dash+同一目标仅首次有效接触造成伤害，后续接触返回Tier B/0伤害。Movement不得跳过`take_damage()`调用或主动清理此字典；它可独立记录首次接触仅用于递减hit-stop/VFX，不参与伤害正确性。

**CR-7 — 信号定义**：所有信号在状态更新完成后按固定顺序发射（health_changed → damage_taken → knockback_applied → hitstop_started → entity_died），`damage_taken`对所有命中事件触发（无论是否造成伤害），通过`feedback_tier`区分级别，下游系统统一订阅一个信号即可处理所有反馈：
```gdscript
signal health_changed(entity_id: int, old_health: int, new_health: int, max_health: int)
signal damage_taken(entity_id: int, event: DamageEvent)  # 所有命中事件统一触发，包含完整数据
signal knockback_applied(entity_id: int, force: float, direction: Vector2, duration_ms: int, source: StringName, triggers_knockback: bool)
signal hitstop_started(entity_id: int, duration_ms: int, is_global: bool)
signal entity_died(entity_id: int, killer_id: int, damage_type: DamageType, death_position: Vector2)  # 传递实例ID
signal invincibility_started(entity_id: int, duration_ms: int, source: StringName)
signal invincibility_ended(entity_id: int, source: StringName)
```
- **移除冗余信号**：`zero_damage_contact`和`damage_blocked`合并入`damage_taken`信号，通过`event.feedback_tier`区分Tier B/Tier C，通过`event.block_type`区分格挡类型；`weakpoint_hit`通过`event.is_weakpoint`标识
- 信号中所有实体引用传递实例ID（`get_instance_id()`），订阅方使用`instance_from_id()`安全解析，解析前必须检查`is_instance_valid()`避免崩溃
- Dying状态实体不再接收击退力，仅触发Tier B反馈
- **状态转换规则**：实体进入Dying状态时，切换碰撞层为仅检测子弹/爆炸查询层，不再阻挡玩家移动或物理碰撞；2秒超时后自动进入Dead状态禁用所有碰撞
- 信号发射顺序保证：health_changed更新后发damage_taken，击杀时最后发entity_died，订阅方可依赖状态一致性
- **死亡状态顺序**：进入Dying状态 → 停止所有活跃无敌定时器 → 切换碰撞层 → 发射entity_died信号 → 播放死亡动画 → 超时进入Dead状态清理

### States and Transitions

伤害系统本身无复杂状态机，实体健康状态为简单三态：
| 状态 | 进入条件 | 行为 |
|------|----------|------|
| **Alive** | 实体生成，current_health > 0 | 正常接受伤害，触发对应Tier反馈 |
| **Dying** | current_health = 0 | 保留碰撞层用于命中检测，播放死亡动画/特效，期间命中触发Tier B擦边反馈但不扣血，2秒超时保护动画未完成也强制清理 |
| **Dead** | 死亡动画播放完成/超时 | 禁用碰撞，清理实体，触发掉落/计分逻辑 |

> Invulnerability是独立的状态修饰符，不是健康状态：通过per-source Timer节点字典跟踪，可在Alive状态下叠加激活，`add_invulnerability`自动创建子Timer节点过期无需手动调用remove，组件退出时自动清理所有定时器。
> 状态转换：Alive → Dying（HP=0）→ Dead（动画完成/超时）；Dying状态下保留子弹/爆炸检测碰撞但不阻挡玩家移动、不扣血，Dead状态下忽略所有伤害。
> **冲撞去重规则**：`recent_ram_sources`字典以`(dash_id, target_id)`为键，500ms TTL；仅首次有效接触造成伤害，后续Tier B/0伤害。字典大小上限64，超出自动清理最早条目。

### Interactions with Other Systems

| 系统 | 方向 | 接口/数据流 | 所有者 |
|------|------|-------------|--------|
| **Tank Movement (#1)** | 移动↔伤害 | DashRam撞敌调用`take_damage(ram_damage, ...)`；伤害系统读取移动系统的`is_dash_invulnerable()`；受击时调用`apply_external_force(force, direction, triggers_knockback)`施加击退，玩家受击`triggers_knockback=false`，敌人受击`triggers_knockback=true` | 移动系统负责物理击退，伤害系统负责HP扣减和参数传递 |
| **Input (#25)** | 无直接交互 | 玩家输入不直接触发伤害，由武器/冲刺系统消费输入后调用伤害接口 | — |
| **Config (#26)** | Config→伤害 | 所有基础伤害值、HP值、i-frame时长、弱点倍率、击退参数通过Config外部化 | 伤害系统读取Config配置，支持依赖注入参数方便单元测试 |
| **Test Infrastructure (#27)** | 伤害→测试 | 确定性伤害公式单元测试覆盖所有计算路径、无敌帧判定、友军免伤逻辑 | 伤害系统提供可注入接口供单元测试 |
| **Primary Weapon (#2) / Charged Weapon (#3)** | 武器→伤害 | 子弹命中/充能爆炸调用`take_damage()`提交伤害 | 武器系统负责命中检测，伤害系统负责结算 |
| **Explosions (#5)** | 爆炸→伤害 | Explosions 唯一负责基于组的空间发现、遮挡判定和外圈接触识别，将**原始几何** `explosion_distance`/`explosion_radius` 与 `action_id`/`batch_id`/`feedback_profile` 传入 `take_damage()` | 伤害系统负责 F-7 衰减计算和最终伤害结算，不重复物理查询、不接收预算系数（ADR-0013） |
| **Armor Counter / Duang (#4)** | 反冲→伤害 | Duang成功弹反敌方炮弹给反伤，同时调用`add_invulnerability(300, "duang")`给玩家0.3s无敌 | 反冲系统判定弹反成功，伤害系统结算反伤和无敌 |
| **Enemy AI (#11)** | AI→伤害/伤害→AI | 敌人攻击玩家调用`take_damage()`；敌人HP=0时通知AI系统死亡触发掉落/计分 | 伤害系统广播`entity_died`信号 |
| **Resources (#13)** | 伤害→CombatEventBus→资源 | 结算后向CombatEventBus发布`combat_damage_resolved(event)`和`combat_entity_died(event)`；Resources订阅总线事件 | 伤害系统提供完整Event载荷，资源计算规则由Resources拥有 |
| **Upgrades (#6)** | 伤害→升级 | 订阅`damage_taken`/`entity_died`信号实现进攻激励（吸血、增伤buff等） | 本系统仅提供事件数据 |
| **VFX (#24) / Audio (#23)** | 伤害→反馈 | 订阅伤害事件播放对应特效和音效（闪白/震动/爆炸音效/伤害数字） | 伤害系统广播信号，VFX/Audio负责表现 |
| **HUD (#18)** | 伤害→HUD | 订阅`health_changed`更新血条UI；订阅`damage_taken`飘伤害数字 | 伤害系统发送事件，HUD负责渲染，伤害数字视觉样式由HUD系统定义 |
| **Local Co-op (#7)** | 双人→伤害 | 友军免伤判定，P1/P2之间所有类型伤害=0，仅推开；instigator追踪确保玩家发射的子弹/爆炸正确识别友军 | 伤害系统通过instigator引用自动跳过友军伤害，友军命中触发专属Tier C反馈（钢银色火花+thump声） |

## Formulas

本系统公式简单，仅伤害结算相关计算，无复杂状态公式。所有浮点计算最后转换为int时使用`int(floor(...))`避免精度问题。

### 爆炸距离衰减公式（F-7，#12 唯一所有者）
与早期"内圈从中心线性衰减"草案不同：**内圈是平坦满伤核心**，线性衰减只发生在 `inner_radius → explosion_radius` 外环。`distance`/`radius` 由 #5 作为原始几何传入，#12 不做物理查询。非爆炸伤害 `explosion_factor = 1.0`。
```
# 仅当 damage_type == EXPLOSION 且 explosion_radius > 0 时应用；否则 factor=1.0
inner_radius = explosion_radius * explosion_inner_ratio  # explosion_inner_ratio 默认0.8，来自 DamageConfig
if distance <= inner_radius:
    explosion_factor = 1.0                       # 内圈满伤核心
elif distance <= explosion_radius:
    explosion_factor = 1.0 - (distance - inner_radius) / (explosion_radius - inner_radius)  # 外环 1→0 线性
else:
    explosion_factor = 0.0                       # 半径外，无伤害
explosion_min_damage = 1 if explosion_factor > 0.0 else 0   # 半径内（含外环衰减带）保底1
calculated_damage = max(base_damage, 0.0) * (WEAKPOINT_MULTIPLIER if is_weakpoint else 1.0) * explosion_factor
final_damage = int(floor(calculated_damage))
final_damage = clamp(final_damage, explosion_min_damage, MAX_DAMAGE_PER_HIT)
```

**Variables:**
| Variable | Symbol | Type | Range | Description |
|----------|--------|------|-------|-------------|
| 基础伤害 | `base_damage` | float | 0–999 | 爆炸中心满额伤害，由爆炸源（桶）config 传入 |
| 距离 | `explosion_distance` | float | ≥0 | 目标到爆炸中心的像素距离，#5 传入的原始几何 |
| 爆炸半径 | `explosion_radius` | float | 16–512 px | 该桶爆炸总有效范围，#5 传入的原始几何 |
| 内圈比例 | `explosion_inner_ratio` | float | 0.5–0.95（默认0.8） | 内圈占总半径比例，内圈满伤，外环线性衰减 |
| 每击最大伤害 | `MAX_DAMAGE_PER_HIT` | int | 999 (Config可调) | 单次伤害上限，防止异常值 |

**Output Range:** `base_damage`（内圈满伤）线性降到 1（外环边缘保底1，再 floor），半径外 0。
**Example:** base_damage=50, radius=120px，inner_radius=96px：
- 距离 0/30/96px（内圈）→ factor=1.0 → 50 点满伤；
- 距离 108px（外环中点）→ factor=1−(108−96)/(120−96)=0.5 → 25 点；
- 距离 119.9px（外环边缘）→ factor≈0.004 → floor(0.2)=0 但保底 1；
- 距离 130px（半径外）→ factor=0 → 0 伤害，Tier B 擦边涟漪。

### 最终伤害计算公式
```
# 前置状态检查：死亡/濒死状态提前返回
if entity.is_dead():
    return  # 完全忽略伤害
if entity.is_dying():
    final_damage = 0
    feedback_tier = FeedbackTier.TIER_B
    # 跳过HP扣减，仅触发擦边反馈
    return

# 无敌/友军伤害系数：0=完全免伤，1=正常伤害
invulnerable_factor = 0.0 if (is_invulnerable or is_friendly or self_damage) else 1.0

# 最小伤害规则：Direct/Ram 保底1；EXPLOSION 在半径内（explosion_factor>0，含外环衰减带）保底1
if invulnerable_factor > 0:
    if damage_type == DIRECT or damage_type == RAM:
        min_damage = 1
    elif damage_type == EXPLOSION and explosion_factor > 0.0:
        min_damage = 1
    else:
        min_damage = 0
else:
    min_damage = 0  # 无敌/友军/自伤时最小伤害为0，正确扣减为0

calculated_damage = max(base_damage, 0.0) * (WEAKPOINT_MULTIPLIER if is_weakpoint else 1.0) * max(explosion_factor, 0.0) * invulnerable_factor
# Ram负输入为无效接触：不应用保底1，并记录结构化警告
if damage_type == RAM and base_damage < 0.0:
    min_damage = 0
    calculated_damage = 0.0
    logger.warn("DAMAGE_NEGATIVE_RAM_INPUT")
# Ram伤害上限：防止冲刺速度升级导致冲撞秒Boss
if damage_type == RAM and calculated_damage > MAX_RAM_DAMAGE:
    calculated_damage = MAX_RAM_DAMAGE
final_damage = int(floor(calculated_damage))
final_damage = clamp(final_damage, min_damage, MAX_DAMAGE_PER_HIT)  # 上下限clamp，MAX_DAMAGE_PER_HIT为Config参数

# 反馈分级基于最终伤害值（包含弱点/衰减后）
# 物理接触标记：任何take_damage()调用都代表有物理接触（子弹/爆炸/碰撞命中目标），只有完全未命中（take_damage未被调用）才是Tier D
has_physical_contact = true  # take_damage被调用即视为有物理接触，未命中不会调用该方法
if invulnerable_factor > 0 and final_damage > 0:
    feedback_tier = FeedbackTier.TIER_A
elif invulnerable_factor == 0:
    feedback_tier = FeedbackTier.TIER_C
elif has_physical_contact and final_damage == 0:
    feedback_tier = FeedbackTier.TIER_B  # 所有0伤害物理接触都触发擦边反馈：爆炸外圈、撞墙、0伤害冲撞、环境0伤害
else:
    feedback_tier = FeedbackTier.TIER_D
```

**Variables:**
| Variable | Symbol | Type | Range | Description |
|----------|--------|------|-------|-------------|
| 基础伤害 | `base_damage` | float | ≥0 | 武器/爆炸/冲撞提交的基础伤害，负数clamp到0 |
| 弱点倍率 | `WEAKPOINT_MULTIPLIER` | float | 2.0 | 命中弱点时伤害翻倍，可Config调整 |
| 爆炸距离系数 | `explosion_factor` | float | 0–1 | 非爆炸伤害=1；爆炸由 F-7 公式从 `explosion_distance`/`explosion_radius` 计算（内圈1，外环1→0，半径外0） |
| 无敌/友军判定 | bool | — | true/false | 无敌或友军时伤害=0 |
| 最小伤害 | `min_damage` | int | 0/1 | Direct/Ram 为1；EXPLOSION 半径内（factor>0）为1；其他为0 |
| 每击最大伤害 | `MAX_DAMAGE_PER_HIT` | int | 999 | Config参数，单次伤害上限，防止异常值 |

**Output Range:** 0（无敌/友军/半径外/未命中）到 `MAX_DAMAGE_PER_HIT`。非无敌非友军 Direct/Ram 以及爆炸半径内命中至少造成1点伤害。

### 击退力公式（与移动系统联动，Dying状态实体跳过击退）
```
if entity.is_dying():  # Dying状态实体无击退
    knockback_force = 0.0
    knockback_duration_ms = 0
    triggers_knockback = false
elif is_invulnerable:
    # 无敌推开力方向为远离伤害来源方向，叠加总力上限为2×基础力防止被推过墙
    knockback_force = min(INVULNERABLE_PUSH_FORCE, INVULNERABLE_PUSH_FORCE * 2)
    knockback_duration_ms = 100
    triggers_knockback = false
elif is_friendly or self_damage:
    # 友军/自伤固定推开力（FRIENDLY_PUSH_FORCE），不随爆炸距离缩放
    knockback_force = FRIENDLY_PUSH_FORCE
    knockback_duration_ms = 100
    triggers_knockback = false
else:
    if knockback_override >= 0.0:
        knockback_force = max(knockback_override, 0.0)
    else:
        # final_damage 已含 F-7 距离衰减，不再单独乘 explosion_factor
        knockback_force = max(final_damage, 0) * max(KNOCKBACK_PER_DAMAGE, 0.0)
    
    if entity.is_player:
        knockback_force *= PLAYER_KNOCKBACK_MULT  # 默认0.5
        knockback_force = min(knockback_force, PLAYER_MAX_KNOCKBACK_FORCE)  # 力上限，移动系统负责速度/位移限制（位移上限32px）
        knockback_duration_ms = 100
        triggers_knockback = false
    else:
        # 不在这里做mass检查，所有质量/不可推动逻辑唯一归属移动系统apply_external_force
        # 击退触发：所有敌人默认传triggers_knockback=true，阈值判断由移动系统统一处理
        triggers_knockback = true
        knockback_duration_ms = 200 if damage_type == EXPLOSION else 100
```
击退方向优先级：hit_normal反方向 → source位置指向目标位置的反方向 → Vector2.UP（零向量兜底）。
**Note:** 击退力单位为px/s²（acceleration），移动系统`apply_external_force(direction, force, duration_ms, source, triggers_knockback)`统一负责除以mass得到冲量、应用速度变化、并强制执行32px位移上限。所有config值加载时校验为有限正数，避免负力异常。

**Variables:**
| Variable | Default | Description |
|----------|---------|-------------|
| KNOCKBACK_PER_DAMAGE | 20 px/s² per damage point | 每点伤害对应的基础击退力 |
| INVULNERABLE_PUSH_FORCE | 100 px/s² | 无敌状态下被命中的固定推开力 |
| FRIENDLY_PUSH_FORCE | 80 px/s² | 友军碰撞基础推开力（低于无敌推开力，避免双人模式过度位移） |
| PLAYER_KNOCKBACK_MULT | 0.5 | 玩家受击击退力乘数 |
| PLAYER_MAX_KNOCKBACK_FORCE | 800 px/s² | 玩家受击击退力上限 |
| MAX_DAMAGE_PER_HIT | 999 | 单次伤害上限，防止异常值 |

**Output Range:** 80–~5000 px/s²（pre-mass值，实际加速度受mass影响）。提交给移动系统`apply_external_force()`。

## Edge Cases

- **如果无敌状态下被击中**：伤害=0，不触发Tier A受击硬直/闪白/伤害数字；施加固定`INVULNERABLE_PUSH_FORCE`推开并触发对应Tier C偏转反馈。
- **如果两个爆炸同时命中同一目标**：伤害全额叠加，不做上限，连锁爆炸可以秒人（鼓励聚怪炸群）。
- **如果玩家误伤队友**：所有伤害类型（子弹/爆炸/冲撞/反弹弹/连锁爆炸）均0伤害，仅正常计算友军推开，无硬直；不触发Tier A受击反馈，但触发Tier C友军反馈。
- **如果0伤害提交（外圈爆炸/远距离擦弹）**：触发Tier B擦边反馈（小火花+tink声），无闪白无数字无硬直。
- **如果提交负base_damage**：clamp到0计算，无治疗效果，最终伤害≥0。
- **instigator=null时**：默认判定为非友军，正常造成伤害，不触发友军免伤。
- **同一次dash_id冲撞不同敌人**：每个敌人独立判定一次伤害，去重仅针对同dash+同目标。
- **50ms内多次命中同一实体**：hit-stop取最大值不叠加，避免连续卡顿。
- **如果弱点+爆炸同时命中**：弱点倍率和 F-7 距离系数叠乘，最终伤害 = base × WEAKPOINT_MULTIPLIER × explosion_factor；半径外（factor=0）即使命中弱点也0伤害。
- **如果实体HP=0（Dying/Dead状态）时再次受到伤害**：忽略伤害，不重复触发死亡流程。
- **如果伤害来源在伤害结算前被销毁**：先验证`is_instance_valid(source)`，无效source视为null，正常结算伤害不崩溃。
- **如果玩家在受击i-frames冷却期内被击中**：正常扣血计算伤害和击退，但不触发新的受击无敌帧。
- **如果玩家在受击i-frames激活期内被击中**：伤害=0，施加固定推开力，不延长现有无敌窗口。
- **如果爆炸中心点在墙后（隔墙爆炸）**：爆炸伤害被墙体遮挡（由碰撞检测处理，伤害系统只结算穿透后的伤害）。
- **如果玩家在Duang反冲无敌窗口被击中**：伤害=0，触发弹反反馈，不延长Duang无敌窗口。
- **如果冲撞伤害在冲刺中多次接触同一敌人**：`(dash_id, target_id)`在Damage的`recent_ram_sources`字典中（500ms TTL），同一键仅首次有效接触造成伤害；后续接触进入Damage即返回Tier B/0伤害。Movement仍调用`take_damage()`并传递`dash_id`，但不得跳过调用或维护自己的去重集合。
- **如果base_damage=0**：Direct、Ram首次有效接触和爆炸内圈按各自最小伤害规则保底1；Environment与爆炸外圈可为0。撞墙默认不调用`take_damage(RAM)`，仅由Movement触发硬直/反馈。
- **如果Dash无敌期间受击后i-frame结束又被击中**：若在0.5s受击无敌冷却期内，正常扣血但不触发新的受击无敌。

## Dependencies

### 硬依赖（系统无法工作）
| 依赖 | 性质 | 接口 |
|------|------|------|
| **Config (#26)** | 硬 | 所有伤害值、HP值、i-frame时长、倍率参数通过Config外部化读取，支持依赖注入测试 |
| **Tank Movement (#1)** | 硬 | 移动系统提供`is_dash_invulnerable()`接口判断冲刺无敌；伤害系统通过`apply_external_force(force, direction, triggers_knockback)`施加击退；移动系统Dash撞敌调用`take_damage()` |

### 软依赖（增强功能，缺失则功能降级）
| 依赖 | 性质 | 接口 |
|------|------|------|
| **Primary Weapon (#2) / Charged Weapon (#3)** | 软 | 子弹/充能命中调用`take_damage()`提交伤害 |
| **Explosions (#5)** | 软 | 爆炸AOE查询`"damageable"`组，调用`take_damage()`提交距离衰减后伤害，负责外圈涟漪特效 |
| **Armor Counter (#4)** | 软 | 弹反成功后调用`add_invulnerability(300, "duang")`给玩家无敌，提交弹反伤害给攻击者 |
| **VFX (#24) / Audio (#23)** | 软 | 订阅伤害事件播放对应特效/音效，反馈强度随伤害缩放 |
| **HUD (#18)** | 软 | 订阅HP变化事件更新血条/伤害数字 |
| **Resources (#13)** | 软 | 通过CombatEventBus订阅聚合事件；本系统仅提供事件载荷 |
| **Enemy AI (#11)** | 软 | 敌人攻击调用`take_damage()`；订阅敌人死亡事件处理AI状态 |
| **Local Co-op (#7)** | 软 | 提供友军判定，双人互相免伤 |
| **Test Infrastructure (#27)** | 软 | 提供单元测试框架验证伤害公式/无敌帧/友伤逻辑 |
### 被依赖
所有战斗系统（武器、爆炸、冲撞、AI、Boss）都依赖伤害系统提供的`take_damage()`接口和事件枢纽。
**预留扩展点**：接口和公式预留`damage_modifier`插槽，未来可添加护甲/抗性系统无需重构核心逻辑。

## Tuning Knobs

所有参数通过Config外部化，位于`config/damage.tres`（自定义`DamageConfig` Resource类型，支持编辑器配置和热重载）。

| 参数名 | 类型 | 默认值 | 安全范围 | 影响 | 过高风险 | 过低风险 |
|--------|------|--------|----------|------|----------|----------|
| `player_max_health` | int | 100 | 50–300 | 玩家最大生命值 | 玩家太耐打，战斗拖沓 | 玩家太脆，一碰就死 |
| `weakpoint_multiplier` | float | 2.0 | 1.5–3.0 | 弱点命中伤害倍率 | 弱点伤害过高，秒人失衡 | 弱点奖励不足，玩家不打弱点 |
| `hit_invincibility_frames_ms` | int | 300 (18帧) | 100–500 | 玩家受击后无敌帧时长 | i-frames太长，玩家站桩无敌 | i-frames太短，被连续命中瞬秒 |
| `hit_invincibility_cooldown_ms` | int | 500 (30帧) | 300–1000 | 受击无敌帧触发冷却 | 冷却太长，连续受伤无保护 | 冷却太短，可堆叠接近无敌 |
| `duang_invincibility_ms` | int | 300 (18帧) | 100–500 | Duang成功后无敌时长 | 反冲无敌太长，无脑冲阵 | 无敌太短反冲后还是被打 |
| `dash_invincibility` | bool | true | bool | 冲刺全程无敌开关 | 冲刺太强势，无法反制 | 冲刺风险太高没人用 |
| `knockback_per_damage` | float | 20 px/s² | 5–50 | 每点伤害对应的基础击退力 | 击退太强，被打中动不了 | 击退太弱，命中没反馈 |
| `invulnerable_push_force` | float | 100 px/s² | 50–200 | 无敌状态被命中的推开力 | 推开太强影响走位 | 推开太弱冲刺撞人没反馈 |
| `player_knockback_mult` | float | 0.5 | 0.3–0.8 | 玩家受击击退力乘数 | 乘数太高玩家被打飞 | 乘数太低命中没反馈 |
| `player_hitstop_ms` | int | 50 | 0–100 | 玩家受击基础hit-stop时长（随伤害缩放） | 卡顿感太强不流畅 | 命中没重量感 |
| `enemy_hitstop_ms` | int | 40 | 0–80 | 敌人受击基础hit-stop时长 | 卡顿感太强 | 命中反馈不足 |
| `weakpoint_hitstop_ms` | int | 70 | 0–150 | 弱点命中额外hit-stop时长 | 卡顿破坏节奏 | 弱点命中反馈不足 |
| `friendly_fire` | bool | false | bool | 友军伤害开关（默认关闭） | 双人模式互相坑 | 无 |
| `friendly_push_force` | float | 80 px/s² | 50–200 | 友军碰撞基础推开力 | 推开太强影响走位 | 碰撞无反馈穿模 |
| `min_damage_per_hit` | int | 1 | 0–5 | Direct/Ram/爆炸内圈伤害最小伤害 | 多段小伤害累计过强 | 擦边完全无伤害反馈 |
| `explosion_inner_ratio` | float | 0.8 | 0.5–0.95 | F-7 满伤核心占爆炸半径比例：`d ≤ radius*ratio` 满伤，外环 `ratio→1.0` 线性衰减到0 | 满伤区太大爆炸过强 | 满伤区太小反馈不足 |
| `enemy_stagger_duration_ms` | int | 60 | 0–120 | 普通敌人受击硬直时长 | 硬直太长敌人无还手之力 | 硬直太短命中无重量感 |
| `player_max_hitstop_ms` | int | 50 | 20–80 | 玩家受击最大hit-stop时长（绝对伤害缩放） | 卡顿感太强输入延迟 | 命中重量感不足 |
| `enemy_max_hitstop_ms` | int | 80 | 40–120 | 敌人受击最大hit-stop时长（高于玩家，服务Pillar3） | 卡顿破坏节奏 | 命中反馈不足 |
| `enemy_death_hitstop_ms` | int | 80 | 40–120 | 敌人死亡hit-stop时长 | 卡顿破坏节奏 | 死亡反馈不足 |
| `player_max_knockback_displacement_px` | int | 32 | 16–64 | 玩家单次受击最大击退位移（半车身位） | 击退太远失去位置 | 击退太弱无反馈 |
| `offense_feedback_mult` | float | 1.3 | 1.0–2.0 | 玩家造成伤害的反馈强度乘数 | 反馈过强杂乱 | 进攻反馈弱于挨打，不符合Pillar3 |
| `player_max_knockback_force` | float | 800 px/s² | 400–1600 | 玩家受击击退力上限 | 击退太强 | 击退太弱 |
| `max_damage_per_hit` | int | 999 | 100–9999 | 单次伤害上限 | 伤害溢出异常 | — |
| `max_ram_damage` | int | 50 | 10–200 | Ram冲撞伤害上限 | 冲刺升级后冲撞秒Boss | 冲撞伤害过低无反馈 |
| `hitstop_merge_window_ms` | int | 50 | 20–100 | hit-stop合并窗口，窗口内多次命中取最大值不叠加，不延长窗口时长 | 卡顿感太强 | 连续命中反馈不足 |
| `feedback_max_damage_threshold_flash` | int | 30 | 10–100 | 闪白时长达到最大值的伤害阈值 | — | — |
| `feedback_max_damage_threshold_shake` | int | 50 | 20–200 | 震屏幅度达到最大值的伤害阈值 | — | — |
| `explosion_boundary_epsilon_px` | float | 1.0 | 0.5–3.0 | 爆炸内外圈边界浮点误差容忍像素数 | 边界点错误判定为外圈 | 判定过宽导致外圈范围过小 |
| `max_concurrent_hit_sounds` | int | 6 | 3–12 | 同时播放的命中音效上限（优先级：弱点>击杀>玩家伤害>擦边） | 声音混乱削波 | 反馈缺失 |

## Acceptance Criteria

### 自动化GUT测试（Logic/Integration，BLOCKING）
组件支持Config依赖注入和手动时间推进，所有测试可独立运行无需依赖其他系统。`damage_taken`信号对所有命中事件触发，通过`event.feedback_tier`区分级别：
- **AC-Dam-01**：GIVEN 实体`max_health=100`且`current_health=100`，WHEN 提交`amount=10`、`damage_type=DIRECT`的非弱点非友军非无敌伤害，THEN `current_health=90`且`damage_taken`信号触发一次，参数`event.final_damage=10`、`event.feedback_tier=FeedbackTier.TIER_A`。
- **AC-Dam-02**：GIVEN 实体`is_invulnerable()=true`且`current_health=100`，WHEN 提交`amount=50`的任意类型伤害，THEN `current_health`仍为100，`damage_taken`信号触发且参数`event.final_damage=0`、`event.feedback_tier=FeedbackTier.TIER_C`、`event.block_type`对应无敌类型，`knockback_applied`信号触发且参数`force=INVULNERABLE_PUSH_FORCE`、`triggers_knockback=false`。
- **AC-Dam-03**：GIVEN P1和P2均为玩家实体，`is_friendly_to(P2)=true`，WHEN P1调用`take_damage(amount=50, instigator=P1, source=P1, damage_type=DIRECT, hit_position=P2.position)`攻击P2，THEN P2`event.final_damage=0`，`current_health`不变，`knockback_applied`信号触发且参数`force=FRIENDLY_PUSH_FORCE`、`triggers_knockback=false`，`event.feedback_tier=FeedbackTier.TIER_C`、`event.block_type=3（友军免伤）`。
- **AC-Dam-04**：GIVEN 敌人弱点被命中，WHEN 提交`amount=10`的DIRECT伤害，`is_weakpoint=true`，THEN `event.final_damage=20`，`event.is_weakpoint=true`。
- **AC-Dam-05**：GIVEN 爆炸总半径160px（内圈128px），满伤50，WHEN 目标距离中心64px，THEN 受到25点伤害，`event.feedback_tier=TIER_A`；距离127px（内圈边缘）受到1点伤害，`event.feedback_tier=TIER_A`；距离140px（外圈）受到0点伤害，`event.feedback_tier=TIER_B`。
- **AC-Dam-06**：GIVEN 玩家刚受击且`is_invulnerable()=true`（受击i-frames窗口内），WHEN 再次提交伤害，THEN 第二次伤害`event.final_damage=0`，`knockback_applied`信号触发固定推开力；同源i-frame重复调用`add_invulnerability`不延长现有窗口时长，定时器在`_exit_tree`时正确取消无崩溃。
- **AC-Dam-07**：GIVEN 实体current_health=5，WHEN 提交10点DIRECT伤害，THEN current_health=0，`entity_died`信号触发一次（传递killer实例ID）；后续伤害调用`event.feedback_tier=TIER_B`但不扣血，`entity_died`仅触发一次，Dying状态实体无击退。
- **AC-Dam-08**：GIVEN 实体被爆炸半径外（factor=0）或 ENVIRONMENT 伤害命中，经计算为0但有接触，THEN event.final_damage=0，`event.feedback_tier=TIER_B`；DIRECT/RAM 以及**爆炸半径内**（factor>0，含外环衰减带）伤害保底 `event.final_damage≥1`（非无敌非友军）。
- **AC-Dam-09**：GIVEN 玩家受击，WHEN 伤害结算，THEN `hitstop_started`信号触发且参数`duration_ms=clamp(lerp(20, 50, final_damage / 30), 20, 50)`（玩家受击hitstop按绝对伤害缩放，上限50ms），`knockback_applied`信号参数`triggers_knockback=false`；50ms窗口内多次命中hit-stop取最大值不叠加。
- **AC-Dam-10**：GIVEN 实体HP=0进入Dying状态，碰撞层降级为仅hitbox检测，WHEN 再次提交任意伤害，THEN `event.feedback_tier=TIER_B`但不扣血，无击退，`entity_died`信号仅触发一次。
- **AC-Dam-11**：GIVEN 爆炸命中弱点，目标在外环 108px 处（radius=120，inner=96，外环中点 factor=0.5），基础伤害=40，THEN final_damage = int(floor(40 × 0.5 × 2.0)) = 40，F-7 衰减与弱点倍率叠乘正确，`event.feedback_tier=TIER_A`。
- **AC-Dam-12**：GIVEN 实体current_health=100，WHEN 连续两次提交30点DIRECT伤害（无无敌非友军），THEN current_health=40，两次伤害全额叠加无衰减。
- **AC-Dam-13**：GIVEN instigator和source Node在`take_damage()`调用后立即`queue_free()`，WHEN 结算伤害，THEN 不抛出异常，伤害正常扣减，信号正常发射（event.instigator_id/event.source_id为-1）。
- **AC-Dam-14**：GIVEN 玩家被50点伤害命中，WHEN 计算击退原始力，THEN knockback_force = 50×20×0.5 = 500 px/s²，`knockback_applied`信号参数`triggers_knockback=false`，力值不超过`PLAYER_MAX_KNOCKBACK_FORCE=800`，位移上限32px。
- **AC-Dam-15**：GIVEN 玩家处于受击i-frame冷却期（手动推进时间500ms内），WHEN 再次被命中，THEN 正常扣血和击退，但不触发新的受击无敌帧。
- **AC-Dam-16**：GIVEN 爆炸半径120px、目标距离121px（略超出爆炸半径），WHEN 计算 F-7，THEN explosion_factor=0，event.final_damage=0（半径外无伤害，不会出现负值治疗目标）。注意：略超出 inner_radius（96px）但仍在爆炸半径内属于外环衰减带，仍造成衰减伤害而非0——这是与旧"内圈外即0"草案的区别。
- **AC-Dam-17**：GIVEN Ram伤害提交base_damage=0.5，非无敌非友军，WHEN 结算，THEN final_damage=1（Ram保底1点伤害）；提交base_damage=0时final_damage=1（首次有效接触保底1）；提交base_damage=-10时clamp到0，final_damage=0且记录结构化警告。
- **AC-Dam-18**：GIVEN 实体mass=0（不可推动，如箱子/墙），WHEN 受击，THEN knockback_force=0，不施加击退，不崩溃。
- **AC-Dam-19**：GIVEN hit_normal=Vector2.ZERO且source有效，WHEN 计算击退方向，THEN fallback到source指向目标的反方向；source无效时fallback到Vector2.UP，不出现零向量无击退。
- **AC-Dam-20**：GIVEN 同一次dash_id多次冲撞同一敌人，WHEN 提交Ram伤害，THEN 仅第一次造成伤害，后续触发TierB擦边反馈无伤害；同一次dash_id冲撞不同敌人每个敌人独立判定一次伤害。GIVEN 500ms TTL内同dash_id+同target_id，THEN 去重生效；TTL过期后同键可重新造成伤害。
- **AC-Dam-21**：GIVEN 实体挂载组件，WHEN 加入场景树，THEN 在`_enter_tree()`加入"damageable"组，不在`_ready()`加入；同节点多个组件时自动销毁重复实例。
- **AC-Dam-22**：GIVEN 友军被爆炸命中在距离0点（中心），WHEN 计算击退，THEN knockback_force=FRIENDLY_PUSH_FORCE（距离越近推开力越强，最小0.3倍），不造成伤害。
- **AC-Dam-23**：GIVEN instigator=null，WHEN 提交伤害，THEN 默认判定为非友军，正常造成伤害，不崩溃。
- **AC-Dam-24**：GIVEN MAX_DAMAGE_PER_HIT = 999，WHEN 提交base_damage=2000且is_weakpoint=true（未clamp前伤害=4000）的DIRECT伤害，THEN final_damage = 999（正确触发上限clamp）。
- **AC-Dam-25**：GIVEN 玩家处于Dash无敌状态，WHEN 被命中，THEN event.block_type=0；玩家处于受击i-frames激活期被命中，event.block_type=1；玩家处于Duang反冲无敌窗口被命中，event.block_type=2；P1攻击P2时P2的event.block_type=3。
- **AC-Dam-26**：GIVEN recent_ram_sources字典中已有64条有效条目，WHEN 添加第65条新的冲撞记录，THEN 最早过期的1条条目被自动清理，字典大小保持≤64。
- **AC-Dam-27**：GIVEN 实体进入Dying状态且死亡动画未正常完成，WHEN 手动推进时间超过2秒，THEN 实体自动转换为Dead状态，碰撞被禁用，触发清理逻辑。
- **AC-Dam-28**：GIVEN 提交base_damage=0.3、damage_type=ENVIRONMENT的非无敌非友军伤害，THEN final_damage=0（环境伤害无最小1点伤害保底），触发Tier B反馈。
- **AC-Dam-29**：GIVEN 实体提交base_damage=0、damage_type=RAM的冲撞伤害（同dash未命中过该目标），非无敌非友军，THEN final_damage=1（Ram首次有效接触保底1点）。
- **AC-Dam-30**：GIVEN 3个爆炸同时命中同一实体在同一帧，每个爆炸基础伤害20，THEN 伤害全额叠加（共60点，无衰减），hit-stop取最大值不叠加，击退力合并计算。
- **AC-Dam-31**：GIVEN source节点在take_damage()调用后、信号发射前被queue_free()，WHEN 信号发射，THEN event.source_id=-1，不抛出异常，伤害正常结算。
- **AC-Dam-32**：GIVEN explosion_distance=-2px（浮点误差导致负距离），WHEN 计算 F-7，THEN 该距离落在满伤核心内 → explosion_factor=1.0（满伤），不出现负系数治疗。
- **AC-Dam-33**：GIVEN 玩家发射的炮弹命中爆炸桶，爆炸波及友军玩家，THEN 友军受到0伤害，仅触发Tier C友军反馈（连锁爆炸正确继承instigator）。
- **AC-Dam-34**：GIVEN 玩家在自己触发的爆炸中心点（距离0），THEN final_damage=0（自伤免疫），触发推开力无伤害。
- **AC-Dam-35**：GIVEN 实体处于Dying状态，WHEN 受到伤害，THEN 碰撞层仅响应子弹/爆炸查询，不阻挡玩家移动，伤害=0，触发Tier B反馈。
- **AC-Dam-36**：GIVEN add_invulnerability(200, "hit")被调用后100ms再次调用add_invulnerability(300, "hit")，THEN 无敌时长不刷新/延长，总无敌时长仍为200ms。

### 手动手感验证（Visual/Feel，ADVISORY）
- **AC-Feel-01**：普通命中有明确闪白、金属音效、轻微震屏，大伤害反馈明显强于小伤害，同发炮弹打小兵和Boss反馈强度一致，玩家能清晰感知命中强度。
- **AC-Feel-02**：弱点命中有明显橙光、"叮"的脆响、更大震屏，反馈比普通命中强烈；Boss非弱点命中仍有局部闪白+伤害数字，无"打墙感"。
- **AC-Feel-03**：玩家死亡有明确殉爆动画，快速进入重试，无长时间等待。
- **AC-Feel-04**：受击不会完全锁死控制，玩家受击后仍能转向/开火/漂移，击退位移不超过半车身（32px），保留主动权，无"滑冰感"。
- **AC-Feel-05**：双人模式下友军火力完全无伤害，不会误杀队友，推开感自然（轻碰轻推），连锁爆炸也不会伤到队友；玩家能清晰区分四种Tier C反馈（dash/受击/Duang/友军）。
- **AC-Feel-06**：普通敌人受击有轻微硬直，无法在被命中时同时攻击玩家，命中有重量感；爆炸内圈任何命中都有完整Tier A反馈，无"炸到了却没伤害"的困惑。
- **AC-Feel-07**：玩家主动连续命中、弹反、击杀的反馈强度高于被动挨打（敌人hitstop上限80ms > 玩家hitstop上限50ms，玩家造成伤害反馈×1.3），鼓励主动进攻。
- **AC-Feel-08**：爆炸外圈涟漪特效播放正常，视觉上明确区分伤害区和特效区。
- **AC-Feel-09**：大伤害30%阈值慢镜头仅作用于敌人，玩家输入不受影响，无输入延迟感。

### 实现完成条件
- [ ] `DamageableComponent2D`节点实现完整，所有可伤害实体挂载该组件，`_enter_tree()`时加入`"damageable"`组
- [ ] `DamageEvent` RefCounted类实现完整（含`action_id`、`batch_id`、`instigator_player_id`、`instigator_position`、`target_id`等新增字段）
- [ ] 所有伤害类型（Direct/Explosion/Ram/Environment）正确路由到结算逻辑；Explosion 传入原始几何 `explosion_distance`/`explosion_radius`，F-7 系数只在 #12 内计算，Damage 不重复物理查询（已由 `tests/unit/explosions/explosion_system_test.gd::test_raw_geometry_passed_unchanged_to_take_damage` 锁定）
- [ ] 所有本地信号正确发射，携带DamageEvent完整数据；`combat_damage_resolved`和`combat_entity_died`按固定顺序发布到CombatEventBus
- [ ] I-frame引用计数、定时器生命周期管理、冷却逻辑正确实现，_exit_tree时正确清理所有定时器
- [ ] 击退参数正确传递给移动系统，玩家无硬直、敌人硬直规则生效，击退方向计算正确
- [ ] Hit-stop合并规则实现，50ms窗口内多次命中取最大值不叠加
- [ ] 所有36个阻塞自动化测试稳定通过（含CombatEventBus载荷/顺序/去重测试）
- [ ] AC-Feel-01~09设计师签核通过

## Architecture Decisions Locked
- [x] ADR-0008：伤害系统实现为挂载式`DamageableComponent2D`节点，而非全局Autoload，组件在`_enter_tree()`自管理组成员资格，`_exit_tree()`清理子Timer节点和组关系
- [x] ADR-0008：反馈分级体系（Feedback Tier System）作为所有战斗反馈的统一规则源，四级反馈通过DamageEvent传递给下游系统
- [x] ADR-0008：Instigator追踪机制规范，所有投射物/伤害源必须携带发起者引用（实例ID）用于友军判定、自伤免疫和击杀计数，连锁爆炸继承原始instigator
- [x] ADR-0008：击退力/冲量契约，伤害系统输出原始加速度和持续时间，移动系统统一处理mass除法、冲量应用和位移/速度限制（玩家位移上限32px）
- [x] ADR-0004：伤害事件使用`DamageEvent` RefCounted对象传递（不可变，禁止订阅方修改），而非多参数信号或Resource，提升性能和避免并发修改问题
- [x] ADR-0008：玩家自伤完全禁用，鼓励近距离激进打法；友军伤害完全禁用，保障双人合作体验
- [x] ADR-0008：Hit-stop合并规则：50ms窗口内取最大值不叠加不延长窗口。**实现已验证手感偏离（待 ADR-0008 修订）**：`hitstop_started` 始终按本地时长发射，但仅**弱点命中/爆炸**通过 HitStopManager 请求全局 0.8x 慢镜，常规击杀只发本地信号不全局顿帧（见 CR-3 step 9）

## Open Questions

- **精英/Boss无敌帧配置**：MVP普通敌人无i-frames，精英/Boss是否需要受击i-frames和硬直抗性留待实现时调优。
- **伤害数字显示规则**：哪些伤害显示数字、哪些不显示、暴击数字样式由UI系统基于`damage_taken`信号数据定义。
- **环境伤害（陷阱/岩浆等）**：MVP关卡无环境伤害，后续关卡扩展时再定义具体数值。
- **难度伤害缩放**：高难度是否提升敌人伤害/降低玩家伤害为后续难度系统设计。
- **进攻激励实现**：连击奖励、吸血、增伤等进攻鼓励机制由Resources (#13)和Upgrades (#6)系统基于本系统的事件数据实现，若这些系统完成后仍无足够进攻激励，再回溯在本系统添加最小机制。
