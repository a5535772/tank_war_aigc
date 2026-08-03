# ADR-0004: CombatEventBus — Cross-System Combat Event Aggregation

## Status
**Accepted** (2026-07-31 — CONFLICT-1 mutable-state wording amended 2026-07-31; E1 physics_frame priority verification resolved by ADR-0007 proving `Node.process_physics_priority` (lower=earlier) is the correct mechanism, not a hallucinated signal-connection priority. See Amendment note below.)

**Amendment 2026-07-31 (post-review corrections applied):**
- §Constraints and §Consequences corrected: the bus owns two monotonic ID counters (`_next_action_id`, `_next_batch_id`); this is the ONLY acceptable mutable state (ID generation, no gameplay semantics). Earlier wording claimed "no mutable state" which was inaccurate.
- §GDD Requirements Addressed: added ID-allocation contract row.
- §Engine Compatibility Verification Required: updated to reference `process_physics_priority` (not signal-connection priority, which does not exist in Godot 4.6); Resources aggregates at `process_physics_priority = +1000` per ADR-0007.

## Date
2026-07-20

## Engine Compatibility

| Field | Value |
|-------|-------|
| **Engine** | Godot 4.6 |
| **Domain** | Core (Event Architecture / Autoload) |
| **Knowledge Risk** | HIGH — Godot 4.4/4.5/4.6 are post-LLM-cutoff |
| **References Consulted** | `docs/engine-reference/godot/VERSION.md`; `docs/engine-reference/godot/breaking-changes.md`; `docs/engine-reference/godot/deprecated-apis.md`; `docs/architecture/adr-0001-config-catalog-architecture.md` (Autoload ordering); `design/gdd/damage-resolution.md` (DamageEvent payload); `design/gdd/resources.md` (CombatEventBus contract) |
| **Post-Cutoff APIs Used** | None (uses typed `signal.connect(callable)` — pre-4.0 standard; `CONNECT_ONE_SHOT` for timer lifecycle — pre-4.0 standard; `process_physics_priority` is standard Godot API) |
| **Verification Required** | Deferred `await_ready()` for downstream autoloads; multiple publisher emission in same frame; **deterministic ordering via `process_physics_priority` (lower = runs earlier). InputReader sets `process_physics_priority = -100` to run first; gameplay publishers (DamageableComponent, etc.) use default `0`; Resources Autoload sets `process_physics_priority = 1000` to run last, aggregating all frame events in its own `_physics_process(delta)`**. The `physics_frame` signal fires BEFORE all `_physics_process` calls and MUST NOT be used for post-gameplay aggregation. |

## ADR Dependencies

