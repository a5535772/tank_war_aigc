extends Node

const ExplosionEvent = preload("res://src/gameplay/explosions/explosion_event.gd")
const ExplosionConfig = preload("res://src/gameplay/explosions/explosion_config.gd")
const ExplosiveComponent = preload("res://src/gameplay/explosions/explosive_component.gd")
const ExplosionQueryWrapper = preload("res://src/gameplay/explosions/explosion_query_wrapper.gd")

## ExplosionSystem — owner of the fuse-walk chain reaction and frame budgets.
##
## Autoload registered before game start. Runs at process_physics_priority = −100.
##
## Fuse-walk model (ported from vertical-slice main.gd:642-702): a player-ignited
## source barrel fuses for fuse_warn_sec, then blows; on detonation it ignites
## every still-idle barrel within chain_radius, each with a distance-scaled hop
## fuse (fuse_hop_delay_sec * clamp(d/chain_radius, 0.3, 1.0)). Damage settles
## when each barrel actually blows (not all up-front), so the blast visibly
## WALKS barrel-to-barrel and HP/energy follow the same order. The component
## state guard (IDLE -> EXPLODING at ignition) is the cross-chain/cross-parent
## authority: the first ignition claims a barrel; later parents skip it.
##
## The system never computes damage factors — it passes raw geometry to
## DamageableComponent2D.take_damage(), which owns F-7.

# --- Frame-level budgets (reset at −100 each physics frame) ---
var _raycast_quota_used: int = 0

# --- Per-chain detonation counter: action_id -> next detonation_order ---
var _chain_order: Dictionary = {}

# --- Injectable seams (tests) ---

## Physics query wrapper (production = real PhysicsDirectSpaceState2D).
var query: ExplosionQueryWrapper = null
## World2D reference for physics queries (null = use get_tree().root).
var _world_override: World2D = null

# --- Config (lazy-loaded) ---
var _config: ExplosionConfig = null

# Feedback profile conventions (mirror DamageEvent / ADR-0011/0013).
const PROFILE_EXPLOSION := 2
const PROFILE_LASER_BEAM := 4


func _ready() -> void:
	process_physics_priority = -100
	if query == null:
		query = ExplosionQueryWrapper.new()
	_load_config()


func _physics_process(delta: float) -> void:
	# Reset frame-level budgets before gameplay runs.
	_raycast_quota_used = 0
	CombatEventBus.clear_hitstop_triggering()

	# Tick every fusing barrel; detonate those whose fuse has elapsed. Snapshot
	# the group and sort by instance_id for deterministic within-frame order.
	var fusing: Array = []
	for exp in get_tree().get_nodes_in_group("explosives"):
		if is_instance_valid(exp) and exp is ExplosiveComponent:
			var barrel: ExplosiveComponent = exp as ExplosiveComponent
			if barrel.state == ExplosiveComponent.State.EXPLODING and barrel.fuse >= 0.0:
				fusing.append(barrel)
	fusing.sort_custom(func(a, b): return a.get_instance_id() < b.get_instance_id())
	for barrel in fusing:
		if not is_instance_valid(barrel):
			continue
		if barrel.state != ExplosiveComponent.State.EXPLODING or barrel.fuse < 0.0:
			continue
		barrel.fuse -= delta
		if barrel.fuse <= 0.0:
			_detonate_now(barrel)

	# Prune detonation counters for chains that have no fusing barrels left.
	if not _chain_order.is_empty():
		var active: Dictionary = {}
		for exp in get_tree().get_nodes_in_group("explosives"):
			if is_instance_valid(exp) and exp is ExplosiveComponent:
				var b: ExplosiveComponent = exp as ExplosiveComponent
				if b.state == ExplosiveComponent.State.EXPLODING and b.fuse >= 0.0:
					active[b.chain_action_id] = true
		var stale: Array = []
		for aid in _chain_order.keys():
			if not active.has(aid):
				stale.append(aid)
		for aid in stale:
			_chain_order.erase(aid)


# ---------------------------------------------------------------------------
# Public entry point (called by ExplosiveComponent.trigger_explosion)
# ---------------------------------------------------------------------------

