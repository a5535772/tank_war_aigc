class_name DamageableComponent2D
extends Node

## Per-entity health/damage component (Damage Resolution #12 / ADR-0008).
##
## Mount as a child of any damageable Node2D (Tank, enemy, barrel). Owns:
## health, the 4-tier feedback classification, per-source invulnerability
## (child Timers), ram-dedup, the 50ms hit-stop merge window, and the fixed
## local-then-bus signal order. It NEVER queries physics space (ExplosionSystem
## #5 passes raw geometry — explosion_distance / explosion_radius — and this
## component computes the F-7 falloff factor) and NEVER divides by mass for
## knockback — it emits raw acceleration and Movement owns mass/cap.
##
## The explosion seam is the two raw-geometry params on take_damage
## (explosion_distance, explosion_radius). F-7 model: flat-full inside
## radius*inner_ratio, linear 1→0 across the outer ring, 0 beyond radius.
## DIRECT / RAM damage leaves these at their 0.0 defaults and skips F-7.
##
## Deviation from ADR-0008 (validated-feel, flagged for ADR amendment):
## global hit-stop (Engine.time_scale via Feel -> Juicee) is reserved for
## weakpoint hits and explosions — NOT every killing blow. The vertical slice
## felt snappy precisely because routine main-gun kills never stutter time.
## Killing blows still emit hitstop_started as LOCAL so VFX can react.

# --- Feedback classification (single source of truth, TR-dam-003) ---
enum FeedbackTier { TIER_A, TIER_B, TIER_C, TIER_D }
enum DamageType { DIRECT, EXPLOSION, RAM, ENVIRONMENT }
enum BlockType { DASH_INVULN, HIT_INVULN, DUANG_COUNTER, FRIENDLY_FIRE }

const INVUL_SOURCE_DASH := &"dash"
const INVUL_SOURCE_HIT := &"hit"
const INVUL_SOURCE_DUANG := &"duang"
const INVUL_SOURCE_FRIENDLY := &"friendly"

# --- Per-entity config (exported; a DamageConfig can be injected for tests) ---
@export var max_health: int = 100
## When true the entity takes and reports damage but never dies: health is
## refilled right after the hit resolves. Used by the practice dummy (and
## reusable for tutorial / cinematic invulnerable targets).
@export var immortal: bool = false
@export var hitstop_merge_window_ms: int = 50
@export var ram_dedup_ttl_ms: int = 500
@export var max_ram_entries: int = 64

# --- Runtime state ---
var current_health: int = 100
## True once a killing blow has resolved (subsequent contacts are Tier B).
var is_dead: bool = false

var _config: DamageConfig = null
var _invulnerable_timers: Dictionary[StringName, Timer] = {}
var _recent_ram_sources: Dictionary = {}
var _hitstop_window_start: float = -1.0
var _current_max_hitstop: int = 0
var _entity_id: int = -1

# --- Local signals (per-entity; VFX/Audio/HUD subscribe here) ---
signal health_changed(entity_id: int, old_health: int, new_health: int, max_health: int)
signal damage_taken(entity_id: int, event: DamageEvent)
signal knockback_applied(entity_id: int, force: float, direction: Vector2,
		duration_ms: int, source: StringName, triggers_knockback: bool)
signal hitstop_started(entity_id: int, duration_ms: int, is_global: bool)
signal entity_died(entity_id: int, killer_id: int, damage_type: int, death_position: Vector2)
signal invincibility_started(entity_id: int, duration_ms: int, source: StringName)
signal invincibility_ended(entity_id: int, source: StringName)


func _ready() -> void:
	_entity_id = get_parent().get_instance_id()
	current_health = max_health
	if _config == null:
		var cfg: BaseConfig = ConfigCatalog.get_typed(&"damage", DamageConfig)
		if cfg != null and cfg is DamageConfig:
			_config = cfg as DamageConfig
		else:
			push_warning("DamageableComponent2D: 'damage' config not found; using defaults")
			_config = DamageConfig.new()
	# Apply config-driven merge/ram values once.
	hitstop_merge_window_ms = _config.hitstop_merge_window_ms
	ram_dedup_ttl_ms = _config.ram_dedup_ttl_ms
	max_ram_entries = _config.max_ram_entries


func _enter_tree() -> void:
	# Guard group prevents double-mount; "damageable" is joined deferred to avoid
	# same-frame spawn/query races (TR-dam-001).
	var parent: Node = get_parent()
	if parent.is_in_group("has_damageable"):
		push_error("DamageableComponent2D already mounted on %s" % parent.name)
		queue_free()
		return
	parent.add_to_group("has_damageable")
	call_deferred("_join_damageable_group")


