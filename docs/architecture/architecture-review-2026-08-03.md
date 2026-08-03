# Architecture Review Report - 2026-08-03

**Date:** 2026-08-03
**Engine:** Godot 4.6 (pinned 2026-02-12; spike-verified 4.6.3-stable)
**Mode:** full
**GDDs Reviewed:** 7
**ADRs Reviewed:** 10

GDDs:
- `design/gdd/config-data-driven.md` (#26, Approved)
- `design/gdd/input-remapping.md` (#25, Revised 2026-07-20)
- `design/gdd/test-infrastructure.md` (#27, Approved)
- `design/gdd/tank-movement.md` (#1, Approved)
- `design/gdd/damage-resolution.md` (#12, Revised)
- `design/gdd/resources.md` (#13, Revised pending approval)
- `design/gdd/game-concept.md` + `design/gdd/systems-index.md` (concept + enumeration)

ADRs:
- `docs/architecture/adr-0001-config-catalog-architecture.md` (Accepted)
- `docs/architecture/adr-0002-input-architecture.md` (Accepted)
- `docs/architecture/adr-0003-abstract-func-rejection-timing.md` (Accepted - spike executed 2026-07-31)
- `docs/architecture/adr-0004-combat-event-bus.md` (Accepted)
- `docs/architecture/adr-0005-engine-safe-default-syntax.md` (Accepted - spike executed 2026-07-31)
- `docs/architecture/adr-0006-duplicate-deep-cyclic.md` (Accepted - spike executed 2026-07-31)
- `docs/architecture/adr-0007-physics-frame-ordering.md` (Accepted - empirical correction)
- `docs/architecture/adr-0008-damageable-component-architecture.md` (Accepted)
- `docs/architecture/adr-0009-tank-movement-physics.md` (Accepted)
- `docs/architecture/adr-0010-resources-system-architecture.md` (Accepted)

Engine specialist consultation: godot-specialist - launched for cross-ADR engine-API consistency verification (process_physics_priority, @abstract, engine_safe_default dispatch, duplicate_deep cycles, CONNECT_ONE_SHOT, CharacterBody2D semantics).

---

## Traceability Summary

| Metric | Prior (2026-07-31) | This Review (2026-08-03) |
|---|---|---|
| Total requirements | 50 | 50 |
| ✅ Covered | 23 (46%) | **49 (98%)** |
| ⚠️ Partial | 13 (26%) | **1 (2%)** |
| ❌ Gaps | 14 (28%) | **0 (0%)** |

**Progress since prior review:** Seven ADRs moved from Proposed/missing to Accepted (ADR-0003/0004/0005/0006/0008/0009/0010). Three engine spikes (ADR-0003/0005/0006) were executed on Godot 4.6.3-stable with source inspection. The entire Core layer (Tank Movement #1, Damage Resolution #12, Resources #13 - 22 TRs) is now architecturally covered. ADR-0007 corrected a hallucinated signal-priority API across the ADR set.

## Coverage Gaps (no ADR exists)

**None.** All 50 TRs have architectural coverage.

The single ⚠️ Partial item is **TR-test-001** (Q-1 GUT headless invocation spike) - a non-architecture ~5-minute engine verification that blocks Test Infrastructure implementation stories but does not represent an architectural decision gap.

## Cross-ADR Conflicts

**No blocking architectural conflicts** detected. All 10 ADRs are mutually consistent at the decision level. Six categories of **documentation drift** were found - ADRs were updated but downstream references did not follow:

### Conflict 1: Stale "Proposed" labels in `tr-registry.yaml`
- **Type:** Documentation drift / status inconsistency
- **Claim:** Multiple `notes:` fields state "Locked by ADR-0008 (Proposed)", "Locked by ADR-0009 (Proposed)", "Spike ADR-0003 authored 2026-07-08 (Proposed, pending execution)", "ADR-0005/0006 authored 2026-07-31 (Proposed, pending execution)", "ADR-0004 Proposed; needs promotion to Accepted", "Reuses ADR-0004 allocate_action_id(); ADR-0004 is Proposed", "ADR-0004 ordering (Proposed)".
- **Reality:** ADR-0003/0004/0005/0006/0008/0009/0010 are all Accepted.
- **Impact:** LOW (notes are explanatory; `addressed_by` fields are correct) but misleads readers into thinking architecture is not finalized.
- **Resolution:** Batch-update "Proposed" -> "Accepted"; remove "pending execution" / "needs promotion" phrasing.

### Conflict 2: Stale "Proposed" cross-references in ADR bodies
- ADR-0008:18 "ADR-0004 (Proposed, CombatEventBus)"; :26 "ADR-0004 (Proposed...)"
- ADR-0009:40 "Reciprocal with ADR-0008 (DamageableComponent, Proposed)"
- ADR-0010:40 "ADR-0004 (Proposed...)", "ADR-0007 (Pending spike...)", "ADR-0008 (Proposed...)", "ADR-0009 (Proposed...)"
- **Resolution:** Update cross-references to Accepted.

### Conflict 3 (🔴 GDD Revision Flag): GDDs describe `physics_frame` mechanism disproven by ADR-0007
- **Type:** Integration contract conflict (GDD assumes an engine API that does not exist)
- **resources.md:147** - "Resources 缓存当前物理帧事件，并在 `SceneTree.physics_frame` 优先级+1000 的 frame-end 处理器中统一排序结算"
- **tank-movement.md:665** - "第二 pass（所有单位 move_and_slide() 之后通过 `SceneTree.physics_frame` 信号统一执行"
- **tank-movement.md:684** - "Pass 2: physics_frame 信号触发后（所有坦克 move_and_slide 完成）"
- **Reality (ADR-0007, source-verified):** `Signal.connect()` takes exactly 2 args; **no signal-connection priority exists**. `SceneTree.physics_frame` fires BEFORE all `_physics_process` callbacks and **cannot be used for frame-end aggregation**. The correct mechanism is `Node.process_physics_priority` (lower = earlier): Resources at +1000, PushSettlement at +500.
- **Impact:** MEDIUM-HIGH - an implementer following GDD text would use a non-existent API and hit runtime errors. ADR-0007/0009/0010 code already uses `process_physics_priority` correctly, but GDD prose was not synchronized.
- **Resolution:** Rewrite affected GDD passages to reference `process_physics_priority` per ADR-0007/0009/0010.

### Conflict 4: Stale ADR-number references in GDDs
- **tank-movement.md:792** - "ADR-0006（新增，Tank Movement）" (the locked ADR is **ADR-0009**)
- **tank-movement.md:982** - "见 ADR-0006" (should be ADR-0009)
- **damage-resolution.md:547-553** - "Architecture Decision Required" still uses `[x] ADR-000x` placeholders (should reference ADR-0008 DamageableComponent + ADR-0004 CombatEventBus)
- **Resolution:** Update to actual ADR numbers.

### Conflict 5: `systems-index.md:44` stale status
- "#13 Resources ... Depends On: ... ADR-0004 (CombatEventBus, **Proposed**)" - ADR-0004 is Accepted.
- **Resolution:** "Proposed" -> "Accepted".

### Conflict 6: ADR-0010 internal inconsistency
- Architecture diagram text block (:122-128) states "Frame-End Aggregation Handler (PRIORITY = +1000) / Connected to `SceneTree.physics_frame` during _ready()"
- Prose :160 "all event routing uses physics_frame priority ordering"; :499 "ADR-0002's physics_frame priority pattern"; :566 "Pending spike: ADR-0007 ... will verify physics_frame priority ordering semantics"
- **But the code** (:203 `process_physics_priority = 1000`) and **Implementation Guideline 2** (:450) are correct.
- I.e., ADR-0010's code is correct; only the architecture-diagram text and prose residual mention `physics_frame` and "Pending spike ADR-0007" (ADR-0007 is Accepted).
- **Resolution:** Align diagram text with code; remove "Pending spike ADR-0007".

## ADR Dependency Order (topologically sorted, no cycles)

All ADRs are Accepted; all dependencies resolved; **no dependency cycles detected**.

```
Foundation (no dependencies):
  1. ADR-0001: Config Catalog Architecture
  2. ADR-0003: @abstract func rejection-timing spike (requires ADR-0001)
  3. ADR-0005: engine_safe_default static-dispatch spike (requires ADR-0001)
  4. ADR-0006: duplicate_deep cyclic-graph spike (requires ADR-0001)
  5. ADR-0007: Physics-tick ordering (requires ADR-0001, ADR-0002)

Core (depends on Foundation):
  6. ADR-0002: Input System Runtime Architecture (requires ADR-0001)
  7. ADR-0004: CombatEventBus (requires ADR-0001)

Feature/Core layer:
  8. ADR-0008: DamageableComponent2D (requires ADR-0001, ADR-0004)
  9. ADR-0009: Tank Movement Physics (requires ADR-0001; reciprocal ADR-0008)
  10. ADR-0010: Resources System (requires ADR-0001, ADR-0004, ADR-0007, ADR-0008, ADR-0009)
```

## GDD Revision Flags (Architecture -> Design Feedback)

| GDD | Assumption | Reality (from ADR/engine-reference) | Action |
|---|---|---|---|
| resources.md:147 | `physics_frame` priority +1000 for frame-end aggregation | ADR-0007 proves no such API; use `process_physics_priority=1000` (ADR-0010) | Revise GDD |
| tank-movement.md:665,684 | Second pass via `physics_frame` signal | ADR-0009 uses `process_physics_priority=+500` PushSettlement node | Revise GDD |
| tank-movement.md:792,982 | References "ADR-0006" | Actual ADR is ADR-0009 | Revise GDD |
| damage-resolution.md:547-553 | "ADR-000x" placeholders | ADR-0008 (DamageableComponent) + ADR-0004 (CombatEventBus) | Revise GDD |

> Note: Tank Movement (#1), Damage Resolution (#12), Resources (#13) are already marked "Needs Revision" in `systems-index.md`; the status field is correct. The table above lists the specific stale text to fix during revision.

## Engine Compatibility Issues

- **Version consistency:** All 10 ADRs target Godot 4.6. Consistent.
- **Post-Cutoff APIs:** `Resource.duplicate_deep()` (4.5+), `@abstract func` (4.5+), `FileAccess.store_*` returning `bool` (4.4+), `Node.process_physics_priority` (4.0+ standard). All verified empirically by spike ADRs on 4.6.3-stable.
- **Corrected hallucination:** ADR-0007 source-verified that `CONNECT_PRIORITY_BEFORE_DEFAULT` does not exist (PR #20567 never merged); all ADRs amended to use `process_physics_priority`.
- **Deprecated API usage:** None found. Typed signal connections, `instantiate()`, `duplicate_deep()`, `Time.get_ticks_msec()` all used correctly.
- **Engine Compatibility section completeness:** 10/10 ADRs contain the section.

## Architecture Document Coverage

`docs/architecture/architecture.md` does not exist (no orphaned architecture). Architecture is fully carried by the 10 ADRs; `systems-index.md` is the system enumeration. No missing systems in architecture vs. systems-index.

---

### Verdict: **CONCERNS**

All 50 technical requirements have architectural coverage (49 ✅ / 1 ⚠️), no blocking cross-ADR conflicts, no dependency cycles, and engine compatibility is consistent. **Not PASS** because GDD prose (resources.md, tank-movement.md) still describes the `physics_frame` mechanism that ADR-0007 source-level disproved, creating a risk that implementers follow stale GDD text and use a non-existent API; additionally the TR-registry and multiple ADR cross-references retain stale "Proposed" labels. These are documentation-drift issues, not architectural contradictions - the ADRs (authoritative architectural truth) are internally consistent and all Accepted.

### Blocking Issues (must resolve before PASS)

None blocking at the architecture level. The following documentation debt is recommended for cleanup before implementation stories begin:

1. Batch-correct "Proposed" -> "Accepted" in `tr-registry.yaml` notes (Conflict 1)
2. Correct "Proposed" cross-references in ADR-0008/0009/0010 (Conflict 2)
3. Correct GDD `physics_frame` text: resources.md:147, tank-movement.md:665/684 -> `process_physics_priority` (Conflict 3, 🔴 highest priority)
4. Correct GDD ADR numbers: tank-movement.md ADR-0006->0009; damage-resolution.md ADR-000x->0008/0004 (Conflict 4)
5. Correct systems-index.md:44 (Conflict 5)
6. Correct ADR-0010 internal diagram text + remove "Pending spike ADR-0007" (Conflict 6)
7. Execute Q-1 GUT headless spike (TR-test-001, ⚠️)

### Required ADRs

None. All required ADRs exist and are Accepted.

### Pre-Gate Checklist

| Item | Status |
|---|---|
| `tests/unit/` and `tests/integration/` directories | ❌ do not exist |
| `.github/workflows/tests.yml` | ❌ does not exist |
| `design/accessibility-requirements.md` | ❌ does not exist |
| `design/ux/interaction-patterns.md` | ❌ does not exist |

All ❌ - `/gate-check` cannot run. Run `/test-setup` and `/ux-design` first.

---

## Immediate Actions

1. **Clean up documentation drift** (Conflicts 1-6 above) - highest leverage before implementation stories begin, especially Conflict 3 (GDD `physics_frame` text).
2. **Run `/test-setup`** - required before gate-check (test infrastructure dirs + CI workflow missing).
3. **Run `/ux-design`** - required before gate-check (accessibility + interaction-patterns files missing).
4. **Execute Q-1 GUT headless spike** (TR-test-001) when Test Infrastructure implementation begins.

## Rerun Trigger

Re-run `/architecture-review` after the documentation-drift cleanup to confirm all "Proposed" labels and `physics_frame` references are resolved and the verdict can move to PASS.
