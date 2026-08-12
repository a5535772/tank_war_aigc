class_name ChargedWeaponConfig
extends BaseConfig

## Tunables for the Charged Weapon / Laser (System #3 / ADR-0011).
##
## Carries every GDD tuning knob into data-driven config. The
## LaserWeaponComponent reads ALL gameplay numbers from here — nothing hardcoded.
## Naming matches the GDD §Tuning Knobs table so designers can trace config <-> doc.

# --- Beam geometry ---
## Maximum beam length in px when no wall occludes (GDD LASER_MAX_RANGE).
@export var laser_max_range: float = 1500.0
## Beam diameter in px (GDD LASER_WIDTH). Capsule radius = width/2 = 13px.
@export var laser_width: float = 26.0
## Muzzle offset from the tank center along the aim direction in px.
@export var muzzle_offset: float = 34.0

# --- Damage ---
## Per-enemy beam DIRECT damage (GDD BEAM_DMG, default 65).
@export var laser_beam_damage: int = 65
## Endpoint explosion center damage (GDD ENDPOINT_DMG, default 50).
@export var laser_endpoint_damage: int = 50
## Endpoint explosion radius in px (GDD ENDPOINT_RADIUS, default 200).
@export var laser_endpoint_radius: float = 200.0

# --- Economy ---
## Energy required to fire (GDD LASER_FIRE_COST, default 100 — full-charge exclusive).
@export var laser_fire_cost: int = 100

# --- Visual timing (counted in physics frames at 60Hz) ---
## Visual beam lifetime in seconds (GDD laser_beam_visual_duration, 0.22s).
@export var laser_beam_visual_duration: float = 0.22
## Beam fade-in duration in seconds (GDD laser_fade_in_duration, 0.15s).
@export var laser_fade_in_duration: float = 0.15

# --- Edge cases ---
## Beam length below which the muzzle is considered against a wall (px).
## No enemy/barrel/projectile query and no endpoint explosion in this case.
@export var laser_muzzle_wall_threshold_px: float = 4.0

# --- VFX soft cap ---
## Max enemies that get hit VFX/audio; all still take full damage.
@export var laser_max_vfx_targets: int = 12


func validate() -> Array[String]:
	var errors: Array[String] = []
	if laser_max_range <= 0.0:
		errors.append("laser_max_range must be > 0")
	if laser_width <= 0.0:
		errors.append("laser_width must be > 0")
	if muzzle_offset < 0.0:
		errors.append("muzzle_offset must be >= 0")
	if laser_beam_damage < 0:
		errors.append("laser_beam_damage must be >= 0")
	if laser_endpoint_damage < 0:
		errors.append("laser_endpoint_damage must be >= 0")
	if laser_endpoint_radius <= 0.0:
		errors.append("laser_endpoint_radius must be > 0")
	if laser_fire_cost <= 0:
		errors.append("laser_fire_cost must be > 0 (full-charge exclusive model)")
	if laser_beam_visual_duration < 0.0:
		errors.append("laser_beam_visual_duration must be >= 0")
	if laser_fade_in_duration < 0.0:
		errors.append("laser_fade_in_duration must be >= 0")
	if laser_muzzle_wall_threshold_px < 0.0:
		errors.append("laser_muzzle_wall_threshold_px must be >= 0")
	if laser_max_vfx_targets < 0:
		errors.append("laser_max_vfx_targets must be >= 0")
	return errors
