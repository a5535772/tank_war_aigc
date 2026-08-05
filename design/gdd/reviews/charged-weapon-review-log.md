# Charged Weapon (#3) — Design Review Log

## Review — 2026-08-04 — Verdict: NEEDS REVISION (revised same day, pending re-review)
Scope signal: L
Specialists: game-designer, systems-designer, economy-designer, qa-lead, ux-designer, performance-analyst, gameplay-programmer, godot-specialist + creative-director (synthesis)
Blocking items: 10 | Recommended: ~30

**Summary:** Full adversarial review of the full-charge-only laser. Creative vision (满充专用、Duang/激光视觉权重 hierarchy、清场构图幻想) was judged pillar-aligned and unchanged, but the GDD could not proceed to implementation due to a cluster of factual contract bugs (undefined `LASER_BEAM` feedback_profile enum, beam DIRECT + endpoint EXPLOSION sharing one `batch_id` causing wrong chain-explosion rewards, Resources API passed Node instead of `player_id: int`, `enemy.center`/`exclude` API errors), economy/pacing analysis errors (D.7 arithmetic from starting energy 20, "still need 30" off by 20, and an unanalyzed "laser→kills→energy→laser" positive feedback loop), and implementation-seam gaps (input/physics frame atomicity, long-thin capsule query, AC boundary ambiguities, missing test seams).

**Decisions on review day (user-adjudicated):**
- Laser kills (including laser-triggered barrel chain kills) grant **NO energy and do NOT increment combo** (Core Rule 7, Resources CR-1 filter via `feedback_profile=LASER_BEAM`).
- Cross-file contract fixes applied together (damage-resolution.md, resources.md, entities.yaml).
- Muzzle-against-wall case: **no endpoint explosion entity spawns** (stricter, testable).

**5 specialist disagreements adjudicated (current design kept):** full-charge-only retained per resolved OQ-4 (rejecting 2-tier revert); laser destroys orange parriable bullets (Duang bounces them — different verbs, not competitors); self-damage stays disabled per Damage Resolution CR-1 / OQ-1 (defer to vertical slice); MVP physics query uses `SegmentShape2D` + margin 13 (not CapsuleShape2D), to be frozen in ADR-0011; aiming reticle stays default-off (endpoint double-damage is mastery, on-world VFX is the teacher; ready-GLOW brightness was separately raised to blocking and fixed).

**Files revised:** `charged-weapon.md` (Core Rules, D.1–D.7, Edge Cases, Interfaces, Dependencies, Tuning Knobs, H.3/H.4/H.6, UI, AC 01–30, OQ-8/9/10), `damage-resolution.md` (feedback_profile 4=LASER_BEAM + filter contract), `resources.md` (CR-1 laser-kill filter + AC-Res-27 + AC-Feel-03 fix +20→+70), `entities.yaml` (3 VFX constants registered, F-4 deprecated, laser_* constants annotated).

**Prior verdict resolved:** First review (no prior log entry).
**Next:** re-run `/design-review design/gdd/charged-weapon.md` in a clean session to confirm all blockers closed, then mark #3 Approved.

## Review — 2026-08-05 — Verdict: NEEDS REVISION (revised same day, pending clean-session re-review)
Scope signal: L
Specialists: game-designer, systems-designer, economy-designer, qa-lead, godot-specialist, performance-analyst, ux-designer + creative-director (synthesis)
Blocking items: 10 | Recommended: ~12

