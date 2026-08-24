extends Node2D

## 反风筝 spike —— 可玩的行为积木沙盒(prototypes/, 非生产代码)
##
## 复用真实 ArenaFloor(地面/边界墙/6 个掩体)、玩家 Tank 和 EnemyTank,把四种
## 反风筝机制做成可独立开关的"行为积木",数字键 1-4 任意混搭。目标是试出哪些
## 组合好玩——每一组好玩的组合就是一种未来敌人的配置原型(远程压制兵/冲锋兵/
## 精英全能兵……)。
##
## 控制(物理键位,1-4 各自切换开/关,可叠加):
##   0  全部关闭(回到 baseline:侦测600/敌速180/无还手)
##   1  交战距离对齐(侦测/开火提到 ~1100px)
##   2  远程压制弹幕(中远距离散射,逼走位)
##   3  周期冲刺拉近(每2.4s爆发高速)
##   4  环绕刷怪(持续从玩家周围刷新)
##   R  清场重刷一批敌人
##   G  给自己加满血(省去反复送死)
##
## 运行:在 Godot 编辑器里把 anti_kite_spike.tscn 设为临时主场景运行(F6)。
## 本文件不被主游戏引用。

const TANK_SCENE := preload("res://src/gameplay/tank/tank.tscn")
const ENEMY_TANK_SCENE := preload("res://src/gameplay/enemies/enemy_tank.tscn")
const BULLET_SCENE := preload("res://src/gameplay/weapons/bullet.tscn")
const FLOOR_SCRIPT := preload("res://src/scenes/arena/arena_floor.gd")

# Behaviour blocks — toggled independently, mix freely.
enum Block { RANGE_ALIGN, SUPPRESSION_FIRE, DASH_CLOSER, ENCIRCLE_SPAWN }

const BLOCK_KEYS := {
	Block.RANGE_ALIGN: KEY_1,
	Block.SUPPRESSION_FIRE: KEY_2,
	Block.DASH_CLOSER: KEY_3,
	Block.ENCIRCLE_SPAWN: KEY_4,
}

const BLOCK_LABELS := {
	Block.RANGE_ALIGN: "1 交战距离对齐(~1100px)",
	Block.SUPPRESSION_FIRE: "2 远程压制弹幕",
	Block.DASH_CLOSER: "3 周期冲刺拉近",
	Block.ENCIRCLE_SPAWN: "4 环绕刷怪",
}

# Block-1 aligned values: let the tank start shooting before the player can
# freely plink it. Player gun reaches ~1520; 1100 leaves the player a narrow
# outer band (a skill gap) but removes the "enemy never reacts" free kills.
const ALIGNED_DETECTION := 1100.0
const ALIGNED_RANGE_FACTOR := 1.25   # detection * this = drop-off (was 1.2)
# Block-2 suppression cadence / spread.
const SUPPRESS_INTERVAL := 0.9
const SUPPRESS_SPREAD := 0.32        # radians either side of aim
const SUPPRESS_BULLETS := 3
const SUPPRESS_MIN_DIST := 320.0     # too close = just charge, don't volley
# Block-3 dash.
const DASH_INTERVAL := 2.4
const DASH_DURATION := 0.45
const DASH_SPEED_MULT := 2.6         # 180 * 2.6 ≈ 468 (briefly faster than player)
# Block-4 encircling spawns.
const ENCIRCLE_INTERVAL := 2.2
const ENCIRCLE_RADIUS := 900.0
const ENCIRCLE_MAX := 10

var _tank: Node2D
var _enemy_parent: Node2D
var _bullets_parent: Node2D
var _enemies: Array[Node2D] = []

# Per-block on/off. Toggled live with keys 1-4.
var _blocks: Dictionary = {
	Block.RANGE_ALIGN: false,
	Block.SUPPRESSION_FIRE: false,
	Block.DASH_CLOSER: false,
	Block.ENCIRCLE_SPAWN: false,
}
# Edge detection for key toggles (don't retrigger every frame held).
var _block_key_held: Dictionary = {
	Block.RANGE_ALIGN: false,
	Block.SUPPRESSION_FIRE: false,
	Block.DASH_CLOSER: false,
	Block.ENCIRCLE_SPAWN: false,
}
var _clear_held: bool = false

var _suppress_timers: Dictionary = {}   # enemy -> float
var _dash_timers: Dictionary = {}        # enemy -> float remaining until dash
var _dash_active: Dictionary = {}        # enemy -> float remaining in dash
var _encircle_timer: float = 0.0

var _hud: Label
var _camera: Camera2D


