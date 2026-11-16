# Leo Bug 清单（Buglist）

> Leo 自己的 bug 记录，修好后在合适的时候搬进 `production/sprints/`；正式 bug 追踪仍按项目现有 backlog 结构，不要混。
> 目录结构同 `inspiration/`：每个 bug 一张卡片，按系统分子目录，本文件做索引。

## 卡片约定

每张 bug 卡片记：**现象 / 位置 / 影响 / 待办**，状态用 `[ ] 未修 / [x] 已修`。

## Bug 索引

### 音频
- [x] [退出游戏时 bgm_menu.mp3 播放对象泄漏](audio/01-bgm-exit-leak.md) — 关窗路径已修（stop 后等 0.2s 再 quit）；headless 测试进程残留属引擎限制

### 战斗
- [x] [敌人配置血量不生效（current_health 初始化错位）](combat/01-enemy-config-health-not-applied.md) — 已修：apply_max_health 同时写上限与当前血，四组回归测试钉住