| Field | Value |
|-------|-------|
| **Depends On** | ADR-0001 (Config Catalog Architecture) — must be Accepted and ConfigCatalog must be first Autoload before CombatEventBus can be registered |
| **Enables** | Resources (#13) implementation (blocked until this ADR is Accepted); Damage Resolution (#12) CombatEventBus publishing; Armor Counter (#4) event publishing; Explosions (#5) event publishing |
| **Blocks** | Resources (#13) implementation; any implementation story that requires deterministic cross-system event aggregation |
| **Ordering Note** | This ADR must be Accepted before Resources implementation begins. Damage Resolution #12, Armor Counter #4, and Explosions #5 GDDs must be updated to reference the event contract defined here. |

## Context

### Problem Statement

The project's combat systems (Damage Resolution, Resources, Armor Counter, Explosions) need a deterministic, testable way to share combat events across system boundaries. Currently:

- `damage-resolution.md` defines signals on per-entity `DamageableComponent2D` nodes. Resources (#13) needs to subscribe to these events globally, but no mechanism exists for aggregating events from distributed component instances.
- Multiple combat events can occur in the same physics frame (a single explosion kills 4 enemies). Resources must process these deterministically (action_id, batch_id ordering) — component-level signals cannot guarantee frame-level ordering without a central aggregator.
- `resources.md` explicitly requires `action_id` for Duang+kill deduplication and `batch_id` for explosion multi-kill combo ordering. No existing mechanism provides these.
- The existing `ADR-0002` semantic event channel is Input-specific (device lifecycle, remap, UI navigation). Combat events are a different domain with different payloads, consumers, and ordering requirements.

A dedicated CombatEventBus Autoload solves all three problems: it aggregates distributed events, provides deterministic frame-end dispatch, and publishes a fixed set of typed events without requiring each consumer to track every damageable entity.

### Constraints

- Must not create a general-purpose event bus that replaces dedicated signal channels (Input, UI, Audio retain their own contracts).
- Must not hold gameplay-relevant mutable state — the bus is a pure event router. The sole acceptable exception is two monotonic ID counters (`_next_action_id`, `_next_batch_id`) used for globally unique `action_id`/`batch_id` allocation (see Key Interfaces). All gameplay state (health, energy, combo, etc.) remains in the owning systems.
- Must not introduce initialization-order races: subscribers must be safe regardless of Autoload registration order relative to publishers.
- Must be testable with `_test_reset()` per Test Infrastructure CR-6a.
- Must not degrade existing performance budgets: bus routing is O(N) over events per frame, with N bounded by the number of combat contacts per frame (typical: 1-20, worst case: ~100).
- Must use typed signal connections (per Godot deprecated-apis.md rules).

### Requirements

- Must route exactly four event types: `combat_damage_resolved`, `combat_entity_died`, `armor_counter_succeeded`, `player_lifecycle_changed`.
- Must reuse the immutable `DamageEvent` RefCounted from Damage Resolution as the payload for `combat_damage_resolved` and `combat_entity_died`.
- Must support `action_id` (per-player behaviour chain) and `batch_id` (explosion multi-kill batch) for deterministic ordering.
- Must allow subscribers to cache events within a physics frame and process at frame-end.
- Must support `_test_reset()` for test isolation.
- Must be registered in `project.godot` Autoload list **after** `ConfigCatalog` and **before** any event publisher or subscriber system.

## Decision

**Adopt a dedicated `CombatEventBus` Autoload with a fixed, typed event contract.** The bus routes exactly four immutable event types; it owns no mutable state; subscribers process events at their own pace (typically physics-frame-end for deterministic aggregation).

### Architecture

```
ConfigCatalog (Autoload #1, first per ADR-0001 Rule 22)
  └─ CombatEventBus (Autoload #2, registered after ConfigCatalog)
       ├─ emit(event_type, event_data)  — publishers call
       ├─ combat_damage_resolved.connect(...)  — subscribers connect
       ├─ combat_entity_died.connect(...)
       ├─ armor_counter_succeeded.connect(...)
       └─ player_lifecycle_changed.connect(...)

Publishers (registered after bus):
  DamageableComponent2D (#12)  → combat_damage_resolved / combat_entity_died
  ArmorCounter (#4)            → armor_counter_succeeded
  LocalCoop / Camera (#7/#15)  → player_lifecycle_changed

Subscribers (registered after bus):
  Resources (#13)              → combat_damage_resolved / combat_entity_died
                                / armor_counter_succeeded / player_lifecycle_changed
  VFX (#24)                    → combat_damage_resolved (optional)
  Audio (#23)                  → combat_damage_resolved (optional)
  HUD (#18)                    → all events (optional)
```

### Key Interfaces

```gdscript
# CombatEventBus.gd — Autoload singleton
class_name CombatEventBus extends Node

# Fixed event signals — typed, immutable payloads
signal combat_damage_resolved(event: DamageEvent)     # DamageEvent.feedback_tier == TIER_A/B/C
signal combat_entity_died(event: DamageEvent)          # is_killing_blow == true
signal armor_counter_succeeded(action_id: int, player_id: int, reflected_projectile_id: int)
signal player_lifecycle_changed(player_id: int, state: int)  # 0=JOINED, 1=LEFT, 2=DIED, 3=RESPAWNED

# Global ID allocation (small mutable state — acceptable trade-off for guaranteed uniqueness)
var _next_action_id: int = 1
var _next_batch_id: int = 1

# Allocate a globally unique action ID for a new behavior chain.
# Call ONCE at chain initiation (weapon fire, dash start, Duang activation).
# All events in the same chain carry the same action_id.
func allocate_action_id() -> int:
    var result = _next_action_id
    _next_action_id += 1
    return result

# Allocate a globally unique batch ID for a new explosion instance.
# Call ONCE per explosion at detonation time.
func allocate_batch_id() -> int:
    var result = _next_batch_id
    _next_batch_id += 1
    return result

# Lifecycle — No dependency on ConfigCatalog timing
func _ready() -> void:
    # Bus has no Config dependency. Publishers/subscribers that need config
    # MUST individually await ConfigCatalog.await_ready() in their own _ready().
    pass

# Test seam — Test Infrastructure CR-6a
func _test_reset() -> void:
    _next_action_id = 1
    _next_batch_id = 1
```

### Event Emission Rules

1. **Publishers emit events synchronously during `_physics_process` at default `process_physics_priority = 0`.** Subscribers needing deterministic frame-end aggregation set `process_physics_priority = 1000` in `_ready()` and process cached events in their own `_physics_process(delta)`. At priority 1000 they run AFTER all default-priority (0) gameplay publishers. The `physics_frame` signal fires pre-gameplay only and MUST NOT be used for post-gameplay aggregation. `call_deferred` is FORBIDDEN for same-frame events as it defers to idle time, losing deterministic ordering.

2. **Fixed emission order within a single damage event:** `combat_damage_resolved(event)` → if is_killing_blow: `combat_entity_died(event)`. This matches the order defined in `damage-resolution.md` CR-7.

3. **`action_id` assignment:** The publisher calls `CombatEventBus.allocate_action_id()` ONCE at chain initiation (weapon fire, dash start, Duang activation). All events in the same chain carry the same globally-unique `action_id`. The standard deduplication key for frame-end aggregation is `(action_id, target_id, event_kind)` — globally unique IDs guarantee no cross-player or cross-publisher collision.

4. **`batch_id` assignment:** The explosion system calls `CombatEventBus.allocate_batch_id()` ONCE at detonation. All `combat_entity_died` events from that explosion share the same `batch_id`. Resources orders batch kills by `target_id` ascending for deterministic combo application.

5. **`instigator_player_id` assignment:** Damage Resolution captures `player_index` from the valid `instigator` node at settlement time (see `damage-resolution.md` CR-6). The bus never modifies this field.

6. **No event mutation:** The bus never modifies event payloads. Subscribers MUST treat received events as read-only.

### Autoload Registration Order

```
project.godot:
  ConfigCatalog ("res://src/core/config/config_catalog.gd")     # ADR-0001 Rule 22
  CombatEventBus ("res://src/core/combat_event_bus.gd")          # This ADR
  InputReader ("res://src/core/input/input_reader.gd")           # ADR-0002
  [All other Autoloads]
```

CombatEventBus is registered second because it has no Config dependency and is ready immediately. Publishers/subscribers that need Config MUST individually `await ConfigCatalog.await_ready()` in their own `_ready()` per ADR-0001 Rule 25 — this is independent of CombatEventBus registration order.

## Alternatives Considered

### Alternative 1: Dynamic Component Connection
- **Description**: Resources dynamically connects to every `DamageableComponent2D` as entities are added to the scene tree, using `node_added` signal or group iteration.
- **Pros**: No new Autoload; no additional registration step.
- **Cons**: Requires tracking entity lifecycle (add/remove); race condition if damage emits during scene load before Resources connects; no centralized `action_id`/`batch_id` contract; harder to test. Test Infrastructure would need mocks for entity lifecycle.
- **Rejection Reason**: Entity lifecycle tracking adds equivalent complexity to a dedicated bus, but without the centralized contract enforcement. The `action_id`/`batch_id`/`instigator_player_id` contract would be implicit rather than documented, increasing implementation risk.

### Alternative 2: Damage Resolution Registry
- **Description**: Damage Resolution owns a global registry of all `DamageableComponent2D` instances and exposes aggregate signals from the registry.
- **Pros**: Keeps combat event aggregation inside the damage system; no third component.
- **Cons**: Blurs the boundary between damage calculation and event routing. Other publishers (Armor Counter, Local Co-op) would need their own event routing. Registry lifecycle management duplicates Autoload registration.
- **Rejection Reason**: The registry pattern is a bus in disguise, but with the wrong owner. Event routing is a cross-cutting concern, not a damage-system responsibility.

### Alternative 3: General-Purpose EventBus
- **Description**: A single Autoload `EventBus` with `emit(event_type: StringName, payload: Variant)` that all systems use for all cross-system events.
- **Pros**: One bus for everything; maximum flexibility.
- **Cons**: No type safety; no event-type documentation; Input/Rebind/DeviceLost events would mix with combat events; consumers can't trust event payload shapes. Violates the principle of keeping Input/Audio/UI event channels separate (established in ADR-0002).
- **Rejection Reason**: The project benefits from typed, domain-specific contracts. A general-purpose bus would reduce type safety and increase integration risk without compensating benefit.

## Consequences

### Positive
- Deterministic, testable combat event aggregation.
- Clear contract for `action_id`/`batch_id`/`instigator_player_id` without requiring every system to define its own.
- Only mutable state in the bus is two monotonic ID counters (`_next_action_id`, `_next_batch_id`) for globally unique ID allocation; all gameplay state (health, energy, combo, timers) remains in owning systems.
- Reuses existing `DamageEvent` RefCounted — no new payload types for damage events.
- `_test_reset()` is trivial (bus has no state).
- Existing ADR-0002 Input semantic events remain independent; no risk of event-domain confusion.

### Negative
- One additional Autoload in the project.
- Publishers and subscribers must both know about the bus (dependency — but this is true for any cross-system communication pattern).
- Publishers must assign `action_id` and `batch_id` — this is a new responsibility for weapon/explosion/Duang systems.

### Risks
- **Risk**: Publishers emit events before subscribers have connected (initialization-order race).
  **Mitigation**: CombatEventBus is registered before all publishers/subscribers. Production combat publishers MUST NOT emit from `_ready()`; first legal emission is a physics-tick gameplay event after all Autoload `_ready()` callbacks complete. `call_deferred` is forbidden for same-frame combat routing.
- **Risk**: `action_id` collision across publishers or players.
  **Mitigation**: `CombatEventBus.allocate_action_id()` provides globally unique IDs. The bus owns two monotonically increasing counters. Deduplication key `(action_id, target_id, event_kind)` is collision-proof without `instigator_player_id`.
- **Risk**: Subscribers miss events during the frame between `_ready()` and first connection.
  **Mitigation**: CombatEventBus is registered before all subscribers. A defers-until-ready pattern (similar to `ConfigCatalog.await_ready()`) is optional and can be added if needed.

## GDD Requirements Addressed

| GDD System | Requirement | How This ADR Addresses It |
|------------|-------------|--------------------------|
| Resources (#13) | 实现前置：必须创建SignalBus/CombatEventBus ADR (resources.md:134) | This ADR defines the CombatEventBus Autoload, event contract, and Autoload ordering |
| Resources (#13) | 需要`action_id`、`batch_id`、`instigator_player_id`等事件字段 (resources.md:138-148) | All required fields are defined in the DamageEvent payload and CombatEventBus event contract |
| Damage Resolution (#12) | 需要向CombatEventBus发布事件（damage-resolution.md:191-192, post-revision） | Bus event shapes and emission order align with Damage Resolution's CR-7 signature order |
| Armor Counter (#4) | 需要发布`armor_counter_succeeded`事件 (resources.md:140) | Bus defines `armor_counter_succeeded` with action_id, player_id, reflected_projectile_id |
| Explosions (#5) | 需要发布`batch_id`标记的批量击杀事件 (resources.md:139) | Bus defines `batch_id` in `combat_entity_died`; explosion system assigns per-blast |
| Test Infrastructure (#27) | 需要`_test_reset()`模式和可注入测试双端 (CR-6a) | Bus implements `_test_reset()` (resets both ID counters to 1); events are immutable RefCounted that tests can construct and emit directly |
| Resources (#13) / Damage Resolution (#12) / Explosions (#5) | 需要全局唯一`action_id`/`batch_id`分配，防止跨玩家/跨发布者碰撞 | Bus owns two monotonically increasing counters exposed via `allocate_action_id()`/`allocate_batch_id()`; the only mutable state in the bus (ID generators, no gameplay semantics) |

## Performance Implications

- **CPU**: Negligible — bus routes events only; O(N) over combat contacts per frame (typical: 1-20, worst-case: ~100). Each event is a typed signal emission with an immutable RefCounted payload. The bus allocates no per-event memory; payload allocation is the publisher's responsibility. Two integer counters are the only mutable state (inside `allocate_action_id()`/`allocate_batch_id()`).
- **Memory**: Two integers (`_next_action_id`, `_next_batch_id`). Payloads are created by publishers and released by subscribers. Bus holds no event queue.
- **Load Time**: Bus `_ready()` is instant (no file I/O, no config load).
- **Network**: Not applicable (local co-op only).

## Migration Plan

1. Create `src/core/combat_event_bus.gd` with the four typed signals and `_test_reset()`.
2. Register `CombatEventBus` as the second Autoload in `project.godot` (after ConfigCatalog, before InputReader).
3. Update `damage-resolution.md` CR-6: add CombatEventBus publishing step.
4. Update `resources.md` Dependencies: change from placeholder "ADR required" to "ADR-0004 Accepted".
5. When Armor Counter (#4) and Explosions (#5) GDDs are authored, include CombatEventBus publishing in their contracts.

## Validation Criteria

- AC-Bus-001: GIVEN a test that emits `combat_damage_resolved(event)` via the bus, WHEN a connected subscriber receives it, THEN the subscriber reads the correct `event.action_id`, `event.batch_id`, and `event.instigator_player_id`.
- AC-Bus-002: GIVEN 4 `combat_entity_died` events with the same `batch_id` emitted in the same frame, WHEN a subscriber processes them, THEN they are received in emission order (bus does not re-order).
- AC-Bus-003: GIVEN `_test_reset()` is called, THEN bus emits no events and returns to initial state.
- AC-Bus-004: GIVEN test subscribers A and B connect to `combat_damage_resolved`, WHEN the bus emits, THEN both A and B receive the same event instance.
- AC-Bus-005: GIVEN two publishers in the same frame, WHEN both call `allocate_action_id()`, THEN the returned IDs are distinct and monotonically increasing. GIVEN `_test_reset()` is called, THEN `allocate_action_id()` restarts from 1.

## Related Decisions

- ADR-0001: Config Catalog Architecture (Autoload registration order, await_ready pattern)
- ADR-0002: Input System Runtime Architecture (domain-specific semantic event pattern — precedent for CombatEventBus)
- Damage Resolution #12 GDD: DamageEvent payload, CR-7 signal emission order
- Resources #13 GDD: CombatEventBus event contract, action_id/batch_id requirements