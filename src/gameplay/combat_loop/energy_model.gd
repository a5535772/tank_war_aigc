class_name EnergyModel
extends RefCounted

## Pure energy-bar state machine for one player (Combat Loop v2 / LOOP-01).
##
## Tracks a normalized 0.0-1.0 bar through three phases:
##   FILLING  — accumulating charge / Duang bonuses (not full)
##   HOLDING  — full; a fixed hold window counts down (GDD §3.1)
##   DECAYING — hold expired: one-time drop to (1 - first_drop_ratio), then the
##              bar bleeds at decay_rate_per_sec until empty or refilled
##
## It is fully delta-driven (pause = simply do not tick; hit-stop = scaled
## delta), owns no scene nodes, and reads every number from a CombatLoopConfig.
##
## Level authority stays in PowerupDirector.star_level (GDD §3.5): try_level_up()
## takes the caller's current level and returns the new one, consuming the bar on
## success. This keeps the model free of duplicate level state.

enum Phase { FILLING, HOLDING, DECAYING }

## Tolerance so accumulated float error still registers as "full".
const _EPS := 1e-6

var _config: CombatLoopConfig
## Normalized 0.0-1.0.
var _energy: float = 0.0
var _phase: int = Phase.FILLING
## Seconds left in the HOLDING window (0 outside HOLDING).
var _hold_remaining: float = 0.0


func _init(config: CombatLoopConfig = null) -> void:
	_config = config if config != null else CombatLoopConfig.new()


## Swap the tuning source (production: ConfigCatalog; tests: a custom config).
func set_config(config: CombatLoopConfig) -> void:
	if config != null:
		_config = config


func get_config() -> CombatLoopConfig:
	return _config


# --- Queries -----------------------------------------------------------------

## Normalized energy in [0.0, 1.0].
func get_energy() -> float:
	return _energy


## Energy in percent for the HUD ([0.0, 100.0]).
func get_energy_percent() -> float:
	return _energy * 100.0


func get_phase() -> int:
	return _phase


func is_full() -> bool:
	return _phase == Phase.HOLDING


func is_holding() -> bool:
	return _phase == Phase.HOLDING


func is_decaying() -> bool:
	return _phase == Phase.DECAYING


## Seconds left in the HOLDING window (0 when not holding).
func get_hold_remaining() -> float:
	return _hold_remaining


# --- Mutation ----------------------------------------------------------------

## Advance the bar by [delta] seconds. [charging_active] is true only while the
## player holds the charge key AND is stationary (the caller checks velocity
## against charge_stationary_speed_px).
func tick(delta: float, charging_active: bool = false) -> void:
	if delta <= 0.0:
		return
	if _phase == Phase.HOLDING:
		# Full: charging never extends the window (only ⭐ refreshes it).
		_hold_remaining = maxf(0.0, _hold_remaining - delta)
		if _hold_remaining <= 0.0:
			_drop_to_decay()
		return
	if _phase == Phase.DECAYING:
		_energy -= _percent_to_norm(_config.decay_rate_per_sec) * delta
	if charging_active:
		_energy += _percent_to_norm(_config.charge_rate_per_sec) * delta
	_resolve_saturation()


## Successful Duang parry: +duang_bonus_percent. No-op while already full
## (only a ⭐ pickup refreshes an active hold window).
func on_duang_success() -> void:
	if _phase == Phase.HOLDING:
		return
	_energy += _percent_to_norm(_config.duang_bonus_percent)
	_resolve_saturation()


## ⭐ pickup: fill to 100% and (re)start the hold window, even when already full.
func on_star_pickup() -> void:
	_energy = 1.0
	_phase = Phase.HOLDING
	_hold_remaining = _config.full_hold_sec


## Manual level-up. Consumes the bar and returns current_level + 1 when the badge
## is full and below max_level; otherwise returns current_level unchanged (energy
## is preserved, e.g. LV3 input is inert per AC-7).
func try_level_up(current_level: int) -> int:
	if is_full() and current_level < _config.max_level:
		reset()
		return current_level + 1
	return current_level


## Clear to LV-start state: empty bar, FILLING, no hold window (AC-9 death /
## level change). Level itself is reset by the caller (PowerupDirector).
func reset() -> void:
	_energy = 0.0
	_phase = Phase.FILLING
	_hold_remaining = 0.0


# --- Internals ---------------------------------------------------------------

func _percent_to_norm(percent_per_sec: float) -> float:
	return percent_per_sec / 100.0


## Apply the full/empty transitions after an add/decay changed [_energy].
func _resolve_saturation() -> void:
	if _energy >= 1.0 - _EPS:
		_energy = 1.0
		_phase = Phase.HOLDING
		_hold_remaining = _config.full_hold_sec
	elif _energy <= 0.0:
		_energy = 0.0
		_phase = Phase.FILLING


## Hold window expired: one-time drop to (1 - first_drop_ratio), start decaying.
func _drop_to_decay() -> void:
	_energy = clampf(1.0 - _config.first_drop_ratio, 0.0, 1.0)
	_hold_remaining = 0.0
	_phase = Phase.DECAYING if _energy > 0.0 else Phase.FILLING
