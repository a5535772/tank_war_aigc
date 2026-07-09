# Architecture Traceability Index

> **Last Updated**: 2026-07-08
> **Engine**: Godot 4.6 (pinned 2026-02-12)
> **Generator**: `/architecture-review` Phase 8
> **Source review**: `docs/architecture/architecture-review-2026-07-08.md`
> **Previous review**: `docs/architecture/architecture-review-2026-06-16.md`

## Coverage Summary

- Total architecturally-deferred requirements: **23**
- ✅ Covered: **20** (87%) — 8 config (ADR-0001 Accepted) + 12 input (ADR-0002 **Accepted 2026-07-08**)
- ⚠️ Partial: **3** (13%) — config engine-spike placeholders (TR-config-007/008/009)
- ❌ Gaps: **0**

> "Total" enumerates only requirements the GDDs explicitly hand off to the
> architecture layer. The bulk of both GDDs (Config: 26 Core Rules, F-1–F-5,
> ~54 ACs, full D.5 API surface; Input: 10 runtime rules, F-1–F-6, ~60 ACs,
> action/device/remapping schemas) is GDD-locked and not duplicated in the ADR
> layer by design.
>
> The 12 Input ✅ entries are covered by ADR-0002 (**Accepted 2026-07-08** after resolving the autoload-order conflict with ADR-0001 via amendment — the "first autoload" claim was removed; `CONNECT_PRIORITY_BEFORE_DEFAULT` alone guarantees ordering per engine-specialist verification). Input implementation stories in `src/core/input/**` may now proceed.

## Full Matrix

### Config / Data-Driven (#26) — ADR-0001 (Accepted)

| TR-ID | GDD | System | Requirement | ADR | Status |
|---|---|---|---|---|---|
| TR-config-001 | config-data-driven.md | Config / Data-Driven | CSV import pipeline (headless CI / VCS / determinism) | ADR-0001 Decision 1 | ✅ |
| TR-config-002 | config-data-driven.md | Config / Data-Driven | `ConfigKeys` generation pipeline (codegen vs hand-authored) | ADR-0001 Decision 2 | ✅ |
| TR-config-003 | config-data-driven.md | Config / Data-Driven | Reference hardware spec for boot-budget measurement | ADR-0001 Decision 3 | ✅ |
| TR-config-004 | config-data-driven.md | Config / Data-Driven | Schema migration policy for `BaseConfig.version` | ADR-0001 Decision 4 | ⚠️ Partial — non-additive deferred to Save GDD #22 |
| TR-config-005 | config-data-driven.md | Config / Data-Driven | LKG fallback policy (lazy vs eager) | ADR-0001 Decision 5 | ✅ |
| TR-config-006 | config-data-driven.md | Config / Data-Driven | Mock seam interface contracts (7 mocks) | ADR-0001 Decision 6 | ✅ |
| TR-config-007 | config-data-driven.md | Config / Data-Driven | `@abstract func` rejection-timing on `Resource`/`RefCounted` bases | ADR-0003 (Proposed, spike pending execution) | ⚠️ Partial — spike ADR authored; `assert(false,...)` fallback protects contract |
| TR-config-008 | config-data-driven.md | Config / Data-Driven | `engine_safe_default` static-dispatch syntax in GDScript 4.6 | ADR-0001 §Engine Spike Follow-Ups → recommended ADR-0004 (not yet authored) | ⚠️ Partial — placeholder; one-line call-site impact |
| TR-config-009 | config-data-driven.md | Config / Data-Driven | `duplicate_deep()` cyclic-graph behaviour | ADR-0001 §Engine Spike Follow-Ups → recommended ADR-0005 (not yet authored) | ⚠️ Partial — placeholder; depth-8 heuristic interim |
| TR-config-010 | config-data-driven.md | Config / Data-Driven | `ConfigCatalog` autoload-list-first invariant | ADR-0001 §GDD Requirements + Migration Plan | ✅ |
| TR-config-011 | config-data-driven.md | Config / Data-Driven | Script-rooted Autoload (not scene-rooted) | ADR-0001 architecture diagram + AC-API-03 | ✅ |