**Summary:** Full adversarial RE-REVIEW of the 2026-08-04 revision. Core creative vision (full-charge-only, Duang/laser hierarchy, 清场构图 fantasy) judged pillar-aligned and EXCELLENT, but two of the ten prior "fixed" blockers were found FALSELY RESOLVED and one new cross-system conflict was discovered:
1. **B13 (most severe)**: D.2 used `SegmentShape2D` + `margin=13` claiming it makes a 26px capsule. In Godot 4.6 `Shape2D.margin` is a contact-breaking epsilon, NOT shape inflation — SegmentShape2D is infinitely thin, so the beam would almost never hit enemies and AC-12b could never pass. The working prototype (`prototypes/feel-loop-concept/scripts/main.gd:389-398`) uses manual point-to-segment distance checks, confirming the GDD approach was wrong. Fixed: switched to `CapsuleShape2D` (radius=13, rotated/centered) with manual distance check as fallback; **ADR-0011 written and Accepted** freezing this.
2. **B1/B6 (barrel-chain energy loophole)**: laser called `trigger_explosion(action_id=...)` but never passed `feedback_profile`, so laser-detonated barrel chain kills would carry `EXPLOSION(2)` profile and Resources would GRANT energy, reopening the laser→barrel→energy→laser loop. Fixed: D.4/D.5 now pass `feedback_profile_override=LASER_BEAM` and require Explosions #5 to propagate it through the whole chain; AC-28 rewritten to assert the profile (not instigator).
3. **B14 (hit-stop conflict)**: Charged Weapon mandates 0ms hit-stop (AC-30 asserts `Engine.time_scale=1.0`) but Damage Resolution CR-3 step 9 mandated GLOBAL hit-stop on all kills/explosions with no LASER_BEAM exemption. Fixed: Damage Resolution CR-3 step 9 + CR-6 now exempt `feedback_profile=LASER_BEAM` (beam DIRECT + endpoint + laser-triggered chain explosions) from all hit-stop.

Other blockers fixed: registered `laser_muzzle_wall_threshold_px=4` (AC-08 was "implementation-defined" / untestable); registered `explosion_boundary_epsilon_px=1.0`; AC-29 frame counting clarified to fixed-60Hz PHYSICS frames (floor + accumulator), not render FPS; AC-12b rewritten to use injected PhysicsQueryWrapper instead of asserting Godot margin semantics; AC-05 atomicity seams expanded (`last_consume_frame`, damage frame); H.1/H.6 particle contradiction resolved (≤6/enemy, endpoint fixed 16); added 3 BLOCKING ACs (31: 500ms insufficient-energy debounce, 32: ready-pulse edge-trigger once, 33: VFX soft-cap nearest-N selection).

Recommended fixes also applied: D.7 breakeven arithmetic corrected (30% is GROSS breakeven, net-EV breakeven is 3/7≈42.86%; at 30% net EV=−9, not breakeven — synced to Armor Counter D.6); D.7 "高玩" route corrected (paid parry costs 30, impossible from starting energy 20); H.4 never fully silences a valid press (min 15% volume); stale `KILL_ENERGY_REWARD=25` removed from armor-counter; added OQ-11 (overflow decay grace period), OQ-12 (point-blank endpoint double-damage), OQ-13 (gamepad aim-assist mechanic); duplicate same-frame-death edge case merged; endpoint-explosion-kills-no-energy contradiction corrected.

**Creative-director adjudications:** UX items (endpoint double-damage VFX, orange-bullet destruction feedback, aim-assist spec) downgraded to RECOMMENDED/downstream per project standard that Visual/Feel and UI evidence is ADVISORY — mechanics are already specified and testable; VFX/UX details belong in VFX #24 / `design/ux/hud.md`. Free-stock parry kept at +70 (not reduced to +50) — 5s single-charge safety net, encounter design discourages passive farming, reducing harms onboarding. ADR-0011 freezes CapsuleShape2D primary + manual distance fallback (prototype-proven), with a mandatory 4.6.3 editor spike to confirm capsule orientation/transform and <1ms query at 50 enemies.

**Files revised:** `charged-weapon.md` (Core Rule 5, D.2/D.4/D.5/D.7, Edge Cases, Deps, Tuning, H.1/H.4/H.6, AC 05/08/12b/27/28/29/30 + new 31-33, test seams, OQ 9-13, status), `damage-resolution.md` (CR-3 step 9 + CR-6 LASER_BEAM hit-stop exemption), `armor-counter-duang.md` (D.6 breakeven clarification, removed stale KILL_ENERGY_REWARD=25), `entities.yaml` (2 new constants), NEW `docs/architecture/adr-0011-laser-weapon-component.md` (Accepted).