func _ready() -> void:
	randomize()
	var floor: Node2D = FLOOR_SCRIPT.new() as Node2D
	add_child(floor)

	_enemy_parent = Node2D.new()
	_enemy_parent.name = "Enemies"
	add_child(_enemy_parent)

	_bullets_parent = Node2D.new()
	_bullets_parent.name = "SpikeBullets"
	add_child(_bullets_parent)

	# Player tank — reads keyboard/mouse from the InputReader autoload. The aim
	# source MUST be registered or InputReader can't resolve mouse→world aim and
	# the turret won't turn (arena.gd does the same at its line ~167).
	_tank = TANK_SCENE.instantiate() as Node2D
	(_tank as Tank).player_slot = 0
	_tank.global_position = Vector2.ZERO
	add_child(_tank)
	InputReader.register_aim_source(_tank as Node2D)

	_camera = Camera2D.new()
	_camera.zoom = Vector2(0.9, 0.9)
	add_child(_camera)
	_camera.make_current()

	_build_hud()
	_spawn_initial_enemies()
	_apply_blocks()


func _process(delta: float) -> void:
	if _tank != null and is_instance_valid(_tank):
		_camera.global_position = _camera.global_position.lerp(_tank.global_position, 0.12)
	_handle_hotkeys()
	_dispatch_blocks(delta)
	_update_hud()


func _handle_hotkeys() -> void:
	# 1-4 toggle each block on its rising edge (hold doesn't spam).
	for block_id in BLOCK_KEYS:
		var keycode: int = BLOCK_KEYS[block_id]
		var held := Input.is_physical_key_pressed(keycode)
		var was_held: bool = _block_key_held[block_id]
		if held and not was_held:
			_blocks[block_id] = not bool(_blocks[block_id])
			_apply_blocks()
		_block_key_held[block_id] = held

	# 0 clears all blocks (rising edge).
	if Input.is_physical_key_pressed(KEY_0) and not _clear_held:
		for block_id in _blocks:
			_blocks[block_id] = false
		_apply_blocks()
	_clear_held = Input.is_physical_key_pressed(KEY_0)

	if Input.is_physical_key_pressed(KEY_R):
		_clear_enemies()
		_spawn_initial_enemies()
		_apply_blocks()
	if Input.is_physical_key_pressed(KEY_G):
		var dmg := _tank.get_node_or_null("DamageableComponent2D") as DamageableComponent2D
		if dmg != null:
			dmg.current_health = dmg.max_health


# ---------------------------------------------------------------------------
# Enemy setup
# ---------------------------------------------------------------------------

func _spawn_initial_enemies() -> void:
	# A spread of tanks at varied ranges so kiting behaviour is immediately visible.
	var spots := [
		Vector2(500, -300),
		Vector2(-600, 250),
		Vector2(300, 500),
		Vector2(-400, -450),
		Vector2(700, 100),
	]
	for p in spots:
		_spawn_tank(p)


func _spawn_tank(pos: Vector2) -> Node2D:
	var e := ENEMY_TANK_SCENE.instantiate() as Node2D
	_enemy_parent.add_child(e)
	e.global_position = pos
	_enemies.append(e)
	if e.has_signal("died"):
		e.died.connect(_on_enemy_died.bind(e))
	# Seed per-enemy timers regardless of which blocks are active, so toggling
	# a block on mid-fight starts ticking immediately.
	_suppress_timers[e] = randf_range(0.2, SUPPRESS_INTERVAL)
	_dash_timers[e] = randf_range(0.5, DASH_INTERVAL)
	_dash_active[e] = 0.0
	return e


func _clear_enemies() -> void:
	for e in _enemies:
		if is_instance_valid(e):
			e.queue_free()
	_enemies.clear()
	_suppress_timers.clear()
	_dash_timers.clear()
	_dash_active.clear()


func _on_enemy_died(_e_unused: Node2D, e: Node2D) -> void:
	_enemies.erase(e)
	_suppress_timers.erase(e)
	_dash_timers.erase(e)
	_dash_active.erase(e)


# ---------------------------------------------------------------------------
# Block switching / per-block behaviour
# ---------------------------------------------------------------------------

## Re-apply every enemy's base config to match the currently-active blocks.
## Called whenever a block is toggled (or enemies respawn). Restores baseline
## for blocks that just turned off so toggling is reversible mid-fight.
func _apply_blocks() -> void:
	_encircle_timer = ENCIRCLE_INTERVAL  # spawn soon when block 4 turns on

	var align: bool = bool(_blocks[Block.RANGE_ALIGN])
	var dash: bool = bool(_blocks[Block.DASH_CLOSER])
	for e in _enemies:
		if not is_instance_valid(e):
			continue
		var cfg := EnemyTankConfig.new()
		if align:
			cfg.detection_range = ALIGNED_DETECTION
		(e as EnemyTank).test_set_config(cfg)
		# If the dash block is off, make sure no enemy is left in a sped-up state.
		if not dash:
			_dash_active[e] = 0.0
			_dash_timers[e] = randf_range(0.5, DASH_INTERVAL)


