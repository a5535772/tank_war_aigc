class_name LaserWeaponComponent
extends Node2D

## Charged Weapon / Laser (System #3 / ADR-0011, Accepted).
##
## Mounted as a child of the player Tank at process_physics_priority = 0.
## Reads the ACT_CHARGE just_pressed edge from InputReader (same latched-input
## pattern as DuangParryComponent), then atomically performs eligibility check →
## energy consume → wall raycast → beam capsule query → damage settlement in a
## single _physics_process frame. The beam is an instant-penetrating hitscan; the
## visual lingers for laser_beam_visual_duration (counted in physics frames) but
## deals no damage after the fire frame.
##
## Core Rule 7 (GDD): all damage/kills from the laser carry feedback_profile =
## LASER_BEAM (=4). Resources filters these events — 0 energy, 0 combo, 0 assist.
## The endpoint explosion uses F-7 attenuation directly (Explosions #5 is not yet
## implemented). All numbers come from ChargedWeaponConfig.

enum LaserState { CHARGING, READY, FIRING }

signal laser_fired(fire_origin: Vector2, beam_end: Vector2, action_id: int)
signal insufficient_energy(player_id: int, current: int, required: int)
signal endpoint_explosion_triggered(position: Vector2, batch_id: int)
signal laser_ready_changed(player_id: int, is_ready: bool)

# --- Collision masks (match project collision_layer values) ---
const WALLS_MASK := 1 << 3          # layer 4 (bit 3) — reserved for walls
const ENEMIES_MASK := 1 << 2        # layer 3 (bit 2) — RedTurret collision_layer=4
const PROJECTILES_MASK := 1 << 1    # layer 2 (bit 1) — Bullet collision_layer=2
const EXPLOSIVES_MASK := 1 << 4     # layer 5 (bit 4) — reserved for barrels
const BEAM_QUERY_MASK := ENEMIES_MASK | PROJECTILES_MASK | EXPLOSIVES_MASK
const EXPLOSION_INNER_RATIO := 0.8
const FEEDBACK_PROFILE := 4  # LASER_BEAM

# --- VFX art (flat-vector set, consistent with the Kenney top-down packs) ---
# The beam texture has a perfectly constant cross-section, so Line2D TILE mode
# repeats it seamlessly at any beam length. Source sheet + slice evidence live
# in genmagic/ and production/qa/evidence/laser-vfx-slice-preview.png.
const TEX_BEAM := preload("res://assets/art/vfx/laser_beam.png")
const TEX_MUZZLE_FLARE := preload("res://assets/art/vfx/laser_muzzle_flare.png")
const TEX_IMPACT_BURST := preload("res://assets/art/vfx/laser_impact_burst.png")
const FLARE_DIAMETER := 34.0   # must stay under the 38 px hull, or it hides the tank
const BURST_DIAMETER := 72.0

@export var player_slot: int = 0

var _config: ChargedWeaponConfig = null
var _state: int = LaserState.CHARGING
var _last_action_id: int = -1
var _beam_remaining_frames: int = 0
var _beam_total_frames: int = 0
var _ready_was: bool = false
var _physics: PhysicsQueryWrapper = null
var _wall_query: Callable = Callable()
var _beam_query: Callable = Callable()

# --- Test / feedback observables (ADR-0011 seams) ---
var last_fire_frame: int = -1
var endpoint_spawn_count: int = 0
var query_count: int = 0
var ready_pulse_count: int = 0
var damage_target_count: int = 0
var vfx_target_count: int = 0
var last_beam_end: Vector2 = Vector2.ZERO
var last_fire_origin: Vector2 = Vector2.ZERO

# --- VFX nodes (created in _ready; hidden until a beam is fired) ---
var _beam_line: Line2D = null
var _flare: Sprite2D = null
var _burst: Sprite2D = null


