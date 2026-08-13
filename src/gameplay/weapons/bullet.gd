class_name Bullet
extends Area2D

## Straight-line projectile for the main gun (Primary Weapon #2).
##
## Kinematic-style: velocity is integrated manually in _physics_process (no
## RigidBody2D so speed/direction are fully authoritative). On overlap with a
## damageable body it calls DamageableComponent2D.take_damage() once and frees
## itself. Faction is decided by [instigator_player_id]: player bullets ignore
## the player and hit enemies; enemy bullets hit the player. The bullet carries
## the firing [action_id] so the whole shot chain shares one ID for Resources.

# Bullet colors by owner (vertical-slice main.gd:97-99).
const C_PLAYER_BULLET := Color("#E8F1FF")
const C_ENEMY_BULLET := Color("#FF7A4D")
const C_PARRY := Color("#FFD700")

## Direction of travel (unit vector), set by the weapon at spawn.
var direction: Vector2 = Vector2.RIGHT
## Travel speed in px/s.
var speed: float = 950.0
## Damage dealt on a clean hit.
var damage: float = 18.0
## Stable player slot of the firer (-1 for non-player / enemy).
var instigator_player_id: int = -1
## The Node that fired (used as the damage instigator for knockback/position).
var instigator: Node = null
## Action chain ID from CombatEventBus (shared by the whole shot).
var action_id: int = -1
## DamageEvent.weapon_type.
var weapon_type: int = 0
## DamageEvent.feedback_profile (0 = standard, 4 = laser, etc.).
var feedback_profile: int = 0
## Seconds before the bullet despawns.
var lifetime: float = 1.6
## Whether this bullet can be caught by a Duang parry (enemy fire is parriable).
var parriable: bool = false
## Visual radius for debug ColorRect (collision radius lives on the shape).
@export var visual_radius: float = 4.0

var _velocity: Vector2 = Vector2.ZERO
var _hit: bool = false
var _is_reflected: bool = false
var _config: MainGunConfig = null


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	area_entered.connect(_on_area_entered)
	# The Duang parry queries the "projectiles" group (manual-distance fallback
	# per ADR-0012); every bullet joins it regardless of who fired it.
	add_to_group("projectiles")
	# Config is optional — the weapon sets speed/damage directly at spawn.
	var cfg: BaseConfig = ConfigCatalog.get_typed(&"main_gun", MainGunConfig)
	if cfg != null and cfg is MainGunConfig:
		_config = cfg as MainGunConfig
	_velocity = direction * speed


func _physics_process(delta: float) -> void:
	position += _velocity * delta
	lifetime -= delta
	if lifetime <= 0.0:
		queue_free()


func _draw() -> void:
	# Owner-tinted halo + body (vertical-slice main.gd:986-992).
	var col: Color
	var r: float = 4.0  # matches CollisionShape2D radius
	if _is_reflected:
		col = C_PARRY
		r = 6.0  # reflected rounds are larger (main.gd:510)
	elif instigator_player_id >= 0:
		col = C_PLAYER_BULLET
	else:
		col = C_ENEMY_BULLET
	draw_circle(Vector2.ZERO, r + 3.0, Color(col.r, col.g, col.b, 0.35))  # halo
	draw_circle(Vector2.ZERO, r, col)  # body
	if _is_reflected:
		draw_circle(Vector2.ZERO, 3.0, Color(1.0, 1.0, 1.0, 0.9))  # white core


## Configure the bullet after instantiation (called by the firing weapon).
func configure(dir: Vector2, spd: float, dmg: float, firer: Node,
		firer_player_id: int, act_id: int, wpn_type: int, profile: int,
		is_parriable: bool = false, life: float = 1.6) -> void:
	direction = dir.normalized()
	speed = spd
	damage = dmg
	instigator = firer
	instigator_player_id = firer_player_id
	action_id = act_id
	weapon_type = wpn_type
	feedback_profile = profile
	parriable = is_parriable
	lifetime = life
	_velocity = direction * speed
	# _draw paints the bullet; hide the placeholder ColorRect and refresh.
	var sprite: Node = get_node_or_null("Sprite")
	if sprite != null:
		sprite.visible = false
	queue_redraw()


## Destroy this bullet (e.g. laser clears orange parriable rounds — System #3 D.4).
func destroy() -> void:
	if _hit:
		return
	_hit = true
	queue_free()


## Reflect this bullet after a successful Duang parry (ADR-0012 D.4).
##
## Rewrites ownership to the parrying player, locks a NEW straight direction
## (the caller resolves the nearest living enemy once — no retracking), scales
## speed/damage, and marks the bullet so it cannot be parried a second time.
## The reflected bullet keeps its existing collision layer/mask; faction is
## decided by [instigator_player_id], which is now the parrying player's slot,
## so the existing same-faction guard routes it back at enemies.
func reflect(new_dir: Vector2, new_speed: float, new_damage: float,
		new_instigator: Node, new_player_id: int, new_action_id: int) -> void:
	direction = new_dir.normalized()
	speed = new_speed
	damage = new_damage
	instigator = new_instigator
	instigator_player_id = new_player_id
	action_id = new_action_id
	parriable = false
	_velocity = direction * speed
	_is_reflected = true
	var sprite: Node = get_node_or_null("Sprite")
	if sprite != null:
		sprite.visible = false
	queue_redraw()


# ---------------------------------------------------------------------------

func _on_body_entered(body: Node) -> void:
	_try_hit(body)


func _on_area_entered(area: Node) -> void:
	_try_hit(area)


func _try_hit(node: Node) -> void:
	if _hit:
		return
	# Ignore the firer's own faction (no self / same-player damage, CR-1).
	# Equal non-player indices (-1) also skip so enemy rounds don't hit other
	# enemies; neutral destructibles simply don't implement get_player_index().
	if node.has_method("get_player_index"):
		if int(node.get_player_index()) == instigator_player_id:
			return
	var comp: DamageableComponent2D = _find_damageable(node)
	if comp == null:
		return
	# DamageableComponent2D is a plain Node (no transform); the entity root
	# (Node2D) owns global_position. Pass it so hit_normal resolves correctly.
	if not (node is Node2D):
		return
	_apply_damage(comp, node)


func _apply_damage(comp: DamageableComponent2D, entity_root: Node2D) -> void:
	if _hit:
		return
	_hit = true
	var hit_normal: Vector2 = (entity_root.global_position - global_position).normalized()
	comp.take_damage(
		damage,
		instigator,
		self,
		DamageEvent.DamageType.DIRECT,
		global_position,
		false,          # is_weakpoint (weakpoint system lands later)
		-1.0,           # knockback_override (use damage-derived default)
		hit_normal,
		weapon_type,
		-1,             # dash_id
		action_id,
		-1,             # batch_id
		feedback_profile,
		0.0,            # explosion_distance (DIRECT damage = 0)
		0.0,            # explosion_radius   (DIRECT damage = 0)
	)
	queue_free()


func _find_damageable(node: Node) -> DamageableComponent2D:
	# The collider may be the damageable root, a direct child of an entity that
	# owns a DamageableComponent2D, or the component itself. Walk up at most one
	# level to the entity root, then search its children.
	if node is DamageableComponent2D:
		return node
	for child in node.get_children():
		if child is DamageableComponent2D:
			return child
	var parent: Node = node.get_parent()
	if parent != null:
		for child in parent.get_children():
			if child is DamageableComponent2D:
				return child
	return null
