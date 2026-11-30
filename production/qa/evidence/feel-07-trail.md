# FEEL-07 — 子弹拖尾 — 验收证据

- 日期：2026-11-05
- Story：FEEL-07（ADR-0022 fire 通道 · 位移/信息）
- 截图：`feel-07-trail.png`（1920×1080 真窗口，zoom 1，三发子弹在飞）

## 通过项

| 检查 | 结果 |
|---|---|
| 子弹后方有逐渐变淡的残影尾迹 | ✅ 每发 8 个残影，向左递减 |
| 尾迹在世界上留下（不是跟着子弹的影分身） | ✅ `world_space = true` |
| 不遮挡瞄准线 | ✅ 残影是子弹本身的淡副本，α 0.35，宽度仅略大于子弹 |
| 数值可调 | ✅ 残影数 / 间隔 / 持续 / 色调 4 个 `fire_trail_*` 旋钮，F1 实时生效 |
| 子弹命中即销毁时尾迹自然排空 | ✅（修复后）停止铺设并在下一个间隔排空残影，见下第 3 条 |
| 全量 GUT | ✅ 331/331、1033 断言、警告 3 |

## 过程中发现并修掉的问题

1. **残影色调乘在子弹贴图上。** 初版把 `fire_trail_color` 设成暖黄
   `(1, .86, .5)`，蓝色子弹 × 暖黄 = 灰绿，尾迹变脏。改为默认纯白 α0.35
   并在字段注释里写明「乘贴图色，染暖色会发灰」，只调 α。
2. **`FeelTunerModel` 的一个潜在缺陷被新字段撞出来。**
   `test_unknown_prefix_is_appended_alphabetically` 这次红了：`Array[StringName].sort()`
   实际不排序，之前能过纯属字典迭代顺序凑巧。改为
   `sort_custom(... String(a) < String(b))`。
3. **子弹打死敌人后残影永久留在屏幕上（实机反馈，2026-11-05 复现并修复）。**
   根因：`Feel.bullet_trail` 用 `JuiceeTrailEffect.new()` 现造 effect，唯一的强引用
   是 Juicee 自己的 `_alive` 列表。子弹命中 `queue_free()` → Juicee 的 context
   watcher 调 `stop()` → `_alive_drop()` → effect 在协程还挂在 `await` 时被释放，
   **负责淡出/释放残影的 drain 代码根本没机会执行**；残影是挂在场景根上的世界空间
   `Sprite2D`，比子弹活得久，于是永久残留。headless 探针复现：子弹死时 9 个残影，
   1.5 秒后仍是 9 个。
   修复：`Feel` 新增 `_trail_keepers`（effect → 释放时刻），按住每个 trail 直到它
   最长可能寿命结束（铺设 `duration` + 每个残影一个 `interval` 的排空 + 余量）再放手。
   同一探针：子弹死时 9 个残影，0.3 秒内归零。
   回归测试：`test_bullet_trail_ghosts_do_not_outlive_the_bullet`（lay → 杀子弹 →
   断言残影归零 → 断言 keeper 释放）。

## 未覆盖（留给实机）

- 连射时 8 个残影 × 多发是否糊成一片 —— 只能实机看；间隔/数量都在 F1 上手拧。
- 敌方子弹暂无尾迹（FEEL-07 只做玩家主炮）。

## 实机判停（2026-11-07，用户首轮）

**通过。** 连射可读性 OK，但默认 8 残影偏密、干扰瞄准线，用户调为 **2 个**
（间隔 0.03s、持续 0.5s、白色 α0.35 不变）。新默认已同步进
`FeelConfig.fire_trail_ghosts` 与 `config/feel.tres`，F1 旋钮表见
`feel-tune-guide.md` 第 3 节。

遗留想法（未开工）：用户希望子弹按 Lv1–Lv5 有一眼可辨的外观升级，当前所有
星级共用同一贴图与尾迹；另提出现有弹体贴图风格不匹配、想要卡通风格。
待战斗循环讨论后一起排期。
