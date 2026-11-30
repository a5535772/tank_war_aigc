extends "res://tests/mocks/isolated_gut_test.gd"

## EnemyTank unit tests (wave-system vertical slice).
##
## Covers the duck-typed enemy contract (get_player_index, on_death signal
## emission), the test config seam, the minimal knockback velocity hook, and
## the line-of-sight robustness (enemy penetration + debounce) added to fix
## the "wallhack" flicker.

const ENEMY_TANK_SCENE := preload("res://src/gameplay/enemies/enemy_tank.tscn")

var _tanks: Array[EnemyTank] = []
## Auxiliary bodies (walls / fake enemies) created by LOS tests.
var _aux: Array[Node2D] = []


func after_each() -> void:
	super()
	# Freeze lives on the shared PowerupDirector autoload — thaw it so a frozen
	# state can never leak into another test file.
	PowerupDirector.test_set_time_msec(0.0)
	for t in _tanks:
		if is_instance_valid(t):
			t.free()
	_tanks.clear()
	for n in _aux:
		if is_instance_valid(n):
			n.free()
	_aux.clear()


func _tank_in_tree() -> EnemyTank:
	var t := ENEMY_TANK_SCENE.instantiate() as EnemyTank
	add_child(t)
	_tanks.append(t)
	return t


## Build a static collision body on the wall/enemy layer (0x4). If [as_enemy]
## is true it also joins the "enemy" group so the LOS ray treats it as a
## penetrable friendly rather than a blocking wall.
func _static_body(at: Vector2, size: Vector2, as_enemy: bool = false) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.collision_layer = 4
	body.collision_mask = 0
	body.position = at
	add_child(body)
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = size
	shape.shape = rect
	body.add_child(shape)
	if as_enemy:
		body.add_to_group("enemy")
	_aux.append(body)
	return body


## A throwaway node in the "player" group so _acquire_target finds a target.
func _fake_player(at: Vector2) -> Node2D:
	var p := Node2D.new()
	p.global_position = at
	p.add_to_group("player")
	add_child(p)
	_aux.append(p)
	return p


## Tank with a generous detection range in CHASE, looking right at [player],
## positioned so a wall at (150, 0) blocks the ray.
func _los_tank(player: Vector2) -> EnemyTank:
	var t := _tank_in_tree()
	t.global_position = Vector2.ZERO
	var cfg := EnemyTankConfig.new()
	cfg.detection_range = 2000.0
	cfg.los_drop_confirmed_time = 0.3
	cfg.los_gain_confirmed_time = 0.1
	cfg.los_max_enemy_penetrations = 4
	t.test_set_config(cfg)
	t._target = _fake_player(player)
	t._state = EnemyTank.State.CHASE
	t._confirmed_los = true
	t._los_drop_timer = 0.0
	t._los_gain_timer = 0.0
	t._lost_sight_timer = 0.0
	return t


func test_enemy_tank_get_player_index_is_minus_one() -> void:
	var t := _tank_in_tree()
	assert_eq(t.get_player_index(), -1,
		"enemies must report -1 so friendly-fire rules never apply")


func test_enemy_tank_test_set_config_overrides_loaded_config() -> void:
	var t := _tank_in_tree()
	var cfg := EnemyTankConfig.new()
	cfg.max_health = 37
	cfg.move_speed = 99.0
	t.test_set_config(cfg)
	# The seam is also applied to the DamageableComponent2D max health.
	var dmg: DamageableComponent2D = t.get_node("DamageableComponent2D")
	assert_eq(dmg.max_health, 37, "test_set_config must propagate to damageable")


## Regression (buglist/done/combat/01): config health must drive spawn HP, not the
## scene's baked value snapshotted by the child component's earlier _ready().
func test_enemy_tank_test_set_config_also_resets_current_health() -> void:
	var t := _tank_in_tree()
	var cfg := EnemyTankConfig.new()
	cfg.max_health = 37
	t.test_set_config(cfg)
	var dmg: DamageableComponent2D = t.get_node("DamageableComponent2D")
	assert_eq(dmg.current_health, 37,
		"current_health must follow the config health, not the scene snapshot")


func test_enemy_tank_on_death_emits_died_once_and_marks_dead() -> void:
	var t := _tank_in_tree()
	watch_signals(t)
	t.on_death()
	assert_signal_emitted_with_parameters(t, "died", [t])
	# Second call must be a no-op (guards against double death VFX / counts).
	t.on_death()
	assert_eq(_signal_watcher.get_emit_count(t, "died"), 1,
		"died must fire exactly once across both on_death calls")


