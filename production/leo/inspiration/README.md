# Leo 灵感池（Inspiration）

> 来自与 deepseek / 其他会话的对话。这里是**想法卡片**，不是排期、不是规格书、也不是 backlog 条目。
> 正式排期仍走 `production/backlog.md`。等某个灵感要开工时，再把它展开成 GDD / 故事。

## 读法

每张卡片只记：**这个想法是什么 + 它让玩家做什么 + 与现有项目的关系 + 验证时机**。
个别"核心循环"卡片会附带**现状接触点**（落地时要改的现有系统，客观事实，不是坑）。

> 已验证落地或被取代的卡片移入 `done/`，只作历史参考，不再出现在下面的待办索引里。

## 验证时间桶（优先级从高到低）

| 桶 | 项目阶段 | 内容 |
|---|---|---|
| 🔴 **最高优先 · 当前核心** | 手感 sprint 收口后立即 | 战斗循环 v2 + 自动射击 + 手柄操作（见 `combat-loop/`）|
| 🟡 近期 | M3 敌人多样性（循环定稿后） | 自爆卡车三变种、弹反型敌人 |
| 🟠 中期 | MVP 后穿越世界启动 | 特殊键、章节能力、能力池 |
| 🟢 远期 | 内容制作 + 终章 | 大招扩展、六章、终章融合、时空紊乱、30 敌人池 |

> 注：敌人/关卡多样性（🟡）必须建立在战斗循环 v2 定稿之后——敌人要"提供可弹反的子弹"。

## 卡片索引

### 🔴 核心循环与操作（最高优先）
- [本目录优先级与验证顺序](combat-loop/00-overview.md)
- [战斗循环 v2（LV1–4 MAX + 弹反充能 + 大招降级）](combat-loop/01-combat-loop-v2.md) — 2026-11-19 定稿：最高 4 级
- [自动射击](combat-loop/02-auto-fire.md)
- [手柄操作](combat-loop/03-gamepad-control.md)

### 手感（Sprint-01 已完成 → 归档 `done/feel/`）
- [烧水音高：连续命中升温、停火冷却](done/feel/01-boiling-pitch.md) — ✅ FEEL-09 实机判停通过（2026-11-18），选烧水模型
- [木桩测试关卡：独立手感试验场](done/feel/02-training-dummy-level.md) — ✅ BENCH-01 已落地（主菜单「测试场」）
- [当前「叮」的合成实现（调整参考）](done/feel/03-ding-synthesis-current.md) — ✅ 已按卡片重配（1300 Hz 基音 / 200 ms），归档为历史参考

### 敌人（近期 · 远期）
- [自爆卡车三种行为变种](enemies/01-self-destruct-truck.md) — M3，循环定稿后，一次一个变种灰盒
- [敌人变种池（10 种 × 3 变种）](enemies/02-enemy-variant-pool.md) — 内容制作期
- [Break 系统：打爆防御点 → Boss/精英宕机 + 伤害翻倍](enemies/03-break-system.md) — M3 Boss 设计时，木桩关灰盒先验
- [携宝敌：普通敌 / 掉宝敌二分，掉宝改敌种绑定](enemies/04-treasure-carrier.md) — 与敌人变种一起做；循环 v2 定稿后先验 1 个变种

### 玩家能力（远期）
- [大招（必中不可读的保底资源）](player/01-big-move.md) — MVP 后穿越期，与特殊键一起设计
- [特殊键（每章一个主题能力）](player/02-special-key.md) — MVP 后穿越期启动时
- [能力池（冲刺 / 吸能瘫痪 / 空间扭转）](player/03-ability-pool.md) — 同上，冲刺最先验
- [双人合体必杀：过热状态（快速连发免换弹）](player/04-duo-ultimate-overheat.md) — 战斗循环 v2 原型后；单人过热先验，双人依赖第二玩家槽位

### 章节 / 结构（远期）
- [六章结构](chapters/01-six-chapter-structure.md) — MVP 后穿越期，先只规划第一章
- [终章大融合](chapters/02-final-fusion-chapter.md) — 前几章跑通后，最小原型
- [时空紊乱波次 + 主动切时空](chapters/03-warp-turbulence-waves.md) — 终章设计时，2 时空小原型

### 方法
- [边做边玩、分轮迭代](method/01-build-play-iterate.md) — 贯穿始终