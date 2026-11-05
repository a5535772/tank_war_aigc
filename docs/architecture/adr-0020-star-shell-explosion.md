# ADR-0020: Star-Shell Mini-Blast — Virtual Explosion Reusing #5 & #12

## Status

**Proposed** (2026-11-05 — M2 story 8, #6 STAR pickup. Adds the F-2 mini-blast
to the Lv2+ main-gun round.)

## Date

2026-11-05

## Context

GDD `design/gdd/powerups.md` rule F-2 gives Lv2+ star-level main-gun rounds a
mini-blast on hit: a ~70px radial burst that damages nearby enemies (other than
the directly-hit target) through #12's F-7 falloff, and ignites barrels only
within an inner `0.5r = 35px` radius. AC-7 spells out the full acceptance
scenario.

The blast shares traits with barrels (#5) but is **not** one:

- no fuse / wind-up (instant on hit),
- no chain graph (it does not hop barrel-to-barrel),
- no `ExplosionConfig` or base damage of its own — `shell_damage` is the firing
  bullet's effective damage (F-2),
- it must **exclude** the directly-hit entity (the single-shot double-dip F-2
  was written to kill),
- it must **not** publish `explosion_detonated` (a spurious event would count
  toward barrel-drop rolls and skew the story-4 drop budget),
- it ignites barrels under a **different** radius (35px) than its damage
  radius (70px).

A literal `ExplosiveComponent` therefore can't express the shell.

## Decision

### 1. A dedicated virtual blast — `ExplosionSystem.apply_shell_explosion`

New public method on the explosion autoload:

```gdscript
apply_shell_explosion(position, base_damage, radius, instigator, source,
    action_id, exclude_target, barrel_trigger_radius)
```

which:

- walks the `"damageable"` group within `radius`, **skipping** `exclude_target`,
  and delegates every hit to `DamageableComponent2D.take_damage(EXPLOSION, dist,
  radius)` — #12 owns F-7 (inner `0.8r` full, linear outer ring, boundary
  epsilon), so the shell reuses it verbatim rather than reimplementing it;
- walks the `"explosives"` group, **duck-typing** `has_method("trigger_explosion")`
  (the same gesture as `arena._update_barrel_bullet_collision`), and ignites any
  node within `barrel_trigger_radius` with `trigger_explosion(instigator,
  barrel_position)` — the `action_id = -1` default, so each ignited barrel rolls
  its own #5 chain and drop budget;
- does **not** publish `explosion_detonated`.

### 2. Bullet-side gate — `_maybe_trigger_shell_explosion(exclude)`

Three early-return gates, all required: player-owned (`instigator_player_id >= 0`),
not reflected (`_is_reflected` — a Duang parry is not the firer's own shell
shot), and `PowerupDirector.get_star_level() >= 2` (F-2). It is invoked from
**both** damage entries so the shell also bursts on a wall hit:

- `_apply_damage(comp, entity_root)` → `exclude = entity_root` (direct-hit
  exclusion),
- `_try_hit` wall branch → `exclude = null` (no entity was hit; the blast still
  fires around the wall point, per F-2 "打墙也在墙点炸开,可伤墙后贴近目标").

### 3. Data-driven radii

Both radii read from `PickupConfig` (`star_shell_blast_radius`, `star_shell_barrel_trigger_radius`),
already exported, validated, and unit-tested since story 1. No new config field.

### 4. Friendly fire and hit-stop come free

Because the shell deals `EXPLOSION`, it flows through #12's same-player filter
(the firing player is untouched) and #8/#14's hit-stop merge (one 0.8x GLOBAL_SLOW
per frame, targets merged by `HitStopManager`).

## Consequences

- **One owner per behavior.** The shell reuses F-7 (via `take_damage`) and the
  barrel entry point (via `trigger_explosion`), so explosion math and barrel
  chain rules have no second copy to drift.
- **Hit-stop feel.** `EXPLOSION` damage requests GLOBAL_SLOW, so a shell hit slows
  the frame like any barrel blast. Accepted feel side effect (flagged in story).
- **Kills still drop.** A shell kill emits normal `combat_entity_died` carrying
  the bullet's `action_id`, so it can roll a normal-enemy drop and award Energy —
  consistent with any kill.
- **Independent chains.** Multiple barrels inside 35px detonate as separate
  chains (fresh `action_id` each), so `max_drops_per_chain` applies per barrel,
  not across the pocket.
- **No occlusion.** F-2 explicitly lets the shell catch targets just behind a
  wall the bullet struck; barrel chains remain occluded (#5). Deliberate
  divergence, not an oversight.
- **Attribution.** The shell blast reuses the bullet's `action_id` for kill
  credit, but is itself outside `_chain_order` (it is not a fusing barrel).

## ADR Dependencies

- **ADR-0013** (#5 explosion pipeline) — `trigger_explosion` / `ignite` reuse.
- **ADR-0008** / system #12 (`DamageableComponent2D`) — F-7 falloff + friendly fire.
- **ADR-0011/0014** (feedback profiles, HitStopManager) — `PROFILE_EXPLOSION` reuse.
- GDD `design/gdd/powerups.md` F-2, AC-7, tuning table
  `STAR_SHELL_BLAST_RADIUS` / `STAR_SHELL_BARREL_TRIGGER_RADIUS`.

## Engine Compatibility

- No new engine API. Group iteration (`get_nodes_in_group`) + Node methods, the
  same pattern as `arena._update_barrel_bullet_collision` and
  `ExplosionSystem._collect_hits`.
- Duck-typed `trigger_explosion` matches the existing arena call site and the
  frozen ADR-0013 signature (optional args carry the defaults).
- Godot 4.6: `get_nodes_in_group` returns a snapshot array, so mutating health
  mid-iteration is safe (no live group mutation).

## GDD Requirements Addressed

| Rule / AC | Requirement | How this ADR satisfies it |
|-----------|-------------|---------------------------|
| F-2 trigger | Lv2+ player round shells on hit | `_maybe_trigger_shell_explosion` star >= 2 gate |
| F-2 exclusion | direct-hit target eats DIRECT only | `exclude_target` skip in `apply_shell_explosion` |
| F-2 falloff | neighbors `d <= 70` take shell_damage × F-7 falloff | `take_damage(EXPLOSION, dist, radius)` |
| F-2 barrels | only `d <= 35` barrels ignite | `barrel_trigger_radius` (0.5r) loop |
| F-2 wall | shell also fires on a wall hit | `_try_hit` wall branch calls with `exclude = null` |
| F-2 friendly | firing player is untouched | #12 same-player filter (EXPLOSION path) |
| AC-7 (a)–(g) | full 60px/56px/70px/barrel/player scenario | 4 new integration tests |

Test evidence: 4 new integration tests (`tests/integration/powerups/star_shell_test.gd`
— 1 full AC-7 + Lv1 / reflected / enemy gates). Full suite 312/312, 887 asserts,
warnings back to baseline 3, 2026-11-05.