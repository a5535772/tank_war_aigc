# Architecture Review Report

> **Date**: 2026-07-08
> **Engine**: Godot 4.6 (pinned 2026-02-12)
> **Mode**: full
> **GDDs Reviewed**: 3 (`design/gdd/game-concept.md` concept doc + `design/gdd/config-data-driven.md` #26 Approved + `design/gdd/input-remapping.md` #25 Approved-pending-ADR)
> **ADRs Reviewed**: 2 (`docs/architecture/adr-0001-config-catalog-architecture.md` — Accepted; `docs/architecture/adr-0002-input-architecture.md` — **Accepted 2026-07-08 after autoload-order amendment**)
> **Skill**: `/architecture-review` Phase 1–9
> **Previous review**: `docs/architecture/architecture-review-2026-06-16.md` (config-only, CONCERNS)

---

## Executive Summary

Second architecture review, run after the Input / Remapping GDD (#25) was approved
and ADR-0002 (Input System Runtime Architecture) was authored. The architectural
surface grew from one system/ADR to two. Config (#26) coverage is unchanged from
the 2026-06-16 review (8 ✅ / 3 ⚠️ engine-spike placeholders). Input (#25) adds
12 architecturally-deferred TRs, all addressed by ADR-0002.

**Two issues block ADR-0002 Acceptance** (both inside the Proposed ADR, both
easily resolved): an Autoload-ordering conflict with the Accepted ADR-0001, and
the ADR's own Proposed status. Coverage is complete (0 gaps), engine
compatibility is PASS-WITH-NOTES (godot-specialist second-opinion incorporated),
and no GDD requires revision.

**Verdict: CONCERNS.**

---

## Traceability Summary

| Status | Count |
|--------|-------|
| ✅ Covered | 20 |
| ⚠️ Partial | 3 |
| ❌ Gap | 0 |
| **Total** | **23** |

> 8 of the 20 ✅ are covered by ADR-0001 (Accepted); the other 12 are covered
> by ADR-0002 (**Accepted 2026-07-08 after amendment** — input implementation
> stories may now proceed). The 3 ⚠️ are config engine-spike placeholders
> (TR-config-007/008/009), carried over from the 2026-06-16 review and still
> unresolved (recommended ADR-0003/0004/0005).
>
> "Total" enumerates only requirements the GDDs explicitly hand off to the
> architecture layer. The bulk of both GDDs (Config: 26 Core Rules, F-1–F-5,
> ~54 ACs, full D.5 API surface; Input: 10 runtime rules, F-1–F-6, ~60 ACs,
> action/device/remapping schemas) is GDD-locked and not duplicated in the ADR
> layer by design.

### Full Matrix

#### Config / Data-Driven (#26) — ADR-0001 (Accepted)

| TR-ID | GDD section | Requirement | ADR coverage | Status |
|-------|-------------|-------------|--------------|--------|
| TR-config-001 | Rule 17 / AC-CSV-00 | CSV import pipeline (headless CI / VCS / determinism) | ADR-0001 Decision 1 | ✅ |
| TR-config-002 | D.5 ConfigKeys hand-off | `ConfigKeys` generation pipeline (codegen vs hand) | ADR-0001 Decision 2 | ✅ |
| TR-config-003 | F-4 warm-cache target | Reference hardware spec for boot-budget measurement | ADR-0001 Decision 3 | ✅ |
| TR-config-004 | AC-Schema-02 + Save GDD #22 | Schema migration policy for `BaseConfig.version` | ADR-0001 Decision 4 | ⚠️ Partial — non-additive deferred to Save GDD #22 |
| TR-config-005 | F-4 LKG | LKG fallback policy (lazy vs eager) | ADR-0001 Decision 5 | ✅ |
| TR-config-006 | D.5 / AC-Seams-00 | Mock seam interface contracts (7 mocks) | ADR-0001 Decision 6 | ✅ |
| TR-config-007 | Edge Cases "@abstract func timing" / Rule 4 | `@abstract func` rejection-timing on `Resource`/`RefCounted` bases | ADR-0001 §Engine Spike Follow-Ups → spike ADR (unnumbered) | ⚠️ Partial — placeholder; `assert(false,...)` fallback protects contract |
| TR-config-008 | D.5 BaseConfig extensible methods | `engine_safe_default` static-dispatch syntax in GDScript 4.6 | ADR-0001 §Engine Spike Follow-Ups → spike ADR (unnumbered) | ⚠️ Partial — placeholder; one-line call-site impact |
| TR-config-009 | Edge Cases Mutation / AC-Mut-03 | `duplicate_deep()` cyclic-graph behaviour | ADR-0001 §Engine Spike Follow-Ups → spike ADR (unnumbered) | ⚠️ Partial — placeholder; depth-8 heuristic interim |
| TR-config-010 | Rule 22 / AC-API-03 | `ConfigCatalog` autoload-list-first invariant | ADR-0001 §GDD Requirements + Migration Plan | ✅ |
| TR-config-011 | Rule 26 | Script-rooted Autoload (not scene-rooted) | ADR-0001 architecture diagram + AC-API-03 | ✅ |

#### Input / Remapping (#25) — ADR-0002 (Proposed)

| TR-ID | GDD anchor | Requirement | ADR-0002 section | Status |
|-------|------------|-------------|------------------|--------|
| TR-input-001 | §1.1, §1.8, Q-5 | Godot event entry points & scheduling (`physics_frame` CONNECT_PRIORITY_BEFORE_DEFAULT) | §Scheduling | ✅ (ADR Proposed) |
| TR-input-002 | §1.1 | Event accumulation — no lost button edges between physics ticks | §Event Accumulation | ✅ (ADR Proposed) |
| TR-input-003 | §1.1, §1.8 | Max input→gameplay latency (≤1 tick / 16.6ms) + measurement | §Scheduling | ✅ (ADR Proposed) |
| TR-input-004 | §1.1, §1.10, Q-5 | `PlayerInputFrame` immutability strategy in GDScript | §Immutability | ✅ (ADR Proposed) |
| TR-input-005 | §1.1, AC-Contract-01 | Godot Input/InputMap/raw-event API allowlist outside `src/core/input/**` | §Allowlist | ✅ (ADR Proposed) |
| TR-input-006 | §1.1, §4, Q-5 | UI router boundary — safe-escape, per-player focus, 4.6 dual-focus | §UI Router Boundary | ✅ (ADR Proposed) |
| TR-input-007 | §1.1, §8, Q-5 | Semantic event signal shape for UI/Audio subscribers | §Semantic Event Shape | ✅ (ADR Proposed) |
| TR-input-008 | §1.1, §6 r.40, Q-5 | `ControlsConfig` lifecycle + Config/UserPreferences handoff for `&"controls"` | §ControlsConfig Lifecycle | ✅ (ADR Proposed) |
| TR-input-009 | §3, §7 | Hot-plug & device lifecycle (debounce, 100ms grace, SDL3 GUID ladder) | §Hot-Plug | ✅ (ADR Proposed) |
| TR-input-010 | §6 r.47 | `InputBindingProfile` schema versioning & migration (`_extras` forward-compat) | §Schema Migration | ✅ (ADR Proposed) |
| TR-input-011 | Tuning Knobs, AC-Perf-02 | Performance allocation measurement mechanism | §Pooling + Performance Implications | ✅ (ADR Proposed) |
| TR-input-012 | §1.7, AC-Contract-01c | Test seam strategy (MockInputProxy unit / `parse_input_event` integration) | §Key Interfaces + Allowlist | ✅ (ADR Proposed) |

---

## Coverage Gaps (no ADR exists)

**None at architectural-decision level for the GDDs currently authored.**

The 3 ⚠️ Partial config entries are engine-spike placeholders explicitly scoped
by ADR-0001's "Engine Spike Follow-Ups" section as follow-up ADRs. The 12 Input
entries are fully addressed by ADR-0002 (its "GDD Requirements Addressed" table
maps each). The 25 unwritten system GDDs are not counted — their requirements do
not yet exist.

---

## Cross-ADR Conflicts

### 🔴 Conflict 1 — Autoload ordering (BLOCKING, resolvable)

**Type:** State management / Integration contract.

- **ADR-0001** (Accepted): Rule 22 + AC-API-03 require `ConfigCatalog` to be
  `project.godot` autoload[0], CI-enforced via `tools/ci/check_autoload_order.sh`
  asserting `keys[0] == "ConfigCatalog"`.
- **ADR-0002** (Proposed): §"Scheduling" point 1 states "InputReader is the
  **first Autoload** in Project Settings (before any other Autoloads)."
- **Impact:** Both cannot be autoload[0]. If ADR-0002 is Accepted as-written,
  AC-API-03 fails; if ConfigCatalog stays first, ADR-0002's claim is wrong.
  InputReader also `await`s `ConfigCatalog.ready_completed` (per ADR-0002
  §ControlsConfig Lifecycle), so it cannot meaningfully precede ConfigCatalog.
- **Engine-specialist verdict (CONFIRMED):** InputReader's tick-ordering
  guarantee comes from `physics_frame.connect(..., CONNECT_PRIORITY_BEFORE_DEFAULT)`
  (= -100) alone, which reliably runs its handler before any default-priority
  `_physics_process` **regardless of autoload list position**. The "first
  Autoload" claim is **unnecessary**.
- **Resolution (recommended):** Amend ADR-0002 §Scheduling point 1 to "InputReader
  is registered after ConfigCatalog (autoload[1]+); tick ordering is guaranteed
  by `CONNECT_PRIORITY_BEFORE_DEFAULT`, not autoload position." ConfigCatalog
  stays autoload[0] per ADR-0001.

### ⚠️ Conflict 2 — ADR numbering drift (consistency, non-blocking)

ADR-0001 §"Engine Spike Follow-Ups" + §"Related Decisions" and the TR-registry
notes for TR-config-007/008/009 promise ADR-0002 = `@abstract func` spike,
ADR-0003 = `engine_safe_default` spike, ADR-0004 = `duplicate_deep()` spike.
The actual ADR-0002 is **Input Architecture**, not a spike. Three stale
references need updating; the spike ADRs will take the next free numbers
(ADR-0003+, recommended order below).

---

## ADR Dependency Order (topological)

```
Foundation (no deps):
  1. ADR-0001 — Config Catalog Architecture (Accepted 2026-06-16) ✅

Depends on ADR-0001:
  2. ADR-0002 — Input System Runtime Architecture (Accepted 2026-07-08, after autoload-order amendment) ✅

Pending engine-spike placeholders (depend on ADR-0001; unnumbered after drift):
  3. @abstract func rejection-timing on RefCounted/Resource bases
  4. engine_safe_default static-dispatch syntax
  5. duplicate_deep() cyclic-graph behaviour
```

No cycles, no unresolved Accepted-state references. ⚠️ ADR-0002 is **Proposed** —
per its own Ordering Note, all `src/core/input/` implementation stories are
blocked until it is Accepted. ADR-0001's dependency (none) is satisfied; ADR-0002's
dependency (ADR-0001, Accepted) is satisfied.

---

## GDD Revision Flags

**None — all GDD assumptions are consistent with verified engine behaviour.**

The Autoload conflict is an ADR-vs-ADR claim, not a GDD assumption: the Input GDD
does not mandate InputReader be first (that is ADR-0002's addition), and the
config GDD's `@abstract func` hedge (Edge Cases lines 1078–1089) already survives
whichever rejection-point the spike pins. No systems-index `Needs Revision` flags.

---

## Engine Compatibility Audit

**Engine**: Godot 4.6 (pinned 2026-02-12). LLM knowledge cutoff: May 2025
(predates 4.4 / 4.5 / 4.6). Engine-reference files are the source of truth.

### ADR Engine Compatibility section coverage
ADR-0001: ✅ · ADR-0002: ✅ — 2/2.

### Engine-specialist second opinion (godot-specialist)
Spawned per Phase 5. Overall specialist verdict: **PASS-WITH-NOTES**. Findings
incorporated below; specialist-identified issues carry the same weight as
audit-identified issues.

### Findings

- **Post-Cutoff API labeling (minor hygiene, ADR-0002):** The "Post-Cutoff APIs
  Used" field over-labels. Specialist-confirmed: `OS.get_keycode_string()` /
  `OS.find_keycode_from_string()` are **pre-cutoff** (mislabeled).
  `Resource.duplicate_deep()` is correctly 4.5+. `SceneTree.physics_frame` and
  `Input.get_joy_guid()` as *methods* predate 4.5; their relevant *behaviour*
  (connect-priority usage; SDL3 GUID backing) ties to post-cutoff changes —
  labeling them "4.5+" conflates method-availability with behaviour-change. No
  substantive impact; recommend tightening the field.

- **`event.duplicate(true)` for InputEvent (INFO, ADR-0002):** Specialist — not a
  deprecated-pattern violation (the `duplicate()→duplicate_deep()` deprecation is
  for *nested resources*; InputEvent is flat). Works correctly. Style
  recommendation: switch to `event.duplicate_deep()` for uniform forward-compat.
  Non-blocking.

- **`CONNECT_PRIORITY_BEFORE_DEFAULT` (-100) reliability (CONFIRMED, ADR-0002):**
  Specialist confirms it reliably guarantees InputReader's tick handler runs
  before default-priority `_physics_process`; consumers reading `get_frame()` at
  priority 0 see the published frame with no one-tick lag. Edge case: nodes
  connecting at priority < -100 run before InputReader (none expected). ADR-0002
  correctly notes not to rely on `process_priority` for `_physics_process`.

- **SDL3 GUID reconnect mitigation (CONFIRMED adequate, ADR-0002):** Session-only
  GUIDs can drift across driver updates; the GUID→VID/PID→name→user-confirm
  ladder + 100ms glitch grace is the standard SDL3 approach. Correct for 4.6.

- **3 engine spikes still UNVERIFIED (carried over, ADR-0001):** Specialist
  confirms the engine reference does not cover `@abstract func` on
  RefCounted/Resource bases, `Script.method_name()` static resolution, or
  `duplicate_deep()` cyclic behaviour — all three spikes (TR-config-007/008/009)
  remain genuinely required. Documented fallbacks protect the contracts.

- **`_extras` forward-compat via `Resource._get/_set/_get_property_list()` (minor,
  ADR-0002):** Works in 4.6; specialist notes `@export var _extras: Dictionary`
  with explicit property-list overrides is the more idiomatic 4.6 pattern.
  Non-blocking style note.

### Deprecated API References
**None.** ADR-0001 explicitly rejects `duplicate(true)` for nested resources;
ADR-0002's `event.duplicate(true)` is for flat InputEvent (not a violation).

### Stale Version References
**None.** Both ADRs explicitly pinned to Godot 4.6 (2026-02-12).

---

## Architecture Document Coverage

`docs/architecture/architecture.md` does not exist. **N/A at this stage** — only
2 systems designed; the ADR-embedded diagrams suffice. A standalone architecture
overview becomes meaningful once ≥3-4 systems have ADRs. (Unchanged from the
2026-06-16 review.)

---

## Reflexion Log

`docs/consistency-failures.md` does not exist. Per skill, it is **not created**.
The 🔴 Autoload CONFLICT (Conflict 1) is captured in this report's §Cross-ADR
Conflicts and would be appended to `consistency-failures.md` once that file exists.

---

## Verdict: CONCERNS (non-blocking after 2026-07-08 amendment)

Coverage is complete (0 gaps), engine compatibility is PASS-WITH-NOTES, and no
GDD requires revision. Both blocking issues from the initial review have been
resolved: ADR-0002 §Scheduling was amended to remove the autoload-order conflict,
and ADR-0002 was Accepted 2026-07-08. Remaining concerns are tracked below.

### Blocking Issues (resolved 2026-07-08)

1. **Autoload ordering conflict (Conflict 1) — RESOLVED by amendment.** ADR-0002
   §Scheduling point 1 was amended to remove the "first Autoload" claim;
   ConfigCatalog remains autoload[0] per ADR-0001 / AC-API-03. Engine-specialist
   verified `CONNECT_PRIORITY_BEFORE_DEFAULT` alone guarantees tick ordering.
2. **ADR-0002 status — RESOLVED.** ADR-0002 accepted 2026-07-08 after the above
   amendment. Input implementation stories (`src/core/input/**`) are unblocked.

### Concerns (track, non-blocking)

1. **ADR numbering drift (Conflict 2).** Update 3 stale references (ADR-0001
   §Related Decisions + §Engine Spike Follow-Ups; TR-config-007/008/009 registry
   notes) so the spike ADRs take ADR-0003+. (TR-registry notes updated in this
   review's registry write; ADR-0001 text amendment is a separate follow-up.)
2. **3 engine-spike placeholders** (TR-config-007/008/009) still open — write them
   as ADR-0003/0004/0005 (recommended order: `@abstract func` first — largest
   payoff, pins AC-Load-07 + every abstract class in D.5).
3. **Architectural surface still concentrated.** 25 of 27 systems lack GDDs.
   Expected at this stage; re-run `/architecture-review` after each new ADR is
   Accepted to keep the matrix incremental.

### Strengths

- All 12 Input architecturally-deferred TRs are closed by ADR-0002 (its
  "GDD Requirements Addressed" table maps each, including the 8 §1.1 readiness
  gates).
- Engine compatibility clean: no deprecated APIs, no stale versions, HIGH-risk
  areas flagged with documented fallbacks; specialist second-opinion PASS-WITH-NOTES.
- Config/Input integration contracts are consistent (ControlsConfig schema owned
  by Input, lifecycle owned by Config; `await_ready` + `layer_changed` cache
  invalidation align across both ADRs; no data-ownership or budget conflicts).
- ADR/GDD boundary stays clean — neither ADR re-litigates its GDD's contract.

---

## Required ADRs (priority order; no blockers)

1. ~~**Amend ADR-0002** (Input) — resolve Autoload conflict, tighten post-cutoff API labels, then Accept.~~ **DONE 2026-07-08.** ADR-0002 Accepted.
2. **ADR-0003** — `@abstract func` rejection-timing spike on `RefCounted`/`Resource`
   bases (Foundation; affects AC-Load-07 + every abstract class in D.5).
3. **ADR-0004** — `engine_safe_default` static-dispatch syntax spike (Foundation;
   affects exactly one line of catalog dispatch).
4. **ADR-0005** — `duplicate_deep()` cyclic-graph behaviour spike (Foundation;
   affects whether the depth-8 heuristic stays or tightens).

---

## Pre-Gate Checklist

Status check via Glob (2026-07-08):

| Item | Status | Action |
|---|---|---|
| `tests/unit/` directory | ❌ missing | run `/test-setup` |
| `tests/integration/` directory | ❌ missing | run `/test-setup` |
| `.github/workflows/tests.yml` | ❌ missing | run `/test-setup` |
| `design/accessibility-requirements.md` | ❌ missing | run `/ux-design` |
| `design/ux/interaction-patterns.md` | ❌ missing | run `/ux-design` |

All 5 still ❌ (unchanged from 2026-06-16). **`/gate-check pre-production` is NOT
yet a valid next step** — `/test-setup` and `/ux-design` must run before
gate-check.

---

## Rerun Trigger

Re-run `/architecture-review` after each new ADR is `Accepted` (or after ADR-0002
is amended + Accepted) to verify incremental coverage. The Phase 8 traceability
index is appended-to / updated, never silently overwritten.
