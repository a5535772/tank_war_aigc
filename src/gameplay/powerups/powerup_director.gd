extends Node
## PowerupDirector — autoload owning the arcade power-up loop (#6 star growth
## + #14 pickups; see design/gdd/powerups.md).
##
## Autoload constraints: NO class_name (project autoload rule), registered
## after Resources in project.godot. Persists star_level across levels; Arena
## owns the pickup nodes and calls apply_pickup() on pickup.
##
## M2 story 1 scope: star-level state machine, F-1 multiplier lookup, death
## penalty, weight/chance rolls (injectable RNG), and the delta-accumulator
## freeze clock. SHIELD/AIRSTRIKE effects land in stories 5/6; pickup entity
## and drop wiring land in stories 3/4.

## Emitted when star_level changes (level-up or death penalty).
signal star_level_changed(new_level: int)
## Emitted when an invulnerability window is REQUESTED (Director decides; the
## Arena applies it to the player DamageableComponent2D via add_invulnerability
## with refresh=true — ADR-0017). SHIELD pickup uses &"powerup_shield" (rule 14).
## &"powerup_star_cap" is kept as a known source so reset teardown can strip it,
## but Combat Loop v2 no longer produces it (⭐ fills energy instead).
signal shield_granted(source: StringName, duration_ms: float)
## Emitted by reset_all(): the Arena must tear down the player's shield sources
## (return-to-menu / campaign restart, AC-5 / edge case 13).
signal shields_cleared()
## Emitted when the world freeze starts (duration in ms).
signal freeze_started(duration_ms: float)
## Emitted once when the freeze clock reaches zero.
signal freeze_ended()
## Emitted when a STAR pickup is collected (Combat Loop v2, LOOP-01). The ⭐ no
## longer auto-levels: it fills the picking player's energy bar to 100% (Arena
## wires this to the CombatLoop). player_id is the collecting player slot.
signal star_pickup_collected(player_id: int)
## Emitted when a drop is DECIDED (kind + position). Arena instantiates and
## owns the Pickup node; is_wave_clear marks the center-of-field safe-position
## drop (rule 17 — Arena runs the rejection-sample placement for those).
signal pickup_spawn_requested(kind: int, position: Vector2, is_wave_clear: bool)
## Emitted when an AIRSTRIKE pickup is collected (rule 15). The Director decides
## but does not execute: the Arena owns the player node and scene tree, so it
## allocates the action_id and runs AirstrikeExecutor (ADR-0018).
signal airstrike_requested()

## Invulnerability source names (rule 14 / AC-5 teardown).
const SOURCE_POWERUP_SHIELD := &"powerup_shield"
## Legacy cap-shield source; no longer granted in Combat Loop v2, but reset_all
## still strips it so a stale window from an older build can't survive a restart.
const SOURCE_STAR_CAP := &"powerup_star_cap"

## Feedback profile for airstrike kills (GDD rule 15; story 6 canonicalizes it
## on DamageEvent alongside LASER=4). Used here to filter airstrike drops.
const FEEDBACK_PROFILE_AIRSTRIKE := 5
## player_lifecycle_changed state for respawn (CombatEventBus contract).
const LIFECYCLE_RESPAWNED := 3

var _config: PickupConfig = null
## Untyped so tests can inject a scripted RNG stub (duck-typed randf()).
var _rng = null
## Alive field pickups in spawn order (oldest first) for MAX_PICKUPS_ALIVE
## eviction (rule 20). Nodes are owned by Arena; the director only tracks/freees.
var _active_pickups: Array = []
var _star_level: int = 0
## Freeze clock in ms, delta-accumulator (F-4). 0 = not frozen.
var _frozen_remaining_ms: float = 0.0
## Death-event idempotency latch (rule 10): one penalty per life.
var _death_penalty_latched: bool = false
## Per-explosion-chain drop counts: action_id → drops produced (F-3 cap).
var _chain_drops: Dictionary = {}


func _ready() -> void:
	if _config == null:
		_config = PickupConfig.new()
	if _rng == null:
		_rng = RandomNumberGenerator.new()
	# Drop-source subscriptions (ADR-0016: the bus DamageEvent already carries
	# feedback_profile / is_player_target / position — no Arena kill signal).
	_connect_once(CombatEventBus.combat_entity_died, _on_combat_entity_died)
	_connect_once(CombatEventBus.explosion_detonated, _on_explosion_detonated)
	_connect_once(CombatEventBus.player_lifecycle_changed, _on_player_lifecycle_changed)


