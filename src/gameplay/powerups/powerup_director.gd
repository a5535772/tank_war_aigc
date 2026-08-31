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
## Emitted when STAR is picked up at max level: the ⭐→🛡 conversion (rule 11).
## Story 5 wires this to DamageableComponent2D with the independent source.
signal star_cap_shield_granted(source: StringName, duration_ms: float)
## Emitted when the world freeze starts (duration in ms).
signal freeze_started(duration_ms: float)
## Emitted once when the freeze clock reaches zero.
signal freeze_ended()

## Invulnerability source names (rule 14 / edge case 2).
const SOURCE_POWERUP_SHIELD := &"powerup_shield"
const SOURCE_STAR_CAP := &"powerup_star_cap"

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


func _ready() -> void:
	if _config == null:
		_config = PickupConfig.new()
	if _rng == null:
		_rng = RandomNumberGenerator.new()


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


## Apply a picked-up kind. player_id is reserved for co-op (#7); single-player
## only in the MVP.
func apply_pickup(kind: int, _player_id: int = 0) -> void:
	match kind:
		PickupConfig.PickupKind.STAR:
			_apply_star()
		PickupConfig.PickupKind.FREEZE:
			_apply_freeze()
		PickupConfig.PickupKind.SHIELD:
			pass # Story 5: invulnerability refresh contract (ADR with #12).
		PickupConfig.PickupKind.AIRSTRIKE:
			pass # Story 6: execute normal enemies, #13 third energy tier.
		_:
			push_warning("PowerupDirector: unknown pickup kind %d" % kind)


func _apply_star() -> void:
	if _star_level < _config.max_star_level:
		_star_level += 1
		star_level_changed.emit(_star_level)
	else:
		# Rule 11: no reroll at cap — convert to a short independent shield.
		star_cap_shield_granted.emit(SOURCE_STAR_CAP, _config.star_cap_shield_sec * 1000.0)


## Player death hook (rule 10). Idempotent per life: multiple lethal damage
## sources in the same frame penalize exactly once.
func notify_player_died() -> void:
	if _death_penalty_latched:
		return
	_death_penalty_latched = true
	var before := _star_level
	_star_level = maxi(0, _star_level - _config.star_death_penalty_levels)
	if _star_level != before:
		star_level_changed.emit(_star_level)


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


# --- Lifecycle ----------------------------------------------------------------

## Full reset: return-to-menu / campaign restart (rule A.7, edge case 13).
## Frees every field pickup (Arena teardown covers level transitions; this is
## the return-to-menu path where no scene change happens). Story 5 also clears
## player shield sources here.
func reset_all() -> void:
	_star_level = 0
	_frozen_remaining_ms = 0.0
	_death_penalty_latched = false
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
	_config = PickupConfig.new()
	_rng = RandomNumberGenerator.new()
