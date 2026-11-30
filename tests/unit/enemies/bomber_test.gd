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
## Auxiliary nodes (fake player) created by freeze tests.
var _aux: Array[Node] = []


func after_each() -> void:
	super()
	# Freeze lives on the shared PowerupDirector autoload — thaw it so a frozen
	# state can never leak into another test file.
	PowerupDirector.test_set_time_msec(0.0)
	for b in _bombers:
		if is_instance_valid(b):
			b.free()
	_bombers.clear()
	for n in _aux:
		if is_instance_valid(n):
			n.free()
	_aux.clear()


func _bomber_in_tree() -> Bomber:
	var b := BOMBER_SCENE.instantiate() as Bomber
	add_child(b)
	_bombers.append(b)
	return b


func _fake_player(at: Vector2) -> Node2D:
	var p := Node2D.new()
	p.global_position = at
	p.add_to_group("player")
	add_child(p)
	_aux.append(p)
	return p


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


## Regression (buglist/done/combat/01): config health must drive spawn HP, not the
## scene's baked value snapshotted by the child component's earlier _ready().
func test_bomber_test_set_config_also_resets_current_health() -> void:
	var b := _bomber_in_tree()
	var cfg := BomberConfig.new()
	cfg.max_health = 17
	b.test_set_config(cfg)
	var dmg: DamageableComponent2D = b.get_node("DamageableComponent2D")
	assert_eq(dmg.current_health, 17,
		"current_health must follow the config health, not the scene snapshot")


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


func test_bomber_config_rejects_invalid_wall_slide_values() -> void:
	var cfg := BomberConfig.new()
	cfg.wall_slide_turn_angle = 0.0
	cfg.wall_slide_turn_interval = -0.1
	cfg.wall_stuck_flip_time = 0.0
	var errors := cfg.validate()
	assert_eq(errors.size(), 3, "each invalid wall-slide field must produce an error")


# --- Wall-slide steering (AI follow-up) -----------------------------------
# The live "did move_and_slide hit a wall" signal needs real physics (covered
# by playtest); the steering state machine itself is pure decision logic and is
# unit-tested here by calling _engage_wall_slide / _process_contacts directly.

func _bomber_with_wall_config() -> Bomber:
	var b := _bomber_in_tree()
	var cfg := BomberConfig.new()
	cfg.wall_slide_turn_angle = 0.7
	cfg.wall_slide_turn_interval = 0.25
	cfg.wall_stuck_flip_time = 1.2
	b.test_set_config(cfg)
	return b


func test_wall_slide_deflects_heading_away_from_player_dir() -> void:
	var b := _bomber_with_wall_config()
	var to_player := Vector2.RIGHT
	# First wall contact engages a deflected slide heading to one side.
	b._engage_wall_slide(0.01, to_player)
	assert_gt(abs(b._steer_heading.x - to_player.x), 0.01,
		"wall contact must deflect the charge heading off the straight line")
	assert_almost_eq(b._steer_heading.length(), 1.0, 0.001,
		"deflected slide heading must be a unit vector")


func test_wall_slide_flips_side_after_stuck_timeout() -> void:
	var b := _bomber_with_wall_config()
	var to_player := Vector2.RIGHT
	b._engage_wall_slide(0.01, to_player)
	var first_side := b._steer_heading
	var handedness := b._wall_handedness
	# Stay pinned just under the flip time — handedness must not change.
	b._engage_wall_slide(1.0, to_player)
	assert_eq(b._wall_handedness, handedness,
		"sub-threshold wall contact must not flip slide side")
	# Crossing the flip threshold flips to the other side.
	b._engage_wall_slide(0.3, to_player)
	assert_eq(b._wall_handedness, -handedness,
		"staying pinned past wall_stuck_flip_time must flip deflection side")
	assert_almost_eq(b._steer_heading.y, -first_side.y, 0.01,
		"flipped slide heading must mirror the lateral component")


func test_wall_slide_resets_when_path_clears() -> void:
	var b := _bomber_with_wall_config()
	var to_player := Vector2.RIGHT
	b._engage_wall_slide(0.01, to_player)
	assert_gt(b._steer_heading.length(), 0.0, "setup: slide is engaged")
	# No slide collisions on a clear path → _process_contacts resets steering.
	# (Without a preceding move_and_slide, get_slide_collision_count() is 0.)
	b._process_contacts(0.016, to_player)
	assert_almost_eq(b._steer_heading.length(), 0.0, 0.001,
		"clearing the wall must drop the slide and resume a straight charge")
	assert_almost_eq(b._wall_stuck_timer, 0.0, 0.001,
		"stuck timer must reset when the path clears")


func test_bomber_frozen_does_not_charge() -> void:
	# Rule 16 (story 7): a frozen bomber must not integrate a charge velocity
	# toward the player (no _physics_process body beyond the freeze guard).
	var b := _bomber_in_tree()
	b.global_position = Vector2.ZERO
	_fake_player(Vector2(300.0, 0.0))
	b.velocity = Vector2.ZERO

	PowerupDirector.test_set_time_msec(5000.0)
	b._physics_process(0.016)

	assert_almost_eq(b.velocity.x, 0.0, 0.001,
		"a frozen bomber must not charge the player")
