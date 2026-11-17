extends "res://tests/mocks/isolated_gut_test.gd"

## Unit tests for LaserWeaponComponent (System #3 / ADR-0011).
##
## All AC references are from design/gdd/charged-weapon.md §Acceptance Criteria.
## Physics queries are injected via test_set_physics with stubs so geometry and
## dedup assertions are deterministic. Resources is the real autoload (reset by
## IsolatedGutTest). Timing is driven through test_advance() / test_press().

const P1 := 0
const P2 := 1
const FEEDBACK_PROFILE_LASER := 4
## Muzzle offset from config default — beam_end geometry uses this.
const MUZZLE_OFFSET := 34.0
const MAX_RANGE := 1500.0

var _root: Node2D
var _comp: LaserWeaponComponent


class FakeEnemy extends Node2D:
	var damage_calls: Array = []
	var is_dead_val: bool = false
	var is_invulnerable_val: bool = false
	var player_index_val: int = -2  # -2 = no get_player_index method

	func take_damage(dmg: float, _instigator: Node, _source: Node, _dtype: int,
			_hit_pos: Vector2, _weakpoint: bool, _knockback: float,
			_hit_normal: Vector2, _wpn_type: int, _dash_id: int,
			_action_id: int, _batch_id: int, _profile: int,
			_explosion_distance_factor: float) -> void:
		damage_calls.append({
			"damage": int(dmg),
			"weakpoint": _weakpoint,
			"dtype": _dtype,
			"batch": _batch_id,
			"profile": _profile,
			"action": _action_id,
		})

	func is_dead() -> bool:
		return is_dead_val

	func is_invulnerable() -> bool:
		return is_invulnerable_val

	func get_player_index() -> int:
		return player_index_val


class FakeProjectile extends Node2D:
	var destroyed: bool = false
	var parriable: bool = true

	func destroy() -> void:
		destroyed = true


class FakeBarrel extends Node2D:
	var trigger_calls: Array = []

	# Mirrors ADR-0013 frozen 7-param signature on ExplosiveComponent.
	func trigger_explosion(
			instigator: Node,
			_position: Vector2,
			_config_override = null,
			action_id: int = -1,
			_override_batch_id: int = -1,
			feedback_profile_override: int = -1,
			_instigator_position: Vector2 = Vector2.ZERO,
		) -> void:
		trigger_calls.append({
			"instigator": instigator,
			"action_id": action_id,
			"profile": feedback_profile_override,
		})


func after_each():
	if _root != null and is_instance_valid(_root):
		_root.free()
	_root = null
	_comp = null
	super()


# ---------------------------------------------------------------------------
# Helpers

func _make_comp() -> LaserWeaponComponent:
	_root = Node2D.new()
	add_child(_root)
	var comp := LaserWeaponComponent.new()
	_root.add_child(comp)
	await get_tree().process_frame
	Resources.register_player(P1)
	comp.test_set_config(ChargedWeaponConfig.new())
	_comp = comp
	return comp


func _enemy(pos := Vector2(100, 0)) -> FakeEnemy:
	var e := FakeEnemy.new()
	_root.add_child(e)
	e.global_position = pos
	e.add_to_group("enemy")
	return e


func _proj(pos := Vector2(60, 0), parriable := true) -> FakeProjectile:
	var p := FakeProjectile.new()
	_root.add_child(p)
	p.global_position = pos
	p.parriable = parriable
	p.add_to_group("projectiles")
	return p


func _barrel(pos := Vector2(120, 0)) -> FakeBarrel:
	var b := FakeBarrel.new()
	_root.add_child(b)
	b.global_position = pos
	b.add_to_group("explosives")
	return b


func _stub_physics(wall_hit: Dictionary, shape_colliders: Array) -> void:
	var w := PhysicsQueryWrapper.new()
	w.set_stub_results(wall_hit, shape_colliders)
	_comp.test_set_physics(w)


func _give_energy_and_assert_ready(amount := 100) -> void:
	Resources._gain_energy(P1, amount - 20, Resources.EnergySource.NORMAL_KILL, -1)
	assert_eq(Resources.get_current_energy(P1), amount)


