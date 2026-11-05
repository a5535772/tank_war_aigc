# ADR-0014: HitStopManager — Sole Owner of Engine.time_scale

## Status

**Superseded by [ADR-0021](adr-0021-juicee-feel-layer.md)** (2026-11-05 — Juicee is now the sole game-feel layer; `HitStopManager` is removed as an autoload. This ADR was never formally moved from Proposed to Accepted, but its tier semantics — strongest wins, same-tier max duration, no auto-restore — are retained by the `Feel` adapter. Kept for history.)

**Former status: Proposed** (2026-08-07 — establishes HitStopManager as the single writer of `Engine.time_scale` for Duang (#4), Explosions (#5), and Damage Resolution (#12). This captures the strength stack decided across the #5 reviews: **Duang full-freeze > explosion global 0.8× > LASER_BEAM exempt**, after the per-entity local tier was removed as engine-infeasible. Resolves cross-file blocker #4 from the #5 review log and amends ADR-0012.)

## Date

2026-08-07

## Last Verified

2026-08-07 (synthesized from Approved #5 GDD + ADR-0012; the `Engine.time_scale=0` + ignore-time-scale reset path inherits ADR-0012's mandated 4.6.3 spike, which MUST be re-run against the manager's wall-clock reset implementation before vertical-slice merge.)

## Decision Makers

godot-specialist (engine verification — per-node time_scale infeasibility), creative-director (strength-stack adjudication; local-tier removal), gameplay-programmer (implementation owner), technical-director (ADR approval)

## Summary

HitStopManager is an Autoload and the **only** code permitted to write `Engine.time_scale`. Gameplay systems (`#12` damage settlement, `#4` Duang) call `request_hitstop(tier, duration_ms, batch_id)` during their frame-N synchronous path; the manager collects requests during the frame and applies the **strongest** exactly once in its own `_physics_process` at `process_physics_priority = +900` (after VFX reads at +800, before Resources at +1000). There are two tiers for MVP: `FULL_FREEZE` (`time_scale=0`, 85ms, Duang) and `GLOBAL_SLOW` (`time_scale=0.8`, 60ms, explosion on ≥1 kill or ≥2 enemies hit). `LASER_BEAM` damage is exempt and emits no request. Per-entity/local hit-stop does not exist; its feel goal is carried by the #12/VFX/Audio **feedback package** (flash + shake + boom transient + AI stagger flag + knockback impulse), never by time_scale.

## Engine Compatibility

| Field | Value |
|-------|-------|
| **Engine** | Godot 4.6.3-stable (pinned 2026-02-12) |
| **Domain** | Core (Autoload / global time-scale / frame ordering) |
| **Knowledge Risk** | **HIGH** — the manager depends on `Engine.time_scale=0` with a reset mechanism that must itself tick while time is frozen. `_physics_process` does NOT tick at time_scale=0, so the reset cannot be a physics-frame countdown; it must use wall-clock (`Time.get_ticks_msec()`) accumulated in an `ignore_time_scale` path. The 4th `ignore_time_scale` param of `SceneTree.create_timer` is post-cutoff-adjacent behavior that ADR-0012 already flagged for a mandatory 4.6.3 spike. |
| **References Consulted** | `design/gdd/explosions.md` (Core Rule 12, line 152/161/283 — global 0.8×/60ms trigger and strength stack); `design/gdd/damage-resolution.md` (CR-3 step 9 — NOTE: its local-hit-stop prose is STALE/removed); `design/gdd/armor-counter-duang.md` (FORCE_FULL_STOP 85ms); ADR-0007 (physics-frame ordering); ADR-0012 (Duang — AMENDED here: no longer writes time_scale directly); ADR-0013 (explosion contract, +800 VFX before +900 apply) |
| **Post-Cutoff APIs Used** | `Engine.time_scale` (pre-4.0); `Node.process_physics_priority` (4.x); `SceneTree.create_timer(time_sec, process_always, process_in_physics, ignore_time_scale)` 4th param; `Time.get_ticks_msec()` (fallback) |
| **Verification Required** | A one-scene 4.6.3 spike MUST confirm: (1) with `time_scale=0`, the chosen reset (wall-clock in an `ignore_time_scale` `_process`/timer, or `Time.get_ticks_msec()` accumulation) restores `time_scale=1.0` after ~85ms wall-clock; (2) `time_scale=0` does NOT pause `AudioServer` (Duang clang and explosion booms stay audible); (3) a GLOBAL_SLOW request arriving during an active FULL_FREEZE is suppressed and does NOT resume after the freeze ends (strongest wins, no auto-restore); (4) setting time_scale from +900 is visible to the same frame's VFX (which already read at +800 and schedules unscaled) and does not affect the +1000 Resources settlement's deterministic counting. |

## ADR Dependencies

| Field | Value |
|-------|-------|
| **Depends On** | ADR-0007 (Accepted, `process_physics_priority` ordering — the +900 slot); ADR-0004 (Accepted, CombatEventBus — `hitstop_triggering` Set host, signals for audio/VFX); ADR-0013 (Proposed, explosion contract — #12 calls the manager synchronously inside `take_damage`; VFX reads at +800 before this applies at +900) |
| **Enables** | Duang (#4), Explosions (#5), Damage Resolution (#12) hit-stop implementation; Audio (#23) LPF/duck envelopes subscribe to `hitstop_applied`/`hitstop_cleared`; VFX (#24) schedules stagger in unscaled time |
| **Blocks** | Any gameplay system that wants global hit-stop; ADR-0012's FORCE_FULL_STOP path is amended to route through here |
| **Ordering Note** | Requests are collected during priority-0 gameplay (synchronously inside `take_damage()` for #12/#5). The manager applies once at +900. VFX has already drained/scheduled at +800 using unscaled time, so it is not stretched by the time_scale this manager sets. Resources settles at +1000 after the scale is applied (counting is event-based, unaffected by time_scale). |

## Context

### Problem Statement

Three systems need screen-time hit-stop: Duang (a full freeze as a Pillar-1 reward moment), explosions (a 0.8× slow-mo on big multi-kill chains), and — previously — per-enemy local hit-stop. Reviews established:

1. **No system may write `Engine.time_scale` inline mid-`_physics_process`** — if two systems write it in the same frame, ordering is non-deterministic and a weaker request can clobber a stronger one.
2. **Per-entity local hit-stop is engine-infeasible** — Godot's `process_mode` is node-level all-or-nothing (`PROCESS_MODE_DISABLED` stops physics too), and there is no per-node time_scale. Selectively freezing one RigidBody2D breaks its collision.
3. **The reset must survive `time_scale=0`** — a normal physics-frame countdown never advances while time is frozen.

Without a single owner, #4/#5/#12 would each invent incompatible time_scale logic. This ADR centralizes it.

### Constraints

- **Godot 4.6.3 only**, pure GDScript.
- **Deterministic**: given the same set of frame requests, the applied tier/duration must be identical at 30/60/120 FPS. Wall-clock durations are the design intent (hit-stop is a feel timing, not a gameplay-simulation duration); the reset uses wall-clock so it is framerate-independent.
- **Strongest wins, no stacking, no auto-restore**: a stronger active hit-stop suppresses weaker ones for its duration; when it ends, time returns to 1.0 — suppressed weaker requests do NOT queue or resume.
- **LASER_BEAM is exempt**: charged-laser damage/explosions never request hit-stop (they also produce zero energy — see #13).
- **Physics never freezes for the non-freeze tier** (0.8× slows the whole simulation uniformly, which is intended); even at 0.0, audio must remain audible.
- **No gameplay state depends on time_scale**: combat damage, rewards, and combo counting are event/synchronous, not gated by scaled timers.

### Requirements

- Exactly one Autoload writes `Engine.time_scale`.
- Requests are collected per-frame and reduced to the strongest tier once at +900.
- Same-tier concurrent requests take the **maximum** duration (do not sum, do not extend a running window beyond max).
- `hitstop_applied(tier, duration_ms)` and `hitstop_cleared()` signals for Audio/VFX.
- Test seam: injectable clock and `_test_reset()` for deterministic GUT tests.

## Decision

### Architecture

```text
Gameplay (priority 0) — synchronous inside take_damage() / Duang success:
  #12 damage settlement (explosion ≥1 kill OR ≥2 enemies hit):
       HitStopManager.request_hitstop(GLOBAL_SLOW, hitstop_ms)   # 60ms from explosions.tres
       CombatEventBus.hitstop_triggering.add(batch_id)          # for VFX frame-1 join (ADR-0013)
  #4 Duang success:
       HitStopManager.request_hitstop(FULL_FREEZE, 85)

  ┌───────────────────────────────────────────────────────────────┐
  │ HitStopManager (Autoload, process_physics_priority = +900)    │
  │                                                                │
  │  frame requests:  _pending_tier, _pending_duration_ms          │
  │  active state:     _active_tier, _clear_at_wall_ms             │
  │                                                                │
  │  request_hitstop(tier, ms):  # may be called any time in frame │
  │      if tier > _pending_tier: _pending_tier=tier; _pending=ms  │
  │      elif tier == _pending_tier: _pending=max(_pending, ms)    │
  │      # EXEMPT(0) is a no-op (laser never calls)                │
  │                                                                │
  │  _physics_process(delta):   # +900 — apply strongest once      │
  │      if _pending_tier > _active_tier:                          │
  │          _apply(_pending_tier, _pending_duration_ms)           │
  │      elif _pending_tier == _active_tier:                       │
  │          _clear_at = max(_clear_at, now + _pending)  # max only│
  │      _reset_pending()                                          │
  │                                                                │
  │  # reset runs on WALL CLOCK (ticks even at time_scale=0):       │
  │  #   _process with process_mode=PROCESS_MODE_ALWAYS +          │
  │  #   Time.get_ticks_msec(), OR ignore_time_scale SceneTreeTimer│
  │  if active and now >= _clear_at_wall_ms:                       │
  │      Engine.time_scale = 1.0; _active=NONE; emit cleared       │
  └───────────────────────────────────────────────────────────────┘
        │ hitstop_applied(tier, ms)          ▲
        ▼                                    │
  Audio (#23): LPF sweep / duck         VFX (#24): read at +800,
  according to tier/duration             schedule stagger UNSCALED
```

### Key Interfaces

```gdscript
# hit_stop_manager.gd — Autoload singleton (the ONLY writer of Engine.time_scale)
class_name HitStopManager extends Node

enum Tier {
    EXEMPT = 0,       # LASER_BEAM — no request (conceptual; callers simply don't call)
    GLOBAL_SLOW = 2,  # Engine.time_scale = 0.8 — explosion big multi-hit/kill
    FULL_FREEZE = 3,  # Engine.time_scale = 0.0 — Duang success (85ms)
}

# Duration conventions (data-driven, not hardcoded at call sites):
#   GLOBAL_SLOW default 60ms (explosions.tres: hitstop_ms)
#   FULL_FREEZE 85ms (Duang)
signal hitstop_applied(tier: int, duration_ms: int)
signal hitstop_cleared()

# Call from the SYNCHRONOUS frame-N gameplay path (inside take_damage for #12/#5,
# or the Duang success settlement). Safe to call multiple times per frame:
# strongest tier wins; same-tier durations take the max. NEVER call from a
# deferred signal handler that may run at frame N+1.
func request_hitstop(tier: int, duration_ms: int, _batch_id: int = -1) -> void:

# Test seam — inject a wall-clock source; production uses Time.get_ticks_msec().
func _set_clock(callable: Callable) -> void
func _test_reset() -> void   # restores time_scale=1.0, clears active/pending
```

### Implementation Guidelines

1. **Apply at +900, never inline.** `request_hitstop` only records; the write to `Engine.time_scale` happens in the manager's `_physics_process` at priority +900. No other script may assign `Engine.time_scale` (enforce by code review / structural grep, per the ADR-0004 pattern).
2. **Wall-clock reset.** Because `time_scale=0` freezes `_physics_process`, track `_clear_at_wall_ms` using an injected clock over `Time.get_ticks_msec()` and check it from a path that ticks while frozen — a `_process` on a node with `process_mode = PROCESS_MODE_ALWAYS`, or (spike-permitting) an `ignore_time_scale` `SceneTreeTimer`. This is the BLOCKING spike inherited from ADR-0012.
3. **No auto-restore of suppressed tiers.** If FULL_FREEZE is active and a GLOBAL_SLOW arrives, the slow is ignored; when the freeze ends, time returns to 1.0 (it does NOT then run a 60ms slow). Same-tier requests extend only via `max(end time)`, never summation.
4. **Audio stays audible.** The manager does not touch audio; Audio (#23) subscribes to `hitstop_applied` and drives its LPF/duck (see explosions.md V.4: Duang LPF down 20ms → HOLD 600Hz for the freeze → up 20ms; explosion transient duck). The spike must confirm audio is not paused at time_scale=0.
5. **VFX uses unscaled time.** VFX (#24) reads `hitstop_triggering` and schedules its stagger/launch intervals with unscaled delta at +800 (ADR-0013), so the hit-stop does not stretch VFX choreography unexpectedly.
6. **Removed: per-entity local tier.** There is no local/entity-scoped hit-stop. Single non-lethal high-damage hits get the concretized **feedback package** owned by #12/VFX/Audio: 80ms hit-flash (alpha 0.75, warm/cool for laser), boom transient +3dB / sidechain hold +40ms, enemy `stagger_remaining_ms = 100` (AI decision-layer flag — NOT process_mode, NOT time_scale, physics keeps simulating), and ~8px recoil impulse via the #12 knockback accumulator. Weakpoint/kill global slow-mo is deferred post-MVP (MVP only Duang full-freeze + explosion 0.8× touch time_scale).

## Alternatives Considered

### Alternative 1: Each system writes Engine.time_scale inline
- **Pros**: No manager.
- **Cons**: Non-deterministic ordering; weaker request can clobber stronger; reset-timer logic duplicated three times; the freeze-reset-while-frozen bug reappears per system.
- **Rejection Reason**: Central ownership is the only way to make the strength stack deterministic.

### Alternative 2: Per-entity local hit-stop via process_mode / per-node time_scale
- **Pros**: Freezes one enemy without global slowdown (the original design).
- **Cons**: **Engine-infeasible.** `process_mode` is all-or-nothing per node (DISABLED stops physics); no per-node time_scale exists; freezing a RigidBody2D breaks collision.
- **Rejection Reason**: Removed in the #5 4th review. The feedback package (flash + shake + boom + AI stagger flag + knockback) carries the weight without touching time_scale.

### Alternative 3: A stack that restores suppressed tiers (LIFO)
- **Pros**: A slow-mo "under" a freeze resumes afterward.
- **Cons**: Produces a disjointed slow-mo after the hero moment (the freeze ends, then a random 60ms slow kicks in); complicated to reason about; ADR-0012's CR-3 merge rule explicitly says strongest wins with no restoration.
- **Rejection Reason**: Strongest wins, suppressed tiers are dropped.

## Consequences

### Positive
- One deterministic owner of global time; clear tier semantics; audio/VFX have signal hooks.
- Removes the engine-infeasible local tier rather than working around it.
- Amends ADR-0012 cleanly: Duang's FORCE_FULL_STOP becomes a one-line request.

### Negative
- Wall-clock reset at time_scale=0 is subtle and spike-gated; a failed fallback uses `Time.get_ticks_msec()` in an always-process node.
- `damage-resolution.md` CR-3 still contains stale local-hit-stop prose that must be aligned during #12 implementation (cross-file blocker #2).

### Neutral
- Hit-stop durations are wall-clock (feel timing), not fixed-timestep simulation — consistent across framerates.

## Risks

| Risk | Probability | Impact | Mitigation |
|------|------------|--------|-----------|
| Reset never fires at time_scale=0 (time frozen forever) | Low | Critical | Mandatory 4.6.3 spike; wall-clock via always-process node; `_test_reset()` force-restores to 1.0 |
| Audio pauses under time_scale=0 (silent Duang) | Low | High | Spike confirms AudioServer keeps playing; LPF driven by signals not scaled timers |
| Inline `Engine.time_scale=` added by a future system, bypassing the manager | Medium | Med | Structural grep in CI/code review (ADR-0004 precedent); manager is documented sole owner |
| Weak request clobbers strong due to same-frame ordering | Low | High | Apply once at +900 from collected requests, not inline; tests assert FULL_FREEZE suppresses GLOBAL_SLOW |
| Hit-stop frequency makes the 30-second slice feel choppy | Medium | Med | Telemetry gate (OQ-7); weakpoint/kill global slow intentionally excluded from MVP; tune down/remove by measurement |

## Performance Implications

| Metric | Before | Expected After | Budget |
|--------|--------|---------------|--------|
| CPU per frame | n/a | One integer comparison + occasional time_scale write at +900 | Negligible (<0.1 ms) |
| Memory | n/a | A few ints/floats + signal connections | Negligible |

## Migration Plan

1. Create `src/core/hit_stop_manager.gd`, register as an Autoload after CombatEventBus, set `process_physics_priority = +900`.
2. Run the BLOCKING 4.6.3 spike (reset at time_scale=0; audio audible; suppression/no-restore).
3. **Amend ADR-0012's implementation**: replace its direct `Engine.time_scale=0` + timer with `HitStopManager.request_hitstop(FULL_FREEZE, 85)`; keep its clang/i-frames/knockback logic.
4. During #12 implementation, route explosion global hit-stop decisions (≥1 kill or ≥2 enemies hit, 60ms) through the manager; align `damage-resolution.md` CR-3 (remove stale local-tier prose).
5. Audio (#23) and VFX (#24) subscribe to `hitstop_applied`/`hitstop_cleared`.

**Rollback plan**: If the wall-clock reset proves unreliable on 4.6.3, fall back to `Time.get_ticks_msec()` accumulation in a `PROCESS_MODE_ALWAYS` `_process` (documented above); if global time_scale itself is problematic, MVP can ship with FULL_FREEZE implemented as a very brief (e.g. 0.05) scale rather than absolute 0 — but only after re-spike, not silently.

## Validation Criteria

- [ ] AC-HS-001: GIVEN two requests in one frame (FULL_FREEZE 85ms and GLOBAL_SLOW 60ms), WHEN +900 applies, THEN `Engine.time_scale == 0.0` for 85ms and returns to 1.0 (no trailing 60ms slow).
- [ ] AC-HS-002: GIVEN an active FULL_FREEZE, WHEN a GLOBAL_SLOW arrives, THEN it is suppressed and does NOT auto-restore after clear.
- [ ] AC-HS-003: GIVEN two GLOBAL_SLOW 60ms requests in one frame, THEN duration is max (60ms), not 120ms.
- [ ] AC-HS-004: GIVEN `time_scale=0`, WHEN 85ms wall-clock elapses, THEN an `ignore_time_scale`/always-process path restores `time_scale=1.0` (spike-verified on 4.6.3).
- [ ] AC-HS-005: `hitstop_applied(tier, ms)` fires on apply; `hitstop_cleared()` fires once on return to 1.0; Audio receives both.
- [ ] AC-HS-006: A structural check confirms no script other than `hit_stop_manager.gd` assigns `Engine.time_scale` (direct or `Engine.set(...)`).
- [ ] AC-HS-007: `_test_reset()` forces `time_scale=1.0` and clears active/pending state.

## GDD Requirements Addressed

| GDD Document | System | Requirement | How This ADR Satisfies It |
|-------------|--------|-------------|--------------------------|
| `design/gdd/explosions.md` | Explosions (#5) | Core Rule 12 / cross-file blocker #4 — single time_scale owner, collect-then-apply at +900, stack Duang>explosion>laser | Defines HitStopManager, tier stack, +900 apply, frame-scoped collection |
| `design/gdd/explosions.md` | Explosions (#5) | Global 0.8×/60ms on ≥1 kill or ≥2 enemies hit; LASER_BEAM exempt | GLOBAL_SLOW tier + EXEMPT policy; duration from `explosions.tres` |
| `design/gdd/armor-counter-duang.md` | Duang (#4) | FORCE_FULL_STOP 85ms full freeze | FULL_FREEZE tier; ADR-0012 amended to route through manager |
| `design/gdd/damage-resolution.md` | Damage Resolution (#12) | CR-3 step 9 hit-stop (local-tier prose now stale/removed) | Manager owns global tiers; local tier replaced by feedback package; #12 calls manager synchronously in `take_damage` |

## Related

- ADR-0007: Physics-frame ordering (`process_physics_priority` +900)
- ADR-0004: CombatEventBus (`hitstop_triggering` Set, event routing)
- ADR-0012: Duang Parry Component — **amended**: routes FORCE_FULL_STOP through this manager
- ADR-0013: Explosion Cross-System Contract (+800 VFX before +900 apply)
- `design/gdd/explosions.md` (Approved) — V.4 audio LPF/duck, Core Rule 12 strength stack
