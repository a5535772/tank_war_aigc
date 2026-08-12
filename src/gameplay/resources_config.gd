class_name ResourcesConfig
extends BaseConfig

## Tunables for the Resources autoload (Resources #13 / ADR-0010).
##
## All energy economy values are data-driven. Naming matches the GDD tuning
## table so designers can trace config <-> formula without reading code.

# --- Caps / starting ---
@export var base_energy_cap: int = 100
@export var max_energy_overflow: int = 150
@export var starting_energy: int = 20
@export var minimum_energy_after_decay: int = 0

# --- Kill / hit base rewards (CR-1, highest priority of a set wins) ---
@export var energy_duang_parry_reward: int = 70
@export var energy_duang_extra_reflect_bonus: int = 10
@export var energy_duang_max_reward_per_action: int = 100
@export var energy_ram_kill_reward: int = 30
@export var energy_chain_explosion_bonus: int = 5
@export var energy_close_range_kill_reward: int = 20
@export var energy_weakpoint_kill_reward: int = 20
@export var energy_normal_kill_reward: int = 10
@export var energy_weakpoint_hit_reward: int = 5
@export var energy_normal_damage_reward: int = 1

# --- Ability costs (CR-4) ---
@export var duang_energy_cost: int = 30
@export var charged_weapon_full_cost: int = 100

# --- Combo (CR-2) ---
@export var combo_window_ms: int = 2500
@export var combo_2_multiplier: float = 1.2
@export var combo_3_multiplier: float = 1.5
@export var combo_4plus_multiplier: float = 2.0

# --- Decay (CR-3 / CR-5) ---
@export var out_of_combat_timeout_ms: int = 6000
@export var energy_decay_rate_per_sec: float = 0.08
@export var overflow_decay_per_sec: int = 20

# --- Cooldowns / thresholds ---
@export var weakpoint_reward_cooldown_ms: int = 2000
@export var close_range_threshold_px: float = 150.0
@export var assist_energy_ratio: float = 0.3
@export var upgrade_energy_bonus_mult: float = 1.0


func validate() -> Array[String]:
	var errors: Array[String] = []
	if base_energy_cap < 1:
		errors.append("base_energy_cap must be >= 1")
	if max_energy_overflow < base_energy_cap:
		errors.append("max_energy_overflow must be >= base_energy_cap")
	if charged_weapon_full_cost < base_energy_cap or charged_weapon_full_cost > max_energy_overflow:
		errors.append("charged_weapon_full_cost must be within [base_cap, max_overflow] (full-charge model)")
	if energy_decay_rate_per_sec < 0.0 or energy_decay_rate_per_sec > 1.0:
		errors.append("energy_decay_rate_per_sec must be in [0,1]")
	return errors


## Combo multiplier for a 1-based combo count (1 -> 1.0, 2 -> 1.2, ...).
func combo_multiplier_for(combo_count: int) -> float:
	match combo_count:
		1: return 1.0
		2: return combo_2_multiplier
		3: return combo_3_multiplier
		_: return combo_4plus_multiplier if combo_count >= 4 else 1.0
