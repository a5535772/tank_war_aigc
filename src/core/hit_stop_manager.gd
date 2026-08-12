extends Node

## Sole writer of Engine.time_scale (ADR-0014, Proposed — validated by vertical
## slice prototype 2026-08-07 and this manager's GUT tests).
##
## Gameplay calls request_hitstop() synchronously during its frame-N path
## (inside damage settlement or Duang success). The manager only records the
## request; the strongest is applied exactly once in its _physics_process at
## priority +900 (after VFX reads at +800, before Resources at +1000).
##
## Reset uses WALL CLOCK: because time_scale=0 freezes _physics_process, the
## clear is checked in an always-ticking _process (PROCESS_MODE_ALWAYS) using
## Time.get_ticks_msec(). AudioServer keeps playing at time_scale=0, so the
## Duang clang / explosion boom stay audible during the freeze.

## Hit-stop strength tiers. Higher number = stronger (wins).
enum Tier {
	EXEMPT = 0,       # LASER_BEAM — conceptual; callers simply don't request.
	GLOBAL_SLOW = 2,  # Engine.time_scale = 0.8 — explosion big multi-hit.
	FULL_FREEZE = 3,  # Engine.time_scale = 0.0 — Duang success.
}

## Fired when a tier is applied. Audio/VFX subscribe for LPF/duck and stagger.
signal hitstop_applied(tier: int, duration_ms: int)
## Fired once when time returns to 1.0 after an active hit-stop.
signal hitstop_cleared()

## time_scale applied for GLOBAL_SLOW. Data-driven from explosions.tres later;
## phase-0 constant until that config lands in phase 5.
const GLOBAL_SLOW_SCALE := 0.8
## No active tier sentinel (lower than any real tier).
const _TIER_NONE := -1

var _pending_tier: int = _TIER_NONE
var _pending_duration_ms: int = 0

var _active_tier: int = _TIER_NONE
var _clear_at_wall_ms: int = 0

# Injected wall-clock source (tests). Production = Time.get_ticks_msec.
var _clock: Callable = Callable()


func _ready() -> void:
	# +900: apply after VFX reads (+800), before Resources settles (+1000).
	process_physics_priority = 900
	# The reset check must tick even when time_scale=0.
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not _clock.is_valid():
		_clock = func() -> int: return Time.get_ticks_msec()


## Request a hit-stop. Safe to call multiple times per frame:
## strongest tier wins; same-tier durations take the MAX. Never call from a
## deferred handler that may run at frame N+1.
func request_hitstop(tier: int, duration_ms: int, _batch_id: int = -1) -> void:
	if tier <= Tier.EXEMPT:
		return
	if duration_ms <= 0:
		return
	if tier > _pending_tier:
		_pending_tier = tier
		_pending_duration_ms = duration_ms
	elif tier == _pending_tier:
		_pending_duration_ms = max(_pending_duration_ms, duration_ms)


# Apply the strongest pending request once per physics frame (+900).
func _physics_process(_delta: float) -> void:
	if _pending_tier == _TIER_NONE:
		return
	var tier: int = _pending_tier
	var duration_ms: int = _pending_duration_ms
	_pending_tier = _TIER_NONE
	_pending_duration_ms = 0

	if tier > _active_tier:
		_apply(tier, duration_ms)
	elif tier == _active_tier:
		# Same-tier concurrent: extend only via max end time (no summation).
		_clear_at_wall_ms = max(_clear_at_wall_ms, _now_ms() + duration_ms)


# Wall-clock reset. Ticks while frozen because process_mode is ALWAYS.
func _process(_delta: float) -> void:
	if _active_tier == _TIER_NONE:
		return
	if _now_ms() >= _clear_at_wall_ms:
		Engine.time_scale = 1.0
		_active_tier = _TIER_NONE
		_clear_at_wall_ms = 0
		hitstop_cleared.emit()


## Inject a wall-clock source for deterministic tests.
func _set_clock(callable: Callable) -> void:
	_clock = callable


## Test seam (TR-test-004): restore time_scale and clear all state.
func _test_reset() -> void:
	Engine.time_scale = 1.0
	_pending_tier = _TIER_NONE
	_pending_duration_ms = 0
	_active_tier = _TIER_NONE
	_clear_at_wall_ms = 0
	# Restore the real wall clock so an injected test clock cannot leak into
	# other test files or production runs.
	_clock = func() -> int: return Time.get_ticks_msec()


# ---------------------------------------------------------------------------

func _apply(tier: int, duration_ms: int) -> void:
	var scale: float = 1.0
	match tier:
		Tier.FULL_FREEZE:
			scale = 0.0
		Tier.GLOBAL_SLOW:
			scale = GLOBAL_SLOW_SCALE
		_:
			scale = 1.0
	_active_tier = tier
	_clear_at_wall_ms = _now_ms() + duration_ms
	Engine.time_scale = scale
	hitstop_applied.emit(tier, duration_ms)


func _now_ms() -> int:
	return int(_clock.call())
