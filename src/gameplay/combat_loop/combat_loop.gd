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
## Invulnerability source for multi-frame skills (疾影 / 破军 / 合体技).
const SOURCE_BLINK_INVULN := &"combat_blink"

## Skill ids (GDD §3.3). The SKILL_ prefix keeps them distinct from other enums.
enum SkillKind {
	SKILL_FAN_FIRE,      # LV1 扇火
	SKILL_RING_BARRAGE,  # LV2 八方
	SKILL_BLINK_STRIKE,  # LV3 疾影
	SKILL_OVERLOAD,      # LV3 破军
	SKILL_COOP_CANNON,   # LV3 双人 超武神究极混元炮
}

## Minimum LV that unlocks each skill (skills stay available above this).
const SKILL_REQUIRED_LEVEL := {
	SkillKind.SKILL_FAN_FIRE: 1,
	SkillKind.SKILL_RING_BARRAGE: 2,
	SkillKind.SKILL_BLINK_STRIKE: 3,
	SkillKind.SKILL_OVERLOAD: 3,
	SkillKind.SKILL_COOP_CANNON: 3,
}

## 8-way direction states (numpad notation). Diagonals are first-class, like an
## arcade stick; the command parser lets a diagonal stand in for either adjacent
## cardinal (方案 2, 2026-12-01).
enum Dir8 {
	DOWN_LEFT = 1, DOWN = 2, DOWN_RIGHT = 3,
	LEFT = 4, NEUTRAL = 5, RIGHT = 6,
	UP_LEFT = 7, UP = 8, UP_RIGHT = 9,
}

## Input sequences from GDD §3.3: s-w / a-s-d-w / a-s-d-a-d.
const SEQ_FAN := [Dir8.DOWN, Dir8.UP]
const SEQ_RING := [Dir8.LEFT, Dir8.DOWN, Dir8.RIGHT, Dir8.UP]
const SEQ_BLINK := [Dir8.LEFT, Dir8.DOWN, Dir8.RIGHT, Dir8.LEFT, Dir8.RIGHT]

## Emitted when a skill actually fires (HUD banner / audio hook).
signal skill_cast_started(kind: int)
## Invulnerability window requested by a skill (疾影 / 破军). Arena maps it to
## the source-based DamageableComponent2D API.
signal skill_invuln_started(kind: int, duration_sec: float)
## Graybox performance beat: step 0 = dash, 1-3 = flash shots, 4 = laser.
signal skill_anim_step(kind: int, step: int, from_pos: Vector2, to_pos: Vector2)

var _config: CombatLoopConfig
var _energy: EnergyModel
var _tank: Node2D = null
var _player_slot: int = 0
## Seconds left in the level-up action lock (0 = free to act).
var _action_lock_remaining: float = 0.0
## Previous tick's W/up state, for the press edge of the level-up combo.
var _up_held_prev: bool = false
var _charging: bool = false

## Skill plumbing (LOOP-02): weapon under the Tank, sequence buffer, action lock.
var _weapon: Node = null
var _skill_lock_remaining: float = 0.0
var _seq: Array[Dictionary] = []
var _seq_clock: float = 0.0
var _last_dir: int = Dir8.NEUTRAL
## True for the tick a skill consumed the finishing Duang (Parry must skip).
var _duang_claimed: bool = false
## True for the tick a skill consumed the attack/fire press; MainWeapon must
## skip its normal shot so one input does not both cast and shoot.
var _fire_claimed: bool = false

# Active multi-frame skill (疾影 today; 破军/合体 later). While one runs the
# tank is input-suppressed and invulnerable.
var _active_kind: int = -1
var _active_target_id: int = 0
var _active_elapsed: float = 0.0
var _active_duration: float = 0.0
var _active_steps: Array[Dictionary] = []
var _active_step_index: int = 0
var _blink_damage_done: bool = false
var _blink_orient: Vector2 = Vector2.ZERO
## Geometry of the current (or last) 疾影 performance, for the F4 debug panel.
## Kept after the performance ends so the panel still shows what just happened.
var _active_debug: Dictionary = {}
## true only for skills that freeze the tank (疾影); 破军 can move/fire.
var _active_locks_input: bool = false
## Latest aim used by 破军 waves.
var _active_aim: Vector2 = Vector2.RIGHT
## Test seams: receive damage instead of calling take_damage.
## blink: (target, hits, damage); overload wave: (targets, damage).
var _damage_sink: Callable = Callable()
var _wave_sink: Callable = Callable()


