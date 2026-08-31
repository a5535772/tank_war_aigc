# Review Log — powerups.md（街机道具 / Arcade Pickups）

系统：#6 Upgrades / Power-ups + #14 Loot / Pickups（合并为一个街机道具成长闭环 GDD）
范围信号：L（多系统集成：武器×2、Resources、Damage Resolution、爆炸、敌人、子弹、波次/Arena；需 3 个 ADR）

---

## Review — 2026-08-28 — Verdict: NEEDS REVISION（第 1 轮，full）

Specialists: game-designer, systems-designer, economy-designer, qa-lead, godot-specialist + creative-director 综合。
Blocking items: 9 | Recommended: 若干
Prior verdict: 无（首评）

**Summary（creative-director 综合）：**
街机拾取方向正确、反 roguelite 立场清晰，但初稿存在一个"一键胜利"失衡点（空袭全屏处决+引爆全部油桶+掉宝循环）、
一条纯数字成长违反"升级必须可见"支柱(Pillar2)、以及若干实现硬伤（空袭直接调 on_death 绕过死亡管道、
护盾同源刷新与 TR-dam-004 冲突、冻结时长偏长且敌弹冻结后仍伤人）。经济上 STAR 权重 40% 导致 L2 末即满星、
L3 全程溢出。要求收窄空袭、给星级加可见行为、压权重、补齐测试缝与缺失 AC。

**9 项阻塞 → 修订（已在同次修订全部落地，待复审核验）：**
1. 空袭收窄：规则 15 —— 不引爆油桶（不碰 explosives 组）、空袭击杀不触发 5% 掉落、击杀只给基础击杀能量
   无连击（Resources 新增第三档）、普通敌 take_damage(9999, EXPLOSION, profile=AIRSTRIKE=5) 走完整死亡路径、
   精英/Boss 50 伤、权重 20→15 稀有。
2. STAR 权重 40→25；权重表定稿 STAR25/SHIELD30/AIRSTRIKE15/FREEZE30（满星预期落 L3 中期；AC-20 ±2% 大样本校验）。
3. 星级可见成长：新增 F-2 + 规则 13 —— Lv2 起主炮弹头命中产生 70px 小爆炸（F-7 衰减、可引爆范围内油桶、
   不伤玩家）；军功章 level-1~3 + 坦克炮管/车身外观分级；拒绝双发（归弹型切换 GDD）、拒绝拆枪星/激光核心（roguelite 漂移）。
4. 满级兜底：删除"掉落时重掷"，统一为拾取时判定 —— 满级吃 STAR 给 3s 护盾(STAR_CAP_SHIELD_SEC)，
   star_level 保持 3（AC-1 单一确定行为，消除"或"）。
5. 冻结敌弹：冻结期间敌弹无害悬停（跳过伤害判定）、寿命改 delta 累加器（非 Timer）、
   Bomber 接触检测改 _physics_process 轮询、油桶不冻可主动引爆（规则 16、AC-14/15/16）。
   **时长：creative-director 建议 3s，用户拍板保留 5s（FREEZE_DURATION_SEC=5）。**
6. 护盾契约：规则 14 声明对 #12 的契约扩展 —— add_invulnerability 增加 refresh:bool 参数（默认 false
   不破坏 TR-dam-004，护盾传 true）或 remove+add；实现时立 ADR 并补 TR-dam 测试。护盾免疫伤害、击退照常。
7. 能量倍率：F-1 能量获取倍率 Lv3 从 1.50 压到 1.30（原与激光伤害 1.45 相乘使激光总强化≈2.2× 反超主炮），
   并明确该倍率作用于全部能量来源（主炮/Duang/激光）。
8. 掉落节奏/防爆屏：波次清空固定道具掉"战场中央偏随机"+ 可达性/离玩家距离检查（规则 17、AC-18）；
   同一连锁(action_id)最多掉 2 个(MAX_DROPS_PER_CHAIN)（F-3、AC-17）。
9. QA 可测性：AC 从 24 重写为 27 条，逻辑单测/集成分层、消除"或"、补缺失边界（reset_all 清字段、
   不可达点重定位、冻结击杀掉落、拾取 vs 超时同帧、死亡不清道具、同场上限挤出等）；
   声明测试缝 test_set_rng / config 注入 / has_invulnerability_source / Pickup.get_remaining_time+
   is_in_blink_phase / _test_reset；统计容差 ±2%；validate() 边界（权重和>0、连发间隔倍率>0 等）。

**用户拍板与 CD 建议的分歧（复审时以用户决定为准）：**
- 冻结时长：CD 建议 3s，**用户决定 5s**（GDD 已写 5）。
- 空袭：用户选"收窄（不炸桶+稀有）"，与 CD 一致。
- 星级：用户选"Lv2 弹头小爆炸+外观分级"，与 CD 一致。

