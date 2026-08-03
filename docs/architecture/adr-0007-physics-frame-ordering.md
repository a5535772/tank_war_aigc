# ADR-0007: Physics-Tick Ordering — `process_physics_priority`, not Signal Priority

## Status

**Accepted** (2026-07-31) — Empirical correction ADR, verified at runtime on Godot **4.6.3-stable** (win64). Source inspection of Godot 4.6 (`core/object/object.h`, `core/object/object.cpp`, `core/variant/callable.h`, `scene/main/scene_tree.cpp` across branches 4.4, 4.5, 4.6, master) proves `Signal.connect()` takes only **two arguments** (`callable`, `flags`) with **no integer priority parameter**; `CONNECT_PRIORITY_BEFORE_DEFAULT` was a hallucination. Runtime confirmation: `connect(cb, 0, 1000)` raises **Parse Error: Too many arguments for "connect()" call. Expected at most 2 but received 3.**; `CONNECT_PRIORITY_BEFORE_DEFAULT` raises **Parse Error: Identifier "CONNECT_PRIORITY_BEFORE_DEFAULT" not declared**; three nodes at `process_physics_priority = -100, 0, +1000` fired in strict ascending order ["-100","0","+1000"] across 3 frames; `physics_frame` signal fired before all `_physics_process` callbacks. The correct ordering mechanism is `Node.process_physics_priority` (lower = runs earlier).

## Date

2026-07-31

## Engine Compatibility

| Field | Value |
|-------|-------|
| **Engine** | Godot 4.6 (pinned 2026-02-12) |
| **Domain** | Core / SceneTree / Node execution order |
| **Knowledge Risk** | **HIGH (post-hoc correction)** — earlier ADRs (ADR-0002 initial draft, ADR-0004, ADR-0008/0009/0010 initial drafts) referenced a hallucinated signal-priority API. This ADR corrects that with source-verified facts. |
| **References Consulted** | `core/object/object.h` (4.4/4.5/4.6/master: `Connection` struct and `ConnectFlags` enum — no priority field); `core/object/object.cpp` (`Object::emit_signalp` iterates HashMap directly — no sort); `core/variant/callable.h` (`Signal.connect(callable, flags)` signature — 2 params only); `scene/main/scene_tree.cpp:628-651` (physics tick order); `doc/classes/Node.xml` (`process_physics_priority` docs); `doc/classes/Signal.xml` (connect signature) |
| **Post-Cutoff APIs Used** | None — `Node.process_physics_priority` exists since 4.0 and is documented in `Node.xml`. `SceneTree.physics_frame` exists since 4.0 and fires once per tick BEFORE all `_physics_process` callbacks. |
| **Verification Required** | None — ordering semantics documented in Node.xml ("Nodes whose priority value is *lower* call their process callbacks first") and visible in `SceneTree::physics_process` source. A runtime regression test (`tests/unit/core/physics_priority_order_test.gd`) will pin the behaviour. |

## ADR Dependencies