### Input / Remapping (#25) — ADR-0002 (Proposed)

| TR-ID | GDD | System | Requirement | ADR | Status |
|---|---|---|---|---|---|
| TR-input-001 | input-remapping.md | Input / Remapping | Godot event entry points & scheduling (`physics_frame` CONNECT_PRIORITY_BEFORE_DEFAULT) | ADR-0002 §Scheduling | ✅ |
| TR-input-002 | input-remapping.md | Input / Remapping | Event accumulation — no lost button edges between physics ticks | ADR-0002 §Event Accumulation | ✅ |
| TR-input-003 | input-remapping.md | Input / Remapping | Max input→gameplay latency (≤1 tick / 16.6ms) + measurement | ADR-0002 §Scheduling | ✅ |
| TR-input-004 | input-remapping.md | Input / Remapping | `PlayerInputFrame` immutability strategy in GDScript | ADR-0002 §Immutability | ✅ |
| TR-input-005 | input-remapping.md | Input / Remapping | Godot Input/InputMap/raw-event API allowlist outside `src/core/input/**` | ADR-0002 §Allowlist | ✅ |
| TR-input-006 | input-remapping.md | Input / Remapping | UI router boundary — safe-escape, per-player focus, 4.6 dual-focus | ADR-0002 §UI Router Boundary | ✅ |
| TR-input-007 | input-remapping.md | Input / Remapping | Semantic event signal shape for UI/Audio subscribers | ADR-0002 §Semantic Event Shape | ✅ |
| TR-input-008 | input-remapping.md | Input / Remapping | `ControlsConfig` lifecycle + Config/UserPreferences handoff for `&"controls"` | ADR-0002 §ControlsConfig Lifecycle | ✅ |
| TR-input-009 | input-remapping.md | Input / Remapping | Hot-plug & device lifecycle (debounce, 100ms grace, SDL3 GUID ladder) | ADR-0002 §Hot-Plug | ✅ |
| TR-input-010 | input-remapping.md | Input / Remapping | `InputBindingProfile` schema versioning & migration (`_extras` forward-compat) | ADR-0002 §Schema Migration | ✅ |
| TR-input-011 | input-remapping.md | Input / Remapping | Performance allocation measurement mechanism (AC-Perf-02) | ADR-0002 §Pooling + Performance Implications | ✅ |
| TR-input-012 | input-remapping.md | Input / Remapping | Test seam strategy (MockInputProxy unit / `parse_input_event` integration) | ADR-0002 §Key Interfaces + Allowlist | ✅ |

## Known Gaps

**No hard architectural gaps.** Three engine-spike placeholders (TR-config-007/008/009)
will become their own ADRs (recommended ADR-0003 / ADR-0004 / ADR-0005 — ADR-0002 is
Input Architecture). They do not block consumer GDD authoring per ADR-0001's
"Ordering Note".

**Cross-ADR conflict resolved (2026-07-08):** The autoload-order conflict between
ADR-0001 (ConfigCatalog autoload[0]) and initial Proposed ADR-0002 (claimed
InputReader first) was resolved by amending ADR-0002 §Scheduling point 1 to
remove the "first autoload" claim. Engine-specialist verification confirmed
`CONNECT_PRIORITY_BEFORE_DEFAULT` alone guarantees InputReader's tick handler
runs before default-priority `_physics_process` regardless of autoload list
position. ADR-0002 accepted 2026-07-08.

## Superseded Requirements

None.

## History

| Date | Total | ✅ | ⚠️ | ❌ | Notes |
|---|---|---|---|---|---|
| 2026-06-16 | 11 | 8 | 3 | 0 | Initial index. ADR-0001 (Config Catalog Architecture) Accepted. |
| 2026-07-08 | 23 | 20 | 3 | 0 | Input / Remapping (#25) added: 12 TR-input-* registered, all covered by ADR-0002 (Accepted 2026-07-08 after autoload-order amendment). ADR-numbering drift reconciled (spike ADRs → ADR-0003+). Verdict post-amendment: CONCERNS (3 engine-spike placeholders remain non-blocking; foundation layer ADRs complete). |
