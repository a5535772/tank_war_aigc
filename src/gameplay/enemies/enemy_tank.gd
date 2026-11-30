class_name EnemyTank
extends CharacterBody2D

## Mobile red-tank enemy (wave system vertical slice).
##
## Three-state machine:
##   PATROL — cruise on random headings, change direction on a timer or when
##            hitting a wall; turret sweeps slowly.
##   CHASE  — player is within detection_range AND line-of-sight is clear;
##            drive toward the player, aim the turret, fire parriable rounds.
##   DEAD   — killed; stops all behavior and waits for the death VFX (the
##            DamageableComponent2D already fired on_death, which frees us).
##
## Signals mirror RedTurret (died / fired) so the Arena can wire both enemy
## types with the same handlers. Enemy bullets use instigator_player_id = -1
## so friendly-fire never applies and the Duang parry can catch them.

const BULLET_SCENE := preload("res://src/gameplay/weapons/bullet.tscn")

signal died(tank: EnemyTank)
## Emitted each time the tank fires (muzzle world position), for enemy-gun SFX.
signal fired(muzzle: Vector2)

enum State { PATROL, CHASE, DEAD }

# Collision masks for the line-of-sight ray: walls + enemies + barrels all
# live on bit 2 (0x4) and block sight. We exclude self from the query.
const LOS_MASK := 4

var _config: EnemyTankConfig = null
var _state: int = State.PATROL

var _target: Node2D = null
var _aim: float = 0.0
var _fire_timer: float = 0.0

var _patrol_heading: float = 0.0
var _patrol_timer: float = 0.0
var _lost_sight_timer: float = 0.0
# Debounced LOS state — the raw per-frame ray flickers when another enemy
# crosses the line or the target grazes a wall edge; we only switch confirmed
# state after a short hold time so the lost-sight timer isn't reset every frame.
var _confirmed_los: bool = true
var _los_drop_timer: float = 0.0
var _los_gain_timer: float = 0.0
# Patrol stuck-escape bookkeeping: when the tank presses into a corner it
# slides along the wall tangent; if it still barely moves for several frames,
# a forced large turn breaks it out.
var _last_patrol_pos: Vector2 = Vector2.ZERO
var _stuck_frame_count: int = 0

var _dead: bool = false

@onready var _chassis: Node2D = $chassis_pivot
@onready var _turret: Node2D = $turret_pivot
@onready var _damageable: DamageableComponent2D = $DamageableComponent2D


func _ready() -> void:
	# Same top-down CharacterBody2D setup as the player Tank (MOTION_MODE_FLOATING;
	# velocity integrated manually, no built-in floor/slope logic).
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	floor_stop_on_slope = false

	var cfg: BaseConfig = ConfigCatalog.get_typed(&"enemy_tank", EnemyTankConfig)
	if cfg != null and cfg is EnemyTankConfig:
		_config = cfg as EnemyTankConfig
	else:
		push_warning("EnemyTank: 'enemy_tank' config not found; using defaults")
		_config = EnemyTankConfig.new()

	if _damageable != null:
		# Component _ready() ran first with the scene value; this moves cap AND
		# pool so config health drives spawn HP (buglist/done/combat/01).
		_damageable.apply_max_health(_config.max_health)
		_damageable.entity_died.connect(_on_entity_died)

	add_to_group("enemy")

	_patrol_heading = randf_range(0.0, TAU)
	_patrol_timer = randf_range(0.5, _config.patrol_change_interval)
	# Stagger first shots so a cluster doesn't all fire together.
	_fire_timer = randf_range(0.4, _config.fire_interval)


func _physics_process(delta: float) -> void:
	if _dead or _config == null:
		return
	# World freeze (powerups rule 16): enemies halt — no patrol/chase/aim/fire.
	if PowerupDirector.is_world_frozen():
		return
	_acquire_target()
	match _state:
		State.PATROL:
			_update_patrol(delta)
		State.CHASE:
			_update_chase(delta)
	_update_aim(delta)
	move_and_slide()


# ---------------------------------------------------------------------------
# Public API (duck-typed contract shared with RedTurret / Tank)

## Test seam.
func test_set_config(config: EnemyTankConfig) -> void:
	_config = config
	if _damageable != null:
		_damageable.apply_max_health(config.max_health)


## Enemies are not players; -1 keeps friendly-fire rules off.
func get_player_index() -> int:
	return -1


## Called by DamageableComponent2D after the killing blow.
func on_death() -> void:
	if _dead:
		return
	_dead = true
	_state = State.DEAD
	velocity = Vector2.ZERO
	died.emit(self)
	queue_free()


## Minimal knockback compatibility (DamageableComponent2D knockback path).
## Adds an instantaneous velocity kick; the patrol/chase integrators bleed it
## off naturally as they move_toward their target velocity.
func apply_external_force(direction: Vector2, force: float, _duration_ms: int,
		_source: StringName, _triggers_knockback: bool = false) -> void:
	if direction.length_squared() < 0.001 or force <= 0.0:
		return
	velocity += direction.normalized() * force * 0.02


# ---------------------------------------------------------------------------
# State updates

