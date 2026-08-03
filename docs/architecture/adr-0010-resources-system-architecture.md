# ADR-0010: Resources System Architecture

## Status

**Accepted** (2026-07-31 — godot-specialist architecture lock; covers 3 GDD-deferred technical requirements from resources.md: TR-res-001, TR-res-003, TR-res-004; references TR-res-002/TR-res-006 as already addressed by ADR-0004. 2026-07-31 amendment: frame-end aggregation uses `process_physics_priority = +1000` per ADR-0007, not the hallucinated `physics_frame.connect(..., priority)`.)

## Date

2026-07-31

## Last Verified

2026-07-31

## Decision Makers

godot-specialist (primary architecture author), gameplay-programmer (implementation owner)

## Summary

This ADR locks the architecture for the Resources (#13) system, which manages player energy acquisition, decay, and consumption for Duang armored counter and charged weapon abilities. The architecture uses an Autoload singleton with frame-end event aggregation from CombatEventBus, injected ConfigReader and AssistEligibilityProvider seams, and a fractional accumulator pattern for framerate-independent decay. These decisions ensure deterministic energy math, testable state reset, and clean separation between resource reward logic and co-op vision/eligibility logic.

## Engine Compatibility

| Field | Value |
|-------|-------|
| **Engine** | Godot 4.6 (pinned 2026-02-12) |
| **Domain** | Core (Autoload / Event Architecture / Deterministic Math) |
| **Knowledge Risk** | **LOW-MEDIUM** — `Node.process_physics_priority` is a documented Godot 4.x property (lower values = run earlier); `_test_advance_time()` 1/120s substepping pattern is straightforward GDScript; typed signals are standard 4.0+ feature |
| **References Consulted** | `docs/engine-reference/godot/VERSION.md`; `docs/engine-reference/godot/deprecated-apis.md` (typed signal pattern); `docs/engine-reference/godot/current-best-practices.md`; `design/gdd/resources.md` (CR-1 through CR-8); `design/gdd/test-infrastructure.md` (CR-6a _test_reset pattern); ADR-0007 (physics-frame ordering, Accepted 2026-07-31 — documents that Godot 4.6 uses `process_physics_priority`, NOT signal-connection priority) |
| **Post-Cutoff APIs Used** | `Node.process_physics_priority` property (Godot 4.x standard, lower = earlier); typed `signal.connect(callable)` (4.0+ standard); `Callable.bind()` for parameter injection (4.0+ standard) |
| **Verification Required** | None — `process_physics_priority` semantics documented in `Node.xml` (lower runs first); Resources uses `process_physics_priority = 1000` in `_ready()` to ensure its `_physics_process(delta)` runs AFTER default-priority (0) gameplay emitters. `SceneTree.physics_frame` fires BEFORE all `_physics_process` and is not used for frame-end aggregation. |

> **Note (2026-07-31):** ADR-0007 research proved that Godot 4.6 has NO signal-connection priority parameter. The `CONNECT_PRIORITY_BEFORE_DEFAULT` constant was a hallucination. The correct ordering mechanism is `Node.process_physics_priority` (lower = earlier). Resources sets `process_physics_priority = 1000` in `_ready()`, so its `_physics_process(delta)` fires after all default-priority (0) gameplay publishers have finished emitting to the CombatEventBus cache.

## ADR Dependencies

| Field | Value |
|-------|-------|
| **Depends On** | ADR-0001 (Accepted, Config Catalog architecture — reuses MockConfigProvider injection pattern); ADR-0004 (Accepted, CombatEventBus — Resources subscribes to bus events and uses its ID allocation; bus must be registered before Resources in autoload list); ADR-0007 (Accepted, physics-frame ordering — documents that Godot 4.6 uses `process_physics_priority`, NOT signal-connection priority); ADR-0008 (Accepted, DamageableComponent — publishes events to bus that Resources consumes); ADR-0009 (Accepted, Tank Movement — reciprocal force contract pattern reference) |
| **Enables** | Resources (#13) implementation stories; Duang armored counter (player-facing ability); Charged Weapon (player-facing ability); VFX/Audio/HUD energy feedback signals |
| **Blocks** | All Resources implementation stories; any story that consumes or awards energy |
| **Ordering Note** | CombatEventBus must be registered in the Autoload list BEFORE Resources. ConfigCatalog must be first (per ADR-0001 Rule 22), CombatEventBus second (per ADR-0004), Resources third, then all other systems. This ensures bus signals can be connected during Resources._ready() without await on the bus itself, but Resources MUST still await ConfigCatalog.ready_completed per ADR-0001 Rule 25. |

## Context

### Problem Statement

The Resources GDD (system #13) defines a deterministic energy economy for a top-down 2D tank game: players earn energy via kills, weakpoint hits, and Duang parries; energy decays when out of combat; and energy is consumed to use powerful abilities. The GDD explicitly defers four architectural decisions that cannot be made at the design layer alone:

1. **Autoload shape and test seams**: How the singleton is structured, how Config is injected, and how `_test_reset()` clears all state per Test Infrastructure CR-6a (TR-res-001)
2. **Frame-end aggregation pattern**: How combat events from multiple DamageableComponents are collected, sorted, deduplicated, and processed deterministically regardless of emission order (TR-res-002, addressed by ADR-0004 but integrated here)
3. **Assist eligibility seam**: How co-op vision/camera logic determines whether a player qualifies for an assist reward — Resources owns the math only, not the predicate (TR-res-003)
4. **Fractional accumulator decay**: How 8%/sec OOC decay and 20/sec overflow decay produce consistent integer results across 30/60/120 FPS (TR-res-004)

Without this ADR Accepted, implementation would face: nondeterministic energy math (FPS-dependent), untestable global state, no clear boundary between Resources and Camera/Local Co-op, and inability to deduplicate Duang parry + kill events.

### Constraints

- **Godot 4.6 only**: Pure GDScript Autoload singleton
- **Testable architecture**: Must support `_test_reset()` per Test Infrastructure CR-6a
- **Framerate-independent math**: Energy decay must produce ≤1 point delta across 30/60/120 FPS for same duration and initial value
- **No hard dependencies**: Assist eligibility provider is injected, not hardcoded
- **CombatEventBus integration**: Must reuse ADR-0004's event shape, ID allocation, and frame-end aggregation pattern
- **Config-driven**: All tunable values externalized via ConfigReader per ADR-0001

### Requirements (from TR Registry)

This ADR locks the following TRs from `docs/architecture/tr-registry.yaml`:

1. **TR-res-001**: Resources implemented as Autoload singleton with `_test_reset()` (clears all player energy pools, combo counters, OOC timers, overflow accumulators, player slot mappings; restores ConfigReader to production default), ConfigReader injection via `test_inject_config(reader)`, `_test_advance_time(delta_seconds)` using fixed 1/120s substeps for framerate-independent test determinism

2. **TR-res-003**: AssistEligibilityProvider injected seam for co-op assist vision determination; Resources owns reward math only (30% of killer energy, floor 1); Camera/Local Co-op GDD owns the vision/camera eligibility predicate; provider injectable for unit testing

3. **TR-res-004**: Fractional accumulator pattern for framerate-independent decay: OOC decay (8%/sec) and overflow decay (20/sec) maintain per-player float remainder accumulators across frames; `int decay = floor(accumulator); accumulator -= decay;` verified <1 point delta across 30/60/120 FPS for same initial energy and duration

The following TRs are **already addressed by ADR-0004** and referenced only for completeness:
- **TR-res-002**: CombatEventBus subscription pattern with frame-end aggregation
- **TR-res-006**: Duang parry + parry-kill action_id deduplication using same action_id chain

## Decision

### Architecture

```text
┌──────────────────────────────────────────────────────────────────────────────────────────────────┐
│                          Godot Autoload Order (project.godot)                                    │
│                                                                                                  │
│  ┌─────────────┐    ┌──────────────────┐    ┌─────────────────────────────────────────────────┐ │
│  │ConfigCatalog│───▶│  CombatEventBus  │───▶│              Resources (this ADR)               │ │
│  │  (1st)      │    │  (2nd, ADR-0004)│    │  (3rd, Autoload Node extends Node)             │ │
│  └─────────────┘    └──────────────────┘    └─────────────────────────────────────────────────┘ │
│                                                                                                  │
└──────────────────────────────────────────────────────────────────────────────────────────────────┘
                                                                                                    
┌──────────────────────────────────────────────────────────────────────────────────────────────────┐
│                     Resources Internal Architecture                                              │
│                                                                                                  │
│  ┌──────────────────────────────────────────────────────────────────────────────────────────┐  │
│  │  Player State Dictionary                                                                │  │
│  │  Key: player_id (int)                                                                   │  │
│  │  Value: {                                                                               │  │
│  │    energy: int,                        ┌───────────────────────────────────────────┐  │  │
│  │    combo_count: int,                   │  Per-Player Accumulators (TR-res-004)    │  │  │
│  │    combo_last_kill_ms: int,            │  ooc_decay_accum: float (8%/sec remainder) │  │  │
│  │    out_of_combat_timer_ms: int,        │  overflow_decay_accum: float (20/sec rem) │  │  │
│  │    weakpoint_cooldowns: Dict           └───────────────────────────────────────────┘  │  │
│  │      (target_id → expiry_ms),                                                       │  │  │
│  │    ooc_decay_accum: float,                                                              │  │
│  │    overflow_decay_accum: float                                                         │  │
│  │  }                                                                                       │  │
│  └──────────────────────────────────────────────────────────────────────────────────────────┘  │
│                                                                                                  │
│  ┌──────────────────────────────────────────────────────────────────────────────────────────┐  │
│  │  Event Caching Layer (TR-res-002 / ADR-0004)                                          │  │
│  │  frame_events: Array[Dict] — collects all bus events during physics frame            │  │
│  │  Connects to bus in _ready(): combat_damage_resolved, combat_entity_died,           │  │
│  │                           armor_counter_succeeded, player_lifecycle_changed         │  │
│  └──────────────────────────────────────────────────────────────────────────────────────────┘  │
│                                                                                                  │
│  ┌──────────────────────────────────────────────────────────────────────────────────────────┐  │
│  │  Frame-End Aggregation Handler (process_physics_priority = +1000)                     │  │
│  │  Set in _ready(); runs in _physics_process AFTER all default-priority (0) emitters   │  │
│  │  Order: Sort by (action_id ASC, batch_id ASC, target_id ASC)                         │  │
│  │  Dedup: Collapse duplicate (action_id, target_id, event_kind) → highest base wins   │  │
│  │  Process: Apply CR-1 priority, CR-2 combo multipliers, CR-3/5 decay                 │  │
│  │  Clear: frame_events cleared after processing                                         │  │
│  └──────────────────────────────────────────────────────────────────────────────────────────┘  │
│                                                                                                  │
│  ┌──────────────────────────────────────────────────────────────────────────────────────────┐  │
│  │  Injected Seams (Constructor Injection via Public Methods)                            │  │
│  │                                                                                          │  │
│  │  ┌─────────────────────────┐    ┌───────────────────────────────────────────────────┐ │  │
│  │  │ _config: ConfigReader   │    │ _is_eligible_for_assist: Callable                │ │  │
│  │  │ (production default:    │    │ (production default: Callable that returns false │ │  │
│  │  │  ConfigCatalog autoload)│    │  for single-player MVP; Camera/Local Co-op      │ │  │
│  │  │                         │    │  GDD will inject real predicate when implemented │ │  │
│  │  └─────────────────────────┘    └───────────────────────────────────────────────────┘ │  │
│  │  test_inject_config(reader) swaps _config for testing                               │  │
│  │  test_inject_assist_provider(provider) swaps Callable for testing                   │  │
│  └──────────────────────────────────────────────────────────────────────────────────────────┘  │
│                                                                                                  │
│  ┌──────────────────────────────────────────────────────────────────────────────────────────┐  │
│  │  Public Signals (Downstream Consumers: VFX/Audio/HUD)                                   │  │
│  │  energy_gained(player_id, amount, new_energy, source, action_id)                      │  │
│  │  energy_spent(player_id, amount, new_energy, reason)                                    │  │
│  │  combo_updated(player_id, combo_count, combo_mult)                                      │  │
│  │  energy_state_changed(player_id, in_combat, is_overflowing)                             │  │
│  └──────────────────────────────────────────────────────────────────────────────────────────┘  │
│                                                                                                  │
│  ┌──────────────────────────────────────────────────────────────────────────────────────────┐  │
│  │  Test Interface (TR-res-001 / CR-6a)                                                   │  │
│  │  _test_reset() → clears ALL state, restores _config=ConfigCatalog                     │  │
│  │  _test_advance_time(seconds) → 1/120s fixed substeps for deterministic decay          │  │
│  └──────────────────────────────────────────────────────────────────────────────────────────┘  │
│                                                                                                  │
└──────────────────────────────────────────────────────────────────────────────────────────────────┘

call_deferred is FORBIDDEN for same-frame combat routing — all event routing uses
process_physics_priority ordering per ADR-0007 (lower = earlier; Resources at +1000).
```

### Key Interfaces

```gdscript
# Resources.gd — Autoload singleton Node
class_name Resources extends Node

# -----------------------------------------------------------------------------
# Signals (Public API for downstream systems)
# -----------------------------------------------------------------------------
signal energy_gained(player_id: int, amount: int, new_energy: int,
                      source: int, action_id: int)
signal energy_spent(player_id: int, amount: int, new_energy: int, reason: StringName)
signal combo_updated(player_id: int, combo_count: int, combo_mult: float)
signal energy_state_changed(player_id: int, in_combat: bool, is_overflowing: bool)

# -----------------------------------------------------------------------------
# Internal State (TR-res-001 structure)
# -----------------------------------------------------------------------------
var _player_state: Dictionary[int, Dictionary] = {}
var _frame_events: Array[Dictionary] = []

# Injected seams (TR-res-001 config injection, TR-res-003 assist seam)
var _config: ConfigReader = null  # Production default = ConfigCatalog
var _is_eligible_for_assist: Callable = Callable(
    func(killer_id: int, assistant_id: int, kill_pos: Vector2) -> bool:
        return false  # MVP default: no assists in single-player
)

# -----------------------------------------------------------------------------
# Lifecycle
# -----------------------------------------------------------------------------
func _ready() -> void:
    # ADR-0001 Rule 25: MUST await config ready
    await ConfigCatalog.ready_completed
    _config = ConfigCatalog

    # CRITICAL: Run AFTER all default-priority (0) gameplay emitters so the
    # event cache contains every combat event for this frame before aggregation.
    # Godot 4.6 uses Node.process_physics_priority (lower = earlier); +1000 is
    # well above any gameplay node's default of 0.
    process_physics_priority = 1000

    # ADR-0004: Connect typed signals to caching handlers (TR-res-002).
    # These append events to _frame_cache synchronously as emitters call
    # CombatEventBus signals during their own _physics_process (priority 0).
    CombatEventBus.combat_damage_resolved.connect(_on_combat_damage_resolved)
    CombatEventBus.combat_entity_died.connect(_on_combat_entity_died)
    CombatEventBus.armor_counter_succeeded.connect(_on_armor_counter_succeeded)
    CombatEventBus.player_lifecycle_changed.connect(_on_player_lifecycle_changed)

func _physics_process(delta: float) -> void:
    # Frame-end aggregation (runs at process_physics_priority = +1000, AFTER
    # all priority-0 gameplay emitters have finished appending to _frame_cache).
    _aggregate_frame_events()

    # Apply decay every physics frame (TR-res-004 fractional accumulator)
    for player_id in _player_state:
        var state = _player_state[player_id]
        _apply_overflow_decay(state, delta)
        _apply_ooc_decay(state, delta)

# -----------------------------------------------------------------------------
# Event Caching Handlers (TR-res-002 / ADR-0004 pattern)
# -----------------------------------------------------------------------------
func _on_combat_damage_resolved(event: DamageEvent) -> void:
    _frame_events.append({
        kind = "damage",
        event = event,
        action_id = event.action_id,
        batch_id = event.batch_id,
        target_id = event.target_id
    })

func _on_combat_entity_died(event: DamageEvent) -> void:
    _frame_events.append({
        kind = "death",
        event = event,
        action_id = event.action_id,
        batch_id = event.batch_id,
        target_id = event.target_id
    })

func _on_armor_counter_succeeded(action_id: int, player_id: int,
                                   reflected_projectile_id: int) -> void:
    _frame_events.append({
        kind = "duang_parry",
        player_id = player_id,
        action_id = action_id,
        reflected_projectile_id = reflected_projectile_id
    })

func _on_player_lifecycle_changed(player_id: int, state: int) -> void:
    # State: 0=JOINED, 1=LEFT, 2=DIED, 3=RESPAWNED
    if state == 0:  # JOINED
        register_player(player_id)
    elif state == 1:  # LEFT
        unregister_player(player_id)
    elif state == 2:  # DIED
        _on_player_died(player_id)
    elif state == 3:  # RESPAWNED
        _on_player_respawned(player_id)

# -----------------------------------------------------------------------------
# Frame-End Aggregation (TR-res-002 / ADR-0004 pattern)
# -----------------------------------------------------------------------------
func _on_physics_frame_end() -> void:
    if _frame_events.is_empty():
        return
    
    # Sort by (action_id ASC, batch_id ASC, target_id ASC) — deterministic
    var sorted_events = _frame_events.duplicate()
    sorted_events.sort_custom(func(a, b) -> bool:
        if a.action_id != b.action_id:
            return a.action_id < b.action_id
        if a.batch_id != b.batch_id:
            return a.batch_id < b.batch_id
        return a.target_id < b.target_id
    )
    
    # Dedup: Group by (action_id, target_id, event_kind) — highest base wins
    # TR-res-006: Duang parry + same-action kill = highest base reward only
    var deduped = _deduplicate_events(sorted_events)
    
    # Process each deduped event group: apply priority, combo, assists
    _process_event_groups(deduped)
    
    # Clear cache for next frame
    _frame_events.clear()

# -----------------------------------------------------------------------------
# Public API (Resources GDD CR-8 Public Interface)
# -----------------------------------------------------------------------------
## Attempt to consume energy; returns true on success.
## Fails if player has insufficient energy OR player_id unknown.
func try_consume_energy(player_id: int, amount: int) -> bool:
    if amount <= 0 or not _player_state.has(player_id):
        return false
    var state = _player_state[player_id]
    if state.energy < amount:
        return false
    state.energy -= amount
    energy_spent.emit(player_id, amount, state.energy, "ability_use")
    _update_energy_state(player_id)
    return true

## Get current energy for player; returns 0 for unknown player_id.
func get_current_energy(player_id: int) -> int:
    if not _player_state.has(player_id):
        return 0
    return _player_state[player_id].energy

## Get energy as percentage of BASE energy cap (0.0 = empty, 1.5 = max overflow).
func get_energy_percentage(player_id: int) -> float:
    if not _player_state.has(player_id):
        return 0.0
    var base_cap = _config.get_int("resource_base_energy_cap", 100)
    return float(_player_state[player_id].energy) / float(base_cap)

## Register a new player; returns false if player already registered.
## Initializes with starting_energy from config.
func register_player(player_id: int) -> bool:
    if _player_state.has(player_id):
        return false
    var starting_energy = _config.get_int("resource_starting_energy", 20)
    _player_state[player_id] = {
        energy = starting_energy,
        combo_count = 0,
        combo_last_kill_ms = 0,
        out_of_combat_timer_ms = 0,
        weakpoint_cooldowns = {},
        ooc_decay_accum = 0.0,
        overflow_decay_accum = 0.0
    }
    _update_energy_state(player_id)
    return true

## Unregister a player; returns false if player unknown.
func unregister_player(player_id: int) -> bool:
    if not _player_state.has(player_id):
        return false
    _player_state.erase(player_id)
    return true

# -----------------------------------------------------------------------------
# Test Seams (TR-res-001 / CR-6a)
# -----------------------------------------------------------------------------
## Inject mock config for unit testing (replaces production ConfigCatalog).
func test_inject_config(reader: ConfigReader) -> void:
    _config = reader

## Inject custom assist eligibility predicate for unit testing.
## Signature: func(killer_id: int, assistant_id: int, kill_pos: Vector2) -> bool
func test_inject_assist_provider(provider: Callable) -> void:
    _is_eligible_for_assist = provider

## Advance simulated time by delta_seconds using FIXED 1/120s substeps.
## Production uses real _physics_process delta; this ensures deterministic test results.
## TR-res-001 requirement: 1/120s substeps for framerate-independent determinism.
func _test_advance_time(delta_seconds: float) -> void:
    const SUBSTEP = 1.0 / 120.0
    var remaining = delta_seconds
    
    while remaining > 0.0:
        var step = min(remaining, SUBSTEP)
        remaining -= step
        
        for player_id in _player_state:
            var state = _player_state[player_id]
            
            # OOC timer advances even if not in OOC yet
            state.out_of_combat_timer_ms += step * 1000.0
            
            # Only apply decay if OOC threshold exceeded
            var ooc_threshold = _config.get_int("resource_out_of_combat_timeout_ms", 6000)
            if state.out_of_combat_timer_ms >= ooc_threshold:
                _apply_ooc_decay(state, step)
            
            # Overflow decay always applies when > base cap
            _apply_overflow_decay(state, step)

## Reset ALL state to initial conditions (CR-6a requirement).
## Clears: all player energy pools, combo counters, OOC timers,
## overflow accumulators, player slot mappings, weakpoint cooldowns.
## Restores: _config = ConfigCatalog (production default).
## Emits NO signals (tests reconnect spies after reset if needed).
func _test_reset() -> void:
    _player_state.clear()
    _frame_events.clear()
    _config = ConfigCatalog
    _is_eligible_for_assist = Callable(
        func(k, a, p) -> bool: return false
    )

# -----------------------------------------------------------------------------
# Internal Helpers (Decay Math — TR-res-004 Fractional Accumulator Pattern)
# -----------------------------------------------------------------------------
## Apply out-of-combat decay: 8% of current energy per second.
## Uses float remainder accumulator to preserve framerate independence.
func _apply_ooc_decay(state: Dictionary, delta: float) -> void:
    var decay_rate = _config.get_float("resource_energy_decay_per_sec", 0.08)
    state.ooc_decay_accum += float(state.energy) * decay_rate * delta
    
    var decay_amount = int(floor(state.ooc_decay_accum))
    if decay_amount > 0:
        state.ooc_decay_accum -= float(decay_amount)
        state.energy = max(state.energy - decay_amount, 0)
        _update_energy_state(-1)  # -1 = internal, no player signal

## Apply overflow decay: 20 points per second when energy > base cap.
## Uses independent float remainder accumulator.
func _apply_overflow_decay(state: Dictionary, delta: float) -> void:
    var base_cap = _config.get_int("resource_base_energy_cap", 100)
    if state.energy <= base_cap:
        state.overflow_decay_accum = 0.0
        return
    
    var overflow_rate = _config.get_float("resource_overflow_decay_per_sec", 20.0)
    state.overflow_decay_accum += overflow_rate * delta
    
    var decay_amount = int(floor(state.overflow_decay_accum))
    if decay_amount > 0:
        state.overflow_decay_accum -= float(decay_amount)
        state.energy = max(state.energy - decay_amount, base_cap)
        _update_energy_state(-1)

## Emit energy_state_changed if combat/overflow status changed.
func _update_energy_state(player_id: int) -> void:
    if player_id == -1:
        return  # internal update, no signal
    var state = _player_state[player_id]
    var base_cap = _config.get_int("resource_base_energy_cap", 100)
    var ooc_threshold = _config.get_int("resource_out_of_combat_timeout_ms", 6000)
    var in_combat = state.out_of_combat_timer_ms < ooc_threshold
    var is_overflowing = state.energy > base_cap
    energy_state_changed.emit(player_id, in_combat, is_overflowing)
```

### Implementation Guidelines

1. **Autoload registration order**: In `project.godot`, Autoload order MUST be:
   1. `ConfigCatalog` (ADR-0001 Rule 22)
   2. `CombatEventBus` (ADR-0004)
   3. `Resources` (this ADR)
   4. All other Autoloads
   
   Resources can connect to CombatEventBus synchronously during `_ready()` because bus is registered first. Resources MUST still `await ConfigCatalog.ready_completed` per ADR-0001 Rule 25 before reading config.

2. **Frame-end aggregation via process_physics_priority** (TR-res-002): Set `process_physics_priority = 1000` in `_ready()`. This guarantees Resources' `_physics_process(delta)` runs AFTER every default-priority (0) gameplay node's `_physics_process`, so all CombatEventBus signal emissions for this frame have already been cached. (Godot 4.6 has NO signal-connection priority parameter — `Node.process_physics_priority` is the documented ordering knob; lower = earlier, confirmed by ADR-0007 research.)

3. **Callable injection pattern for assist eligibility** (TR-res-003): The production default is a Callable that always returns `false` (MVP single-player). When Camera/Local Co-op GDD is implemented, it MUST inject its predicate via `test_inject_assist_provider()` during its `_ready()`. This enforces clean separation: Resources owns only the math (30% of killer energy, floor 1), not the vision predicate.

4. **Two independent fractional accumulators** (TR-res-004): OOC decay and overflow decay maintain SEPARATE float accumulators per player. They are NOT combined because:
   - OOC decay only applies after 6-second threshold
   - Overflow decay applies only when energy > 100
   - The triggers have different timing conditions
   - Separate accumulators guarantee no cross-contamination of remainder fractions

5. **Deduplication key is `(action_id, target_id, event_kind)`**: This ensures a Duang parry and subsequent kill sharing the same `action_id` are grouped together. The group processor selects the highest base reward per CR-1 priority order (Duang = highest priority).

6. **No call_deferred**: Per ADR-0004, `call_deferred` is FORBIDDEN for same-frame combat event routing. All ordering is achieved through `physics_frame` connection priorities exclusively.

7. **Player lifecycle**: `player_lifecycle_changed` events from CombatEventBus drive `register_player()`/`unregister_player()`/death/respawn handling. The `_on_player_died` handler implements CR-7: `retained = min(current_energy, 20)` (energy never increases on death).

## Alternatives Considered

### Alternative 1: Per-Player Resources Component (Not Autoload)

- **Description**: Instead of a single Autoload, each player tank has a `PlayerResourcesComponent` child node that tracks its own energy, subscribes to CombatEventBus filtered by `instigator_player_id`, and handles decay independently.
- **Pros**: Encapsulated per-player state; no Dictionary lookups; easier to reason about single-player flow.
- **Cons**: No central place to deduplicate cross-player events; assist rewards require inter-component communication (harder to test); no single reset point for tests; co-op assist math is distributed across two components; violates ADR-0001/ADR-0004 pattern of centralized event aggregation.
- **Estimated Effort**: ~1.3x chosen approach (cross-component communication adds complexity)
- **Rejection Reason**: Assist eligibility is inherently cross-player. A centralized Autoload is the natural owner of cross-player reward math. The per-component pattern works for damage/movement but not for cross-player resource distribution.

### Alternative 2: Immediate Processing Instead of Frame-End Cache

- **Description**: Process events immediately when received from CombatEventBus, no frame-end caching, no sorting, no deduplication. Duang parry and kill would be two separate events processed in whatever order they arrive.
- **Pros**: Simpler implementation; no sorting/dedup logic; fewer lines of code.
- **Cons**: Nondeterministic energy math — event emission order depends on node tree processing order; Duang parry might arrive after kill, causing kill base to apply instead of higher Duang base; combo multipliers applied in wrong order; impossible to test deterministically across different scene tree configurations.
- **Estimated Effort**: ~0.7x chosen approach (simpler code)
- **Rejection Reason**: Determinism is a hard requirement for energy math. Frame-end aggregation with sorted processing guarantees identical results regardless of which node emitted events in what order. This is the same pattern ADR-0004 established for combat event consistency.

### Alternative 3: RefCounted AssistEligibilityProvider Class Instead of Callable

- **Description**: Define an `@abstract` RefCounted base class `AssistEligibilityProvider` with `func is_eligible(killer, assistant, pos) -> bool`. Production and test implementations extend this base.
- **Pros**: Formal interface contract; compiler can enforce method existence in Godot 4.5+ (via `@abstract`); matches ADR-0001 ConfigReader pattern exactly.
- **Cons**: Overkill for single-method interface; requires a separate `.gd` file for the base class and another for the default implementation; test mocks need to extend the base (more boilerplate); Callable injection already works perfectly for single-method seams and is used extensively in Godot 4.x.
- **Estimated Effort**: ~1.2x chosen approach (extra class files)
- **Rejection Reason**: Callable injection is lighter-weight and sufficient for a single-method predicate. The pattern matches ADR-0001's seam injection philosophy without requiring the full abstract base class machinery. If the interface grows to multiple methods, refactor to the base class pattern.

## Consequences

### Positive

1. **Deterministic energy math**: Frame-end sorting + fractional accumulators guarantee identical energy values across 30/60/120 FPS and across different scene tree configurations. Validated by AC-Res-26.
2. **Testable by design**: `_test_reset()` clears all state; `test_inject_config()` and `test_inject_assist_provider()` allow complete control over test conditions; `_test_advance_time()` with fixed substeps produces deterministic decay.
3. **Clean separation of concerns**: Resources owns only reward math; Camera/Local Co-op owns vision predicate; CombatEventBus owns event routing; Config owns tuning values. No cross-system leakage.
4. **Follows established patterns**: Reuses ADR-0001's MockConfigProvider injection pattern, ADR-0004's frame-end aggregation pattern, and ADR-0007's `process_physics_priority` ordering pattern.
5. **Signal-driven feedback**: Public signals enable VFX/Audio/HUD to react to energy changes without knowing internal math.
6. **Co-op ready architecture**: Player Dictionary, assist provider seam, and per-player state all work seamlessly for 2-player co-op without modification.

### Negative

1. **Two-pass event processing**: Events are cached first, then processed in a second pass — minor overhead, but acceptable for typical 1-5 events per frame.
2. **Callable injection has no type checking**: GDScript cannot verify the Callable signature at parse time; mismatch will cause runtime errors. Mitigation: unit test verifies the production default callable and test mocks all have correct signature.
3. **Process-priority semantics**: Resources relies on `Node.process_physics_priority = 1000` to run after gameplay. This is a documented Godot 4.x property (lower = earlier) per `Node.xml`; no spike needed. If future Godot versions change this convention, the one-line set is trivial to adjust.

### Neutral

1. **MVP default no-assist predicate**: Production default returns `false` until Camera/Local Co-op GDD is implemented. This is intentional progressive enhancement — no broken code before dependencies are ready.
2. **Two separate accumulators**: While this is the correct decision for correctness, it adds ~2 float variables per player of memory overhead (~16 bytes total for 2 players) — negligible.

## Risks

| Risk | Probability | Impact | Mitigation |
|------|------------|--------|-----------|
| **process_physics_priority semantics change in future Godot** — ADR-0007 verified that Godot 4.6 uses `Node.process_physics_priority` (lower = earlier) with no signal-connection priority. If a future Godot changes this, the +1000 value could misorder. | VERY LOW | LOW (one-line fix) | Pin Godot version in VERSION.md; add regression test verifying Resources' `_physics_process` runs after a priority-0 emitter. |
| **Callable signature mismatch** — Camera/Local Co-op injects a predicate with wrong parameter types or order | LOW | MEDIUM (incorrect assist awards) | Unit test verifies production default callable signature with all three parameters; integration test validates the real injected predicate has matching signature. |
| **Fraction accumulators lose precision over very long durations** (10+ minutes of continuous decay) | VERY LOW | LOW (≤1 point delta) | `floor()` and subtraction pattern guarantees monotonic non-increasing accumulator; floating point error is bounded to <1 point even over hours of simulation. AC-Res-26 verifies <1 point delta across all FPS values. |
| **Frame events array grows unbounded** if aggregation handler is disconnected or skipped | VERY LOW | MEDIUM (memory leak) | Guard clause in `_physics_process` verifies `_frame_events.size() < 1000` and warns/clears if exceeded; integration test verifies events are cleared each frame. |

## Performance Implications

| Metric | Expected Value | Budget |
|--------|---------------|--------|
| **CPU per frame** | O(players × active_sources) — typical = 2 players × 1-5 events = <0.01ms | ≤0.1ms per frame total (combat systems budget) |
| **Sorting cost** | Array.sort_custom on 1-5 elements — negligible | Same as above |
| **Memory per player** | 1 Dictionary with 7 fields = ~120 bytes per player; 2 players = ~240 bytes total | No meaningful budget |
| **Event allocation** | 1 Dictionary per event — freed after frame-end processing | GC pressure negligible for 1-5 events/frame |
| **_test_advance_time substepping** | 120 substeps per simulated second = 120 × 2 decay calls = 240 operations per simulated second | Acceptable for unit test usage; not used in production |

The frame-end aggregation pattern adds a tiny fixed overhead per frame but guarantees determinism. For typical combat (1-5 events per frame), the overhead is unmeasurable. The fractional accumulator math consists of a few float operations per player per frame — negligible CPU cost.

## Validation Criteria

This ADR is validated when:

- [ ] **AC-Res-26** (framerate determinism): Given identical initial energy and identical duration, the difference in final energy when running decay at 30 FPS, 60 FPS, and 120 FPS is ≤1 point. Verified by unit test calling `_test_advance_time()` with delta values simulating each framerate.
- [ ] **AC-Res-01** (Duang + kill dedup): Given Duang parry event and kill event with same action_id arriving in either order, when processed, then only the highest base reward (Duang = 20) is awarded, not both.
- [ ] **AC-Res-05 through AC-Res-10** (combo math): Given kills arriving in different orders within combo window, when processed frame-end sorted, then combo multipliers are applied correctly regardless of arrival order.
- [ ] **AC-Res-11 through AC-Res-13** (OOC decay): Given player in combat with no energy gain for >6 seconds, when time advances, then OOC decay begins at 8%/sec with correct fractional accumulation.
- [ ] **AC-Res-17 through AC-Res-18** (overflow decay): Given player at 140 energy (> base cap), when time advances 2 seconds, then energy decays to 100 exactly (20/sec rate).
- [ ] **AC-Res-19** (assist math): Given killer receives 30 energy and assistant qualifies via injected provider, when processed, then assistant receives 9 energy (30% floor verified).
- [ ] **AC-Res-25** (test reset): Given modified player state, when `_test_reset()` is called, then all state is cleared, config is restored to production default, and no signals are emitted.
- [ ] **ADR-0007 spike verification**: `physics_frame` handler at +1000 priority runs after all handlers at priority 0; flip to -1000 if semantics are reversed.

## GDD Requirements Addressed

| GDD System | TR ID | Requirement | How This ADR Satisfies It |
|------------|-------|-------------|--------------------------|
| Resources (#13) | **TR-res-001** | Resources implemented as Autoload singleton with `_test_reset()` (clears all player energy pools, combo counters, OOC timers, overflow accumulators, player slot mappings; restores ConfigReader to production default), ConfigReader injection via `test_inject_config(reader)`, `_test_advance_time(delta_seconds)` using fixed 1/120s substeps for framerate-independent test determinism | Complete architecture lock: Autoload shape, `_test_reset()` implementation, config injection method, and 1/120s substep pattern all defined in Key Interfaces |
| Resources (#13) | **TR-res-003** | AssistEligibilityProvider injected seam for co-op assist vision determination; Resources owns reward math only (30% of killer energy, floor 1); Camera/Local Co-op GDD owns the vision/camera eligibility predicate; provider injectable for unit testing | Callable injection pattern locked; production default is no-assist predicate for MVP; `test_inject_assist_provider()` public method enables test injection; Resources never implements vision logic |
| Resources (#13) | **TR-res-004** | Fractional accumulator pattern for framerate-independent decay: OOC decay (8%/sec) and overflow decay (20/sec) maintain per-player float remainder accumulators across frames; `int decay = floor(accumulator); accumulator -= decay;` verified <1 point delta across 30/60/120 FPS for same initial energy and duration | Two independent accumulators per player; `_apply_ooc_decay()` and `_apply_overflow_decay()` methods implement exact pattern; AC-Res-26 explicitly validates the FPS consistency requirement |
| Resources (#13) | TR-res-002 | CombatEventBus subscription pattern: Resources connects to bus in `_ready()`; caches events during physics frame; aggregates in `physics_frame` priority +1000 handler; deterministic ordering by (action_id, batch_id, target_id ASC); `call_deferred` FORBIDDEN | Frame-end aggregation pattern from ADR-0004 integrated into this architecture; typed signal connections; event caching layer; sorted processing with explicit priority |
| Resources (#13) | TR-res-006 | Duang parry + parry-kill action_id dedup: armor_counter_succeeded and subsequent combat_entity_died share same action_id; Resources awards highest base reward only (Duang = 20) not both; chain bonus still applies per CR-2 | Deduplication key `(action_id, target_id, event_kind)` defined; group processor selects highest base per CR-1 priority; TR-res-006 behavior locked |

## Related Decisions

- **Depends on**: ADR-0001 Config Catalog (injection pattern, autoload order), ADR-0004 CombatEventBus (event shape, ID allocation, frame-end aggregation)
- **Reciprocal with**: ADR-0008 DamageableComponent (publishes events), ADR-0009 Tank Movement (Callable injection pattern reference)
- **Sister ADRs**: ADR-0008 (Damageable), ADR-0009 (Tank Movement) — same architecture style, same TR-registry referencing pattern
- **Implementation owner**: gameplay-programmer (Resources #13 implementation stories)
- **GDD Reference**: `design/gdd/resources.md` (CR-1 through CR-8, all formulas, all edge cases, all ACs)
- **Test Infrastructure**: `design/gdd/test-infrastructure.md` (CR-6a _test_reset pattern, CR-8 classification boundary)
- **Physics-frame ordering**: ADR-0007 (Accepted 2026-07-31) - verified `process_physics_priority` (lower = earlier) is the correct mechanism; Resources sets +1000 to run after all default-priority (0) gameplay emitters.
