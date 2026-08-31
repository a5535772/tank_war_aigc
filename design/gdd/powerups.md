# Power-ups / Arcade Pickups (街机道具 / 局内成长)

> **Status**: Revised (post 2nd /design-review 2026-08-31 — 5 专家 + creative-director 复审 NEEDS REVISION 后修订(首轮 9 项阻塞已全部落地):
> 本轮修复:冻结敌弹无害改为信号入口守卫(_physics_process early-return 压不住 body_entered,代码实证);
> F-2 直击目标不吃小爆炸伤害(修双吃 DPS bug)+ 油桶引爆收窄 0.5r(35px)内圈 + F-7 epsilon 边界声明;
> 空袭能量档语义逐项写死(基础 10/无连击/无加成/星级倍率照常);enemy_killed 信号带 feedback_profile 以过滤空袭击杀;
> 满级兜底护盾改独立 source `powerup_star_cap`;STAR 权重终调 38 + 首波保底 STAR + L3W2 保底空袭(波次脚本化掉落;economy 单点复核确认 1死玩家 L3 中期满星);
> 冻结/寿命时钟改 delta 累加(暂停不流逝)+ test_set_time_msec 测试缝;PICKUP_SPAWN_CLEAR 入 Tuning 表;
> AC-7/8/13/18/21 重分类集成,AC-20 降 ADVISORY,补 AC-28/29/30。)
> **Author**: user + design-review (game/systems/economy/qa/godot + creative-director)
> **Last Updated**: 2026-08-31
> **System #**: 6 (Upgrades / Power-ups) + #14 (Loot / Pickups) — 街机道具是一个闭环,合一份 GDD
> **Scope decision**: 经典《坦克大战》街机道具模型,**不是** Vampire Survivors 式随机三选一 roguelite
> (Anti-Pillar 明确 NOT 类幸存者)。玩家不做构筑选择:敌人/油桶掉落**固定效果**场上道具,坦克压上去
> 立即生效。#19 三选一 UI 移出 MVP。跨局永久成长是 #21 / Alpha。弹型切换(普通/散弹/蓄力炮弹)与
> "特殊能力键"(dash/时空切换)是独立机制,各有 GDD,不在本 GDD。**双人模式道具归属归 #7,本 GDD 仅定义单人。**

## Overview

街机道具是单局战役内的**即时成长与节奏调味系统**。战斗中敌人被击毁、油桶被引爆、或一波敌人被清空时,战场上出现一个**静止的道具图标**;玩家坦克开上去压到它即拾取、效果立即生效。两类道具:

1. **⭐ 火力星级(可累积成长)**:拾取后火力等级 +1(最高 3 级)。星级同时强化主炮(伤害/射速/回弹/弹速)与激光(伤害/能量获取),且 **Lv2 起主炮弹头命中附带小范围爆炸**(可伤到附近敌人、引爆范围内油桶)。星级**跨关卡累积**,坦克被击毁**降 1 级**(不清零)。坦克外观与 HUD 军功章随等级变化,成长肉眼可见。
2. **即时/限时道具(街机爽点)**:🛡 护盾(短时无敌)、💣 空袭(全屏处决普通敌,**不引爆油桶**)、⏱ 停滞(冻结全体敌人与敌弹 5 秒,冻结弹无害悬停)。

道具场上**限时 10 秒**、末 3 秒闪烁、超时消失;**不被子弹/爆炸摧毁**。掉落四源:油桶爆炸/连锁(单次连锁最多掉 2 个)、普通敌人小概率、精英保底(M3 接口)、每波清空固定 1 个(掉战场中央偏随机)。掉哪种由**数据驱动权重表**决定。全部数值在 `config/pickups.tres`(PickupConfig),经 ConfigCatalog 读取,代码不硬编码。

视觉包装:道具是穿越而来的**古风奇幻"时空遗物"**(厚涂黑描边图标),浮在现代坦克战场上制造"异物降临"穿越感——这是核心设定(见愿景:坦克大战玩法为骨,古风遗物贯穿,后续靠道具穿越各时代)。穿越世界是 MVP 后愿景,本 GDD 只借用古风美术/命名。

## Player Fantasy

玩家是一台**在激战中捡取战场遗物、越打越凶的钢铁战车**。道具不是菜单里的抽象加成,而是**冒着炮火冲过去压上去抢到的实物**——一颗星掉在敌阵和油桶之间,你要不要冲?一次油桶连锁炸出道具,你冲过去收割,"战得越疯、回报越肥"。

- **抢宝的冒险与甜头**:道具静止、限时、常掉在火线中央,开过去捡本身就是风险决策,捡到瞬间是明确即时正反馈(音效 + 图标闪光 + 立即变强/清场)。
- **越打越强、且看得出来**:星星一颗颗吃,主炮更密更狠、**Lv2 起弹头炸开一片火光**、炮管和军功章随等级变化——三关一场战役,坦克从基础车成长为火力怪兽。死一次掉一颗星是肉疼但不致命的惩罚。
- **危机按钮的爽感**:💣 空袭和 ⏱ 停滞是被压住时的翻盘键——但空袭**罕见**(捡到会喊出来),且它只清人、不替你炸桶,真正的连锁高潮还得你自己打。
- **不做选择、不打断操作**:没有暂停菜单、没有三选一卡片,捡到就生效,战斗节奏不被 UI 打断。

锚定时刻:**一波交火打爆油桶、连锁引爆,火光里掉出一颗⭐和一个💣;你顶着残弹冲过去先压到⭐(主炮升到 2 级——下一炮命中在敌群中炸开一朵小爆炸、顺带点着了旁边的油桶),又压到💣——屏幕上剩余普通敌人同时报销(油桶还立着,等你去打),你趁势冲向下一波。**

## Detailed Rules

### A. 道具实体与拾取(Pickup entity)

