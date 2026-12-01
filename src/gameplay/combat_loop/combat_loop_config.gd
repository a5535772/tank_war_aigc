class_name CombatLoopConfig
extends BaseConfig

## Tuning for the Combat Loop v2 arcade charge cycle (System #28 / LOOP-01..04).
##
## One energy bar per level, a manual level-up, and the five ultimates. Every
## number the loop uses lives here (GDD §7); production code reads this through
## the ConfigCatalog and never hardcodes the values. Skill knobs are authored
## now so the config is complete even though only the energy model consumes it
## in LOOP-01.

# --- Energy & level-up (GDD §3.1 / §7) ---------------------------------------

## Charge rate while stationary and holding the charge key, in percent/second.
@export_range(5.0, 40.0, 0.5) var charge_rate_per_sec: float = 20.0
## Bonus added to the current bar on a successful Duang parry, in percent.
@export_range(10.0, 50.0, 1.0) var duang_bonus_percent: float = 25.0
## How long a full bar is held before it drops, in seconds.
@export_range(2.0, 10.0, 0.1) var full_hold_sec: float = 5.0
## Fraction of the bar LOST in the one-time drop when the hold expires
## (0.5 => 100% falls to 50%).
@export_range(0.3, 0.6, 0.01) var first_drop_ratio: float = 0.5
## Continuous decay rate once dropped, in percent/second.
@export_range(5.0, 30.0, 0.5) var decay_rate_per_sec: float = 15.0
## Maximum level (LV0..LVmax).
@export_range(2, 3, 1) var max_level: int = 3
## Level-up action lock / invulnerability window, in seconds.
@export_range(0.2, 1.5, 0.05) var level_up_action_sec: float = 0.6
## Movement speed (px/s) at or below which the tank counts as stationary and may
## charge (GDD §3.1: "speed < 10 px/s").
@export_range(0.1, 200.0, 0.5) var charge_stationary_speed_px: float = 10.0
## Movement-input magnitude at or below which the tank counts as having NO
## movement input (analog-stick deadzone; keyboard reports exactly 0 or 1).
@export_range(0.05, 0.9, 0.05) var charge_move_deadzone: float = 0.2
## Up-direction input magnitude needed to trigger the W+Q / stick-up level-up
## combo (GDD §3.2 uses 0.6 for stick direction sequences).
@export_range(0.1, 1.0, 0.05) var level_up_up_threshold: float = 0.5

# --- Skills (GDD §3.3 / §7; authored now, consumed by LOOP-02..04) ------------

@export_range(2, 5, 1) var fan_fire_shots: int = 3
@export_range(10.0, 60.0, 1.0) var fan_fire_spread_deg: float = 30.0
@export_range(0.1, 0.5, 0.05) var fan_fire_cast_sec: float = 0.3

@export_range(4, 12, 1) var ring_barrage_shots: int = 8
@export_range(150.0, 500.0, 10.0) var ring_barrage_range_px: float = 300.0
@export_range(0.2, 0.6, 0.05) var ring_barrage_cast_sec: float = 0.4

@export_range(120.0, 320.0, 5.0) var blink_strike_distance_px: float = 200.0
@export_range(2.0, 4.0, 0.1) var blink_strike_duration_sec: float = 3.0
## Number of damage segments (3 shots + 1 laser = 4).
@export_range(2, 6, 1) var blink_strike_hits: int = 4
## Distance kept from the target when the dash stops beside it.
@export_range(10.0, 80.0, 1.0) var blink_strike_stop_px: float = 30.0
## Dash displacement time (teleport/flash step length).
@export_range(0.05, 0.5, 0.01) var blink_strike_dash_sec: float = 0.15
## Flash-step offsets around the target: side (lower-left / lower-right).
@export_range(20.0, 120.0, 5.0) var blink_flash_side_offset_px: float = 60.0
## Flash-step offset above the target.
@export_range(20.0, 140.0, 5.0) var blink_flash_up_offset_px: float = 80.0

@export_range(3.0, 8.0, 0.1) var overload_duration_sec: float = 5.0
@export_range(0.2, 1.0, 0.05) var overload_wave_interval_sec: float = 0.5
## Piercing shockwave reach in px (clipped by walls).
@export_range(100.0, 900.0, 10.0) var overload_wave_range_px: float = 600.0
## Corridor radius around the wave line that damages enemies.
@export_range(10.0, 80.0, 1.0) var overload_wave_hit_radius_px: float = 32.0

@export_range(2.0, 5.0, 0.1) var coop_cannon_duration_sec: float = 3.0
@export_range(0.5, 2.0, 0.05) var coop_cannon_tick_sec: float = 1.0
@export_range(0.5, 2.0, 0.05) var coop_charge_hold_sec: float = 1.0

