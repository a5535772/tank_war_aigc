extends "res://tests/mocks/isolated_gut_test.gd"

## Unit tests for PowerupDirector skeleton (#6/#14 power-ups, M2 story 1).
##
## Pure logic, no scene/physics dependencies: star-level state machine (AC-1,
## AC-4), F-1 multiplier lookup with clamping (AC-3), weight-table rolling
## (AC-19), Bernoulli drop rolls (AC-17 logic half), and the delta-accumulator
## freeze clock driven through the deterministic time test seams (AC-13 clock
## half). The director is instantiated from script (not the autoload) with
## process_mode DISABLED so its _physics_process never ticks the clock — all
## time advances explicitly through test_advance_time().

const DirectorScript := preload("res://src/gameplay/powerups/powerup_director.gd")
const PickupConfigScript := preload("res://src/gameplay/powerups/pickup_config.gd")

var _d = null


func before_each() -> void:
	super()
	_d = DirectorScript.new()
	add_child(_d)
	# Manual clock control only — real physics frames must not advance time.
	_d.process_mode = Node.PROCESS_MODE_DISABLED
	watch_signals(_d)


func after_each() -> void:
	# Bench mode lives on the GameDirector autoload — never let it leak.
	GameDirector.test_set_bench(null)
	if is_instance_valid(_d):
		_d._test_reset()
		_d.free()
	super()


## RNG stub returning scripted [0,1) values in order for deterministic rolls.
## RefCounted (not RandomNumberGenerator) so no native-method override warnings;
## PowerupDirector duck-types on randf().
class _ScriptedRng extends RefCounted:
	var values: Array[float] = []

	func randf() -> float:
		return values.pop_front()


func _rng(values: Array) -> _ScriptedRng:
	var r := _ScriptedRng.new()
	r.values.assign(values)
	return r


# --- AC-1: star level state machine (Combat Loop v2, LOOP-01) ----------------

func test_apply_star_emits_pickup_signal_without_leveling() -> void:
	# Combat Loop v2: ⭐ fills the player's energy bar (Arena → CombatLoop);
	# the Director no longer touches the level.
	# Act
	_d.apply_pickup(PickupConfigScript.PickupKind.STAR, 0)
	# Assert
	assert_eq(_d.get_star_level(), 0, "STAR no longer auto-levels")
	assert_signal_emitted_with_parameters(_d, "star_pickup_collected", [0])
	assert_signal_not_emitted(_d, "star_level_changed")


func test_apply_star_at_max_level_still_emits_pickup_and_no_shield() -> void:
	# Edge case 1: LV3 ⭐ only refreshes the CombatLoop hold — the old
	# powerup_star_cap shield conversion is gone.
	# Arrange
	_d.test_set_star_level(3)
	# Act
	_d.apply_pickup(PickupConfigScript.PickupKind.STAR, 0)
	# Assert
	assert_eq(_d.get_star_level(), 3)
	assert_signal_emitted(_d, "star_pickup_collected")
	assert_signal_not_emitted(_d, "shield_granted")


func test_set_star_level_moves_level_and_emits_change() -> void:
	# Act
	_d.set_star_level(2)
	# Assert
	assert_eq(_d.get_star_level(), 2)
	assert_signal_emitted_with_parameters(_d, "star_level_changed", [2])


func test_set_star_level_clamps_and_skips_noop_emits() -> void:
	# Act: 9 clamps to max 3; re-setting 3 is a no-op.
	_d.set_star_level(9)
	assert_eq(_d.get_star_level(), 3)
	_d.set_star_level(3)
	# Assert
	assert_signal_emit_count(_d, "star_level_changed", 1,
		"no signal when the clamped level is unchanged")
	# reset_star_level() (death / level change) drops back to LV0.
	_d.reset_star_level()
	assert_eq(_d.get_star_level(), 0)


func test_apply_shield_requests_shield_window_with_shield_source() -> void:
	# Rule 14: SHIELD pickup → powerup_shield window of shield_duration_sec (6s).
	# Act
	_d.apply_pickup(PickupConfigScript.PickupKind.SHIELD)
	# Assert
	assert_signal_emitted_with_parameters(_d, "shield_granted",
		[&"powerup_shield", 6000.0])


func test_apply_airstrike_emits_airstrike_requested() -> void:
	# Rule 15: AIRSTRIKE pickup → the Arena (which owns the player node and the
	# scene tree) executes the strike; the Director only decides (ADR-0018).
	# Act
	_d.apply_pickup(PickupConfigScript.PickupKind.AIRSTRIKE)
	# Assert
	assert_signal_emitted(_d, "airstrike_requested")