func _dispatch_blocks(delta: float) -> void:
	if _tank == null or not is_instance_valid(_tank):
		return
	if bool(_blocks[Block.SUPPRESSION_FIRE]):
		_tick_suppression(delta)
	if bool(_blocks[Block.DASH_CLOSER]):
		_tick_dash(delta)
	if bool(_blocks[Block.ENCIRCLE_SPAWN]):
		_tick_encircle(delta)


func _tick_suppression(delta: float) -> void:
	var ppos := _tank.global_position
	for e in _enemies:
		if not is_instance_valid(e):
			continue
		var to_p := ppos - e.global_position
		var dist := to_p.length()
		# Volley from mid/far range; too close and the tank just rams.
		if dist < _detection_of(e) or dist < SUPPRESS_MIN_DIST:
			continue
		var t: float = _suppress_timers.get(e, 0.0) - delta
		_suppress_timers[e] = t
		if t <= 0.0:
			_suppress_timers[e] = SUPPRESS_INTERVAL
			_fire_suppression_volley(e, to_p.normalized())


func _fire_suppression_volley(e: Node2D, aim: Vector2) -> void:
	for i in SUPPRESS_BULLETS:
		var off: float = lerp(-SUPPRESS_SPREAD, SUPPRESS_SPREAD,
			0.0 if SUPPRESS_BULLETS == 1 else float(i) / (SUPPRESS_BULLETS - 1))
		var dir := aim.rotated(off)
		var b: Node2D = BULLET_SCENE.instantiate() as Node2D
		_bullets_parent.add_child(b)
		b.global_position = e.global_position + dir * 26.0
		(b as Bullet).configure(
			dir, 380.0, 8.0, e,
			-1,                              # enemy faction
			CombatEventBus.allocate_action_id(),
			0, 0, true, 2.2)


func _tick_dash(delta: float) -> void:
	for e in _enemies:
		if not is_instance_valid(e):
			continue
		# Active dash window.
		var active: float = float(_dash_active.get(e, 0.0))
		if active > 0.0:
			active -= delta
			_dash_active[e] = active
			if active <= 0.0:
				(e as EnemyTank).test_set_config(_config_for_enemy(e))  # back to base
			continue
		# Wind-up toward the dash.
		var cd: float = float(_dash_timers.get(e, 0.0)) - delta
		_dash_timers[e] = cd
		if cd <= 0.0:
			_dash_timers[e] = DASH_INTERVAL
			_dash_active[e] = DASH_DURATION
			var cfg := _config_for_enemy(e)
			cfg.move_speed = 180.0 * DASH_SPEED_MULT
			cfg.acceleration = 1600.0
			(e as EnemyTank).test_set_config(cfg)


func _config_for_enemy(e: Node2D) -> EnemyTankConfig:
	# Base config honours the range-align block so a dash during a range-aligned
	# run keeps the extended detection instead of snapping back to 600.
	var cfg := EnemyTankConfig.new()
	if bool(_blocks[Block.RANGE_ALIGN]):
		cfg.detection_range = ALIGNED_DETECTION
	return cfg


func _tick_encircle(delta: float) -> void:
	_encircle_timer -= delta
	if _encircle_timer > 0.0:
		return
	_encircle_timer = ENCIRCLE_INTERVAL
	if _enemies.size() >= ENCIRCLE_MAX:
		return
	var angle := randf_range(0.0, TAU)
	var pos := _tank.global_position + Vector2.RIGHT.rotated(angle) * ENCIRCLE_RADIUS
	# Keep spawns inside the floor bounds.
	pos.x = clamp(pos.x, -1100.0, 1100.0)
	pos.y = clamp(pos.y, -740.0, 740.0)
	_spawn_tank(pos)


# ---------------------------------------------------------------------------

func _detection_of(e: Node2D) -> float:
	# Reach into the enemy's active config for its detection range.
	if e is EnemyTank and (e as EnemyTank)._config != null:
		return (e as EnemyTank)._config.detection_range
	return 600.0


func _build_hud() -> void:
	_hud = Label.new()
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(_hud)
	_hud.position = Vector2(16, 12)
	_hud.add_theme_font_size_override("font_size", 18)


func _update_hud() -> void:
	var alive := 0
	for e in _enemies:
		if is_instance_valid(e):
			alive += 1
	var lines := PackedStringArray()
	lines.append("[anti-kite spike]  数字键 1-4 切换机制,可任意混搭 | 0 全关 | R 重刷 | G 回血")
	for block_id in BLOCK_KEYS:
		var on := bool(_blocks[block_id])
		var mark := "ON " if on else "off"
		lines.append("  [%s] %s" % [mark, BLOCK_LABELS[block_id]])
	lines.append("敌人:%d" % alive)
	_hud.text = "\n".join(lines)
