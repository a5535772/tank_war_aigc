extends "res://tests/mocks/isolated_gut_test.gd"

## EnemyTank unit tests (wave-system vertical slice).
##
## Covers the duck-typed enemy contract (get_player_index, on_death signal
## emission), the test config seam, and the minimal knockback velocity hook.
## Per-frame AI / line-of-sight behaviour is exercised by playtest, not here —
## it depends on the live physics space and player group.

const ENEMY_TANK_SCENE := preload("res://src/gameplay/enemies/enemy_tank.tscn")

var _tanks: Array[EnemyTank] = []


func after_each() -> void:
	super()
	for t in _tanks:
		if is_instance_valid(t):
			t.free()
	_tanks.clear()


func _tank_in_tree() -> EnemyTank:
	var t := ENEMY_TANK_SCENE.instantiate() as EnemyTank
	add_child(t)
	_tanks.append(t)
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
