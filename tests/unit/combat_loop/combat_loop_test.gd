extends "res://tests/mocks/isolated_gut_test.gd"

## Unit tests for the CombatLoop node (#28 / LOOP-01 charge → level-up cycle).
##
## The node is instantiated from script with process_mode DISABLED and driven
## through update(delta, charge_held, move_input, speed) — the same path
## _physics_process uses — so no real frames, input devices, or scene geometry
## are needed. PowerupDirector (autoload) is the level authority; the isolated
## harness resets it before each test. Every number under test comes from
## CombatLoopConfig, never from hardcoded defaults (GDD §7).

const CombatLoopScript := preload("res://src/gameplay/combat_loop/combat_loop.gd")
const CombatLoopConfigScript := preload("res://src/gameplay/combat_loop/combat_loop_config.gd")

const NO_MOVE := Vector2.ZERO
const UP := Vector2(0.0, -1.0)
const DOWN := Vector2(0.0, 1.0)
const LEFT := Vector2(-1.0, 0.0)
const RIGHT := Vector2(1.0, 0.0)

## Records skill projectiles without touching the scene tree.
class FakeWeapon:
	extends Node
	var shots: Array = []
	var speed: float = 1000.0
	var damage: float = 20.0
	var lifetime: float = 1.6

	func fire_skill_shot(direction: Vector2, spd: float, life: float,
			dmg: float) -> Bullet:
		shots.append({"dir": direction, "speed": spd, "life": life, "dmg": dmg})
		return null

	func get_effective_bullet_speed() -> float:
		return speed

	func get_effective_bullet_damage() -> float:
		return damage

	func get_bullet_lifetime() -> float:
		return lifetime


## Minimal enemy stand-in: lives in the "enemy" group, no damageable child.
## 疾影 only needs a position; damage goes to the injected sink in tests.
class FakeEnemy:
	extends Node2D

var _loop: CombatLoop
var _fake: FakeWeapon = null


func before_each() -> void:
	super()
	_loop = CombatLoopScript.new()
	add_child(_loop)
	# Manual clock only: -100-priority input reads and physics ticks must not
	# advance the bar behind the tests' backs.
	_loop.process_mode = Node.PROCESS_MODE_DISABLED
	watch_signals(_loop)


func after_each() -> void:
	if is_instance_valid(_loop):
		_loop._test_reset()
		_loop.free()
	if _fake != null and is_instance_valid(_fake):
		_fake.free()
	_fake = null
	super()


# --- Helpers -----------------------------------------------------------------

func _fill_bar() -> void:
	for i in 5:
		_loop.update(1.0, true, NO_MOVE, 0.0)


func _step(seconds: float, charge_held: bool = false, move: Vector2 = NO_MOVE,
		speed: float = 0.0, duang: bool = false, aim: Vector2 = Vector2.RIGHT,
		fire_pressed: bool = false, fire_held: bool = false) -> void:
	_loop.update(seconds, charge_held, move, speed, duang, aim,
		fire_pressed, fire_held)


func _config() -> CombatLoopConfig:
	return _loop.get_config()


# --- AC-1: stationary charge -------------------------------------------------

func test_stationary_charge_adds_rate_per_second() -> void:
	# Act
	_step(1.0, true)
	# Assert
	assert_almost_eq(_loop.get_energy_percent(), 20.0, 0.001)
	assert_eq(_loop.get_level(), 0, "charging never levels by itself")
	assert_eq(_loop.get_phase(), EnergyModel.Phase.FILLING)


func test_charge_requires_no_move_input_and_low_speed() -> void:
	# Act: key held but moving in input …
	_step(1.0, true, Vector2.RIGHT)
	# … and key held while moving fast (knockback / external shove).
	_step(1.0, true, NO_MOVE, 50.0)
	# Assert
	assert_almost_eq(_loop.get_energy_percent(), 0.0, 0.001,
		"GDD §3.1: charging needs stillness in both input and velocity")


func test_combat_loop_runs_before_the_parry_in_physics() -> void:
	# Regression (buglist/combat-loop/01): _physics_process order is governed by
	# process_physics_priority, not process_priority. Without this the parry
	# consumed the skill's finishing Duang first and played a failed parry.
	assert_eq(_loop.process_physics_priority, -50)
	assert_eq(_loop.process_priority, -50)


