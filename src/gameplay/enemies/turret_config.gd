class_name TurretConfig
extends BaseConfig

## Red turret enemy tuning (vertical-slice baseline enemy).
##
## A stationary turret that tracks the player slowly and fires parriable red
## rounds on a timer. Values carry the prototype's ENEMY_* constants.

@export var max_health: int = 40
@export var fire_interval: float = 1.9
@export var bullet_speed: float = 340.0
@export var bullet_damage: float = 14.0
@export var bullet_radius: float = 4.0
@export var bullet_lifetime: float = 3.0
@export var aim_rate: float = 1.6
@export var body_radius: float = 24.0
## Whether this turret's shots can be Duang-parried (red = yes; purple heavy = no).
@export var shots_parriable: bool = true


func validate() -> Array[String]:
	var errors: Array[String] = []
	if max_health < 1:
		errors.append("max_health must be >= 1")
	if fire_interval <= 0.0:
		errors.append("fire_interval must be > 0")
	if bullet_speed <= 0.0:
		errors.append("bullet_speed must be > 0")
	if bullet_damage < 0.0:
		errors.append("bullet_damage must be >= 0")
	return errors
