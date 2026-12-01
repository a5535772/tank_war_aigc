class_name CombatLoop
extends Node

## Per-player Combat Loop v2 driver (GDD §3.1 / §3.5, LOOP-01).
##
## Owns one EnergyModel, samples the player's input + velocity each physics
## tick, mediates the MANUAL level-up into PowerupDirector.star_level (the
## single multiplier source), and emits HUD state. It keeps no level state of
## its own: get_level() reads PowerupDirector, so the F-1 multiplier table and
## the LV badge can never disagree.
##
## Timing is delta-driven: pause simply stops the physics tick, hit-stop's
## time_scale slows the delta, and the world FREEZE (a separate pickup clock)
## has no influence on charging.
##
## Skills and their action locks land in LOOP-02..04; this phase owns charge,
## the 5s hold / decay lifecycle, the manual level-up (with its invulnerability
## window), death, and level change.

## Emitted every tick and on discrete energy events so the graybox HUD can
## mirror the bar without polling. [level] is the authoritative star level.
signal energy_changed(percent: float, level: int, phase: int)
## Emitted when a level-up starts; Arena grants the invulnerability window for
## this duration (GDD §3.1: 0.6s action, invulnerable, uninterruptible).
signal level_up_started(duration_sec: float)
## Emitted when the level-up action lock expires.
signal level_up_finished(new_level: int)

## Invulnerability source used by Arena for the level-up window (ADR-0017
## source-based API, so it coexists with powerup shields / duang).
const SOURCE_LEVEL_UP_INVULN := &"combat_levelup"

var _config: CombatLoopConfig
var _energy: EnergyModel
var _tank: Node2D = null
var _player_slot: int = 0
## Seconds left in the level-up action lock (0 = free to act).
var _action_lock_remaining: float = 0.0
## Previous tick's W/up state, for the press edge of the level-up combo.
var _up_held_prev: bool = false
var _charging: bool = false


func _init() -> void:
	_config = CombatLoopConfig.new()
	_energy = EnergyModel.new(_config)


func _physics_process(delta: float) -> void:
	# No bound tank (unit tests / pre-spawn): keep the bar idling.
	if _tank == null or not is_instance_valid(_tank):
		update(delta, false, Vector2.ZERO, 0.0)
		return
	var frame: PlayerInputFrame = InputReader.get_frame(_player_slot)
	var charge_btn: ButtonState = frame.buttons.get(InputReader.ACT_COMBAT_CHARGE)
	var charge_held: bool = charge_btn != null and charge_btn.pressed
	var speed: float = 0.0
	if _tank is CharacterBody2D:
		speed = (_tank as CharacterBody2D).velocity.length()
	update(delta, charge_held, frame.move, speed)


# --- Wiring / config ---------------------------------------------------------

## Bind the player's Tank (velocity source) and slot (input frame + drop ids).
func bind_player(tank: Node2D, player_slot: int = 0) -> void:
	_tank = tank
	_player_slot = player_slot


func set_config(config: CombatLoopConfig) -> void:
	if config == null:
		return
	_config = config
	_energy.set_config(config)


## Test seam alias (consistent with the other test_ seams).
func test_set_config(config: CombatLoopConfig) -> void:
	set_config(config)


func get_config() -> CombatLoopConfig:
	return _config


func get_energy_model() -> EnergyModel:
	return _energy


# --- Queries -----------------------------------------------------------------

func get_energy() -> float:
	return _energy.get_energy()


func get_energy_percent() -> float:
	return _energy.get_energy_percent()


func get_phase() -> int:
	return _energy.get_phase()


## Authoritative LV (GDD §3.5: PowerupDirector.star_level is the only source).
func get_level() -> int:
	return PowerupDirector.get_star_level()


func is_full() -> bool:
	return _energy.is_full()


func is_charging() -> bool:
	return _charging


func is_action_locked() -> bool:
	return _action_lock_remaining > 0.0


## True while the tank must ignore movement / fire / Duang input: charging or
## inside the level-up action lock (GDD §3.1: 不能移动/射击/Duang). Tank,
## MainWeapon and DuangParryComponent query this each tick.
func is_input_suppressed() -> bool:
	return _charging or is_action_locked()