1. **实体**:每个掉落物是一个 `Pickup`(Area2D),加入组 `"pickups"`,带 `kind: PickupKind` 枚举(STAR / SHIELD / AIRSTRIKE / FREEZE;第二批预留 CHARM / TRAP / HEAL)。位置固定、不移动;碰撞层只检测玩家、不与地形/子弹/爆炸物理交互。
2. **拾取检测**:`Pickup` 的 `body_entered` 检测玩家坦克(组 `"player"` / `get_player_index() >= 0`)即触发;敌方坦克/敌弹不触发。
3. **拾取即生效**:触发后调用 `PowerupDirector.apply_pickup(kind, player_id)`,播放拾取反馈(音效、玩家身上图标闪光/飘字),`Pickup` 节点 `queue_free()`。效果当帧应用。
4. **限时寿命**:出生记录时刻,存活 `LIFETIME_SEC`(10s);剩余 ≤ `BLINK_BEFORE_EXPIRY_SEC`(3s)时进入闪烁(逻辑标志 `is_in_blink_phase()`,视觉约 8Hz 方波);到期未拾取则 free、无效果。
5. **不被战斗摧毁**(MVP):道具不在 `"damageable"` 组、不接收 `take_damage`、无 RigidBody(不受爆炸位移);子弹穿过、爆炸不影响。只有"被拾取"和"超时"两种消失方式。(未来"道具可被打没"的混乱感作为 Tuning Knob 开关,垂直切片验证。)
6. **视觉(古风时空遗物)**:厚涂黑描边图标 + 下方小投影/光环保证战场可读性。映射:⭐STAR → **军功勋章**(level-1~3 分级,军事+古风两通)、⏱FREEZE → **沙漏**(可用/失效两态)、❤️HEAL(第二批)→ **药水**;🛡SHIELD、💣AIRSTRIKE 暂无直接古风对应,用古风等价物(护身法宝/照妖镜→护盾、法器清场→空袭)创意待定或程序化占位。素材只引用 `res://assets/`(从 leo_files 统一导入 `assets/art/pickups/`);风格(厚涂 vs Kenney 扁平)由 art-director 评审,可读性优先于穿越感。
7. **归属与持久化**:`PowerupDirector` 是 **autoload 单例**(跨关卡持久化 `star_level`;脚本**不带 `class_name`**,遵循项目 autoload 约束),持有星级、冻结计时、掉落 RNG 与配置。`Pickup` 节点由 Arena 生成/持有(随场景释放)。返回主菜单/重开战役时 `PowerupDirector.reset_all()` 清星级、冻结、护盾。

### B. ⭐ 火力星级系统(STAR,持续成长)

