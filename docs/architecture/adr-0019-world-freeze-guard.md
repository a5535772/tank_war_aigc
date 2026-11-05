# ADR-0019: World Freeze — Enemy & Enemy-Bullet Guard

## Status

**Proposed** (2026-11-05 — M2 story 7, #6 FREEZE pickup. Freezes how the
freeze CLOCK's effect reaches enemies and enemy bullets.)

## Date

2026-11-05

## Context

GDD `design/gdd/powerups.md` rule 16 defines the FREEZE pickup as freezing all
enemies and enemy bullets for `freeze_duration_sec` (5s) while:

- the player keeps fighting normally,
- barrels (the "explosives" group) are **not** frozen and stay detonatable,
- frozen enemy bullets **hover harmlessly**,
- re-picking FREEZE **resets** the timer to full.

The freeze **clock already existed** before this story (PowerupDirector's
delta-accumulator, F-4, built in story 1): `is_world_frozen()`, the
`freeze_started`/`freeze_ended` signals, and the `test_set_time_msec`/
`test_advance_time` seams — all unit-tested (AC-13 clock half). What the game
lacked was the *effect*: enemies and enemy bullets never consulted the clock,
so collecting FREEZE changed nothing in the arena.

Two constraints were already discovered during GDD review and are recorded in
`powerups.md`:

- `_physics_process` early-return is **not enough** to stop an enemy bullet
  from dealing damage: a frozen round is stationary, but its `Area2D` still
  emits `body_entered` when the player steps onto it, so the damage entry must
  be guarded *separately*.
- Enemies are **duck-typed with no common base class**: `RedTurret`
  (StaticBody2D), `EnemyTank` (CharacterBody2D), `Bomber` (CharacterBody2D),
  all joined to the "enemy" group.

## Decision

### 1. Freeze guard in the three enemies

Each enemy script adds a one-line guard at the top of `_physics_process`,
immediately after the existing `_dead`/`_config` guard:

```gdscript
if PowerupDirector.is_world_frozen():
    return
```

This halts aiming, firing, patrol/chase, and — for EnemyTank/Bomber —
`move_and_slide()`, so a frozen bomber cannot ram the player.

### 2. Freeze guard in the bullet, enemy rounds only

`instigator_player_id < 0` marks an enemy (non-player) round. Two guarded sites:

- `_physics_process`: early returns for enemy rounds → the round neither moves
  nor decrements `lifetime` (frozen rounds hover and do not despawn).
- `_try_hit`: early returns for enemy rounds before the faction check → a frozen
  enemy round is harmless even if the player walks onto its stopped body.

Player rounds (`>= 0`) and reflected Duang rounds are therefore unaffected.

### 3. Barrels are exempt by construction

`ExplosiveComponent` lives in the "explosives" group (never "enemy") and never
reads `is_world_frozen()`. No change — barrels keep their fuse/chain and stay
detonatable during a freeze.

### 4. Re-pickup is already correct

`_apply_freeze()` overwrites the clock to full duration on every FREEZE pickup
(`_frozen_remaining_ms = freeze_duration_sec * 1000`), which *is* the reset
semantic — confirmed by `test_freeze_repickup_resets_clock_to_full_duration`.

The guard reads the `PowerupDirector` autoload by name — the same pattern
`main_weapon.gd`, `laser_weapon_component.gd`, and `resources.gd` already use for
star-multiplier lookup. No new config value, no new signal wiring.

## Consequences

- Freeze is a **gameplay state, not a hit-stop**: it does not touch
  `Engine.time_scale` (which stays HitStopManager's sole write per ADR-0014).
  The player, the freeze clock, and barrels all keep ticking in real time; only
  enemies and enemy bullets halt.
- Enemy behavior is now coupled to `PowerupDirector.is_world_frozen()` through
  three identical one-line checks. Collapsing these into a shared helper belongs
  to a future "common enemy interface" refactor — explicitly **deferred to M3**
  (same gesture as the `is_elite` seam in ADR-0018), and not done here.
- Enemy-bullet lifetime now pauses during a freeze (the early return skips the
  decrement) — this matches the "frozen bullet hovers, doesn't despawn" intent.
- The autoload read makes these systems less pure for isolated unit tests:
  tests set/clear freeze via `PowerupDirector.test_set_time_msec()` and thaw in
  `after_each()` so a frozen state can never leak between test files.

## ADR Dependencies

- **ADR-0014** (HitStopManager sole writer of `Engine.time_scale`) — freeze is
  deliberately *not* a time_scale hit-stop; the two systems do not interact.
- GDD `design/gdd/powerups.md` rule 16, AC-13/14/15/16.
- Deferred follow-on: the "common enemy interface" (#10) that would replace
  the three duplicated guards — tracked under M3.

## Engine Compatibility

- No new engine API. The guard reads a boolean on an autoload from
  `_physics_process` and from a physics signal handler (`body_entered`).
- The two-site bullet guard is an engine behavior note: `Area2D.body_entered`
  fires independently of whether the area's own `_physics_process` moves it, so
  the damage entry must be its own gate (already proven in `powerups.md` review).
- Godot 4.6: `_physics_process` early-return is an established pattern in this
  codebase (M1/M2).

## GDD Requirements Addressed

| Rule / AC | Requirement | How this ADR satisfies it |
|-----------|-------------|---------------------------|
| rule 16 | enemies freeze for the full duration | `_physics_process` guard in the 3 enemy scripts |
| rule 16 | enemy bullets frozen + harmless | `bullet.gd` `_physics_process` + `_try_hit` guards |
| rule 16 | barrels not frozen, still detonatable | no change to `ExplosiveComponent` |
| rule 16 | re-pickup resets the timer | `_apply_freeze` overwrite (already tested) |
| AC-13 | clock starts/stops deterministically | existing story-1 tests |
| AC-14/15/16 | enemies/bullets halt, barrels exempt | 6 new tests below |

Test evidence: 6 new tests (turret frozen suppresses fire; tank frozen skips
behaviour; bomber frozen does not charge; enemy bullet frozen does not move /
does not damage; player bullet still flies). Full suite 308/308, 862 asserts,
warnings back to baseline 3, 2026-11-05.