func _join_damageable_group() -> void:
	if is_instance_valid(self):
		add_to_group("damageable")


func _exit_tree() -> void:
	remove_from_group("damageable")
	if is_instance_valid(get_parent()):
		get_parent().remove_from_group("has_damageable")
	for source in _invulnerable_timers.keys():
		var timer: Timer = _invulnerable_timers[source]
		if is_instance_valid(timer):
			timer.stop()
			timer.queue_free()
	_invulnerable_timers.clear()


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Set the entity's configured health after this component's _ready().
##
## Godot runs child _ready() before the parent's, so a mounted component has
## already snapshotted `current_health = max_health` from the SCENE value by the
## time the owning enemy script reads its config. Writing `max_health` alone
## then caps the bar but leaves the spawn pool at the scene number (buglist/
## combat/01). Callers that derive health from config must come through here,
## which moves the cap AND the pool together.
##
## Birth/override seam only: call before the entity has taken any damage. A
## combat-time health change (heal/damage) belongs to take_damage or a future
## dedicated API, not here.
func apply_max_health(health: int) -> void:
	max_health = maxi(health, 1)
	current_health = max_health


## Main damage entry point (CR-3). For EXPLOSION damage, Explosions (#5) passes
## raw geometry ([explosion_distance], [explosion_radius]); this component owns
## the F-7 falloff formula per ADR-0013. This component never queries physics space.
func take_damage(
		amount: float,
		instigator: Node = null,
		source: Node = null,
		damage_type: int = DamageType.DIRECT,
		hit_position: Vector2 = Vector2.ZERO,
		is_weakpoint: bool = false,
		knockback_override: float = -1.0,
		hit_normal: Vector2 = Vector2.ZERO,
		weapon_type: int = 0,
		dash_id: int = -1,
		action_id: int = -1,
		batch_id: int = -1,
		feedback_profile: int = 0,
		explosion_distance: float = 0.0,
		explosion_radius: float = 0.0
		) -> DamageEvent:

	# 1. Dead entities only produce grazing contact (CR-3 step 1).
	if is_dead:
		_emit_tier_b(instigator, source, damage_type, hit_position)
		return null

	# Ram dedup (sole ownership, TR-dam-006).
	if damage_type == DamageType.RAM and dash_id != -1:
		var ram_key: Array = [dash_id, _entity_id]
		if _is_ram_key_active(ram_key):
			_emit_tier_b(instigator, source, damage_type, hit_position)
			return null
		_record_ram_contact(ram_key)

	# 2. Invulnerability (CR-3 step 2).
	var invuln_source: StringName = _get_active_invulnerability_source()
	if invuln_source != &"":
		_emit_tier_c(instigator, source, damage_type, hit_position, invuln_source, hit_normal)
		return null

	# 3. Friendly fire (same player only, CR-1).
	var instigator_player_id: int = _player_index_of(instigator)
	var target_player_id: int = _player_index_of(get_parent())
	if instigator_player_id != -1 and target_player_id != -1 and instigator_player_id == target_player_id:
		_emit_tier_c(instigator, source, damage_type, hit_position, INVUL_SOURCE_FRIENDLY, hit_normal)
		return null

	# 4-6. Final damage (weakpoint, explosion falloff, min/clamp).
	var calculated: float = max(amount, 0.0)
	if is_weakpoint:
		calculated *= _config.weakpoint_multiplier

	# F-7 explosion falloff (ADR-0013): raw geometry → distance factor.
	# Inner ring (d ≤ inner_radius): full damage (factor = 1.0).
	# Outer ring (inner_radius < d ≤ explosion_radius): linear 1.0 → 0.0.
	# Beyond explosion_radius: 0 damage (Tier B grazing below).
	var explosion_factor: float = 1.0
	if damage_type == DamageType.EXPLOSION and explosion_radius > 0.0:
		if explosion_distance <= explosion_radius * _config.explosion_inner_ratio:
			explosion_factor = 1.0
		elif explosion_distance <= explosion_radius:
			var inner: float = explosion_radius * _config.explosion_inner_ratio
			explosion_factor = 1.0 - (explosion_distance - inner) / (explosion_radius - inner)
		else:
			explosion_factor = 0.0
	calculated *= explosion_factor

	var min_damage: int = 0
	if damage_type == DamageType.DIRECT or damage_type == DamageType.RAM:
		min_damage = 1
	elif damage_type == DamageType.EXPLOSION and explosion_factor > 0.0:
		min_damage = 1
	if damage_type == DamageType.RAM and amount < 0.0:
		# Invalid ram input: zero damage + Tier B + warning (CR-2).
		push_warning("DamageableComponent2D: negative ram base_damage treated as 0")
		min_damage = 0

	var final_damage: int = int(floor(calculated))
	final_damage = clamp(final_damage, min_damage, _config.max_damage_per_hit)

	var feedback_tier: int = FeedbackTier.TIER_A if final_damage > 0 else FeedbackTier.TIER_B

	# 7. State update.
	var old_health: int = current_health
	current_health = max(current_health - final_damage, 0)
	var killing_blow: bool = current_health <= 0 and old_health > 0

	# Build the immutable event once (reused for local + bus).
	var event := DamageEvent.new()
	event.final_damage = final_damage
	event.damage_type = damage_type
	event.is_weakpoint = is_weakpoint
	event.hit_position = hit_position
	event.hit_normal = hit_normal
	event.target_id = _entity_id
	event.instigator_id = instigator.get_instance_id() if is_instance_valid(instigator) else -1
	event.instigator_player_id = instigator_player_id
	event.instigator_position = instigator.global_position if is_instance_valid(instigator) else Vector2.ZERO
	event.source_id = source.get_instance_id() if is_instance_valid(source) else -1
	event.action_id = action_id
	event.batch_id = batch_id
	event.weapon_type = weapon_type
	event.dash_id = dash_id
	event.feedback_profile = feedback_profile
	event.is_player_target = target_player_id != -1
	event.player_index = target_player_id
	event.feedback_tier = feedback_tier
	event.block_type = -1
	event.explosion_distance = explosion_distance
	event.explosion_radius = explosion_radius

	# --- Fixed emission order (CR-7 / TR-dam-005) ---
	health_changed.emit(_entity_id, old_health, current_health, max_health)
	damage_taken.emit(_entity_id, event)

	# Immortal targets report the hit (feedback/VFX/audio all play with the real
	# final_damage) but the pool is restored before any death evaluation runs.
	if immortal:
		current_health = max_health

	if feedback_tier == FeedbackTier.TIER_A:
		CombatEventBus.combat_damage_resolved.emit(event)
		_apply_knockback(event, knockback_override, hit_normal, instigator)
		_apply_hitstop(event, is_weakpoint, damage_type)

	# 10. Death.
	if current_health <= 0 and old_health > 0:
		is_dead = true
		event.is_killing_blow = true
		entity_died.emit(_entity_id, event.instigator_id, damage_type, hit_position)
		CombatEventBus.combat_entity_died.emit(event)
		if get_parent().has_method("on_death"):
			get_parent().on_death()

	return event