func _init() -> void:
	_config = CombatLoopConfig.new()
	_energy = EnergyModel.new(_config)
	# Run after InputReader (-100) but before the Tank / weapon / parry (0), so
	# the Duang claim and charge latch are visible to them in the same frame.
	# NOTE: `_physics_process` order uses `process_physics_priority`, NOT
	# `process_priority` — without this the parry consumed the skill's finishing
	# Duang first (buglist/combat-loop/01).
	process_priority = -50
	process_physics_priority = -50


func _physics_process(delta: float) -> void:
	# No bound tank (unit tests / pre-spawn): keep the bar idling.
	if _tank == null or not is_instance_valid(_tank):
		update(delta, false, Vector2.ZERO, 0.0)
		return
	var frame: PlayerInputFrame = InputReader.get_frame(_player_slot)
	var charge_btn: ButtonState = frame.buttons.get(InputReader.ACT_COMBAT_CHARGE)
	var charge_held: bool = charge_btn != null and charge_btn.pressed
	var duang_btn: ButtonState = frame.buttons.get(InputReader.ACT_DUANG)
	var duang_pressed: bool = duang_btn != null and duang_btn.just_pressed
	var fire_btn: ButtonState = frame.buttons.get(InputReader.ACT_FIRE)
	var fire_pressed: bool = fire_btn != null and fire_btn.just_pressed
	var fire_held: bool = fire_btn != null and fire_btn.pressed
	var aim: Vector2 = frame.aim_direction if frame.has_aim else Vector2.ZERO
	var speed: float = 0.0
	if _tank is CharacterBody2D:
		speed = (_tank as CharacterBody2D).velocity.length()
	update(delta, charge_held, frame.move, speed, duang_pressed, aim,
		fire_pressed, fire_held)


# --- Wiring / config ---------------------------------------------------------

## Bind the player's Tank (velocity source) and slot (input frame + drop ids).
func bind_player(tank: Node2D, player_slot: int = 0) -> void:
	_tank = tank
	_player_slot = player_slot
	if _tank != null:
		_weapon = _tank.get_node_or_null("MainWeapon")


## Test seam: inject the skill projector (the real one is MainWeapon).
func test_set_weapon(weapon: Node) -> void:
	_weapon = weapon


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


## True while the tank must ignore movement / fire / Duang input: the level-up
## action lock, or a skill that freezes the tank (疾影). Charging does NOT
## suppress input — any deliberate action (move / fire / Duang) simply cancels
## the charge, which is the fluid feel requested on 2026-12-01.
func is_input_suppressed() -> bool:
	return is_action_locked() \
		or (is_skill_active() and _active_locks_input)


func is_fire_claimed_for_skill() -> bool:
	return _fire_claimed


func is_skill_active() -> bool:
	return _active_kind >= 0


func get_active_target_id() -> int:
	return _active_target_id


## Active (or most recent) skill kind; -1 when idle. Arena uses it to route
## the 疾影 performance without re-deriving the cast from the animation steps.
func get_active_kind() -> int:
	return _active_kind


## Read-only geometry of the current/last 疾影 performance (F4 debug panel):
## start, locked target, dash endpoint, whether the dash was distance-capped
## or wall-clipped, and the flash positions.
func get_active_debug_info() -> Dictionary:
	return _active_debug


func get_active_duration() -> float:
	return _active_duration


## Test seam: capture skill damage instead of applying it to a real target.
func test_set_damage_sink(sink: Callable) -> void:
	_damage_sink = sink


func test_set_wave_sink(sink: Callable) -> void:
	_wave_sink = sink


func get_action_lock_remaining() -> float:
	return _action_lock_remaining