## Ignite a barrel as the root of a fuse-walk chain. Called by
## ExplosiveComponent.trigger_explosion() AFTER it has transitioned
## IDLE -> EXPLODING (so concurrent callers no-op at the component guard).
##
## Signature frozen per ADR-0013 AC-Exp-30 (entry shape unchanged; the
## same-frame BFS has been replaced with a cross-frame fuse walk). A bullet-
## ignited root fuses for fuse_warn_sec; a laser-ignited root (profile
## LASER_BEAM) fuses for 0 and blows next tick, matching the prototype.
func ignite(
		source: ExplosiveComponent,
		instigator: Node,
		position: Vector2,
		config: ExplosionConfig,
		action_id: int = -1,
		override_batch_id: int = -1,
		feedback_profile_override: int = -1,
		instigator_position: Vector2 = Vector2.ZERO,
	) -> void:

	if action_id < 0:
		action_id = CombatEventBus.allocate_action_id()
	var profile: int = feedback_profile_override if feedback_profile_override >= 0 else PROFILE_EXPLOSION

	var instigator_pid: int = -1
	if is_instance_valid(instigator) and instigator.has_method("get_player_index"):
		instigator_pid = int(instigator.get_player_index())

	# Stamp chain context onto the root; children inherit it when ignited.
	source.chain_instigator = instigator
	source.chain_instigator_position = instigator_position
	source.chain_instigator_pid = instigator_pid
	source.chain_action_id = action_id
	source.chain_feedback_profile = profile
	source.chain_depth = 0
	source.chain_depth_limit = config.max_chain_depth
	source.chain_is_source = true
	source.chain_override_batch_id = override_batch_id

	# Root fuse: laser = immediate (prototype erases+explodes hit barrels at
	# once), bullet/player = readable wind-up so the chain can be set up/read.
	var fuse_time: float = 0.0 if profile == PROFILE_LASER_BEAM else config.fuse_warn_sec
	source.fuse = fuse_time
	source.fuse_max = fuse_time

	_chain_order[action_id] = 0


# ---------------------------------------------------------------------------
# Per-frame fuse tick + detonation
# ---------------------------------------------------------------------------

## Blow a barrel whose fuse has elapsed: apply damage, publish the event, then
## ignite still-idle neighbors with a distance-scaled hop fuse. This is the
## prototype _explode -> _ignite_barrel hop (main.gd:679-702), one barrel per
## call so the blast visibly walks.
func _detonate_now(barrel: ExplosiveComponent) -> void:
	var cfg: ExplosionConfig = barrel.config if barrel.config != null else _config
	if cfg == null:
		cfg = ExplosionConfig.new()

	var action_id: int = barrel.chain_action_id
	var order: int = int(_chain_order.get(action_id, 0))
	if order >= cfg.max_total_explosions_per_chain:
		# Hard cap reached for this chain: leave remaining barrels idle (they
		# can still be ignited separately). Free this spent barrel.
		barrel.state = ExplosiveComponent.State.DETONATED
		barrel.call_deferred("queue_free")
		return
	_chain_order[action_id] = order + 1

	var batch_id: int = barrel.chain_override_batch_id
	if batch_id < 0:
		batch_id = CombatEventBus.allocate_batch_id()

	var instigator: Node = barrel.chain_instigator
	# The instigator can be freed before this barrel's fuse elapses — a suicide
	# Bomber triggers its barrel and queue_frees itself in the same frame, but
	# the barrel detonates 0.22s later. Handing a freed Object to the typed
	# take_damage param would abort _detonate_now (no damage, no event, no chain,
	# and the barrel leaks as DETONATED). Collapse to null: take_damage already
	# guards null instigator (killer_id -1, no direction).
	if not is_instance_valid(instigator):
		instigator = null
	var instigator_position: Vector2 = barrel.chain_instigator_position
	var profile: int = barrel.chain_feedback_profile
	var instigator_pid: int = barrel.chain_instigator_pid

	# Spatial query: damageables + still-idle chain neighbors (raw geometry).
	var hits: Dictionary = _collect_hits(barrel, cfg)

	# HP mutates immediately when THIS barrel blows (not up-front for the whole
	# chain), so damage/energy settle in the same order the blast walks.
	barrel.state = ExplosiveComponent.State.DETONATED
	_apply_collected_hits(hits, batch_id, profile, action_id,
		instigator, barrel, instigator_position)

	_publish_explosion_event(
		barrel.global_position, cfg,
		barrel.chain_depth, order,
		batch_id, action_id, profile,
		instigator.get_instance_id() if is_instance_valid(instigator) else -1,
		instigator_pid,
		hits.get("damageable_count", 0),
		hits.get("inner_ring_count", 0),
		barrel.chain_is_source,
	)

	# Ignite idle chain neighbors with a distance-scaled hop fuse. The IDLE
	# guard in trigger_explosion makes the first parent to reach a neighbor
	# claim it (shortest hop wins), preventing cycles/double ignition.
	if barrel.chain_depth < barrel.chain_depth_limit and cfg.chain_radius > 0.0:
		var neighbors: Array = hits.get("chain_neighbors", [])
		for neighbor in neighbors:
			if not is_instance_valid(neighbor) or not neighbor is ExplosiveComponent:
				continue
			var nb: ExplosiveComponent = neighbor as ExplosiveComponent
			if nb.state != ExplosiveComponent.State.IDLE:
				continue
			var d: float = barrel.global_position.distance_to(nb.global_position)
			var hop: float = cfg.fuse_hop_delay_sec * clamp(d / cfg.chain_radius, 0.3, 1.0)
			# Claim + stamp BEFORE anything else (mirrors trigger_explosion).
			nb.state = ExplosiveComponent.State.EXPLODING
			nb.chain_instigator = instigator
			nb.chain_instigator_position = instigator_position
			nb.chain_instigator_pid = instigator_pid
			nb.chain_action_id = action_id
			nb.chain_feedback_profile = profile
			nb.chain_depth = barrel.chain_depth + 1
			nb.chain_depth_limit = barrel.chain_depth_limit
			nb.chain_is_source = false
			nb.chain_override_batch_id = -1
			nb.fuse = hop
			nb.fuse_max = hop
			nb.queue_redraw()

	# Free after this frame's signal consumers (+800 VFX) have read the event.
	barrel.call_deferred("queue_free")


