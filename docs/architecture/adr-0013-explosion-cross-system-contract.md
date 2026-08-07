# ADR-0013: Explosion Cross-System Contract

## Status

**Proposed** (2026-08-07 — freezes the cross-system seams for Explosions (#5) after #5 was marked Approved (7th full review). The internal two-phase BFS algorithm, tuning values, and VFX/audio/photosafety rules remain in `design/gdd/explosions.md`; this ADR locks ONLY the cross-component contracts that #12/#13/#24/#23 must code against. Resolves cross-file blocker #1 from the #5 review log.)

## Date

2026-08-07

## Last Verified

2026-08-07 (synthesized from the Approved #5 GDD; engine-specific claims — `intersect_shape`, `Transform2D.IDENTITY.translated`, `process_physics_priority` ordering — inherit verification from ADR-0007/ADR-0011/ADR-0012 and must be re-verified at first implementation against Godot 4.6.3-stable.)

## Decision Makers

godot-specialist (engine/frame-ordering authority), gameplay-programmer (implementation owner), technical-director (ADR approval), creative-director (fizzle two-class adjudication, photosafety two-gate composition — applied in GDD, recorded here)

## Summary

This ADR freezes the boundary between Explosions (#5) and its consumers/producers Damage Resolution (#12), Resources (#13), VFX (#24), Audio (#23), the CombatEventBus (ADR-0004), and weapons (#2/#3/#4). It locks the `trigger_explosion(...)` entry signature, the raw-geometry `take_damage(...)` handoff (the old `explosion_distance_factor` parameter name in `damage-resolution.md` is stale and superseded here), the three-layer reentrancy defense, and the frame-ordering constants (−100 / +800 / +900 / +1000) that make the hit-stop↔VFX frame-1 handshake deterministic.

## Engine Compatibility

| Field | Value |
|-------|-------|
| **Engine** | Godot 4.6.3-stable (pinned 2026-02-12) |
| **Domain** | Gameplay (Node2D components / PhysicsServer2D overlap queries / CombatEventBus integration / frame ordering) |
| **Knowledge Risk** | **MEDIUM** — `PhysicsShapeQueryParameters2D`/`intersect_shape` and `process_physics_priority` are 4.x-standard and verified by ADR-0007/0011. The risky item is the frame-handshake ordering (VFX at +800 reading a Set written synchronously at priority 0), which must be spike-confirmed on 4.6.3 along with the `collision_layer=0` same-frame broadphase caveat. |
| **References Consulted** | `design/gdd/explosions.md` (Approved 2026-08-07, Core Rules 2/9/10/11/12, F.1–F.3, Data Contracts, AC-Exp-05b/11c/29/30/38/39/40/48); `design/gdd/damage-resolution.md` (CR-3/CR-6/CR-7 — NOTE: its `explosion_distance_factor` parameter and local-hit-stop prose are STALE, superseded by this ADR and ADR-0014); ADR-0004 (CombatEventBus); ADR-0007 (physics-frame ordering); ADR-0008 (DamageableComponent / `take_damage`); ADR-0014 (HitStopManager, this same batch) |
| **Post-Cutoff APIs Used** | `Node.process_physics_priority` (4.x); `PhysicsShapeQueryParameters2D` / `PhysicsDirectSpaceState2D.intersect_shape` (4.0+); `Transform2D.IDENTITY.translated(position)` (the 2-arg `Transform2D(rot, origin)` constructor was removed in 4.0) |
| **Verification Required** | Before vertical-slice merge, a 4.6.3 spike MUST confirm: (1) a node at `process_physics_priority = +800` runs after priority-0 gameplay (which wrote `hitstop_triggering`) and before priority +900 (HitStopManager) and +1000 (Resources); (2) `intersect_shape` with `collide_with_bodies=true` hits CharacterBody2D/StaticBody2D damageables and excludes the source via an `Array[RID]`; (3) setting `collision_layer=0` on a barrel is NOT guaranteed to hide it from a same-frame `intersect_shape` broadphase (so the component state guard, not collision_layer, is the same-frame authority — AC-Exp-29). |

## ADR Dependencies

| Field | Value |
|-------|-------|
| **Depends On** | ADR-0004 (Accepted, CombatEventBus — `allocate_action_id()`/`allocate_batch_id()`, the frame-scoped `hitstop_triggering` Set lives on the bus); ADR-0007 (Accepted, `process_physics_priority` ordering); ADR-0008 (Accepted, DamageableComponent / `take_damage`); ADR-0014 (Proposed, HitStopManager — single `Engine.time_scale` owner at +900) |
| **Enables** | Explosions (#5) implementation; Damage Resolution (#12) explosion settlement; VFX (#24) frame-1 hit-stop VFX join; Resources (#13) batch/energy accounting; Primary Weapon (#2), Charged Weapon (#3), Duang (#4) explosion triggering |
| **Blocks** | All #5 implementation stories; the #12 raw-geometry `take_damage` signature; any code that calls `trigger_explosion` |
| **Ordering Note** | The #5 BFS is synchronous within a single gameplay `_physics_process` (priority 0). Its damage side effects mutate HP immediately; only CombatEventBus **signal dispatch** may be deferred to the next frame's −100 drain when `max_damage_dispatch_per_frame` is exceeded. The per-barrel event publish order is `apply_collected_hits(K) → publish ExplosionEvent(K) → detonate(K+1)`. |

## Context

### Problem Statement

Explosions is the most cross-cutting combat system: it is triggered by three weapons, calls into Damage Resolution for every hit, publishes events consumed by VFX/Audio/HUD/Resources, and drives a global hit-stop. Across seven reviews the internal BFS algorithm was repeatedly confirmed sound, but the exact cross-component contracts — entry signature, what geometry #5 passes to #12, how reentrancy is prevented across chains and deferred signals, and the frame-priority ladder that makes the hit-stop↔VFX handshake work — were refined across many passes and were never frozen in one place. `damage-resolution.md` still carries stale prose (`explosion_distance_factor`, a removed per-entity local hit-stop tier) that contradicts the approved #5 design. This ADR is the single source of truth implementers code against.

### Constraints

- **Godot 4.6.3 only**, pure GDScript, no GDExtension.
- **Deterministic at 30/60/120 FPS**: chain traversal order, damage, rewards, and hit-stop must be identical. Same-priority nodes tick in scene-tree order (NOT `instance_id` order — a 5th-pass correction).
- **Damage/HP is never clipped by budgets**: only signal dispatch and VFX may defer; HP mutates same-frame.
- **Barrels have no DamageableComponent**: a barrel detonates on weapon/laser/RAM contact directly via `trigger_explosion`; it does not go through `take_damage`.
- **No per-entity time_scale**: Godot's `process_mode` is node-level all-or-nothing (PROCESS_MODE_DISABLED stops physics too); there is no per-node time_scale. Enemy "stagger" is an AI-decision flag + animation + knockback impulse, never a time_scale change (see ADR-0014).
- **Data-driven**: all numeric values come from `explosions.tres`; `explosion_distance`/`explosion_radius` are passed raw, never recomputed by callers.

## Decision

### Architecture

```text
Weapon #2/#3/#4, Movement RAM (#1)
   │  trigger_explosion(instigator, position, config, action_id?,
   │                   override_batch_id?, feedback_profile_override?, instigator_position?)
   ▼
ExplosiveComponent (per-barrel Node2D, "explosive" group)   ── priority 0 ──
   │  (1) in_detonation_chain guard   (3) state IDLE→EXPLODING (point of no return)
   │  (2) component state guard (non-IDLE => no-op — same-barrel authority)
   ▼
ExplosionSystem.detonate()  ── priority 0, synchronous ──
   Phase 1: BFS by hop depth  → collect_hits() per reachable barrel (1 intersect_shape each)
   Phase 2: distance-ascending order, total cap → per barrel:
       apply_collected_hits(K):
         for each damageable target:
            target.take_damage(base_damage, instigator, source=barrel, damage_type=EXPLOSION,
                               explosion_distance=d, explosion_radius=radius,
                               action_id, batch_id, feedback_profile)   ← #12 owns F-7 math
            (#12 synchronously: mutates HP, self-counts enemies,
             HitStopManager.request_hitstop(...), hitstop_triggering.add(batch_id))
       publish ExplosionEvent(K) on CombatEventBus
       detonate(K+1)
   │
   ├─► CombatEventBus: combat_damage_resolved / combat_entity_died (may defer dispatch)
   │                   hitstop_triggering: Set<int> (frame-scoped, batch_ids)
   │
   ▼
Frame-priority ladder (each physics frame):
  −100  ExplosionSystem._physics_process:
          ① reset budgets + clear hitstop_triggering
          ② drain deferred-damage SIGNAL dispatch   [in_detonation_chain = TRUE here]
          ③ reset in_detonation_chain=false, drain AUTHORIZED deferred triggers
     0  gameplay: take_damage, HP mutation, Set.add, ExplosionEvent publish
   +500  advance_physics
   +800  VFX(#24): read hitstop_triggering, join same-frame ExplosionEvents,
                   sort (hitstop_triggering desc, detonation_order asc), launch frame-1
   +900  HitStopManager (ADR-0014): apply strongest requested time_scale ONCE
  +1000  Resources(#13): settle energy/combo
```

### Key Interfaces

```gdscript
# --- #5 public entry (signature FROZEN — AC-Exp-30) ---
# -1 sentinel means "no external injection" (allocate internally / use default profile).
# There is exactly ONE trigger_explosion signature; no variants.
trigger_explosion(
    instigator: Node,
    position: Vector2,
    config: ExplosionConfig,            # radius, chain_radius, base_damage, max_chain_depth, etc.
    action_id: int = -1,                # -1 => CombatEventBus.allocate_action_id()
    override_batch_id: int = -1,        # first barrel of an injected chain may share a batch
    feedback_profile_override: int = -1,# LASER_BEAM(4) propagates to ENTIRE chain incl. non-lethal
    instigator_position: Vector2 = Vector2.ZERO,
) -> void

# --- #5 → #12: RAW geometry. #5 does NOT compute distance factor / inner ring /
#     falloff / minimum damage / invulnerability / friendly-fire / self-damage —
#     all of that is #12's F-7. (Supersedes damage-resolution.md's stale
#     explosion_distance_factor parameter.) ---
target.take_damage(
    base_damage: int,
    instigator: Node,
    source: Node,                       # the detonating barrel
    damage_type: int,                   # DamageEvent.DAMAGE_EXPLOSION
    hit_position: Vector2,
    action_id: int,
    batch_id: int,
    explosion_distance: float,          # raw pixel distance d (>= 0), NOT a factor
    explosion_radius: float,            # this barrel's radius (so #12 can compute inner ring @ 0.8)
    feedback_profile: int,              # EXPLOSION(2) or LASER_BEAM(4) through the whole chain
    knockback_override: float = -1.0,
) -> DamageEvent

# --- Per-barrel event payload (read-only RefCounted, published on CombatEventBus
#     AFTER apply_collected_hits, BEFORE the next barrel) ---
class_name ExplosionEvent extends RefCounted
var position: Vector2
var explosion_radius: float
var chain_radius: float
var base_damage: int
var depth: int                 # phase-1 shortest-hop depth (source = 0)
var detonation_order: int      # phase-2 0-based detonation index (pitch/color progress by THIS, not depth)
var batch_id: int
var action_id: int
var feedback_profile: int      # EXPLOSION(2) / LASER_BEAM(4)
var instigator_id: int = -1
var instigator_player_id: int = -1
var hit_count: int             # total damageables hit — VFX/audio WEIGHT ONLY, not hit-stop
var inner_ring_hits: int       # count with d <= explosion_radius * 0.8 — VFX/shake weight only
var is_chain_source: bool
```

`ExplosionSystem` also owns the frame-scoped `hitstop_triggering: Set[int]` (held on/coordinated with CombatEventBus), the `in_detonation_chain: bool` guard, and the deferred-trigger queue. It exposes the injectable `tie_break_key(id)` and `PhysicsQueryWrapper` seams for deterministic GUT tests.

### Implementation Guidelines

1. **Three-layer reentrancy defense** (do not rely on any one alone):
   - **Component state guard (primary same-barrel authority):** at `trigger_explosion` entry, check `in_detonation_chain` FIRST, then `state != IDLE ⇒ no-op`. Transition `IDLE → EXPLODING` BEFORE any query/BFS/`detonate()`. This closes the same-frame window for cross-chain direct calls and laser segment multi-barrel direct hits (AC-Exp-38/48).
   - **Per-chain `visited` (cycle prevention):** keyed by `instance_id`, reset per `detonate()`; prevents barrel graph cycles.
   - **`in_detonation_chain` frame guard (cross-bucket nested triggers):** set `true` during (a) phase-2 traversal and (b) the −100 step ② signal drain; reset to `false` before step ③. A synchronous nested `trigger_explosion` in either window is a contract violation → debug-assert + enqueue to next-frame step ③, NEVER nested. The guard must NOT cover the whole −100 window, or the authorized step-③ drain re-defers itself infinitely.
2. **Hit-stop tier decision and `hitstop_triggering.add(batch_id)` happen SYNCHRONOUSLY inside `take_damage()` on frame N** — never deferred with signal dispatch (which may queue to frame N+1 under budget). `Set.add` is an ordinary synchronous set write; the `hitstop_set_write_frame` test seam asserts it always equals the `take_damage` frame (AC-05b).
3. **VFX reads at +800**, HitStopManager applies at **+900**, Resources settles at **+1000** — these are frozen constants. VFX joins `hitstop_triggering` to same-frame `ExplosionEvent`s to recover `detonation_order` (which #12 never holds), sorts `(hitstop_triggering desc, detonation_order asc)`.
4. **Occlusion vs chain coupling:** an occluded target takes NO damage AND is NOT a chain neighbor. Over-ray-budget far targets skip occlusion and ARE damaged/enqueued (deliberate perf tradeoff, AC-Exp-11).
5. **No silent truncation:** BFS/intersect-budget or total-cap stops emit an explicit neutral-grey `ChainInterruptedEvent` at `truncation_position`; both are authoring violations (reachable > authored max), not runtime gameplay.
6. **`collision_layer=0` is cross-frame defense in depth only** — the 2D physics server does NOT guarantee same-frame broadphase invisibility, so it must never be the same-frame double-detonation authority (AC-Exp-29).

## Alternatives Considered

### Alternative 1: Let #5 compute damage falloff and pass a factor to #12
- **Pros**: #12 stays simpler per call.
- **Cons**: Duplicates #12's F-7 (inner/outer ring, minimum damage, invulnerability, friendly-fire, self-damage); two owners of explosion math drift apart; #12 must still know `explosion_radius` for knockback.
- **Rejection Reason**: Single ownership of damage math in #12 is an established invariant (explosions.md Core Rule: "#5 queries, #12 settles"). #5 passes raw geometry only.

### Alternative 2: Bare `call_deferred` for nested/reentry triggers
- **Pros**: One-line deferral.
- **Cons**: `call_deferred` lands on idle frames, not physics frames; breaks deterministic frame ordering and can pollute `visited`/budgets mid-traversal.
- **Rejection Reason**: All deferred triggers must drain through ExplosionSystem's physics-framed queue at −100 step ③ for deterministic ordering.

### Alternative 3: Per-entity local hit-stop via custom `process_mode`
- **Pros**: Freezes one enemy without touching global time.
- **Cons**: **Engine-infeasible** — Godot `process_mode` is all-or-nothing per node (DISABLED stops physics too); no per-node time_scale exists. Freezing one RigidBody2D breaks its collision.
- **Rejection Reason**: Removed in the #5 4th review. Replaced by the AI-layer `stagger_remaining_ms` + 100ms hit animation + #12 knockback impulse; physics simulates throughout. See ADR-0014.

## Consequences

### Positive
- One frozen contract for #2/#3/#4/#12/#13/#24/#23 to code against; the seven rounds of GDD refinement are captured as implementable seams.
- Deterministic frame ordering with explicit, testable priority constants.
- Single ownership of damage math (#12) and of time_scale (ADR-0014) prevents drift.

### Negative
- `damage-resolution.md` must be brought into line (replace `explosion_distance_factor` with `explosion_distance`/`explosion_radius`; remove the stale local-hit-stop prose; add `batch_id` to `take_damage`/`DamageEvent`). This is cross-file blocker #2, done during #12 implementation — not before.
- The −100 three-step drain and the +800/+900/+1000 ladder are subtle; implementers must respect the exact ordering or the frame-1 handshake silently breaks.

### Neutral
- ADR-0012 (Duang) is amended: Duang no longer writes `Engine.time_scale=0` directly; it calls `HitStopManager.request_hitstop(FULL_FREEZE, 85)` (ADR-0014). Its ignore-time-scale reset timer moves into the manager.

## Risks

| Risk | Probability | Impact | Mitigation |
|------|------------|--------|-----------|
| +800 VFX read runs before a priority-0 `Set.add` lands (frame-1 VFX misses hit-stop) | Low | High | Spike-verify ordering on 4.6.3; `hitstop_set_write_frame`/`hitstop_triggered_orders` test seams assert frame equality |
| A CombatEventBus subscriber synchronously calls `trigger_explosion` during drain | Medium | High | `in_detonation_chain` guard in step ② catches + asserts + enqueues; AC-39 negative assertion |
| `intersect_shape` same-frame broadphase sees a `collision_layer=0` barrel | Medium | Med | Component state guard is the authority; AC-29 explicitly does not rely on collision_layer |
| Two full 32-chains same frame exceed the 48 intersect quota | Low | Med | First chain full, second fizzles (accepted rare edge); budget NOT lowered; raise gated on vertical-slice measurement; PF2 raised ray budget 256→512 |
| Missed `feedback_profile_override` threading reverts a laser-chain barrel to EXPLOSION (energy loop) | Low | High | Override is an explicit parameter of `apply_collected_hits`, threaded from `detonate()`; AC-15 asserts every laser-chain event carries profile 4 including non-lethal |

## Performance Implications

| Metric | Before | Expected After | Budget |
|--------|--------|---------------|--------|
| CPU per max chain (32 barrels) | n/a | 32 `intersect_shape` + ≤512 occlusion raycasts + damage replay, all in one priority-0 tick | <16.6 ms frame (vertical-slice profiling gate) |
| Memory | n/a | Frame-scoped `Set<int>` + per-chain `visited`/`collected` dictionaries, cleared at −100 | Negligible |
| Signal dispatch | n/a | Bounded by `max_damage_dispatch_per_frame`; overflow drains next frame −100 (damage value unchanged) | 64–512 dispatches/frame |

## Migration Plan

1. Implement `ExplosionConfig`/`ExplosionEvent`/`ExplosiveComponent`/`ExplosionSystem` per this contract under `src/gameplay/explosions/`.
2. When implementing #12, update `take_damage` to the raw-geometry signature above and align `damage-resolution.md` CR-6/CR-7 (remove stale `explosion_distance_factor` and local-hit-stop prose; add `batch_id`).
3. When implementing VFX (#24), read `hitstop_triggering` at +800 and join same-frame `ExplosionEvent`s.
4. Register ExplosionSystem at `process_physics_priority = −100`; ensure HitStopManager is +900 and Resources +1000 (ADR-0007/0014).

**Rollback plan**: This ADR freezes a contract already approved in the #5 GDD. If implementation proves a seam wrong, amend this ADR (and the GDD) rather than diverging silently; the BFS algorithm itself is untouched.

## Validation Criteria

- [ ] AC-Exp-30: `trigger_explosion` matches the frozen signature exactly; no other variant exists.
- [ ] AC-Exp-38/48: a barrel hit directly by a laser segment while already in another chain's BFS detonates exactly once (state guard).
- [ ] AC-Exp-39: a synchronous nested `trigger_explosion` during phase-2 or −100 step ② is caught and deferred; an assertion verifies it never nests (anti-infinite-loop).
- [ ] AC-Exp-40: per-barrel order is `apply_collected_hits(K) → publish(K) → detonate(K+1)` (verified via `event_publish_order`/`damage_apply_order` seams).
- [ ] AC-Exp-05b: `hitstop_triggering.add(batch_id)` frame == `take_damage` frame N, never N+1 (`hitstop_set_write_frame`).
- [ ] A 32-barrel authored chain detonates in full with no truncation; a >32 pathological field emits `ChainInterruptedEvent` at `truncation_position`.
- [ ] Frame-ordering spike: +800 VFX sees all of frame N's `Set.add`s and `ExplosionEvent`s before +900 applies time_scale.

## GDD Requirements Addressed

| GDD Document | System | Requirement | How This ADR Satisfies It |
|-------------|--------|-------------|--------------------------|
| `design/gdd/explosions.md` | Explosions (#5) | Cross-file blocker #1 — freeze `trigger_explosion(...)` + raw-geometry `take_damage()` | Locks entry/signature, raw-geometry handoff, reentrancy, frame ordering |
| `design/gdd/explosions.md` | Explosions (#5) | Hit-stop↔VFX frame-1 handshake | +800 VFX read, synchronous `Set.add` at 0, fixed per-barrel publish order |
| `design/gdd/damage-resolution.md` | Damage Resolution (#12) | #12 CR-6 explosion handoff (stale `explosion_distance_factor`) | Supersedes with `explosion_distance`/`explosion_radius` raw geometry; #12 owns F-7 |
| `design/gdd/resources.md` | Resources (#13) | `batch_id`/`action_id` for dedup and combo | Allocates per-barrel `batch_id` via ADR-0004; publishes on DamageEvent/ExplosionEvent |
| `design/gdd/charged-weapon.md` | Charged Weapon (#3) | LASER_BEAM override propagates through entire chain | `feedback_profile_override` explicit param threaded to every barrel incl. non-lethal |
| `design/gdd/armor-counter-duang.md` | Duang (#4) | Reflected bullet/barrel detonation | Standard EXPLOSION profile on reflected-bullet barrel hits; Duang routes through the frozen entry |

## Related

- ADR-0004: CombatEventBus (ID allocation, `hitstop_triggering` Set host)
- ADR-0007: Physics-frame ordering (`process_physics_priority`)
- ADR-0008: DamageableComponent / `take_damage`
- ADR-0012: Duang Parry Component (amended — routes full-freeze through ADR-0014 instead of writing time_scale directly)
- ADR-0014: HitStopManager (single `Engine.time_scale` owner)
- `design/gdd/explosions.md` (Approved) — internal BFS algorithm, tuning, VFX/audio/photosafety rules
