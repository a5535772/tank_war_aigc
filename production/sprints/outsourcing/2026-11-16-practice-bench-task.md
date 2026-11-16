# 外包任务书：木桩练习场（测试关）设施

> 交给外部 AI 执行的任务说明。所有路径与结构已对照当前代码核对过，照做即可。
> 任务编号：BENCH-01　｜　提出：2026-11-16　｜　状态：待执行

---

## 0. 背景与目标

项目：`D:/work/godot/tank_war_aigc`，Godot 4.6.3，GDScript，当前分支 `wip/sprint-01-feel`（**不要切换分支**）。

目标：构建一套**长期可复用**的测试关设施。第一个测试关是「木桩练习场」：复用真实 Arena，场上只有一个不动的木桩敌人，用于反复验证打击手感。以后新增测试关**只加数据文件，不改代码**。

## 1. 硬性约束（违反即返工）

1. **不要做任何 git commit**。改完留在工作区即可。
2. 游戏数值必须数据驱动，**不得硬编码**在脚本里（写进 `.tres`）。
3. 所有 public 函数要有 doc comment（**英文**，与仓库现有风格一致）；UI 显示文字用**中文**。
4. 不修改任何战役配置：`config/levels/level_0*.tres`、`config/levels/waves/*.tres`、`config/levels/campaign_ch1.tres` 一律不动。
5. 不新增 autoload（避免编辑器 autoload 缓存问题）。
6. 每完成一处改动都要跑测试，不能只看「没报错」。

## 2. 已知坑（务必避开）

- **物理回调里新增碰撞节点会报错**：`Can't change this state while flushing queries`。木桩死亡重生必须用 `SceneTreeTimer`（延迟 0.6s），**不能**在 `entity_died` 信号里直接 `add_child`。
- **`_ready` 子节点先于父节点**：设置血量必须调已有的 `DamageableComponent2D.apply_max_health(hp)`（同时写上限和当前血），**不能只写 `max_health`**。
- **类型化字典不能用已释放对象作键**：若要做任何 bookkeeping 字典，键用 `get_instance_id()`（int），不要用 Node 引用。
- Godot 会在新建 `.gd` 后生成同名 `.uid` 文件，这些要保留（仓库跟踪 `.uid`）。

## 3. 文件清单

**新建 9 个**

1. `src/gameplay/levels/test_bench_definition.gd`
2. `src/gameplay/levels/bench_entry.gd`
3. `src/gameplay/levels/bench_manifest.gd`
4. `config/levels/benches/bench_dummy.tres`
5. `config/levels/benches/bench_manifest.tres`
6. `config/levels/benches/README.md`
7. `src/gameplay/enemies/dummy_target.gd` + `dummy_target.tscn`
8. `src/tools/bench_panel.gd` + `bench_panel.tscn`

**修改 6 个**

9. `src/combat/damageable_component_2d.gd`（加 immortal）
10. `src/game/game_director.gd`（练习场模式）
11. `src/scenes/arena/arena.gd`（bench 分支）
12. `src/gameplay/powerups/powerup_director.gd`（掉落后卫）
13. `src/scenes/main_menu/main_menu.gd`（调试入口）
14. `src/scenes/dev/README.md`（指向新体系）

**测试（新建 2 + 追加 2）**

15. `tests/unit/levels/test_bench_definition_test.gd`
16. `tests/unit/enemies/dummy_target_test.gd`
17. 在 `tests/unit/combat/damageable_component_test.gd` **追加**用例
18. 在 `tests/unit/powerups/` 现有 director 测试 **追加**用例

---

## 4. 逐步实现

### 步骤 1：数据模型

**`src/gameplay/levels/test_bench_definition.gd`**

```gdscript
class_name TestBenchDefinition
extends Resource

## Pure data for one reusable test bench (practice / verification level).
##
## A bench reuses the real Arena scene but spawns a single dummy target instead
## of waves, so feel and combat tuning can be iterated without touching campaign
## configs. Add a new bench by authoring one .tres and registering it in
## config/levels/benches/bench_manifest.tres — no code change required.

@export var bench_id: String = ""
@export var display_name: String = ""
@export var subtitle: String = ""
## Dummy spawn offset from the arena centre (arena floor is centred on origin).
@export var dummy_position: Vector2 = Vector2.ZERO
## Health used in normal (non-immortal) mode.
@export var dummy_health: int = 100
## Whether the bench starts in immortal mode (damage feedback plays, never dies).
@export var start_immortal: bool = true


func validate() -> Array[String]:
	var errors: Array[String] = []
	if bench_id.is_empty():
		errors.append("bench_id must not be empty")
	if display_name.is_empty():
		errors.append("display_name must not be empty")
	if dummy_health < 1:
		errors.append("dummy_health must be >= 1")
	return errors
```

