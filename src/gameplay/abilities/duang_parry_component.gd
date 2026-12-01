class_name DuangParryComponent
extends Node2D

## Armor Counter / Duang parry (System #4 / ADR-0012, Accepted).
##
## Mounted as a child of the player Tank at process_physics_priority = 0 (after
## InputReader publishes the frame at -100, before Resources settles at +1000).
## It reads the "duang" button edge, pays (free stock OR 30 energy) frame-
## atomically, opens a 220ms ACTIVE window, and on the first parriable bullet
## inside the 78px circle reflects ALL of them once, grants 300ms source-"duang"
## i-frames, requests an 85ms FULL_FREEZE hit-stop, applies a knockback ring,
## and emits armor_counter_succeeded. Every number comes from DuangConfig.
##
## Detection uses a CircleShape2D intersect_shape (PRIMARY) with a manual
## "projectiles"-group distance check as FALLBACK (ADR-0012). A query Callable
## seam lets GUT inject deterministic bullet lists, so the state machine, reward
## math, and timing are testable without the physics server.
##
## Deviation from ADR text (intentional, project-consistent): the press edge is
## read from InputReader's frame at priority 0 rather than _unhandled_input.
## InputReader already latches raw events in its _input phase (before any
## _physics_process per ADR-0007), so this preserves the same input-phase→
## priority-0 ordering the ADR requires without an action-map dependency.

enum DuangState { READY, NO_ENERGY, ACTIVE, SUCCESS, MISS, COOLDOWN }

signal parry_succeeded(reflected_projectile_ids: Array, position: Vector2, action_id: int)
signal parry_missed(position: Vector2)
signal parry_no_energy(player_id: int, volume_normalized: float)
signal stock_changed(has_stock: bool, recharge_progress: float)
signal state_changed(old_state: int, new_state: int)

## Collision layer for projectiles (matches bullet.tscn collision_layer = 2).
const PROJECTILES_LAYER := 2
# Parry visual colors + body radius (vertical-slice main.gd:99, 1010-1024).
const C_PARRY := Color(0.357, 0.722, 1.0)    # #5BB8FF — tank blue (matches arena C_PARRY)
const C_CHARGE := Color(0.6, 0.65, 0.8)       # free-stock recharge ring
const BODY_R := 22.0                          # matches Tank PLAYER_R

@export var player_slot: int = 0

var _config: DuangConfig = null
var state: int = DuangState.READY
var free_stock: int = 1
var action_id: int = -1

# --- Test/feedback observables (ADR-0012 seams) ---
var last_state_change_frame: int = -1
var last_hitstop_duration_ms: int = 0
var parry_no_energy_call_count: int = 0
var last_no_energy_feedback_volume_normalized: float = 1.0

var _window_remaining: float = 0.0
var _cooldown_remaining: float = 0.0
var _recharge_accum: float = 0.0
var _no_energy_cooldown: float = 0.0
var _no_energy_burst_count: int = 0
var _already_reflected: Dictionary = {}  # instance_id -> true
# Visual flag: the current cooldown follows a MISS, so keep the red ring up
# for the whole cooldown (vertical-slice main.gd:1023 parry_cd + result==MISS).
var _miss_pending: bool = false

var _damageable: Node = null
var _circle: CircleShape2D = null
var _query_params: PhysicsShapeQueryParameters2D = null
# Injected query: Callable(origin: Vector2, radius: float) -> Array of bullets.
var _query: Callable = Callable()


func _ready() -> void:
	process_physics_priority = 0
	if get_parent().has_method("get_player_index"):
		player_slot = int(get_parent().get_player_index())
	_damageable = get_parent().get_node_or_null("DamageableComponent2D")
	_circle = CircleShape2D.new()
	_query_params = PhysicsShapeQueryParameters2D.new()
	_query_params.collide_with_areas = true
	_query_params.collide_with_bodies = false
	if not _query.is_valid():
		_query = _production_query
	_load_config()
	stock_changed.emit(free_stock > 0, _stock_progress())


