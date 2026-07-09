# Architecture Review Report

> **Date**: 2026-06-16
> **Engine**: Godot 4.6 (pinned 2026-02-12)
> **Mode**: full
> **GDDs Reviewed**: 1 (`design/gdd/config-data-driven.md` — Approved)
> **ADRs Reviewed**: 1 (`docs/architecture/adr-0001-config-catalog-architecture.md` — Accepted)
> **Skill**: `/architecture-review` Phase 1–9

---

## Executive Summary

This is the project's **first** architecture review, run after the Config /
Data-Driven GDD (#26) was approved and ADR-0001 (Config Catalog Architecture)
was authored. The architectural surface is intentionally narrow: 26 of 27
systems still lack GDDs, and their downstream ADRs do not yet exist. The
review's effective scope is therefore "did ADR-0001 close every architectural
decision the GDD explicitly deferred to it?".

**Answer: yes, with three engine-spike placeholders flagged as follow-up
ADRs.** No coverage gaps, no cross-ADR conflicts, no deprecated APIs, no
stale engine versions, no GDD revision flags.

**Verdict: CONCERNS (non-blocking).**

---

## Traceability Summary

| Status | Count |
|--------|-------|
| ✅ Covered | 8 |
| ⚠️ Partial | 3 |
| ❌ Gap | 0 |
| **Total** | **11** |

> "Total" enumerates only architecturally-deferred TRs from
> `config-data-driven.md`. The bulk of the GDD (26 Core Rules, ~54 ACs, F-1
> through F-5, the full D.5 API surface) is **GDD-locked** and not duplicated
> in the ADR layer by design — the ADR addresses only the six items the GDD
> handed off plus three engine-spike follow-ups.

### Full Matrix

| TR-ID | GDD section | Requirement | ADR coverage | Status |
|-------|-------------|-------------|--------------|--------|
| TR-config-001 | Rule 17 / Edge Cases CSV / AC-CSV-00 | CSV import pipeline (headless CI / VCS / determinism) | ADR-0001 Decision 1 (build-script + headless CI; `tools/import.sh`; `--check` golden mode; LF pin via `.gitattributes`) | ✅ Covered |
| TR-config-002 | D.5 ConfigKeys hand-off | `ConfigKeys` generation pipeline (codegen vs hand) | ADR-0001 Decision 2 (hand-authored + manifest-CI-grep; codegen deferred with re-eval triggers ≥30 configs OR 2 drift incidents) | ✅ Covered |
| TR-config-003 | F-4 warm-cache target | Reference hardware spec for boot-budget measurement | ADR-0001 Decision 3 (Steam Deck OLED TARGET + low-end-PC FLOOR composite; LCD fallback ≤15% delta) | ✅ Covered |
| TR-config-004 | AC-Schema-02 + Save GDD #22 | Schema migration policy for `BaseConfig.version` | ADR-0001 Decision 4 (additive-only; rename/type-change/remove forbidden until #22) | ⚠️ Partial — non-additive migration policy intentionally deferred to Save GDD #22 |
| TR-config-005 | F-4 LKG | LKG fallback policy (lazy vs eager) | ADR-0001 Decision 5 (lazy-load formalised; eager-load banned via `tools/ci/check_no_eager_lkg.sh`) | ✅ Covered |
| TR-config-006 | D.5 / AC-Seams-00 | Mock seam interface contracts (7 mocks) | ADR-0001 Decision 6 (interface contracts locked; impl ownership handed to GDD #27) | ✅ Covered |
| TR-config-007 | Edge Cases "@abstract func enforcement timing" / Rule 4 | `@abstract func` rejection-timing on `Resource`/`RefCounted` bases | ADR-0001 §"Engine Spike Follow-Ups" — placeholder ADR-0002 (not yet written) | ⚠️ Partial — placeholder; documented fallback (`assert(false, ...)`) protects contract |
| TR-config-008 | D.5 BaseConfig extensible methods | `engine_safe_default` static-dispatch syntax in GDScript 4.6 | ADR-0001 §"Engine Spike Follow-Ups" — placeholder ADR-0003 | ⚠️ Partial — placeholder; affects exactly one line of catalog code |
| TR-config-009 | Edge Cases Mutation / AC-Mut-03 | `duplicate_deep()` cyclic-graph behaviour | ADR-0001 §"Engine Spike Follow-Ups" — placeholder ADR-0004 | ⚠️ Partial — placeholder; depth-8 heuristic provides interim safety |
| TR-config-010 | Rule 22 / AC-API-03 | `ConfigCatalog` autoload-list-first invariant | ADR-0001 §GDD Requirements + Migration Plan item 1 (formalises `tools/ci/check_autoload_first.sh`) | ✅ Covered |
| TR-config-011 | Rule 26 | Script-rooted Autoload (not scene-rooted) | ADR-0001 architecture diagram + AC-API-03 regex | ✅ Covered |

---

## Coverage Gaps (no ADR exists)

**None at architectural-decision level for the GDDs currently authored.**

The three ⚠️ Partial entries are *placeholders* explicitly scoped by ADR-0001's
"Engine Spike Follow-Ups" section as follow-up ADRs that will land separately.
ADR-0001 documents fallback strategies for each so the contract is not at risk
if a spike returns a surprising result.

The 26 unwritten GDDs (Tank Movement, Damage Resolution, Resources, etc.) will
each generate their own architectural decisions when authored. They are not
counted as gaps here because their *requirements* don't exist yet.

---

## Cross-ADR Conflicts

**None.** Only one ADR exists. Conflict detection requires ≥2 ADRs.

### ADR Dependency Order (topological)

```
Foundation (no dependencies):
  1. ADR-0001 — Config Catalog Architecture (Accepted 2026-06-16)

Pending (placeholders, do not block):
  2. ADR-0002 — @abstract func rejection-timing spike   (depends on ADR-0001)
  3. ADR-0003 — engine_safe_default dispatch syntax     (depends on ADR-0001)
  4. ADR-0004 — duplicate_deep() cyclic behaviour       (depends on ADR-0001)
```

No cycles, no unresolved Accepted-state references.

---

## GDD Revision Flags

**None — all GDD assumptions are consistent with verified engine behaviour.**

The one place engine reality could conflict (the `@abstract func` decorator
on `Resource`/`RefCounted` bases — 4.5 release notes only show Node-derived
examples) is **already hedged in `config-data-driven.md` Edge Cases line
1074–1085**: the GDD documents the defensive interpretation with pinned
regex AC-Load-07 that survives whichever rejection-point the spike
ultimately pins. No GDD revision required.

---

## Engine Compatibility Audit

**Engine**: Godot 4.6 (pinned 2026-02-12). LLM knowledge cutoff: May 2025
(predates 4.4 / 4.5 / 4.6).

### ADR Engine Compatibility section coverage

`ADR-0001` includes Engine Compatibility section: ✅ 1/1.

### Post-Cutoff API References

| API | Version | Used by | Notes |
|---|---|---|---|
| `Resource.duplicate_deep()` | 4.5+ | ADR-0001 Decision 6 mock seam; GDD Rule 20; F-2 `_deep_copy` | ✅ Replaces deprecated `duplicate(true)` for nested resources |
| `@abstract func` decorator | 4.5+ | GDD Rule 4 (`BaseConfig.validate`); D.5 abstract classes (`ConfigReader`, `ConfigModifier`, `CatalogInvariant`) | **HIGH risk** explicitly flagged in ADR-0001 Risks table; spike ADR-0002 must verify on `RefCounted`/`Resource` bases (4.5 release notes only show Node-derived examples). Documented fallback: `assert(false, "abstract")` stubs. |
| `FileAccess.store_*` returning `bool` | 4.4+ | ADR-0001 Decision 1 `csv_to_tres.gd` | ✅ Pinned must-check-bool to keep warnings-as-errors CI clean |
| `OS.get_cmdline_user_args()` | pre-cutoff | ADR-0001 Decision 1 CLI arg parsing | ✅ Correctly pinned vs `get_cmdline_args()` (which includes engine flags) |

### Stale Version References

**None.** ADR-0001 is the only ADR; explicitly pinned to 4.6 (2026-02-12).

### Deprecated API References

**None.** ADR-0001 explicitly rejects `duplicate(true)`; GDD Rule 20 forbids
`duplicate()` and `duplicate(true)` for nested resources.

### Engine Specialist Findings

Engine-specialist validation was completed during ADR authoring and recorded
in `production/session-state/active.md`:

> APPROVE_WITH_NOTES (5 notes incorporated, 0 blocking)

The five notes have been folded into ADR-0001 already; no additional engine
findings emerged in this review.

---

## Architecture Document Coverage

`docs/architecture/architecture.md` does not exist. **N/A at this stage** —
only one system has been designed; the system-level architecture diagram
embedded in ADR-0001 is sufficient for the current scope. A standalone
architecture overview document becomes meaningful once ≥3-4 systems have
ADRs.

---

## Reflexion Log

`docs/consistency-failures.md` does not exist. No CONFLICT entries to log
(no conflicts detected).

---

## Verdict: CONCERNS (non-blocking)

> **Concerns** = recommendations to track, not blockers. The GDD #26 Approved
> + ADR-0001 Accepted boundary is structurally sound; the concerns below are
> hygiene items that should land before Production phase but do not block
> additional consumer GDDs from being authored.

### Concerns

1. **Three engine-spike ADRs (ADR-0002 / 0003 / 0004) are placeholders.**
   Each has a documented fallback in ADR-0001 so the *contract* is not at
   risk; only specific call-site syntax may need amendment after the spikes
   land. They can be written in parallel (independent engine experiments).
   Recommended order: ADR-0002 (`@abstract` rejection-timing) first — its
   payoff is largest because it pins AC-Load-07's regex and could trigger
   the `assert(false, ...)` fallback strategy if the spike rejects.

2. **Save schema migration is intentionally gated on Save GDD #22.**
   ADR-0001 Decision 4 (additive-only until #22) is explicit; AC-Schema-02
   stays ADVISORY-gated until #22 is authored. Documented as design intent,
   not as a gap.

3. **Architectural surface is concentrated on one system.** 26 of 27
   systems still lack GDDs. Expected at concept stage; flagged so it is
   not misread as coverage failure. The next architecture review should
   run after each new GDD's ADR is Accepted, to keep the matrix incremental.

### Strengths

- All six architecturally-deferred TRs from `config-data-driven.md` are
  closed by Decisions 1–6.
- Engine compatibility audit clean: no deprecated APIs, no stale versions,
  HIGH-risk areas explicitly flagged with documented fallbacks.
- ADR/GDD boundary is clean — ADR does not re-litigate GDD contract.
- Mock seam contracts are pre-locked for GDD #27 authoring (no risk of
  signature drift).

### Blocking Issues

**None.**

---

## Required ADRs (recommended order; none blocking)

1. **ADR-0002** — `@abstract func` rejection-timing spike on `RefCounted`/`Resource`
   bases (Foundation; affects AC-Load-07 + every abstract class in D.5).
2. **ADR-0003** — `engine_safe_default` static-dispatch syntax spike (Foundation;
   affects exactly one line of catalog dispatch).
3. **ADR-0004** — `duplicate_deep()` cyclic-graph behaviour spike (Foundation;
   affects whether the depth-8 heuristic stays or tightens).

---

## Pre-Gate Checklist

Status check via Glob:

| Item | Status | Action |
|---|---|---|
| `tests/unit/` directory | ❌ missing | run `/test-setup` |
| `tests/integration/` directory | ❌ missing | run `/test-setup` |
| `.github/workflows/tests.yml` | ❌ missing | run `/test-setup` |
| `design/accessibility-requirements.md` | ❌ missing | run `/ux-design` |
| `design/ux/interaction-patterns.md` | ❌ missing | run `/ux-design` |

**`/gate-check pre-production` is NOT yet a valid next step** — `/test-setup`
and `/ux-design` must run before gate-check.

---

## Rerun Trigger

Re-run `/architecture-review` after each new ADR is `Accepted` to verify
incremental coverage. The Phase 8 traceability index will be appended-to,
never overwritten.
