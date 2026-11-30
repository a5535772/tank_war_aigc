extends "res://tests/mocks/isolated_gut_test.gd"

## RedTurret unit tests (design/gdd/enemies-system.md).
##
## Covers the duck-typed enemy contract (get_player_index, on_death signal),
## the config seam, config validation, and — the turret-specific behaviour the
## other enemy tests do not cover — timer-driven firing that spawns an enemy
## (non-player, parriable) bullet, plus the no-target and dead guards that
## must suppress fire. Per-frame aim-lerp smoothness over a live physics tick
## is feel, exercised by playtest rather than asserted here.

const RED_TURRET_SCENE := preload("res://src/gameplay/enemies/red_turret.tscn")

var _turrets: Array[RedTurret] = []
## Bullets are parented to get_tree().current_scene by _fire(); GUT does not set
## one, so stand up a throwaway holder and point current_scene at it for the
## firing test. Freed in after_each, taking any spawned bullets with it.
var _scene_holder: Node2D = null


func before_each() -> void:
	super()
	_scene_holder = Node2D.new()
	get_tree().root.add_child(_scene_holder)
	get_tree().current_scene = _scene_holder


func after_each() -> void:
	# Freeze lives on the shared PowerupDirector autoload — thaw it so a frozen
	# state can never leak into another test file.
	PowerupDirector.test_set_time_msec(0.0)
	for t in _turrets:
		if is_instance_valid(t):
			t.free()
	_turrets.clear()
	if is_instance_valid(_scene_holder):
		_scene_holder.free()
	_scene_holder = null
	super()


func _turret_in_tree() -> RedTurret:
	var t := RED_TURRET_SCENE.instantiate() as RedTurret
	add_child(t)
	_turrets.append(t)
	return t


func _fake_player(at: Vector2) -> Node2D:
	var p := Node2D.new()
	add_child(p)
	p.add_to_group("player")
	p.global_position = at
	return p


func _spawned_bullets() -> Array:
	return get_tree().get_nodes_in_group("projectiles")


func test_red_turret_get_player_index_is_minus_one() -> void:
	var t := _turret_in_tree()
	assert_eq(t.get_player_index(), -1,
		"enemies must report -1 so friendly-fire rules never apply")


func test_red_turret_joins_enemy_group() -> void:
	var t := _turret_in_tree()
	assert_true(t.is_in_group("enemy"), "turret must join the enemy group")


func test_red_turret_test_set_config_overrides_loaded_config() -> void:
	var t := _turret_in_tree()
	var cfg := TurretConfig.new()
	cfg.max_health = 53
	t.test_set_config(cfg)
	var dmg: DamageableComponent2D = t.get_node("DamageableComponent2D")
	assert_eq(dmg.max_health, 53, "test_set_config must propagate to damageable")


## Regression (buglist/done/combat/01): the scene's baked max_health used to win
## because the child DamageableComponent2D._ready() runs before the turret's
## and snapshots current_health from the scene value. A config-only health
## change therefore capped the bar but left the spawn HP at the scene number.
func test_red_turret_test_set_config_also_resets_current_health() -> void:
	var t := _turret_in_tree()
	var cfg := TurretConfig.new()
	cfg.max_health = 53
	t.test_set_config(cfg)
	var dmg: DamageableComponent2D = t.get_node("DamageableComponent2D")
	assert_eq(dmg.current_health, 53,
		"current_health must follow the config health, not the scene snapshot")


func test_red_turret_on_death_emits_died_once_and_marks_dead() -> void:
	var t := _turret_in_tree()
	watch_signals(t)
	t.on_death()
	assert_signal_emitted_with_parameters(t, "died", [t])
	# Second call must be a no-op (guards against double death VFX / counts).
	t.on_death()
	assert_eq(_signal_watcher.get_emit_count(t, "died"), 1,
		"died must fire exactly once across both on_death calls")


func test_red_turret_default_config_validates_clean() -> void:
	var cfg := TurretConfig.new()
	var errors := cfg.validate()
	assert_eq(errors.size(), 0, "default TurretConfig must be valid")