func _physics_process(delta: float) -> void:
	if _config == null:
		return

	# Stock recharge runs independently of window/cooldown (ADR: not affected).
	if free_stock <= 0:
		_recharge_accum += delta
		if _recharge_accum >= _config.free_stock_recharge_sec:
			free_stock = 1
			_recharge_accum = 0.0
			stock_changed.emit(true, 1.0)
		else:
			stock_changed.emit(false, _stock_progress())

	if _no_energy_cooldown > 0.0:
		_no_energy_cooldown -= delta
		if _no_energy_cooldown <= 0.0 and state == DuangState.NO_ENERGY:
			_change_state(DuangState.READY)

	# Cooldown countdown.
	if state == DuangState.COOLDOWN:
		_cooldown_remaining -= delta
		if _cooldown_remaining <= 0.0:
			_miss_pending = false
			_change_state(DuangState.READY)

	# Press edge (latched by InputReader in the input phase, ADR-0007).
	var frame: PlayerInputFrame = InputReader.get_frame(player_slot)
	if frame != null:
		var btn: ButtonState = frame.buttons.get(InputReader.ACT_DUANG, null)
		if btn != null and btn.just_pressed and not _input_suppressed() \
				and not _skill_claimed():
			_try_start_parry()

	# Active window: detect parriable bullets, count down on a miss.
	if state == DuangState.ACTIVE:
		var hits: Array = _collect_parriable()
		if hits.size() > 0:
			_settle_success(hits)
		else:
			_window_remaining -= delta
			if _window_remaining <= 0.0:
				_settle_miss()

	# Redraw while any visible ring is animating: ACTIVE expands, READY pulses
	# or tracks recharge. NO_ENERGY intentionally draws nothing here — the
	# prototype's no-energy feedback is banner text + SFX only (main.gd:888-889),
	# no ring. MISS/COOLDOWN likewise don't draw from this component; the miss
	# drift VFX is owned by the scene via the parry_missed signal.
	if state == DuangState.ACTIVE or state == DuangState.READY:
		queue_redraw()


func _draw() -> void:
	if _config == null:
		return
	var pr: float = _config.parry_radius_px
	match state:
		DuangState.ACTIVE:
			# Expanding ring (main.gd:1019-1022): grows half->full radius, fades.
			var window_sec: float = _config.parry_window_ms / 1000.0
			var p: float = 1.0 - clamp(_window_remaining / max(window_sec, 0.001), 0.0, 1.0)
			var r: float = lerp(pr * 0.5, pr, p)
			draw_arc(Vector2.ZERO, r, 0.0, TAU, 48,
				Color(C_PARRY.r, C_PARRY.g, C_PARRY.b, 1.0 - p * 0.6), 4.0)
		DuangState.READY:
			if free_stock > 0:
				# Ready pulse ring (main.gd:1010-1013).
				var pulse: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.006)
				draw_arc(Vector2.ZERO, BODY_R + 7.0, 0.0, TAU, 40,
					Color(C_PARRY.r, C_PARRY.g, C_PARRY.b, 0.55 + 0.35 * pulse), 2.5)
			else:
				# Free-stock recharge progress ring (main.gd:1014-1017).
				var cp: float = clamp(_stock_progress(), 0.0, 1.0)
				draw_arc(Vector2.ZERO, BODY_R + 7.0, -PI / 2.0, -PI / 2.0 + TAU * cp, 28,
					Color(C_CHARGE.r, C_CHARGE.g, C_CHARGE.b, 0.7), 2.0)


# ---------------------------------------------------------------------------
# Public API (ADR-0012 frozen interface)
# ---------------------------------------------------------------------------

func can_parry() -> bool:
	return state == DuangState.READY or state == DuangState.NO_ENERGY


func get_state() -> int:
	return state


func get_free_stock() -> int:
	return free_stock


func get_stock_recharge_progress() -> float:
	return _stock_progress()


func get_remaining_window_frames() -> int:
	if state != DuangState.ACTIVE:
		return 0
	var ms_per_frame: float = 1000.0 / float(Engine.physics_ticks_per_second)
	return int(ceil(_window_remaining * 1000.0 / max(ms_per_frame, 1.0)))


func get_last_action_id() -> int:
	return action_id


# ---------------------------------------------------------------------------
# Test seams
# ---------------------------------------------------------------------------

func test_set_config(config: DuangConfig) -> void:
	_config = config


## Inject an alternative parry-circle query: Callable(origin, radius) -> Array
## of bullet nodes. Production uses _production_query; GUT injects a stub.
func test_set_query(query: Callable) -> void:
	_query = query


## Inject the damageable sibling (for i-frame assertions without a real Tank).
func test_set_damageable(node: Node) -> void:
	_damageable = node


func set_free_stock(n: int) -> void:
	free_stock = clamp(n, 0, 1)
	_recharge_accum = 0.0
	stock_changed.emit(free_stock > 0, _stock_progress())


## Simulate a latched duang press without the InputReader (drives the exact same
## payment/window path the real _physics_process uses).
func test_press() -> void:
	_try_start_parry()


## Advance the component by [seconds] of fixed-timestep physics (deterministic).
func test_advance(seconds: float) -> void:
	var step: float = 1.0 / float(Engine.physics_ticks_per_second)
	var remaining: float = seconds
	while remaining > 0.0:
		var s: float = min(remaining, step)
		remaining -= s
		_physics_process(s)