func test_enemy_tank_apply_external_force_ignores_invalid_inputs() -> void:
	var t := _tank_in_tree()
	t.velocity = Vector2.ZERO
	t.apply_external_force(Vector2.ZERO, 1000.0, 80, &"test")
	t.apply_external_force(Vector2.RIGHT, -100.0, 80, &"test")
	assert_almost_eq(t.velocity.x, 0.0, 0.001,
		"zero direction / negative force must not move the tank")


func test_enemy_tank_apply_external_force_adds_velocity_kick() -> void:
	var t := _tank_in_tree()
	t.velocity = Vector2.ZERO
	t.apply_external_force(Vector2.RIGHT, 1000.0, 100, &"test", false)
	assert_gt(t.velocity.x, 0.0,
		"a valid knockback push must add positive x velocity")


func test_enemy_tank_default_config_validates_clean() -> void:
	var cfg := EnemyTankConfig.new()
	var errors := cfg.validate()
	assert_eq(errors.size(), 0, "default EnemyTankConfig must be valid")


func test_enemy_tank_config_rejects_invalid_values() -> void:
	var cfg := EnemyTankConfig.new()
	cfg.max_health = 0
	cfg.move_speed = -1.0
	cfg.detection_range = 0.0
	var errors := cfg.validate()
	assert_gt(errors.size(), 0, "invalid fields must produce validation errors")


func test_enemy_tank_config_rejects_invalid_los_values() -> void:
	var cfg := EnemyTankConfig.new()
	cfg.los_drop_confirmed_time = 0.0
	cfg.los_gain_confirmed_time = -0.1
	cfg.los_max_enemy_penetrations = -1
	var errors := cfg.validate()
	assert_eq(errors.size(), 3, "each invalid LOS field must produce an error")


# --- Line-of-sight robustness ---------------------------------------------

func test_has_line_of_sight_blocked_by_wall() -> void:
	var t := _los_tank(Vector2(300.0, 0.0))
	_static_body(Vector2(150.0, 0.0), Vector2(20.0, 200.0))
	await get_tree().physics_frame
	assert_false(t._has_line_of_sight(t._target),
		"a wall on the line must block LOS")


func test_has_line_of_sight_penetrates_enemies() -> void:
	var t := _los_tank(Vector2(300.0, 0.0))
	# A friendly body on the same layer but tagged enemy must NOT block sight.
	_static_body(Vector2(150.0, 0.0), Vector2(20.0, 200.0), true)
	await get_tree().physics_frame
	assert_true(t._has_line_of_sight(t._target),
		"another enemy in the line must be penetrated, not blind this tank")


func test_has_line_of_sight_enemy_then_wall_blocks() -> void:
	var t := _los_tank(Vector2(300.0, 0.0))
	_static_body(Vector2(100.0, 0.0), Vector2(20.0, 200.0), true)  # enemy first
	_static_body(Vector2(200.0, 0.0), Vector2(20.0, 200.0))         # wall beyond
	await get_tree().physics_frame
	assert_false(t._has_line_of_sight(t._target),
		"a wall behind a penetrated enemy must still block sight")


func test_lost_sight_timer_not_reset_by_short_flicker() -> void:
	var t := _los_tank(Vector2(300.0, 0.0))
	# Blocked sight.
	_static_body(Vector2(150.0, 0.0), Vector2(20.0, 200.0))
	await get_tree().physics_frame
	# 0.1s of occlusion is below los_drop_confirmed_time (0.3s) — still confirmed.
	t._update_chase(0.1)
	assert_true(t._confirmed_los, "short occlusion must not drop confirmed LOS")
	assert_almost_eq(t._lost_sight_timer, 0.0, 0.001,
		"lost-sight timer must not accumulate while LOS is still confirmed")


func test_lost_sight_timer_accumulates_on_sustained_occlusion() -> void:
	var t := _los_tank(Vector2(300.0, 0.0))
	_static_body(Vector2(150.0, 0.0), Vector2(20.0, 200.0))
	await get_tree().physics_frame
	# 0.4s of occlusion exceeds the 0.3s drop confirmation — LOS is now lost.
	t._update_chase(0.4)
	assert_false(t._confirmed_los, "sustained occlusion must drop confirmed LOS")
	assert_almost_eq(t._lost_sight_timer, 0.4, 0.001,
		"lost-sight timer must accumulate once LOS is confirmed lost")


