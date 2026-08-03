# Tank Movement (坦克移动) — System #1

> **Status**: Approved (2026-07-14 second re-review complete, all blocking fixes applied)
> **Priority**: MVP (Core Layer)
> **Depends On**: Input (#25), Config (#26), Test Infrastructure (#27), Damage Resolution (#12 — ram_damage 标度)
> **Depended By**: Primary Weapon (#2), Charged Weapon (#3), Armor Counter (#4), Explosions (#5), Camera (#15), VFX (#24), Audio (#23), Local Co-op (#7), Enemy AI (#11), Upgrades (#6), HUD (#18)
> **Agent(s)**: game-designer + godot-specialist
> **Estimated Effort**: L (4+ sessions)
> **Created**: 2026-07-10
> **Last Updated**: 2026-07-14 (post second /design-review, APPROVED)
> **Design Decisions Locked**:
> - 双摇杆独立操控（左移底盘、右瞄炮塔，瞬时瞄准）
> - 加速度驱动运动模型（CharacterBody2D，self.velocity，非 RigidBody）
> - **facing 由 move 输入驱动**（不是速度方向），漂移时 facing≠速度方向是正常状态
> - 自动漂移（高速转向即漂）+ 漂移键（dash_ram 按住）加剧手刹漂移
> - **复合按钮：按下 dash_ram 立即触发冲刺；按住 >180ms 且有转向则 hold-cancel 转入手刹漂移**（消除 11 帧延迟）
> - 冲刺全程无敌（用户决策）+ 可微转向（0.3x）；外力减半但不打断冲刺
> - 炮塔瞬时指向无转速（重量感全部来自底盘物理），turret_pivot 独立节点不继承底盘旋转
> - 全模拟输入（轻推慢走，推到底全速）
> - 非冲刺不造成伤害（冲撞伤害只在 DashRam 中）
> - 双人碰撞推开（第二 pass 双向结算，下帧生效）但不阻挡、不卡冲刺、友军免伤
> - Wall Stun 0.08s（5帧），Stun 期间 50% 控制保留（不清零动量）
> - Dash 撞墙 0.4x 弹开；撞敌 0.04s hit-stop；撞墙 0.07s hit-stop
> - 漂移角最大 75°（防 360° 甩尾）
> - 静止可冲刺（先加速到 min_dash_speed 再 ease-in）
> - 冷却从冲刺**开始**计时（非结束），节奏可预测
> - IDLE_FRICTION=4（允许滑行重量感），反向输入使用 BRAKE_FRICTION=8（主动急停）
> - 外力造成超速不硬 clamp（自然衰减），但有 MAX_EXTERNAL_SPEED_MULT=3 硬上限
>
> **Review Log**: `design/gdd/reviews/tank-movement-review-log.md` (2026-07-13 first review: 15 blocking → addressed; 2026-07-14 second re-review: 15 additional precision fixes applied: drift cap formula inversion corrected, dash force multiplier applied once not per-frame, stun control 33%→50% math fixed, zero-vector force guard added, velocity re-decomposition post-collision fixed, dash collision API corrected, second-pass push uses physics_frame to avoid order dependency, stop_on_slope=false required, stun→knockback transition removed to preserve control, micro-steering doesn't cancel dash, dash ease-in added to formula, multi-hit hitstop capped at 0.08s, wall hitstop+stun overlapped to reduce freeze, AC-Dash-02 decoupled from Damage system, ACs given explicit tolerance ranges)

---

## 1. Overview

坦克移动系统实现《钢铁怒火：突击核心》的"高速重装"支柱：一辆重量感十足但响应迅速的装甲战斗载具，采用**双摇杆独立操控**——左摇杆控制底盘移动与惯性漂移，右摇杆控制炮塔独立瞄准，使玩家可以在高速侧滑、漂移过弯或冲撞破阵的同时向任意方向开火。系统使用**加速度驱动的刚体物理模型**模拟重量感（加速、摩擦、转向速率均随速度变化而非瞬间响应），但所有参数以"爽快灵活"为优先调校；高速状态下转向会引发惯性漂移（可通过漂移键主动维持/加剧），在可控的甩尾中保留坦克的金属重量感。一个独立的**冲刺/冲撞动作**（带冷却）提供短暂速度爆发和装甲强化，用于撞飞敌人、撞碎可破坏物和主动切入危险区域触发装甲反冲。系统不模拟真实坦克的履带差速、炮塔转速限制或引擎档位，反拟真——所有物理参数服务于"冲进敌阵、碾压一切"的爽感，重量感通过加速曲线、漂移甩尾、碰撞冲击、震屏和音效反馈来呈现，而非通过迟缓的转向来模拟。双人模式下两辆坦克独立控制，支持碰撞推动但不互相阻挡（避免双人友军摩擦）。所有数值通过 Config 外部化，手感参数（加速度、最大速度、摩擦、漂移角、冲撞持续/冷却等）均可实时调参。

---

## 2. Player Fantasy

你驾驶的不是慢吞吞的铁皮盒子，而是一台**几吨重的战斗机器被开到极限**的感觉：油门踩到底时引擎低吼、履带碾过地面扬起烟尘，金属车体在高速过弯时惯性甩尾，你一边侧滑穿过敌阵一边把炮口转过来对准身后——炮声和冲击波和撞碎的敌人一起炸开，你继续向前。

**核心手感是"可控的暴力"**：坦克很重，但它听你的话。加速时你能感觉到推力把你往前顶，漂移时车尾会甩出去但绝不会失控到让你救不回来，冲撞撞上去那一下有结结实实的闷响和敌人被撞飞的视觉反馈——不是轻飘飘的推动，是**几吨钢铁撞上去**的重量感。你不是在"操纵一个载具"，你是在**驾驭一个正在进攻的攻城槌**。

高级玩家的幻想是"漂移炮神"：高速冲入敌群，手刹漂移侧身滑过弹幕，同时炮塔锁定背后的目标开炮，用冲刺撞飞正面敌人，在爆炸火光中冲出去不减速——整个过程流畅得像动作游戏的连段，但载体是一辆重型坦克。新玩家的幻想是简单直接的爽：按住前进就能冲过去，撞东西会碎，开炮会炸，很容易打出好看的操作。

**情感承诺**：
- **力量感**：撞碎东西、撞飞敌人、碾过障碍——你是重型机器，没有什么能挡住你
- **速度感**：不是轻飘飘的快，是大质量高速移动的压迫感；高速时转向的甩尾和烟尘强化速度感
- **掌控感**：即使高速漂移也不会失控翻车；操作输入有即时响应；重量感通过反馈传递而非通过迟钝操作
- **进攻性**：冲刺冲撞是往危险里冲，不是逃跑技能；它鼓励你主动撞上去开炮/反冲

**绝对不让玩家感受到**：
- ❌ 笨重迟缓（"我按住前进半天才动起来"）
- ❌ 打滑失控（"我转个弯结果飘到墙角卡着了"）
- ❌ 精确瞄准惩罚（"我必须停下来才能瞄准，移动中打不中"——双摇杆就是要解决这个）
- ❌ 友军阻挡（双人模式队友卡你位）

---

## 3. Detailed Rules

### 3.1 Controls（输入映射）

坦克移动系统消费 Input 系统产出的 `PlayerInputFrame`，读取以下动作：

| 逻辑动作 | 类型 | 用途 |
|---|---|---|
| `move` | Vector2 (0~1) | 左摇杆/WASD — 底盘移动方向和速度（模拟量） |
| `aim` | Vector2 + has_aim | 右摇杆/鼠标 — 炮塔瞄准方向（瞬时指向） |
| `fire_primary` | ButtonState | 主炮开火（由 #2 主武器系统消费） |
| `charge_weapon` | ButtonState | 充能武器（由 #3 消费） |
| `armor_counter` | ButtonState + timestamp | Duang 防反（由 #4 消费） |
| `dash_ram` | ButtonState | **冲刺/漂移复合按钮**：点按=冲刺冲撞，按住+转向=手刹漂移 |
| `pause` | ButtonState | 暂停（由 UI 消费） |

> 默认按键绑定不在本 GDD 硬编码（由 Config `controls` 默认值提供），设计意图为：手柄 RT=主炮，LT=充能，LB=Duang，RB/◯=dash_ram；键盘 LMB=主炮，Shift/空格=dash_ram，Q=Duang，RMB=充能——最终由 Input GDD 和 Config 默认值确认。

**dash_ram 复合按钮判定（press-trigger，hold-cancels-to-drift）**：
- 按下瞬间（`just_pressed`）**且**冷却完成**且**前向速度分量 > 0**且**当前速度 ≥ `min_dash_speed`（或静止时直接冲到 min_dash_speed）**且**非 Stun：**立即触发冲刺冲撞**（冲刺从按下帧开始，消除输入延迟）。方向 = 按下瞬间的 `facing`（即当前驾驶员面朝方向，玩家已经在左摇杆按住方向）
- 按下后持续按住 ≤ `dash_hold_threshold_ms`（默认 180ms）：冲刺正在进行中，按钮被吞噬
- 按住超过 `dash_hold_threshold_ms` **且**转向角 ≥ `drift_turn_threshold_deg` **且**转向输入 magnitude ≥ 0.7（满杆打方向）：**取消冲刺，转入手刹漂移**（如果冲刺已在进行则保留速度平滑过渡；如果冲刺未触发则直接进入手刹漂移）。要求满杆转向防止玩家微修正方向时意外取消冲刺
- 按住超过阈值但转向不足（小角度修正或轻推摇杆）：保持冲刺状态，不取消
- 释放时若处于冲刺中：不影响（冲刺按其自身时序结束）
- 冲刺中再次按下 dash_ram：无效（吞噬，不打断冲刺）
- 阈值跨越时（刚过 180ms）有明确视觉/音效提示（轻微刹车声+车体下沉），让玩家知道"继续按住是漂移模式"
- 输入缓冲：stun/knockback 恢复前 100ms 内按下 dash_ram，恢复瞬间自动触发（buffered input，防抢帧）
- `dash_hold_threshold_ms` 是 accessibility Config 参数，默认 180ms，可调范围 100~300ms

### 3.2 Physics Model（物理模型）

坦克使用 `CharacterBody2D`（Kinematic 模式），采用加速度驱动模型，不依赖 RigidBody 物理模拟以获得确定性手感。每帧固定时间步长（与 `_physics_process` 同步，60 FPS）。

**Godot 4 对齐要点**：
- 所有速度计算写入 `self.velocity`（Godot 内置属性），不是自定义变量
- `physics_material_override.friction = 0, bounce = 0`（禁用内置摩擦/弹跳，完全使用自定义模型）
- `move_and_slide()` 读取/修改 `self.velocity`；碰撞在其之后通过 `get_slide_collision_count()` 遍历
- 炮塔使用独立 `Node2D turret_pivot`（非 chassis 子节点，不继承底盘旋转）；底盘视觉使用 `Node2D chassis_pivot` 旋转

**节点层级**：
```
CharacterBody2D (root — 不旋转)
├── CollisionShape2D
├── Node2D chassis_pivot          ← 旋转此节点表示底盘面朝
│   └── Sprite2D chassis_sprite
├── Node2D turret_pivot           ← 独立旋转，不继承 chassis
│   └── Sprite2D turret_sprite
└── Area2D dash_hitbox (可选)      ← 冲刺时扩大的铲形判定
```

**状态更新顺序**：
1. 读取 `move` 向量（经 deadzone 和 magnitude clamp）
2. 处理转向（facing 朝 move 输入方向旋转，不由速度驱动）
3. 计算目标加速度方向（facing 方向）和大小
4. 应用加速度（模拟摇杆 throttle 控制）
5. 应用摩擦/阻力（指数衰减，状态相关）
6. 处理漂移侧向速度（独立于前向速度的横向分量）
7. 处理冲刺冲撞状态叠加（速度方向、大小、无敌）
8. 应用外力（击退、爆炸冲击、Duang 反冲，DashRam 期间外力减半）
9. 速度上限 clamp（仅前向输入分量 ≤ MAX_SPEED；外力造成的超速自然衰减）
10. 写入 `self.velocity`，调用 `move_and_slide()`
11. **重新分解速度分量**：move_and_slide() 会因碰撞/滑墙修改 `self.velocity`，必须立即用当前 `facing` 将修改后的速度重新分解为新的 `forward_v` / `lateral_v`，供下一帧摩擦使用
12. 遍历 `get_slide_collision_count()` 处理碰撞（墙体滑动、冲撞判定、推开）
13. 炮塔瞬时指向 `aim` 方向（无转速，直接设置 turret_pivot.global_rotation）

**速度模型**：
- 底盘面朝方向 `facing` 由玩家 `move` 输入驱动（不是速度方向）；facing 是"驾驶员想走的方向"
- 速度分解为 `forward_v`（沿 facing 方向）+ `lateral_v`（垂直 facing 方向）
- 前向加速比后向快（`reverse_speed_factor`）
- 侧向速度 `lateral_v` 由漂移/外力产生，独立衰减（不是输入直接控制）
- 坦克视觉上面朝 facing，物理上实际运动方向可以和 facing 不同（漂移侧滑时）
- 静止起步：facing 以 TURN_RATE_MAX 朝 move 方向旋转，同时加速

**转向角速度模型**：
- 低速：高转向速率（接近原地 pivot）
- 中速：转向速率适中
- 高速：转向速率受限（不能最高速时瞬间 180°）
- 手刹漂移：转向速率临时放大
- 冲刺中：转向速率 × DASH_STEER_FACTOR（微转向）
- Stun 中：转向速率 × 0.5（保留部分控制）
- 转向速率曲线为连续函数（公式见 §4）

### 3.3 Movement States（移动状态机）

坦克底盘处于以下互斥状态之一：

| 状态 | 进入条件 | 退出条件 | 物理特性 / 控制度 |
|---|---|---|---|
| **Idle** | 速度 < `idle_speed_threshold`，无冲刺/击退/硬直 | move 输入 > deadzone，或受外力 | 摩擦最大（IDLE_FRICTION），极快停下；move 输入驱动转向 |
| **Normal** | 有 move 输入（或 coasting 无输入但速度 > idle），非漂移/冲刺/击退/硬直 | 速度+转向角达漂移阈值 / dash_ram / 外力触发 Knockback / Stun | 标准加速/摩擦/转向；move 输入 100% 控制；主动刹车（反向输入）使用 BRAKE_FRICTION |
| **AutoDrift** | 速度 ≥ `drift_speed_threshold` 且 转向角 ≥ `auto_drift_angle` | 转向减小 / 速度降低 / 手刹按下 / 冲刺 / Stun | 侧向动量保留，车身略打滑；轻量烟尘特效；move 输入 100% 控制 |
| **HandbrakeDrift** | dash_ram 按住超过 `dash_hold_threshold_ms` 且 转向角 ≥ `drift_turn_threshold`；或 dash 被 hold-cancel 转入漂移 | 释放 dash_ram / 转向回正 / 进入冲刺 / Stun | 转向速率 × HANDBRAKE_TURN_MULT；前进摩擦增大（减速快）；侧向保留高；浓重烟尘/焦痕；move 输入 100% 控制 |
| **DashRam** | dash_ram 按下瞬间（冷却完成 + 前向速度 > 0 + 非 Stun/Knockback）| 持续时间结束 / 撞墙 / Stun | 速度瞬间 ease-in 至 `dash_speed`（2-3帧加速）；全程无敌；微转向（DASH_STEER_FACTOR）；撞敌造成伤害/击退；撞墙进入短暂 Stun；尾焰/装甲光/震屏；**move 输入仅控制微转向，不控制速度/主方向** |
| **Knockback** | 受外力大小 ≥ `knockback_force_threshold` **且外力显式请求 `triggers_knockback=true`**（爆炸/Duang/敌方重击）；Stun结束不自动进入Knockback | 速度 < idle_speed_threshold 且 external_force_timer ≤ 0 | 失去控制；按外力向量移动；特大摩擦（KNOCKBACK_FRICTION）；move 输入无效 |
| **Stun** | 撞墙（DashRam 撞墙）/ 被重攻击/陷阱 | stun_time_left ≤ 0 | 动量保留（不清零速度）；move 输入 **50% 有效**（保留部分掌控感）；摩擦 1.5× 正常；视觉摇晃/火花/音量闷降 |

**状态优先级**（高优先覆盖低）：Stun > DashRam > Knockback > HandbrakeDrift > AutoDrift > Normal > Idle

**非状态标记（不占状态槽，叠加在状态上）**：
- `dash_ram_held` (bool)：dash_ram 当前是否按住
- `dash_press_time` (float)：当前按住已持续时间（秒）
- `dash_canceled_to_drift` (bool)：本次按住已因超过阈值从 dash 取消转漂移
- `invulnerable` (bool)：DashRam 期间为 true
- `external_force_timer/accumulator`：外力计时和累加

这些布尔/计时器在 Normal/AutoDrift/HandbrakeDrift 中运行，处理 dash_ram 的复合按钮逻辑，不需要新增独立状态。

**状态转换信号**（供 VFX/Audio/Camera 订阅）：
- `state_changed(old_state, new_state)`
- `dash_started(dash_dir)` / `dash_ended(reason)` — reason: "completed" / "wall_hit" / "stun"
- `dash_hit_enemy(enemy)` / `dash_hit_wall(normal)`
- `drift_started(drift_kind)` — drift_kind: "auto" / "handbrake"
- `drift_ended()`
- `knockback_started(force, dir)` / `knockback_ended()`
- `stun_started(reason)` / `stun_ended()`

炮塔瞄准独立于底盘状态机——任何状态下（包括 Knockback 和 Stun）炮塔都瞬时指向 `aim` 方向（Stun 期间是否允许开火由各武器系统决定，但瞄准本身永远有效）。

### 3.4 Drifting Mechanics（漂移机制）

**漂移角 cap**：`lateral_v` 与 `facing` 的夹角（漂移角）最大不超过 `max_drift_angle`（默认 75°），超过的部分被 clamp 和 bleed off。防止 360° 旋转导致视觉失控。

**自动漂移（AutoDrift）**：
- 触发条件：当前速度 ≥ `drift_speed_threshold`（默认 ~65% max_speed），且 facing 旋转造成的速度-facet 夹角 ≥ `auto_drift_angle`
- 效果：
  - 侧向动量保留（车身侧滑，视觉上"在漂"）
  - 速度损失较小（自动漂移是视觉/手感提示，不是强烈减速）
  - 播放轻量漂移特效（淡淡烟尘、履带痕）
  - drift_intensity 驱动特效强度（不只是 on/off）
- 退出：夹角减小或速度下降
- 自动漂移设计意图：告诉玩家"你正在高速过弯"，视觉上帅，但不显著影响操控；新手甚至不会意识到它在触发

**手刹漂移（HandbrakeDrift）**：
- 触发条件：dash_ram 按住超过 `dash_hold_threshold_ms` 且 转向角 ≥ `drift_turn_threshold`（比自动漂移阈值低，更容易保持/维持）
- 效果：
  - 转向速率 × HANDBRAKE_TURN_MULT（~1.8x），更激进地转车头
  - 侧向保留高（车尾甩出明显）
  - 前进摩擦 × HANDBRAKE_FRICTION_MULT（~1.8x，减速更快）
  - 播放浓重漂移特效（大量烟尘/火花、焦黑履带痕）
  - 漂移期间碰撞敌方单位：造成非伤害轻量击退（物理推动）
- 退出：释放 dash_ram 或 转向回正
- 手刹漂移是主动驾驶技巧：(1) 过急转弯；(2) 漂移中反向瞄准开炮（高阶）；(3) 甩尾对方向后按 dash 触发漂移冲刺
- 注意：dash_ram 按下瞬间会立即启动冲刺（如果冷却完成/前向速度足够），手刹漂移在"冲刺被 hold-cancel 后"或"冷却未完成/速度不足时按住"生效

**漂移强度 `drift_intensity`**（供 VFX/Audio/Weapon/UI 读取）：
```
drift_intensity = clamp(lateral_speed / max(speed, EPSILON), 0.0, 1.0)
```
- 0 = 完全抓地，1 = 完全侧滑；驱动烟尘密度、打滑音量、武器散射等

### 3.5 Dash / Ram（冲刺冲撞）

**触发**：dash_ram `just_pressed`（按下瞬间），且冷却完成，且前向速度分量 `dot(v, facing) > 0` 或速度 < `min_dash_speed`（静止起步），且当前非 Stun/Knockback。

**冲刺过程**（持续 `dash_duration_s`，默认 ~0.35s）：

1. **启动阶段（前 2-3 帧 ease-in）**：
   - 速度从当前速度 ease-in 到 `dash_speed`（1.6× max_speed），不是 1 帧跳变
   - 若当前速度 < `min_dash_speed`（0.3 × max_speed），先瞬间加速到 `min_dash_speed` 再 ease-in（静止也能冲刺，有"起步"视觉）
   - 方向锁定为按下瞬间的 `facing`（玩家已经在左摇杆按住方向摆车头）
   - 进入无敌（所有伤害无效化，敌方弹幕穿过玩家，不触发 Duang 判定避免重复）
   - 播放冲刺启动：尾焰、装甲发光、引擎爆发、轻微 hit-stop（~0.03s）+ 屏幕微震
   - 冲刺铲判定：碰撞盒略大于底盘（前沿"铲"形）

2. **持续期间**：
   - `move` 输入控制微转向（DASH_STEER_FACTOR ~0.3x 正常转向率），总转向 ≤ ~15°
   - 速度 ease-out 衰减至 max_speed（不是线性，结束时平滑着陆）
   - 无敌持续整个冲刺（包括启动帧 + 结束帧）
   - 撞敌/撞墙/撞弹幕立即触发判定

3. **冲撞判定（在 `move_and_slide()` 后遍历 `get_slide_collision()` 处理）**：
   - **撞敌人**：每次都调用 `enemy.take_damage(RAM_DAMAGE, ..., dash_id=current_dash_id, action_id=current_dash_action_id)`；Damage 负责去重，首次返回伤害，后续返回 Tier B/0。Movement 维护 `dash_feedback_hit_set` 仅用于首次命中时播放 hit-stop(+0.04s)+VFX，后续接触不播放重复反馈。冲刺速度不被敌人减速。
   - **撞可破坏物**（#16）：直接破坏，继续冲刺
   - **撞墙/不可破坏**：
     - 立即结束冲刺
     - 沿墙法线反射（WALL_BOUNCE_FACTOR ~0.4）保留切向速度
     - 进入短 Stun（WALL_STUN_DURATION ~0.08s ≈ 5帧，之前 0.2s 过长）
     - 0.07s hit-stop + 重度震屏 + 混凝土碎裂/火花
     - `ram_self_damage = 0`（硬直 + hit-stop + 失控即是惩罚）
   - **撞敌方弹幕**：弹幕被摧毁（无敌）
   - **撞队友（co-op）**：友军免伤；推开力 × COOP_PUSH_FACTOR；不触发墙撞硬直、不中断冲刺

4. **冲刺结束（时间到或撞墙 exit_dash()）**：
   - 无敌移除
   - 速度 clamp 至 max_speed（ease-out 过渡 3 帧，不硬切）
   - 冷却从冲刺**启动**时已经开始计时（不是结束时），玩家可以数节奏：按下 dash → dash_duration 后 dash_cooldown - dash_duration 即可再次使用
   - 视觉特效淡出（0.1s）
   - 释放 `dash_ended(reason)` 信号

**冲刺与 Duang**：冲刺命中敌人瞬间是否可触发装甲反冲（#4）由 #4 定义。设计意图：冲→Duang→炸的节奏闭环，但联动规则留给 #4。

**冲刺与 Drift**：
- 漂移中按 dash_ram：立即触发冲刺（方向=当前 facing），取消漂移
- 冲刺中 dash_ram 被吞噬（不能打断、不能再次冲刺）
- 冲刺结束后可立即按 dash_ram 进入手刹漂移（只要满足条件）

### 3.6 Collision & Walls（碰撞与墙体）

**碰撞检测在 `move_and_slide()` 之后执行**（遍历 `get_slide_collision_count()`），所有碰撞统一处理，无 Godot 回调。

**墙体/不可破坏（Normal/Drift 状态）**：
- `move_and_slide()` 自动沿墙滑动（Godot 内置）
- 速度沿法线分量由 Godot 自动处理；切向保留
- 无硬直、无自伤、无无敌帧
- 撞墙速度 > `wall_impact_speed_threshold` 时：小震屏+火花+金属刮擦音效

**敌方单位碰撞（非冲刺）**：
- 不互相穿透；推开力由 §4.8 公式计算
- 推开在所有单位 move_and_slide() 完成后的第二 pass 统一结算（避免帧序依赖），推开力下帧生效
- 非冲刺碰撞不造成伤害
- 玩家撞敌人速度 > `push_speed_threshold`（~0.4 × max_speed）时：敌人受轻微非伤害击退（按公式）
- 队友碰撞见 §3.8

**碰撞穿透防护（Tunneling）**：
- 坦克碰撞盒 ≥ 32px 直径；墙体 ≥ 8px 厚
- DashRam 期间使用多子步 `move_and_collide()`（每帧 3 子步），每子步直接使用返回的 `KinematicCollision2D` 结果处理碰撞（**注意：`get_slide_collision_count()` 仅在 `move_and_slide()` 后有效，不适用于 `move_and_collide()` 子步**）；或附加扩大的 Area2d "dash_hitbox" 做 hit detection，防止高速步长穿透薄敌人/墙
- 代码中 clamp dash_speed ≤ 2.0 × max_speed（防止极端 config 值引发穿透）

**地形摩擦**：地面类型由 #17 Level Data 提供 `ground_friction_mult` 和 `ground_drift_mult`，MVP 默认 1.0。

### 3.7 Turret Aiming（炮塔瞄准）

- 炮塔方向每帧瞬时设置为 `aim_direction`（无转速、无插值延迟——重量感完全由底盘物理承担）
- 无 aim 输入时（`has_aim=false`）：炮塔保持最后一次瞄准方向；从未瞄准过则默认与底盘 facing 同向（朝前开火）
- 炮塔旋转与底盘旋转完全解耦：底盘漂移甩尾时炮塔保持世界空间瞄准方向（不跟随 chassis_pivot 旋转）
- 炮塔旋转不产生物理反作用力（后坐力由武器系统通过 apply_external_force 施加）
- 视觉上：turret_sprite 可有 2-3 帧的视觉旋转滞后（sprite 动画），但逻辑方向/发射方向/hitbox 在第一帧就更新，视觉 lag 卖机械重量感

**节点实现**：turret_pivot 是 CharacterBody2D 根节点的直接子节点（非 chassis_pivot 子节点），直接设置 `global_rotation`，不继承底盘旋转。P1/P2 各一。360° 全向无限制（反拟真）。

### 3.8 Co-op Interaction（双人交互）

**玩家之间碰撞**：
- P1/P2 碰撞不穿透，第二 pass 统一结算推开力
- 推开力 × COOP_PUSH_FACTOR（~0.5，比敌人弱）
- DashRam 撞队友：队友受击退但**无伤**；冲刺不被队友打断（队友不算 wall 硬直）
- 静止/低速推开力更小，可从队友身边"挤过"，防卡位
- 两冲刺互撞：双方都不受伤；按弹性公式弹开；冲刺都不提前结束

**双人共享/干扰**：
- 两辆坦克独立控制，独立参数
- 外力对两名玩家独立计算
- 全屏爆炸特效/震屏共享；各自摄像机抖动独立
- VFX #24 和 Camera #15 负责队友轮廓高亮（不遮挡）

### 3.9 External Forces（外力接口）

移动系统暴露公开方法：
```
apply_external_force(direction: Vector2, force: float, duration_ms: int,
                     source: String, triggers_knockback: bool = false)
```

| 外力来源 | 系统 | 典型 force 范围 |
|---|---|---|
| **主炮后坐力** | #2 Primary Weapon | 小（单发小，连发累积） |
| **充能武器后坐力** | #3 Charged Weapon | 大（可抵消冲刺惯性/推向后） |
| **Duang 反冲推力** | #4 Armor Counter | 大（推离/前冲，由 #4 定义） |
| **爆炸冲击波** | #5 Explosions | 中-大（距离衰减） |
| **敌方冲撞/攻击击退** | #11 Enemy AI | 中 |
| **Boss 攻击** | #9 Boss | 大 |

外力规则：
- **DashRam 期间外力减半**（`external_force_accumulator *= DASH_EXTERNAL_FORCE_MULT`，~0.5），冲刺方向不被外力改变
- **Knockback 进入条件**：若 `triggers_knockback=true` 且 `force ≥ knockback_force_threshold`，状态切为 Knockback（主控丢失）
- **Knockback 期间**：move 输入无效，特大摩擦，外力正常叠加
- **Stun 期间**：move 输入 **50% 有效**（不是 0），摩擦 1.5× 正常，动量保留不清零；外力正常施加
- **外力不自动改变状态机**：除 triggers_knockback=true 外，施力系统必须显式请求状态切换（如 Stun）
- **外力衰减**：通过摩擦指数衰减（§4.7 公式）
- **外力超速**：外力使速度超过 max_speed 时不硬 clamp，按摩擦自然衰减
- **硬上限**：速度 > `MAX_EXTERNAL_SPEED_MULT × max_speed`（默认 3×）时 clamp 至该值（防 10 爆炸叠加飞出地图）
- 所有推力参数由施力系统 Config 提供，移动系统不硬编码力的大小

---

## 4. Formulas

> 以下所有公式均在固定时间步长 `dt = 1/60` 下计算，使用 `self.velocity`（Godot CharacterBody2D 内置属性）。速度单位 px/s，加速度 px/s²，角度弧度，力/质量比 px/s²。所有摩擦/衰减使用 `pow(decay_per_second, dt)` 指数形式，保证帧率无关。Tunable 参数见 §7。

### 4.1 记号约定

| 符号 | 含义 |
|---|---|
| `v` / `self.velocity` | 当前底盘速度向量，大小 `speed = length(v)` |
| `facing` | 底盘面朝方向（单位向量），由 **move 输入**驱动旋转（不是速度方向），静止时保持最后方向 |
| `move_input` | 来自 `PlayerInputFrame.move`，经 deadzone 处理，magnitude [0, 1] |
| `aim_dir` | 来自 `PlayerInputFrame.aim_direction`（单位向量） |
| `m` | 坦克质量标幺值，默认 1.0，Config clamp 至 [0.5, 3.0] |
| `dt` | 固定帧时间 = 1/60 s |
| `MAX_SPEED` | 最大前进速度 |
| `ACCEL` | 最大加速度 |
| `FRICTION` | 基础摩擦系数（s⁻¹，指数衰减率） |
| `EPSILON` | 0.001（避免除零） |

### 4.2 转向（facing 由输入驱动）

`facing` 朝 move 输入方向旋转（不是朝速度方向）：

```
if |move_input| > deadzone:
    target_dir = normalize(move_input)
else:
    target_dir = facing                                       // 无输入时保持

turn_rate_max = TURN_RATE_MAX                                 // rad/s，低速
turn_rate_min = TURN_RATE_MIN                                 // rad/s，高速
speed_factor  = clamp(speed / MAX_SPEED, 0.0, 1.0)
base_turn     = lerp(turn_rate_max, turn_rate_min, speed_factor)
turn_rate     = base_turn

if state == HandbrakeDrift:
    turn_rate *= HANDBRAKE_TURN_MULT
elif state == DashRam:
    turn_rate *= DASH_STEER_FACTOR                            // 微转向
elif state == Stun:
    turn_rate *= STUN_TURN_FACTOR                             // 0.5，保留部分控制

angle_diff  = signed_angle(target_dir, facing)                // -π ~ π
turn_amount = clamp(angle_diff, -turn_rate * dt, turn_rate * dt)
facing      = facing.rotated(turn_amount)
```

**物理量**写入 `self.velocity` 后调用 `move_and_slide()`，之后从 `self.velocity` 读回滑后速度。

### 4.3 加速度与速度分解

加速度沿 facing 方向施加（侧向速度由漂移产生，不由输入直接控制）：

```
forward_input = dot(normalize(move_input), facing)            if |move_input| > deadzone
              = 0                                              otherwise
throttle      = |move_input|

// 前进/后退加速
if forward_input > 0:
    accel = ACCEL * throttle * facing
elif forward_input < 0:
    accel = ACCEL * throttle * facing * REVERSE_SPEED_FACTOR  // 后退慢
else:
    accel = Vector2.ZERO

v += accel * dt
```

速度分解为沿 facing 与垂直 facing 分量：
```
forward_speed  = dot(v, facing)
forward_v      = forward_speed * facing
lateral_v      = v - forward_v
lateral_speed  = length(lateral_v)
```

**速度上限 clamp**：只限制**输入驱动**的前向速度分量，外力导致的超速不硬 clamp（自然衰减）：
```
if state != DashRam and state != Knockback:
    if forward_speed > MAX_SPEED:
        forward_v = facing * MAX_SPEED
    if forward_speed < -MAX_SPEED * REVERSE_SPEED_FACTOR:
        forward_v = -facing * MAX_SPEED * REVERSE_SPEED_FACTOR
```

### 4.4 摩擦（统一指数衰减）

所有摩擦统一使用 `pow(decay, dt)` 指数形式，消除 Euler/真实指数混用问题：

```
// 基础摩擦（前向+侧向）
friction_coeff = FRICTION * (1.0 + FRICTION_DRAG_FACTOR * (speed / MAX_SPEED))

// 状态相关摩擦
if state == Idle:
    forward_friction = IDLE_FRICTION                          // 快速停下
    lateral_friction = IDLE_FRICTION
elif state == HandbrakeDrift:
    forward_friction = FRICTION * HANDBRAKE_FRICTION_MULT     // 前向减速快
    lateral_friction = FRICTION * (1.0 / HANDBRAKE_FRICTION_MULT)  // 侧向滑
elif state == Stun:
    forward_friction = FRICTION * STUN_FRICTION_MULT          // 1.5x，不瞬间停
    lateral_friction = FRICTION * STUN_FRICTION_MULT
elif state == Knockback:
    forward_friction = KNOCKBACK_FRICTION                     // 大摩擦
    lateral_friction = KNOCKBACK_FRICTION
else:
    forward_friction = friction_coeff
    lateral_friction = friction_coeff

// 主动刹车（反向输入）
if forward_input < 0 and forward_speed > 0:
    forward_friction = max(forward_friction, BRAKE_FRICTION)

// 应用指数衰减
forward_v *= pow(max(0.0, 1.0 - forward_friction * 0.01), dt * 60.0)
lateral_v *= pow(max(0.0, 1.0 - lateral_friction * 0.01), dt * 60.0)
```
> 注：实现可用 `exp(-friction * dt)` 连续形式，以上 `pow(1 - k*0.01, dt*60)` 为离散 60FPS 近似，两者误差 < 1%。调音以 60FPS 感受为准。

### 4.5 漂移（侧向保留/角度 cap）

```
// 漂移判定（基于 facing 旋转角度 angle_diff，即"打方向"的量）
auto_drifting      = (speed >= DRIFT_SPEED_THRESHOLD * MAX_SPEED)
                     and (abs(angle_diff) >= AUTO_DRIFT_ANGLE)
handbrake_drifting = dash_ram_held and not dash_canceled_to_drift is False
                     and (abs(angle_diff) >= DRIFT_TURN_THRESHOLD)
// 注意：dash 按下时先触发冲刺，hold > DASH_HOLD_THRESHOLD_S 且有转向则取消冲刺转漂移

// 侧向保留率（控制侧滑衰减）
if handbrake_drifting:
    lateral_retention = HANDBRAKE_LATERAL_RETENTION           // ~0.92/frame
elif auto_drifting:
    lateral_retention = AUTO_LATERAL_RETENTION                // ~0.75/frame
else:
    lateral_retention = GRIP_LATERAL_RETENTION                // ~0.3/frame

lateral_v *= pow(lateral_retention, dt * 60.0)

// 漂移角 cap（防止 360° 甩尾）
lateral_angle = angle between v and facing (unsigned)
if lateral_angle > MAX_DRIFT_ANGLE:                           // ~75°=1.31 rad
    // bleed off excess lateral speed — ratio inverted correctly:
    // scales lateral component down so total angle never exceeds MAX_DRIFT_ANGLE
    clamp_factor = cos(lateral_angle) / max(cos(MAX_DRIFT_ANGLE), EPSILON)
    lateral_v *= clamp_factor

// 重组
v = forward_v + lateral_v

// 漂移强度（除零保护）
drift_intensity = clamp(lateral_speed / max(speed, EPSILON), 0.0, 1.0)
```

### 4.6 冲刺冲撞（按下触发，hold-cancels）

**触发**（`dash_ram.just_pressed`，按下瞬间）：
```
if dash_ram.just_pressed
   and dash_cooldown_left <= 0
   and state not in (Stun, Knockback)
   and (dot(v, facing) > 0 or speed < MIN_DASH_SPEED):          // 前向速度 > 0 或静止
    state               = DashRam
    dash_time_left      = DASH_DURATION
    dash_dir            = facing
    if speed < MIN_DASH_SPEED:                                 // 静止起步
        v = facing * MIN_DASH_SPEED
    invulnerable        = true
    dash_feedback_hit_set = {}  # 仅用于反馈递减，不参与伤害正确性去重
    dash_canceled_to_drift = false
    dash_hitstop_total  = 0.0  // cap total hit-stop per dash at 0.08s
    emit dash_started(dash_dir)
    play dash VFX/SFX + startup hit-stop (0.03s) + micro-shake
```
> 输入缓冲：stun/knockback 结束前 `INPUT_BUFFER_WINDOW`（~0.1s）内按 dash_ram，恢复瞬间触发。

**冲刺每帧更新**：
```
if state == DashRam:
    dash_time_left -= dt

    // hold-cancel to drift（超过阈值 + 满杆转向，微修正不取消）
    if not dash_canceled_to_drift
       and (DASH_DURATION - dash_time_left) >= DASH_HOLD_THRESHOLD_S
       and abs(angle_diff) >= DRIFT_TURN_THRESHOLD
       and move_input.length() >= 0.7:  // require full stick deflection for intentional drift cancel
        // 取消冲刺，保留当前速度平滑进入手刹漂移
        state = HandbrakeDrift
        invulnerable = false
        dash_canceled_to_drift = true
        // continue to drift physics this frame

    if state == DashRam:  // still dashing
        // 微转向（dash_dir 独立旋转，不跟随 facing）
        if |move_input| > deadzone:
            steer_angle  = signed_angle(normalize(move_input), dash_dir)
            dash_turn_rate = base_turn * DASH_STEER_FACTOR
            steer_amount = clamp(steer_angle, -dash_turn_rate * dt, dash_turn_rate * dt)
            dash_dir = dash_dir.rotated(steer_amount)

        // 速度曲线：前3帧 ease-in，之后 smoothstep ease-out 到 max_speed
        t            = 1.0 - dash_time_left / DASH_DURATION
        var ease_in_duration = 3.0 * dt  // 3 frames (~0.05s) ease-in at start
        if t < ease_in_duration / DASH_DURATION:
            // Linear ease-in from current speed (or MIN_DASH_SPEED if stationary) to peak dash speed
            var start_spd = max(length(v), MIN_DASH_SPEED * MAX_SPEED)
            eased_t = t * DASH_DURATION / ease_in_duration
            current_spd = lerp(start_spd, DASH_SPEED * MAX_SPEED, eased_t)
        else:
            // smoothstep ease-out from peak to MAX_SPEED for remainder of dash
            var t_out = (t - ease_in_duration / DASH_DURATION) / (1.0 - ease_in_duration / DASH_DURATION)
            eased_t = t_out * t_out * (3.0 - 2.0 * t_out)  // smoothstep
            current_spd = lerp(DASH_SPEED * MAX_SPEED, MAX_SPEED, eased_t)
        v            = dash_dir * current_spd

        // 结束
        if dash_time_left <= 0:
            exit_dash("completed")
```

**冲刺撞墙**（在 `move_and_slide()` 后遍历 collision）：
```
for each collision in get_slide_collisions():
    if state == DashRam:
        if collision.is_wall() or collision.is_immovable():
            // 反射
            v = v.slide(collision.normal) * WALL_BOUNCE_FACTOR
            exit_dash("wall_hit")
            stun_time = WALL_STUN_DURATION                     // 0.08s
            state = Stun
            emit dash_hit_wall(collision.normal)
            // Hit-stop overlaps with stun start (not sequential) to avoid 0.15s total freeze
            // Wall hit-stop reduced to 0.04s so total frozen time = 0.08s max
            play heavy impact SFX/VFX + hit-stop (0.04s, overlaps stun start) + big shake
        elif collision.is_enemy():
            enemy.take_damage(RAM_DAMAGE, ..., dash_id=current_dash_id, action_id=current_dash_action_id)  # 每次接触都调用，Damage去重
            if enemy not in dash_feedback_hit_set:
                dash_feedback_hit_set.add(enemy)  # 仅用于反馈递减
                emit dash_hit_enemy(enemy)
                // Diminishing returns hit-stop, cap total at 0.08s to prevent dash feeling sluggish in crowds
                var hitstop = 0.04 * pow(0.5, dash_feedback_hit_set.size() - 1)  // 递减仅用于反馈，非伤害
                hitstop = min(hitstop, max(0.0, 0.08 - dash_hitstop_total))
                dash_hitstop_total += hitstop
                play ram SFX + hit-stop + micro-shake
        elif collision.is_player() and local_co-op:
            // 友军免伤，互相推开
            apply_coop_push(collision)
            // 不中断冲刺
        elif collision.is_projectile():
            collision.projectile.destroy()                     // 无敌穿弹
```

**冲刺退出** `exit_dash(reason)`：
```
func exit_dash(reason):
    invulnerable = false
    v = v.normalized() * min(length(v), MAX_SPEED)
    // 冷却从冲刺**开始**就已经在计时，这里不需要重置
    emit dash_ended(reason)
    state = Normal if speed > IDLE_SPEED_THRESHOLD else Idle
```

**冷却计时**（每帧递减，冲刺期间也在计）：
```
dash_cooldown_left = max(0.0, dash_cooldown_left - dt)
```

**dash 速度硬 cap**（防止 config 调过头穿透）：
```
DASH_SPEED_CLAMPED = min(DASH_SPEED, 2.0)                      // 2.0x MAX_SPEED 硬上限
```

### 4.7 外力、击退与 Stun

**apply_external_force()**：
```
func apply_external_force(direction, force, duration_ms, source, triggers_knockback=false):
    if direction.length_squared() < EPSILON:
        return  // zero vector guard, prevent NaN from normalization
    dir = direction.normalized()
    var effective_force = force
    if state == DashRam:
        effective_force *= DASH_EXTERNAL_FORCE_MULT  // halve force ONCE when applied during dash
    impulse = dir * effective_force / m
    external_force_accumulator += impulse
    external_force_timer = max(external_force_timer, duration_ms / 1000.0)
    if triggers_knockback and effective_force >= KNOCKBACK_FORCE_THRESHOLD and state != DashRam:
        state = Knockback
```

**外力积分**（每帧）：
```
if external_force_timer > 0.0:
    v += external_force_accumulator * dt
    external_force_accumulator *= pow(EXTERNAL_FORCE_DECAY, dt * 60.0)
    external_force_timer -= dt

// 外力超速硬 cap（防 10 爆炸叠加飞出地图）
if length(v) > MAX_SPEED * MAX_EXTERNAL_SPEED_MULT:
    v = v.normalized() * MAX_SPEED * MAX_EXTERNAL_SPEED_MULT
```

**Knockback 状态**：
```
if state == Knockback:
    // 忽略 move 输入
    // 特大摩擦（公式在 4.4 已应用）
    if length(v) < IDLE_SPEED_THRESHOLD and external_force_timer <= 0:
        state = Idle
```

**Stun 状态**：
```
if state == Stun:
    stun_time_left -= dt
    // move 输入 50% 有效（accel * 0.75 在 4.3 中乘 STUN_ACCEL_MULT，配合1.5×摩擦 = 50% net control）
    // 动量保留（不设 v=0）
    if stun_time_left <= 0.0:
        // 不自动转Knockback避免"刚拿回控制又被夺走"的挫败感；
        // 残留外力在Normal/Idle状态下继续按摩擦自然衰减，玩家保持50%→100%控制平滑恢复
        state = Normal if speed > IDLE_SPEED_THRESHOLD else Idle
```
Stun 期间 acceleration 乘以 `STUN_ACCEL_MULT`（0.75），配合1.5×摩擦实现50%净控制度，保留部分掌控感。Stun结束后控制平滑恢复，不会突然剥夺控制权。

### 4.8 碰撞推开（两阶段 pass）

**第二 pass**（所有单位 `move_and_slide()` 之后通过专用 PushSettlement 节点/Autoload（`process_physics_priority = +500`，在所有坦克默认优先级 `_physics_process` 之后、Resources +1000 之前；见 ADR-0007/ADR-0009）统一执行，避免节点树处理顺序导致的非确定性）统一结算推开。推开力累加到 `pending_push_impulse`，**本帧物理结束前**施加：

```
// Pass 1: 检测碰撞（本帧 move_and_slide 之后，各坦克 _physics_process 内）
for each collision in get_slide_collisions():
    if state == DashRam: continue                               // sprint 碰撞已在 4.6 处理
    other = collision.collider
    if other is Tank and other.is_damageable:
        rel_vel = dot(v - other.velocity, collision.normal)
        if rel_vel < 0:                                        // 正在接近
            push = abs(rel_vel) * (1.0 + PUSH_ELASTICITY) * PUSH_FACTOR
            if self.is_player and other.is_player:
                push *= COOP_PUSH_FACTOR
            // 双向推开累加到全局待处理队列
            mass_ratio_self  = other.m / (self.m + other.m)
            mass_ratio_other = self.m  / (self.m + other.m)
            pending_pushes[self]  += collision.normal * push * mass_ratio_self
            pending_pushes[other] -= collision.normal * push * mass_ratio_other

// Pass 2: PushSettlement 节点 process_physics_priority=+500 触发后（所有坦克 move_and_slide 完成），统一施加所有推开力
for tank in pending_pushes:
    tank.v += pending_pushes[tank]
// 清空队列
pending_pushes.clear()
```

**非冲刺高速撞敌轻微击退**：玩家 speed > `PUSH_SPEED_THRESHOLD × MAX_SPEED` 且 enemy 非 boss：对 enemy 施加方向冲量（量级 = `(speed / MAX_SPEED) * BASE_PUSH_FORCE * (self.m / enemy.m)`），不造成伤害。

### 4.9 炮塔朝向

```
if has_aim:
    turret_dir = aim_dir.normalized()
    last_turret_dir = turret_dir
else:
    turret_dir = last_turret_dir
```

turret_pivot 直接设置 `global_rotation = turret_dir.angle()`，不继承 chassis_pivot 旋转。炮塔旋转逻辑不回馈底盘物理。

---

## 5. Edge Cases

1. **零输入漂移**：玩家松开摇杆但 speed 高且漂移——按摩擦自然减速，侧向动量保留衰减至停下。不"自动回正"（重量感）。IDLE_FRICTION 足够大不会滑太远。

2. **冲刺撞多敌**：每个敌人首次碰撞触发反馈（`dash_feedback_hit_set`）+ Damage去重；撞同敌不重复伤害、不重复反馈；撞飞敌人不减速。

3. **冲刺中被击退**：外力减半施加（DASH_EXTERNAL_FORCE_MULT=0.5），不打断冲刺、不改变 dash_dir（冲劲）。冲刺中无法进入 Knockback 状态。MVP 无外力可破冲刺；预留 `breaks_dash=true` 标志给后续 Boss 机制。

4. **冲刺中按 dash_ram**：按钮被吞噬，不重新触发冲刺、不打断。

5. **Stun 期间**：move 输入 50% 有效（不是 0），动量保留不清零；aim 正常；dash_ram 无效（可缓冲）。

6. **Knockback 中撞墙**：`move_and_slide()` 自然滑动，无额外硬直，按 KNOCKBACK_FRICTION 衰减。

7. **擦墙（小角度）**：沿墙滑动，不触发 wall_stun（仅 DashRam 撞墙触发 Stun）。

8. **双人冲刺互撞**：双方免伤；双向推开（COOP_PUSH_FACTOR）；双方冲刺都不中断。

9. **漂移开火**：不禁止；武器可读 drift_intensity 增加散射（#2 决定）。

10. **原地起步**：Idle 时 facing 保持最后方向；新 move 输入后 facing 以 TURN_RATE_MAX 旋转至目标方向，同时加速。不会迟钝。

11. **快速连点 dash_ram**：按下即触发冲刺；冲刺期间吞噬；冷却期间按下无效（不进入漂移）；冷却结束后按下才能再次冲刺。按住 >DASH_HOLD_THRESHOLD_S 且有转向则 cancel-to-drift。

12. **后退**：后退速度受 REVERSE_SPEED_FACTOR 限制；后退中高速转向可 AutoDrift（速度低，漂移角小）；**后退中（forward_speed ≤ 0）按 dash_ram 不触发冲刺**（冲刺是进攻性前冲）；后退中按住 dash_ram 且有转向可进入手刹漂移。静止状态 forward_speed=0 但 facing 明确时可以冲刺（MIN_DASH_SPEED spin-up）。

13. **外力超速**：外力可让速度超过 MAX_SPEED（不硬 clamp），按摩擦自然衰减；速度超过 MAX_SPEED × MAX_EXTERNAL_SPEED_MULT 时 clamp 至该值（防极端叠加）。

14. **帧率波动**：所有衰减使用 `pow(decay, dt*60)` 或 `exp(-k*dt)` 指数形式，帧率无关；60/30/144FPS 同输入位置差 <2%。

15. **dash_ram hold-cancel-to-drift**：按下 dash_ram 即触发冲刺（方向=facing），若在 DASH_HOLD_THRESHOLD_S（0.18s）内松开：冲刺继续（正常短按冲刺）；若按住超过阈值且 abs(angle_diff) ≥ DRIFT_TURN_THRESHOLD：冲刺取消，速度保留平滑进入 HandbrakeDrift，invulnerable 移除。阈值跨越时有 VFX/SFX 提示（刹车声+车体下沉），让玩家知道已进入漂移模式。

16. **Idle facing 保持**：Idle 下 facing 保持最后方向；新 move 输入后按 TURN_RATE_MAX 旋转至目标；不强制静止时自动对齐。

17. **facing 与速度方向不同（侧向漂移）**：facing 由输入驱动，速度有侧向分量——这是正常漂移状态（facing≠velocity 方向），不是 bug。drift_intensity 量化这个差角供 VFX/武器使用。

18. **静止按 dash**：speed < MIN_DASH_SPEED 时按 dash_ram，先瞬间加速到 MIN_DASH_SPEED 然后 ease-in 到 DASH_SPEED（起步冲刺视觉）。方向 = 当前 facing。

19. **dash 冷却从 start 计时**：按下瞬间开始 cooldown，不是结束时。DASH_DURATION 后 cooldown 剩余 = max(0, DASH_COOLDOWN - DASH_DURATION)。玩家可预测节奏。

20. **Stun 退出状态选择**：Stun 结束时若 external_force_timer > 0 → Knockback；否则按 speed 进入 Normal/Idle。不强制回 Idle。

21. **质量边界**：m 被 Config 验证 clamp 至 [0.5, 3.0]，防 m=0 除零和负质量。apply_external_force 对 zero vector 和 negative force 不崩溃（zero vector 忽略，negative force clamp 到 0）。

22. **drift_intensity 除零**：speed=0 时 drift_intensity=0（EPSILON 保护），不产生 NaN。

23. **冲刺撞墙反射**：v.slide(normal) × WALL_BOUNCE_FACTOR（0.4），保留切向速度——"弹开"而非"粘停"。Stun 0.08s 后恢复 50% 控制，不会卡住等死。

24. **非冲刺撞墙高速特效**：speed > WALL_IMPACT_SPEED_THRESHOLD（0.4×MAX_SPEED）时播放刮擦/火花/微震，不硬直。

25. **外力累加 vs timer max**：external_force_accumulator 向量加法累加多个同时力；external_force_timer 取 max（不叠加），但快速连续小力可能 accumulator 过大而 timer 短——这是可接受的（爆发性推力快速衰减），后续若有问题可改为 timer 累加。

---

## 6. Dependencies

### 依赖的系统（Depends On）

| 系统 | 依赖内容 |
|---|---|
| **Input (#25)** | `PlayerInputFrame`（move、aim、dash_ram 等动作状态）；InputReader 接口；Timing Assist 对 dash_ram 的缓冲窗口 |
| **Config (#26)** | 所有 Tuning Knobs（§7）数值通过 Config 外部化；`controls` 默认按键绑定；ConfigCatalog 热重载支持 |
| **Test Infrastructure (#27)** | 确定性公式单元测试（GUT）；状态机转换测试；外力注入测试；移动测试 fixture（Mock 场景、TestInputFrame 注入） |
| **Damage Resolution (#12)** | Ram 伤害对敌人的施加；`take_damage()` 接口；敌人死亡/击退回调 |

### 依赖本系统的（Used By）

| 系统 | 使用内容 |
|---|---|
| **Primary Weapon (#2)** | 读取 `facing`/`turret_dir` 决定射击方向；开炮后通过 `apply_external_force` 施加后坐力；读取 `drift_intensity` 决定散射 |
| **Charged Weapon (#3)** | 同上（充能武器后坐力更大）；可能读取 DashRam 状态改变充能释放效果 |
| **Armor Counter / Duang (#4)** | 读取冲刺状态和速度判定反冲窗口；反冲成功后施加大外力推回/前冲；读取 `invulnerable` 避免冲刺中重复反冲 |
| **Explosions (#5)** | 通过 `apply_external_force` 施加爆炸冲击波；可能读取速度/状态改变爆炸连锁伤害 |
| **Camera (#15)** | 读取 `speed`、`drift_intensity`、`dash_time_left` 控制屏幕震动、FOV 拉伸、动态跟随 |
| **Local Co-op (#7)** | 两玩家位置、碰撞交互、队友推动规则 |
| **Enemy AI (#11)** | 读取玩家位置和速度作为追击/规避目标；敌人可能复用部分移动行为（由 #11 决定） |
| **VFX (#24)** | 读取 `state`、`speed`、`drift_intensity`、`dash_time_left`、碰撞事件触发烟尘/火花/尾焰/震屏 |
| **Audio Feedback (#23)** | 读取状态和速度控制引擎音高、漂移音效、冲刺音效、碰撞音效 |
| **HUD (#18)** | 冲刺冷却指示（可选）；速度/状态调试显示 |
| **Upgrades (#6)** | 强化系统可修改 Tuning Knobs（MAX_SPEED、ACCEL、DASH_COOLDOWN、HANDBRAKE 参数等） |

### ADR 依赖

- **ADR-0001（Config Catalog）**：移动参数通过 Config 读取和热重载的契约
- **ADR-0002（Input Architecture）**：消费 `PlayerInputFrame` 的方式，输入缓冲窗口规则
- **ADR-0009（Tank Movement Physics）**：TankMovement 组件节点结构、facing=input 物理模型、冲刺/漂移复合按钮状态机、碰撞第二 pass 推开契约；记录为什么 facing=input 取代 facing=velocity

### Godot 实现约束

- 使用 `CharacterBody2D` + `self.velocity`；`physics_material_override.friction=0, bounce=0`；**必须显式设置 `stop_on_slope = false`**（Godot 默认true为平台游戏设计，会导致俯视角撞墙卡住）
- 碰撞遍历：`move_and_slide()` 后 `get_slide_collision_count()` / `get_slide_collision(i)`
- Dash 期间使用 3 子步 `move_and_collide()` 时，直接使用每步返回的 `KinematicCollision2D` 处理碰撞（不要用 `get_slide_collision*()`，这些API只对 `move_and_slide()` 有效）；或扩大 Area2D 防穿透（collider≥32px，墙≥8px）
- 节点层级：`chassis_pivot` 旋转底盘视觉，`turret_pivot` 全局旋转不继承底盘

### 前置 Spike（实现前需验证）

- Q-1（GUT headless）：移动测试需驱动 `_physics_process`，确认 GUT headless 下物理帧步进
- ADR-0003（@abstract）：基类继承 @abstract 方法拒绝时机
- 冲刺穿透 spike：验证 672px/s (1.6×420) 下 32px collider + 8px 墙无穿透；若穿透则启用子步或扩大 dash hitbox

---

## 7. Tuning Knobs

所有参数通过 Config（#26）外部化，位于 `config/tank_movement.tres`（或等效资源文件）。默认值为原型阶段占位，需通过 playtest 调音。

### 7.1 基础移动

| 参数名 | 类型 | 默认值 | 安全范围 | 影响 |
|---|---|---|---|---|
| `max_speed` | float | 420 px/s | 300~600 | 坦克最高前进速度；整体节奏基准 |
| `accel` | float | 1800 px/s² | 1200~2800 | 加速快慢；越小越"重"，越大越"灵" |
| `reverse_speed_factor` | float | 0.55 | 0.3~0.8 | 后退速度占前进速度比例 |
| `friction` | float | 2.8 s⁻¹ | 1.5~5.0 | 基础摩擦；越高停得越快 |
| `friction_drag_factor` | float | 0.8 | 0.3~1.5 | 高速空气阻力；越大最高速越难维持 |
| `idle_speed_threshold` | float | 8 px/s | 3~15 | 低于此速度视为 Idle |
| `idle_friction` | float | 4.0 s⁻¹ | 2.0~8.0 | Idle 摩擦（从 12 下调，允许滑行重量感） |
| `brake_friction` | float | 8.0 s⁻¹ | 5.0~12.0 | 主动刹车摩擦（反向输入）；松开滑行，按反方向急停 |
| `mass` | float | 1.0（标幺值） | 0.5~3.0（clamp） | 质量；影响推开和外力，代码 clamp 防除零 |

### 7.2 转向

| 参数名 | 类型 | 默认值 | 安全范围 | 影响 |
|---|---|---|---|---|
| `turn_rate_max` | float | 6.0 rad/s (~344°/s) | 4.0~9.0 | 低速最大转向速率 |
| `turn_rate_min` | float | 2.2 rad/s (~126°/s) | 1.2~3.5 | 高速最小转向速率 |
| `turn_rate_curve` | Curve | 线性（占位） | — | 转向速率-速度曲线，调音可改为曲线 |
| `stun_turn_factor` | float | 0.5 | 0.2~0.8 | Stun 期间转向倍率（保留部分控制） |
| `stun_accel_mult` | float | 0.75 | 0.4~0.9 | Stun 期间加速度倍率（0.75 / 1.5 friction = 50% net control） |
| `stun_friction_mult` | float | 1.5 | 1.2~2.5 | Stun 期间摩擦倍率（不瞬间停） |

### 7.3 漂移

| 参数名 | 类型 | 默认值 | 安全范围 | 影响 |
|---|---|---|---|---|
| `drift_speed_threshold` | float | 0.65 | 0.5~0.8 | 自动漂移触发速度比例（× MAX_SPEED） |
| `auto_drift_angle` | float | 0.5 rad (~29°) | 0.3~0.9 | 自动漂移触发转向角 |
| `auto_lateral_retention` | float | 0.75/f | 0.5~0.9 | 自动漂移侧向保留率 |
| `drift_turn_threshold` | float | 0.3 rad (~17°) | 0.15~0.5 | 手刹漂移触发转向角 |
| `handbrake_turn_mult` | float | 1.8 | 1.4~2.5 | 手刹转向倍率 |
| `handbrake_lateral_retention` | float | 0.92/f | 0.85~0.97 | 手刹侧向保留率 |
| `handbrake_friction_mult` | float | 1.8 | 1.3~2.5 | 手刹前进摩擦倍率 |
| `grip_lateral_retention` | float | 0.3/f | 0.1~0.5 | 抓地侧向衰减率 |
| `max_drift_angle` | float | 1.31 rad (~75°) | 1.0~1.57 (~57-90°) | 最大漂移角（防止 360° 甩尾） |

> retention 单位 "/f" = per-frame retention at 60FPS，使用 `pow(retention, dt*60)` 指数形式帧率无关。

### 7.4 冲刺/冲撞

| 参数名 | 类型 | 默认值 | 安全范围 | 影响 |
|---|---|---|---|---|
| `dash_speed` | float | 1.6 × max_speed | 1.3~2.0（代码硬 cap 2.0） | 冲刺峰值速度 |
| `dash_duration` | float | 0.35 s | 0.2~0.6 | 冲刺持续时间 |
| `dash_steer_factor` | float | 0.3 | 0.1~0.6 | 冲刺转向比例；总转向 ≤ ~15° |
| `dash_cooldown` | float | 1.2 s | 0.6~2.0 | 冲刺冷却（从按下开始计时） |
| `dash_hold_threshold_ms` | int | 180 ms | 100~300（accessibility） | hold-cancel 阈值 |
| `dash_startup_hitstop` | float | 0.03 s | 0.0~0.08 | 冲刺启动 hit-stop |
| `dash_hit_hitstop` | float | 0.04 s | 0.0~0.1 | 撞敌 hit-stop |
| `dash_wall_hitstop` | float | 0.07 s | 0.0~0.15 | 撞墙 hit-stop |
| `min_dash_speed` | float | 0.3 × max_speed | 0.1~0.5 | 静止起步冲刺最低速度 |
| `ram_damage` | float | 25（占位） | 10~60 | 撞敌基础伤害（#12 标度） |
| `ram_knockback_force` | float | 900 px/s² | 500~1500 | 撞敌击退力 |
| `ram_self_damage` | int | 0 | 0~10 | 撞墙自伤；默认 0 |
| `wall_stun_duration` | float | 0.08 s | 0.05~0.20 | 撞墙 Stun（从 0.2 缩短到 5 帧） |
| `wall_bounce_factor` | float | 0.4 | 0.2~0.7 | 撞墙反弹系数（从 0.25 提高） |
| `wall_impact_speed_threshold` | float | 0.4 × max_speed | 0.2~0.6 | 非冲刺撞墙特效阈值 |
| `input_buffer_window_ms` | int | 100 ms | 50~200 | stun/knockback 结束前 dash 缓冲窗口 |

### 7.5 外力/击退

| 参数名 | 类型 | 默认值 | 安全范围 | 影响 |
|---|---|---|---|---|
| `external_force_decay` | float | 0.82/f | 0.65~0.92 | 外力衰减率 |
| `knockback_force_threshold` | float | 500 px/s² | 200~800 | 触发 Knockback 状态的最小力 |
| `knockback_friction` | float | 5.0 s⁻¹ | 3.0~8.0 | Knockback 摩擦 |
| `stun_friction` | float | 4.2 s⁻¹（=friction × stun_friction_mult） | 3.0~8.0 | Stun 摩擦（1.5× 正常，非 8.0 瞬间停） |
| `dash_external_force_mult` | float | 0.5 | 0.2~0.8 | 冲刺中外力减半 |
| `max_external_speed_mult` | float | 3.0 | 2.0~5.0 | 外力造成超速的硬上限（× MAX_SPEED） |

### 7.6 碰撞

| 参数名 | 类型 | 默认值 | 安全范围 | 影响 |
|---|---|---|---|---|
| `push_elasticity` | float | 0.3 | 0.0~0.6 | 碰撞弹性 |
| `push_factor` | float | 0.8 | 0.5~1.2 | 推开强度 |
| `coop_push_factor` | float | 0.5 | 0.2~0.8 | 队友推开倍率 |
| `base_push_force` | float | 200 px/s² | 100~400 | 非冲刺高速撞敌击退力 |
| `push_speed_threshold` | float | 0.4 | 0.2~0.6 | 非冲刺撞敌击退触发速度比 |
| `collider_min_radius` | float | 16 px | 12~24 | 碰撞盒最小半径（防穿透） |
| `dash_substeps` | int | 3 | 2~6 | 冲刺 move_and_collide 子步数（防穿透） |

### 7.7 强化系统预留覆盖入口

升级系统（#6）可通过乘数修改以下手感参数：
- `max_speed_mult`、`accel_mult`、`dash_cooldown_mult`、`drift_potency_mult`、`dash_duration_mult`、`ram_damage_mult`、`turn_rate_mult`、`friction_mult`

---

## 8. Acceptance Criteria

### 8.1 自动化 GUT 测试（Logic/Integration，BLOCKING）

| ID | 场景 | 通过条件 |
|---|---|---|
| AC-Phys-01 | 加速度确定性 | max_speed=400、accel=1800、friction=2.8，全油门从静止加速，60FPS 下 0.5s 速度误差 < 1%，1s 速度 ≥ 90% max_speed |
| AC-Phys-02 | 摩擦停车 | max_speed 行驶松开输入，使用 IDLE_FRICTION（默认 4.0）时 1.0s ± 0.1s 内速度 < idle_speed_threshold；使用 BRAKE_FRICTION（反向输入）时 0.4s ± 0.05s 内停下 |
| AC-Phys-03 | 后退更慢 | 全油门后退稳态速度 = max_speed × reverse_speed_factor ±1% |
| AC-Phys-04 | 外力超速自然衰减 | apply_external_force 造成 speed > max_speed；不硬 clamp，1s 内速度衰减至 ≤ max_speed × 1.05；速度永远 ≤ max_speed × max_external_speed_mult |
| AC-Turn-01 | 低速转向快 | speed < 10% max_speed，垂直方向满幅 move 输入，0.4s 内 facing 完成 180° 转向 |
| AC-Turn-02 | 高速转向受限 | speed = max_speed 时 turn_rate ≤ turn_rate_min |
| AC-Turn-03 | facing 由输入驱动 | speed > 0 且 move 方向改变时，facing 朝 move 方向旋转（而非朝速度方向）；释放输入后 facing 保持最后方向 |
| AC-Drift-01 | 自动漂移触发 | speed ≥ drift_speed_threshold × max_speed 且 abs(angle_diff) ≥ auto_drift_angle → AutoDrift；条件不满足退出 |
| AC-Drift-02 | 手刹漂移加剧 | 按住 dash_ram 超过 dash_hold_threshold_ms 且 abs(angle_diff) ≥ drift_turn_threshold → HandbrakeDrift，turn_rate × handbrake_turn_mult，handbrake_lateral_retention - auto_lateral_retention ≥ 0.15 |
| AC-Drift-03 | 漂移角 cap | lateral 与 facing 夹角永远 ≤ max_drift_angle（75°） |
| AC-Drift-04 | 漂移强度无 NaN | speed = 0 时 drift_intensity = 0（不产生 NaN/inf） |
| AC-Dash-01 | 冲刺按下触发 | dash_ram just_pressed + 冷却完成 + (dot(v,facing) > 0 或 speed < min_dash_speed) → 当帧进入 DashRam，方向 = 按下时 facing |
| AC-Dash-02 | 冲刺无敌（状态） | DashRam 期间 `is_invulnerable()` 返回 true；Mock enemy 碰撞时每次调用 take_damage（去重由 Damage 决定，测试验证本系统状态） |
| AC-Dash-03 | 冲刺撞敌 | 每次撞敌调用 take_damage(ram_damage, ...dash_id=current_dash_id, action_id=current_dash_action_id)；同次冲刺撞同一敌人每次都调用 take_damage（Damage 决定是否去重）；仅首次进入 feedback 集合时播放 hit-stop+VFX |
| AC-Dash-04 | 冲刺撞墙 | DashRam 撞墙立即 exit_dash("wall_hit")，stun_time = wall_stun_duration（0.08s ±0.02s），v 沿 normal 反射 × wall_bounce_factor |
| AC-Dash-05 | 冲刺冷却从 start 计 | 按下 dash 开始冷却；dash_duration 后 dash_cooldown_left = max(0, dash_cooldown - dash_duration) |
| AC-Dash-06 | 按钮吞噬 | DashRam 期间按 dash_ram 无效果，不打断、不重新触发 |
| AC-Dash-07 | 冲刺微转向数值 | DashRam 期间 move 转向按 dash_steer_factor 生效；0.35s 持续内最大总转向 ≤ 15°（默认参数下） |
| AC-Dash-08 | 冲刺结束速度 | exit_dash 后 speed ≤ max_speed |
| AC-Dash-09 | 前向才能冲刺 | dot(v,facing) ≤ 0 且 speed ≥ min_dash_speed 时按 dash_ram 不触发 DashRam |
| AC-Dash-10 | 静止可冲刺 | speed=0、facing 明确时按 dash_ram → 进入 DashRam，初始速度 ≥ min_dash_speed |
| AC-Dash-11 | hold-cancel 转漂移 | dash 中按住 > dash_hold_threshold 且 abs(angle_diff) ≥ drift_turn_threshold → 取消冲刺转 HandbrakeDrift，invulnerable=false，当前速度保留 |
| AC-Dash-12 | 冲刺中外力减半 | DashRam 期间 external_force_accumulator 每帧 × dash_external_force_mult；dash_dir 不被外力改变 |
| AC-Dash-13 | 冲刺撞队友无硬直 | DashRam 撞队友使用 apply_coop_push，不进入 Stun、不结束冲刺 |
| AC-Stun-01 | Stun 保留 50% 控制 | Stun 期间 move 输入产生加速度 × stun_accel_mult（0.5），速度不被强制清零 |
| AC-Stun-02 | Stun 可瞄准 | Stun 下 aim 仍更新 turret_dir |
| AC-Stun-03 | Stun 时长 | Stun 0.08s（撞墙）或指定时长后退出；若 external_force_timer > 0 则转 Knockback，否则按 speed 转 Normal/Idle |
| AC-KB-01 | 击退衰减 | apply_external_force(800px/s², 200ms, triggers_knockback=true)；状态 = Knockback；t=0.5s speed < 峰值 5%（external_force_decay=0.82 下） |
| AC-KB-02 | 阈值触发 Knockback | force < knockback_force_threshold 且 triggers_knockback=true 时不进入 Knockback；force ≥ 阈值时进入 |
| AC-KB-03 | 冲刺抗打断 | DashRam 中 apply_external_force 不改变状态为 Knockback，外力减半施加，状态保持 DashRam |
| AC-Turret-01 | 炮塔瞬时 | aim 改变，下一帧 turret_dir = aim_dir（延迟 ≤ 1 帧） |
| AC-Turret-02 | 无 aim 保持 | has_aim=false 时 turret_dir = last_turret_dir |
| AC-Turret-03 | 炮塔不跟底盘转 | HandbrakeDrift 中 aim 不变，chassis 旋转时 turret_dir 世界空间不变 |
| AC-Coop-01 | 队友免伤 | DashRam 撞队友不调用 take_damage |
| AC-Coop-02 | 队友不卡冲刺 | DashRam 撞队友不触发 wall_stun、不结束冲刺 |
| AC-Coop-03 | 队友推弱 | 同质量、同 max_speed 正撞（非冲刺），队友推开位移 < 同条件撞敌人推开位移 |
| AC-Coop-04 | 碰撞双向推开 | 两单位碰撞后，双方 velocity 都改变（第二 pass 双向推开），非单方向 |
| AC-State-01 | 状态优先级 | DashRam 和 HandbrakeDrift 同时满足时状态 = DashRam（按 press 触发优先） |
| AC-State-02 | Stun 退出状态选择 | Stun 结束时：external_force_timer > 0 → Knockback；否则 speed > idle → Normal；否则 Idle |
| AC-Frust-01 | 零输入停车 | AutoDrift 中松开所有输入，~1.5s 内 speed < idle_speed_threshold |
| AC-Frust-02 | 沿墙滑动 | 30°/45°/60°/90° 角度以 max_speed 撞墙，2s 内沿墙位移 > 0，speed ≥ 0（不卡死、不反向穿透） |
| AC-Frust-03 | 擦墙不硬直 | Normal/AutoDrift/HandbrakeDrift 状态小角度（<30°）擦墙不进入 Stun |
| AC-Frust-04 | 快速连点 dash | 按下 dash → 进入 DashRam → 冷却期间按 dash 5 次 → 不重新触发，不提前结束 |
| AC-API-01 | 外力接口健壮性 | apply_external_force(Vector2.ZERO, ...) 立即返回不崩溃不改变速度；force < 0 被 clamp 到 0；m=0 使用 clamp 后的 [0.5,3.0] 范围值不除零 |
| AC-State-03 | Stun 不转Knockback | Stun 结束时即使 external_force_timer > 0 也进入 Normal/Idle 状态（不自动转入Knockback剥夺控制），残留外力自然衰减 |
| AC-Dash-15 | 微转向不取消冲刺 | Dash期间转向输入magnitude < 0.7（轻推摇杆微修正）时，不触发hold-cancel转漂移，冲刺正常完成 |
| AC-Drift-05 | 漂移角cap正确 | lateral_angle = 80° / 89° / 90° 时，侧向速度被缩减而非放大（修复原公式反向问题） |
| AC-API-02 | 质量 clamp | Config 设置 mass=0 或 mass=10 → 运行时 mass clamp 至 [0.5, 3.0]，不崩溃 |
| AC-API-03 | 状态转换信号 | 每次状态切换 emit state_changed(old, new)；dash_started/dash_ended/drift_started/drift_ended/stun_started 等信号在正确时机触发 |
| AC-Det-01 | 帧率无关 | 同一 move/aim 序列 dt=1/30 vs dt=1/60 vs dt=1/144 模拟 1s，最终位置差 < 2% |
| AC-Buf-01 | 输入缓冲 | Stun 结束前 80ms（在 buffer_window 内）按 dash_ram；Stun 结束当帧自动触发 DashRam |
| AC-Dash-14 | 冲刺不穿透 | dash_speed=2.0×max_speed（上限），collider=32px 直径，墙=8px 厚；冲刺撞墙不穿越（子步或 Area2D 防护生效） |

### 8.2 手动手感验证（Visual/Feel，ADVISORY，需设计师签核）

| ID | 场景 | 可测量代理 |
|---|---|---|
| AC-Feel-01 | 重量感-加速 | 0→max_speed 时间 0.28s ±0.05s；松开 max_speed→0 coast 时间 0.45s ±0.10s；设计师签核 |
| AC-Feel-02 | 重量感-刹车 | 反向输入急停时间 ~0.2s；设计师签核 |
| AC-Feel-03 | 漂移爽感 | 高速过弯自动漂移有甩尾+烟尘，不失控；手刹可过 90° 急弯；设计师签核 |
| AC-Feel-04 | 漂移反向瞄准 | 90° 手刹漂移中右摇杆锁身后目标，开炮命中——"漂移炮神"幻想成立；设计师签核 |
| AC-Feel-05 | 冲刺响应 | dash_ram 按下到速度变化 ≤ 1 帧；hit-stop 0.03s 有冲击但不拖；撞墙弹回不卡死；设计师签核 |
| AC-Feel-06 | 冲刺节奏 | 冷却 1.2s（从按下算）让冲刺成为节奏工具，不是无脑位移；设计师签核 |
| AC-Feel-07 | 不卡队友 | 双人不卡死、不挤出地图，挤在一起能滑开；冲刺互撞双方不受伤；设计师签核 |
| AC-Feel-08 | 模拟输入 | 轻推摇杆慢速精确（magnitude 0.2 时速度 ~20% max_speed ±5%），推到底满速，区间连续不跳档；设计师签核 |
| AC-Feel-09 | Stun 不剥夺控制 | 撞墙 stun 期间可微转向，恢复时无"突然拿回控制"的突兀感；0.08s 足够短暂不会等死；设计师签核 |
| AC-Feel-10 | 新玩家即爽 | 不看教程 30s 内可完成：按方向冲、开炮看到爆炸、撞飞敌人；设计师签核 |

### 8.3 实现完成条件

- [ ] 8.1 所有自动化测试（AC-Phys-01 ~ AC-Dash-14）GUT headless 稳定通过
- [ ] `TankMovement` 类（继承 Node 或 Component，见 ADR-0009）使用 `CharacterBody2D` + `self.velocity`；`physics_material_override.friction=0, bounce=0`
- [ ] 节点层级正确：chassis_pivot 旋转底盘视觉；turret_pivot 设 global_rotation 不继承 chassis
- [ ] 实现公开方法：`apply_external_force()`、`get_state()`、`get_speed()`、`get_facing()`、`get_turret_dir()`、`is_invulnerable()`、`get_dash_cooldown_ratio()`、`get_drift_intensity()`
- [ ] 发射所有 §3.3 列出的状态转换信号
- [ ] 所有 Tuning Knobs 通过 Config 资源加载，无硬编码数值；Config clamp 强制 mass ∈ [0.5, 3.0]、dash_speed ≤ 2.0×max_speed
- [ ] 编辑器中 Tuning Knobs 热重载生效
- [ ] 冲刺使用 ≥3 子步 move_and_collide 或附加 dash_hitbox Area2D，防止穿透
- [ ] 推开力在第二 pass（所有单位 move_and_slide 后）统一结算，下帧生效
- [ ] 测试场景（placeholder 方块坦克）可运行，手柄/键盘完整操控
- [ ] 冲刺/漂移/撞墙/撞敌/被击退/Stun 有占位音效和 VFX hook（最终资产 #23/#24 替换）
- [ ] AC-Feel-01~10 设计师签核
