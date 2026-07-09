# Game Concept: 钢铁怒火：突击核心

*Created: 2026-06-15*
*Status: Draft*

---

## Elevator Pitch

> 《钢铁怒火：突击核心》是一款俯视角 2D 坦克闯关动作游戏：玩家驾驶高速重装坦克，在传统关卡中用主炮、充能武器、漂移冲撞和装甲反冲打出连锁爆炸，单人或本地双人一路突破敌阵、寻找隐藏强化并挑战大型 Boss。
>
> 它像经典《坦克大战》，并且有《DOOM: The Dark Ages》式的防反资源闭环、《吸血鬼幸存者》式成长爽感，以及《God of War / 忍者龙剑传 2》式重击反馈和终结感。

---

## Core Identity

| Aspect | Detail |
| ---- | ---- |
| **Genre** | 俯视角 2D 坦克动作闯关 / Arcade Action / Local Co-op |
| **Platform** | PC (Steam / Epic) |
| **Target Audience** | 喜欢爽快战斗、成长构筑、操作精通和本地合作的 mid-core 动作玩家 |
| **Player Count** | 单人 + 本地双人同屏 |
| **Session Length** | 30-60 分钟；短关卡可 10-15 分钟完成 |
| **Monetization** | Premium / none yet |
| **Estimated Scope** | Large (6-12 个月+，solo 新手；MVP 2-4 个月) |
| **Comparable Titles** | 经典《坦克大战》, Vampire Survivors, DOOM: The Dark Ages, God of War, Ninja Gaiden 2 |

---

## Core Fantasy

玩家不是驾驶一辆慢吞吞的拟真坦克，而是一台可以被精通的战斗机器：高速切入、漂移冲撞、炮火轰炸、Duang 反冲、连锁爆炸，把战场一步步压成废墟。

核心幻想是“重装机器也可以像动作角色一样爽”。玩家通过主动进攻和精准时机把危险转化为资源：冲进敌阵、反弹炮弹、刷新能量、释放充能武器，然后继续向前碾压。

---

## Unique Hook

**高速重装坦克 + Duang 装甲反冲 + 连锁爆炸资源闭环。**

玩家主动冲进危险区域，通过精准反冲弹回炮弹、震退敌人并刷新弹药或能量，然后用获得的资源继续推进、爆炸、清场。这个闭环让坦克战不只是“远距离对炮”，而是充满进攻节奏、风险奖励和动作反馈的闯关战斗。

---

## Player Experience Analysis (MDA Framework)

The MDA (Mechanics-Dynamics-Aesthetics) framework ensures we design from the player's emotional experience backward to the systems that create it.

### Target Aesthetics (What the player FEELS)

| Aesthetic | Priority | How We Deliver It |
| ---- | ---- | ---- |
| **Sensation** (sensory pleasure) | 1 | 爆炸、震屏、金属反冲、碎片、炮火、击退、音效反馈 |
| **Fantasy** (make-believe, role-playing) | 2 | 驾驶一台越打越夸张、越战越强的超级坦克 |
| **Challenge** (obstacle course, mastery) | 3 | 机动路线、反冲时机、充能释放、Boss 破防窗口 |
| **Fellowship** (social connection) | 4 | 本地双人合作清场、救场、共享混乱和爆炸 |
| **Discovery** (exploration, secrets) | 5 | 隐藏房间、隐藏强化、可破坏墙体、隐藏挑战 |
| **Expression** (self-expression, creativity) | 6 | 主武器、充能武器和强化组合形成不同打法 |
| **Submission** (relaxation, comfort zone) | 7 | 爽快重复游玩与短关卡节奏，但不是核心目标 |
| **Narrative** (drama, story arc) | 8 | 弱叙事，只提供关卡目标和 Boss 背景氛围 |

### Key Dynamics (Emergent player behaviors)

- 玩家会主动冲进危险区域，用装甲反冲把敌方火力转化为资源。
- 玩家会把敌人引到爆炸物、狭窄通道或 Boss 弱点附近，追求连锁爆炸。
- 双人玩家会自然分工：一人吸引火力和触发反冲，一人侧翼输出或释放充能武器。
- 玩家会反复尝试更快清场、更少受伤、更高连爆倍率的路线。
- 玩家会寻找隐藏房间和隐藏强化，以获得更夸张的构筑成长。

### Core Mechanics (Systems we build)