**架构阶段跟进（不卡 GDD，实现时立 ADR）：**
- 敌人公共接口/基类（red_turret/enemy_tank/bomber 现无基类，冻结/精英/空袭需统一挂钩）。
- 世界冻结架构（PowerupDirector.is_world_frozen() 轮询 vs process_mode；选定轮询 early-return）。
- PowerupDirector 归属（autoload 跨关持久 star_level，不带 class_name；Pickup 节点由 Arena 生成持有）。

**复审重点（新会话 /design-review 逐项核验）：**
- 空袭收窄后是否仍有"一键胜利"残留（不炸桶是否真的保住了油桶涌现玩法）。
- F-2 Lv2 弹头小爆炸数值（半径 70 / 内圈 0.8）是否过强（尤其可引爆油桶带来的连锁）。
- 5s 冻结 + 敌弹无害是否让 L3 波次过于被动（CD 原始顾虑，用户已接受）。
- 27 条 AC 是否全部可独立断言、测试缝是否足够。

---

## Review — 2026-08-31 — Verdict: NEEDS REVISION（第 2 轮，full 复审）

Specialists: game-designer, systems-designer, economy-designer, qa-lead, godot-specialist + creative-director 综合。
Blocking items: 10（跨专家去重） | Recommended: 7
Prior verdict resolved: **是** —— 首轮 9 项阻塞经逐项核验全部真实落地、方向正确（CD 确认），无"一键胜利"/支柱冲突类设计残留。

**Summary（creative-director 综合）：**
首轮修订质量高，本轮问题全部属于两类：①**规格精度**——godot-specialist 用代码逐条验证发现"按现文写法程序员必实现错"（冻结敌弹无害靠 _physics_process early-return 压不住 body_entered 信号；护盾 refresh 底层 Timer 改 wait_time 不重置周期；enemy_killed 信号不带 profile 则空袭击杀无法过滤掉落）；②**经济数值**——economy-designer 用实测关卡数据（58 敌/45 桶/8 波）+ 83% 现实拾取率 + 死亡惩罚代入，净 STAR 仅 ~1–2.2 颗/战役，满星常到不了、L1 全程 Lv0，与 GDD 自称的"满星落 L3 中期"矛盾。修一轮即可过，无需 MAJOR REVISION。

**10 项阻塞 → 已在同次修订全部落地（待 economy 单点复核曲线）：**
1. 冻结敌弹伤害抑制改为信号入口守卫（_on_body_entered/_try_hit 冻结 return，敌弹冻结期不 free）或 monitoring=false（ADR 二选一）；删除"physics 帧 return 挡信号"的错误选项（规则16/F-4/AC-15）。
2. F-2 直击目标排除出小爆炸结算（修单发双吃 DPS~404 bug）；AC-7 断言直击目标爆炸伤害事件 0 次。
3. F-2 声明 F-7 epsilon（explosion_boundary_epsilon_px）；AC-7 加 56/70px 边界断言。
4. 空袭能量第三档逐项写死：基础 10（普通击杀类）、无连击倍率/计数、无连锁/近距离/弱点/助攻、星级倍率照常（规则15）。
5. enemy_killed 信号定版为 (pos, is_elite, feedback_profile)，PowerupDirector 按 AIRSTRIKE 过滤掉落（规则17/AC-12）。
6. 满级兜底护盾改独立 source `powerup_star_cap`（与 powerup_shield 并存互不刷新）；refresh 行为语义写死 = remove_invulnerability+add（规则11/14/Edge1-2/AC-1/9）。
7. **经济修法（用户拍板：两项都上）**：权重 STAR25→**35**（SHIELD/FREEZE 各 25、AIR 15）+ 波次脚本化保底 wave_drop_overrides：(1,1)=STAR、(3,2)=AIRSTRIKE；预期净 STAR ~3.5–4.2，L1 中后段 Lv1、L3 中期满星、死 2 次仍达 Lv2（规则17/18、F-3、AC-19/30）。
8. 冻结/寿命时钟改 delta 累加（PAUSABLE：暂停不流逝、随 hit-stop 慢放）；新增测试缝 test_set_time_msec/test_advance_time；AC-8/13/21 重分类集成（F-4/Edge18）。
9. AC-18 数值化（距玩家 ≥ PICKUP_SPAWN_CLEAR_PX=200、WALLS 层 intersect_point）；PICKUP_SPAWN_CLEAR_PX 补入 Tuning 表；AC-20 降 ADVISORY。
10. 测试缝补全：has_invulnerability_source 标注"#12 需新增"；补 test_set_star_level、_should_drop/_pick_kind 纯逻辑单元；AC-7 重分类集成；AC-10/12 标条件性 AC（依赖 Resources 第三档 + 敌人接口 ADR）；新增 AC-28（回弹中升级）/29（空场无副作用）/30（波次保底）。