func _update_patrol(delta: float) -> void:
	# See if we can detect the player (distance + line of sight).
	# Acquisition uses the raw ray — responding fast when the player walks into
	# view is good; the debounce only applies to LOS loss while already chasing.
	if _target != null and is_instance_valid(_target):
		var dist: float = global_position.distance_to(_target.global_position)
		if dist <= _config.detection_range and _has_line_of_sight(_target):
			_state = State.CHASE
			_lost_sight_timer = 0.0
			_confirmed_los = true
			_los_drop_timer = 0.0
			_los_gain_timer = 0.0
			return

	# Wander: drive forward along patrol heading, pick a new one on a timer.
	_patrol_timer -= delta
	if _patrol_timer <= 0.0:
		_patrol_heading = randf_range(0.0, TAU)
		_patrol_timer = _config.patrol_change_interval

	# Resolve last frame's wall contact by sliding along the wall rather than
	# bouncing off its normal — bouncing + random jitter oscillated in concave
	# corners. The tangent is chosen to stay aligned with the current heading.
	var hit_wall := _slide_patrol_along_wall()

	# Stuck escape: if sliding still leaves us nearly stationary for several
	# frames (deep concave / corner), force a large random turn to break out.
	_update_patrol_stuck(hit_wall, delta)

	var target_vel: Vector2 = Vector2.RIGHT.rotated(_patrol_heading) * _config.move_speed * 0.55
	velocity = velocity.move_toward(target_vel, _config.acceleration * delta)
	_turn_chassis_to(_patrol_heading, delta)


## Read last frame's slide collisions and, if a wall was hit, rotate the patrol
## heading onto the wall tangent that best preserves the current travel direction
## (dot product with current heading >= 0). Returns true if a wall contact was
## found. Tangent sliding lets the tank follow a wall around a concave corner
## instead of ricocheting between its two faces.
func _slide_patrol_along_wall() -> bool:
	for i in get_slide_collision_count():
		var col: KinematicCollision2D = get_slide_collision(i)
		var n: Vector2 = col.get_normal()
		# The two directions along the wall; pick the one going the way we were.
		var t1: Vector2 = n.rotated(PI * 0.5)
		var t2: Vector2 = -t1
		var fwd: Vector2 = Vector2.RIGHT.rotated(_patrol_heading)
		var tangent: Vector2 = t1 if t1.dot(fwd) >= t2.dot(fwd) else t2
		_patrol_heading = tangent.angle()
		_patrol_timer = _config.patrol_change_interval
		# Bleed off the into-the-wall component so we don't keep grinding.
		velocity = velocity.slide(n) * 0.6
		return true
	return false


## Track how far the patrolling tank actually moves. When it stays within
## [wall_stuck_min_distance] for [wall_stuck_threshold_frames] consecutive
## contact frames, pick a large random turn (away from the wall) and reset the
## counter — the safety net for corners the tangent slide can't walk out of.
func _update_patrol_stuck(hit_wall: bool, _delta: float) -> void:
	if hit_wall:
		var moved: float = global_position.distance_to(_last_patrol_pos)
		if moved < _config.wall_stuck_min_distance:
			_stuck_frame_count += 1
		else:
			_stuck_frame_count = 0
		if _stuck_frame_count >= _config.wall_stuck_threshold_frames:
			_patrol_heading = randf_range(0.0, TAU)
			_patrol_timer = _config.patrol_change_interval
			_stuck_frame_count = 0
	else:
		_stuck_frame_count = 0
	_last_patrol_pos = global_position


func _update_chase(delta: float) -> void:
	if _target == null or not is_instance_valid(_target):
		_state = State.PATROL
		return

	var to_player: Vector2 = _target.global_position - global_position
	var dist: float = to_player.length()
	var raw_los: bool = _has_line_of_sight(_target)
	_update_confirmed_los(raw_los, delta)

	# Out of range is an immediate give-up; LOS loss is debounced so a friendly
	# crossing the beam or grazing cover doesn't instantly drop the chase.
	if dist > _config.detection_range * 1.2 or not _confirmed_los:
		# Out of range / lost sight — wait, then return to patrol.
		_lost_sight_timer += delta
		if _lost_sight_timer >= _config.lost_target_timeout:
			_state = State.PATROL
			_patrol_heading = randf_range(0.0, TAU)
			_patrol_timer = _config.patrol_change_interval
			return
	else:
		_lost_sight_timer = 0.0

	# Keep a preferred standoff so the tank doesn't drive onto the player.
	var desired_dir: Vector2 = to_player / max(dist, 0.001)
	var target_speed: float = _config.move_speed
	if dist < 180.0:
		target_speed *= 0.2
	var target_vel: Vector2 = desired_dir * target_speed
	velocity = velocity.move_toward(target_vel, _config.acceleration * delta)
	_turn_chassis_to(desired_dir.angle(), delta)

	# Fire on interval (aim is handled in _update_aim, which points the turret).
	# Gating on confirmed LOS prevents shooting the wall a friendly is standing
	# in front of, while still allowing fire the instant sight is confirmed.
	_fire_timer -= delta
	if _fire_timer <= 0.0 and _confirmed_los:
		_fire_timer = _config.fire_interval
		_fire()