**`src/gameplay/levels/bench_entry.gd`** — 先读 `src/core/config/catalog_entry.gd`，照它的写法：

```gdscript
class_name BenchEntry
extends Resource
@export var key: StringName = &""
@export var path: String = ""
```

**`src/gameplay/levels/bench_manifest.gd`** — 先读 `src/core/config/catalog_manifest.gd`，照它的写法：

```gdscript
class_name BenchManifest
extends Resource
@export var entries: Array[BenchEntry] = []
```

**`config/levels/benches/bench_dummy.tres`**

```
[gd_resource type="Resource" script_class="TestBenchDefinition" load_steps=2 format=3]

[ext_resource type="Script" path="res://src/gameplay/levels/test_bench_definition.gd" id="1"]

[resource]
script = ExtResource("1")
bench_id = "dummy_basic"
display_name = "木桩练习场"
subtitle = "F3 切换无敌/普通 · R 重置 · Esc 返回"
dummy_position = Vector2(0, 0)
dummy_health = 100
start_immortal = true
```

**`config/levels/benches/bench_manifest.tres`** — 一个 entry 指向上面那个文件，sub_resource 结构照 `config/catalog_manifest.tres`：

```
[gd_resource type="Resource" script_class="BenchManifest" load_steps=4 format=3]

[ext_resource type="Script" path="res://src/gameplay/levels/bench_manifest.gd" id="1"]
[ext_resource type="Script" path="res://src/gameplay/levels/bench_entry.gd" id="2"]

[sub_resource type="Resource" id="BenchEntry_dummy"]
script = ExtResource("2")
key = &"dummy_basic"
path = "res://config/levels/benches/bench_dummy.tres"

[resource]
script = ExtResource("1")
entries = Array[BenchEntry]([SubResource("BenchEntry_dummy")])
```

**`config/levels/benches/README.md`** — 写清：这是什么、如何新增一个 bench（三步：建 `.tres`、manifest 加 entry、主菜单自动出现）、各字段含义、与 `src/scenes/dev/` 旧 spike 的关系。

### 步骤 2：`DamageableComponent2D` 加 immortal 旗标

在 `src/combat/damageable_component_2d.gd`：

1. 在导出字段区（`max_health` 那几行附近）加：

```gdscript
## When true the entity takes and reports damage but never dies: health is
## refilled right after the hit resolves. Used by the practice dummy (and
## reusable for tutorial / cinematic invulnerable targets).
@export var immortal: bool = false
```

2. 在 `take_damage()` 的 `damage_taken.emit(...)` **之后**、Tier A 处理块（`if feedback_tier == FeedbackTier.TIER_A:`）**之前**插入：

```gdscript
	# Immortal targets report the hit (feedback/VFX/audio all play with the real
	# final_damage) but the pool is restored before any death evaluation runs.
	if immortal:
		current_health = max_health
```

**不要**改动这段之前的任何伤害计算逻辑。`health_changed` 仍会在本帧报告一次扣血后的值，这是可接受的（木桩没有血条 UI）。

### 步骤 3：木桩实体

**`src/gameplay/enemies/dummy_target.tscn`**

结构照 `src/gameplay/enemies/red_turret.tscn`：

- 根节点 `DummyTarget`（`StaticBody2D`，`collision_layer = 4`，`collision_mask = 1`）
- 子节点 `DamageableComponent2D`（`script = res://src/combat/damageable_component_2d.gd`）
- **不要**加贴图，视觉由脚本 `_draw` 画

**`src/gameplay/enemies/dummy_target.gd`**

