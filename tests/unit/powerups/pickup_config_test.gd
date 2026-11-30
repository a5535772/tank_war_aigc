extends "res://tests/mocks/isolated_gut_test.gd"

## Unit tests for PickupConfig (#6/#14 power-ups, M2 story 1).
##
## Covers AC-27 (validate() rejects every illegal tuning case and accepts the
## defaults) plus the F-1 default multiplier table / drop-weight defaults so a
## silent default drift in pickups.tres fails loudly.

const PickupConfigScript := preload("res://src/gameplay/powerups/pickup_config.gd")


## Fresh config with the GDD default values (the same values pickups.tres ships).
func _valid() -> PickupConfigScript:
	return PickupConfigScript.new()


func _assert_invalid(cfg: PickupConfigScript, expected_fragment: String) -> void:
	var errors := cfg.validate()
	assert_gt(errors.size(), 0, "config should be invalid (%s)" % expected_fragment)
	var joined := ", ".join(errors)
	assert_true(joined.contains(expected_fragment),
		"validation error should mention '%s'; got: %s" % [expected_fragment, joined])


# --- AC-27: defaults are legal ---------------------------------------------

func test_pickup_config_defaults_validate_with_no_errors() -> void:
	# Arrange / Act
	var errors := _valid().validate()
	# Assert
	assert_eq(errors.size(), 0, "default config must validate; got: %s" % ", ".join(errors))


func test_pickup_config_default_multipliers_match_f1_table() -> void:
	# Arrange
	var c := _valid()
	# Act / Assert (F-1: one Vector4 per axis, x=Lv0 … w=Lv3)
	assert_eq(c.mult_bullet_damage, Vector4(1.00, 1.111111, 1.333333, 1.666667))
	assert_eq(c.mult_fire_cooldown, Vector4(1.00, 0.90, 0.80, 0.70))
	assert_eq(c.mult_ammo_regen_per_sec, Vector4(1.00, 1.00, 1.00, 1.00))
	assert_eq(c.mult_bullet_speed, Vector4(1.00, 1.052632, 1.105263, 1.157895))
	assert_eq(c.mult_laser_beam_damage, Vector4(1.00, 1.15, 1.30, 1.45))
	assert_eq(c.mult_energy_gain, Vector4(1.00, 1.10, 1.20, 1.30))


func test_pickup_config_default_weights_match_loot_table() -> void:
	# Arrange
	var c := _valid()
	# Act / Assert (rule 18: STAR 38 / SHIELD 25 / AIRSTRIKE 15 / FREEZE 22)
	assert_eq(c.weight_star, 38)
	assert_eq(c.weight_shield, 25)
	assert_eq(c.weight_airstrike, 15)
	assert_eq(c.weight_freeze, 22)


func test_pickup_config_default_wave_overrides_present() -> void:
	# Arrange
	var c := _valid()
	# Act / Assert (rule 17: (1,1)=STAR first-wave guarantee, (3,2)=AIRSTRIKE)
	assert_eq(c.wave_drop_overrides[Vector2i(1, 1)], PickupConfigScript.PickupKind.STAR)
	assert_eq(c.wave_drop_overrides[Vector2i(3, 2)], PickupConfigScript.PickupKind.AIRSTRIKE)


# --- AC-27: probabilities ----------------------------------------------------

func test_validate_rejects_drop_chance_above_one() -> void:
	var c := _valid()
	c.drop_chance_barrel = 1.5
	_assert_invalid(c, "drop_chance_barrel")


func test_validate_rejects_negative_drop_chance() -> void:
	var c := _valid()
	c.drop_chance_normal_enemy = -0.1
	_assert_invalid(c, "drop_chance_normal_enemy")


# --- AC-27: loot weights -----------------------------------------------------

func test_validate_rejects_all_zero_weights() -> void:
	var c := _valid()
	c.weight_star = 0
	c.weight_shield = 0
	c.weight_airstrike = 0
	c.weight_freeze = 0
	_assert_invalid(c, "weight")


