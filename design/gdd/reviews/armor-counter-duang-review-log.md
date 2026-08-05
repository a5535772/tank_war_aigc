# Armor Counter / Duang — Design Review Log

<!-- Auto-maintained by /design-review. One entry per review pass, newest last. -->

## Review — 2026-08-05 (first pass) — Verdict: NEEDS REVISION
Scope signal: L
Specialists: game-designer, systems-designer, economy-designer, qa-lead, gameplay-programmer, ux-designer, godot-specialist + creative-director
Blocking items: 10 | Recommended: ~7

**Summary:** First adversarial review of the Duang parry GDD. Core fantasy and 85ms gold hit-stop moment judged strong and pillar-aligned. Found 10 blockers:
1. Ammo refill was a broken dependency (no ammo resource exists; #2 unwritten)
2. Energy cap 100 conflicted with Resources overflow to 150
3. Reflected bullets "no tracking" contradicted an edge case that re-targeted on enemy death
4. Knockback formula gave 84 force beyond its stated radius (140.4px) vs AC claiming 0; force-application mechanism undefined
5. Component architecture / process_physics_priority / detection strategy unspecified (ADR-0012 required)
6. No test-seam section; missing blocking ACs (atomicity, i-frame source, cooldown, hit-stop, payload completeness)
7. 15Hz trail pulse was a photosafety violation (WCAG 2.3.1)
8. No gamepad default; NO ENERGY feedback had no anti-spam debounce
9. High-speed bullet tunneling unaddressed
10. Stale "花30返20 needs revision" prose (already fixed in resources.md)

A game-designer challenge to reduce the +70 free-stock reward was NOT adopted — creative-director had locked +70 on 2026-08-05 and it is bound to Approved Charged Weapon #3 D.7's 5–8s laser cadence; kept as vertical-slice watch item.

**Prior verdict resolved:** First review.

All 10 blockers fixed in-session: ammo removed from MVP (deferred to #2, OQ-8); energy cap aligned to overflow 150 with single-parry reward still capped at 100; reflected bullets fly straight with no retarget (AC-12b); knockback given outer cutoff + apply_external_force path; Core Rule 1 states priority=0 + _unhandled_input latch (full architecture deferred to ADR-0012, OQ-9); test-seam section + AC-22..28 added; 15Hz→2Hz; gamepad default A/Cross + 500ms NO ENERGY debounce; tunneling edge case (intersect_shape coverage + <9360px/s or swept CCD); stale prose removed.

---

## Review — 2026-08-05 (second pass, clean session) — Verdict: **APPROVED**
Scope signal: L
Specialists: game-designer, systems-designer, economy-designer, qa-lead, gameplay-programmer, ux-designer, godot-specialist + creative-director
Blocking items: 2 (both fixed in-session) | Recommended: 2 (non-blocking test-seam gaps)

**Summary:** Confirmation re-review verifying the 10 first-pass fixes. Six specialists confirmed all fixes correct with 0 blockers; gameplay-programmer and qa-lead flagged the hit-stop mechanism (1 blocker) and qa-lead flagged two missing test seams; ux-designer flagged reduce-motion screen-shake coverage (1 blocker) plus downstream co-op ring differentiation.

**Blockers fixed this pass:**
1. **Hit-stop spec gap (B1):** AC-Duang-27 asserted `Engine.time_scale=0` (full freeze) for 85ms, but Damage Resolution CR-3 only defined global hit-stop at `time_scale=0.8` (slow-mo), and the AC's parenthetical "（或 Damage Resolution 定义的机制）" was a self-contradicting hedge. Fixed by adding a **Duang FORCE_FULL_STOP tier** to damage-resolution.md CR-3 step 9 — the strongest hit-stop tier (full freeze > 0.8x slow-mo > local > none) — with an explicit merge rule: within the 50ms merge window the strongest tier wins; the Duang freeze suppresses concurrent 0.8x slow-mo without stacking/extending, and does not restore the suppressed slow-mo after ending. AC-27 de-hedged to assert FORCE_FULL_STOP at time_scale=0 for exactly 85ms. H.1 timeline and OQ-9 annotated. The implementation mechanism (Duang component sets/resets time_scale, `SceneTree.create_timer(0.085, ignore_time_scale=true)` so the reset timer isn't itself frozen, 4.6.3 spike verifying ignore_time_scale ticks under time_scale=0) is deferred to ADR-0012. This parallels how the LASER_BEAM hit-stop exemption was added directly to damage-resolution CR-3 for #3.
2. **Reduce-motion screen shake (B2):** H.6 "减少闪烁/减少动效" option now dampens screen shake to ≤1px/off for success/miss/non-parriable-hit, in addition to flash/pulse/hit-stop reductions.

**Non-blocking follow-ups (fixed anyway):** Added `get_invincibility_remaining_ms(source)` and reject-audio volume observation seams (same category as the charged-weapon AC-31 seam follow-up, recorded for implementation). P1/P2 gold-ring differentiation noted as a one-line downstream contract for VFX #24 / Co-op #7 (mirrors laser's solid/dot-dash distinction).

**Specialist disagreement:** godot-specialist rated the hit-stop item MINOR (APIs are correct; defer spec to ADR-0012); gameplay-programmer and qa-lead rated it BLOCKER. creative-director sided with BLOCKER: tier definition belongs in damage-resolution (the single source of truth for hit-stop), not hidden in an unwritten architecture doc, paralleling the #3 LASER_BEAM precedent. The engine API path was confirmed viable; only the spec/merge-rule was missing.

**Economy verified sound:** overflow to 150 does not break the 5–8s laser cadence; multi-parry is a spike reward not a farmable loop; net-EV breakeven 42.86% and s=30%→−9 math correct; death correctly penalizes (retains min(energy,20), resets stock to 1 — no overflow exploit).

**Prior verdict resolved:** Yes — the 10 first-pass blockers confirmed fixed; 2 minor re-review blockers fixed in-session. No further specialist round needed per creative-director.

**Files changed this pass:** armor-counter-duang.md (AC-27 de-hedged, H.1/H.6/OQ-9, status header, test seams), damage-resolution.md (CR-3 FORCE_FULL_STOP tier + merge rule).

**Next:** Write ADR-0012 (DuangParryComponent), mirroring ADR-0011, freezing component priority, CircleShape2D intersect_shape detection (no 4.6 spike needed — circle is rotationally invariant), the FORCE_FULL_STOP set/reset mechanism with ignore_time_scale, apply_external_force knockback path, and PhysicsQueryWrapper test seams.
