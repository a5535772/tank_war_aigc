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

# Bullet art by owner (Kenney topdownTanksRedux — licensed, source in leo_files).
const TEX_PLAYER := preload("res://assets/art/weapons/bulletBlue1.png")
const TEX_ENEMY := preload("res://assets/art/weapons/bulletRed1.png")
# Reflected rounds reuse the player's own blue (tank color) but are drawn
# bolder so a reflected volley reads clearly among normal fire.
const TEX_PARRY := preload("res://assets/art/weapons/bulletBlue1.png")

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
## Hit-detection radius used by arena barrel collision (collision lives on shape).
@export var visual_radius: float = 4.0

var _velocity: Vector2 = Vector2.ZERO
var _hit: bool = false
var _is_reflected: bool = false
var _config: MainGunConfig = null

@onready var _sprite: Sprite2D = $Sprite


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
	_apply_visual()


func _physics_process(delta: float) -> void:
	# Enemy rounds freeze in the world (rule 16); player/reflected rounds keep
	# flying. Early-returning skips the lifetime decrement too, so a frozen enemy
	# round neither moves nor despawns.
	if PowerupDirector.is_world_frozen() and instigator_player_id < 0:
		return
	position += _velocity * delta
	lifetime -= delta
	if lifetime <= 0.0:
		queue_free()


## Point the bullet sprite along travel and pick the owner's tint. Reflected
## rounds are bigger (vertical-slice main.gd:510). +90°: the Kenney bullet art
## points tip-up by default (same convention as body/barrel), so rotate it onto
## the travel axis.
func _apply_visual() -> void:
	if _sprite == null:
		return
	_sprite.rotation = direction.angle() + PI / 2.0
	_sprite.texture = TEX_PARRY if _is_reflected \
		else (TEX_PLAYER if instigator_player_id >= 0 else TEX_ENEMY)
	_sprite.scale = Vector2(3.2, 3.2) if _is_reflected else Vector2(2.0, 2.0)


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
	_apply_visual()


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
	_apply_visual()


# ---------------------------------------------------------------------------

func _on_body_entered(body: Node) -> void:
	_try_hit(body)


func _on_area_entered(area: Node) -> void:
	_try_hit(area)


func _try_hit(node: Node) -> void:
	if _hit:
		return
	# Frozen enemy rounds hover harmlessly. The _physics_process guard already
	# halts their motion, but body_entered still fires when the player steps onto
	# a stopped round, so the damage entry itself must also skip (rule 16).
	if PowerupDirector.is_world_frozen() and instigator_player_id < 0:
		return
	# Ignore the firer's own faction (no self / same-player damage, CR-1).
	# Equal non-player indices (-1) also skip so enemy rounds don't hit other
	# enemies; neutral destructibles simply don't implement get_player_index().
	if node.has_method("get_player_index"):
		if int(node.get_player_index()) == instigator_player_id:
			return
	var comp: DamageableComponent2D = _find_damageable(node)
	if comp == null:
		# Spent on non-damageable geometry (walls / props). Spark + bullet hole.
		if node is CollisionObject2D and (node.collision_layer & 0x4) != 0:
			var n: Vector2 = -direction
			if node is Node2D:
				var to_wall: Vector2 = (node as Node2D).global_position - global_position
				if to_wall.length_squared() > 0.001:
					n = -to_wall.normalized()
			CombatEventBus.projectile_impacted.emit(global_position, n, instigator_player_id >= 0)
			_hit = true
			# F-2: a wall hit still shells around the impact point (no entity
			# was hit, so no exclusion).
			_maybe_trigger_shell_explosion(null)
			queue_free()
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
	# A round keeps flying after its firer is gone (enemy bullets live 2-3s, so
	# the firing enemy can be freed mid-flight). take_damage() tolerates a null
	# instigator, but passing a freed Object into its Node-typed arg raises a
	# type error, so normalize a defunct instigator to null. The round still
	# deals full damage — a dying enemy's last shot is still a threat.
	var safe_instigator: Node = instigator if is_instance_valid(instigator) else null
	comp.take_damage(
		damage,
		safe_instigator,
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
	# F-2: a player Lv2+ star-shell round detonates a mini-blast around the hit,
	# excluding the directly-hit entity (no single-shot double-dip).
	_maybe_trigger_shell_explosion(entity_root)
	queue_free()


## F-2 (M2 story 8): if this round is a player Lv2+ star-shell shot, detonate a
## virtual mini-blast at the impact point. [exclude] is the entity directly hit
## (excluded from the blast set); a wall hit passes null so the shell still
## bursts around the wall point.
##
## Gates (all must pass, else no blast):
##   * player-owned round (instigator_player_id >= 0)
##   * not reflected (a Duang parry is not the firer's own star-shell shot)
##   * star level >= 2 (F-2)
## Enemy rounds and Lv1 rounds fall through with no blast.
func _maybe_trigger_shell_explosion(exclude: Node2D) -> void:
	if instigator_player_id < 0:
		return
	if _is_reflected:
		return
	if PowerupDirector.get_star_level() < 2:
		return
	var cfg: PickupConfig = PowerupDirector.get_pickup_config()
	ExplosionSystem.apply_shell_explosion(
		global_position,
		damage,
		cfg.star_shell_blast_radius,
		instigator if is_instance_valid(instigator) else null,
		self,
		action_id,
		exclude,
		cfg.star_shell_barrel_trigger_radius,
	)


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