func test_validate_rejects_negative_weight() -> void:
	var c := _valid()
	c.weight_freeze = -5
	_assert_invalid(c, "weight_freeze")


# --- AC-27: durations --------------------------------------------------------

func test_validate_rejects_zero_shield_duration() -> void:
	var c := _valid()
	c.shield_duration_sec = 0.0
	_assert_invalid(c, "shield_duration_sec")


func test_validate_rejects_negative_freeze_duration() -> void:
	var c := _valid()
	c.freeze_duration_sec = -1.0
	_assert_invalid(c, "freeze_duration_sec")


func test_validate_rejects_zero_lifetime() -> void:
	var c := _valid()
	c.lifetime_sec = 0.0
	_assert_invalid(c, "lifetime_sec")


func test_validate_rejects_blink_not_shorter_than_lifetime() -> void:
	var c := _valid()
	c.blink_before_expiry_sec = c.lifetime_sec
	_assert_invalid(c, "blink_before_expiry_sec")


func test_validate_rejects_negative_star_cap_shield() -> void:
	var c := _valid()
	c.star_cap_shield_sec = 0.0
	_assert_invalid(c, "star_cap_shield_sec")


# --- AC-27: multiplier table -------------------------------------------------

func test_validate_rejects_non_positive_fire_cooldown_multiplier() -> void:
	# Lv3 cooldown mult of 0 would make fire rate infinite.
	var c := _valid()
	c.mult_fire_cooldown = Vector4(1.00, 0.92, 0.85, 0.0)
	_assert_invalid(c, "mult_fire_cooldown")


func test_validate_rejects_negative_multiplier_component() -> void:
	var c := _valid()
	c.mult_bullet_damage = Vector4(1.00, 1.12, -1.25, 1.40)
	_assert_invalid(c, "mult_bullet_damage")


func test_validate_rejects_star_level_beyond_vector4_table() -> void:
	# Each axis Vector4 only holds levels 0..3; max_star_level=4 needs 5 slots.
	var c := _valid()
	c.max_star_level = 4
	_assert_invalid(c, "max_star_level")


# --- AC-27: misc tuning knobs ------------------------------------------------

func test_validate_rejects_max_pickups_alive_below_one() -> void:
	var c := _valid()
	c.max_pickups_alive = 0
	_assert_invalid(c, "max_pickups_alive")


func test_validate_rejects_barrel_trigger_radius_above_blast_radius() -> void:
	var c := _valid()
	c.star_shell_blast_radius = 35.0
	c.star_shell_barrel_trigger_radius = 70.0
	_assert_invalid(c, "star_shell_barrel_trigger_radius")


func test_validate_rejects_non_positive_spawn_clear_distance() -> void:
	var c := _valid()
	c.pickup_spawn_clear_px = 0.0
	_assert_invalid(c, "pickup_spawn_clear_px")


func test_validate_rejects_max_drops_per_chain_below_one() -> void:
	var c := _valid()
	c.max_drops_per_chain = 0
	_assert_invalid(c, "max_drops_per_chain")


func test_validate_rejects_unknown_kind_in_wave_overrides() -> void:
	var c := _valid()
	c.wave_drop_overrides = {Vector2i(2, 1): 99}
	_assert_invalid(c, "wave_drop_overrides")


func test_validate_rejects_non_positive_wave_spawn_center_radius() -> void:
	var c := _valid()
	c.wave_spawn_center_radius_px = 0.0
	_assert_invalid(c, "wave_spawn_center_radius_px")


func test_validate_rejects_center_radius_smaller_than_clear_distance() -> void:
	# A center disk smaller than the player-clear distance can never accept a
	# candidate — sampling would always fall back to center (which itself can be
	# inside the clear zone). Reject it at config load.
	var c := _valid()
	c.pickup_spawn_clear_px = 300.0
	c.wave_spawn_center_radius_px = 200.0
	_assert_invalid(c, "wave_spawn_center_radius_px")
