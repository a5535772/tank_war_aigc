# Sprint-01 — 主炮手感：让这一发炮有重量

*周期：2026-11-05 ～ 2026-11-18（2 周）*
*类型：🎯 手感*
*上接：北极星（`design/gdd/game-concept.md`）→ 施工区·瞬间循环（1–5 秒）*

## 目标

把主炮这条链上断掉的三截接上，并把原生手感三件套换成 Juicee：
**开炮有后坐和炮口焰，命中有火花和顿帧，击毁有震屏和爆炸。**

> 为什么先做这个、不先做 M3：现在的问题是「已有的炮不响」；先堆敌人只会
> 变成「更多不响的炮」。瞬间循环是三层循环的地基（北星施工区第 1 行）。

## 认领（只引用 backlog）

- **FEEL-00** Juicee 落地 + 旧手感系统拆除（阻塞项）
- **FEEL-04** 调参（FeelConfig + F1 面板/Remote Inspector）
- **FEEL-01** 开炮：后坐 + 炮口焰 + 小震屏
- **FEEL-02** 命中：火花 + 闪白 + 顿帧 + 小震屏
- **FEEL-03** 击毁：爆炸 + 震屏 + 顿帧
- **FEEL-05** 手柄震动（可选，时间够就做）

## 只许拧的旋钮 / 不许碰

**只许拧**（全部进 `FeelConfig`，不硬编码在调用点）：

| 旋钮 | 默认起点 | 范围 |
|---|---|---|
| 后坐距离 px | 12 | 4–24 |
| 后坐回弹时长 s | 0.18 | 0.08–0.35 |
| 炮口焰粒子数 | 10 | 4–24 |
| 命中顿帧 ms | 40 | 0–60 |
| 命中震屏强度 | 4 | 0–12 |
| 击毁震屏强度 | 16 | 6–30 |
| 击毁顿帧 ms | 60 | 0–90 |
| 命中火花数 | 10 | 4–24 |

**不许碰**：伤害/射速/弹药数值、敌人数值、关卡布局、波次、掉落概率。
（手感 sprint 不夹带平衡改动；想改的记 backlog。）

## 交付物与时间盒

| # | 交付物 | 验收（肉眼/实机） | 时间盒 |
|---|---|---|---|
| FEEL-00 | `addons/juicee/` 入库、插件启用、`Feel` 接线层、旧系统拆除、测试换血 | 开炮一次可见震屏；全量测试绿；`src/` 里没有第二处写 `Engine.time_scale` 或 `_camera.offset` | 1–2 天 |
| FEEL-04 | `FeelConfig` + F1 调参面板（或 Remote Inspector 导出值） | 游戏运行中改数值立刻生效 | 0.5–1 天 |
| FEEL-01 | 开炮：`Juicee.recoil` + 炮口 `burst` + 小 `shake_camera` | 空房间连开 10 炮，能感到「炮在推坦克」 | 1–2 天 |
| FEEL-02 | 命中：`hit_spark` + `flash` + `hit_stop` 35–60ms + 小震屏 | 打中敌坦/炮塔，能感到「打实了」 | 1–2 天 |
| FEEL-03 | 击毁：`preset_explosion`/`burst` + 震屏 + 顿帧；统一接管敌亡/油桶/坦克亡 | 击毁一个敌人，屏幕「炸」一下 | 1–2 天 |
| FEEL-05 | 手柄 `rumble` 接开炮/命中/击毁 | 手柄有轻重区分 | 0.5 天 |

**顺序**：FEEL-00 → FEEL-04 → FEEL-01 → FEEL-02 → FEEL-03 →（FEEL-05）。
一次只接一个环节；每个环节你实机感受后再下一个。

## 学习任务（边做边学）

1. **Game Feel 三要素 + 2D 射击 hit-stop 区间**（约 40 分钟）：
   后坐/命中停顿/震屏各自解决什么；记住 35–80ms 是常见甜区。
   写 3 句：「这一发炮的重量主要来自哪一项？」
2. **Juicee shake vs 现有 trauma² 模型**（约 30 分钟）：
   读 `JuiceeShakeEffect` 的 intensity/duration/frequency/decay，
   对照 `arena.gd` 的 `_shake_trauma² × 26`，记下参数映射。
   结论写进 `production/sprints/sprint-01-feel-notes.md`（可后补）。

## 判停

sprint 末亲手玩 10 分钟，只回答：

> **「开炮现在有没有重量，说得出吗？」**

- 能 → 截图/录屏归档，commit，进 M3。
- 不能 → 在分支上回滚到 `pre-juicee` tag，记录「发生了什么」，不带病进 M3。

## 风险与对策

| 风险 | 对策 |
|---|---|
| Juicee 在 Godot 4.6.3 上有兼容问题 | README 明确测过 4.6/4.7；FEEL-00 第一天先跑最小验证（开炮震屏），不过立刻停 |
| `hit_stop` 是全局 `Engine.time_scale`，连续命中会「卡顿」 | 命中顿帧从 0ms 起调，先 30–40ms；手感不对就只留火花+闪白；激光保持豁免 |
| 两套系统抢相机/时间 | FEEL-00 同一次改动删掉 arena 的 trauma 和 `_camera.offset` 写入；`src/` 结构检查确认只有 `Feel` 调 Juicee |
| Juicee 并发是引用计数嵌套，不是「强档压制弱档」 | `Feel` 保留 ADR-0014 的档位仲裁；Duang 冻结期间忽略爆炸慢镜 |
| 换测试拖时间 | 10 个 hitstop 测试换成一个 `feel_test.gd`；预算半天，超时就先保行为测试 |
| 顺手想加新功能 | 不允许；新想法记 `backlog.md`，本 sprint 只做手感 |

## 证据

- 每个 FEEL 项：`production/qa/evidence/sprint-01-feel-<item>.png` 或 10 秒录屏。
- 判停笔记写在本文件末尾。
- GUT 全量绿（替换后的基线）。

## 回滚

- 开工前：`git tag pre-juicee`，在 `wip/sprint-01-feel` 分支上做。
- 判停失败：整支回滚，main 不受影响；把失败原因记 `production/sprints/sprint-01.md` 末尾。
- Juicee 本身不可用：退回原生三件套（`HitStopManager` + arena trauma + battle_vfx），
  这次实验记为「发生了什么」，不硬上。

## 完成定义（DoD）

- [ ] FEEL-00～03 全部实机可见，FEEL-04 可调，FEEL-05 可选
- [ ] `src/` 中没有第二处 `Engine.time_scale` / `_camera.offset` 写入
- [ ] 全量 GUT 绿；新增 `feel_test.gd` 覆盖档位仲裁与激光豁免
- [ ] 10 分钟判停通过，证据归档
- [ ] backlog 状态更新；复盘写进本文件

## 复盘（sprint 末填）

- 发生了什么：
- 一句话判停结果：
- 下一 sprint：
