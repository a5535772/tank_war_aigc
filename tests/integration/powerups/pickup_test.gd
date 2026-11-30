extends "res://tests/mocks/isolated_gut_test.gd"

## Integration tests for the Pickup entity (#14 pickups, M2 story 3).
##
## Covers AC-21/22/23/24/25 plus AC-5's field-clear half: player-only body
## pickup, delta-accumulator lifetime with blink phase, MAX_PICKUPS_ALIVE
## active-list eviction (oldest first, evict only when PAST the cap),
## invulnerability to combat (no "damageable" group, player-only mask),
## survival of player death, and same-frame expiry-vs-pickup (pickup wins).
##
## Time is driven by calling _physics_process(seconds) directly — no wall
## clock. body_entered is simulated by invoking the handler with duck-typed
## fake bodies (GDD AC-21 explicitly permits this).

const PickupScene := preload("res://src/gameplay/powerups/pickup.tscn")
const PickupConfigScript := preload("res://src/gameplay/powerups/pickup_config.gd")

var _root: Node2D


func before_each() -> void:
	super()
	_root = Node2D.new()
	add_child(_root)
	PowerupDirector.test_set_star_level(0)
	PowerupDirector.test_set_config(PickupConfigScript.new())


func after_each() -> void:
	if is_instance_valid(_root):
		_root.free()
	await get_tree().process_frame
	PowerupDirector.test_set_star_level(0)
	super()


# --- Fakes -------------------------------------------------------------------

class _FakeBody extends Node2D:
	var _player_index: int = -2  # -2 = no get_player_index() method
	var in_player_group: bool = false

	func _enter_tree() -> void:
		if in_player_group:
			add_to_group("player")

	func get_player_index() -> int:
		return _player_index


func _player() -> _FakeBody:
	var b := _FakeBody.new()
	b.in_player_group = true
	b._player_index = 0
	_root.add_child(b)
	return b


func _enemy() -> _FakeBody:
	var b := _FakeBody.new()
	b.add_to_group("enemy")
	b._player_index = -1
	_root.add_child(b)
	return b


func _pickup(kind: int = PickupConfigScript.PickupKind.STAR) -> Node2D:
	var p := PickupScene.instantiate()
	_root.add_child(p)
	# Take manual control of the lifetime clock: real physics frames between
	# awaits must not age the pickup; tests tick _physics_process explicitly.
	p.process_mode = Node.PROCESS_MODE_DISABLED
	p.configure(kind)
	return p


# --- AC-21: pickup / expiry --------------------------------------------------

func test_player_body_entered_applies_effect_and_frees_node() -> void:
	# Arrange
	var p := _pickup()
	var player := _player()
	watch_signals(PowerupDirector)
	# Act
	p._on_body_entered(player)
	await get_tree().process_frame
	# Assert
	assert_signal_emitted_with_parameters(PowerupDirector, "star_pickup_collected", [0])
	assert_eq(PowerupDirector.get_star_level(), 0, "STAR no longer auto-levels")
	assert_false(is_instance_valid(p), "pickup node freed after pickup")


func test_enemy_body_entered_has_no_effect_and_node_stays() -> void:
	# Arrange
	var p := _pickup()
	var enemy := _enemy()
	# Act
	p._on_body_entered(enemy)
	await get_tree().process_frame
	# Assert
	assert_eq(PowerupDirector.get_star_level(), 0, "enemy never triggers pickup")
	assert_true(is_instance_valid(p), "pickup survives enemy contact")
	assert_true(p.is_in_group("pickups"))


func test_pickup_emits_picked_up_signal_with_kind_and_player() -> void:
	# Arrange
	var p := _pickup(PickupConfigScript.PickupKind.FREEZE)
	watch_signals(p)
	# Act
	p._on_body_entered(_player())
	# Assert
	assert_signal_emitted_with_parameters(p, "picked_up",
		[PickupConfigScript.PickupKind.FREEZE, 0])


