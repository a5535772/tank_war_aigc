# ADR-0016: Power-up Drop Pipeline — Bus Subscriptions, Decision/Placement Split

## Status

**Proposed** (2026-08-31 — M2 story 4, #14 drop sources. Freezes how drop
DECISIONS reach the `PowerupDirector` and how the Arena turns a decision into a
physical `Pickup` node: subscriptions, signal contract, ownership boundaries,
and the wave-clear placement algorithm.)

## Date

2026-08-31

## Context

`PowerupDirector` is the autoload owning star levels, the freeze clock, and drop
rolls (ADR per GDD `design/gdd/powerups.md`, rules 17-19). M2 story 3 shipped the
`Pickup` entity (area, lifetime, pickup, alive cap) with no drop source. Story 4
connects the three sources: enemy deaths, barrel explosions (per-chain cap), and
the guaranteed wave-clear drop (with `wave_drop_overrides` forcing kinds at
scripted campaign moments: (1,1)=STAR, (3,2)=AIRSTRIKE).

The GDD sketched a NEW Arena signal `enemy_killed(pos, is_elite, feedback_profile)`
that the Director would subscribe to. Inspecting the running code showed this
duplicates an existing contract: `CombatEventBus.combat_entity_died` already
emits a `DamageEvent` carrying `is_player_target`, `is_killing_blow`,
`feedback_profile` (0 normal / 4 laser / 5 airstrike), `hit_position`, and
`target_id`. A second kill signal would carry a subset of the same fields on a
parallel path, with two places to update whenever damage data changes.

Two ownership constraints shaped the design:

- The Director is an **autoload with no arena geometry** — it cannot know wall
  positions, the player tank's world position, or own scene nodes that must die
  with the Arena.
- The Arena owns the physics space, the `Pickup` nodes (story 3: freed with the
  scene, tracked by the Director's alive list), and the WaveManager relay.
- All gameplay values stay data-driven in `PickupConfig` (`config/pickups.tres`).

## Decision

### 1. No new Arena kill signal — the Director subscribes to the bus directly

`PowerupDirector._ready()` connects (idempotent `_connect_once`):

- `CombatEventBus.combat_entity_died(DamageEvent)` → `_on_combat_entity_died`:
  - `is_player_target` routes to `notify_player_died()` (star penalty, rule 10) —
    player deaths never produce pickups;
  - non-killing-blow damage is ignored;
  - `feedback_profile == FEEDBACK_PROFILE_AIRSTRIKE (5)` never rolls a drop
    (rule 15 — kills the airstrike → loot → airstrike positive loop);
  - otherwise Bernoulli roll against `drop_chance_normal_enemy` (5%).
- `CombatEventBus.explosion_detonated(ExplosionEvent)` → `_on_explosion_detonated`:
  per-`action_id` chain counting in `_chain_drops`; a chain may produce at most
  `max_drops_per_chain` (2) drops; **failed rolls do not consume the budget**
  (only a successful drop increments the counter).
- `CombatEventBus.player_lifecycle_changed(player_id, state)` with
  state `LIFECYCLE_RESPAWNED (3)` → `notify_player_respawned()` (re-arms the
  death-penalty latch).

`is_elite` does not exist on `DamageEvent` (enemy interface ADR is M3 work);
the elite branch is an explicit **M3 seam** hardcoded `false` with a comment,
so `drop_chance_elite` (1.0) is dormant until the flag lands.

### 2. Decide vs place: one signal across the boundary

The Director only DECIDES. It emits:

```gdscript
signal pickup_spawn_requested(kind: int, position: Vector2, is_wave_clear: bool)
```

- Enemy/barrel drops carry the event position (`hit_position`, else the dead
  node's `global_position` via `instance_from_id(target_id)`; barrel events
  carry their detonation position).
- Wave drops carry `Vector2.ZERO` as a sentinel — "placement is the Arena's
  job" — with `is_wave_clear = true`.

The Arena subscribes and **instantiates/owns the `Pickup`** (`pickup.tscn`,
added as an Arena child so scene reload frees it; the entity self-registers
with the Director's alive list on `_ready` per story 3).

### 3. Wave-clear relay and 1-based override keys

`WaveManager.wave_completed(wave_index)` already exists (M1); the Arena now
connects it and relays:

```gdscript
PowerupDirector.on_wave_cleared(GameDirector.get_current_level_index(), wave_index)
```

Both indices are 0-based engine-side; the GDD/`wave_drop_overrides` keys are
human-facing **1-based** campaign numbering (`Vector2i(1,1)` = first level,
first wave). The conversion (`+1` on both axes) happens inside
`on_wave_cleared`, keeping the 0-based contract everywhere else. A wave clear
ALWAYS produces exactly one drop: an override match skips the weight roll,
otherwise the normal weight table decides.

### 4. Placement: `PickupSpawnPlanner` (stateless, tested with real physics)

A new `RefCounted` helper `src/gameplay/powerups/pickup_spawn_planner.gd`
(`class_name PickupSpawnPlanner`) keeps placement logic unit-testable without
booting the whole Arena:

- `sample_wave_position(center, radius, clear_px, player_pos, space_state, rng)`:
  up to 12 rejection-sampled candidates uniform in a center disk
  (`angle = randf()*TAU`, `dist = radius*sqrt(randf())`); a candidate passes
  when it is ≥ `pickup_spawn_clear_px` (200) from the player AND a 2D point
  query (`intersect_point(params, 16)` — Godot 4.6 signature: position lives
  on `PhysicsPointQueryParameters2D`) finds no static geometry. After 12
  failures the exact arena center is returned (level geometry guarantees a
  walkable center — edge case 8).
- `nudge_off_pickups(pos, existing, rng)`: drops landing within 28px of an
  existing pickup roll a 30px random offset instead of merging (rule 19);
  applies to ALL drop paths.
- **Collision-layer debt:** walls and enemies currently SHARE layer value
  `0x4` (the documented 0x4 magic-mask tech debt). The point query masks `0x4`
  but treats the known ACTOR groups (`enemy`/`player`/`pickups`) as
  non-blocking; only static geometry rejects. Barrels have no collision shape
  and never appear. This mask moves when the collision-layer ADR lands.

New config knob: `PickupConfig.wave_spawn_center_radius_px` (default 300;
validated `> 0` and `>= pickup_spawn_clear_px`, otherwise no candidate could
ever pass and every wave drop would fall back to the exact center).

## Consequences

- One kill contract (`CombatEventBus`) remains authoritative; adding drop-relevant
  enemy data later (e.g. the M3 elite flag) is a `DamageEvent` change with no
  parallel signal to update.
- The Director stays geometry-free and scene-free — all its behavior is unit
  tested with scripted RNG/stubs; the Arena stays the single owner of battle
  scene nodes (matches the story 3 ownership rule and the A.7 reset path where
  the Director frees the "pickups" group on return-to-menu).
- Final-wave clears also spawn a pickup; it lives through the ~1.3s result beat
  and is freed by the scene reload (harmless; keeps the "every cleared wave
  drops" rule literal).
- Test evidence: `drop_director_test.gd` (13 unit — chances, chain cap,
  overrides, airstrike filter, player-death routing), `pickup_spawn_planner_test.gd`
  (7 integration against real 2D physics — disk/clear/walls/actors/fallback/
  stacking), plus 2 new `PickupConfig` validation tests. Full suite: 279/279
  green (2026-08-31). Scene glue (Arena connect/instantiate) is verified by
  static signature matching and the story-4 manual playtest checklist (wave
  drops appear mid-field, enemy/barrel drops appear at the death/blast point,
  pickups are collectible and expire normally).