func test_charging_is_cancelled_by_movement_not_by_input_lock() -> void:
	# Charging is a hold-still state, not an input lock (2026-12-01): moving
	# cancels it but the tank is never suppressed, and gained energy is kept.
	_step(1.0, true, NO_MOVE)
	assert_true(_loop.is_charging())
	assert_false(_loop.is_input_suppressed(), "charging must not freeze input")
	_step(1.0, true, RIGHT)
	assert_false(_loop.is_charging(), "movement cancels the charge")
	assert_almost_eq(_loop.get_energy_percent(), 20.0, 0.001,
		"energy gained before the cancel is kept")


func test_charging_is_cancelled_by_held_fire() -> void:
	_step(1.0, true, NO_MOVE)
	assert_true(_loop.is_charging())
	_step(1.0, true, NO_MOVE, 0.0, false, RIGHT, false, true)
	assert_false(_loop.is_charging(), "holding fire cancels/prevents charging")
	assert_almost_eq(_loop.get_energy_percent(), 20.0, 0.001)


func test_charging_is_cancelled_by_duang() -> void:
	_step(1.0, true, NO_MOVE)
	assert_true(_loop.is_charging())
	_step(1.0, true, NO_MOVE, 0.0, true, RIGHT)
	assert_false(_loop.is_charging(), "Duang cancels the charge")


func test_external_displacement_breaks_the_charge() -> void:
	_step(1.0, true, NO_MOVE)
	assert_true(_loop.is_charging())
	_step(0.1, true, NO_MOVE, 500.0)
	assert_false(_loop.is_charging(), "knockback speed breaks the stationary charge")


func test_action_lock_suppresses_input() -> void:
	_fill_bar()
	_step(1.0 / 60.0, true, UP)
	assert_true(_loop.is_action_locked())
	assert_true(_loop.is_input_suppressed(), "level-up lock blocks move/fire/Duang")


func test_charge_rate_and_stationary_threshold_come_from_config() -> void:
	# Arrange: a non-default config must change both numbers (AC-26 style).
	var cfg := CombatLoopConfigScript.new()
	cfg.charge_rate_per_sec = 40.0
	cfg.charge_stationary_speed_px = 100.0
	_loop.test_set_config(cfg)
	# Act: 50 px/s would block the default 10 px/s threshold.
	_step(1.0, true, NO_MOVE, 50.0)
	# Assert
	assert_almost_eq(_loop.get_energy_percent(), 40.0, 0.001)


func test_move_deadzone_knob_controls_charge_gating() -> void:
	# Arrange: a gentle stick nudge (0.1) is normally "no movement input".
	var nudge := Vector2(0.1, 0.0)
	var cfg := CombatLoopConfigScript.new()
	cfg.charge_move_deadzone = 0.05
	_loop.test_set_config(cfg)
	# Act / Assert: above the tight deadzone → counts as moving → no charge.
	_step(1.0, true, nudge)
	assert_almost_eq(_loop.get_energy_percent(), 0.0, 0.001)
	# Widening the deadzone flips the SAME input to stationary.
	cfg.charge_move_deadzone = 0.3
	_step(1.0, true, nudge)
	assert_almost_eq(_loop.get_energy_percent(), 20.0, 0.001)


func test_up_threshold_knob_controls_level_up_combo() -> void:
	# Arrange: a shallow diagonal (y = -0.31) misses the default 0.5 threshold.
	var shallow := Vector2(0.95, -0.31)
	_loop.notify_star_pickup()
	_step(1.0 / 60.0, true, shallow)
	assert_eq(_loop.get_level(), 0, "default threshold ignores the shallow push")
	# Act: lowering the knob makes the same push count as "up".
	var cfg := CombatLoopConfigScript.new()
	cfg.level_up_up_threshold = 0.3
	_loop.test_set_config(cfg)
	_step(1.0 / 60.0, true, shallow)
	# Assert
	assert_eq(_loop.get_level(), 1, "lowered up threshold accepts the shallow push")


func test_five_seconds_of_charge_fills_and_enters_holding() -> void:
	# Act
	_fill_bar()
	# Assert
	assert_true(_loop.is_full())
	assert_almost_eq(_loop.get_energy_percent(), 100.0, 0.001)
	assert_almost_eq(_loop.get_energy_model().get_hold_remaining(),
		_config().full_hold_sec, 0.001)
	assert_eq(_loop.get_level(), 0)


# --- AC-4 / AC-6: hold window and decay --------------------------------------

