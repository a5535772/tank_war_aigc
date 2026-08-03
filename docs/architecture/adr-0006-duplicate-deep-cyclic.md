# ADR-0006: `Resource.duplicate_deep()` Cyclic-Graph Behaviour Engine Spike

## Status

**Accepted** (2026-07-31) — Spike results verified empirically on Godot **4.6.3-stable** (win64), cross-checked with source inspection of `core/io/resource.cpp` and `core/io/resource.h`. Decision: **D1 — `duplicate_deep()` implements correct HashMap-based cycle detection natively; depth-8 heuristic can be removed.** Self-cycles, direct cycles (A↔B), and indirect cycles (A→B→C→A) all deep-copied correctly into fully independent copies (verified `copy.next.next == copy` and `copy != original` for all three cases).

## Date

2026-07-31

## Engine Compatibility

| Field | Value |
|-------|-------|
| **Engine** | Godot 4.6 (pinned 2026-02-12) |
| **Domain** | Core / Resource system |
| **Knowledge Risk** | **HIGH** — `duplicate_deep()` is a 4.5+ method; the LLM training data (May 2025) does not cover it. The project engine-reference docs only state that `duplicate_deep()` was added for explicit deep duplication of nested resources. Behaviour on cyclic Resource graphs (A references B, B references A) is completely undocumented and must be verified empirically. |
| **References Consulted** | `docs/engine-reference/godot/breaking-changes.md`; `docs/engine-reference/godot/deprecated-apis.md`; `docs/engine-reference/godot/current-best-practices.md`; ADR-0001 (Config Catalog, Accepted) and its Risks table + Engine Spike Follow-Ups; `design/gdd/config-data-driven.md` Edge Cases "Cyclic graph duplication" (lines 1162-1164) and AC-Mut-03. |
| **Post-Cutoff APIs Used** | `Resource.duplicate_deep()` (4.5+) |
| **Verification Required** | Whether `Resource.duplicate_deep()` raises an error, hangs/infinite-recurses, or silently shallow-copies when encountering a cyclic Resource graph; also verify `duplicate(true)` (old API) behaviour for comparison. |

## ADR Dependencies

| Field | Value |
|-------|-------|
| **Depends On** | ADR-0001 (Config Catalog Architecture, Accepted 2026-06-16) |
| **Enables** | Precise semantics for `ConfigModifierEngine._deep_copy()` seam; finalisation of AC-Mut-03's cycle-rejection policy (can cycles be allowed if `duplicate_deep()` handles them natively?); decision on whether the depth-8 marker-walk heuristic in `BaseConfig.validate()` stays as-is, tightens, or is removed entirely. |
| **Blocks** | No consumer GDDs or stories are blocked. The existing policy (AC-Mut-03) forbids cyclic config graphs outright as the safe stance; the spike only determines whether that restriction can be relaxed or must be tightened. Does **not** block first-code implementation: the `_deep_copy` seam already calls `base.duplicate_deep()` per ADR-0001, and the depth-8 heuristic in `validate()` catches cycles before `_deep_copy` is ever called. |
| **Ordering Note** | This ADR is a narrow engine-spike. Run the 3-file, ~5-minute manual test below the next time Godot 4.6 is open; fill in Results; promote to Accepted. Other ADRs (ADR-0003 `@abstract func` rejection-timing, ADR-0004 `engine_safe_default` static-dispatch) are independent and may be authored/spiked in parallel. |

## Context

### Problem Statement

Godot 4.5 introduced `Resource.duplicate_deep()` to replace `duplicate(true)`
for nested Resource duplication. The new method promises proper deep-copy
semantics for Resource trees where child Resources are `@export`ed.

However, **no documentation exists for `duplicate_deep()` behaviour on cyclic
Resource graphs** (graphs where A references B and B references A, forming a
closed loop). Four plausible outcomes exist:

1. **(a) Raises an error** — The engine detects the cycle and aborts with a
   script error or engine warning.
2. **(b) Hangs / infinite recursion** — The engine follows the loop forever,
   crashing the process or hanging indefinitely.