# ---------------------------------------------------------------------------
# F.1 collect_hits (spatial query + occlusion) — ADR-0013 §Key Interfaces
# ---------------------------------------------------------------------------

## Query all damageable targets and chain neighbors within [explosive]'s radius.
## Returns Dictionary:
##   "damageables": Array[{node: Node2D, distance: float, occluded: bool}]
##   "chain_neighbors": Array[ExplosiveComponent]
##   "damageable_count": int
##   "inner_ring_count": int
func _collect_hits(explosive: ExplosiveComponent, config: ExplosionConfig) -> Dictionary:
	var pos: Vector2 = explosive.global_position
	var expl_radius: float = config.explosion_radius
	var inner_radius: float = expl_radius * config.explosion_inner_ratio

	# --- Query damageables within explosion_radius ---
	var damageables: Array = []
	var inner_ring_count: int = 0
	var world: World2D = _get_world()

	# Use group-based spatial query (deterministic, no collision layer dependency).
	var all_damageables: Array = get_tree().get_nodes_in_group("damageable")
	var ray_budget: int = config.max_raycasts_per_explosion
	var rays_used: int = 0

	for comp in all_damageables:
		if not is_instance_valid(comp) or not comp is DamageableComponent2D:
			continue
		var entity: Node = comp.get_parent()
		if not is_instance_valid(entity) or not entity is Node2D:
			continue
		var target_pos: Vector2 = (entity as Node2D).global_position
		var dist: float = pos.distance_to(target_pos)
		if dist > expl_radius:
			continue

		var occluded: bool = false
		if config.occlusion_raycast and rays_used < ray_budget and _claim_raycast_quota(config):
			rays_used += 1
			# Build exclude RIDs only for CollisionObject2D nodes.
			# ExplosiveComponent extends Node2D (no get_rid()), so only entity may qualify.
			var _excl: Array = []
			var _entity_untyped = entity  # untyped to bypass static CollisionObject2D check
			if _entity_untyped is CollisionObject2D:
				_excl.append((_entity_untyped as CollisionObject2D).get_rid())
			occluded = _is_occluded(world, pos, target_pos, _excl, config)
		# Budget-exceeded: treat as visible (perf tradeoff per Core Rule 11).

		damageables.append({
			"node": entity,
			"distance": dist,
			"occluded": occluded,
		})

		if dist <= inner_radius:
			inner_ring_count += 1

	# --- Query chain neighbors within chain_radius ---
	var chain_neighbors: Array = []
	if config.chain_radius > 0.0:
		var all_explosives: Array = get_tree().get_nodes_in_group("explosives")
		for exp in all_explosives:
			if not is_instance_valid(exp) or not exp is ExplosiveComponent:
				continue
			if exp == explosive:
				continue
			if exp.state != ExplosiveComponent.State.IDLE:
				continue
			var dist: float = pos.distance_to(exp.global_position)
			if dist > config.chain_radius:
				continue
			# Occlusion check for chain edges (barrels are Node2D, no physics RID).
			if config.occlusion_raycast:
				if _is_occluded(world, pos, exp.global_position, [], config):
					continue
			chain_neighbors.append(exp)

	return {
		"damageables": damageables,
		"chain_neighbors": chain_neighbors,
		"damageable_count": damageables.size(),
		"inner_ring_count": inner_ring_count,
	}