func _ready() -> void:
	process_physics_priority = 0
	if get_parent().has_method("get_player_index"):
		player_slot = int(get_parent().get_player_index())
	if _physics == null:
		_physics = PhysicsQueryWrapper.new()
	if not _wall_query.is_valid():
		_wall_query = _production_wall_raycast
	if not _beam_query.is_valid():
		_beam_query = _production_beam_query
	_load_config()
	_build_vfx()


func _physics_process(_delta: float) -> void:
	if _config == null:
		return

	# Visual beam countdown (physics-frame-based, not wall clock — AC-Charged-29).
	if _beam_remaining_frames > 0:
		_beam_remaining_frames -= 1
		_update_vfx()

	# Ready-state edge detection (energy crossing into ≥100 triggers the pulse once).
	var is_ready: bool = Resources.get_current_energy(player_slot) >= _config.laser_fire_cost
	if is_ready and not _ready_was:
		ready_pulse_count += 1
		_state = LaserState.READY
		laser_ready_changed.emit(player_slot, true)
	elif not is_ready and _ready_was:
		_state = LaserState.CHARGING
		laser_ready_changed.emit(player_slot, false)
	_ready_was = is_ready

	# Fire edge — InputReader latches raw events in the input phase (before any
	# _physics_process per ADR-0007). This matches the Duang component's pattern.
	var frame: PlayerInputFrame = InputReader.get_frame(player_slot)
	if frame != null:
		var btn: ButtonState = frame.buttons.get(InputReader.ACT_CHARGE, null)
		if btn != null and btn.just_pressed:
			_try_fire(frame.aim_direction if frame.has_aim else _tank_forward())


# ---------------------------------------------------------------------------
# Public API (ADR-0011 frozen interface)
# ---------------------------------------------------------------------------

func can_fire() -> bool:
	return _state == LaserState.READY


func get_state() -> int:
	return _state


func get_last_action_id() -> int:
	return _last_action_id


func get_beam_remaining_frames() -> int:
	return _beam_remaining_frames


# ---------------------------------------------------------------------------
# Test seams
# ---------------------------------------------------------------------------

func test_set_config(config: ChargedWeaponConfig) -> void:
	_config = config


## Inject a PhysicsQueryWrapper. Must be called after _ready() so the
## production callables are already bound; this swaps the underlying wrapper.
func test_set_physics(wrapper: PhysicsQueryWrapper) -> void:
	_physics = wrapper


## Inject query callables directly: wall(origin,dir,max_range,mask,exclude)->Dict
## and beam(origin,beam_end,capsule_radius,mask,exclude)->Array.
func test_set_query_callbacks(wall: Callable, beam: Callable) -> void:
	_wall_query = wall
	_beam_query = beam


## Simulate a fire press without the InputReader.
func test_press(aim_dir := Vector2.RIGHT) -> void:
	_try_fire(aim_dir)


## Advance the component by [seconds] of fixed-timestep physics (deterministic).
func test_advance(seconds: float) -> void:
	var step: float = 1.0 / float(Engine.physics_ticks_per_second)
	var remaining: float = seconds
	while remaining > 0.0:
		var s: float = min(remaining, step)
		remaining -= s
		_physics_process(s)


func _test_reset() -> void:
	_state = LaserState.CHARGING
	_last_action_id = -1
	_beam_remaining_frames = 0
	_beam_total_frames = 0
	_hide_vfx()
	_ready_was = false
	last_fire_frame = -1
	endpoint_spawn_count = 0
	query_count = 0
	ready_pulse_count = 0
	damage_target_count = 0
	vfx_target_count = 0
	last_beam_end = Vector2.ZERO
	last_fire_origin = Vector2.ZERO
	_wall_query = _production_wall_raycast
	_beam_query = _production_beam_query


# ---------------------------------------------------------------------------
# Internal: fire bundle (frame-atomic per ADR-0011)
# ---------------------------------------------------------------------------