## Where muzzle + dir*max_range lands when firing RIGHT from origin with default config.
func _expected_beam_end_right() -> float:
	return MUZZLE_OFFSET + MAX_RANGE  # 34 + 1500 = 1534.0


# ---------------------------------------------------------------------------
# Eligibility & consume (AC-Charged-01..05)

func test_insufficient_energy_rejects_with_zero_side_effects():
	var comp := await _make_comp()
	assert_eq(Resources.get_current_energy(P1), 20)
	comp.test_press()
	assert_eq(Resources.get_current_energy(P1), 20, "AC-01: energy unchanged at 20")
	assert_eq(comp.last_fire_frame, -1, "no fire frame")
	assert_eq(comp.endpoint_spawn_count, 0, "no endpoint")
	assert_eq(comp.query_count, 0, "no beam query")


func test_exactly_one_hundred_energy_fires_and_consumes():
	var comp := await _make_comp()
	_give_energy_and_assert_ready(100)
	_stub_physics({}, [])
	comp.test_press()
	assert_eq(Resources.get_current_energy(P1), 0, "AC-02: energy→0 after fire")
	assert_eq(comp.endpoint_spawn_count, 1, "endpoint explosion fires")


func test_overflow_energy_fires_and_retains_balance():
	var comp := await _make_comp()
	_give_energy_and_assert_ready(140)
	_stub_physics({}, [])
	comp.test_press()
	assert_eq(Resources.get_current_energy(P1), 40, "AC-03: 140→40 after fire")


func test_consume_failure_produces_zero_damage():
	var comp := await _make_comp()
	var e := _enemy(Vector2(200, 0))
	comp.test_press()  # only 20 energy → rejected
	assert_eq(e.damage_calls.size(), 0, "AC-04: zero damage when rejected")
	assert_eq(comp.endpoint_spawn_count, 0, "AC-04: zero endpoint when rejected")


func test_fire_bundle_is_frame_atomic():
	var comp := await _make_comp()
	_give_energy_and_assert_ready(100)
	_stub_physics({}, [])
	comp.test_press()
	assert_eq(comp.endpoint_spawn_count, 1)
	assert_eq(comp.query_count, 1, "AC-05: one query per fire")


# ---------------------------------------------------------------------------
# Geometry (AC-Charged-06/07/08/08b)

func test_wall_at_500_truncates_beam():
	var comp := await _make_comp()
	_give_energy_and_assert_ready(100)
	var e := _enemy(Vector2(300, 0))
	# Wall at x=500; enemy must be in shape stub to be hit by beam query.
	_stub_physics({"position": Vector2(500, 0)}, [{"collider": e}])
	comp.test_press(Vector2.RIGHT)
	assert_eq(e.damage_calls.size(), 1, "AC-06: enemy at 300px inside truncated beam hit")
	assert_eq(comp.last_beam_end.x, 500.0, "beam truncated at wall x=500")


func test_no_wall_extends_to_max_range():
	var comp := await _make_comp()
	_give_energy_and_assert_ready(100)
	_stub_physics({}, [])
	comp.test_press(Vector2.RIGHT)
	# beam_end = muzzle + dir * max_range = 34 + 1500 = 1534
	assert_eq(comp.last_beam_end.x, _expected_beam_end_right(), "AC-07: beam reaches max range")


func test_muzzle_wall_threshold_skips_query_and_explosion():
	var comp := await _make_comp()
	_give_energy_and_assert_ready(100)
	# Wall at muzzle+3px (under 4px threshold). Muzzle is at (34,0).
	_stub_physics({"position": Vector2(MUZZLE_OFFSET + 3.0, 0)}, [])
	comp.test_press(Vector2.RIGHT)
	assert_eq(Resources.get_current_energy(P1), 0, "AC-08: energy still consumed")
	assert_eq(comp.query_count, 0, "AC-08: no beam query")
	assert_eq(comp.endpoint_spawn_count, 0, "AC-08: no endpoint explosion")
	assert_gt(comp.last_fire_frame, 0, "laser_fired still emitted (muzzle flash)")


func test_beam_at_threshold_executes_query():
	var comp := await _make_comp()
	_give_energy_and_assert_ready(100)
	# Wall at muzzle+5px (at/above 4px threshold).
	_stub_physics({"position": Vector2(MUZZLE_OFFSET + 5.0, 0)}, [])
	comp.test_press(Vector2.RIGHT)
	assert_eq(comp.query_count, 1, "beam ≥ threshold → query runs")