```gdscript
class_name DummyTarget
extends StaticBody2D

## Stationary practice target for the test-bench levels.
##
## Takes damage and plays the full feel kit through the normal DamageableComponent2D
## pipeline, but never moves, never fires and is controlled by a
## [TestBenchDefinition]. In immortal mode it reports every hit yet refills
## before death; in normal mode it dies and the Arena respawns it.

signal died(dummy: DummyTarget)

var _damageable: DamageableComponent2D
var _bench: TestBenchDefinition


func _ready() -> void:
	add_to_group("bench_dummy")
	_damageable = $DamageableComponent2D
	_damageable.entity_died.connect(_on_entity_died)


## Apply the bench definition (health cap + starting immortal mode).
func configure(bench: TestBenchDefinition) -> void:
	_bench = bench
	_damageable.apply_max_health(bench.dummy_health)
	_damageable.immortal = bench.start_immortal
	queue_redraw()


## Toggle immortal mode at runtime (F3 panel). Turning it on refills the pool.
func set_immortal(enabled: bool) -> void:
	_damageable.immortal = enabled
	if enabled:
		refill()


## Restore full health.
func refill() -> void:
	_damageable.current_health = _damageable.max_health


## Accessor for the F3 panel readouts.
func get_damageable() -> DamageableComponent2D:
	return _damageable


## Duck-typed enemy contract shared with RedTurret / EnemyTank.
func get_player_index() -> int:
	return -1


## Called by DamageableComponent2D after a killing blow (normal mode only).
func on_death() -> void:
	died.emit(self)


func _on_entity_died(_entity_id: int, _killer_id: int, _damage_type: int, _pos: Vector2) -> void:
	on_death()


func _draw() -> void:
	# 3 concentric rings + crosshair, ~24 px outer radius, neutral grey + amber.
```

**注意**：不要在 `on_death()` 里 `queue_free()`——由 Arena 决定重生时机与销毁。

### 步骤 4：`GameDirector` 练习场模式

在 `src/game/game_director.gd` 加：

```gdscript
var _bench: TestBenchDefinition = null


## True while a test bench is loaded instead of a campaign level.
func is_bench_mode() -> bool:
	return _bench != null


## The bench currently loaded (null in campaign mode).
func get_current_bench() -> TestBenchDefinition:
	return _bench


## Select a bench and enter PLAYING without touching the campaign progression.
## Split from start_test_bench so tests can select without a scene change.
func select_bench(bench: TestBenchDefinition) -> void:
	_bench = bench
	state = GameState.PLAYING
	state_changed.emit(state)


## Load the arena for [bench]. Campaign indexing is untouched, so returning to
## the menu or restarting never corrupts a real run.
func start_test_bench(bench: TestBenchDefinition) -> void:
	select_bench(bench)
	Feel.reset_time()
	get_tree().change_scene_to_file(ARENA_SCENE)


## Test seam (TR-test-004): force or clear bench mode without a scene change.
func test_set_bench(bench: TestBenchDefinition) -> void:
	_bench = bench
```

并在 `start_game()` 里加一行 `_bench = null`（保证从菜单开新战役时退出 bench 模式）。

### 步骤 5：`Arena` bench 分支

在 `src/scenes/arena/arena.gd` 的 `_ready()` 里，把现有的

```gdscript
	_level = GameDirector.get_current_level()
	if _level == null:
		push_error("[arena] GameDirector has no current level; falling back to menu")
		GameDirector.return_to_menu()
		return

	# Fresh-run economy (Resources is an autoload and survives scene reloads).
	Resources.register_player(_player_slot)
	Resources.reset_player(_player_slot)

	_wire_signals()
	_sync_hud()
	_start_waves()
```

改成：

```gdscript
	# Fresh-run economy (Resources is an autoload and survives scene reloads).
	Resources.register_player(_player_slot)
	Resources.reset_player(_player_slot)

	_wire_signals()

	if GameDirector.is_bench_mode():
		# Practice benches reuse the whole arena (camera, HUD, F1/F2, feel layer)
		# but skip campaign waves and win/lose progression.
		_start_bench(GameDirector.get_current_bench())
	else:
		_level = GameDirector.get_current_level()
		if _level == null:
			push_error("[arena] GameDirector has no current level; falling back to menu")
			GameDirector.return_to_menu()
			return
		_sync_hud()
		_start_waves()
```

新增常量与成员：

```gdscript
const DUMMY_SCENE := preload("res://src/gameplay/enemies/dummy_target.tscn")
const BENCH_PANEL_SCENE := preload("res://src/tools/bench_panel.tscn")
const BENCH_RESPAWN_SEC := 0.6

var _bench_dummy: DummyTarget = null
```

新增函数：

