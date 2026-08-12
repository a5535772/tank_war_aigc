class_name TankMovementConfig
extends BaseConfig

## Data-driven tank movement tuning (ADR-0009 / Tank Movement GDD #1).
##
## All gameplay numbers for movement live here, never hardcoded in Tank. The
## phase-1 values are the validated vertical-slice feel numbers (460 / 1500 /
## 1200, body turn rate 10). Drift / dash / push fields are added when those
## states land; for now Normal + Idle + Knockback use the core values.

## Top speed in px/s.
@export var max_speed: float = 460.0
## Acceleration toward target velocity in px/s^2 while input is held.
@export var acceleration: float = 1500.0
## Deceleration toward zero in px/s^2 when no input is held.
@export var brake: float = 1200.0
## Chassis visual turn rate toward its travel direction (lerp factor per second).
@export var body_turn_rate: float = 10.0
## Minimum speed (px/s) below which the chassis stops turning toward travel.
@export var body_turn_min_speed: float = 40.0
## Tank mass (kg-ish); divides external forces per ADR-0009 TR-move-006.
@export var mass: float = 1.0
## Radius used for simple arena clamping in the dev scene (px).
@export var body_radius: float = 22.0
## External force at/above which a triggers_knockback force enters Knockback.
@export var knockback_force_threshold: float = 200.0


func validate() -> Array[String]:
	var errors: Array[String] = []
	if max_speed <= 0.0:
		errors.append("max_speed must be > 0")
	if acceleration <= 0.0:
		errors.append("acceleration must be > 0")
	if brake <= 0.0:
		errors.append("brake must be > 0")
	if mass <= 0.0:
		errors.append("mass must be > 0")
	return errors
