class_name Tank
extends CharacterBody2D

## Player tank (ADR-0009). Phase-1 scope: Normal / Idle / Knockback movement.
##
## Node hierarchy (TR-move-002):
##   Tank (CharacterBody2D, root, never rotates)
##   ├── chassis_pivot (Node2D) — rotates to travel heading
##   ├── turret_pivot  (Node2D) — GLOBAL rotation to aim, NOT a child of chassis
##   └── CollisionShape2D
##
## The velocity model is the validated vertical-slice feel: accelerate toward
## input*max_speed, brake to zero with no input, chassis lerps toward travel
## heading, turret points at aim. Movement math lives in step_movement() so it
## can be unit-tested without the physics server; _physics_process feeds it the
## InputReader frame and calls move_and_slide().

enum MovementState { STUN, DASH_RAM, KNOCKBACK, HANDBRAKE_DRIFT, AUTO_DRIFT, NORMAL, IDLE }

# --- Public read-only state (ADR-0009) ---
var current_state: int = MovementState.IDLE
var facing: Vector2 = Vector2.RIGHT
var turret_dir: Vector2 = Vector2.RIGHT
var drift_intensity: float = 0.0
var speed: float = 0.0
var dash_cooldown_ratio: float = 0.0

# Which player slot this tank reads input for.
@export var player_slot: int = 0

## Combat Loop v2 driver (Sprint-02). Assigned by Arena after spawning the
## loop; while it reports suppressed input (charging / level-up action lock)
## the tank ignores movement input. Aim is still read.
var combat_loop: CombatLoop = null

## Presentation lock (疾影 LOOP-02 演出). While non-zero the chassis and turret
## hold this world direction and ignore both the input aim and the travel
## heading, so a scripted flash beat reads as "aiming at the target from that
## diagonal" instead of "teleported sideways". Set by CombatLoop per beat;
## cleared when the performance ends.
var aim_override: Vector2 = Vector2.ZERO

# --- Internal ---
var _config: TankMovementConfig = null
var _external_force: Vector2 = Vector2.ZERO
var _external_timer: float = 0.0

@onready var _chassis: Node2D = $chassis_pivot
@onready var _turret: Node2D = $turret_pivot


func _ready() -> void:
	add_to_group("player")

	# Top-down CharacterBody2D setup (TR-move-001). On Godot 4.6.3 there is no
	# stop_on_slope/physics_material_override on CharacterBody2D; the correct way
	# to disable floor/slope logic is MOTION_MODE_FLOATING. Velocity is integrated
	# manually below (no built-in friction), matching the prototype feel model.
	# NOTE: this corrects ADR-0009's code snippet, which named platformer-era
	# properties that do not exist on CharacterBody2D in 4.6.
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	floor_stop_on_slope = false
	_load_config()


## The turret pivot (ADR-0009). Feel uses it as the recoil target so the kick
## travels backward along the barrel without fighting the CharacterBody2D's
## physics-driven position.
func get_turret_pivot() -> Node2D:
	return _turret


## Hold the chassis + turret along [param dir] (world space) until
## [method clear_forced_pose]. Used by 疾影's scripting beats so every flash
## position reads as a stance aimed at the locked target. Snaps instantly:
## each beat is already a teleport, so a body-turn tween would lag the pose.
func set_forced_pose(dir: Vector2) -> void:
	if dir.length_squared() < 0.0001:
		return
	var d: Vector2 = dir.normalized()
	aim_override = d
	facing = d
	if _chassis != null:
		_chassis.rotation = d.angle()
	turret_dir = d
	if _turret != null:
		_turret.global_rotation = d.angle()


## Release the scripted pose; the next physics tick resumes input aim and
## travel-heading body turn.
func clear_forced_pose() -> void:
	aim_override = Vector2.ZERO


## Sprites that make up the tank's silhouette (chassis + turret), for scripted
## afterimages. Deliberately NOT every Sprite2D under the tank: the laser
## component keeps hidden flare/beam sprites there, and copying those painted
## blue starbursts along the trail (caught in the 2026-12-01 verification shot).
func get_ghost_sprites() -> Array[Sprite2D]:
	var out: Array[Sprite2D] = []
	for pivot in [_chassis, _turret]:
		if pivot == null:
			continue
		for child in pivot.get_children():
			if child is Sprite2D:
				out.append(child as Sprite2D)
	return out


## Movement input after the combat-loop suppression gate: charging and the
## level-up action lock forbid moving (GDD §3.1). Aim still passes through.
func _effective_move(move_input: Vector2) -> Vector2:
	if combat_loop != null and combat_loop.is_input_suppressed():
		return Vector2.ZERO
	return move_input


func _physics_process(delta: float) -> void:
	var aim_dir: Vector2 = turret_dir
	var frame: PlayerInputFrame = InputReader.get_frame(player_slot)
	if aim_override.length_squared() > 0.0001:
		# Scripted skill beat: the input aim must not drag the barrel off the
		# locked target while the tank is being teleported around it.
		aim_dir = aim_override
	elif frame != null and frame.has_aim:
		# Resolve aim from the input frame (mouse aim in world space).
		aim_dir = frame.aim_direction
	step_movement(_effective_move(frame.move if frame != null else Vector2.ZERO),
		aim_dir, delta)
	integrate_external_forces(delta)

	move_and_slide()
	_publish_state()