func test_charging_while_full_does_not_extend_the_hold() -> void:
	# Arrange
	_fill_bar()
	# Act: keep charging 2s.
	_step(2.0, true)
	# Assert
	assert_true(_loop.is_full())
	assert_almost_eq(_loop.get_energy_model().get_hold_remaining(), 3.0, 0.001,
		"AC-6: full-bar charging never extends the hold window")


func test_hold_expiry_drops_to_half_then_decays_without_level_loss() -> void:
	# Arrange
	_fill_bar()
	# Act: hold expires (5s), then decay to zero (50% / 15% per s ≈ 3.34s).
	_step(5.0)
	assert_almost_eq(_loop.get_energy_percent(), 50.0, 0.001, "AC-4 first drop = 50%")
	assert_eq(_loop.get_phase(), EnergyModel.Phase.DECAYING)
	_step(3.34)
	# Assert
	assert_almost_eq(_loop.get_energy_percent(), 0.0, 0.001)
	assert_eq(_loop.get_phase(), EnergyModel.Phase.FILLING)
	assert_eq(_loop.get_level(), 0, "decay never costs a level")


func test_refilling_during_decay_restarts_the_hold() -> void:
	# Arrange: decayed to 50%.
	_fill_bar()
	_step(5.0)
	assert_true(_loop.get_energy_model().is_decaying())
	# Act: net +5%/s (20 charge - 15 decay) for 10s → back to full.
	_step(10.0, true)
	# Assert
	assert_true(_loop.is_full(), "AC-5: refill restarts the hold")
	assert_almost_eq(_loop.get_energy_model().get_hold_remaining(),
		_config().full_hold_sec, 0.001)


# --- AC-7 / AC-8: manual level-up --------------------------------------------

func test_charge_plus_up_press_levels_up_and_consumes_the_bar() -> void:
	# Arrange
	_fill_bar()
	# Act: one tick of W while Q is held.
	_step(1.0 / 60.0, true, UP)
	# Assert
	assert_eq(_loop.get_level(), 1, "AC-7: LV+1")
	assert_eq(PowerupDirector.get_star_level(), 1, "star_level follows the level")
	assert_almost_eq(_loop.get_energy_percent(), 0.0, 0.001, "AC-7: bar consumed")
	assert_true(_loop.is_action_locked())
	assert_signal_emitted_with_parameters(_loop, "level_up_started",
		[_config().level_up_action_sec])


func test_level_up_needs_the_charge_key() -> void:
	# Arrange
	_fill_bar()
	# Act: W alone, no Q.
	_step(1.0 / 60.0, false, UP)
	# Assert
	assert_eq(_loop.get_level(), 0, "AC-8: only the W+Q combo levels up")
	assert_true(_loop.is_full())


func test_level_up_needs_a_full_bar() -> void:
	# Arrange: only 40%.
	_step(2.0, true)
	# Act
	_step(1.0 / 60.0, true, UP)
	# Assert: pressing UP is movement, so it cancels the charge and the bar
	# stays at 40 % (it cannot level up below 100 %).
	assert_eq(_loop.get_level(), 0)
	assert_almost_eq(_loop.get_energy_percent(), 40.0, 0.01)


func test_level_up_at_max_level_is_inert_and_keeps_the_bar() -> void:
	# Arrange: LV3 + full bar (⭐ at cap, edge case 1).
	PowerupDirector.test_set_star_level(3)
	_loop.notify_star_pickup()
	# Act
	_step(1.0 / 60.0, true, UP)
	# Assert
	assert_eq(_loop.get_level(), 3)
	assert_true(_loop.is_full(), "AC-7: max-level input is ignored, bar preserved")
	assert_false(_loop.is_action_locked())


# --- Level-up action lock -----------------------------------------------------

func test_action_lock_blocks_charging_and_a_second_level_up() -> void:
	# Arrange: level up once (lock = 0.6s by default).
	_fill_bar()
	_step(1.0 / 60.0, true, UP)
	assert_true(_loop.is_action_locked())
	# Act: refill via ⭐ mid-lock, try to level again, then let the lock expire.
	_loop.notify_star_pickup()
	_step(0.3, true)
	assert_almost_eq(_loop.get_energy_percent(), 100.0, 0.001,
		"charging is inert during the action lock")
	assert_false(_loop.try_level_up(), "second level-up is blocked by the lock")
	# Release W, then tick past the remaining lock.
	_step(0.3, false)
	_step(0.01, false)
	# Assert
	assert_false(_loop.is_action_locked())
	assert_signal_emitted_with_parameters(_loop, "level_up_finished", [1])
	# The bar is still full, so the combo works again.
	_step(1.0 / 60.0, true, UP)
	assert_eq(_loop.get_level(), 2)