# --- Per-tick driver ---------------------------------------------------------

## Advance one tick. [charge_held] is the raw Q/LB state; [move_input] the WASD
## / stick vector; [speed] the tank's current velocity magnitude (px/s).
##
## Order matters (edge case 4): the bar is settled first (charge / hold / decay),
## THEN the level-up input is judged, so a refill landing on the same tick as
## the combo can level up immediately.
func update(delta: float, charge_held: bool, move_input: Vector2, speed: float,
		duang_pressed: bool = false, aim: Vector2 = Vector2.ZERO,
		fire_pressed: bool = false, fire_held: bool = false) -> void:
	if delta <= 0.0:
		return
	_tick_action_lock(delta)
	_tick_skill_lock(delta)
	_duang_claimed = false
	_fire_claimed = false

	# A multi-frame skill owns the actor: energy keeps ticking (no charging),
	# input is suppressed, and the performance timeline advances.
	if _active_kind >= 0:
		if aim.length_squared() > 0.001:
			_active_aim = aim
		_energy.tick(delta, false)
		_tick_active_skill(delta)
		_emit_state()
		return

	var up_held: bool = move_input.y <= -_config.level_up_up_threshold
	var up_edge: bool = up_held and not _up_held_prev
	_up_held_prev = up_held

	# Direction-sequence capture for skills (GDD §3.2/§3.3). Each cardinal
	# edge is timestamped; the finishing Duang is judged after the bar settles.
	_seq_clock += delta
	var dir := _dir8_from_move(move_input)
	if dir != _last_dir:
		if dir != Dir8.NEUTRAL:
			_seq.append({"dir": dir, "at": _seq_clock})
			while _seq.size() > 32:
				_seq.pop_front()
		_last_dir = dir
	_prune_seq_buffer()

	# Charging is a "hold still" state, not an input lock: any deliberate action
	# (movement, fire, Duang, skill) cancels it and plays that action instead.
	# Held fire also blocks re-entering charge, so the tank can't charge while
	# shooting. Energy already gained is kept.
	var stationary: bool = move_input.length() <= _config.charge_move_deadzone \
		and speed <= _config.charge_stationary_speed_px
	_charging = charge_held and not fire_held and stationary \
		and not is_action_locked()
	_energy.tick(delta, _charging)

	if up_edge and charge_held and not is_action_locked():
		try_level_up()
	if duang_pressed:
		if _charging:
			_charging = false
		if charge_held:
			_try_cast_overload(aim)
	# A skill may finish on the attack PRESS *or* while the attack is HELD. A
	# twin-stick player usually holds fire through the whole motion input, so
	# requiring a fresh press made every combo feel dead (2026-12-01 feedback).
	# Repeats are gated by the per-skill action lock, not by the press edge.
	if fire_pressed or fire_held:
		_try_cast_skill(aim)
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
	_skill_lock_remaining = 0.0
	_seq.clear()
	_seq_clock = 0.0
	_last_dir = Dir8.NEUTRAL
	_duang_claimed = false
	_clear_active_skill()
	_blink_damage_done = false
	_active_debug = {}
	_energy.reset()
	PowerupDirector.reset_star_level()
	_emit_state()


## Test seam: clear local state without touching PowerupDirector (the isolated
## harness resets the autoload separately).
func _test_reset() -> void:
	_action_lock_remaining = 0.0
	_up_held_prev = false
	_charging = false
	_skill_lock_remaining = 0.0
	_seq.clear()
	_seq_clock = 0.0
	_last_dir = Dir8.NEUTRAL
	_duang_claimed = false
	_clear_active_skill()
	_blink_damage_done = false
	_active_debug = {}
	_energy.reset()


# --- Skills (LOOP-02) --------------------------------------------------------

## True for the tick a skill consumed the finishing Duang; Parry must skip.
func is_duang_claimed_for_skill() -> bool:
	return _duang_claimed


func get_skill_lock_remaining() -> float:
	return _skill_lock_remaining