## Integrates accumulated external (knockback/recoil) forces for one tick.
## Pure — safe to call from unit tests without the physics server.
func integrate_external_forces(delta: float) -> void:
	if _external_timer > 0.0:
		velocity += _external_force * delta
		_external_timer -= delta
		if _external_timer <= 0.0:
			_external_force = Vector2.ZERO
			if current_state == MovementState.KNOCKBACK:
				current_state = MovementState.IDLE


## Pure movement step (unit-testable without the scene tree). Given the desired
## [move_input] (0-1), [aim_dir] unit vector, and [delta], updates velocity,
## facing and turret_dir exactly as _physics_process would. Does NOT call
## move_and_slide (the caller applies velocity to the body in production).
func step_movement(move_input: Vector2, aim_dir: Vector2, delta: float) -> void:
	if _config == null:
		return
	var max_speed: float = _config.max_speed

	# Clamp stick magnitude to the unit circle so diagonals don't exceed max_speed.
	var input_dir: Vector2 = move_input
	if input_dir.length() > 1.0:
		input_dir = input_dir.normalized()

	if current_state == MovementState.KNOCKBACK and _external_timer > 0.0:
		# No player control during knockback; friction still bleeds speed.
		velocity = velocity.move_toward(Vector2.ZERO, _config.brake * delta)
	else:
		var target_vel: Vector2 = input_dir * max_speed
		if move_input.length() > 0.05:
			velocity = velocity.move_toward(target_vel, _config.acceleration * delta)
			current_state = MovementState.NORMAL
		else:
			velocity = velocity.move_toward(Vector2.ZERO, _config.brake * delta)
			current_state = MovementState.IDLE if velocity.length() < 1.0 else MovementState.NORMAL

	# Chassis turns toward travel heading (not input) — preserves the validated feel.
	# A scripted pose (疾影) holds the chassis on its own beat; the residual dash
	# velocity must not spin it back toward the travel heading.
	var chassis_rot: float = _chassis.rotation if _chassis != null else facing.angle()
	if aim_override.length_squared() <= 0.0001 \
			and velocity.length() > _config.body_turn_min_speed:
		var target_heading: float = velocity.angle()
		chassis_rot = lerp_angle(chassis_rot, target_heading,
			clamp(_config.body_turn_rate * delta, 0.0, 1.0))
	if _chassis != null:
		_chassis.rotation = chassis_rot
	facing = Vector2.RIGHT.rotated(chassis_rot)

	turret_dir = aim_dir
	if _turret != null:
		_turret.global_rotation = aim_dir.angle()


## Applies an external force. Owns mass division (TR-move-006). Damage/weapons
## submit raw acceleration in px/s^2; DashRam would halve it once (no dash yet).
func apply_external_force(direction: Vector2, force: float, duration_ms: int,
		_source: StringName, triggers_knockback: bool = false) -> void:
	if direction.length_squared() < 0.001 or force <= 0.0:
		return
	var dir: Vector2 = direction.normalized()
	var effective: float = force
	if current_state == MovementState.DASH_RAM:
		effective *= 0.5
	_external_force += dir * effective / _config.mass
	_external_timer = max(_external_timer, duration_ms / 1000.0)
	if triggers_knockback and force >= _config.knockback_force_threshold:
		if current_state != MovementState.DASH_RAM and current_state != MovementState.STUN:
			current_state = MovementState.KNOCKBACK


func is_invulnerable() -> bool:
	return current_state == MovementState.DASH_RAM


## Stable player slot for damage attribution / friendly-fire (Damageable #12).
func get_player_index() -> int:
	return player_slot


## Called by DamageableComponent2D after a killing blow (duck-typed contract).
## Phase 2: notify the lifecycle bus; respawn/flow lands with the encounter.
func on_death() -> void:
	CombatEventBus.player_lifecycle_changed.emit(player_slot, 2)  # DIED


func get_mass() -> float:
	return _config.mass if _config != null else 1.0


## Max movement speed in px/s (0 if config unavailable). Used by presentation
## (engine sound) to normalize the 0..1 speed fraction.
func get_max_speed() -> float:
	return _config.max_speed if _config != null else 0.0


## Test seam (TR-test-004): reset velocity/facing/state/forces.
func _test_reset() -> void:
	velocity = Vector2.ZERO
	_external_force = Vector2.ZERO
	_external_timer = 0.0
	facing = Vector2.RIGHT
	turret_dir = Vector2.RIGHT
	aim_override = Vector2.ZERO
	drift_intensity = 0.0
	speed = 0.0
	current_state = MovementState.IDLE
	if _chassis:
		_chassis.rotation = 0.0
	if _turret:
		_turret.global_rotation = 0.0


## Inject a config directly (tests / alternate tuning). Production reads from
## ConfigCatalog in _ready.
func test_set_config(config: TankMovementConfig) -> void:
	_config = config


# ---------------------------------------------------------------------------

func _load_config() -> void:
	if _config != null:
		return
	var cfg: BaseConfig = ConfigCatalog.get_typed(&"tank_movement", TankMovementConfig)
	if cfg != null and cfg is TankMovementConfig:
		_config = cfg as TankMovementConfig
	else:
		# Last-resort safe default so the tank is still tunable if catalog load
		# failed. Logged; production config should always be present.
		push_warning("Tank: tank_movement config not found in catalog; using defaults")
		_config = TankMovementConfig.new()


func _publish_state() -> void:
	speed = velocity.length()
	# Drift intensity: lateral speed relative to facing (0 in straight travel).
	var lateral: float = abs(velocity.cross(facing))
	drift_intensity = lateral / max(speed, 0.001)
