---
status: reverse-documented
source: src/gameplay/weapons/
date: 2026-08-21
verified-by: LeoZhang
---

# Primary Weapon (主武器系统) — System #2

> **Note**: 本文档由现有实现反推生成,记录垂直切片中主炮(MainWeapon)与
> 直射弹(Bullet)的行为与已验证数值。充能激光(#3 charged-weapon.md,已
> Approved)与 Duang 弹反(ADR-0012)是独立系统,本文档只定义它们与主炮的接缝。

## 1. Overview

主武器是玩家的恒压基线火力:一把无限再生弹匣的坦克主炮,以短冷却、快直射弹
提供持续输出。它不消耗能量(Duang/激光才用),是玩家最常按的键,也是 Duang
弹反的"靶子来源"——敌人射来的可弹反弹与玩家主炮共用同一 Bullet 类。

- **MainWeapon**(main_weapon.gd):Tank 子节点,读输入、管弹匣/冷却、生成子弹。
- **Bullet**(bullet.gd):阵营感知的直射投射物,玩家弹/敌弹/弹反弹三态共用。

## 2. Player Fantasy

按住鼠标泼出一梭六连发的短促红色弹雨压向敌人,在移动中借车体惯性让子弹带出
切向漂移,手感像重装机炮而非精准狙击;弹匣会在约 1 秒内打空,随后有约 4 秒的
回弹间隙,逼你在火力间隙走位、用 Duang 和爆炸续上节奏,而不是换弹惩罚
(脉冲式"爆发—走位—再爆发",而非持续不断的弹雨)。当敌人弹幕飞来,一记
Duang 把它们染成我方蓝色、加粗反弹回去——主炮既是进攻工具,也是弹反盛宴的前奏。

## 3. Detailed Rules

### 3.1 MainWeapon(开火控制器)

- 挂载为 Tank 子节点,`player_slot` 标识玩家。
- `_ready`:从 ConfigCatalog 读 `main_gun`;弹匣填满 `ammo_max`。
- 每物理帧:
  1. 冷却倒计时(`cooldown = max(0, cooldown - delta)`)。
  2. 弹匣未满时累加 `_regen_accum`,每 `1/ammo_regen_per_sec` 秒 +1,封顶 ammo_max。
  3. 读 InputReader 本帧 ACT_FIRE;按下且有瞄准方向(否则用车体朝向)→ 尝试开火。
- 开火条件(`_try_fire`):`cooldown <= 0` 且 `ammo > 0` 且存在 tank。
  - 置冷却、扣 1 弹、重置再生累加器。
  - 炮口 = tank 位置 + dir * muzzle_offset。
  - 继承速度 = tank.velocity * inherit_velocity_ratio(切向,加进子弹初速)。
  - 实例化 Bullet,configure(...),发射 fired(dir, muzzle)信号。
  - firer_player_id 取 tank.get_player_index()(玩家槽位)。
- 每发子弹通过 CombatEventBus.allocate_action_id() 获得唯一 action_id,
  Resources 据此归属命中与击杀。

### 3.2 Bullet(直射投射物)

- Area2D,**手动积分** `position += _velocity * delta`(非 RigidBody2D,
  速度/方向完全由武器/弹反权威决定)。
- 加入 `"projectiles"` group(Duang 按 ADR-0012 手动距离查询时用)。
- 寿命倒计时到 0 自动销毁。
- **阵营规则**:`instigator_player_id` 决定派系;碰撞体若有 get_player_index()
  且与开火者相同则跳过(同派免伤、敌弹不打敌人)。-1 = 非玩家/敌人。
- **命中**:
  - 命中 DamageableComponent2D → take_damage(DIRECT 类型,见下),子弹销毁。
  - 命中非伤害几何(collision_layer bit 2 = 墙/道具)→ 发 projectile_impacted
    (火花+弹孔 VFX),子弹销毁。
  - Damageable 查找:碰撞体本身 / 其子节点 / 其父节点的子节点,最多上溯一级。
- **视觉三态**:
  - 玩家弹:蓝 bulletBlue1,scale 2.0
  - 敌弹:红 bulletRed1,scale 2.0
  - 弹反弹:蓝(复用)+ scale 3.2(加粗,弹幕中一眼可辨)
  - 精灵旋转 = dir.angle() + 90°(Kenney 素材尖端朝上,同车体约定)。

### 3.3 与其他系统的接缝

- **Duang 弹反(ADR-0012)**:成功弹反时对 parriable=true 的敌弹调 reflect(...)。
  reflect 改写:阵营(instigator_player_id 改为弹反者)、新直线方向(调用方
  一次性锁定最近活敌,不追踪)、提速/提伤、parriable=false(不可二次弹反)、
  标记 _is_reflected。保留碰撞层/掩码,阵营改写后同派免伤自动把它导向敌人。
