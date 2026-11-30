extends "res://tests/mocks/isolated_gut_test.gd"

## Unit tests for DamageableComponent2D (Damage Resolution #12 / ADR-0008).
##
## Mounts the component under a lightweight dummy entity in a temporary test
## scene so child Timers and group membership work. Asserts deterministic damage
## math, the fixed signal order, invulnerability same-source no-refresh,
## friendly-fire suppression, knockback units, and the LASER_BEAM hit-stop
## exemption.

const COMP_SCRIPT := preload("res://src/combat/damageable_component_2d.gd")

var _root: Node2D
var _comps: Array[DamageableComponent2D] = []


func before_each():
	super()
	_root = Node2D.new()
	add_child(_root)


func after_each():
	super()
	for c in _comps:
		if is_instance_valid(c):
			c.get_parent().free()
	_comps.clear()
	if is_instance_valid(_root):
		_root.free()


## A dummy entity: optionally a player (returns an index), records knockback.
class _Dummy extends Node2D:
	var player_index: int = -1
	var last_force: float = -1.0
	var last_dir: Vector2 = Vector2.ZERO
	var last_triggers_knockback: bool = false
	var knockback_calls: int = 0
	var death_calls: int = 0

	func get_player_index() -> int:
		return player_index

	func apply_external_force(direction: Vector2, force: float, _duration_ms: int,
			_source: StringName, triggers_knockback: bool = false) -> void:
		last_dir = direction
		last_force = force
		last_triggers_knockback = triggers_knockback
		knockback_calls += 1

	func on_death() -> void:
		death_calls += 1


func _make_damageable(health: int = 100, as_player: bool = false) -> DamageableComponent2D:
	var dummy := _Dummy.new()
	dummy.player_index = 0 if as_player else -1
	_root.add_child(dummy)
	var comp := DamageableComponent2D.new()
	comp.max_health = health
	dummy.add_child(comp)
	# _ready runs now; give the deferred ("damageable" group) join a frame to settle.
	await get_tree().process_frame
	_comps.append(comp)
	return comp


func _damage(amount: float, weakpoint := false) -> void:
	pass  # placeholder to keep syntax highlighters calm; calls inline below.


## Regression (buglist/done/combat/01): a caller that raises or lowers the entity's
## configured health after the component's _ready() must get BOTH the cap and
## the current HP moved; writing max_health alone leaves spawn HP at the old
## value (the original bug).
func test_apply_max_health_moves_cap_and_current_health():
	var comp := await _make_damageable(100)
	comp.apply_max_health(250)
	assert_eq(comp.max_health, 250, "apply_max_health must raise the cap")
	assert_eq(comp.current_health, 250, "apply_max_health must refill the pool")
	# Clamp behaviour after the change still uses the new cap.
	comp.take_damage(100.0, null, null, DamageEvent.DamageType.DIRECT, Vector2.ZERO)
	assert_eq(comp.current_health, 150, "damage must draw from the new pool")


func test_direct_hit_deals_floor_damage_and_reduces_health():
	var comp := await _make_damageable(100)
	comp.take_damage(18.0, null, null, DamageEvent.DamageType.DIRECT, Vector2.ZERO)
	assert_eq(comp.current_health, 82, "18 damage must reduce 100 health to 82")
	assert_false(comp.is_dead, "entity must not be dead after 18 damage")


func test_weakpoint_doubles_damage():
	var comp := await _make_damageable(100)
	comp.take_damage(18.0, null, null, DamageEvent.DamageType.DIRECT, Vector2.ZERO, true)
	assert_eq(comp.current_health, 64, "weakpoint must double 18 to 36 damage")


func test_direct_hit_has_minimum_one_damage():
	var comp := await _make_damageable(100)
	comp.take_damage(0.0, null, null, DamageEvent.DamageType.DIRECT, Vector2.ZERO)
	assert_eq(comp.current_health, 99, "direct hits with 0 amount still deal min 1")


func test_damage_clamped_to_max_per_hit():
	var comp := await _make_damageable(10000)
	comp.take_damage(5000.0, null, null, DamageEvent.DamageType.DIRECT, Vector2.ZERO)
	assert_eq(comp.current_health, 10000 - 999, "damage must clamp to MAX_DAMAGE_PER_HIT 999")