**用户拍板（3 项设计数值决策，全部选推荐项）：**
- STAR 经济：权重 35 + 首波保底 STAR，两项都上。
- Lv2 炸桶：油桶引爆收窄 0.5r=35px（STAR_SHELL_BARREL_TRIGGER_RADIUS，敌人受伤仍 70px 全半径 F-7）+ 直击双吃修复，两修兼容。
- 空袭保底：L3 W2 波次掉落强制 AIRSTRIKE（零体验率 17%→0）。
- 冻结时长 5s：CD 不再翻案（油桶不冻 = 反打窗口）；附 MVP playtest checkpoint（若 L3 高压波玩家普遍龟缩则降 4s）。

**CD 分歧裁决记录：**
- STAR 经济分歧：game-designer（全拾取理想假设称曲线健康）vs economy-designer（实数据+83% 拾取+死亡惩罚）→ CD 采 economy，数据代入方为对。
- 规格 blocker 现在修、实现战术进 ADR：判据"不写程序员会实现错"的进 GDD（信号守卫/remove+add 语义/信号签名/测试缝）；"写哪种都对、只影响工程质量"的进 ADR（虚拟爆炸实体、active-list、autoload 顺序、波次道具位置归 Arena、敌人公共基类）。

**下一步（CD 建议）：** 无需第三轮全量评审；新会话 /clear 后由 economy-designer 单点复核权重 35 + 双保底的星级曲线（复核点：净 STAR 期望、Lv1/Lv2/Lv3 到达时机、死亡 0/1/2 次分档），通过即标 APPROVED。实现侧待立 ADR：护盾 refresh 契约扩展（#12）、敌人公共接口/基类（#10，M3 前）、冻结信号守卫方案、PowerupDirector autoload。

---

## Re-verify — 2026-08-31 — economy-designer 单点曲线复核 + 终调 → Verdict: **APPROVED**

Blocking items: 1（轻微节奏偏差）| 复核方式：economy-designer 分来源×权重×拾取率精算（独立会话，非全量评审）

**复核结论（实测数据 58 敌/45 桶/8 波再核实无误）：**
- 权重 35 版净 STAR ≈ 4.68 颗/战役：0 死 L2 末满星 ✅；2 死稳在 Lv2 高位(~2.68) ✅；空袭零体验率 17%→~2% ✅。
- 唯一偏差：1 死普通玩家满星点落在 **L3 最终波(W3)** 而非 GDD 注释自称的"L3 中期"，差约 0.4 颗星。
- 次要观察：1 死玩家 L1 结束仍 Lv0（首波保底星净拾取 0.9<1）——街机死亡倒退经典手感、L1 教学关压力最低，判定可接受；L1 防御道具期望 0.95（~39% 玩家 L1 裸奔），教学关可接受。

**终调（用户拍板：方案 A）：** 权重 STAR 35→**38**、FREEZE 25→**22**（SHIELD 25 / AIR 15 不变，和=100）。净 STAR +0.4，1 死玩家满星点提前到 L3 中期(W2末~W3)，与 GDD 自述吻合；FREEZE 降 3 点防御总量无感。已同步：规则18 权重+实算依据、F-3 边界区间([0,38)STAR/[38,63)SHIELD/[63,78)AIR/[78,100)FREEZE)、Tuning Knobs、AC-19 边界断言。

**最终裁决：APPROVED** —— 两轮 full 评审（轨迹 9→10 阻塞，全部修订落地）+ economy 单点复核终调。设计层无残留阻塞。

**实现侧待立 ADR（不阻塞 GDD，进入实现故事时落）：**
1. #12 Damage Resolution：`add_invulnerability` refresh 契约（语义=remove+add）+ 新增 `has_invulnerability_source(name)` + TR-dam 测试。
2. #10 Enemy：三敌人公共接口/基类（冻结 early-return、is_elite、空袭判定），M3 精英前完成。
3. 冻结方案：敌弹伤害信号入口守卫（`_try_hit` 冻结 return）vs `monitoring=false` 二选一敲定。
4. PowerupDirector autoload（顺序在 Resources 后、不带 class_name）；Pickup 由 Arena 生成持有、位置/物理查询在 Arena。
5. Lv2 小爆炸以虚拟爆炸实体走 #5 爆炸管线（instigator/action_id 继承、直击目标排除、油桶 0.5r 引爆）。
6. #13 Resources：`_grant_kill` 加 AIRSTRIKE 第三档分支（基础 10、禁一切加成、星级倍率照常）。
7. Arena 信号定版 `enemy_killed(pos, is_elite, feedback_profile)`。
8. Playtest checkpoint：L3 高压波 FREEZE 后玩家是否仍主动进攻（否则 FREEZE_DURATION_SEC 5→4）。