```gdscript
func _start_bench(bench: TestBenchDefinition) -> void:
	if bench == null:
		push_error("[arena] bench mode with no bench definition; returning to menu")
		GameDirector.return_to_menu()
		return
	_spawn_bench_dummy(bench)
	_hud.show_wave_banner(bench.display_name, bench.subtitle, 2.5)
	_hud.set_enemies_remaining(0)
	_spawn_bench_panel()
	InputReader.register_aim_source(_tank)
	print("[arena] bench '%s' ready — shoot the dummy, F3 panel, Esc menu" % bench.bench_id)


func _spawn_bench_dummy(bench: TestBenchDefinition) -> void:
	var dummy: DummyTarget = DUMMY_SCENE.instantiate() as DummyTarget
	_enemy_parent.add_child(dummy)
	dummy.global_position = bench.dummy_position
	dummy.configure(bench)
	var dmg := dummy.get_damageable()
	if dmg != null:
		dmg.damage_taken.connect(_on_enemy_damage_taken.bind(dummy))
	dummy.died.connect(_on_bench_dummy_died)
	_bench_dummy = dummy


func _on_bench_dummy_died(dummy: DummyTarget) -> void:
	# Reuse the T2 kill feedback but never the campaign bookkeeping or drop rolls.
	Feel.kill(dummy.global_position, <与 _on_turret_died 相同的半径>)
	_play_sfx(_boom_stream, 1.0)
	_bench_dummy = null
	dummy.queue_free()
	# entity_died fires inside a physics query flush, so the new body must be
	# mounted after the physics step finishes.
	get_tree().create_timer(BENCH_RESPAWN_SEC).timeout.connect(_respawn_bench_dummy)


func _respawn_bench_dummy() -> void:
	if not GameDirector.is_bench_mode():
		return
	var bench := GameDirector.get_current_bench()
	if bench != null:
		_spawn_bench_dummy(bench)


func _spawn_bench_panel() -> void:
	if not OS.is_debug_build():
		return
	if DisplayServer.get_name() == "headless":
		return
	add_child(BENCH_PANEL_SCENE.instantiate())
```

**另外必须检查并加守卫**：

- `_update_run_state(delta)` 或任何按 `_enemies_remaining` / `_wave_manager` 判胜负的代码，在 bench 模式下直接跳过（`if GameDirector.is_bench_mode(): return`）。
- `_register_enemy_killed()` 只在战役路径被调用，bench 不要走它。
- `<与 _on_turret_died 相同的半径>` 请照该函数实际传参填，不要自造数值。

### 步骤 6：`PowerupDirector` 掉落后卫

`src/gameplay/powerups/powerup_director.gd` 的 `_on_combat_entity_died()` 第一行加：

```gdscript
	# Practice benches must never roll drops: the dummy would litter the field.
	if GameDirector.is_bench_mode():
		return
```

### 步骤 7：F3 面板

`src/tools/bench_panel.gd` + `.tscn`，**完全照抄 `src/tools/audio_tuner.gd` 的实现模式**（CanvasLayer、`layer = 128`、`PROCESS_MODE_ALWAYS`、SystemFont CJK 字体列表、`_unhandled_input` 处理 `KEY_F3`、`get_viewport().set_input_as_handled()`、默认隐藏）。

内容（`PanelContainer` + `VBoxContainer`）：

- 标题 `"BENCH · F3 关闭"` + 右侧「重置」按钮
- 一行模式按钮：`"模式：无敌"` ⇄ `"模式：普通"`（点击切换，调 `dummy.set_immortal()`）
- 只读读数标签：`血量 xxx/xxx`、`命中 N`、`累计伤害 N`
- 预留一行空位，注释写 `# TODO: boiling-heat readout (FEEL-09 spike)`

读数来源：`get_tree().get_first_node_in_group("bench_dummy")`，为空时显示 `—`。
每帧在 `_process` 刷新（面板只在 bench 模式存在，开销可忽略）。
命中/伤害计数通过监听该 dummy 的 `DamageableComponent2D.damage_taken` 累加，切换/重生时重置并重新连接。

`.tscn` 只要根 `CanvasLayer` + 脚本，和 `audio_tuner.tscn` 一样。

### 步骤 8：主菜单调试入口

`src/scenes/main_menu/main_menu.gd`：在 `_ready()` 里，若

```gdscript
OS.is_debug_build() and DisplayServer.get_name() != "headless"
```

则加载

```gdscript
const BENCH_MANIFEST := "res://config/levels/benches/bench_manifest.tres"
```

遍历 `entries`，为每个 bench 创建一个 `Button`（文字用 `display_name`），点击时：

```gdscript
GameDirector.start_test_bench(bench)
```

要求：

- 按钮放在屏幕右下角竖排，`focus_mode` 保持默认，**键盘/手柄能聚焦操作**（项目输入规范）
- 资源加载失败时 `push_warning`，不崩溃
- 正式导出版不可见

### 步骤 9：文档

`src/scenes/dev/README.md` 顶部加一段：新的正式验证设施在 `config/levels/benches/` + 主菜单「测试场」，本目录的 spike 仅作历史临时验证，不要再新建同类场景。