| Field | Value |
|-------|-------|
| **Depends On** | ADR-0001 (Config Catalog, Accepted), ADR-0002 (Input Architecture, Accepted — amended 2026-07-31 to use `process_physics_priority`) |
| **Enables** | ADR-0004 promotion to Accepted (CombatEventBus); ADR-0008/0009/0010 physics-process ordering; Resources (#13) frame-end aggregation; cooperative push settlement in Tank Movement (#1) |
| **Blocks** | Any implementation that previously relied on the hallucinated "signal connection priority" |
| **Ordering Note** | This ADR corrects rather than extends earlier ADRs. Amendments to ADR-0002/0004/0008/0009/0010 were applied 2026-07-31 to remove references to `CONNECT_PRIORITY_BEFORE_DEFAULT` and to use `process_physics_priority` instead. |

## Context

### Problem Statement

Earlier ADR drafts (ADR-0002 initial version, ADR-0004, ADR-0008/0009/0010 initial drafts) specified physics-tick ordering via:

```gdscript
get_tree().physics_frame.connect(handler, CONNECT_PRIORITY_BEFORE_DEFAULT)
get_tree().physics_frame.connect(handler, 1000)
```

where `CONNECT_PRIORITY_BEFORE_DEFAULT = -100` and integer priorities were thought to control signal-handler execution order.

**This API does not exist.** Source inspection confirms:

1. `Signal.connect()` in Godot 4.x takes exactly two parameters:
   ```gdscript
   connect(callable: Callable, flags: int = 0) -> int
   ```
   There is no third `priority` parameter. Passing a third integer produces a runtime argument-count error in GDScript.

2. The Godot 4.6 `ConnectFlags` enum is:
   | Constant | Value |
   |---|---|
   | `CONNECT_DEFERRED` | 1 |
   | `CONNECT_PERSIST` | 2 |
   | `CONNECT_ONE_SHOT` | 4 |
   | `CONNECT_REFERENCE_COUNTED` | 8 |
   | `CONNECT_APPEND_SOURCE_OBJECT` | 16 |
   | `CONNECT_INHERITED` | 32 (editor builds) |

   No `CONNECT_PRIORITY_BEFORE_DEFAULT` constant exists, and no priority bitmask is defined.

3. GitHub PR history confirms that signal-connection priority was **proposed but never shipped**:
   - PR #20567 (2018) "Allow signals to be connected with a priority" — closed, never merged.
   - PR #104883 (2025) added `CONNECT_PRIORITY_ORDER` (a flag for connection-order preservation, not integer priority) to **master** (future 4.7), but shipped in neither 4.5 nor 4.6.
   - PR #106959 (2025) added a boolean "insert before existing" flag to master; also not in 4.5/4.6.

4. `Object::emit_signalp` (4.6) iterates `SignalData::slot_map` (a `HashMap<Callable, Slot>`) directly at emit time. There is no sort, no priority field on `Slot`, no ordering guarantee beyond HashMap iteration order.

### The Real Ordering Mechanism: `Node.process_physics_priority`

Godot 4.6 orders **node `_physics_process(delta)` callbacks** (not signal handlers) via the per-Node integer property:

```gdscript
Node.process_physics_priority: int = 0  # default
```

Per `doc/classes/Node.xml`:
> Nodes with a **lower priority value** call their process callbacks first. This applies to both `_process` and `_physics_process`.

The physics-tick dispatch order in `SceneTree::physics_process` (`scene/main/scene_tree.cpp` lines 628-651, 4.6 branch) is:

1. `MainLoop::physics_process(p_time)`
2. **`emit_signal(SNAME("physics_frame"))`** — ALL `physics_frame` subscribers run here. They ALL run at the SAME pre-gameplay point; there is no priority ordering between them (HashMap iteration order).
3. Picking viewport updates
4. `_process(true)` → dispatches `NOTIFICATION_PHYSICS_PROCESS` → each node's `_physics_process(delta)` runs, ordered ASCENDING by `process_physics_priority`

Key consequences:

- `physics_frame` signal handlers fire BEFORE any node `_physics_process`. They are a "pre-tick" hook only — they **cannot** be used for "after gameplay" or "frame-end" aggregation.
- Ordering between nodes for `_physics_process` is by `process_physics_priority` (lower = earlier), exactly as previously desired.
- There is no signal-level ordering; nodes that need to run after gameplay emitters must use their own `_physics_process` at a higher priority value, NOT subscribe to `physics_frame` with a fictitious priority.

### Constraints

- Godot 4.6 pinned; GDScript only; no C#/GDExtension.
- The project uses three distinct ordering tiers for physics-tick work:
  - **Tier -100 (pre-gameplay)**: InputReader publishes PlayerInputFrame.
  - **Tier 0 (default)**: Gameplay logic — movement, weapons, damage (DamageableComponent emits to CombatEventBus during its `_physics_process`).
  - **Tier +500 (post-gameplay, pre-resources)**: Cooperative push settlement (Tank Movement second-pass).
  - **Tier +1000 (post-gameplay)**: Resources frame-end aggregation of CombatEventBus cache.
- Deterministic ordering is required for gameplay correctness (reproducible damage + resource rewards).
- `physics_frame` signal may still be used for genuinely pre-tick hooks that do not depend on per-node ordering (e.g., external profilers, frame counters), but NOT for gameplay-critical sequencing.

## Decision

### Use `Node.process_physics_priority` for all physics-tick ordering.

The tier values for this project are locked here:

| Tier | Priority | Node/Autoload | Purpose |
|------|----------|---------------|---------|
| Pre-gameplay | **-100** | `InputReader` (ADR-0002) | Publish `PlayerInputFrame` before any gameplay consumer reads it |
| Gameplay default | **0** | `DamageableComponent2D` (ADR-0008), weapons, movement nodes, enemies, etc. | Emit combat events to CombatEventBus synchronously during normal `_physics_process` |
| Post-gameplay mid | **+500** | `PushSettlement` node/Autoload (ADR-0009) | After all tanks' `move_and_slide()`, compute cooperative impulse resolution |
| Post-gameplay late | **+1000** | `Resources` (ADR-0010) | Aggregate all CombatEventBus events cached this frame, apply rewards |

Nodes between tiers can use values in the gaps if future systems need finer ordering. Tiers MUST NOT be changed without an ADR amendment, since reward math and push correctness depend on the order.

### Architecture

```
per physics tick (SceneTree::physics_process):

  [1] physics_frame signal fires (pre-tick, no node ordering)
      └─ subscribers: profilers, frame counters (no gameplay logic here)

  [2] _physics_process(delta) ordered by process_physics_priority ASC:

      prio=-100  InputReader._physics_process(delta)
                   └─ drain input buffer, compute edges, publish PlayerInputFrame pool

      prio=0     Tank._physics_process(delta)                 [per-tank, default order]
                   └─ read InputReader.get_frame(player_slot)
                   └─ apply state machine, move_and_slide()
                   └─ fire weapons / ram → calls DamageableComponent.take_damage()
                 DamageableComponent._physics_process(delta)
                   └─ (invulnerability timer decay; emit-to-bus happens in take_damage())
                   └─ CombatEventBus.combat_damage_resolved.emit(event)   [sync, cached by Resources]

      prio=+500  PushSettlement._physics_process(delta)
                   └─ query all tanks, compute cooperative impulses, apply

      prio=+1000 Resources._physics_process(delta)
                   └─ sort _frame_events by (action_id, batch_id, target_id ASC)
                   └─ apply reward math per CR-1/CR-2/CR-7
                   └─ clear _frame_events cache
```

CombatEventBus signal delivery is synchronous: when DamageableComponent (prio 0) calls `CombatEventBus.combat_damage_resolved.emit(event)`, Resources' signal handler (connected to the bus, not to the scene tree) runs immediately **during the emit**, appending to `_frame_events`. The priority tier +1000 only controls when Resources *consumes* that cache in its own `_physics_process`.

### Key Interfaces

```gdscript
# InputReader.gd — Autoload
func _ready() -> void:
    await ConfigCatalog.ready_completed
    process_physics_priority = -100  # Tier: pre-gameplay
    # NO physics_frame.connect() needed

func _physics_process(delta: float) -> void:
    # Drain ring buffer, compute PlayerInputFrame, publish to pool
    _publish_frames_for_tick()

# Resources.gd — Autoload
var _frame_events: Array = []

func _ready() -> void:
    await ConfigCatalog.ready_completed
    process_physics_priority = 1000  # Tier: post-gameplay late
    CombatEventBus.combat_damage_resolved.connect(_on_damage_resolved)
    CombatEventBus.combat_entity_died.connect(_on_entity_died)
    CombatEventBus.armor_counter_succeeded.connect(_on_armor_counter)
    CombatEventBus.player_lifecycle_changed.connect(_on_lifecycle)

func _physics_process(delta: float) -> void:
    _aggregate_frame_events()  # sort, dedup, apply rewards, clear cache
    _apply_decay(delta)

func _on_damage_resolved(event: DamageEvent) -> void:
    _frame_events.append(event)  # sync append during emitter's prio=0 _physics_process
```

### Implementation Guidelines

1. **Never set `process_physics_priority` without a comment explaining which tier the node belongs to and which ADR locks it.**
2. **Never subscribe gameplay-critical logic to `physics_frame` signal** — it fires before any node's `_physics_process` and has no deterministic ordering between subscribers.
3. **Nodes with the same priority value run in arbitrary (scene-tree) order**. Do not rely on same-priority ordering for determinism; if two systems have an order dependency, they MUST use different priority values.
4. **`process_priority` (for `_process`, not `_physics_process`)** follows the same lower-first convention but is irrelevant to physics-tick logic. Use only `process_physics_priority` for physics-tick ordering.
5. **CombatEventBus signal handlers** that cache events run synchronously during emit (prio 0 caller's context). They must be cheap (append-only) and MUST NOT call back into gameplay systems (risk of re-entrancy). All substantive processing happens in the subscriber's own `_physics_process` at the appropriate tier.

## Alternatives Considered

### Alternative 1: Hallucinated signal-connection priority (rejected)
- **Description**: Use `physics_frame.connect(handler, CONNECT_PRIORITY_BEFORE_DEFAULT)` as previously documented.
- **Pros**: Would have allowed single-point subscription to pre-tick and post-tick hooks without node-level priority management.
- **Cons**: **The API does not exist.** Code written this way fails at runtime with an argument count error or undefined identifier error.
- **Rejection Reason**: Factual — source and docs confirm no such API exists in 4.5/4.6/master shipped releases.

### Alternative 2: All post-gameplay logic in `_process` with manual sync
- **Description**: Use physics-frame handlers (pre-tick) + `_process` (render-tick, after physics) for aggregation.
- **Pros**: `_process` runs after all `_physics_process` in the frame naturally.
- **Cons**: Introduces render-tick nondeterminism (render FPS is uncapped per technical-preferences); resource rewards would be applied at variable times rather than a fixed tick boundary. Defeats the deterministic-economy goal.
- **Rejection Reason**: Violates the 60 FPS fixed physics tick contract for gameplay logic.

### Alternative 3: `call_deferred` for frame-end work
- **Description**: Gameplay emits via `call_deferred("emit_signal", ...)` to land in the idle phase.
- **Pros**: Trivial to implement.
- **Cons**: Deferred calls execute in the idle frame (after render), not before the next physics tick; cross-tick event leakage; non-deterministic ordering with other deferred calls.
- **Rejection Reason**: ADR-0004 already forbids `call_deferred` for same-frame combat routing; same reasoning applies here.

### Alternative 4: Manual group-based iteration from a manager node
- **Description**: Add all gameplay nodes to a "physics_tick" group; a single manager iterates them explicitly in priority order.
- **Pros**: Full control, no reliance on engine properties.
- **Cons**: Reinvents what `process_physics_priority` already provides; requires every node to opt-in to the group; defeats Godot's built-in scheduling.
- **Rejection Reason**: Unnecessary reinvention; `process_physics_priority` is documented, tested, and free.

## Consequences

### Positive
- Correct Godot 4.6 API usage; no runtime "unknown identifier CONNECT_PRIORITY_BEFORE_DEFAULT" or arity errors.
- Deterministic tier-based ordering matches the original design intent (pre → gameplay → mid → late).
- Resource rewards and push settlement run in the correct physics tick, before the next tick's gameplay reads their results.

### Negative
- All nodes involved in physics ordering must have `process_physics_priority` set explicitly in `_ready()` (not a signal flag, but a Node property). This is a one-time cost per autoload.
- `physics_frame` signal is not usable for gameplay-critical post-tick work (only pre-tick, no ordering).
- Existing ADRs (0002/0004/0008/0009/0010) required amendment to replace the hallucinated API with `process_physics_priority`.

### Risks

| Risk | Probability | Impact | Mitigation |
|------|------------|--------|-----------|
| A future system needs a tier between two existing tiers | LOW | LOW | Gaps between -100/0/+500/+1000 allow arbitrary intermediate values (e.g., +250, +750) |
| A developer accidentally re-introduces `physics_frame.connect(handler, priority)` | LOW | MEDIUM (runtime error) | CI grep `tools/ci/check_no_signal_priority.sh` rejects `physics_frame.connect` with 3+ args and any reference to `CONNECT_PRIORITY_BEFORE_DEFAULT` in `src/**`; positive-control fixture verifies grep catches it |
| Godot 4.7 ships integer signal priority (master PR #104883) and the project upgrades | LOW | LOW | Re-run this ADR's verification post-upgrade; `process_physics_priority` will remain valid indefinitely, so the architecture does not need to change even if signal priority becomes available |

## Performance Implications

None relative to the (fictional) signal-priority API previously specified. `process_physics_priority` is evaluated by Godot's scene-tree sort once per tick (negligible cost). No per-connection priority to track.

## Migration Plan (applying the correction)

Amendments applied 2026-07-31 to remove hallucinated API references:

1. **ADR-0002** (Input Architecture): Added CRITICAL CORRECTION amendment; replaced `physics_frame.connect(_on_physics_tick_start, CONNECT_PRIORITY_BEFORE_DEFAULT)` with `process_physics_priority = -100` in `_ready()`; publishing now happens in InputReader's `_physics_process(delta)`; updated Engine Compatibility, Validation Criteria, Risks.
2. **ADR-0004** (CombatEventBus): Updated Verification Required to reference `process_physics_priority`; clarified that Resources uses `process_physics_priority = 1000` for frame-end aggregation (not physics_frame priority).
3. **ADR-0008** (DamageableComponent): Emits during `_physics_process(delta)` at default priority 0; no direct reference to signal priority needed.
4. **ADR-0009** (Tank Movement): Second-pass push settlement uses dedicated node/Autoload at `process_physics_priority = +500`.
5. **ADR-0010** (Resources): Sets `process_physics_priority = 1000` in `_ready()`, aggregates in its own `_physics_process(delta)`, no physics_frame subscription for aggregation.
6. **Engine reference**: Add an entry in `docs/engine-reference/godot/current-best-practices.md` documenting "no signal-connection priority exists in 4.5/4.6; use `Node.process_physics_priority` for tick ordering." (Done alongside this ADR.)
7. **CI guard** (future): `tools/ci/check_no_signal_priority.sh` to catch re-introduction of the hallucinated pattern.

## Validation Criteria

- [ ] CI grep guard `tools/ci/check_no_signal_priority.sh` rejects references to `CONNECT_PRIORITY_BEFORE_DEFAULT` in `src/**` and `docs/architecture/**` (except historical review logs)
- [ ] Unit test `tests/unit/core/physics_priority_order_test.gd`: instantiates three nodes at priorities -100/0/+1000, records execution order in `_physics_process`, asserts [-100, 0, +1000] across 60 ticks
- [ ] ADR-0004 AC-Bus-002 is reworded to test Resources cache aggregation at `process_physics_priority = +1000` (not physics_frame priority)
- [ ] No references to the hallucinated API remain in `src/**`, `docs/architecture/adr-0*.md` (active ADRs), or `design/gdd/**`

## GDD Requirements Addressed

| GDD System | Requirement | How This ADR Satisfies It |
|------------|-------------|--------------------------|
| input-remapping.md (#25) | Fixed input tick order (§1.8) | InputReader uses `process_physics_priority = -100` to publish before gameplay readers; replaces the hallucinated signal-priority mechanism previously documented |
| resources.md (#13) | Frame-end aggregation after all publishers | Resources uses `process_physics_priority = +1000` in its `_physics_process`; replaces the hallucinated `physics_frame.connect(..., 1000)` |
| tank-movement.md (#1) | Second-pass cooperative push resolution | PushSettlement uses `process_physics_priority = +500` between gameplay (0) and Resources (+1000); deterministic ordering |
| test-infrastructure.md (#27) | CR-6a determinism — fixed-tick ordering | Tier values locked here; unit test pins ordering |

## Related Decisions

- **ADR-0002**: Input Architecture (amended 2026-07-31 to use `process_physics_priority`)
- **ADR-0004**: CombatEventBus (amended to remove `physics_frame` priority references)
- **ADR-0008, ADR-0009, ADR-0010**: Combat/Core ADRs (amended to align with this correction)
- Engine reference: `docs/engine-reference/godot/current-best-practices.md` (updated with the correction)
