---
status: reverse-documented
source: src/gameplay/tank/
date: 2026-08-21
verified-by: LeoZhang
---

# Tank Entity (玩家坦克实体) — System #1

> **Note**: 本文档由现有实现反推生成(reverse-documented),记录垂直切片中玩家
> 坦克实体的节点装配、组件集成与已验证数值。**移动数学(加速度/刹车/转向/
> 外力)见已 Approved 的 `tank-movement.md`,本文档不重复。** 切片只实现了移动
> GDD 七态中的三态,其余状态在本文档标注为 MVP 待做。
> ADR-0009 冻结了组件契约;Godot 4.6 俯视角配置修正见 memory
> (godot46-characterbody2d-topdown)。

## 1. Overview

玩家坦克是单局中玩家操控的实体:一辆蓝色重装坦克,车体朝移动方向转、炮塔
独立朝瞄准方向转,挂载主炮、Duang 弹反、充能激光、伤害四个组件,共享同一组
移动/生命/资源。它是核心闭环的载体——移动走位、主炮输出、Duang 弹反攒能、
激光清场。

- 根节点 `Tank`(CharacterBody2D,**不旋转**):`collision_layer=1`、`collision_mask=5`。
- 子节点:`chassis_pivot`(车体,朝行进方向)、`turret_pivot`(炮塔,全局朝瞄准,
  **不是车体子节点**)、CollisionShape2D(半径 22)、四个组件。

## 2. Player Fantasy

驾驶一辆沉重但响应灵敏的蓝色坦克:车体带着惯性甩向行进方向,炮塔却始终锁向
你鼠标指的敌人,可以一边倒车一边向侧面开火。中弹时被震退、屏幕抖动;攒满
能量后一发激光扫穿敌阵。它"重"在惯性和击退反馈,但"灵"在炮塔独立瞄准和
即时转向。

## 3. Detailed Rules

### 3.1 节点结构(TR-move-002)

```
Tank (CharacterBody2D, root, never rotates; layer=1 mask=5)
├── chassis_pivot (Node2D) — 朝行进方向 lerp 旋转
│   └── ChassisSprite (Sprite2D, tankBody_blue.png, +90° rotation, NEAREST)
├── turret_pivot (Node2D) — global_rotation 朝瞄准,与车体平级
│   └── TurretSprite (Sprite2D, tankBlue_barrel1.png, pos (19,0), +90°)
├── CollisionShape2D (CircleShape2D radius 22)
├── DamageableComponent2D (Node, max_health 100)
├── MainWeapon (Node)
├── DuangParryComponent (Node2D)
└── LaserWeaponComponent (Node2D)
```

- 炮塔与车体平级(不挂在 chassis 下),所以车体旋转不带走炮塔瞄准。
- 两张 Kenney 精灵 +90° 旋转(素材尖端朝上,见 licensed-visual-asset 约定)。

### 3.2 移动实现状态(对照 tank-movement.md)

移动 GDD 定义七态,切片实现子集:

| 状态 | GDD | 代码 | 说明 |
|---|---|---|---|
| IDLE | ✓ | ✓ | 无输入且速度极低 |
| NORMAL | ✓ | ✓ | 有输入,加速到 max_speed |
| KNOCKBACK | ✓ | ✓ | 外力 triggers_knockback 且 ≥阈值;失控,摩擦减速 |
| STUN | ✓ | enum 占位 | 未实现(MVP) |
| DASH_RAM | ✓ | enum 占位 | 未实现;is_invulnerable() 已预留(DASH_RAM 时 true) |
| HANDBRAKE_DRIFT | ✓ | enum 占位 | 未实现 |
| AUTO_DRIFT | ✓ | enum 占位 | 未实现;drift_intensity 已计算(侧向 cross)供 VFX |

- `step_movement(move_input, aim_dir, delta)` 是纯函数(可单测,不依赖物理服):
  归一化输入 → NORMAL/IDLE 速度积分 → 车体朝速度方向 lerp → 炮塔朝 aim →
  发布状态。
- `_physics_process` 读 InputReader 帧(移动向量 + 世界瞄准方向),调 step_movement
  + integrate_external_forces,再 move_and_slide。
- 外力 `apply_external_force(dir, force, duration_ms, source, triggers_knockback)`:
  力除以 mass 累加为加速度,持续 duration_ms;DASH_RAM 时力减半;达阈值且请求
  knockback 才进入 KNOCKBACK。
- Godot 4.6 俯视角:`MOTION_MODE_FLOATING` + `floor_stop_on_slope=false`。
  (ADR-0009 代码片段里的 stop_on_slope/physics_material_override 在 4.6 不存在,
  已修正。)