func _test_reset() -> void:
	state = DuangState.READY
	free_stock = 1
	action_id = -1
	_window_remaining = 0.0
	_miss_pending = false
	_cooldown_remaining = 0.0
	_recharge_accum = 0.0
	_no_energy_cooldown = 0.0
	_no_energy_burst_count = 0
	_already_reflected.clear()
	last_state_change_frame = -1
	last_hitstop_duration_ms = 0
	parry_no_energy_call_count = 0
	last_no_energy_feedback_volume_normalized = 1.0
	_query = _production_query
	stock_changed.emit(true, 1.0)
	state_changed.emit(-1, DuangState.READY)


# ---------------------------------------------------------------------------
# Internal: payment / state
# ---------------------------------------------------------------------------

func _try_start_parry() -> void:
	# Presses during ACTIVE/COOLDOWN are ignored (AC-Duang-24).
	if state == DuangState.ACTIVE or state == DuangState.COOLDOWN:
		return

	# Payment (frame-atomic with the ACTIVE transition; AC-Duang-22).
	if free_stock > 0:
		free_stock -= 1
		_recharge_accum = 0.0
		stock_changed.emit(false, 0.0)
	elif Resources.try_consume_energy(player_slot, _config.parry_cost):
		pass  # energy already deducted by Resources
	else:
		_reject_no_energy()
		return

	action_id = CombatEventBus.allocate_action_id()
	_already_reflected.clear()
	_window_remaining = float(_config.parry_window_ms) / 1000.0
	last_state_change_frame = Engine.get_physics_frames()
	_change_state(DuangState.ACTIVE)


func _reject_no_energy() -> void:
	# H.4 debounce: a fresh burst starts at 100%, repeats within 500ms step the
	# volume ladder down to a floor (never fully silent).
	if _no_energy_cooldown <= 0.0:
		_no_energy_burst_count = 0
	_no_energy_burst_count += 1
	var idx: int = clamp(_no_energy_burst_count - 1, 0,
		_config.no_energy_volumes.size() - 1)
	var vol: float = float(_config.no_energy_volumes[idx])
	last_no_energy_feedback_volume_normalized = vol
	parry_no_energy_call_count += 1
	_no_energy_cooldown = float(_config.no_energy_debounce_ms) / 1000.0
	_change_state(DuangState.NO_ENERGY)
	parry_no_energy.emit(player_slot, vol)


func _settle_success(bullets: Array) -> void:
	_miss_pending = false
	_change_state(DuangState.SUCCESS)
	var reflected_ids: Array = []
	var player_node: Node = get_parent()
	for bullet in bullets:
		if not is_instance_valid(bullet):
			continue
		var bid: int = bullet.get_instance_id()
		if _already_reflected.has(bid):
			continue
		_already_reflected[bid] = true
		reflected_ids.append(bid)
		var aim: Vector2 = _nearest_enemy_dir(bullet.global_position)
		if aim == Vector2.ZERO:
			# No living enemy: reverse the incoming trajectory (AC-Duang-12).
			aim = -bullet.direction
		bullet.reflect(aim, _config.reflect_speed, _config.reflect_damage,
			player_node, player_slot, action_id)

	# Reward: Resources settles +70/+10(extra)/cap-100 from the count at +1000.
	# i-frames (non-refreshable source "duang"; ADR-0008 CR-4).
	if _damageable != null and _damageable.has_method("add_invulnerability"):
		_damageable.add_invulnerability(_config.invincibility_ms,
			DamageableComponent2D.INVUL_SOURCE_DUANG)
	# Strongest hit-stop tier (ADR-0014): routed through Feel, which arbitrates
	# tiers; Juicee is the sole writer of Engine.time_scale (ADR-0021).
	last_hitstop_duration_ms = _config.hitstop_ms
	Feel.freeze(_config.hitstop_ms)
	_apply_knockback_ring()

	CombatEventBus.armor_counter_succeeded.emit(action_id, player_slot, reflected_ids)
	parry_succeeded.emit(reflected_ids, global_position, action_id)
	_begin_cooldown()


func _settle_miss() -> void:
	_miss_pending = true
	_change_state(DuangState.MISS)
	parry_missed.emit(global_position)
	_begin_cooldown()


func _begin_cooldown() -> void:
	_cooldown_remaining = float(_config.parry_cooldown_ms) / 1000.0
	_change_state(DuangState.COOLDOWN)


# ---------------------------------------------------------------------------
# Internal: detection / targeting / knockback
# ---------------------------------------------------------------------------