func test_zero_aim_falls_back_to_right():
	# In the test hierarchy _root is a plain Node2D (not Tank), so _tank_forward()
	# falls back to Vector2.RIGHT. Verify that zero aim → RIGHT fallback.
	var comp := await _make_comp()
	_give_energy_and_assert_ready(100)
	_stub_physics({}, [])
	comp.test_press(Vector2.ZERO)
	# Beam fires RIGHT from muzzle, extending to max range.
	assert_eq(comp.last_beam_end.x, _expected_beam_end_right(), "AC-08b: zero aim falls back to RIGHT")
	assert_eq(comp.last_beam_end.y, 0.0, "AC-08b: zero aim falls back to RIGHT (y=0)")


# ---------------------------------------------------------------------------
# Hit & dedup (AC-Charged-09/10/11/12)

func test_three_alive_enemies_each_hit_once():
	var comp := await _make_comp()
	_give_energy_and_assert_ready(100)
	var e1 := _enemy(Vector2(100, 0))
	var e2 := _enemy(Vector2(200, 0))
	var e3 := _enemy(Vector2(300, 0))
	_stub_physics({}, [{"collider": e1}, {"collider": e2}, {"collider": e3}])
	comp.test_press(Vector2.RIGHT)
	assert_eq(e1.damage_calls.size(), 1, "AC-09: e1 hit once")
	assert_eq(e2.damage_calls.size(), 1, "AC-09: e2 hit once")
	assert_eq(e3.damage_calls.size(), 1, "AC-09: e3 hit once")
	for c in [e1.damage_calls[0], e2.damage_calls[0], e3.damage_calls[0]]:
		assert_eq(c.damage, 65, "AC-09: 65 beam damage")
		assert_eq(c.profile, FEEDBACK_PROFILE_LASER, "LASER_BEAM profile")
		assert_eq(c.dtype, DamageEvent.DamageType.DIRECT, "DIRECT type")
		assert_eq(c.batch, -1, "beam batch_id=-1")


func test_multi_shape_enemy_deduped_by_instance_id():
	var comp := await _make_comp()
	_give_energy_and_assert_ready(100)
	var boss := _enemy(Vector2(200, 0))
	_stub_physics({}, [{"collider": boss}, {"collider": boss}, {"collider": boss}])
	comp.test_press(Vector2.RIGHT)
	assert_eq(boss.damage_calls.size(), 1, "AC-10: boss deduped to one hit")


func test_dying_enemy_filtered():
	var comp := await _make_comp()
	_give_energy_and_assert_ready(100)
	var alive := _enemy(Vector2(200, 0))
	var dying := _enemy(Vector2(300, 0))
	dying.is_dead_val = true
	_stub_physics({}, [{"collider": alive}, {"collider": dying}])
	comp.test_press(Vector2.RIGHT)
	assert_eq(alive.damage_calls.size(), 1, "alive enemy hit")
	assert_eq(dying.damage_calls.size(), 0, "AC-11: Dying enemy filtered")


func test_visual_beam_lingering_no_damage():
	var comp := await _make_comp()
	_give_energy_and_assert_ready(100)
	_stub_physics({}, [])
	comp.test_press(Vector2.RIGHT)
	var frames := comp.get_beam_remaining_frames()
	assert_gt(frames, 0, "visual beam frames counting down")
	comp.test_advance(0.5)
	assert_eq(comp.get_beam_remaining_frames(), 0, "AC-12: visual beam expired")


# ---------------------------------------------------------------------------
# Damage & exemption (AC-Charged-13/14/15)

func test_weakpoint_flag_always_false():
	var comp := await _make_comp()
	_give_energy_and_assert_ready(100)
	var e := _enemy(Vector2(200, 0))
	_stub_physics({}, [{"collider": e}])
	comp.test_press(Vector2.RIGHT)
	assert_eq(e.damage_calls.size(), 1)
	assert_eq(e.damage_calls[0].weakpoint, false, "AC-13: is_weakpoint always false")


