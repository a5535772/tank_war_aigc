# Bomber (自爆冲撞车)

*Created: 2026-08-17*
*Status: Implemented (vertical-slice)*
*Implements: Enemy AI #11 subset (slice third enemy archetype)*

---

## 1. Overview

第三种敌人:背着炸药桶、不开枪、全速追着玩家撞的自爆单位。它是"会跑的
油桶",设计目的是逼玩家持续移动,并把它引进敌群/油桶阵制造连锁爆炸,
喂养核心闭环(爆炸即资源)。与现有两种敌人形成三角:

| 敌人 | 行为 | 威胁 |
|---|---|---|
| 红炮塔 RedTurret | 固定远程,缓慢,可弹反 | 阵地火力 |
| 红坦克 EnemyTank | 移动远程,保持距离射击 | 机动压制 |
| **爆冲车 Bomber** | 近战冲撞,不开枪,高速,自爆 | 追击 + 爆炸 |

## 2. Player Fantasy

被一个不要命的疯子追着跑,在千钧一发时点爆它、或引它撞进油桶阵,把
追击者和周围敌人一起炸上天——把危险本身变成清场的资源。

## 3. Detailed Rules

### 状态机(两态)
- **CHASE**(唯一常态):出生即锁定第一个 `player` 组节点,直线冲向玩家
  当前位置。没有巡逻态、没有视野判定("一直吵着你追")。撞墙沿墙滑动
  (`move_and_slide` + `MOTION_MODE_FLOATING`),不会卡住。
- **DEAD**:已引爆,停止行为,等待爆炸结算后销毁。

### 引爆(复用 ADR-0013 爆炸系统)
车上挂一个 `ExplosiveComponent`(车顶油桶精灵),它自动加入 `explosives`
组,因此可被:玩家子弹、激光终点、其它油桶/另一只爆冲车的爆炸**连锁**。

两种引爆方式:
1. **被打死**:伤害击杀时,把炸药桶 reparent 到场景根(保留世界坐标),
   调 `trigger_explosion()` 自爆,车本体销毁。桶继续走 fuse-walk 连锁。
2. **撞到玩家**:碰撞到玩家本体(非子弹)时,立刻引爆炸药桶。撞击本身
   通过爆炸伤害结算(贴脸 = 中心高伤),不另加独立 RAM 伤害。一次性,车毁。
   > **引信时序**:触发的爆炸经 `trigger_explosion` → `fuse_warn_sec=0.22s`
   > (explosions.tres)后才施加伤害,不是零距离瞬爆;地面有收缩预警环。460 px/s
   > 玩家可在引信内位移 ~101px,存在极短极限闪避窗。

### 与 Duang 的关系
它是车体冲撞而非子弹,**不触发 Duang 弹反**。切片里只能躲或点爆。
(未来可考虑 Duang 把它震飞向敌群,OUT of slice。)

### 视觉/音频辨识度
- 车身用与红蓝都不同的深色车体 `tankBody_dark`(敌坦克已在用,故叠加
  车顶红色油桶 + 接近脉冲作区分),车顶叠油桶精灵 `barrelRed_top`。
- **接近警告**:离玩家小于 `warn_distance` 时,车身红色 modulate 脉冲,
  越近越快/越亮。这是辨识和防撞提醒的关键反馈。
- 死亡复用爆炸序列帧/屏震/boom(由 Arena 爆炸 VFX 处理)。

## 4. Formulas

- 追击速度:`target_vel = to_player.normalized() * move_speed`
- 速度逼近:`velocity = velocity.move_toward(target_vel, acceleration * delta)`
- 车身朝向:朝速度方向 lerp(`body_turn_rate`)
- 警告脉冲:`pulse = 0.5 + 0.5 * sin(ticks * warn_freq)` 仅在 `dist < warn_distance`

数值全部在 `config/bomber.tres`(`BomberConfig`),不在代码硬编码。

## 5. Edge Cases

- 玩家不存在/已死亡:停止追击,呆在原地(不崩)。
- 引爆后爆炸组件被连锁:reparent 保证车 `queue_free` 不带走未爆的桶。
- 同一帧多次碰撞:`_dead` 守卫保证只引爆一次。
- 被爆炸秒杀:走正常死亡路径 → 自爆(其爆炸组件本就是爆炸源之一)。
- 撞墙:`move_and_slide` 滑动,不丢失追击目标。

## 6. Dependencies

- DamageableComponent2D(生命/伤害,ADR-0008)
- ExplosiveComponent + ExplosionSystem(连锁爆炸,ADR-0013)
- WaveManager / WaveDefinition(波次接入,新增 `bomber_count`)
- Arena(实例化、第 3 波桶阵、爆炸 VFX/SFX 接线)

## 7. Tuning Knobs (初值,实机调)

| 参数 | 初值 | 说明 |
|---|---|---|
| max_health | 30 | 脆,1-2 发点爆 |
| move_speed | 260 px/s | 比红坦克(180)快,比玩家慢,可风筝 |
| acceleration | 900 px/s² | 转向跟手 |
| body_turn_rate | 6.0 | 较急的转向 |
| body_radius | 22 | 碰撞半径 |
| warn_distance | 280 | 进入此距离开始脉冲警告 |
| explosion config | 复用 `explosions.tres` | 半径120/中心50/F-7 |

撞击伤害 = 爆炸中心伤害(贴脸 50,经 F-7 衰减);玩家 100 HP,贴脸两炸死,
明显疼于子弹(12)。

## 8. Acceptance Criteria

- [ ] 出生即追玩家,无视距离/视野
- [ ] 不开枪、不巡逻
- [ ] 被打死亡时引爆炸药桶(走 ExplosionSystem,可连锁周边桶/车)
- [ ] 撞到玩家时引爆,玩家受到爆炸伤害
- [ ] 接近玩家时红色脉冲警告,越近越急
- [ ] 视觉上能一眼与红坦克区分(深色车身 + 车顶油桶)
- [ ] WaveDefinition 支持 bomber_count;第 3 波刷爆冲车
- [ ] GUT 覆盖:配置加载、死亡触发爆炸、撞击触发、config 校验
- [ ] GUT 全绿,headless arena smoke 通过
