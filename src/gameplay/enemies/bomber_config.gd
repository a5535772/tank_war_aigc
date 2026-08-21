class_name BomberConfig
extends BaseConfig

## Tuning for the Bomber (自爆冲撞车) — vertical-slice third enemy.
##
## A fast, gunless melee enemy that charges the player and explodes on contact
## or when destroyed. It carries an ExplosiveComponent (reusing the explosions
## config), so it chains with barrels and other bombers. See
## design/gdd/bomber-enemy.md.

@export var max_health: int = 30
## Chase speed in px/s (faster than EnemyTank 180, slower than the player).
@export var move_speed: float = 260.0
## Acceleration toward target velocity in px/s^2.
@export var acceleration: float = 900.0
## Chassis turn lerp rate (higher = snappier heading changes).
@export var body_turn_rate: float = 6.0
## Collision / contact radius in px.
@export var body_radius: float = 22.0
## Within this distance the body pulses red as a charge warning.
@export var warn_distance: float = 280.0

# --- Wall-slide steering (AI follow-up) ------------------------------------
# The bomber charges straight at the player; without any steering it parks
# against a wall/cover on the far side of the player and never reaches them.
# Instead of pathfinding (overkill for 6 rectangular cover pieces), it does a
# reckless "hug the wall" slide: when it bumps a non-player body, it turns a
# fixed angle and slides along, flipping sides if it stays stuck long enough.
## Radians to deflect from the player-facing heading when sliding along a wall.
@export var wall_slide_turn_angle: float = 0.7
## How often (seconds) the slide heading is re-deflected while pressed to a wall.
@export var wall_slide_turn_interval: float = 0.25
## Seconds pressed against a wall before flipping to the other slide direction.
@export var wall_stuck_flip_time: float = 1.2


func validate() -> Array[String]:
	var errors: Array[String] = []
	if max_health < 1:
		errors.append("max_health must be >= 1")
	if move_speed <= 0.0:
		errors.append("move_speed must be > 0")
	if acceleration <= 0.0:
		errors.append("acceleration must be > 0")
	if body_turn_rate <= 0.0:
		errors.append("body_turn_rate must be > 0")
	if body_radius <= 0.0:
		errors.append("body_radius must be > 0")
	if warn_distance <= 0.0:
		errors.append("warn_distance must be > 0")
	if wall_slide_turn_angle <= 0.0:
		errors.append("wall_slide_turn_angle must be > 0")
	if wall_slide_turn_interval <= 0.0:
		errors.append("wall_slide_turn_interval must be > 0")
	if wall_stuck_flip_time <= 0.0:
		errors.append("wall_stuck_flip_time must be > 0")
	return errors