# --- AC-3 / AC-22: ⭐ pickup --------------------------------------------------

func test_star_pickup_fills_the_bar_and_refreshes_the_hold() -> void:
	# Arrange: partial bar.
	_step(3.0, true)
	assert_almost_eq(_loop.get_energy_percent(), 60.0, 0.001)
	# Act
	_loop.notify_star_pickup()
	# Assert
	assert_almost_eq(_loop.get_energy_percent(), 100.0, 0.001)
	assert_true(_loop.is_full())
	# Arrange: most of the hold has burned down …
	_step(3.0)
	assert_almost_eq(_loop.get_energy_model().get_hold_remaining(), 2.0, 0.001)
	# Act: a second ⭐ at full …
	_loop.notify_star_pickup()
	# Assert: … only refreshes the hold (AC-22 / edge case 18).
	assert_almost_eq(_loop.get_energy_model().get_hold_remaining(),
		_config().full_hold_sec, 0.001)
	assert_almost_eq(_loop.get_energy_percent(), 100.0, 0.001)


func test_duang_success_adds_the_configured_bonus() -> void:
	# Arrange
	_step(1.0, true)  # 20%
	# Act
	_loop.notify_duang_success()
	# Assert
	assert_almost_eq(_loop.get_energy_percent(), 45.0, 0.001, "20% + 25%")


# --- AC-9: death / level change ----------------------------------------------

func test_death_resets_level_and_energy() -> void:
	# Arrange
	PowerupDirector.test_set_star_level(2)
	_step(3.0, true)
	# Act
	_loop.on_death()
	# Assert
	assert_eq(_loop.get_level(), 0, "AC-9 / edge case 2: death → LV0")
	assert_almost_eq(_loop.get_energy_percent(), 0.0, 0.001)
	assert_false(_loop.is_action_locked())


func test_level_change_resets_level_and_energy() -> void:
	# Arrange
	PowerupDirector.test_set_star_level(1)
	_loop.notify_star_pickup()
	# Act
	_loop.reset_for_level()
	# Assert
	assert_eq(_loop.get_level(), 0, "AC-9: every level starts at LV0")
	assert_almost_eq(_loop.get_energy_percent(), 0.0, 0.001)


# --- HUD signal ---------------------------------------------------------------

func test_energy_changed_carries_percent_level_and_phase() -> void:
	# Act
	_step(1.0, true)
	# Assert
	assert_signal_emitted(_loop, "energy_changed")
	var params: Array = get_signal_parameters(_loop, "energy_changed", 0)
	assert_almost_eq(float(params[0]), 20.0, 0.001)
	assert_eq(params[1], 0)
	assert_eq(params[2], EnergyModel.Phase.FILLING)


func test_update_ignores_non_positive_delta() -> void:
	# Act
	_step(0.0, true)
	_step(-1.0, true)
	# Assert
	assert_almost_eq(_loop.get_energy_percent(), 0.0, 0.001)
	assert_signal_emit_count(_loop, "energy_changed", 0)


# --- LOOP-02: 扇火 / 八方 -----------------------------------------------------

func _bind_fake_weapon() -> FakeWeapon:
	var fake := FakeWeapon.new()
	_fake = fake
	_loop.test_set_weapon(fake)
	return fake


## Feed [seq] as cardinal direction steps (default 0.1 s apart), then press the
## finishing Duang.
func _run_sequence(seq: Array, step_sec: float = 0.1) -> void:
	for v in seq:
		_step(step_sec, false, v)
	# Skills now finish on the ATTACK key (fire), not Duang (2026-12-01).
	_step(0.05, false, NO_MOVE, 0.0, false, RIGHT, true, true)


func test_fan_fire_sequence_casts_three_shots_at_lv1() -> void:
	var fake := _bind_fake_weapon()
	PowerupDirector.test_set_star_level(1)
	_loop.notify_star_pickup()
	# Act
	_run_sequence([DOWN, UP])
	# Assert
	assert_eq(fake.shots.size(), 3, "扇火 = 3 发")
	assert_true(_loop.is_full(), "skills do not consume energy")
	assert_true(_loop.is_fire_claimed_for_skill(), "the finishing attack was consumed")
	assert_signal_emitted(_loop, "skill_cast_started")
	assert_almost_eq(_loop.get_skill_lock_remaining(),
		_config().fan_fire_cast_sec, 0.001)


