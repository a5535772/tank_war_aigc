extends "res://tests/mocks/isolated_gut_test.gd"

## Bomber unit tests (design/gdd/bomber-enemy.md).
##
## Covers the duck-typed enemy contract (get_player_index, on_death signal),
## the config seam, knockback hook, config validation, and that the bomber
## ships with the ExplosiveComponent that makes it chain-detonate. Full
## contact/ram behaviour depends on live physics + player group and is
## exercised by playtest, not here.

const BOMBER_SCENE := preload("res://src/gameplay/enemies/bomber.tscn")

var _bombers: Array[Bomber] = []


func after_each() -> void:
	super()
	for b in _bombers:
		if is_instance_valid(b):
			b.free()
	_bombers.clear()


func _bomber_in_tree() -> Bomber:
	var b := BOMBER_SCENE.instantiate() as Bomber
	add_child(b)
	_bombers.append(b)
	return b


func test_bomber_get_player_index_is_minus_one() -> void:
	var b := _bomber_in_tree()
	assert_eq(b.get_player_index(), -1,
		"enemies must report -1 so friendly-fire rules never apply")


func test_bomber_has_explosive_component() -> void:
	var b := _bomber_in_tree()
	var exp := b.get_node_or_null("ExplosiveComponent") as ExplosiveComponent
	assert_not_null(exp, "bomber must carry an ExplosiveComponent (its bomb)")
	assert_true(b.is_in_group("enemy"), "bomber must join the enemy group")


func test_bomber_explosive_joins_explosives_group() -> void:
	var b := _bomber_in_tree()
	var exp := b.get_node("ExplosiveComponent") as ExplosiveComponent
	await get_tree().process_frame
	assert_true(exp.is_in_group("explosives"),
		"the bomb must join the explosives group so it chains with barrels")


func test_bomber_test_set_config_overrides_loaded_config() -> void:
	var b := _bomber_in_tree()
	var cfg := BomberConfig.new()
	cfg.max_health = 17
	cfg.move_speed = 42.0
	b.test_set_config(cfg)
	var dmg: DamageableComponent2D = b.get_node("DamageableComponent2D")
	assert_eq(dmg.max_health, 17, "test_set_config must propagate to damageable")


func test_bomber_on_death_emits_died_once_and_marks_dead() -> void:
	var b := _bomber_in_tree()
	watch_signals(b)
	b.on_death()
	assert_signal_emitted_with_parameters(b, "died", [b])
	b.on_death()
	assert_eq(_signal_watcher.get_emit_count(b, "died"), 1,
		"died must fire exactly once across both on_death calls")


func test_bomber_apply_external_force_ignores_invalid_inputs() -> void:
	var b := _bomber_in_tree()
	b.velocity = Vector2.ZERO
	b.apply_external_force(Vector2.ZERO, 1000.0, 80, &"test")
	b.apply_external_force(Vector2.RIGHT, -100.0, 80, &"test")
	assert_almost_eq(b.velocity.x, 0.0, 0.001,
		"zero direction / negative force must not move the bomber")


func test_bomber_apply_external_force_adds_velocity_kick() -> void:
	var b := _bomber_in_tree()
	b.velocity = Vector2.ZERO
	b.apply_external_force(Vector2.RIGHT, 1000.0, 100, &"test", false)
	assert_gt(b.velocity.x, 0.0,
		"a valid knockback push must add positive x velocity")


func test_bomber_default_config_validates_clean() -> void:
	var cfg := BomberConfig.new()
	var errors := cfg.validate()
	assert_eq(errors.size(), 0, "default BomberConfig must be valid")


func test_bomber_config_rejects_invalid_values() -> void:
	var cfg := BomberConfig.new()
	cfg.max_health = 0
	cfg.move_speed = -1.0
	cfg.warn_distance = 0.0
	var errors := cfg.validate()
	assert_gt(errors.size(), 0, "invalid fields must produce validation errors")
