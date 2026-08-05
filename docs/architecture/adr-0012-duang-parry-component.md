# ADR-0012: Duang Parry Component Architecture

## Status

**Accepted** (2026-08-05 — locks the `DuangParryComponent` architecture after the `design/gdd/armor-counter-duang.md` first review and clean-session re-review. Resolves the blocking findings: undefined detection strategy, missing component priority/signals, and the FORCE_FULL_STOP hit-stop mechanism.)

## Date

2026-08-05

## Last Verified

2026-08-05 (godot-specialist against Godot 4.6.3-stable; a `CircleShape2D` needs no orientation spike — it is rotationally invariant — but the `Engine.time_scale=0` + `ignore_time_scale=true` reset path MUST be spike-verified.)

## Decision Makers

godot-specialist (engine verification), technical-director (ADR approval), creative-director (hit-stop tier adjudication 2026-08-05), gameplay-programmer (implementation owner)

## Summary

This ADR locks the architecture for the Armor Counter / Duang parry (#4) `DuangParryComponent`: a `Node2D` mounted under the player tank that latches the parry press edge in `_unhandled_input`, then atomically performs eligibility check → payment (free stock OR 30 energy) → `ACTIVE` window entry in a single `_physics_process` at priority 0. During the 220ms window, each physics frame queries a **`CircleShape2D` (radius 78px)** via `PhysicsDirectSpaceState2D.intersect_shape` against the PROJECTILES layer; all parriable bullets found are reflected once (instant lock to the nearest living enemy by `distance_squared_to`, speed ×1.9, damage ×2.5, `instigator` rewritten to the parrying player), the success bundle fires (i-frames, FORCE_FULL_STOP hit-stop, knockback ring, `armor_counter_succeeded` event), and the component enters a 450ms cooldown. A **manual distance check against a `projectiles` group** is the fallback if the shape query ever misbehaves. On success the component triggers the **FORCE_FULL_STOP** hit-stop tier defined in Damage Resolution CR-3 step 9: `Engine.time_scale = 0` for exactly 85ms, reset by a `SceneTree.create_timer(0.085, true, false, true)` (ignore-time-scale), with merge rules that suppress (never extend) concurrent 0.8x slow-mo. A `PhysicsQueryWrapper` seam makes all physics queries injectable for deterministic GUT tests.

## Engine Compatibility

| Field | Value |
|-------|-------|
| **Engine** | Godot 4.6.3-stable (pinned 2026-02-12) |
| **Domain** | Gameplay (Node2D component / PhysicsServer2D overlap queries / global time-scale) |
| **Knowledge Risk** | **MEDIUM** — `CircleShape2D` overlap semantics are stable and orientation-free (no spike needed for geometry). The genuinely risky item is `Engine.time_scale=0` + `SceneTreeTimer.ignore_time_scale=true`: the reset timer MUST itself tick while time is frozen or time stays at 0 forever. This behavior is post-cutoff and must be spike-confirmed in 4.6.3. |
| **References Consulted** | `docs/engine-reference/godot/VERSION.md`; Godot 4.6 class refs for `CircleShape2D`, `PhysicsShapeQueryParameters2D`, `PhysicsDirectSpaceState2D.intersect_shape`, `Engine.time_scale`, `SceneTree.create_timer`; `design/gdd/armor-counter-duang.md` (Core Rules, D.1–D.6, AC-Duang-01..28); `design/gdd/damage-resolution.md` (CR-3 step 9 FORCE_FULL_STOP amendment 2026-08-05, CR-4 per-source i-frames, CR-6 `apply_external_force`); ADR-0004 (CombatEventBus — `allocate_action_id()`); ADR-0007 (physics-frame ordering); ADR-0008 (DamageableComponent / `add_invulnerability`, `take_damage`); ADR-0010 (Resources — `try_consume_energy`); ADR-0011 (sister laser component — latch-at-priority-0 pattern, `PhysicsQueryWrapper` seam) |
| **Post-Cutoff APIs Used** | `Node.process_physics_priority` (4.x, verified by ADR-0007); `PhysicsShapeQueryParameters2D` / `intersect_shape` (4.0+); `SceneTree.create_timer(time_sec, process_always, process_in_physics, ignore_time_scale)` (the 4th `ignore_time_scale` param is the critical one); `Engine.time_scale` (pre-4.0) |
| **Verification Required** | A one-scene 4.6.3 spike MUST confirm: (1) with `Engine.time_scale = 0`, a `SceneTree.create_timer(0.085, true, false, true)` fires its `timeout` after ~85ms wall-clock and restores `time_scale = 1.0`; (2) setting `time_scale = 0` does NOT pause `AudioServer` playback (the clang SFX must be audible through the freeze); (3) if a 0.8x global hit-stop is active when Duang fires, the Duang freeze suppresses it for 85ms and the 0.8x does NOT resume afterward (per CR-3 merge rule — strongest tier wins, no restoration). If (1) fails, implement the reset via a wall-clock accumulation in `_process` (which also does not tick under `time_scale=0` — so instead count from `Time.get_ticks_msec()`); document the chosen mechanism here before implementation. |

## ADR Dependencies

| Field | Value |
|-------|-------|
| **Depends On** | ADR-0004 (Accepted, CombatEventBus — `allocate_action_id()` once per press; reflected-bullet kills carry the parry `action_id` so Resources dedups parry reward vs kill reward); ADR-0007 (Accepted, physics ordering — input phase / gameplay 0 / Resources +1000); ADR-0008 (Accepted, DamageableComponent — `add_invulnerability(300, &"duang")`, per-source non-refresh rule; `apply_external_force` for the knockback ring; reflected bullets route through `take_damage()`); ADR-0010 (Accepted, Resources — `try_consume_energy(pid, 30)` for paid parry, +70/+per-extra reward via the `armor_counter_succeeded` event, overflow to 150) |
| **Enables** | Armor Counter / Duang (#4) implementation stories; Primary Weapon (#2) / Enemy AI (#11) reflected-bullet contract (bullets must expose `parriable: bool`, support runtime `instigator`/collision-layer reassignment and a `reflect(direction, speed_mult, damage_mult)` method); VFX (#24) / Audio (#23) / HUD (#18) parry event subscriptions |
| **Blocks** | All Duang implementation stories; the reflected-bullet ownership contract in #2/#11 (must accept runtime instigator/layer change) |
| **Ordering Note** | Input is latched in `_unhandled_input` (input phase, before all `_physics_process`). The parry payment + ACTIVE transition run at `process_physics_priority = 0` in the next physics frame. During ACTIVE the overlap query and success settlement also run at 0; `add_invulnerability`, `take_damage` for reflected bullets, and `armor_counter_succeeded` are called SYNCHRONOUSLY. Resources caches the event and settles energy at priority +1000 in the same frame — no `call_deferred`. Knockback forces are submitted to enemies' movement/AI components, which integrate on their own subsequent physics tick. |

## Context

### Problem Statement

The Duang GDD defines an offensive parry that, within one 220ms window, must:

1. Latch a parry press edge in `_unhandled_input`, pay (free stock if available, else `try_consume_energy(pid, 30)`), and open the ACTIVE window — all frame-atomically (AC-Duang-22); a payment failure must produce NO window, NO i-frames, NO event.
2. Each physics frame of the window, detect every **parriable** enemy projectile within **78px** (360°, no facing requirement), including bullets already inside the circle at activation (point-blank). Non-parriable hits (purple heavy bullets, explosions, ramming, laser) pass through and deal normal damage unless success i-frames are already active.
3. On first contact, reflect ALL parriable bullets in the circle exactly once (multi-bullet: first +70 energy, +10 each extra, single-press cap 100; total energy may enter overflow to 150 per Resources CR-5). Reflected bullets retarget the nearest living enemy from the bullet's position and fly straight with no re-tracking even if the target dies (AC-Duang-12b).
4. Grant 300ms of source-`"duang"` i-frames that do NOT refresh on repeat (CR-4 same-source rule; AC-Duang-23).
5. Trigger an **85ms full game freeze** (`Engine.time_scale=0`) — the strongest hit-stop tier, deliberately above explosions' 0.8x slow-mo and the laser's 0ms exemption — plus gold ring VFX, clang, screen shake.
6. Apply a knockback ring (140.4px radius, 420 force at center, outer cutoff, 0 beyond radius) to every enemy via the movement system's `apply_external_force`, NOT via `take_damage` (the ring deals no damage).
7. Publish `armor_counter_succeeded(action_id, player_id, reflected_projectile_ids: Array[int])` once per successful press, regardless of bullet count (AC-Duang-17).
8. On a whiff (window expires with no parriable contact): consume payment, NO i-frames, NO reward, 450ms cooldown; NO_ENERGY press with no stock and <30 energy emits a debounced reject signal.

The component architecture, detection strategy, and hit-stop mechanism were deferred from the GDD to this ADR (OQ-9). The full-freeze tier was added to Damage Resolution CR-3 during the 2026-08-05 re-review after AC-Duang-27 was found to assert `time_scale=0` while CR-3 only defined 0.8x global hit-stop.

### Constraints

- **Godot 4.6.3 only**: pure GDScript, no GDExtension.
- **Deterministic**: same input + same physics scene must produce identical stock/energy/reflection/hit-stop outcomes at 30/60/120 FPS. Window/cooldown/stock-recharge durations are counted in fixed-timestep PHYSICS frames (default 60Hz), not wall-clock `Timer`s, except the FORCE_FULL_STOP reset which must use an ignore-time-scale wall timer because `time_scale=0` freezes `_physics_process`.
- **Testable without real projectiles/enemies**: overlap queries go through an injectable `PhysicsQueryWrapper`; bullets/enemies are provided by an injectable factory or group query stub; GUT tests advance frames deterministically.
- **Frame-atomic**: eligibility, payment, ACTIVE entry for one press happen in the SAME `_physics_process` at priority 0; a consume failure yields zero side effects (AC-Duang-04/22).
- **No damage from the ring**: knockback is a movement force, routed through `apply_external_force` (CR-6 signature), never `take_damage`.
- **One success per press**: once SUCCESS fires, the ACTIVE window may close immediately (no second success in the same press); all parriable bullets in the circle at that frame are reflected in the same bundle.
- **Data-driven**: every numeric value (window 220ms, radius 78px, cost 30, reward 70/10/100, cooldown 450ms, stock recharge 5s, i-frames 300ms, hit-stop 85ms, knockback 420/140.4/0.8, reflect 1.9×/2.5×) is externalized via `duang_parry.tres`; `entities.yaml` holds cross-system defaults.

## Decision

### Architecture

```text
┌──────────────────────────────────────────────────────────────────────────────────────┐
│                       Player Tank (CharacterBody2D / "player" group, player_index)     │
│                                                                                        │
│  ┌────────────────────────────────────────────────────────────────────────────────┐  │
│  │ DuangParryComponent (Node2D, this ADR)                                        │  │
│  │  process_physics_priority = 0                                                 │  │
│  │  input latched in _unhandled_input (input phase, before ALL _physics_process)  │  │
│  │  state enum: READY / NO_ENERGY / ACTIVE / SUCCESS / MISS / COOLDOWN            │  │
│  │                                                                                │  │
│  │  LATCH:   _unhandled_input sets press_latch on "duang" edge                    │  │
│  │  PAY:     if free_stock>0: stock--                                            │  │
│  │           elif energy>=30: Resources.try_consume_energy(pid,30)  ← ADR-0010   │  │
│  │           else: emit parry_no_energy (debounced 500ms); return                │  │
│  │  OPEN:    state=ACTIVE; window_frames = PARRY_WINDOW_MS / (1000/physics_tps)  │  │
│  │  ALLOC:   action_id = CombatEventBus.allocate_action_id()  ← ADR-0004          │  │
│  │                                                                                │  │
│  │  Each ACTIVE physics frame (at priority 0):                                     │  │
│  │    hits = physics.parry_circle_query(global_position, 78, PROJECTILES,         │  │
│  │                                      collide_with_areas=true, exclude=[self]) │  │
│  │    parriable = [b for b in hits if b.parriable and b not in already_reflected]│  │
│  │    if parriable: SETTLE_SUCCESS(parriable)                                     │  │
│  │    elif --window_frames <= 0: SETTLE_MISS                                      │  │
│  │                                                                                │  │
│  │  SETTLE_SUCCESS(bullets):                                                      │  │
│  │    for b in bullets:                                                           │  │
│  │       b.reflect(direction=nearest_living_enemy_dir(b), speed_x=1.9, dmg_x=2.5)│  │
│  │       b.instigator = player;  switch collision to player side                 │  │
│  │    reward = min(100, 70 + max(0,len(bullets)-1)*10)                           │  │
│  │    Resources.grant_energy_via_event(pid, reward, action_id)  # overflow→150   │  │
│  │    damageable.add_invulnerability(300, &"duang")  ← ADR-0008 (no refresh)    │  │
│  │    trigger_force_full_stop(85)   # see Hit-Stop below                         │  │
│  │    for e in enemies_within(140.4):                                             │  │
│  │       f = 420*(1-0.8*clamp(d/140.4,0,1)); e.apply_external_force(           │  │
│  │           dir, f, 150, &"duang", true)  ← CR-6, NOT take_damage             │  │
│  │    CombatEventBus.armor_counter_succeeded.emit(action_id, pid, bullet_ids)    │  │
│  │    VFX/Audio: gold ring, clang, shake; state=COOLDOWN(450ms)                  │  │
│  │                                                                                │  │
│  │  SETTLE_MISS: state=COOLDOWN(450ms); no i-frames/reward/event               │  │
│  │  NO_ENERGY: emit parry_no_energy (500ms debounce, volume 100/50/15%, never  │  │
│  │             fully silent — mirrors Charged Weapon H.4)                         │  │
│  └────────────────────────────────────────────────────────────────────────────────┘  │
│                                                                                        │
└──────────────────────────────────────────────────────────────────────────────────────┘

 Resources (ADR-0010) at priority +1000 settles the frame:
   armor_counter_succeeded event → grants reward once (dedup by action_id),
   reflected-bullet kills carrying the same action_id do NOT stack a normal kill reward.
```

### The Parry Circle Query

**PRIMARY approach — `CircleShape2D` via `intersect_shape`:**

```gdscript
var params := PhysicsShapeQueryParameters2D.new()
params.shape = circle_shape_78          # radius 78, reused each frame
params.transform = Transform2D(0, global_position)
params.collision_mask = PROJECTILES_LAYER
params.collide_with_areas = true        # bullets are typically Area2D
params.collide_with_bodies = false
params.exclude = [self]
var hits: Array = space.intersect_shape(params, 64)
```

- `intersect_shape` returns EVERY collider overlapping the circle at query instant, including bullets already inside when ACTIVE opens — correct for point-blank parries; no `hit_from_inside` flag needed (unlike raycasts).
- A `CircleShape2D` is rotationally invariant — there is NO capsule-style orientation offset and NO 4.6.3 geometry spike required (confirmed by godot-specialist).
- Results are one Dictionary per overlapping SHAPE; dedup by `collider.get_instance_id()` (a multi-shape enemy/bullet returns multiple rows).
- Filter to `collider.parriable == true` (set by Enemy AI #11 per the GDD: normal turret rounds true; heavy purple rounds, explosions, ramming, laser false).
- Track `already_reflected: Array[int]` by instance id for the rare case a reflected bullet somehow re-enters the circle (it should not — collision layer switches to player side, but the guard makes double-reflect impossible).

**FALLBACK — manual distance check against the projectiles group:**

```gdscript
for b in get_tree().get_nodes_in_group("projectiles"):
    if b.parriable and global_position.distance_squared_to(b.global_position) <= 78.0*78.0:
        hits.append(b)
```

This is what the `feel-loop-concept` prototype effectively does. It is exact, transparent, and trivially testable; it is the immediate safety net if the shape query misbehaves (e.g. a future Godot regression with Area2D/exclude). The `PhysicsQueryWrapper` hides which path is used, so AC-Duang-13 (exactly 78.0px boundary) passes against either via injected results.

**High-speed tunneling:** A bullet whose center moves >156px in one physics step (≈9360px/s at 60Hz) can cross the 156px-diameter circle with its center never within 78px. The parry query catches any bullet whose center IS inside on a given frame; the residual tunneling risk belongs to the PROJECTILE system (#2/#11), which must keep bullet speeds below that threshold or implement swept CCD (`move_and_collide` / a frame-to-frame raycast). Reflected bullets (×1.9 incoming speed) inherit the same constraint. This is documented in the GDD Edge Case and is a projectile-system responsibility, not a Duang bug.

### Reflected Bullet Behavior

On SETTLE_SUCCESS, every parriable bullet is reflected atomically:

- `target = nearest_living_enemy(bullet.global_position)` using `distance_squared_to` over `get_tree().get_nodes_in_group("enemies")` filtered by `is_alive()`. If none, direction = bullet incoming direction reversed.
- Bullet velocity is set ONCE to `(target_pos - bullet_pos).normalized() * incoming_speed * 1.9`; damage to `incoming_damage * 2.5`.
- `bullet.instigator = player` (the Node, for friendly-fire/energy attribution per ADR-0008); bullet collision layer/mask switched to the player side; a `parried` flag set so VFX/Audio can treat it as reflected.
- **No tracking, no re-target.** If the target dies mid-flight, the bullet continues on its locked vector and hits whatever it encounters next (AC-Duang-12b, resolves the prior D.4/Edge-Case contradiction).
- The bullet's own collision/lifetime system handles subsequent hits; when it kills an enemy, the kill carries the parry `action_id`, so Resources grants the parry reward and does NOT also grant a normal kill reward (Resources line 144 dedup rule).

The bullet scene must expose `parriable: bool`, an `instigator: Node` property, a `reflect(direction: Vector2, speed_mult: float, damage_mult: float)` method, and runtime-toggleable collision layers — this is the contract Primary Weapon (#2) and Enemy AI (#11) must implement.

### FORCE_FULL_STOP Hit-Stop

This is the strongest hit-stop tier, defined in Damage Resolution CR-3 step 9 (amended 2026-08-05). Duang triggers it directly (it is the only caller of this tier):

```gdscript
func trigger_force_full_stop(ms: int = 85) -> void:
    Engine.time_scale = 0.0
    var timer := get_tree().create_timer(ms / 1000.0, true, false, true)
    #                                            process_always ↑  ↑ ignore_time_scale
    timer.timeout.connect(resolve_force_full_stop, CONNECT_ONE_SHOT)

func resolve_force_full_stop() -> void:
    Engine.time_scale = 1.0
```

**Merge rules (per CR-3):** Hit-stop uses a per-component 50ms merge window. Within a window, the STRONGEST tier wins:

```
Duang FORCE_FULL_STOP (time_scale=0)  >  global 0.8x slow-mo  >  local entity hit-stop  >  none / LASER_BEAM exempt
```

- If a 0.8x global slow-mo (explosion/weakpoint/kill) is active when Duang fires, the 0-freeze SUPPRESSES it for 85ms. When the freeze ends, `time_scale` returns to 1.0 — the suppressed 0.8x does NOT resume (it is not extended/restacked; otherwise a Duang could lengthen other hit-stops nondeterministically).
- If a Duang freeze is active and another Duang fires within its 85ms, the second is ignored (same-tier merge: max, no extension).
- LASER_BEAM events are exempt from hit-stop entirely and do not interact with the freeze (ADR-0011; the laser fires with `time_scale` unchanged).

**MANDATORY 4.6.3 spike:** confirm (a) `create_timer(..., ignore_time_scale=true)` fires while `time_scale=0`; (b) the clang one-shot is audible during the freeze (audio runs on `AudioServer`, independent of `time_scale`); (c) the merge/suppress behavior above. If (a) fails in 4.6.3, count the 85ms from `Time.get_ticks_msec()` in a process-always path and restore `time_scale` based on wall-clock delta; update this ADR with the chosen mechanism before implementation.

### Knockback Ring

For each living enemy within `KNOCKBACK_RING_RADIUS = 140.4`:

```gdscript
if dist > 140.4:
    force = 0                       # outer cutoff (fixes the prior D.5/AC-14 mismatch)
else:
    falloff = 1.0 - 0.8 * clamp(dist / 140.4, 0.0, 1.0)
    force = 420.0 * falloff         # 420 center, ~252 half, ~84 edge, 0 beyond
var dir := (enemy.global_position - global_position).normalized()
enemy.apply_external_force(dir, force, 150, &"duang", true)   # ADR-0008 CR-6
```

- This calls the movement/AI external-force interface directly; it does NOT route through `take_damage()` (the ring deals no damage; OQ-4 deferred ring damage to vertical slice).
- Mass division, displacement caps (32px for players), and immovable-object handling are owned by the movement system per ADR-0008 F-9.
- For enemies, Enemy AI (#11) must implement `apply_external_force` (soft dependency noted in the GDD).

### Component public interface (frozen)

```gdscript
signal parry_succeeded(reflected_projectile_ids: Array[int], position: Vector2, action_id: int)
signal parry_missed(position: Vector2)
signal parry_no_energy(player_id: int)
signal stock_changed(has_stock: bool, recharge_progress: float)   # 0.0–1.0 for HUD
signal state_changed(old_state: DuangState, new_state: DuangState)

func can_parry() -> bool
func get_state() -> DuangState               # READY / NO_ENERGY / ACTIVE / SUCCESS / MISS / COOLDOWN
func get_free_stock() -> int
func get_stock_recharge_progress() -> float  # 0.0–1.0
func get_remaining_window_frames() -> int    # PHYSICS-frame count, 0 when not ACTIVE
func get_last_action_id() -> int             # test / feedback
```

- `DuangParryComponent` sets `process_physics_priority = 0` (its single physics priority). `_unhandled_input` runs in Godot's input phase before ANY `_physics_process` regardless of priority, matching ADR-0011. The -50 priority in ADR-0007 refers to the InputReader node, not gameplay components.
- Stock recharge (5s) and the 220ms/450ms/300ms timers are accumulated with `delta` in `_physics_process` (fixed timestep → deterministic across render FPS). The single exception is the FORCE_FULL_STOP reset timer, which must ignore time scale.

### PhysicsQueryWrapper (test seam)

All physics calls go through an injected interface so GUT tests never depend on real projectiles or geometry:

```gdscript
class_name PhysicsQueryWrapper
func parry_circle_query(origin: Vector2, radius: float, mask: int,
                        collide_with_areas: bool, exclude: Array) -> Array: ...
```

- Production calls `PhysicsDirectSpaceState2D.intersect_shape` with the `CircleShape2D`.
- Tests inject a stub returning preset projectile lists (including the exactly-78.0px boundary and 78.001px no-hit for AC-Duang-13), and a deterministic `advance_physics_frames(n)` seam drives window/cooldown/stock counts (AC-Duang-08/15/24).
- Additional component seams: `last_state_change_frame`, `last_hitstop_duration_ms`, `get_invincibility_remaining_ms(source)` (mirrors a getter Damage Resolution must expose for AC-Duang-23), and reject-audio observation (`last_no_energy_feedback_volume_normalized`, `parry_no_energy_call_count`) for AC-Duang-25.

## Alternatives Considered

### Alternative 1: `Area2D` with `area_entered` signal for detection

- **Description**: Add a child `Area2D` with a 78px `CollisionShape2D`, listen to `area_entered`/`body_entered` during ACTIVE.
- **Why rejected**: `Area2D` only fires on boundary CROSSING. Bullets already inside the circle when the window opens (point-blank parries) do not fire `enter`; signal ordering vs gameplay logic is harder to make deterministic; and high-speed bullets can tunnel between discrete area checks without `body_entered` firing. `intersect_shape` returns the full overlap set at query instant with no crossing dependency.

### Alternative 2: Duang uses the 0.8x global hit-stop (instead of FORCE_FULL_STOP)

- **Description**: Drop the full freeze; AC-Duang-27 asserts `time_scale=0.8` for 85ms, reusing Damage Resolution's existing global hit-stop.
- **Why rejected**: The GDD's Player Fantasy and H.1 are load-bearing on "画面静止" (screen completely still), not "screen slows down". 0.8x is indistinguishable from ordinary explosion/kill slow-mo and would erode the Pillar-2 sensory hierarchy where Duang is deliberately the highest-weight beat (above both explosions and the laser's zero hit-stop). The creative-director adjudged this off the table in the 2026-08-05 re-review.

### Alternative 3: Duang sets `Engine.time_scale` independently with its own merge rules (outside Damage Resolution)

- **Description**: The component manages time_scale directly, bypassing CR-3.
- **Why rejected**: Two systems writing `time_scale` race nondeterministically (Duang sets 0, an explosion sets 0.8, who resets to what?). Damage Resolution is the single owner of hit-stop (it already holds the 50ms merge-window logic); the tier definition belongs there even though Duang triggers it. This parallels how the LASER_BEAM exemption was added to CR-3 for #3 rather than managed inside the laser component.

### Alternative 4: Knockback routed through `take_damage(0 damage, ...)`

- **Description**: Submit zero-damage hits to carry knockback, reusing the damage pipeline.
- **Why rejected**: The ring deals no damage by design (OQ-4); routing through `take_damage` would pollute damage events, feedback tiers, and stats with phantom hits and could incorrectly grant combat energy/assist. The movement system already exposes `apply_external_force` (CR-6) specifically for non-damage force.

### Alternative 5: 360° cone narrowed to a forward arc / tighter window

- **Description**: Reduce generosity (add directional requirement, shrink window/radius) to raise skill ceiling.
- **Disposition**: Not adopted for MVP. The 220ms/78px/360° values were tuned for the intended power fantasy and are all Config-driven; tightening is a vertical-slice tuning option, not an architecture decision.

## Consequences

### Positive

1. **Deterministic & testable**: `PhysicsQueryWrapper` injection makes AC-Duang-09/13/17 assertable without a physics scene; PHYSICS-frame counting makes the window/cooldown/stock behavior identical across render FPS.
2. **Frame-atomic and ordered**: input latched in `_unhandled_input`, payment+window at priority 0, Resources settlement at +1000 (ADR-0007); `call_deferred` is forbidden; a failed payment yields zero side effects.
3. **The 85ms moment actually works**: FORCE_FULL_STOP is a first-class tier in CR-3 with explicit merge/suppress rules, so AC-Duang-27 is self-consistent (no more "time_scale=0 or whatever damage-resolution defines" hedge) and Duang sits correctly atop the sensory hierarchy.
4. **Point-blank and multi-bullet parries work**: `intersect_shape` returns everything overlapping the 78px circle at query instant, including bullets already inside; one press reflects all of them with a single deduped reward/event.
5. **Economy integrity**: reflected kills carry the parry `action_id`, so Resources grants the +70/+per-extra reward once and never double-awards kill energy; overflow to 150 follows Resources CR-5; the 5–8s laser cadence (ADR-0011 / #3 D.7) holds.

### Negative

1. **The 4.6.3 spike for `ignore_time_scale` under `time_scale=0` is mandatory** — if it does not behave as expected, a wall-clock fallback is needed. This is the one genuine engine risk.
2. **Damage Resolution CR-3 changed**: a new strongest tier (FORCE_FULL_STOP) plus merge/suppress language was added during the 2026-08-05 re-review. It is small but touches a core feedback system.
3. **Primary Weapon (#2) / Enemy AI (#11) carry a new contract**: bullets must expose `parriable`, support runtime `instigator`/collision-layer reassignment and a `reflect()` method; enemies must implement `apply_external_force`. These are captured in the GDD Dependencies but are real cross-system obligations.
4. **Damage Resolution must expose an i-frame remaining-time getter** (`get_invincibility_remaining_ms(source)`) for AC-Duang-23 — a small test-observability addition to ADR-0008.

### Neutral

1. Selecting shape query vs manual distance fallback is a one-scene-spike decision; both satisfy every geometry AC, and the wrapper hides the choice.
2. The component owns no timers other than the ignore-time-scale hit-stop reset; all gameplay durations use fixed-step accumulation.

## Risks

| Risk | Probability | Impact | Mitigation |
|------|------------|--------|-----------|
| **`create_timer(ignore_time_scale=true)` does not tick under `time_scale=0` in 4.6.3** | LOW-MEDIUM | HIGH (time frozen forever) | Mandatory pre-implementation spike; wall-clock fallback via `Time.get_ticks_msec()`; resolve_force_full_stop is CONNECT_ONE_SHOT and also restores on `_exit_tree` as a safety net. |
| **Concurrent 0.8x slow-mo interacts badly with the freeze** | LOW | MEDIUM (stutter/double-hit-stop) | CR-3 merge rule: strongest wins, suppressed slow-mo is NOT restored; AC-Duang-27 asserts 0 for exactly 85ms then 1.0; test the overlap explicitly. |
| **Fast bullets tunnel the 78px circle** | LOW at expected speeds | MEDIUM (a bullet visibly passes unparried) | Projectile speed cap (<9360px/s) or swept CCD is a #2/#11 requirement; parry query catches within-frame overlap; document in bullet contract. |
| **#2/#11 fail to implement `reflect()`/`parriable`/layer switch** | MEDIUM | HIGH (parry non-functional) | Contract frozen in this ADR and the GDD; AC-Duang-05/11/28 assert reflected bullet properties against a bullet test double before real bullets exist. |
| **Multi-bullet parry pushes energy past the intended cadence** | LOW | MEDIUM | Single-press reward caps at 100; overflow to 150 decays at 20/s even in combat; economy verified by economy-designer (no degenerate loop). |
| **Knockback on enemies has no effect (AI doesn't implement apply_external_force)** | MEDIUM | LOW (ring visually still plays) | Soft dependency noted; Enemy AI #11 must implement the CR-6 interface; without it the ring is purely visual, not a crash. |

## Performance Implications

| Metric | Expected Value | Budget |
|--------|---------------|--------|
| **Circle overlap query per ACTIVE frame** | 1 `intersect_shape` (CircleShape2D) or O(n) group distance check | negligible; only runs for ≤13 physics frames per press, and only when ACTIVE (not every frame of gameplay) |
| **Reflected bullets settled per success** | k bullets × property reassignment in one frame | k is small (handful in a crossfire); capped reward at 100 energy |
| **Knockback ring** | O(e) enemies within 140.4px, one `apply_external_force` each | negligible (enemies near the player) |
| **Hit-stop** | `Engine.time_scale=0` for 85ms wall-clock; physics/coroutines pause, audio continues | one-shot per successful parry (~once per 5s with free stock) |
| **Particles / draw calls per success** | <20 particles, shockwave + flash ≤2 draw calls (per GDD H.6) | within VFX budget |

## Validation Criteria

This ADR is validated when:

- [ ] The 4.6.3 editor spike confirms `create_timer(0.085, true, false, true)` fires under `Engine.time_scale=0`, the clang SFX is audible, and suppressed 0.8x slow-mo does not resume; the chosen reset mechanism is documented in this file.
- [ ] **AC-Duang-01/02/03/04/22**: stock/energy payment and ACTIVE entry share one physics frame (`last_state_change_frame` + Resources `last_consume_frame`); energy<30 and no stock emits NO_ENERGY with zero side effects.
- [ ] **AC-Duang-05/06/07/17**: one press reflects all parriable bullets in the circle, reward = min(100, 70 + 10×(count−1)), `armor_counter_succeeded` fires once with exactly all reflected ids; energy can overflow to 150.
- [ ] **AC-Duang-08/24**: whiff consumes payment, grants no i-frames/reward, enters 450ms cooldown; presses during cooldown are ignored.
- [ ] **AC-Duang-10/23**: success grants 300ms source-`"duang"` i-frames; same-source re-parry does not refresh; the i-frame getter reports remaining time correctly.
- [ ] **AC-Duang-11/12/12b/28**: reflected bullet locks nearest enemy from bullet position, flies straight at ×1.9 speed and ×2.5 damage; target death mid-flight does not retarget; collision layer/instigator switch to player side.
- [ ] **AC-Duang-13**: bullet at exactly 78.0px is parried; at 78.001px is not (asserted through the injected `PhysicsQueryWrapper`).
- [ ] **AC-Duang-14**: knockback ~300 at 50px, ~133 at 120px, 0 at >140.4px; applied via `apply_external_force(..., &"duang", true)`, never `take_damage`.
- [ ] **AC-Duang-15**: stock starts at 1 on spawn, recharges to 1 after 5000ms, never accumulates beyond 1.
- [ ] **AC-Duang-25**: NO_ENERGY debounce — three presses within 500ms emit feedback at 100%/50%/≥15% volume and never go fully silent.
- [ ] **AC-Duang-26**: same-frame two-player parry of one bullet awards ownership to the lower `player_index` (deterministic).
- [ ] **AC-Duang-27**: `Engine.time_scale=0` for exactly 85ms on success (FORCE_FULL_STOP), 0 on MISS; not exempt from hit-stop (opposite of the laser).
- [ ] Profile: the circle query over the active window against a typical bullet count costs well under 1ms.

## GDD Requirements Addressed

| GDD System | Requirement | How This ADR Satisfies It |
|------------|-------------|--------------------------|
| Armor Counter (#4) | Core Rules 1–7 (trigger, pay-on-press, 220ms window, 360°/78px detection, success settlement, whiff, parriable visual ID) | State machine + latch-at-0 + `intersect_shape` circle query + SETTLE_SUCCESS/MISS paths; `parriable` flag is the detection filter. |
| Armor Counter (#4) | D.1 free stock, D.2 payment, D.3 reward, D.4 reflect, D.5 knockback, D.6 economy | All formulas implemented per the GDD; stock/cooldown in fixed-step frames; reward via CombatEventBus so Resources owns energy; reflect locks once; knockback outer-cutoff + `apply_external_force`. |
| Armor Counter (#4) | FORCE_FULL_STOP 85ms hit-stop | `Engine.time_scale=0` + ignore-time-scale reset; tier and merge rules defined in Damage Resolution CR-3; spike-gated. |
| Armor Counter (#4) | AC-Duang-01..28 | Every AC maps to the architecture above; see Validation Criteria. |
| Damage Resolution (#12) | CR-3 FORCE_FULL_STOP tier (amended 2026-08-05) | Duang is the sole trigger; strongest-tier merge/suppress rules implemented here. |
| Damage Resolution (#12) | CR-4 per-source i-frames; CR-6 `apply_external_force` | `add_invulnerability(300, &"duang")` non-refresh; ring force via the external-force path. |
| Resources (#13) | +70/+10/100 reward, cost 30, overflow 150, action_id dedup | `try_consume_energy` at press; reward via `armor_counter_succeeded` event; reflected kills carry the same `action_id` so no double energy. |
| Primary Weapon (#2) / Enemy AI (#11) | Reflected bullet contract | Bullets expose `parriable`, `instigator`, `reflect()`, runtime collision-layer switch; speed cap / swept CCD to prevent tunneling. |
| CombatEventBus (ADR-0004) | `allocate_action_id` + `armor_counter_succeeded` | One action_id per press; event emitted once with all reflected bullet ids. |

## Related Decisions

- **ADR-0004** (CombatEventBus) — event aggregation and action/batch IDs.
- **ADR-0007** (physics-frame ordering) — input phase / gameplay priority 0 / Resources +1000.
- **ADR-0008** (DamageableComponent) — `add_invulnerability`, `take_damage`, `apply_external_force`, per-source i-frame rules.
- **ADR-0010** (Resources frame-end aggregation) — energy consume/reward settlement.
- **ADR-0011** (Laser Weapon Component) — sister component; same latch-at-priority-0 and `PhysicsQueryWrapper` patterns; defines the LASER_BEAM hit-stop EXEMPTION that is the deliberate inverse of Duang's FORCE_FULL_STOP.