func _connect_once(sig: Signal, cb: Callable) -> void:
	if not sig.is_connected(cb):
		sig.connect(cb)


func _physics_process(delta: float) -> void:
	_tick_clock(delta)


# --- Config / RNG injection --------------------------------------------------

## Inject a PickupConfig (production: ConfigCatalog; tests: custom config).
func set_config(cfg: PickupConfig) -> void:
	_config = cfg


## Test seam alias for set_config (consistent with the other test_ seams).
func test_set_config(cfg: PickupConfig) -> void:
	set_config(cfg)


## The active PickupConfig (Pickup entities read lifetime/blink from here).
func get_pickup_config() -> PickupConfig:
	return _config


## Test seam: inject a deterministic RNG (seeded or a scripted randf() stub).
func test_set_rng(rng) -> void:
	_rng = rng


# --- Star level (rules 8-12) -------------------------------------------------

## Current star level (0..max_star_level).
func get_star_level() -> int:
	return _star_level


## Test seam: set the star level directly, clamped to config range.
func test_set_star_level(level: int) -> void:
	_star_level = clampi(level, 0, _config.max_star_level)


## Production API (Combat Loop v2, LOOP-01): move the star/LV level to [level],
## clamped to [0, max_star_level]. Emits star_level_changed only on real change.
## The level drives the F-1 multiplier table exactly as before.
func set_star_level(level: int) -> void:
	var clamped := clampi(level, 0, _config.max_star_level)
	if clamped == _star_level:
		return
	_star_level = clamped
	star_level_changed.emit(_star_level)


## Production API: reset to LV0 (death / level change — GDD §3.1).
func reset_star_level() -> void:
	set_star_level(0)


## Multiplier for [axis] at star [level] (F-1 table). level = null means the
## current star level. Out-of-range levels clamp to 0 / max_star_level.
func get_star_multiplier(axis: int, level: Variant = null) -> float:
	var lvl: int = _star_level if level == null else int(level)
	lvl = clampi(lvl, 0, _config.max_star_level)
	match axis:
		PickupConfig.Axis.BULLET_DAMAGE:
			return _config.mult_bullet_damage[lvl]
		PickupConfig.Axis.FIRE_COOLDOWN:
			return _config.mult_fire_cooldown[lvl]
		PickupConfig.Axis.AMMO_REGEN_PER_SEC:
			return _config.mult_ammo_regen_per_sec[lvl]
		PickupConfig.Axis.BULLET_SPEED:
			return _config.mult_bullet_speed[lvl]
		PickupConfig.Axis.LASER_BEAM_DAMAGE:
			return _config.mult_laser_beam_damage[lvl]
		PickupConfig.Axis.ENERGY_GAIN:
			return _config.mult_energy_gain[lvl]
		_:
			push_warning("PowerupDirector: unknown multiplier axis %d" % axis)
			return 1.0


## Apply a picked-up kind. player_id routes the ⭐ energy fill to the collecting
## player's CombatLoop (single-player in the MVP; co-op arrives with #7).
func apply_pickup(kind: int, player_id: int = 0) -> void:
	match kind:
		PickupConfig.PickupKind.STAR:
			_apply_star(player_id)
		PickupConfig.PickupKind.FREEZE:
			_apply_freeze()
		PickupConfig.PickupKind.SHIELD:
			shield_granted.emit(SOURCE_POWERUP_SHIELD, _config.shield_duration_sec * 1000.0)
		PickupConfig.PickupKind.AIRSTRIKE:
			# Rule 15: execution lives in the Arena (scene-tree ownership);
			# one signal = one strike with a shared action_id (ADR-0018).
			airstrike_requested.emit()
		_:
			push_warning("PowerupDirector: unknown pickup kind %d" % kind)


## Combat Loop v2 (LOOP-01): a STAR fills the player's energy bar instead of
## auto-leveling. Applies at every level including LV3 (fills / refreshes hold).
func _apply_star(player_id: int) -> void:
	star_pickup_collected.emit(player_id)