func test_los_gain_requires_confirmation() -> void:
	var t := _los_tank(Vector2(300.0, 0.0))
	_static_body(Vector2(150.0, 0.0), Vector2(20.0, 200.0))
	await get_tree().physics_frame
	# Lose sight first (0.4s blocked).
	t._update_chase(0.4)
	assert_false(t._confirmed_los, "setup: LOS confirmed lost")
	# Remove the wall. A single 0.05s clear sliver is below the 0.1s gain
	# confirmation, so the lost-sight timer must NOT be reset.
	for n in _aux:
		if n is StaticBody2D and not n.is_in_group("enemy"):
			n.free()
	await get_tree().physics_frame
	t._update_chase(0.05)
	assert_false(t._confirmed_los,
		"a brief clear sliver must not instantly restore confirmed LOS")
	assert_gt(t._lost_sight_timer, 0.0,
		"lost-sight timer must survive a sub-threshold LOS flicker")


# --- Patrol wall-slide / stuck escape -------------------------------------
# The tangent picked from a live slide collision needs real physics (playtest);
# the stuck-escape counter is pure decision logic and is unit-tested here.

func test_enemy_tank_config_rejects_invalid_stuck_values() -> void:
	var cfg := EnemyTankConfig.new()
	cfg.wall_stuck_threshold_frames = 0
	cfg.wall_stuck_min_distance = 0.0
	var errors := cfg.validate()
	assert_eq(errors.size(), 2, "each invalid stuck field must produce an error")


func test_patrol_stuck_counter_accumulates_then_escapes() -> void:
	var t := _tank_in_tree()
	var cfg := EnemyTankConfig.new()
	cfg.wall_stuck_threshold_frames = 5
	cfg.wall_stuck_min_distance = 4.0
	cfg.patrol_change_interval = 3.0
	t.test_set_config(cfg)
	t.global_position = Vector2.ZERO
	t._last_patrol_pos = Vector2.ZERO
	t._patrol_heading = 0.5
	t._stuck_frame_count = 0

	# 4 near-stationary contact frames: counting up, no escape yet.
	for i in range(4):
		t._update_patrol_stuck(true, 0.016)
	assert_eq(t._stuck_frame_count, 4,
		"stationary wall contact must accumulate the stuck counter")

	# 5th frame crosses threshold → forced escape turn resets the counter and
	# resets the patrol timer to a full interval.
	t._patrol_timer = 0.0
	t._update_patrol_stuck(true, 0.016)
	assert_eq(t._stuck_frame_count, 0,
		"reaching the threshold must trigger an escape turn and reset the counter")
	assert_almost_eq(t._patrol_timer, 3.0, 0.001,
		"the escape turn must reset the patrol timer to a full interval")


func test_patrol_stuck_counter_resets_when_moving() -> void:
	var t := _tank_in_tree()
	var cfg := EnemyTankConfig.new()
	cfg.wall_stuck_min_distance = 4.0
	t.test_set_config(cfg)
	t.global_position = Vector2.ZERO
	t._last_patrol_pos = Vector2.ZERO
	t._stuck_frame_count = 3
	# Moved farther than the threshold → not stuck, counter clears.
	t.global_position = Vector2(50.0, 0.0)
	t._update_patrol_stuck(true, 0.016)
	assert_eq(t._stuck_frame_count, 0,
		"actual forward movement must clear the stuck counter")


func test_patrol_stuck_counter_resets_without_wall_contact() -> void:
	var t := _tank_in_tree()
	t._stuck_frame_count = 4
	t.global_position = Vector2.ZERO
	t._last_patrol_pos = Vector2.ZERO
	t._update_patrol_stuck(false, 0.016)
	assert_eq(t._stuck_frame_count, 0,
		"no wall contact must clear the stuck counter")


func test_enemy_tank_frozen_skips_behavior() -> void:
	# Rule 16 (story 7): a frozen tank must not chase, aim, or fire. The fire
	# timer has to hold still (no _update_chase) and the turret must not turn.
	var t := _los_tank(Vector2(0.0, 300.0))
	t._fire_timer = 1.0
	t._aim = 0.0

	PowerupDirector.test_set_time_msec(5000.0)
	t._physics_process(0.016)

	assert_almost_eq(t._fire_timer, 1.0, 0.0001,
		"a frozen tank must not decrement its fire timer")
	assert_almost_eq(t._aim, 0.0, 0.001,
		"a frozen tank must not turn its turret toward the player")