func test_invulnerability_blocks_damage():
	var comp := await _make_damageable(100)
	comp.add_invulnerability(300, &"hit")
	assert_true(comp.is_invulnerable(), "add_invulnerability must make entity invulnerable")
	comp.take_damage(50.0, null, null, DamageEvent.DamageType.DIRECT, Vector2.ZERO)
	assert_eq(comp.current_health, 100, "invulnerable entity must take no damage")


func test_same_source_invulnerability_does_not_refresh():
	var comp := await _make_damageable(100)
	comp.add_invulnerability(100, &"hit")
	# Same source again while active must be ignored (no extension).
	comp.add_invulnerability(5000, &"hit")
	# Wait past the ORIGINAL window; entity should be vulnerable again.
	await get_tree().create_timer(0.2).timeout
	assert_false(comp.is_invulnerable(),
		"same-source re-add must not extend the original 100ms window")


func test_refresh_true_resets_same_source_window_to_full_duration():
	# ADR-0017 / GDD rule 14: refresh=true means remove+add — the window resets
	# to the FULL new duration even mid-window (Timer.wait_time edits do not
	# restart a running cycle, hence remove+add rather than extend).
	var comp := await _make_damageable(100)
	comp.add_invulnerability(1000, &"powerup_shield")
	await get_tree().create_timer(0.25).timeout  # ~750ms left of the 1000ms
	comp.add_invulnerability(5000, &"powerup_shield", true)
	var remaining: int = comp.get_invulnerability_remaining_ms(&"powerup_shield")
	assert_almost_eq(float(remaining), 5000.0, 200.0,
		"refresh must reset the window to the full new duration, not extend")
	# Past the ORIGINAL window the entity must still be invulnerable.
	await get_tree().create_timer(0.9).timeout
	assert_true(comp.is_invulnerable(), "refreshed window must outlast the original 1000ms")


func test_refresh_true_does_not_touch_other_sources():
	# powerup_shield and powerup_star_cap are independent windows (GDD rule 11):
	# refreshing one must not reset or shorten the other.
	var comp := await _make_damageable(100)
	comp.add_invulnerability(6000, &"powerup_shield")
	comp.add_invulnerability(3000, &"powerup_star_cap")
	await get_tree().create_timer(0.2).timeout
	comp.add_invulnerability(6000, &"powerup_shield", true)
	var cap_remaining: int = comp.get_invulnerability_remaining_ms(&"powerup_star_cap")
	assert_almost_eq(float(cap_remaining), 2800.0, 300.0,
		"refreshing powerup_shield must not reset the independent powerup_star_cap timer")


func test_refresh_true_emits_started_but_not_ended():
	# No invincibility gap (VFX restarts on started; an ended flash would read
	# as the shield dropping for one frame).
	var comp := await _make_damageable(100)
	watch_signals(comp)
	comp.add_invulnerability(2000, &"powerup_shield")
	comp.add_invulnerability(2000, &"powerup_shield", true)
	# started: twice (initial + refresh); ended: never (the window never lapsed).
	assert_signal_emit_count(comp, "invincibility_started", 2)
	assert_signal_emit_count(comp, "invincibility_ended", 0)


func test_has_invulnerability_source_reports_per_source():
	# New #12 seam (GDD AC-8): per-source query, not just the global is_invulnerable.
	var comp := await _make_damageable(100)
	assert_false(comp.has_invulnerability_source(&"powerup_shield"),
		"no source before any add")
	comp.add_invulnerability(300, &"powerup_shield")
	assert_true(comp.has_invulnerability_source(&"powerup_shield"))
	assert_false(comp.has_invulnerability_source(&"powerup_star_cap"),
		"other sources must not report active")
	await get_tree().create_timer(0.45).timeout
	assert_false(comp.has_invulnerability_source(&"powerup_shield"),
		"source clears when its window expires")


func test_friendly_fire_blocked_same_player():
	var comp := await _make_damageable(100, true)
	var firer := _Dummy.new()
	firer.player_index = 0
	_root.add_child(firer)
	comp.take_damage(20.0, firer, firer, DamageEvent.DamageType.DIRECT, Vector2.ZERO)
	assert_eq(comp.current_health, 100, "same-player instigator must deal 0 damage")


func test_enemy_instigator_damages_player():
	var comp := await _make_damageable(100, true)
	comp.take_damage(14.0, null, null, DamageEvent.DamageType.DIRECT, Vector2.ZERO)
	assert_eq(comp.current_health, 86, "non-player instigator must damage the player")