8. **等级**:`star_level: int`,0..3(`MAX_STAR_LEVEL=3`),开局 0;拾取 STAR 且未满级时 +1。
9. **跨关累积**:一场战役(1-1→1-3)内跨关卡保留,过关换关不重置。
10. **死亡降级**:玩家死亡事件(`entity_died` 且 is_player,或 `player_lifecycle_changed` DIED)触发 `star_level = max(0, star_level - STAR_DEATH_PENALTY_LEVELS)`(默认 1,见 Tuning Knobs)。**同帧多伤害源致死只降级一次**(死亡事件幂等)。通关战役或返回主菜单归零。
11. **满级兜底(拾取时判定,不重掷)**:掉落表**照常可能掉出 STAR**(不在生成时替换);拾取 STAR 时若 `star_level >= 3`,不升级,改为获得 `STAR_CAP_SHIELD_SEC`(3s)护盾,**使用独立 source `powerup_star_cap`**(与普通 SHIELD 的 `powerup_shield` 分别计时、可并存、任一有效即无敌——避免同源 refresh 把跑中的 6s 护盾缩成 3s、或 no-refresh 白浪费)。兜底护盾同样遵循规则 14 的刷新语义(重复满级吃星按 remove+add 重置为满 3s)。此方案双人模式下按拾取者各自星级判定(#7 时天然成立),且不造成后期掉落表漂移。
    - **专属反馈(防"无声失败")**:满级吃星时飘字/音效须明确表达"⭐→🛡 转换"(如"军功已满,护盾 +3s"),与普通升级的音效区分,不能默默给护盾。
12. **生效方式(不污染共享配置)**:星级**不修改** ConfigCatalog 的共享 `MainGunConfig`/`ChargedWeaponConfig`。武器组件持有 base config,在计算点查询 `PowerupDirector.get_star_multiplier(axis, star_level)` 得有效倍率:`effective = base × mult`。`star_level=0` 时全轴 1.0(M1 零回归)。倍率查询对 level 做 `clamp(0, MAX_STAR_LEVEL)` 防越界。
13. **可见行为变化(Pillar2)**:
    - **Lv2 起主炮弹头附带小范围爆炸**:主炮子弹命中(敌人/墙/油桶)时,在命中点产生一次小爆炸,半径 `STAR_SHELL_BLAST_RADIUS`(Lv2 默认 70px),对半径内**其他**敌人按 F-7 衰减造伤(内圈 0.8r=56px 内全额,伤害基数=该发主炮有效伤害;边界 epsilon 同 F-7 的 `explosion_boundary_epsilon_px=1.0`)。**被该发子弹直接命中的目标只吃直击(DIRECT)伤害,不参与小爆炸结算**(防止单发双吃:否则 Lv2 直击目标 22.5+22.5=45,DPS ~404,推翻 F-1 的 +79% 成长曲线)。**油桶引爆收窄到内圈 0.5r = `STAR_SHELL_BARREL_TRIGGER_RADIUS`(默认 35px)**:只有命中点 35px 内的油桶被 `trigger_explosion`(复用爆炸系统,油桶连锁/衰减归 #5);35px~70px 环带的油桶受伤判定归爆炸系统常规规则、不被小爆炸直接引爆。此收窄保住"引敌聚桶/贴脸打桶"的战术价值——朝桶方向乱喷不再可靠点桶。Lv1 无此效果;Lv3 同一机制、伤害随主炮倍率自然升高(不另加新行为)。小爆炸不伤害玩家本人(由 #12 友军过滤保证:instigator=玩家)。
    - 实现建议(ADR 级别,不阻塞 GDD):小爆炸以"虚拟爆炸实体"走 #5 爆炸管线(base_damage=该发有效主炮伤害、radius=70、instigator 继承自子弹、action_id 复用子弹),直击目标在爆炸目标收集时排除。
    - **坦克外观/HUD 分级**:炮管/车身视觉与 HUD 军功章图标随 star_level 变化(用勋章 level-1~3 素材);开火音效/炮口焰可随等级增强。外观为表现层,不影响碰撞/数值。

### C. 即时道具效果

14. **🛡 SHIELD(护盾)**:对玩家 `DamageableComponent2D.add_invulnerability(SHIELD_DURATION_MS=6000, &"powerup_shield", refresh=true)`。期间免疫一切伤害(子弹/爆炸/撞击);**击退照常**(玩家仍被推开但不扣血,保留战术位移感)。VFX/音效订阅 `invincibility_started/ended`(source 过滤)。
    - **契约变更声明(对 #12 Damage Resolution)**:现有 `add_invulnerability` 规则 TR-dam-004 是"同源重复调用不刷新"。护盾需要"护盾期间再吃 SHIELD 重置为满时长"。**行为规格(代码验证后的硬约束)**:`add_invulnerability` 底层用 Timer 节点实现,运行中的 Timer 修改 `wait_time` **不会**重置当前计时周期——因此"刷新"的正确语义是 **`remove_invulnerability(source)` 后重新 `add_invulnerability(duration_ms, source)`**(可封装为 `refresh: bool = false` 参数,默认 false 不破坏 TR-dam-004;护盾/满级星盾传 true,内部走 remove+add)。此为对 #12 的受控契约扩展,实现时立 ADR 并补 TR-dam 测试。
    - 满级兜底护盾 source 为 `powerup_star_cap`(规则 11),与 `powerup_shield` 独立计时、互不刷新。
    - 与 Duang 的 300ms `&"duang"` 无敌按 source 独立、可并存,任一有效即无敌;护盾到期不影响 Duang 计时。
15. **💣 AIRSTRIKE(空袭,收窄版)**:当帧执行,`action_id=CombatEventBus.allocate_action_id()`,instigator=玩家,`feedback_profile=AIRSTRIKE`(新枚举 = 5):
    - **全屏处决普通敌**:遍历组 `"enemy"`,对每个存活者:普通敌(turret/tank/bomber,非精英/Boss)→ 调其 `DamageableComponent2D.take_damage(MAX_DAMAGE_PER_HIT(999), instigator=player, source=self, damage_type=EXPLOSION, feedback_profile=AIRSTRIKE, ...)` 致死(**走完整死亡路径**:entity_died、总线事件、Resources 能量、波次计数,不直接调 on_death())。精英/Boss(M3/M4)→ 不处决,受 `AIRSTRIKE_HEAVY_DAMAGE`(50)点 EXPLOSION 全额伤害(explosion_radius=0 → F-7 factor=1.0)。
    - **不引爆油桶(硬规则)**:空袭**不**遍历/触发 `"explosives"` 组。油桶连锁完全留给玩家主动引爆(主炮 Lv2 小爆炸/激光/冲撞),保住"把敌人引到油桶旁"的核心涌现玩法。
    - **空袭击杀不掉落道具**:处决的敌人**不触发**普通敌人 5% 掉落(剪断"空袭→掉宝→再空袭"正循环)。
    - **能量(第三档精确语义,对 #13 Resources 的契约)**:Resources 现有两档(正常全奖励 / LASER_BEAM 零能量),AIRSTRIKE 新增第三档"**基础击杀能量、禁用一切加成项**"。注意 Resources 的击杀分类由 `damage_type`/`is_weakpoint`/距离推导,**不**由 feedback_profile 推导——因此必须在 `_grant_kill` 中以 `feedback_profile == AIRSTRIKE` 显式分支,逐条保证:
      1. 基础能量 = **普通击杀基础值 10**(空袭处决统一归类普通击杀——AoE 处决不可能构成冲撞/弱点击杀,不取 30/20);
      2. **不**应用连击乘数;**不**递增 combo 计数;
      3. **不**发连锁爆炸奖励(同批多杀也不发)、不发近距离奖励、不发弱点奖励、不发助攻;
      4. **星级能量获取倍率照常适用**(在 `_gain_energy` 统一入口乘,与 F-1"作用于所有能量来源(含 Duang)"一致——空袭击杀的 10 点基础能量也随星级放大)。
    - **不掉落的实现契约**:空袭死亡走完整死亡路径(entity_died),Arena 的 `enemy_killed` 信号**必须携带 `feedback_profile`**(见规则 17),PowerupDirector 据 `AIRSTRIKE` 过滤掉落。
    - **hit-stop**:空袭处决触发**一次**全局 hit-stop(按 #12 CR-3,EXPLOSION 类伤害请求 0.8× 慢镜),同批多杀在合并窗口内取最大值、不叠加。
    - **伤害数值注记**:`9999` 为"必致死"魔法数,经 #12 F-8 钳制到 `MAX_DAMAGE_PER_HIT=999` 后仍远超任何普通敌 HP;实现时优先用 `MAX_DAMAGE_PER_HIT` 常量而非裸数字。
    - **不伤害玩家**;稀有度高(权重 15),定位"捡到会喊出来"的危机翻盘键。
16. **⏱ FREEZE(停滞力场)**:当帧进入世界冻结,持续 `FREEZE_DURATION_SEC`(5s):
    - 所有敌人(组 `"enemy"`)冻结:不移动、不开火、不触发接触引爆(Bomber 接触检测必须在 `_physics_process` 轮询内,以便冻结时跳过)。
    - 所有**敌方在飞子弹**(`instigator_player_id==-1`)冻结:暂停移动与寿命倒计时(**寿命必须用 delta 累加器实现,不能用 Timer 节点**——否则冻结停不了 Timer),且**冻结期间无害悬停**。
      - **伤害抑制的实现规格(代码验证,硬约束)**:敌弹伤害经 `body_entered` **信号回调**触发(bullet.gd `_on_body_entered`→`_try_hit`),该回调由物理服务器独立于 `_physics_process` 派发——**在 `_physics_process` 开头 early-return 挡不住已进膛的碰撞信号**。因此必须在**信号回调入口**加守卫:`_on_body_entered`/`_try_hit` 开头 `if instigator_player_id == -1 and PowerupDirector.is_world_frozen(): return`(同时保证冻结期接触的敌弹**不** queue_free,实现"悬停"而非"消失")。备选方案:冻结时对所有敌弹设 `monitoring = false`、解冻恢复(注明:Godot 4.6 2D 物理后端切换 monitoring 可能有 1 帧延迟,解冻后首帧需容忍)。两种方案**二选一并在 ADR 中敲定**,不允许只靠 `_physics_process` early-return。
    - 玩家与玩家子弹/激光正常;**油桶引信与爆炸系统不冻结**(玩家可趁停滞主动引爆油桶打输出 = 反打窗口)。
    - 冻结期间敌人仍可受伤/死亡(方法调用不依赖 process),死亡正常计数、**掉落沿用普通规则**(冻结不抑制掉落)。
    - 实现:`PowerupDirector` 持冻结截止时钟,`is_world_frozen()`;敌人在 `_physics_process` 开头 `if PowerupDirector.is_world_frozen(): return`(跳过移动/开火;Bomber 的接触引爆在 `move_and_slide()` 后的 `_process_contacts` 中读取 slide collision——不调用 move_and_slide 即无新碰撞,early-return 有效)。敌弹移动/寿命在 `_physics_process` 冻结,**伤害按上面的信号入口守卫冻结**(两条路径,都必须处理)。**不用** process_mode(物理碰撞独立于 process_mode)。
    - **时钟语义**:冻结时长与 Pickup 寿命均用 **delta 累加器**(帧 delta 累加,非 `Time.get_ticks_msec()` 墙钟),节点 `process_mode` 默认 PAUSABLE——**游戏暂停(菜单)时冻结时钟与道具寿命不流逝**;hit-stop 的 `Engine.time_scale` 自然缩放 delta,冻结随之慢放(与"5 秒真实战场时间"的体感一致)。重复拾取 FREEZE 重置为满 5s。结束发解冻反馈。
    - **Playtest checkpoint(MVP 必验)**:L3 高压波次中观察玩家拿 FREEZE 后是否仍主动冲油桶输出;若普遍龟缩等冻结结束,将 `FREEZE_DURATION_SEC` 降到 4s(安全范围 3–6 已覆盖,无需改设计)。

### D. 掉落来源与掉落表(Drop sources & loot table)

17. **四源(全部数据驱动)**:
    - **油桶爆炸**:订阅 `CombatEventBus.explosion_detonated`,每个引爆桶以 `DROP_CHANCE_BARREL`(0.10)独立判定;**同一次连锁(同一 action_id / batch)最多掉落 `MAX_DROPS_PER_CHAIN`(2)个道具**(超出不再生成,防大集群连锁一次掉 3-4 个屏幕混乱)。位置 = `event.position`。
    - **普通敌人**:敌人死亡经 Arena 漏斗。**信号契约(代码验证后定版)**:Arena 现有私有 `_register_enemy_killed(pos, vfx_radius)`,掉落钩子无法区分击杀来源——新增信号 **`enemy_killed(pos: Vector2, is_elite: bool, feedback_profile: int)`**(VFX 逻辑留在 Arena 死亡回调内,不经此信号),PowerupDirector 订阅后以 `DROP_CHANCE_NORMAL_ENEMY`(0.05)判定。**`feedback_profile == AIRSTRIKE` 的击杀直接 return、不判定掉落**(剪断"空袭→掉宝→再空袭"正循环)。
    - **精英敌人**:`is_elite` 标记敌人死亡保底掉落(`DROP_CHANCE_ELITE`=1.0)。精英标记 M3 引入敌人 Resource 字段(三种子敌人无公共基类,`is_elite`/冻结/空袭判定需抽敌人接口或基类——立 ADR,M3 前完成);本 GDD 留 `_is_elite_enemy()` 接口,当前三关无精英、此源不生效。
    - **波次结算**:订阅 `WaveManager.wave_completed(wave_index)`,**固定掉 1 个**,位置 = **战场中央偏随机**(不掉在玩家脸上——保留"趁波间喘息冲过去捡"的风险决策),生成时做可达性检查(不在 WALLS 层内、与玩家距离 ≥ `PICKUP_SPAWN_CLEAR_PX`),不满足则重选。**位置计算与物理空间查询在 Arena 内完成**(PowerupDirector 是 autoload,无战场尺寸/物理空间;Director 只决定"掉什么 kind",Arena 负责"掉在哪里"并持有 Pickup 节点)。
    - **波次脚本化掉落(数据驱动,保底关键体验节点)**:PickupConfig 持 `wave_drop_overrides: Dictionary`,键为 `(level_index, wave_index)`、值为强制 PickupKind;命中时跳过权重抽取。默认配置:**(1,1)= STAR**(首波清空保底一颗星,消除"L1 全程 Lv0 零成长"空窗)、**(3,2)= AIRSTRIKE**(保证每位玩家战役中至少体验一次翻盘键,消除 ~17% 零空袭率)。其余波次走权重表。
18. **掉落表(权重抽取)**:每次掉落按权重随机抽 kind。**默认权重:STAR 38 / SHIELD 25 / AIRSTRIKE 15 / FREEZE 22**(合计 100)。抽取用可注入 RNG(种子可复现)。满级时**不重掷**(规则 11 处理)。
    - **权重依据(2026-08-31 复审两轮经济实算,数据取自 config/levels/ 实测:58 敌/45 桶/8 波)**:初版权重 25/30/15/30 在现实拾取率(波次保底 ~90%、敌掉落 ~70%、桶掉落 ~75%)与死亡惩罚(典型 1–2 死、各降 1 星)代入后,全战役净 STAR 仅 ~1–2.2 颗——满星常到不了、死 2 次连 Lv2 都见不到。第一轮修订提至 35 后净 STAR ≈ 4.68,但单点复核(economy-designer 分来源×权重×拾取率精算)显示 1 死玩家满星点落在 **L3 最终波**而非中期。终调 **STAR 38 / FREEZE 22** 后净 STAR ≈ +0.4 颗:0 死玩家 L2 末满星、**1 死普通玩家 L3 中期(W2 末~W3)满星**、2 死倒霉玩家战役结束稳在 Lv2 高位(~2.7、差 0.3 满星,弹头小爆炸全程可体验);首波保底 STAR 使 0 死玩家 L1 中后段升 Lv1(1 死玩家 L1 仍 Lv0——街机死亡倒退的经典手感,教学关压力最低,可接受)。SHIELD 25 / FREEZE 22 合计防御权重 47%,L2/L3 每关 ~2 个防御道具、L1 ~0.9(教学关可接受);AIRSTRIKE 15 + (3,2) 保底使零体验率 ~17%→~2%。
19. **出生安全与堆叠**:道具不与玩家重叠(波次道具与玩家距离 ≥ `PICKUP_SPAWN_CLEAR_PX`,见 Tuning Knobs);多个道具可同场,重合时加微小随机偏移不合并。
20. **同场上限**:`MAX_PICKUPS_ALIVE`(8)软上限,超出时最旧道具提前消失。

## Formulas

### F-1 星级倍率表

乘法倍率查表(0 级全 1.0,M1 零回归);schema 用每轴一个 `Vector4`(x=Lv0…w=Lv3):

| 轴 (axis) | base(来源) | Lv0 | Lv1 | Lv2 | Lv3 |
|---|---|---|---|---|---|
| 主炮伤害 `bullet_damage` | 18 (main_gun.tres) | 1.00 | 1.12 | 1.25 | 1.40 |
| 主炮连发间隔 `fire_cooldown` | 0.16s | 1.00 | 0.92 | 0.85 | 0.78(乘间隔,<1 加速) |
| 主炮回弹速率 `ammo_regen_per_sec` | 1.4/s | 1.00 | 1.12 | 1.25 | 1.40 |
| 主炮弹速 `bullet_speed` | 950 px/s | 1.00 | 1.05 | 1.10 | 1.15 |
| 激光伤害 `laser_beam_damage` | 65 | 1.00 | 1.15 | 1.30 | 1.45 |
| 能量获取倍率 `energy_gain`(作用于**所有**能量来源,同时加速激光与 Duang 充能) | 1.0× | 1.00 | 1.10 | 1.20 | 1.30 |

- `effective = base × mult(axis, clamp(star_level,0,3))`。
- 能量获取倍率 Lv3 压到 **1.30**(评审:原 1.5 与激光伤害 1.45 相乘使激光总强化 ≈2.2×、反超主炮 1.8×,会把大招喂成主战)。
- 示例:Lv2 主炮单发 = 18×1.25 = 22.5;Lv2 连发间隔 = 0.16×0.85 = 0.136s(≈7.35 发/s);Lv3 主炮理想 DPS = (18×1.40)/(0.16×0.78) ≈ 202(对比 Lv0 的 112.5,+79%)。

### F-2 Lv2 弹头小爆炸

- 触发:`star_level >= 2` 的主炮子弹命中时,在命中点 `p` 产生小爆炸。
- **直击目标排除**:被该发子弹直接命中的敌人/对象只吃子弹直击(DIRECT)伤害,**不**计入小爆炸目标集(防单发双吃)。
- 对附近**其他**敌人(点到点距离 `d`):若 `d <= STAR_SHELL_BLAST_RADIUS (70)`,伤害 = `shell_damage × falloff(d, radius)`,其中 `falloff` 复用 F-7:`d ≤ radius×0.8 (56px)` 全额;`0.8r~r` 线性 1→0;`>r` 无伤;边界浮点容忍同 F-7 的 `explosion_boundary_epsilon_px=1.0`(边界内外 1px 内按 F-7 epsilon 规则保底)。`shell_damage` = 该发子弹的有效主炮伤害。
- **油桶引爆收窄**:仅当油桶与命中点距离 `d <= STAR_SHELL_BARREL_TRIGGER_RADIUS (= 0.5×radius = 35px)` 时调用 `trigger_explosion`(连锁/衰减归爆炸系统 #5);`35px < d <= 70px` 环带内的油桶不被小爆炸直接引爆。
- 边界:小爆炸以命中点为中心,不要求命中实体(打墙也在墙点炸开,可伤墙后贴近目标;墙点 35px 内的油桶同样会被引爆)。Lv1 不触发。小爆炸不伤害玩家本人(#12 友军过滤)。
- 伤害校验:Lv2 直击目标单发受到的伤害 = `18×1.25 = 22.5`(仅直击);邻敌(60px 处,衰减带)受 `22.5 × falloff(60,70)`。F-1 的 Lv3 DPS ≈202(+79%)曲线不包含小爆炸 AoE 的额外收益——AoE 是覆盖效率提升而非单发对单伤害提升。

### F-3 掉落判定与权重抽取

- 掉落事件:`roll = rng.randf()`,掉落当 `roll < drop_chance`(波次 chance=1.0)。
- 抽 kind:`t = rng.randf() × sum(weights)`,按累计权重落点选择(权重和必须 >0,validate 强制)。`rng.randf()` 返回 **[0, 1) 半开区间**(上界取不到),故 `t ∈ [0, sum)`。边界:权重 STAR38/SHIELD25/AIR15/FREEZE22 → t∈[0,38) STAR、[38,63) SHIELD、[63,78) AIRSTRIKE、[78,100) FREEZE。
- **波次保底覆盖**:`wave_drop_overrides` 命中的波次(默认 (1,1)=STAR、(3,2)=AIRSTRIKE)跳过抽取,直接用强制 kind。
- 连锁上限:同一 action_id 的连锁中,维护掉落计数,达 `MAX_DROPS_PER_CHAIN=2` 后该连锁后续桶不再判定掉落(实测:10% 单桶掉率下该上限截断效应仅 3–5%,是防大集群爆屏的安全网而非常态控量)。
- 独立伯努利(桶/敌各自判定),无"N 杀保底"(波次固定掉落已保底节奏)。

### F-4 冻结计时

- 拾取 FREEZE:`frozen_remaining_ms = FREEZE_DURATION_SEC×1000`(5s),由 `PowerupDirector._physics_process(delta)` 每帧递减(节点 process_mode 默认 PAUSABLE——**暂停菜单期间不流逝**;hit-stop 的 time_scale 自然缩放 delta)。**不用 `Time.get_ticks_msec()` 墙钟、不用 Timer 节点**。
- 敌人/敌弹每物理帧开头:`if PowerupDirector.is_world_frozen(): return`(敌人跳过移动/开火/接触引爆;敌弹跳过位置推进与寿命递减)。**敌弹伤害另由信号入口守卫抑制**(见规则 16:`_on_body_entered`/`_try_hit` 开头的冻结守卫,或 `monitoring=false` 方案)。
- `is_world_frozen() = frozen_remaining_ms > 0`。重复拾取重置为满 5s。
- **测试缝**:`PowerupDirector.test_set_time_msec(ms)` / `test_advance_time(ms)` 直接操纵内部时钟(确定性断言到期解冻,无需墙钟等待);Pickup 寿命同为 delta 累加器,经 `Pickup.get_remaining_time()` 断言。

### F-5 空袭处决

- 普通敌:`take_damage(amount=MAX_DAMAGE_PER_HIT(999), damage_type=EXPLOSION, feedback_profile=AIRSTRIKE(5), instigator=player)` → 走完整死亡路径;该击杀不掉落(enemy_killed 信号按 profile 过滤)、能量走第三档(基础 10、无连击/加成,星级倍率照常,详见规则 15)。
- 精英/Boss:`take_damage(amount=AIRSTRIKE_HEAVY_DAMAGE=50, damage_type=EXPLOSION, explosion_distance=0, explosion_radius=0 → factor=1.0)`。
- 油桶:**不触发**(空袭不引爆)。

## Edge Cases

1. **满级吃 STAR**:不掉落时替换;拾取时若 `star_level>=3` → 给 `STAR_CAP_SHIELD_SEC=3s` 护盾(**source `powerup_star_cap`**,独立计时),star_level 保持 3;播放"⭐→🛡"专属转换反馈。连续满级吃星按 remove+add 重置为满 3s。
2. **护盾期间再吃 SHIELD**:refresh 语义 = `remove_invulnerability("powerup_shield")` + 重新 add(底层 Timer 运行中改 wait_time 不重置周期,见规则 14),无敌时长重置为满 6s。护盾、满级星盾(`powerup_star_cap`)、Duang 无敌(`"duang"`)三者 source 独立、可并存,任一有效即无敌,互不影响计时。
3. **停滞期间再吃 FREEZE**:冻结时长重置为满 5s。停滞期间吃 AIRSTRIKE:空袭正常结算(冻结敌人可被处决)。
4. **冻结期间敌人被打死**:正常死亡、波次计数;掉落按普通规则(油桶/敌掉落),冻结不抑制。
5. **冻结期间敌弹**:悬停不动、寿命不减、**无害**(玩家穿过不受伤);冻结结束后敌弹恢复移动/寿命/伤害。冻结期间敌弹被激光/子弹摧毁正常销毁。
6. **空袭时场上有精英/Boss**:不处决,受 50 点 EXPLOSION 全额伤害;Boss 阶段逻辑归 Boss GDD。
7. **空袭不引爆油桶、不伤玩家**:空袭本体无 AoE 伤害到玩家;油桶在空袭后仍存活,玩家后续自己引爆的油桶若波及玩家,按爆炸系统正常自伤规则(护盾期间免伤)。
8. **道具掉落位置不可达**(墙内/地图外):敌人/桶掉落点本在可行走区;波次道具显式做 WALLS 层重叠检查 + 离玩家距离检查,不满足重选到战场中央安全点。
9. **道具超时与拾取同帧**:拾取优先(物理回调 body_entered 当帧处理,节点 free;寿命到期在 process 之后)。
10. **玩家死亡瞬间场上有道具**:道具继续计时/到期消失,不随死亡清理;重生后仍在(若未超时)。星级已按规则 10 降级。
11. **连锁爆炸多桶同帧判定**:同 action_id 连锁最多掉 2 个(F-3);受 `MAX_PICKUPS_ALIVE=8` 全局软上限兜底。
12. **星级跨关**:star_level 由 autoload PowerupDirector 持有,不随 Arena 释放重置;换关后新 Arena 武器组件从 PowerupDirector 读当前等级。
13. **返回主菜单/重开**:`reset_all()` 清 star_level=0、冻结状态、场上道具、玩家护盾 source。
14. **冻结时 Bomber 接触玩家**:其接触检测在 `_physics_process` 轮询内,冻结时 return 不引爆;解冻后若仍接触才引爆。
15. **同帧多伤害源致死玩家**:死亡事件幂等,star_level 只降 1 级。
16. **弹夹回弹中升级**:回弹速率每帧查询当前倍率(不缓存),升级后下一帧即按新速率回复(进行中的回弹不重置、只是速率变快)。
17. **0 敌人/0 油桶时空袭/FREEZE**:空袭纯视觉反馈无伤害(无报错、无能量、无掉落);FREEZE 无敌人时仅进入/退出冻结状态,无副作用。
18. **暂停菜单期间冻结/道具寿命**:冻结剩余与 Pickup 寿命均为 delta 累加(PAUSABLE),暂停时不流逝;hit-stop(time_scale 0.8)期间随 delta 慢放。玩家不会因开菜单"白等掉"冻结时间。
19. **波次保底覆盖与权重表无关**:`wave_drop_overrides` 命中的波次((1,1)=STAR、(3,2)=AIRSTRIKE)忽略权重抽取直接掉指定 kind;override 道具同样受 10s 寿命、同场上限、可达性检查约束。战役重开/换战役时 override 状态按关卡数据重新生效,无需 Director 记忆。

## Dependencies

- **Main Weapon (#2, `main_weapon.gd`/`main_gun_config.gd`)**:读星级倍率算 effective 伤害/连发/回弹/弹速;**Lv2 弹头小爆炸**新增(子弹命中点 AoE,复用 F-7 + 引爆油桶)。
- **Charged Weapon / 激光 (#3, `laser_weapon_component.gd`)**:读星级倍率算激光伤害(`_final_beam_damage`)。
- **Resources / 能量经济 (#13, `resources.gd`)**:(a) `_gain_energy` 内部乘星级能量获取倍率(作用所有能量来源,含 Duang 与空袭基础能量);(b) 新增 feedback_profile=AIRSTRIKE 第三档,语义逐条见规则 15:基础能量 10(普通击杀类)、无连击倍率/计数、无连锁/近距离/弱点奖励、无助攻。改动点在 `_grant_kill`(resources.gd:327-390)combo 递增与 chain_bonus 计算前插入分支。
- **Damage Resolution / DamageableComponent2D (#12)**:SHIELD 复用 add_invulnerability + 无敌信号,**契约扩展(立 ADR)**:refresh 语义 = remove_invulnerability + add_invulnerability(Timer 运行中改 wait_time 不重置周期,见规则 14);**需新增 `has_invulnerability_source(name)->bool`**(当前代码不存在);空袭/小爆炸走 take_damage;HEAL(第二批)需新增 `heal(amount)`(当前不存在)。
- **Explosions (#5)**:订阅 `explosion_detonated`(ExplosionEvent 带 action_id,逐桶爆炸逐帧发事件)做油桶掉落与连锁上限计数;Lv2 弹头小爆炸复用 F-7 衰减(含 epsilon),建议以虚拟爆炸实体走爆炸管线(ADR);**空袭不调用 trigger_explosion、不遍历 explosives 组**(收窄)。
- **Enemies (#10, red_turret/enemy_tank/bomber)**:冻结在三者 `_physics_process` 开头查 `is_world_frozen()`(Bomber 的接触引爆在 move_and_slide 后的 `_process_contacts` 读 slide collision,early-return 有效);空袭经 take_damage 致死无需直接调敌人方法;精英 `is_elite` 字段 M3 加。**三种敌人无公共基类——冻结/精英/空袭借此抽敌人接口/基类(立 ADR,M3 前完成)。**
- **Bullets (`bullet.gd`)**:敌弹冻结时暂停移动/寿命(delta 累加器);**伤害抑制必须在 `_on_body_entered`/`_try_hit` 信号回调入口加冻结守卫(或 monitoring=false 切换),`_physics_process` early-return 压不住 body_entered 信号(bullet.gd:52,135-169,代码实证)**;Lv2 玩家弹头命中触发小爆炸(直击目标排除、油桶 0.5r 内圈引爆)。
- **Waves / GameDirector / Arena**:`wave_completed` 接波次保底掉落(含 `wave_drop_overrides` 强制 kind);Arena 新增 **`enemy_killed(pos, is_elite, feedback_profile)`** 信号(替代私有 `_register_enemy_killed(pos, vfx_radius)`,VFX 留在 Arena 死亡回调),PowerupDirector 按 profile=AIRSTRIKE 过滤掉落;波次道具的位置计算/物理空间查询在 Arena 内完成(autoload 无战场尺寸);`level_changed`/返回菜单接 `reset_all()`;Arena 生成/持有 Pickup 节点,`reset_all()` 遍历 `"pickups"` 组兜底 free。
- **改动量诚实声明(给 producer 排期)**:星级倍率横切 6 轴 × 3 处代码——main_weapon.gd(damage/cooldown/regen/speed,其中 cooldown 与 regen 在 `_physics_process` 每帧查询)、laser_weapon_component.gd:387、resources.gd `_gain_energy`;非轻量改动。PowerupDirector autoload 顺序置于 Resources 之后。
- **HUD (#18)**:星级军功章图标(0-3)、护盾/冻结剩余反馈、拾取飘字。
- **Config Data-driven**:新增 `PickupConfig`(+可选 `PickupTableConfig`)`extends BaseConfig` + `config/pickups.tres`,注册进 `catalog_manifest.tres`;倍率表用每轴 `Vector4`。
- **Local Co-op (#7)**:双人道具归属/星级共享与否由 #7 定义,本 GDD 仅单人。
- 反向依赖:上述系统此前不感知道具;本 GDD 增加的都是"查询倍率/查询冻结/被 take_damage"的单向挂钩,不改既有冻结契约(ADR-0013 爆炸签名不变;TR-dam-004 的扩展见规则 14)。

## Tuning Knobs

| Knob | 默认 | 安全范围 | 影响 |
|---|---|---|---|
| `MAX_STAR_LEVEL` | 3 | 2–4 | 成长上限 |
| 星级倍率表(6 轴 × 4 级, Vector4) | 见 F-1 | 伤害 1.0–1.6 / 间隔 0.65–1.0(须 >0) / 能量 ≤1.3 | 成长曲线;间隔 ≤0 会射速无穷(validate 拒绝) |
| `STAR_SHELL_BLAST_RADIUS`(Lv2 弹头爆炸) | 70 px | 50–110 | Lv2 起小爆炸范围;敌人受伤内圈 0.8 全额(F-7) |
| `STAR_SHELL_BARREL_TRIGGER_RADIUS`(小爆炸引爆油桶半径) | 35 px(=0.5r) | 25–70 | 仅命中点此半径内油桶被小爆炸引爆;收窄保引桶战术 |
| `STAR_DEATH_PENALTY_LEVELS` | 1 | 0–2 | 玩家死亡降星级数(0=死亡不掉星) |
| `STAR_CAP_SHIELD_SEC` | 3 | 2–5 | 满级吃星兜底护盾(source `powerup_star_cap`) |
| `SHIELD_DURATION_SEC` | 6 | 3–10 | 护盾无敌时长(护盾免疫伤害、击退照常) |
| `AIRSTRIKE_HEAVY_DAMAGE` | 50 | 30–80 | 空袭对精英/Boss 伤害(普通敌始终处决) |
| `FREEZE_DURATION_SEC` | 5 | 3–6 | 停滞冻结时长 |
| `LIFETIME_SEC` / `BLINK_BEFORE_EXPIRY_SEC` | 10 / 3 | 6–15 / 2–4(BLINK<LIFETIME) | 道具寿命/闪烁 |
| `DROP_CHANCE_BARREL` | 0.10 | 0.05–0.25 | 单桶掉宝率 |
| `DROP_CHANCE_NORMAL_ENEMY` | 0.05 | 0.02–0.12 | 普通敌掉宝率(空袭击杀不触发) |
| `DROP_CHANCE_ELITE` | 1.0 | 0.5–1.0 | 精英保底(M3 生效) |
| `MAX_DROPS_PER_CHAIN` | 2 | 1–3 | 同一连锁最多掉道具数 |
| 掉落权重 STAR/SHIELD/AIRSTRIKE/FREEZE | 38/25/15/22 | 各 5–60,和>0 | 掉宝构成;STAR 38 保 1 死玩家 L3 中期满星(实算见规则 18) |
| `wave_drop_overrides` | {(1,1):STAR, (3,2):AIRSTRIKE} | 数据驱动字典,可空 | 波次保底强制 kind;键=(level_index, wave_index);保首升与空袭体验 |
| `PICKUP_SPAWN_CLEAR_PX` | 200 | 120–400 | 波次道具与玩家最小间距(防掉脸上);须 < 战场半宽 |
| `MAX_PICKUPS_ALIVE` | 8 | 4–12 | 同场道具软上限(Director 维护有序 active-list,O(1) 挤出最旧) |
| 道具可被摧毁开关 | false(MVP) | bool | 未来"子弹/爆炸可打掉道具" |

## Acceptance Criteria

> 逻辑项为 GUT 单测(BLOCKING);集成项需场景树/物理帧推进(BLOCKING);视觉/闪烁为人工走查(ADVISORY)。概率类用注入 RNG/mock 确定性验证。
>
> **测试缝清单(实现时必须提供)**:
> - `PowerupDirector.test_set_rng(rng)` — 注入确定性 RNG;
> - `PowerupDirector.test_set_star_level(level)` — 直接设置星级(AC-6/7/28 需要);
> - `PowerupDirector.test_set_time_msec(ms)` / `test_advance_time(ms)` — 操纵冻结/寿命内部时钟(冻结与寿命均为 delta 累加器,禁止墙钟断言);
> - config 注入(PickupConfig 构造注入);
> - `DamageableComponent2D.has_invulnerability_source(name) -> bool` — **当前代码不存在,需新增**(现有 `get_invulnerability_remaining_ms(source)>0` 可临时等价,但新 seam 须在 #12 契约扩展时一并加入);
> - `Pickup.get_remaining_time()/is_in_blink_phase()`;
> - 纯逻辑抽测单元:`PowerupDirector._should_drop(chance)->bool` 与 `_pick_kind(weights)->PickupKind`(掉落决策与权重抽取不依赖场景,AC-17/19 直接单测);
> - `PowerupDirector._test_reset()`。
>
> **条件性 AC**:AC-10/12 的"能量第三档/连击不增"断言依赖 #13 Resources 第三档实现、AC-10/14/15 的 mock 敌人依赖敌人公共接口 ADR——它们不阻塞本 GDD 批准,但阻塞对应实现故事,实现故事中必须先落 ADR。

**星级成长(逻辑单测)**
- AC-1:连续 `apply_pickup(STAR)` 3 次,star_level 0→1→2→3;第 4 次 star_level 仍为 3 且玩家获得 source=**`powerup_star_cap`**、时长 `STAR_CAP_SHIELD_SEC` 的无敌(满级兜底,单一确定行为);在已有 `powerup_shield`(剩余 >3s)时吃满级星,两个 source 并存、`powerup_shield` 剩余时长不被缩短。
- AC-2:star_level=0 时主炮/激光各轴 effective == base(逐轴断言,M1 零回归)。
- AC-3:`get_star_multiplier(axis, level)` 逐轴逐级 == F-1 表值(6 轴 × 4 级);level 越界(4 / -1)clamp 到 3 / 0。
- AC-4:玩家死亡 star_level N→max(0,N-1)(3→2、0→0);同帧两次致死事件只降 1 级。
- AC-5:调换关钩子后 star_level 保留(冻结/护盾等局内状态随 Arena 释放清理);调 `reset_all()`(返回主菜单/重开战役)后 star_level=0、`is_world_frozen()`=false、场上 `"pickups"` 组节点数为 0(**责任归属:`reset_all()` 由 Director 遍历组 free 场上道具——Arena 场景释放只覆盖正常换关路径,返回菜单不换场景时需要 Director 兜底**)、玩家 `powerup_shield` 与 `powerup_star_cap` 两个 source 均清除。
- AC-6:升级后共享 MainGunConfig 实例字段不变(断言 config 升级前后相等);武器下一发子弹伤害 == base×mult(证明运行时读取)。
- AC-7(**集成**):`test_set_star_level(2)` 后发射主炮子弹命中中心敌人,场景含:中心目标、60px 邻敌(衰减带)、56px 边界敌、70px 边界外敌、35px 内油桶、35~70px 环带油桶、玩家。断言:(a) 中心目标**仅受直击伤害一次**(22.5),EXPLOSION 类伤害事件对其为 0 次——无单发双吃;(b) 60px 邻敌受 `shell_damage×falloff(60,70)`;(c) 56px(0.8r)敌人受全额(epsilon 规则同 F-7);(d) >70px 敌人无伤;(e) 35px 内油桶 `trigger_explosion` 被调 1 次,环带油桶 0 次;(f) 玩家 HP 不变;(g) `test_set_star_level(1)` 同场景:邻敌无伤、油桶 0 次调用。

**即时道具(逻辑单测 + 集成)**
- AC-8(**集成**,需物理帧推进):SHIELD 后 `is_invulnerable()`=true 且 `has_invulnerability_source("powerup_shield")`=true(该 seam 为 #12 新增);`test_advance_time` 推进超过注入短时长后 false;期间 DIRECT/EXPLOSION/RAM 伤害均不扣血;击退仍施加(断言位置/速度被推)。
- AC-9(**集成**):护盾剩余 t 时再吃 SHIELD,无敌总时长重置为 SHIELD_DURATION(非叠加;内部走 remove+add,不断层);SHIELD 与 Duang 无敌并存,SHIELD 到期后 Duang 仍在则 `is_invulnerable()` 仍 true;`powerup_star_cap` 与 `powerup_shield` 并存时各自独立计时。
- AC-10(逻辑,mock 敌人;能量断言部分为**条件性 AC**,依赖 #13 第三档与敌人接口 ADR):N 个普通敌(组"enemy"、非精英)调 AIRSTRIKE 后,每个 `take_damage` 被调 1 次且致死(走死亡路径:波次计数减少);1 个精英 mock 受 `AIRSTRIKE_HEAVY_DAMAGE`(50)点 EXPLOSION(explosion_radius=0 → factor=1.0)且不死;所有 take_damage 调用 `feedback_profile == AIRSTRIKE(5)`、`damage_type == EXPLOSION`。能量断言:每个处决给 **10** 点基础能量(普通击杀类)×星级倍率、combo 计数不增、无连锁/近距离/弱点加成、无助攻。
- AC-11(逻辑):AIRSTRIKE 后 `"explosives"` 组油桶状态不变(未被引爆、`trigger_explosion` 0 次);空场景空袭玩家 HP 不变、无报错。
- AC-12(逻辑):AIRSTRIKE 处决的敌人发出的 `enemy_killed` 信号携带 `feedback_profile == AIRSTRIKE`,PowerupDirector 收到后 `_should_drop` **0 次调用**(普通击杀同信号 profile 为默认值时正常判定);能量断言见 AC-10。
- AC-13(**集成**,经 `test_set_time_msec`/`test_advance_time` 确定性推进,禁止墙钟等待):FREEZE 后 `is_world_frozen()`=true;`test_advance_time(FREEZE_DURATION×1000 - 1)` 仍 true、再推进 1ms 转 false;期间再吃 FREEZE 剩余重置为满时长;暂停菜单(process paused)期间推进真实时间冻结不流逝。
- AC-14(集成,以物理帧数计:N = physics_ticks_per_second × 秒数,不按墙钟):冻结期间红炮塔 60 帧内不开火(无新敌弹)、敌方坦克位置不变、Bomber 接触玩家不引爆、EnemyTank 接触玩家不造成 RAM 伤害。
- AC-15(集成):冻结期间敌弹位置不变、寿命(累加器)不减;玩家坦克穿过/接触冻结敌弹**不受伤且敌弹不消失**(信号入口守卫生效:`_try_hit` 冻结期 return,或 monitoring=false 方案二选一,由 ADR 敲定);玩家子弹正常移动并能击杀冻结敌人;冻结期间油桶仍可被玩家引爆。
- AC-16(集成):冻结到期后敌人恢复移动/开火、敌弹恢复移动与伤害。

**掉落与拾取(逻辑 + 集成)**
- AC-17(逻辑,纯逻辑经 `_should_drop`/`_pick_kind` 单测):注入 mock rng 返回 0.05(<0.10)油桶爆炸→生成 1 道具;返回 0.15→0 个;模拟 N 次连锁桶事件,`_should_drop` 被调 N 次但同一 action_id 最多生成 2 个道具。
- AC-18(**集成**,需物理空间查询):注入 rng 返回 0.03(<0.05)敌人死亡→1 道具;0.08→0 个;`wave_completed` 信号必生成 1 个,且断言:与玩家距离 ≥ `PICKUP_SPAWN_CLEAR_PX`(200)、生成点不在 WALLS 碰撞层(用 Physics2DDirectSpaceState intersect_point 断言)、与战场中心距离 ≤ 配置的中央区域半径。
- AC-19(权重边界,确定性,单测 `_pick_kind`):mock rng 精确控制 t 值,断言 t=0/37.9→STAR、38/62.9→SHIELD、63/77.9→AIRSTRIKE、78/99.9→FREEZE(按 38/25/15/22 边界;t∈[0,100) 半开区间);权重全 0 的 config 被 validate 拒绝。
- AC-20(大样本,**ADVISORY** 非门禁):固定种子 RNG 抽 10000 次,各类占比与理论权重偏差 ≤2%(分布合理性检查;权重正确性以 AC-19 边界断言为准)。
- AC-21(**集成**,经 `test_advance_time` 推进寿命,禁止墙钟):Pickup 寿命到期后 `is_instance_valid()`=false;剩余 ≤BLINK 时 `is_in_blink_phase()`=true;模拟玩家 body_entered 触发对应效果且节点 free;模拟敌方 body_entered 无效果、节点存活。
- AC-22:同场道具达 MAX_PICKUPS_ALIVE 后新掉落使最早生成的道具 free(恰好达上限不挤出)。
- AC-23:道具不在 "damageable" 组、不接收 take_damage;子弹飞过/爆炸在道具位置后道具仍存活(除非拾取/超时)。
- AC-24:玩家死亡后已存在 Pickup 节点仍存活、继续倒计时(不被清理)。
- AC-25:拾取与超时同帧(剩余寿命恰 0 时玩家进入)走拾取路径(效果生效、节点 free)。

**数据驱动**
- AC-26:构造两个不同 PickupConfig(如 LIFETIME 5 vs 10、DROP_CHANCE_BARREL 0.5 vs 0)注入,行为差异与配置一致。
- AC-27:`PickupConfig.validate()` 对非法值返回错误:概率越界、权重全 0、时长 ≤0、BLINK≥LIFETIME、连发间隔倍率 ≤0、倍率表级数与 MAX_STAR_LEVEL 不符、MAX_PICKUPS_ALIVE<1、`STAR_SHELL_BARREL_TRIGGER_RADIUS > STAR_SHELL_BLAST_RADIUS`、`PICKUP_SPAWN_CLEAR_PX`≤0;合法值返回空错误。

**补充边界(本轮复审新增)**
- AC-28(逻辑):弹夹回弹进行中 `test_set_star_level` 升级,下一帧回弹速率立即按新倍率生效,已回弹量不重置(证明运行时逐帧查询倍率)。
- AC-29(逻辑):空场景(0 敌人、0 油桶)调 AIRSTRIKE / FREEZE 无报错、无能量、无掉落、无副作用;FREEZE 仅进入/退出冻结状态。
- AC-30(集成):`wave_completed(level=1, wave=1)` 生成的道具 kind 强制为 STAR、`wave_completed(3, 2)` 强制为 AIRSTRIKE(读 `wave_drop_overrides`);其余波次(如 (2,1))按权重表抽取;override 道具同样受寿命/同场上限约束。
