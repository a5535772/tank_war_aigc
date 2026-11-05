# ADR-0021: Juicee as the Sole Game-Feel Layer

## Status

**Accepted** (2026-11-05 — implemented as FEEL-00, commit `92fe2d9`. Supersedes
ADR-0014's role as the sole writer of `Engine.time_scale`, and the native arena
trauma / `battle_vfx` transient effects. ADR-0014's tier semantics are retained
by the new `Feel` adapter.)

## Date

2026-11-05

## Decision Makers

technical-director (approval), godot-specialist (engine compatibility),
gameplay-programmer (implementation), creative-director (feel direction),
producer (sprint scope)

## Summary

Juicee 2.0.0 (MIT) becomes the project's **only** game-feel implementation:
camera shake, hit-stop, slow-mo, flashes, hit sparks, bursts, impact rings,
screen tints, and gamepad rumble. A thin `Feel` autoload is the only game code
allowed to call Juicee; it maps gameplay intents (fire / hit / kill / parry /
player hurt) to Juicee calls and keeps the ADR-0014 tier arbitration. The
native `HitStopManager`, arena trauma model, and `BattleVfx` transient effects
are removed. Bullet-hole decals and track prints stay (persistent environmental
marks, not transient juice).

## Context

### Problem statement

The main-gun feedback chain is broken in three places:

| Stage | Current | Missing | Call site |
|---|---|---|---|
| Fire | SFX + crosshair pulse | recoil, muzzle flash, shake | `src/scenes/arena/arena.gd:687` |
| Hit | SFX + target modulate flash | hit spark, shake, hit-stop | `src/scenes/arena/arena.gd:558` |
| Kill | explosion particles + boom | shake (`SHAKE_EXPL` only on barrel/tank death) | `src/scenes/arena/arena.gd:617` |

The parts exist but are fragmented across four owners:

- `HitStopManager` (autoload) — sole writer of `Engine.time_scale`.
- `arena.gd` — trauma² camera shake (`_add_trauma`, `_camera.offset`) and
  custom-drawn explosions.
- `battle_vfx.gd` — pooled particles, flashes, decals, tracks.
- `DamageableComponent2D` — modulate flash and the local `hitstop_started`
  signal (zero consumers in `src/`).

Adding Juicee beside these would create exactly the collision Juicee documents:
two writers for the camera offset and two writers for `Engine.time_scale`.

### Why Juicee

- MIT, v2.0.0, pure GDScript, vendored addon; README states the test sweep runs
  on Godot 4.3, 4.4, 4.6 and 4.7.
- Auto-registers the `Juicee` autoload; one-line API.
- Relevant effects already exist: `hit_stop`, `slow_mo`, `shake_camera`,
  `flash`, `hit_spark`, `burst`, `impact_ring`, `recoil`, `screen_tint`,
  `rumble`, plus `preset_hit` / `preset_explosion` / `preset_pickup`.
- `JuiceeStateStack` ref-counts stateful effects (time_scale, camera offset) so
  overlapping effects do not restore each other's frozen value.

## Decision

### 1. One feel layer, one adapter

`Feel` (autoload, `src/core/feel.gd`) is the only game code that calls Juicee
for feel. It contains no effect implementation — only intent mapping, tier
arbitration, and config lookup.

```gdscript
# feel.gd — Autoload after Juicee.
# No `class_name`: an autoload that declares one hides its own singleton.
# Game code and tests reach it through the global `Feel` identifier.
extends Node

enum Tier { GLOBAL_SLOW = 2, FULL_FREEZE = 3 }

func fire(tank: Node2D, aim_dir: Vector2, muzzle: Vector2) -> void
func hit(target: Node2D, normal: Vector2, is_weakpoint: bool,
        is_laser: bool) -> void
func kill(pos: Vector2, radius: float) -> void
func parry(pos: Vector2) -> void
func player_hurt(tank: Node2D = null) -> void
func impact(pos: Vector2, normal: Vector2) -> void
func slow(duration_ms: int, tier: int = Tier.GLOBAL_SLOW) -> void
func freeze(duration_ms: int) -> void
func reset_time() -> void

# Test seam (same pattern as HitStopManager):
func _set_sink(callable: Callable) -> void
func _test_reset() -> void
```

`_set_sink` lets unit tests assert the intent/duration/tier without waiting on
Juicee's real timers. Production leaves the sink empty and calls Juicee
directly.

### 2. Tier arbitration stays

ADR-0014's rules remain at the `Feel` level:

- strongest tier wins;
- same-tier concurrent requests take the max duration (not the sum);
- a weaker request during an active stronger tier is ignored (no auto-restore);
- `LASER_BEAM` is exempt (the caller simply does not call).

Juicee owns the actual `Engine.time_scale` write and guarantees via
`JuiceeStateStack` that the value is only restored when the last overlapping
hold releases. `Feel` does not write `Engine.time_scale`.

### 3. Camera ownership