1. **高速坦克移动系统** — 加速、急转、漂移、冲撞和重量反馈。
2. **主武器 + 充能武器战斗系统** — 主炮维持输出，充能武器制造爆发和清场高潮。
3. **装甲反冲 / Duang 防反系统** — 短窗口反弹炮弹、震退敌人并刷新资源。
4. **连锁爆炸与战场反馈系统** — 爆炸物、击退、碎片、焦痕和二次爆炸形成即时奖励。
5. **强化与隐藏奖励系统** — 武器行为改变、机动模块、隐藏房间和永久成长。

---

## Player Motivation Profile

Understanding WHY players play helps us make every design decision. Based on Self-Determination Theory (SDT) and the Player Experience of Need Satisfaction (PENS) model.

### Primary Psychological Needs Served

| Need | How This Game Satisfies It | Strength |
| ---- | ---- | ---- |
| **Autonomy** (freedom, meaningful choice) | 玩家选择切入路线、武器强化、充能释放时机、是否冒险触发反冲或探索隐藏房间。 | Core |
| **Competence** (mastery, skill growth) | 玩家通过更精准的机动、反冲、连锁爆炸和 Boss 破防感到自己变强。 | Core |
| **Relatedness** (connection, belonging) | 本地双人带来合作救场、共享爆炸混乱和面对面交流。 | Supporting |

### Player Type Appeal (Bartle Taxonomy)

- [x] **Achievers** (goal completion, collection, progression) — 通过关卡完成、强化收集、隐藏要素和 Boss 击败获得满足。
- [x] **Explorers** (discovery, understanding systems, finding secrets) — 通过隐藏房间、隐藏强化、可破坏路径和构筑组合获得乐趣。
- [x] **Socializers** (relationships, cooperation, community) — 主要通过本地双人合作、互相救场和共享高光时刻服务。
- [ ] **Killers/Competitors** (domination, PvP, leaderboards) — 暂不以 PvP 为目标；后续可通过挑战评分、速通和高难模式服务竞争玩家。

### Flow State Design

- **Onboarding curve**: 前 10 分钟只教移动、主炮、爆炸物和一次装甲反冲；先让玩家爽，再逐步引入充能武器和强化。
- **Difficulty scaling**: 从少量慢速敌人开始，逐步加入盾兵、冲撞敌人、远程炮台、精英敌人和 Boss 部位机制。
- **Feedback clarity**: 击中、破甲、反冲成功、充能完成、隐藏发现都必须有明确视觉、音效和 UI 反馈。
- **Recovery from failure**: 关卡短、重试快；失败应提示玩家是机动、反冲、资源管理还是强化选择出了问题。

---

## Core Loop

### Moment-to-Moment (30 seconds)

玩家高速切入战场，用主炮压制敌人，通过漂移、冲撞或装甲反冲制造机会；命中、近距离冒险和反冲成功积累资源；玩家在敌人聚集、装甲破防或 Boss 暴露弱点时释放充能武器，触发大范围爆炸和连锁清场，然后收集掉落资源继续推进。

### Short-Term (5-15 minutes)

玩家清理一个战斗区域，寻找隐藏路线或可破坏墙体，获得临时强化或资源补给，然后遭遇更强敌人组合、精英敌人或小型机关战。短期目标是完成一段关卡，同时把坦克构筑向更爽的爆炸形态推进。

### Session-Level (30-120 minutes)

一次完整 session 通常完成 1-3 个短关卡或一个章节：玩家进入关卡、逐步强化、发现隐藏奖励、击败精英或 Boss，最后获得永久成长、新武器或新强化选项。自然停止点是 Boss 击败、章节完成或新内容解锁。

### Long-Term Progression

玩家长期解锁更多主武器、充能武器、机动模块、强化池、隐藏挑战和 Boss。长期目标是击败终局战争机器，并在更高难度下追求更快清场、更高连爆、更少受伤和更强构筑。

### Retention Hooks

- **Curiosity**: 隐藏房间、隐藏强化、隐藏 Boss、未解锁武器模块。
- **Investment**: 永久强化、武器解锁、关卡进度和高难挑战记录。
- **Social**: 本地双人合作带来的共享高光和“再来一把”。
- **Mastery**: 反冲时机、漂移路线、Boss 破防、连锁爆炸和构筑优化。

---

## Game Pillars

Design pillars are non-negotiable principles that guide EVERY decision. When two design choices conflict, pillars break the tie.

### Pillar 1: 高速重装

坦克必须同时有“重型机器”的重量感和“高速载具”的机动爽感。

*Design test*: 如果我们在“真实笨重”和“爽快灵活”之间犹豫，这个支柱说选择爽快灵活，但用动画、音效、惯性和震动保留重量感。

