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
const RIGHT := Vector2(1.0, 0.0)

var _loop: CombatLoop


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
	super()


# --- Helpers -----------------------------------------------------------------

func _fill_bar() -> void:
	for i in 5:
		_loop.update(1.0, true, NO_MOVE, 0.0)


func _step(seconds: float, charge_held: bool = false, move: Vector2 = NO_MOVE,
		speed: float = 0.0) -> void:
	_loop.update(seconds, charge_held, move, speed)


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


func test_charging_latches_and_ignores_move_input() -> void:
	# Charge starts while stationary; once latched, movement input must NOT
	# break it (the Tank suppresses movement while is_input_suppressed()).
	_step(1.0, true, NO_MOVE)
	assert_true(_loop.is_charging())
	assert_true(_loop.is_input_suppressed())
	_step(1.0, true, RIGHT)
	assert_true(_loop.is_charging(), "movement input is ignored while charging")
	assert_almost_eq(_loop.get_energy_percent(), 40.0, 0.001)
	# Release the key: charging and suppression end.
	_step(1.0, false, NO_MOVE)
	assert_false(_loop.is_charging())
	assert_false(_loop.is_input_suppressed())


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
	# Assert: the charge latches while Q is held, so pressing UP does not stop
	# it — the bar keeps filling but cannot level up below 100 %.
	assert_eq(_loop.get_level(), 0)
	assert_almost_eq(_loop.get_energy_percent(),
		40.0 + _config().charge_rate_per_sec / 60.0, 0.01)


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
