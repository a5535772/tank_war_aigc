# Input / Remapping — Review Log

## Review — 2026-06-22 — Verdict: MAJOR REVISION NEEDED
Scope signal: XL
Specialists: game-designer, systems-designer, ux-designer, ui-programmer, gameplay-programmer, godot-specialist, qa-lead, accessibility-specialist, creative-director
Blocking items: 11 | Recommended: 8

Summary: The intended fantasy (instant obedience, "my controls," frictionless couch co-op)
is correct and pillar-aligned, but the GDD is not implementation-ready because its central
contract is internally unstable. Top blockers: (1) per-player input architecture is
undefined — Godot global InputMap / `Input.get_vector` / `is_action_*` cannot satisfy
per-player device ownership as written; (2) action model mismatch — `move`/`aim`/`ui_nav`
treated as single vector actions; (3) `move` range contradiction (table `(-1..1)` vs F-2
magnitude up to 1.5, no clamp); (4) ambiguous `aim` contract + uninitialized
`previous_aim_dir`; (5) unsafe co-op auto-claim ("first actionable input" undefined);
(6) missing serializable binding/preferences schema; (7) undefined reserved-fallback
conflict rules; (8) underspecified DeviceLost/menu-ownership/UI-recovery (player-trap risk);
(9) undefined edge/hold/release semantics (canceled vs normal release); (10) AC gaps and
persistence ACs depending on unfrozen Save #22; (11) registry conflict on
`charge_hold_duration` range. Plus section-structure non-compliance (`Detailed Design` →
`Detailed Rules`; UI/Visual sections out of required order).

Prior verdict resolved: First review (no prior log entry).

## Review — 2026-06-22 — Verdict: MAJOR REVISION NEEDED
Scope signal: XL
Specialists: game-designer, systems-designer, ux-designer, ui-programmer, gameplay-programmer, godot-specialist, qa-lead, accessibility-specialist, audio-director, creative-director
Blocking items: 17 | Recommended: 10

Summary: Full re-review found the control fantasy correct but the implementation contract still unsafe: the previous draft promised per-player local co-op behavior while relying on Godot/global input concepts. Blocking clusters covered per-player `InputReader` architecture, action/binding schema, movement range, charge release semantics, explicit co-op join, UI focus/remap safety, required/locked fallback policy, serializable profile schema, Config ownership, accessibility baseline, semantic audio events, and rewritten testable ACs. User approved a revision pass immediately after review: Custom reader, per-action hybrid input, explicit join, and MVP accessibility baseline were locked and written into `input-remapping.md`.

Prior verdict resolved: Partially — the prior MAJOR REVISION items were addressed by a substantial rewrite, but this entry remains MAJOR REVISION until a fresh independent re-review verifies the patch.

## Review — 2026-06-22 — Verdict: NEEDS REVISION
Scope signal: XL
Specialists: game-designer, systems-designer, ux-designer, ui-programmer, gameplay-programmer, godot-specialist, qa-lead, accessibility-specialist, audio-director, creative-director
Blocking items: 19 | Recommended: 9
Review context: same-session re-review immediately after the revision patch (not a fresh independent session).

Summary: Downgraded from MAJOR REVISION NEEDED to NEEDS REVISION. The locked strategic
decisions (custom InputReader/PlayerInputFrame, per-action hybrid input, explicit co-op
join, MVP accessibility baseline) resolved the prior foundation-level blocker and should
stay. Remaining work is targeted contract completion, not redesign. Top remaining blockers:
toggle charge state machine; keyboard-only/mouse-less aim behavior; input buffer/timestamp
contract + armor_counter timestamp public field; same-action hybrid source arbitration;
stale registry/Config drift (move output range, charge range, mouse aim naming, boot budget,
missing canonical controls config key); InputPreferences naming inconsistency; vector analog
binding schema + opposing keyboard directions; F-5 / aim_response_curve completion; fixed
input tick / Godot event-loop ordering; DeviceLost authority+lifecycle and Input-vs-UI
boundary; conflict Replace/Swap/Clear semantics; per-player profile/binding ownership;
Input ADR/architecture registry; executable ACs (static scan allowlist, downstream-coupled
ACs, AC-RB-03b vs required charge_weapon, toggle AC, split A11y/UI ACs); adaptive duplicate
MVP policy; localization/prompt display contract; Input Settings combined preview. Audio had
no blockers (recommended lifecycle events + reason-code enum). Disagreement: game-designer
called it no-longer-major; systems/gameplay/ux/qa/a11y/godot still found blockers —
creative-director synthesized as NEEDS REVISION.