func test_reset_all_emits_shields_cleared() -> void:
	# AC-5/edge 13: return-to-menu / campaign restart must also strip the
	# player's shield sources (Arena tears them down on the signal).
	# Act
	watch_signals(_d)
	_d.reset_all()
	# Assert
	assert_signal_emitted(_d, "shields_cleared")


# --- AC-3: multiplier lookup --------------------------------------------------

func test_get_star_multiplier_matches_f1_table_for_every_axis_and_level() -> void:
	# Arrange: (axis, F-1 Vector4 x=Lv0 … w=Lv3)
	var cases := [
		[PickupConfigScript.Axis.BULLET_DAMAGE, Vector4(1.00, 1.111111, 1.333333, 1.666667)],
		[PickupConfigScript.Axis.FIRE_COOLDOWN, Vector4(1.00, 0.90, 0.80, 0.70)],
		[PickupConfigScript.Axis.AMMO_REGEN_PER_SEC, Vector4(1.00, 1.00, 1.00, 1.00)],
		[PickupConfigScript.Axis.BULLET_SPEED, Vector4(1.00, 1.052632, 1.105263, 1.157895)],
		[PickupConfigScript.Axis.LASER_BEAM_DAMAGE, Vector4(1.00, 1.15, 1.30, 1.45)],
		[PickupConfigScript.Axis.ENERGY_GAIN, Vector4(1.00, 1.10, 1.20, 1.30)],
	]
	# Act / Assert
	for case in cases:
		for level in range(4):
			assert_almost_eq(
				_d.get_star_multiplier(case[0], level), case[1][level], 0.0001,
				"axis %d level %d" % [case[0], level])


func test_get_star_multiplier_level_zero_is_identity_on_every_axis() -> void:
	# AC-2 core half: Lv0 multipliers are all 1.0 (M1 zero-regression).
	for axis in range(6):
		assert_eq(_d.get_star_multiplier(axis, 0), 1.0, "axis %d" % axis)


func test_get_star_multiplier_clamps_out_of_range_levels() -> void:
	# Arrange / Act / Assert: level 4 clamps to Lv3, -1 clamps to Lv0.
	assert_almost_eq(
		_d.get_star_multiplier(PickupConfigScript.Axis.BULLET_DAMAGE, 4), 1.666667, 0.0001)
	assert_almost_eq(
		_d.get_star_multiplier(PickupConfigScript.Axis.BULLET_DAMAGE, -1), 1.00, 0.0001)


func test_get_star_multiplier_without_level_uses_current_star_level() -> void:
	# Arrange
	_d.test_set_star_level(2)
	# Act / Assert
	assert_almost_eq(
		_d.get_star_multiplier(PickupConfigScript.Axis.BULLET_DAMAGE), 1.333333, 0.0001)


# --- AC-4: death penalty (Combat Loop v2: LV0) --------------------------------

func test_player_death_resets_level_to_zero() -> void:
	# Arrange
	_d.test_set_star_level(3)
	# Act
	_d.notify_player_died()
	# Assert
	assert_eq(_d.get_star_level(), 0, "GDD §3.1: death is LV0, not a -1 level penalty")


func test_player_death_at_level_zero_stays_zero() -> void:
	# Arrange
	_d.test_set_star_level(0)
	# Act
	_d.notify_player_died()
	# Assert
	assert_eq(_d.get_star_level(), 0)


func test_two_death_events_same_life_only_penalize_once() -> void:
	# Arrange
	_d.test_set_star_level(3)
	# Act: two lethal damage sources resolve in the same frame (idempotent).
	_d.notify_player_died()
	_d.notify_player_died()
	# Assert
	assert_eq(_d.get_star_level(), 0, "same-life death events must be idempotent")
	# A manual/skill level gained after the latched event survives it …
	_d.set_star_level(2)
	_d.notify_player_died()
	assert_eq(_d.get_star_level(), 2, "the latch keeps later same-life events inert")
	# … and a respawn re-arms the penalty for the next life.
	_d.notify_player_respawned()
	_d.notify_player_died()
	assert_eq(_d.get_star_level(), 0)


# --- AC-19: weight-table boundaries ------------------------------------------