- **充能激光(#3,已 Approved)**:激光命中橙弹时调 bullet.destroy() 清场(D.4);
  激光终点爆炸经爆炸系统,不走 Bullet。
- **爆炸系统(#5,ADR-0013)**:Arena 每帧检测**玩家阵营子弹**(`instigator_player_id >= 0`)
  与 "explosives" 组油桶的距离,命中调 trigger_explosion 并销毁子弹(爆炸不是
  Bullet 的 DIRECT 伤害)。
  - **敌弹不引爆油桶**(实现:`arena.gd` 中 `if bullet.instigator_player_id < 0: continue`):
    红炮塔/红坦克的子弹穿过油桶不触发连锁;弹反弹已改阵营为玩家,可正常引爆。
    是否放开"敌弹也能引爆"是 MVP 设计议题(见 Follow-up)。
- **Resources(#13)**:命中/击杀经 action_id 归属;主炮是 NORMAL_KILL/NORMAL_DAMAGE
  的主要来源。

## 4. Formulas

- 再生间隔:`regen_interval = 1.0 / ammo_regen_per_sec`(1.4/s → ≈0.714s/发)。
- 打空 6 发后回满时间:`6 / 1.4 ≈ 4.29s`;从空仓打出第一发需 ≈0.71s。
- 持续按住的实际射速:`1 / max(fire_cooldown, 1/ammo_regen_per_sec)`。
  冷却 0.16s(6.25 发/s)远快于再生 1.4/s,所以长点射必然打空,形成"爆发-等弹"节奏。
- 子弹初速:`_velocity = dir * speed + tank.velocity * inherit_velocity_ratio`。
- 命中法线:`hit_normal = (entity_root.global_position - bullet.global_position).normalized()`。
- 炮口:`muzzle = tank.global_position + dir * muzzle_offset`(offset 30px)。

## 5. Edge Cases

- **无输入帧/无瞄准方向**:用 tank.turret_dir 车体朝向兜底,不会因 aim 为零报错。
- **配置缺失**:push_warning + new 默认 MainGunConfig,不崩溃。
- **同一帧多次碰撞**:`_hit` 布尔守卫保证只结算一次伤害、只销毁一次。
- **命中 firer 自身**:同派 get_player_index 比对跳过(自伤免疫)。
- **弹反弹再次进入弹反范围**:parriable 已置 false,Duang 不再捕获。
- **子弹寿命内未命中任何东西**:寿命到静默销毁(无 VFX)。
- **Damageable 节点是纯 Node 无 transform**:命中结算要求 entity_root 是 Node2D
  (Damageable 挂在 Node2D 实体下),否则跳过,避免取位置崩溃。
- **坦克高速移动时射击**:继承速度叠加,子弹带切向漂移(预期手感,非 bug)。
- **敌弹与玩家子弹相遇**:两者都是 Area2D 且互不为同派 Damageable,当前互相穿过
  (不做子弹对子弹抵消,切片范围外)。
- **高速隧穿风险**:Bullet 为 Area2D 手动积分(`position += _velocity*delta`),
  靠 body_entered/area_entered 信号检测碰撞,无 CCD。950 px/s ≈ 15.8 px/帧,
  对薄于 ~16px 的碰撞体存在单帧穿过漏检风险;当前坦克半径 22、油桶靠距离检测,
  未触发。加更小/更快投射物前需补 shape cast 或 move_and_collide。
- **ammo_regen_per_sec=0 / 负值**:`1/0=inf` 会让弹匣永不再生且无运行时报错;
  `MainGunConfig.validate()` 已强制 `ammo_regen_per_sec > 0`、`fire_cooldown >= 0`
  并在配置加载时拦截,故经校验的配置不会进入此状态(自定义/绕过校验时需注意)。
- **爆炸范围内的子弹**:爆炸不反向销毁穿过火球的子弹(玩家弹/敌弹都穿过),
  视觉上子弹可穿爆炸火球;这是已知接缝(见 Follow-up)。

## 6. Dependencies

- **InputReader**:ACT_FIRE 按钮状态 + aim_direction(输入系统 #25)。
- **Tank #1**:父节点,提供 global_position、velocity、turret_dir、get_player_index()。
- **Bullet**:主炮与敌人共用的投射物类。
- **CombatEventBus / ADR-0004**:allocate_action_id、projectile_impacted 信号。
- **DamageableComponent2D / ADR-0008**:take_damage 结算。
- **Resources #13**:action_id 归属能量/连击。
- **DuangParryComponent #4 / ADR-0012**:reflect() 接缝。
- **ConfigCatalog**:main_gun 配置键(catalog_manifest.tres 注册)。
- 敌人系统 #11:RedTurret/EnemyTank 同样发射 Bullet(instigator=-1, parriable=true)。

## 7. Tuning Knobs(当前值,切片已实机验证)

| 参数 | 值 | 说明 |
|---|---|---|
| ammo_max | 6 | 弹匣容量 |
| ammo_regen_per_sec | 1.4 | 发/秒;空仓回满 ≈4.29s |
| fire_cooldown | 0.16 | s;≈6.25 发/s 上限 |
| bullet_speed | 950 | px/s |
| bullet_damage | 18 | 直射伤害 |
| bullet_lifetime | 1.6 | s |
| muzzle_offset | 30 | px(炮口距车体中心) |
| inherit_velocity_ratio | 0.3 | 继承车体切向速度比例 |
| weapon_type | 0 | DamageEvent.weapon_type(0=主炮) |
| feedback_profile | 0 | 0=标准(激光=4) |

敌弹数值在各自敌人 config(见 enemies-system.md §7):炮台 14 伤@340,
坦克 12 伤@360,寿命均 3.0,parriable=true。弹反后的提速/提伤由 Duang 配置
(duang_parry.tres / ADR-0012)决定,不在本文档。

## 8. Acceptance Criteria

- [ ] **(Logic)** 按住开火以 `fire_cooldown=0.16s` 间隔射击,弹匣从 `ammo_max=6`
  递减到 0 后当帧停火(冷却/弹匣断言)
- [ ] **(Logic)** `ammo_regen_per_sec=1.4`,即再生间隔 = 1/1.4 ≈ 0.714s/发;从 0
  回满 6 发需 6/1.4 ≈ 4.286s(±1 物理帧)
- [ ] **(Logic)** 子弹沿瞄准方向直线手动积分,`_velocity` 模长 = bullet_speed 950;
  `bullet_lifetime=1.6s` 后 `is_queued_for_deletion()` 为真
- [ ] **(Logic)** 子弹命中 DamageableComponent2D 造成 `bullet_damage=18` 的
  DIRECT 伤害并当帧销毁;同帧多次碰撞 `_hit` 守卫只结算一次
- [ ] **(Logic)** 同派免伤:玩家子弹命中玩家(get_player_index 相同)不造成伤害;
  敌弹命中敌人同理
- [ ] **(Logic)** 子弹命中墙/道具层(collision bit 2)节点 → 发出
  `projectile_impacted` 信号并销毁;**(Visual/走查)** 1 帧内出现火花/弹孔 VFX
- [ ] **(Logic)** 连续 N 发子弹 `action_id` 互不相同且来自
  `CombatEventBus.allocate_action_id()`;命中/击杀 DamageEvent 的 action_id
  与发射该弹一致
- [ ] **(Logic)** 子弹 `_ready` 后属于 "projectiles" 组;调用
  `reflect(new_dir,new_speed,new_damage,parrier_id,...)` 后
  `instigator_player_id=parrier_id`、`_velocity=new_dir*new_speed`、
  `_is_reflected=true`、`shots_parriable=false`;二次进入 Duang 范围不被捕获
- [ ] **(Logic)** 弹反弹 `scale=Vector2(3.2,3.2)` 且使用玩家弹纹理/蓝色(属性断言)
- [ ] **(Logic)** 坦克以 ≥0.7×max_speed 垂直于瞄准方向移动时开火,子弹初速含
  切向分量 = tank.velocity × inherit_velocity_ratio(0.3),即 460×0.3≈138px/s;
  飞行 1.0s 切向位移 ≈138px(纯数学断言,非"漂移感")
- [ ] **(Logic)** Arena 每帧距离检测仅对 `instigator_player_id>=0` 的子弹引爆油桶;
  敌弹(`<0`)跳过不引爆
- [ ] **(Logic)** `main_gun.tres` 的 `validate()` 返回空字符串;源文件无 gameplay
  数值字面量(代码审计)
- [ ] **(CI 门禁)** GUT 退出码 0;headless arena smoke 300 帧无 crash

## Follow-up(MVP,不在本文档设计)

- 子弹对子弹抵消(当前互相穿过)。
- 武器 Modifier 管线(systems-index 已记录 Upgrades #6 预留 Modifier 接口)。
- 主炮换弹/重载机制(当前是无限再生,非弹匣换弹)。
- 弱点系统(当前 take_damage is_weakpoint 硬编码 false)。
- 更多子弹类型(霰弹/重弹/紫弹不可弹反)——紫弹先例见 enemies follow-up。
- 放开敌弹引爆油桶(当前 `instigator_player_id<0` 跳过);让爆炸范围反向销毁
  穿过火球的子弹(当前子弹可穿爆炸火球)。
- 给 950px/s 子弹补 CCD/shape cast,防更小更快投射物隧穿。