func _tick_skill_lock(delta: float) -> void:
	if _skill_lock_remaining > 0.0:
		_skill_lock_remaining = maxf(0.0, _skill_lock_remaining - delta)


func _try_cast_skill(aim: Vector2) -> void:
	var kind := _detect_skill()
	if kind < 0 or not _can_cast(kind):
		return
	_cast_skill(kind, aim)


## Which skill sequence the buffer tail matches, or -1. Longest sequence first.
func _detect_skill() -> int:
	if _matches_sequence(SEQ_BLINK):
		return SkillKind.SKILL_BLINK_STRIKE
	if _matches_sequence(SEQ_RING):
		return SkillKind.SKILL_RING_BARRAGE
	if _matches_sequence(SEQ_FAN):
		return SkillKind.SKILL_FAN_FIRE
	return -1


## Arcade-style command match (方案 2): walk the 8-way direction history and
## find the required cardinals in order, allowing
##   * extra tokens between steps (skip tolerance),
##   * a diagonal token standing in for either adjacent cardinal,
##   * per-step gap <= skill_seq_window_sec, and the last step within the same
##     window of the finishing Duang.
## Backtracking picks the right diagonal when several are legal.
func _matches_sequence(required: Array) -> bool:
	return _match_from(required, 0, 0, -1.0)


func _match_from(required: Array, step: int, start_index: int,
		prev_at: float) -> bool:
	if step >= required.size():
		return true
	var window: float = _config.skill_seq_window_sec + 0.001
	for i in range(start_index, _seq.size()):
		var token: Dictionary = _seq[i]
		var at: float = float(token["at"])
		if prev_at >= 0.0 and at - prev_at > window:
			# Tokens are time-ordered: later ones only widen the gap.
			break
		if not _dir_satisfies(int(token["dir"]), int(required[step])):
			continue
		if step == required.size() - 1:
			# The command must be the CURRENT motion: the final matched step has
			# to be the newest token (extra inputs after it invalidate it), and
			# it must still be inside the window when the Duang lands.
			if i != _seq.size() - 1:
				continue
			if _seq_clock - at > window:
				continue
		if _match_from(required, step + 1, i + 1, at):
			return true
	return false


## A cardinal requirement accepts its exact direction and both adjacent
## diagonals (a ↘ can stand in for ↓ or →, as in arcade command parsers).
func _dir_satisfies(token: int, required: int) -> bool:
	match required:
		Dir8.DOWN:
			return token == Dir8.DOWN or token == Dir8.DOWN_LEFT \
				or token == Dir8.DOWN_RIGHT
		Dir8.UP:
			return token == Dir8.UP or token == Dir8.UP_LEFT \
				or token == Dir8.UP_RIGHT
		Dir8.LEFT:
			return token == Dir8.LEFT or token == Dir8.DOWN_LEFT \
				or token == Dir8.UP_LEFT
		Dir8.RIGHT:
			return token == Dir8.RIGHT or token == Dir8.DOWN_RIGHT \
				or token == Dir8.UP_RIGHT
	return token == required


## Drop direction tokens older than the configured history window.
func _prune_seq_buffer() -> void:
	var cutoff: float = _seq_clock - _config.skill_seq_buffer_sec
	while not _seq.is_empty() and float(_seq[0]["at"]) < cutoff:
		_seq.pop_front()


func _can_cast(kind: int) -> bool:
	if is_action_locked() or is_skill_active() or _skill_lock_remaining > 0.0:
		return false
	if not is_full():
		return false
	var level: int = PowerupDirector.get_star_level()
	return level >= int(SKILL_REQUIRED_LEVEL.get(kind, 99)) \
		and level <= _config.max_level


