# Explosions / Chain Reactions (爆炸与连锁反应)

> **Status**: Revised (2026-08-07 — 7th clean-session full re-review, 9 specialists + creative-director synthesis, verdict NEEDS REVISION with **18 in-GDD blockers; all 18 resolved this pass**. The 6th-pass B1–B6 held, but 4 lacked testable ACs — closed this pass.) Core architecture confirmed sound a SEVENTH time — no redesign; blocker trajectory 33→17→6→21→17→6→18. All 18 are implementation-contract layer (defensive clamps, engine-reality corrections, formula precision, pseudocode threading, testable ACs), no architecture changes. 7th-pass in-GDD fixes:
> 1. **S1/S2 (AC-21):** added Config defensive clamps `max_chain_depth ≥ 0`, `max_raycasts_per_explosion ≥ 0`, `max_total_raycasts_per_frame ≥ 0`, `large_chain_area_threshold ∈ [0,1]`, plus cosmetic `hitstop_ms/shake_* ≥ 0` — negative values silently killed chains or disabled all occlusion.
> 2. **Go1/Q4 (Core Rule 11 / AC-39):** `in_detonation_chain` guard now ALSO covers the **step ② signal-drain window** (a CombatEventBus subscriber could synchronously `trigger_explosion()` then); set true during step ② only, reset before step ③; new AC distinguishes cross-bucket (guard) vs same-bucket (component state guard) reentry.
> 3. **P2 (Core Rule 12 / AC-42):** "custom process_mode pauses AI+animation but NOT physics" is **engine-INFEASIBLE** in Godot (process_mode is node-level all-or-nothing). Replaced with a `stagger_remaining_ms` AI-decision flag + 100ms hit animation + small impulse via #12 knockback accumulator; physics keeps simulating. Both MVP feedback package and post-MVP fallback note fixed.
> 4. **PF2 (Core Rule 11 / Tuning):** `max_total_raycasts_per_frame` raised **256 → 512** — 256 was exactly one 32-chain (32×8), so a second co-op chain got 0 raycasts → zero occlusion → walled barrels joined BFS. Single rays are far cheaper than `intersect_shape`; 512 supports two full chains.
> 5. **T2 (V.5 / AC-35d):** photosafety composes the two gates as **`brightness_mul = min(order_mul, area_mul)`**; added `area_mul = clamp(1.0−(coverage−0.10)/0.15, 0.3, 1.0)` for coverage>10% (else 1.0) — closes the hole where 5 overlapping fireballs hit 12% area at order 4 but ran at 100% until order 8.
> 6. **E2 (F.1/F.2 / AC-15):** `feedback_profile_override` is now an explicit parameter of `apply_collected_hits()` (threaded through the F.2 phase-2 call); AC asserts ALL laser-chain damage events carry `feedback_profile=LASER_BEAM(4)` — a missed threading would create a laser→barrels→energy infinite loop.
> 7. **E3 (AC, new):** deterministic AC that barrels #3–32 hitting a target already pushed DYING by barrel #2 generate 0 non-lethal energy.
> 8. **Go2 (Core Rule 11 / V.2):** "frame-end drain" made formal — VFX(#24) reads `hitstop_triggering` in `_physics_process` at **`process_priority=+800`** (after gameplay 0, before HitStopManager +900, before Resources +1000).
> 9. **Go3 (V.1/V.5):** RigidBody2D shrapnel reset checklist completed with `continuous_cd` (CCD — 3–6px shards at 200–400px/s tunnel walls), `collision_priority`, `max_contacts_reported`, explicit `axis_lock_linear_x/y`+`axis_lock_angular`, `angular_velocity=0`.
> 10. **A1 (V.4 / AC-37b):** LPF `HOLD = max(0, freeze_duration−40ms)`; if freeze<20ms skip sweep, apply static 600Hz. Added 4.6.3 spike for AudioEffectFilter cutoff-interpolation zipper noise (fallback: cross-fade two filter buses).
> 11. **A4 (V.4):** transient duck pad is now dynamic: `duck_duration = buffer_length/mix_rate + attack + margin` (was hardcoded 32ms, leaked at 2048-sample buffers); dev-build assert.
> 12. **A5 (V.4):** tail booms (order ≥8) random start offset reduced `randf_range(0,10ms) → randf_range(0,5ms)` so boom N+1 can't play before N.
> 13. **P3 (Edge Cases / blocker #2c):** knockback summation decided as **distance-weighted sum** `Σ(v × clamp(1.0−d/radius, 0.2, 1.0))` then clamp to displacement cap; written into Edge Cases and cross-file blocker #2c so #12 gets a concrete contract.
> 14. **E1 (blocker #3):** per-target-per-action_id energy failsafe cap made concrete — **8× single-hit non-lethal reward**; kill rewards (`combat_entity_died`) paid in full and NOT counted against the cap (single-emit death prevents abuse).
> 15. **Q1 (AC-11c new):** asserts F.1 raycast sort and F.2 phase-2 traversal use the SAME injected `tie_break_key()`.
> 16. **Q3 (AC-05b new):** asserts `hitstop_triggering.add(batch_id)` happens in the same frame N as `take_damage` (seam `hitstop_set_write_frame`), not deferred to N+1.
> 17. **Q5/Q7 (AC-46/47):** added `truncation_position` VALUE assertions (INTERSECT_BUDGET = popped-but-uncollected barrel; TOTAL_CAP = nearest cut barrel); AC-46(iii) geometry clarified (raise `max_chain_depth` — depth-4@64px≈41 < 50).
> 18. **Q6 (AC-40):** asserts per-barrel publish ordering `apply_collected_hits(K) → publish_explosion_event(K) → detonate(K+1)` (seams `event_publish_order`/`damage_apply_order`), not end-batched.
>
> **7th-pass CD adjudications:**
> - **Quota 48 vs 64 (co-op dual-full-chain): KEEP 48** (64×0.23ms≈14.7ms leaves 1.9ms; gate any raise on vertical-slice measurement). But fix FRAMING: a neutral-grey fizzle CAN fire on valid content in the co-op dual-chain scenario (not only authoring violations) — distinguish a budget-conflict fizzle (valid content cut) from an authoring-violation fizzle with a subtle non-punitive cue; content pipeline issues a WARNING (not violation) for arenas with two ≥24-barrel clusters. Round-robin fairness still REJECTED.
> - **Stagger speed: KEEP ≤500ms** (reject slower ≤600ms — worsens causal disconnect); add fast-fade on fireballs at already-dead-enemy positions; ≤300ms is the vertical-slice fallback.
> - **Single-elite 10–15ms global micro-freeze: REJECTED for MVP** (co-op input penalty; <40ms reads as input lag not weight); validate the corrected feedback package in vertical slice.
> - **Additive summation buffer: NOT mandated for MVP** — per-emitter alpha scaling + the new `min()` rolloff + post-process outline defend in depth; evaluate an accumulation buffer only if vertical-slice profiling measures overbright.
> - **Photosafety composition: `brightness_mul = min(order_mul, area_mul)`** (two independent multipliers, most-restrictive wins; order=8 start retained).
>
> **6th-pass revision (2026-08-07) — retained below; B1–B6 verified held in the 7th review (4 gained testable ACs this pass).** 6th-pass in-GDD fixes:
> 1. **B1 (line 242):** F.1 raycast candidate tie-break changed from raw `get_instance_id()` to the injectable `tie_break_key()` (matching F.2 phase-2 ordering) — fixes flaky AC-11b raycast-order tests (propagation gap from the 3rd-pass seam).
> 2. **B2 (line 206, photosafety):** area measurement changed from "mark the cell at the fireball **center**" to "rasterize the fireball **circle**" onto the 32×32 grid — center-only made the 10% large-chain threshold unreachable (32 fireballs = 3.1%), so the order-9 brightness rolloff never fired (safety hole).
> 3. **B3 (data contract):** added an explicit MUST that hit-stop tier decision + `hitstop_triggering.add(batch_id)` happen SYNCHRONOUSLY inside `take_damage()` on frame N, never in the deferred signal drain — otherwise frame-1 VFX handshake breaks for over-budget explosions.
> 4. **B4 (trigger_explosion entry):** the `in_detonation_chain` cross-chain nesting guard is now concrete pseudocode checked BEFORE the IDLE→EXPLODING transition (was prose-only).
> 5. **B5 (F.2):** `truncation_position` is now defined and assigned for BOTH truncation reasons — BFS-truncated = the popped-but-uncollected barrel; TOTAL_CAP = the first (nearest) cut barrel (the old code referenced an undefined `last_detonated_pos`).
> 6. **B6 (F.2):** inserted the missing `publish_explosion_event(...)` call between `apply_collected_hits` and `state=DETONATED` per the fixed data-contract order (the VFX frame-1 join had no event to join on).
>
> **6th-pass cross-cutting fixes (CD-adjudicated):**
> - **X6 (V.4 / AC-37b):** Duang-freeze boom LPF no longer hardcoded as an 85ms symmetric triangle; it is now **down 20ms → HOLD 600Hz for #4's freeze duration → up 20ms on release**, driven from `_process`(idle) + `AudioServer.get_time()` (not `_physics_process`/SceneTreeTimer). Coordinates with #4/ADR-0012.
> - **X7 (V.4):** explosion voice priority ceiling documented as **1400**; Duang clang priority MUST be >1400 (suggested 2000) so it always steals, never is stolen.
> - **R1 (Core Rule 11):** authored-chain non-truncation invariant NARROWED to **per-single-chain**; budget stays 48 (NOT raised to 64 — 64 intersects ≈15ms threatens 16.6ms, gate any raise on vertical-slice measurement). Two simultaneous full 32-chains = 64 claims > 48 is documented as an accepted rare edge case (first chain full, second fizzles, no damage clipped; common two-16-chains = 32 fits). CD rejected round-robin fairness.
> - **R3:** correctness clamp aligned to the real floor `max_intersect ≥ max_total − 1` (old prose said `+1`, contradicting AC-21).
> - **R16:** photosafety prose "order 16 完全到底" corrected to "clamped to the 0.3 floor" (the formula never reaches 0).
>
> **5th-pass revision (2026-08-06) — retained below, all 17 fixes verified held in the 6th clean-session review.**
>
> **Status (5th pass)**: Revised (2026-08-06 — 5th clean-session full re-review, 9 specialists + creative-director synthesis, verdict NEEDS REVISION with 17 in-GDD blockers; **all 17 resolved this pass, pending clean-session re-review**.) Core architecture (two-phase BFS shortest-hop/distance-order, three-layer reentrancy defense, LASER_BEAM zero-reward propagation, "damage/HP never clipped," authored-chain non-truncation) confirmed sound a fifth time — no redesign. This pass fixes incomplete propagation of the 4th-pass adjudications plus deeper contract gaps found by specialists. Key changes this pass:
> 1. **Stale local-hit-stop references purged (4 spots)**: the 4th pass removed the local single-target hit-stop tier, but V.1/V.3/Core Rule 11 still described it (line 87/521/549/551). All rewritten to the AC-42 **feedback package** (flash + shake + boom-transient + enemy stagger, now with concrete values); strength stack uniformly **Duang full-freeze > explosion global 0.8× > LASER_BEAM exempt**.
> 2. **Feedback package concretized (B10)**: 80ms hit-flash (peak alpha 0.75, warm, 85ms fade), boom transient +3dB / sidechain hold +40ms, enemy stagger/recoil 100ms / ~8px — owned by #12/VFX/Audio with Config knobs.
> 3. **AC-46 off-by-one corrected (B2)**: source claims no quota, so N reachable barrels need N−1 claims; quota=48 → 49 all-collect / 50 fails (was wrongly 48/49). Test isolation requires `max_total≥50` so TOTAL_CAP doesn't fire first.
> 4. **Deep-chain stagger compressed (B11, CD binding)**: first 8 launches keep 33ms; launches 9–32 compress to ~10ms; 32-chain ≤500ms (was ~1056ms of VFX after frame-1 damage — a cause/effect desync). AC-33 updated.
> 5. **Audio headroom reconciled (B12/B13)**: metal-crush layers now counted in worst-case bus sum; bake kept at −14.5 dBFS; PERMANENT −2.5 dB pad replaced by **transient ducking** (normal −1.0 dB, Duang first ~32ms extra −2.0 dB); stock limiter's sample-peak (not true-peak) nature acknowledged with a −2 dBFS ceiling fallback; global SFX voices raised 24→32 with per-layer caps (metal ≤3, puff ≤2, chain-tone ≤2); Duang Priority Bus does NOT grant extra voice slots.
> 6. **`ignore_time_scale` at time_scale=0 upgraded to BLOCKING spike (B14)**: Duang full-freeze is a Pillar-1 moment; fallback must use `AudioServer.get_time()`-driven automation, not a SceneTree timer; AC asserts the 85ms sweep completes 85±5ms at time_scale=0.
> 7. **Correctness/consistency fixes**: Config clamp separated from authoring perf invariant (B3); `chain_brightness_rolloff_span≥1` clamp (B4, division-by-zero); `collision_layer=0` wording softened to "observed backend behavior, NOT an API guarantee" while MANDATING the state guard as authoritative (B5, resolves internal contradiction at lines 13/102/105 vs 432/AC-29); post-process outline marked EXPERIMENTAL requiring 4.6.3 spike (B6); `process_priority≥−100` caller contract + debug assert (B7); `hitstop_triggering` flag storage/lifecycle defined as a frame-scoped `Set<batch_id>` on CombatEventBus reset at −100 step ① (B8); drain-order enqueue-during-drain semantics (B9); AC-20 "互连" removed (star topology, B15); AC numbering/migrated-section cleanup + seam ownership (#12 vs #5, B16); line 396 stale 3-tuple dedup key fixed to 4-tuple with per-barrel multi-reward documented as intended (B17).
>
> **The two 4th-pass binding adjudications are RETAINED:**
> 1. Local single-target hit-stop tier REMOVED for MVP (Godot has no per-node time scale; selectively freezing one RigidBody2D breaks collision); feel goal preserved by the concretized feedback package; three Config knobs remain removed; AC-42 feedback-package AC.
> 2. #13 dedup key `(action_id, batch_id, target_id, event_kind)` REMAINS BLOCKING; **NEW this pass**: LASER_BEAM zero-reward MUST also cover non-lethal `combat_damage_resolved` (not only kills — a laser into a dense field must not generate energy from non-lethal hits), and #13 adds a per-target-per-action_id energy failsafe cap.
> 1. **Local single-target hit-stop tier REMOVED for MVP** (overturns 3rd-pass "keep with frequency gate"): Godot has no per-node time scale and selectively freezing one RigidBody2D breaks collision. The feel goal ("一炮炸残精英 has weight") is preserved by a **hit-flash + screen-shake + audio transient + enemy stagger/recoil** feedback package owned by #12/VFX. Removed `explosion_single_hit_stop_hp_ratio` / `single_hitstop_frequency_gate` / `single_hitstop_ms`; AC-Exp-42 rewritten as a feedback-package AC; HitStopManager strength stack is now **Duang full-freeze > explosion global 0.8× > LASER_BEAM exempt** (no local tier). A "≥3 enemies any-damage" chain-level tier was considered and DEFERRED to OQ-7 telemetry (the per-batch ≥2-enemy tier covers the common case).
> 2. **#13 dedup-key change UPGRADED RECOMMENDED→BLOCKING** (overturns 3rd-pass ruling): the old key `(action_id, target_id, event_kind)` collapses two barrels' *non-lethal* hits on the same surviving enemy into one reward — the 2s weakpoint cooldown covers only weakpoint events and single-emit covers only kills, not plain `combat_damage_resolved`. Key is `(action_id, batch_id, target_id, event_kind)`; `batch_id` must also be added to the `combat_damage_resolved` DamageEvent in #12. **5th-pass additions (CD binding):** per-barrel non-lethal multi-reward on one surviving enemy is **INTENDED** (document in #13); **LASER_BEAM zero-reward MUST filter non-lethal `combat_damage_resolved` too** (not only kills); add a per-target-per-action_id energy failsafe cap in #13.
>
> **Engine-reality corrections this pass:**
> - **Audio (3rd-pass fix #3 was engine-INFEASIBLE):** Godot 4.6 `AudioEffectLimiter` exposes only `ceiling_db`/`threshold_db`/`soft_clip_ratio` — no attack control, no true-peak mode. The "MANDATED 1ms-attack true-peak limiter" is removed. Replaced by **per-boom assets baked to −14.5 dBFS true-peak in the DAW** + a stock `AudioEffectLimiter` (ceiling −1 dBFS) safety net. Boom-bus input pad raised −1 dB → **−2.5 dB**: Godot sidechain compression has one-block (~1024-sample ≈ **21 ms @48 kHz**, not ~5 ms) latency, so the first transient block leaks. Fully-coherent worst case ≈ +1.0 dBFS (6×−14.5 dBFS in phase); partially-coherent ≈ −2.7 dBFS (baked headroom + −2.5 dB pad + stock limiter absorb both).
> - **VFX stagger:** "33 ms sub-frame stagger within a 16.67 ms frame slot" was physically impossible. `vfx_chain_launch_interval_ms`(~33 ms) is now the **cross-frame** inter-launch interval (~2 frames/launch); `max_concurrent_explosions`(8) is the per-frame burst ceiling, not a stagger slot. Overload clause (>48 backlog → 12/frame) absorbs backlog by launching more/frame, slightly compressing stagger, never dropping core fireballs.
> - **BFS source quota:** the source barrel is now collected **unconditionally before any quota claim** (quota=0 or `max_total_explosions_per_chain=0` no longer silently drops the source in EXPLODING); Config clamps `max_total_explosions_per_chain ≥ 1` and `max_intersect_shapes_per_frame ≥ max_total_explosions_per_chain − 1` (correctness floor — the source claims no quota, so N barrels need N−1 claims; the authoring perf floor is 48 = 32+16 margin).
> - **Frame-1 handshake race fixed:** each barrel's `ExplosionEvent` is published **AFTER** its `apply_collected_hits` completes (so #12's `hitstop_triggering` flag is already set) and before the next barrel detonates; VFX drains at frame end.
> - **HP-immediate / signal-deferred contract made explicit:** HP + DYING state mutate same-frame; `combat_damage_resolved`/`combat_entity_died` *signals* may defer one frame. Gameplay logic that needs immediate death POLLS the DamageableComponent state; signal subscribers handle "already dead" idempotently.
> - **Test seams:** `advance_physics_frames` corrected — same-priority nodes tick in **scene-tree order** (not instance_id). `collision_layer=0` same-frame invisibility to `intersect_shape` is an **OBSERVED behavior of the current Godot 4.6 2D physics backend, NOT a documented API guarantee** (5th-pass softening — it could change in a patch); the component state guard, NOT collision_layer, is MANDATED as the authoritative same-frame reentrancy guard regardless of observed broadphase behavior.
> - **Photosafety:** area measurement pinned to a fixed **32×32 grid sample** (bounding-box sum over-counted overlapping circles 2–4×; naive union under-counted); rolloff prose fixed to "full brightness through order 8, rolloff begins at order 9" (formula/AC-35d boundaries 8→1.0/16→0.3 were already correct); AC-35(a) sliding window given an explicit O(n²) timestamp algorithm.
> - **Readability:** tank outline guaranteed by a **post-process outline pass** (art-director sign-off pending) — this preserves world-space VFX z-interleaving (smoke at feet, fire wrapping tanks), so the additive brightness cap correctly stays **player-proximity**-scaled.
> - **"Chain interrupted" tone changed** from punitive (sizzle + dark flash + failure sound) to a **neutral grey fizzle** at the truncation point — non-silent for QA but never reading as "the player failed" (it only fires on authoring violations; content-pipeline BFS cluster validation now flags >32 reachable barrels at author time, and 64 px spacing reaches ~41 at depth 4). VFX **fill-rate/screen-coverage** added as a vertical-slice profiling gate (was unbudgeted).
> - **ACs:** AC-36 audio "limiter exists" assertion downgraded from headless CI to code-review + dev-build runtime assert + manual measurement (headless doesn't load the audio bus); AC-11b/18/20/28 now reference the injectable `tie_break_id` seam; AC-46 boundary corrected 48/49 → **49/50** (source claims no quota; B2), with `max_total≥50` test isolation.
>
> Performance-analyst's proposal to lower the intersect budget (48→36) and cap `take_damage` at 96/frame was **REJECTED** — it violates the never-truncate/never-clip invariants; the reconciliation is content-pipeline validation + vertical-slice profiling, not runtime cap reduction. NO chain-length bonus and NO per-chain energy cap for MVP (reaffirmed; 150 overflow cap + LASER_BEAM zero-reward already bind spirals; OQ-7 telemetry). The 2026-08-06 pass fixes (17 items) and 2026-08-05 pass fixes (33 items) — including the BFS query-budget relocation into the phase-1 frontier loop, removal of `explosion_hit_count`, entry-state IDLE→EXPLODING, -100-tier fixed drain order, scorch pool 128 + smart LRU, pooled-particle/RigidBody reset lists, and the laser colorblind shape cue — are retained. Two-phase BFS, component state guard, "damage never clipped," and the locked LASER_BEAM zero-reward contract (#3 Approved) are UNCHANGED.
> **IMPLEMENTATION BLOCKERS (cross-file, NOT resolved in this GDD-only pass — must land before code):**
> 1. **Write ADR-0013** — freeze `trigger_explosion(...)` and the raw-geometry `take_damage()` contract.
> 2. **Coordinated change to Damage Resolution #12** — (a) CR-6 signature + line 201/243 prose add `explosion_distance: float = -1.0` / `explosion_radius: float = 0.0` (old `explosion_distance_factor` handoff removed; **CONFIRMED STALE at damage-resolution.md:201,243**); (b) **hit-stop tier DECISION lives in #12, and #12 SELF-COUNTS enemies** for the "≥2 enemies" global tier — #5 no longer passes `explosion_hit_count`. #12 counts its own final-damage enemy events per batch/frame to choose global 0.8× / LASER_BEAM-exempt per CR-3 step 9, then submits to HitStopManager; **the local single-target hit-stop tier is REMOVED for MVP** (engine-infeasible); #12/VFX/Audio instead deliver the **concretized single-target feedback package** on a ≥25%-hp non-lethal single-enemy hit: **80ms hit-flash (peak alpha 0.75, warm, 85ms fade) + boom transient +3dB / sidechain hold +40ms + enemy stagger/recoil 100ms / ~8px + this explosion's screen-shake (max)** — values owned by #12/VFX/Audio with Config knobs (see Core Rule 12 / V.1 / AC-42); (c) define the **same-frame knockback accumulator** that sums multi-explosion knockback vectors before the single clamp/application (AC formerly Exp-31, moves to #12). **7th-pass contract (P3, decided):** the accumulator uses a **distance-weighted vector sum** — for each explosion hitting an entity the same frame, contribute `v × clamp(1.0 − d/explosion_radius, 0.2, 1.0)` (near hits at full weight, far hits floor at 0.2 so an outer-ring nudge is never zero), sum the weighted vectors, then clamp the magnitude to the displacement cap. This makes near explosions dominate without discarding far contributions (a pure unweighted sum lets many far explosions overpush; a near-only clamp ignores the outer ring). See #5 Edge Cases for the formula; (d) **add `batch_id` to the `combat_damage_resolved` DamageEvent** (today it is only on `combat_entity_died`) so #13's dedup key works for non-lethal damage; (e) **`hitstop_triggering` flag is a frame-scoped `Set<batch_id>` on CombatEventBus** (set by #12 during take_damage finalization, reset by ExplosionSystem at −100 step ① before signal drain, read by VFX(#24) at frame-end drain) — defines the handshake storage/lifecycle that was previously unspecified (B8).
> 3. **Coordinated change to Resources #13 — BLOCKING (upgraded 2026-08-06 from RECOMMENDED):** dedup key adds `batch_id`: `(action_id, batch_id, target_id, event_kind)`, so two barrels in one chain hitting the same enemy (lethal OR non-lethal) are not collapsed into one reward. **CONFIRMED STALE: resources.md:149 still has the old key; :139 lacks `batch_id`.** Prior reasoning (2s weakpoint cooldown + single-emit death) only protected weakpoint and kill events, not plain non-lethal `combat_damage_resolved`. **5th-pass additions (CD binding):** (a) per-barrel non-lethal multi-reward on the same surviving enemy is **INTENDED** (each barrel is a separate skillful detonation) — document it in #13; (b) **LASER_BEAM zero-reward MUST filter non-lethal `combat_damage_resolved` too, not only kills** — otherwise a laser fired into a dense field generates energy from non-lethal hits (loophole); (c) add a **per-target-per-action_id energy failsafe cap** to bound the extreme case (32 barrels all hitting one elite). **7th-pass contract (E1, concrete):** the cap is **8× the single-hit non-lethal reward**, counted against non-lethal `combat_damage_resolved` energy ONLY. Kill rewards (`combat_entity_died`) are paid in FULL and are NOT counted against the cap (death is single-emit, so a 32-barrel chain can pay at most one kill per target anyway — counting it would only under-reward the legitimate "one big detonation kills the elite" moment). The cap binds non-lethal energy so a 32-barrel chain cannot farm 32 energy ticks off one surviving elite; normal play (2–4 barrels hitting a target) stays well under 8×.
> 4. **HitStopManager ADR** — single owner of `Engine.time_scale`; COLLECT requests during the frame and APPLY the strongest ONCE at post-gameplay tier `process_priority=+900` (before Resources +1000), NEVER inline mid-`_physics_process`; strength stack is **Duang full-freeze > explosion global 0.8× > LASER_BEAM exempt** (the local-entity tier was REMOVED this pass); suppressed weak tiers do not auto-restore. Cross-cuts #4/#5/#12.
> 5. **PhotosafetyBudget (global singleton contract)** — ALL flash-producing systems (#4 Duang, #12 hit flash, #2 muzzle, #3 laser, #5 explosions) draw from one ≤3-flashes/sec budget with priority skipping; area measured by a fixed 32×32 screen grid; declare the contract here, implement cross-system (ADR or shared VFX/#24 owner).
> 6. **#2 Primary Weapon / #11 Enemy AI** — enemy projectile collision masks MUST include the `EXPLOSIVES` layer so enemy fire is physically blocked/consumed by barrels (Core Rule 9).
> 7. **Art-director sign-off** — (a) scorch pool 128 + smart LRU vs art bible §1 Principle 3 "焦痕保留到关卡结束" (residual gap is a vertical-slice validation point; "persists while on screen, LRU off-screen"); (b) the **post-process tank-outline pass** committed this pass as the readability guarantee (preserves world VFX z-interleaving; fallback top-CanvasLayer requires all VFX designed behind tanks) — needs art/tech-art sign-off.
> 8. **Content-pipeline BFS cluster validation** — level-review tooling MUST compute reachable-barrel count per placed cluster (two-phase BFS at the authored `chain_radius`/`max_chain_depth`) and flag >32 reachable as a level-design violation before runtime; document barrel-spacing guidelines (64 px spacing reaches ~41 at depth 4). This is the enforcement arm of the never-truncate invariant, not a runtime cap.
>
> **Author**: user + design-system skill
> **Last Updated**: 2026-08-07 (7th full review revision — 18 in-GDD blockers resolved; 5 CD adjudications applied; 6th-pass B1–B6 verified held, 4 gained testable ACs this pass)
> **Implements Pillar**: Pillar 2 (爆炸即反馈), Pillar 3 (主动进攻胜过被动生存)
> **System #**: 5 (MVP / Gameplay)

## Overview

Explosions (#5) 是《钢铁怒火》的范围伤害与连锁反应系统，也是"爆炸即反馈"支柱（Pillar 2）的主要载体。系统负责爆炸物（MVP 为爆炸桶/炸药罐）的触发、空间查询、伤害分发与连锁传播：当爆炸桶被玩家武器直接命中、被激光段内引爆、或被另一次爆炸波及，它在一个物理帧内对半径内所有可伤害实体做一次 `intersect_shape` 查询，把**原始距离与爆炸半径**传给 Damage Resolution (#12) 结算，并立即按距源头近→远的顺序触发半径内其他爆炸桶形成连锁。系统本身**不计算伤害**——F-7 距离衰减纯函数、内外圈、保底 1 伤和最终扣血全部归 #12；系统只拥有"查谁、传什么几何、怎么连锁、什么时候爆"。

爆炸是玩家把敌人聚堆后的兑现奖励：引敌到油桶旁、一炮/一弹反/一束激光引爆、连环爆炸清屏。每次爆炸都产生强烈反馈（震屏、hit-stop、碎片、焦痕、音效），且连锁爆炸的 instigator 始终继承最初触发者（Damage Resolution CR-1），保证玩家引爆的桶不会误伤队友或自己。系统还承载 Approved 系统 #3/#4 的硬契约：激光必须能向爆炸传入独立批次和 `feedback_profile_override=LASER_BEAM` 并向整链传播，确保激光引发的爆炸击杀正确地不产能（见 Charged Weapon OQ-9 / ADR-0011）。

## Player Fantasy

你是战场的爆破指挥官。敌人扎堆躲在油桶后面以为有掩护——你一炮打穿掩体引爆桶，火光一跳，旁边的桶跟着炸成一串，火球、碎片、车身横飞，半个屏幕的敌人在连锁爆炸里蒸发。屏幕在抖，金属在响，你看着一连串殉爆一路烧到敌群深处，知道这一团火是你亲手点的。爆炸不是偶然的场面话，是你**故意摆的局**：把敌人引到爆炸物旁、用弹反或激光当引线、在正确的瞬间兑现。强反馈、即时、可读——每一次爆炸都让你觉得"这炮值了"。

核心情绪：**支配感和兑现感**（我布的局炸了）+ **感官冲击**（屏幕真的在抖）。连锁要让高手能打出"一串三"的精彩连环，新手随便开一炮也能炸出爽感。

## Detailed Design

### Core Rules

1. **爆炸物（MVP：爆炸桶）**：场景中挂载 `Explosive` 组件的**静态战术实体——无 HP、不可摧毁**（不在 `"damageable"` 组，不挂载 DamageableComponent）。桶配置 `base_damage`、`explosion_radius`、`chain_radius`、`max_chain_depth`。桶在以下情况触发，进入引爆并在**当前物理帧内**完成结算与连锁：
   - 玩家主炮子弹、Duang 反弹弹、或冲撞（RAM）的命中检测识别到 `EXPLOSIVES` 层的桶时，由武器/移动系统**直接调用** `trigger_explosion()`（桶不通过 `take_damage` 受伤，因此没有"伤害 >0"判定——命中即引爆）；
   - 激光（#3）段内桶查询命中桶时调用 `trigger_explosion()`；
   - 被另一次玩家连锁爆炸在连锁半径内波及（经 F.2 两阶段：BFS 最短跳 + 距源头排序，见规则 7）。
   - 敌人来源的伤害不引爆标准桶（规则 9）。
2. **触发即原子结算 + 组件级状态守卫**：`trigger_explosion(instigator, position, config, action_id=-1, override_batch_id=-1, feedback_profile_override=-1, instigator_position=Vector2.ZERO)` 由 Explosive 组件在调用方的 `_physics_process(delta)` 内**同步**执行完毕（组件 `process_priority=0`；"priority 0"是节点属性而非函数参数，直接调用即在调用方当刻运行）：查询→**扣血立即同帧生效**→连锁入队→视觉/音效请求。**健康值（HP）变更永远同帧立即结算，绝不跨帧延迟、绝不裁剪、绝不随机丢弃**；跨帧延迟的只有超 `max_damage_dispatch_per_frame` 预算时的 **CombatEventBus 信号派发**（`combat_damage_resolved`/`combat_entity_died`）和 VFX 请求——它们入队在下一物理帧 `-100` 层排空，伤害**数值与结果不变**（见 Core Rule 11）。该签名由 ADR-0013 冻结；`-1` 哨兵表示"无外部注入，由 #5 自行分配/使用默认"。
   - **即时状态 vs 延迟信号契约（硬要求）**：HP 扣减与 `DamageableComponent` 的 **DYING/死亡状态属性**在 `take_damage()` 内同帧立即置位；但 `combat_entity_died` **信号派发**可能在预算超额时延迟到下一物理帧 −100 层。因此**任何需要即时死亡/存活状态的玩法逻辑（AI 选敌、伤害判定、连锁遍历）必须轮询 DamageableComponent 的状态属性，绝不能依赖信号到达时序**；信号订阅者（Resources、UI、音频）必须幂等处理"收到信号时目标已是 DYING/DEAD"（信号是通知，不是状态真相源）。死亡只发一次（single-emit），延迟派发不改变击杀归属或结果。
   - **组件级状态守卫 + 入口即转态（防跨链双爆，硬要求）**：`trigger_explosion()` 入口第一行检查 Explosive 组件状态，**仅 `IDLE` 可进入引爆**；检查通过后**立即**把组件状态置为 `EXPLODING`（在任何查询/`detonate()`/BFS 之前——关闭同帧重入窗口），再执行 `detonate()`；若状态已为 `EXPLODING`/`DETONATED` 立即 no-op 返回。这是同帧防重入的**首要权威**——因为 F.2 的 `visited` 集合是每次 `detonate()` 调用**局部**的，无法拦截"激光对段内每个桶直接调用 + 桶间互为连锁半径"导致的跨链双爆（charged-weapon.md 的段内桶直调契约）。`visited` 负责链内防环，组件状态守卫负责跨直调去重，两者职责不同。
   - `PhysicsQueryWrapper`（测试缝）与各帧预算由一个 ExplosionSystem 所有者在物理帧起始重置（见规则 11）；`direct_space_state` 仅在 `_physics_process` 内有效。
3. **空间查询归 #5**：用 `PhysicsDirectSpaceState2D.intersect_shape`（`CircleShape2D` 半径=explosion_radius，`collide_with_areas=true`、`collide_with_bodies=true`，mask=ENEMIES|EXPLOSIVES|PLAYERS）查询命中实体。#5 唯一负责这个查询和外圈接触识别；**禁止 Damage Resolution 重复查物理空间**（Damage Resolution CR：爆炸查询所有权）。
4. **原始几何交给 #12；命中敌人数由 #12 自行统计**：对每个命中目标，计算目标到爆炸中心的原始距离 `distance`，调用 `target.take_damage(base_damage, instigator, source=爆炸物节点, damage_type=EXPLOSION, hit_position=target.global_position, action_id, batch_id, explosion_distance=distance, explosion_radius=explosion_radius, feedback_profile=override or FEEDBACK_PROFILE_EXPLOSION)`。本次协调修改在 #12 CR-6 `take_damage()` 签名**新增两个形参**：`explosion_distance: float = -1.0`（`-1`=非爆炸伤害，忽略衰减）与 `explosion_radius: float = 0.0`。**#5 不再传递 `explosion_hit_count`**（2026-08-06 复审移除）：#5 无法可靠区分"命中几个**敌人**"——它的查询结果含友方玩家（mask 含 PLAYERS）、外圈 0 伤目标、Dying/无效实体，若由 #5 传 `damageables.size()` 会让"桶在玩家+1 敌旁"误报 2 而错误触发全局 hit-stop。改由 **#12 在它独占的最终伤害/死亡结算里，按 batch/frame 自行统计"受到 >0 伤害的敌人数"**来判定全局/局部档位（Core Rule 12）。**#12 独占 F-7**：用 `explosion_radius × EXPLOSION_INNER_RATIO` 算 inner_radius、算 factor、判内外圈、应用内圈保底 1 伤与 1px epsilon、判无敌/友军/自伤。#5 只传几何，绝不自己算 factor、伤害或命中敌人数（此前"只传 factor"的交接无法区分 `d=inner_radius` 应保底 1 伤与 `d=inner_radius+1` 应 0 伤——两者 factor 都是 0）。该签名变更为 #5+#12 协调修改，在 ADR-0013 冻结。
5. **外圈涟漪**：在 `inner_radius < d ≤ explosion_radius`（外圈 20%，inner_radius 由 #12 计算）的目标，#12 给 0 伤害 + Tier B；#5 仍为其生成外圈涟漪视觉，但不触发连锁（连锁只看连锁半径，见规则 7）。
6. **instigator 链继承**：连锁爆炸的 `instigator` 永远是**最初触发者**（不是中间爆炸桶）。玩家主炮打爆 A 桶→A 引爆 B 桶→B 击杀敌人，该击杀 instigator=玩家，正确计玩家击杀/友军免伤/产能归属（Damage Resolution CR-1）。
7. **连锁规则（核心，两阶段：最短跳 BFS → 距源头排序）**：爆炸在连锁半径（d ≤ chain_radius，默认 = inner_radius，可独立配置）内命中其他 `Explosive` 时触发连锁。**关键正确性要求：每个桶必须以其到源头的"最短可达跳数"参与深度判定**，否则墙体遮挡会让一条几何上更近但需绕路的路径先给桶分配过大 depth 而被误裁（详见 F.2）。因此连锁分两阶段，全部在同一物理帧完成：
   - **阶段一（可达性 + 最短跳深度）**：从源头桶（depth=0）做按层 BFS，逐层把连锁半径内、无墙体遮挡、未访问的相邻桶加入下一层，深度 = 父深度 + 1；用源头桶的 `max_chain_depth` 封顶（守卫 `depth > source_max_chain_depth`，depth 0..source_max 共 source_max+1 跳，MVP 默认 4，最多 5 跳含源头；**不逐桶用各自的 max**，避免弱桶拦不住深链）。BFS 保证每个可达桶拿到的是最短跳深度，与父节点出堆顺序无关。
   - **阶段二（距源头排序 + 总数裁剪 + 逐桶结算）**：把阶段一得到的可达桶按"距最初源头欧氏距离升序、平局 `instance_id` 升序"排序，依次引爆直到 `max_total_explosions_per_chain`（MVP 默认 32）；被裁掉的永远是**距源头最远**的桶，它们仍可被后续单独命中引爆。**被纳入的桶全部爆炸并造成全额伤害，上限只裁剪超出部分，绝不裁剪已纳入爆炸的伤害。**
   - 每个被连锁的桶用**它自己的 config** 爆炸（`base_damage`/`explosion_radius`/`chain_radius` 各自独立），但共享原始 `instigator`、`action_id`、`feedback_profile_override`、`instigator_position` 快照（供双人助攻判定）。
   - `batch_id`：每次爆炸分配独立 `batch_id`（同一桶的范围伤害共享一个 batch；不同桶不同 batch）。每个桶本身就是一次爆炸，其击杀按 Resources #13 规则各得"同次爆炸多杀 +5/杀"；跨桶的同帧击杀靠 2.5s 连击窗口与同帧 `target_id` 升序结算串成连击（**不要求同 batch_id**，每桶独立 batch 是正确粒度）。仅**源头爆炸**使用注入的 `override_batch_id`（激光终点）；所有连锁子桶 `override_batch_id=-1` 自行分配。
   - **多杀 +5 与 150 连击上限的边界证明（7th-pass R31/R32，归 #13 实现，此处记录契约）**：一条 32 桶连锁在极端情况下每桶多杀，+5 多杀奖励按桶累加，但**不与每杀基础能量叠乘失控**——多杀 +5 是每桶一次性/每杀固定加给，不是倍率；32 桶即便每桶 3 杀 = 96 杀，连击计数受 #13 的 **150 连击 cap** 约束（超过 150 不再增长连击倍率/计数），配合 LASER_BEAM 零奖励与 E1 的 8× 非致命 failsafe cap，三重绑定保证极端连锁不会无限产能。该边界证明归 Resources #13 的测试断言（150 cap 命中后计数不增、能量有界），#5 只保证每桶独立 batch + 同帧 target_id 升序提交。
   - visited 以 `instance_id` 为键，在阶段一入队即置位（BFS 天然最短路径），阶段二引爆前再次校验组件状态；任何 `take_damage`/副作用都在 visited/状态校验之后，防同步重入双爆。F.2 出堆/出列后必须 `is_instance_valid(explosive)` 守卫（同帧 `queue_free`/`free` 兜底）。
8. **触发来源契约**：玩家来源系统引爆桶都调用规则 2 的统一签名（`override_batch_id=-1`、`feedback_profile_override=-1` 表示由 #5 分配/默认）：
   - 主炮/反弹弹/冲撞：命中桶时由武器/移动系统调用，`instigator=开火/冲撞玩家`，`feedback_profile=FEEDBACK_PROFILE_EXPLOSION(2)`，`action_id` 由该行为分配；反弹弹走正常 EXPLOSION profile（反弹弹是合法玩家进攻，击杀正常产能）。
   - 激光（#3 硬契约）：激光段内桶 + 终点爆炸，必须传入 `action_id=<激光的 action_id>`、`override_batch_id`（终点爆炸独立成批，不与光束 DIRECT 共批；段内桶传 -1 由 #5 自行分配）、**`feedback_profile_override=FEEDBACK_PROFILE_LASER_BEAM(4)`**；#5 必须把这个 override **传播到该爆炸及其触发的每一级连锁击杀**，使 Resources 按 feedback_profile 过滤——激光直接/连锁引爆的击杀一律不产能、不计连击、不发助攻（Charged Weapon Core Rule 7、AC-Charged-28、AC-Exp-15）。这是硬契约，不靠 instigator 推断。
   - 敌人来源的弹体/爆炸/冲撞不调用 `trigger_explosion()`（标准桶不响应，见规则 9）。
   - `action_id < 0` 时由 #5 在源头调 `CombatEventBus.allocate_action_id()`（除非外部注入，如激光）。
9. **可触发桶的伤害来源（Pillar 3 硬约束）**：标准爆炸桶**只被玩家来源引爆**——玩家主炮、玩家反弹弹（Duang）、玩家激光、玩家冲撞（RAM）、以及玩家触发的连锁爆炸（instigator 为玩家）。敌人发射的弹体、敌人的爆炸、敌人冲撞命中标准桶时，**不引爆**：弹体按其自身规则被桶的 `EXPLOSIVES` 碰撞体**阻挡/消耗**，同时播放火花 + 桶身轻微晃动反馈，向玩家表明"这桶对敌人火力免疫"，但桶**不受伤、不毁血、不销毁**（无 HP）。这防止"躲桶后等敌人自己开炮炸队友"的零操作被动打法，强制玩家主动点燃（服务 Pillar 3）。敌人互爆桶作为 post-MVP 的**视觉区分变体**（如红色敌用桶，有独立 HP 与引爆规则）由 Enemy AI (#11) / Destructible Env (#16) 定义，不在 MVP 标准桶内。0 伤害外圈涟漪不引爆（连锁只认连锁半径内，保证可预测）。
10. **不查询墙后（遮挡）**：intersect_shape 返回墙后目标，但 #5 对每个候选做一次从爆炸中心到目标的 raycast（mask=WALLS）；若有静态墙体完全遮挡则不伤害（沿用 Damage Resolution 的隔墙判定）。**可破坏环境（Destructible Env #16）与爆炸的交互推迟到 #16 GDD 设计时决定**——MVP 的 F.1 查询 mask 与 F.3 遮挡 mask 均不包含可破坏物层；可破坏墙被爆炸波及后的伤害/遮挡/掉落契约由 #16 拥有，届时再以协调修改纳入（见 OQ-2）。本 GDD 不在 MVP 冻结该契约。
11. **性能（硬上限 + 单一所有者）**：单次爆炸一次 `intersect_shape` + 最多 `max_raycasts_per_explosion`（默认 8）次遮挡 raycast（按距爆炸中心由近及远排序，只对最近的候选做遮挡检查，更远的候选视为不遮挡直接结算）。连锁在同一帧内，受三层硬上限约束：`max_chain_depth`（默认 4，跳数）、`max_total_explosions_per_chain`（默认 32，总爆炸数，阶段二按距源头近→远引爆，超出不爆）、`max_total_raycasts_per_frame`（默认 **512**，7th-pass PF2 由 256 上调；跨所有爆炸共享，超出的候选跳过遮挡检查）。**256 恰为一条满 32 链的 raycast 量（32×8）**，故双人同帧触发第二条满链时它拿到 0 raycast、所有远候选跳过遮挡——墙后桶会被当作可见加入 BFS，破坏遮挡。单次 raycast 远比 `intersect_shape` 便宜，512 可同时支撑两条满链。
   - **预算单一所有者 + 固定帧序（对齐 ADR-0007）**：`remaining_frame_ray_budget`、`remaining_intersect_budget`、`max_damage_dispatch_per_frame`、VFX 帧配额由 ExplosionSystem（系统节点）在每个物理帧起始以 **`process_physics_priority = -100`**（前游戏逻辑层；ADR-0007：-100 前游戏逻辑 / 0 游戏逻辑 / +500 推进结算 / **+800 VFX(#24) 读 `hitstop_triggering`（7th-pass Go2 新增）** / +900 hit-stop 施加 / +1000 Resources）重置；组件不各自持有副本，直接向所有者申领。所有者同时是 `PhysicsQueryWrapper` 在生产路径下取得 `direct_space_state` 的唯一位置（测试时注入替身，见测试缝）。**`process_priority = -100` 是冻结架构常量，不得 Config 化或被任何系统修改。**
   - **调用方优先级契约（硬要求，B7）**：所有**同步**调用 `trigger_explosion()` 的系统（主炮/激光/反弹弹/移动）其物理 `process_priority` 必须 **≥ −100**（即在 ExplosionSystem 重置预算**之后**运行），否则会消费上一帧残留预算导致非确定性。任何 `process_priority < −100` 的系统若需引爆，必须把触发入 ExplosionSystem 的 deferred-physics 队列（由 −100 层排空），不得同步直调。ExplosionSystem 在 **debug 构建**断言：当帧首次同步 `trigger_explosion()` 到达时预算已重置（否则报错并把该触发转入 deferred 队列）；release 不崩溃、只入队。
   - **-100 层三项操作在同一个 `ExplosionSystem._physics_process` 内按固定代码顺序执行（不依赖场景树顺序）**：① **预算重置**（含 `hitstop_triggering` 帧作用域集合清空，见数据契约）→ ② **上一帧积压的延迟伤害信号派发排空**（`combat_damage_resolved`/`combat_entity_died`，HP 已在上一帧扣完）→ ③ **延迟爆炸触发队列排空**（CombatEventBus 回调中入队的 `trigger_explosion`，禁用裸 `call_deferred`）。先派发伤害再排空触发，保证"延迟伤害导致死亡→订阅者入队爆炸"能在同一帧 -100 层排空（1 帧总延迟而非 2 帧）。
   - **`in_detonation_chain` 帧守卫在 −100 层的精确作用域（7th-pass Go1/Q4）**：步骤②信号回调**同步执行**，一个违约的 CombatEventBus 订阅者可能在回调里**直接同步调用** `trigger_explosion()`（而非入队）。为兜住这个窗口，ExplosionSystem 在步骤②**开始前置 `in_detonation_chain=true`、步骤②完整排空后、步骤③开始前置回 `false`**。这样：步骤②期间任何同步直调被入口守卫捕获、断言并转入 deferred 队列；步骤③排空**授权的** deferred 触发时守卫已是 false，不会把合法排空误判为嵌套而无限重新入队。注意守卫**不是**在整个 −100 窗口都为 true（那会让步骤③的合法排空全部被重新 defer、形成死循环）——它精确覆盖步骤②这一个"违约同步触发可能发生"的窗口。
   - **排空期间入队语义（硬要求，B9）**：步骤②的信号回调**同步执行**，其间订阅者新入队的爆炸触发必须在**同一帧**的步骤③排空——deferred 触发队列必须支持"排空期间入队"（不得用步骤③开头快照的迭代器，否则该批触发会被多延迟一帧）。步骤②先于步骤③完整排空伤害信号队列；步骤②期间入队的触发在步骤③开始时已排在队首。步骤③自身排空期间由组件状态守卫 + `in_detonation_chain` 帧守卫（阶段二遍历期间再次置 true，见 `trigger_explosion` 控制流）兜住同步嵌套（见 Interactions 表），违约触发转下一帧。
   - **`intersect_shape` 预算在阶段一 BFS 扩张时即时申领（2026-08-06 复审修正；源头豁免 4th-pass 修正）**：`collect_hits()` 在阶段一 BFS **frontier 扩张循环内**、每次调用前向所有者申领一个 `intersect_shape` 配额；配额耗尽时**立即停止向该方向扩张 frontier**，已纳入的可达集照常结算。**源头桶无条件 `collect_hits()`，不参与配额申领**——它在 `trigger_explosion()` 入口即转 EXPLODING，必须被收集与结算；配额申领只作用于阶段一弹出的后续桶。这修复了配额为 0/配置错误时源头被弹出却永不收集、卡死在 EXPLODING 的静默失败。Config 加载时 **clamp `max_total_explosions_per_chain ≥ 1`、`max_intersect_shapes_per_frame ≥ max_total_explosions_per_chain − 1`**（6th-pass R3：N 个可达桶实际只需 N−1 次 claim，−1 才是紧正确性 floor；旧版 +1 是过度保守的钳位，与 AC-21 不一致，已对齐）。raycast 预算同理在 `collect_hits` 内申领，只对实际查询的桶计数。
   - **作者链永不被静默截断（创意总监裁定，4th-pass 重申；5th-pass 拆分两层）**：这里有两个**不同**的下限，不得混淆：
     - **正确性 clamp（Config 加载时强制）**：`max_intersect_shapes_per_frame ≥ max_total_explosions_per_chain − 1`。这是"不崩溃/不丢源头"的紧正确性 floor——由于源头桶**无条件收集、不申领配额**，N 个可达桶实际只需 N−1 次 claim，故 N=max_total 时至少需要 max_total−1 次配额才不截断（AC-21 覆盖负值/零值）。此层只保证"达到总数上限的链不会因配额为 0 而卡死/丢源头"。
     - **作者化性能不变式（内容门，非 clamp；6th-pass R1 收窄为"单条链"）**：**`max_intersect_shapes_per_frame ≥ max_total_explosions_per_chain + 余量`**（提议默认 **48** = 32 + 16 余量；真实数值 vertical slice 实测）。这保证任何**合法作者布置的单条连锁**（**单条**链可达桶数 ≤ 32）阶段一 BFS 永远拿得到查询配额、整链全部爆炸，并留 16 次余量给同帧其他查询。**注意不变式是"单条链"而非"同帧全局"**：本地双人同帧若触发**两条满上限（各 32 可达桶）连锁**，合计 64 claim > 48——先到链（按 `process_priority` 确定性确定）全爆，第二条 BFS 在配额耗尽处停止扩张、其未及桶保持 IDLE（源头仍无条件爆、已收集桶伤害不裁），并以中性灰 fizzle 反馈。这是**有意接受的罕见边界**（需同一关作者化两个 32 桶簇 + 同帧触发；常见两条 16 链=32 claim 不受影响）。**不在本轮把预算升到 64**：64 次 intersect_shape ≈ 15ms 威胁 16.6ms 帧，须 vertical-slice 实测证明两满链场景足够常见且 64 仍达标后才升级；创意总监拒绝轮询"公平分配"（会把双方高潮都削半）。
     - **该不变式不得通过下调运行时上限来"保性能"**（4th-pass 拒绝了 48→36 / `take_damage` 96 帧的提议——那会破坏承诺）；性能保障来自下方的**作者期 BFS 校验**与 **vertical-slice 实测门**。32 次 `intersect_shape` × 0.12–0.23ms ≈ 3.8–7.4ms（**估算非实测**，密集场景可能更高，vertical slice 定终值）。
   - **密集桶阵是作者违例，由作者期 BFS 校验拦截（4th-pass 强化）**：可达桶数超过 `max_total_explosions_per_chain`(32) 是**关卡设计违例**。注意这并非"10px 密堆"才会发生——按**合理的 64px 桶间距**，depth-4 BFS 即可达约 **41 个可达桶**（"仓库竞技场"式布置会命中上限）。因此**内容管线/关卡评审工具必须对每个放置的桶簇做两阶段 BFS 可达性计算（用作者化的 `chain_radius`/`max_chain_depth`），把单链可达桶数 >32 标为违例**，并给出最小桶间距/最大簇尺寸指南；这是"作者链永不截断"不变式的强制执行点，而非可选建议。不靠运行时砍已作者化的连锁。运行时配额若真的耗尽（违例漏网才会发生），按下一条处理。
   - **配额耗尽时显式但中性的"连锁到这里结束"反馈，绝不静默、也不惩罚感（4th-pass 改；7th-pass 创意总监裁定 #1 区分两类触发）**：当 BFS 因 `max_intersect_shapes_per_frame` 耗尽而停止扩张、或阶段二因 `max_total_explosions_per_chain` 裁掉最远桶时，在**截断点**生成一个**中性灰色 fizzle（无暗闪、无失败/错误音效）**——QA/测试能识别"灰 fizzle = 命中上限/预算"，但玩家读感是"这串连锁自然到头了"而非"我的连锁被打断/失败了"。旧版"短促暗闪 + sizzle 失败音"会训练玩家**回避**密集桶簇，与 Pillar 3（密集聚怪正是目标）相悖，已移除。被跳过的桶保持 `IDLE`，可被后续单独命中引爆。**绝不削减任何已纳入爆炸的伤害。**
     - **7th-pass 裁定 #1 修正 FRAMING**：fizzle 能在**两种**情形下触发，不只是作者违例：(a) **作者违例漏网**（单链可达桶 >32 或查询预算不足）——这是内容管线 BFS 校验本应在作者期拦截的错误；(b) **合法内容的预算冲突**——双人同帧触发两条满上限（各 32）连锁，第二条 BFS 在 48 配额耗尽处停止（这是有意接受的罕见边界，不是作者错误）。两者都放中性灰 fizzle，但**内容管线应对"同一关卡存在两个 ≥24 桶的簇"发 WARNING（不是 violation）**，提示设计师此关可能在双人同帧触发预算冲突；(a) 类 >32 仍是硬 violation。不在本轮把预算升到 64（64×0.23ms≈14.7ms 仅留 1.9ms，须 vertical slice 实测）；创意总监拒绝轮询"公平分配"（会把双方高潮都削半）。
   - **伤害派发预算（只延迟信号，不延迟扣血）**：密集屏同帧 HP 扣血立即完成；CombatEventBus **信号派发**同帧可达约 320 次（派发本身约 2.5–5ms）。`max_damage_dispatch_per_frame` 约束的是**信号派发开销**而非伤害值——超预算时把已纳入爆炸的**伤害事件信号**入队、在下一物理帧 `-100` 层（顺序②）排空；**HP 已在当帧扣完、死亡状态当帧确定、伤害数值/结果不变、不归零、不随机丢弃**，保证确定性与"伤害不裁剪"不变式。具体阈值 vertical slice 实测。
   - **查询结果数组不可复用（Godot 4.x 事实纠正；5th-pass PF-R3 更新陈旧数字）**：`PhysicsDirectSpaceState2D.intersect_shape()` 每次都返回新分配的 `Array[Dictionary]`（物理服务器 API 不接受预分配数组）。可池化的是 `CircleShape2D`、`PhysicsShapeQueryParameters2D`、`PhysicsRayQueryParameters2D` 和 `exclude` 的 `Array[RID]`（清空重填不重分配；仅限主线程 `_physics_process` 内复用，不得跨线程）；**不要**在文档或代码中声称复用结果数组。vertical slice 测量由此产生的 GC/分配压力。**配额封顶后单链最多 `max_intersect_shapes_per_frame`(48) 次 intersect_shape**（旧版"病理 289 查询 × ~40 字典 ≈ 1.15 万字典/帧"是 BFS 配额迁移前的陈旧数字——配额在阶段一扩张时申领后该病理不可能由单链产生；极端情况只剩同帧多条链叠加，由作者化约束 + 内容校验拦截）。
   - **伤害（HP）永不被性能上限裁剪**——只有查询工作量（raycast/intersect 次数）和视觉表现可被裁剪/延迟。VFX（粒子/碎片/焦痕）对象池化，不在伤害帧做重型实例化；视觉效果按 V.2 **跨帧排队**而非降级播放。
   - **Hit-stop 所有权**：爆炸不直接写 `Engine.time_scale`，而是向 `HitStopManager`（见 ADR 待写）提交请求；管理器维护强度栈（**Duang 全冻 > 爆炸全局 0.8× > LASER_BEAM 豁免=无**；MVP **无单体局部档**——该档 4th-pass 移除，Godot 无逐节点 time_scale，单体高伤非致命命中的重量由 #12/VFX/Audio 的反馈包承载，见规则 12），窗口内取最强，被压制的弱档不自动恢复（沿用 ADR-0012 规则）。这同时解决 #5 与 #12 CR-3 step 9 在爆炸 hit-stop 触发条件上的分歧——触发条件由本系统按规则 12 判定后提交，time_scale 写入唯一归 HitStopManager。
12. **Hit-stop 触发条件（爆炸反馈权重，决定权在 #12；局部档 4th-pass 移除）**：**档位的判定由 Damage Resolution #12 拥有**——#5 不计算最终伤害、不知道某次 `take_damage` 是否击杀、也无法可靠统计"命中几个**敌人**"（其查询结果含友方玩家、外圈 0 伤、Dying 实体），因此 #5 **不决定**档位，也**不传递 `explosion_hit_count`**。#5 只做两件事：(a) 每次爆炸调用 `take_damage` 时传入 `damage_type=EXPLOSION`、`feedback_profile`、爆炸位置/depth（以及经 CombatEventBus 发布的 `ExplosionEvent.hit_count` 仅供 **VFX/音频权重**，不参与 hit-stop 判定）；(b) 不在代码路径里写 `Engine.time_scale`。**命中敌人数由 #12 自行统计**：#12 在它独占的最终伤害/死亡结算里，按 frame/batch 统计"受到 >0 伤害的敌人数"（排除友军/自伤/0 伤外圈/Dying），据此判定。#12 在 CR-3 step 9 内，用最终伤害、死亡状态与自统计敌人数向 HitStopManager 提交**一档**请求（不叠加，取最强）。MVP 爆炸 hit-stop 只有**两档**：
   - **全局 0.8× 慢镜 60ms**：本次爆炸**造成至少 1 次击杀，或一次爆炸命中 ≥2 个敌人**（#12 全局爆炸 hit-stop 档）。
   - **LASER_BEAM profile 一律不提交任何 hit-stop**（#3 硬契约：`feedback_profile=LASER_BEAM` 豁免全部 hit-stop，即使击杀或多杀）。
   - **（已移除，4th-pass；5th-pass 具体化反馈包）单体局部轻 hit-stop 档**：早先的"仅命中 1 敌、未击杀、最终伤害 ≥ 25% max HP → 暂停该敌 40ms 但不影响全局/玩家输入"**在 Godot 中无法以可接受复杂度实现**——Godot 无逐节点 time scale，单独冻结一个 RigidBody2D 会破坏碰撞（敌人要么"逻辑冻结但物理滑动"，要么物理冻结导致 tunneling）。该档的**体验目标**（"一炮把精英炸残"的单体桶爆要有重量）改由**反馈包**实现，由 #12 在该条件下触发、VFX/Audio 承载，**5th-pass 冻结具体规格（均为 #12/VFX/Audio 拥有的 Config 旋钮）**：
     - **强化命中闪白**：命中敌人精灵上 2 帧线性白闪到峰值 **alpha 0.75（暖色，激光链冷色）**，随后 **85ms 平滑淡出**（总 ~80–85ms 峰值+淡出）；
     - **boom 瞬态加重**：该次 boom 相对普通爆炸瞬态 **+3dB**，Duang 侧链 **hold 额外 +40ms**（强化那一拍的重量）；
     - **敌人受击僵直/后坐**：敌人 AI **僵直 100ms**（由 #12 在敌人实体上设一个 `stagger_remaining_ms` 标志，AI 决策层每帧递减、>0 时跳过选敌/移动决策；**这是 AI 层标志，不是 process_mode、不是 time_scale、不是物理冻结**——敌人动画播 100ms 受击态、物理继续模拟），并叠加向爆炸反方向 **~8px 后坐冲量**（由 #12 F-9 击退积分器施加，不与全局击退冲突；物理体正常积分，敌人被推开）；
     - **屏震**：该次爆炸的屏震（已有，每帧取最大值，不叠加）。
     这保留了重量感但不引入 per-entity 时间缩放。**7th-pass P2 引擎现实修正**：早先"用自定义 process_mode 暂停 AI+动画但不暂停物理"在 Godot 中**不可行**——`process_mode` 是节点级全有/全无，置 `PROCESS_MODE_DISABLED` 会同时停掉该节点及其子节点的 `_physics_process`（即物理也停），Godot 没有"只停 AI/动画、不停物理"的逐节点细粒度开关；逐节点 `time_scale` 同样不存在。因此僵直改为 **AI 决策层的 `stagger_remaining_ms` 标志 + 100ms 受击动画 + 一个经 #12 击退积分器的小冲量**，物理全程继续模拟（敌人被推、仍可碰撞），只暂停"做决策"这一行为。对应的三个旧 Config 旋钮 `explosion_single_hit_stop_hp_ratio` / `single_hitstop_frequency_gate` / `single_hitstop_ms` **移除**；新增反馈包旋钮（闪白 alpha/duration、boom +dB、僵直 ms、后坐 px）归 #12/VFX/Audio。AC-Exp-42 断言该反馈包在 ≥25% hp 非致命单体命中时触发。若 vertical slice 证明反馈包不足以承载重量，post-MVP 再评估更重的单体停顿方案（届时需 4.6.3 spike 验证可行的引擎机制——不存在简单的 process_mode 退路）。
   - **（已评估并推迟，OQ-7）链级"≥3 敌任意伤害"全局档**：早先提议"一条连锁命中 ≥3 个敌人（即使逐桶 <2 敌、均非致命）也触发全局慢镜"。该缺口真实但狭窄（常见情形已被每桶 ≥2 敌档覆盖），MVP **不加**，改由 OQ-7 遥测决定是否 post-MVP 增补（需 #12 做链级敌人数聚合）。
   - 同帧多爆由 HitStopManager 按强度栈取最强；爆炸 hit-stop 档强度永远低于 Duang 全冻。**HitStopManager 在帧内收集请求、在后游戏逻辑层（`process_priority=+900`，先于 Resources +1000）施加最强一档，绝不在 `_physics_process` 中途内联写 `Engine.time_scale`**（见 ADR 待写）。强度栈为 **Duang 全冻 > 爆炸全局 0.8× > LASER_BEAM 豁免**（无局部档）。

### States and Transitions

爆炸物（Explosive 组件）状态机：

| State | 含义 | 进入 | 退出/转移 |
|---|---|---|---|
| `IDLE` | 可被触发 | 初始；关卡生成 | `trigger_explosion()` 入口状态守卫通过（被玩家武器/激光命中，或被玩家连锁爆炸在连锁半径内波及）→ **入口立即** `EXPLODING`（在任何查询/BFS/`detonate()` 之前，关闭同帧重入窗口）；敌人来源不触发（规则 9）。**状态非 `IDLE` 时 `trigger_explosion()` 立即 no-op 返回**（跨链/跨直调防双爆的首要权威）。 |
| `EXPLODING` | 本帧结算中（查询/伤害/连锁） | 触发，入口立即置位 | **进入即把 `collision_layer` 置 0（跨帧防御纵深）**。**关于同帧可见性（5th-pass 修正措辞）：在当前 Godot 4.6 2D 物理后端上，2D 物理服务器在同一 `_physics_process` 内观察到不会把 `collision_layer` 的改动立即传播给后续 `intersect_shape`（broadphase 不在查询间 flush）——同帧查询仍会返回该桶。但这是观察到的当前后端行为，**不是文档化的 API 保证，补丁可能改变**。** 因此同帧防重入**只依赖组件状态守卫（入口即转态）+ `visited`（instance_id）**，绝不依赖 `collision_layer=0`；它仅用于阻止下一物理帧/其他系统的残留查询。**强制**：组件状态守卫是同帧防重入的唯一权威，**禁止**未来以"`collision_layer=0` 已防重入"为由移除或弱化状态守卫（即使将来观察到同帧立即可见也不得移除）。结算完成 → `DETONATED`（同帧）。 |
| `DETONATED` | 已爆，VFX 已请求，碰撞已禁用 | 结算完成 | world-parented VFX 独立播放，桶节点在同帧末尾 `queue_free()`；不再被触发（状态非 IDLE + visited）。 |

爆炸本身是一帧的瞬时事件，无持续状态；视觉/音效由独立的 world-parented `ExplosionEffect.tscn` 节点承载（类似 LaserBeamEffect），不阻塞伤害，也不依赖桶节点存活（位置/半径在 `queue_free` 前快照）。`collision_layer=0` 在当前 Godot 4.6 2D 后端上**观察到**不会在同帧对后续 `intersect_shape` 生效（这是观察行为，**非文档化 API 保证，补丁可能改变**）；因此正确性**完全**由状态守卫 + visited 保证，不依赖物理 broadphase 时序，且状态守卫不得因任何观察到的 broadphase 行为而被移除/弱化。

**`trigger_explosion()` 入口控制流（6th-pass B4 把 `in_detonation_chain` 守卫从散文固化为伪代码——检查顺序不得调换）：**

```
trigger_explosion(instigator, position, config, action_id=-1, override_batch_id=-1,
                  feedback_profile_override=-1, instigator_position=Vector2.ZERO):
    # (1) CROSS-CHAIN NESTING GUARD — MUST be checked BEFORE any state transition.
    #     ExplosionSystem holds in_detonation_chain=true in TWO windows:
    #       (a) during phase-2 traversal (a barrel's take_damage synchronously
    #           triggers a DIFFERENT barrel), and
    #       (b) during the -100 step ② deferred-damage SIGNAL drain (a CombatEventBus
    #           subscriber synchronously calls trigger_explosion — 7th-pass Go1).
    #     It is reset to false before -100 step ③ so the AUTHORIZED deferred-trigger
    #     drain is not re-deferred into an infinite loop. A nested call in either
    #     window (a contract violation) is caught here and deferred, never nested.
    if owner.in_detonation_chain:
        assert_debug("Nested trigger_explosion() during a detonation chain; deferring.")
        owner.enqueue_deferred_trigger(self, instigator, position, config, action_id,
                                       override_batch_id, feedback_profile_override,
                                       instigator_position)
        return                                     # no state change this frame
    # (2) COMPONENT STATE GUARD — same-barrel reentrancy authority (cross-chain direct
    #     calls, laser hitting a barrel already EXPLODING, etc.). Non-IDLE => no-op.
    if state != IDLE:
        return
    # (3) POINT OF NO RETURN for the source: transition BEFORE any query/BFS/detonate()
    #     to close the same-frame reentrancy window across all of phase 1.
    state = EXPLODING
    detonate(self, instigator, action_id, override_batch_id,
             feedback_profile_override, instigator_position)
```

`owner.in_detonation_chain` 由 ExplosionSystem 在阶段二遍历开始前置 `true`、遍历结束（含中断/早退）复位 `false`；它只兜"对当前链**外**桶的同步嵌套触发"，同桶重入由 (2) 状态守卫权威处理，环由 `visited` 拦截。deferred 触发在下一物理帧 −100 层步骤③排空。

### Interactions with Other Systems

| 系统 | 方向 | 接口契约 |
|---|---|---|
| **Damage Resolution (#12)** | 出 | #5 查询命中后调 `take_damage(EXPLOSION, explosion_distance, explosion_radius, action_id, batch_id, feedback_profile)`；#12 独占 F-7 衰减/内外圈/保底/无敌/友军/自伤。#5 不重复查询、不自己算 factor。 |
| **Charged Weapon (#3)** | 入 | 激光调用 `trigger_explosion(instigator, position, config, action_id, override_batch_id, feedback_profile_override=LASER_BEAM)` 引爆段内桶和终点；#5 把 override 传播到整链。 |
| **Armor Counter (#4)** | 入 | 反弹弹（instigator=弹反玩家）命中桶即引爆，走正常 EXPLOSION profile（反弹弹击杀正常产能）；爆炸 AoE **不可弹反**（#4 已声明）。 |
| **Primary Weapon (#2)** | 入 | 子弹命中检测识别 `EXPLOSIVES` 层时调用 `trigger_explosion()`（而非对桶 `take_damage`）；子弹携带 instigator/action_id。 |
| **Tank Movement (#1)** | 入/出 | 冲撞（RAM）命中桶可引爆；爆炸对玩家/敌人的击退由 #12 计算原始力、移动系统积分。 |
| **Destructible Env (#16)** | 出（推迟） | 可破坏墙与爆炸的伤害/遮挡/掉落契约**推迟到 #16 GDD 设计**（#16 未启动）；MVP 的 F.1/F.3 mask 不含可破坏物层，#5 **不调用**可破坏物的 `damage()`，不冻结该契约（见 OQ-2、Core Rule 10）。 |
| **Enemy AI (#11)** | 出 | 敌人被爆炸伤害/击杀走 #12 信号；敌弹被桶阻挡/消耗（规则 9）；敌人携带的爆炸桶也是 Explosive（post-MVP 变体）。 |
| **VFX (#24)/Audio (#23)** | 出 | 订阅爆炸事件（位置、半径、内圈命中数、连锁深度、profile）；**VFX(#24)/Camera 是屏震聚合点**：每帧收集所有爆炸的 shake 请求取最大值，向 Camera 发一次（不叠加）；播放火球/碎片/焦痕/爆炸声；外圈涟漪单独视觉。**激光引发的爆炸（`feedback_profile=LASER_BEAM`）必须有可学习的视觉标记**（冷蓝内芯/电离放射，不靠音频区分），让玩家识别"此链无奖励"（见 V.2）。 |
| **HUD (#18)** | 出 | 连击/多杀提示由 Resources 经 CombatEventBus 驱动，#5 不直接管 UI；同屏伤害数字由 HUD 合并/封顶（32 链洪水）。 |
| **Local Co-op (#7)** | 出 | instigator 归属决定友军免伤；P1/P2 引爆的桶都不伤到对方（#12 已保证）。爆炸全局 hit-stop 在双人同屏作用于双方（共享英雄时刻语言；"削弱他人触发特效"归入 reduce-motion，不改变模拟）。 |
| **CombatEventBus (ADR-0004)** | 双向 | 源头爆炸前 `allocate_action_id()`（除非外部注入，如激光）、每次爆炸 `allocate_batch_id()`；爆炸内击杀经 #12 发布 `combat_entity_died`，带 batch_id 供 Resources 算连击。**重入契约：CombatEventBus 订阅者禁止在事件回调中同步调用 `trigger_explosion()`；任何爆炸触发必须入队到下一物理帧（由 ExplosionSystem 的 deferred-physics 队列在 `process_priority` 早于游戏逻辑时排空），不得用裸 `call_deferred`（它落在 idle 帧而非物理帧，非确定性），以防遍历中污染 visited/链状态/帧预算。** **防御纵深：ExplosionSystem 维护一个 `in_detonation_chain: bool` 帧守卫**，阶段二遍历期间置 true、遍历结束复位；若该窗口内有同步 `trigger_explosion()` 调用（即违约路径），debug 构建断言报错并把该触发强制转入 deferred-physics 队列（release 不崩溃、只入队），绝不嵌套执行。注意同帧防双爆的**首要**权威是组件状态守卫（非 IDLE 即 no-op，含激光段内跨链直调，见规则 2）+ visited；此帧守卫只兜住"对当前链外的桶同步触发"这一违约嵌套。 |
| **HitStopManager（ADR 待写）** | 出 | 爆炸不直接写 `Engine.time_scale`；按 Core Rule 12 提交全局 0.8×/豁免请求（**局部单体档已移除**），管理器按强度栈仲裁（Duang 全冻 > 爆炸全局 0.8× > 激光豁免）。跨 #4/#5/#12 唯一 time_scale 所有者。 |
| **Config (#26)** | 入 | 所有爆炸数值（radius/damage/chain_radius/chain_depth/屏震/粒子预算；单体高伤反馈阈值归 #12）外部化到 `explosions.tres`。 |

### Data Contracts（实现前冻结）

**爆炸事件 payload（VFX/Audio 订阅，经 CombatEventBus 发布 `explosion_resolved`）：**

```gdscript
class_name ExplosionEvent extends RefCounted
var position: Vector2                 # 爆炸中心世界坐标（桶 queue_free 前快照）
var explosion_radius: float           # 该桶伤害半径
var chain_radius: float
var base_damage: int
var depth: int                        # 阶段一最短跳深度（源头 0）
var detonation_order: int             # 阶段二引爆序号（0-based，音高/色偏递进按此，非 depth）
var batch_id: int
var action_id: int
var feedback_profile: int             # FEEDBACK_PROFILE_EXPLOSION(2) / LASER_BEAM(4)
var instigator_id: int = -1
var instigator_player_id: int = -1
var hit_count: int                    # 本次爆炸命中 damageable 目标总数（仅 VFX/音频权重；
                                      #   NOT hit-stop — #12 self-counts enemies that took >0 dmg）
var inner_ring_hits: int              # 内圈命中数（VFX/屏震权重）
var is_chain_source: bool             # 是否源头爆炸
```

- VFX(#24)/Audio(#23)/Camera 订阅此事件驱动火球/碎片/焦痕/轰鸣/屏震；伤害结算不经此事件（走 `take_damage` 返回的 DamageEvent）。事件为只读，订阅方禁止修改。
- **Hit-stop↔VFX frame-1 握手（4th-pass 固定发布时序；5th-pass B8 定义存储/生命周期）**：#12 在最终伤害结算中判定某爆炸触发全局 hit-stop 后，经 CombatEventBus 设一个 `hitstop_triggering` 标记，**该标记只携带 `batch_id`**（#12 能拿到的唯一标识——它在 `take_damage()` 形参中收到 batch_id，但**不持有 `detonation_order`**，那是 #5 阶段二排序产物）。
  - **存储契约（B8；6th-pass B3 加硬时序；7th-pass Go2 固定 VFX 读取优先级）**：`hitstop_triggering` 是 CombatEventBus 上一个**帧作用域 `Set<int>`（batch_id 集合）**，#12 在 `take_damage()` 最终结算中 `add(batch_id)`；**由 ExplosionSystem 在每个物理帧 −100 层步骤①（预算重置时）清空**（早于步骤②信号排空、早于任何游戏逻辑触发）；VFX(#24) 在**帧末**排空时只读查询，不跨帧持有。它不是事件、不是信号、没有载荷，仅一个"本帧哪些 batch 触发了全局 hit-stop"的只读集合。
    - **MUST（硬时序）**：hit-stop 档位判定与 `hitstop_triggering.add(batch_id)` 必须在**帧 N 的 `take_damage()` 同步执行路径内**完成（即 HP/DYING 当帧变更的同一段调用里），**绝不可**随 `combat_damage_resolved`/`combat_entity_died` 信号派发延迟到帧 N+1 的 −100 步骤②。原因：信号派发受 `max_damage_dispatch_per_frame` 约束可入队下一帧；若 Set.add 也跟着延迟，帧 N 末 VFX 排空时读不到该标记，触发全局 hit-stop 的爆炸其 VFX 就错过了 frame-1 启动。**信号派发可延迟，档位判定与 Set 写入不可延迟。**
    - **`Set.add` 必须是同步集合写入（7th-pass Q3，AC-05b）**：`hitstop_triggering` 是普通同步 `Set[int]`，`add(batch_id)` 在 `take_damage()` 内立即生效（不是信号、不是 deferred 调用、不下一帧）。测试缝 `hitstop_set_write_frame` 记录每个 batch_id 被 add 的物理帧号；AC-05b 断言它**恒等于**该 batch 的 `take_damage` 所在帧 N，绝不为 N+1。
  - **阶段二每引爆一桶的固定顺序为：(1) `apply_collected_hits()`（内部对每个目标同步 `take_damage`，HP 立即变更、#12 在其中向该 Set `add(batch_id)`）→ (2) #5 发布该桶的 `ExplosionEvent`（含 `batch_id` 与 `detonation_order`）→ (3) 引爆下一桶。** 因此当 VFX(#24) 队列在**帧末**排空时，所有本帧 `ExplosionEvent` 均已发布、对应的 `hitstop_triggering` 标记也已置位；VFX 用 batch_id **join 同帧 `ExplosionEvent`** 解析出 `detonation_order`，再按 `(hitstop_triggering desc, detonation_order asc)` 排序，保证触发全局 hit-stop 的爆炸其 VFX 在 **frame-1** 启动（不为还看不见的爆炸慢镜）。排序键由 VFX 侧 join 得到，而非 #12 越权持有 detonation_order。#5 不决定档位，只暴露排序键与测试缝（`hitstop_triggered_orders`：记录触发全局 hit-stop 的 batch_id 集合，VFX 侧 join 后可断言其 frame-1 启动）。
  - **VFX(#24) 读取优先级固定为 `process_priority=+800`（7th-pass Go2）**：VFX 在 `_physics_process(delta)` 中读 `hitstop_triggering` 并排空其队列，必须排在游戏逻辑（0，写 Set/发 ExplosionEvent）**之后**、HitStopManager 施加 time_scale（+900）**之前**、Resources 结算（+1000）之前。这样 +800 时本帧所有 `add(batch_id)` 与 `ExplosionEvent` 均已落定、VFX 能 join 到完整集合，而 time_scale 尚未施加（VFX 自己用 unscaled 时间排 stagger，不受影响）。这个优先级是冻结架构常量，与 −100 重置、+900 施加一起构成帧序闭环。

**连锁中断事件（作者违例才触发，VFX/Audio 订阅）：**

```gdscript
class_name ChainInterruptedEvent extends RefCounted
var source_position: Vector2          # 源头位置
var truncation_position: Vector2      # BFS 扩张停止 / 最远裁剪点
var reason: int                       # 0=INTERSECT_BUDGET, 1=TOTAL_CAP
var reached_count: int                # 已纳入爆炸数
var attempted_count: int              # 尝试扩张/排序的可达桶数
```

- 当 `max_intersect_shapes_per_frame` 在 BFS 中耗尽或 `max_total_explosions_per_chain` 裁掉最远桶时发布；VFX/Audio 在截断点播放**中性灰色 fizzle（无暗闪、无失败/错误音效）**——QA/测试可识别"灰 fizzle = 命中上限/预算"，但玩家读感是"连锁自然到头"而非"被打断/失败"。**绝不静默，也不带惩罚感**（该事件只在作者违例漏网时触发，正常出货内容不应见到）。合法作者链（≤32 可达桶、查询预算充足）不触发此事件。

**`explosions.tres`（`ExplosionsConfig` Resource）字段：**

| 字段 | 类型 | 说明 |
|---|---|---|
| `explosion_radius` | float | 桶默认伤害半径（每桶可在场景中覆盖） |
| `base_damage` | int | 桶默认基础伤害（或由 `barrel_damage_ratio × MAIN_GUN_SINGLE_SHOT` 派生，#2 联动） |
| `barrel_damage_ratio` | float | 默认 1.67 |
| `chain_radius` | float | **绝对像素值**；内容管线默认烘焙为 0.8×radius，#5 运行时不计算 inner_radius |
| `max_chain_depth` | int | 默认 4（源头值封顶全链） |
| `max_total_explosions_per_chain` | int | 默认 32 |
| `max_raycasts_per_explosion` / `max_total_raycasts_per_frame` | int | 8 / **512**（7th-pass PF2：256 为单条满链 32×8，第二条同帧链拿 0 raycast→墙后桶误入 BFS；512 支撑双人双满链） |
| `max_intersect_shapes_per_frame` | int | 提议默认 **48**（=32 + 16 余量）；vertical slice 实测终值。**不变式：≥ `max_total_explosions_per_chain` + 余量**，保证作者链不被截断；在 BFS 扩张时申领，耗尽则停止扩张并发连锁中断事件（Core Rule 11） |
| `max_damage_dispatch_per_frame` | int | vertical slice 测定（只约束信号派发开销，HP 当帧扣完） |
| `hitstop_ms` | int | 60（全局 0.8× 档；**局部单体 hit-stop 档已移除**——单体高伤非致命命中的重量由具体化反馈包承载：闪白 alpha 0.75/85ms、boom +3dB/hold+40ms、僵直100ms/后坐8px，见 Core Rule 12；旋钮归 #12/VFX/Audio，无 #5 time_scale 旋钮） |
| `shake_magnitude` / `shake_duration` | float/int | ±5px / 300ms（shake 计时器用 **unscaled delta**，不被 0.8× hit-stop 拉长） |
| `max_concurrent_explosions` / `max_alive_particles` / `max_scorch_decals` | int | 8 / 1536 / 128 |
| `vfx_chain_launch_interval_ms` / `vfx_chain_tail_interval_ms` | int | 连锁 VFX 跨帧启动间隔（**5th-pass 两段**：前 8 爆 ~33ms 落在 30–50ms；第 9 爆起 ~10ms；unscaled；约 60FPS 下 2 帧/爆，**非帧内子帧**；满 32 爆 ≤500ms，见 V.2） |
| `max_real_booms` / `boom_peak_dbfs` / `boom_pad_normal_db` / `boom_pad_duang_db` | int/float | 6（第 7+ 静音）/ **-14.5（DAW 烘焙真峰值，5th-pass 保留）** / **-1.0（常态永久 pad）** / **-3.0（Duang 首 ~32ms 瞬态总衰减）**。侧链一块 ~21ms 延迟（`audio/driver/buffer_length` 默认1024@48kHz）由瞬态 ducking 吸收；子总线挂 stock `AudioEffectLimiter`（ceiling -1dBFS，实测采样间削波则降 -2dBFS）——Godot 无 1ms-attack/true-peak 原生限制器 |
| 爆音层语音上限 | int | boom≤6 / 金属破碎≤3 / 外圈噗≤2 / 连锁音高≤2（5th-pass B13；全局 SFX 语音预算 32） |
| `large_chain_area_threshold` | float | **0.10（屏幕面积 10%）**；当活跃火球（屏幕空间圆，半径=该爆 explosion_radius 的投影）的**累计覆盖面积**超过屏幕面积 10% 时，对后续爆炸启用亮度滚降（W3C 2.3.1 大面积闪烁阈值）。面积=所有活跃火球圆的屏幕投影并集，**MVP 固定用 32×32 屏幕网格采样近似**（把每个火球**圆**光栅化到 32×32 网格、标记被圆覆盖的 cell，计点亮 cell 占比；**6th-pass B2 修正：不是只标记圆心所在 cell——那会让 32 火球仅占 32/1024≈3.1%，10% 阈值永远不可达、亮度滚降永不触发**；不使用边界盒求和——它对重叠圆过计 2–4 倍；见 V.5） |
| `chain_brightness_rolloff_start` / `chain_brightness_rolloff_floor` / `chain_brightness_rolloff_span` | int/float | **第 9 爆起（start=8 全亮）** / **0.3（最低 30% 亮度）** / **8 爆跨度**；滚降系数 `mul = clamp(1.0 - max(0, detonation_order - start)/span, floor, 1.0)`，线性叠加到该爆全部 additive 粒子/闪光的 alpha 上（首爆全亮作为兑现时刻保留），从全局 additive 预算取 alpha |

**`ExplosionEffect.tscn` 接口（world-parented 池化 VFX 根节点）：**
- `play(event: ExplosionEvent, variant: int) -> void`：variant = 0 暖色普通 / 1 冷蓝激光链；从对象池取出、按 event 快照播放、结束归还（`one_shot` 粒子延迟到 `emitting==false` 回收）。
- 不持有伤害逻辑、不依赖桶节点存活；位置/半径在 `play()` 时快照。

## Formulas

爆炸距离衰减**不在 #5 定义**——#5 只把原始 `distance` 和该桶的 `explosion_radius` 传给 #12，由 #12 的 F-7 `explosion_distance_factor`（内圈 80% 线性衰减、外圈无伤害、1px epsilon、内圈保底 1 伤）独占计算。#5 只负责命中查询、连锁传播和遮挡。

### F.1 爆炸命中查询

The explosion hit query uses the Godot 4.6 object-based query API (`PhysicsShapeQueryParameters2D`), with `collide_with_bodies=true` so body-based damageables (CharacterBody2D/StaticBody2D tanks) are hit, and `exclude` as an `Array[RID]` (NOT Node references). Barrels are static bodies on the EXPLOSIVES layer but have NO DamageableComponent.

> **Godot 4.x API note (AC-Exp-25):** `Transform2D(0.0, position)` (the old 2-arg rotation+origin constructor) was **removed in Godot 4.0**. Use `Transform2D.IDENTITY.translated(position)` (or the 4-arg form). `intersect_shape` returns an `Array` of Dictionaries with keys `collider`/`rid`/`shape` and does NOT return collision point/normal, so use `target.global_position`.

```
# F.1 has two entry points (see F.2):
#   collect_hits(explosive)        -> runs the query ONCE, returns a sorted HitResult
#                                    { damageables:[(target,d,profile)...], chain_neighbors:[nodes] }
#                                    NO take_damage, NO batch allocation, NO VFX.
#   apply_collected_hits(result, batch_id) -> replays damageables through take_damage + VFX/audio,
#                                    no second intersect_shape.
# Cached per-component (see V.5): CircleShape2D and params reused, only radius/transform mutated;
# exclude RID array cleared/refilled (not reallocated) each query.
shape.radius = explosion_radius
params.shape = shape
params.transform = Transform2D.IDENTITY.translated(position)   # Godot 4.x — NOT Transform2D(0.0, position)
params.collision_mask = ENEMIES | EXPLOSIVES | PLAYERS
params.collide_with_areas = true
params.collide_with_bodies = true
params.exclude = [explosive_node.get_rid()]
hits = space_state.intersect_shape(params)                    # via PhysicsQueryWrapper owner

ray_budget = min(max_raycasts_per_explosion, owner.remaining_frame_ray_budget)
candidates = sort hits by (distance(position, h.collider.global_position), tie_break_key(h.collider))
# tie_break_key(id) = get_instance_id() in production; in test_mode returns the injected
# tie_break_id (6th-pass B1 fix — MUST match phase-2 ordering at F.2 so AC-11b raycast-order
# tests are deterministic, not flaky on runtime instance_id assignment)

var result := HitResult.new()
for i, h in enumerate(candidates):
    var target: Node2D = h.collider
    if not is_instance_valid(target): continue
    d = max(position.distance_to(target.global_position), 0.0)
    var occluded := false
    if i < ray_budget:
        owner.remaining_frame_ray_budget -= 1
        occluded = is_occluded(position, target, explosive_node)                    # F.3
    if occluded:
        continue   # takes NO damage AND is NOT a chain neighbor (over-budget far targets skip occlusion)
    if target.is_in_group("explosive") and d <= chain_radius:
        result.chain_neighbors.append(target)       # BFS dedups via depth_of; F.2 does not rely on a local visited
    if target.is_in_group("damageable"):
        result.damageables.append({target, d})

# apply_collected_hits(result, batch_id, feedback_profile_override=-1)  [replay, no query]:
#   # 7th-pass E2: feedback_profile_override is an EXPLICIT parameter threaded from
#   # detonate() (which holds the chain's override snapshot), not read from a closure
#   # or member — a missed threading would make a laser-chain's non-source barrels
#   # revert to FEEDBACK_PROFILE_EXPLOSION and generate energy (infinite-loop hole).
#   for each (target, d):
#       # Phase-2 side effects (an EARLIER barrel's take_damage in this same chain)
#       # can queue_free a target between phase-1 collection and replay. Barrels are
#       # guarded separately; damageable targets MUST be guarded too or it crashes.
#       if not is_instance_valid(target): continue
#       target.take_damage(base_damage, instigator, source=explosive_node,
#           damage_type=EXPLOSION, hit_position=target.global_position, action_id, batch_id,
#           explosion_distance=d, explosion_radius=explosion_radius,
#           feedback_profile = feedback_profile_override if feedback_profile_override >= 0
#                              else FEEDBACK_PROFILE_EXPLOSION)
#       # HP mutates immediately (same frame). Over-budget CombatEventBus SIGNAL
#       # dispatch may queue to next frame -100, but damage value/result is unchanged.
#       # NOTE: #5 does NOT pass an enemy-hit count; #12 self-counts enemies that
#       # took >0 damage in this batch/frame to decide the global hit-stop tier.
#   then request VFX/audio for this explosion (ExplosionEvent.hit_count is for
#   VFX/audio weight only, NOT hit-stop).
# NOTE: hit-stop tier is NOT decided here — #12 owns it using final damage/death state.
```

> **No DamageableComponent on barrels**: F.1 only replays `take_damage` for hits in the `"damageable"` group. An Explosive barrel has no DamageableComponent, so it takes no damage but can still be a `chain_neighbor` (propagation does not require damageability).
>
> **One query per reachable barrel**: the collect/apply split ensures a barrel is queried exactly once during `detonate()` even though discovery (phase 1) and damage (phase 2) are separate. Do NOT re-run intersect_shape in phase 2.
>
> **Occlusion vs chain coupling**: `if occluded: continue` skips BOTH damage and chain-neighbor collection. Over-budget far targets skip occlusion and ARE damaged/enqueued — explicit perf tradeoff (Core Rule 11), covered by AC-Exp-11.

**Variables:**

| Variable | Symbol | Type | Range | Description |
|----------|--------|------|-------|-------------|
| 爆炸半径 | explosion_radius | float | 16–512 px | 总有效范围（内圈 80% + 外圈 20%）；传给 #12 |
| 内圈半径 | inner_radius | float | = explosion_radius × 0.8 | 有伤害区，**由 #12 F-7 计算**（#5 不持有此值） |
| 连锁半径 | chain_radius | float | 0–256 px | 能引爆下一桶的最大距离。**绝对 Config 像素值**，由内容管线按 `0.8 × explosion_radius`（= inner_radius）烘焙为每桶/全局默认；#5 运行时不计算 inner_radius（那是 #12 F-7 的职责），故"默认 = inner_radius"是内容创作约定而非运行时赋值。可独立配置；0 = 不连锁 |
| 基础伤害 | base_damage | int | ≥0 | 爆炸中心满伤（距离 0） |
| 距离 | d | float | ≥0 | 目标到爆炸中心像素距离（原始值，传给 #12） |
| 每爆遮挡预算 | max_raycasts_per_explosion | int | 0–∞，默认 8 | 最近的 N 个候选做遮挡 raycast，更远的视为可见 |
| 帧遮挡预算 | remaining_frame_ray_budget | int | 0–512（默认；7th-pass PF2 由 256 上调） | 单帧跨所有爆炸共享的 raycast 上限 |

**Output Range:** 0 到 base_damage（经 #12），内圈任何非无敌非友军命中至少 1 伤，外圈 0 伤 + Tier B 涟漪。

### F.2 连锁传播（两阶段：最短跳 BFS → 距源头排序，同帧）

**为什么不能用单遍最小堆（2026-08-05 /design-review #3 修正）**：早先的单遍 min-heap 以 `(distance_from_source, instance_id)` 为键、在父节点出堆时把邻居以 `depth+1` 入堆、`visited` 在出堆时才置位。问题：一个桶可经多条路径到达——一条几何更近但因墙体遮挡需绕路（跳数大），另一条几何稍远但跳数更短。由于堆按**距离**出堆，近但绕路的父节点可能先出堆，给目标分配一个过大的 depth，使它在深度守卫处被错误裁剪，而它本有一条合法的更短路径。AC-Exp-07 的线性无墙链抓不到此 bug。因此拆成两阶段：

- **阶段一**纯做可达性 + **最短跳深度**（BFS 按层扩展天然给出最短跳数），只判断"在不在连锁半径内、有没有墙挡、超不超源头深度上限"，**不引爆、不分配 batch、不造成任何副作用**。
- **阶段二**把阶段一确定的可达桶按距源头距离排序后逐桶引爆，负责总数裁剪与确定性顺序。

```
detonate(source_explosive, instigator, action_id, override_batch_id,
         feedback_profile_override, instigator_position):
    source_pos  = source_explosive.global_position
    source_max  = source_explosive.max_chain_depth      # caps WHOLE chain (source's value)
    source_id   = source_explosive.get_instance_id()
    # source was set to EXPLODING by trigger_explosion() ENTRY (before detonate()),
    # closing the same-frame reentrancy window across all of phase 1.
    var bfs_truncated := false                          # authoring-error budget stop (≠ total cap)
    var truncation_position := source_pos               # 6th-pass B5: fizzle point (defined for both reasons)

    # ---- PHASE 1: BFS by hop depth. ONE intersect_shape per reachable barrel,
    #      COLLECT hits (no side effects) and discover explosive neighbors.
    # BFS (FIFO by layer) guarantees the first time a barrel is reached IS its
    # shortest hop path; depth is independent of distance ordering.
    # BUDGET IS CLAIMED HERE, inside the frontier loop: each collect_hits() takes one
    # intersect_shape quota from the owner. If the quota is exhausted, BFS stops
    # expanding in that direction immediately (bfs_truncated). The invariant
    # max_intersect_shapes_per_frame >= max_total_explosions_per_chain + margin
    # guarantees an authored chain (<=32 reachable) is NEVER truncated here.
    var depth_of := {}                                     # instance_id -> int
    var collected := {}                                    # instance_id -> F.1 hit-result (targets+neighbors)
    var frontier := [(source_explosive, 0)]
    depth_of[source_id] = 0
    # SOURCE IS COLLECTED UNCONDITIONALLY (4th-pass fix): it was set EXPLODING at
    # trigger_explosion() entry and MUST detonate even if the intersect quota is 0
    # or misconfigured. The quota claim only gates barrels popped AFTER the source.
    collected[source_id] = collect_hits(source_explosive)  # claims ray budget; NO quota claim
    while frontier not empty:
        (explosive, depth) = frontier.pop_front()
        var eid := explosive.get_instance_id()
        if eid == source_id:
            hit = collected[source_id]                     # already collected unconditionally above
        elif not owner.claim_intersect_quota():           # budget exhausted DURING expansion
            bfs_truncated = true
            # This popped barrel was NOT collect_hits()'d (not in `collected`), so it
            # stays IDLE and is not detonated this chain — triggerable separately later.
            # Already-collected barrels (incl. the source) still detonate as-is.
            # 6th-pass B5: BFS-truncation fizzle point = THIS popped (uncollected) barrel.
            truncation_position = explosive.global_position
            break                                         # stop; collected set detonates as-is
        else:
            # COLLECT-ONLY variant of F.1: one intersect_shape, occlusion raycasts,
            # sorts candidates; records damageable targets + in-chain-radius explosives,
            # but calls NO take_damage and allocates NO batch.
            hit = collect_hits(explosive)                  # claims ray budget from owner
            collected[eid] = hit
        if depth >= source_max: continue                    # children would be depth+1 > source_max
        for neighbor in hit.chain_neighbors:               # occlusion-aware, in chain_radius, "explosive" group
            nid = neighbor.get_instance_id()
            if nid in depth_of: continue                    # already reached at <= this depth (BFS)
            depth_of[nid] = depth + 1
            frontier.push_back((neighbor, depth + 1))
    # depth_of now holds every barrel reachable within source_max hops at MINIMUM depth
    # (or a budget-bounded prefix if bfs_truncated); collected holds their query results.

    # ---- PHASE 2: order by distance-from-source, apply total cap, detonate ----
    var order := sort depth_of.keys by
        (source_pos.distance_to(node_of(id).global_position), tie_break_key(id))
        # distance asc; tie-break key = instance_id in production, injected tie_break_id in test_mode
    chain.exploded_count = 0
    chain.visited = {}                                     # detonation guard for THIS chain
    var total_capped := false
    for id in order:
        if chain.exploded_count >= max_total_explosions_per_chain:
            total_capped = true
            # 6th-pass B5: TOTAL_CAP fizzle point = the FIRST cut barrel (farthest that
            # didn't detonate), NOT the last detonated. Valid because `order` is
            # distance-ascending, so the first id to hit the cap is the nearest cut barrel.
            if is_instance_valid(node_of(id)):
                truncation_position = node_of(id).global_position
            break                                          # cut farthest rest (no damage for them)
        explosive = node_of(id)
        if not is_instance_valid(explosive): continue      # freed mid-frame
        # A barrel popped AFTER the BFS quota broke was added to depth_of when enqueued
        # but never collect_hits()'d. It stays IDLE and is detonable later — skip it here.
        if not collected.has(id): continue                  # not collected (quota-failed barrel)
        # source is ALREADY EXPLODING (set at entry); children must be IDLE.
        if id != source_id and explosive.state != IDLE: continue   # COMPONENT-LEVEL guard (cross-chain double detonation)
        if id in chain.visited: continue
        # ---- POINT OF NO RETURN ----
        explosive.state = EXPLODING                        # children IDLE->EXPLODING (source already EXPLODING)
        chain.visited[id] = true                           # BEFORE any side effect
        chain.exploded_count += 1
        batch_id = override_batch_id if (override_batch_id >= 0 and chain.exploded_count == 1) \
                   else CombatEventBus.allocate_batch_id()
        # apply_collected_hits mutates HP immediately (same frame); over-budget CombatEventBus
        # signal dispatch may queue to next frame -100, results unchanged.
        # #12 self-counts enemies (>0 dmg) for hit-stop tier; #5 passes no hit count;
        # #12's hitstop_triggering.add(batch_id) happens SYNCHRONOUSLY inside take_damage (B3).
        apply_collected_hits(collected[id], batch_id,
                             feedback_profile_override)     # replay: take_damage + VFX/audio requests, NO second query
                                                            # 7th-pass E2: thread chain override so EVERY barrel in a
                                                            # laser chain emits feedback_profile=LASER_BEAM(4)
        # 6th-pass B6: publish ExplosionEvent AFTER apply_collected_hits (so #12 has already
        # added this batch_id to hitstop_triggering), BEFORE the next barrel — the fixed
        # order VFX(#24) joins on at frame-end to resolve detonation_order for frame-1 launch.
        publish_explosion_event(ExplosionEvent.new(
            position=explosive.global_position,
            explosion_radius=explosive.config.explosion_radius,
            chain_radius=explosive.config.chain_radius,
            base_damage=explosive.config.base_damage,
            depth=depth_of[id],
            detonation_order=chain.exploded_count - 1,     # 0-based, just incremented
            batch_id=batch_id,
            action_id=action_id,
            feedback_profile=feedback_profile_override if feedback_profile_override >= 0
                              else FEEDBACK_PROFILE_EXPLOSION,
            instigator_id=instigator.get_instance_id() if is_instance_valid(instigator) else -1,
            instigator_player_id=instigator.player_id if is_instance_valid(instigator) else -1,
            hit_count=collected[id].damageables.size(),   # VFX/audio weight ONLY (not hit-stop)
            inner_ring_hits=count_inner_ring(collected[id].damageables),
            is_chain_source=(id == source_id)))
        explosive.state = DETONATED                        # settlement complete; queue_free at frame end

    # ---- NEVER SILENT TRUNCATION ----
    # Either stop condition firing means an AUTHORING VIOLATION (reachable barrels
    # exceeded the authored max / query budget). Emit explicit "chain interrupted"
    # feedback at the truncation point so players/testers see it, not a vanishing chain.
    if bfs_truncated or total_capped:
        # truncation_position was set: for INTERSECT_BUDGET it is the popped-but-uncollected
        # barrel; for TOTAL_CAP it is the first (nearest) cut barrel (6th-pass B5).
        request_chain_interrupted_vfx_audio(source_pos, truncation_position)
```

**辅助函数（7th-pass R3：此前 `count_inner_ring` 被调用但未定义）**：`count_inner_ring(damageables)` = `damageables.count(func(h): h.d <= explosion_radius * 0.8)`，即统计原始距离 `d` 在内圈半径（`explosion_radius × EXPLOSION_INNER_RATIO=0.8`）以内的伤害目标数，用于 `ExplosionEvent.inner_ring_hits`（VFX/屏震权重，不参与 hit-stop 判定）。注意 #5 只用几何 `d <= radius×0.8` 计数（这是稳定的几何谓词），不调用 #12 的 factor/保底逻辑；#12 仍独占 F-7 的实际伤害/内外圈裁决。

**阶段一边界**：`collect_hits` 是 F.1 的"只收集"变体——一次 `intersect_shape` + F.3 遮挡 raycast（**在 BFS frontier 循环内即时申领**帧 ray/intersect 配额），排序候选，记录两类结果：`chain_radius` 内、无墙遮挡的 `"explosive"` 组邻接（供 BFS 继续扩展），以及将在阶段二造成伤害的 `"damageable"` 目标。阶段二只回放、不二次查询，因此**每个可达桶恰好一次 `intersect_shape`**（不是两阶段各一次）。**配额在阶段一扩张时即封顶**：`owner.claim_intersect_quota()` 失败则 BFS 立即停止扩张（`bfs_truncated`），已收集集照常结算。不变式 `max_intersect_shapes_per_frame ≥ max_total_explosions_per_chain + 余量`（提议 48 ≥ 32+16）保证**合法作者化的单条链永不在此被截断**（同帧两条满上限链的边界见 Core Rule 11，第二条会被截断）；只有病理密集桶阵（可达桶 >32，属关卡作者违例）才会触发，且触发后在截断点发"连锁中断"反馈而非静默。被 `max_total_explosions_per_chain` 总数裁掉的远桶同样发中断反馈。遮挡只影响"这一条桶间边"，BFS 因而沿"无遮挡视线"的桶间图找最短路径，与"爆炸绕过墙角但不穿墙传爆"的直觉一致。

**Variables:**

| Variable | Symbol | Type | Range | Description |
|----------|--------|------|-------|-------------|
| 连锁半径 | chain_radius | float | 0–256 px | 绝对 Config 值（内容管线烘焙为 0.8 × radius）；F.1 用它（非 inner_radius）判定连锁；#5 运行时不计算 inner_radius |
| 源头最大连锁深度 | source_max_chain_depth | int | 0–8 | 用**源头桶**的 max_chain_depth 封顶全链；depth=0..source_max 共 source_max+1 跳，MVP 默认 4 |
| 当前深度 | depth | int | 0..source_max | 每跳 +1；源头 depth=0。代码守卫为 `if depth >= source_max: continue`（在父深度==source_max 时不再入队子节点），等价于"**自身 depth > source_max 的桶不进入可达集**"（子节点会是 source_max+1）。两种表述指向同一不变式。 |
| 连锁总上限 | max_total_explosions_per_chain | int | 1–∞，默认 32 | 一条连锁的爆炸总数硬上限，阶段二距源头排序保证裁掉最远的桶 |
| 批次 ID | batch_id | int | >0 或外部注入 | 仅源头用 `override_batch_id`（≥0，激光终点）；其余每次 `allocate_batch_id()` |
| 覆盖批次 | override_batch_id | int | -1=自分配, ≥0=外部 | 仅激光终点源头爆炸注入独立批次 |
| 触发者位置 | instigator_position | Vector2 | 世界坐标 | 最初触发者位置快照，全链共享，供双人助攻判定（#13） |

**Output Range:** 连锁爆炸数 0..min(可达桶数, max_total_explosions_per_chain=32)，受 depth 与总数双重钳制；同帧完成，不跨帧（伤害）。

**规则：**
- **阶段一 BFS 给最短跳深度**：`depth_of[id]` 是该桶到源头的最短无遮挡跳数，与父节点几何距离/出堆顺序无关（这是相对旧单遍堆算法的核心修正）。源头 `max_chain_depth` 封顶全链：`depth > source_max` 的桶不进入可达集。
- 每跳用**下一个桶自己的** `base_damage`/`explosion_radius`/`chain_radius`，不继承上一桶数值——但 `instigator`、`action_id`、`feedback_profile_override`、`instigator_position`、源头 `max_chain_depth` 全程透传。
- `depth` 从源头 0 起算，允许 depth 0..source_max（source_max=4 → 最多 5 跳含源头；AC-Exp-07 验证 depth=2 时 A/B/C 爆；AC-Exp-28b 验证绕路场景的最短跳正确性）。
- 阶段一已访问（`depth_of`）保证桶两两互引成环不会重复；阶段二 `chain.visited` + **组件状态守卫**防止跨链/跨直调双爆，且防同帧 `queue_free` 导致的 Node 引用失效（出列前 `is_instance_valid`）。
- 激光注入的 `feedback_profile_override=LASER_BEAM` 传播到**每一级连锁和它们的击杀**，是 #3 经济正确性的关键。
- 激光终点源头爆炸传 `override_batch_id`（独立成批）；所有连锁子桶 -1（各自分配）。
- 连锁共享原始 `action_id` 是安全的：Resources 按 **`(action_id, batch_id, target_id, event_kind)`** 去重（5th-pass：旧三元组缺 `batch_id`，会把两个不同桶对同一存活敌人的非致命命中折叠成一次奖励，已升级为 BLOCKING），不同桶命中不同 target 不会被误去重；同一桶（同 batch）对同一 target 的重复命中才折叠。**多桶命中同一存活敌人的非致命伤害分别计奖是预期行为**（每桶是一次独立的技能引爆）；但 LASER_BEAM 链的非致命 `combat_damage_resolved` 也必须按 profile 过滤为零奖励（不只击杀），#13 另设每 target/action_id 能量 failsafe 上限兜底极端情况。
- **阶段二引爆顺序是全局距源头近→远**（距离升序、平局按兜底键升序），不是递归深度优先；这保证 `max_total_explosions_per_chain` 裁剪最远的桶、"前 N 个 VFX"选择确定、AC 可复现。平局兜底键**生产路径为 `instance_id`，test_mode 为可注入的固定 `tie_break_id`**（见测试缝表；4th-pass 修正，生产逻辑不变，仅消除测试对运行时 instance_id 赋值顺序的 flaky 依赖）。注意：引爆顺序用于裁剪与确定性，**不影响深度**（深度已在阶段一固定）。

**Example:** 玩家主炮打爆桶 A（radius 120，damage=`MAIN_GUN×1.67`，chain_radius=96，depth=0），A 连锁半径内有桶 B（radius 100，damage 更低一档）和一个敌人；B 连锁半径内有桶 C。阶段一：depth_of={A:0,B:1,C:2}。阶段二按距源头排序依次引爆 A、B、C：A 对敌人 0–50 伤（按距离）、B、C 各爆；3 次爆炸，3 个独立 batch_id，共享玩家 instigator、instigator_position 和主炮 action_id。若源头是激光（override_batch_id=激光终点批次, feedback_profile_override=LASER_BEAM），则 3 次爆炸的击杀全部带 LASER_BEAM profile、不产能、无 hit-stop，仅源头终点爆炸使用注入的 batch_id。

### F.3 遮挡判定

Uses `PhysicsRayQueryParameters2D` with `Array[RID]` excludes (Godot 4.6 — passing Nodes silently fails).

```
is_occluded(origin, target, explosive_node):
    query = PhysicsRayQueryParameters2D.create(origin, target.global_position, WALLS)
    query.exclude = [explosive_node.get_rid(), target.get_rid()]
    query.collide_with_areas = false
    query.collide_with_bodies = true
    return space_state.intersect_ray(query) is not empty
```

- 只遮挡**静态 WALLS 层**；可破坏环境（Destructible Env #16）在 MVP 不参与爆炸遮挡/伤害，其交互推迟到 #16 GDD（见 OQ-2 / Core Rule 10）。
- 爆炸不因遮挡而中断连锁——遮挡只影响"这一条桶间边/这一个目标"：被墙挡住的桶不会从当前爆炸加入阶段一 BFS 前沿，但仍可被另一侧无遮挡视线的爆炸引爆（连锁传播沿"无墙桶间图"进行，符合"爆炸绕过墙角但不穿墙伤人/传爆"的直觉）。阶段一 BFS 因此正确处理墙体造成的绕路最短跳路径。
- raycast 受 F.1 的 `max_raycasts_per_explosion` / `max_total_raycasts_per_frame` 预算约束；超预算的远候选不做遮挡检查、直接结算（意味着超预算时一面远墙可能无法阻挡传爆——这是显式性能取舍，非 bug，见 Core Rule 11/AC-Exp-11）。

**Example:** 桶在墙后，玩家在墙另一侧打爆另一个桶；intersect_shape 返回墙后桶，但 raycast 见墙→不对桶造成伤害、不把它加入连锁队列。若有桶在墙的同一侧，则正常连锁。

## Edge Cases

- **如果两个爆炸同一帧命中同一目标**：伤害全额叠加，不设上限（鼓励聚怪炸群，Damage Resolution 已规定）；hit-stop 取最大值不叠加；**击退力按距离加权求和（7th-pass P3 合同）**：设第 i 个爆炸对该目标产生的原始击退向量为 `v_i`（来自 #12 F-9，由该爆炸中心指向外）、目标到该爆炸中心距离 `d_i`、该爆炸 `radius_i`，则累加向量 `V = Σ_i ( v_i × clamp(1.0 − d_i/radius_i, 0.2, 1.0) )`，再由 #12 clamp 到位移上限。近爆贡献满权（d=0 → 1.0）、远爆不低于 0.2 权（外圈涟漪仍有轻推，但不会让一堆远爆把目标推飞过近爆）；纯向量和会让多个远爆叠加过冲，纯近爆裁剪又会丢掉外圈推力，距离加权是两者折中。该累加器归 #12（见顶部 blocker #2c），#5 只保证多次 `take_damage` 按距源头顺序同帧提交。
- **如果连锁成环（A 引 B、B 引 A）**：visited 集合保证每个桶每帧只爆一次；B 爆时 A 已 visited，不再回爆。
- **如果连锁深度耗尽但还有桶**：剩下的桶不爆（被 `depth > source_max_chain_depth` 钳制）；它们仍可被后续单独命中引爆。
- **如果连锁总数耗尽但还有桶**：阶段二已引爆 `max_total_explosions_per_chain`(32) 个，后续桶不爆（被总数硬上限钳制，裁掉的是距源头最远的）；它们仍可被后续单独命中引爆。被纳入的 32 个全部造成全额伤害，不裁剪伤害。**触发时在截断点发 `ChainInterruptedEvent`，播放中性灰色 fizzle（无暗闪、无失败/错误音效——4th-pass 改，避免训练玩家回避密集桶簇），绝不静默**。注意：合法作者链可达桶 ≤32 不应触发此情况；正常出货内容由内容管线 BFS 簇校验在作者期拦截（Core Rule 11），触发即漏网的作者违例。
- **如果 BFS 查询预算在阶段一耗尽（作者违例）**：`claim_intersect_quota()` 失败时 BFS 立即停止扩张（`bfs_truncated`），**但源头桶已无条件收集、必爆**；已收集集照常全额结算（伤害不裁剪），配额失败时弹出的那个桶及更远处未及发现的桶保持 `IDLE` 可被后续命中；截断点发中性灰色 fizzle。不变式 `max_intersect_shapes_per_frame ≥ max_total_explosions_per_chain + 余量`(48) 保证作者链不触发。
- **如果 `max_chain_depth=0`**：源头桶爆炸（depth 0），`if depth >= source_max: continue` 使任何子桶不入 frontier，不连锁（仅源头）。这是"不连锁桶"的正确配置；与 `chain_radius=0` 等效但语义不同（depth=0 是深度策略，radius=0 是几何）。
- **如果爆炸中心在墙内/贴墙**：raycast 遮挡正常工作；explosion_radius 不被墙裁剪，墙后目标被遮挡但同象限目标正常受伤。
- **如果玩家引爆的桶波及另一玩家（双人）**：instigator=玩家，#12 友军判定→0 伤害 + Tier C 推开，不造成误伤；连锁爆炸同样继承 instigator 和 instigator_position（供助攻判定）。
- **如果爆炸波及玩家自己**：自伤关闭（Damage Resolution CR-1），0 伤害但有推开力；鼓励贴脸激进打法（Pillar 3）。
- **如果 0 伤害外圈命中桶**：不引爆桶（连锁只认 d ≤ chain_radius，外圈 d > inner_radius ≥ chain_radius 默认），只触发涟漪视觉 + Tier B。
- **如果桶在 EXPLODING/DETONATED 同帧再次被直接 `trigger_explosion()`（跨链/激光段内多桶直调双爆）**：**组件级状态守卫**（仅 `IDLE` 可进入）拦截，no-op 返回，只结算一次。这是首要权威；`chain.visited`（链局部，instance_id 键）负责链内防环；`collision_layer=0` 仅作跨帧防御纵深（2D 物理服务器不保证同帧 broadphase 立即可见，不能作为同帧依据，见 States 表/AC-Exp-29）。
- **如果敌人炮弹/爆炸/冲撞命中标准桶**：**不引爆**（Pillar 3，Core Rule 9）；弹体被桶碰撞阻挡/消耗，播放火花+桶晃动反馈；桶无 HP、不受伤、不销毁。标准桶只响应玩家来源。**跨文件契约**：敌弹/敌方爆炸物的碰撞 mask 必须包含 `EXPLOSIVES` 层，物理阻挡才成立（由 #2 Primary Weapon / #11 Enemy AI 落地，见顶部 blocker #6）。该规则需在玩家首次见到桶时以一次性上下文提示教学（**归 #18 HUD/UX 拥有**：首次遭遇爆炸桶时弹一条上下文提示"敌火无法引爆油桶——自己点燃"，而非 #5 自行弹 UI），避免误以为桶会被敌火引爆。
- **如果 instigator 在连锁结算前被 queue_free**：CombatEventBus 信号用实例 ID 而非 Node 引用；无效 instigator 视为 null（非友军），不崩溃（沿用 #12 is_instance_valid 规则）。visited 用 instance_id 也不受影响。
- **如果 Explosive 没有 DamageableComponent（MVP 所有桶都是如此）**：F.1 只对 `"damageable"` 组目标提交伤害；无 DamageableComponent 的 Explosive 仍可被连锁半径内的爆炸波及而引爆（不提交伤害）。
- **如果激光引爆桶**：该爆炸及其全部连锁击杀带 `feedback_profile=LASER_BEAM`，Resources 据此发放 0 能量/连击/助攻（#3 硬契约）；终点源头爆炸使用激光注入的 override_batch_id，连锁子桶各自分配 batch 但 profile 全为 LASER_BEAM；视觉仍是正常爆炸（但音频用冷色 laser-explosion profile，见 V.4）。
- **如果反弹弹引爆桶**：instigator=弹反玩家，profile=EXPLOSION，击杀正常产能（反弹弹是玩家合法进攻）。**Duang 弹反本身的 +70 能量（`armor_counter_succeeded` 事件）与爆炸击杀能量（`combat_entity_died`）是不同 event_kind，不去重、都发放**——这是两种技能表达（弹反时机 + 把反弹引到桶的走位），不是双 dip bug（见 Resources #13 去重键）。
- **如果 `chain_radius > explosion_radius`**：桶可以连锁到它伤害半径之外的另一个桶（"隔空传爆"，视觉上两个火球不相交却殉爆）。技术上允许、不会崩溃，但**可读性差**，内容管线默认烘焙 `chain_radius=0.8×radius ≤ explosion_radius`；作者确需更大连锁半径时应加可见引线/火花提示，避免玩家无法预测。Config 加载不 clamp 此关系（合法），但关卡评审应标记。
- **如果爆炸在 Dying 实体上**：#12 忽略伤害、不重复死亡流程；爆炸查询可返回 Dying 实体但 take_damage 幂等。
- **如果配置了负/零 radius 或 damage**：Config 加载时 radius clamp 到 EPSILON、chain_radius clamp 到 ≥0（0=不连锁）、damage clamp 到 0（沿用 #12 防除零/负伤规则）；零伤害爆炸只出视觉不造成伤害。
- **如果同屏爆炸过多**：伤害全部结算不裁剪；raycast 受 `max_total_raycasts_per_frame` 预算约束（超预算的远候选跳过遮挡检查）；`intersect_shape` 次数受 vertical-slice 实测门控（Core Rule 11，超预算只少爆更远的桶，不削减已纳入伤害）；**VFX 跨帧排队**（V.2，每帧最多 `max_concurrent_explosions` 个核心火球，其余排到后续帧，核心火球不降级；仅外圈涟漪/刚体碎片等次要元素可按上限裁剪），且首批 VFX 与 hit-stop 对齐、总 VFX 延迟封顶；屏幕震动由 VFX/Camera 每帧取最强一次、命中音 ≤6 叠（沿用 #12 max_concurrent_hit_sounds）、爆炸轰鸣独立 ≤4 路 voice-steal（无逐实例衰减，见 V.4）。
- **如果连锁中两个爆炸同帧命中同一目标**：伤害全额叠加（#12 已规定）；同帧多爆的处理顺序由阶段二距源头近→远、平局按兜底键（生产 `instance_id`，test_mode 注入 `tie_break_id`）升序确定（确定性，不依赖物理查询返回顺序），保证自动化测试可复现。
- **如果 CombatEventBus 订阅者在回调中尝试触发爆炸**：被重入契约禁止（Interactions 表）；必须入 ExplosionSystem 的 deferred-physics 队列，在下一物理帧早于游戏逻辑时排空——**不用裸 `call_deferred`**（它落在 idle 帧而非物理帧，非确定性）。ExplosionSystem 的 `in_detonation_chain` 帧守卫在阶段二遍历期间拦截违约的同步嵌套触发（debug 断言 + 强制转 deferred 队列，release 只入队不崩溃）；同帧双爆的首要权威仍是组件状态守卫 + visited。
- **如果 instigator 在助攻判定远处**：连锁共享的 `instigator_position` 仅用于诊断/双人归属；**助攻近距离判定使用击杀点位置**而非源头快照（长链中队友在远端杀敌处应得助攻，见 Resources #13 协调）。

## Dependencies

### 上游依赖（本系统依赖它们）

| 系统 | 硬度 | 数据接口 |
|---|---|---|
| **Damage Resolution (#12)** | 硬 | `take_damage(EXPLOSION, explosion_distance, explosion_radius, action_id, batch_id, feedback_profile)`；#12 独占 F-7 距离衰减纯函数、内外圈、保底 1 伤、无敌/友军/自伤。#5 只做空间查询、只传原始几何。 |
| **CombatEventBus (ADR-0004)** | 硬 | `allocate_action_id()`/`allocate_batch_id()`；爆炸内击杀经 #12 发布 `combat_entity_died`。 |
| **Config (#26)** | 硬 | 爆炸数值从 `explosions.tres` 读取。 |
| **Tank Movement (#1)** | 软 | 冲撞可引爆桶；击退力由 #12 算出、移动系统积分。 |

### 下游依赖（它们依赖本系统）

| 系统 | 硬度 | 数据接口 |
|---|---|---|
| **Charged Weapon (#3)** | 硬 | `trigger_explosion(instigator, position, config, action_id, override_batch_id, feedback_profile_override=LASER_BEAM, instigator_position)`；#5 必须把 override 传播到整链。 |
| **Armor Counter (#4)** | 软 | 反弹弹命中桶正常引爆；爆炸 AoE 不可弹反（#4 声明）。 |
| **Primary Weapon (#2)** | 软 | 子弹命中检测识别 `EXPLOSIVES` 层即调用 `trigger_explosion()`（非 take_damage）；携带 instigator/action_id。 |
| **Destructible Env (#16)** | 软（推迟） | MVP 不调用可破坏物 `damage()`、不含其层于 F.1/F.3 mask；伤害/遮挡/掉落契约推迟到 #16 GDD（见 Core Rule 10、OQ-2）。 |
| **Enemy AI (#11)** | 软 | 敌人被爆炸伤害走 #12；敌弹被桶阻挡消耗；敌携桶是 post-MVP Explosive 变体。 |
| **VFX (#24) / Audio (#23)** | 硬 | 订阅爆炸事件（位置、半径、内圈命中数、连锁深度、profile）；VFX/Camera 聚合屏震。 |

### 双向一致性检查

- **Damage Resolution (#12)**：#12 独占 F-7、内外圈、explosion_distance/explosion_radius 契约一致 ✅；#5 不重复查询物理空间的所有权规则一致 ✅。**本次修订要求 #12 CR-6 `take_damage()` 签名新增 `explosion_distance: float = -1.0` 与 `explosion_radius: float = 0.0` 两个形参**（#5 只传原始几何，factor 由 #12 计算），使 #5 不必自己算 factor、#12 能正确判定内圈保底 1 伤——这是 #5+#12 协调修改，由 ADR-0013 冻结；#12 现有 prose（行 201）声称爆炸查询所有权与 factor 归属，本次修订让签名与 prose 一致。
- **Charged Weapon (#3)**：action_id 透传、override_batch_id 仅源头独立成批、feedback_profile_override=LASER_BEAM 整链传播——本 GDD Core Rule 8 + F.2 已固化 ✅。
- **Armor Counter (#4)**：爆炸不可弹反、反弹弹（玩家来源）正常引爆桶——一致 ✅。
- **Pillar 3（敌弹不引爆）**：标准桶无 HP、只响应玩家来源、敌弹被阻挡消耗加视觉反馈（Core Rule 9），与 game-concept Pillar 3「主动进攻胜过被动生存」一致 ✅。
- **Destructible Env (#16)**：交互推迟到 #16 GDD，MVP 不调用可破坏物 `damage()`、mask 不含可破坏物层、不冻结契约（Core Rule 10、OQ-2、下游依赖表已修正一致）——避免在 #16 未设计时提前冻结错误接口 ✅。
- **Resources (#13)**：每桶独立 `batch_id` 是正确粒度——每个桶本身是一次爆炸，其击杀按 #13 各得"同次爆炸多杀 +5/杀"，跨桶同帧击杀靠 2.5s 连击窗口串成连击（不要求同 batch_id）。助攻近距离判定使用击杀点位置（非源头 `instigator_position` 快照）——本 GDD 已据此修订 Edge Case，#13 实现时对齐 ✅。
- **Hit-stop 归属**：hit-stop 档位**由 #12 用最终伤害/击杀判定**（#5 不算伤害，无法自行决定档位），#5/#12 都不直接写 `Engine.time_scale`，统一由 HitStopManager（ADR 待写）在 +900 层施加；LASER_BEAM 一律豁免（#3/#12 已锁定），Duang 全冻为最高强度档。MVP 爆炸 hit-stop 仅有全局 0.8× 一档（单体局部档 4th-pass 移除，改反馈包）✅。

## Tuning Knobs

所有数值通过 Config (#26) 外部化，运行时可调。MVP 默认值供原型使用。

| 旋钮 | 符号 | 默认 | 安全范围 | 过高的后果 | 过低的后果 |
|---|---|---|---|---|---|
| 桶爆炸半径 | explosion_radius | 120px | 48–256 | 全屏炸、遮挡失效 | 炸不到聚堆敌人 |
| 桶基础伤害 | base_damage | `MAIN_GUN_SINGLE_SHOT × BARREL_DAMAGE_RATIO` | 10–200 | 桶伤害碾压主炮 | 引爆无意义。**不再用固定 50 占位** |
| **桶/主炮伤害比** | BARREL_DAMAGE_RATIO | 1.67 | 1.2–2.5 | 桶碾压主炮 | 桶不值得用。公式：`base_damage = MAIN_GUN_SINGLE_SHOT × 1.67`，#2 Primary Weapon 落地时按主炮单发伤害联动；桶伤害应显著高于单发主炮但低于满蓄激光（激光是终极兑现） |
| 内圈比例 | EXPLOSION_INNER_RATIO | 0.8 | 0.5–0.95 | 外圈太薄 | 伤害区过大、外圈涟漪无意义（真相源 #12） |
| 连锁半径 | chain_radius | 内容管线烘焙为 0.8×radius（=inner_radius 约定） | 0–256 | 全屏连锁 | 桶连不起来（阶段一用它判定邻接，0=不连锁；**绝对 Config 像素值，#5 运行时不算 inner_radius**）
| 最大连锁深度 | max_chain_depth | 4（源头值封顶全链） | 0–8 | 连锁不可控/性能尖峰 | 没有"一串三"爽感 |
| **单链总爆炸上限** | max_total_explosions_per_chain | 32 | 8–128 | 单帧爆炸过多掉帧 | 大连锁被砍（阶段二裁最远；被纳入的桶全伤害） |
| **每爆遮挡射线** | max_raycasts_per_explosion | 8 | 0–32 | raycast 风暴 | 远目标不查遮挡（默认可见） |
| **单帧总遮挡射线** | max_total_raycasts_per_frame | **512**（7th-pass PF2：256 为单条满链 32×8） | 64–2048 | 单帧 raycast 超预算 | 更多目标跳过遮挡检查；双人同帧第二条满链拿 0 raycast→墙后桶误入 BFS（256 的病），故上调 |
| **单帧 intersect_shape 上限** | max_intersect_shapes_per_frame | 提议 **48**（=32+16 余量），vertical-slice 实测终值 | 32–64 | 物理查询风暴掉帧 | 无上限有掉帧风险。**不变式：≥ `max_total_explosions_per_chain`+余量，保证作者链（≤32）永不截断**；在阶段一 BFS 扩张时申领，耗尽即停止扩张并发连锁中断事件（作者违例），已纳入伤害不裁剪（Core Rule 11/AC-46）。实测前是进 Production 的硬 gate |
| **单帧伤害派发预算** | max_damage_dispatch_per_frame | 待 vertical-slice 实测 | 64–512 次 take_damage | 信号风暴掉帧 | 伤害延迟一帧（结果不变）。只约束派发开销，**绝不裁剪伤害值/丢弃命中**；超额入队下一物理帧 −100 层排空 |
| **单体高伤非致命命中反馈阈值（#12 拥有）** | （归 #12，非 #5 Config） | 0.25×max_hp | 0.1–0.5 | 反馈过滥 | 单发桶爆打精英显得无力。仅命中 1 敌、未击杀、**最终伤害** ≥ max_health×此比例时，由 #12 触发**反馈包**（强化命中闪白+屏震+boom 瞬态加重+敌人僵直），**无 per-entity time_scale**（Godot 无法干净实现局部冻结；4th-pass 移除旧局部 hit-stop 档）。多杀/击杀/≥2 敌走全局 0.8×；LASER_BEAM 豁免 |
| 全局爆炸 hit-stop | hitstop_ms | 60ms（0.8×） | 0–120 | 卡顿 | 爆炸不够重（击杀/≥2 **敌人**触发；非 Duang 全冻；提交给 HitStopManager，不直接写 time_scale）。MVP 只有这一档爆炸 hit-stop（+Duang 全冻/LASER 豁免），无单体局部档 |
| 屏震幅度 | shake_magnitude | ±5px | 0–12 | 晕动症/可读性差 | 爆炸没分量 |
| 屏震时长 | shake_duration | 300ms | 100–600 | 打断节奏 | 无感 |
| **每帧新完整 VFX 上限** | max_concurrent_explosions | 8 | 3–24 | 单帧 VFX 尖峰 | 连锁 VFX 排队太久（**此值门控每帧新启动的核心火球数**，超出排到下一帧，核心火球不降级；首批与 hit-stop 对齐、总延迟 ≤100ms；积压 >48 时临时提到 12/帧吸收尖峰，见 V.2） |
| **最大同时存活粒子** | max_alive_particles | 1536 | 256–4096 | GPU/fill-rate 超预算 | 特效单薄（按全战场所有爆炸 VFX 合计，非每帧发射数；规格密度稳态约 1440） |
| **焦痕池上限** | max_scorch_decals | 128 | 32–1024 | 显存/draw call 泄漏 | 战场不留痕（**智能 LRU：先屏外→再最老；全在屏内时回收到距当前爆炸最远/最老者+10% 应急预留**，MultiMeshInstance2D 合批，instance_count 启动即固定；与 art bible §1 原则三"视野内持久"的差距需 art-director 签核） |
| **真实 boom 复音上限** | max_real_booms | 6 | 4–8 | 声音混乱/削波 | 连锁密度丢失（第 7+ 路静音，不做反效果虚拟化；连锁音高递进承担密度感） |
| **全局 SFX 语音预算** | (Audio #23) | **32**（建议总语音48=32 SFX+8 UI+8音乐） | 24–48 | 语音不足 UI/Duang 被 steal | 留给音乐/UI 太少（极端帧约需32路；独立/高优先 Bus 只影响 steal 顺序、不增槽；配合层上限 boom≤6/金属≤3/噗≤2/连锁≤2） |
| 遮挡射线开关 | occlusion_raycast | true | bool | 关闭→隔墙炸 | 开启→边缘误判 |

**旋钮交互：**
- `explosion_radius` × `chain_radius` 共同决定连锁覆盖；chain_radius 可独立于伤害半径调紧/调松（默认=inner_radius），两者同调大时警惕全屏炸。
- `max_chain_depth`（跳数，阶段一 BFS 最短跳）与 `max_total_explosions_per_chain`（总数，阶段二距源头裁剪）是双重硬保险，共同防止桶阵分支爆炸失控；性能预算上总数上限优先（它直接约束 intersect_shape 次数）。
- 桶伤害正式化为 `BARREL_DAMAGE_RATIO × MAIN_GUN_SINGLE_SHOT`（默认 1.67），随 #2 Primary Weapon 联动；桶显著高于单发主炮（鼓励用桶）但低于满蓄激光（激光是终极兑现）。
- 屏震由 VFX/Camera 每帧取所有爆炸请求的最大值（不叠加）；hit-stop 提交给 HitStopManager，同帧取最强档不叠加（Duang 全冻 > 爆炸全局 0.8× > 激光豁免；**无单体局部档**）。
- raycast 上限把单帧遮挡查询控制在预算内；`intersect_shape` 次数由阶段一边/阶段二实际引爆数决定，开销随重叠体数变化，**必须在 vertical slice 用真实密度 profiling 后定 `max_intersect_shapes_per_frame`**（4.6.3 spike，见 ADR-0013），不能假设恒为常量。

## Visual/Audio Requirements

> 视觉锚点：高清像素重装烟火（art bible §1–3）。爆炸是 Pillar 2 的核心反馈，权重高于主炮命中、低于 Duang 金色全冻（Duang 是全游戏最高感官权重一拍）。坦克轮廓始终清晰，反馈优先于装饰。

### V.1 爆炸 VFX 时间轴（单次，~500ms）

| 时刻 | 时长 | 效果 | 规格 |
|---|---|---|---|
| 0ms | 1–2 帧 | 中心闪光 | 亮白→橙（激光链为冷白→青），≤8px 核心，Additive 但受全局 additive 亮度预算约束（**发射器近玩家 alpha 缩放**，见 V.5，不淹没坦克轮廓）；hit-stop 档位由 #12 按最终伤害/击杀/**自统计敌人数**判定后提交 HitStopManager（击杀/≥2 敌=全局 0.8×；单体高伤非致命=反馈包**无 hit-stop**；LASER_BEAM=无） |
| 0–250ms | 250ms | 火球扩张 | 从 0 扩张到 explosion_radius，橙→红→暗烟，**离散帧像素粒子**（离散尺寸 atlas / 离散缩放步进，避免亚像素缩放糊化；MVP 不用 SDF 圆——Godot 2D 粒子管线不原生支持，见 V.5） |
| 0–300ms | 300ms | 金属碎片 | 混合方案：≤16 片小 RigidBody2D（3–6px，带碰撞，银灰+橙色，200–400px/s，对象池）+ 其余 GPU 粒子（无碰撞）。**刚体碎片在伤害帧（连锁结算同帧）随该爆的 VFX 请求一起生成，全局 ≤16 片/伤害帧**（与火球 VFX 的跨帧排队槽**无关**——火球可排到后续帧，刚体碎片的物理步进预算按伤害帧计数）；同帧超出 16 片的部分回退为无碰撞 GPU 粒子（见 V.5）。 |
| 0–400ms | 400ms | 烟雾 | 灰褐烟团上升，低透明度，不遮挡坦克轮廓 |
| 0ms 起 | 持续 | 焦痕贴花 | 深色圆形焦痕留在地面，~0.8×radius，淡出数秒；从 `max_scorch_decals`(128) MultiMesh 池分配，**智能 LRU（先屏外→最老；全在屏内时回收到距当前爆炸最远/最老者，+10% 应急预留）** |
| 0–300ms | — | 外圈涟漪 | 每个爆炸一个扩散环（在 explosion_radius 处向外），无伤害，视觉提示"差点命中"；非每目标一个；**≤3% additive alpha 或连锁前 8 个后跳过**（避免 32 环叠加糊化） |

**坦克轮廓可读性契约（art bible §1 原则一；5th-pass 标记后处理方案为 EXPERIMENTAL）**：**意向方案 = 后处理轮廓 pass**——坦克渲染到一个 mask，全屏 pass 在所有世界 VFX additive **之上**合成轮廓。这保留世界空间 VFX 的 z 穿插（脚下烟雾、火焰部分遮挡/包裹坦克），同时保证 1536 粒子/32 火球/碎片/烟雾下坦克轮廓 0.1 秒内可辨。因为轮廓 pass 兜底，additive 亮度 cap 只需按玩家近距缩放（不必逐敌人缩放）。
- **⚠️ 5th-pass 引擎现实修正（B6）**：该后处理方案在 Godot 4.6 2D CanvasItem 管线中**不是标准模式，需 4.6.3 spike 验证可行性**——BackBufferCopy 仅限同一 CanvasLayer、SubViewport 会压平 z 穿插、CanvasGroup 无法干净地"只 mask 坦克再在所有内容之上合成轮廓"。在 spike 证明可行前，**顶层 CanvasLayer fallback 应作为主实现预案**（而非确定的次要方案）。
- **MVP fallback（可能升为主方案）= 顶层 CanvasLayer**（坦克在独立 CanvasLayer z≥100，世界 VFX z≤50）：实现更简单、无 render texture、是 Godot 惯用方案，但**所有 VFX 必须设计为渲染在坦克之后/之下**（不能包裹或穿插坦克），且 additive cap **必须改为对所有屏上坦克（玩家+敌人）近距缩放**（fallback 没有 outline 兜底）。
- 最终方案需 art-director / technical-artist 签核（顶部 blocker #7），**并以 4.6.3 spike 结论为准**；VFX 队列与 additive 预算必须遵守所选方案的层级契约，不得用世界 z-index 侥幸覆盖坦克。

### V.2 连锁爆炸可读性

- 伤害同帧结算，但**视觉按引爆顺序轻微错开**，让玩家眼睛能读出"炸成一串"。**5th-pass 深链压缩（B11，创意总监裁定）**：固定 33ms/爆会让一条 32 连锁的 VFX/音频在 frame-1 伤害全部结算后还持续 ~1056ms（约 1 秒），造成严重因果解同步（敌人早死完了火球还在一颗颗冒）。因此 stagger 分两段：
  - **前 8 爆（detonation_order 0–7）**：`vfx_chain_launch_interval_ms` 默认 ~33ms（30–50ms 区间，约 60FPS 下 2 帧/爆）——这是玩家能读出"一串三"的兑现段，保留完整间隔，共约 264ms；
  - **第 9 爆起（detonation_order ≥8）**：压缩到 **~10ms/爆**（约每帧启动多个），24 爆约 240ms；
  - **总时长**：≤8 爆的链 ≤300ms；满 32 爆 ≤500ms。人眼无法逐颗追踪 9–32 爆，压缩尾部不损失可读性，只消除"伤害早结算完、特效拖一秒"的解同步。
  - **≤300ms 是 vertical-slice 回退档（7th-pass 创意总监裁定 #2）**：若 vertical slice 实测 500ms 仍显得因果解同步（火球在敌人早已死亡后继续一颗颗冒），把第 9 爆起间隔进一步压缩使**满 32 爆总时长 ≤300ms**（前 8 爆仍保留 33ms 兑现段不动）。明确拒绝更慢的 ≤600ms 方案——那会加剧而非缓解因果断裂。
  - **已死敌人位置火球快淡出（裁定 #2）**：若一个火球的中心位置对应的敌人在该火球**启动前**已被本链更早的桶击杀（VFX 跨帧排队时这很常见——伤害帧 N 全结算完，火球排到帧 N+3 才启动，而那位置的敌人早死了），该火球**不跳过**（核心火球永不丢弃），但用更快的淡出曲线（扩张+消散压缩到 ~150ms，而非标准 250ms），避免"对着一具尸体慢吞吞放火球"的违和。判定用 VFX 启动帧查询目标存活状态（只读，不影响模拟）。
  - 这个两段间隔由 VFX(#24)/Audio(#23) 按 `detonation_order` 应用（音频 `playback_time` 同此曲线，见 V.4），不改变同帧伤害结算。
  - **4th-pass 引擎事实纠正（保留）**：33ms ≈ 60FPS 下的 2 帧，"在一个 16.67ms 帧槽内做 33ms 子帧错开"物理上不可能；stagger 是**跨帧**目标启动间隔（unscaled 计时器），不是帧内子帧。`max_concurrent_explosions`(8) 是**每帧突发上限**（单帧最多新启动几个核心火球），用于非连锁突发与过载吸收，**不是**"容纳 stagger 的槽"。过载条款（积压 >48 时提到 12/帧）通过多启动来加快吸收积压，但**绝不丢弃核心火球**。
- 连锁深度 ≥2 时，每爆火球色调略向品红/亮偏移（**不向纯白偏移**，避免与玩家受击闪白、Duang 金色冲突）、音高略升，强化"越连越猛"。**连锁品红色值锁定 `#FF6B9D`（暖粉品红）**——不得使用 art bible 里为 Duang/特殊用途保留的"Special Purple" `#8B5CF6`（蓝紫），两者色盲可辨且色相不冲突。
- 连锁计数浮字（"×3 CHAIN"，见 UI）。
- **激光引发的爆炸有可学习的、色盲可辨的视觉标记**（不靠音频也不只靠色相）：`feedback_profile=LASER_BEAM` 的爆炸火球内芯用冷蓝/青白色而非橙红，**并加一个区别于普通圆芯的形状标记**（六边/菱形内芯，或电离放射纹由外向内汇聚而非向外放射），同时保留等量级火球与低频冲击（不做"小一圈/无分量"）。让玩家（含红色觉/绿色觉障碍）几次后能识别"这是激光链，无能量/连击"，避免以为经济系统 bug；也服务听障玩家（无障碍）。
- **VFX 跨帧排队（核心火球不降级）+ 首批对齐 hit-stop + 过载条款**：连锁所有爆炸的伤害都在同帧全额结算；VFX 请求按 F.2 爆序收集到队列，由 VFX(#24) 每帧最多启动 `max_concurrent_explosions`(8) 个**核心火球**，其余排到后续帧。**frame-1 必须至少启动触发 hit-stop 的那批爆炸的核心 VFX**（避免"为还看不见的爆炸慢镜"）。任一核心火球 VFX 总排队延迟软封顶 ≤100ms；**过载条款**：当队列积压 >48（例如两条 32 连锁同帧 = 64 个 VFX，按 8/帧需 133ms 破顶），临时把该帧 `max_concurrent_explosions` 提到 12 持续到积压清空（轻微加快而非丢弃核心特效），保证 100ms 封顶不被打破。**核心火球（火球扩张+烟雾+焦痕+中心闪光）对每个爆炸最终都完整播放、不丢弃、不降级**；可被裁剪/回退的只有**次要装饰元素**：外圈涟漪在连锁前 8 个后跳过、RigidBody2D 碰撞碎片超过全局 ≤16/帧上限时回退为无碰撞 GPU 粒子（见 V.1/V.5）。这与"无单帧闪光降级"一致——被裁剪的从来不是兑现时刻的火球本身。总粒子受 `max_alive_particles`(1536) 约束（同时存活数，非每帧发射数；规格密度稳态约 1440，1024 会在满载时溢出）。
- **视觉 stagger 用非缩放时间**：每跳 30–50ms 的视觉错开计时器必须用 `ignore_time_scale`（或显式按 unscaled delta 累计），否则全局 0.8× hit-stop 会把 stagger 拖长、火球扩张拖泥带水。**GPUParticles2D（Godot 4.1+）有 `ignore_time_scale` 布尔属性**（5th-pass GO-R1 修正，不必再作未知 spike）：需要随慢镜放缓的粒子（火球扩张、烟雾）保持 `ignore_time_scale=false`（默认，随 time_scale）；不应被慢镜拉长的计时（stagger 队列、屏震）用 unscaled 时间。stagger 计时器与粒子缩放策略须一致，避免火球扩张与错开节奏错位。
- **连锁音高按引爆顺序，不按跳数深度**：阶段二是距源头排序引爆，"越连越猛"的音高/色偏递进必须按**引爆顺序（detonation order）**分配，而不是阶段一 BFS 的 hop depth——否则音画不同步（depth 深但几何近的桶视觉先爆却音高高）。
- **Draw call 与物理开销分清**：GPU 粒子/焦痕通过全局 `GPUParticles2D(local_coords=false)` + `MultiMeshInstance2D` 合批；但 ≤16 个小 RigidBody2D 碎片是**独立物理体/节点**，不能用 MultiMesh 合批模拟（渲染可合批，物理步进不能）。"≤2 draw call/爆炸"只指粒子+焦痕渲染，不含刚体碎片的物理成本——后者全局同帧 ≤16 个，需在 vertical slice 验证（见 V.5）。刚体碎片超出全局上限时回退为无碰撞 GPU 粒子碎片。
- VFX 节点（`ExplosionEffect.tscn`）world-parented、对象池化，在伤害/连锁结算完成后的同帧末尾批量申请（仅记录请求+位置快照），不在伤害遍历中实例化（避免单帧 hitch）；VFX 队列所有者为 VFX(#24)/ExplosionSystem，drain 在物理帧末、Resources 结算之后。**frame-1 握手**：#12 标记的 `hitstop_triggering` 爆炸在队列排序中优先（Data Contracts），其 VFX 必在触发全局 hit-stop 的同一第 1 帧启动。**池化 `GPUParticles2D`（one_shot）不能在发射后立刻回收**——必须延迟到 `emitting==false`（轮询）**且**自发射经过 ≥ lifetime_max + 0.1s 后归还；重启用 `restart()` 而非仅置 `emitting=true`（4.x 后者可能不完全重置），否则现有粒子会瞬切。**池化 RigidBody2D 碎片复用时必须完整重置（7th-pass Go3 补全 CCD/轴锁/接触）**：`global_position`/`global_rotation`、`linear_velocity=Vector2.ZERO`/`angular_velocity=0.0`、`sleeping=false`/`can_sleep=true`、`freeze=false`/`freeze_mode`（重置为默认）、`collision_layer`/`collision_mask`/`collision_priority`（重置为该碎片预制的默认层/优先级，避免池化复用时残留上次的 mask）、`contact_monitor=true`/`max_contacts_reported`（重置为预制值）、`monitoring=true`、`constant_force=Vector2.ZERO`/`constant_torque=0.0`、`gravity_scale=1.0`、`linear_damp`/`angular_damp` 与 damp 模式（`linear_damp_mode`/`angular_damp_mode`）、`custom_integrator=false`、**`continuous_cd`（CCD 必须显式重置为预制值——3–6px 小碎片以 200–400px/s 飞行会在高速下隧穿薄墙，CCD 是防 tunneling 的关键，池化复用若残留 `CCD_MODE_DISABLED` 会穿墙）**、**轴锁显式重置 `axis_lock_linear_x`/`axis_lock_linear_y`/`axis_lock_angular` 三者**（不能只写"轴锁"二字——池化复用时若上一生命周期锁了某轴而本次不重置，碎片会沿错误轴滑行/不旋转），并调 `force_update_transform()`（4.x 复用刚体位置不立即同步物理服务器的坑；若 broadphase 不同步，4.6.3 spike 验证是否需重新 `set_space`）。外圈涟漪用 **≤3% additive 或连锁前 8 个后跳过**，避免 32 环叠加糊化。

### V.3 屏震与命中停顿

- 屏震：±5px/300ms（可配），FastNoiseLite FBm（pink/1/f 近似）；Duang 期间屏震暂停（沿用 #4）。**VFX(#24)/Camera 是聚合点**：每帧收集所有爆炸的 shake 请求取最大值，发一次给 Camera，不叠加。**shake 计时器用 unscaled delta**（否则 0.8× hit-stop 把 300ms 拉长到 375ms，与忽略 time_scale 的爆炸音不同步）；shake 幅度不受影响。
- Hit-stop（**档位由 #12 判定——#12 自统计受 >0 伤害的敌人数，#5 不算最终伤害也不知道是否击杀/命中几个敌人**；#5/#12 都只提交请求给 HitStopManager，不直接写 `Engine.time_scale`）：
  - 爆炸**造成至少 1 次击杀或一次爆炸命中 ≥2 敌人**（#12 按 frame/batch 自统计，排除友军/自伤/0 伤外圈/Dying）→ **0.8× 全局慢镜 60ms**（#12 CR-3 既有全局档），不是 Duang 的 0 全冻。
  - 爆炸**只命中 1 个敌人、未击杀，但最终伤害 ≥ 该敌人 `max_health × 0.25`** → **不提交任何 hit-stop/time_scale 请求**（4th-pass 移除单体局部档：Godot 无逐节点 time scale，单独冻结一个 RigidBody2D 会破坏碰撞）；改为由 #12 触发**单体重量反馈包**（具体规格 5th-pass 冻结，7th-pass P2 引擎现实修正，见 Core Rule 12）：强化命中闪白（峰值 alpha 0.75 / 85ms 淡出）+ boom 瞬态 +3dB（侧链 hold +40ms）+ 敌人僵直 100ms（AI 层 `stagger_remaining_ms` 标志，**非 process_mode、非物理冻结**）/后坐 ~8px（经 #12 击退积分器的冲量，物理继续模拟）+ 该次爆炸屏震。擦边/低伤不触发。`feedback_profile=LASER_BEAM` 时不发反馈包。若 vertical slice 证明反馈包不足以承载重量，post-MVP 再经 4.6.3 spike 验证可行引擎机制后评估更重的 per-entity 停顿（process_mode 退路已认定不可行，见 Core Rule 12 P2）。
  - **`feedback_profile=LASER_BEAM` 一律不提交任何 hit-stop**（#3 硬契约，`Engine.time_scale` 恒为 1.0），即使击杀或多杀；也不发单体反馈包。
  - 同帧多爆由 HitStopManager **在帧内收集、于 `process_priority=+900`（后游戏逻辑层，先于 Resources +1000）施加最强一档**（**Duang 全冻 > 0.8× 全局 > LASER_BEAM 豁免**；MVP 无单体局部档），绝不在 `_physics_process` 中途内联写 `time_scale`；被压制的弱档不自动恢复。全局慢镜/hit-stop 期间，所有 VFX/粒子/动画计时器必须正确处理 `time_scale`（音频 `ignore_time_scale=true`；VFX stagger 用 unscaled 时间，见 V.2；GPUParticles2D 用 `ignore_time_scale` 属性控制是否随慢镜，见 V.5；非音频反馈需在 4.6.3 spike 验证不会 slurred）。
- 低血量/大爆炸可加额外屏幕闪光，但受全局 additive 亮度上限约束，不得淹没坦克轮廓。

### V.4 音频（分层）

> 权重：Duang 金色全冻 > 爆炸 > 主炮命中 > 激光（冷/持续）。混音规格归 Audio #23 实现；此处冻结爆炸侧的契约。

| 层 | 频率内容 | 备注 |
|---|---|---|
| 低频轰鸣 | 基频 **180–250Hz**（笔记本/电视小喇叭滚降点约 180–200Hz，旧 120–180Hz 下半段在目标硬件不可闻；360–500Hz 二次谐波在源素材中相对基频 **+3dB**，借"缺失基频"错觉在小喇叭重建低频厚重感）+ 360–750Hz 谐波保留厚重感；250Hz 处温和 −3dB notch 避开引擎/履带"泥区" | 单素材 true-peak **−14.5dBFS（DAW 烘焙真峰值，5th-pass 保留以保 Pillar 2 重量）**；50ms 起音（暖色）/ 5ms（激光冷色） |
| 金属破碎 | 2–5kHz 碎裂噪声，单素材 peak ≤ −18dBFS | 提供侵略性；与 boom 同总线计入 headroom |
| 连锁音高 | 按**引爆顺序（detonation order，阶段二距源头排序）**递增 +1 半音，**cap +5 半音**，cap 后每实例 **±5% 随机去谐**（避免深链 boom 全同音高单调） | 音高递进必须与视觉引爆顺序一致，不能按阶段一 hop depth（否则音画不同步） |
| 外圈涟漪 | 短促"噗"，仅外圈接触，≤ −24dBFS/个 | ≤2/爆炸（最近 2 个接触点）；计入总线 headroom |

- **Headroom 预算（含全部层；5th-pass 计入金属破碎层 + 瞬态 ducking——Godot 无 1ms-attack true-peak 原生效果）**：Explosions 子总线峰值预算按最坏同帧叠加核算，**必须计入同总线的全部层**（boom + 金属破碎 + 外圈噗 + 连锁音高），不只 boom：
  - boom：`N_real_booms`（默认 6）× **−14.5dBFS 真峰值（DAW 烘焙，保留以保 Pillar 2 重量，5th-pass 不再下调到 −17）**。非相干求和 ≈ −6.7dBFS；6 boom 在前 10ms 瞬态**部分相关**（共享起音包络，比非相干估计高约 2–4dB，最坏约 −2.7dBFS）；**完全相干**（同相位同幅度，理论最坏）为 −14.5 + 20·log10(6) ≈ **+1.0dBFS**。
  - 金属破碎：6 路 × ≤−18dBFS，部分相干求和约 **−6.2dBFS**（4th-pass 漏算此项，5th-pass 补入）。与部分相关 boom 合计约 **−1.5dBFS**（理论完全相干且含金属层可达约 +4dBFS，但 0–10ms 随机偏移 + 33ms stagger 把实际相关性压到部分相关，该值不现实）。
  - 外圈噗 ≤2 路 −24dBFS、连锁音高 ≤2 路，贡献 <0.3dB，计入但不主导。
  - **实现路径（4th-pass 裁定 + 5th-pass 修正 pad）**：Godot 4.6 `AudioEffectLimiter` 只暴露 `ceiling_db`/`threshold_db`/`soft_clip_ratio`，**无 attack 控制、无 true-peak/采样间峰值模式**。因此：(1) **每个 boom 素材在 DAW 中烘焙到 −14.5dBFS 真峰值**（Audio #23 导入规范）；(2) Explosions 子总线挂 **stock `AudioEffectLimiter`（ceiling −1dBFS）** 作末级安全网；(3) boom 子总线用**瞬态 ducking 替代永久 pad**（见下条）。
  - **stock limiter 的采样间峰值局限（5th-pass 明示）**：`AudioEffectLimiter` 是采样点峰值限制器、非真峰值限制器，对完全相干瞬态理论上可有 1–2dB 采样间过冲。常态部分相关叠加经瞬态 ducking 后约 −2.5dBFS 入总线，ceiling −1dBFS 留 ~1dB 余量覆盖采样间峰值。**若音频工程师实测到采样间削波，把 ceiling 下调到 −2dBFS**（用 1dB 响度换安全），这是文档化的 fallback，不是开放问题。命中音走 `max_concurrent_hit_sounds`（#12，默认 6），在独立总线、不计入本预算。
- **复音硬顶，不做反效果虚拟化**：低频轰鸣硬上限 `max_real_booms=6`（含玩家最近 + 多杀优先），用 **voice-stealing**（超出按优先级挤掉最老/最远/最少杀的），**第 7 路及以后直接静音**。旧版"第 5+ 路虚拟化为 −24dB 高通"是错误的：28 路 −24dB 非相干叠加 ≈ −9.5dBFS，比 1 路真 boom 还响，成白噪洗刷。连锁密度的听感由 ≤2 路连锁音高递进 + 金属破碎承担，不靠虚拟化 boom。**各爆音层上限（5th-pass B13）**：金属破碎 ≤3 路（voice steal 最远）、外圈噗 ≤2 路、连锁音高 ≤2 路——这些层总上限 7，避免无限制叠加（仅 boom 6 + 三层全开会逼近语音预算）。
- **优先级评分（7th-pass A2 数值区间固化）**（确定谁被 steal）：`priority = (1000 − distance_px/10) + min(kill_count,8)*50`；近玩家 > 多杀 > 远，同分时 instance_id 确定。**爆炸优先级区间 = [920, 1400]**（最远 800px+0 杀 ≈ 920；distance=0、8 杀取满 1400）。**Duang 优先级天花板契约（6th-pass X7，写入 #4/#23）**：Duang clang 的 voice-stealing 优先级**必须 > 1400（固定 2000）**，保证任何爆炸都抢不掉 Duang、Duang 永远抢别人——Duang 是全游戏最高感官权重一拍（Pillar 1），独立 Priority Bus 只改变 steal 顺序、不创造语音槽，因此必须用绝对优先级兜底。**UI/菜单音优先级必须 > 1400 且 ≠ 2000（建议 1600–1800 区间）**，既高于爆炸（不被连锁 steal）又不与 Duang 冲突。命中音走独立总线、有自己的 `max_concurrent_hit_sounds`，不参与爆炸 voice steal。**CI 结构检查（A2）**：ripgrep/grep 断言 Audio #23 资产/总线布局里爆炸音 priority ∈ [920,1400]、Duang clang priority==2000、UI 音 priority ∈ [1600,1800]（数值在 .tres 中可解析时），至少在代码评审 checklist 中固化这些区间；防止日后某次调音把爆炸优先级提到 2000 以上、静默抢走 Duang。
- **去相位（7th-pass A5 头尾分别取值）**：boom 实例的随机起始偏移按 detonation_order 分两档：
  - **head（order 0–7，兑现段）**：`randf_range(0, 10ms)` —— 该段本就以 ~33ms stagger 隔开，10ms 随机足以去相关又不会让 boom N+1 跑到 N 前面；
  - **tail（order ≥8，压缩段）**：`randf_range(0, 5ms)` —— 该段 ~10ms/爆，若仍用 0–10ms 随机，boom N+1 可能在 N 之前响起，破坏"越连越猛"的音高递进听感；5ms 保证正序又保留去相关。
  Audio #23 在 `play()` 时按 order 选择区间，不用确定性的"10ms 间隔"（60Hz 物理帧 16.67ms，确定性调度落在帧间不可行且会引入抖动）。
- **Duang 侧链 + 瞬态 ducking（5th-pass：永久 pad 改为瞬态 ducking；7th-pass A4 duck 时长动态化）**：在 Explosions 子总线上挂侧链压缩，侧链源为 Duang clang 总线；attack 2ms / hold 40ms / release 150ms / ratio 4:1，目标 **−6dB 最大增益衰减**（不是 −18dB——过激进会让爆炸消失）。**Godot 侧链压缩有一整个音频块的延迟（`audio/driver/buffer_length` 默认 1024 采样 ≈ 21ms @默认 48kHz mix_rate；这两个都是项目设置、非硬编码常量）**，因此 Duang 触发那帧的首个 boom 瞬态块会在侧链增益衰减生效前漏过。
  - **duck pad 时长动态绑定 buffer（A4）**：瞬态 −2.0dB 额外衰减必须覆盖**至少一个完整音频块**，否则在大 buffer（如 2048 采样 ≈ 43ms）配置下首块瞬态仍会漏过。因此 duck 时长**不得硬编码 32ms**，而是运行时计算：`duck_duration = AudioServer.get_buffer_size() / AudioServer.get_mix_rate() + attack + margin`（margin≈10ms 余量，attack=2ms）。在默认 1024/48kHz 下 ≈ 21.3+2+10 ≈ 33ms（≈ 文档此前的 32ms）；在 2048/48kHz 下 ≈ 55ms。dev 构建断言 `duck_duration ≥ buffer_latency`（即 `get_buffer_size()/get_mix_rate()`），不满足则报错（配置风险）。这两个 AudioServer 查询在启动时读一次即可（buffer/mix_rate 运行时不变）。
  - **常态（无 Duang）**：boom 子总线 **永久 −1.0dB pad**（4th-pass 的 −2.5dB 永久 pad 会在 99% 时间削弱爆炸、伤 Pillar 2，故下调）。常态部分相关叠加（boom ≈−2.7dBFS + 金属层 ≈−6.2dBFS ≈ −1.5dBFS）再减 1.0dB ≈ −2.5dBFS 入总线，远在 limiter ceiling 内。
  - **Duang 触发首 `duck_duration`（默认 ≈33ms，按 buffer 动态算，见上条）**：**额外施加 −2.0dB 瞬态衰减（总 −3.0dB）**，吸收侧链 GR 生效前漏过的首块瞬态；之后侧链压缩（GR −6dB）接管，解除额外衰减。这保护了 Duang 首帧瞬态又不在平时削弱爆炸。
  - 突出 Duang 最高权重但不抹掉爆炸。
- **爆炸 SFX 一律 `ignore_time_scale = true`**：0.8× hit-stop 与 Duang `time_scale=0` 不改变爆炸音的音高/时长。Duang 全冻期间对在播 **boom 层**（不含金属碎裂/噗）做低通扫频（只作用 boom 子总线）。
  - **低通包络（6th-pass X6 修正：不再硬编码 85ms 对称三角；7th-pass A1 加 HOLD 钳位与短冻结分支）**：包络**跟随 #4/ADR-0012 拥有的 Duang 全冻时长**，而非固定 85ms——全冻可能持续 100–200ms，旧版 85ms 对称三角会在时间仍冻结时就把滤波扫回 2.5kHz 全亮，破坏"冻结时刻轰鸣闷响"幻想。新形状：**冻结开始 20ms 内 2.5kHz→600Hz（down）→ 在整个冻结剩余时长 HOLD 600Hz → 冻结释放时 20ms 内 600Hz→2.5kHz（up）**。HOLD 长度 = `max(0, Duang 全冻时长 − 40ms)`（down/up 各占 20ms；7th-pass 显式 `max(0, …)` 钳位，防止 freeze<40ms 时 HOLD 算出负值驱动出反向/未定义包络）。**短冻结分支**：若全冻时长 <20ms，**跳过整个 down/HOLD/up 扫频、直接施加静态 600Hz 低通**（一次滤波开关无扫频，避免一次 20ms 扫频在极短冻结里听成咔哒声）。
  - **⚠️ 7th-pass A1 引擎现实（AudioEffectFilter cutoff 插值拉链噪声）**：Godot 4.6 `AudioEffectFilter`/`AudioEffectLowPassFilter` 的 `cutoff_hz` 在运行时逐块插值自动化时，可能产生可闻的 **zipper noise**（量化台阶噪声，尤其在快速 down/up 扫频段）。实现第一行代码前须在 4.6.3 spike 验证：若直接自动化 `cutoff_hz` 出现可闻 zipper，**fallback 为在两条并行 bus（一条 2.5kHz 全通、一条 600Hz 低通）之间做音量 cross-fade** 来实现等效的明暗包络（cross-fade 无 zipper，代价是多一条 bus 与一次复制）；不得用每样本 set cutoff（Godot 音频图不暴露逐样本回调）。该 spike 与 B14 的 `ignore_time_scale`/`AudioServer.get_time()` spike 合并验证。
  - **⚠️ BLOCKING 前置验证（B14，5th-pass 升级）**：Duang 全冻（`time_scale=0`）是 Pillar 1 核心时刻——"时间冻结、只有金色 Duang 声与 boom 低通闷响在动"。Godot 4.x 已知问题：`AudioStreamPlayer.ignore_time_scale=true` 在 `Engine.time_scale=0` 下播放进度/回调**可能停摆**（AudioServer 混音继续，但受 time_scale 缩放的播放时钟可能不推进）。**实现第一行代码前必须完成 4.6.3 spike 验证**：在 time_scale=0 下确认 (a) boom 音频继续播放、(b) 低通截止自动化由 `_process`（idle delta，time_scale=0 仍 tick）配合 **`AudioServer.get_time()`**（音频服务器时钟，不受 `Engine.time_scale` 影响）驱动，down/HOLD/up 各段按 #4 冻结时长正确切换——**不得用 `_physics_process`/SceneTreeTimer/`get_process_delta_time()`**（三者在 time_scale=0 下不 tick 或被拖慢）。
  - **Fallback（若 spike 证实不可靠）**：若 `AudioServer.get_time()` 驱动也不可行，才退化为静态 −6dB 低切——且这是产品降级，需 lead 签核。新增 AC 断言 time_scale=0 下 down 段 20±5ms 完成、HOLD 段截止稳定 600Hz±10%、up 段随释放 20±5ms 完成（仪表化，用 AudioServer.get_time() 测）。此依赖与 ADR-0012（Duang）共享，优先级最高。
- **激光引发的爆炸用冷色 audio profile**：**保留低频**（不切 <180Hz，否则激光爆炸显得无力），改用**包络区分**——5ms 快起音（暖色为 50ms）、更短衰减、4–6kHz 空气感 +3dB、短冷混响（1.2s decay / 5ms pre-delay / 20% send），基线 −3dB（不是 −6dB）。与 V.2 冷蓝内芯视觉标记一致；靠 attack/音色而非"砍低频/降音量"区分，保留爆炸分量。不带额外能量音效。
- **2D 空间音频（7th-pass A6 调整远距离下限）**：boom 按距离做对数衰减（min 100px 全音量 / **max 1200px** 到 **−12dB 下限（不全静音）**，7th-pass 由 800px 全静音放宽——大屏 1080p/双人同屏下 800px 就静音会让屏幕另一侧的连锁爆炸完全无声、削弱"一串烧到敌群深处"的兑现感；1200px 配 −12dB 下限保留远处低频存在感又不抢近场），屏幕 X 线性声像、距离低通（<200px 全频，200–500px 5k→2kHz，>500px 固定 1kHz）。−12dB 下限仍计入 headroom（非静音）。**听者位置契约（待 #7 本地双人细化）**：单人以玩家坦克位置为听者；双人同屏在 #7 定义（按相机中点或每玩家独立混音），本 GDD 不冻结。
- **总线结构与全局语音预算（写入 Audio #23 契约；5th-pass B13 24→32）**：Master → SFX Bus（−3dB）→ Explosions Sub-Bus（软限幅 −1dBFS，挂 Duang 侧链）→ Boom(≤6) / Metal Crush(≤3) / Outer Puff(≤2) / Chain Tone(≤2) 层；Duang clang 另走独立 Priority Bus。**关键：独立/高优先级 Bus 只影响 voice-stealing 的优先级顺序，不创造额外语音槽**（Godot 语音计数是全局的）——不能因为"Duang 在独立 Bus"就假设它免疫 steal。**UI/菜单音在独立高优先级 Bus 预留 2–4 路，爆炸 SFX 永不 steal UI 音**（大连锁 + 多命中时 UI 确认/导航音不能丢）。**全局 SFX 语音预算 32**（Godot 默认；建议全局总语音 48 = 32 SFX + 8 UI + 8 音乐）。极端帧（32 连锁 + 主炮 + Duang + 4 敌命中）实测约需 32 路，24 会 steal Duang/UI；配合各层上限（boom≤6/金属≤3/噗≤2/连锁≤2）与命中音 6，把同帧爆炸语音压在预算内。
- **连锁 boom 微延迟对齐视觉 stagger（5th-pass B11 两段）**：6 个同帧 boom 若全在 0–10ms 内响起会聚成一团糊响（听感是"一声大爆"而非一串）。Audio #23 应让 boom 播放按 detonation_order 对齐 V.2 的**两段跨帧 stagger 曲线**——order 0–7 每爆 ~33ms、order ≥8 每爆 ~10ms（满 32 爆 ≤500ms），而非全部随机 0–10ms 挤在首帧；正确时序为 `playback_time = stagger_curve(detonation_order) + randf_range(0, head?10ms:5ms)`（先 stagger 再随机偏移；head order 0–7 用 0–10ms、tail order ≥8 用 0–5ms，见去相位条 A5）；随机去谐仍保留用于同批同音高去相关。32 连锁只播最近/最多杀的 6 路 boom（`max_real_booms=6`），其余靠连锁音高递进 + 金属破碎（≤3 路）承担密度。

### V.5 性能与无障碍

- 粒子/碎片对象池化、shape/查询参数按 radius 缓存复用（**7th-pass PF3/PF4 池化回收策略**：GPU 粒子/焦痕池在 `max_alive_particles`/`max_scorch_decals` 满时**回收最老**实例，不因池满拒绝新爆炸的 VFX；≤16 个 RigidBody2D 刚体碎片槽满时，**新碎片优先分配给 GPU 仍存活的最近爆炸**（near-first），最远爆炸的刚体碎片回退为无碰撞 GPU 粒子——保证近场兑现时刻的物理触感，远场密度由 GPU 粒子承担。两种回收都不削减伤害、不跳过核心火球）（勿每次爆炸新建 CircleShape2D/PhysicsShapeQueryParameters2D/PhysicsRayQueryParameters2D；exclude RID 数组复用清空）。**`intersect_shape`/`intersect_ray` 的结果 `Array[Dictionary]` 由 Godot 4.x 物理服务器每次新分配，无法复用/预分配**（旧版"复用结果数组"说法错误，已纠正）——vertical slice 测量该分配的 GC 压力。单次完整爆炸 ≤30 粒子发射。"≤2 draw call/爆炸"仅指 GPU 粒子 + 焦痕渲染；**16 个 RigidBody2D 碎片是独立物理体，物理步进成本不能用 draw call 衡量**，全局同帧 ≤16、超出回退 GPU 粒子碎片（RigidBody 复用时必须完整 reset：`global_position`/`global_rotation`、`linear_velocity`/`angular_velocity`、`sleeping=false`、`freeze=false`、collision layer/mask/`collision_priority`、`contact_monitor`/`max_contacts_reported`、`monitoring=true`、`constant_force`/`constant_torque`、`gravity_scale=1.0`、damp 模式、**`continuous_cd`（CCD，防 3–6px 碎片 200–400px/s 穿墙）**、**显式重置 `axis_lock_linear_x/y`+`axis_lock_angular` 三个轴锁**，并 `force_update_transform()`；完整清单见 V.2）。对象池 `GPUParticles2D`（one_shot）须延迟到 `emitting==false` 或最小时长后回收，不得发射即收。
- 硬上限保证 60FPS：`max_total_explosions_per_chain=32`、`max_raycasts_per_explosion=8`、`max_total_raycasts_per_frame=512`（7th-pass PF2 由 256 上调）、`max_intersect_shapes_per_frame=48`（提议，vertical slice 终值，不变式 ≥32+余量）；VFX 用 `max_alive_particles`(**1536**，规格密度稳态约 1440) + `max_scorch_decals`(**128**) 约束 GPU/显存。**`intersect_shape` 预算在阶段一 BFS 扩张循环内即时申领、源头无条件收集**（Core Rule 11）：合法作者链（≤32 可达桶）永不截断，32 次查询 × 0.12–0.23ms ≈ 3.8–7.4ms 在单帧 16.6ms 内可承受（密集场景实测可能更高，vertical slice 定终值）；病理密集桶阵（可达桶 >48）是作者违例，**由内容管线 BFS 簇校验在作者期拦截**（64px 间距 depth-4 即达约 41，并非只有"10px 密堆"才违例），漏网时 BFS 停止扩张并发中性灰色 fizzle。
- **VFX fill-rate / 屏幕覆盖率预算（4th-pass 新增，vertical-slice 硬 gate）**：粒子数（1536）只约束模拟/发射数，不约束 **additive overdraw**——32 个重叠的 120px 火球在 1080p 下可产生约 3–5ms GPU 填充（全屏 additive 多遍叠加）。MVP 必须：(a) 在 vertical slice 用真实密度测量爆炸 VFX 的屏幕覆盖率/overdraw 与 GPU 耗时；(b) 设定屏上 additive 火球覆盖 ≤ 约 2.5 全屏等价的预算（终值 vertical slice 定）；(c) 超预算时通过**屏外/小屏火球降粒子数 + 发射器近玩家 alpha 缩放**吸收（核心火球仍不丢弃、不降级），而非降运行时爆炸/伤害上限。该项与 intersect/take_damage 预算同属进 Production 前的 profiling gate；若实测显示不变式在 60fps 下无法维持，升级路径是查询空间分区优化 → 收紧内容密度指南，**不是**下调 32/48 运行时上限（创意总监裁定）。
- **焦痕池 128 + 智能 LRU（art bible §1 原则三"战场记忆永存"协调）**：池从 32 提到 128，避免单次 32 连锁瞬间清空战场痕迹。回收顺序：先屏外（距离相机/玩家超过阈值）→ 再最老；**屏内焦痕优先保留**；当全部 128 个都在屏内时，回收到"距当前爆炸最远且最老"的那个（不能拒绝分配导致新爆炸无焦痕），并设 ~10%（≈13）应急预留仅在极端情况使用。用 `MultiMeshInstance2D` 图集合批；启动时一次性分配 128，运行时只调 `set_instance_transform_2d()`/自定义数据、**永不改 `instance_count`**（避免 GPU 缓冲重分配）。128 仍不是 art bible 字面要求的"保留到关卡结束"（无限持久化），该差距是 **vertical-slice 验证点，需 art-director 签核**（顶部 blocker #7），签核文档应明确承认"视野内持久、出视野按最旧回收"而非全关卡持久；若签核不通过，方案 B 为修订 art bible 把该原则限定为"性能预算内的视觉累积"。
- VFX/粒子/动画在全局 hit-stop（0.8×）下会被 `time_scale` 拖慢；只有音频标了 `ignore_time_scale=true`。爆炸 VFX 的 stagger/队列计时器必须用 unscaled 时间（`ignore_time_scale` 或手动累计 unscaled delta）保持反馈节奏一致（否则火球扩张随慢镜拖泥带水）；GPUParticles2D 用 4.1+ 的 `ignore_time_scale` 属性显式控制是否随慢镜（火球/烟雾默认随慢镜，stagger 计时器不随，二者策略须一致）。屏震由 Camera/VFX 聚合点统一处理。
- **Additive 亮度上限实现机制（2026-08-06 复审修正；4th-pass 锁定为玩家近距 alpha 缩放）**：Godot 2D CanvasItem 管线无内置逐像素 additive 亮度上限，且火球是**多个 additive 粒子在 ~250ms 内持续发射**，不是单个闪光 sprite——旧版"只钳制闪光 sprite alpha"无法约束火球粒子叠加总和。MVP 采用**发射器近玩家 alpha 缩放**（无屏幕回读、确定性）：每个爆炸发射器在发射前按其与**玩家坦克**的屏幕空间距离，对其全部 additive 粒子/闪光的整体 alpha 做预缩放，使玩家坦克周围（2× 坦克半径）的屏幕空间叠加亮度 ≤ 上限（普通 85% / reduce-motion 60%）；集中式亮度预算按优先级分配缩放系数。
  - **为什么只缩放玩家近距、不缩放敌人近距（4th-pass 决策）**：所有坦克（玩家+敌人）的轮廓可读性由一个**后处理轮廓 pass** 保证（在所有世界 VFX additive 之上合成轮廓，见 V.1 坦克轮廓契约）——因此 additive cap 只需保护玩家视野焦点处不被晃花，敌人轮廓由 outline pass 兜底，不必逐敌人做 alpha 缩放。若最终改用顶层 CanvasLayer 方案（V.1 fallback），则 additive cap 必须改为对**所有屏上坦克**近距缩放（fallback 不保留 outline 兜底）。
  - **N-tank min-factor 兜底（7th-pass T1/R23）**：若两个坦克（双人同屏 P1/P2，或玩家贴在敌人旁）的近距缩放区域重叠，该区域内发射器的 alpha 缩放系数取**各自系数的最小值**（最严约束胜），且该最小值有一个 **≥0.35 的 min-factor 下限**（不让重叠区的火球被压到几乎不可见、丢失兑现感——轮廓由 outline pass 兜底，亮度压得过低反而让玩家看不清自己引爆的火球）。即 `alpha_scale = max(0.35, min(scale_per_tank))`。
  - 若 vertical slice 发现仍不够，再评估 CanvasModulate/4.6 bloom threshold 方案（需 4.6.3 spike）。该方案由 AC-Exp-32 的仪表化代理（玩家周围 64×64px 区域亮度采样）验证。
- "减少动效"选项（补全旧版遗漏；7th-pass T4/R25 接入跨系统预算）：屏震 ≤1px、火球**不做一帧高亮度闪**（旧版"只闪一帧"是光敏倒退——短而亮比平滑暗闪更危险），改为 ≤30% 亮度、85ms 平滑淡出（**全屏 additive 总亮度 ≤60%**）、关闭焦痕、关闭 RigidBody2D 碎片、烟雾粒子数减半、hit-stop ≤20ms、**外圈涟漪静态化/减弱、关闭连锁色偏到品红/亮、关闭屏幕边缘闪光**（reduce-motion 下不叠加全屏闪）。reduce-motion 偏好**通过全局 `PhotosafetyBudget` 单例跨系统生效**（见上条 blocker #5）：爆炸、#4 Duang、#12 受击闪、#2 枪口焰、#3 激光共享同一 ≤3Hz/≤60% 亮度预算，由预算按优先级统一抑制，而不是每个系统各自读 reduce-motion 设置导致不一致。Duang 金色闪光交互由 #4 规则统一约束。
- **光敏（硬安全规格，2026-08-05 纠正并升级为全局契约）**：旧版"任意 100ms ≤3 次 = ≤10Hz"数学错误（3/100ms = 30Hz，恰在风险带上沿）。正确规格：
  - 任意 **1 秒滑动窗口内全屏闪光 ≤3 次（≤3Hz）**，远低于 3–30Hz 风险带；且任意两次全屏闪光间隔 **≥100ms**（排除 10Hz+ 周期风险）；
  - 单次全屏闪光 ≤85% 亮度、≤85ms；
  - **红色/橙红家族闪光（主波长 590–750nm，含火球橙 `#FF9500`）使用 ≤42.5% 亮度阈值**（标准阈值的一半），而非旧版未量化的"更低"；
  - **`PhotosafetyBudget` 是跨系统全局单例**，非爆炸独有：#4 Duang 金闪、#12 受击红闪、#2 主炮口焰、#3 激光光束、#5 爆炸全部向同一预算申请配额；超额时按优先级跳过低优先闪光（Duang > 爆炸/击杀 > 命中 > 装饰），保证整屏 ≤3Hz。其归属/ADR 见顶部 blocker #5；
  - **连锁 stagger 与大面积脉冲（2026-08-06 复审收窄豁免；4th-pass 修正滚降起点措辞与面积法；7th-pass T2 双闸门组合）**：30–50ms/跳 = 20–33Hz 的节奏本身保留（可读性靠位置/缩放/色偏递进，不靠峰值亮度脉冲）。**但"局部世界空间"豁免只适用于累计发光面积 < 屏幕 10%（`large_chain_area_threshold=0.10`）的小连锁**——W3C 2.3.1 对 >10% 屏幕区域的闪烁同样约束，一个 32 桶 120px 火球连锁可轻易超过该面积。面积=所有**活跃火球**（屏幕空间圆，半径=该爆 explosion_radius 的投影）的累计覆盖；**MVP 固定用 32×32 屏幕网格采样**（标记被任一火球圆覆盖的 cell，计点亮 cell 占比；不用边界盒求和——它对重叠圆过计 2–4 倍；也不做朴素圆并集——易 under-count）。对**大连锁**：保留 stagger 计时/位置递进，但对后续爆炸施加亮度滚降。**7th-pass T2（创意总监裁定 #5）：滚降由两个独立乘数取最严值组合**：
    - **阶数闸门（order_mul）**：`order_mul = clamp(1.0 - max(0, detonation_order - 8)/8, 0.3, 1.0)`——order 8（含）以前全亮 1.0，order 9 起下降，order 14 起触底 0.3（6th-pass R16：到 0.3 地板，非到 0）。此闸门按**链内 detonation_order** 递进。
    - **面积闸门（area_mul，新增）**：`coverage` = 当前活跃火球覆盖的 32×32 网格 cell 占比；当 `coverage > 0.10` 时 `area_mul = clamp(1.0 - (coverage - 0.10)/0.15, 0.3, 1.0)`，否则 `area_mul = 1.0`。即覆盖率 10% 开始下降、25% 触底 0.3（10–25% 线性区间）。
    - **合成**：`brightness_mul = min(order_mul, area_mul)`（两个独立闸门，最严者胜）。这堵上了旧版单阶数闸门的洞：5 个重叠火球在 order 4（order_mul=1.0）即可达 12% 屏幕面积，但旧公式要到 order 9 才开始降，期间以 100% 亮度产生大面积脉冲；面积闸门在 coverage>10% 时即压暗，不依赖链长度。
    - 首爆全亮作为兑现时刻保留；滚降系数叠加到该爆全部 additive 粒子/闪光 alpha 上，从同一 additive 预算取 alpha。AC-Exp-35d 断言两闸门边界：order 8→order_mul 1.0、order 16→0.3；coverage≤0.10→area_mul 1.0、coverage=0.25→0.3、coverage>0.25→0.3；且合成取 min。只有会提升全屏/大面积亮度的闪光才申请预算；
  - "关闭所有全屏闪光"开关必须以**局部替代**呈现（vignette 脉冲、屏幕边缘指示、手柄震动），**不得删除信息**；
  - 提供 `fullscreen_flash_events` 测试缝记录每次全屏闪光时间戳/亮度/来源系统，自动化断言 ≤3/秒且无间隔 <100ms（硬安全项必须可测）；QA 另按 W3C WCAG 2.1 Success Criterion 2.3.1 做一次人工/硬件复测。

📌 **Asset Spec** — Visual/Audio requirements are defined. After the art bible §5–9 are approved, run `/asset-spec system:explosions` to produce per-asset descriptions (registry IDs, sample-pool sizes, 2D panning, attenuation curves, priority values, hex colors).

## UI Requirements

Explosions 不拥有独立屏幕，只提供战斗反馈层元素：

| UI 元素 | 内容 | 位置/形态 |
|---|---|---|
| 连锁计数（可选） | "×N CHAIN" 浮字，深度 ≥2 时出现 | 世界空间最后一跳爆炸点上方，300ms 淡出 |
| 多杀/连击 | 由 Resources (#13) 经 CombatEventBus 驱动，#5 不直接发 | HUD 战斗反馈层 |
| 伤害数字 | 每个命中目标的伤害飘字 | 由 #12/HUD 拥有，#5 只传数据 |

- 不阻断操作、不用模态。
- 双人模式：连锁浮字颜色/位置归属于 instigator 派系，避免混淆。

> 📌 UX Flag — Explosions: contributes transient combat feedback to the HUD. The HUD UX spec (`design/ux/hud.md`, created via `/ux-design hud`) owns layout; stories cite the UX spec, not this GDD directly.

## Acceptance Criteria

### 逻辑/集成（可自动化测试）

> **编号约定（B16）**：AC 编号保留历史占位不重排（重排会破坏跨文档/提交引用）。标"→ 迁移至 #12"的 AC（12、13、31）**不在 #5 实现或测试**，其编号留在原处仅作来源追溯，实际测试归 damage-resolution.md。AC-32–37 为人工/仪表化项，集中在下方"操作与视觉/音频/安全"区。涉及敌人数统计、单体反馈包、hit-stop 档位的测试缝（`single_target_feedback_events`、`hitstop_requests`）**归 #12 拥有**；#5 缝表只列 #5 自身实现的入口。

- **AC-Exp-01（触发即爆）** GIVEN 一个爆炸桶，WHEN 被玩家主炮子弹/反弹弹/冲撞直接命中（命中检测到 EXPLOSIVES 层）或被激光段内查询到，THEN 该桶在当帧进入 EXPLODING 并完成结算。
- **AC-Exp-02（范围查询与原始几何交接）** GIVEN 爆炸半径 120、三个替身目标分别在 0/60/110px，WHEN 爆炸，THEN 通过 `damage_events` 测试缝断言 #5 对每个目标恰调一次 `take_damage`，且 `explosion_distance` 分别等于 0/60/110、`explosion_radius=120`、`damage_type=EXPLOSION`。**#5 不断言最终伤害值**——50/18/0、factor、保底、内外圈全部归 #12 的 F-7 测试（AC-Dam 系列），#5 只验证传了正确的原始几何。
- **AC-Exp-03（伤害归 #12）** GIVEN 任意爆炸，WHEN 检查 `damage_events` 缝，THEN #5 提交的载荷只含原始 `explosion_distance`+`explosion_radius`（无 factor/无最终伤害字段）；扣血/factor/无敌/友军/自伤/保底由 Damage Resolution 独占（代码搜索确认 #5 不计算 factor）。
- **AC-Exp-04（连锁半径）** GIVEN 桶 A 爆炸，桶 B 在 A 的 chain_radius 内但在 inner_radius 外（chain_radius 配为 > inner_radius），桶 C 在 chain_radius 外，WHEN A 结算，THEN B 被引爆（连锁认 chain_radius）、C 不被引爆。默认 chain_radius=inner_radius 时连锁只认内圈。
- **AC-Exp-05（同帧连锁：状态/扣血同帧，信号派发可延迟）** GIVEN A→B→C 三个桶互相在连锁半径内，WHEN 用 `advance_physics_frames(1)` 精确推进 1 物理帧触发 A，THEN (a) 三桶全部在该帧进入 EXPLODING/DETONATED（`exploded_frame_ids` 三桶帧号相等且等于目标帧号）；(b) 三桶造成的 **HP 扣血当帧生效**（替身 target 的 health 在该帧结束前已扣减，死亡状态当帧确定）；(c) 若 `max_damage_dispatch_per_frame` 未超额，CombatEventBus **信号**（`combat_damage_resolved`/`combat_entity_died`）同帧派发；若超额，超额信号可在下一物理帧 -100 层排空，但**伤害数值/结果不变、不归零、不随机丢弃**。`exploded_frame_ids` 记录状态进入帧（恒为触发帧），另用 `damage_dispatched_frames` 缝区分派发帧。
- **AC-Exp-05b（hitstop Set.add 同帧同步写入，7th-pass Q3）** GIVEN 一次触发全局 hit-stop 的爆炸在帧 N 结算，WHEN 检查 `hitstop_set_write_frame` 测试缝，THEN 该爆炸 `batch_id` 被 `hitstop_triggering.add(batch_id)` 的帧号**恒等于 N**（与 `take_damage` 同帧、同同步调用栈），绝不等于 N+1——即使 `max_damage_dispatch_per_frame` 超额导致 `combat_damage_resolved`/`combat_entity_died` 信号派发到 N+1，Set 写入仍在 N 完成。Set 是同步集合写入（非信号、非 deferred），VFX(#24) 在帧 N 的 +800 层能读到它。
- **AC-Exp-06（visited 防环）** GIVEN A 和 B 互相在对方连锁半径内，WHEN A 爆，THEN B 爆一次、A 不被 B 重新引爆；visited 以 instance_id 为键，在任何 take_damage 前置位。
- **AC-Exp-07（深度钳制，源头封顶）** GIVEN **源头桶** `max_chain_depth=2` 且存在 A(depth0)→B→C→D 四桶链（即使 B/C 自己的 max_chain_depth 更大），WHEN A 爆，THEN A、B、C 爆（depth 0/1/2，均通过 `depth > source_max_chain_depth=2` 守卫），D 不爆（depth 3 > 2）。
- **AC-Exp-08（各桶独立 config）** GIVEN A(damage 50) 连锁 B(damage 20)，WHEN 结算，THEN A 的目标受 A 配置伤害、B 的目标受 B 配置伤害，不沿用 A 的数值；instigator/action_id/feedback_profile_override/instigator_position 全链共享。
- **AC-Exp-09（instigator 链继承）** GIVEN 玩家主炮打爆 A，A 连锁 B 击杀敌人，WHEN 结算，THEN 所有击杀的 instigator=玩家、instigator_player_id=玩家槽位（正确计玩家击杀/友军免伤/产能/助攻），不是桶 A/B。
- **AC-Exp-10（独立 batch_id）** GIVEN 一次连锁 N 个桶，WHEN 结算，THEN 每个桶的范围伤害有各自独立 batch_id（子桶 override_batch_id=-1 自分配），但共享原始 action_id；仅激光终点源头爆炸使用注入的 override_batch_id。
- **AC-Exp-11（遮挡 + raycast 预算可观测，两分支都有正断言）** GIVEN 敌人 X 在静态墙后、桶在墙前，WHEN 桶爆，THEN (a) **遮挡分支正断言**：raycast（`Array[RID]` exclude）见墙→`damage_events` 不含 X、且若 X 是爆炸桶则 `exploded_ids` 不含 X（不受伤害**且不入链**）；墙同侧敌人正常受伤并入链（`damage_events`/`exploded_ids` 正断言包含）。另 GIVEN 16 个候选分布在 0–150px 且每爆预算=8，WHEN 爆炸，THEN `raycasted_target_instance_ids` 缝只含按距离（平局 instance_id 升序）最近的 8 个、`raycast_count=8`；(b) **超预算分支正断言**：最远的 8 个候选（9–16）**未做遮挡检查**但全部出现在 `damage_events` 中（若为爆炸桶则出现在 `exploded_ids` 中），视为可见正常结算伤害并入链。两种"跳过"必须区分：遮挡→跳过伤害**和**入链；raycast 预算耗尽（`max_raycasts_per_explosion` 或 `max_total_raycasts_per_frame`）→不查遮挡但**照常伤害/入链**（Core Rule 11 显式取舍，不是遮挡）。
- **AC-Exp-11b（距离平局确定性）** GIVEN 三个候选与爆炸中心距离**完全相等**（如 (20,0)/(0,20)/(−20,0) 均 20px），WHEN 预算只够查 2 个，THEN raycast 顺序严格按平局兜底键升序取前 2 个，不依赖 intersect_shape 返回顺序，重复运行结果一致。**平局兜底键在生产路径为 `instance_id`，在 test_mode 为可注入的固定 `tie_break_id`**（见测试缝表；4th-pass 修正：AC 文字必须引用该可注入键，否则直接断言 `instance_id` 会因运行时赋值顺序跨运行变化而 flaky）。
- **AC-Exp-11c（F.1 与 F.2 共用同一注入 tie_break_key，7th-pass Q1）** GIVEN test_mode 下为各桶注入固定 `tie_break_id`，WHEN 一条含等距候选/等距桶的连锁结算，THEN F.1 的 raycast 候选排序与 F.2 阶段二的桶引爆排序**调用同一个注入的 `tie_break_key()` 函数**（不是两个各自独立的 instance_id 读取，也不是一个注入一个不注入）。验证：替身/spy 记录 F.1 候选排序与 F.2 `order` 排序各自调用 tie_break_key 的键序列，两者对同一节点返回同一 id；生产路径两处均为 `get_instance_id()`。这保证 raycast 顺序与引爆顺序的平局裁决一致（若 F.2 用注入键而 F.1 仍用裸 instance_id，raycast 遮挡顺序在测试中仍 flaky）。
- **AC-Exp-12（自伤关闭）→ 迁移至 #12**：自伤=0 是 Damage Resolution 的 instigator 判定，#5 无可观测缝；该断言移入 damage-resolution.md（#5 只验证正确传递 instigator_id/几何，见 AC-Exp-02/09）。
- **AC-Exp-13（友军免伤）→ 迁移至 #12**：友军=0 + Tier C 是 #12 友军判定；移入 damage-resolution.md。
- **AC-Exp-14（0 伤外圈不引爆）** GIVEN 桶 B 在 A 外圈（d > inner_radius ≥ 默认 chain_radius），WHEN A 爆，THEN B 不爆（外圈涟漪无伤害不触发）。
- **AC-Exp-15（激光契约：profile 传播；7th-pass E2 扩展到全部伤害事件）** GIVEN 激光引爆桶 A 并连锁 B、C，WHEN 检查 `damage_events` 测试缝与 Resources 结算，THEN **链中每一次爆炸对每一个目标的每一条 `take_damage` 调用**（含非致命 `combat_damage_resolved`，不只击杀）其 `DamageEvent.feedback_profile == FEEDBACK_PROFILE_LASER_BEAM(4)`（由 #5 把 `feedback_profile_override` 作为 `apply_collected_hits(result, batch_id, feedback_profile_override)` 的显式形参逐桶透传，非按 instigator 推断、非只在源头设置），因此 Resources 对致命与非致命伤害一律发放 0 能量/连击/助攻。具体断言：(a) A/B/C 三桶所有 damage_events 记录的 feedback_profile 均为 4（无一桶回退到 EXPLOSION(2)）；(b) 对一个被多桶命中但存活的精英替身，三条非致命伤害事件均 profile=4、Resources 记 0 非致命能量（堵"激光→桶→存活敌人产能"的无限循环洞，见 E3）。
- **AC-Exp-16（激光终点独立批次）** GIVEN 激光发射，WHEN 结算，THEN 光束 DIRECT 伤害 batch_id=-1、终点源头爆炸有独立 batch_id（通过 override_batch_id 注入），二者不共批；连锁子桶各自分配 batch。
- **AC-Exp-17（反弹弹引爆正常产能）** GIVEN Duang 反弹弹打爆桶并击杀，WHEN 结算，THEN profile=EXPLOSION、instigator=弹反玩家，该击杀正常产能（与激光不同）。
- **AC-Exp-18（同帧多爆叠加与确定性排序）** GIVEN 两个爆炸同帧命中同一敌人、各 20 伤，WHEN 结算，THEN 敌人共受 40 伤害（全额叠加，无上限），hit-stop 取最强档不叠加；阶段二引爆顺序由 `traversal_order_instance_ids` 缝暴露，严格按距源头近→远、平局按兜底键升序（生产 `instance_id`，test_mode 注入 `tie_break_id`），不依赖 intersect_shape 返回顺序（测试可复现）。
- **AC-Exp-19（敌弹不引爆标准桶 + 阻挡反馈可观测）** GIVEN 敌人发射的弹体/敌人的爆炸/敌人冲撞命中标准爆炸桶，WHEN 结算，THEN 桶**不引爆**（Pillar 3：标准桶只响应玩家来源，`exploded_ids` 不含该桶）；弹体被桶碰撞阻挡/消耗、播放火花+桶晃动反馈（通过 `enemy_projectile_blocked_events` 缝断言：记录被阻挡弹体 instance_id、时间戳、桶 id），桶无 HP 不受伤不销毁（持续射击 N 秒后桶仍存在）。
- **AC-Exp-20（连锁总数硬上限 + 最远裁剪，精确几何；B15 修正"互连"措辞）** GIVEN 源头 S=(0,0)、`chain_radius=80`、`max_total_explosions_per_chain=32`、`max_chain_depth≥1`；31 个桶均匀置于半径 50px 圆周（每个桶距 S ≤ 50px < 80px，均**一跳直达 S**；注意对径桶相距 100px > 80px，彼此**并不互连**，整体是以 S 为中心的**星型**拓扑而非全互连）、5 个桶置于半径 60px 圆周（均与 S 无遮挡）。**SETUP 断言**：结算前 `depth_of` 含全部 37 个 id 且每个非源头桶 depth=1（BFS 最短跳——所有桶都直接在 S 的 chain_radius 内一跳直达，对径桶是否互连不影响），可达总数 = 1(S)+36 = 37。WHEN 连锁结算，THEN 恰好 32 个桶爆炸：S + 全部 31 个 50px 桶（距源头最近），被裁的是 5 个 60px 桶（距源头最远）；通过 `exploded_ids` 断言集合，被纳入桶全额伤害，其余不爆；伤害不被裁剪。
- **AC-Exp-21（零/负配置 clamp；B3 拆分正确性与作者化两层，B4 加 span≥1；7th-pass S1/S2 补全负值钳位）** GIVEN 桶配置 radius≤0、damage<0、chain_radius<0、`max_total_explosions_per_chain`≤0、`max_intersect_shapes_per_frame` 过低、`max_chain_depth`<0、`max_raycasts_per_explosion`<0、`max_total_raycasts_per_frame`<0、或 `chain_brightness_rolloff_span`≤0，WHEN Config 加载，THEN radius clamp 到 EPSILON、damage clamp 到 0、chain_radius clamp 到 ≥0（0=不连锁）、`max_total_explosions_per_chain` clamp 到 ≥1：
  - **正确性 clamp**：`max_intersect_shapes_per_frame ≥ max_total_explosions_per_chain − 1`（源头桶无条件收集、不申领配额，N 个可达桶只需 N−1 次 claim，故此 floor 保证达到总数上限的链不会因配额被 BFS 截断；AC-46(i) 的配额=0 是配置错误场景，由源头无条件收集兜底，不代表 clamp 允许 0）；
  - **作者化性能不变式（内容门，非 clamp）**：出货配置应 `≥ max_total_explosions_per_chain + 余量`（提议 48 = 32+16），保证作者链 + 同帧余量；
  - **S1（深度负钳位）**：`max_chain_depth` clamp 到 **≥0**。负值若不钳位会被代码守卫 `if depth >= source_max: continue` 误读为"源头 depth=0 已 ≥ 负值"，导致**连源头的子桶都不入 frontier、链静默死亡**（且无 fizzle，因为 BFS 不算被截断）；clamp 到 0 = 正确的"只爆源头不连锁"。
  - **S2（raycast 负钳位）**：`max_raycasts_per_explosion` 与 `max_total_raycasts_per_frame` 均 clamp 到 **≥0**。负值会让 `ray_budget = min(...)` 变负、`if i < ray_budget` 恒假——**所有候选跳过遮挡检查**，墙后目标/桶被当作可见，隔墙炸/隔墙传爆（比"少查遮挡"严重得多的正确性漏洞）；0 是合法值（关闭遮挡 raycast），负值不是。
  - **S-clamp（推荐项一并固化）**：`large_chain_area_threshold` clamp 到 **[0,1]**（>1 永远不触发面积闸门、<0 永远触发，都是光敏洞）；`hitstop_ms`、`shake_magnitude`、`shake_duration` 等外观量 clamp 到 **≥0**（负 shake/负 hit-stop 无意义且可能驱动出反向屏震）。
  - **B4**：`chain_brightness_rolloff_span` clamp 到 **≥ 1**（否则滚降公式除以 0 → Inf → 静默成全亮，击穿光敏）；
  - 零伤害爆炸只出视觉不造成伤害。
- **AC-Exp-22（instigator 中途失效）** GIVEN instigator 在连锁结算中被 queue_free，WHEN 后续桶结算，THEN 不崩溃，instigator_id=-1 视为非友军正常结算（沿用 #12 is_instance_valid）。
- **AC-Exp-23（Dying 实体幂等）** GIVEN 爆炸命中已 Dying 实体，WHEN 结算，THEN #12 忽略伤害、不重复死亡流程、触发 Tier B；take_damage 幂等。
- **AC-Exp-23b（已被推入 DYING 的目标后续桶不产能，7th-pass E3）** GIVEN 一条 N 桶连锁（N≥3）依次爆炸，桶 #2 的伤害把某敌人替身推入 DYING（该桶正常发一次 `combat_entity_died`，击杀按 LASER_BEAM/EXPLOSION profile 结算），WHEN 桶 #3…#N 继续对该已 DYING 目标调用 `take_damage`，THEN 这些后续命中经 #12 幂等忽略、**不产生任何非致命 `combat_damage_resolved` 能量**（替身/资源缝断言：该目标的非致命能量计数在桶 #2 之后不增加）；击杀奖励最多由桶 #2 的那一次 `combat_entity_died` 发放（single-emit），不被后续桶重复触发。这与 E1 的 8× failsafe cap 协同：它保证"32 桶全打在一个被前 2 桶打死的精英上"不会被记成 32 次非致命产能。
- **AC-Exp-24（无 DamageableComponent 的 Explosive）** GIVEN 一个无 DamageableComponent 的 Explosive（MVP 所有桶如此）在连锁半径内，WHEN 被爆炸波及，THEN 它仍可被连锁引爆（F.1 不要求其有 damageable 即可入队），但不对其提交 take_damage。
- **AC-Exp-25（F.1 Godot 4.6 API）** GIVEN 实现爆炸查询，WHEN 代码审查/4.6.3 spike，THEN 使用 `PhysicsShapeQueryParameters2D` 对象（非位置参数）、`collide_with_bodies=true`、`exclude` 为 `Array[RID]`（`.get_rid()`，非 Node）；遮挡 raycast 同样用 RID exclude。
- **AC-Exp-26（action_id + batch_id 去重安全）** GIVEN 一条连锁的多次爆炸共享 action_id、各有独立 batch_id 但命中不同 target，WHEN Resources 去重，THEN 各 target 的击杀分别结算（去重键为 `(action_id, batch_id, target_id, event_kind)`，非仅 action_id——见顶部 blocker #3 对 #13 的协调修改），不被误去重；同帧两个不同桶（不同 batch_id）命中同一敌人不被去重（HP 叠加，死亡只发一次）。
- **AC-Exp-27（桶无 HP 战术实体）** GIVEN 标准爆炸桶，WHEN 检查组件，THEN 桶不挂载 DamageableComponent、不在 `"damageable"` 组、无 current_health；敌人持续射击桶任意时长，桶不销毁、不爆炸（仅播放阻挡反馈）。
- **AC-Exp-28（阶段二距源头排序，非 DFS，精确几何）** GIVEN `chain_radius=80`、桶 S=(0,0)、A=(10,0)、A1=(20,0)、B=(30,0)、C=(40,0)、D=(25,30)（全部互为 80px 内的连通桶，test_mode 下为每个桶注入固定 `tie_break_id` 以保证跨运行确定性），WHEN S 爆，THEN `traversal_order_instance_ids` 严格为按距 S 欧氏距离升序：S(0)、A(10)、A1(20)、B(30)、D(≈39.05=√1525)、C(40)...（平局按注入的 `tie_break_id`/生产 `instance_id` 兜底键）；不出现"先沿 A→A1 深分支耗尽再回 B/D"的 DFS 行为。**注意 B(30) < D(≈39.05)，B 必须在 D 前**（旧版期望值把 D 排在 B 前是数学错误）。**深度由阶段一 BFS 独立确定，与本引爆顺序无关。**
- **AC-Exp-28b（墙体绕路下的最短跳深度，回归测试）** GIVEN 一条几何上距源头近但被墙隔断视线的桶 X（只能经 3 跳绕路到达），和一条几何稍远但 1 跳直达的桶 Y（`chain_radius` 足够），WHEN 阶段一 BFS，THEN `depth_of[X]=3`、`depth_of[Y]=1`（最短跳数，不因 X 几何更近而被错配深度）；当 `source_max_chain_depth=2` 时 X 不爆（depth 3 被裁）、Y 爆。这是相对旧单遍堆算法的核心修正回归测试。
- **AC-Exp-29（同帧防重入靠状态守卫 + visited，不靠 collision_layer）** GIVEN 桶进入 EXPLODING，WHEN 同帧被另一路径直接调用 `trigger_explosion()` 或被 intersect_shape 命中，THEN 组件状态守卫（非 IDLE 即 no-op）+ `visited`（instance_id）保证只结算一次。注意：`collision_layer=0` 仅为跨帧防御纵深，2D 物理服务器**不保证**同帧对后续 intersect_shape 立即可见（4.6.3 spike 验证），因此 AC 不依赖它。
- **AC-Exp-30（签名冻结）** GIVEN 任意调用方，WHEN 调用 `trigger_explosion`，THEN 签名为 `(instigator, position, config, action_id=-1, override_batch_id=-1, feedback_profile_override=-1, instigator_position=Vector2.ZERO)`；`-1` 哨兵表示无外部注入；不存在其他变体签名。
- **AC-Exp-31（击退向量求和）→ 迁移至 #12**：同帧多爆炸击退向量求和后 clamp 是 #12 的同帧累加器行为（#5 无可观测缝）；移入 damage-resolution.md，并在 #12 协调修改中实现该累加器（见顶部 blocker #2c）。#5 只保证多个 take_damage 同帧按距源头顺序提交。
- **AC-Exp-38（组件级状态守卫：跨链/激光段内双爆 no-op）** GIVEN 激光段内直接命中桶 A 和 B，且 B 在 A 的连锁半径内（A 的链会引爆 B），WHEN 结算，THEN B 只爆炸一次：A 的链引爆 B 后，激光对 B 的直接 `trigger_explosion()` 因 B 状态非 `IDLE` 而 no-op（`damage_events` 中 B 范围伤害只出现一次）。此为 charged-weapon 段内逐桶直调契约的必需守卫，AC-06/29 不覆盖此跨链情形。
- **AC-Exp-39（重入入下一物理帧，非 call_deferred；7th-pass Go1/Q4 区分两类重入守卫）** GIVEN CombatEventBus 订阅者在 `combat_entity_died` 回调中尝试触发爆炸，WHEN 事件派发，THEN 不发生同步重入（组件状态守卫断言/不污染 visited），该爆炸被排入 ExplosionSystem 的 deferred-physics 队列并在下一物理帧早于游戏逻辑时排空；**CI 结构检查**（ripgrep，覆盖 `call_deferred\s*\(` 直接调用形式）确认爆炸触发路径（`src/systems/explosions/` 下 `.gd`）不使用裸 `call_deferred`，注释/字符串中的出现不算失败；动态/间接调用由代码评审 checklist 覆盖（GDScript 无稳定 CI 级 AST 库，不为此单建 AST walker）。
  - **两类重入必须分别有测试（Q4）**：(a) **同一已在爆的桶被再次直调**（激光段内对 A/B 逐桶直调且 B 在 A 的连锁半径内）→ 由**组件状态守卫**（非 IDLE 即 no-op）拦截，B 只爆一次，覆盖于 AC-38；(b) **对当前链/当前信号排空窗口*外*的另一个桶的同步嵌套触发**（阶段二遍历期间某 `take_damage` 副作用直调另一条链的桶；或 −100 步骤②信号回调中订阅者同步直调一个桶）→ 由 **`in_detonation_chain` 帧守卫**拦截（断言 + 转 deferred）。测试须分别构造 (a)(b)：(b1) 阶段二窗口（遍历期间置 true、结束复位）；(b2) −100 步骤②窗口（步骤②前置 true、步骤②后/步骤③前复位 false）。**关键负断言（防死循环）**：步骤③排空*授权的* deferred 触发时 `in_detonation_chain==false`，这些触发正常同步执行、不被再次 defer（若守卫在整个 −100 窗口都为 true，步骤③会把自己排空的触发无限重入队——测试须断言步骤③的触发本帧完成而非再延迟一帧）。
- **AC-Exp-40（VFX 核心不降级 + 首批对齐 hit-stop + 每桶发布顺序，7th-pass Q6 加固）** GIVEN 32 桶连锁、`max_concurrent_explosions=8`，WHEN 检查 `vfx_request_order`，THEN 全部 32 个**核心火球** VFX 最终都启动（无丢弃；外圈涟漪/刚体碎片等次要元素可按各自上限裁剪/回退，见 AC 注），每帧新启动 ≤8；#12 标记触发全局 hit-stop 的爆炸其 **batch_id** 出现在 `hitstop_triggered_orders` 中，VFX 队列用该 batch_id 反查同帧 `ExplosionEvent` 解析出 `detonation_order` 后按 `(hitstop_triggering desc, detonation_order asc)` 排序，其 VFX 在 **frame-1** 优先启动（hit-stop 不为看不见的爆炸触发）；任一核心 VFX 总排队延迟 ≤100ms。**每桶发布顺序断言（Q6）**：通过 `event_publish_order` 与 `damage_apply_order` 两缝，对每个引爆序号 K 断言严格顺序 `apply_collected_hits(K) → publish_explosion_event(K) → detonate(K+1)`（即桶 K 的伤害/take_damage 全部同步完成、其 `ExplosionEvent` 已发布之后，才开始桶 K+1 的结算）；不是"先 apply 全部桶、再 publish 全部事件"的端批处理（端批处理会让 VFX 在帧末 join 不到已发布的中间事件、frame-1 握手失败）。
- **AC-Exp-41（激光爆炸视觉+形状标记，色盲可辨）** GIVEN `feedback_profile=LASER_BEAM` 的爆炸，WHEN 请求 VFX，THEN 使用冷色内芯 + **区别于普通圆芯的形状标记**（六边/菱形内芯或内向汇聚纹），可由测试缝断言 profile→VFX variant+shape 映射；与暖色普通爆炸不仅靠色相区分（红色觉/绿色觉障碍可辨）；不靠音频传达"无奖励"。
- **AC-Exp-42（单体高伤命中反馈包——无 per-entity time_scale/process_mode，4th-pass 改；7th-pass P2 引擎现实修正）** GIVEN 爆炸只命中 1 个敌人、未击杀、**#12 自统计该 batch 受 >0 伤害敌人数=1、且最终伤害** ≥ 其 `max_health × 0.25`，WHEN #12 结算该 EXPLOSION 伤害，THEN #12 **不提交任何 hit-stop/time_scale 请求**，改为触发一个**单体重量反馈包**：该敌人强化命中闪白 + 本次爆炸屏震（取最大值）+ boom 瞬态加重 + 敌人受击僵直/后坐。**僵直的实现是 AI 决策层标志，不是 process_mode/物理冻结**：#12 在敌人实体上设 `stagger_remaining_ms=100`（AI 决策树每帧递减、>0 时跳过选敌/移动决策），播 100ms 受击动画，并经 #12 F-9 击退积分器施加一个向爆炸反方向 ~8px 的小冲量；**物理全程继续模拟**（敌人被推开、仍可碰撞）。**断言通过测试缝 `single_target_feedback_events`（记录 target_id/final_damage_ratio、stagger_ms、recoil_impulse）** 验证：达阈值则发出一条反馈包事件且 stagger_ms≈100、擦边/低伤（<0.25 max hp）不发；`feedback_profile=LASER_BEAM` 时不发。击杀/≥2 敌人仍由 #12 提交全局 0.8× hit-stop。**#5 不断言档位也不传敌人数**（无法区分敌人/玩家/0 伤/Dying），只通过 `damage_events` 缝验证传了 `damage_type=EXPLOSION`/`feedback_profile`；敌人数统计与反馈判定测试归 #12。**7th-pass P2**：早先"自定义 process_mode 暂停 AI+动画但非物理冻结"已认定**在 Godot 不可行**（`PROCESS_MODE_DISABLED` 是节点级全有/全无，会一并停掉该 RigidBody2D 的 `_physics_process`；无逐节点 time_scale），故 post-MVP 退路不再写 process_mode，改为"届时经 4.6.3 spike 验证可行机制后再评估"。
- **AC-Exp-43（HitStopManager 唯一 time_scale 所有者，#5 不碰 time_scale）** GIVEN 爆炸与 Duang 同帧触发，WHEN 结算，THEN #5 代码路径无任何 `Engine.time_scale` 赋值、也不直接向 HitStopManager 提交档位。**验证机制为 CI 结构检查（ripgrep，非 AST）**：在 `src/systems/explosions/` 下所有 `.gd` 中匹配 `Engine\.time_scale\s*=`、`Engine\[\s*["']time_scale["']\s*\]\s*=`、`Engine\.set\(\s*["']time_scale["']` 三种直接/动态赋值形式（注释/字符串行排除），任一命中即失败；该赋值仅允许出现在 `HitStopManager` 模块（路径白名单）。GDScript 无稳定 CI 级 AST 库，不为此单建 AST walker；其余间接赋值由代码评审 checklist 覆盖。hit-stop 档位由 #12 用最终伤害/击杀/自统计敌人数判定后提交。HitStopManager 在帧内收集、于 `process_priority=+900` 施加最强档（Duang 全冻 > 爆炸全局 0.8× > LASER_BEAM 豁免；**局部单体档已移除**），不在 `_physics_process` 中途内联写 time_scale，被压制弱档全冻结束后不自动恢复。
- **AC-Exp-44（F.1 Godot 4.x Transform2D）** GIVEN 实现 F.1，WHEN 代码审查，THEN 使用 `Transform2D.IDENTITY.translated(position)` 或 4 参构造，**不**使用已在 4.0 移除的 `Transform2D(0.0, position)` 二参构造；`params.exclude` 为 `Array[RID]`（`.get_rid()`）。
- **AC-Exp-45（HP 在任何预算下都不裁剪）** GIVEN 有界极端场景：32 桶达单链上限、每桶 4 个伤害目标 = 同帧 128 次 `take_damage`、`max_raycasts_per_explosion=8` 与 `max_total_raycasts_per_frame` 均耗尽、`max_intersect_shapes_per_frame=48`，WHEN 结算，THEN 每个**已纳入**爆炸的目标 **HP 当帧扣完**、受到完整计算伤害（无 50% 伤害、无随机丢弃、不归零）；超 `max_damage_dispatch_per_frame` 的只有 CombatEventBus **信号派发**入队下一帧 -100 层、数值/死亡状态不变；BFS 查询预算只在扩张时停止更远的桶（作者违例才触发，并发中断事件），已纳入桶的伤害不裁。
- **AC-Exp-46（BFS 预算阶段一申领，作者链不截断；B2 修正差一边界为 49/50 + 测试隔离；7th-pass Q5/Q7 加 truncation_position 值断言与几何澄清）** GIVEN `max_intersect_shapes_per_frame=48`、`max_total_explosions_per_chain=32`、一条合法作者链（可达桶 ≤32），WHEN 连锁结算，THEN 阶段一 BFS 为每个**非源头**可达桶恰好申领一次 intersect 配额且**不触发 `bfs_truncated`**，整链全部爆炸（不变式 48 ≥ 32+余量成立）。**边界断言（必须临时把 `max_total_explosions_per_chain` 设为 ≥50 以隔离 intersect 配额边界——否则默认 32 会先触发 TOTAL_CAP 而非 INTERSECT_BUDGET）**：源头桶**无条件收集、不申领配额**，因此 N 个可达桶只需 N−1 次 claim。(i) 即使 `max_intersect_shapes_per_frame=0`（配置错误），源头桶仍被无条件 `collect_hits()` 并全额爆炸（不卡在 EXPLODING）；(ii) 恰好 **49** 个可达桶时非源头 48 个各申领一次（48 次配额刚好用完），**全部 49 个收集、不截断**；(iii) **50** 个可达桶时第 50 个（第 49 次 claim）申领失败、BFS 停止、已收集 49 个全额结算、第 50 个保持 IDLE 可后续命中。
  - **Q5（truncation_position 值断言）**：(iii) 发布的 `ChainInterruptedEvent` 其 `reason=INTERSECT_BUDGET`、`reached_count=49`、`attempted_count=50`，且 **`truncation_position` 等于那个被弹出但未被 `collect_hits()` 的第 50 个桶的 `global_position`**（不是源头位置、不是最后一个已收集桶位置、不是 Vector2.ZERO）；测试用已知坐标的第 50 桶精确断言。
  - **Q7（几何澄清）**：默认 `chain_radius`/`max_chain_depth=4` 下，64px 桶间距 depth-4 BFS 仅可达约 **41** 个桶（< 50），无法直接构造 (iii) 的 50 可达桶。测试须**提高 `max_chain_depth`（如 6–8）或加密桶间距**以构造 50 个真实可达桶（不能用 50 个孤立桶假装可达——孤立桶不在 `depth_of` 里、不会被 claim）。断言 setup：BFS 前 `depth_of.size()==50`。这不是产品默认值变更，只是测试夹具几何。**Config 加载时 clamp** `max_total_explosions_per_chain ≥ 1`、`max_intersect_shapes_per_frame ≥ max_total_explosions_per_chain − 1`（正确性 floor，源头不申领；AC-21 覆盖负/零 clamp；出货作者化配置另应满足 ≥ max_total+16 余量）。
- **AC-Exp-47（总数截断发中断事件、不静默；7th-pass Q5 加 truncation_position 值断言）** GIVEN `max_total_explosions_per_chain=32` 且可达桶 37（AC-20 几何），WHEN 结算，THEN 恰好 32 桶爆炸、最远 5 桶不爆，且发布一次 `ChainInterruptedEvent(reason=TOTAL_CAP, reached_count=32, attempted_count=37)`；被裁桶保持 IDLE。**truncation_position 值断言**：因为 `order` 按距源头升序，第一个撞上 cap 的 id 是距源头**最近的被裁桶**，事件的 `truncation_position` 必须等于该桶（AC-20 几何里即 5 个 60px 桶中平局键最小的那个）的 `global_position`，不是最后一个已爆桶位置、也不是最远桶位置。测试用已知坐标精确断言。
- **AC-Exp-48（入口即转态关闭重入窗口）** GIVEN 一个桶，WHEN `trigger_explosion()` 入口状态守卫通过，THEN 组件状态在调用 `detonate()`/任何查询之前已置为 `EXPLODING`（由调用序列/状态断言验证）；阶段一 BFS 期间源头已是 EXPLODING，同步重入 no-op。
- **AC-Exp-49（Duang + 桶爆炸能量不是双 dip）** GIVEN Duang 反弹弹（+70，`armor_counter_succeeded`）引爆桶并击杀 N 敌，WHEN Resources 结算，THEN 弹反奖励与爆炸击杀奖励（`combat_entity_died`，不同 event_kind）**都发放**，不被 `(action_id, batch_id, target_id, event_kind)` 去重折叠。

### 操作与视觉/音频/安全（人工验证或仪表化）

- **AC-Exp-32（**ADVISORY，需 lead 签核**）** GIVEN 一次爆炸，THEN 火球/碎片/焦痕/屏震按 V.1 播放，坦克轮廓可辨（additive 不过曝）；仪表化代理：玩家坦克位置 2×坦克半径内的爆炸粒子/闪光叠加亮度不超过全局 additive 上限（发射器近玩家 alpha 缩放生效）。**注：亮度上限是轮廓可读的必要非充分条件，最终需 lead 目视确认。**
- **AC-Exp-33** GIVEN 连锁且 `max_concurrent_explosions` 设为 ≥ 连锁长度（消除排队帧差干扰），THEN 视觉按引爆顺序以两段 stagger 错开（B11）：detonation_order 0–7 每爆间 30–50ms，order ≥8 压缩到 ~10ms/爆；通过 `vfx_intended_stagger_delays` 缝断言**前 8 爆**相邻意图延迟落在 30–50ms、第 9 爆起落在 ~10ms（即使多爆落在同一排队帧，槽内仍按 detonation_order 用 unscaled 计时器错开；`vfx_request_order` 的启动帧差不能单独作为 stagger 判据）；**总时长 ≤8 爆 ≤300ms、满 32 爆 ≤500ms**；所有核心火球 VFX 最终都完整播放（跨帧排队，核心无降级；仅外圈涟漪/刚体碎片等次要元素可按上限裁剪，见 AC-Exp-40）。
- **AC-Exp-34** GIVEN "减少动效"开启，THEN 屏震 ≤1px、hit-stop ≤20ms、无焦痕、无刚体碎片、烟雾减半、闪光全屏 additive ≤60% 且为 ≤30% 亮度/85ms **平滑淡出**（不得一帧高亮度闪——那是光敏倒退）、外圈涟漪减弱、无连锁高亮色偏、无屏幕边缘闪光；全屏闪光关闭时以 vignette/边缘指示/手柄震动局部替代，不删除信息。
- **AC-Exp-35（光敏，BLOCKING 硬安全项）** GIVEN 任意连锁（含 32 桶极端）与任意来源全屏/大面积闪光（含 #4/#12/#2/#3 跨系统叠加），THEN 通过 `fullscreen_flash_events` 测试缝（每条含时间戳/亮度/来源/面积占比）断言：(a) **任意 1 秒窗口内全屏闪光 ≤3 次**——确定性算法为 O(n²)：对每条闪光事件 i，统计满足 `t_j ∈ [t_i, t_i+1000ms)` 的事件 j 数，所有计数必须 ≤3（不依赖 60Hz 采样窗口边界）；(b) **任意两次全屏闪光间隔 ≥100ms**（排除 10Hz+ 周期风险）；(c) 单次普通闪光 ≤85% 亮度/≤85ms，**红/橙红家族（主波长 590–750nm，含火球橙）≤42.5% 亮度**；(d) **大连锁亮度滚降生效（7th-pass T2：双闸门取 min）**：活跃火球屏幕投影面积用**固定 32×32 屏幕网格**计算（标记被任一火球圆覆盖的 cell，点亮 cell 占比即 `coverage`；当 `coverage > large_chain_area_threshold`=0.10 即面积闸门激活）。每个爆炸的最终亮度系数 `brightness_mul = min(order_mul, area_mul)`：
  - `order_mul = clamp(1.0 - max(0, order - 8)/8, 0.3, 1.0)`（order 8 含以前=1.0、order 9 起降、order 14 起 0.3 地板）；
  - `area_mul = coverage ≤ 0.10 ? 1.0 : clamp(1.0 - (coverage - 0.10)/0.15, 0.3, 1.0)`（coverage 10% 起降、25% 触底 0.3）；
  - 使 <167ms 间隔内不出现 20–33Hz 大面积峰值亮度脉冲（stagger 计时保留，峰值亮度滚降，floor 0.3）。
  测试用注入的小屏幕视口+固定半径构造已知 coverage，断言四条边界：(1) order=8 → order_mul=1.0；(2) order=16 → order_mul=0.3；(3) coverage=0.10 → area_mul=1.0、coverage=0.25 → area_mul=0.3、coverage=0.30 → area_mul=0.3（floor）；(4) **合成取 min**：构造 order=4（order_mul=1.0）但 coverage=0.20（area_mul≈0.67），断言 brightness_mul≈0.67 而非 1.0（这堵上旧单阶数闸门在低 order+大面积时仍跑 100% 亮度的洞）；(e) "关闭全屏闪光"以局部替代呈现而非删除信息。QA 另按 W3C WCAG 2.1 SC 2.3.1 做一次人工/硬件复测。
- **AC-Exp-36（音频不削波，ADVISORY/仪表化人工验证；5th-pass B12/B13 更新数值）** GIVEN 6 个真实 boom 同帧叠加（`max_real_booms=6`，第 7+ 静音不虚拟化），THEN **每个 boom 素材在 DAW 烘焙到 −14.5dBFS 真峰值**（导入规范，Audio #23 资产检查；保留以保 Pillar 2 重量）；boom 子总线**常态永久 −1.0dB pad，Duang 触发首 ~32ms 瞬态额外 −2.0dB（总 −3.0dB）**（5th-pass：旧 −2.5dB 永久 pad 改为瞬态 ducking）；Explosions 子总线挂 stock `AudioEffectLimiter`（ceiling −1dBFS，实测采样间削波则降 −2dBFS）作安全网；headroom 求和**必须计入同总线金属破碎层**（6×−18dBFS 部分相关约 −6.2dBFS）：6 boom 部分相关约 −2.7dBFS + 金属层约 −6.2dBFS ≈ −1.5dBFS，经 −1.0dB pad ≈ −2.5dBFS 入总线、≤ −1dBFS 输出**无削波**；理论完全相干（不现实）由 limiter 兜底；**无逐实例衰减、无逐实例硬削波、无 −24dB 高通虚拟化**；全局 SFX 语音预算=**32**（建议总语音 48=32 SFX+8 UI+8 音乐），爆音层上限 boom≤6/金属≤3/噗≤2/连锁音≤2，UI 音在独立高优先总线不被 steal；Duang 触发时 boom 子总线侧链压缩最大 −6dB GR（attack 2ms/hold 40ms/release 150ms，一块 ~21ms 延迟 = `buffer_length` 默认1024@48kHz，由 Duang 瞬态 −2dB ducking 吸收）。**Godot headless 不初始化音频服务器/总线布局，此项为音频工程师仪表+人工电平验证，不作无头自动化断言；"Explosions 子总线存在 AudioEffectLimiter、pad/ceiling/层上限数值正确"作为 dev-build 启动期 runtime 断言 + 代码评审 checklist 项（grep/解析 .tres 总线布局不可靠，4th-pass 降级）。**
- **AC-Exp-37（激光爆炸冷色 profile）** GIVEN 激光引爆的爆炸，THEN 音频用冷色 profile（快起音 5ms、4–6kHz 空气感、短冷混响、**保留低频**，基线 −3dB），VFX 用冷色内芯+形状标记；与普通暖色爆炸可区分（含色盲可辨形状）。不靠"切除低频/降 6dB"区分。
- **AC-Exp-37b（Duang time_scale=0 下 boom 低通包络必须跟随冻结时长，B14 BLOCKING；7th-pass A1 加 HOLD 钳位/短冻结/zipper fallback）** GIVEN Duang 全冻触发（`Engine.time_scale=0`，冻结时长 `freeze_ms` 由 #4/ADR-0012 提供），WHEN 对在播 boom 层施加低通包络，THEN 包络为 **down 20ms（2.5kHz→600Hz）→ HOLD 600Hz `max(0, freeze_ms−40ms)` → up 20ms（600Hz→2.5kHz，随冻结释放）**（6th-pass X6：不再硬编码 85ms 对称三角——那会在冻结仍持续时提前回到全亮；7th-pass A1：HOLD 显式 `max(0,…)` 钳位，freeze<40ms 时 HOLD=0 不出现负值包络）。**短冻结分支**：若 `freeze_ms < 20ms`，跳过整个 down/HOLD/up 扫频、直接施加静态 600Hz 低通（无扫频、无咔哒声）。**实现第一行代码前须经 4.6.3 spike 验证**：在 time_scale=0 下 (a) boom 音频继续播放、(b) down 段 20±5ms 完成、HOLD 段截止稳定 600Hz±10%、up 段随释放 20±5ms 完成（仪表化用 `AudioServer.get_time()` 测）；自动化由 `_process`(idle delta) + **`AudioServer.get_time()`** 驱动，**不得**用 `_physics_process`/SceneTreeTimer/`get_process_delta_time()`（在 time_scale=0 下不 tick/被拖慢）；**若直接自动化 `AudioEffectFilter.cutoff_hz` 出现可闻 zipper noise（7th-pass A1 引擎现实），fallback 为在 2.5kHz 全通 bus 与 600Hz 低通 bus 之间做音量 cross-fade 实现等效明暗包络，不得用每样本 set cutoff**；静态 −6dB 低切仅作 lead 签核的降级 fallback。此为跨 #4/#5 ADR-0012 的硬依赖。

### 测试缝（实现时必须提供）

参照 charged-weapon.md 的测试缝模式，组件须暴露以下确定性测试入口（GUT 注入用，不进入 release 输入路径）。**B16 归属约定**：表中标"#12 拥有"的缝（`single_target_feedback_events`、`hitstop_requests` 等）由 damage-resolution 实现，#5 仅交叉引用、不自行实现；#5 的测试不断言档位/反馈包，只验证传入的 `damage_type`/`feedback_profile`/几何。

| 测试缝 | 用途 | 支撑 AC |
|---|---|---|
| `PhysicsQueryWrapper` 可注入（所有者单例 + test_mode，组件不自行取 `direct_space_state`） | 预设 intersect_shape / raycast 命中与遮挡结果，不依赖真实关卡几何；对测试隐藏 CircleShape2D/RID 细节；阶段一链邻接查询与阶段二伤害查询都经它；`claim_intersect_quota()` 可注入配额耗尽 | 02/04/11/25/44/46 |
| `exploded_ids`（按爆顺序的 instance_id 数组） | 断言哪些桶爆了、距源头排序 | 05/06/07/20/28/47 |
| `exploded_frame_ids`（桶→物理帧号） | 断言同帧进入 EXPLODING/DETONATED（状态帧） | 05/48 |
| `damage_dispatched_frames`（take_damage 信号派发帧） | 区分 HP 扣血帧（恒触发帧）与超额信号派发帧（可下一帧） | 05/45 |
| `damage_events`（替身记录每次 take_damage 的 amount/damage_type/explosion_distance/explosion_radius/action_id/batch_id/feedback_profile/instigator_id） | 断言原始几何交接、批次、profile、instigator；**不含 explosion_hit_count（已移除，#12 自统计敌人数）**；**只校验几何/元数据，不断言最终伤害值也不断言 hit-stop 档位**（两者归 #12） | 02/03/08/09/10/15/16/17/18/26/38/42 |
| `depth_of`（instance_id→最短跳深度，阶段一产物） | 断言绕路场景的最短跳深度正确 | 07/20/28b/46 |
| `visited`（只读 instance_id 集合）+ 组件 `state` 只读访问 + 入口转态时序钩 | 断言防环/跨链不重复爆/入口即 EXPLODING | 06/29/38/48 |
| `traversal_order_instance_ids`（阶段二实际引爆顺序） | 断言距源头排序、非 DFS、确定性、平局 instance_id | 18/28/11b |
| **平局排序键可注入**（test_mode 下用替身桶的固定 `tie_break_id` 替代运行时 `instance_id` 作为距离平局/遍历序的兜底键；生产路径仍用 `instance_id`） | 消除 AC-11b/18/28 对运行时 instance_id 赋值顺序的依赖（instance_id 跨测试运行不稳定会导致 flaky）；替身按测试声明的固定 id 排序，结果 100% 可复现 | 11b/18/28/20 |
| `raycast_count`（本帧遮挡 raycast 数）+ `raycasted_target_instance_ids`（哪些候选做了遮挡检查） | 断言 raycast 预算与"只查最近 N 个"、遮挡 vs 超预算两分支、平局顺序 | 11/11b/20 |
| `vfx_request_order`（VFX 请求顺序+排队帧号+variant 普通/激光+shape） | 断言跨帧排队不降级、首批对齐、激光视觉+形状标记、过载提帧 | 33/40/41 |
| `vfx_intended_stagger_delays`（引爆序号→意图启动间隔毫秒，**跨帧**：每爆约 33ms ≈ 2 帧，非"帧内子帧"；独立于实际排队帧） | 断言视觉 stagger 30–50ms/爆、总 ≤300ms（4th-pass 纠正：33ms 无法塞进一个 16.67ms 帧槽，间隔跨帧） | 33 |
| `single_target_feedback_events`（#12 在单体高伤非致命命中时发出：target_id/final_damage_ratio；**替代旧局部 hit-stop 档**，不含任何 time_scale 请求） | 断言 ≥25% max hp 单体命中触发闪白+屏震+boom 加重+僵直反馈包，<25% 不发，LASER_BEAM 不发 | 42 |
| `hitstop_triggered_orders`（#12 标记触发全局 hit-stop 的 **batch_id** 集合；测试可在 VFX join 后查到对应 detonation_order） | 断言这些爆炸 VFX 在 frame-1 优先启动（#5→VFX 握手：#12 只持 batch_id，detonation_order 由 VFX 侧 join ExplosionEvent 得到） | 40 |
| `hitstop_set_write_frame`（batch_id→物理帧号，记录 `hitstop_triggering.add(batch_id)` 发生在哪一帧；7th-pass Q3） | 断言 Set.add 与 take_damage 同帧 N（非 N+1），即使信号派发延迟（AC-05b） | 05b |
| `event_publish_order` / `damage_apply_order`（每桶 K 的 publish/apply 序号与帧号；7th-pass Q6） | 断言每桶严格顺序 apply(K)→publish(K)→detonate(K+1)，非端批处理（AC-40） | 40 |
| `explosion_events`（发布的 ExplosionEvent payload：position/radius/depth/detonation_order/profile/hit_count 等） | 断言 VFX/Audio 事件契约、音高按 detonation_order 而非 depth；hit_count 仅 VFX/音频权重 | 36/37/41 |
| `chain_interrupted_events`（ChainInterruptedEvent：source_position/truncation_position/reason/reached_count/attempted_count） | 断言预算/总数截断发显式中断事件、不静默 | 46/47 |
| `enemy_projectile_blocked_events`（被阻挡弹体 instance_id/时间戳/桶 id） | 断言敌弹被桶阻挡消耗+火花反馈 | 19 |
| `fullscreen_flash_events`（每次全屏/大面积闪光时间戳+亮度+来源系统+面积占比） | 光敏 ≤3/秒、间隔 ≥100ms、红色阈值、大连锁滚降、跨系统预算断言 | 35 |
| `additive_brightness_samples`（帧→玩家周围区域亮度） | 断言 additive 亮度预算/发射器近玩家 alpha 缩放生效、坦克轮廓可读 | 32/34 |
| 确定性 `advance_physics_frames(n)`（手动 tick 物理服务器，按 `process_priority` 升序→**场景树顺序**（同优先级时 Godot 按节点树顺序，**非 instance_id**）调 `_physics_process`；测试需显式按已知场景树顺序布置节点，或由缝固定该顺序，不依赖 headless 自动帧） | 推进物理帧，验证原子性与同帧结算/VFX 排队/预算 −100 层重置/固定排空顺序 | 05/33/39 |
| Config 注入（radius/damage=ratio/chain_radius/max_chain_depth/各上限/`max_real_booms`/`boom_peak_dbfs`/`boom_pad_normal_db`/`boom_pad_duang_db`/`max_scorch_decals`/`vfx_chain_launch_interval_ms`/`vfx_chain_tail_interval_ms`/`large_chain_area_threshold`/`chain_brightness_rolloff` 含 `span`） | 边界值测试（0/负/最大/分支，含 span≥1 clamp）；单体反馈包阈值/时长归 #12 注入 | 21/33/42/45/46 |
| CombatEventBus 可注入替身 | 预设 allocate_action_id/batch_id 返回值，不依赖真实 autoload；验证重入入队（非 call_deferred） | 10/16/26/39 |
| ExplosionSystem 预算所有者可注入/重置（process_priority=-100，同一 `_physics_process` 内固定顺序：重置→延迟伤害派发→延迟触发排空） | 每物理帧起始重置 ray/intersect/damage-dispatch/VFX 配额，断言跨爆炸共享、耗尽与 BFS 停止扩张（已纳入伤害不裁） | 11/45/46 |

> **Hit-stop 档位无 #5 测试缝**：档位决定权已移交 #12（它拥有最终伤害、死亡状态，并自统计受 >0 伤害的敌人数）。#5 只在 `damage_events` 中验证传了 `damage_type=EXPLOSION`/`feedback_profile`（**不传敌人数**）；全局 0.8×/LASER_BEAM 豁免的档位判定、敌人数统计、单体反馈包与 `hitstop_requests` 断言归 #12 与 HitStopManager 的测试（MVP 无局部 hit-stop 档）。`ExplosionEvent.hit_count` 仅供 VFX/音频权重，不参与 hit-stop。

## Open Questions

| # | 问题 | 负责人 | 目标解决时机 |
|---|---|---|---|
| OQ-1 | **敌人死亡是否殉爆**？MVP 只做无 HP 爆炸桶；若敌人携带桶/死亡爆炸，需在 Enemy AI (#11) 定义（可能为有 HP 红色敌用桶变体）。 | game-designer | Enemy AI #11 |
| OQ-2 | **可破坏墙**与爆炸的交互（爆炸伤害墙、遮挡、墙碎后二次爆炸/掉落）**推迟到 Destructible Env (#16) GDD 设计**；MVP 不冻结该契约，F.1/F.3 mask 不含可破坏物层（2026-08-05 复审裁定）。 | game-designer | #16 GDD |
| OQ-3 | **连锁深度/半径/总数默认值**（MVP 暂定 depth=4 / chain_radius=inner_radius / total=32）需 vertical slice 调参验证"一串三"爽感 vs 全屏失控/性能；intersect_shape 真实开销需 profiling。 | systems-designer | vertical slice |
| OQ-4 | ✅ **已解决（2026-08-05 复审）**：标准爆炸桶**只被玩家来源伤害引爆**，敌人弹体/爆炸/冲撞不引爆（Pillar 3：禁止"躲桶后等敌人自炸"的被动打法）。桶为无 HP 战术实体，敌弹被阻挡消耗加火花反馈。敌人互爆桶作为 post-MVP 视觉区分变体（红色敌用桶）由 Enemy AI #11 / #16 定义。 | game-designer | 已解决 |
| OQ-5 | **冲击波推开玩家/敌人的力度曲线**是否与距离衰减挂钩，还是固定力——移交移动系统/Damage Resolution F-9 时确定。 | gameplay-programmer | 实现期 |
| OQ-6 | **终点爆炸贴墙时半径是否被墙裁剪**（当前实现不裁剪，只遮挡目标）——vertical slice 验证可读性。 | game-designer | vertical slice |
| OQ-7 | **`chain_id` 跨桶经济递进**：economy-designer 建议新增贯穿全链的 chain_id 驱动连击倍率递进；creative-director 裁定 post-MVP（"一串三"幻想由 VFX 递进+"×N CHAIN"浮字承担，避免扰动刚稳定的 #13 经济）。验证标准：vertical slice 若实测连锁经济感空洞再加。 | economy-designer / game-designer | post-MVP / vertical slice |
