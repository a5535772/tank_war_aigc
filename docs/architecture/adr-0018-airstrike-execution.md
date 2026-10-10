# ADR-0018: Airstrike Pickup — Third Energy Tier & Decision/Execution Split

## Status

**Proposed** (2026-08-31 — M2 story 6, #6 AIRSTRIKE pickup. Freezes the
Resources third energy tier and how the Director's strike DECISION reaches
the scene tree that owns the player node.)

## Date

2026-08-31

## Context

GDD `design/gdd/powerups.md` rule 15 defines the AIRSTRIKE pickup as a
same-frame screen clear: every normal enemy is executed, elites/bosses take
a flat `airstrike_heavy_damage` (50, full factor), the "explosives" group is
never touched, the player is never a target, and kills grant energy on a
THIRD tier distinct from the two existing special cases:

- **Normal kills** (#13, Resources): base reward by context (RAM 30 /
  close-range 20 / weakpoint 20 / normal 10), combo multiplier, +5 chain
  bonus on shared batches, 30% assists.
- **Laser beam** (`feedback_profile == 4`): zero energy, zero combo, zero
  assist — early return in both `_grant_kill` and `_grant_damage`.
- **Airstrike** (`feedback_profile == 5`): a FLAT 10 (`energy_normal_kill_reward`)
  per executed enemy — no combo growth, no chain/close/weakpoint/RAM bonus,
  no assists (AC-10). The star ENERGY_GAIN multiplier DOES still apply
  (rule: "星级倍率照常").

The execution side has the same ownership shape ADR-0016 resolved for
drops: `PowerupDirector` is an autoload with no player-node reference and no
scene-tree ownership, but a strike needs the player entity as instigator
(for energy/drop attribution and knockback direction), the "enemy" group
traversal, and a shared `action_id` from the CombatEventBus.

## Decision

### 1. Resources third tier — early branch in `_grant_kill` / `_grant_damage`

New constant `Resources.AIRSTRIKE_FEEDBACK_PROFILE := 5` (mirrors
`LASER_BEAM_FEEDBACK_PROFILE := 4`). In `_grant_kill`, after the
instigator/player validation, a profile-5 branch pays exactly
`_config.energy_normal_kill_reward` through the single `_gain_energy()`
entry point (which applies the star multiplier), classifies the gain as
`EnergySource.NORMAL_KILL`, refreshes in-combat status, and returns BEFORE:
combo increment, `combo_updated` emission, base-source selection
(RAM/close/weakpoint), chain bonus, and assist distribution. `_grant_damage`
gains a profile-5 early return so elites surviving the heavy hit grant no
non-kill damage energy either.

This deliberately mirrors the laser structure (profile constant + early
return) rather than threading "is airstrike" flags through the combo/chain
math: the third tier is a flat reward, not a modifier on the existing
reward stack.

### 2. Execution: `AirstrikeExecutor` static RefCounted, Director signals

Following ADR-0016's decision/placement split:

- `PowerupDirector.apply_pickup(AIRSTRIKE)` emits **`airstrike_requested()`**
  — no scene traversal in the autoload.
- A new stateless `src/gameplay/powerups/airstrike_executor.gd`
  (`class_name AirstrikeExecutor extends RefCounted`, static methods — same
  purity as `PickupSpawnPlanner`: no autoload dependency, unit-testable
  without an Arena) exposes:

  ```gdscript
  static func execute(world: Node, instigator: Node2D, action_id: int,
          lethal_amount: float, heavy_damage: float,
          is_elite: Callable = Callable()) -> void
  ```

  It snapshots the "enemy" group (`duplicate()`, because `take_damage` can
  free nodes mid-iteration), resolves each entity's `DamageableComponent2D`
  with the same one-level-up walk as `Bullet._find_damageable`, skips
  dead/missing components, and applies ONE `take_damage` per enemy:
  EXPLOSION type, `feedback_profile = 5`, the shared `action_id`,
  `batch_id = -1`, point-blank zero distance/radius (full factor), radial
  knockback away from the instigator. Normal enemies receive
  `lethal_amount` (Arena passes `DamageConfig.max_damage_per_hit` = 999);
  entities for which the injected `is_elite` predicate returns true receive
  `heavy_damage` (50).
