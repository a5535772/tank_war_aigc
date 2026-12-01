# Leo Bug 清单（Buglist）

> Leo 自己的 bug 记录，修好后在合适的时候搬进 `production/sprints/`；正式 bug 追踪仍按项目现有 backlog 结构，不要混。
> 目录结构同 `inspiration/`：每个 bug 一张卡片，按系统分子目录，本文件做索引。

## 卡片约定

每张 bug 卡片记：**现象 / 位置 / 影响 / 待办**，状态用 `[ ] 未修 / [x] 已修`。

## Bug 索引

> 约定：未修的 bug 按系统分子目录（如 `tests/`）；修复并验证后移入 `done/`（保留原子目录）。

### 已修复（done/）
- [x] [必杀技结尾的 Duang 同时触发弹反并失败](combat-loop/01-skill-duang-double-trigger.md) — 已修：补设 `process_physics_priority=-50`，CombatLoop 先于 Parry 认领 Duang；待实机复验后移入 `done/`
- [x] [激光零能量用例偶发 slot >= slot_max](done/tests/01-flaky-laser-zero-energy-test.md) — 已修：假 id 9001 在 ObjectDB 容量不足时越界报错，改用 -1 哨兵，5 轮全量全绿
- [x] [退出游戏时 bgm_menu.mp3 播放对象泄漏](done/audio/01-bgm-exit-leak.md) — 关窗路径已修（stop 后等 0.2s 再 quit）；headless 测试进程残留属引擎限制
- [x] [敌人配置血量不生效（current_health 初始化错位）](done/combat/01-enemy-config-health-not-applied.md) — 已修：apply_max_health 同时写上限与当前血，四组回归测试钉住