func _collect_parriable() -> Array:
	var origin: Vector2 = global_position
	var radius: float = _config.parry_radius_px
	var hits: Array = []
	var seen: Dictionary = {}

	# PRIMARY: CircleShape2D overlap query (ADR-0012).
	if _query.is_valid():
		for bullet in _query.call(origin, radius):
			if not is_instance_valid(bullet):
				continue
			var bid: int = bullet.get_instance_id()
			if seen.has(bid) or _already_reflected.has(bid):
				continue
			if bool(bullet.get("parriable")) == true:
				seen[bid] = true
				hits.append(bullet)

	# FALLBACK: exact manual distance over the "projectiles" group. Catches any
	# bullet the shape query misses (point-blank / Area2D regressions); deduped.
	for bullet in get_tree().get_nodes_in_group("projectiles"):
		if not is_instance_valid(bullet):
			continue
		var bid: int = bullet.get_instance_id()
		if seen.has(bid) or _already_reflected.has(bid):
			continue
		if bool(bullet.get("parriable")) != true:
			continue
		if origin.distance_squared_to(bullet.global_position) <= radius * radius:
			seen[bid] = true
			hits.append(bullet)
	return hits


func _production_query(origin: Vector2, radius: float) -> Array:
	_circle.radius = radius
	_query_params.shape = _circle
	_query_params.transform = Transform2D(0.0, origin)
	_query_params.collision_mask = PROJECTILES_LAYER
	_query_params.exclude = []
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	var rows: Array = space.intersect_shape(_query_params, 64)
	var bullets: Array = []
	for row in rows:
		var collider = row.get("collider", null)
		if collider != null:
			bullets.append(collider)
	return bullets


func _nearest_enemy_dir(from_pos: Vector2) -> Vector2:
	var best: Node2D = null
	var best_dist: float = INF
	for enemy in get_tree().get_nodes_in_group("enemy"):
		if not is_instance_valid(enemy) or not enemy is Node2D:
			continue
		# Duck-typed alive check (DamageableComponent2D exposes is_dead).
		if enemy.has_method("is_dead") and enemy.is_dead():
			continue
		var dmg: Node = enemy.get_node_or_null("DamageableComponent2D")
		if dmg != null and dmg.has_method("get") and bool(dmg.get("is_dead")):
			continue
		var d: float = from_pos.distance_squared_to(enemy.global_position)
		if d < best_dist:
			best_dist = d
			best = enemy
	if best == null:
		return Vector2.ZERO
	var to: Vector2 = best.global_position - from_pos
	return to.normalized() if to.length_squared() > 0.0001 else Vector2.RIGHT


func _apply_knockback_ring() -> void:
	var radius: float = _config.knockback_ring_radius_px
	for enemy in get_tree().get_nodes_in_group("enemy"):
		if not is_instance_valid(enemy) or not enemy.has_method("apply_external_force"):
			continue
		var delta_pos: Vector2 = enemy.global_position - global_position
		var dist: float = delta_pos.length()
		if dist > radius:
			continue  # outer cutoff (AC-Duang-14)
		var falloff: float = 1.0 - _config.knockback_falloff * clamp(dist / radius, 0.0, 1.0)
		var force: float = _config.max_knockback * falloff
		var dir: Vector2 = delta_pos.normalized() if dist > 0.001 else Vector2.RIGHT
		enemy.apply_external_force(dir, force, _config.knockback_duration_ms,
			DamageableComponent2D.INVUL_SOURCE_DUANG, true)


# ---------------------------------------------------------------------------

func _change_state(new_state: int) -> void:
	if new_state == state:
		return
	var old: int = state
	state = new_state
	state_changed.emit(old, new_state)
	# Refresh the canvas so the ACTIVE ring is cleared when leaving ACTIVE
	# (_draw early-returns for non-ACTIVE states; without this the last drawn
	# ring lingers on screen).
	queue_redraw()


func _stock_progress() -> float:
	if free_stock > 0:
		return 1.0
	if _config == null or _config.free_stock_recharge_sec <= 0.0:
		return 0.0
	return clamp(_recharge_accum / _config.free_stock_recharge_sec, 0.0, 1.0)


## Combat Loop v2 (GDD §3.1): cannot Duang while charging or leveling up.
func _input_suppressed() -> bool:
	var tank := get_parent() as Tank
	return tank != null and tank.combat_loop != null \
		and tank.combat_loop.is_input_suppressed()


## A skill sequence ends with the Duang button; that press must not also start
## a parry (GDD §3.3).
func _skill_claimed() -> bool:
	var tank := get_parent() as Tank
	return tank != null and tank.combat_loop != null \
		and tank.combat_loop.is_duang_claimed_for_skill()


func _load_config() -> void:
	if _config != null:
		return
	var cfg: BaseConfig = ConfigCatalog.get_typed(&"duang_parry", DuangConfig)
	if cfg != null and cfg is DuangConfig:
		_config = cfg as DuangConfig
	else:
		push_warning("DuangParryComponent: 'duang_parry' config not found; using defaults")
		_config = DuangConfig.new()
