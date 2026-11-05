# FEEL-04 — F1 实时调参面板 — 验收证据

- 日期：2026-11-05
- Story：FEEL-04（ADR-0022 落地前置工具）
- 截图：`feel_tuner_f1.png`（1920×1080，真窗口 Forward+/Vulkan 渲染）

## 验证方法

临时 dev 场景（`src/scenes/dev/_feel_tuner_preview.tscn`）在中性底色上实例化
`res://src/tools/feel_tuner.tscn`，打开面板后取 `get_viewport().get_texture()
.get_image()` 存 PNG，再退出。场景用完即删，截图保留。

## 通过项

| 检查 | 结果 |
|---|---|
| 面板在真窗口渲染 | ✅ 右对齐 560px 侧栏，全高，可滚动 |
| 分组顺序 = 档位阶梯 | ✅ 开炮 FEEL-01 → 命中 T1 FEEL-02 → 击毁 T2 FEEL-03 → … |
| 中文标题/按钮/页脚正常 | ✅ SystemFont（微软雅黑），无方框 |
| 字段名无截断 | ✅ 最长名 `hit_weakpoint_shake_mult` 完整显示（13px + 省略号兜底） |
| 浮点 = 滑杆 | ✅ `fire_recoil_distance` 等 |
| 整数 = SpinBox | ✅ `hit_stop_ms` 40 / `kill_stop_ms` 60 / `kill_burst_amount` 30 |
| 颜色 = 取色器 | ✅ `fire_muzzle_color` `ffd159`、`kill_burst_color` `ff9e2e` |
| 当前值实时显示在右列 | ✅ |
| 页脚提示「改动即时生效」 | ✅ |
| 打开时隐藏，F1 切换 | ✅ 截图即 `toggle()` 后状态，标题显示「F1 关闭」 |

## 未覆盖（留给真实操作）

- 拖动滑杆后下一发子弹是否立刻用新值 —— 依赖 `ConfigCatalog._entries`
  缓存的就是 `Feel._config` 指向的同一实例（已读源码确认），面板是就地改这一
  个对象，因此不需要通知链路；真机手感确认在 FEEL-02 调参时一并做。
- 「保存」写回 `res://config/feel.tres` 后重启读回 —— 走
  `ResourceSaver.save(..., FLAG_CHANGE_PATH)`，无 UI 自动化价值，人工点一次即可。

## 自动化

`tests/unit/tools/feel_tuner_model_test.gd` — 13 个用例（字段发现、按档位前缀
分组、越界钳制、快照/还原、校验透出）。全量 GUT：326/326 通过、1012 断言、
警告 4（与 HEAD ff41b88 基线一致）、exit 0。
