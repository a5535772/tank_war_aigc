# Systems Index: 钢铁怒火：突击核心

> **Status**: Draft
> **Created**: 2026-06-15
> **Last Updated**: 2026-08-31 (Power-ups/Pickups #6+#14 second /design-review = **APPROVED** — 10 blockers revised (frozen-bullet signal guard, F-2 direct-hit exclusion + 0.5r barrel trigger, airstrike energy tier, enemy_killed profile, independent star-cap shield source, delta clock + test seams), economy single-point re-verify set final weights STAR38/SHIELD25/AIR15/FREEZE22 + wave overrides (1,1)=STAR/(3,2)=AIRSTRIKE. 6/27 systems Approved: #26 Config, #3 Charged Weapon, #4 Armor Counter, #5 Explosions, #6 Power-ups (+#14 Pickups). Next: build the playable vertical slice — implementation ADRs queued: #12 shield refresh contract, #10 enemy common interface, freeze signal-guard approach, PowerupDirector autoload.)
> **Source Concept**: design/gdd/game-concept.md

---

## Overview

《钢铁怒火：突击核心》是一款俯视角 2D 坦克闯关动作游戏，核心体验由"高速重装坦克 +
Duang 装甲反冲 + 连锁爆炸资源闭环"组成，并支持单人和本地双人同屏。系统范围围绕五大游戏支柱展开：
**高速重装、爆炸即反馈、主动进攻胜过被动生存、小而硬的关卡高潮、易上手可精通**。

整体共识别出 27 个系统，覆盖：
- **战斗核心**：移动、伤害、资源、主武器、充能武器、Duang 反冲、爆炸、可破坏环境、敌人 AI；
- **关卡与推进**：TileMapLayer 关卡数据、关卡推进、隐藏要素、掉落、Boss 战；
- **成长与解锁**：强化系统（改变武器行为）、永久成长、存档；
- **双人与表现**：本地双人、相机（含双人）、HUD、强化选择 UI、暂停/菜单/关卡切换；
- **反馈与基础设施**：音频、VFX、输入、配置/数据驱动、测试。

MVP 涵盖 25 个系统，Alpha 推迟 2 个跨局系统（永久成长 + 存档），Full Vision 不引入新系统，
只做内容扩展（更多关卡、Boss、强化、难度模式）。

---

## Systems Enumeration

| # | System Name | Category | Priority | Status | Design Doc | Depends On |
|---|-------------|----------|----------|--------|------------|------------|
| 1 | Tank Movement (坦克移动) | Gameplay | MVP | Reviewed (2026-08-21; tank-system 实体装配/组件/校准值 reverse-doc'd+revised; 移动数学见 tank-movement.md, 七态仅实装三态) | [tank-system.md](tank-system.md) (+ [tank-movement.md](tank-movement.md)) | Input, Config, Test Infrastructure, Damage Resolution |
| 2 | Primary Weapon (主武器) | Gameplay | MVP | Reviewed (2026-08-21, reverse-documented then revised; MainWeapon + Bullet, 充能激光/Duang/爆炸接缝) | [weapons-system.md](weapons-system.md) | Tank Movement, Damage Resolution, Resources, VFX, Audio |
| 3 | Charged Weapon (充能武器) | Gameplay | MVP | Approved (2026-08-05, fourth /design-review — 0 blockers) | [charged-weapon.md](charged-weapon.md) | Primary Weapon, Resources, VFX, Audio |
| 4 | Armor Counter / Duang (装甲反冲) | Gameplay | MVP | Approved (2026-08-05, first review + re-review — 12 blockers fixed) | [armor-counter-duang.md](armor-counter-duang.md) | Tank Movement, Damage Resolution, Resources, VFX, Audio, Primary Weapon |
| 5 | Explosions / Chain Reactions (爆炸/连锁爆炸) | Gameplay | MVP | **Approved (2026-08-07, 7th full /design-review — 18 blockers fixed same pass; architecture confirmed sound across 7 reviews, blocker trajectory 33→17→6→21→17→6→18. Approved for implementation; 8 cross-file blockers (#12 sig, #13 dedup/8×cap, ADR-0013, HitStopManager ADR, PhotosafetyBudget, #2/#11 masks, art sign-off, content BFS validation) move to vertical-slice task list, NOT further GDD review)** | [explosions.md](explosions.md) | Damage Resolution, Charged Weapon (LASER_BEAM override), Armor Counter, VFX, Audio, Destructible Environment |
| 6 | Upgrades / Power-ups (强化系统) | Progression | MVP | **Approved (2026-08-31; 第2轮 full 复审 10 阻塞修订 + economy 单点复核曲线终调权重 38/25/15/22 + 双波次保底)** | [powerups.md](powerups.md) | Primary Weapon, Charged Weapon, Armor Counter, Explosions, Resources |
| 7 | Local Co-op (本地双人) | Gameplay | MVP | Not Started | — | Tank Movement, Resources, Camera, Input, Pickups |
| 8 | Level Progression (关卡推进) | Gameplay | MVP | Implemented (M1 2026-08-24; linear 3-level campaign via RunProgression + GameDirector; 选关地图 OUT to post-MVP; see [ADR-0015](../../docs/architecture/adr-0015-level-progression.md)) | — | Level Data, Enemy AI, Destructible Environment |
| 9 | Boss Encounter (Boss 战) | Gameplay | MVP | Not Started | — | Enemy AI, Explosions, Armor Counter, VFX, Audio |
| 10 | Hidden Content (隐藏要素) (inferred) | Gameplay | MVP | Not Started | — | Destructible Environment, Level Data, Level Progression |
| 11 | Enemy AI (敌人 AI) (inferred) | Gameplay | MVP | Reverse-Documented (2026-08-21, 3 slice enemies: RedTurret/EnemyTank/Bomber; 共享契约正式化) | [enemies-system.md](enemies-system.md) | Damage Resolution, Resources, Tank Movement (player ref) |
| 12 | Damage Resolution (生命与伤害结算) (inferred) | Core | MVP | Needs Revision | [damage-resolution.md](damage-resolution.md) | Config |
| 13 | Resources (资源系统) (inferred) | Core | MVP | Needs Revision | [resources.md](resources.md) | Config, Damage Resolution, ADR-0004 (CombatEventBus, Accepted) |
| 14 | Loot / Pickups (掉落/拾取) | Economy | MVP | **Approved (2026-08-31; 与 #6 同一份 powerups.md 闭环，随第2轮复审 Approved)** | [powerups.md](powerups.md) | Resources, Damage Resolution |
| 15 | Camera (含双人) (inferred) | Core | MVP | Not Started | — | Tank Movement, Local Co-op |
| 16 | Destructible Environment (可破坏环境) (inferred) | Gameplay | MVP | Not Started | — | Explosions, Level Data |
| 17 | Level Data / TileMapLayer (关卡数据) (inferred) | Core | MVP | Implemented (M1 2026-08-24; LevelDefinition/CampaignDefinition data-driven .tres in config/levels/; shared arena geometry — distinct TileMap terrain deferred; see [ADR-0015](../../docs/architecture/adr-0015-level-progression.md)) | — | Config |
| 18 | HUD (inferred) | UI | MVP | Not Started | — | Damage Resolution, Resources, Upgrades, Local Co-op |
| 19 | Upgrade Selection UI (强化选择 UI) (inferred) | UI | MVP | Not Started | — | Upgrades |
| 20 | Pause / Menu / Level Flow (inferred) | UI | Vertical Slice | Not Started | — | Level Progression, Meta-Progression, Save |
| 21 | Meta-Progression (永久成长) | Progression | Alpha | Not Started | — | Save, Upgrades |
| 22 | Save / Persistence (存档系统) (inferred) | Persistence | Alpha | Not Started | — | Config |
| 23 | Audio Feedback (音频反馈) (inferred) | Audio | MVP | Not Started | — | Config |
| 24 | VFX (视觉特效) (inferred) | Core | MVP | Not Started | — | Config |
| 25 | Input / Remapping (输入系统) (inferred) | Core | MVP | Revised (2026-07-20 — Rule 6 pause-suppression contradiction with AC-Context-03 corrected) | [input-remapping.md](input-remapping.md) | Config |
| 26 | Config / Data-Driven (配置/数据驱动) (inferred) | Core | MVP | Approved | [config-data-driven.md](config-data-driven.md) | — |
| 27 | Test Infrastructure (GUT) (inferred) | Meta | MVP | Needs Revision | [test-infrastructure.md](test-infrastructure.md) | — |
| 28 | Combat Loop v2 (能量条/升阶/必杀技) | Gameplay | MVP | Draft（2026-11-30 讨论定稿；Sprint-02 实现规格） | [combat-loop-v2.md](combat-loop-v2.md) | Primary Weapon, Power-ups, Input, HUD, VFX/Audio |

> "(inferred)" marks systems not explicitly named in `game-concept.md` but required
> for the concept's stated mechanics, pillars, or coding standards (e.g., the
> data-driven values rule and the GUT testing requirement come from CLAUDE.md
> coding standards).

---

## Categories

| Category | Description | Systems |
|----------|-------------|---------|
| **Core** | Foundation systems everything depends on | Damage Resolution, Resources, Camera, Level Data, VFX, Input, Config |
| **Gameplay** | The systems that make the game fun | Tank Movement, Primary Weapon, Charged Weapon, Armor Counter, Explosions, Local Co-op, Level Progression, Boss Encounter, Hidden Content, Enemy AI, Destructible Environment |
| **Progression** | How the player grows over time | Upgrades, Meta-Progression |
| **Economy** | Resource creation and consumption | Loot / Pickups |
| **Persistence** | Save state and continuity | Save / Persistence |
| **UI** | Player-facing information displays | HUD, Upgrade Selection UI, Pause / Menu / Level Flow |
| **Audio** | Sound and music systems | Audio Feedback |
| **Meta** | Systems outside the core game loop | Test Infrastructure (GUT) |

---

## Priority Tiers

| Tier | Definition | Target Milestone | Design Urgency |
|------|------------|------------------|----------------|
| **MVP** | 核心循环的必需系统：手感 + 爆炸 + Duang 反冲 + 关卡 + 双人 + Boss | Vertical Slice | Design FIRST |
| **Vertical Slice** | 完整可玩切片所需的流程系统（暂停/关卡切换） | Vertical Slice | Design SECOND |
| **Alpha** | 跨局持久化与永久成长，先验证单局闭环再扩展 | Alpha | Design THIRD |
| **Full Vision** | 不增加新系统；只做内容扩展（更多关卡/Boss/强化/难度） | Beta / Release | Design as needed |

---

## Dependency Map

### Foundation Layer (no dependencies)

1. **#25 Input / Remapping** — 双玩家热插拔、键鼠 + 双手柄混用是入场券。
2. **#26 Config / Data-Driven** — coding-standards 强制数值外部化，所有战斗系统都要走它。
3. **#27 Test Infrastructure (GUT)** — balance/伤害/反冲必须有自动化测试。
4. **#22 Save / Persistence** — 序列化层；技术上零依赖（但配置层会先成型），承载所有跨局进度。

注：CombatEventBus 的架构契约由已 Accepted 的 ADR-0004 冻结；各战斗 GDD 通过 ADR-0004 引用，不在系统表中单列。

### Core Layer (depends on foundation)

1. **#1 Tank Movement** — depends on: Input, Config
2. **#12 Damage Resolution** — depends on: Config
3. **#13 Resources** — depends on: Config, Damage Resolution, ADR-0004 (CombatEventBus)
4. **#23 Audio Feedback** — depends on: Config（消费方在 Feature 层）
5. **#24 VFX** — depends on: Config（消费方在 Feature 层）
6. **#17 Level Data / TileMapLayer** — depends on: Config
7. **#15 Camera (含双人)** — depends on: Tank Movement, Local Co-op（接受 N 玩家位置契约，由相机定义，双人调用）

### Feature Layer (depends on core)

1. **#2 Primary Weapon** — depends on: Tank Movement, Damage Resolution, Resources, VFX, Audio
2. **#5 Explosions / Chain Reactions** — depends on: Damage Resolution, VFX, Audio, Charged Weapon (LASER_BEAM override), Armor Counter, Destructible Environment
3. **#3 Charged Weapon** — depends on: Primary Weapon, Resources, VFX, Audio
4. **#4 Armor Counter (Duang)** — depends on: Tank Movement, Damage Resolution, Resources, VFX, Audio, Primary Weapon
5. **#16 Destructible Environment** — depends on: Explosions, Level Data
6. **#11 Enemy AI** — depends on: Damage Resolution, Resources, Tank Movement (as player target reference)
7. **#14 Loot / Pickups** — depends on: Resources, Damage Resolution

### Higher Feature Layer (depends on combat & level)

1. **#8 Level Progression** — depends on: Level Data, Enemy AI, Destructible Environment
2. **#10 Hidden Content** — depends on: Destructible Environment, Level Data, Level Progression
3. **#6 Upgrades** — depends on: Primary Weapon, Charged Weapon, Armor Counter, Explosions, Resources
4. **#9 Boss Encounter** — depends on: Enemy AI, Explosions, Armor Counter, VFX, Audio
5. **#21 Meta-Progression** — depends on: Save, Upgrades
6. **#7 Local Co-op** — depends on: Tank Movement, Resources, Camera, Input, Loot

### Presentation Layer

1. **#18 HUD** — depends on: Damage Resolution, Resources, Upgrades, Local Co-op
2. **#19 Upgrade Selection UI** — depends on: Upgrades
3. **#20 Pause / Menu / Level Flow** — depends on: Level Progression, Meta-Progression, Save

---

## Recommended Design Order

| Order | System | Priority | Layer | Agent(s) | Est. Effort |
|-------|--------|----------|-------|----------|-------------|
| 1 | Config / Data-Driven (#26) | MVP | Foundation | systems-designer + technical-director | M |
| 2 | Input / Remapping (#25) | MVP | Foundation | systems-designer + ux-designer | S |
| 3 | Test Infrastructure (#27) | MVP | Foundation | qa-lead + lead-programmer | S |
| 4 | Tank Movement (#1) | MVP | Core | game-designer + godot-specialist | L |
| 5 | Damage Resolution (#12) | MVP | Core | systems-designer | M |
| 6 | Resources (#13) | MVP | Core | systems-designer + economy-designer | M |
| 7 | VFX (#24) | MVP | Core | technical-artist + art-director | M |
| 8 | Audio Feedback (#23) | MVP | Core | sound-designer + audio-director | M |
| 9 | Camera incl. Co-op (#15) | MVP | Core | game-designer + godot-specialist | M |
| 10 | Primary Weapon (#2) | MVP | Feature | game-designer + systems-designer | M |
| 11 | Explosions / Chain (#5) | MVP | Feature | game-designer + technical-artist | M |
| 12 | Charged Weapon (#3) | MVP | Feature | game-designer + systems-designer | M |
| 13 | Armor Counter / Duang (#4) | MVP | Feature | game-designer + systems-designer | L |
| 14 | Destructible Environment (#16) | MVP | Feature | game-designer + level-designer | M |
| 15 | Enemy AI (#11) | MVP | Feature | ai-programmer + game-designer | L |
| 16 | Level Data / TileMapLayer (#17) | MVP | Core | level-designer + godot-specialist | M |
| 17 | Loot / Pickups (#14) | MVP | Feature | economy-designer | S |
| 18 | Level Progression (#8) | MVP | Higher Feature | level-designer | M |
| 19 | Hidden Content (#10) | MVP | Higher Feature | level-designer + game-designer | S |
| 20 | Upgrades (#6) | MVP | Higher Feature | systems-designer + game-designer | L |
| 21 | Boss Encounter (#9) | MVP | Higher Feature | game-designer + level-designer + ai-programmer | L |
| 22 | Local Co-op (#7) | MVP | Higher Feature | game-designer + ux-designer | M |
| 23 | Upgrade Selection UI (#19) | MVP | Presentation | ux-designer + ui-programmer | S |
| 24 | HUD (#18) | MVP | Presentation | ux-designer + ui-programmer | M |
| 25 | Pause / Menu / Level Flow (#20) | Vertical Slice | Presentation | ux-designer + ui-programmer | M |
| 26 | Save / Persistence (#22) | Alpha | Foundation | systems-designer + lead-programmer | M |
| 27 | Meta-Progression (#21) | Alpha | Higher Feature | systems-designer + economy-designer | M |

> Effort 估计：S = 1 session（单次专注的 GDD 写作）；M = 2-3 sessions；L = 4+ sessions。
> 17 号关卡数据本来在依赖上属 Core，但放在战斗手感系统之后做的原因是：手感与战斗反馈是
> 项目最大的风险，应优先验证；关卡数据可以在测试场地基础上后置补全。
> CombatEventBus 的架构契约由已 Accepted 的 ADR-0004 冻结，不在系统表中单列。

---

## Circular Dependencies

未发现真正的循环依赖。两个潜在风险点已通过契约方式提前消解：

- **Camera (#15) ↔ Local Co-op (#7)**
  消解方式：相机系统先提供"接受 N 玩家位置 + 缩放规则"的契约接口；本地双人系统调用契约，
  不在双人系统内部反向定义相机行为。

- **Upgrades (#6) ↔ Primary/Charged/Armor Counter/Explosions (#2/3/4/5)**
  消解方式：武器/反冲/爆炸先做基础版本，但代码契约里预留 Modifier 接口。预计这点会在
  ADR 中正式记录（"Weapon Modifier Pipeline"）。

---

## High-Risk Systems

| System | Risk Type | Risk Description | Mitigation |
|--------|-----------|-----------------|------------|
| Tank Movement (#1) | Design (feel) | "高速重装"既要有重量感又要有机动爽感；调不好整个游戏塌 | 早期做手感原型；多组参数 A/B；可由设计走 /vertical-slice 阶段实测 |
| Camera (#15) | Design + Tech | 双人同屏镜头会导致玩家间距、可读性、缩放冲突 | 优先设计 N-player 镜头契约；与双人原型配套测试 |
| Audio Feedback (#23) | Design (feel) | 没有金属反冲、爆炸、击退的音感，"爆炸即反馈"支柱失败 | 设计阶段就编排关键音效与混音规则；GDD 必须列出反冲/爆炸/破甲三类的音频契约 |
| VFX (#24) | Design (feel) + Tech (perf) | 震屏、hit-stop、粒子、碎片若不到位则爽感失败；过量则掉帧 | 与音频同步设计；性能预算 60FPS 16.6ms 强制约束 |
| Enemy AI (#11) | Design + Tech | 普通敌人 + 精英 + Boss 共用框架；早期定型影响所有 encounter 设计 | GDD 阶段设计层级状态机或 BT；ADR 记录 AI 框架决策 |
| Config / Data-Driven (#26) | Tech (architectural) | 几乎所有战斗系统依赖；早期定错会造成全面返工 | 优先设计；技术总监审查；在 ADR 中冻结 |
| Armor Counter (#4) | Design (feel) + Balance | 判定窗口、视觉反馈、资源刷新规则三者必须互相吻合，否则 Duang 不爽 | 数值与窗口都要可调（走 Config）；需要 GUT 写专门测试 |
| Boss Encounter (#9) | Scope | Boss 是 MVP 必需但制作成本最高；做不完会拖累整个 MVP | 先做 1 个；阶段、弱点、处决从最少做起；预留扩展但不预设量 |
| Local Co-op (#7) | Design + Scope | 镜头、敌人密度、资源分配、UI 都要服务双人 | 在双人系统 GDD 写之前确保 Input/Camera/Resources/HUD 都把双人作为一等公民设计 |

---

## Progress Tracker

| Metric | Count |
|--------|-------|
| Total systems identified | 27 |
| Design docs started | 9 |
| Design docs reviewed | 9 |
| Design docs approved | 4 (#26 Config, #3 Charged Weapon, #4 Armor Counter, #5 Explosions) |
| Design docs awaiting approval | 0 (#5 Explosions Approved 2026-08-07 after 7th review) |
| MVP systems designed | 9/24 (#3 Charged Weapon + #4 Armor Counter Approved 2026-08-05; #5 Explosions Approved 2026-08-07; both supersede resources.md tiered-charge/花30返20 — see OQ-4/OQ-7) |
| Foundation layer complete | 3/3 ✅ |
| Core layer authored | 3/7 (#1 Tank Movement Needs Revision, #12 Damage Resolution Needs Revision, #13 Resources revised pending approval) |
| Vertical Slice systems designed | 0/1 |
| Alpha systems designed | 0/2 |

---

## Next Steps

- [x] #4 Armor Counter Approved (2026-08-05)
- [x] **#5 Explosions / Chain Reactions APPROVED (2026-08-07)** — 7th /design-review, 18 blockers fixed same pass; architecture confirmed sound across 7 reviews. Approved for implementation; 8 cross-file blockers move to the vertical-slice task list (not further review).
- [ ] Write ADR-0012 (DuangParryComponent, mirror ADR-0011)
- [ ] Review remaining Needs-Revision GDDs (#1 Tank Movement, #12 Damage Resolution, #13 Resources, #27 Test Infra)
- [ ] **Build the vertical slice** — next immediate action. String movement (#1) + main gun (#2) + Duang (#4) + explosions (#5) + resources (#13) into a playable 30-second loop; land the 8 cross-file blockers (#12 signature + distance-weighted knockback accumulator, #13 dedup key + 8× non-lethal cap, ADR-0013, HitStopManager ADR, PhotosafetyBudget, #2/#11 masks, art sign-off, content BFS validation) while writing code, not as more GDD prose.
- [ ] Design next combat-identity system: #2 Primary Weapon (can be done alongside vertical slice; #2 is needed by the slice anyway)
- [ ] Validate the highest-risk systems via `/vertical-slice` before committing to Production
