class_name Bomber
extends CharacterBody2D

## Bomber (自爆冲撞车) — vertical-slice third enemy (design/gdd/bomber-enemy.md).
##
## A gunless, fast melee enemy that spawns and immediately charges the player.
## It carries an ExplosiveComponent (a barrel on its back) and detonates it in
## two cases:
##   1. It is destroyed by damage (on_death reparents the barrel off the body so
##      the blast and its chain survive the queue_free).
##   2. It touches the player (contact in move_and_slide), dealing point-blank
##      explosion damage.
##
## It cannot fire and has no patrol/LOS states — only CHASE and DEAD. It is not
## parriable (body ram, not a bullet). It joins the "enemy" group and exposes
## the same died signal / get_player_index contract as RedTurret/EnemyTank so
## the Arena can wire it uniformly.

signal died(bomber: Bomber)

var _config: BomberConfig = null
var _target: Node2D = null
var _dead: bool = false
## True once we have handed our barrel to the ExplosionSystem (prevents the
## explosion's self-damage path from re-arming a second detonation).
var _exploded: bool = false

# Wall-slide steering (AI follow-up). Instead of pathfinding, the bomber does a
# reckless slide: when move_and_slide reports a non-player wall hit, it keeps a
# deflected [_steer_heading] and grinds along the cover, flipping deflection
# side if it stays pinned long enough. When nothing is in the way it charges
# straight at the player again.
var _steer_heading: Vector2 = Vector2.ZERO
var _wall_stuck_timer: float = 0.0
var _slide_turn_timer: float = 0.0
## +1 / -1 — which side we deflect toward while sliding.
var _wall_handedness: int = 1

@onready var _chassis: Sprite2D = $chassis_pivot/ChassisSprite
@onready var _damageable: DamageableComponent2D = $DamageableComponent2D
@onready var _explosive: ExplosiveComponent = $ExplosiveComponent


func _ready() -> void:
	# Same top-down CharacterBody2D setup as the player / EnemyTank.
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	floor_stop_on_slope = false

	var cfg: BaseConfig = ConfigCatalog.get_typed(&"bomber", BomberConfig)
	if cfg != null and cfg is BomberConfig:
		_config = cfg as BomberConfig
	else:
		push_warning("Bomber: 'bomber' config not found; using defaults")
		_config = BomberConfig.new()

	if _damageable != null:
		# Component _ready() ran first with the scene value; this moves cap AND
		# pool so config health drives spawn HP (buglist/done/combat/01).
		_damageable.apply_max_health(_config.max_health)
		_damageable.entity_died.connect(_on_entity_died)

	add_to_group("enemy")


func _physics_process(delta: float) -> void:
	if _dead or _config == null:
		return
	# World freeze (powerups rule 16): the bomber halts and cannot ram.
	if PowerupDirector.is_world_frozen():
		return
	_acquire_target()
	if _target == null or not is_instance_valid(_target):
		move_and_slide()
		return

	var to_player: Vector2 = _target.global_position - global_position
	var dist: float = to_player.length()
	var dir: Vector2 = to_player / max(dist, 0.001)

	# While pinned to a wall, hold the deflected slide heading instead of
	# charging straight into cover; otherwise run directly at the player.
	var desired: Vector2 = dir
	if _steer_heading.length_squared() > 0.01:
		desired = _steer_heading

	var target_vel: Vector2 = desired * _config.move_speed
	velocity = velocity.move_toward(target_vel, _config.acceleration * delta)

	# Steer the body toward the travel direction.
	var _chassis_pivot := get_node_or_null("chassis_pivot") as Node2D
	if _chassis_pivot != null:
		var cur: float = _chassis_pivot.rotation
		_chassis_pivot.rotation = _lerp_angle(cur, desired.angle(),
			clamp(_config.body_turn_rate * delta, 0.0, 1.0))

	_update_warning(dist)
	move_and_slide()
	_process_contacts(delta, dir)


# ---------------------------------------------------------------------------
# Public API (duck-typed contract shared with RedTurret / EnemyTank)

## Enemies are not players; -1 keeps friendly-fire rules off.
func get_player_index() -> int:
	return -1


## Called by DamageableComponent2D after the killing blow. Detonates the barrel
## (unless contact already did), then frees the body.
func on_death() -> void:
	if _dead:
		return
	_dead = true
	velocity = Vector2.ZERO
	died.emit(self)
	if not _exploded:
		_detonate(global_position)
	else:
		queue_free()


