# Active Session State

**Last Updated:** 2026-07-08
**Current Task:** Input Architecture ADR (ADR-0002) authored and registered. Input GDD (#25) approved. Foundation systems ready for next design.
**Status:** `docs/architecture/adr-0002-input-architecture.md` written, registry updated, all 8 ADR-blocked items from GDD resolved. Input system is now ready for implementation stories after ADR is Accepted.

---

<!-- STATUS -->
Epic: Foundation Systems
Feature: Test Infrastructure GDD (#27)
Task: Design Test Infrastructure (GUT) after Input foundation
<!-- /STATUS -->

## Progress This Session (2026-07-08)

1. ✅ Ran full independent `/design-review` on Input/Remapping GDD — verdict NEEDS REVISION
2. ✅ Spawned 5 specialists: game-designer, systems-designer, qa-lead, ux-designer, godot-specialist
3. ✅ Applied all 9 blocking GDD patches (user confirmed design decisions):
   - DeviceLost accepts any device input (no ownership deadlock)
   - Emergency reset works in ALL contexts including Rebinding capture
   - ui_nav (4 directions) + ui_accept added to mandatory locked fallbacks
   - Emergency reset key: Esc (kb) / Menu-Start (pad), hold 3 seconds, visual progress bar, <500ms brief release tolerance
   - Performance budget revised to GDScript-realistic: 0.50ms avg / 0.75ms p95 / <1.0ms worst
   - Static contract scanner downgraded to best-effort advisory; MockInputProxy integration tests are primary enforcement
   - Added 8 missing negative-test ACs (frame mutation, ghost input, pool leakage, queue overflow, Config degradation, dual-player isolation, ButtonState mutual exclusion, buffer race freedom)
   - pause_requested immediately suppresses remaining gameplay actions in current tick (no "pressed pause but shot anyway")
   - Toggle charge clarified: opt-in accessibility (default off), persistent HUD indicator required while virtual hold active
4. ✅ User confirmed design decisions:
   - Timing Assist stays defense-only (Duang/dash only) — preserves offensive precision pillar
   - Prompt glyphs changed to global device takeover (no per-action tiling/jitter)
5. ✅ Authored ADR-0002 Input Architecture: locked all 8 technical implementation details
6. ✅ Updated `docs/registry/architecture.yaml` with 3 state ownerships, 3 interface contracts, 1 performance budget, 1 API decision, 4 forbidden patterns
7. ✅ Updated systems-index: Input #25 status → Approved (pending ADR); approved count 2
8. ✅ Appended review log entry: 2026-07-08 APPROVED (pending ADR)

## ADR-0002 Key Decisions Locked

1. **Scheduling:** Autoload + `SceneTree.physics_frame.connect(..., CONNECT_PRIORITY_BEFORE_DEFAULT)` (-100 priority) runs before all default-priority `_physics_process` — NOT process_priority (which doesn't affect physics tick order)
2. **Event Accumulator:** `_input()` collects + `event.duplicate(true)` copies (Godot pools InputEvents!) into per-player ring buffer; axis/mouse merged to latest value; tick start drains buffer to compute just_pressed/just_released
3. **Propagation order:** `_input` collects all events; Context=Gameplay accepts_event() UI nav keys to prevent UI misfire; Context=Menu lets events flow to `_unhandled_input` for Control nodes; emergency reset always runs in _input
4. **Dual-focus:** UI Router maintains per-player focused_control; mouse uses default Godot hover path; keyboard/gamepad focus explicitly navigated by router; clicks don't erase pad/kb focus
5. **Test injection:** Unit tests MUST use `inject_event()`/MockInputProxy; `Input.parse_input_event()` ONLY in isolated integration scenes (contamination risk)
6. **Hotplug:** 100ms debounce after connect for metadata; 100ms glitch grace (instant reconnect preserves state, >100ms cancels holds); SDL GUID as top fingerprint priority (Godot 4.5+)
7. **Schema migration:** String-based key storage (OS.get_keycode_string) for version stability; `schema_version` + `_extras` dict forward/backward compat; partial corruption recovery (bindings reset, preferences preserved)
8. **Fault tolerance:** Explicit null/is_finite checks; safe frames on fault; 3 consecutive faults forces Menu context; engine-safe fallback bindings hardcoded

## Progress Checklist

- [x] Config / Data-Driven (#26) approved.
- [x] Input / Remapping (#25) GDD approved (all blocking patches applied).
- [x] ADR-0002 Input Architecture authored and registered.
- [x] ADR-0002 architecture-review done (2026-07-08) — CONCERNS (non-blocking). Blockers resolved: §Scheduling amended to remove autoload[0] claim; ADR-0002 Accepted 2026-07-08. Input implementation stories unblocked. See `docs/architecture/architecture-review-2026-07-08.md`.
- [ ] Next GDD: Test Infrastructure (#27) — required for CI and unit test framework before implementation stories
- [ ] After foundation: Tank Movement (#1) — first gameplay core system

## Design Decisions Log (2026-07-08)

1. **Emergency reset gesture:** Single-button hold (WCAG 2.5.1 compliant); Esc (keyboard) / Menu-Start (gamepad) 3 seconds; replaces prior F12 (Steam screenshot conflict) and multi-button combos
2. **Timing Assist scope:** Remains restricted to defensive actions (armor_counter/dash_ram) only; fire/charge stay strict instant-response to reward offensive precision (Pillar 3)
3. **Prompt glyph switching:** Global device takeover instead of per-action independent switching to eliminate HUD visual "tiling"; mixed input mode shows small indicator
4. **Pause timing:** Pause request immediately suppresses remaining gameplay in current tick, preventing "pressed pause but shot fired" feel

## Prior Context Still Relevant

1. Pre-gate architecture review checklist: `tests/unit/`, `tests/integration/`, `.github/workflows/tests.yml`, `design/accessibility-requirements.md`, `design/ux/interaction-patterns.md` still missing — `/test-setup` and `/ux-design` required before `/gate-check pre-production`.
2. ADR-0001 (Config Catalog) is Accepted; ADR-0002 (Input Architecture) is Accepted (2026-07-08, after autoload-order amendment). Foundation layer ADRs complete for #25/#26.
3. ADR-0003 (@abstract func rejection-timing spike) authored 2026-07-08 as Proposed (Spike Pending Execution); requires ~5 min Godot 4.6 manual test next time engine is open. ADR-0004 (engine_safe_default static-dispatch) and ADR-0005 (duplicate_deep cyclic) still to author.
3. Q-2 platform overrides from Config remain open — resolve before Camera/VFX/Audio GDDs.
4. Remaining Recommended (non-blocking) items from review: conflict dialog simplification (default 2 options + advanced expand), DeviceLost auto-reconnect without confirmation for identical VID/PID, vibration strength slider, mouse acceleration toggle, config export/import — can be addressed when designing UX specs or follow-up ADRs.

## Session Extract — /architecture-review 2026-06-16

- Verdict: CONCERNS (non-blocking)
- Requirements: 11 architecturally-deferred TRs total — 8 covered, 3 partial (3 engine-spike placeholders), 0 hard gaps
- New TR-IDs registered: TR-config-001..011
- ADR-0001 status Proposed → Accepted
- Report: `docs/architecture/architecture-review-2026-06-16.md`
- Traceability index: `docs/architecture/traceability-index.md`
- TR registry: `docs/architecture/tr-registry.yaml`

## Session Extract — /architecture-review 2026-07-08

- Verdict: CONCERNS
- Requirements: 23 total — 20 covered, 3 partial, 0 gaps
- New TR-IDs registered: 12 (TR-input-001..012)
- GDD revision flags: None
- Top ADR gaps: None (0 coverage gaps; 3 engine-spike placeholders TR-config-007/008/009 pending as ADR-0003+)
- Blocking issues: (1) ADR-0002 §Scheduling claims InputReader is autoload[0] — conflicts with ADR-0001 Rule 22 / AC-API-03 (ConfigCatalog first); engine-specialist confirmed connect-priority alone suffices, amend before Acceptance. (2) ADR-0002 still Proposed — implementation blocked until Accepted.
- ADR numbering drift: ADR-0002 was promised to the @abstract spike; it is now Input Architecture. Spike ADRs renumbered to ADR-0003+ (TR-config-007/008/009 registry notes updated).
- Report: `docs/architecture/architecture-review-2026-07-08.md`