func test_red_turret_config_rejects_invalid_values() -> void:
	var cfg := TurretConfig.new()
	cfg.max_health = 0
	cfg.fire_interval = 0.0
	cfg.bullet_speed = -1.0
	cfg.bullet_damage = -5.0
	var errors := cfg.validate()
	assert_eq(errors.size(), 4,
		"each invalid field must produce its own validation error")


func test_red_turret_does_not_fire_without_target() -> void:
	var t := _turret_in_tree()
	var cfg := TurretConfig.new()
	cfg.fire_interval = 0.1
	t.test_set_config(cfg)
	watch_signals(t)
	# No node in the "player" group exists.
	t._fire_timer = 0.0
	t._physics_process(1.0)
	assert_eq(_signal_watcher.get_emit_count(t, "fired"), 0,
		"turret must not fire when it has no player to aim at")
	assert_eq(_spawned_bullets().size(), 0,
		"no bullet should exist without a target")


func test_red_turret_fire_spawns_enemy_bullet_toward_player() -> void:
	var t := _turret_in_tree()
	t.global_position = Vector2.ZERO
	_fake_player(Vector2(100.0, 0.0))	# straight to the right

	var cfg := TurretConfig.new()
	cfg.fire_interval = 0.1
	cfg.bullet_speed = 340.0
	cfg.bullet_damage = 14.0
	cfg.shots_parriable = true
	cfg.body_radius = 24.0
	t.test_set_config(cfg)

	watch_signals(t)
	t._fire_timer = 0.0
	t._physics_process(0.016)

	assert_eq(_signal_watcher.get_emit_count(t, "fired"), 1,
		"expiring the fire timer must fire exactly once")
	var bullets := _spawned_bullets()
	assert_eq(bullets.size(), 1, "firing must spawn exactly one bullet")
	var b := bullets[0] as Bullet
	assert_not_null(b, "spawned projectile must be a Bullet")
	assert_eq(b.instigator_player_id, -1,
		"turret rounds are enemy fire, not same-faction as the player")
	assert_true(b.parriable, "red turret rounds must be Duang-parriable")
	assert_eq(b.instigator, t, "bullet must record the turret as its instigator")
	assert_almost_eq(b.speed, 340.0, 0.001, "bullet speed must come from config")
	assert_almost_eq(b.damage, 14.0, 0.001, "bullet damage must come from config")
	assert_gt(b.direction.x, 0.0,
		"bullet must travel toward the player (to the right)")
	assert_almost_eq(b.global_position.x, 32.0, 0.5,
		"muzzle must sit one body radius + barrel offset out from the turret")


func test_red_turret_does_not_fire_after_death() -> void:
	var t := _turret_in_tree()
	_fake_player(Vector2(100.0, 0.0))
	var cfg := TurretConfig.new()
	cfg.fire_interval = 0.1
	t.test_set_config(cfg)
	watch_signals(t)

	t.on_death()
	t._fire_timer = 0.0
	t._physics_process(0.016)

	assert_eq(_signal_watcher.get_emit_count(t, "fired"), 0,
		"the _dead guard must suppress fire after death")
	assert_eq(_spawned_bullets().size(), 0,
		"a dead turret must not spawn bullets")


func test_red_turret_frozen_suppresses_fire() -> void:
	# Rule 16 (story 7): while the freeze clock runs, enemies stop acting — a
	# turret with an expired fire timer must not fire.
	var t := _turret_in_tree()
	_fake_player(Vector2(100.0, 0.0))
	var cfg := TurretConfig.new()
	cfg.fire_interval = 0.1
	t.test_set_config(cfg)
	watch_signals(t)

	t._fire_timer = 0.0
	PowerupDirector.test_set_time_msec(5000.0)
	t._physics_process(0.016)

	assert_eq(_signal_watcher.get_emit_count(t, "fired"), 0,
		"a frozen turret must not fire even with an expired fire timer")
	assert_eq(_spawned_bullets().size(), 0,
		"a frozen turret must not spawn bullets")
