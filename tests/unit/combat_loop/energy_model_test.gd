extends "res://tests/mocks/isolated_gut_test.gd"

## Unit tests for EnergyModel (Combat Loop v2 / LOOP-01).
##
## Pure logic, delta-driven, no scene dependencies. Covers the energy half of
## the GDD acceptance criteria:
##   AC-1 charge fills in 5 s and enters HOLDING (LV untouched here)
##   AC-2 Duang successes add 25% each (4 = full; 3 = not full)
##   AC-3 ⭐ fills to 100% and (re)starts HOLDING
##   AC-4 hold 5 s -> drops to 50% -> DECAYING -> 15%/s to 0
##   AC-5 refilling during DECAYING restarts the 5 s hold
##   AC-6 charging while full does NOT extend the hold
##   AC-7 level-up consumes the bar and reports the next level; max is a no-op
##   AC-9 reset clears energy for death / level change
##   AC-20/21 delta-driven timing (pause = no tick, hit-stop = scaled delta)
##
## The model owns no level: level authority stays in PowerupDirector.star_level
## (GDD §3.5); try_level_up() takes the current level and returns the new one.

const EnergyModelScript := preload("res://src/gameplay/combat_loop/energy_model.gd")
const CombatLoopConfigScript := preload("res://src/gameplay/combat_loop/combat_loop_config.gd")


func _make_model() -> EnergyModelScript:
	return EnergyModelScript.new(CombatLoopConfigScript.new())


# --- AC-1: stationary charge fills in 5 s -----------------------------------

func test_charge_five_seconds_fills_and_enters_holding() -> void:
	# Arrange
	var m := _make_model()
	# Act: one 5 s tick at 20%/s
	m.tick(5.0, true)
	# Assert
	assert_almost_eq(m.get_energy_percent(), 100.0, 0.001, "20%/s x 5s = 100%")
	assert_eq(m.get_phase(), EnergyModelScript.Phase.HOLDING)


func test_charge_in_sixty_fps_steps_fills() -> void:
	# Arrange
	var m := _make_model()
	# Act: 300 frames x 1/60 s = 5 s
	for i in 300:
		m.tick(1.0 / 60.0, true)
	# Assert
	assert_almost_eq(m.get_energy_percent(), 100.0, 0.05)
	assert_eq(m.get_phase(), EnergyModelScript.Phase.HOLDING)


func test_not_charging_does_not_add_energy() -> void:
	var m := _make_model()
	m.tick(2.0, false)
	assert_almost_eq(m.get_energy_percent(), 0.0, 0.001)


# --- AC-2: Duang successes ------------------------------------------------

func test_four_duang_successes_fill() -> void:
	# Arrange
	var m := _make_model()
	# Act
	for i in 4:
		m.on_duang_success()
	# Assert: 4 x 25% = 100%, enter HOLDING
	assert_almost_eq(m.get_energy_percent(), 100.0, 0.001)
	assert_eq(m.get_phase(), EnergyModelScript.Phase.HOLDING)


func test_three_duang_successes_do_not_fill() -> void:
	var m := _make_model()
	for i in 3:
		m.on_duang_success()
	assert_almost_eq(m.get_energy_percent(), 75.0, 0.001)
	assert_eq(m.get_phase(), EnergyModelScript.Phase.FILLING)


# --- AC-3: ⭐ fills and refreshes ------------------------------------------

func test_star_fill_from_empty_enters_holding() -> void:
	var m := _make_model()
	m.on_star_pickup()
	assert_almost_eq(m.get_energy_percent(), 100.0, 0.001)
	assert_eq(m.get_phase(), EnergyModelScript.Phase.HOLDING)
	assert_almost_eq(m.get_hold_remaining(), 5.0, 0.001)


func test_star_at_full_refreshes_hold_window() -> void:
	# Arrange: full, then 3 s of the hold window elapsed
	var m := _make_model()
	m.on_star_pickup()
	m.tick(3.0, false)
	assert_almost_eq(m.get_hold_remaining(), 2.0, 0.001)
	# Act
	m.on_star_pickup()
	# Assert: refreshed back to the full window
	assert_almost_eq(m.get_hold_remaining(), 5.0, 0.001)
	assert_eq(m.get_phase(), EnergyModelScript.Phase.HOLDING)


# --- AC-4: hold expires -> 50% -> decay to 0 -------------------------------

func test_full_holds_then_drops_to_half_and_decays_to_zero() -> void:
	# Arrange: full, hold window counting
	var m := _make_model()
	m.tick(5.0, true)
	assert_eq(m.get_phase(), EnergyModelScript.Phase.HOLDING)
	# Act: let the 5 s hold expire
	m.tick(5.0, false)
	# Assert: one-time drop to 50%, now DECAYING
	assert_almost_eq(m.get_energy_percent(), 50.0, 0.001)
	assert_eq(m.get_phase(), EnergyModelScript.Phase.DECAYING)
	# Act: 15%/s from 50% -> 0 in ~3.33 s
	m.tick(3.3334, false)
	# Assert: empty, back to FILLING (no level change — handled outside)
	assert_almost_eq(m.get_energy_percent(), 0.0, 0.001)
	assert_eq(m.get_phase(), EnergyModelScript.Phase.FILLING)


