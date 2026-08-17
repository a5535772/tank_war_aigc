extends Node

const ExplosionEvent = preload("res://src/gameplay/explosions/explosion_event.gd")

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
## Emitted for each barrel in a chain reaction when that barrel blows (damage
## already applied), in fuse-walk detonation order (ADR-0013).
signal explosion_detonated(event: ExplosionEvent)
## Emitted when a bullet hits non-damageable geometry (a wall / prop) and is
## spent. Presentation (spark + bullet-hole decal) listens; gameplay does not.
signal projectile_impacted(position: Vector2, normal: Vector2, from_player: bool)

# The ONLY acceptable mutable state: monotonic ID generators (ADR-0004 §Constraints).
var _next_action_id: int = 1
var _next_batch_id: int = 1

## Frame-scoped set of batch_ids whose take_damage() triggered hit-stop this
## physics frame. Written synchronously at priority 0 by DamageableComponent2D;
## read at +800 by VFX (#24); cleared at −100 by ExplosionSystem.
## See ADR-0013 §Key Interfaces / ADR-0014 §Frame ordering.
var hitstop_triggering: Array[int] = []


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


## Add a batch_id to the frame-scoped hitstop_triggering set.
## Called synchronously from DamageableComponent2D._apply_hitstop() during
## priority-0 damage settlement. Idempotent (duplicate adds are safe).
func add_hitstop_triggering(batch_id: int) -> void:
	if not hitstop_triggering.has(batch_id):
		hitstop_triggering.append(batch_id)


## Clear the frame-scoped hitstop_triggering set.
## Called by ExplosionSystem at _physics_process priority −100 step ①.
func clear_hitstop_triggering() -> void:
	hitstop_triggering.clear()


## Test seam (TR-test-004): reset both ID counters to 1.
func _test_reset() -> void:
	_next_action_id = 1
	_next_batch_id = 1
