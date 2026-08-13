class_name DamageConfig
extends BaseConfig

## Tunables for DamageableComponent2D (Damage Resolution #12 / ADR-0008).
##
## Values are data-driven per ADR-0001; damage math never hardcodes these. The
## 4-tier feedback system itself is fixed in code; only the numeric constants
## below are tunable.

## Weakpoint hits multiply damage by this (CR-3 step 5).
@export var weakpoint_multiplier: float = 2.0
## Hard clamp on final damage per hit (CR-3 step 6).
@export var max_damage_per_hit: int = 999
## Knockback force per point of final damage (raw accel; mass division owned by
## Movement.apply_external_force, TR-dam-008).
@export var knockback_per_damage: float = 20.0
## Multiplier applied to knockback force when the TARGET is a player.
@export var player_knockback_mult: float = 0.5
## Fixed push force applied while an invulnerability source is active (Tier C).
@export var invulnerable_push_force: float = 100.0
## Friendly-fire (same-player) push force magnitude.
@export var friendly_push_force: float = 100.0
## Duration (ms) of the knockback impulse passed to Movement.
@export var knockback_duration_ms: int = 100
## Per-component hit-stop merge window in ms (TR-dam-007).
@export var hitstop_merge_window_ms: int = 50
## Ram-dedup time-to-live and hard cap (TR-dam-006).
@export var ram_dedup_ttl_ms: int = 500
@export var max_ram_entries: int = 64

## Feedback profile value that marks a LASER_BEAM hit (ADR-0011 / Charged
## Weapon #3 CR-7). Such damage grants NO energy in Resources.
@export var feedback_profile_laser_beam: int = 4

## Inner ring ratio for explosion F-7 falloff (ADR-0013).
## d ≤ explosion_radius * this ⇒ full damage. Owned by Damage Resolution (#12)
## per ADR-0013; stored here as single source of truth.
@export var explosion_inner_ratio: float = 0.8


func validate() -> Array[String]:
	var errors: Array[String] = []
	if weakpoint_multiplier < 1.0:
		errors.append("weakpoint_multiplier must be >= 1.0")
	if max_damage_per_hit < 1:
		errors.append("max_damage_per_hit must be >= 1")
	if knockback_per_damage < 0.0:
		errors.append("knockback_per_damage must be >= 0")
	if player_knockback_mult < 0.0:
		errors.append("player_knockback_mult must be >= 0")
	if hitstop_merge_window_ms < 0:
		errors.append("hitstop_merge_window_ms must be >= 0")
	if ram_dedup_ttl_ms < 0:
		errors.append("ram_dedup_ttl_ms must be >= 0")
	return errors