Prior verdict resolved: Yes for the foundation/architecture-identity blocker; remaining items
are new-tier contract-completion blockers, not the prior major-redesign cluster.

## Revision Patch — 2026-06-22 — Targeted Contract Closure
Scope signal: XL
Files changed: `design/gdd/input-remapping.md`, `design/registry/entities.yaml`, `design/gdd/config-data-driven.md`

Summary: Applied the user-approved recommended decisions for the NEEDS REVISION closure pass: toggle charge uses tap-to-start / second-tap-fire with cancel paths; keyboard-only aim uses digital `aim_left/right/up/down`; opposing digital directions neutralize; `aim_response_curve` is removed from MVP as a live knob; MVP uses per-slot session profiles; adaptive duplicate binding UI is deferred while schema remains reserved. Closed targeted blockers by adding edge timestamps and buffer expiry to `ButtonState`, F-6 input-buffer validity, same-action source arbitration, prompt glyph hysteresis, fixed input tick processing order, DeviceLost authority matrix and Input-vs-UI boundary, conflict resolution semantics table, canonical `ControlsConfig` / `&"controls"` Config key handoff, canonical InputPreferences names, vector analog binding rules, executable AC rewrites, DeviceLost semantic events, and registry sync for move output range, mouse aim fallback, charge duration cap, aim deadzone, buffer validity, and `boot_load_budget=500ms`.

Open after patch: Input Architecture ADR still required before implementation stories; fresh independent `/design-review design/gdd/input-remapping.md` recommended in a clean session.

## Review — 2026-06-26 — Verdict: NEEDS REVISION
Scope signal: XL implementation / M revision
Specialists: game-designer, systems-designer, qa-lead, ux-designer, godot-specialist, audio-director, creative-director
Blocking items: 6 focused clusters | Recommended: 9

Summary: Fresh full review found the current Input / Remapping direction sound and no longer a major redesign risk: custom InputReader/PlayerInputFrame, explicit co-op join, per-player profiles, DeviceLost recovery, remap transaction safety, and accessibility baseline all support the intended "tank obeys instantly / these are my controls / co-op just works" fantasy. Remaining blockers are implementation-readiness closure items: accepted Input Architecture ADR, ControlsConfig/Profile/UserPreferences handoff, emergency reset gesture, DeviceLost recovery test seam, AC/tooling cleanup, and minimum semantic event contract. A focused closure patch was applied in the same session to `input-remapping.md` covering those blocker clusters; fresh re-review is recommended before marking Approved.

Prior verdict resolved: Partially — prior NEEDS REVISION contract blockers were reduced to implementation-readiness closure, but final approval still requires re-review and accepted Input Architecture ADR.

## Review — 2026-07-08 — Verdict: APPROVED (pending Input Architecture ADR)
Scope signal: XL (foundation system)
Specialists: game-designer, systems-designer, qa-lead, ux-designer, godot-specialist
Blocking items: 9 GDD patches + 8 ADR items | Recommended: 12

Summary: Fresh full independent re-review found the core architecture solid. Custom InputReader/PlayerInputFrame, per-player ownership, transactional remapping, and WCAG-compliant emergency reset correctly support the three stated fantasies. Blocking patches applied: DeviceLost accepts any device (no ownership deadlock), emergency reset works in all contexts including Rebinding capture, ui_nav/ui_accept now have locked fallbacks, emergency reset changed from F12 to Esc/Menu-Start (3s hold) with progress UI, performance budget adjusted to realistic GDScript levels (0.50ms avg / 0.75ms p95), static contract scanning downgraded to best-effort advisory with MockInputProxy integration tests as primary enforcement, 8 new negative-test ACs added, pause_requested immediately suppresses remaining-tick gameplay actions, toggle-charge UX clarified with persistent HUD indicator required, prompt glyphs changed to global device takeover to eliminate visual tiling. Remaining blocking work is the Input Architecture ADR which must lock 8 technical implementation details (event accumulator, _input vs _unhandled_input ordering, Godot 4.6 dual-focus, test injection dual-path, hotplug debouncing, schema migration, crash recovery, explicit engine-safe default bindings).

Prior verdict resolved: Yes — all prior NEEDS REVISION blockers addressed; GDD is approved subject to ADR completion before implementation stories.