func test_fan_fire_requires_lv1() -> void:
	var fake := _bind_fake_weapon()
	PowerupDirector.test_set_star_level(0)
	_loop.notify_star_pickup()
	_run_sequence([DOWN, UP])
	assert_eq(fake.shots.size(), 0, "LV0 has no skills")


func test_ring_barrage_requires_lv2_and_fires_eight_shots() -> void:
	var fake := _bind_fake_weapon()
	PowerupDirector.test_set_star_level(1)
	_loop.notify_star_pickup()
	_run_sequence([LEFT, DOWN, RIGHT, UP])
	assert_eq(fake.shots.size(), 0, "八方 requires LV2")
	# Level up and cast again.
	PowerupDirector.test_set_star_level(2)
	_loop.notify_star_pickup()
	_run_sequence([LEFT, DOWN, RIGHT, UP])
	assert_eq(fake.shots.size(), 8, "八方 = 8 发")


func test_skill_fires_while_the_attack_is_held() -> void:
	# 2026-12-01: holding fire through the motion input must still cast. Only
	# the press edge was accepted before, so combos felt dead for stick players.
	var fake := _bind_fake_weapon()
	PowerupDirector.test_set_star_level(1)
	_loop.notify_star_pickup()
	# Hold fire the whole time; never release, never re-press.
	_step(0.1, false, DOWN, 0.0, false, RIGHT, false, true)
	_step(0.1, false, UP, 0.0, false, RIGHT, false, true)
	_step(0.05, false, NO_MOVE, 0.0, false, RIGHT, false, true)
	assert_eq(fake.shots.size(), 3, "held attack finishes the sequence")


func test_skill_does_not_refire_every_tick_while_held() -> void:
	# With the bar full and fire held, a correct sequence must not keep casting
	# on every tick: the per-skill action lock gates repeats.
	var fake := _bind_fake_weapon()
	PowerupDirector.test_set_star_level(1)
	_loop.notify_star_pickup()
	_step(0.1, false, DOWN, 0.0, false, RIGHT, false, true)
	_step(0.1, false, UP, 0.0, false, RIGHT, false, true)
	assert_eq(fake.shots.size(), 3)
	# Held fire, but the sequence is stale/consumed: no further casts.
	for i in range(0, 10):
		_step(0.02, false, NO_MOVE, 0.0, false, RIGHT, false, true)
	assert_eq(fake.shots.size(), 3, "no repeat casts from the same sequence")


func test_skill_requires_a_full_bar() -> void:
	var fake := _bind_fake_weapon()
	PowerupDirector.test_set_star_level(2)
	_step(2.5, true, NO_MOVE)  # 50 %
	_run_sequence([LEFT, DOWN, RIGHT, UP])
	assert_eq(fake.shots.size(), 0, "skills need 100 %")


func test_diagonal_tokens_stand_in_for_adjacent_cardinals() -> void:
	# Rolling attempt: L, ↘, ↙? Use the zig-zag with diagonals instead of clean
	# cardinals — L, L+D, D+R, L, L+D.
	var fake := _bind_fake_weapon()
	_spawn_enemy(Vector2(100, 0))
	PowerupDirector.test_set_star_level(3)
	_loop.notify_star_pickup()
	for v in [LEFT, LEFT + DOWN, DOWN + RIGHT, LEFT, DOWN + RIGHT]:
		_step(0.1, false, v)
	_step(0.05, false, NO_MOVE, 0.0, false, RIGHT, true, true)
	assert_true(_loop.is_skill_active(),
		"diagonal tokens satisfy the adjacent cardinals")


func test_extra_direction_tokens_are_skipped() -> void:
	var fake := _bind_fake_weapon()
	_spawn_enemy(Vector2(100, 0))
	PowerupDirector.test_set_star_level(3)
	_loop.notify_star_pickup()
	# L, UP, D, UP, R, UP, L, UP, D — the UPs are noise.
	for v in [LEFT, UP, DOWN, UP, RIGHT, UP, LEFT, UP, RIGHT]:
		_step(0.08, false, v)
	_step(0.05, false, NO_MOVE, 0.0, false, RIGHT, true, true)
	assert_true(_loop.is_skill_active(), "noise tokens are skipped")