func test_decay_drop_ratio_and_rate_follow_config() -> void:
	# Arrange: custom knobs
	var cfg := CombatLoopConfigScript.new()
	cfg.first_drop_ratio = 0.4
	cfg.decay_rate_per_sec = 10.0
	var m := EnergyModelScript.new(cfg)
	# Act / Assert
	m.tick(cfg.full_hold_sec, true)  # full
	m.tick(cfg.full_hold_sec, false)  # hold expires -> 60%
	assert_almost_eq(m.get_energy_percent(), 60.0, 0.001)
	m.tick(1.0, false)  # 10%/s -> 50%
	assert_almost_eq(m.get_energy_percent(), 50.0, 0.001)


# --- AC-5: refilling during decay restarts the hold -----------------------

func test_duang_refill_during_decay_restarts_hold() -> void:
	# Arrange: reach DECAYING at ~35%
	var m := _make_model()
	m.tick(5.0, true)
	m.tick(5.0, false)  # 50% DECAYING
	m.tick(1.0, false)  # 35%
	assert_almost_eq(m.get_energy_percent(), 35.0, 0.01)
	# Act: refill to full with successes (25 + 25 + 25 -> clamped 100)
	m.on_duang_success()
	m.on_duang_success()
	m.on_duang_success()
	# Assert: back to HOLDING with a fresh 5 s window
	assert_eq(m.get_phase(), EnergyModelScript.Phase.HOLDING)
	assert_almost_eq(m.get_hold_remaining(), 5.0, 0.001)


func test_charging_refill_during_decay_reaches_full() -> void:
	# Arrange: 50% DECAYING
	var m := _make_model()
	m.tick(5.0, true)
	m.tick(5.0, false)
	assert_eq(m.get_phase(), EnergyModelScript.Phase.DECAYING)
	# Act: charge (+20%/s) against decay (-15%/s) nets +5%/s -> full in 10 s
	m.tick(10.0, true)
	# Assert
	assert_eq(m.get_phase(), EnergyModelScript.Phase.HOLDING)
	assert_almost_eq(m.get_hold_remaining(), 5.0, 0.001)


# --- AC-6: charging while full does not extend the hold -------------------

func test_charging_while_full_does_not_extend_hold() -> void:
	# Arrange: full with a 5 s window
	var m := _make_model()
	m.tick(5.0, true)
	assert_almost_eq(m.get_hold_remaining(), 5.0, 0.001)
	# Act: keep charging for 2 s
	m.tick(2.0, true)
	# Assert: still full, but the window advanced (not refreshed)
	assert_eq(m.get_phase(), EnergyModelScript.Phase.HOLDING)
	assert_almost_eq(m.get_hold_remaining(), 3.0, 0.001)


# --- AC-7: level-up consumes the bar --------------------------------------

func test_level_up_consumes_energy_and_returns_next_level() -> void:
	# Arrange: full at current level 1
	var m := _make_model()
	m.tick(5.0, true)
	# Act
	var next_level := m.try_level_up(1)
	# Assert: LV+1, energy cleared
	assert_eq(next_level, 2)
	assert_almost_eq(m.get_energy_percent(), 0.0, 0.001)
	assert_eq(m.get_phase(), EnergyModelScript.Phase.FILLING)


func test_level_up_is_rejected_when_not_full() -> void:
	var m := _make_model()
	m.tick(2.0, true)  # 40%
	var next_level := m.try_level_up(1)
	assert_eq(next_level, 1, "level unchanged when bar is not full")
	assert_almost_eq(m.get_energy_percent(), 40.0, 0.001)


func test_level_up_is_invalid_at_max_level_and_keeps_energy() -> void:
	# Arrange: full at LV3 (max)
	var m := _make_model()
	m.tick(5.0, true)
	# Act
	var next_level := m.try_level_up(3)
	# Assert: input invalid — level and energy both unchanged
	assert_eq(next_level, 3)
	assert_true(m.is_full())
	assert_almost_eq(m.get_energy_percent(), 100.0, 0.001)


# --- AC-9: reset for death / level change ---------------------------------

func test_reset_clears_energy_and_phase() -> void:
	# Arrange
	var m := _make_model()
	m.tick(5.0, true)
	assert_eq(m.get_phase(), EnergyModelScript.Phase.HOLDING)
	# Act
	m.reset()
	# Assert
	assert_almost_eq(m.get_energy_percent(), 0.0, 0.001)
	assert_eq(m.get_phase(), EnergyModelScript.Phase.FILLING)
	assert_almost_eq(m.get_hold_remaining(), 0.0, 0.001)


# --- AC-20/21: delta-driven timing ----------------------------------------

func test_timing_is_delta_driven_so_time_scale_slows_it() -> void:
	# Arrange: simulate one hit-stop-scaled tick (0.1 s of game time)
	var m := _make_model()
	# Act
	m.tick(0.1, true)
	# Assert: 20%/s x 0.1 s = 2% (a paused frame is simply not ticked at all)
	assert_almost_eq(m.get_energy_percent(), 2.0, 0.001)
