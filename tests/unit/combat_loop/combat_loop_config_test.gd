extends "res://tests/mocks/isolated_gut_test.gd"

## Unit tests for CombatLoopConfig (Combat Loop v2 / LOOP-01).
##
## Verifies the GDD §7 tuning table defaults, that validate() rejects every
## out-of-range knob, and that config/combat_loop.tres is registered in the
## ConfigCatalog and loads as a valid CombatLoopConfig with the shipped values.

const CombatLoopConfigScript := preload("res://src/gameplay/combat_loop/combat_loop_config.gd")
const TRES_PATH := "res://config/combat_loop.tres"


func _valid() -> CombatLoopConfigScript:
	return CombatLoopConfigScript.new()


func _assert_invalid(cfg: CombatLoopConfigScript, expected_fragment: String) -> void:
	var errors := cfg.validate()
	assert_gt(errors.size(), 0, "config should be invalid (%s)" % expected_fragment)
	var joined := ", ".join(errors)
	assert_true(joined.contains(expected_fragment),
		"validation error should mention '%s'; got: %s" % [expected_fragment, joined])


# --- Defaults ----------------------------------------------------------------

func test_defaults_validate_with_no_errors() -> void:
	var errors := _valid().validate()
	assert_eq(errors.size(), 0, "default config must validate; got: %s" % ", ".join(errors))


func test_defaults_match_gdd_tuning_table() -> void:
	# GDD §7 (Sprint-02). Changing these silently should fail loudly.
	var c := _valid()
	assert_almost_eq(c.charge_rate_per_sec, 20.0, 0.001)
	assert_almost_eq(c.duang_bonus_percent, 25.0, 0.001)
	assert_almost_eq(c.full_hold_sec, 5.0, 0.001)
	assert_almost_eq(c.first_drop_ratio, 0.5, 0.001)
	assert_almost_eq(c.decay_rate_per_sec, 15.0, 0.001)
	assert_eq(c.max_level, 3)
	assert_almost_eq(c.level_up_action_sec, 0.6, 0.001)
	assert_eq(c.fan_fire_shots, 3)
	assert_almost_eq(c.fan_fire_spread_deg, 30.0, 0.001)
	assert_almost_eq(c.fan_fire_cast_sec, 0.3, 0.001)
	assert_eq(c.ring_barrage_shots, 8)
	assert_almost_eq(c.ring_barrage_range_px, 300.0, 0.001)
	assert_almost_eq(c.ring_barrage_cast_sec, 0.4, 0.001)
	assert_almost_eq(c.blink_strike_distance_px, 200.0, 0.001)
	assert_almost_eq(c.blink_strike_duration_sec, 3.0, 0.001)
	assert_eq(c.blink_strike_hits, 4)
	assert_almost_eq(c.overload_duration_sec, 5.0, 0.001)
	assert_almost_eq(c.overload_wave_interval_sec, 0.5, 0.001)
	assert_almost_eq(c.coop_cannon_duration_sec, 3.0, 0.001)
	assert_almost_eq(c.coop_cannon_tick_sec, 1.0, 0.001)
	assert_almost_eq(c.coop_charge_hold_sec, 1.0, 0.001)
	assert_almost_eq(c.skill_damage_mult, 1.0, 0.001)
	assert_almost_eq(c.charge_stationary_speed_px, 10.0, 0.001)
	assert_almost_eq(c.charge_move_deadzone, 0.2, 0.001)
	assert_almost_eq(c.level_up_up_threshold, 0.5, 0.001)


# --- Range validation (GDD §7 min-max) --------------------------------------

func test_validate_rejects_charge_rate_out_of_range() -> void:
	var c := _valid()
	c.charge_rate_per_sec = 41.0
	_assert_invalid(c, "charge_rate_per_sec")


func test_validate_rejects_duang_bonus_out_of_range() -> void:
	var c := _valid()
	c.duang_bonus_percent = 5.0
	_assert_invalid(c, "duang_bonus_percent")