func test_late_finishing_attack_is_rejected() -> void:
	var fake := _bind_fake_weapon()
	PowerupDirector.test_set_star_level(1)
	_loop.notify_star_pickup()
	for v in [DOWN, UP]:
		_step(0.1, false, v)
	_step(0.5, false, NO_MOVE)
	_step(0.05, false, NO_MOVE, 0.0, false, RIGHT, true, true)
	assert_eq(fake.shots.size(), 0,
		"the attack must land within the window of the last direction")


func test_sequence_window_rejects_slow_inputs() -> void:
	var fake := _bind_fake_weapon()
	PowerupDirector.test_set_star_level(1)
	_loop.notify_star_pickup()
	_run_sequence([DOWN, UP], 0.5)
	assert_eq(fake.shots.size(), 0, "gaps over the 0.35 s window are not a sequence")


func test_skill_lock_is_set_and_expires() -> void:
	var fake := _bind_fake_weapon()
	PowerupDirector.test_set_star_level(1)
	_loop.notify_star_pickup()
	_run_sequence([DOWN, UP])
	assert_eq(fake.shots.size(), 3)
	assert_almost_eq(_loop.get_skill_lock_remaining(),
		_config().fan_fire_cast_sec, 0.001)
	# The sequence itself takes longer than the 0.3 s lock, so a second cast is
	# allowed once the lock has expired (skills are meant to chain).
	_step(0.5, false, NO_MOVE)
	assert_eq(_loop.get_skill_lock_remaining(), 0.0)
	_run_sequence([DOWN, UP])
	assert_eq(fake.shots.size(), 6, "cast works again after the lock")


# --- LOOP-02: 疾影 Blink Strike ----------------------------------------------

func _spawn_enemy(pos: Vector2) -> FakeEnemy:
	var e := FakeEnemy.new()
	add_child(e)
	e.global_position = pos
	e.add_to_group("enemy")
	autofree(e)
	return e


func _bind_damage_sink() -> Array:
	var calls: Array = []
	_loop.test_set_damage_sink(func(target, hits, damage):
		calls.append({"target": target, "hits": hits, "damage": damage})
	)
	return calls


func test_blink_requires_lv3() -> void:
	var fake := _bind_fake_weapon()
	PowerupDirector.test_set_star_level(2)
	_loop.notify_star_pickup()
	_run_sequence([LEFT, DOWN, RIGHT, LEFT, RIGHT])
	assert_false(_loop.is_skill_active(), "疾影 requires LV3")


func test_blink_locks_nearest_enemy_and_runs_the_performance() -> void:
	_bind_fake_weapon()
	var near := _spawn_enemy(Vector2(90, 0))
	var far := _spawn_enemy(Vector2(400, 0))
	PowerupDirector.test_set_star_level(3)
	_loop.notify_star_pickup()
	_run_sequence([LEFT, DOWN, RIGHT, LEFT, RIGHT])
	assert_true(_loop.is_skill_active(), "疾影 started")
	assert_true(_loop.is_input_suppressed(), "animation suppresses input")
	assert_eq(_loop.get_active_target_id(), near.get_instance_id(),
		"nearest enemy is locked")
	assert_signal_emitted(_loop, "skill_invuln_started")
	assert_almost_eq(_loop.get_active_duration(),
		_config().blink_strike_duration_sec, 0.001)
	assert_not_null(far)  # keep the far enemy alive for the duration of the test


func test_blink_damage_settles_only_at_the_end() -> void:
	_bind_fake_weapon()
	var target := _spawn_enemy(Vector2(100, 0))
	var calls := _bind_damage_sink()
	PowerupDirector.test_set_star_level(3)
	_loop.notify_star_pickup()
	_run_sequence([LEFT, DOWN, RIGHT, LEFT, RIGHT])
	# Mid-animation: nothing settled yet.
	_step(1.0, false, NO_MOVE)
	assert_eq(calls.size(), 0, "damage must wait for the performance")
	# Past the end: one settlement with hits = blink_strike_hits.
	_step(2.5, false, NO_MOVE)
	assert_eq(calls.size(), 1)
	assert_eq(int(calls[0]["hits"]), _config().blink_strike_hits)
	assert_almost_eq(float(calls[0]["damage"]),
		_fake.damage * _config().skill_damage_mult, 0.001)
	assert_eq(calls[0]["target"], target)
	assert_false(_loop.is_skill_active(), "performance finished")