## Returns true when the skill actually started; a cast consumes the fire press
## (MainWeapon must not also shoot this tick) and cancels any charge.
func _cast_skill(kind: int, aim: Vector2) -> bool:
	_charging = false
	# 疾影 does not spawn through the weapon: it dashes and settles damage itself.
	if kind == SkillKind.SKILL_BLINK_STRIKE:
		return _start_blink(aim)
	if _weapon == null or not _weapon.has_method("fire_skill_shot"):
		return false
	var dir: Vector2 = aim.normalized() if aim.length_squared() > 0.001 \
		else Vector2.RIGHT
	var speed: float = 950.0
	var damage: float = 18.0
	var lifetime: float = 1.6
	if _weapon.has_method("get_effective_bullet_speed"):
		speed = float(_weapon.call("get_effective_bullet_speed"))
	if _weapon.has_method("get_effective_bullet_damage"):
		damage = float(_weapon.call("get_effective_bullet_damage"))
	damage *= _config.skill_damage_mult
	var lock_sec := 0.0
	match kind:
		SkillKind.SKILL_FAN_FIRE:
			if _weapon.has_method("get_bullet_lifetime"):
				lifetime = float(_weapon.call("get_bullet_lifetime"))
			var shots: int = _config.fan_fire_shots
			var spread := deg_to_rad(_config.fan_fire_spread_deg)
			for i in range(0, shots):
				var t: float = 0.0 if shots <= 1 \
					else (float(i) / float(shots - 1) - 0.5)
				_weapon.call("fire_skill_shot", dir.rotated(t * spread),
					speed, lifetime, damage)
			lock_sec = _config.fan_fire_cast_sec
		SkillKind.SKILL_RING_BARRAGE:
			lifetime = float(_config.ring_barrage_range_px) / maxf(speed, 1.0)
			var shots: int = _config.ring_barrage_shots
			var step := TAU / float(shots)
			for i in range(0, shots):
				_weapon.call("fire_skill_shot", Vector2.RIGHT.rotated(step * float(i)),
					speed, lifetime, damage)
			lock_sec = _config.ring_barrage_cast_sec
		_:
			return false
	_skill_lock_remaining = maxf(lock_sec, 0.01)
	_seq.clear()
	_last_dir = Dir8.NEUTRAL
	_fire_claimed = true
	skill_cast_started.emit(kind)
	return true


## 8-way state of the current input (numpad notation). Both axes are read
## independently, so a diagonal stays a diagonal instead of being collapsed.
func _dir8_from_move(move_input: Vector2) -> int:
	var t: float = _config.skill_seq_threshold
	var sx := 0
	var sy := 0
	if absf(move_input.x) >= t:
		sx = 1 if move_input.x > 0.0 else -1
	if absf(move_input.y) >= t:
		sy = 1 if move_input.y > 0.0 else -1
	if sx == 0 and sy == 0:
		return Dir8.NEUTRAL
	if sx < 0 and sy > 0:
		return Dir8.DOWN_LEFT
	if sy > 0:
		return Dir8.DOWN if sx == 0 else Dir8.DOWN_RIGHT
	if sx < 0:
		return Dir8.UP_LEFT if sy < 0 else Dir8.LEFT
	if sx > 0:
		return Dir8.UP_RIGHT if sy < 0 else Dir8.RIGHT
	return Dir8.UP


# --- 疾影 Blink Strike (LOOP-02) ---------------------------------------------