func test_validate_rejects_hold_sec_out_of_range() -> void:
	var c := _valid()
	c.full_hold_sec = 1.0
	_assert_invalid(c, "full_hold_sec")


func test_validate_rejects_first_drop_ratio_out_of_range() -> void:
	var c := _valid()
	c.first_drop_ratio = 0.7
	_assert_invalid(c, "first_drop_ratio")


func test_validate_rejects_decay_rate_out_of_range() -> void:
	var c := _valid()
	c.decay_rate_per_sec = 31.0
	_assert_invalid(c, "decay_rate_per_sec")


func test_validate_rejects_max_level_above_three() -> void:
	var c := _valid()
	c.max_level = 4
	_assert_invalid(c, "max_level")


func test_validate_rejects_level_up_action_out_of_range() -> void:
	var c := _valid()
	c.level_up_action_sec = 0.1
	_assert_invalid(c, "level_up_action_sec")


func test_validate_rejects_fan_fire_spread_out_of_range() -> void:
	var c := _valid()
	c.fan_fire_spread_deg = 90.0
	_assert_invalid(c, "fan_fire_spread_deg")


func test_validate_rejects_ring_barrage_range_out_of_range() -> void:
	var c := _valid()
	c.ring_barrage_range_px = 600.0
	_assert_invalid(c, "ring_barrage_range_px")


func test_validate_rejects_blink_distance_out_of_range() -> void:
	var c := _valid()
	c.blink_strike_distance_px = 400.0
	_assert_invalid(c, "blink_strike_distance_px")


func test_validate_rejects_overload_wave_interval_out_of_range() -> void:
	var c := _valid()
	c.overload_wave_interval_sec = 1.5
	_assert_invalid(c, "overload_wave_interval_sec")


func test_validate_rejects_skill_damage_mult_out_of_range() -> void:
	var c := _valid()
	c.skill_damage_mult = 3.0
	_assert_invalid(c, "skill_damage_mult")


func test_validate_rejects_non_positive_stationary_threshold() -> void:
	# A negative/zero threshold would let a moving tank charge; must be > 0.
	var c := _valid()
	c.charge_stationary_speed_px = 0.0
	_assert_invalid(c, "charge_stationary_speed_px")


func test_validate_rejects_move_deadzone_out_of_range() -> void:
	var c := _valid()
	c.charge_move_deadzone = 1.0
	_assert_invalid(c, "charge_move_deadzone")


func test_validate_rejects_up_threshold_out_of_range() -> void:
	var c := _valid()
	c.level_up_up_threshold = 0.0
	_assert_invalid(c, "level_up_up_threshold")


# --- Catalog registration + shipped resource --------------------------------

func test_catalog_registers_combat_loop_key() -> void:
	assert_true(ConfigCatalog.has(&"combat_loop"), "catalog must register the combat_loop key")
	var cfg := ConfigCatalog.get_typed(&"combat_loop", CombatLoopConfigScript)
	assert_not_null(cfg)
	assert_true(cfg is CombatLoopConfigScript, "combat_loop must load as CombatLoopConfig")


func test_shipped_tres_validates() -> void:
	# The shipped file is the playtest-tuned one (values change as we tune),
	# so this guards validity and invariants — never specific tuned numbers.
	assert_true(ResourceLoader.exists(TRES_PATH), "config/combat_loop.tres must exist")
	var cfg := load(TRES_PATH) as CombatLoopConfigScript
	assert_not_null(cfg)
	assert_eq(cfg.version, 1)
	assert_eq(cfg.validate().size(), 0, "shipped combat_loop.tres must validate")
	assert_true(cfg.charge_rate_per_sec > 0.0)
	assert_true(cfg.full_hold_sec > 0.0)
	assert_true(cfg.max_level >= 2 and cfg.max_level <= 3)
	assert_true(cfg.charge_move_deadzone > 0.0)