func test_blink_does_not_cast_without_a_target() -> void:
	# 2026-12-01 decision: 疾影 needs a target; no enemy → the attack falls
	# through to the normal shot instead of firing an empty ultimate.
	_bind_fake_weapon()
	var calls := _bind_damage_sink()
	PowerupDirector.test_set_star_level(3)
	_loop.notify_star_pickup()
	_run_sequence([LEFT, DOWN, RIGHT, LEFT, RIGHT])
	assert_false(_loop.is_skill_active(), "no target → 疾影 does not start")
	assert_false(_loop.is_fire_claimed_for_skill(),
		"the attack press was not claimed by a skill")
	assert_eq(calls.size(), 0)


func test_blink_damage_is_skipped_when_the_target_is_freed_midway() -> void:
	_bind_fake_weapon()
	var target := _spawn_enemy(Vector2(100, 0))
	var calls := _bind_damage_sink()
	PowerupDirector.test_set_star_level(3)
	_loop.notify_star_pickup()
	_run_sequence([LEFT, DOWN, RIGHT, LEFT, RIGHT])
	target.free()
	_step(_config().blink_strike_duration_sec + 0.1, false, NO_MOVE)
	assert_eq(calls.size(), 0, "a freed target takes no damage")
	assert_false(_loop.is_skill_active())


func test_blink_dash_endpoint_caps_distance_and_keeps_a_stop_gap() -> void:
	var far := _loop._compute_dash_endpoint(Vector2.ZERO, Vector2(500, 0),
		Vector2.RIGHT)
	assert_almost_eq(far.x, _config().blink_strike_distance_px, 0.001)
	var near := _loop._compute_dash_endpoint(Vector2.ZERO, Vector2(100, 0),
		Vector2.RIGHT)
	assert_almost_eq(near.x,
		100.0 - _config().blink_strike_stop_px, 0.001)


func test_blink_blocks_other_skills_while_active() -> void:
	var fake := _bind_fake_weapon()
	_spawn_enemy(Vector2(100, 0))
	PowerupDirector.test_set_star_level(3)
	_loop.notify_star_pickup()
	_run_sequence([LEFT, DOWN, RIGHT, LEFT, RIGHT])
	assert_true(_loop.is_skill_active())
	# Try to sneak a 扇火 in during the cinematic.
	_run_sequence([DOWN, UP])
	assert_eq(fake.shots.size(), 0, "no other skill during 疾影")


# --- LOOP-02 疾影 performance observability -----------------------------------

## Tank stand-in that records the scripted poses CombatLoop pushes per beat.
class FakeTank:
	extends Node2D
	var poses: Array[Vector2] = []

	func set_forced_pose(dir: Vector2) -> void:
		poses.append(dir)

	func clear_forced_pose() -> void:
		poses.append(Vector2.ZERO)


func _start_blink_for_debug() -> void:
	_bind_fake_weapon()
	PowerupDirector.test_set_star_level(3)
	_loop.notify_star_pickup()
	_run_sequence([LEFT, DOWN, RIGHT, LEFT, RIGHT])


func test_blink_reports_active_kind_while_running() -> void:
	_spawn_enemy(Vector2(100, 0))
	_start_blink_for_debug()
	assert_eq(_loop.get_active_kind(), CombatLoop.SkillKind.SKILL_BLINK_STRIKE)
	_step(_config().blink_strike_duration_sec + 0.1, false, NO_MOVE)
	assert_eq(_loop.get_active_kind(), -1, "performance finished")


func test_blink_debug_info_tracks_distance_and_stop_gap() -> void:
	var target := _spawn_enemy(Vector2(100, 0))
	_start_blink_for_debug()
	var info := _loop.get_active_debug_info()
	assert_eq(int(info.get("target_id", 0)), target.get_instance_id())
	assert_almost_eq(float(info.get("target_distance", 0.0)), 100.0, 0.001)
	assert_almost_eq(float(info.get("dash_distance", 0.0)),
		100.0 - _config().blink_strike_stop_px, 0.001,
		"dash stops one stop-radius short of the target")
	assert_false(bool(info.get("capped", true)), "within reach: not capped")
	assert_eq((info.get("flash_points", []) as Array).size(), 4)


func test_blink_debug_info_flags_distance_cap() -> void:
	_spawn_enemy(Vector2(500, 0))
	_start_blink_for_debug()
	var info := _loop.get_active_debug_info()
	assert_almost_eq(float(info.get("dash_distance", 0.0)),
		_config().blink_strike_distance_px, 0.001)
	assert_true(bool(info.get("capped", false)), "beyond 200 px reads as capped")
	assert_false(bool(info.get("wall", true)), "no wall in the test scene")