func test_pick_kind_lands_in_correct_weight_bucket() -> void:
	# Arrange: default weights STAR38 / SHIELD25 / AIR15 / FREEZE22, sum 100.
	# randf() values map to t = randf()*100; bucket boundaries per F-3.
	var cases := [
		[0.0, PickupConfigScript.PickupKind.STAR],
		[0.379, PickupConfigScript.PickupKind.STAR],
		[0.38, PickupConfigScript.PickupKind.SHIELD],
		[0.629, PickupConfigScript.PickupKind.SHIELD],
		[0.63, PickupConfigScript.PickupKind.AIRSTRIKE],
		[0.779, PickupConfigScript.PickupKind.AIRSTRIKE],
		[0.78, PickupConfigScript.PickupKind.FREEZE],
		[0.999, PickupConfigScript.PickupKind.FREEZE],
	]
	for case in cases:
		var d := DirectorScript.new()
		add_child(d)
		d.process_mode = Node.PROCESS_MODE_DISABLED
		d.test_set_rng(_rng([case[0]]))
		# Act
		var kind := d._pick_kind()
		# Assert
		assert_eq(kind, case[1], "randf()=%.3f should roll kind %d" % [case[0], case[1]])
		d.free()


# --- AC-17 (logic half): Bernoulli drop rolls --------------------------------

func test_should_drop_rolls_below_chance_drop() -> void:
	# Arrange
	_d.test_set_rng(_rng([0.05]))
	# Act / Assert: 0.05 < 0.10 barrel chance → drop.
	assert_true(_d._should_drop(0.10))


func test_should_drop_rolls_above_chance_no_drop() -> void:
	# Arrange
	_d.test_set_rng(_rng([0.15]))
	# Act / Assert: 0.15 >= 0.10 → no drop.
	assert_false(_d._should_drop(0.10))


func test_should_drop_chance_one_always_drops() -> void:
	# Wave-completion drops use chance 1.0; even randf()→0.999 must drop.
	# Arrange
	_d.test_set_rng(_rng([0.999]))
	# Act / Assert
	assert_true(_d._should_drop(1.0))


# --- Drop position resolution (regression) --------------------------------

## Regression: a killing blow whose target node is already freed used to call
## instance_from_id() on a dead id, printing `Condition "slot >= slot_max" is
## true` from the engine. GUT records that as an Unexpected Error, which made
## laser_weapon_component_test._test_laser_kills_grant_zero_energy fail
## intermittently depending on run order. A dead target must fall back to the
## zero sentinel without touching the id.
func test_death_position_with_freed_target_returns_zero_sentinel() -> void:
	# Arrange: the victim is gone before the death event is handled. It never
	# enters the tree, so it leaves no unfreed child behind.
	var corpse := Node2D.new()
	corpse.global_position = Vector2(700, 400)
	var dead_id: int = corpse.get_instance_id()
	corpse.free()
	_d.test_set_rng(_rng([0.0, 0.0]))
	var event := DamageEvent.new()
	event.is_killing_blow = true
	event.hit_position = Vector2.ZERO
	event.target_id = dead_id
	# Act
	_d._on_combat_entity_died(event)
	# Assert: one drop at the sentinel, and no engine error was raised.
	assert_signal_emit_count(_d, "pickup_spawn_requested", 1)
	var params: Array = get_signal_parameters(_d, "pickup_spawn_requested", 0)
	assert_eq(params[1], Vector2.ZERO, "freed target falls back to the zero sentinel")


func test_death_position_with_live_target_uses_node_position() -> void:
	# Arrange: hit_position not populated, victim still alive.
	var victim: Node2D = autofree(Node2D.new())
	victim.global_position = Vector2(120, -45)
	_d.test_set_rng(_rng([0.0, 0.0]))
	var event := DamageEvent.new()
	event.is_killing_blow = true
	event.hit_position = Vector2.ZERO
	event.target_id = victim.get_instance_id()
	# Act
	_d._on_combat_entity_died(event)
	# Assert
	assert_signal_emit_count(_d, "pickup_spawn_requested", 1)
	var params: Array = get_signal_parameters(_d, "pickup_spawn_requested", 0)
	assert_eq(params[1], Vector2(120, -45), "falls back to the dead node's transform")


func test_death_position_prefers_hit_position_over_node() -> void:
	# Arrange
	var victim: Node2D = autofree(Node2D.new())
	victim.global_position = Vector2(120, -45)
	_d.test_set_rng(_rng([0.0, 0.0]))
	var event := DamageEvent.new()
	event.is_killing_blow = true
	event.hit_position = Vector2(300, 200)
	event.target_id = victim.get_instance_id()
	# Act
	_d._on_combat_entity_died(event)
	# Assert
	var params: Array = get_signal_parameters(_d, "pickup_spawn_requested", 0)
	assert_eq(params[1], Vector2(300, 200), "hit position wins over the node transform")


