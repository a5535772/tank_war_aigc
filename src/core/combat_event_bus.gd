extends Node

## Cross-system combat event router (ADR-0004, Accepted).
##
## Registered as the SECOND autoload (after ConfigCatalog). The bus is a pure
## event router: it holds no gameplay state except two monotonic ID counters.
## Publishers emit SYNCHRONOUSLY during their priority-0 _physics_process;
## subscribers needing frame-end aggregation (Resources at +1000) only append
## to a cache in the handler and settle in their own _physics_process.

# --- Fixed, typed event contract ---

## Emitted when damage resolves at FeedbackTier TIER_A/B/C (never TIER_D).
signal combat_damage_resolved(event: DamageEvent)
## Emitted immediately after combat_damage_resolved when is_killing_blow.
signal combat_entity_died(event: DamageEvent)
## Emitted when a Duang parry succeeds (ADR-0012). [reflected_projectile_ids]
## carries every bullet reflected by that single press (no duplicates, no
## omissions); Resources grants one scaled reward from the count.
signal armor_counter_succeeded(action_id: int, player_id: int, reflected_projectile_ids: Array)
## Emitted on player join/leave/death/respawn. state: 0=JOINED 1=LEFT 2=DIED 3=RESPAWNED.
signal player_lifecycle_changed(player_id: int, state: int)

# The ONLY acceptable mutable state: monotonic ID generators (ADR-0004 §Constraints).
var _next_action_id: int = 1
var _next_batch_id: int = 1


## Allocate a globally unique action ID. Call ONCE at chain initiation (weapon
## fire, dash start, Duang activation). All events in one chain share it.
func allocate_action_id() -> int:
	var result: int = _next_action_id
	_next_action_id += 1
	return result


## Allocate a globally unique batch ID. Call ONCE per explosion at detonation.
func allocate_batch_id() -> int:
	var result: int = _next_batch_id
	_next_batch_id += 1
	return result


## The bus has no Config dependency and does nothing in _ready.
func _ready() -> void:
	pass


## Test seam (TR-test-004): reset both ID counters to 1.
func _test_reset() -> void:
	_next_action_id = 1
	_next_batch_id = 1