## Add an invulnerability window for [source]. Same-source repeat calls do NOT
## refresh/extend an active window (TR-dam-004) — UNLESS [refresh] is true
## (ADR-0017, power-up shields): then the active window is silently torn down
## (no invincibility_ended — the shield never lapsed, VFX must not flash off)
## and re-added for the full [duration_ms]. Editing a running Timer's wait_time
## does NOT restart its cycle, so refresh is a stop/free/re-create, not an
## extension. Independent sources never interact (shield + star-cap + duang
## coexist; any one active means invulnerable).
func add_invulnerability(duration_ms: int, source: StringName, refresh: bool = false) -> void:
	# Presence in the map means active: the timeout callback (and
	# remove_invulnerability) erase the source, so no is_active()/time_left probe
	# is needed (Timer has no is_active() in Godot 4).
	if _invulnerable_timers.has(source):
		var existing: Timer = _invulnerable_timers[source]
		if is_instance_valid(existing):
			if not refresh:
				return
			# Silent teardown: stop/free the old window WITHOUT emitting
			# invincibility_ended (the fresh add below emits started, so VFX
			# sees a clean restart with no one-frame "shield down" flash).
			existing.stop()
			existing.queue_free()
			_invulnerable_timers.erase(source)
	var timer := Timer.new()
	timer.autostart = false
	timer.wait_time = duration_ms / 1000.0
	timer.one_shot = true
	add_child(timer)
	timer.timeout.connect(_on_invulnerability_timeout.bind(source), CONNECT_ONE_SHOT)
	_invulnerable_timers[source] = timer
	timer.start()
	invincibility_started.emit(_entity_id, duration_ms, source)


## Cancel an invulnerability source early.
func remove_invulnerability(source: StringName) -> void:
	if _invulnerable_timers.has(source):
		var timer: Timer = _invulnerable_timers[source]
		if is_instance_valid(timer):
			timer.stop()
			timer.queue_free()
		_invulnerable_timers.erase(source)
		invincibility_ended.emit(_entity_id, source)