# --- AC-13 (clock half): delta freeze clock via test seams --------------------

func test_freeze_pickup_starts_frozen_clock() -> void:
	# Act
	_d.apply_pickup(PickupConfigScript.PickupKind.FREEZE)
	# Assert
	assert_true(_d.is_world_frozen())
	assert_signal_emitted_with_parameters(_d, "freeze_started", [5000.0])


func test_freeze_clock_thaws_after_full_duration() -> void:
	# Arrange
	_d.apply_pickup(PickupConfigScript.PickupKind.FREEZE)
	# Act: 1ms short of the full 5000ms still frozen …
	_d.test_advance_time(4999.0)
	# Assert
	assert_true(_d.is_world_frozen())
	# … the final millisecond thaws it and emits freeze_ended exactly once.
	_d.test_advance_time(1.0)
	assert_false(_d.is_world_frozen())
	assert_signal_emitted(_d, "freeze_ended")


func test_freeze_repickup_resets_clock_to_full_duration() -> void:
	# Arrange
	_d.apply_pickup(PickupConfigScript.PickupKind.FREEZE)
	_d.test_advance_time(4000.0)  # 1000ms left
	# Act: pick up FREEZE again → reset to full 5000ms.
	_d.apply_pickup(PickupConfigScript.PickupKind.FREEZE)
	# Assert
	_d.test_advance_time(4999.0)
	assert_true(_d.is_world_frozen(), "repicked freeze should restore full duration")
	_d.test_advance_time(1.0)
	assert_false(_d.is_world_frozen())


func test_test_set_time_msec_directly_controls_freeze_clock() -> void:
	# Act / Assert
	_d.test_set_time_msec(2500.0)
	assert_true(_d.is_world_frozen())
	_d.test_set_time_msec(0.0)
	assert_false(_d.is_world_frozen())


# --- reset / config injection -------------------------------------------------

func test_reset_all_clears_star_level_and_freeze() -> void:
	# Arrange
	_d.test_set_star_level(2)
	_d.test_set_time_msec(3000.0)
	# Act
	_d.reset_all()
	# Assert
	assert_eq(_d.get_star_level(), 0)
	assert_false(_d.is_world_frozen())


func test_injected_config_drives_freeze_duration() -> void:
	# Arrange: AC-26 style — a different config must change behavior.
	var cfg := PickupConfigScript.new()
	cfg.freeze_duration_sec = 2.0
	_d.set_config(cfg)
	# Act
	_d.apply_pickup(PickupConfigScript.PickupKind.FREEZE)
	# Assert
	_d.test_advance_time(1999.0)
	assert_true(_d.is_world_frozen())
	_d.test_advance_time(1.0)
	assert_false(_d.is_world_frozen())


# --- BENCH-01: practice benches never roll drops ------------------------------

func _bench_killing_blow() -> DamageEvent:
	var event := DamageEvent.new()
	event.is_killing_blow = true
	event.hit_position = Vector2(40, 40)
	return event


func _bench() -> TestBenchDefinition:
	var bench := TestBenchDefinition.new()
	bench.bench_id = "unit_bench"
	bench.display_name = "Unit Bench"
	return bench


func test_bench_mode_suppresses_kill_drops() -> void:
	# Arrange: scripted rolls that would always drop outside bench mode.
	_d.test_set_rng(_rng([0.0, 0.0]))
	GameDirector.test_set_bench(_bench())
	# Act
	CombatEventBus.combat_entity_died.emit(_bench_killing_blow())
	# Assert
	assert_signal_emit_count(_d, "pickup_spawn_requested", 0,
		"a bench kill must never request a pickup")
	GameDirector.test_set_bench(null)


func test_leaving_bench_mode_restores_kill_drops() -> void:
	# Arrange
	_d.test_set_rng(_rng([0.0, 0.0]))
	GameDirector.test_set_bench(_bench())
	GameDirector.test_set_bench(null)
	# Act
	CombatEventBus.combat_entity_died.emit(_bench_killing_blow())
	# Assert
	assert_signal_emit_count(_d, "pickup_spawn_requested", 1,
		"campaign kills must drop again once bench mode is cleared")
	GameDirector.test_set_bench(null)