func _try_fire(aim_dir: Vector2) -> void:
	var pid: int = player_slot
	var current: int = Resources.get_current_energy(pid)

	if current < _config.laser_fire_cost:
		insufficient_energy.emit(pid, current, _config.laser_fire_cost)
		return

	if not Resources.try_consume_energy(pid, _config.laser_fire_cost):
		# Double-check failed — theoretical race, zero side effects.
		push_warning("LaserWeaponComponent: try_consume_energy(%d) failed after eligibility check" % _config.laser_fire_cost)
		return

	last_fire_frame = Engine.get_physics_frames()
	_last_action_id = CombatEventBus.allocate_action_id()
	_state = LaserState.FIRING

	# Fallback aim direction (zero-vector/NaN guard — AC-Charged-08b).
	var dir: Vector2 = aim_dir
	if dir.length_squared() < 0.0001:
		dir = _tank_forward()
	if dir.length_squared() < 0.0001:
		dir = Vector2.RIGHT

	var muzzle: Vector2 = get_parent().global_position + dir * _config.muzzle_offset
	last_fire_origin = muzzle

	# D.1 — wall raycast.
	var wall_hit: Dictionary = _wall_query.call(muzzle, dir, _config.laser_max_range,
		WALLS_MASK, [_rid_of_parent()])
	var beam_end: Vector2
	if wall_hit.has("position"):
		beam_end = wall_hit["position"]
	else:
		beam_end = muzzle + dir * _config.laser_max_range
	last_beam_end = beam_end

	var beam_length: float = muzzle.distance_to(beam_end)

	# AC-Charged-08: muzzle-wall threshold — still consume energy, no query/explosion.
	if beam_length < _config.laser_muzzle_wall_threshold_px:
		emit_laser_fired(muzzle, beam_end)
		return

	# D.2 — beam capsule query.
	query_count += 1
	var capsule_radius: float = _config.laser_width * 0.5
	var hits: Array = _beam_query.call(muzzle, beam_end, capsule_radius, BEAM_QUERY_MASK,
		[_rid_of_parent()])

	# Dedup and classify.
	var enemies: Dictionary = {}       # instance_id -> Node2D
	var projectiles: Array = []
	var barrels: Array = []

	for hit in hits:
		var collider: Node = hit.get("collider", null)
		if collider == null or not is_instance_valid(collider):
			continue
		if collider.is_in_group("enemy"):
			var eid: int = collider.get_instance_id()
			if not enemies.has(eid) and _is_alive(collider):
				enemies[eid] = collider
		elif collider.is_in_group("projectiles"):
			projectiles.append(collider)
		elif collider.is_in_group("explosives"):
			barrels.append(collider)

	# Fallback: group-based barrel detection for ExplosiveComponent nodes.
	# Barrels are Node2D without collision shapes, so physics queries miss them.
	for exp in get_tree().get_nodes_in_group("explosives"):
		if not is_instance_valid(exp) or not exp.has_method("trigger_explosion"):
			continue
		if exp in barrels:
			continue
		var exp_pos: Vector2 = (exp as Node2D).global_position
		var seg_dist: float = _point_to_segment_dist(exp_pos, muzzle, beam_end)
		if seg_dist <= capsule_radius + 20.0:
			barrels.append(exp)

	# D.3 — beam damage (per-enemy, DIRECT, batch_id=-1, no weakpoint).
	damage_target_count = enemies.size()
	var vfx_counter: int = 0
	var e_list: Array = []
	for e in enemies.values():
		e_list.append({"node": e, "dist": muzzle.distance_squared_to(e.global_position)})
	# Sort for VFX cap (closest N get sparks/sound).
	e_list.sort_custom(func(a, b): return a.dist < b.dist)

	for entry in e_list:
		var enemy_node: Node2D = entry.node
		var dmg: int = _final_beam_damage(enemy_node)
		_submit_damage(enemy_node, dmg, DamageEvent.DamageType.DIRECT, false, -1,
			enemy_node.global_position, Vector2.ZERO)
		# VFX soft cap: furthest targets skip hit sparks/audio (damage is always applied).
		if vfx_counter < _config.laser_max_vfx_targets:
			vfx_counter += 1

	vfx_target_count = vfx_counter

	# D.4 — projectile & barrel interaction.
	for proj in projectiles:
		if not is_instance_valid(proj):
			continue
		if proj.get("parriable") != false:
			if proj.has_method("destroy"):
				proj.destroy()
			else:
				proj.queue_free()

	for barrel in barrels:
		if not is_instance_valid(barrel) or not barrel.has_method("trigger_explosion"):
			continue
		# ADR-0013 frozen signature: (instigator, position, config, action_id, batch_id, feedback_profile, instigator_pos).
		barrel.trigger_explosion(
			get_parent(),
			barrel.global_position,
			null,
			_last_action_id,
			-1,
			FEEDBACK_PROFILE,
			get_parent().global_position,
		)

	# D.5 — endpoint explosion (F-7 attenuation, self-damage off).
	_apply_endpoint_explosion(beam_end)

	# Visual: the beam stays on screen for laser_beam_visual_duration (>0 physics frames).
	_beam_total_frames = _visual_frames(_config.laser_beam_visual_duration)
	_beam_remaining_frames = _beam_total_frames
	_update_vfx()

	emit_laser_fired(muzzle, beam_end)

	# State settles back to CHARGING (energy went from ≥100 to <100).
	_state = LaserState.CHARGING


