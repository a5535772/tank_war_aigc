# ADR-0015: Level Progression — Data-Driven Campaign & Run Index

## Status

**Proposed** (2026-08-24 — M1 level skeleton. Freezes the cross-scene contract
for advancing through an ordered level list: which node owns the run index, how
a level reaches the Arena, and how clearing/advancing reloads the scene.)

## Date

2026-08-24

## Context

The vertical slice hardcoded three waves inside `arena.gd` (`_build_waves()`)
and had no concept of "next level": clearing the final wave showed a result
overlay and that was the whole run. M1 (#8 Level Progression, #17 Level Data)
requires the single Arena to play an ordered sequence of levels whose wave
composition and intro copy differ, with a clear beat between levels and a
chapter-complete result only on the final level. A world/level-select map is
explicitly OUT for the MVP (backlog), so progression is strictly linear.

Constraints from existing architecture:
- `WaveManager` already owns within-level wave scheduling and is unit-tested;
  it must not gain cross-level responsibility.
- `GameDirector` is the autoload owning coarse MENU↔PLAYING state and scene
  transitions; it already restores `Engine.time_scale` on transitions.
- All gameplay values must be data-driven, not hardcoded (#26).
- The progression rules (next/final/restart) must be unit-testable without a
  SceneTree reload (testing standards: logic separate from presentation).

## Decision

1. **Two pure data resources, authored as `.tres`:**
   - `LevelDefinition` (`src/gameplay/levels/level_definition.gd`): `level_id`,
     `display_name`, `subtitle`, `waves: Array[WaveDefinition]`,
     `barrel_cluster_on_final_wave: bool`.
   - `CampaignDefinition` (`.../campaign_definition.gd`): `campaign_id`,
     `display_name`, `levels: Array[LevelDefinition]`.
   - M1 campaign `config/levels/campaign_ch1.tres` lists three levels; waves
     live as `config/levels/waves/*.tres`.

2. **`RunProgression` (RefCounted, no Node dependency)** owns the level index:
   `start(campaign)`, `advance()`, `can_advance()`, `is_final_level()`,
   `restart_run()`, `get_current_index()/get_current_level()`. It is
   scene-free and fully unit-tested (`tests/unit/levels/run_progression_test.gd`,
   7 tests). `advance()` is a no-op on the final level; `start()` rejects an
   empty campaign.

3. **`GameDirector` wraps `RunProgression` with scene transitions.** It holds
   the campaign and a `RunProgression`, exposes `get_current_level()`,
   `get_current_level_index()`, `get_total_levels()`, `is_current_level_final()`,
   and `advance_to_next_level()`. `start_game()` starts the run at level 0 and
   changes scene to the Arena; `advance_to_next_level()` calls
   `RunProgression.advance()` then `reload_current_scene()`. It restores
   `Engine.time_scale = 1.0` on every transition (inherited behavior).

4. **The Arena reads its level in `_ready()` via
   `GameDirector.get_current_level()`** and feeds `level.waves` to the existing
   `WaveManager` (the hardcoded `_build_waves()` is removed). On the first wave
   it shows a level-intro banner (name + subtitle, with `x/total`); subsequent
   waves use the per-wave `preview_hint`. The barrel-cluster climax spawns only
   on the final wave when `barrel_cluster_on_final_wave` is true.

5. **Clear / lose handling:** when the Arena clears the last wave it calls
   `_begin_end(true)`. If `GameDirector.is_current_level_final()` is false, after
   the "AREA CLEARED" beat it calls `GameDirector.advance_to_next_level()`
   (which reloads into the next level). On the final level it shows the
   "CHAPTER COMPLETE" result overlay instead. A loss shows "YOU DIED"; `R`
   calls `restart_arena()`, which reloads the **current** level (index
   unchanged). `Esc` returns to the menu.

6. **M1 scope: shared arena geometry.** All three levels reuse the same arena
   scene and Marker2D spawn points; per-level differences are wave composition,
   intro copy, and the barrel-cluster toggle. Distinct TileMap terrain /
   authored layouts are deferred to a later #17 pass.

## Consequences

- Adding/reordering/balancing a level is editing `.tres` files — no code change,
  satisfying data-driven (#26).
- The run index is centralized in `GameDirector`; no other node may hold a
  competing "current level" notion. The Arena is stateless about which level it
  is (it asks the director each load), so a scene reload is the only mechanism
  needed to switch levels.
- `GameDirector.advance_to_next_level()` must only be called from PLAYING; it
  guards on `state` and `can_advance()`. In a real run the Arena is the current
  scene, so `reload_current_scene()` is valid; headless/smoke harnesses that add
  the Arena as a child (not as current scene) must drive `RunProgression`
  directly rather than through the reload path.
- The linear model intentionally excludes a level-select map. When the
  post-MVP map lands, `RunProgression` is the seam to replace/extend (e.g.
  allow an arbitrary start index); the GameDirector↔Arena contract stays.
- Failure retries the current level only — there is no per-run permadeath or
  whole-chapter restart in M1.

## ADR Dependencies

- Builds on the existing `WaveManager` / `WaveDefinition` (vertical slice) and
  `GameDirector` autoload (minimal playable level).
- Independent of, but consumed by: M2 power-up system (drops per level), M3
  enemy behavior blocks (enemies introduced per level via `LevelDefinition`),
  M4 Boss (a boss level becomes a `LevelDefinition`, likely with a distinct
  scene — the Arena's "read level from director" pattern extends to that).
- No collision with ADR-0013 (explosions) / ADR-0014 (hit-stop): the only shared
  concern is that transitions restore `Engine.time_scale`, already guaranteed.

## Engine Compatibility

| Field | Value |
|-------|-------|
| **Engine** | Godot 4.6.3-stable (pinned) |
| **Domain** | Game flow / scene transitions / data resources |
| **Knowledge Risk** | LOW — uses pre-4.0 Resource, `SceneTree.change_scene_to_file/reload_current_scene`, and autoloads; no post-cutoff API. |
| **Post-Cutoff APIs Used** | None novel. `Resource` @export arrays of custom Resources (`Array[WaveDefinition]`, `Array[LevelDefinition]`) authored in `.tres`. |
| **Verification Required** | GUT 197/197 (includes 7 new `RunProgression` tests); headless smoke confirmed Arena loads level 1 (2 waves), and progression advances 1-1→1-2→1-3 with a no-op at the final level. Real playthrough of all 3 levels (enter→clear each→chapter complete, plus lose+R on a mid level) remains the playable verification. |

## GDD Requirements Addressed

- #8 Level Progression (MVP): ordered levels, clear conditions, inter-level
  transition/banner.
- #17 Level Data (MVP): data-driven level/wave configuration via resources.
- mvp-plan.md M1 ("关卡骨架") and backlog.md M1 entries. First level uses the
  baseline enemy config (`enemy_tank.tres` move_speed=180 / detection_range=600,
  static `turret_enemy.tres`, no anti-kite behavior); anti-kite blocks are
  deferred to M3 per the production plan.