func test_lifetime_expiry_frees_node_after_lifetime_seconds() -> void:
	# Arrange (default lifetime 10s)
	var p := _pickup()
	# Act / Assert
	p._physics_process(9.9)
	assert_true(is_instance_valid(p), "alive at 9.9s")
	p._physics_process(0.2)  # 10.1s total
	await get_tree().process_frame
	assert_false(is_instance_valid(p), "expired and freed after 10s")


func test_remaining_time_and_blink_phase_follow_delta_accumulator() -> void:
	# Arrange (default blink window: last 3 of 10s)
	var p := _pickup()
	# Act / Assert
	assert_almost_eq(p.get_remaining_time(), 10.0, 0.01)
	p._physics_process(6.0)
	assert_almost_eq(p.get_remaining_time(), 4.0, 0.01)
	assert_false(p.is_in_blink_phase(), "not blinking with 4s left")
	p._physics_process(1.5)  # 2.5s left
	assert_true(p.is_in_blink_phase(), "blinking inside last 3s")


# --- AC-22: alive cap --------------------------------------------------------

func test_pickups_at_cap_stay_past_cap_evicts_oldest() -> void:
	# Arrange: default max_pickups_alive = 8.
	var first := _pickup()
	var middle := []
	for i in 7:  # total 8 at the cap → none evicted yet
		middle.append(_pickup())
	# Act / Assert
	assert_eq(PowerupDirector.get_active_pickup_count(), 8, "at cap: no eviction")
	assert_true(is_instance_valid(first))
	var ninth := _pickup()
	assert_eq(PowerupDirector.get_active_pickup_count(), 8,
		"past cap: oldest dropped from the active list immediately")
	await get_tree().process_frame
	assert_false(is_instance_valid(first), "oldest pickup evicted past cap")
	assert_true(is_instance_valid(ninth), "newest pickup alive")
	for m in middle:
		assert_true(is_instance_valid(m), "middle pickups survive")


func test_freed_pickup_leaves_active_list() -> void:
	# Arrange
	var p := _pickup()
	assert_eq(PowerupDirector.get_active_pickup_count(), 1)
	# Act
	p._on_body_entered(_player())
	await get_tree().process_frame
	# Assert
	assert_eq(PowerupDirector.get_active_pickup_count(), 0)


# --- AC-23: invulnerable to combat -------------------------------------------

func test_pickup_is_not_damageable_and_only_detects_player_layer() -> void:
	# Arrange
	var p := _pickup()
	# Act / Assert
	assert_false(p.is_in_group("damageable"), "pickups never take combat damage")
	assert_eq(p.collision_layer, 0, "pickups occupy no collision layer")
	assert_eq(p.collision_mask, 1, "pickups only scan the PLAYER layer (1)")


# --- AC-24: survives player death --------------------------------------------

func test_pickups_keep_ticking_after_player_death() -> void:
	# Arrange
	var p := _pickup()
	# Act
	PowerupDirector.test_set_star_level(2)
	PowerupDirector.notify_player_died()
	await get_tree().process_frame
	# Assert
	assert_true(is_instance_valid(p), "star penalty does not clear field pickups")
	p._physics_process(0.5)
	assert_almost_eq(p.get_remaining_time(), 9.5, 0.01, "lifetime keeps counting down")


# --- AC-25: same-frame expiry vs pickup → pickup wins -------------------------

func test_pickup_wins_when_expiry_and_pickup_land_same_frame() -> void:
	# Arrange
	var p := _pickup()
	var player := _player()
	watch_signals(PowerupDirector)
	# Act: expiry tick lands, then body_entered in the same frame.
	p._physics_process(10.0)
	p._on_body_entered(player)
	await get_tree().process_frame
	# Assert
	assert_signal_emitted(PowerupDirector, "star_pickup_collected",
		"edge case 9: pickup path wins over same-frame expiry")


# --- AC-5: reset clears the field --------------------------------------------

func test_reset_all_frees_alive_pickups() -> void:
	# Arrange
	_pickup()
	_pickup()
	# Act
	PowerupDirector.reset_all()
	await get_tree().process_frame
	# Assert
	assert_eq(get_tree().get_nodes_in_group("pickups").size(), 0,
		"AC-5: Director frees field pickups on return-to-menu / restart")
	assert_eq(PowerupDirector.get_active_pickup_count(), 0)