## True if any invulnerability source is active.
func is_invulnerable() -> bool:
	return _get_active_invulnerability_source() != &""


## True if [source]'s invulnerability window is currently active (ADR-0017;
## per-source query used by power-up shield feedback/HUD).
func has_invulnerability_source(source: StringName) -> bool:
	if not _invulnerable_timers.has(source):
		return false
	var timer: Timer = _invulnerable_timers[source]
	return is_instance_valid(timer)


## Remaining invulnerability time for [source] in ms, or 0 if not active.
## Test/feedback seam (ADR-0012): the Duang component uses this to assert its
## 300ms source-"duang" i-frames and the same-source no-refresh rule.
func get_invulnerability_remaining_ms(source: StringName) -> int:
	if not _invulnerable_timers.has(source):
		return 0
	var timer: Timer = _invulnerable_timers[source]
	if not is_instance_valid(timer):
		return 0
	return int(round(timer.time_left * 1000.0))


## Override config (tests / alternate tuning).
func test_set_config(config: DamageConfig) -> void:
	_config = config
	hitstop_merge_window_ms = config.hitstop_merge_window_ms
	ram_dedup_ttl_ms = config.ram_dedup_ttl_ms
	max_ram_entries = config.max_ram_entries


## Reset health/timers/ram/hitstop state (CR-6a).
func _test_reset() -> void:
	current_health = max_health
	is_dead = false
	for source in _invulnerable_timers.keys():
		var timer: Timer = _invulnerable_timers[source]
		if is_instance_valid(timer):
			timer.stop()
			timer.queue_free()
	_invulnerable_timers.clear()
	_recent_ram_sources.clear()
	_hitstop_window_start = -1.0
	_current_max_hitstop = 0


# ---------------------------------------------------------------------------
# Internal helpers
# ---------------------------------------------------------------------------

func _player_index_of(node: Node) -> int:
	if is_instance_valid(node) and node.has_method("get_player_index"):
		return int(node.get_player_index())
	return -1


func _get_active_invulnerability_source() -> StringName:
	# A source is present iff its one-shot timer is still running; the timeout
	# callback erases it. Defensively drop any invalid (freed) timer entry.
	for source in _invulnerable_timers.keys():
		var timer: Timer = _invulnerable_timers[source]
		if is_instance_valid(timer):
			return source
		_invulnerable_timers.erase(source)
	return &""


func _on_invulnerability_timeout(source: StringName) -> void:
	_invulnerable_timers.erase(source)
	invincibility_ended.emit(_entity_id, source)


# --- Ram dedup (TR-dam-006) ---

func _is_ram_key_active(ram_key: Array) -> bool:
	if not _recent_ram_sources.has(ram_key):
		return false
	var entry_time: float = _recent_ram_sources[ram_key]
	if Time.get_ticks_msec() - entry_time > ram_dedup_ttl_ms:
		_recent_ram_sources.erase(ram_key)
		return false
	return true


func _record_ram_contact(ram_key: Array) -> void:
	if _recent_ram_sources.size() >= max_ram_entries:
		var oldest_key = null
		var oldest_time: float = INF
		for key in _recent_ram_sources:
			if float(_recent_ram_sources[key]) < oldest_time:
				oldest_time = float(_recent_ram_sources[key])
				oldest_key = key
		if oldest_key != null:
			_recent_ram_sources.erase(oldest_key)
	_recent_ram_sources[ram_key] = Time.get_ticks_msec()


# --- Knockback (TR-dam-008: raw acceleration, NO mass division) ---

func _apply_knockback(event: DamageEvent, knockback_override: float,
		hit_normal: Vector2, instigator: Node) -> void:
	var force: float
	if knockback_override >= 0.0:
		force = knockback_override
	else:
		force = event.final_damage * _config.knockback_per_damage

	var triggers_knockback: bool = true
	if event.is_player_target:
		force *= _config.player_knockback_mult
		triggers_knockback = false

	var direction: Vector2
	if hit_normal.length_squared() > 0.001:
		direction = hit_normal.normalized()
	elif is_instance_valid(instigator):
		direction = (get_parent().global_position - instigator.global_position).normalized()
	else:
		direction = Vector2.UP

	var parent: Node = get_parent()
	if parent.has_method("apply_external_force"):
		parent.apply_external_force(direction, force, _config.knockback_duration_ms,
			&"damage", triggers_knockback)

	knockback_applied.emit(_entity_id, force, direction, _config.knockback_duration_ms,
		&"damage", triggers_knockback)