### Pillar 2: 爆炸即反馈

玩家的主要奖励不是数字跳动，而是战场被炮火、连锁爆炸、击退和碎片即时回应。

*Design test*: 如果一个升级只提高数值但看不出变化，这个支柱说改成能改变爆炸形态、弹道行为或战场反应的升级。

### Pillar 3: 主动进攻胜过被动生存

游戏不是类幸存者的被动刷怪，而是玩家主动推进、切入、破阵、夺取战场节奏。

*Design test*: 如果一个系统鼓励玩家绕圈拖时间，这个支柱说改成奖励主动冲锋、连续击毁、快速清场和风险进攻。

### Pillar 4: 小而硬的关卡高潮

每个关卡都要有明确推进、隐藏奖励和高潮战斗，而不是无限铺内容。

*Design test*: 如果我们在“更多普通房间”和“一个更有记忆点的精英或 Boss 战”之间选择，这个支柱说优先做少而强的高潮战斗。

### Pillar 5: 易上手，可精通

新玩家能很快享受爆炸与升级，高手则能通过机动、连锁、充能时机和构筑打出更高表现。

*Design test*: 如果一个机制很酷但需要复杂操作才能爽，这个支柱说先保证基础操作也爽，再把精通空间藏在高阶用法里。

### Anti-Pillars (What This Game Is NOT)

- **NOT 类幸存者**: 不做自动攻击、无限刷怪、绕圈生存为核心的玩法，因为这会削弱主动进攻。
- **NOT 拟真坦克模拟**: 不把转向、炮塔旋转和惯性做得过度真实，因为这会伤害高速重装的爽快感。
- **NOT 复杂剧情驱动**: 不把大量制作资源投入剧情、对白和世界观演出，因为核心目标是战斗爽、成长爽、爆炸爽。
- **NOT 海量低质量强化**: 不为了数量堆几十个平庸升级；每个强化都应该让玩家感到坦克真的变形了。
- **NOT 大地图开放世界**: 不做开放世界或大范围自由探索，因为这会膨胀新手项目范围，削弱小而硬的关卡高潮。

---

## Visual Identity Anchor

### Direction Name: 高清像素重装烟火

**One-line visual rule**: 每一次有效攻击都必须让战场产生可见、可听、可感的物理回应。

### Supporting Visual Principles

1. **清晰坦克轮廓** — 玩家和敌方坦克必须在爆炸、烟雾和双人混战中保持可读。  
   *Design test*: 如果特效很炫但遮挡了玩家坦克或危险弹道，降低特效密度或提高轮廓对比。

2. **反馈优先于装饰** — 爆炸、反冲、破甲、击退、碎片和焦痕优先于背景细节。  
   *Design test*: 如果一个美术资产不能增强战斗反馈或关卡可读性，MVP 阶段延后制作。

3. **战场会留下痕迹** — 场景可以简单，但战斗必须改变画面：弹坑、烟雾、碎片、火光、破墙、焦痕。  
   *Design test*: 如果一场战斗结束后场景看起来没发生过什么，增加持久战斗痕迹。

4. **色彩服务可读性** — 玩家、敌人、危险、资源、隐藏要素和 Boss 弱点必须一眼区分。  
   *Design test*: 如果玩家需要停下来辨认一个物体是什么，它的颜色、轮廓或动效需要重做。

### Color Philosophy

以高对比高清像素为基础：玩家使用稳定、明亮、冷暖明确的识别色；敌方火力和危险区域使用高警示色；资源和隐藏要素使用与战斗危险不同的吸引色。背景饱和度低于战斗元素，避免爆炸、弹道和反冲反馈被淹没。

---

## Inspiration and References

| Reference | What We Take From It | What We Do Differently | Why It Matters |
| ---- | ---- | ---- | ---- |
| 经典《坦克大战》 | 俯视角坦克、清晰规则、关卡推进、本地双人基础幻想 | 加入高速机动、成长、充能武器、反冲和现代反馈 | 给玩家一个立刻能理解的起点 |
| Vampire Survivors | 成长爽感、构筑成型、清屏反馈、短周期奖励 | 不做自动攻击和无限生存，改成手动闯关和主动推进 | 验证成长与清屏的吸引力 |
| DOOM: The Dark Ages | “Duang”反弹、防反资源闭环、进攻性防御 | 转译为坦克装甲反冲和炮弹反弹 | 形成独特的战斗节奏和风险奖励 |
| God of War | 重击反馈、Boss 压迫感、武器成长 | 保持弱叙事，把资源集中在战斗反馈 | 提供力量感和终结感参考 |
| Ninja Gaiden 2 (Xbox 360) | 高压战斗、处决感、敌人威胁和操作上限 | 降低门槛，不追求硬核到劝退 | 保留精通空间和高阶爽感 |

