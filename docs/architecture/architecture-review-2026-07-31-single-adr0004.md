# Architecture Review Report — Single-Doc Mode: ADR-0004 CombatEventBus

> **Date:** 2026-07-31
> **Scope:** ADR-0004 (CombatEventBus) only
> **Mode:** `single docs/architecture/adr-0004-combat-event-bus.md`
> **Reviewer:** Main session + godot-specialist subagent
> **Engine:** Godot 4.6 (pinned 2026-02-12)

## Inputs Loaded

| Category | Count | Items |
|---|---|---|
| ADRs | 3 | ADR-0001 (Accepted), ADR-0002 (Accepted), ADR-0004 (Proposed, target) |
| GDDs | 2 | `damage-resolution.md`, `resources.md` (Armor Counter #4 / Explosions #5 not yet authored) |
| Engine reference | 4 files | VERSION.md, breaking-changes.md, deprecated-apis.md, current-best-practices.md |
| TR registry | 1 file | `docs/architecture/tr-registry.yaml` (version 4) |
| consistency-failures.md | 0 | file does not exist |

---

## Verdict: **CONCERNS**

The architecture is sound. Both findings are amendable without redesign:

1. A documentation contradiction about "no mutable state" vs the two ID counters (the counters are a correct trade-off; the prose is wrong).
2. `physics_frame` priority `+1000` (Resources aggregating after gameplay publishers) needs explicit engine verification; symmetric with the already-verified `CONNECT_PRIORITY_BEFORE_DEFAULT = -100` used by ADR-0002 but not yet pinned for the positive-priority direction in engine reference.

Not FAIL because there are no blocking cross-ADR contradictions, no GDD coverage gaps, and the engineering decisions themselves (typed signals, RefCounted payload, autoload ordering, four-event contract) are all correct Godot 4.6 idioms per the engine specialist.

---

## Traceability Summary

Total GDD technical requirements covered by ADR-0004: **9**

| Status | Count |
|---|---|
| ✅ Covered | 8 |
| ⚠️ Partial | 1 |
| ❌ Gap | 0 |

### Full Matrix

| TR-ID / Source | GDD | Requirement | Coverage | Status |
|---|---|---|---|---|
| TR-dam-002 | damage-resolution.md | DamageEvent extends RefCounted as immutable cross-system event carrier | ADR-0004 Key Interfaces (reused as payload) | ✅ |
| TR-dam-005 | damage-resolution.md | CombatEventBus publish contract with fixed signal order (local → bus → knockback → killing-blow → bus died) | ADR-0004 Event Emission Rule 2 | ✅ |
| TR-res-002 | resources.md | CombatEventBus subscription: cache during frame, aggregate at physics_frame priority +1000, deterministic (action_id, batch_id, target_id ASC), `call_deferred` forbidden | ADR-0004 Event Emission Rule 1 | ✅ (pending E1 verification below) |
| TR-res-006 | resources.md | Duang parry + parry-kill `action_id` dedup via `allocate_action_id()` | ADR-0004 Rule 3, `allocate_action_id()` | ✅ |
| (new, resources) | resources.md | `armor_counter_succeeded(action_id, player_id, reflected_projectile_id)` signal shape | ADR-0004 signal definition | ✅ |
| (new, resources) | resources.md | `player_lifecycle_changed(player_id, state)` signal shape (JOINED/LEFT/DIED/RESPAWNED) | ADR-0004 signal definition | ✅ |
| (new, resources) | resources.md | `batch_id` for explosion multi-kill ordering, allocated per-blast | ADR-0004 Rule 4, `allocate_batch_id()` | ✅ |
| TR-test-004 | test-infrastructure.md | Every autoload with mutable state implements `_test_reset()` | ADR-0004 `_test_reset()` (resets both counters) | ✅ |
| (Constraint, resources) | resources.md | Bus must be pure router with no gameplay-relevant mutable state | Contradicts the two counters as documented — see CONFLICT-1 | ⚠️ Partial |

---

## Cross-ADR Conflicts

### CONFLICT-1 (CONCERNS): "No mutable state" prose vs ID counters

- **Type:** Documentation inconsistency / Pattern (not a runtime defect)
- **ADR-0004 §Constraints** claims: *"Must not hold mutable state — the bus is a pure router."*
- **ADR-0004 §Key Interfaces** defines `_next_action_id` / `_next_batch_id` and annotates them: *"small mutable state — acceptable trade-off for guaranteed uniqueness"*
- **ADR-0004 §Consequences → Positive** claims: *"No mutable state in the bus — all state remains in owning systems."* ← **factually false**. The two counters are mutable state owned by the bus.

**Impact:** The Consequences bullet is wrong and could mislead implementers, code reviewers, or future ADR authors about what state the bus owns. The ID-allocation responsibility is also not explicitly reflected in the "GDD Requirements Addressed" table.

**Resolution options:**
1. **Amend §Constraints** to: *"Must not hold gameplay-relevant mutable state (the bus is a pure event router). The sole acceptable exception is two monotonic ID counters for `action_id`/`batch_id` allocation."*
2. **Amend §Consequences → Positive** to: *"Only mutable state is two monotonic ID counters (`_next_action_id`, `_next_batch_id`); all gameplay state remains in owning systems."*
3. **Add a row to the GDD Requirements Addressed table** covering the ID-allocation contract (e.g., "Resources (#13) / Damage Resolution (#12) / Explosions (#5) require globally unique `action_id`/`batch_id` → Bus owns monotonically increasing counters exposed via `allocate_action_id()`/`allocate_batch_id()`").

### Conflicts checked and cleared

| Potential Conflict | Verdict |
|---|---|
| Autoload ordering: CombatEventBus(#2) before InputReader(#3) vs ADR-0002's "position irrelevant, connect-priority suffices" amendment | ✅ No conflict — ADR-0004 ordering is a compatible superset; engine-specialist confirmed tick-order is determined by `physics_frame` connect priority, not autoload list position |
| Signal pattern: four typed signals (ADR-0004) vs single `semantic_event(event_name, Dictionary)` (ADR-0002) | ✅ No conflict — both follow "domain-specific typed contracts"; ADR-0004 §Alternative 3 explicitly rejects the general-purpose bus and cites ADR-0002 as precedent for domain separation |
| Damage Resolution CR-6 bus emission order vs ADR-0004 Rule 2 | ✅ Identical: `combat_damage_resolved` → (if killing blow) `combat_entity_died`, same immutable DamageEvent instance reused |
| Config dependency boundary: "Bus has no Config dependency" vs ADR-0001 Rule 25 | ✅ Consistent — publishers/subscribers individually await `ConfigCatalog.await_ready()`; bus needs no Config |
| Deprecated API use | ✅ None found — uses typed `signal.connect(callable)`, no string-based connects, no `yield()`, no `duplicate()`/`duplicate_deep()` confusion |

---

## ADR Dependency Order (relevant subset)

```
Foundation (no dependencies):
  1. ADR-0001: Config Catalog Architecture (Accepted)

Depends on Foundation (independent of each other):
  2. ADR-0002: Input Architecture (Accepted)
  3. ADR-0003: @abstract func rejection-timing (Proposed, engine spike)
  4. ADR-0004: CombatEventBus (Proposed) — depends only on ADR-0001

Depends on ADR-0004 (blocked until ADR-0004 Accepted):
  - Resources (#13) implementation stories
  - Damage Resolution (#12) CombatEventBus publishing
  - Armor Counter (#4) event publishing
  - Explosions (#5) batch_id allocation and event publishing
```

- **Unresolved dependencies:** None
- **Dependency cycles:** None
- **Note:** ADR-0004 states Depends On: ADR-0001 only. This is correct — it does not need ADR-0002's Input architecture; it only parallels the domain-specific-channel pattern.

---

## Engine Compatibility Issues

### Engine Specialist Findings (godot-specialist)

| # | Finding | Severity | Resolution |
|---|---|---|---|
| **E1** | `physics_frame` signal priority sign convention for positive priorities — ADR-0004 assumes higher numeric priority runs LATER (so Resources at `+1000` runs after gameplay at priority `0`). ADR-0002 already established `CONNECT_PRIORITY_BEFORE_DEFAULT = -100` runs BEFORE default (engine-specialist validated at ADR-0002 acceptance), which by symmetry implies `+1000` runs after, but this is not explicitly pinned in engine reference docs. | **BLOCKING (verification required)** | Add to ADR-0004 Engine Compatibility "Verification Required" field. Confirm via a ~5-minute engine spike at the next Godot 4.6 session: connect two handlers at priority `0` and `+1000` on `get_tree().physics_frame`, emit/inspect an ordering sentinel, assert `+1000` fires after `0`. Record result in ADR-0004 (flip to Verified) or amend priority value if needed. |
| E2 | "No mutable state" claim in §Consequences is false (same root cause as CONFLICT-1) | CONCERNS | Resolved by CONFLICT-1 amendment above |
| E3 | Typed signals with RefCounted payloads are the correct Godot 4.6 idiom (matches deprecated-apis.md "typed signal connections" guidance) | PASS | No action |
| E4 | `CONNECT_ONE_SHOT` is not deprecated in 4.6; the ADR's parenthetical "pre-4.0 standard" is slightly confusing but accurate | NOTE (optional) | Optional: rephrase to "standard Godot connection flag (not deprecated in 4.6)" |
| E5 | `DamageEvent extends RefCounted` is the correct choice vs `Resource` for a transient, runtime-only, non-serialized event carrier | PASS | No action. Consistent with ADR-0001 Mock* seam pattern (also RefCounted-based). |
| E6 | Monotonic `int` counter overflow: GDScript int is 64-bit signed; at 1000 allocations/sec the counters last ~250+ years; `_test_reset()` correctly resets them for test isolation | PASS | No action |
| E7 | Autoload list position does not determine tick execution order (matches ADR-0002 accepted amendment) | PASS | No action |

### Other Engine Audit Results

| Audit item | Result |
|---|---|
| Engine version consistency across ADRs | ✅ All three ADRs state Godot 4.6 |
| Engine Compatibility section present in ADR-0004 | ✅ Complete table with References, Post-Cutoff APIs, Verification Required |
| Post-Cutoff APIs Used | ✅ "None" declared — accurate (uses pre-4.0 standard typed-signal and CONNECT_ONE_SHOT only) |
| Deprecated API references | ✅ None — no `yield()`, no string-based `connect()`, no `duplicate()` for nested resources, no `TileMap`, no `instance()` |
| Knowledge Risk | ✅ Correctly marked HIGH (4.4/4.5/4.6 post-LLM-cutoff) with mitigation (engine spike for E1) |

---

## GDD Revision Flags

**None.** All GDD assumptions (RefCounted payload, typed signals, action_id/batch_id contract, fixed emission order, frame-end aggregation priority, no Config dependency) are consistent with verified engine behaviour and accepted ADRs.

---

## Blocking Issues (must resolve before CONCERNS → PASS and ADR-0004 → Accepted)

1. **Amend ADR-0004 documentation** for CONFLICT-1:
   - §Constraints: reword "no mutable state" to acknowledge the two ID counters as the sole acceptable exception.
   - §Consequences → Positive: correct the false "No mutable state in the bus" bullet.
   - §GDD Requirements Addressed: add a row covering the ID-allocation contract.

2. **Verify physics_frame priority sign convention** (E1):
   - Run ~5-minute engine spike; record outcome in ADR-0004 Engine Compatibility table.
   - If `+1000` is confirmed to run after `0`, flip "Verification Required" to "Verified".
   - If sign is reversed, amend Resources GDD and ADR-0004 to use the correct priority value.

---

## Recommended Next Actions (prioritised)

1. **Amend ADR-0004** per Blocking Issue #1 (~10 lines of doc change, no redesign).
2. **Run engine spike** for Blocking Issue #2 at next Godot session; update ADR-0004.
3. **Re-run `/architecture-review single docs/architecture/adr-0004-combat-event-bus.md`** to confirm CONCERNS → PASS; then promote ADR-0004 from Proposed to Accepted (unblocks Resources #13 implementation stories).
4. **Housekeeping** (non-blocking): Update `TR-config-008` notes in `tr-registry.yaml` — the note still says "recommended ADR-0004" for the `engine_safe_default` static-dispatch spike, but ADR-0004 is now CombatEventBus. Update to reference the next available number (ADR-0005+).
5. **Housekeeping** (non-blocking): Add `action_id`/`batch_id` allocation contract to `damage-resolution.md` CR-6 (post-revision note already flags ADR-0004 publishing; verify wording is explicit about allocation responsibility).

---

## Signoff

- Architecture: sound, no blocking contradictions with ADR-0001 or ADR-0002
- Engine: correct idioms (typed signals, RefCounted payload, CONNECT_ONE_SHOT); one verification item (E1) before acceptance
- Coverage: complete for Damage Resolution (#12) and Resources (#13) GDD requirements
- Recommended status after amendments + spike: **PASS** → ADR-0004 ready to promote from Proposed to Accepted