# --- Hit-stop merge (TR-dam-007) ---

func _apply_hitstop(event: DamageEvent, is_weakpoint: bool, damage_type: int) -> void:
	# LASER_BEAM is fully exempt from hit-stop (Charged Weapon #3 CR-7 / #12 CR-3
	# step 9), including kills and laser-triggered explosions.
	if event.feedback_profile == _config.feedback_profile_laser_beam:
		return

	# Local duration scales with absolute damage (same formula for player/enemy
	# in the minimal build; player 20-50ms, enemy 30-80ms per ADR).
	var base_duration: int
	if event.is_player_target:
		base_duration = int(clamp(lerp(20.0, 50.0, float(event.final_damage) / 30.0), 20.0, 50.0))
	else:
		base_duration = int(clamp(lerp(30.0, 80.0, float(event.final_damage) / 30.0), 30.0, 80.0))
	if is_weakpoint:
		base_duration = int(float(base_duration) * 1.5)

	# Global time-scale reserved for weakpoint/explosion (NOT routine kills —
	# validated vertical-slice feel; see class doc note).
	var is_global: bool = is_weakpoint or damage_type == DamageType.EXPLOSION

	var now: float = Time.get_ticks_msec()
	if _hitstop_window_start < 0.0 or now - _hitstop_window_start > hitstop_merge_window_ms:
		_hitstop_window_start = now
		_current_max_hitstop = base_duration
		hitstop_started.emit(_entity_id, base_duration, is_global)
		if is_global and Engine.is_editor_hint() == false:
			# Feel is the only game-code time-scale entry point (ADR-0021);
			# Juicee owns the actual Engine.time_scale write. Routine
			# explosions use GLOBAL_SLOW (0.8x); Duang FULL_FREEZE is
			# requested by the Duang component directly.
			Feel.slow(base_duration, Feel.Tier.GLOBAL_SLOW)
			# Frame-scoped hitstop_triggering for VFX frame-1 join (ADR-0013 §Key Interfaces).
			CombatEventBus.add_hitstop_triggering(event.batch_id)
	else:
		if base_duration > _current_max_hitstop:
			_current_max_hitstop = base_duration


# --- Tier B/C contact events ---

func _emit_tier_b(instigator: Node, source: Node, damage_type: int,
		hit_position: Vector2) -> void:
	var event := DamageEvent.new()
	event.final_damage = 0
	event.damage_type = damage_type
	event.hit_position = hit_position
	event.target_id = _entity_id
	event.instigator_id = instigator.get_instance_id() if is_instance_valid(instigator) else -1
	event.source_id = source.get_instance_id() if is_instance_valid(source) else -1
	event.feedback_tier = FeedbackTier.TIER_B
	event.block_type = -1
	damage_taken.emit(_entity_id, event)


func _emit_tier_c(instigator: Node, source: Node, damage_type: int,
		hit_position: Vector2, source_name: StringName, hit_normal: Vector2) -> void:
	var event := DamageEvent.new()
	event.final_damage = 0
	event.damage_type = damage_type
	event.hit_position = hit_position
	event.target_id = _entity_id
	event.instigator_id = instigator.get_instance_id() if is_instance_valid(instigator) else -1
	event.source_id = source.get_instance_id() if is_instance_valid(source) else -1
	event.feedback_tier = FeedbackTier.TIER_C
	match source_name:
		INVUL_SOURCE_DASH: event.block_type = BlockType.DASH_INVULN
		INVUL_SOURCE_HIT: event.block_type = BlockType.HIT_INVULN
		INVUL_SOURCE_DUANG: event.block_type = BlockType.DUANG_COUNTER
		INVUL_SOURCE_FRIENDLY: event.block_type = BlockType.FRIENDLY_FIRE
		_: event.block_type = BlockType.DASH_INVULN
	damage_taken.emit(_entity_id, event)

	var direction: Vector2
	if hit_normal.length_squared() > 0.001:
		direction = hit_normal.normalized()
	elif is_instance_valid(instigator):
		direction = (get_parent().global_position - instigator.global_position).normalized()
	else:
		direction = Vector2.UP
	var push_force: float = _config.friendly_push_force if source_name == INVUL_SOURCE_FRIENDLY else _config.invulnerable_push_force
	var parent: Node = get_parent()
	if parent.has_method("apply_external_force"):
		parent.apply_external_force(direction, push_force, _config.knockback_duration_ms,
			source_name, false)
	knockback_applied.emit(_entity_id, push_force, direction, _config.knockback_duration_ms,
		source_name, false)