- The Arena owns the call: `_on_airstrike_requested()` allocates
  `CombatEventBus.allocate_action_id()` and invokes the executor with the
  player tank and config values.

### 3. Hard rules fall out of the traversal, not extra checks

- **Explosives never detonate from the strike**: the executor traverses
  ONLY the "enemy" group; "explosives" is never queried. Barrels can still
  chain if ordinary combat damage reaches them (AC-11 asserts zero
  `trigger_explosion` calls on an explosives-group dummy).
- **Player never harmed**: players are not in the "enemy" group.
- **Empty arena is a safe no-op** (AC-17): empty group → zero iterations.
- **One merged hit-stop**: every strike hit is EXPLOSION damage, so each
  `DamageableComponent2D` requests `HitStopManager` GLOBAL_SLOW (0.8×) via
  the existing tier-C path; the manager already merges same-frame requests
  (strongest tier wins, same tier takes max duration). N enemies produce one
  slow-motion beat with no extra code.
- **Drop filter and wave counting need no changes**: airstrike kills emit
  `combat_entity_died` with profile 5 (already filtered by the story-4 drop
  path) and flow through the normal death callbacks.

### 4. Elite predicate is an injected seam (M3)

No elites exist in the MVP. Production passes no `is_elite` Callable
(every enemy executed); tests inject a predicate to pin the heavy-hit
behavior now, so M3 elites only need to supply the predicate (e.g. a
group/method check on enemy entities).

## Consequences

- Energy accounting for special profiles is fully branch-shaped and
  exhaustive at the top of `_grant_kill`/`_grant_damage`: laser (0),
  airstrike (flat 10 × star), normal (full stack). A fourth special profile
  gets its own branch rather than flags.
- The executor's profile constant (5) is duplicated with the Resources and
  Director constants to keep the executor autoload-free; the three sites
  are cross-referenced in comments.
- VFX/audio presentation of the strike (screen banner, incoming whistle,
  per-enemy explosion sounds) is NOT part of this story — the damage events
  drive existing explosion feedback; dedicated staging lands with HUD/VFX
  polish (#23).
- Scene-tree glue (Arena handler) is covered by the manual playtest
  checklist like story 4/5; executor logic itself is fully integration-tested
  with real `DamageableComponent2D` entities.

## ADR Dependencies

- **ADR-0016** (drop pipeline decision/placement split) — same Director
  decides / Arena-owns-nodes pattern; same stateless-RefCounted executor
  shape as `PickupSpawnPlanner`.
- **ADR-0014** (HitStopManager sole writer of `Engine.time_scale`) — the
  strike's hit-stop rides the existing EXPLOSION request path.
- GDD `design/gdd/powerups.md` rule 15, AC-10/11/12/17.

## Engine Compatibility

- `SceneTree.get_nodes_in_group()` snapshot via `Array.duplicate()` before
  mutating iteration (entities freed by `take_damage`) — standard Godot 4.x.
- No new engine API; damage path uses the verified 4.6 `take_damage`
  15-parameter signature.

## GDD Requirements Addressed

- Rule 15 (airstrike): same-frame execution, shared action_id, profile 5,
  elites take 50, explosives untouched, player untouched, empty-arena no-op,
  flat 10 energy per kill with star multiplier, no combo/chain/assist.
- AC-10 (executions lethal, EXPLOSION, profile 5, shared action, elites
  survive 50), AC-11 (explosives zero triggers, player HP unchanged),
  AC-12 (profile-5 kills never drop — implemented in story 4, verified by
  the drop tests), AC-17 (empty arena safe), AC-29 (one merged hit-stop —
  via HitStopManager same-frame merge).
- Test evidence: 5 new Resources unit tests (flat 10 each / no combo signal /
  context-flags ignored / batch no chain bonus / star scaling / heavy-hit
  survivors zero energy), 4 new integration tests (real components:
  3-enemy execution with event assertions, elite heavy-hit survives,
  explosives+player untouched, empty no-op), 1 new Director unit test
  (`airstrike_requested`). Full suite 302/302 green, 2026-08-31.
