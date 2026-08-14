# ADR-0013: Explosion Cross-System Contract

## Status

**Accepted** (2026-08-07 — froze the cross-system seams for Explosions (#5) after the 7th full GDD review).

**Amended 2026-08-13** — after vertical-slice playtesting, the internal propagation
model was changed from a **same-frame two-phase BFS** to a **cross-frame fuse-walk**
(port of `prototypes/vertical-slice/scripts/main.gd:642-702`). The hit barrel
fuses, blows, then ignites its still-idle neighbors with short distance-scaled
"hop" fuses; damage settles per-barrel as each blows, so HP/energy/VFX follow the
same visible walking order. The FROZEN cross-component seams below
(`trigger_explosion` entry, raw-geometry `take_damage`, `ExplosionEvent`, the
frame-priority ladder, hit-stop↔VFX handshake) are UNCHANGED. What changed is the
internal algorithm, the frame over which a chain's damage lands (now many frames),
and the reentrancy model (the component state guard is now the sole authority;
the `in_detonation_chain` frame guard, per-chain `visited`, and deferred-trigger
queue were removed). The `ChainInterruptedEvent` was also removed: reaching the
depth/total caps is a normal tuning boundary in the fuse-walk model, not an
authoring violation.

## Date

2026-08-07 (amended 2026-08-13)

## Last Verified

2026-08-13 against the implemented `src/gameplay/explosions/` on Godot 4.6.3-stable
(headless load + 120/120 GUT). Engine-specific claims inherit verification from
ADR-0007/ADR-0011/ADR-0012.

## Decision Makers

godot-specialist (engine/frame-ordering authority), gameplay-programmer
(implementation owner), technical-director (ADR approval). The fuse-walk amendment
was a playtest-driven feel decision requested by the user; ADR/GDD were updated to
match the already-shipped implementation.

## Summary

This ADR freezes the boundary between Explosions (#5) and its consumers/producers
Damage Resolution (#12), Resources (#13), VFX (#24), Audio (#23), the CombatEventBus
(ADR-0004), and weapons (#2/#3/#4). It locks the `trigger_explosion(...)` entry
signature, the raw-geometry `take_damage(...)` handoff (the old
`explosion_distance_factor` parameter name in `damage-resolution.md` is stale and
superseded here), the per-barrel component-state authority, and the frame-ordering
constants (−100 / +800 / +900 / +1000) that make the hit-stop↔VFX frame-1
handshake deterministic.

## Engine Compatibility

| Field | Value |
|-------|-------|
| **Engine** | Godot 4.6.3-stable (pinned 2026-02-12) |
| **Domain** | Gameplay (Node2D components / group spatial queries / ray-cast occlusion / CombatEventBus integration / frame ordering) |
| **Knowledge Risk** | **LOW–MEDIUM** — frame-ordering (`process_physics_priority`) is 4.x-standard and verified by ADR-0007/0011. Spatial queries use the **`"damageable"` / `"explosives"` groups** with a distance filter + `PhysicsDirectSpaceState2D.intersect_ray` occlusion (NOT `intersect_shape`), so the old `collision_layer=0` same-frame-broadphase caveat no longer applies. |
| **References Consulted** | `design/gdd/explosions.md`; `design/gdd/damage-resolution.md` (CR-3/CR-6/CR-7 — its `explosion_distance_factor` parameter and local-hit-stop prose are STALE); ADR-0004 (CombatEventBus); ADR-0007 (physics-frame ordering); ADR-0008 (DamageableComponent / `take_damage`); ADR-0014 (HitStopManager) |
| **Post-Cutoff APIs Used** | `Node.process_physics_priority` (4.x). No `intersect_shape` / `Transform2D` 2-arg constructor in the shipped path. |

## ADR Dependencies

| Field | Value |
|-------|-------|
| **Depends On** | ADR-0004 (Accepted — `allocate_action_id()`/`allocate_batch_id()`, the frame-scoped `hitstop_triggering` set); ADR-0007 (Accepted — `process_physics_priority` ordering); ADR-0008 (Accepted — DamageableComponent / `take_damage`); ADR-0014 (Proposed — single `Engine.time_scale` owner at +900) |
| **Enables** | Explosions (#5) implementation; Damage Resolution (#12) explosion settlement; VFX (#24) frame-1 hit-stop VFX join; Resources (#13) batch/energy accounting; Primary Weapon (#2), Charged Weapon (#3), Duang (#4) explosion triggering |
| **Blocks** | Any code that calls `trigger_explosion`; the #12 raw-geometry `take_damage` signature |
| **Ordering Note** | A chain is **cross-frame**. The root (and each subsequently ignited barrel) fuses for a short time, then blows in a later −100 tick; when it blows, HP for THAT barrel's victims mutates immediately at priority 0 and its `ExplosionEvent` publishes before the next fusing barrel is processed that same frame. The chain therefore settles one barrel at a time across many frames, in visible walking order. |

## Context

### Problem Statement

Explosions is the most cross-cutting combat system: triggered by three weapons,
calls Damage Resolution for every hit, publishes events consumed by
VFX/Audio/HUD/Resources, and drives a global hit-stop. The original ADR froze a
same-frame two-phase BFS. Playtesting showed that model felt wrong — every barrel
in reach detonated on the same frame, and a distance-sorted BFS could let a
non-hit barrel visually lead the chain. The vertical-slice prototype had already
solved this with a fuse-walk that reads as a satisfying "哒哒哒" walk; we ported
that model. This ADR is amended so the contract matches the shipped,
playtest-approved implementation.

### Constraints

- **Godot 4.6.3 only**, pure GDScript, no GDExtension.
- **Deterministic at 30/60/120 FPS**: fuse durations are real-time seconds ticked
  by `delta`; within a single frame, fusing barrels are processed in
  `get_instance_id()` order (an explicit, testable sort — not scene-tree order).
- **Damage/HP is never clipped by budgets**: when a barrel blows, its victims' HP
  mutates that frame; only VFX/audio are governed by separate budgets downstream.
- **Barrels have no DamageableComponent**: a barrel detonates on weapon/laser/RAM
  contact directly via `trigger_explosion`; it does not go through `take_damage`.
- **No per-entity time_scale**: Godot's `process_mode` is node-level all-or-nothing
  (PROCESS_MODE_DISABLED stops physics too); there is no per-node time_scale. Enemy
  "stagger" is an AI-decision flag + animation + knockback impulse, never a
  time_scale change (see ADR-0014).
- **Data-driven**: all numeric values come from `explosions.tres`;
  `explosion_distance`/`explosion_radius` are passed raw, never recomputed by callers.

## Decision

### Architecture

```text
Weapon #2/#3/#4, Movement RAM (#1)
   │  trigger_explosion(instigator, position, config?, action_id?,
   │                   override_batch_id?, feedback_profile_override?, instigator_position?)
   ▼
ExplosiveComponent (per-barrel Node2D, "explosives" group)
   │  Component state guard: if state != IDLE → no-op (the sole reentrancy authority)
   │  Point of no return: state = EXPLODING (BEFORE delegating)
   ▼
ExplosionSystem.ignite(root, ...)   ── priority 0, called synchronously ──
   stamp chain context on root: action_id, instigator, profile, depth=0,
   is_source=true, depth_limit=config.max_chain_depth, override_batch_id
   root.fuse = 0 if profile==LASER_BEAM else config.fuse_warn_sec   # 0.22s readable beat
   _chain_order[action_id] = 0

ExplosionSystem._physics_process(delta)   ── priority −100, every physics frame ──
   ① reset _raycast_quota_used; CombatEventBus.clear_hitstop_triggering()
   ② snapshot "explosives" group → filter EXPLODING & fuse>=0 → sort by instance_id
      for each fusing barrel:
         barrel.fuse -= delta
         if barrel.fuse <= 0:  _detonate_now(barrel)
   ③ prune _chain_order entries for chains with no fusing barrels left

_detonate_now(barrel):
   order = _chain_order[action_id]++                       # per-chain 0-based walk index
   if order >= config.max_total_explosions_per_chain:      # tuning cap → stop silently
       barrel.state = DETONATED; call_deferred(queue_free); return
   hits = _collect_hits(barrel, cfg)                       # group query + occlusion rays
   barrel.state = DETONATED
   _apply_collected_hits(hits, ...):                        # priority 0, THIS frame:
      for each non-occluded damageable:
         target.take_damage(base_damage, instigator, source=barrel, EXPLOSION,
                            explosion_distance=d, explosion_radius=radius,
                            action_id, batch_id, feedback_profile)  ← #12 owns F-7
         (#12 synchronously: mutates HP, self-counts enemies,
          HitStopManager.request_hitstop(..., batch_id), add_hitstop_triggering(batch_id))
   publish ExplosionEvent(barrel.position, depth=barrel.chain_depth,
                          detonation_order=order, batch_id, action_id, profile, ...)
   if barrel.chain_depth < depth_limit and chain_radius > 0:
      for each still-IDLE neighbor within chain_radius (non-occluded edge):
         hop = config.fuse_hop_delay_sec * clamp(d/chain_radius, 0.3, 1.0)  # ~39–130ms
         nb.state = EXPLODING            # claim BEFORE anything else (same guard as entry)
         stamp inherited context (depth+1, is_source=false, override_batch_id=-1)
         nb.fuse = hop; nb.fuse_max = hop; nb.queue_redraw()
   barrel.call_deferred("queue_free")    # after this frame's signal consumers read event
   │
   ├─► CombatEventBus: explosion_detonated(event)
   │                   combat_damage_resolved / combat_entity_died (from #12)
   │                   hitstop_triggering: Array[int] (frame-scoped batch_ids)
   ▼
Frame-priority ladder (each physics frame):
  −100  ExplosionSystem: reset budgets/clear hitstop_triggering; tick fuses; blow due barrels
     0  gameplay: take_damage, HP mutation, add_hitstop_triggering, ExplosionEvent publish
  +800  VFX(#24): read hitstop_triggering, join same-frame ExplosionEvents, launch frame-1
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
    config: ExplosionConfig = null,      # null => barrel.config / catalog fallback
    action_id: int = -1,                 # -1 => CombatEventBus.allocate_action_id()
    override_batch_id: int = -1,         # a laser endpoint may share a batch with the root
    feedback_profile_override: int = -1, # LASER_BEAM(4) propagates to ENTIRE chain
    instigator_position: Vector2 = Vector2.ZERO,
) -> void

# --- #5 → #12: RAW geometry. #5 does NOT compute distance factor / inner ring /
#     falloff / minimum damage / invulnerability / friendly-fire / self-damage —
#     all of that is #12's F-7. (Supersedes damage-resolution.md's stale
#     explosion_distance_factor parameter.) ---
target.take_damage(
    amount: float,                       # base_damage
    instigator: Node,
    source: Node,                        # the detonating barrel
    damage_type: int,                    # DamageEvent.DamageType.EXPLOSION
    hit_position: Vector2,
    is_weakpoint: bool,
    knockback_override: float,
    hit_normal: Vector2,
    weapon_type: int,
    dash_id: int,
    action_id: int,
    batch_id: int,
    feedback_profile: int,               # EXPLOSION(2) or LASER_BEAM(4) through the whole chain
    explosion_distance: float = 0.0,     # raw pixel distance d (>= 0), NOT a factor
    explosion_radius: float = 0.0,       # this barrel's radius (so #12 computes inner ring @ 0.8)
) -> DamageEvent                         # returns the settled event (null if pre-checks no-op'd)

# --- Per-barrel event payload (read-only RefCounted, published on CombatEventBus
#     when that barrel blows, damage already applied) ---
class_name ExplosionEvent extends RefCounted
var position: Vector2
var explosion_radius: float
var chain_radius: float
var base_damage: float
var depth: int                 # walk depth at detonation (root = 0); assigned by first claimer
var detonation_order: int      # per-chain 0-based order barrels actually BLOW (cross-frame)
var batch_id: int
var action_id: int
var feedback_profile: int      # EXPLOSION(2) / LASER_BEAM(4)
var instigator_id: int = -1
var instigator_player_id: int = −1
var hit_count: int             # total damageables in radius — VFX/audio WEIGHT ONLY, not hit-stop
var inner_ring_hits: int       # count with d <= explosion_radius * inner_ratio — weight only
var is_chain_source: bool
```

`ExplosionSystem` owns `_chain_order: Dictionary` (action_id → next
`detonation_order`) and the frame-scoped occlusion-ray budget. It exposes the
injectable `test_set_config` / `test_set_query` / `test_set_world` / `_test_reset`
seams for deterministic GUT tests. Production spatial queries go through the
`ExplosionQueryWrapper` (the `intersect_ray` occlusion path).

### Implementation Guidelines

1. **The component state guard is the sole reentrancy/cycle authority.** At
   `trigger_explosion` entry, `state != IDLE ⇒ no-op`; the `IDLE → EXPLODING`
   transition happens BEFORE delegating to `ignite()`. The same transition claims a
   neighbor in `_detonate_now` (set `EXPLODING` and stamp context before any other
   side effect). The first igniter to reach a barrel owns it; later parents and
   concurrent chains skip it. This replaces the old `in_detonation_chain` frame
   guard, per-chain `visited`, and deferred-trigger queue — all three were removed
   in the fuse-walk rewrite and are NOT to be reintroduced.
2. **Damage settles when the barrel blows, one barrel per detonation.** HP for a
   barrel's victims mutates at priority 0 on the frame that barrel's fuse elapses;
   it is never pre-applied for the whole chain. Hit-stop tier decision and
   `add_hitstop_triggering(batch_id)` happen SYNCHRONOUSLY inside `take_damage()`
   on that frame (never deferred).
3. **Frame ladder is frozen:** ExplosionSystem at **−100**, gameplay at **0**,
   VFX at **+800**, HitStopManager at **+900**, Resources at **+1000**. The
   `hitstop_triggering` batch_id set is written synchronously at 0, read at +800,
   cleared at the next frame's −100 step ①. Because a chain walks across frames,
   each blown barrel's batch participates in that frame's handshake independently.
4. **Hop fuse scales with edge distance:** `hop = fuse_hop_delay_sec *
   clamp(d/chain_radius, 0.3, 1.0)`. The 0.3 floor keeps very close neighbors
   visibly distinct; the 1.0 cap bounds the longest hop. A laser-ignited root uses
   `fuse = 0` (blows next tick, matching the prototype's immediate laser erase); a
   bullet/player-ignited root uses `fuse_warn_sec` (a readable wind-up beat).
5. **Occlusion vs chain coupling:** an occluded damageable takes NO damage; an
   occluded barrel-to-barrel edge does NOT propagate. Over-ray-budget damageables
   skip occlusion and ARE hit (deliberate perf tradeoff); ray budget is per
   explosion and per frame (`max_raycasts_per_explosion`,
   `max_total_raycasts_per_frame`).
6. **Caps are silent tuning boundaries, not events.** Reaching
   `max_chain_depth` (a blown barrel at `depth == depth_limit` simply does not
   ignite neighbors) or `max_total_explosions_per_chain` (the next barrel in the
   chain is freed without detonating) stops that chain quietly. There is NO
   `ChainInterruptedEvent`; both caps are designer tuning knobs, and remaining
   unclaimed barrels stay idle and can be ignited separately.
7. **`depth` is claim-order, not guaranteed BFS shortest-path.** On an
   equally-spaced line it equals hop count. In a mesh with unequal edge lengths,
   the parent whose hop fuse elapses first claims a child and stamps its `depth`;
   that may differ from the graph-theoretic shortest path. Layouts that depend on
   exact BFS depth should keep edges uniform, or the cap should be authored with
   slack.
8. **Free at idle, not inline.** Blown barrels `call_deferred("queue_free")` so
   +800 VFX/audio consumers reading the `ExplosionEvent` (which carries `position`
   by value) finish first; group membership drops on free automatically.

## Alternatives Considered

### Alternative 1: Same-frame two-phase BFS (the original ADR)
- **Pros**: whole chain settles in one frame; deterministic BFS shortest-hop depth;
  trivial to reason about "all damage applied."
- **Cons**: reads as a single simultaneous pop with no walk; distance-sorted
  detonation could let a non-hit barrel visually lead; the visible "chain" had to
  be faked with a VFX-layer stagger that fought the same-frame damage.
- **Rejection Reason**: Playtest feel — the user explicitly requested the
  prototype's sequential walk where damage settles in explosion order. Superseded
  by fuse-walk.

### Alternative 2: Let #5 compute damage falloff and pass a factor to #12
- **Pros**: #12 stays simpler per call.
- **Cons**: Duplicates #12's F-7; two owners of explosion math drift apart.
- **Rejection Reason**: Single ownership of damage math in #12 is an established
  invariant ("#5 queries, #12 settles"). #5 passes raw geometry only. Unchanged
  by the fuse-walk amendment.

### Alternative 3: Per-entity local hit-stop via custom `process_mode`
- **Cons**: **Engine-infeasible** — `process_mode` is all-or-nothing per node; no
  per-node time_scale exists.
- **Rejection Reason**: Replaced by the AI-layer stagger + #12 knockback impulse;
  physics simulates throughout. See ADR-0014.

## Consequences

### Positive
- One frozen contract for #2/#3/#4/#12/#13/#24/#23; the cross-system seams survive
  the algorithm change untouched.
- Chain reactions read as a visible, audible walk; HP/energy/VFX/audio all follow
  the same order with no VFX-vs-damage desync.
- The cross-frame spread naturally removes the old one-frame 32-barrel CPU spike.
- Single ownership of damage math (#12) and time_scale (ADR-0014) preserved.

### Negative
- A chain now takes real time (worst case ~`fuse_warn_sec + max_chain_depth *
  max_hop` ≈ 0.22 + 4·0.13 ≈ 0.74s), so gameplay that reacts to "chain finished"
  must observe `ExplosionEvent`s / entity state rather than assuming synchronous
  completion.
- `depth` is claim-order, not BFS shortest-path (guideline 7); mesh layouts need
  awareness of this.
- `damage-resolution.md` still carries stale prose and must be brought into line
  (replace `explosion_distance_factor`, remove local-hit-stop, note
  `take_damage` returns `DamageEvent`).

### Neutral
- ADR-0012 (Duang) is amended: Duang routes full-freeze through
  `HitStopManager.request_hitstop(FULL_FREEZE, 85)` rather than writing
  `Engine.time_scale` directly (ADR-0014).

## Risks

| Risk | Probability | Impact | Mitigation |
|------|------------|--------|-----------|
| A subscriber to `explosion_detonated` mutates barrel graph state mid-tick | Low | Med | `_physics_process` snapshots the group and `is_instance_valid`-guards each barrel; the IDLE guard makes late claims no-op |
| Cross-frame hit-stop handshake: frame N's `add_hitstop_triggering` cleared before +800 reads it | Low | High | Clear happens at −100 of frame N+1, AFTER frame N's +800/+900/+1000 ladder; verified by priority ordering (ADR-0007) |
| Missed `feedback_profile_override` threading makes a laser-chain barrel revert to EXPLOSION (energy loop) | Low | High | Profile is stamped on each barrel at ignition and read back at detonation; a laser root's whole chain inherits profile 4 including non-lethal |
| Two chains converge on one barrel | Medium | Low | First claimer wins via the IDLE guard; the second chain skips it (no double detonation, no crash) |
| Very dense mesh hits `max_total_explosions_per_chain` | Low | Low | Silent cap; remaining barrels stay idle and can be ignited separately; raise the cap in `explosions.tres` if a layout needs more |

## Performance Implications

| Metric | Same-frame BFS (old) | Fuse-walk (current) | Budget |
|--------|----------------------|---------------------|--------|
| CPU per max chain (32 barrels) | 32 queries + ≤512 rays in ONE priority-0 tick | Spread across ~many frames; per blown barrel 1 group scan + ≤`max_raycasts_per_explosion`(8) rays | <16.6 ms/frame; vertical-slice profiling gate |
| Memory | Per-chain `visited`/`collected` dicts | Per-barrel chain-context fields + `_chain_order` dict, pruned when chain ends | Negligible |
| Frame budgets | intersect-shape + damage-dispatch quotas | occlusion-ray quota only (`max_total_raycasts_per_frame=512`) | 64–2048 rays/frame |

## Migration Plan

1. ✅ Implemented under `src/gameplay/explosions/` (fuse-walk), autoloaded at
   priority −100.
2. ✅ #12 `take_damage` uses the raw-geometry signature and owns F-7; returns
   `DamageEvent`; frames `hitstop_triggering` by `batch_id`.
3. ✅ `damage-resolution.md` prose aligned (2026-08-14): F-7 is flat-full inner
   core + linear outer-ring falloff, #5 passes raw geometry, global hit-stop
   reserved for weakpoint/explosion (not routine kills). `explosions.md` F-7
   prose and the `take_damage` signature block updated to match. Locked by
   `tests/unit/explosions/explosion_system_test.gd`.
4. ⬜ When VFX (#24) lands, read `hitstop_triggering` at +800 and join same-frame
   `ExplosionEvent`s (dev `combat_spike` currently does immediate VFX per event as
   a stand-in).

**Rollback plan**: The frozen cross-system seams are unchanged, so rollback of the
algorithm alone would mean re-implementing BFS behind the same `trigger_explosion` /
`ExplosionEvent` surface — no consumer changes. Not planned.

## Validation Criteria

- [ ] AC-Exp-30: `trigger_explosion` matches the frozen signature exactly; no other variant exists.
- [ ] The hit barrel is the chain root and blows FIRST (bullet root after `fuse_warn_sec`, laser root next tick); neighbors only ignite when the prior barrel blows — a non-hit barrel never leads.
- [ ] A barrel's victims' HP mutates on the frame THAT barrel blows; detonation_order across the chain matches the visible blow order.
- [ ] A barrel directly hit while already EXPLODING/DETONATED (cross-chain or laser multi-hit) detonates exactly once (IDLE guard).
- [ ] Cycles (A↔B) terminate: the second igniter no-ops on the non-IDLE guard.
- [ ] Reaching `max_chain_depth` / `max_total_explosions_per_chain` stops the chain without error or event; unclaimed barrels remain idle.
- [ ] AC-Exp-05b: `add_hitstop_triggering(batch_id)` happens in the same frame as its `take_damage`, visible to +800 VFX before +900 applies time_scale.
- [ ] `LASER_BEAM` profile propagates to every barrel in the chain (including non-lethal), so laser chains grant no energy.

## GDD Requirements Addressed

| GDD Document | System | Requirement | How This ADR Satisfies It |
|-------------|--------|-------------|--------------------------|
| `design/gdd/explosions.md` | Explosions (#5) | Freeze `trigger_explosion(...)` + raw-geometry `take_damage()` | Locks entry/signature, raw-geometry handoff, state authority, frame ordering |
| `design/gdd/explosions.md` | Explosions (#5) | Sequential chain feel | Cross-frame fuse-walk with distance-scaled hop fuses; damage settles per barrel |
| `design/gdd/explosions.md` | Explosions (#5) | Hit-stop↔VFX frame-1 handshake | +800 VFX read, synchronous `add_hitstop_triggering` at 0, per-event publish |
| `design/gdd/damage-resolution.md` | Damage Resolution (#12) | #12 CR-6 explosion handoff (stale `explosion_distance_factor`) | Supersedes with `explosion_distance`/`explosion_radius` raw geometry; #12 owns F-7 |
| `design/gdd/resources.md` | Resources (#13) | `batch_id`/`action_id` for dedup and combo | Per-barrel `batch_id` via ADR-0004; published on DamageEvent/ExplosionEvent |
| `design/gdd/charged-weapon.md` | Charged Weapon (#3) | LASER_BEAM override propagates through entire chain | Profile stamped at ignition and inherited by every barrel incl. non-lethal |
| `design/gdd/armor-counter-duang.md` | Duang (#4) | Reflected bullet/barrel detonation | Standard EXPLOSION profile on reflected-bullet barrel hits via the frozen entry |

## Related

- ADR-0004: CombatEventBus (ID allocation, `hitstop_triggering` host)
- ADR-0007: Physics-frame ordering (`process_physics_priority`)
- ADR-0008: DamageableComponent / `take_damage`
- ADR-0012: Duang Parry Component (routes full-freeze through ADR-0014)
- ADR-0014: HitStopManager (single `Engine.time_scale` owner)
- `design/gdd/explosions.md` — internal fuse-walk algorithm, tuning, VFX/audio/photosafety rules