## Lock the nearest enemy, dash beside it, then run the 3 s performance.
## 疾影 REQUIRES a target (2026-12-01 decision): with no enemy the skill does
## not start at all, so the fire press falls through to a normal shot.
func _start_blink(aim: Vector2) -> bool:
	var start: Vector2 = _tank.global_position \
		if _tank != null and is_instance_valid(_tank) else Vector2.ZERO
	var target := _find_nearest_enemy(start)
	if target == null:
		return false
	var steps: Array[Dictionary] = []
	var dur: float = _config.blink_strike_duration_sec
	var side: float = _config.blink_flash_side_offset_px
	var up: float = _config.blink_flash_up_offset_px
	_blink_damage_done = false
	_blink_orient = Vector2.ZERO
	_active_target_id = 0
	_active_debug = {}

	if target != null:
		_active_target_id = target.get_instance_id()
		var tpos: Vector2 = target.global_position
		var dist: float = start.distance_to(tpos)
		var dir: Vector2 = (tpos - start).normalized()
		if dir.length_squared() < 0.001:
			dir = aim.normalized() if aim.length_squared() > 0.001 else Vector2.RIGHT
		_blink_orient = dir
		var stop_pos := _compute_dash_endpoint(start, tpos, dir)
		var travel: float = minf(_config.blink_strike_distance_px,
			maxf(0.0, dist - _config.blink_strike_stop_px))
		var wall_hit: Variant = _wall_hit(start, start + dir * travel) \
			if travel > 1.0 else null
		steps.append({"at": 0.0, "from": start, "to": stop_pos, "move_to": stop_pos})
		var p1: Vector2 = tpos + Vector2(-side, side)   # 左下
		var p2: Vector2 = tpos + Vector2(side, side)    # 右下
		var p3: Vector2 = tpos + Vector2(0.0, -up)      # 上方
		steps.append({"at": dur * 0.17, "from": stop_pos, "to": p1, "move_to": p1})
		steps.append({"at": dur * 0.34, "from": p1, "to": p2, "move_to": p2})
		steps.append({"at": dur * 0.50, "from": p2, "to": p3, "move_to": p3})
		steps.append({"at": dur * 0.72, "from": p3, "to": tpos, "move_to": stop_pos})
		_active_debug = {
			"kind": SkillKind.SKILL_BLINK_STRIKE,
			"start": start,
			"target_id": _active_target_id,
			"target_pos": tpos,
			"target_distance": dist,
			"dash_end": stop_pos,
			"dash_distance": start.distance_to(stop_pos),
			"capped": dist - _config.blink_strike_stop_px \
				> _config.blink_strike_distance_px,
			"wall": wall_hit != null,
			"flash_points": [p1, p2, p3, tpos],
		}
	_active_kind = SkillKind.SKILL_BLINK_STRIKE
	_active_locks_input = true
	_active_elapsed = 0.0
	_active_duration = dur
	_active_steps = steps
	_active_step_index = 0
	_skill_lock_remaining = maxf(dur, 0.01)
	_seq.clear()
	_last_dir = Dir8.NEUTRAL
	_fire_claimed = true
	skill_cast_started.emit(SkillKind.SKILL_BLINK_STRIKE)
	skill_invuln_started.emit(SkillKind.SKILL_BLINK_STRIKE, dur)
	return true


## Nearest living enemy (bench dummies count so 疾影 can be verified in 测试场).
func _find_nearest_enemy(from: Vector2) -> Node2D:
	var tree := get_tree()
	if tree == null:
		return null
	var best: Node2D = null
	var best_dist: float = INF
	for group_name in [&"enemy", &"bench_dummy"]:
		for node in tree.get_nodes_in_group(group_name):
			if not is_instance_valid(node) or node.is_queued_for_deletion():
				continue
			var n := node as Node2D
			if n == null:
				continue
			var d: float = from.distance_to(n.global_position)
			if d < best_dist:
				best_dist = d
				best = n
	return best


## Dash endpoint: beside the target (stop_px), capped at distance_px and
## clipped by a wall raycast. Pure enough to unit-test.
func _compute_dash_endpoint(start: Vector2, target_pos: Vector2,
		dir: Vector2) -> Vector2:
	var dist: float = start.distance_to(target_pos)
	var travel: float = minf(_config.blink_strike_distance_px,
		maxf(0.0, dist - _config.blink_strike_stop_px))
	if travel <= 1.0:
		return start
	var end: Vector2 = start + dir * travel
	var wall: Variant = _wall_hit(start, end)
	if wall != null:
		end = (wall as Vector2) - dir * 5.0
	return end


func _wall_hit(from: Vector2, to: Vector2) -> Variant:
	if _tank == null or not is_instance_valid(_tank):
		return null
	var world: World2D = _tank.get_world_2d()
	if world == null:
		return null
	# Unit tests bind a bare Node2D stand-in, which has no RID to exclude; the
	# real tank is a CollisionObject2D.
	var exclude: Array[RID] = []
	if _tank is CollisionObject2D:
		exclude.append((_tank as CollisionObject2D).get_rid())
	var params := PhysicsRayQueryParameters2D.create(from, to, 1, exclude)
	var hit: Dictionary = world.direct_space_state.intersect_ray(params)
	if hit.is_empty():
		return null
	return hit.get("position", to)