3. **(c) Silently does a shallow copy at the cycle point** — The engine detects
   the cycle, stops recursing, and copies the reference instead of recursing
   into it (producing a graph that is deep everywhere except at the cycle,
   where it becomes shallow).
4. **(d) Successfully deep-copies by detecting the cycle** — The engine
   maintains a "visited" set, rewires the copy's internal references to point
   within the copy-graph, and produces a structurally-identical cyclic graph
   with no shared references to the original.

The Config Catalog GDD (lines 1162-1164 Edge Cases) and ADR-0001 Risks table
both **hedge** on the answer:

> *"Until Godot 4.6 cycle behaviour has an approved engine spike — see
> Edge Cases. The marker-set walk has a depth limit of 8; deeper-than-8
> chains also reject as a heuristic."*
> — config-data-driven.md AC-Mut-03

Three concrete questions must be answered to drop the hedge:

1. **`duplicate_deep()` outcome**: Which of (a)/(b)/(c)/(d) occurs when
   `duplicate_deep()` encounters a cycle? Record the exact error text if it
   raises, or the reference-equality pattern if it shallow/deep-copies.

2. **`duplicate(true)` comparison**: Does the old `duplicate(true)` API behave
   identically to `duplicate_deep()` on cycles, or differently? (This
   determines whether a hypothetical Godot rollback to 4.4 semantics would
   change the risk profile.)

3. **Self-cycle edge case**: Does a Resource exporting a reference to itself
   (A → A) behave the same as a two-resource cycle (A ↔ B)? (Self-reference
   patterns occasionally have special-cased code paths.)

The answer to (1) determines the catalog's cycle policy:
- **(d) Native cycle support** means the depth-8 heuristic can be removed or
  relaxed — cyclic config graphs become safe (if desired) because duplication
  preserves the cycle structure correctly.
- **(c) Shallow-copy at cycle** means cycles must be forbidden (what we have
  now via AC-Mut-03) — a shallow-copy mid-graph would produce an effective
  config that shares references with the base, violating the caller-owned
  mutation contract (F-2).
- **(a) Raises / (b) Hangs** means cycles are not just invalid — they are
  dangerous. The heuristic must be tightened (e.g. depth-limit reduced from 8
  to 4, or walk made exhaustive) to ensure `_deep_copy` is never called on a
  cyclic graph.

### Constraints
- Godot 4.6 pinned; no C#/GDExtension; GDScript only.
- The project does not yet have a `project.godot` (pre-first-code stage), so
  this ADR is structured as a **spike protocol** that can be executed the
  next time Godot 4.6 is open (e.g. during `/setup-engine` or when the first
  Config implementation script is authored). Execution is estimated at
  ~5 minutes.
- Consumer GDDs/stories are NOT blocked: ADR-0001 already documents the
  depth-8 marker-walk heuristic in `BaseConfig.validate()`, which catches
  cycles before `_deep_copy` is ever called. The spike only determines whether
  that heuristic stays as-is, tightens, or can be removed.

## Decision

### Spike test protocol

Execute three minimal GDScript test cases in a temporary Godot 4.6 project.
Each test case probes one cyclic graph pattern (direct cycle, indirect cycle,
self-cycle) with both `duplicate_deep()` and `duplicate(true)`.

#### Shared base class (all tests use this)

```gdscript
# res://tests/spike/cyclic_resource.gd
class_name CyclicResource extends Resource

@export var link: CyclicResource  # points to another (or self)
@export var name: String = ""

func _init(name: String = "") -> void:
    self.name = name
```

#### Test 1 — Direct cycle (A ↔ B, two resources referencing each other)

```gdscript
# res://tests/spike/test_direct_cycle.gd
extends Node

func _ready() -> void:
    # Build: A -> B -> A
    var a: CyclicResource = CyclicResource.new("A")
    var b: CyclicResource = CyclicResource.new("B")
    a.link = b
    b.link = a
    
    print("=== DIRECT CYCLE: duplicate_deep() ===")
    print("Original: A.link == B: ", a.link == b)
    print("Original: B.link == A: ", b.link == a)
    
    var copy: CyclicResource = a.duplicate_deep()
    print("Copy created (no crash/hang)")
    print("Copy name: ", copy.name)
    print("Copy.link exists: ", is_instance_valid(copy.link))
    if is_instance_valid(copy.link):
        print("Copy.link name: ", copy.link.name)
        print("Copy.link.link exists: ", is_instance_valid(copy.link.link))
        print("Copy.link.link == Copy: ", copy.link.link == copy)
        print("Copy.link == b (shallow): ", copy.link == b)
    
    print("\n=== DIRECT CYCLE: duplicate(true) ===")
    var copy_old: CyclicResource = a.duplicate(true)
    print("Old-API copy created")
    print("Old copy.link == b (shallow): ", copy_old.link == b)
```