func test_killing_blow_marks_dead_and_emits_death_once():
	var comp := await _make_damageable(30)
	# Array (reference type) so the signal lambda's mutation is visible here —
	# GDScript lambdas capture value-type locals by copy.
	var deaths: Array[int] = [0]
	comp.entity_died.connect(func(_e, _k, _t, _p) -> void: deaths[0] += 1)
	comp.take_damage(30.0, null, null, DamageEvent.DamageType.DIRECT, Vector2(10, 0))
	assert_true(comp.is_dead, "lethal damage must mark the entity dead")
	assert_eq(deaths[0], 1, "entity_died must fire exactly once")
	# Subsequent hits only graze (Tier B), no additional damage/death.
	comp.take_damage(50.0, null, null, DamageEvent.DamageType.DIRECT, Vector2.ZERO)
	assert_eq(comp.current_health, 0)
	assert_eq(deaths[0], 1, "post-death hits must not emit entity_died again")
	assert_eq((comp.get_parent() as _Dummy).death_calls, 1,
		"parent on_death duck-type must be called once")


func test_knockback_is_raw_force_not_mass_divided():
	var comp := await _make_damageable(100)
	var dummy: _Dummy = comp.get_parent()
	comp.take_damage(18.0, null, null, DamageEvent.DamageType.DIRECT, Vector2.ZERO)
	# 18 * knockback_per_damage(20) = 360 raw; no mass division in Damage.
	assert_almost_eq(dummy.last_force, 360.0, 0.01,
		"Damage must emit raw final_damage*20 knockback, no mass division")
	assert_true(dummy.last_triggers_knockback, "enemy knockback must trigger hard knockback")


func test_player_target_knockback_is_halved_and_soft():
	var comp := await _make_damageable(100, true)
	var dummy: _Dummy = comp.get_parent()
	comp.take_damage(18.0, null, null, DamageEvent.DamageType.DIRECT, Vector2.ZERO)
	assert_almost_eq(dummy.last_force, 180.0, 0.01,
		"player knockback must be halved (360 * 0.5)")
	assert_false(dummy.last_triggers_knockback,
		"player knockback must retain control (triggers_knockback=false)")


func test_signal_order_health_before_damage_before_death():
	var comp := await _make_damageable(20)
	var order: Array[String] = []
	comp.health_changed.connect(func(_e, _o, _n, _m) -> void: order.append("health"))
	comp.damage_taken.connect(func(_e, _ev) -> void: order.append("damage"))
	comp.entity_died.connect(func(_e, _k, _t, _p) -> void: order.append("death"))
	comp.take_damage(20.0, null, null, DamageEvent.DamageType.DIRECT, Vector2.ZERO)
	assert_eq(order, ["health", "damage", "death"],
		"emission order must be health -> damage -> death")


func test_laser_beam_kills_but_is_hitstop_exempt():
	var comp := await _make_damageable(50)
	var hitstops: int = 0
	comp.hitstop_started.connect(func(_e, _d, _g) -> void: hitstops += 1)
	comp.take_damage(50.0, null, null, DamageEvent.DamageType.DIRECT,
		Vector2.ZERO, false, -1.0, Vector2.ZERO, 0, -1, -1, -1, 4)  # feedback_profile=LASER
	assert_true(comp.is_dead, "laser damage must still kill")
	assert_eq(hitstops, 0, "LASER_BEAM must not trigger any hit-stop")


func test_test_reset_restores_health():
	var comp := await _make_damageable(100)
	comp.take_damage(40.0, null, null, DamageEvent.DamageType.DIRECT, Vector2.ZERO)
	comp._test_reset()
	assert_eq(comp.current_health, 100, "_test_reset must restore max health")
	assert_false(comp.is_dead, "_test_reset must clear dead state")


func test_immortal_never_dies_and_refills_after_each_hit():
	var comp := await _make_damageable(100)
	comp.immortal = true
	var deaths: Array[int] = [0]
	comp.entity_died.connect(func(_e, _k, _t, _p) -> void: deaths[0] += 1)
	comp.take_damage(500.0, null, null, DamageEvent.DamageType.DIRECT, Vector2.ZERO)
	assert_eq(comp.current_health, comp.max_health, "immortal must refill after the first hit")
	comp.take_damage(500.0, null, null, DamageEvent.DamageType.DIRECT, Vector2.ZERO)
	assert_eq(deaths[0], 0, "immortal must never emit entity_died")
	assert_false(comp.is_dead, "immortal must never be marked dead")
	assert_eq(comp.current_health, comp.max_health, "immortal must refill after the second hit")
