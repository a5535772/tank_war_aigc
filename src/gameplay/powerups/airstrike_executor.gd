class_name AirstrikeExecutor
extends RefCounted

## Stateless executor for the AIRSTRIKE pickup (#6 power-ups rule 15, ADR-0018).
##
## Follows the ADR-0016 decision/placement split: the PowerupDirector (an
## autoload with no scene-tree ownership) only decides WHEN a strike happens
## and emits `airstrike_requested`; the Arena owns the player node and invokes
## this executor. Keeping the executor a static RefCounted makes the whole
## strike — group traversal, damage profile, elite handling — unit-testable
## without booting an Arena.
##
## Hard rules (GDD rule 15):
## - Every LIVE member of the "enemy" group is hit through the full
##   take_damage() death path with EXPLOSION damage and feedback_profile 5
##   (AIRSTRIKE), so wave counting, energy (flat third tier, #13) and the
##   profile-5 drop filter all engage via the existing pipeline.
## - Normal enemies take `lethal_amount` (DamageConfig.max_damage_per_hit);
##   elites/bosses take the flat `heavy_damage` (PickupConfig, 50) at full
##   factor. The elite predicate is injected — no elites exist in the MVP,
##   production passes the M3 seam (defaults to "none").
## - The "explosives" group is NEVER traversed or detonated by the strike
##   itself (chained explosions only happen through ordinary damage).
## - The player is never a target (players are not in the "enemy" group).
## - All executions share ONE action_id: one combat action, one energy
##   settlement batch, one (merged) explosion hit-stop.

## Matches Resources.AIRSTRIKE_FEEDBACK_PROFILE / PowerupDirector
## .FEEDBACK_PROFILE_AIRSTRIKE; duplicated here to keep this executor pure
## (no autoload dependency, like PickupSpawnPlanner).
const AIRSTRIKE_FEEDBACK_PROFILE := 5


## Execute the strike. `world` is any in-tree node (used to reach the scene
## tree); `instigator` is the firing player entity (attributes kills/energy
## and orients knockback); `is_elite(node) -> bool` identifies elites (M3
## seam; an invalid Callable means "no elites").
static func execute(world: Node, instigator: Node2D, action_id: int,
		lethal_amount: float, heavy_damage: float,
		is_elite: Callable = Callable()) -> void:
	# Snapshot the group: take_damage() can free enemies mid-iteration.
	var enemies: Array = world.get_tree().get_nodes_in_group("enemy").duplicate()
	for node in enemies:
		if not (node is Node) or not is_instance_valid(node):
			continue
		var comp := _find_damageable(node)
		if comp == null or comp.is_dead:
			continue
		var entity: Node2D = node if node is Node2D else null
		var hit_pos: Vector2 = entity.global_position if entity != null else Vector2.ZERO
		var elite: bool = is_elite.is_valid() and bool(is_elite.call(node))
		var amount: float = heavy_damage if elite else lethal_amount
		# Radial knockback away from the calling player; zero vector is fine
		# when geometry is unavailable (component tolerates it).
		var hit_normal: Vector2 = Vector2.ZERO
		if entity != null and is_instance_valid(instigator):
			hit_normal = (entity.global_position - instigator.global_position).normalized()
		comp.take_damage(
			amount,
			instigator,
			instigator,
			DamageEvent.DamageType.EXPLOSION,
			hit_pos,
			false,              # is_weakpoint
			-1.0,               # knockback_override (damage-derived default)
			hit_normal,
			0,                  # weapon_type (not a weapon fire)
			-1,                 # dash_id
			action_id,          # shared across the whole strike
			-1,                 # batch_id (no barrel-chain batch)
			AIRSTRIKE_FEEDBACK_PROFILE,
			0.0,                # explosion_distance (point-blank, full factor)
			0.0,                # explosion_radius
		)


# Same entity walk as Bullet._find_damageable: the group node may be the
# damageable root, an entity root owning the component as a child, or (one
# level up) a child of that root.
static func _find_damageable(node: Node) -> DamageableComponent2D:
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