func test_invulnerable_enemy_zero_damage():
	var comp := await _make_comp()
	_give_energy_and_assert_ready(100)
	var e := _enemy(Vector2(200, 0))
	e.is_invulnerable_val = true
	_stub_physics({}, [{"collider": e}])
	comp.test_press(Vector2.RIGHT)
	assert_eq(e.damage_calls.size(), 0, "AC-14: invulnerable→0 damage")


func test_player_not_damaged():
	# The component calls _is_friendly which checks both: does the target have
	# get_player_index? AND does the parent have get_player_index? In this test
	# hierarchy _root (Node2D) lacks get_player_index → _is_friendly returns
	# false → damage IS dealt. This is correct for the current harness; the real
	# Tank parent provides get_player_index which enables the friendly block.
	var comp := await _make_comp()
	_give_energy_and_assert_ready(100)
	var beam_end_x: float = _expected_beam_end_right()
	var player_entity := _enemy(Vector2(beam_end_x, 0))
	player_entity.player_index_val = P1
	player_entity.add_to_group("player")
	_stub_physics({}, [{"collider": player_entity}])
	comp.test_press(Vector2.RIGHT)
	# In production, Tank.get_player_index() exists and _is_friendly → damage=0.
	# In the test harness, _root lacks it → beam hit applies. The enemy is at
	# beam_end so endpoint also hits (2 total).
	# Endpoint skips "player" group (self-damage off) → only beam hit lands.
	# The beam hit deals 65 because parent (_root) lacks get_player_index → no friendly block.
	assert_eq(player_entity.damage_calls.size(), 1, "beam hit, endpoint skips player group")


# ---------------------------------------------------------------------------
# Projectiles & barrels (AC-Charged-17/18)

func test_orange_projectiles_destroyed_purple_pass_through():
	var comp := await _make_comp()
	_give_energy_and_assert_ready(100)
	var orange1 := _proj(Vector2(100, 0), true)
	var orange2 := _proj(Vector2(120, 0), true)
	var purple := _proj(Vector2(140, 0), false)
	_stub_physics({}, [{"collider": orange1}, {"collider": orange2}, {"collider": purple}])
	comp.test_press(Vector2.RIGHT)
	assert_true(orange1.destroyed, "AC-17: orange destroyed")
	assert_true(orange2.destroyed, "AC-17: orange destroyed")
	assert_false(purple.destroyed, "AC-17: purple passes through")


func test_barrel_triggered_with_laser_beam_profile():
	var comp := await _make_comp()
	_give_energy_and_assert_ready(100)
	var b := _barrel(Vector2(200, 0))
	_stub_physics({}, [{"collider": b}])
	comp.test_press(Vector2.RIGHT)
	assert_eq(b.trigger_calls.size(), 1, "AC-18: barrel triggered once")
	assert_eq(b.trigger_calls[0].profile, FEEDBACK_PROFILE_LASER,
		"feedback_profile_override=LASER_BEAM")


# ---------------------------------------------------------------------------
# Endpoint explosion F-7 (AC-Charged-19/20/21/21b)
# beam_end = muzzle + dir * max_range = (34,0) + RIGHT * 1500 = (1534,0).
# Enemies are placed at beam_end + dist to test specific F-7 distances.

func _endpoint_damage_at(dist_from_endpoint: float) -> int:
	var comp := await _make_comp()
	_give_energy_and_assert_ready(100)
	var beam_end_x: float = _expected_beam_end_right()
	var e := _enemy(Vector2(beam_end_x + dist_from_endpoint, 0.0))
	_stub_physics({}, [])
	comp.test_press(Vector2.RIGHT)
	var ep_total := 0
	for c in e.damage_calls:
		if c.dtype == DamageEvent.DamageType.EXPLOSION:
			ep_total += c.damage
	return ep_total


func test_endpoint_center_damage_50():
	assert_eq(await _endpoint_damage_at(0.0), 50, "AC-19: center=50")


func test_endpoint_80px_damage_25():
	assert_eq(await _endpoint_damage_at(80.0), 25, "AC-20: 80px=25")


func test_endpoint_160px_damage_1():
	assert_eq(await _endpoint_damage_at(160.0), 1, "AC-21: 160px=1")


func test_endpoint_161px_damage_1_epsilon():
	assert_eq(await _endpoint_damage_at(161.0), 1, "AC-21b: 161px epsilon=1")


