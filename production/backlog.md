# Backlog

*Created: 2026-08-24*
*Owner: Producer / 用户*

> 所有待办汇集于此。系统编号(#n)对应 design/gdd/systems-index.md。
> 垂直切片的 OUT 清单已全部迁入。每个里程碑开工前从这里认领条目;
> 不在当前里程碑 IN 范围的,即使玩的时候想到了也只记这里,不开工。

状态:`[ ]` 待办 / `[~]` 进行中 / `[x]` 完成 / `[cut]` 砍掉

> **当前 sprint**:Sprint-02 战斗循环 v2(`production/sprints/sprint-02.md`,
> 2026-12-01～12-14)。认领 CORE/CTRL 段;M3 敌人扩充在这之后开工(敌人要提供可弹反的子弹,
> 必须等循环定稿)。Sprint-01 手感层已并入 main(tag `sprint-01-feel`)。

---

## M1 — 关卡骨架(第一个开工)

| 状态 | # | 条目 | 说明 |
|---|---|---|---|
| [x] | 8 | 关卡推进流程 | 多关卡顺序、过关条件、关卡间过渡/横幅;从单 arena 3 波扩到多关卡串 |
| [x] | 17 | 关卡数据格式 | 关卡/波次数据驱动(config/资源),波次、布局、敌人组成可配 |
| [x] | — | 第一关 baseline | 第一关用常规敌人(侦测600/敌速180/无反风筝还手),教学向布局 |
| [x] | — | 关卡骨架测试 | 推进/过关/失败条件的 GUT 单测,延续 190 绿基线 |

## M2 — 街机道具(#6 强化 + #14 掉落拾取,合并闭环)

> GDD: design/gdd/powerups.md(**Approved 2026-08-31**,两轮 full 评审 + economy 单点复核)。
> 模型=经典坦克大战街机固定效果道具(非 roguelite 三选一);#19 三选一 UI 移出 MVP。
> 终定数值:权重 STAR38/SHIELD25/AIR15/FREEZE22;波次保底 (1,1)=STAR、(3,2)=AIRSTRIKE。
> 建议按故事 1→8 顺序(TDD,故事1 纯逻辑无场景依赖)。横切 ADR 在对应故事开头落。

| 状态 | # | 故事 | 说明 | 关键 AC / ADR |
|---|---|---|---|---|
| [x] | 6 | **故事1:PickupConfig + PowerupDirector 骨架** | PickupConfig(BaseConfig)+ validate、autoload(无 class_name、序在 Resources 后)、star_level 状态机、get_star_multiplier 查表、测试缝 test_set_rng/star_level/time_msec、delta 冻结时钟 | AC-1~4/19/27(41 单测全绿,2026-08-31) |
| [x] | 6 | 故事2:星级倍率接线 | main_weapon 4 轴(damage/cooldown/regen/speed,cooldown+regen 每帧查)、laser 1 轴、resources energy_gain 1 轴;运行时查询不污染共享 config | AC-2/3/6/28(9 单测全绿,2026-08-31) |
| [x] | 14 | 故事3:Pickup 实体 + 拾取/寿命 | Area2D("pickups"组、mask 只测玩家层)、body_entered 拾取、delta 寿命+闪烁标志、不被战斗摧毁、MAX_PICKUPS_ALIVE active-list(Arena 生成持有在故事4) | AC-21~25/AC-5 清场(11 集成测试全绿,2026-08-31) |
| [x] | 14 | 故事4:掉落来源 | Director 直订 CombatEventBus(combat_entity_died/explosion_detonated/player_lifecycle_changed);敌 5%/桶 10%(同 action_id 连锁上限2,失败 roll 不占预算)/波次保底1个;wave_drop_overrides 强制 kind(0-based 中继 +1);波次道具 PickupSpawnPlanner 中央盘拒绝采样(离玩家≥200/墙体点查/12 次兜底中心/堆叠微移);空袭 profile=5 过滤;is_elite 硬编码 false 留 M3 缝。场景胶接走实机手测清单 | AC-17/18/30;ADR-0016(22 新测试全绿,全量 279/279,2026-08-31) |
| [x] | 6 | 故事5:SHIELD + 满级兜底 | #12 add_invulnerability 加 refresh 参数(true=静默拆旧 Timer 不发 ended + 重建发 started,默认 false 保 TR-dam-004);新增 has_invulnerability_source();Director shield_granted/shields_cleared 信号(source=powerup_shield 6s / powerup_star_cap 3s 独立并存),Arena 接玩家组件;免伤+击退照常(tier-C 已有);reset_all 清双 source | AC-1/5/8/9;ADR-0017(14 新测试:5 TR + 2 Director + 7 集成,全量 292/292,2026-08-31) |
| [x] | 6 | 故事6:AIRSTRIKE | 新增 AirstrikeExecutor(静态 RefCounted):快照遍历组"enemy" take_damage(lethal=DamageConfig.max, EXPLOSION, profile=5, 共享 action_id) 走完整死亡路径;is_elite 注入谓词(M3 缝)精英吃 airstrike_heavy_damage=50 不死;只遍历 enemy 组故不碰 explosives、不伤玩家、空场景无操作;hit-stop 由 EXPLOSION 既有路径 + HitStopManager 同帧合并自动一次;#13 第三档能量(_grant_kill profile=5 早退分支:基础10/不增 combo/无 chain/近战/弱点/助攻,星级倍率照常;_grant_damage 同步早退);Director 发 airstrike_requested,Arena 持有 _tank 接线执行 | AC-10/11/12/17/29;ADR-0018(10 新测试:5 Resources 单测 + 4 集成 + 1 Director,全量 302/302,2026-08-31) |
| [x] | 6 | 故事7:FREEZE | 冻结时钟故事1已建并测;三敌 _physics_process early-return(红炮塔/坦克/Bomber 停瞄准/开火/巡逻冲撞);敌弹双点守卫(_physics_process 停移动+寿命累积 + _try_hit 伤害入口,防 body_entered 冻结仍触发);油桶不冻可引爆;重复拾取重置(时钟覆盖) | AC-13/14/15/16;ADR-0019(世界冻结守卫;敌人公共接口延 M3) |
| [x] | 8 | 故事8:Lv2 弹头小爆炸 | 虚拟爆炸实体走 #5 管线:ExplosionSystem.apply_shell_explosion(shell_damage=该发有效主炮伤害,radius/barrel 读 PickupConfig);直击目标 exclude 出爆炸集(无单发双吃);敌人 70px F-7 衰减(#12 take_damage 复用);油桶仅 0.5r=35px 内 trigger_explosion(新鲜 action_id 独立链);打墙也在墙点炸开;不发布 explosion_detonated | AC-7;ADR-0020(4 集成测试:AC-7 全场景+Lv1/反射/敌弹门控,全量 312/312 绿,2026-11-05) |
| [ ] | 18 | (HUD 依赖,非本里程碑) | 军功章 0-3 分级、护盾/冻结剩余、拾取飘字、⭐→🛡 转换反馈 | 随 #18 HUD 故事 |
| [cut] | 19 | 强化选择 UI | 三选一是 roguelite 模型,GDD 已明确 OUT MVP(反幸存者 Anti-Pillar) | — |
| [x] | — | 道具 GDD | powerups.md Approved(2026-08-31) | — |

## M3 — 敌人扩充(可与 M2 并行)

| 状态 | # | 条目 | 说明 |
|---|---|---|---|
| [ ] | 11 | 行为积木架构 | 反风筝机制做成数据驱动可挂组件;原型代码按生产标准重写,不迁移 |
| [ ] | 11 | 突击/精英兵 | 积木组合 2+3(压制弹幕 + 冲刺拉近),spike 验证最成立 |
| [ ] | 11 | 远程兵 | 远程对齐/压制类,单独或叠加 |
| [ ] | 11 | 伏兵/召唤 | 环绕刷怪(积木4)专属敌种,谨慎避免弹幕地狱 |
| [ ] | — | 敌种关卡曲线 | 积木随关卡逐步引入,第一关不出现反风筝 |
| [ ] | — | 敌人 GDD 更新 + 测试 | 新敌种配置/行为单测 |
| [ ] | — | **星级门控敌人**(未来) | 不同星级只能击毁特定敌人;低星级打不动高门控目标。用户 2026-11-30 提出,未定硬/软门控;M3 敌种之后再看,不插队当前手感 sprint |

## M4 — Boss 战

| 状态 | # | 条目 | 说明 |
|---|---|---|---|
| [ ] | 9 | 章节 Boss | 关底 Boss,有可识别的破防窗口 |
| [ ] | — | Boss 反馈 | Boss 血条(HUD #18)、命中/破防/击败 VFX/Audio |
| [ ] | — | Boss GDD + 测试 | Boss 阶段/破防公式单测 |

## M5 — 菜单与验收

| 状态 | # | 条目 | 说明 |
|---|---|---|---|
| [ ] | 20 | 暂停/菜单 | 暂停、关卡流程菜单(切片仅有 Esc 回菜单) |
| [ ] | 25 | 键位/音量设置 | 输入重映射 GDD 已就绪,落地 UI |
| [ ] | — | 单局进程保持 | 单关内状态保持(不做跨局存档 #22) |
| [ ] | 10 | 隐藏要素 | 隐藏房间(时间盒,可砍) |
| [ ] | 16 | 可破坏环境 | 可破坏墙体(时间盒,可砍) |
| [ ] | 23 | 音频收尾 | 跟关卡/Boss 内容同步补齐;VFX 归 FEEL 贯穿项 |
| [ ] | — | QA 收尾 | 3 局实机无阻断 bug;通关录像/截图归档 |

## FEEL — 手感打磨(贯穿 M1–M5)

> 手感不攒到 M5;每个 sprint 末过一句话判停。Juicee 是唯一手感层(ADR-0021),
> 所有效果走 `Feel` → `Juicee`,不得并行手写震屏/顿帧/粒子。
> 打击感按 **ADR-0022 的九通道 × 四档**建,不逐个加特效;禁用 Juicee preset。
> 施工视图见 `production/sprints/sprint-01.md`。

| 状态 | # | 条目 | 说明 |
|---|---|---|---|
| [x] | FEEL-00 | Juicee 落地 + 旧手感系统拆除 | 入库 `addons/juicee/` 并启用;新增 `Feel` 接线层;删除 HitStopManager 的 time_scale 写入、arena trauma 与 `_camera.offset` 写入;`battle_vfx` 只留弹孔/履带印;换 hitstop 测试。ADR-0021。**阻塞 FEEL-01～03** |
| [x] | FEEL-01 | 开炮:后坐 + 炮口焰 + 小震屏 | `arena.gd:687` → `Juicee.recoil` + 炮口 `burst` + `shake_camera`;数值进 `FeelConfig`。2026-11-07 实机判停通过;同日修复两 bug(后坐恒朝屏幕左、移动开炮炮口焰悬在原地)并经用户复验确认 |
| [x] | FEEL-02 | 命中:完整 T1 套件 | `hit_spark` + 有色 `flash` + `jelly_wobble` + `hit_stop` 60ms + 震屏 + 音高;弱点升档;激光豁免。ADR-0022。**2026-11-16 实机判停通过**;闪白 0.12→0.18 固化;弱点系统未实装免测;随机音高由 FEEL-09 取代。见 `qa/evidence/feel-02-t1.md` |
| [x] | FEEL-03 | 击毁:完整 T2 套件 | `burst` + `impact_ring` + 震屏 + `zoom_camera` 推拉 + 顿帧 + 音乐 duck;统一接管敌亡/油桶/坦克亡;同 `action_id` 只放一次。ADR-0022。**2026-11-30 实机判停通过**;冲击环与推拉于 11-27 判停中关闭(默认半径 0 / 倍率 1.0,字段保留可 F1 重开);见 `qa/evidence/feel-03-t2.md` |
| [x] | FEEL-07 | 子弹拖尾 | `Juicee.trail(bullet, …)` 挂子弹生成;让「高速」读得出来,又不遮挡瞄准线。**2026-11-07 实机判停通过**;残影数 8→2(默认值同步),见 `feel-tune-guide.md` |
| [x] | FEEL-04 | 调参 | `FeelConfig` + F1 面板(或 Remote Inspector 导出值);旋钮范围见 sprint-01。**2026-11-07 实机判停通过**;面板字段已改中英双行 |
| [ ] | FEEL-05 | 手柄震动 | 开炮/命中/击毁接 `Juicee.rumble`;手柄是本项目主输入 |
| [ ] | FEEL-06 | 受击/Duang/可访问性 | 玩家受击屏幕红闪+震屏、Duang 金环/冻结迁移;`reduced_motion`/`no_flash`/`no_screenshake` 接 M5 设置。**每个新通道落地时就带开关**,不攒到最后 |
| [x] | FEEL-08 | 星级手感 | **纯量变 + 每级显式表**(2026-11-30 定稿并判停通过):炮口粒子 0/4/8/12、拖尾残影 0/0/1/2;后坐/震屏/震动全级不变;不新增火星/冲击环/光柱(当日试玩判定出戏,已撤);星弹爆炸 T2 反馈本轮不做。子弹:伤害 20/24/30、间隔 0.45/0.40/0.35s、弹速 1000/1050/1100、弹药回复全平。**不含**升级瞬间的军功章/飘字/升级音效——归 #18 HUD。证据 `qa/evidence/feel-08-star.md` |
| [x] | FEEL-09 | 烧水音高:连续命中升温、停火冷却 | 热量模型取代随机 ±10%(FEEL-02 的 `vary_pitch` 保留为 A/B 对照)。音高 = `lerp(1.0, 天花板, 热度) ± 抖动`;叮声量 = `叮声最大音量 × 打出前热度`,冷枪首发无叮;随机模式无叮(≈更早原声)。参数 0.16 / 0.35 / 2.0 / 0.01 / 0.6 全部进 `FeelConfig`,F3 练习场面板可调。**2026-11-18 实机判停:选烧水**。见 `qa/evidence/feel-spike-01-boiling-pitch.md` |
| [ ] | SCORE-01 | 伤害数字 / 连击浮字 / 分数滚动 | ADR-0022 通道 9(`damage_number`/`floating_text`/`count_to`);需单独做可读性调校,Sprint-01 之后 |

## CORE — 战斗循环 v2(Sprint-02)

> 来源:`production/leo/inspiration/combat-loop/`(2026-11-30 讨论定稿)。
> 街机循环:能量条攒满 → 手动升阶 → 必杀技/破军 → 清零 → 再攒。
> 明确 NOT roguelike:无三选一、无随机词条、无永久局外成长。
> 设计细节与命名见 `production/sprints/sprint-02.md`。

| 状态 | # | 条目 | 说明 |
|---|---|---|---|
| [ ] | LOOP-01 | 能量条 + 升阶 | 每级独立能量 0–100%;LB 静止充能 20%/s、Duang +25%、⭐ 道具充满当前条;条满不自动升级,↑+充能键(键盘 W+Q / 左摇杆上+LB)升阶;满槽 5s → 掉 50% → 15%/s 至 0,不降级;死亡回 LV0、能量清零。**换关能量与等级都清零**(每关从 LV0 重新开始) |
| [ ] | LOOP-02 | LV1–3 必杀技 | **扇火**(LV1,`sw`,三连扇形炮)、**八方**(LV2,`asdw`,环形弹幕)、**疾影**(LV3,`asdad`,冲刺三枪+小蓄能激光,200px、不穿地形、无敌、约 3s 演出后统一结算);满槽可放、不消耗、可连放;触发键为**攻击键**(非 Duang);疾影无目标不释放 |
| [ ] | LOOP-03 | 破军(个人强化) | LV3+满槽 LB+RB:5s 无敌 + 穿透冲击波;能量清零但保持 LV3 |
| [ ] | LOOP-04 | 超武神究极混元炮(合体技) | 双人 LV3 同时充能:两车传送屏幕底部、向上合体炮 3s(无敌不可动、右摇杆控向)+ 两人破军 5s;消耗两人能量、不降级。**依赖 P2 输入,P2 未落地则拆出** |
| [ ] | CTRL-01 | 自动射击 + 锁定 | **Sprint-02 不认领(用户 2026-11-30 决定先去掉)**;后续单独评估:默认锁最近敌人、右摇杆换锁、R3 切换自动/手动、地形遮挡平衡 |
| [ ] | CTRL-02 | 手柄按键映射 | 左摇杆移动、**右摇杆射击(手动瞄准+按住连发,蓄力时改选大招/合体炮方向)**、B Duang、LB 充能;键盘等价(鼠标瞄准+左键射击、W+Q 升阶) |

## 可读性与地图(2026-11-05 试玩反馈,待排期)

> 来源:FEEL-00 实机试玩。三条反馈分属三个不同层,不要混成一个任务做。

| 状态 | # | 条目 | 说明 | 归属 |
|---|---|---|---|---|
| [ ] | READ-01 | 屏外敌人方向指示 | 战场 2432×1664,相机 zoom 1.1 仅显示约 1745×982(≈52% 战场),敌从 8 个边缘刷点进场,常在屏外。经典《坦克大战》是**固定单屏**全场可见,本项目改成了跟随相机,这是"不知道敌人在哪"的根因。最小方案:屏幕边缘画敌方向箭头(HUD 层),不改关卡布局 | **当前可做**(纯 HUD/相机,Sprint-01 禁区之外) |
| [ ] | READ-02 | 镜头取景:跟随 vs 固定单屏 | 备选:拉远到接近全屏 / 把 FLOOR_HALF 缩到一屏。会影响坦克视觉大小与关卡布局,需先定方向再动手 | 地图 sprint(需先定方向) |
| [ ] | MAP-01 | 地图密度与掩体布局 | 现 `ArenaFloor` 为程序化沙地 + 十字路 + 少量板条箱,大面积空旷。需砖/钢/草分区、掩体与走位路线设计。属关卡设计 + 资产铺陈,非一两小时能收 | **后续独立 sprint**(Sprint-01 明确不碰关卡布局) |
| [ ] | FEEL-02b | 命中反馈"一般般" | FEEL-00 后命中只有火花+闪白+震屏,**没有顿帧**;顿帧通常是"打实了"的主要来源。诊断已升级为 ADR-0022 的九通道 × 四档方案 | 已并入 FEEL-02、FEEL-07 |

## 基建债(跟着里程碑还)

| 状态 | 条目 | 来源 |
|---|---|---|
| [ ] | 碰撞层 ADR(0x4 魔法掩码) | enemies/explosions review |
| [ ] | 子弹 CCD(高速穿透薄墙) | review follow-up |
| [ ] | `_velocity` 封装 | review follow-up |
| [ ] | 敌人共享基类/契约正式化 | enemies-system review |
| [ ] | 刷怪规范 | enemies-system review |
| [ ] | damage-resolution #12 / resources #13 GDD 修订 | systems-index 标记 Needs Revision |
| [ ] | `battle_vfx` 拆分:瞬态效果归 Juicee,弹孔/履带印独立 | FEEL-00 |
| [ ] | ADR-0014 归档(被 ADR-0021 取代) | FEEL-00 |

## MVP 之后(OUT —— 本期不开工)

| # | 条目 |
|---|---|
| 7 | 本地双人同屏(含 #15 双人 Camera) |
| 21 | 永久/跨局成长 Meta-Progression |
| 22 | 跨局存档 |
| — | 多 Boss / 更多关卡 / 大量强化等内容量扩展 |
| — | 世界地图/关卡选择地图 |