`arena.gd` stops writing `_camera.offset` and deletes `_shake_trauma` /
`_add_trauma` / `SHAKE_*`. Juicee's `shake_camera` owns the offset. The arena
keeps camera follow (`_camera.global_position.lerp(...)`) and zoom changes.

### 4. Transient VFX move to Juicee; decals stay

- `BattleVfx.spawn_explosion`, `spawn_spark`, `_spawn_flash`, `_new_particles`
  are deleted; the call sites use `Feel.kill(...)` / `Feel.hit(...)`.
- Bullet-hole decals and tank tracks remain in a decals-only module
  (`battle_decals.gd`, or `battle_vfx.gd` reduced to decals) because they are
  persistent marks, not transient juice.
- Arena's custom-drawn parry ring is migrated in FEEL-06 (not Sprint-01); until
  then it stays as a distinct gold ring.

### 5. Damage and Duang routing

- `DamageableComponent2D._apply_hitstop` keeps its 50ms merge window and local
  `hitstop_started` signal, but calls `Feel.slow(...)` instead of
  `HitStopManager.request_hitstop(...)`. Laser exemption unchanged.
- `DuangParryComponent` calls `Feel.freeze(...)` instead of
  `HitStopManager.request_hitstop(FULL_FREEZE, ...)`.
- `CombatEventBus.add_hitstop_triggering(batch_id)` is unchanged (frame-scoped
  VFX join flag).

### 6. Data-driven values

A new `FeelConfig` (`BaseConfig`, key `feel`) holds the knobs: recoil distance,
return duration, muzzle particle count, hit-stop ms, shake intensities, spark
count, explosion dust, rumble strength. Defaults match the values already
validated by the vertical slice. No feel number is hardcoded at a call site.

### 7. Accessibility

Juicee's `Juicee.accessibility` flags (`reduced_motion`, `no_flash`,
`no_screenshake`) are respected from day one. The M5 settings UI wires them to
player-facing options (FEEL-06).

### 8. Scope discipline

Only the effects needed by Sprint-01 are used (~10 of 117). No blanket
enablement, no graph-editor authoring in this sprint. `Juicee.warmup()` may be
called once at startup if shader compilation hitches.

## Alternatives Considered

### A. Keep native and add Juicee side-by-side

Rejected. Two camera-offset writers and two `Engine.time_scale` writers are the
exact conflict Juicee exists to solve; it would also violate ADR-0014's
"exactly one writer" rule.

### B. Call Juicee directly from gameplay, no `Feel`

Rejected. Loses tier arbitration (a Duang freeze interrupted by an explosion
slow), the deterministic test seam, and the data-driven config lookup. The
adapter is wiring, not effect implementation.

### C. JuiceePlayer sequences only (Inspector/graph)

Deferred. It gives designer-friendly live tuning, but adds scene authoring and
is harder to unit-test. The one-line API is faster for Sprint-01; migrating the
three chains to `JuiceePlayer` is a later option, not a requirement.

## Consequences

### Positive

- One owner for shake, time, flashes, particles, and haptics.
- No camera/time race; no duplicated effect code.
- Presets and 117 effects available for later content (M3/M4/M5).
- Gamepad rumble and accessibility for free.

### Negative

- Third-party dependency (MIT, vendored). Updates overwrite `addons/juicee/`;
  custom effects must live outside it (`juicee/effect_folders`).
- `hit_stop` is global `Engine.time_scale`; there is no per-entity hit-stop.
  Use short durations (35–60ms) or drop to spark+flash.
- Test churn: the 10 `hit_stop_manager_test.gd` cases are replaced by
  `feel_test.gd`; `duang_parry_component_test.gd` and `isolated_gut_test.gd`
  need adaptation.
- Juicee's overlap semantics are ref-counted nesting, not ADR-0014's
  suppression; `Feel` preserves the policy, but the engine-level timing is
  owned by Juicee.

### Neutral

- Decals and tracks remain native (persistent marks, not juice).
- The parry ring stays native until FEEL-06.

## Risks and Mitigations

| Risk | Probability | Impact | Mitigation |
|---|---|---|---|
| Juicee incompatible with 4.6.3 | Low | High | README states a 4.3/4.4/4.6/4.7 test sweep; FEEL-00 day-1 smoke (gun-fire shake) before any migration |
| Hit-stop makes sustained fire feel choppy | Medium | Medium | Start at 30–40ms; tune to 0 if needed; laser exempt; measure in the 10-min stop test |
| Two writers remain after migration | Medium | High | Structural grep for `Engine.time_scale` and `_camera.offset` in `src/`; CI/review gate |
| Duang freeze interrupted by explosion slow | Medium | High | `Feel` keeps the ADR-0014 tier policy (ignore weaker during stronger) |
| Test suite destabilized by real Juicee timers | Medium | Medium | `Feel._set_sink` asserts intent; Juicee's own tests cover engine behavior |
| Plugin update overwrites custom effects | Low | Medium | Keep custom effects in `juicee/effect_folders`, never in `addons/juicee/` |

## Migration Plan (FEEL-00)

1. Vendor `addons/juicee/` (MIT), enable the plugin, confirm the `Juicee`
   autoload exists.