## Player death hook (Combat Loop v2, GDD §3.1): LV resets to 0 (the old
## "lose one level" penalty is replaced). Idempotent per life: multiple lethal
## damage sources in the same frame penalize exactly once.
func notify_player_died() -> void:
	if _death_penalty_latched:
		return
	_death_penalty_latched = true
	if _star_level != 0:
		_star_level = 0
		star_level_changed.emit(0)


## Re-arm the death-penalty latch (called on player respawn).
func notify_player_respawned() -> void:
	_death_penalty_latched = false


# --- Freeze clock (rule 16, F-4) ---------------------------------------------

## True while the world is frozen.
func is_world_frozen() -> bool:
	return _frozen_remaining_ms > 0.0


func _apply_freeze() -> void:
	_frozen_remaining_ms = _config.freeze_duration_sec * 1000.0
	freeze_started.emit(_frozen_remaining_ms)


## Advance the freeze clock by [delta_sec] of game time. _physics_process uses
## the same path, so pause (process_mode PAUSABLE) and hit-stop time_scale
## scaling apply naturally.
func _tick_clock(delta_sec: float) -> void:
	if _frozen_remaining_ms <= 0.0:
		return
	_frozen_remaining_ms = maxf(0.0, _frozen_remaining_ms - delta_sec * 1000.0)
	if _frozen_remaining_ms <= 0.0:
		freeze_ended.emit()


## Test seam: set the freeze clock directly (ms; 0 = thawed).
func test_set_time_msec(ms: float) -> void:
	var was_frozen := _frozen_remaining_ms > 0.0
	_frozen_remaining_ms = maxf(0.0, ms)
	if was_frozen and not is_world_frozen():
		freeze_ended.emit()


## Test seam: advance the freeze clock by [ms] of deterministic game time.
func test_advance_time(ms: float) -> void:
	_tick_clock(ms / 1000.0)


# --- Drop rolls (F-3; pure logic) --------------------------------------------

## Bernoulli drop roll: true when rng.randf() < chance.
func _should_drop(chance: float) -> bool:
	return _rng.randf() < chance


## Weight-table kind roll. Returns a PickupKind; cumulative-weight landing on
## t = rng.randf() * weight_sum (F-3; randf() is [0,1), so t is [0,sum)).
func _pick_kind() -> int:
	var kinds := [
		PickupConfig.PickupKind.STAR,
		PickupConfig.PickupKind.SHIELD,
		PickupConfig.PickupKind.AIRSTRIKE,
		PickupConfig.PickupKind.FREEZE,
	]
	var weights := [
		_config.weight_star,
		_config.weight_shield,
		_config.weight_airstrike,
		_config.weight_freeze,
	]
	var total := 0
	for w in weights:
		total += w
	var t: float = _rng.randf() * float(total)
	var acc := 0.0
	for i in weights.size():
		acc += float(weights[i])
		if t < acc:
			return kinds[i]
	return kinds.back()


# --- Pickup active list (rule 20) --------------------------------------------

## Called by every Pickup on _ready(). Past max_pickups_alive the OLDEST
## pickup is evicted (queue_free) — an O(1) FIFO cap (rule 20 / AC-22).
func register_pickup(pickup: Node) -> void:
	if not is_instance_valid(pickup):
		return
	var cb := _on_pickup_tree_exited.bind(pickup)
	if not pickup.tree_exited.is_connected(cb):
		pickup.tree_exited.connect(cb)
	_active_pickups.append(pickup)
	while _active_pickups.size() > _config.max_pickups_alive:
		var oldest: Node = _active_pickups[0]
		_active_pickups.erase(oldest)
		if is_instance_valid(oldest):
			oldest.queue_free()


## Number of tracked alive pickups (tests/HUD).
func get_active_pickup_count() -> int:
	return _active_pickups.size()


## tree_exited carries no args; the node is bound at connect time.
func _on_pickup_tree_exited(pickup: Node) -> void:
	_active_pickups.erase(pickup)


# --- Drop sources (rule 17-18, F-3; ADR-0016) --------------------------------