func _tick_active_skill(delta: float) -> void:
	_active_elapsed += delta
	# Steps may be crossed in one tick (tests advance big deltas).
	while _active_step_index < _active_steps.size():
		var step: Dictionary = _active_steps[_active_step_index]
		if _active_elapsed < float(step["at"]):
			break
		var from_pos: Vector2 = step.get("from", Vector2.ZERO)
		var to_pos: Vector2 = step.get("to", Vector2.ZERO)
		if _active_kind == SkillKind.SKILL_OVERLOAD:
			# 破军: the tank moves freely; each beat fires a piercing wave along
			# the current aim, clipped by walls.
			from_pos = _tank.global_position \
				if _tank != null and is_instance_valid(_tank) else Vector2.ZERO
			to_pos = _overload_wave_end(from_pos, _active_aim)
			_apply_overload_wave(from_pos, to_pos)
		elif step.has("move_to"):
			if _tank != null and is_instance_valid(_tank):
				_tank.global_position = step["move_to"]
		if _active_kind == SkillKind.SKILL_BLINK_STRIKE:
			# Every flash beat ends aimed at the locked target, so the diagonal
			# positions read as stances instead of sideways teleports.
			_face_target()
		skill_anim_step.emit(_active_kind, _active_step_index, from_pos, to_pos)
		_active_step_index += 1
	if _active_elapsed >= _active_duration:
		_finish_active_skill()


func _finish_active_skill() -> void:
	if _active_kind == SkillKind.SKILL_BLINK_STRIKE:
		_apply_blink_damage()
		if _blink_orient.length_squared() > 0.001 and _tank is Tank:
			(_tank as Tank).facing = _blink_orient
			(_tank as Tank).turret_dir = _blink_orient
	elif _active_kind == SkillKind.SKILL_OVERLOAD:
		# 破军: energy is spent, the LV3 badge is kept (GDD §3.3).
		_energy.reset()
	_clear_active_skill()


## Settle 3 shots + laser at the END of the animation, all on the locked target.
## Target freed / dead mid-performance → no damage (GDD §3.3 edge cases).
func _apply_blink_damage() -> void:
	if _blink_damage_done:
		return
	_blink_damage_done = true
	if _active_target_id == 0:
		return
	var target := instance_from_id(_active_target_id) as Node2D
	if target == null or not is_instance_valid(target):
		return
	var damage: float = 18.0
	if _weapon != null and _weapon.has_method("get_effective_bullet_damage"):
		damage = float(_weapon.call("get_effective_bullet_damage"))
	damage *= _config.skill_damage_mult
	var hits: int = _config.blink_strike_hits
	if _damage_sink.is_valid():
		_damage_sink.call(target, hits, damage)
		return
	var comp := target.get_node_or_null("DamageableComponent2D") \
		as DamageableComponent2D
	if comp == null:
		return
	var action_id: int = CombatEventBus.allocate_action_id()
	for i in range(0, hits):
		comp.take_damage(damage, _tank, _tank,
			DamageableComponent2D.DamageType.DIRECT, target.global_position,
			false, -1.0, Vector2.ZERO, 0, -1, action_id)


# --- 破军 Overload (LOOP-03) -------------------------------------------------

## LB + Duang at LV3 on a full bar. Allowed while charging (that IS the input).
func _try_cast_overload(aim: Vector2) -> void:
	if is_skill_active() or is_action_locked() or _skill_lock_remaining > 0.0:
		return
	if not is_full():
		return
	if PowerupDirector.get_star_level() < 3:
		return
	_start_overload(aim)


