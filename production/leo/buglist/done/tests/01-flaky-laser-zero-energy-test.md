# laser_weapon_component_test 偶发 `slot >= slot_max` 报错

- 记录：2026-11-16
- 修复：2026-11-17
- 状态：[x] 已修

## 修复记录（2026-11-17）

采用原「待办 2」首选方案：`laser_weapon_component_test.gd` 的
`test_laser_kills_grant_zero_energy` 把 `evt.target_id = 9001` 改为无目标哨兵 `-1`
（该值与断言「0 能量 / 0 连击」无关）。修后连跑 **5 轮全量（388 测试）全绿**，
日志中 `slot >= slot_max` 出现 0 次。只改测试，未动任何运行时代码。

## 根因（已确认，原「撞 id」推测不成立）

两个条件同时满足才报错：

1. **掉落掷中（约 5 %）**：测试广播的击杀事件被 `PowerupDirector` 收到，按
   `drop_chance_normal_enemy = 0.05` 掷掉落；其 RNG 在 `_test_reset()` 里每次新建、
   不设种子（`powerup_director.gd:385`）。掷中后进入 `_death_position()`，因
   `hit_position` 为零，必然走到 id 守卫（`powerup_director.gd:346`）。
2. **守卫本身报错**：`is_instance_id_valid(9001)` → `ObjectDB::get_instance` 取 id 低位作
   槽号，槽号 ≥ 当前槽容量 `slot_max` 时引擎先打印 `slot >= slot_max` 再返回 null，
   GUT 计为 Unexpected Error。容量按 2 的幂扩充且只增不减，所以只有在当次运行的
   对象峰值未撑到 16384 时，槽号 9001 才越界——这才是「时有时无」的来源。

真实对象 id 高位带非零 validator（实测如 `361448362957`），9001（validator 为 0）
不可能撞上真实对象。

## 证据

- 探针：启动时（约 1454 个对象）调 `is_instance_id_valid(9001)` 直接报错；先建 2 万个
  对象再全部释放后，同一调用安静返回 false。
- 确定性复现：临时测试把掉落概率设为 1.0，`target_id = 9001` 每次红、堆栈与全量抓到的
  一致；`target_id = -1` 绿。临时文件已删。

## 影响范围

- 只影响测试。运行时真实对象的槽号一定在已分配范围内，释放后查询只会安静返回 null。
- `resources_test.gd` 的假 id 从 1001 起，启动容量已够大，不触发。

## 遗留处理（2026-11-17）

- **固定掉落 RNG**：直接广播掷骰击杀事件的测试改为注入固定种子
  `RandomNumberGenerator`（种子 `20261117`，经已有的 `PowerupDirector.test_set_rng()`）：
  `resources_test.gd` 在 `before_each` 注入（全部 25 处广播），
  `laser_weapon_component_test.gd` 只在 `test_laser_kills_grant_zero_energy` 内注入。
  `combat_event_bus_test` 的事件非击杀（`is_killing_blow` 默认 false）、不掷骰；
  `powerup_director_test` / `drop_director_test` 原本就用脚本化 RNG，均未改。
- **注释修正**：`powerup_director.gd` 的 `_death_position()` doc comment 改为准确说法——
  报错来自守卫 `is_instance_id_valid` 遇到未分配的槽号，真实 id 不会触发；伪造事件须用 `-1`。
- 修后连跑 3 轮全量 388/388，`slot >= slot_max` 0 次。
- 未覆盖：经 `DamageableComponent2D` 打出真实击杀的测试（敌人 / 爆炸 / 道具集成等）
  仍走无种子的掉落掷骰；它们的 id 真实，不会报此错，按需再统一。
