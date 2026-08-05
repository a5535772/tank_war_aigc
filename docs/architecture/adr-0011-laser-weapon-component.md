# ADR-0011: Laser Weapon Component Architecture

## Status

**Accepted** (2026-08-05 — godot-specialist architecture lock; resolves the blocking physics-query finding from the 2026-08-05 `/design-review` re-review of `design/gdd/charged-weapon.md`. Replaces the previously drafted `SegmentShape2D` + `margin` approach, which was based on a WRONG engine assumption: `Shape2D.margin` is a contact-breaking epsilon and does NOT inflate a segment into a 26px capsule.)

## Date

2026-08-05

## Last Verified

2026-08-05 (godot-specialist against Godot 4.6.3-stable; cross-checked against the working prototype `prototypes/feel-loop-concept/scripts/main.gd` lines 389-398, which uses manual point-to-segment distance checks)

## Decision Makers

godot-specialist (primary architecture author), technical-director (ADR approval), creative-director (re-review verdict and approach adjudication 2026-08-05), gameplay-programmer (implementation owner)

## Summary

This ADR locks the architecture for the Charged Weapon / Laser (#3) `LaserWeaponComponent`: a `Node2D` mounted under the player tank that latches the fire input in `_unhandled_input`, then atomically performs eligibility check → energy consume → wall raycast → beam hit query → damage settlement in a single `_physics_process` (priority 0). The beam hit query uses a **`CapsuleShape2D`** (radius = `LASER_WIDTH/2` = 13px, height = beam length, rotated to the turret aim direction and translated to segment center) as the PRIMARY approach, with a **manual point-to-segment distance check** as the validated FALLBACK (this is what the `feel-loop-concept` prototype already ships and proves fun). The visual beam is a separate one-shot world-parented scene (`LaserBeamEffect.tscn`), not a player child node, so player death / level transition never tears it. A `PhysicsQueryWrapper` seam makes all physics queries injectable for deterministic GUT tests.

## Engine Compatibility

| Field | Value |
|-------|-------|
| **Engine** | Godot 4.6.3-stable (pinned 2026-02-12) |
| **Domain** | Gameplay (Node2D component / PhysicsServer2D queries / 2D collision) |
| **Knowledge Risk** | **MEDIUM-HIGH** — the earlier draft incorrectly assumed `Shape2D.margin` inflates a `SegmentShape2D` into a capsule. Godot 4.x `margin` is a contact-breaking epsilon, NOT a shape expansion (verified against `Shape2D.xml` / `SegmentShape2D.xml`). `CapsuleShape2D` orientation (tall by default — height along local Y), `Transform2D` construction for an oriented segment, and `PhysicsShapeQueryParameters2D` transform semantics all needed verification against 4.6. |
| **References Consulted** | `docs/engine-reference/godot/VERSION.md`; Godot 4.6 stable class refs for `CapsuleShape2D`, `SegmentShape2D`, `Shape2D.margin`, `PhysicsShapeQueryParameters2D`, `PhysicsRayQueryParameters2D`, `PhysicsDirectSpaceState2D`; `design/gdd/charged-weapon.md` (D.1, D.2, Core Rules 5, D.6); `prototypes/feel-loop-concept/scripts/main.gd:389-398`; ADR-0007 (physics-frame ordering); ADR-0008 (DamageableComponent / `take_damage` signature); ADR-0010 (Resources frame-end aggregation at priority +1000) |
| **Post-Cutoff APIs Used** | `Node.process_physics_priority` (4.x, verified by ADR-0007 — lower = earlier); `PhysicsShapeQueryParameters2D` (4.0+); `PhysicsRayQueryParameters2D.hit_from_inside` (4.0+); `PhysicsDirectSpaceState2D.intersect_shape` / `intersect_ray` (4.0+) |
| **Verification Required** | A one-scene Godot 4.6.3 editor spike MUST confirm: (1) a `CapsuleShape2D` with radius=13, height=beam_length, `Transform2D(aim_angle, segment_center)` registers hits for enemies whose collision shape is within 13px of the beam axis (rounds both endpoints); (2) the capsule's default orientation is tall (height along Y) so the angle passed is `aim_dir.angle()` with no extra 90° offset, OR the offset is documented; (3) a single `intersect_shape` against ~50 enemies costs <1ms on target hardware. If (1)/(2) differ, fall back to the manual distance check (already prototype-proven) and update this ADR before implementation. |

## ADR Dependencies

| Field | Value |
|-------|-------|
| **Depends On** | ADR-0004 (Accepted, CombatEventBus — `allocate_action_id()` once per fire; beam DIRECT `batch_id=-1`, endpoint explosion independent `batch_id` but shared `action_id`); ADR-0007 (Accepted, physics-frame ordering — input -50 / gameplay 0 / Resources +1000); ADR-0008 (Accepted, DamageableComponent — `take_damage()` signature, `feedback_profile=FEEDBACK_PROFILE_LASER_BEAM(4)`, `DamageEvent` fields); ADR-0010 (Accepted, Resources — `get_current_energy(pid)` / `try_consume_energy(pid, 100)`, laser kills filtered by `feedback_profile` so they grant no energy) |
| **Enables** | Charged Weapon (#3) implementation stories; Explosions (#5) endpoint-explosion contract (independent `batch_id`, `feedback_profile_override=LASER_BEAM` propagation); VFX (#24) / Audio (#23) laser event subscriptions; HUD (#18) energy/ready signals |
| **Blocks** | All Charged Weapon implementation stories; Explosions (#5) GDD contract for laser-triggered explosions (must accept `feedback_profile_override` and propagate it through chain kills per the 2026-08-05 review) |
| **Ordering Note** | The laser fires at `process_physics_priority = 0`, directly CALLS `DamageableComponent2D.take_damage()` (which emits `combat_damage_resolved` synchronously via CombatEventBus), and calls `Explosions.trigger_explosion()` which does the same. Input is latched in `_unhandled_input` (input phase, before all physics processing). Resources caches these events and settles at priority +1000 in the same frame — no `call_deferred`. |

## Context

### Problem Statement

The Charged Weapon GDD (system #3) defines an instant-penetrating hitscan laser that, on one physics frame, must:

1. Latch a fire button edge in `_unhandled_input` (runs in the input phase, before all physics processing) and execute the whole eligibility→consume→damage bundle in the next `_physics_process` at priority 0 (ADR-0007 atomicity — InputReader nodes at -50, gameplay at 0, Resources at +1000; the laser component itself runs at 0, not -50).
2. Raycast along the turret aim direction against the WALLS layer, truncating the beam at the first wall (with `hit_from_inside=true` so a muzzle embedded in a wall still resolves).
3. Query a **thick** beam segment (26px diameter, up to 1500px long — an extreme ~58:1 aspect ratio) against ENEMIES \| PROJECTILES \| EXPLOSIVES, hitting every alive enemy exactly once (dedup by `instance_id`), destroying orange parriable projectiles, passing through purple heavy projectiles, and detonating explosive barrels.
4. Submit beam DIRECT damage (`BEAM_DMG=65`, `batch_id=-1`, `feedback_profile=LASER_BEAM`) and trigger an endpoint EXPLOSION (`ENDPOINT_DMG=50`, radius 200, independent `batch_id`, attenuated by F-7).
5. Grant NO energy and NO combo for any kill tagged `feedback_profile=LASER_BEAM`, including laser-triggered barrel CHAIN kills (the marker must propagate through Explosions #5 — this was a blocking finding of the 2026-08-05 re-review).
6. Produce a one-shot world-space beam visual that survives player death / level transition.

Two earlier approaches were each wrong for different reasons:

- **`CapsuleShape2D`** was rejected in the first draft over unverified "long-thin capsule precision/broadphase risk." That rejection was not backed by an engine spike.
- **`SegmentShape2D` + `margin=13`** was adopted in the first revision as the supposed fix, but `Shape2D.margin` is a contact-breaking epsilon — it does NOT expand an infinitely thin segment into a 13px-radius capsule. As specified, the beam would almost never hit enemies and AC-Charged-12b could never pass.

The working `feel-loop-concept` prototype (PROCEED verdict, 2026-08-04) implements hit detection with a manual point-to-segment distance check and already proves the fun/cadence. This ADR freezes the production approach with that evidence in hand.

### Constraints

- **Godot 4.6.3 only**: pure GDScript, no GDExtension.
- **Deterministic**: same input + same physics scene must produce identical energy/damage/hit counts at 30/60/120 FPS (AC-Charged-29). Visual lifetime is counted in fixed-timestep PHYSICS frames (default 60Hz), not wall-clock `Timer`s, so it is identical regardless of render FPS.
- **Testable without real level geometry**: all physics queries go through an injectable `PhysicsQueryWrapper`; GUT tests inject preset wall/segment hits and advance physics frames deterministically.
- **Frame-atomic**: eligibility, consume, and all damage submission for one fire happen in the SAME `_physics_process` at priority 0; a consume failure must produce ZERO damage/visual side effects.
- **No hit-stop for laser**: `feedback_profile=LASER_BEAM` events (beam DIRECT and endpoint explosion) are exempt from Damage Resolution's global/local hit-stop (CR-3 step 9 amendment, 2026-08-05), satisfying AC-Charged-30 (`Engine.time_scale` stays 1.0).
- **Data-driven**: every numeric value (range, width, damage, cost, visual duration, muzzle-wall threshold) is externalized via `charged_weapon.tres`; `entities.yaml` holds cross-system defaults.

## Decision

### Architecture

```text
┌──────────────────────────────────────────────────────────────────────────────────────────────────┐
│                            Player Tank (CharacterBody2D / "player" group, player_index)           │
│                                                                                                    │
│   ┌──────────────────────────────────────────────────────────────────────────────────────────┐   │
│   │ LaserWeaponComponent (Node2D, this ADR)                                                 │   │
│   │  process_physics_priority = 0  (fire bundle executes in _physics_process at priority 0) │   │
│   │  input latched in _unhandled_input (input phase, before ALL _physics_process)           │   │
│   │                                                                                          │   │
│   │  LATCH:   _unhandled_input sets fire_latch on "laser_fire" edge                          │   │
│   │  CONSUME: resources.try_consume_energy(pid, LASER_FIRE_COST)  ← ADR-0010                │   │
│   │  ALLOCATE: CombatEventBus.allocate_action_id()  ← ADR-0004 (one action_id per fire)     │   │
│   │  QUERY:   _physics.wall_raycast(...)        → beam_end / beam_length                    │   │
│   │           _physics.beam_capsule_query(...)  → enemies/projectiles/barrels (deduped)     │   │
│   │  SETTLE:  for e in enemies: e.take_damage(65, DIRECT, batch_id=-1,                      │   │
│   │               feedback_profile=LASER_BEAM, action_id, ...)  ← ADR-0008                  │   │
│   │           for p in orange_projectiles: p.destroy()                                      │   │
│   │           for b in barrels: Explosions.trigger_explosion(                               │   │
│   │               instigator=player, action_id=action_id,                                    │   │
│   │               feedback_profile_override=LASER_BEAM)  ← propagates through chain kills   │   │
│   │           Explosions.trigger_explosion(beam_end, ENDPOINT_RADIUS, ENDPOINT_DMG,         │   │
│   │               action_id, override_batch_id, feedback_profile_override=LASER_BEAM)       │   │
│   │  VISUAL:  LaserBeamEffect.tscn spawned WORLD-PARENTED (not a child of player)           │   │
│   └──────────────────────────────────────────────────────────────────────────────────────────┘   │
│                                                                                                    │
└──────────────────────────────────────────────────────────────────────────────────────────────────┘

 Resources (ADR-0010) at priority +1000 settles the frame:
   beam DIRECT + endpoint + barrel-chain events all carry feedback_profile=LASER_BEAM
   → filtered: 0 energy, 0 combo, 0 assist (Core Rule 7 intact; no laser→energy→laser loop)
```

### The Beam Hit Query

**PRIMARY approach — `CapsuleShape2D` via `intersect_shape`:**

```gdscript
var capsule := CapsuleShape2D.new()
capsule.radius = LASER_WIDTH * 0.5          # 13px
capsule.height = max(beam_length, EPSILON)  # segment length; capsule total span = height + 2*radius

var params := PhysicsShapeQueryParameters2D.new()
params.shape = capsule
# CapsuleShape2D is tall by default (height along local +Y). A horizontal beam at
# angle 0 lies along +X, so rotate the capsule by aim_dir.angle() and center it on
# the segment midpoint. The 4.6.3 editor spike (Engine Compatibility > Verification
# Required) must confirm whether an extra PI/2 offset is needed; if so, document it here.
var segment_center: Vector2 = (fire_origin + beam_end) * 0.5
params.transform = Transform2D(aim_dir.angle(), segment_center)
params.collision_mask = ENEMIES | PROJECTILES | EXPLOSIVES
params.collide_with_areas = true
params.exclude = [player.get_rid()] + muzzle_area_rids  # Array[RID]

var hits: Array = space_state.intersect_shape(params)
```

- The capsule gives the design-intent **rounded end caps** (matches the visual beam) and integrates with Godot's collision layers/masks.
- Hits are deduplicated by `collider.get_instance_id()` because an enemy with multiple collision shapes (body + weakpoint marker + turret) can return once per overlapping shape.
- `is_alive()` filtering is done in CODE on the results (Dying enemies stay on the ENEMIES layer per Damage Resolution CR-7 but take no damage); dead enemies have disabled collision and are not returned.
- Teammates are NOT excluded from the query — they are returned and zero-damaged by F-8's `is_friendly` path with steel-silver Tier C feedback, so the beam visually passes through co-op partners.

**FALLBACK approach — manual point-to-segment distance check (prototype-proven):**

If the 4.6.3 spike reveals broadphase/precision problems with the extreme 1500×26 capsule, OR if `CapsuleShape2D` orientation cannot be made to match the segment cleanly, fall back to exactly what `prototypes/feel-loop-concept/scripts/main.gd:389-398` does:

```gdscript
for e in enemies_in_world:                      # nodes in "enemies" group
    var t: float = clamp((e.global_position - fire_origin).dot(aim_dir), 0.0, beam_length)
    var closest: Vector2 = fire_origin + aim_dir * t
    if closest.distance_to(e.global_position) <= enemy_radius(e) + capsule_radius:
        hit_enemies.append(e)
# barrels and projectiles resolved the same way against their own radii
```

- The wall raycast still truncates `beam_length` first, so the manual check respects walls.
- This is O(enemies) per fire (once per 5–8s cadence) — trivially cheap; the prototype proves it.
- Selecting the fallback requires updating this ADR's Status note and the D.2 pseudocode in `charged-weapon.md`; the GUT `PhysicsQueryWrapper` hides which path is used from the tests.

### Correct transform / geometry notes

- `CapsuleShape2D.height` is the STRAIGHT segment between the two hemispherical caps; the shape's total length is `height + 2*radius`. For a beam of `beam_length`, set `height = beam_length` (the rounded caps extend ~13px beyond each wall-determined endpoint — a few pixels visually/mechanically, matching the GDD's stated acceptance of the capsule vs rectangle difference). If exact endpoint parity with the wall ray is required, set `height = max(beam_length - 2*radius, 0.0)`; the spike picks one and documents it.
- Wall raycast uses `PhysicsRayQueryParameters2D.create(fire_origin, wall_target)` with `collision_mask = WALLS`, `hit_from_inside = true`, `exclude = [player.get_rid()]`.
- When `beam_length < LASER_MUZZLE_WALL_THRESHOLD_PX` (registered default 4px), the component performs NO enemy/barrel/projectile query, does NOT call Explosions #5, spawns no endpoint explosion, still consumes 100 energy, and degrades the visual to a muzzle flash (AC-Charged-08).

### Component public interface (frozen)

```gdscript
signal laser_fired(fire_origin: Vector2, beam_end: Vector2, action_id: int)
signal insufficient_energy(player_id: int, current: int, required: int)
signal endpoint_explosion_triggered(position: Vector2, batch_id: int)
signal laser_ready_changed(player_id: int, is_ready: bool)

func can_fire() -> bool
func get_state() -> LaserState               # CHARGING / READY / FIRING
func get_last_action_id() -> int             # test / feedback
func get_beam_remaining_frames() -> int       # PHYSICS-frame count, not wall-clock
```

- The `LaserWeaponComponent` node sets `process_physics_priority = 0` (its single physics priority). Input is latched in `_unhandled_input`, which runs during Godot's **input phase** — before ANY `_physics_process` callback regardless of `process_physics_priority` — so no separate -50 priority is needed. The fire bundle runs in `_physics_process` at priority 0. This matches ADR-0007 (gameplay at 0, Resources settlement at +1000) and keeps the synchronous `take_damage()` emissions ahead of Resources' +1000 settlement. The -50 priority in ADR-0007 refers to the InputReader node, not the laser component.
- `LaserBeamEffect.tscn` is added to a world VFX layer (e.g. `get_tree().current_scene` or a dedicated `CanvasLayer`), parented to the WORLD, and `queue_free()`s itself after `laser_beam_visual_duration` counted in PHYSICS frames (60Hz: 13 frames for 0.22s, 9 frames for the 0.15s fade-in). Damage is settled once on the fire frame; the lingering visual deals no damage.

### PhysicsQueryWrapper (test seam)

All physics calls go through an injected interface so GUT tests never depend on real level geometry:

```gdscript
class_name PhysicsQueryWrapper
func wall_raycast(origin: Vector2, target: Vector2, mask: int, exclude: Array) -> Dictionary: ...
func beam_shape_query(shape: Shape2D, transform: Transform2D, mask: int,
                      collide_with_areas: bool, exclude: Array) -> Array: ...
```

- Production calls `PhysicsDirectSpaceState2D.intersect_ray` / `intersect_shape`.
- Tests inject a stub returning preset wall hits and segment collider lists, and a deterministic `advance_physics_frames(n)` seam drives visual frame counts (AC-Charged-05/05b/12/29).
- Additional test seams exposed by the component: `last_fire_frame`, `last_consume_frame` (mirrored from a Resources test seam), damage-submission frame via the `DamageableComponent2D` test double, `endpoint_spawn_count`, ready-pulse fire count (edge-triggered exactly once crossing into ≥100), and VFX-target cap observation.

## Alternatives Considered

### Alternative 1: SegmentShape2D + margin=13 (FIRST REVISION — REJECTED, WAS WRONG)

- **Description**: Use an infinitely thin `SegmentShape2D` with `margin = 13` to approximate a 26px capsule.
- **Why it was chosen initially**: supposedly avoided "long-thin CapsuleShape2D broadphase risk" and was simpler.
- **Why it is rejected**: `Shape2D.margin` in Godot 4.x is a contact-breaking epsilon for collision stability — it does NOT inflate the segment into a 13px-radius shape. The segment remains mathematically thin; enemies would almost never register hits and AC-Charged-12b (≤13px from axis = hit) could not pass. Verified against `Shape2D.xml` / `SegmentShape2D.xml` and contradicted by the working prototype (which does NOT use this approach).
- **Lesson**: the 2026-08-05 re-review found this as a false "fix" of the prior blocker. Engine-specific claims must be verified by the godot-specialist DURING revision, not after.

### Alternative 2: RectangleShape2D (sharp corners)

- **Description**: A rotated `RectangleShape2D` of size `(beam_length, LASER_WIDTH)` centered on the segment.
- **Pros**: no extreme-aspect capsule; simple transform.
- **Cons**: square end caps do not match the rounded visual beam; a beam fired parallel to a wall edge behaves differently from a rounded capsule; no design reason to prefer sharp ends.
- **Rejection Reason**: The rounded capsule matches both the visual and the design intent; the manual fallback covers any engine risk.

### Alternative 3: Multiple parallel intersect_ray calls

- **Description**: Fire 3–5 parallel rays spaced across the 26px width.
- **Pros**: uses well-understood raycasts; no shape query.
- **Cons**: small/fast targets can slip between rays; coverage is non-uniform; more code for a worse result.
- **Rejection Reason**: Strictly worse than one capsule query or the O(n) distance check.

### Alternative 4: Manual distance check as PRIMARY (what the prototype uses)

- **Description**: Iterate enemies/barrels/projectiles and test point-to-segment distance.
- **Pros**: PROVEN by the PROCEED prototype; exact, transparent, no Godot shape-orientation surprises; trivially testable.
- **Cons**: doesn't use Godot's collision broadphase (must group-query nodes); reimplements what a shape query gives for free; projectiles on Area2D need separate handling.
- **Disposition**: Adopted as the VALIDATED FALLBACK, not primary — `CapsuleShape2D` integrates with the existing collision-mask architecture and is the cleaner production shape; but because the prototype already proves the manual path end-to-end, it is the safety net if the capsule spike surfaces any issue.

## Consequences

### Positive

1. **The beam actually hits enemies.** Replacing the non-functional `SegmentShape2D.margin` approach with a real `CapsuleShape2D` (or the prototype's distance check) makes AC-Charged-09/10/12b pass.
2. **Deterministic & testable**: `PhysicsQueryWrapper` injection means GUT tests assert geometry/dedup/damage without a physics scene; PHYSICS-frame counting makes AC-Charged-29 hold across render FPS.
3. **Frame-atomic and ordered correctly**: input latched in `_unhandled_input` (input phase) / fire bundle at priority 0 / +1000 Resources settlement follows ADR-0007; `call_deferred` is forbidden.
4. **Core Rule 7 survives contact with barrels**: the `feedback_profile_override=LASER_BEAM` contract on `trigger_explosion` propagates through Explosions #5 chain kills, so laser→barrel→kill grants no energy and the 5–8s cadence holds.
5. **Visual robustness**: world-parented `LaserBeamEffect` never tears on player death or level transition.
6. **No hit-stop contradiction**: LASER_BEAM events are exempt from Damage Resolution hit-stop (CR-3 step 9 amendment), so AC-Charged-30 holds.

### Negative

1. **ADR-0011 must be written before code** (it now is) and the 4.6.3 editor spike MUST confirm `CapsuleShape2D` orientation/transform — a small but mandatory verification step because the LLM's training data predates 4.6 and the prior draft already got engine semantics wrong once.
2. **Explosions #5 GDD carries a new contract**: it must accept `feedback_profile_override` (or an origin marker) and propagate it through the whole explosion chain, plus accept an external `action_id` and an independent `override_batch_id`. This is cross-system work captured in the charged-weapon Dependencies section.
3. **Damage Resolution changes**: one conditional exemption in CR-3 step 9 for LASER_BEAM; small but touches a core system.

### Neutral

1. Selecting capsule vs manual fallback is a one-scene spike decision; both satisfy every AC, and the wrapper hides the choice.
2. The rounded capsule extends ~13px beyond each wall-truncated endpoint; the GDD already accepts the few-pixel difference as gameplay-imperceptible.

## Risks

| Risk | Probability | Impact | Mitigation |
|------|------------|--------|-----------|
| **CapsuleShape2D orientation/transform wrong in 4.6** (tall-by-default; angle offset) | MEDIUM | HIGH (beam misaligned) | Mandatory 4.6.3 editor spike before implementation; manual distance check is a proven immediate fallback; document the exact `Transform2D` here after spike. |
| **Extreme-aspect capsule (1500×26) broadphase/precision issue** | LOW-MEDIUM | MEDIUM (missed/phantom hits) | Profile 50 enemies on the beam (<1ms budget); fall back to prototype-proven manual distance check; cap `beam_length` at `LASER_MAX_RANGE=1500`. |
| **Explosions #5 fails to propagate `feedback_profile_override`** → laser→barrel→energy loop reopens | MEDIUM | HIGH (cadence collapse) | Contract frozen in this ADR and in charged-weapon D.4/D.5; AC-Charged-28 asserts chain-kill events carry `feedback_profile=LASER_BEAM`; Resources AC-Res-27 covers filtering. |
| **Hit-stop exemption missed for endpoint explosion** (it's EXPLOSION damage type) | MEDIUM | HIGH (AC-30 fails) | Exemption keys on `feedback_profile==LASER_BEAM`, NOT `damage_type`; AC-Charged-30 asserts `Engine.time_scale=1.0` even with multi-kill + endpoint explosion. |
| **Muzzle-against-wall threshold feels wrong** (4px too tight/loose) | LOW | LOW | Registered as `laser_muzzle_wall_threshold_px` tunable (2–10px); AC-Charged-08 pins the default. |

## Performance Implications

| Metric | Expected Value | Budget |
|--------|---------------|--------|
| **Wall raycast per fire** | 1 intersect_ray | negligible |
| **Beam shape query per fire** | 1 intersect_shape (capsule) or O(n~50) distance checks | <1ms with ~50 enemies on screen (spike-verified) |
| **Damage settlement** | N × take_damage in one frame (no hard cap; VFX capped at 12 targets) | ~1.75ms for 50 enemies (rough GDScript estimate) — accepted MVP trade-off; revisit with a soft settlement cap if profiling shows spikes |
| **Visual nodes per fire** | 1 LaserBeamEffect + pooled hit-spark multimesh (1 draw call) + endpoint explosion | ≤4 VFX draw calls (damage numbers / UI excluded) |
| **Fire frequency** | once per 5–8s | amortized cost negligible |

## Validation Criteria

This ADR is validated when:

- [ ] The 4.6.3 editor spike confirms `CapsuleShape2D` (radius=13, height=beam_length) + `Transform2D(aim_dir.angle(), segment_center)` registers hits within 13px of the beam axis with rounded end caps; orientation/offset documented here. If it does not, the manual fallback is selected and this ADR updated before code.
- [ ] **AC-Charged-05/05b**: eligibility, `try_consume_energy`, and the first damage submission all share one physics frame (verified via `last_fire_frame` + `last_consume_frame` + damage-frame seam); consume failure yields zero damage events and zero endpoint spawns.
- [ ] **AC-Charged-08**: `beam_length < laser_muzzle_wall_threshold_px (4px)` → energy consumed, no enemy/barrel/projectile query, no Explosions #5 call, `endpoint_spawn_count=0`, muzzle-flash visual only.
- [ ] **AC-Charged-09/10/11**: three alive enemies / one multi-shape boss / one Dying + two alive → correct dedup by `instance_id`, exactly one 65-damage hit each; Dying filtered.
- [ ] **AC-Charged-12b**: enemy within 13px (capsule boundary) hit; beyond 13 not hit (asserted through the wrapper against whichever query path is selected).
- [ ] **AC-Charged-26/28**: beam DIRECT events `batch_id=-1` shared `action_id`; endpoint explosion independent `batch_id` same `action_id`; laser-triggered barrel chain-kill events carry `feedback_profile=LASER_BEAM`.
- [ ] **AC-Charged-27 + AC-Res-27**: laser kills (direct and barrel-chain) grant 0 energy, 0 combo, 0 assist.
- [ ] **AC-Charged-29**: 30/60/120 FPS deterministic energy/damage/hit-count/action_id; visual lifetime in equivalent PHYSICS frames (60Hz: 13 frames for 0.22s) with a documented floor/accumulator strategy.
- [ ] **AC-Charged-30**: `Engine.time_scale` stays 1.0 across multi-kill + endpoint explosion (LASER_BEAM hit-stop exemption verified).
- [ ] Profile: a single fire against 50 enemies costs <1ms for the query on target hardware.

## GDD Requirements Addressed

| GDD System | Requirement | How This ADR Satisfies It |
|------------|-------------|--------------------------|
| Charged Weapon (#3) | D.1 beam segment geometry | Wall raycast with `hit_from_inside`; `beam_end`/`beam_length` defined; muzzle-wall threshold constant. |
| Charged Weapon (#3) | D.2 beam hit query | `CapsuleShape2D` primary + manual distance fallback; `collide_with_areas=true`; RID exclude; instance_id dedup; `is_alive()` code filter; teammates returned then zero-damaged. |
| Charged Weapon (#3) | D.6 fire eligibility / atomicity | input latched in `_unhandled_input` (input phase), fire bundle at `process_physics_priority=0` in one physics frame; Resources at +1000; `PhysicsQueryWrapper` + frame seams for GUT. |
| Charged Weapon (#3) | Core Rule 7 (laser kills no energy) | `feedback_profile=LASER_BEAM` on beam DIRECT AND propagated through laser-triggered explosions via `feedback_profile_override`; Resources filters on profile. |
| Charged Weapon (#3) | Public interface | Signals + `can_fire/get_state/get_last_action_id/get_beam_remaining_frames` frozen; `LaserBeamEffect` world-parented one-shot. |
| Charged Weapon (#3) | AC-Charged-08/12b/26/28/29/30 | All require the architecture locked here; see Validation Criteria. |
| Explosions (#5) | Laser-triggered explosion contract | Must accept external `action_id`, `override_batch_id`, and `feedback_profile_override=LASER_BEAM`, propagating the profile through all chain kills. |
| Damage Resolution (#12) | Hit-stop exemption (2026-08-05 review) | CR-3 step 9 exempts `feedback_profile=LASER_BEAM` (beam + endpoint) from global/local hit-stop. |

## Related Decisions

- **Depends on**: ADR-0004 CombatEventBus (action_id allocation, event routing), ADR-0007 Physics-Frame Ordering (priorities -50/0/+1000), ADR-0008 DamageableComponent (`take_damage`, DamageEvent, feedback_profile), ADR-0010 Resources (energy consume/settle, LASER_BEAM filter).
- **Reciprocal with**: Explosions (#5) GDD (endpoint explosion + barrel chain contract), Damage Resolution (#12) GDD (hit-stop exemption), VFX (#24) / Audio (#23) (laser event subscriptions), HUD (#18) (ready/energy signals).
- **Implementation owner**: gameplay-programmer (Charged Weapon #3 stories).
- **GDD reference**: `design/gdd/charged-weapon.md`; review log `design/gdd/reviews/charged-weapon-review-log.md` (2026-08-05 re-review).
- **Prototype evidence**: `prototypes/feel-loop-concept/REPORT.md` (PROCEED); hit detection at `prototypes/feel-loop-concept/scripts/main.gd:389-398`.