## Minimal knockback compatibility (DamageableComponent2D knockback path).
func apply_external_force(direction: Vector2, force: float, _duration_ms: int,
		_source: StringName, _triggers_knockback: bool = false) -> void:
	if direction.length_squared() < 0.001 or force <= 0.0:
		return
	velocity += direction.normalized() * force * 0.02


## Test seam.
func test_set_config(config: BomberConfig) -> void:
	_config = config
	if _damageable != null:
		_damageable.apply_max_health(config.max_health)


# ---------------------------------------------------------------------------
# Internal

func _acquire_target() -> void:
	if _target != null and is_instance_valid(_target):
		return
	var players: Array = get_tree().get_nodes_in_group("player")
	if players.size() > 0:
		_target = players[0]


## Pulse the chassis red within warn_distance — faster/brighter as it closes.
func _update_warning(dist: float) -> void:
	if _chassis == null or _config == null:
		return
	if dist >= _config.warn_distance:
		_chassis.modulate = Color.WHITE
		return
	var closeness: float = 1.0 - clamp(dist / _config.warn_distance, 0.0, 1.0)
	var freq: float = lerp(6.0, 18.0, closeness)
	var pulse: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.001 * freq)
	var red: float = lerp(1.0, 1.6, closeness * pulse)
	_chassis.modulate = Color(red, lerp(1.0, 0.4, closeness * pulse),
		lerp(1.0, 0.4, closeness * pulse))


## After moving, resolve slide contacts: touching the player detonates; touching
## a wall/cover (a non-player body) engages the reckless wall-slide steering so
## the bomber grinds around the obstacle instead of parking on it.
func _process_contacts(delta: float, to_player_dir: Vector2) -> void:
	var hit_wall := false
	for i in get_slide_collision_count():
		var col: KinematicCollision2D = get_slide_collision(i)
		var collider: Object = col.get_collider()
		if not (collider is Node):
			continue
		if (collider as Node).is_in_group("player"):
			if not _exploded:
				_detonate(global_position)
			return
		# Any other body is terrain/cover — slide along it.
		hit_wall = true

	if hit_wall:
		_engage_wall_slide(delta, to_player_dir)
	else:
		# Clear path — drop the slide and charge straight again.
		_steer_heading = Vector2.ZERO
		_wall_stuck_timer = 0.0
		_slide_turn_timer = 0.0


## Start or maintain a wall slide: deflect the charge heading by a fixed angle
## to one side and grind along the cover. If we stay pinned for
## [wall_stuck_flip_time] without clearing, flip deflection side and try the
## other way (handles L/U-shaped corners).
func _engage_wall_slide(delta: float, to_player_dir: Vector2) -> void:
	_wall_stuck_timer += delta
	_slide_turn_timer -= delta
	if _wall_stuck_timer >= _config.wall_stuck_flip_time:
		_wall_handedness *= -1
		_wall_stuck_timer = 0.0
		_slide_turn_timer = 0.0
	if _steer_heading.length_squared() < 0.01 or _slide_turn_timer <= 0.0:
		var angle: float = _config.wall_slide_turn_angle * float(_wall_handedness)
		_steer_heading = to_player_dir.rotated(angle).normalized()
		_slide_turn_timer = _config.wall_slide_turn_interval


## Hand the barrel off to the scene root (keeping its world transform) and
## trigger it through the frozen ADR-0013 entry point. The body is freed; the
## ExplosionSystem owns the barrel from here on (fuse walk + chain).
func _detonate(at: Vector2) -> void:
	if _exploded:
		return
	_exploded = true
	var barrel: ExplosiveComponent = _explosive
	if barrel != null and is_instance_valid(barrel):
		# Reparent before triggering so queue_free() of this body doesn't free
		# a mid-chain explosive. keep_global_transform preserves world position.
		var world_pos: Vector2 = barrel.global_position
		var parent: Node = get_parent()
		if parent != null:
			barrel.reparent(parent)
			barrel.global_position = world_pos
		barrel.trigger_explosion(
			self,
			at,
			null,
			-1, -1, -1,
			at,
		)
	# If we are still alive (contact ram, not yet killed by our own blast), stop
	# behaving and free once signals this frame have settled. The explosion will
	# kill the DamageableComponent too, but on_death guards on _exploded.
	if not _dead:
		_dead = true
		died.emit(self)
	call_deferred("queue_free")


func _on_entity_died(_entity_id: int, _killer_id: int, _damage_type: int, _pos: Vector2) -> void:
	on_death()


func _lerp_angle(from: float, to: float, weight: float) -> float:
	return from + wrapf(to - from, -PI, PI) * weight