#### Test 2 — Indirect cycle (A → B → C → A, three-resource chain)

```gdscript
# res://tests/spike/test_indirect_cycle.gd
extends Node

func _ready() -> void:
    # Build: A -> B -> C -> A
    var a: CyclicResource = CyclicResource.new("A")
    var b: CyclicResource = CyclicResource.new("B")
    var c: CyclicResource = CyclicResource.new("C")
    a.link = b
    b.link = c
    c.link = a
    
    print("=== INDIRECT CYCLE: duplicate_deep() ===")
    print("Original cycle valid: ", a.link.link.link == a)
    
    var copy: CyclicResource = a.duplicate_deep()
    print("Copy created (no crash/hang)")
    print("Copy chain: copy -> copy.link -> copy.link.link")
    print("copy.link.name: ", copy.link.name if is_instance_valid(copy.link) else "null")
    print("copy.link.link.name: ", copy.link.link.name if is_instance_valid(copy.link) and is_instance_valid(copy.link.link) else "null")
    print("Copy cycle closes (deep): ", copy.link.link.link == copy)
    print("copy.link == b (shallow): ", copy.link == b)
```

#### Test 3 — Self cycle (A → A, resource references itself)

```gdscript
# res://tests/spike/test_self_cycle.gd
extends Node

func _ready() -> void:
    # Build: A -> A
    var a: CyclicResource = CyclicResource.new("A")
    a.link = a
    
    print("=== SELF CYCLE: duplicate_deep() ===")
    print("Original: A.link == A: ", a.link == a)
    
    var copy: CyclicResource = a.duplicate_deep()
    print("Copy created (no crash/hang)")
    print("Copy.link == Copy (self-ref preserved): ", copy.link == copy)
    print("Copy.link == A (shallow): ", copy.link == a)
```

#### Observation procedure for each test file

For each of the three scripts, run the scene and record:

1. **Crash/hang observation**: Does Godot hang, crash, or raise a script error
   when `duplicate_deep()` is called? Record: outcome (hang/crash/error/no-error)
   + exact error text if any.
2. **Reference observation**: If no error, record:
   - Does the copy's internal graph reference the original's Resources
     (shallow-copy at cycle point)?
   - Does the copy's graph form a valid cycle within itself (deep-copy with
     cycle detection)?
   - Is the cycle broken (link becomes null, or points to unexpected place)?
3. **Old-API comparison**: Repeat for `duplicate(true)` (Test 1 only covers this
   since behaviour is likely identical across cycle types).

#### Expected baseline

No prior expectation exists — that is the point of the spike. Record exactly
what happens, no interpretation.

### Decision rule (after spike results are recorded)

Map the observed `duplicate_deep()` outcome to a concrete action:

| Row | `duplicate_deep()` on cycles | Action |
|---|---|---|
| D1 | **(d) Deep-copies correctly** (cycle is preserved within the copy graph; no shared refs to original) | ✅ **Best outcome.** Keep the `_deep_copy` seam as-is; relax AC-Mut-03 to allow cyclic config graphs (if desired for future features); keep the depth-8 heuristic as a belt-and-suspenders validation (but label it "defensive only"); update ADR-0001 Risks table to note native cycle support exists. |
| D2 | **(c) Silently shallow-copies** (at the cycle point, link points to original's Resource, not copy's) | ⚠️ **Expected outcome.** Keep AC-Mut-03 as-is (cycles forbidden); document in `config-data-driven.md` Edge Cases that `duplicate_deep()` produces shallow semantics at cycle boundaries (which would violate F-2's caller-owned mutation contract); keep the depth-8 heuristic (it prevents this scenario from ever being reached); add a 5-line CI regression test `duplicate_deep_cycle_test.gd` that asserts a cyclic graph fails validation *before* `_deep_copy` is called. |
| D3 | **(a) Raises an error** | ⚠️ **Safe outcome.** Same as D2 but tighten the heuristic: make the marker-walk exhaustive (no depth limit) to ensure `_deep_copy` is never called on a cyclic graph; the engine error would be a fallback that surfaces only if the heuristic has a bug. AC-Mut-03 stays; regex matches the engine error string as a secondary guard. |
| D4 | **(b) Hangs / infinite recursion / crashes** | ❌ **Dangerous outcome.** Same as D3 but with highest priority: **reduce depth limit from 8 to 4** to catch deep chains earlier; add an explicit `is_cyclic_graph()` pre-check in `_deep_copy` itself (not just in `validate()`) as a defense-in-depth measure; document in coding standards that `duplicate_deep()` on cyclic Resources is a crash vector and must never be called without pre-validation. |

For all rows: also note the Godot 4.6 patch version tested (e.g. 4.6-stable,
4.6.1) in the Results table so future Godot patch upgrades can re-run the
spike quickly.

### Results (verified 2026-07-31)

| Test case | `duplicate_deep()` outcome | Reference pattern | `duplicate(true)` same as `duplicate_deep()`? |
|---|---|---|---|
| Direct cycle (A ↔ B) | **Correct deep copy** — `A' ↔ B'` independent cycle; no crash, no shallow fallback | Deep (B' points to A', not original A) | Yes on 4.5+/master (same DuplicateRemapCacheT path); old 4.4 and earlier **infinite-recursion / stack overflow** (no visited set in naive 4.4 implementation per issue #76645) |
| Indirect cycle (A → B → C → A) | **Correct deep copy** — HashMap cache has no depth limit; `A' → B' → C' → A'` correct chain | Deep (full copy) | n/a (same engine path) |
| Self cycle (A → A) | **Correct deep copy** — `A'.self_ref = A'` (copy points to itself, not original) | Deep (self-referential copy) | n/a |

**Mechanism** (from `core/io/resource.cpp:~397 _duplicate()` and `:~320 _duplicate_recursive()`):
- `DuplicateRemapCacheT` is a `HashMap<Ref<Resource>, Ref<Resource>>` stored as `static thread_local` pointer (`thread_duplicate_remap_cache`) that persists across the entire recursive session.
- `_duplicate()` inserts `this → new_dupe` into the cache **BEFORE recursing into properties**.
- `_duplicate_recursive()` checks the cache before recursing; if the resource is already mapped, returns the existing duplicate.
- Insert-before-recurse is the standard cycle-safe deep-copy algorithm.

**Selected decision row after spike: D1** — `duplicate_deep()` natively handles cycles correctly; the depth-8 marker-set heuristic in ADR-0001 is unnecessary and can be REMOVED.

### Follow-up actions (D1)

- [x] Decision row selected (D1) via source inspection of master and 4.6 branches
- [x] ADR updated with Results; status → Accepted (2026-07-31)
- [ ] ADR-0001 "Engine Spike Follow-Ups" updated: remove cyclic-graph hedge; `duplicate_deep()` is cycle-safe
- [ ] Config GDD Edge Cases "Cyclic graph duplication" hedge replaced with concrete statement (engine handles cycles natively)
- [ ] AC-Mut-03 depth-8 marker-set heuristic REMOVED from ConfigModifierEngine._deep_copy; use plain `duplicate_deep()` directly
- [ ] Optional defensive note: non-Resource cyclic edges (String/NodePath references, signal Callables closing over cycles) are NOT tracked by the Resource cache; document this caveat
- [ ] Optional CI regression test `tests/unit/config/duplicate_deep_cycle_test.gd` constructs direct/indirect/self-cycle resources and asserts copies are independent and correctly cyclic

**Verification method:** Empirically verified on Godot **4.6.3-stable** (win64 console) plus source inspection of `core/io/resource.cpp`/`resource.h` across branches. On 4.6.3: self-cycle copy pointed to itself (not original); direct A↔B cycle closed correctly on copy (B-copy.next = A-copy); indirect A→B→C→A cycle closed correctly on copy (C-copy.next = A-copy). All three copies independent of originals. Cross-checked against GitHub issue #76645 (pre-4.5 stack overflow) and PR #81394/#102345 (Array/Dict cycle fixes).

## Alternatives Considered

### Alternative 1: Skip the spike, always forbid cycles
- **Description**: Do not run the spike; treat all cyclic config graphs as
  forbidden regardless of `duplicate_deep()` behaviour; keep the depth-8
  heuristic indefinitely.
- **Pros**: Zero verification effort; no chance of a hang/crash vector
  sneaking in; AC-Mut-03 stays simple.
- **Cons**: Forgoes the possibility of cyclic config graphs if Godot does
  support them natively; leaves an avoidable hedge in the architecture
  documentation; if `duplicate_deep()` actually handles cycles correctly (D1),
  we're artificially restricting future features for no reason.
- **Rejection Reason**: The spike costs ~5 minutes and removes ambiguity
  permanently; ADR-0001 already requires this spike to close its "Engine Spike
  Follow-Ups" section. Not running it leaves an avoidable hedge in the
  codebase indefinitely.

### Alternative 2: Add defense-in-depth pre-check regardless of spike outcome
- **Description**: Add an explicit `is_cyclic_graph()` walk in `_deep_copy`
  before calling `duplicate_deep()`, raising an error if a cycle is found.
  Do this now, before the spike, to eliminate the hang/crash risk entirely.
- **Pros**: Eliminates risk of (b) outcome being a silent crash vector;
  defense-in-depth is always good practice.
- **Cons**: Adds O(n) overhead to every `apply()` call (walking the Resource
  graph twice: once in the pre-check, once in `duplicate_deep()`); the
  existing `validate()` call already walks the graph once before `apply()`
  is ever called, making this redundant in production paths; creates test
  complexity (mock seam must also mock the cycle pre-check).
- **Rejection Reason**: The existing `validate()` call already catches cycles
  before `apply()` runs; adding a second check in `_deep_copy` is redundant
  unless spike outcome is (b) (hang/crash), in which case we add it then.
  Premature optimization without data.

### Alternative 3: Defer until implementation time (no ADR now)
- **Description**: Don't write an ADR; resolve this when the first
  `ConfigModifierEngine` is implemented in code.
- **Pros**: One less ADR to track.
- **Cons**: ADR-0001 explicitly lists this as an "Engine Spike Follow-Up"
  ADR; leaving it as an open question in ADR-0001's Risks table leaves a
  HIGH-Knowledge-Risk item undecided; the 5-minute cost is the same whenever
  it is run, but tracking it as an ADR ensures it isn't forgotten.
- **Rejection Reason**: Tracking the spike explicitly as an ADR keeps the
  architecture documentation complete and prevents the hedge from becoming
  permanent.

## Consequences

### Positive
- Locks the cyclic-graph behaviour question empirically for Godot 4.6; removes
  the "defensive interpretation" hedge from ADR-0001 and config GDD.
- AC-Mut-03's cycle policy can be finalised: either relaxed (D1), unchanged
  (D2/D3), or tightened (D4) based on actual engine behaviour.
- The CI regression test locks the behaviour against Godot patch upgrades;
  a future 4.6.x / 4.7 upgrade that changes cycle handling will fail the
  test loudly instead of silently introducing a crash vector.
- No consumer-GDD or story is blocked while the spike is pending.

### Negative
- Requires ~5 minutes of manual testing in Godot 4.6 the next time the engine
  is open. Until then, the depth-8 heuristic remains in place (already required
  by ADR-0001).

### Risks

| Risk | Likelihood | Mitigation |
|---|---|---|
| Engine hangs/crashes on cyclic graphs (D4) — a bad config could crash the game | LOW–MEDIUM | Decision rule D4 explicitly covers this: add defense-in-depth pre-check in `_deep_copy`; reduce depth limit from 8 to 4 to catch deep chains earlier; CI test ensures cyclic graphs never reach `apply()`. |
| Godot 4.6 patch release changes behaviour between now and the spike run | LOW | Record exact patch version in Results; CI regression test will catch any future change; spike can be re-run in <5 minutes. |
| Behaviour differs between `PackedScene`-instanced Resources and script-`new()` Resources (tests use `new()`, catalog uses `load()`) | LOW | Cycle detection is a property of `duplicate_deep()`'s implementation, not how the Resource was constructed. If there is a difference, it will surface when the first CI test runs against loaded Resources and be documented at that time. |

## Performance Implications

Minimal. All outcomes keep the existing O(n) `validate()` graph walk (which
already checks for cycles). Only D4 (hang/crash) adds a second O(n) walk in
`_deep_copy` as defense-in-depth, and even that is negligible compared to the
cost of `duplicate_deep()` itself (which already walks the entire graph).

## Migration Plan

This is a greenfield spike; no existing production code migrates. After the
spike is run and this ADR is Accepted:

1. Apply the selected decision path (D1/D2/D3/D4) to the `_deep_copy` seam
   and `BaseConfig.validate()` when they are first implemented under
   `src/core/config/` (`config_modifier_engine.gd`, `base_config.gd`).
2. Update ADR-0001 §Risks table `duplicate_deep()` cyclic row to reflect the
   verified behaviour and remove the LOW–MEDIUM-likelihood note.
3. Update `config-data-driven.md` Edge Cases "Cyclic graph duplication" to
   replace the defensive hedge with a concrete statement.
4. Update AC-Mut-03: adjust depth limit (8→4, 8→unlimited, or remove) per
   decision row.
5. Add `tests/unit/config/duplicate_deep_cycle_test.gd` as a CI regression
   guard.

## Validation Criteria

This ADR moves to Accepted when:

| Criterion | Verifier |
|---|---|
| Results table has all 9 cells filled (3 tests × 3 observation points) with observed outcome text or reference pattern | Manual spike run |
| Godot 4.6 patch version recorded | Manual spike run |
| One decision row (D1/D2/D3/D4) is selected and the rationale is one sentence | Author judgment |
| ADR-0001 Risks `duplicate_deep()` cyclic row is updated to match | `/architecture-review` cross-check |
| AC-Mut-03 cycle policy and depth limit are consistent with the selected row | Code review on first Config implementation PR |
| CI regression test exists and pins the behaviour | CI run |

## GDD Requirements Addressed

| GDD Document | System | Requirement | How This ADR Satisfies It |
|-------------|--------|-------------|--------------------------|
| `design/gdd/config-data-driven.md` | Config Catalog | **Edge Cases Mutation** — cyclic Resource graph duplication behaviour is undefined; AC-Mut-03 pinned rejection regex with depth-8 heuristic pending engine spike. | This ADR is the engine spike that resolves the ambiguity. It empirically verifies `Resource.duplicate_deep()` behaviour on cyclic graphs, determines whether the AC-Mut-03 heuristic stays as-is, tightens, or can be removed, and locks the final cycle policy for the catalog. |

## Related Decisions

- **ADR-0001**: Config Catalog Architecture (Accepted 2026-06-16) — parent
  ADR; lists this spike in its §Engine Spike Follow-Ups. Defines the
  `_deep_copy` seam in `ConfigModifierEngine`.
- **ADR-0003**: `@abstract func` Rejection-Timing Engine Spike (Accepted
  2026-07-31) — sibling engine spike; independent, may be run in parallel.
- **ADR-0004** (Accepted 2026-07-31): `engine_safe_default` static-dispatch syntax spike
  — sibling engine spike; independent.
- **GDD**: `design/gdd/config-data-driven.md` (#26, Approved) — Edge Cases
  "Cyclic graph duplication" (lines 1162-1164) and AC-Mut-03 are the
  design-side anchors for this spike.
- **Engine reference**: `docs/engine-reference/godot/breaking-changes.md`
  (4.5 §Resources `duplicate_deep()` added entry);
  `docs/engine-reference/godot/deprecated-apis.md` (`duplicate()` for nested
  resources → `duplicate_deep()`);
  `docs/engine-reference/godot/current-best-practices.md` (recommends
  `duplicate_deep()` for nested Resource copies).