## Creates the three textured VFX nodes once. They are plain children of this
## component, which sits after turret_pivot in tank.tscn, so the beam draws on
## top of the chassis and barrel without any z_index juggling.
func _build_vfx() -> void:
	if _beam_line != null:
		return
	_beam_line = Line2D.new()
	_beam_line.name = "LaserBeam"
	_beam_line.texture = TEX_BEAM
	_beam_line.texture_mode = Line2D.LINE_TEXTURE_TILE
	_beam_line.width = 26.0
	_beam_line.visible = false
	add_child(_beam_line)

	_flare = Sprite2D.new()
	_flare.name = "LaserMuzzleFlare"
	_flare.texture = TEX_MUZZLE_FLARE
	_flare.scale = Vector2.ONE * (FLARE_DIAMETER / float(TEX_MUZZLE_FLARE.get_width()))
	_flare.visible = false
	add_child(_flare)

	_burst = Sprite2D.new()
	_burst.name = "LaserImpactBurst"
	_burst.texture = TEX_IMPACT_BURST
	_burst.scale = Vector2.ONE * (BURST_DIAMETER / float(TEX_IMPACT_BURST.get_width()))
	_burst.visible = false
	add_child(_burst)


## Syncs the VFX nodes to the current beam state. Linear fade-out over
## laser_beam_visual_duration physics frames (mirrors vertical-slice
## prototype main.gd:951-957); behaviour is unchanged from the old _draw().
func _update_vfx() -> void:
	if _beam_line == null:
		return
	if _beam_remaining_frames <= 0 or _beam_total_frames <= 0 or _config == null:
		_hide_vfx()
		return
	var a: float = float(_beam_remaining_frames) / float(_beam_total_frames)
	var o: Vector2 = to_local(last_fire_origin)
	var e: Vector2 = to_local(last_beam_end)
	_beam_line.points = PackedVector2Array([o, e])
	_beam_line.width = _config.laser_width
	_beam_line.modulate = Color(1.0, 1.0, 1.0, a)
	_beam_line.visible = true

	_flare.position = o
	_flare.modulate = Color(1.0, 1.0, 1.0, a)
	_flare.visible = true

	_burst.position = e
	_burst.modulate = Color(1.0, 1.0, 1.0, a)
	_burst.visible = true