**Non-game inspirations**: 重装机械、炮火烟尘、战争机器、金属撞击、弹药殉爆、城市废墟中的装甲突击。

---

## Target Player Profile

喜欢动作反馈、成长构筑和短关卡挑战的 mid-core 玩家。玩家不一定追求极硬核难度，但希望每一次操作、每一次升级和每一次爆炸都有明显回报。

| Attribute | Detail |
| ---- | ---- |
| **Age range** | 16-40 |
| **Gaming experience** | Mid-core；熟悉动作游戏、Roguelite 或经典街机玩法 |
| **Time availability** | 平日 30-60 分钟，周末可进行更长挑战 |
| **Platform preference** | PC，键鼠或手柄 |
| **Current games they play** | Vampire Survivors, God of War, Ninja Gaiden, 动作 Roguelite, 经典坦克游戏 |
| **What they're looking for** | 简单理解、快速爽起来、越玩越强、可精通、有隐藏奖励的动作体验 |
| **What would turn them away** | 拟真笨重操控、低反馈数值堆叠、无限刷怪无关卡目标、复杂剧情拖慢节奏 |

---

## Technical Considerations

| Consideration | Assessment |
| ---- | ---- |
| **Recommended Engine** | Godot；用户已偏好 Godot，且项目是 2D 俯视角动作，适合 Godot 2D 管线。后续需运行 `/setup-engine` 正式配置版本、语言和项目标准。 |
| **Key Technical Challenges** | 高速坦克手感、双人同屏镜头、爆炸反馈性能、反冲判定窗口、Boss 部位破坏、可读性管理。 |
| **Art Style** | 高清像素风，强调坦克轮廓、爆炸、烟雾、碎片、焦痕和 Boss 巨型部件。 |
| **Art Pipeline Complexity** | Medium-High；高清像素风可控但对动效和爆炸反馈要求高。 |
| **Audio Needs** | Moderate-High；炮击、爆炸、金属反冲、充能、Boss 破防都需要强音效反馈。 |
| **Networking** | None for MVP；仅本地双人同屏，不做网络联机。 |
| **Content Volume** | MVP: 2-3 个短关卡或 1 个完整章节、3 种普通敌人、1 种精英、1 个 Boss、6-10 个强化。Full Vision: 6-10 关、3-4 个 Boss、多武器多强化。 |
| **Procedural Systems** | MVP 不需要程序生成；可使用手工关卡和固定隐藏房间。后续可考虑轻量随机强化池。 |

---

## Risks and Open Questions

### Design Risks

- **坦克手感风险** — 既要重又要灵活，调不好会变得太滑或太笨。
- **核心爽感风险** — 爆炸、反冲和资源刷新必须真正爽，否则概念差异不成立。
- **双人可读性风险** — 两名玩家、敌人、爆炸和弹幕同屏可能导致混乱不可读。
- **成长深度风险** — 强化太少会缺少重复游玩吸引力，太多会超出制作和平衡能力。

### Technical Risks

- **反冲判定窗口** — 需要清晰、公平、可调，不能让玩家觉得随机。
- **爆炸反馈性能** — 大量碎片、震屏、粒子、焦痕和连锁爆炸可能影响帧率。
- **本地双人镜头** — 同屏合作需要处理玩家距离、镜头缩放、UI 和资源归属。
- **Boss 部位破坏** — 需要良好的数据结构和可视化反馈，避免过早复杂化。

### Market Risks

- **坦克题材认知偏窄** — 市场可能把它误认为怀旧小游戏，需要用动图展示高速和爆炸差异。
- **同类爽感游戏竞争强** — Roguelite 和动作游戏很多，必须用“高速坦克 + Duang 反冲”建立记忆点。
- **本地双人受众有限** — 本地合作是亮点，但不能让单人体验变弱。

### Scope Risks

- **高清像素风资产压力** — 玩家坦克、敌人、Boss、爆炸和场景都需要自制或高质量整合。
- **MVP 功能过多** — 双人、Boss、强化、反冲、爆炸如果同时铺大，几个月目标会失控。
- **长期规划诱惑** — 多武器、多章节、隐藏 Boss 都应等核心手感验证后再扩展。

### Open Questions

