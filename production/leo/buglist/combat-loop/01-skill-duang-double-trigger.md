# 必杀技结尾的 Duang 同时触发弹反并失败

**状态**：`[x]` 已修（单测 + 冒烟通过，待实机复验）

> **2026-12-01 后续**：技能触发键已从 Duang 改为**攻击键**，本 bug 的
> 「Duang 双重触发」路径随之消失；`is_duang_claimed_for_skill()` 保留但
> 技能路径不再使用，改为 `is_fire_claimed_for_skill()` 防止一次按键既放技能又普通开火。

## 现象

按方向序列 + Duang 施放 **扇火 / 八方** 时，Duang 同时被弹反组件消费，
通常播放「弹反失败」反馈（空弹反 MISS / NO_ENERGY），盖过技能起手。

## 位置

- `src/gameplay/combat_loop/combat_loop.gd`（`_init` 的进程优先级）
- `src/gameplay/abilities/duang_parry_component.gd`（Duang 按下判定）

## 根因

CombatLoop 只设置了 `process_priority = -50`，但 Godot 的 `_physics_process`
排序用的是 **`process_physics_priority`**（默认 0）。

结果：`DuangParryComponent`（物理优先级 0）**先于** CombatLoop 运行，
把结尾的 Duang 当弹反消费掉；CombatLoop 后跑时技能照常成功，
但弹反的失败反馈已经播出去了。

## 修复

1. `CombatLoop._init()` 同时设置 `process_priority = -50` 和
   `process_physics_priority = -50`，确保在 InputReader(-100) 之后、
   Tank / MainWeapon / DuangParry(0) 之前运行。
2. 技能成功认领 Duang 时置 `_duang_claimed`；Parry 在按下帧检查
   `combat_loop.is_duang_claimed_for_skill()`，为真则跳过弹反。
3. 未匹配任何技能序列时，Duang 仍按原逻辑正常弹反。

## 影响

- 误播弹反失败音效/动画，污染技能起手反馈。
- 技能本身仍然成功，但玩家会以为「按键冲突/技能失败」。

## 待办 / 复验

- [ ] 实机：满槽按 `S-W + Duang` 放扇火，确认**没有**弹反失败反馈
- [ ] 实机：满槽按 `A-S-D-W + Duang` 放八方，同样确认
- [ ] 实机：非满槽 / 非序列时按 Duang，弹反应正常触发（不被误吞）
- [ ] 复验通过后移入 `done/combat-loop/`
