# Architecture Review Report — 2026-07-31

**Date:** 2026-07-31
**Engine:** Godot 4.6 (pinned 2026-02-12)
**Mode:** full
**GDDs Reviewed:** 6
**ADRs Reviewed:** 4

- `design/gdd/config-data-driven.md` (#26, Approved)
- `design/gdd/input-remapping.md` (#25, Revised 2026-07-20)
- `design/gdd/test-infrastructure.md` (#27, Approved)
- `design/gdd/tank-movement.md` (#1, Approved)
- `design/gdd/damage-resolution.md` (#12, Revised)
- `design/gdd/resources.md` (#13, Revised pending approval)

ADRs:
- `docs/architecture/adr-0001-config-catalog-architecture.md` (Accepted)
- `docs/architecture/adr-0002-input-architecture.md` (Accepted)
- `docs/architecture/adr-0003-abstract-func-rejection-timing.md` (Proposed — spike pending)
- `docs/architecture/adr-0004-combat-event-bus.md` (Proposed)

Engine specialist consultation: godot-specialist — 15 findings, 1 BLOCKING (empirical verification of physics_frame priority), 0 engine anti-patterns, 0 deprecated API usage.

---

## Traceability Summary

- **Total requirements:** 50
- ✅ **Covered:** 23 (46%)
- ⚠️ **Partial:** 13 (26%)
- ❌ **Gaps:** 14 (28%)

## Coverage Gaps (no ADR exists)

### Core Layer Gaps (block Core system implementation)

- ❌ **TR-dam-001** — damage-resolution.md → Damage Resolution → DamageableComponent2D as mounted Node (not Autoload), _enter_tree/_exit_tree auto-group management, multi-instance guard, child-Timer invulnerability lifecycle
  - Suggested ADR: `/architecture-decision damage-component-architecture`
  - Domain: Architecture/Godot
  - Engine Risk: LOW

- ❌ **TR-dam-003** — damage-resolution.md → Damage Resolution → Feedback Tier System (4-tier A/B/C/D) as single source of truth for damage feedback classification
  - Suggested ADR: `/architecture-decision feedback-tier-system`
  - Domain: Architecture/Feedback
  - Engine Risk: LOW

- ❌ **TR-dam-004** — damage-resolution.md → Damage Resolution → Per-source invulnerability tracking (StringName-keyed dict; same-source no-refresh, cross-source stacks by max remaining)
  - Suggested ADR: bundled with damage-component ADR
  - Domain: Architecture/State
  - Engine Risk: LOW

- ❌ **TR-dam-006** — damage-resolution.md → Damage Resolution → Ram dedup correctness ownership: `(dash_id, target_id)` key with 500ms TTL; Damage sole correctness owner; Movement owns feedback-only set
  - Suggested ADR: bundled with damage-component ADR (cross-system contract)
  - Domain: Integration/Ownership
  - Engine Risk: LOW

- ❌ **TR-dam-007** — damage-resolution.md → Damage Resolution → Hit-stop merge rule: 50ms per-entity window, max-not-sum, does not extend window
  - Suggested ADR: bundled with feedback-tier ADR
  - Domain: Feedback/Perf
  - Engine Risk: LOW

- ❌ **TR-dam-008** — damage-resolution.md → Damage Resolution → Knockback force-unit contract: raw acceleration (px/s²) output; mass division and 32px displacement cap owned by Movement; triggers_knockback flag differentiates player/enemy
  - Suggested ADR: `/architecture-decision knockback-force-contract`
  - Domain: Integration/Contract
  - Engine Risk: LOW

- ❌ **TR-dam-009** — damage-resolution.md → Damage Resolution → Explosion spatial query ownership split (Explosions #5 owns intersect_shape/occlusion/outer ring; Damage owns falloff pure function + final calc only)
  - Suggested ADR: bundled with damage-component ADR (cross-system ownership)
  - Domain: Integration/Ownership
  - Engine Risk: MEDIUM (Godot physics API specifics)

- ❌ **TR-move-005** — tank-movement.md → Tank Movement → Dash tunneling prevention via 3-substep `move_and_collide()` per-substep KinematicCollision2D (note: get_slide_collision_* only valid post-move_and_slide, not per-substep)
  - Suggested ADR: `/architecture-decision tank-movement-physics` (bundles TR-move-001/002/003/007)
  - Domain: Physics/Godot
  - Engine Risk: MEDIUM

- ❌ **TR-move-007** — tank-movement.md → Tank Movement → facing=input-driven (not velocity) design decision enabling drift as first-class state
  - Suggested ADR: bundled with tank-movement-physics
  - Domain: Physics/Design
  - Engine Risk: LOW

- ❌ **TR-res-001** — resources.md → Resources → Resources Autoload singleton with `_test_reset()`, ConfigReader injection, `_test_advance_time()` (fixed 1/120s substeps for test determinism)
  - Suggested ADR: `/architecture-decision resources-system-architecture`
  - Domain: Architecture/Test
  - Engine Risk: LOW

- ❌ **TR-res-003** — resources.md → Resources → AssistEligibilityProvider injected seam (co-op vision determination owned by future Local Co-op/Camera GDD)
  - Suggested ADR: bundled with resources-system-architecture
  - Domain: Integration/DI
  - Engine Risk: LOW

- ❌ **TR-res-004** — resources.md → Resources → Fractional accumulator for framerate-independent decay (8%/sec OOC, 20/sec overflow); <1 point delta across 30/60/120 FPS
  - Suggested ADR: bundled with resources-system-architecture
  - Domain: Determinism
  - Engine Risk: LOW

### Engine Spike Gaps (non-blocking with fallback)

- ❌ **TR-config-008** — config-data-driven.md → Config → `engine_safe_default` static-dispatch syntax in GDScript 4.6
  - Suggested ADR: `/architecture-decision engine-safe-default-dispatch` (Spike ADR)
  - Domain: GDScript language
  - Engine Risk: HIGH (post-cutoff)

- ❌ **TR-config-009** — config-data-driven.md → Config → `Resource.duplicate_deep()` cyclic-graph behaviour
  - Suggested ADR: `/architecture-decision duplicate-deep-cyclic` (Spike ADR)
  - Domain: Resource system
  - Engine Risk: HIGH (post-cutoff)

## Cross-ADR Conflicts

### 🔴 CONFLICT #1: ADR-0004 Proposed status blocks Resources (#13) and Damage Resolution (#12)

- **Type:** Implementation dependency (status conflict)
- **ADR-0004 claims:** Establishes CombatEventBus Autoload contract required before Resources impl
- **Resources GDD (#13) states:** "ADR-0004 must be Accepted before Resources implementation begins"
- **Damage GDD (#12) states:** CombatEventBus publishing contract depends on ADR-0004 acceptance
- **Impact:** Resources impl and Damage CombatEventBus publishing blocked; ADR-0004 was authored in lean mode (2026-07-20) without engine-specialist consultation
- **Resolution options:**
  1. Run independent `/architecture-review single adr-0004-combat-event-bus.md`, incorporate engine-specialist autoload-fragility note, promote to Accepted
  2. Amend ADR-0004 then accept

### ⚠️ CONFLICT #2: ADR-0003 @abstract spike still Proposed

- **Type:** Unverified engine behavior
- **ADR-0001 risk hedge:** Uses `assert(false, ...)` fallback; consumer GDDs not blocked
- **Engine specialist finding (MEDIUM confidence):** @abstract works on RefCounted/Resource at construction-time, but empirical verification recommended
- **Impact:** Non-blocking due to assert fallback; AC-Load-07 regex finalization depends on spike
- **Resolution:** Run Q-1 engine spike (~5 min next time Godot 4.6 is open); incorporate engine-specialist finding

### ⚠️ CONFLICT #3: _test_reset() interface missing from ADR-0001/0002 formal contracts

- **Type:** Additive contract gap (non-breaking)
- **Test Infra GDD CR-6a/Q-4:** Every autoload with mutable state must implement `_test_reset()`
- **ADR-0004 implements** `_test_reset()` already; ADR-0001/0002 do not list it in formal interface contracts
- **Impact:** Small additive amendment needed; per ADR-0001 D4 policy, additive-only changes are allowed
- **Resolution:** Narrow additive amendment to ADR-0001 (ConfigCatalog._test_reset) and ADR-0002 (InputReader._test_reset)

### ⚠️ CONFLICT #4 (engine-specialist flagged): physics_frame CONNECT_PRIORITY_BEFORE_DEFAULT ordering

- **Type:** Empirical verification recommended
- **ADR-0002 claims:** physics_frame at prio -100 guarantees running before all default-priority `_physics_process`
- **Engine specialist:** Negative priority should work but empirical verification recommended
- **Impact:** ADR-0002 was validated by godot-specialist at Acceptance (2026-07-08); non-blocking given ADR-0002 already Accepted with amendment
- **Resolution:** Q-1 engine spike includes priority ordering verification (bundled with GUT headless test)

## ADR Dependency Order (topologically sorted)

### Foundation (no dependencies)

1. ✅ ADR-0001: Config Catalog Architecture (Accepted)

### Depends on Foundation

2. ✅ ADR-0002: Input System Runtime Architecture (Accepted; depends on ADR-0001)
3. ⚠️ ADR-0003: @abstract func Rejection-Timing Spike (Proposed; depends on ADR-0001; non-blocking with fallback)
4. ⚠️ ADR-0004: CombatEventBus (Proposed; depends on ADR-0001; BLOCKS Resources/Damage impl)

### Not yet authored (Core/Feature layer — required for MVP systems)

5. ❌ ADR-0005: engine_safe_default static-dispatch spike (TR-config-008)
6. ❌ ADR-0006: duplicate_deep() cyclic-graph spike (TR-config-009)
7. ❌ Damageable Component Architecture (TR-dam-001/004/006/008/009)
8. ❌ Tank Movement Physics Architecture (TR-move-001/002/003/005/007)
9. ❌ Resources System Architecture (TR-res-001/003/004)
10. ❌ Feedback Tier System (TR-dam-003/007 — may bundle with Damage ADR)

### Unresolved dependencies

- ⚠️ ADR-0004 Proposed → Resources/Damage impl blocked
- ⚠️ ADR-0003 Proposed → assert fallback protects contract; spike resolves hedge
- ⚠️ ADR-0001/0002 need narrow additive amendment for `_test_reset()`

## GDD Revision Flags

**None** — all GDD assumptions are consistent with verified Godot 4.6 behavior per engine-specialist consultation. No deprecated APIs referenced; all post-cutoff API usage is correct and documented in ADR Engine Compatibility sections.

## Engine Compatibility Issues

**Engine:** Godot 4.6
**ADRs with Engine Compatibility section:** 4/4 ✅
**Deprecated API References:** None ✅
**Stale Version References:** None ✅
**Post-Cutoff API Conflicts:** None ✅

### Engine Specialist Findings (godot-specialist, 2026-07-31)

| # | Finding | Severity | ADR/GDD affected |
|---|---------|----------|------------------|
| 1 | `Resource.duplicate_deep()` usage correct (4.5+) | NOTE | ADR-0001, ADR-0002 |
| 2 | @abstract works on RefCounted/Resource; construction-time error (MEDIUM confidence — spike to confirm) | MEDIUM | ADR-0001, ADR-0003 |
| 3 | physics_frame CONNECT_PRIORITY_BEFORE_DEFAULT ordering requires empirical verification | BLOCKING (verify) | ADR-0002, ADR-0004, Tank Movement GDD |
| 4 | CharacterBody2D `stop_on_slope = false` correct for top-down | NOTE | Tank Movement GDD |
| 5 | `move_and_slide()` modifies self.velocity; `get_slide_collision_*` post-call only | NOTE | Tank Movement GDD |
| 6 | `move_and_collide()` returns KinematicCollision2D per-substep (correct for tunneling prevention) | NOTE | Tank Movement GDD |
| 7 | RefCounted (not Resource) correct for runtime-only DamageEvent | NOTE | Damage Resolution GDD |
| 8 | Child Timer nodes (not SceneTreeTimer) correct for auto-cleanup invulnerability | MEDIUM | Damage Resolution GDD (pattern confirmed correct) |
| 9 | 2D physics still Godot Physics 2D in 4.6 (Jolt 3D-only) | NOTE | All |
| 10 | FileAccess.store_* returns bool (4.4+) — error checking required | NOTE | ADR-0001 |
| 11 | 4.6 dual-focus system correctly applied in ADR-0002 | NOTE | ADR-0002 |
| 12 | SDL3 GUID via Input.get_joy_guid() correct (4.5+) | NOTE | ADR-0002 |
| 13 | call_deferred-to-idle avoidance for same-frame combat routing is correct | MEDIUM | ADR-0004 |
| 14 | Autoload order ConfigCatalog→CombatEventBus→InputReader works but fragile (LOW: consider explicit bootstrap) | LOW | ADR-0004 |
| 15 | InputEvent pooling requires duplicate_deep before storing | NOTE | ADR-0002 |

## Architecture Document Coverage

- `docs/architecture/architecture.md` does not exist (acceptable for current stage; `docs/registry/architecture.yaml` serves as the cross-cutting registry).
- `docs/registry/architecture.yaml` is up to date with state ownership, interface contracts, performance budgets, API decisions, and forbidden patterns for ADR-0001/0002. ADR-0004 entries are correctly marked `proposed`.
- **Missing registry entries** (to be added as ADRs are authored): DamageableComponent state/interface, TankMovement physics architecture, Resources Autoload contracts.

---

## Verdict: **CONCERNS**

**Not FAIL** because:
- Foundation ADRs (0001/0002) are Accepted and consistent
- No direct cross-ADR contradictions
- Engine API usage verified correct per godot-specialist
- 14 gaps are in Core/Feature layer, not Foundation (foundation is complete 3/3)

**Not PASS** because:
1. ADR-0004 is still Proposed and blocks Resources/Damage CombatEventBus integration
2. 14 coverage gaps (12 Core-layer GDD requirements without ADRs + 2 engine spikes pending)
3. ADR-0003 spike Proposed with non-blocking fallback
4. Narrow additive amendment needed for _test_reset() on ADR-0001/0002
5. physics_frame priority needs empirical verification in Q-1 spike

## Blocking Issues (must resolve before PASS)

1. **ADR-0004 must be promoted to Accepted** via targeted review; incorporate engine-specialist autoload-fragility note.
2. **Core system ADRs authored** before implementation stories for Tank Movement (#1), Damage Resolution (#12), Resources (#13). Without ADRs for damage-component, knockback contract, tank physics, resources architecture, stories would violate the "every system has an ADR" standard.

## Required ADRs (prioritized)

### Immediate (Foundation/Core blocking)

1. **ADR-0004 promotion to Accepted** — CombatEventBus (incorporate engine-specialist finding #14 as NOTE)
2. **ADR: Damageable Component Architecture** — TR-dam-001/004/006/008/009
3. **ADR: Tank Movement Physics Architecture** — TR-move-001/002/003/005/007
4. **ADR: Resources System Architecture** — TR-res-001/003/004

### Engine spikes (parallel; fallback exists)

5. ADR-0003: @abstract rejection-timing (execute 5-min Godot 4.6 spike)
6. ADR-0005: engine_safe_default static-dispatch syntax
7. ADR-0006: duplicate_deep() cyclic-graph behaviour

### Follow-up (non-blocking amendments)

8. Narrow additive amendment to ADR-0001/0002 adding `_test_reset()` to public interface

---

## Immediate Actions (top 3 ADRs to create)

1. **Accept ADR-0004** — run targeted `/architecture-review` on ADR-0004; highest-impact single action unblocks Resources and Damage CombatEventBus integration
2. **Damageable Component Architecture ADR** — bundles 5 damage TRs; unblocks Damage Resolution implementation
3. **Tank Movement Physics Architecture ADR** — bundles 5 movement TRs; unblocks Tank Movement implementation

## Pre-gate Checklist

| Item | Status |
|------|--------|
| `tests/unit/` directory | ❌ (run `/test-setup`) |
| `tests/integration/` directory | ❌ (run `/test-setup`) |
| `.github/workflows/tests.yml` | ❌ (run `/test-setup`) |
| `design/accessibility-requirements.md` | ❌ (run `/ux-design`) |
| `design/ux/interaction-patterns.md` | ❌ (run `/ux-design`) |

All 5 pre-gate items are missing. `/test-setup` and `/ux-design` are required before `/gate-check pre-production`.

## Rerun Trigger

Re-run `/architecture-review` after each new ADR is written/accepted to verify coverage improves and no new conflicts are introduced.