func get_action_lock_remaining() -> float:
	return _action_lock_remaining


# --- Per-tick driver ---------------------------------------------------------

## Advance one tick. [charge_held] is the raw Q/LB state; [move_input] the WASD
## / stick vector; [speed] the tank's current velocity magnitude (px/s).
##
## Order matters (edge case 4): the bar is settled first (charge / hold / decay),
## THEN the level-up input is judged, so a refill landing on the same tick as
## the combo can level up immediately.
func update(delta: float, charge_held: bool, move_input: Vector2, speed: float) -> void:
	if delta <= 0.0:
		return
	_tick_action_lock(delta)

	var up_held: bool = move_input.y <= -_config.level_up_up_threshold
	var up_edge: bool = up_held and not _up_held_prev
	_up_held_prev = up_held

	# Start charging requires being stationary; once charging, holding the key
	# LATCHES it — movement input is ignored (Tank suppresses it), so the player
	# cannot walk while charging. A strong external displacement (knockback)
	# breaks the charge because the tank is no longer stationary.
	var stationary: bool = move_input.length() <= _config.charge_move_deadzone \
		and speed <= _config.charge_stationary_speed_px
	if _charging:
		_charging = charge_held and speed <= _config.charge_stationary_speed_px \
			and not is_action_locked()
	else:
		_charging = charge_held and stationary and not is_action_locked()
	_energy.tick(delta, _charging)

	if up_edge and charge_held and not is_action_locked():
		try_level_up()
	_emit_state()


## Manual level-up (GDD §3.1). Requires a full bar, LV < max_level, and no
## running action lock. Consumes the bar and moves PowerupDirector's level;
## returns true when the level actually rose.
func try_level_up() -> bool:
	if is_action_locked():
		return false
	var level: int = PowerupDirector.get_star_level()
	if not _energy.is_full() or level >= _config.max_level:
		return false
	var new_level: int = _energy.try_level_up(level)
	if new_level == level:
		return false
	PowerupDirector.set_star_level(new_level)
	_action_lock_remaining = _config.level_up_action_sec
	level_up_started.emit(_config.level_up_action_sec)
	_emit_state()
	return true


# --- Energy sources ----------------------------------------------------------

## Successful Duang parry: +duang_bonus_percent (GDD §3.1). Ignored while the
## level-up action lock runs (the player cannot parry then).
func notify_duang_success() -> void:
	if is_action_locked():
		return
	_energy.on_duang_success()
	_emit_state()


## ⭐ pickup: fill to 100% and (re)start the 5s hold, at any level including
## LV3 (edge cases 1 / 18).
func notify_star_pickup() -> void:
	_energy.on_star_pickup()
	_emit_state()


# --- Lifecycle ---------------------------------------------------------------

## Player death (GDD §3.1): LV0 + energy 0, running actions cancelled.
func on_death() -> void:
	_reset_round()


## Level change (GDD §3.1): every level starts at LV0 with an empty bar.
func reset_for_level() -> void:
	_reset_round()


func _reset_round() -> void:
	_action_lock_remaining = 0.0
	_up_held_prev = false
	_charging = false
	_energy.reset()
	PowerupDirector.reset_star_level()
	_emit_state()


## Test seam: clear local state without touching PowerupDirector (the isolated
## harness resets the autoload separately).
func _test_reset() -> void:
	_action_lock_remaining = 0.0
	_up_held_prev = false
	_charging = false
	_energy.reset()


# --- Internals ---------------------------------------------------------------

func _tick_action_lock(delta: float) -> void:
	if _action_lock_remaining <= 0.0:
		return
	_action_lock_remaining = maxf(0.0, _action_lock_remaining - delta)
	if _action_lock_remaining <= 0.0:
		level_up_finished.emit(PowerupDirector.get_star_level())


func _emit_state() -> void:
	energy_changed.emit(
		_energy.get_energy_percent(), PowerupDirector.get_star_level(), _energy.get_phase())