## Called by Arena on wave clear. Indices are 0-based (GDD override keys are
## 1-based, matching a human-facing campaign numbering). Always produces one
## drop: a forced kind from wave_drop_overrides, otherwise a weight roll.
func on_wave_cleared(level_index_0based: int, wave_index_0based: int) -> void:
	var key := Vector2i(level_index_0based + 1, wave_index_0based + 1)
	var kind: int = _config.wave_drop_overrides.get(key, _pick_kind())
	# Position is Arena's job (autoload has no arena geometry) — zero sentinel.
	pickup_spawn_requested.emit(kind, Vector2.ZERO, true)


func _on_combat_entity_died(event: DamageEvent) -> void:
	# Practice benches must never roll drops: the dummy would litter the field.
	if GameDirector.is_bench_mode():
		return
	if event.is_player_target:
		# Player death routes to the star penalty (rule 10); never a pickup.
		notify_player_died()
		return
	if not event.is_killing_blow:
		return
	# Rule 15: airstrike-executed enemies do not roll drops (kills the
	# airstrike → loot → airstrike positive loop).
	if event.feedback_profile == FEEDBACK_PROFILE_AIRSTRIKE:
		return
	# M3 seam: elites force a drop (drop_chance_elite=1.0). The elite flag is
	# not on DamageEvent yet (enemy interface ADR, M3); until then always use
	# the normal-enemy chance.
	var is_elite := false
	var chance: float = _config.drop_chance_elite if is_elite else _config.drop_chance_normal_enemy
	if _should_drop(chance):
		pickup_spawn_requested.emit(_pick_kind(), _death_position(event), false)


func _on_explosion_detonated(event) -> void:
	# Each detonating barrel rolls independently, but one chain (same
	# action_id) never produces more than max_drops_per_chain (rule 17).
	var produced: int = int(_chain_drops.get(event.action_id, 0))
	if produced >= _config.max_drops_per_chain:
		return
	if not _should_drop(_config.drop_chance_barrel):
		return
	_chain_drops[event.action_id] = produced + 1
	pickup_spawn_requested.emit(_pick_kind(), event.position, false)


func _on_player_lifecycle_changed(_player_id: int, state: int) -> void:
	if state == LIFECYCLE_RESPAWNED:
		notify_player_respawned()


## Resolve a drop position from a death event: hit position first, then the
## dead node's transform if the hit point wasn't populated.
##
## The target is often already freed by the time the death event reaches us
## (kill → queue_free → deferred signal); the id guard sends a freed target to
## the zero sentinel. The guard itself prints `Condition "slot >= slot_max" is
## true` for an id whose ObjectDB slot was never allocated — real ids never do,
## so fabricated events must use -1 (no target), never a made-up number.
func _death_position(event: DamageEvent) -> Vector2:
	if event.hit_position.length_squared() > 0.0001:
		return event.hit_position
	if event.target_id >= 0 and is_instance_id_valid(event.target_id):
		var node := instance_from_id(event.target_id) as Node2D
		if node != null:
			return node.global_position
	return Vector2.ZERO


# --- Lifecycle ----------------------------------------------------------------

## Full reset: return-to-menu / campaign restart (rule A.7, edge case 13).
## Frees every field pickup (Arena teardown covers level transitions; this is
## the return-to-menu path where no scene change happens). Also strips the
## player's powerup shield sources.
func reset_all() -> void:
	_star_level = 0
	_frozen_remaining_ms = 0.0
	_death_penalty_latched = false
	_chain_drops.clear()
	# Ask the Arena to strip the player's powerup shield sources (AC-5). Scene
	# transitions already free the component; this covers the no-scene-change
	# restart path.
	shields_cleared.emit()
	if is_inside_tree():
		for p in get_tree().get_nodes_in_group("pickups"):
			if is_instance_valid(p):
				p.queue_free()
	_active_pickups.clear()


## Test seam: full state reset with fresh defaults (isolated_gut_test hooks
## this for order-independent runs). Does NOT free scene nodes — test teardown
## owns the tree; it just drops the tracking list.
func _test_reset() -> void:
	_star_level = 0
	_frozen_remaining_ms = 0.0
	_death_penalty_latched = false
	_active_pickups.clear()
	_chain_drops.clear()
	_config = PickupConfig.new()
	_rng = RandomNumberGenerator.new()