### 3.3 组件契约

- **DamageableComponent2D**:max_health=100;`entity_died` → `on_death()`(发
  CombatEventBus.player_lifecycle_changed,DIED=2);提供 take_damage 受击点。
- **MainWeapon**:见 weapons-system.md;父节点 Tank,读 velocity(继承速度)、
  turret_dir(兜底瞄准)、get_player_index()。
- **DuangParryComponent**:弹反判定,读炮塔/车体位置;成功反射子弹(ADR-0012)。
- **LaserWeaponComponent**:充能激光,满能释放(#3 charged-weapon.md)。
- 公共契约:get_player_index() 返回 player_slot(=0 玩家);on_death() 鸭子类型;
  is_invulnerable()、get_max_speed()、get_mass()、apply_external_force()。

### 3.4 受击与击退路径(玩家侧)

玩家 Tank 被命中时,击退有**两条叠加路径**(都调 `apply_external_force`):

1. **Damageable 自动击退**(DamageableComponent2D `_apply_knockback`):
   `force = final_damage * knockback_per_damage(20) * player_knockback_mult(0.5)`,
   持续 `knockback_duration_ms=100`,但 **`triggers_knockback=false`**——只累加小幅度
   外力,不锁状态、不打断输入。例:主炮级 18 伤 → 180 px/s² 加速度,持续 0.1s。
2. **Arena 手动击退**(Arena `_on_damage_taken`):对玩家额外施加
   `KNOCKBACK_FORCE_HIT=2200`,持续 `KNOCKBACK_DURATION_MS=100`,
   **`triggers_knockback=true`**——这是真正进入 KNOCKBACK 状态、锁住玩家输入的
   那一击(2200 ≥ knockback_force_threshold 200)。Duang 弹反格挡
   (`DUANG_COUNTER`)与冲刺无敌(`DASH_INVULN`)的命中不施加此击退。

两路外力矢量叠加到同一 `_external_force`;`_external_timer` 取各路持续时间最大值。
多个爆炸/命中同时命中时外力线性叠加、无硬上限(GDD 的 MAX_EXTERNAL_SPEED_MULT
3× 上限尚未实现,见 Follow-up)。玩家 KNOCKBACK 期间以 brake 摩擦自然减速,计时
归零回 IDLE。

> **与敌人击退的差异**:玩家用上述 force/mass 持续加速度模型;敌人用
> `velocity += dir*force*0.02` 瞬时冲量且忽略 duration_ms(见 enemies-system.md
> §4)。同一 `apply_external_force` 签名两边语义不同,是已知的跨系统差异。

## 4. Formulas

移动数学见 tank-movement.md。本实体相关的派生量:

- `speed = velocity.length()`(发布给引擎音效/VFX 归一化)。
- `drift_intensity = |velocity.cross(facing)| / max(speed, 0.001)`(侧向速度比,
  0 = 直行;当前无漂移逻辑,仅供 VFX 预读)。
- 炮塔角度:`turret.global_rotation = aim_dir.angle()`(全局,不继承车体)。
- 车体角度:`chassis.rotation = lerp_angle(cur, velocity.angle(),
  clamp(body_turn_rate * delta, 0, 1))`,仅当 `speed > body_turn_min_speed`。

## 5. Edge Cases

- **配置缺失**:push_warning + new 默认 TankMovementConfig,坦克仍可调(不全停)。
- **无输入帧**:InputReader.get_frame 返回 null 时用零向量移动 + 当前 turret_dir 瞄准。
- **瞄准零向量**:turret_dir 保持上一帧方向,不抖动。
- **击退中**:玩家输入无效(NORMAL 分支被 KNOCKBACK 分支跳过),摩擦仍减速;
  外力计时归零后自动回 IDLE。
- **对角线移动**:输入向量长度 clamp 到单位圆,对角线不超过 max_speed。
- **外力超速**:代码不硬 clamp(按摩擦自然衰减);GDD 的 MAX_EXTERNAL_SPEED_MULT
  3× 上限尚未实现(MVP)。
- **死亡**:on_death 只发生命周期信号;Arena 负责播死亡 VFX/结算(坦克本身不
  立即 free)。
- **炮塔与车体旋转分离**:炮塔 global_rotation 不受车体 lerp 影响,倒车侧射可行。

## 6. Dependencies

- **TankMovementConfig / ConfigCatalog**:`tank_movement` 键,数值数据驱动。
- **InputReader #25**:每帧 PlayerInputFrame(move、aim_direction、has_aim)。
- **CombatEventBus / ADR-0004**:player_lifecycle_changed 信号。
- **DamageableComponent2D #12**(挂载子节点)。
- **MainWeapon #2、DuangParryComponent #4、LaserWeaponComponent #3**(挂载子节点)。
- **Resources #13**:player_slot 用于能量/连击归属。
- 被 Arena、Camera(跟随)、VFX(履带/速度)、Audio(引擎音)引用。

## 7. Tuning Knobs(当前值,切片已实机验证)

| 参数 | 值 | 说明 |
|---|---|---|
| max_speed | 460 | px/s |
| acceleration | 1500 | px/s²(有输入) |
| brake | 1200 | px/s²(无输入减速) |
| body_turn_rate | 10 | 车体转向 lerp 率 |
| body_turn_min_speed | 40 | px/s,低于此速车体不转 |
| mass | 1.0 | 外力除算 |
| body_radius | 22 | px(碰撞圆) |
| knockback_force_threshold | 200 | 外力≥此值且请求才进入击退 |
| max_health | 100 | DamageableComponent2D |

数值在 `config/tank_movement.tres` + 场景 max_health。敌弹 12-14 伤,贴脸爆炸
50;主炮 18 伤。玩家 100 HP 可吃多枪,贴脸两炸死。

## 8. Acceptance Criteria

- [ ] **(Logic)** `chassis_pivot.rotation` 以 `lerp_angle` 朝 `velocity.angle()`
  插值,因子 = `clamp(body_turn_rate(10)*delta,0,1)`,仅当 `speed > body_turn_min_speed(40)`
- [ ] **(Logic)** `turret_pivot.global_rotation = aim_dir.angle()`,为全局角度、
  不继承车体旋转;车体旋转 ±90° 时炮塔角度不变(倒车侧射场景)
- [ ] **(Logic)** 有输入时速度 move_toward `input*max_speed(460)`,无输入时以
  brake(1200)减速;输入向量长度 clamp 到 1,对角线速度不超过 460
- [ ] **(Logic)** 受到 force≥knockback_force_threshold(200)且 triggers_knockback=true
  的外力 → 当帧进入 KNOCKBACK;KNOCKBACK 期间移动输入不叠加加速度,以 brake 摩擦
  衰减;`_external_timer` 归零后切回 IDLE(≤1s 可恢复可控)
- [ ] **(Logic)** 加入 "player" 组;`get_player_index()` 返回 player_slot(=0)
- [ ] **(Integration)** Tank 节点树含 MainWeapon、DuangParryComponent、
  LaserWeaponComponent、DamageableComponent2D 四个子组件;走一遍"移动侧射 +
  Duang 弹反 + 激光"伤害/能量/action_id 归属正确
- [ ] **(Logic)** DamageableComponent2D `max_health=100`;受到 ≥100 伤害时
  `on_death()` 发射 `CombatEventBus.player_lifecycle_changed(slot, DIED=2)` 且幂等
- [ ] **(Config/Code)** 场景/代码中 `motion_mode = MOTION_MODE_FLOATING`(枚举值 1);
  无 `move_and_slide_with_snap`/`is_on_floor()` 等斜坡逻辑;`floor_stop_on_slope=false`
  为 4.6 合法属性(引擎实测存在)
- [ ] **(Logic)** `tank_movement.tres` 的 `validate()` 返回空字符串;移动数值无硬编码
- [ ] **(Logic)** `step_movement(move_input, aim_dir, delta)` 为纯函数(不读全局、
  不依赖物理服,输入→输出确定),可在 GUT 中单测
- [ ] **(CI 门禁)** GUT 退出码 0;headless arena smoke 300 帧无 crash

> 本 AC 列表仅覆盖切片已实现的 IDLE/NORMAL/KNOCKBACK 三态;STUN/DASH_RAM/
> HANDBRAKE_DRIFT/AUTO_DRIFT 见 Follow-up。

## Follow-up(MVP,不在切片)

- 实现 STUN / DASH_RAM / HANDBRAKE_DRIFT / AUTO_DRIFT 四态(见 tank-movement.md)。
- MAX_EXTERNAL_SPEED_MULT 3× 超速硬上限。
- 冲刺无敌窗(DASH_RAM 已在 is_invulnerable() 预留)。
- 漂移特效接入(drift_intensity 已算,VFX 待消费)。
- ADR-0009 代码片段中的 3.x 旧属性名(`stop_on_slope`、`physics_material_override`)
  在 4.6 不存在,代码已改用 `MOTION_MODE_FLOATING` + `floor_stop_on_slope=false`
  (后者经 Godot 4.6.3 控制台实测为合法属性);ADR 文档侧待同步。
- 统一玩家与敌人的击退模型(见 enemies-system.md §4);补 MAX_EXTERNAL_SPEED_MULT
  3× 上限与多爆炸叠加封顶。
