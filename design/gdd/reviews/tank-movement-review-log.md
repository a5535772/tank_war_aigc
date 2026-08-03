# Review Log — Tank Movement (#1)

## Review — 2026-07-13 — Verdict: NEEDS REVISION → REVISED

Scope signal: L
Specialists: game-designer, systems-designer, qa-lead, godot-specialist, gameplay-programmer, performance-analyst (6 specialists), creative-director synthesis by lead
Blocking items: 15 | Recommended: 16 | Nice-to-have: 11
Prior verdict: N/A (first review)

### Key Findings → Resolution

| # | Finding | Source | Resolution |
|---|---|---|---|
| B-1 | Dash triggers on RELEASE = 180ms input lag | gameplay-programmer B-01 | **Changed to press-trigger + hold-cancels-to-drift**: dash fires immediately on press; holding >180ms with turn cancels dash into handbrake drift. Eliminates lag. |
| B-2 | Facing = velocity makes drift-sharpshooter fantasy mathematically impossible | game-designer B-3, systems-designer B-6 | **Changed to facing = move_input direction**: facing rotates toward input; lateral velocity independent; drift is player-controlled oversteer not passive physics. EC16 (Idle facing persistence) is now the correct behavior. |
| B-3 | Godot API: `v` vs `self.velocity`, no collision callback, tunneling | godot-specialist B-1/B-2/B-3 | Use `self.velocity`; set `physics_material_override.friction=0`; iterate `get_slide_collision_count()` post-move; collider ≥32px, wall ≥8px; 3 substeps during dash + optional Area2D hitbox; `dash_speed` hard-capped at 2.0×max_speed. |
| B-4 | Friction model inconsistent (linear Euler vs pow for lateral); friction >60/s snaps to zero | systems-designer B-1 | Unified to exponential `pow(decay, dt*60)` for all decay rates; documented as 60FPS-calibrated; continuous `exp(-k*dt)` acceptable substitute. |
| B-5 | Division by zero in drift_intensity when speed=0 (NaN risk) | systems-designer B-4 | Added EPSILON guard: `drift_intensity = lateral_speed / max(speed, EPSILON)`. |
| B-6 | Backward dash not blocked in formula §4.6 (contradicts EC12) | systems-designer B-2 | Added `dot(v,facing) > 0` (or speed < min_dash_speed for standstill) to dash trigger condition. |
| B-7 | "预备漂移" undefined state; Knockback never entered by movement system; collision push one-way; Stun→Idle ignores remaining force; velocity clamp catches external forces; dash_external_force_mult missing from formula; mass clamp missing | systems-designer B-3/B-5/R-1/R-4/R-5 | Added non-state booleans (dash_ram_held etc.); Knockback auto-enters when `triggers_knockback=true and force ≥ threshold`; push is two-phase (pass 2 post-move, applied next frame, both bodies); Stun exits to Knockback if external_force_timer > 0; clamp only applies to input-driven forward component; dash force mult formula added to §4.7; mass Config-clamped to [0.5, 3.0]. |
| B-8 | AC-Dash-07 "≤60°" contradicts default params (~13° max); 7 ACs untestable (subjective/missing threshold/wrong target) | qa-lead B-01~B-07 | AC-Dash-07 corrected to ≤15°; all 7 ACs rewritten with objective thresholds and correct test targets (e.g., "health unchanged" not "take_damage not called"). |
| B-9 | 9 missing edge-case ACs (multi-enemy dash, external force direction preservation, backward drift, overspeed decay, pre-drift dash trigger, rapid-tap protection, zero-input no-facerot, wall scrape, idle facing) | qa-lead R-01~R-09 | Added AC-Dash-03 (de-dup), AC-Dash-12 (force doesn't rotate dash), AC-Drift-04 (drift NaN), AC-Phys-04 (overspeed decay), AC-Dash-10 (standstill dash), AC-Dash-11 (hold-cancel drift), AC-Frust-03 (wall scrape no stun), AC-Frust-04 (rapid-tap), AC-API-01/02 (robustness) — ACs now total 44 blocking tests. |
| B-10 | Dash instant velocity jump, linear decay, stun instant exit — no ease | gameplay-programmer B-02/B-03/B-04 | Added 2-3 frame ease-in at dash start; smoothstep ease-out to MAX_SPEED; stun retains 50% control + momentum preserved (not zeroed); stun_friction_mult=1.5 (was effectively ~3-4). |
| B-11 | Hold threshold crossover lacks feedback | gameplay-programmer B-05 | Specified VFX/SFX feedback at threshold crossing (brake sound + chassis dip); threshold itself is accessibility Config (100-300ms). |
| B-12 | Wall stun 0.2s too punitive for aggressive play | game-designer B-4, gameplay-programmer R-04 | Reduced to 0.08s (5 frames); added WALL_BOUNCE_FACTOR=0.4 (was 0.25) so tank ricochets not sticks; 0.07s hit-stop on wall impact sells the hit without long helplessness. |
| B-13 | Stun zero-control too harsh; kills 掌控感 | game-designer B-5 | Stun: move input 50% effective, momentum preserved, friction 1.5× normal. Control returns partially immediately. |
| B-14 | Idle friction 12/s stops tank too abruptly (kills weight) | game-designer R-1 | idle_friction reduced to 4/s; added BRAKE_FRICTION=8/s when reverse input applied while moving forward (intentional stopping). |
| B-15 | Max drift angle missing (could spin 360°) | game-designer R-2 | Added `max_drift_angle = 75°`; lateral beyond cap is clamped and bled off. |

### Recommended Items Addressed in This Revision

- Dash cooldown starts at dash **start** (not end) for predictable rhythm (game-designer R-3)
- Added `min_dash_speed = 0.3 × max_speed` for standstill dash (game-designer R-4)
- Non-dash enemy pushback formula added (game-designer R-5)
- Input buffer window (100ms) for dash when exiting stun/knockback (gameplay-programmer R-05)
- Hit-stop on first enemy hit (0.04s) and wall hit (0.07s) (gameplay-programmer R-02/R-04)
- State transition signals explicitly listed (gameplay-programmer R-01)
- Node hierarchy documented: chassis_pivot vs turret_pivot separation (godot-specialist R-2)
- Input/physics sync: physics-process snapshotted frames (godot-specialist R-3)
- Collision two-pass resolution (godot-specialist R-4)
- Cached `drift_intensity` per frame (performance-analyst R-4)
- Dash speed hard cap at 2.0×max_speed in code (performance-analyst N-4)
- All feel ACs now have measurable proxy metrics (game-designer R-7)

### User Decisions Retained Against Specialist Recommendation

- **Full dash invincibility** (game-designer recommended 6-frame full invuln → 80% DR): User decision retained — full invulnerability for entire dash duration. Rationale: dash is commitment (can't cancel, direction mostly locked), 1.2s cooldown prevents spam, invulnerability encourages aggressive "charge in" play matching Pillar 3.

### Items Deferred (Nice-to-Have / Polish)

- Camera speed-FOV zoom, chassis lean visual, dash trail (camera/VFX hooks defined, implementation by #15/#24)
- Engine RPM audio (by #23)
- Drift score counter
- Accessibility option for dash hold threshold (already added as Config knob)
- Physics interpolation for 144Hz rendering (godot-specialist N-3)
- Debug drawing (velocity/facing/lateral/collision normals)
- 4-player co-op push (MVP is 2-player)

### Post-Revision Status

All 15 BLOCKING items resolved. 16 RECOMMENDED items addressed in this revision. Ready for re-review in a fresh session (`/clear` then `/design-review design/gdd/tank-movement.md`) or direct approval at user discretion.

## Review — 2026-07-14 — Verdict: APPROVED (after revision)
Scope signal: L
Specialists: game-designer, systems-designer, qa-lead, godot-specialist, gameplay-programmer, performance-analyst, creative-director (senior synthesis)
Blocking items: 15 | Recommended: 12
Summary: Second full re-review confirms core architecture and player fantasy ("可控的暴力" controllable violence, drift-sharpshooter play, press-trigger dash, partial stun control) are all correctly implemented and aligned with pillars. All 15 blocking items are precision/implementation bugs (no architectural redesign needed): fixed inverted drift angle cap formula that caused lateral velocity explosion at high angles, fixed dash external force multiplier applied per-frame instead of once-on-application, corrected stun control math to deliver the promised 50% net control (was 33% due to accel/friction mismatch), added zero-vector normalization guard in apply_external_force, added post-collision velocity re-decomposition after move_and_slide(), corrected dash collision detection to use move_and_collide() return values properly, moved second-pass collision push to SceneTree.physics_frame to eliminate node-order non-determinism, required stop_on_slope=false for CharacterBody2D to prevent wall-sticking, removed stun→knockback auto-transition that stripped control immediately after stun recovery, added steering magnitude ≥0.7 requirement for dash hold-cancel to prevent accidental drift from micro-corrections, added missing 3-frame dash ease-in to the formula, capped multi-enemy hit-stop at 0.08s per dash with diminishing returns, overlapped wall hit-stop with stun to avoid 0.15s sequential freeze, decoupled AC-Dash-02 from unimplemented Damage system using is_invulnerable() check, and added explicit ±tolerance ranges to all approximate-time ACs. Design intent is excellent; fixes ensure math and Godot API usage matches the design promises.
Prior verdict resolved: Yes (all 2026-07-13 blocking items addressed; 2026-07-14 precision fixes applied in-session).