func _hide_vfx() -> void:
	if _beam_line != null:
		_beam_line.visible = false
	if _flare != null:
		_flare.visible = false
	if _burst != null:
		_burst.visible = false


func emit_laser_fired(origin: Vector2, beam_end: Vector2) -> void:
	laser_fired.emit(origin, beam_end, _last_action_id)


func _apply_endpoint_explosion(beam_end: Vector2) -> void:
	endpoint_spawn_count += 1
	# Placeholder batch_id; once Explosions #5 is ready this delegates to it.
	var batch: int = CombatEventBus.allocate_batch_id()
	endpoint_explosion_triggered.emit(beam_end, batch)

	var radius: float = _config.laser_endpoint_radius
	var inner: float = radius * EXPLOSION_INNER_RATIO  # 160px

	# Query enemies within endpoint radius (simplified until Explosions #5).
	for enemy in get_tree().get_nodes_in_group("enemy"):
		if not is_instance_valid(enemy) or not enemy is Node2D:
			continue
		if not _is_alive(enemy):
			continue
		# Self-damage off (MVP decision, GDD C-section).
		if enemy == get_parent() or enemy.is_in_group("player"):
			continue

		var dist: float = beam_end.distance_to(enemy.global_position)
		if dist > radius:
			continue

		# F-7 attenuation: linear from base at center to 1 at inner edge; then 1
		# for inner+1px epsilon; 0 beyond the outer radius.
		var dist_ratio: float = clamp(dist / inner, 0.0, 1.0)
		var raw: int = int(ceil(float(_config.laser_endpoint_damage) * (1.0 - dist_ratio)))
		var dmg: int
		if dist <= inner + 1.0:
			dmg = max(raw, 1)
		else:
			dmg = 0
		if dmg <= 0:
			continue

		# endpoint explosion = EXPLOSION type, independent batch_id, same action_id.
		_submit_damage(enemy, dmg, DamageEvent.DamageType.EXPLOSION, false, batch,
			enemy.global_position, Vector2.ZERO)


# ---------------------------------------------------------------------------
# Internal helpers
# ---------------------------------------------------------------------------

func _final_beam_damage(enemy: Node) -> int:
	# D.3: is_weakpoint=false, explosion_factor=1.0 (DIRECT, no falloff).
	# Apply F-8 simplifications: invulnerable/friendly → 0, otherwise full BEAM_DMG.
	if _is_invulnerable(enemy) or _is_friendly(enemy):
		return 0
	# Star multiplier (#6 F-1 LASER_BEAM_DAMAGE axis), read live; the shared
	# ChargedWeaponConfig resource is never mutated.
	return int(round(float(_config.laser_beam_damage)
		* PowerupDirector.get_star_multiplier(PickupConfig.Axis.LASER_BEAM_DAMAGE)))


func _submit_damage(target: Node, dmg: int, dtype: int, weakpoint: bool,
		batch: int, hit_pos: Vector2, hit_normal: Vector2) -> void:
	if dmg <= 0 or not is_instance_valid(target):
		return
	var comp: Node = _resolve_damageable(target)
	if comp == null:
		return
	var instigator: Node = get_parent()
	# DamageableComponent2D.take_damage signature (ADR-0008/ADR-0013) has 15
	# params; the last two are raw F-7 geometry (explosion_distance,
	# explosion_radius=0.0 default). Laser damage is DIRECT so F-7 is skipped —
	# we pass 14 args and leave explosion_radius at its 0.0 default.
	comp.take_damage(
		dmg,
		instigator,
		self,
		dtype,
		hit_pos,
		weakpoint,
		-1.0,           # knockback_override
		hit_normal,
		3,              # weapon_type = LASER
		-1,             # dash_id
		_last_action_id,
		batch,
		FEEDBACK_PROFILE,
		1.0             # explosion_distance (DIRECT damage → F-7 skipped)
	)