func _start_overload(aim: Vector2) -> void:
	var dur: float = _config.overload_duration_sec
	var interval: float = _config.overload_wave_interval_sec
	var steps: Array[Dictionary] = []
	var t: float = interval
	while t < dur - 0.001:
		steps.append({"at": t})
		t += interval
	_charging = false
	_active_kind = SkillKind.SKILL_OVERLOAD
	_active_locks_input = false       # 破军可以移动/射击
	_active_target_id = 0
	_blink_damage_done = false
	_blink_orient = Vector2.ZERO
	_active_aim = aim if aim.length_squared() > 0.001 else Vector2.RIGHT
	_active_elapsed = 0.0
	_active_duration = dur
	_active_steps = steps
	_active_step_index = 0
	_skill_lock_remaining = maxf(dur, 0.01)
	_seq.clear()
	_last_dir = Dir8.NEUTRAL
	_duang_claimed = true
	skill_cast_started.emit(SkillKind.SKILL_OVERLOAD)
	skill_invuln_started.emit(SkillKind.SKILL_OVERLOAD, dur)


## Wave beam endpoint: aim × range, clipped by walls.
func _overload_wave_end(from_pos: Vector2, aim: Vector2) -> Vector2:
	var dir: Vector2 = aim.normalized() if aim.length_squared() > 0.001 \
		else Vector2.RIGHT
	var end: Vector2 = from_pos + dir * _config.overload_wave_range_px
	var wall: Variant = _wall_hit(from_pos, end)
	if wall != null:
		end = (wall as Vector2) - dir * 5.0
	return end


## One wave: damage every enemy inside the corridor once, piercing them all.
func _apply_overload_wave(from_pos: Vector2, to_pos: Vector2) -> void:
	var targets := _overload_targets(from_pos, to_pos)
	if targets.is_empty():
		return
	var damage := _current_skill_damage()
	if _wave_sink.is_valid():
		_wave_sink.call(targets, damage)
		return
	var action_id: int = CombatEventBus.allocate_action_id()
	for node in targets:
		var target := node as Node2D
		var comp := target.get_node_or_null("DamageableComponent2D") \
			as DamageableComponent2D
		if comp == null:
			continue
		comp.take_damage(damage, _tank, _tank,
			DamageableComponent2D.DamageType.DIRECT, target.global_position,
			false, -1.0, Vector2.ZERO, 0, -1, action_id)


func _overload_targets(from_pos: Vector2, to_pos: Vector2) -> Array:
	var out: Array = []
	var tree := get_tree()
	if tree == null:
		return out
	var radius: float = _config.overload_wave_hit_radius_px
	for group_name in [&"enemy", &"bench_dummy"]:
		for node in tree.get_nodes_in_group(group_name):
			if not is_instance_valid(node) or node.is_queued_for_deletion():
				continue
			var n := node as Node2D
			if n == null:
				continue
			if _distance_to_segment(n.global_position, from_pos, to_pos) <= radius:
				out.append(n)
	return out


func _distance_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var len_sq: float = ab.length_squared()
	if len_sq < 0.001:
		return p.distance_to(a)
	var t: float = clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _current_skill_damage() -> float:
	var damage: float = 18.0
	if _weapon != null and _weapon.has_method("get_effective_bullet_damage"):
		damage = float(_weapon.call("get_effective_bullet_damage"))
	return damage * _config.skill_damage_mult


## Hold the tank on the locked target (疾影 beats). Duck-typed so unit tests
## can drive the loop with a bare Node2D stand-in.
func _face_target() -> void:
	if _tank == null or not is_instance_valid(_tank):
		return
	if _active_target_id == 0:
		return
	var target := instance_from_id(_active_target_id) as Node2D
	if target == null or not is_instance_valid(target):
		return
	var dir: Vector2 = target.global_position - _tank.global_position
	if dir.length_squared() < 0.001:
		return
	if _tank.has_method("set_forced_pose"):
		_tank.call("set_forced_pose", dir.normalized())


func _clear_active_skill() -> void:
	if _tank != null and is_instance_valid(_tank) \
			and _tank.has_method("clear_forced_pose"):
		_tank.call("clear_forced_pose")
	_active_kind = -1
	_active_locks_input = false
	_active_target_id = 0
	_active_elapsed = 0.0
	_active_duration = 0.0
	_active_steps.clear()
	_active_step_index = 0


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
