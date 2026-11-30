# FEEL-03 — T2 击毁套件 — 验收证据

- 日期：2026-11-30
- Story：FEEL-03（ADR-0022 T2 KILL 套件）
- 构建：`9760ab2`（判停前最后一版实现；其后 `ca4f227` 仅文档）
- 判停表：`production/qa/playtests/playtest-2026-11-19-feel-03-t2.md`（测试人 LeoZhang，键鼠）
- 判停方式：用户实机试玩后口头判停「全部通过」，主会话代录（2026-11-30）
- 全量 GUT：✅ **399/399、1305 断言、警告 3、exit 0**（59s；含新增 `music_manager_test`）

## 判停结果

| 检查项 | 结果 |
|---|---|
| 击毁比命中明显重（一档之差看得出） | ✅ 通过（决定性一项） |
| 冲击环存在感 | ✅ 已关闭（2026-11-27）：与喷溅粒子同色叠加显糊，判停移除；字段保留，F1 可重开 |
| zoom punch 推近幅度 | ✅ 已关闭（2026-11-27）：默认倍率 1.0 |
| 顿帧 90ms 不拖节奏（连杀不卡） | ✅ 通过 |
| 音乐 duck 自然（像"炸"一下，不像 BGM 卡顿） | ✅ 通过 |
| duck 恢复及时（不长时间闷着） | ✅ 通过 |
| 连杀时 duck 不叠乱、不嗡嗡 | ✅ 通过 |
| 击毁特效不遮挡找敌人 | ✅ 通过 |
| 玩家死亡击毁同样有 T2 反馈 | ✅ 通过 |
| 油桶爆炸同样有 T2 | ✅ 通过（连锁爆炸 duck 随爆炸延长，听感自然） |
| 空袭爆炸同样有 T2 | ✅ 通过（与油桶同一路径） |

## 最终数值（维持现值，本轮无改动）

`config/feel.tres` 仍为最小覆盖文件（仅 sfx 三项），以下全部取 `feel_config.gd` 脚本默认值：

| 参数 | 值 | 备注 |
|---|---|---|
| `kill_stop_ms` | 90 ms | T1 `hit_stop_ms` = 60 ms；共用 `global_slow_scale` 0.3，档差只靠时长 |
| `kill_burst_amount` | 30 | 按半径缩放，参照半径 170 px |
| `kill_burst_color` | 橙 (1.0, 0.62, 0.18) | |
| `kill_shake_intensity` / `_duration` / `_frequency` | 16 / 0.35 s / 20 | |
| `kill_impact_ring_radius` / `_spikes` | **0**（关闭） / 10 | 关闭时尖刺无效 |
| `kill_zoom_factor` / `_duration` | **1.0**（关闭） / 0.12 s | |
| `kill_duck_db` / `_duration` | −6 dB / 0.5 s | 0 = 关闭 |
| `kill_rumble_weak` / `_strong` / `_duration` | 0.6 / 0.45 / 0.18 s | 手柄 |

## 通道现状（T2 实际点亮）

| 通道 | T2 |
|---|---|
| 粒子 | 爆散 burst |
| 目标 | —（目标当帧销毁） |
| 光/形 | 冲击环关闭 |
| 相机 | 震屏；zoom punch 关闭 |
| 时间 | 全局慢镜 90 ms（T1 60 ms） |
| 音频 | 爆炸声 + 音乐 duck −6 dB / 0.5 s |
| 触觉 | 击毁震动 |

与 Sprint-01 原始描述（"爆散 + 冲击环 + 震屏 + 镜头推拉 + 顿帧 + 音乐 duck"）的偏差：
**冲击环与镜头推拉于 2026-11-27 判停中移除**，理由为与爆散同色叠加显糊 / 推拉干扰定位。
字段保留为默认关闭的旋钮，可随时在 F1 重开。

## 遗留

1. ~~退出时 ObjectDB 泄漏警告~~ **已修复（2026-11-30）**：根因是 `MusicManager._ready()`
   在 `--headless` 下也 `play_menu()`，进程退出时混音线程已无帧可释放 MP3 playback，
   表现为 `AudioStreamPlaybackMP3` 泄漏 + `bgm_menu.mp3` still in use。
   修法：无头环境不启动音乐（`_can_play_audio()`），真窗口路径不变；
   新增 `tests/unit/core/music_manager_test.gd` 守护。
2. FEEL-08 星级手感未开工（下一步）。
3. 手柄震动分档 FEEL-05 可选，本轮未单独验（T2 触觉通道已随击毁生效）。
