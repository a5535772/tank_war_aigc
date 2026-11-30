# 敌人配置血量不生效（max_health 与 current_health 初始化顺序错位）

- 记录：2026-11-16
- 修复：2026-11-16
- 状态：[x] 已修

## 修复记录（2026-11-16）

采用条目「待办 1」的**集中式**修法：

- `DamageableComponent2D` 新增 `apply_max_health(health)`：同时写 `max_health` 与
  `current_health`（下限 1），文档注明仅限出生/覆盖期、首次受伤前调用。
- 三个敌人脚本 `_ready()` 与 `test_set_config()` 共 6 处改调该方法，配置值成为出生血唯一来源。
- 场景里写死的 40/60/30 保留作配置缺失兜底，清理属额外重构，未夹带。

**回归测试**（先红后绿，红时分别停在场景值 40/60/30）：

- `damageable_component_test.gd::test_apply_max_health_moves_cap_and_current_health`
- 三个敌人各自的 `test_*_test_set_config_also_resets_current_health`

**端到端实证**：配置临时改 400、场景仍写死 40，实例化真实 `red_turret.tscn`
→ `max_health=400 current_health=400`（修复前是 400/40，3 发即死）。事后配置已还原为 40。

全量 GUT 361/361 绿。

## 现象

把 `config/turret_enemy.tres` 的 `max_health` 从 40 改成 400 当试手感沙袋，
完整重开游戏后，第一关炮台仍然 3 发主炮（18×3）就死，而不是预期的约 23 发。
无头引擎单独 load 配置文件验证，磁盘上的 400 解析正确，问题不在资源缓存。

## 位置

根因是 Godot 的 `_ready()` 子节点先于父节点执行，两处赋值各管一段：

1. `src/combat/damageable_component_2d.gd:64-66`：子组件 `_ready()` 里
   `current_health = max_health`，此刻 `max_health` 还是**场景文件里写死的值**
   （`red_turret.tscn:34` = 40），于是出生当前血量 = 40。
2. `src/gameplay/enemies/red_turret.gd:38`：父节点 `_ready()` 随后才执行
   `_damageable.max_health = _config.max_health`（400），**只改了上限，
   `current_health` 停在 40**，承伤仍按 40 扣，3 发即死。

同一模式三处都有：

| 敌人 | 脚本赋值点 | 场景写死值 |
|---|---|---|
| 炮台 | `red_turret.gd:38` | `red_turret.tscn:34` = 40 |
| 坦克 | `enemy_tank.gd:73` | `enemy_tank.tscn:36` = 60 |
| 自爆车 | `bomber.gd:57` | `bomber.tscn:32` = 30 |

三个脚本的 `test_set_config()`（red_turret.gd:68、enemy_tank.gd:107、
bomber.gd:133）也只写 `max_health`，不同步 `current_health`。

## 影响

- 任何对 `config/{turret_enemy,enemy_tank,bomber}.tres` 血量的调整——平衡调参、
  临时测试沙袋——都不会作用到出生当前血量，只改了上限；血条上限与实际承伤脱节。
- 目前因为场景写死值和配置值恰好相等（40/60/30），平时完全无感知，属潜伏 bug。
- 违反数据驱动单一真源原则：同一份血量在 `.tscn` 和 `.tres` 各存一份。

## 复现

`turret_enemy.tres` 的 `max_health` 40→400，重开打第一关第一波炮台，
3 发即死（预期约 23 发）。

## 待办

1. 选定修法（二选一）：
   - 集中式：`DamageableComponent2D` 加出生期配置入口（如
     `configure_max_health(hp)`，同时写 `max_health` 和 `current_health`，
     注释注明仅限首次受伤前），三个敌人的 `_ready()` / `test_set_config()` 改调它；
   - 最小式：三个敌人脚本赋值后补一行 `current_health` 同步。
2. 补单测钉住「配置血量驱动出生当前血量」（组件级或三敌人各一）。
3. 评估删除三个 `.tscn` 里写死的 `max_health`，让 config 成为唯一真源。
4. 修完后还原本次临时改动：`turret_enemy.tres` 400→40、
   `red_turret.tscn` 400→40（均为未提交的本地改动，`git checkout` 即可）。