# ---------------------------------------------------------------------------
# F.2 apply_collected_hits — ADR-0013 §Decision (damage settlement)
# ---------------------------------------------------------------------------

## Submit damage to every non-occluded target in [collected].
## Mutates HP immediately (same frame). Only signal dispatch may defer.
func _apply_collected_hits(collected: Dictionary, batch_id: int, feedback_profile: int,
		action_id: int, instigator: Node, source: ExplosiveComponent,
		instigator_position: Vector2) -> void:

	var damageables: Array = collected.get("damageables", [])
	var config: ExplosionConfig = source.config
	if config == null:
		config = _config
	var base_dmg: float = config.base_damage if config != null else 50.0
	var expl_radius: float = config.explosion_radius if config != null else 120.0

	for entry in damageables:
		var target: Node2D = entry.get("node", null)
		if not is_instance_valid(target):
			continue
		if entry.get("occluded", false):
			continue  # Occluded targets take no damage and are not chain neighbors.

		var comp: DamageableComponent2D = null
		for child in target.get_children():
			if child is DamageableComponent2D:
				comp = child
				break
		if comp == null:
			continue

		var dist: float = entry.get("distance", expl_radius)
		comp.take_damage(
			base_dmg,
			instigator,
			source,
			DamageEvent.DamageType.EXPLOSION,
			target.global_position,
			false,          # is_weakpoint
			-1.0,           # knockback_override
			(target.global_position - source.global_position).normalized(),
			0,              # weapon_type
			-1,             # dash_id
			action_id,
			batch_id,
			feedback_profile,
			dist,
			expl_radius,
		)


# ---------------------------------------------------------------------------
# F.2 star-shell mini-blast (virtual explosion) — M2 story 8
# ---------------------------------------------------------------------------

## Apply an instant Lv2+ star-shell blast at [position] (GDD powerups.md F-2).
##
## The shell is a VIRTUAL explosion — unlike a barrel it has no fuse, no chain
## graph, no ExplosionConfig, and it deliberately does NOT publish
## `explosion_detonated` (a spurious event would roll a barrel-drop roll).
## It reuses two systems already owned by others instead of reimplementing them:
##   * #12 F-7 falloff — by delegating each hit to take_damage(EXPLOSION,
##     dist, radius), DamageableComponent2D computes the distance factor and
##     boundary epsilon itself.
##   * #5 barrel chain — any "explosives"-group node that has trigger_explosion()
##     within [barrel_trigger_radius] is ignited through its normal fuse-walk.
##
## F-2 hostility is purely radial (no occlusion): the shell is a ~70px burst and
## the spec explicitly lets it catch targets just behind a wall the bullet
## struck ("打墙也在墙点炸开,可伤墙后贴近目标").
##
## [exclude_target]: the entity the bullet directly hit — excluded from the
## blast set so a single shot never deals DIRECT + EXPLOSION to one target (the
## single-shot double-dip this rule exists to kill). A wall hit passes null.
func apply_shell_explosion(
		position: Vector2,
		base_damage: float,
		radius: float,
		instigator: Node,
		source: Node,
		action_id: int = -1,
		exclude_target: Node2D = null,
		barrel_trigger_radius: float = 0.0,
	) -> void:

	# The firing entity can be freed before the shell settles (mirrors
	# _detonate_now / bullet._apply_damage): collapse a defunct Object to null so
	# take_damage's typed args and get_instance_id() don't choke on a freed node.
	if not is_instance_valid(instigator):
		instigator = null
	if not is_instance_valid(source):
		source = null

	# --- F-7 blast on every damageable except the directly-hit target. ---
	for comp in get_tree().get_nodes_in_group("damageable"):
		if not is_instance_valid(comp) or not comp is DamageableComponent2D:
			continue
		var entity: Node = comp.get_parent()
		if not is_instance_valid(entity) or not entity is Node2D:
			continue
		var target: Node2D = entity as Node2D
		if exclude_target != null and target == exclude_target:
			continue
		var dist: float = position.distance_to(target.global_position)
		if dist > radius:
			continue
		comp.take_damage(
			base_damage,
			instigator,
			source,
			DamageEvent.DamageType.EXPLOSION,
			position,
			false,          # is_weakpoint
			-1.0,           # knockback_override
			(target.global_position - position).normalized(),
			0,              # weapon_type
			-1,             # dash_id
			action_id,
			-1,             # batch_id (a virtual blast has no batch)
			PROFILE_EXPLOSION,
			dist,
			radius,
		)

	# --- Ignite barrels in the tighter trigger radius (F-2: 0.5r). ---
	if barrel_trigger_radius > 0.0:
		for exp in get_tree().get_nodes_in_group("explosives"):
			if not is_instance_valid(exp) or not exp.has_method("trigger_explosion"):
				continue
			var exp_pos: Vector2 = (exp as Node2D).global_position
			if exp_pos.distance_to(position) > barrel_trigger_radius:
				continue
			# Fresh action_id (the trigger_explosion default -1) per barrel: the
			# shell carries the BULLET's action_id, but each ignited barrel rolls
			# its own #5 chain and drop budget — no _chain_order collision when
			# several barrels sit inside 0.5r.
			exp.trigger_explosion(instigator, exp_pos)