## Find the node that actually owns take_damage. In production the collider is
## the entity root (RedTurret/Tank, a Node2D) and DamageableComponent2D is a
## child Node; in tests the fake enemy implements take_damage on the root.
func _resolve_damageable(target: Node) -> Node:
	if target.has_method("take_damage"):
		return target
	if target is DamageableComponent2D:
		return target
	for child in target.get_children():
		if child is DamageableComponent2D:
			return child
	var parent: Node = target.get_parent()
	if parent != null:
		for child in parent.get_children():
			if child is DamageableComponent2D:
				return child
	return null


func _is_alive(node: Node) -> bool:
	# Dying filter (Damage Resolution CR-7): enemies on the collision layer but
	# already dying take no damage. Dead enemies have disabled collision so they
	# won't appear in the query, but check anyway.
	if node.has_method("is_dead") and node.is_dead():
		return false
	var dmg_comp: Node = node.get_node_or_null("DamageableComponent2D")
	if dmg_comp != null and dmg_comp.has_method("get") and bool(dmg_comp.get("is_dead")):
		return false
	return true


func _is_invulnerable(node: Node) -> bool:
	if node.has_method("is_invulnerable") and node.is_invulnerable():
		return true
	var dmg_comp: Node = node.get_node_or_null("DamageableComponent2D")
	if dmg_comp != null and dmg_comp.has_method("get_invulnerability_remaining_ms"):
		var ms: int = int(dmg_comp.get_invulnerability_remaining_ms(&"duang"))
		if ms > 0:
			return true
	return false


func _is_friendly(node: Node) -> bool:
	# Same player_index means friendly (co-op).
	if node.has_method("get_player_index") and get_parent().has_method("get_player_index"):
		return int(node.get_player_index()) == int(get_parent().get_player_index())
	return false


func _rid_of_parent() -> RID:
	var p: Node = get_parent()
	if p is CollisionObject2D:
		return (p as CollisionObject2D).get_rid()
	if p.has_method("get_rid"):
		return p.get_rid()
	return RID()

## Minimum distance from [point] to line segment [a]-[b].
func _point_to_segment_dist(point: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var len_sq: float = ab.length_squared()
	if len_sq < 0.0001:
		return point.distance_to(a)
	var t: float = clamp((point - a).dot(ab) / len_sq, 0.0, 1.0)
	var closest: Vector2 = a + t * ab
	return point.distance_to(closest)


func _tank_forward() -> Vector2:
	var p: Node = get_parent()
	if p is Tank:
		return (p as Tank).turret_dir
	return Vector2.RIGHT


func _visual_frames(seconds: float) -> int:
	var step: float = 1.0 / float(Engine.physics_ticks_per_second)
	return int(ceil(seconds / max(step, 0.001)))


# --- Production query callables (match DuangParryComponent's _production_query pattern) ---

func _production_wall_raycast(origin: Vector2, direction: Vector2, max_range: float,
		mask: int, exclude: Array) -> Dictionary:
	if _physics == null:
		return {}
	return _physics.wall_raycast(get_world_2d(), origin, direction, max_range, mask, exclude)


func _production_beam_query(origin: Vector2, beam_end: Vector2, radius: float,
		mask: int, exclude: Array) -> Array:
	if _physics == null:
		return []
	return _physics.beam_shape_query(get_world_2d(), origin, beam_end, radius, mask, exclude)


# ---------------------------------------------------------------------------
# Config
# ---------------------------------------------------------------------------

func _load_config() -> void:
	if _config != null:
		return
	var cfg: BaseConfig = ConfigCatalog.get_typed(&"charged_weapon", ChargedWeaponConfig)
	if cfg != null and cfg is ChargedWeaponConfig:
		_config = cfg as ChargedWeaponConfig
	else:
		push_warning("LaserWeaponComponent: 'charged_weapon' config not found; using defaults")
		_config = ChargedWeaponConfig.new()
