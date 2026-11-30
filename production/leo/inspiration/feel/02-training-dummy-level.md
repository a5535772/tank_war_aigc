# 木桩测试关卡：独立的手感试验场

## 一句话

一个和第一关同场景的独立关卡，场上只有一个不移动、不开火、打不死（或一键重置）的木桩敌人，专供手感调参与 spike 验证，不再靠临时改敌人血量凑沙袋。

## 核心机制（设想，spike 时定细节）

- **场景复用第一关**：同样的地板/墙体/出生点，去掉波次推进和通关条件，进去就能原地开练。
- **木桩敌人 ×1**：静态、不索敌、不开火，身上挂 `DamageableComponent2D`，正常吃伤害、正常触发 `Feel.hit()` 全套反馈（闪白/挤压/火花/顿帧/音高），但不会死或秒重生。
- **血量模式三选一**（待定）：真无敌（伤害照算、反馈照播但不扣死）／高血量死亡后自动重生／按键一键重置血量。
- **调试可视化（可选）**：命中计数、当前热量（烧水音高 spike 可直接把 heat 画出来）、DPS 之类只在调试关卡显示。
- **独立入口，不进战役**：不挂进 `campaign_ch1.tres`；沿用 F1/F2 面板的 `OS.is_debug_build()` 门禁思路，导出版不可见。

## 设计动机

- FEEL-02 验证时为了连打 10 发，不得不把 `turret_enemy.tres` 和 `red_turret.tscn` 的血量临时改 400，还因此挖出 `current_health` 初始化顺序 bug（见 `buglist/done/combat/01-...`）。每次调手感都改配置、怕忘记还原、还要躲敌人火力，成本高且脏。
- 烧水音高（`feel/01-boiling-pitch.md`）、FEEL-03 击毁档、以及以后所有手感判停，都需要一个**稳定、可重复、无干扰**的连发试验场。
- 木桩关让「调参 → 实机听/看 → 再调」的循环只在 F1 面板和一个场景里完成，不污染任何正式 config。

## 现状接触点（落地时要改的现有系统，客观事实，不是坑）

- 关卡是数据驱动的：`config/levels/level_01.tres`（`LevelDefinition`：level_id / display_name / waves[] / barrel_cluster_on_final_wave），波次在 `config/levels/waves/l1_w*.tres`（`WaveDefinition`：turret_count / tank_count / bomber_count）。
- 生成链路：`WaveManager._start_current_wave_spawns()` 只认识 `&"turret" / &"tank" / &"bomber"` 三种枚举，经 `spawn_requested` 信号交给 `Arena._spawn_turret/_spawn_enemy_tank/_spawn_bomber`（`arena.gd:256-295`）。木桩要么加第四种 `&"dummy"` 走通这条链，要么独立调试场景绕过 WaveManager 直接生成。
- 新敌人 = 新场景 + 新 config，可照 `red_turret.tscn` 的 `DamageableComponent2D` 挂法；**注意避开 buglist/done/combat/01 的初始化顺序坑**——木桩出生血量要一次配对，别再留场景写死值。
- 战役序列 `config/levels/campaign_ch1.tres` 只列 level_01..03，独立关卡不登记进去就不会出现在正式流程里。
- 调试入口可参考 Arena 生成 F1/F2 面板的模式（debug build + 非 headless 判定）。

## 待定点（开工时定）

1. 木桩血量模式：真无敌 / 自动重生 / 按键重置。
2. 入口形态：调试菜单项、快捷键、还是编辑器直接跑独立场景。
3. 要不要命中计数与热量可视化（倾向要，烧水 spike 直接受益）。
4. 木桩外观：灰盒色块占位，还是复用坦克贴图。
5. 实现路线：加第四种敌人走波次链（重但统一），还是独立 dev 场景（轻但与正式关卡有分叉）。

## 验证时机

建议与**烧水音高 spike 同期或略早**——木桩关就是烧水音高的标准试验台，也服务 FEEL-03 和以后所有手感判停。灰盒级粗估 0.5 天。
