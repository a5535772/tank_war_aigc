class_name MainGunConfig
extends BaseConfig

## Player main-gun tuning (Primary Weapon #2).
##
## Carries the validated vertical-slice feel values into data-driven config.
## The main gun is the constant-pressure baseline: 6-round magazine that
## regenerates, short fire cooldown, fast straight bullets.

## Ranges below drive the F1 panel sliders and its clamping.
@export_range(1, 30, 1) var ammo_max: int = 6
## Rounds regenerated per second.
@export_range(0.1, 10.0, 0.05) var ammo_regen_per_sec: float = 1.4
@export_range(0.0, 1.0, 0.01) var fire_cooldown: float = 0.16
@export var bullet_speed: float = 950.0
@export var bullet_damage: float = 18.0
@export var bullet_lifetime: float = 1.6
@export var muzzle_offset: float = 30.0
## Inherited tangential velocity from the shooter (0.3 from the prototype).
@export var inherit_velocity_ratio: float = 0.3
## Weapon type id stamped on DamageEvent (0 = main gun).
@export var weapon_type: int = 0
## Feedback profile stamped on DamageEvent (0 = standard; laser is 4).
@export var feedback_profile: int = 0


func validate() -> Array[String]:
	var errors: Array[String] = []
	if ammo_max < 1:
		errors.append("ammo_max must be >= 1")
	if ammo_regen_per_sec <= 0.0:
		errors.append("ammo_regen_per_sec must be > 0")
	if fire_cooldown < 0.0:
		errors.append("fire_cooldown must be >= 0")
	if bullet_speed <= 0.0:
		errors.append("bullet_speed must be > 0")
	if bullet_damage < 0.0:
		errors.append("bullet_damage must be >= 0")
	return errors
