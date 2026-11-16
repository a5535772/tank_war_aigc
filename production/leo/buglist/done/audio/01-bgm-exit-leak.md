# 退出游戏时 bgm_menu.mp3 播放对象泄漏

- 记录：2026-11-07
- 修复：2026-11-16
- 状态：[x] 已修（玩家路径）；headless/测试进程残留为引擎限制，见下

## 修复记录（2026-11-16）

### 根因（隔离探针实验实测）

不是 `_exit_tree()` 写法问题。探针对照矩阵：

| 时机 | 结果 |
|---|---|
| `_exit_tree()` 里 stop/null/free | ❌ 泄漏 |
| `SceneTree.tree_exiting` 里 stop/null/free | ❌ 泄漏 |
| 同帧 stop/null/free + 当帧 `quit()` | ❌ 泄漏 |
| 正常帧里 stop/null/free 后再跑 ~0.3 s | ✅ 干净 |
| stop + stream=null（不 free），跑帧后 quit | ✅ 干净 |
| 只 stop，跑帧后 quit | ✅ 干净 |

结论：`stop()` 之后**必须有活着的帧**，混音线程才能释放 `AudioStreamMP3` /
`AudioStreamPlaybackMP3`。`_exit_tree` / `tree_exiting` 都在最后一帧之后，
之后没有帧，所以怎么清都漏。**最小等待**：50 ms 仍漏，100 ms 干净，200 ms 重复运行稳定。

### 修法

`music_manager.gd` 接管关窗退出：

- `_ready()`：`get_tree().auto_accept_quit = false` + 连 `root.close_requested`。
  （探针验证：`auto_accept_quit = false` 不影响显式 `get_tree().quit()`，退出码原样传递，
  所以不会困住 GUT/测试退出。）
- `_on_close_requested()`：kill tween → `stop()` + `stream = null` + `free()`
  → 等 `SHUTDOWN_RELEASE_SEC = 0.2` 秒墙钟 → `get_tree().quit()`。
- `_exit_tree()` 保留兜底（绕过关窗的退出仍会漏，见下）。

### 诚实残留（引擎限制）

`close_requested` 由引擎侧 DisplayServer 事件发出，headless 无法合成，因此：

- GUT / `--quit-after` 等直接 `quit()` 的进程仍会在末尾打印
  `ObjectDB instances leaked at exit` + `1 resources still in use`。
  进程本身正常退出（exit code 0），OS 回收内存，无实际运行时影响。
- 真实玩家关窗路径已修好；该路径无法用自动化测试覆盖，靠探针实测常量 + 实机验证。
- 要彻底消灭测试输出的警告，需自建一层 GUT 启动器接管退出，成本高于低优先 bug 的价值，暂不做。

## 现象
GUT 全量跑完后 Godot 退出时打印：
`Leaked instance: AudioStreamMP3 / AudioStreamPlaybackMP3`、
`ERROR: 1 resources still in use at exit (res://assets/audio/music/bgm_menu.mp3)`。

## 位置
`src/core/audio/music_manager.gd`。`_exit_tree()` 已经做了 `_player.stop()` + `stream = null` + `free()`，
但仍拦不住 AudioServer 在音频线程释放播放对象，属于退出时序竞态。

## 影响
只是退出噪音；测试通过、exit code 0，不影响游戏运行。

## 待办
退出流程里停播后等音频线程真正释放（或换用可显式释放的播放方式），
再跑全量确认 `ObjectDB instances leaked` 消失。