func test_blink_forces_pose_toward_the_target_then_clears() -> void:
	var tank := FakeTank.new()
	add_child(tank)
	autofree(tank)
	_loop.bind_player(tank, 0)
	var target := _spawn_enemy(Vector2(100, 0))
	_start_blink_for_debug()
	assert_true(_loop.is_skill_active())
	_step(0.1, false, NO_MOVE)
	assert_gt(tank.poses.size(), 0, "beat 0 pushed a pose")
	assert_almost_eq(tank.poses[0].x, 1.0, 0.001,
		"target is to the right, barrel aims right")
	assert_almost_eq(tank.poses[0].y, 0.0, 0.001)
	assert_not_null(target)
	_step(_config().blink_strike_duration_sec + 0.1, false, NO_MOVE)
	assert_eq(tank.poses[tank.poses.size() - 1], Vector2.ZERO,
		"performance end clears the forced pose")


# --- LOOP-03: 破军 Overload ---------------------------------------------------

func _cast_overload() -> void:
	_step(0.1, true, NO_MOVE, 0.0, true, RIGHT)


func test_overload_requires_lv3_and_a_full_bar() -> void:
	_bind_fake_weapon()
	PowerupDirector.test_set_star_level(2)
	_loop.notify_star_pickup()
	_cast_overload()
	assert_false(_loop.is_skill_active(), "破军 requires LV3")
	PowerupDirector.test_set_star_level(3)
	_loop.notify_star_pickup()
	_cast_overload()
	assert_true(_loop.is_skill_active(), "LV3 + full + LB+Duang starts 破军")
	assert_signal_emitted(_loop, "skill_invuln_started")
	assert_almost_eq(_loop.get_active_duration(),
		_config().overload_duration_sec, 0.001)


func test_overload_keeps_input_and_clears_energy_but_keeps_lv3() -> void:
	_bind_fake_weapon()
	PowerupDirector.test_set_star_level(3)
	_loop.notify_star_pickup()
	_cast_overload()
	assert_false(_loop.is_input_suppressed(), "破军 allows moving/firing")
	_step(2.0, false, NO_MOVE)
	assert_true(_loop.is_skill_active(), "still running mid-duration")
	_step(_config().overload_duration_sec, false, NO_MOVE)
	assert_false(_loop.is_skill_active())
	assert_eq(_loop.get_energy_percent(), 0.0, "energy spent at the end")
	assert_eq(_loop.get_level(), 3, "LV3 badge kept")


func test_overload_waves_damage_the_corridor() -> void:
	_bind_fake_weapon()
	var on_line := _spawn_enemy(Vector2(100, 0))
	var near_line := _spawn_enemy(Vector2(300, 10))
	var off_line := _spawn_enemy(Vector2(100, 100))
	var waves: Array = []
	_loop.test_set_wave_sink(func(targets, damage):
		waves.append({"targets": targets, "damage": damage})
	)
	PowerupDirector.test_set_star_level(3)
	_loop.notify_star_pickup()
	_cast_overload()
	_step(_config().overload_wave_interval_sec + 0.01, false, NO_MOVE)
	assert_eq(waves.size(), 1, "one wave per interval")
	var hit: Array = waves[0]["targets"]
	assert_true(hit.has(on_line) and hit.has(near_line),
		"enemies in the corridor are hit")
	assert_false(hit.has(off_line), "enemies outside the corridor are not")
	assert_almost_eq(float(waves[0]["damage"]),
		_fake.damage * _config().skill_damage_mult, 0.001)
	# Finish the skill; several waves have fired.
	_step(_config().overload_duration_sec, false, NO_MOVE)
	assert_gt(waves.size(), 5, "waves keep firing for the duration")


func test_overload_blocks_other_skills_while_active() -> void:
	var fake := _bind_fake_weapon()
	PowerupDirector.test_set_star_level(3)
	_loop.notify_star_pickup()
	_cast_overload()
	_run_sequence([DOWN, UP])
	assert_eq(fake.shots.size(), 0, "no 扇火 during 破军")


func test_fire_claim_clears_on_the_next_tick() -> void:
	_bind_fake_weapon()
	PowerupDirector.test_set_star_level(1)
	_loop.notify_star_pickup()
	_run_sequence([DOWN, UP])
	assert_true(_loop.is_fire_claimed_for_skill())
	_step(0.016, false, NO_MOVE)
	assert_false(_loop.is_fire_claimed_for_skill(),
		"the normal shot is allowed again on the next tick")
