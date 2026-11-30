class_name PickupConfig
extends BaseConfig

## Data-driven config for arcade power-ups / pickups (#6 Upgrades + #14 Loot,
## one closed loop — see design/gdd/powerups.md). All tuning lives in
## config/pickups.tres; production code reads through ConfigCatalog / injection.
##
## M2 story 1 scope: schema + validate(). Field names mirror the GDD tuning
## table for designer traceability.

## Pickup kinds. CHARM/TRAP/HEAL are reserved for the second batch and must
## not drop in the MVP.
enum PickupKind { STAR, SHIELD, AIRSTRIKE, FREEZE, CHARM, TRAP, HEAL }

## Star-multiplier axes (F-1). Each axis stores one multiplier per star level
## in a Vector4 (x=Lv0 … w=Lv3).
enum Axis {
	BULLET_DAMAGE,
	FIRE_COOLDOWN,
	AMMO_REGEN_PER_SEC,
	BULLET_SPEED,
	LASER_BEAM_DAMAGE,
	ENERGY_GAIN,
}

# --- Star growth (F-1) ---
## Maximum star level (levels are 0..max). Vector4 tables hold levels 0..3, so
## max must stay <= 3. Safe range: 1-3.
@export var max_star_level: int = 3
## Main-gun damage multipliers per level. 2026-11-30 table: base 18 -> 20 / 24 / 30.
@export var mult_bullet_damage: Vector4 = Vector4(1.00, 1.111111, 1.333333, 1.666667)
## Main-gun fire-interval multipliers (multiplies the cooldown; <1 = faster).
## 2026-11-30 table: base 0.50 s -> 0.45 / 0.40 / 0.35.
## Every component MUST be > 0 or fire rate becomes infinite.
@export var mult_fire_cooldown: Vector4 = Vector4(1.00, 0.90, 0.80, 0.70)
## Main-gun ammo-regen-rate multipliers. Flat by design (2026-11-30): the
## magazine never empties, so star scaling here would be invisible.
@export var mult_ammo_regen_per_sec: Vector4 = Vector4(1.00, 1.00, 1.00, 1.00)
## Main-gun bullet-speed multipliers. 2026-11-30 table: base 950 -> 1000 / 1050 / 1100.
@export var mult_bullet_speed: Vector4 = Vector4(1.00, 1.052632, 1.105263, 1.157895)
## Charged-laser beam-damage multipliers.
@export var mult_laser_beam_damage: Vector4 = Vector4(1.00, 1.15, 1.30, 1.45)
## Energy-gain multipliers (applies to ALL energy sources, F-1).
@export var mult_energy_gain: Vector4 = Vector4(1.00, 1.10, 1.20, 1.30)

# --- Star side effects / penalties ---
## Star levels lost on player death (rule 10). Safe range: 0-2.
@export var star_death_penalty_levels: int = 1
## Lv2+ star-shell mini-blast radius in px (F-2). Story 8.
@export var star_shell_blast_radius: float = 70.0
## Radius within which a star-shell mini-blast directly triggers barrels
## (0.5r inner ring, F-2). Must be <= star_shell_blast_radius. Story 8.
@export var star_shell_barrel_trigger_radius: float = 35.0
## Shield seconds granted when picking up STAR at max level (rule 11), using
## the independent source `powerup_star_cap`.
@export var star_cap_shield_sec: float = 3.0

# --- Instant power-up durations / magnitudes ---
## SHIELD invulnerability seconds (rule 14). Story 5.
@export var shield_duration_sec: float = 6.0
## AIRSTRIKE damage to elites/bosses; normal enemies are always executed
## (rule 15). Story 6.
@export var airstrike_heavy_damage: float = 50.0
## FREEZE world-freeze seconds (rule 16).
@export var freeze_duration_sec: float = 5.0

# --- Pickup entity lifetime (story 3) ---
## Seconds a pickup stays on the battlefield before expiring.
@export var lifetime_sec: float = 10.0
## Seconds before expiry during which the pickup blinks. Must be < lifetime.
@export var blink_before_expiry_sec: float = 3.0

# --- Drop sources & loot table (rule 17-18, F-3) ---
## Per-barrel detonation drop chance.
@export var drop_chance_barrel: float = 0.10
## Per-normal-enemy death drop chance (airstrike kills are filtered upstream).
@export var drop_chance_normal_enemy: float = 0.05
## Elite enemy guaranteed-drop chance (M3 source; no elites in the MVP).
@export var drop_chance_elite: float = 1.0
## Max pickups one explosion chain (same action_id) may produce.
@export var max_drops_per_chain: int = 2
## Loot-table weights (sum must be > 0).
@export var weight_star: int = 38
@export var weight_shield: int = 25
@export var weight_airstrike: int = 15
@export var weight_freeze: int = 22
## Scripted wave-clear drops: Vector2i(level_index, wave_index) -> PickupKind.
## Matching waves skip the weight roll (rule 17).
@export var wave_drop_overrides: Dictionary = {
	Vector2i(1, 1): PickupKind.STAR,
	Vector2i(3, 2): PickupKind.AIRSTRIKE,
}
## Min px between a wave-clear pickup and the player (anti face-drop).
@export var pickup_spawn_clear_px: float = 200.0
## Radius of the center disk (around the arena center) that wave-clear pickups
## are rejection-sampled inside (rule 18: "center of the field, jittered").
## Must be >= pickup_spawn_clear_px (otherwise no candidate can ever pass and
## every wave drop falls back to the exact center).
@export var wave_spawn_center_radius_px: float = 300.0
## Soft cap on simultaneously alive pickups; oldest is evicted past it.
@export var max_pickups_alive: int = 8