**Prior verdict resolved:** Yes — 2026-08-04 blockers audited; 8 genuinely fixed, 2 falsely fixed (B13 query, B1/B6 barrel loophole), both now corrected.
**Next:** re-run `/design-review design/gdd/charged-weapon.md` in a CLEAN session (this session ran 8 agents and is context-heavy). The re-review should focus on: (1) ADR-0011 CapsuleShape2D correctness and the spike verification, (2) `feedback_profile_override` propagation contract end-to-end, (3) LASER_BEAM hit-stop exemption consistency, (4) the 10 blockers above. Then mark #3 Approved.

## Review — 2026-08-05 (third pass) — Verdict: NEEDS REVISION (minor, fixed same session, pending clean-session re-review)
Scope signal: L
Specialists: game-designer, systems-designer, economy-designer, qa-lead, godot-specialist, performance-analyst, ux-designer + creative-director (synthesis)
Blocking items: 2 | Recommended: 12

**Summary:** Third adversarial re-review. Core creative vision judged EXCELLENT and pillar-aligned for the third consecutive time. After two prior rounds of 10 blockers each, this pass found only **2 trivial documentation blockers**, both fixed in the same session:

1. **D.7 pacing table arithmetic (2 errors)**: (a) "高玩：免费弹反+双杀连击" row said energy goes 90→100→102, but second kill at combo 1.2× = floor(10×1.2)=12, correct is 90→100→**112**. (b) "标准：免费弹反补一杀" row said weakpoint kill gives 90→**100**, but weakpoint kill is +20 (not +10), correct is 90→**110**. Both are pure typos with no design impact.

2. **process_physics_priority architecture contradiction**: GDD and ADR-0011 described the laser component as having BOTH -50 (input read) and 0 (fire bundle) priorities, but a single Godot Node has exactly ONE `process_physics_priority`. Fixed: component runs at `priority=0` only; input is latched in `_unhandled_input` which runs during the input phase (before all `_physics_process`, independent of `process_physics_priority`). The -50 in ADR-0007 refers to InputReader nodes, not the laser component. GDD (3 locations) and ADR-0011 (5 locations) synced.

**Creative-director adjudications:**
- OQ-11 overflow decay vs "wait for enemies" fantasy: NOT BLOCKING. Core wait decision happens at energy=100 (READY, no overflow decay); overflow (100-150) is bonus reward. Added clarification sentence to OQ-11.
- Muzzle-wall energy waste: RECOMMENDED not BLOCKING. Energy bar drop to 0 + distinct muzzle flash is feedback; unique "wasted shot" VFX deferred to VFX #24.
- QA's 7 AC testability findings: 2 were misreads (AC-12b/33 already resolved in GDD), 5 are implementation-phase wording improvements, none are true blockers.
- process_physics_priority: godot-specialist BLOCKING correct; systems-designer's "wording only" MINOR was wrong.

**Recommended items deferred to vertical slice / downstream GDDs:** cadence range documentation (5-12s not just 5-8s), assist energy phrasing, muzzle-wall VFX, AC wording tightening, performance budget validation (<1ms capsule query needs 4.6.3 spike measurement; budget 2ms), soft damage settlement cap, photosensitivity pulse desync, minimum feedback volume threshold, idle glow intensity.

**Files revised:** `charged-weapon.md` (D.7 table 2 arithmetic fixes, Status header, Public Interface priority, Dependencies/ADR-0011 priority, OQ-10, OQ-11 clarification), `docs/architecture/adr-0011-laser-weapon-component.md` (architecture diagram, component interface, ADR dependencies, ordering note, context item 1, GDD requirements table, consequences — all -50 input references removed, unified to priority=0 + _unhandled_input latch), `systems-index.md` (status + last-updated).

