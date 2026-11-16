# laser_weapon_component_test 偶发 `slot >= slot_max` 报错

- 记录：2026-11-16
- 状态：[ ] 未修（未复现，待抓现场）

## 现象

全量 GUT 偶发（重跑可过）：

```
tests/unit/weapons/laser_weapon_component_test.gd
::test_laser_kills_grant_zero_energy
Condition "slot >= slot_max" is true
```

GUT 将其计为 Unexpected Error 导致该用例失败。BENCH-01 实施期间由外部 AI 报告过一次；
本会话随后连跑 **5 轮全量（378 测试）均未复现**，属低概率 flaky。

## 位置与疑似机制

该测试手工构造死亡事件并广播（`laser_weapon_component_test.gd:438-452`）：

```gdscript
evt.target_id = 9001          # 魔法数字，不对应任何真实实例
CombatEventBus.combat_entity_died.emit(evt)
```

`combat_entity_died` 有两个 autoload 订阅者：`Resources` 与 `PowerupDirector`。
后者在掉落路径会经 `_death_position()`（`powerup_director.gd:343-350`）反查实例，
那里已有 `is_instance_id_valid` 守卫，正常情况下失效 id 不会触发 `instance_from_id`。

疑似根因：**魔法 id 9001 在全量运行中可能撞上某个真实存活对象的实例 id**
（ObjectDB id 按进程内对象创建顺序分配，长测试运行中出现小 id 是现实的）。
一旦撞上，守卫放行、`instance_from_id` 的行为随该对象类型而异，引擎就可能打印
`slot >= slot_max`。是否触发取决于此前各测试文件创建/释放了多少对象，即**测试
执行顺序与节点 churn**——这解释了为什么时有时无、单测重跑通常能过。

## 影响

- 只影响测试稳定性（CI 偶发红），不影响游戏运行时逻辑。
- 会逐步侵蚀「全量 GUT 必须全绿」这条阻塞门禁的可信度。

## 待办

1. 下次复现时用 `--verbose` 跑并保留完整堆栈，确认报错到底出自
   `instance_from_id` 还是其他 ObjectDB 查找。
2. 修复方向（确认后二选一）：
   - 首选：该测试断言的是「激光击杀 0 能量」，`target_id` 与断言无关，
     直接改用项目里通用的「无目标」哨兵 `target_id = -1`，消除 id 碰撞面。
   - 备选：测试里真的 `Node2D.new()` 一个对象、用它的 `get_instance_id()`，
     用完 `free()`。
3. 修完后连跑全量 ≥5 轮确认不再出现；若仍出现，说明来源不在本测试，重新排查。
