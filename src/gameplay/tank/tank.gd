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

# Visual constants (vertical-slice main.gd:92-93, 29).
const C_PLAYER := Color("#1E5AFF")
const C_PLAYER_TURRET := Color("#8AB0FF")
const PLAYER_R := 22.0

# --- Public read-only state (ADR-0009) ---
var current_state: int = MovementState.IDLE
var facing: Vector2 = Vector2.RIGHT
var turret_dir: Vector2 = Vector2.RIGHT
var drift_intensity: float = 0.0
var speed: float = 0.0
var dash_cooldown_ratio: float = 0.0

# Which player slot this tank reads input for.
@export var player_slot: int = 0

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
	# Hide the placeholder ColorRects; _draw paints the validated prototype look.
	for sp in ["chassis_pivot/ChassisSprite", "turret_pivot/TurretSprite"]:
		var n: Node = get_node_or_null(sp)
		if n != null:
			n.visible = false
	queue_redraw()


func _physics_process(delta: float) -> void:
	var aim_dir: Vector2 = turret_dir
	# Resolve aim from the input frame (mouse aim in world space).
	var frame: PlayerInputFrame = InputReader.get_frame(player_slot)
	if frame != null and frame.has_aim:
		aim_dir = frame.aim_direction
	step_movement(frame.move if frame != null else Vector2.ZERO, aim_dir, delta)
	integrate_external_forces(delta)

	move_and_slide()
	_publish_state()
	queue_redraw()


func _draw() -> void:
	# Chassis layer (vertical-slice main.gd:996-999): dark outer ring + blue body
	# + turret hub, drawn in the chassis pivot frame so the hub turns with travel.
	var chassis_rot: float = _chassis.rotation if _chassis != null else 0.0
	draw_set_transform_matrix(Transform2D(chassis_rot, Vector2.ZERO))
	draw_circle(Vector2.ZERO, PLAYER_R + 3.0, Color(0.05, 0.1, 0.3))
	draw_circle(Vector2.ZERO, PLAYER_R, C_PLAYER)
	draw_rect(Rect2(PLAYER_R - 6.0, -3.0, 12.0, 6.0), C_PLAYER_TURRET)
	draw_circle(Vector2.ZERO, 9.0, C_PLAYER_TURRET)
	draw_set_transform_matrix(Transform2D())
	# Turret barrel (vertical-slice main.gd:1001-1004): line + white muzzle tip,
	# aimed along the turret pivot's global rotation.
	var turret_rot: float = _turret.global_rotation if _turret != null else 0.0
	var tip: Vector2 = Vector2.RIGHT.rotated(turret_rot) * (PLAYER_R + 14.0)
	draw_line(Vector2.ZERO, tip, C_PLAYER_TURRET, 7.0)
	draw_circle(tip, 3.5, Color.WHITE)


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
	var chassis_rot: float = _chassis.rotation if _chassis != null else facing.angle()
	if velocity.length() > _config.body_turn_min_speed:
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


## Test seam (TR-test-004): reset velocity/facing/state/forces.
func _test_reset() -> void:
	velocity = Vector2.ZERO
	_external_force = Vector2.ZERO
	_external_timer = 0.0
	facing = Vector2.RIGHT
	turret_dir = Vector2.RIGHT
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