**Prior verdict resolved:** Yes — all 2026-08-05 second-review blockers (CapsuleShape2D, barrel-chain feedback_profile, hit-stop exemption) audited and confirmed fixed; third review found only 2 new trivial documentation errors.
**Next:** re-run `/design-review design/gdd/charged-weapon.md` in a CLEAN session to confirm the 2 fixes, then mark #3 Approved. No fourth full specialist round expected — the creative-director verdict is that fixes + godot-specialist verification of the priority correction are sufficient for approval.

## Review — 2026-08-05 (fourth pass, clean session) — Verdict: **APPROVED**
Scope signal: L
Specialists: game-designer, systems-designer, economy-designer, qa-lead, godot-specialist, performance-analyst, ux-designer + creative-director (synthesis)
Blocking items: 0 | Recommended: 4 (all non-blocking: 1 doc seam, 1 wording, 2 implementation/downstream notes)

**Summary:** Clean-session re-review confirming the two third-pass fixes. All seven specialists independently returned CLEAN/PASSED/APPROVED with **zero blockers and no disagreements** — the first clean verdict across four rounds. (1) D.7 pacing arithmetic verified correct row-by-row against resources.md: "高玩" route 90→100→**112** (floor(10×1.2)=12), "标准" weakpoint route 90→**110** (+20); net-EV breakeven 30/70≈42.86% and s=30% net EV=−9 correct and consistent with Armor Counter D.6. (2) `process_physics_priority` unified to 0 with input latched in `_unhandled_input` (input phase, before all `_physics_process`); verified consistent across GDD (Core Rule 1, States, Public Interface, D.6, Deps) and ADR-0011 (5 locations). godot-specialist confirmed this matches actual Godot 4.6.3 behavior.

Additional verifications: all D.1–D.7 boundary values produce sane outputs; feedback_profile=4 enum + LASER_BEAM hit-stop exemption confirmed present in damage-resolution.md; batch_id/action_id/profile contract coherent end-to-end (beam DIRECT batch_id=-1, endpoint independent batch, both LASER_BEAM, chain propagation via feedback_profile_override closes the laser→barrel→energy loophole); all 33 blocking ACs independently testable with listed seams; per-fire ~2.75ms (50 enemies) / ~3.5ms (100) within 16.6ms budget, VFX ≤94 particles / ≤4 draw calls; UX accessible (shape-first colorblind design, never-silent rejection feedback).

**Creative-director verdict:** APPROVED — "The two fixes are clean, all specialists returned zero blockers with no disagreements, and the player fantasy is intact and protected by the engineering. The accumulated complexity serves the fantasy; every contract protects the 5–8s cadence, economy integrity, or determinism and is invisible to the player. Further review rounds would find only typos." One downstream risk named (not a blocker): economy integrity depends on Explosions #5 honoring the three injected laser contracts; tracked in OQ-9/D.4/D.5 and guarded by AC-Charged-28 + AC-Res-27.

**Non-blocking follow-ups:** (a) [qa-lead] add an audio/rumble volume observation seam name (e.g. `last_reject_feedback_volume_normalized`) for AC-31; (b) [economy-designer] D.7 "约6杀" → "约6–7杀" precision; (c) [godot-specialist] confirm world-parented LaserBeamEffect uses a persistent CanvasLayer, not current_scene (already noted in ADR-0011); (d) the mandatory 4.6.3 capsule-orientation spike (possible +PI/2 offset) remains captured in ADR-0011 with manual-distance fallback.

**Prior verdict resolved:** Yes — the two third-pass blockers audited and confirmed fixed; no new issues.
**Files changed this pass:** `systems-index.md` (#3 status → Approved, progress counters). No GDD changes required.
**Next:** #3 is Approved and ready for implementation stories (gameplay-programmer owns; ADR-0011 Accepted). Continue design order — next gameplay system per systems-index Recommended Design Order is #5 Explosions / Chain Reactions (which must freeze the laser contracts above), or #13 Resources re-review to move it to Approved.
