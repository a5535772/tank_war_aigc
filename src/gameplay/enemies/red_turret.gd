class_name RedTurret
extends StaticBody2D

## Stationary red turret enemy (phase-2 baseline threat).
##
## Aims at the first node in the "player" group with a slow turn rate, then fires
## a parriable red bullet on [fire_interval]. It owns a DamageableComponent2D
## child so the main gun can damage it; on death it queues free and emits
## [died]. Enemy bullets use instigator_player_id = -1 so they are not treated as
## same-faction and can hit the player. They are also marked parriable for the
## Duang system (phase 3).

const BULLET_SCENE := preload("res://src/gameplay/weapons/bullet.tscn")

# Visual constants (vertical-slice main.gd:94-95).
const C_ENEMY := Color("#FF5A3C")
const C_ENEMY_DARK := Color("#B23020")
const BODY_R := 24.0  # matches CollisionShape2D

signal died(turret: RedTurret)

var _config: TurretConfig = null
var _aim: float = 0.0
var _fire_timer: float = 0.0
var _target: Node2D = null
var _dead: bool = false

@onready var _turret_pivot: Node2D = $turret_pivot
@onready var _damageable: DamageableComponent2D = $DamageableComponent2D


func _ready() -> void:
	var cfg: BaseConfig = ConfigCatalog.get_typed(&"turret_enemy", TurretConfig)
	if cfg != null and cfg is TurretConfig:
		_config = cfg as TurretConfig
	else:
		push_warning("RedTurret: 'turret_enemy' config not found; using defaults")
		_config = TurretConfig.new()
	if _damageable != null:
		_damageable.max_health = _config.max_health
		_damageable.entity_died.connect(_on_entity_died)
	# Stagger first shots so a cluster doesn't all fire on the same frame.
	_fire_timer = randf_range(0.4, _config.fire_interval)
	add_to_group("enemy")
	# Hide placeholder ColorRects; _draw paints the validated prototype look.
	for sp in ["BodySprite", "turret_pivot/Barrel"]:
		var n: Node = get_node_or_null(sp)
		if n != null:
			n.visible = false
	queue_redraw()


func _physics_process(delta: float) -> void:
	if _dead or _config == null:
		return
	_acquire_target()
	if _target == null or not is_instance_valid(_target):
		return
	var desired: float = global_position.angle_to_point(_target.global_position)
	_aim = _lerp_angle(_aim, desired, clamp(_config.aim_rate * delta, 0.0, 1.0))
	if _turret_pivot != null:
		_turret_pivot.rotation = _aim
	_fire_timer -= delta
	if _fire_timer <= 0.0:
		_fire_timer = _config.fire_interval
		_fire()
	queue_redraw()


func _draw() -> void:
	# Enemy body (vertical-slice main.gd:973-974): dark outer ring + red body.
	draw_circle(Vector2.ZERO, BODY_R + 3.0, C_ENEMY_DARK)
	draw_circle(Vector2.ZERO, BODY_R, C_ENEMY)
	# Barrel + muzzle dot (vertical-slice main.gd:982-984), aimed along _aim.
	var btip: Vector2 = Vector2.RIGHT.rotated(_aim) * (BODY_R + 12.0)
	draw_line(Vector2.ZERO, btip, C_ENEMY_DARK, 8.0)
	draw_circle(btip, 4.0, C_ENEMY_DARK)


## Test seam.
func test_set_config(config: TurretConfig) -> void:
	_config = config
	if _damageable != null:
		_damageable.max_health = config.max_health


func get_player_index() -> int:
	# Enemies are not players; return -1 so friendly-fire rules never apply.
	return -1


func on_death() -> void:
	# Called by DamageableComponent2D after the killing blow.
	if _dead:
		return
	_dead = true
	died.emit(self)
	queue_free()


# ---------------------------------------------------------------------------

func _acquire_target() -> void:
	if _target != null and is_instance_valid(_target):
		return
	var players: Array = get_tree().get_nodes_in_group("player")
	if players.size() > 0:
		_target = players[0]


func _fire() -> void:
	var dir: Vector2 = Vector2.RIGHT.rotated(_aim)
	var muzzle: Vector2 = global_position + dir * (_config.body_radius + 8.0)
	var bullet: Bullet = BULLET_SCENE.instantiate() as Bullet
	get_tree().current_scene.add_child(bullet)
	bullet.global_position = muzzle
	bullet.configure(
		dir,
		_config.bullet_speed,
		_config.bullet_damage,
		self,
		-1,                 # instigator_player_id: enemy (non-player)
		CombatEventBus.allocate_action_id(),
		0,                  # weapon_type
		0,                  # feedback_profile (standard)
		_config.shots_parriable,
		_config.bullet_lifetime
	)


func _on_entity_died(_entity_id: int, _killer_id: int, _damage_type: int, _pos: Vector2) -> void:
	on_death()


func _lerp_angle(from: float, to: float, weight: float) -> float:
	return from + wrapf(to - from, -PI, PI) * weight