# ---------------------------------------------------------------------------
# F.3 occlusion check — ADR-0013 §Key Interfaces
# ---------------------------------------------------------------------------

## True if [target_pos] is occluded from [origin] by the WALLS layer.
func _is_occluded(world: World2D, origin: Vector2, target_pos: Vector2,
		exclude: Array, _config_ignored: ExplosionConfig) -> bool:
	var wall_mask: int = 1  # Layer 1 = WALLS (configurable via project collision layers)
	var result: Dictionary = query.intersect_ray(world, origin, target_pos, wall_mask, exclude)
	return not result.is_empty()


# ---------------------------------------------------------------------------
# Event publishing
# ---------------------------------------------------------------------------

func _publish_explosion_event(
		position: Vector2, config: ExplosionConfig, depth: int, detonation_order: int,
		batch_id: int, action_id: int, feedback_profile: int,
		instigator_id: int, instigator_player_id: int,
		hit_count: int, inner_ring_hits: int, is_chain_source: bool,
	) -> void:

	var ev := ExplosionEvent.new()
	ev.position = position
	ev.explosion_radius = config.explosion_radius
	ev.chain_radius = config.chain_radius
	ev.base_damage = config.base_damage
	ev.depth = depth
	ev.detonation_order = detonation_order
	ev.batch_id = batch_id
	ev.action_id = action_id
	ev.feedback_profile = feedback_profile
	ev.instigator_id = instigator_id
	ev.instigator_player_id = instigator_player_id
	ev.hit_count = hit_count
	ev.inner_ring_hits = inner_ring_hits
	ev.is_chain_source = is_chain_source

	CombatEventBus.explosion_detonated.emit(ev)


# ---------------------------------------------------------------------------
# Budget management
# ---------------------------------------------------------------------------

## Try to claim one raycast quota. Returns true if granted.
func _claim_raycast_quota(config: ExplosionConfig) -> bool:
	if _raycast_quota_used >= config.max_total_raycasts_per_frame:
		return false
	_raycast_quota_used += 1
	return true


# ---------------------------------------------------------------------------
# Config loading
# ---------------------------------------------------------------------------

func _load_config() -> void:
	if _config != null:
		return
	var cfg: BaseConfig = ConfigCatalog.get_typed(&"explosions", ExplosionConfig)
	if cfg != null and cfg is ExplosionConfig:
		_config = cfg as ExplosionConfig
	else:
		push_warning("ExplosionSystem: 'explosions' config not found; using defaults")
		_config = ExplosionConfig.new()


func _get_world() -> World2D:
	if _world_override != null:
		return _world_override
	return get_tree().root.world_2d


# ---------------------------------------------------------------------------
# Test seams
# ---------------------------------------------------------------------------

## Inject a config directly (tests).
func test_set_config(config: ExplosionConfig) -> void:
	_config = config


## Inject a physics query wrapper (tests).
func test_set_query(wrapper: ExplosionQueryWrapper) -> void:
	query = wrapper


## Override the World2D for physics queries (tests).
func test_set_world(world: World2D) -> void:
	_world_override = world


## Reset all frame-level state (tests).
func _test_reset() -> void:
	_raycast_quota_used = 0
	_chain_order.clear()
	CombatEventBus.clear_hitstop_triggering()