---

## 5. 测试要求

先写测试、后写实现（TDD）；至少覆盖：

1. **`tests/unit/levels/test_bench_definition_test.gd`**
   - 默认构造 `validate()` 返回 2 条错误（bench_id 空、display_name 空）
   - 填好字段后返回空数组
   - `dummy_health = 0` 时多一条错误
   - 加载 `bench_manifest.tres`，每个 entry 的 path 能 load 成 `TestBenchDefinition`

2. **`tests/unit/enemies/dummy_target_test.gd`**（继承 `res://tests/mocks/isolated_gut_test.gd`，写法照 `tests/unit/enemies/red_turret_test.gd`）
   - `configure()` 后 `max_health` 与 `current_health` 都等于 `dummy_health`
   - 无敌模式：`take_damage(9999)` 后 `died` 信号**不发射**、`is_dead` 为 false、`current_health == max_health`
   - 无敌模式下 `damage_taken` 信号仍然发射（反馈不能丢）
   - 普通模式：血量打空后 `died` 恰好发射一次
   - `set_immortal(true)` 会把血补满

3. **`tests/unit/combat/damageable_component_test.gd` 追加**
   - `immortal = true` 时连续两次 `take_damage(500)` 都不触发 `entity_died`，且血量回满

4. **`tests/unit/powerups/` 现有 director 测试追加**
   - `GameDirector.test_set_bench(bench)` 后广播一个 killing-blow 的 `combat_entity_died` → `pickup_spawn_requested` 计数为 0
   - `test_set_bench(null)` 恢复后正常掉落
   - 用例结束务必 `test_set_bench(null)` 清理

5. **`GameDirector` 测试**（有现成文件则追加，没有则在 `tests/unit/game/` 新建）
   - `select_bench(bench)` 后 `is_bench_mode()` 为 true，且 `get_current_level_index()` **保持原值**（战役索引未被改动）
   - `test_set_bench(null)` 后 `is_bench_mode()` 为 false

## 6. 验证命令

```bash
# 全量测试（必须 0 失败；基线是 363 通过，新增后应更多）
"D:/work/godot/Godot_v4.6.3-stable_win64/Godot_v4.6.3-stable_win64_console.exe" --headless --path "D:/work/godot/tank_war_aigc" -s res://addons/gut/gut_cmdln.gd

# 主菜单 smoke（不得出现 SCRIPT ERROR / Parse Error）
"D:/work/godot/Godot_v4.6.3-stable_win64/Godot_v4.6.3-stable_win64_console.exe" --headless --path "D:/work/godot/tank_war_aigc" res://src/scenes/main_menu/main_menu.tscn --quit-after 60
```

另外做一次 bench 冒烟：临时场景（放 `tmp_bench_probe.tscn/.gd`，验证完**必须删除**，包括 `.uid`）：

```gdscript
extends Node2D
const ARENA := preload("res://src/scenes/arena/arena.tscn")
const BENCH := preload("res://config/levels/benches/bench_dummy.tres")
func _ready() -> void:
	GameDirector.select_bench(BENCH)
	add_child(ARENA.instantiate())
	await get_tree().create_timer(1.5).timeout
	var d = get_tree().get_first_node_in_group("bench_dummy")
	print("BENCH_PROBE dummy=", d != null)
	get_tree().quit(0)
```

期望输出 `BENCH_PROBE dummy=true`，且**没有** `flushing queries` 错误。

## 7. 验收清单（交给 Leo 实机确认）

- [ ] 调试构建主菜单出现「测试场」按钮；正式构建没有
- [ ] 进练习场只有 1 个木桩，没有波次、没有敌人增援、没有掉落物
- [ ] 打木桩：闪白/挤压/火花/顿帧/「叮」全套反馈正常
- [ ] F3 面板：模式切换、重置、命中计数、累计伤害都工作
- [ ] 无敌模式下连打 100 发不死；普通模式下打死 → 约 0.6s 后重生
- [ ] Esc 回菜单、R 重置练习场且仍在 bench 模式
- [ ] 从菜单正常开始战役 → 波次和掉落一切如常
- [ ] 全量 GUT 绿

## 8. 交付报告格式

完成后按这个结构汇报：

1. 新建/修改的文件列表（含 `.uid`）
2. 全量 GUT 结果尾部输出（Tests / Passing / Failing / Asserts）
3. 三条验证命令实际输出
4. 与任务书的偏差（如有，写明原因）
5. 未完成 / 待确认项