func validate() -> Array[String]:
	var errors: Array[String] = []

	# --- Star table ---
	if max_star_level < 1 or max_star_level > 3:
		errors.append("max_star_level must be in [1, 3] (Vector4 tables hold levels 0..3)")
	_check_positive_vector(errors, mult_bullet_damage, "mult_bullet_damage")
	_check_positive_vector(errors, mult_fire_cooldown, "mult_fire_cooldown")
	_check_positive_vector(errors, mult_ammo_regen_per_sec, "mult_ammo_regen_per_sec")
	_check_positive_vector(errors, mult_bullet_speed, "mult_bullet_speed")
	_check_positive_vector(errors, mult_laser_beam_damage, "mult_laser_beam_damage")
	_check_positive_vector(errors, mult_energy_gain, "mult_energy_gain")
	if star_death_penalty_levels < 0:
		errors.append("star_death_penalty_levels must be >= 0")
	if star_shell_blast_radius < 0.0:
		errors.append("star_shell_blast_radius must be >= 0")
	if star_shell_barrel_trigger_radius < 0.0:
		errors.append("star_shell_barrel_trigger_radius must be >= 0")
	if star_shell_barrel_trigger_radius > star_shell_blast_radius:
		errors.append("star_shell_barrel_trigger_radius must be <= star_shell_blast_radius")
	if star_cap_shield_sec <= 0.0:
		errors.append("star_cap_shield_sec must be > 0")

	# --- Durations ---
	if shield_duration_sec <= 0.0:
		errors.append("shield_duration_sec must be > 0")
	if airstrike_heavy_damage < 0.0:
		errors.append("airstrike_heavy_damage must be >= 0")
	if freeze_duration_sec <= 0.0:
		errors.append("freeze_duration_sec must be > 0")
	if lifetime_sec <= 0.0:
		errors.append("lifetime_sec must be > 0")
	if blink_before_expiry_sec <= 0.0 or blink_before_expiry_sec >= lifetime_sec:
		errors.append("blink_before_expiry_sec must be in (0, lifetime_sec)")

	# --- Drop chances ---
	_check_probability(errors, drop_chance_barrel, "drop_chance_barrel")
	_check_probability(errors, drop_chance_normal_enemy, "drop_chance_normal_enemy")
	_check_probability(errors, drop_chance_elite, "drop_chance_elite")
	if max_drops_per_chain < 1:
		errors.append("max_drops_per_chain must be >= 1")

	# --- Loot weights ---
	var weight_fields := {
		"weight_star": weight_star,
		"weight_shield": weight_shield,
		"weight_airstrike": weight_airstrike,
		"weight_freeze": weight_freeze,
	}
	for field in weight_fields:
		if weight_fields[field] < 0:
			errors.append("%s must be >= 0" % field)
			break
	if weight_star + weight_shield + weight_airstrike + weight_freeze <= 0:
		errors.append("loot weight sum must be > 0 (all weights are zero)")

	# --- Wave overrides ---
	for key in wave_drop_overrides:
		if not (key is Vector2i):
			errors.append("wave_drop_overrides keys must be Vector2i(level, wave)")
			break
		var kind: int = wave_drop_overrides[key]
		if kind < 0 or kind > PickupKind.FREEZE:
			errors.append("wave_drop_overrides values must be a valid MVP PickupKind (STAR/SHIELD/AIRSTRIKE/FREEZE)")
			break

	# --- Spawn / alive limits ---
	if pickup_spawn_clear_px <= 0.0:
		errors.append("pickup_spawn_clear_px must be > 0")
	if wave_spawn_center_radius_px <= 0.0:
		errors.append("wave_spawn_center_radius_px must be > 0")
	elif wave_spawn_center_radius_px < pickup_spawn_clear_px:
		errors.append("wave_spawn_center_radius_px must be >= pickup_spawn_clear_px (no candidate could ever pass)")
	if max_pickups_alive < 1:
		errors.append("max_pickups_alive must be >= 1")

	return errors


func _check_probability(errors: Array[String], value: float, field: String) -> void:
	if value < 0.0 or value > 1.0:
		errors.append("%s must be in [0, 1]" % field)


func _check_positive_vector(errors: Array[String], v: Vector4, field: String) -> void:
	for component in [v.x, v.y, v.z, v.w]:
		if component <= 0.0:
			errors.append("%s components must all be > 0" % field)
			return