2. Add `Feel` autoload after `Juicee`; add `FeelConfig` + `config/feel.tres` +
   manifest entry.
3. Remove the `HitStopManager` autoload and `src/core/hit_stop_manager.gd`;
   route `DamageableComponent2D` and `DuangParryComponent` through `Feel`.
4. Remove arena trauma (`_shake_trauma`, `_add_trauma`, `SHAKE_*`) and the
   `_camera.offset` write; keep camera follow/zoom.
5. Split `battle_vfx.gd`: delete transient methods; keep decals/tracks.
6. Replace `hit_stop_manager_test.gd` with `feel_test.gd`; adapt
   `duang_parry_component_test.gd` and `isolated_gut_test.gd`.
7. Smoke: fire the main gun once; visible shake. Run the full GUT suite.
8. Then FEEL-01/02/03 wire the three chain stages one at a time.

**Rollback**: branch `wip/sprint-01-feel`, tag `pre-juicee`; if the stop test
fails or Juicee is unusable, revert the branch and keep the native systems.

## Validation Criteria

- [ ] `Juicee` autoload present; `Feel` is the only `src/` caller for shake /
  hit-stop / transient particles.
- [ ] Structural check: no `src/` script other than `Feel` writes
  `Engine.time_scale` or `_camera.offset`.
- [ ] FEEL-01: fire produces recoil + muzzle burst + small shake, values from
  `FeelConfig`.
- [ ] FEEL-02: solid hit produces spark + flash + 35–60ms hit-stop + small
  shake; laser exempt.
- [ ] FEEL-03: kill / barrel / tank death produce explosion + shake + hit-stop.
- [ ] FEEL-04: knobs changeable while the game runs (F1 panel or Remote
  Inspector).
- [ ] FEEL-05: gamepad rumble differentiates fire / hit / kill.
- [ ] Full GUT suite green with the replaced tests; 10-min stop test passes.
- [ ] Accessibility flags respected (reduced motion / no flash / no shake).

## ADR Dependencies

- **Supersedes**: ADR-0014 (HitStopManager as sole `time_scale` writer).
- **Depends on**: ADR-0012 (Duang), ADR-0013 (explosion contract),
  ADR-0020 (star-shell blast) — all still route hit-stop through the same
  policy, now via `Feel`.
- **Enables**: FEEL-01/02/03/05; M3/M4/M5 content feedback; M5 accessibility
  settings.

## Engine Compatibility

| Field | Value |
|---|---|
| Engine | Godot 4.6.3-stable |
| Domain | Core (autoload, global time-scale, camera offset, CanvasItem modulate) |
| Knowledge Risk | LOW–MEDIUM — Juicee README states a 4.3/4.4/4.6/4.7 test sweep; `Engine.time_scale`, `Camera2D.offset`, `CanvasItem.modulate` are stable 4.x APIs |
| Post-cutoff APIs | None introduced by this ADR; Juicee uses `SceneTree.create_timer(..., ignore_time_scale)` internally (ADR-0014's spike already validated the concept) |
| Verification Required | FEEL-00 day-1 smoke: enable the plugin on 4.6.3, fire once, see shake; confirm `Engine.time_scale` returns to 1.0 after a hit-stop; confirm audio keeps playing during the freeze |

## GDD Requirements Addressed

| GDD Document | System | Requirement | How This ADR Satisfies It |
|---|---|---|---|
| `design/gdd/game-concept.md` | Core fantasy / MDA | Sensation is priority 1: "爆炸、震屏、金属反冲、碎片、炮火、击退、音效反馈" | Fire/hit/kill feedback wired through Juicee in Sprint-01 |
| `design/gdd/game-concept.md` | Core mechanics | #4 连锁爆炸与战场反馈: "爆炸物、击退、碎片、焦痕和二次爆炸形成即时奖励" | Explosion presets + shake + hit-stop via `Feel.kill` |
| `design/gdd/explosions.md` | Explosions (#5) | Core Rule 12 — global 0.8×/60ms, laser exempt | `Feel.slow(GLOBAL_SLOW)` + laser exemption retained |
| `design/gdd/armor-counter-duang.md` | Duang (#4) | FORCE_FULL_STOP 85ms full freeze | `Feel.freeze(FULL_FREEZE)` + tier arbitration |
| `design/gdd/damage-resolution.md` | Damage Resolution (#12) | CR-3 step 9 hit-stop | `DamageableComponent2D` routes through `Feel`; local signal retained |
| `design/gdd/powerups.md` | Powerups (#6/#14) | Shell blast hit-stop via the EXPLOSION path | Unchanged: EXPLOSION → `Feel.slow` |

## Related

- ADR-0014 — superseded (tier semantics retained by `Feel`)
- ADR-0012 — Duang routes through `Feel.freeze`
- ADR-0013 — explosion contract; `hitstop_triggering` unchanged
- ADR-0020 — star-shell blast; EXPLOSION hit-stop unchanged
- `production/sprints/sprint-01.md` — execution plan
