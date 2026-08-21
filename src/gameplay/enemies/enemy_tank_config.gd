class_name EnemyTankConfig
extends BaseConfig

## Mobile red-tank enemy tuning (wave system vertical slice).
##
## A moving Kenney red tank that patrols, detects the player within
## [detection_range] (with line-of-sight), chases and fires parriable red
## rounds. Values are tuned to feel heavier/slower than the player tank.

@export var max_health: int = 60
## Cruise speed in px/s.
@export var move_speed: float = 180.0
## Acceleration toward target velocity in px/s^2.
@export var acceleration: float = 600.0
## Chassis turn lerp rate (higher = snappier heading changes).
@export var body_turn_rate: float = 4.0

@export var fire_interval: float = 1.6
@export var bullet_speed: float = 360.0
@export var bullet_damage: float = 12.0
@export var bullet_lifetime: float = 3.0
## Turret turn lerp rate (same model as RedTurret for consistent aim feel).
@export var aim_rate: float = 2.0
@export var body_radius: float = 22.0

## Player must be within this distance (and in line-of-sight) to trigger chase.
@export var detection_range: float = 600.0
## After losing sight, wait this long before returning to patrol.
@export var lost_target_timeout: float = 2.5
## Pick a new random patrol heading on this interval.
@export var patrol_change_interval: float = 3.0

# --- Line-of-sight robustness (AI follow-up) -------------------------------
# The LOS ray also hits other enemies (they share collision layer 0x4 with
# walls), which can flicker the chase/patrol decision when a friendly crosses
# the line. These settings (a) let the ray pass through enemies, and (b)
# debounce the confirmed-LOS state so edge-of-cover flicker doesn't reset the
# lost-sight timer every other frame.
## Seconds a blocked ray must persist before LOS is considered lost.
@export var los_drop_confirmed_time: float = 0.3
## Seconds a clear ray must persist before LOS is considered regained.
@export var los_gain_confirmed_time: float = 0.1
## How many enemy bodies the LOS ray passes through before giving up (a wall
## beyond them still blocks). 0 = enemies block sight like walls (legacy).
@export var los_max_enemy_penetrations: int = 4

# --- Patrol wall-slide (AI follow-up) --------------------------------------
# A patrolling tank used to bounce off the collision normal + random jitter,
# which oscillated in concave corners. It now slides along the wall tangent
# (keeping its general heading); if it still barely moves for several frames it
# forces a large turn to escape.
## Consecutive near-stationary frames before forcing an escape turn.
@export var wall_stuck_threshold_frames: int = 30
## Displacement below this (px/frame) counts as "stuck" for the escape check.
@export var wall_stuck_min_distance: float = 4.0

## Whether this tank's shots can be Duang-parried.
@export var shots_parriable: bool = true


func validate() -> Array[String]:
	var errors: Array[String] = []
	if max_health < 1:
		errors.append("max_health must be >= 1")
	if move_speed <= 0.0:
		errors.append("move_speed must be > 0")
	if acceleration <= 0.0:
		errors.append("acceleration must be > 0")
	if fire_interval <= 0.0:
		errors.append("fire_interval must be > 0")
	if bullet_speed <= 0.0:
		errors.append("bullet_speed must be > 0")
	if bullet_damage < 0.0:
		errors.append("bullet_damage must be >= 0")
	if detection_range <= 0.0:
		errors.append("detection_range must be > 0")
	if los_drop_confirmed_time <= 0.0:
		errors.append("los_drop_confirmed_time must be > 0")
	if los_gain_confirmed_time <= 0.0:
		errors.append("los_gain_confirmed_time must be > 0")
	if los_max_enemy_penetrations < 0:
		errors.append("los_max_enemy_penetrations must be >= 0")
	if wall_stuck_threshold_frames < 1:
		errors.append("wall_stuck_threshold_frames must be >= 1")
	if wall_stuck_min_distance <= 0.0:
		errors.append("wall_stuck_min_distance must be > 0")
	return errors
