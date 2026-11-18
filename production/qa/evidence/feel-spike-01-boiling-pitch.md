# FEEL-SPIKE-01 / FEEL-09 — 烧水音高 — 验收证据

- 日期：2026-11-18
- 条目：FEEL-09（由 spike FEEL-SPIKE-01 胜出转正）
- 判停表：`production/qa/playtests/playtest-2026-11-16-boiling-pitch.md`（测试人 LeoZhang）
- 代码提交：`11c9067`（叮只在烧水模式、按热度变响）、`f890e4a`（叮声重配方 + 参数移到 F3 + 数值固化）
- 全量 GUT：✅ **392/392、exit 0**

## 判停结论

**选烧水。** 最终数值（沿用测试人保存值）：

| 参数 | 字段 | 值 |
|---|---|---|
| 每发热量 | `sfx_heat_per_hit` | 0.16（约 7 发烧开） |
| 冷却速率 | `sfx_heat_decay_per_sec` | 0.35 /秒（满热约 2.9 s 回零） |
| 音高天花板 | `sfx_pitch_ceiling` | **2.0**（范围同步放宽到 1.0–2.0） |
| 热度抖动 | `sfx_heat_jitter` | **0.01** |
| 叮声音量 | `sfx_ding_volume` | 0.6 |

`config/feel.tres` 固化：`sfx_pitch_ceiling = 2.0`、`sfx_heat_jitter = 0.01`、
`sfx_boiling_default = true`；其余三项等于脚本默认值，不写覆盖行。

## 最终行为

| | 随机版（对照，非默认） | 烧水版（默认） |
|---|---|---|
| 底噪「咚」 | 有 | 有 |
| 「叮」 | 无 | 有，音量 = `0.6 × 打出前热度` |
| 音高 | ±10% 独立随机（叠加在咚上，几乎不可闻） | `lerp(1.0, 2.0, 热度) ± 0.01` |
| 冷枪首发 | — | 无叮，纯咚 |
| 停火 | — | 叮淡出、音高回落 |

随机版**不是被删除**，而是保留为代码内 A/B 对照：`Feel.vary_pitch()` 行为原样未改，
F3 面板可随时切回。

## 叮声合成现状

`Arena._make_ding()`：44100 Hz / 200 ms / 1300 Hz 基音（快衰减）
+ 2.49 倍泛音（慢衰减，撑余韵）+ 前 3 ms 宽带噪声瞬态。
细节与 7 个可调方向见 `production/leo/inspiration/feel/03-ding-synthesis-current.md`。
**音色仍是占位方案**，是否换素材待后续单独决定。

## 复核中做过的事

1. 独立跑全量 GUT 多轮，确认 392 通过、无 `slot >= slot_max` 等偶发错误。
2. 探针验证 F1 面板确实不再渲染 6 个烧水字段（`PANEL_F3_ONLY` 过滤生效）。
3. 探针验证 `main_gun.tres` 补全后载入正常（`version=1`、`ammo_max=6`、`regen=6.0`、`cooldown=0.5`）。
4. 修正 `main_gun.tres`：先由「保存」清空（只剩两行），已手写补回 `version` 与全部字段，
   保留调后值 `ammo_regen_per_sec = 6.0`、`fire_cooldown = 0.5`。

## 未覆盖 / 遗留

- **音高倍率联动时长**：天花板 2.0 时叮的时长由 200 ms 缩短到 100 ms；若后续觉得满热太短促，
  需要解耦音高与时长（重采样或分轨方案）。
- **连射截断**：只有一个 `_ding_sfx` 播放器，快速连射会截断上一发；池化播放器可作为后续优化。
- **叮声素材**：当前为程序占位音，替换素材时只动 `_make_ding()`。
- **弹药节奏**：本次同时把 `main_gun.tres` 调为 `regen = 6.0`、`cooldown = 0.5`（弹匣实际不会打空）；
  是否恢复「打空→回填」留待战斗循环 v2 讨论，不属本条范围。