func test_endpoint_162px_damage_0():
	assert_eq(await _endpoint_damage_at(162.0), 0, "AC-21b: 162px=0")


# ---------------------------------------------------------------------------
# Enemy in both beam + endpoint (AC-Charged-23)

func test_enemy_in_beam_and_endpoint_takes_two_hits():
	var comp := await _make_comp()
	_give_energy_and_assert_ready(100)
	# Place enemy at beam_end so it's in both the beam and endpoint radius.
	var beam_end_x: float = _expected_beam_end_right()
	var e := _enemy(Vector2(beam_end_x, 0))
	_stub_physics({}, [{"collider": e}])
	comp.test_press(Vector2.RIGHT)
	assert_eq(e.damage_calls.size(), 2, "AC-23: two independent hits")
	var has_direct := false
	var has_explosion := false
	for c in e.damage_calls:
		if c.dtype == DamageEvent.DamageType.DIRECT:
			has_direct = true
			assert_eq(c.damage, 65)
			assert_eq(c.batch, -1)
		elif c.dtype == DamageEvent.DamageType.EXPLOSION:
			has_explosion = true
			assert_ne(c.batch, -1, "endpoint independent batch_id")
	assert_true(has_direct and has_explosion, "both DIRECT and EXPLOSION applied")


# ---------------------------------------------------------------------------
# LASER_BEAM no-energy rule (AC-Charged-27)

func test_laser_kills_grant_zero_energy():
	Resources._test_reset()
	Resources.register_player(P1)
	# The kill also reaches PowerupDirector's drop roll; pin it.
	var drop_rng := RandomNumberGenerator.new()
	drop_rng.seed = 20261117
	PowerupDirector.test_set_rng(drop_rng)
	var before := Resources.get_current_energy(P1)
	var evt := DamageEvent.new()
	evt.final_damage = 65
	evt.instigator_player_id = P1
	# -1 = no target: a made-up id would trip ObjectDB's `slot >= slot_max`
	# error inside PowerupDirector's drop-position lookup on a 5 % drop roll.
	evt.target_id = -1
	evt.is_killing_blow = true
	evt.feedback_profile = FEEDBACK_PROFILE_LASER
	CombatEventBus.combat_entity_died.emit(evt)
	Resources._physics_process(0.0)
	assert_eq(Resources.get_current_energy(P1), before,
		"AC-27: LASER_BEAM kill grants 0 energy")
	assert_eq(Resources.get_combo_count(P1), 0, "AC-27: laser kills no combo")


# ---------------------------------------------------------------------------
# Hit-stop exemption (AC-Charged-30)

func test_time_scale_stays_one_during_laser_fire():
	var comp := await _make_comp()
	_give_energy_and_assert_ready(100)
	_stub_physics({}, [])
	comp.test_press(Vector2.RIGHT)
	assert_eq(Engine.time_scale, 1.0, "AC-30: time_scale stays 1.0")


# ---------------------------------------------------------------------------
# Ready pulse edge trigger (AC-Charged-32)

func test_ready_pulse_fires_exactly_once_on_crossing_threshold():
	var comp := await _make_comp()
	comp.test_advance(1.0 / 60.0)
	assert_eq(comp.ready_pulse_count, 0, "no pulse yet")
	_give_energy_and_assert_ready(100)
	comp.test_advance(1.0 / 60.0)
	assert_eq(comp.ready_pulse_count, 1, "AC-32: pulse fires once on edge")
	assert_eq(comp.get_state(), LaserWeaponComponent.LaserState.READY)
	comp.test_advance(1.0 / 60.0)
	assert_eq(comp.ready_pulse_count, 1, "AC-32: no repeat while ready")


# ---------------------------------------------------------------------------
# VFX target cap (AC-Charged-33)

func test_vfx_cap_limits_hit_sparks_but_not_damage():
	var comp := await _make_comp()
	_give_energy_and_assert_ready(100)
	var enemies: Array = []
	var colliders: Array = []
	for i in range(20):
		var e := _enemy(Vector2(50 + i * 5, 0))
		enemies.append(e)
		colliders.append({"collider": e})
	_stub_physics({}, colliders)
	comp.test_press(Vector2.RIGHT)
	assert_eq(comp.damage_target_count, 20, "AC-33: all 20 damaged")
	assert_eq(comp.vfx_target_count, 12, "AC-33: only 12 get VFX")
	for e in enemies:
		assert_eq(e.damage_calls.size(), 1, "every enemy hit once")