## Skill damage = current effective bullet damage × this multiplier (default 1).
@export_range(0.5, 2.0, 0.05) var skill_damage_mult: float = 1.0

## Direction magnitude needed to count a stick/key input in a skill sequence.
@export_range(0.2, 1.0, 0.05) var skill_seq_threshold: float = 0.6
## Max gap between two sequence inputs (and before the finishing Duang).
## 0.35 s is the human-feel default (2026-12-01 input probe: 5-step sequences
## at 0.20-0.25 s/key fail at 0.2, and overlapping keys need the wider window).
@export_range(0.05, 0.5, 0.01) var skill_seq_window_sec: float = 0.35
## How long the 8-way direction history is kept for command matching.
@export_range(0.5, 2.0, 0.1) var skill_seq_buffer_sec: float = 1.2


func validate() -> Array[String]:
	var errors: Array[String] = []
	_check_range(errors, charge_rate_per_sec, 5.0, 40.0, "charge_rate_per_sec")
	_check_range(errors, duang_bonus_percent, 10.0, 50.0, "duang_bonus_percent")
	_check_range(errors, full_hold_sec, 2.0, 10.0, "full_hold_sec")
	_check_range(errors, first_drop_ratio, 0.3, 0.6, "first_drop_ratio")
	_check_range(errors, decay_rate_per_sec, 5.0, 30.0, "decay_rate_per_sec")
	_check_range(errors, float(max_level), 2.0, 3.0, "max_level")
	_check_range(errors, level_up_action_sec, 0.2, 1.5, "level_up_action_sec")
	_check_range(errors, charge_stationary_speed_px, 0.1, 200.0, "charge_stationary_speed_px")
	_check_range(errors, charge_move_deadzone, 0.05, 0.9, "charge_move_deadzone")
	_check_range(errors, level_up_up_threshold, 0.1, 1.0, "level_up_up_threshold")

	_check_range(errors, float(fan_fire_shots), 2.0, 5.0, "fan_fire_shots")
	_check_range(errors, fan_fire_spread_deg, 10.0, 60.0, "fan_fire_spread_deg")
	_check_range(errors, fan_fire_cast_sec, 0.1, 0.5, "fan_fire_cast_sec")

	_check_range(errors, float(ring_barrage_shots), 4.0, 12.0, "ring_barrage_shots")
	_check_range(errors, ring_barrage_range_px, 150.0, 500.0, "ring_barrage_range_px")
	_check_range(errors, ring_barrage_cast_sec, 0.2, 0.6, "ring_barrage_cast_sec")

	_check_range(errors, blink_strike_distance_px, 120.0, 320.0, "blink_strike_distance_px")
	_check_range(errors, blink_strike_duration_sec, 2.0, 4.0, "blink_strike_duration_sec")
	_check_range(errors, float(blink_strike_hits), 2.0, 6.0, "blink_strike_hits")
	_check_range(errors, blink_strike_stop_px, 10.0, 80.0, "blink_strike_stop_px")
	_check_range(errors, blink_strike_dash_sec, 0.05, 0.5, "blink_strike_dash_sec")
	_check_range(errors, blink_flash_side_offset_px, 20.0, 120.0, "blink_flash_side_offset_px")
	_check_range(errors, blink_flash_up_offset_px, 20.0, 140.0, "blink_flash_up_offset_px")

	_check_range(errors, overload_duration_sec, 3.0, 8.0, "overload_duration_sec")
	_check_range(errors, overload_wave_interval_sec, 0.2, 1.0, "overload_wave_interval_sec")
	_check_range(errors, overload_wave_range_px, 100.0, 900.0, "overload_wave_range_px")
	_check_range(errors, overload_wave_hit_radius_px, 10.0, 80.0, "overload_wave_hit_radius_px")

	_check_range(errors, coop_cannon_duration_sec, 2.0, 5.0, "coop_cannon_duration_sec")
	_check_range(errors, coop_cannon_tick_sec, 0.5, 2.0, "coop_cannon_tick_sec")
	_check_range(errors, coop_charge_hold_sec, 0.5, 2.0, "coop_charge_hold_sec")

	_check_range(errors, skill_damage_mult, 0.5, 2.0, "skill_damage_mult")
	_check_range(errors, skill_seq_threshold, 0.2, 1.0, "skill_seq_threshold")
	_check_range(errors, skill_seq_window_sec, 0.05, 0.5, "skill_seq_window_sec")
	_check_range(errors, skill_seq_buffer_sec, 0.5, 2.0, "skill_seq_buffer_sec")
	return errors


func _check_range(errors: Array[String], value: float, lo: float, hi: float,
		field: String) -> void:
	if value < lo or value > hi:
		errors.append("%s must be in [%s, %s] (got %s)" % [field, lo, hi, value])