- **装甲反冲具体刷新什么资源？** 通过原型测试弹药、充能、护盾或倍率哪种最爽。
- **坦克移动是漂移型还是急转型？** 通过手感原型比较“重型跑车”和“街机坦克”两种控制方案。
- **双人资源如何分配？** 测试共享资源、个人资源、互相救场奖励三种方案。
- **Boss 是否需要部位破坏？** MVP 可先做 1 个弱点和 2 个阶段，避免完整部位系统过早膨胀。

---

## MVP Definition

The absolute minimum version that validates whether the core loop is fun.

**Core hypothesis**: 如果坦克高速移动、炮击爆炸、Duang 反冲和本地双人清场足够爽，那么玩家会愿意反复挑战关卡并追求更好的强化组合。

**Required for MVP**:
1. 高速坦克移动、漂移或急转、冲撞和重量反馈。
2. 主武器 + 1-2 个充能武器。
3. 装甲反冲 / Duang 防反：反弹炮弹、震退敌人、刷新资源。
4. 连锁爆炸物与明确爆炸反馈：震屏、停顿、碎片、焦痕、击退。
5. 本地双人同屏基础支持。
6. 3 种普通敌人 + 1 种精英敌人。
7. 1 个大型 Boss 或 Boss 原型。
8. 6-10 个强化选项，优先改变武器行为而不是纯数值。
9. 2-3 个短关卡或 1 个完整章节。
10. 至少 2 个隐藏房间或隐藏强化。

**Explicitly NOT in MVP** (defer to later):
- 网络联机。
- 大量剧情、对白和世界观演出。
- 开放世界或大地图探索。
- 多角色复杂差异。
- 大量武器、大量强化和多章节内容。
- 完整部位破坏系统；MVP 只需 Boss 弱点和阶段变化。

### Scope Tiers (if budget/time shrinks)

| Tier | Content | Features | Timeline |
| ---- | ---- | ---- | ---- |
| **Prototype** | 1 个测试场景、2 种敌人、爆炸物 | 1 辆坦克、移动、主炮、1 个充能武器、装甲反冲、占位反馈 | 1-3 周 |
| **MVP / Vertical Slice** | 2-3 个短关卡或 1 个章节、3 普通敌人、1 精英、1 Boss、2 个隐藏点 | 本地双人、主武器、充能武器、6-10 强化、连锁爆炸、基础永久成长 | 2-4 个月，solo 新手 |
| **Alpha** | 4-6 关、2-3 Boss、更多敌人和强化 | 完整核心系统、更多武器、挑战评分、平衡初版 | 4-8 个月 |
| **Full Vision** | 6-10 关、3-4 Boss、多武器、多隐藏挑战 | 完整 UI、音效、音乐、教程、设置、难度模式和发布级打磨 | 6-12 个月+，solo |

---

## Next Steps

### Path A — Design-First

1. Run `/setup-engine` to configure the engine and populate version-aware reference docs.
2. Run `/art-bible` to create the visual identity specification — do this BEFORE writing GDDs. **The art bible is required before the Technical Setup gate.** It gates asset production and shapes technical architecture decisions (rendering, VFX, UI systems).
3. Use `/design-review design/gdd/game-concept.md` to validate concept completeness before going downstream.
4. Discuss vision with the `creative-director` agent for pillar refinement.
5. Decompose the concept into individual systems with `/map-systems` — maps dependencies, assigns priorities, and creates the systems index.
6. Author per-system GDDs with `/design-system` — guided, section-by-section GDD writing for each system identified in step 5.
7. Plan the technical architecture with `/create-architecture` — produces the master architecture blueprint and Required ADR list.
8. Record key architectural decisions with `/architecture-decision (×N)` — write one ADR per decision in the Required ADR list from `/create-architecture`.
9. Run `/architecture-review` — bootstraps the TR registry and Requirements Traceability Matrix from your GDDs and ADRs (required before the Pre-Production gate).
10. Validate readiness to advance with `/gate-check` — phase gate before committing to production.

### Path B — Prototype-First

1. Run `/setup-engine` to configure the engine.
2. Run `/prototype 手感+爆炸+Duang反冲` — validate the core idea is fun before writing any GDDs (1-3 days throwaway code).
3. If prototype PROCEEDS: run `/art-bible`, then continue with Path A steps 5-10 above, using prototype learnings to inform your GDDs.
4. If prototype PIVOTS: return to `/brainstorm` with the learnings and reshape the concept.
5. After full design and architecture, build the `/vertical-slice` to validate production readiness before committing to sprints.