## Debounce the raw per-frame LOS ray into a stable confirmed state.
## A blocked ray must hold for [los_drop_confirmed_time] before we accept LOS
## as lost; a clear ray must hold for [los_gain_confirmed_time] before we
## accept it as regained. This filters single-frame flicker from enemies
## crossing the beam or the target grazing a wall edge.
func _update_confirmed_los(raw_los: bool, delta: float) -> void:
	if raw_los == _confirmed_los:
		# Stable — reset the opposing edge timer.
		_los_drop_timer = 0.0
		_los_gain_timer = 0.0
		return
	if raw_los:
		# Currently blocked, ray just cleared — wait for confirmation.
		_los_gain_timer += delta
		_los_drop_timer = 0.0
		if _los_gain_timer >= _config.los_gain_confirmed_time:
			_confirmed_los = true
			_los_gain_timer = 0.0
	else:
		# Currently clear, ray just blocked — wait for confirmation.
		_los_drop_timer += delta
		_los_gain_timer = 0.0
		if _los_drop_timer >= _config.los_drop_confirmed_time:
			_confirmed_los = false
			_los_drop_timer = 0.0


func _update_aim(delta: float) -> void:
	# Turret aims at the player in CHASE; in PATROL it slowly sweeps around so
	# the tank looks alive. Aim rate mirrors RedTurret for a consistent feel.
	var desired: float = _aim
	if _state == State.CHASE and _target != null and is_instance_valid(_target):
		desired = global_position.angle_to_point(_target.global_position)
	else:
		# Slow continuous sweep.
		desired = _aim + delta * 0.4
	_aim = _lerp_angle(_aim, desired, clamp(_config.aim_rate * delta, 0.0, 1.0))
	if _turret != null:
		_turret.rotation = _aim


func _turn_chassis_to(heading: float, delta: float) -> void:
	if _chassis == null:
		return
	var cur: float = _chassis.rotation
	_chassis.rotation = _lerp_angle(cur, heading,
		clamp(_config.body_turn_rate * delta, 0.0, 1.0))


# ---------------------------------------------------------------------------
# Firing / targeting

func _fire() -> void:
	var dir: Vector2 = Vector2.RIGHT.rotated(_aim)
	var muzzle: Vector2 = global_position + dir * (_config.body_radius + 10.0)
	var bullet: Bullet = BULLET_SCENE.instantiate() as Bullet
	get_tree().current_scene.add_child(bullet)
	bullet.global_position = muzzle
	bullet.configure(
		dir,
		_config.bullet_speed,
		_config.bullet_damage,
		self,
		-1,                                  # instigator_player_id: enemy
		CombatEventBus.allocate_action_id(),
		0,                                   # weapon_type
		0,                                   # feedback_profile (standard)
		_config.shots_parriable,
		_config.bullet_lifetime
	)
	fired.emit(muzzle)


func _acquire_target() -> void:
	if _target != null and is_instance_valid(_target):
		return
	var players: Array = get_tree().get_nodes_in_group("player")
	if players.size() > 0:
		_target = players[0]


## True if a straight ray to [target] is clear of walls. Other enemies (which
## share collision layer 0x4 with walls) are *penetrated*: a friendly crossing
## the line must not blind this tank. Up to [los_max_enemy_penetrations] enemies
## are passed through; a wall beyond them still blocks.
##
## The ray origin is offset from the tank center along the target direction by
## body_radius + 2px so the ray starts at the hull edge, reducing self/edge
## geometric flicker. Uses the direct physics state (one ray per hop).
func _has_line_of_sight(target: Node2D) -> bool:
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	var to: Vector2 = target.global_position
	var dir: Vector2 = (to - global_position).normalized()
	var from: Vector2 = global_position + dir * (_config.body_radius + 2.0)
	var exclude: Array[RID] = [get_rid()]
	var max_passes: int = _config.los_max_enemy_penetrations + 1
	for i in max_passes:
		var query := PhysicsRayQueryParameters2D.create(
			from, to, LOS_MASK, exclude)
		query.collide_with_areas = false
		query.collide_with_bodies = true
		var result: Dictionary = space.intersect_ray(query)
		if result.is_empty():
			return true
		var collider: Object = result.get("collider", null)
		if collider is Node and (collider as Node).is_in_group("enemy"):
			# Penetrate this enemy: exclude its RID and restart the ray just
			# past the hit point so we can see what's behind it.
			var hit_rid: RID = result.get("rid", RID())
			if hit_rid.is_valid():
				exclude.append(hit_rid)
			from = result.get("position", from) + dir * 0.5
			continue
		# Hit a wall (or non-enemy body) — sight is blocked.
		return false
	return false


# ---------------------------------------------------------------------------

func _on_entity_died(_entity_id: int, _killer_id: int, _damage_type: int, _pos: Vector2) -> void:
	on_death()


func _lerp_angle(from: float, to: float, weight: float) -> float:
	return from + wrapf(to - from, -PI, PI) * weight