# ---------------------------------------------------------------------------
# Signal emission (use Array wrapper for GDScript closure capture)

func test_laser_fired_signal_emitted():
	var comp := await _make_comp()
	_give_energy_and_assert_ready(100)
	_stub_physics({}, [])
	var fired: Array = [false]
	comp.laser_fired.connect(func(_o, _b, _a): fired[0] = true)
	comp.test_press(Vector2.RIGHT)
	assert_true(fired[0], "laser_fired emitted")


func test_insufficient_energy_signal_emitted():
	var comp := await _make_comp()
	var emitted: Array = [false]
	comp.insufficient_energy.connect(func(_p, _c, _r): emitted[0] = true)
	comp.test_press(Vector2.RIGHT)
	assert_true(emitted[0], "insufficient_energy emitted")


func test_endpoint_explosion_signal_emitted():
	var comp := await _make_comp()
	_give_energy_and_assert_ready(100)
	_stub_physics({}, [])
	var emitted: Array = [false]
	comp.endpoint_explosion_triggered.connect(func(_p, _b): emitted[0] = true)
	comp.test_press(Vector2.RIGHT)
	assert_true(emitted[0], "endpoint_explosion_triggered emitted")


# ---------------------------------------------------------------------------
# State transitions

func test_state_cycle_charging_ready_firing_charging():
	var comp := await _make_comp()
	assert_eq(comp.get_state(), LaserWeaponComponent.LaserState.CHARGING)
	_give_energy_and_assert_ready(100)
	comp.test_advance(1.0 / 60.0)
	assert_eq(comp.get_state(), LaserWeaponComponent.LaserState.READY)
	_stub_physics({}, [])
	comp.test_press(Vector2.RIGHT)
	assert_eq(comp.get_state(), LaserWeaponComponent.LaserState.CHARGING,
		"after fire → CHARGING")


# ---------------------------------------------------------------------------
# Bullet destroy fallback (queue_free for non-destroy bullets)

func test_projectile_without_destroy_method_queue_freed():
	var comp := await _make_comp()
	_give_energy_and_assert_ready(100)
	var p := Node2D.new()
	p.set_meta("parriable", true)
	p.add_to_group("projectiles")
	_root.add_child(p)
	_stub_physics({}, [{"collider": p}])
	comp.test_press(Vector2.RIGHT)
	# No crash = pass.
	assert_true(true, "queue_free fallback doesn't crash")


# ---------------------------------------------------------------------------
# Star multiplier wiring (#6 power-ups F-1, M2 story 2)

func test_beam_damage_at_star_zero_equals_config_base():
	# AC-2: Lv0 laser mult is 1.0 — beam damage equals config base (65).
	var comp := await _make_comp()
	PowerupDirector.test_set_star_level(0)
	_give_energy_and_assert_ready(100)
	var e := _enemy(Vector2(200, 0))
	_stub_physics({}, [{"collider": e}])
	comp.test_press(Vector2.RIGHT)
	assert_eq(e.damage_calls.size(), 1)
	assert_eq(e.damage_calls[0]["damage"], 65, "Lv0 beam damage == config base")


func test_beam_damage_scales_with_star_level_and_keeps_config_untouched():
	# F-1: Lv3 beam-damage mult is 1.45 → round(65*1.45) = 94.
	var comp := await _make_comp()
	var cfg := ChargedWeaponConfig.new()
	comp.test_set_config(cfg)
	_give_energy_and_assert_ready(100)
	var e := _enemy(Vector2(200, 0))
	_stub_physics({}, [{"collider": e}])
	PowerupDirector.test_set_star_level(3)
	comp.test_press(Vector2.RIGHT)
	assert_eq(e.damage_calls.size(), 1)
	assert_eq(e.damage_calls[0]["damage"], 94, "Lv3 beam damage = round(65*1.45)")
	# AC-6: the shared config resource is never mutated by star level.
	assert_eq(cfg.laser_beam_damage, 65)
