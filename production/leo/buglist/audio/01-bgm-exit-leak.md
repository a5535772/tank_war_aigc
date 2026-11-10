# 退出游戏时 bgm_menu.mp3 播放对象泄漏

- 记录：2026-11-07
- 状态：[ ] 未修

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