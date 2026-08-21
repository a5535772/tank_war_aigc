---
status: reverse-documented
source: src/gameplay/enemies/
date: 2026-08-21
verified-by: LeoZhang
---

# Enemies System (敌人系统) — System #11

> **Note**: 本文档由现有实现反推生成(reverse-documented),忠实记录垂直切片中
> 三种敌人的行为与已验证的数值。只覆盖当前 3 种敌人;精英/Boss/空中单位等
> 扩展留待 MVP,不在本文档预设框架。
> 实现:RedTurret / EnemyTank / Bomber,数值在 config/*.tres,接入见 Arena。

## 1. Overview

敌人系统是玩家在单局遭遇的威胁单位集合。垂直切片实现三种行为与视觉均可
一秒区分的敌人,覆盖"远程阵地 / 机动压制 / 近战自爆"三角,共同喂养核心
闭环——它们既是威胁,也是 Duang 弹反的弹药和爆炸资源的引爆源。

| 敌人 | 节点类型 | 行为 | 威胁定位 |
|---|---|---|---|
| RedTurret 红炮塔 | StaticBody2D | 固定、慢瞄、定时射可弹反红弹 | 阵地火力 |
| EnemyTank 红坦克 | CharacterBody2D | 巡逻→视野追击、保持距离射击 | 机动压制 |
| Bomber 自爆车 | CharacterBody2D | 无枪、全速冲撞、接触/死亡自爆 | 追击+爆炸 |

## 2. Player Fantasy

冲入战场时,玩家面对的是一支有层次的敌军:炮塔钉在原地提供持续火线逼你
走位,红坦克压上逼你不能站桩,自爆车疯了一样追你逼你保持移动——而这三种
威胁都能被玩家反过来利用:子弹可弹反,自爆车可风筝进油桶阵/敌群,点爆后
连锁清场。敌人越密集,玩家反打资源越丰厚。

## 3. Detailed Rules

### 3.1 敌人共享契约(正式接口)

所有敌人必须满足以下契约,Arena 与 WaveManager 据此统一接线:

- 加入 `"enemy"` group(供波次/范围查询);玩家在 `"player"` group。
- `get_player_index() -> int` 返回 **-1**(非玩家),使友军火力规则不生效、
  敌弹可被 Duang 弹反、可命中玩家。
- 信号 `died(enemy)`:死亡时发射一次,传自身。Arena 据此记账+推进波次。
- 可选信号 `fired(muzzle: Vector2)`:开火时发射炮口世界坐标,Arena 接敌炮 SFX。
- 拥有 `DamageableComponent2D` 子节点,`entity_died` 接自身 `on_death()`。
- `on_death()`:幂等(`_dead` 守卫),置 DEAD、emit died、queue_free。
- `test_set_config(config)`:测试缝,注入配置并同步 max_health。
- 可选 `apply_external_force(dir, force, duration_ms, source, triggers_knockback)`:
  击退兼容,实现为瞬时速度冲量(见 Formulas)。
- 子弹统一 `instigator_player_id = -1`、`shots_parriable` 由配置控制
  (当前三种均为 true,即可被 Duang 弹反;未来紫弹重敌设 false)。

### 3.2 RedTurret(红炮塔)

- StaticBody2D,不可移动。
- `_ready`:从 ConfigCatalog 读 `turret_enemy`;首发计时随机错开
  (`randf_range(0.4, fire_interval)`),避免集群同帧开火。
- 每物理帧:获取第一个 player 为目标;以 `aim_rate` 慢速 lerp 炮管角度指向
  目标;`_fire_timer` 倒计时,到 0 射一弹并重置。
- 无目标时停在当前角度(不扫射)。
- 子弹从炮口(车体半径 + 8px)生成,加入当前场景。

### 3.3 EnemyTank(红坦克)

三态状态机 `enum State { PATROL, CHASE, DEAD }`:

- **PATROL(巡逻)**:
  - 沿随机航向以 `move_speed * 0.55` 巡航;每 `patrol_change_interval`(或
    撞墙时)换一个随机航向。
  - 撞墙:取碰撞法线,航向折为法线角度 ±0.6 随机,速度 bounce × 0.3。
  - 每帧检测:目标在 `detection_range` 内 **且** LOS 射线无阻挡 → CHASE。
  - 炮管在 PATROL 下缓慢匀速横扫(`_aim += delta * 0.4`),看起来"活着"。
- **CHASE(追击)**:
  - 目标无效 → 回 PATROL。
  - 朝玩家方向以 `move_speed` 逼近;距离 < 180px 时目标速度 ×0.2(保持
    standoff,不碾上玩家)。
  - 距离 > `detection_range * 1.2` 或失去 LOS:累计 `_lost_sight_timer`,
    达到 `lost_target_timeout`(2.5s)回 PATROL;否则保持。
  - 有 LOS 时按 `fire_interval` 射弹。
- **DEAD**:停所有行为,等 queue_free。
- CharacterBody2D 使用 `MOTION_MODE_FLOATING` + `floor_stop_on_slope=false`
  (与玩家 Tank 一致的俯视角配置,Godot 4.6 无斜坡逻辑)。

### 3.4 Bomber(自爆车)

详见 `design/gdd/bomber-enemy.md`(独立亚型 GDD)。要点:

- CharacterBody2D,只有 CHASE→DEAD 两态;无枪、无巡逻、无视野判定
  ("一直吵着追你")。
- 出生即锁定第一个 player,直线冲撞;撞墙沿墙 slide。
- 车顶挂 `ExplosiveComponent`(自动加入 `explosives` 组),可被玩家子弹/激光/
  其他爆炸连锁。
- 两种引爆(均经 `_exploded` 守卫,只触发一次):
  1. **被打死**:`on_death` reparent 炸药桶到父节点(保留世界坐标)后调
     `trigger_explosion`,车本体销毁,桶继续走 fuse-walk 连锁。
  2. **撞玩家**:`move_and_slide` 后检测碰撞体是否在 `player` 组,是则自爆。
- 撞击伤害即爆炸中心伤害(F-7 内圈),不另加 RAM 伤害。
- **引信时序(重要,实现真实行为)**:撞击/被打死触发的不是瞬爆,而是
  `trigger_explosion` → ExplosionSystem 点燃 → `fuse_warn_sec=0.22s` 引信后才
  施加伤害(配置在 `explosions.tres`)。引信期间地面画收缩预警环。这意味着
  460 px/s 的玩家理论上可在 0.22s 内位移 ~101px,从 120px 爆炸半径的中心圈
  (F-7 内圈 96px)撤出。即"贴脸撞"不是零距离瞬死,而是一个极短的极限闪避窗。
- **警告脉冲**:距离 < `warn_distance` 时车身红色 modulate 脉冲,越近频率
  越高(6→18Hz)、越亮。关键辨识与防撞反馈。
- 车体冲撞不是子弹,**不触发 Duang 弹反**。

## 4. Formulas

- 角度插值(三种共用):`aim = aim + wrapf(desired - aim, -PI, PI) * clamp(rate * delta, 0, 1)`
- 速度逼近:`velocity = velocity.move_toward(target_vel, acceleration * delta)`
- 红坦克巡逻目标速度:`target_vel = heading * move_speed * 0.55`
- 红坦克追击 standoff:`target_speed = move_speed * (dist < 180 ? 0.2 : 1.0)`
- 外部击退冲量(敌人侧):`velocity += direction.normalized() * force * 0.02`
  (即时一次性速度增量,被后续 `move_toward(target_vel)` 自然衰减;`duration_ms`
  参数在签名中存在但**敌人侧忽略**)。
  - **跨系统契约差异(decision-of-record)**:敌人用瞬时冲量(force×0.02),
    玩家 Tank 用持续加速度(`_external_force += dir*force/mass`,在 duration_ms
    内每帧积分,见 tank-system.md §3.2)。同一 `apply_external_force` 签名两边
    语义不同、量级差一个数量级——主炮 18 伤命中敌人约 7 px/s 瞬时增量,被
    600-900 px/s² 的加速度立刻吃掉,**敌人被命中几乎无可见位移**。统一为一套
    模型是 MVP 议题(见 Follow-up)。
- 爆冲车脉冲:
  - `closeness = 1 - clamp(dist / warn_distance, 0, 1)`
  - `freq = lerp(6, 18, closeness)`
  - `pulse = 0.5 + 0.5 * sin(ticks_ms * 0.001 * freq)`
  - 车身 `modulate = Color(lerp(1,1.6,closeness*pulse), lerp(1,0.4,...), lerp(1,0.4,...))`
- LOS 射线:`PhysicsRayQueryParameters2D.create(self, target, LOS_MASK=0x4, [self])`,
  mask bit 2 = **墙/敌人**阻挡视线;结果为空即有视线。
  - **油桶不阻挡视线**:ExplosiveComponent 是纯 Node2D,无碰撞体/碰撞层,
    射线可穿过油桶(已知限制)。是否给油桶加 LOS 碰撞体是 MVP 议题。
  - 敌人自身也在 layer 4,因此集群时后排敌人会被前排敌人挡住视线(见 §5)。
- 子弹炮口:`muzzle = pos + dir * (body_radius + muzzle_offset)`,offset 炮台 8 / 坦克 10。
- 波次总数:`total = turret_count + tank_count + bomber_count`(WaveDefinition)。
- **光敏提示**:贴脸时脉冲频率达 18Hz,接近闪烁敏感区(10-20Hz)。当前为局部
  小车身高亮、持续时间短,风险低;MVP 建议把频率上限封顶在 ~13Hz,或在无障碍
  设置中提供"减少闪烁"开关。

## 5. Edge Cases

- **无玩家/玩家已死亡**:目标为 null;炮塔停瞄不射;红坦克留在 PATROL 巡航;
  爆冲车停下(调用 move_and_slide 但无目标速度),不崩溃。
- **首发错开**:每个敌人 `fire_timer` 初始随机,避免集群同帧开火的帧尖峰。
- **红坦克失去视线**:不立即脱战,等 2.5s 才回巡逻(给玩家短暂卡位窗口)。
- **红坦克目标在追击途中失效**:立即回 PATROL。
- **爆冲车被爆炸秒杀**:走正常死亡路径 → 自爆(其炸药桶本就是爆炸源之一)。
- **爆冲车同一帧多次碰撞 / 死亡与接触同帧**:`_exploded` + `_dead` 双守卫保证
  只引爆一次、died 只发一次。
- **reparent 时序**:炸药桶先 reparent 到父节点并写回世界坐标,再
  trigger_explosion,防止车 queue_free 连带销毁连锁中的桶。
- **配置缺失**:`ConfigCatalog.get_typed` 返回 null 时 push_warning 并 new 默认
  配置,不崩溃(调参期容错)。
- **击退期间行为**:冲量叠加到 velocity,下一帧 move_toward 目标速度自然吃掉,
  不打断状态机。
- **Bomber 无寻路(已知限制)**:只做直线追击 + move_and_slide 沿凸形障碍滑动。
  U 型墙/只有一个入口的房间等凹形障碍会把它永久卡在墙另一侧(顶墙来回 slide)。
  切片关卡为开阔/半开阔矩形掩体布局,不暴露此问题;加复杂关卡前需寻路或明确
  关卡设计约束。
- **红坦克失视后"穿墙透视"(已知限制)**:CHASE 态失去 LOS 的 2.5s 宽限期内,
  仍朝 `target.global_position`(玩家**当前**坐标,非最后可见位置)逼近但不开火,
  等于穿墙知道玩家在哪。MVP 应改为存 last_seen_position 做"最后已知位置搜索"。
- **敌人互挡 LOS**:敌人自身在 layer 4 上,集群时后排被前排挡住射线,可能只有
  前排能进入 CHASE/开火(第 3 波 20 敌人扎堆时实际有效火力打折)。
- **红炮塔无 LOS 判定**:炮塔不做视线检测,隔着墙也会按间隔开火并把炮管指向
  玩家(穿墙瞄准),子弹全打在墙上。这是当前实现,是否加 LOS 是 MVP 议题。

## 6. Dependencies

- **DamageableComponent2D + DamageEvent**(生命/伤害,ADR-0008):所有敌人挂载。
- **ExplosiveComponent + ExplosionSystem**(连锁爆炸,ADR-0013):Bomber;
  红炮塔/红坦克被爆炸伤害命中时也经由 Damageable 结算。
- **Bullet**(weapons/bullet.tscn):红炮塔/红坦克发射;子弹 `configure(...)` 契约。
- **CombatEventBus**:`allocate_action_id()` 为每发敌弹分配 action_id。
- **WaveDefinition / WaveManager**:波次用 turret/tank/bomber_count 声明,
  Arena 的 `_on_spawn_requested` 按类型实例化。
- **Arena**:实例化敌人、接 died/fired 信号做记账与 VFX/SFX、第 3 波桶阵。
- **ConfigCatalog + BaseConfig**:`turret_enemy` / `enemy_tank` / `bomber` 三个
  配置键,在 catalog_manifest.tres 注册。

## 7. Tuning Knobs(当前值,切片已实机验证)

| 参数 | RedTurret | EnemyTank | Bomber | 说明 |
|---|---|---|---|---|
| max_health | 40 | 60 | 30 | 玩家主炮 18 伤:3/4/2 发 |
| move_speed | — | 180 | 260 | px/s;轰炸机比坦克快、比玩家慢可风筝 |
| acceleration | — | 600 | 900 | px/s² |
| body_turn_rate | — | 4.0 | 6.0 | 车体转向 lerp 率 |
| fire_interval | 1.9 | 1.6 | — | s |
| bullet_speed | 340 | 360 | — | px/s |
| bullet_damage | 14 | 12 | — | 贴脸 2 发疼于主炮 |
| bullet_lifetime | 3.0 | 3.0 | — | s |
| aim_rate | 1.6 | 2.0 | — | 炮管转向 lerp 率 |
| body_radius | 24 | 22 | 22 | px(碰撞/炮口) |
| detection_range | — | 600 | — | px(含 LOS) |
| lost_target_timeout | — | 2.5 | — | s |
| patrol_change_interval | — | 3.0 | — | s |
| warn_distance | — | — | 280 | px 脉冲警告 |
| shots_parriable | true | true | (无枪) | 未来紫弹重敌设 false |

所有数值在 `config/{turret_enemy,enemy_tank,bomber}.tres`,代码无硬编码。
爆炸半径/伤害复用 `config/explosions.tres`(半径 120 / 中心 50 / F-7)。
波次组合在 Arena `_build_waves()`(原型期内联,稳定后移 .tres)。

## 8. Acceptance Criteria

> 本列表覆盖切片已实装的三种敌人行为。属性类(节点类型/配置值/信号)可在 GUT
> 中断言;视觉/手感类为走查或截图项。

- [ ] **(Logic)** 三敌节点类型不同:RedTurret=StaticBody2D;EnemyTank、Bomber=
  CharacterBody2D;Bomber 无开火方法/无 PATROL 枚举;三敌精灵/造型不同(截图走查)
- [ ] **(Logic)** 红炮塔固定不动;`aim_rate=1.6` 插值炮管;每 `fire_interval=1.9s`
  (±1 物理帧)射一弹;首发时间落在 `[0.4, 1.9]s` 内(100 次实例化统计 min≥0.4);
  `shots_parriable=true`
- [ ] **(Logic)** 红坦克 PATROL↔CHASE 转换可判定:(a) 距离≤600 且 LOS 无挡→
  当帧进 CHASE;(b) 距离>720(600×1.2)或连续 2.5s 无 LOS→回 PATROL;
  (c) PATROL 炮管以 0.4 rad/s 横扫
- [ ] **(Logic)** 红坦克 CHASE 时距离<180px 目标速度=move_speed×0.2(36px/s),
  ≥180px=move_speed(180px/s);配置值可断言
- [ ] **(Logic)** Bomber 初始状态=CHASE、无 fire_interval 字段、无 PATROL 枚举;
  被打死与撞玩家各经 `_exploded` 守卫触发恰好一次(同帧死亡+碰撞也只一次)
- [ ] **(Logic/Integration)** Bomber 死亡时炸药桶 reparent 到父节点后,
  `trigger_explosion` 被调用且连锁不被车体 queue_free 中断;撞击/击杀经
  `fuse_warn_sec=0.22s` 引信后施加伤害(非零帧瞬爆)
- [ ] **(Logic)** 三敌 `get_player_index()` 返回 -1;发射的子弹
  `instigator_player_id=-1`;RedTurret/EnemyTank 的子弹 `shots_parriable=true`,
  可被 Duang `reflect()` 反射(反射后 parriable=false、阵营改为弹反者)
- [ ] **(Logic)** `on_death()` 幂等:重复调用仅发射一次 `died` 信号(`_dead` 守卫)
- [ ] **(Logic)** Bomber 距离<280px 时 modulate 脉冲频率在 [6,18]Hz 区间随距离上升
- [ ] **(Logic)** 每个 config 资源 `validate()` 返回空字符串;敌人源文件无 gameplay
  数值字面量(代码审计)
- [ ] **(Integration)** 场景中无 `player` 组成员时,headless 运行 60s(3600 帧)
  无报错、无 null 引用异常:炮塔停瞄不射、红坦克保持 PATROL、Bomber 速度为零向量
- [ ] **(CI 门禁)** GUT 退出码 0(含 bomber/enemy_tank;**RedTurret 独立单测
  为 BLOCKING 测试债,见 Follow-up**);headless arena smoke 300 帧无 crash

## Follow-up(MVP,不在本文档设计)

- 精英/Boss 亚型(多向射击 / 不可弹反紫弹 / 高血量)——新增 shots_parriable=false 的先例。
- 飞机空中单位(记忆中飞机图预留空中 Boss)。
- 敌人从内联 `_build_waves()` 迁移到 .tres 波次数据。
- 红炮塔缺独立单测(当前仅 bomber/enemy_tank 有)。
- 击退 `duration_ms` 当前未使用,如需持续击退再实现。
- 刷怪规约缺失:出生无敌/出生保护、屏幕外生成、同点占位检测、出生特效/预警均
  未定义(切片靠手工摆放的 spawn point,放大到多关卡前需补)。
- 抽公共敌人基类(EnemyBase)收口鸭子类型契约,消除三文件重复的
  `_acquire_target`/`_lerp_angle`/`get_player_index`/config 接线/`on_death`。
- 碰撞层矩阵 ADR:消灭 LOS_MASK=0x4 等魔法数,文档化所有实体的 layer/mask。
