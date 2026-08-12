class_name DuangConfig
extends BaseConfig

## Tunables for the Armor Counter / Duang parry (System #4 / ADR-0012).
##
## Carries the validated vertical-slice feel values into data-driven config.
## The component reads ALL gameplay numbers from here — nothing is hardcoded.
## Naming matches the GDD tuning table so designers can trace config <-> formula.

# --- Window / detection ---
## Active parry window in milliseconds (GDD PARRY_WINDOW, default 0.22s).
@export var parry_window_ms: int = 220
## Parry circle radius in px (GDD PARRY_RADIUS, default 78px).
@export var parry_radius_px: float = 78.0
## Cooldown after a success or whiff in ms (GDD PARRY_COOLDOWN, default 0.45s).
@export var parry_cooldown_ms: int = 450

# --- Economy ---
## Free stock recharge time in seconds (GDD FREE_STOCK_RECHARGE, default 5s).
@export var free_stock_recharge_sec: float = 5.0
## Energy cost for a paid parry when no free stock remains (GDD PARRY_COST).
@export var parry_cost: int = 30
## Energy reward for the first reflected bullet (GDD PARRY_REWARD).
@export var parry_reward: int = 70
## Extra energy per additional reflected bullet in the same press.
@export var per_extra_reflect_bonus: int = 10
## Cap on the energy granted by a single Duang press (GDD MAX_PARRY_REWARD).
@export var max_reward_per_action: int = 100

# --- Reflect bullet behavior (GDD D.4) ---
## Reflected bullet absolute speed (vertical-slice: BULLET_SPEED * 1.9 = 1805).
@export var reflect_speed: float = 1805.0
## Reflected bullet absolute damage (vertical-slice: BULLET_DMG * 2.5 = 45).
@export var reflect_damage: float = 45.0

# --- Feedback ---
## Source-"duang" invincibility granted on success in ms (GDD 0.3s).
@export var invincibility_ms: int = 300
## FULL_FREEZE hit-stop duration on success in ms (GDD HIT_STOP, 85ms).
@export var hitstop_ms: int = 85

# --- Knockback ring (GDD D.5) ---
## Radius within which enemies are knocked back (px).
@export var knockback_ring_radius_px: float = 140.4
## Maximum knockback impulse for an enemy at the center.
@export var max_knockback: float = 420.0
## Linear falloff coefficient (edge retains (1 - falloff) of max).
@export var knockback_falloff: float = 0.8
## Knockback force application duration in ms.
@export var knockback_duration_ms: int = 150

# --- NO_ENERGY feedback debounce (GDD H.4) ---
## Minimum ms between repeated "no energy" feedback.
@export var no_energy_debounce_ms: int = 500
## Volume scaling for consecutive rejections within the debounce window.
@export var no_energy_volumes: Array[float] = [1.0, 0.5, 0.15]


func validate() -> Array[String]:
	var errors: Array[String] = []
	if parry_window_ms < 1:
		errors.append("parry_window_ms must be >= 1")
	if parry_radius_px <= 0.0:
		errors.append("parry_radius_px must be > 0")
	if parry_cooldown_ms < 0:
		errors.append("parry_cooldown_ms must be >= 0")
	if free_stock_recharge_sec <= 0.0:
		errors.append("free_stock_recharge_sec must be > 0 (guards D.1 divide-by-zero)")
	if parry_cost < 0:
		errors.append("parry_cost must be >= 0")
	if parry_reward < 0:
		errors.append("parry_reward must be >= 0")
	if per_extra_reflect_bonus < 0:
		errors.append("per_extra_reflect_bonus must be >= 0")
	if max_reward_per_action < parry_reward:
		errors.append("max_reward_per_action must be >= parry_reward")
	if reflect_speed <= 0.0:
		errors.append("reflect_speed must be > 0")
	if reflect_damage <= 0.0:
		errors.append("reflect_damage must be > 0")
	if invincibility_ms < 0:
		errors.append("invincibility_ms must be >= 0")
	if hitstop_ms < 0:
		errors.append("hitstop_ms must be >= 0")
	if knockback_ring_radius_px <= 0.0:
		errors.append("knockback_ring_radius_px must be > 0")
	if max_knockback < 0.0:
		errors.append("max_knockback must be >= 0")
	if no_energy_debounce_ms < 0:
		errors.append("no_energy_debounce_ms must be >= 0")
	if no_energy_volumes.is_empty():
		errors.append("no_energy_volumes must not be empty (H.4: never fully silent)")
	return errors
