# ADR-0005: `engine_safe_default()` Static-Dispatch Syntax Engine Spike

## Status

**Accepted** (2026-07-31) — Spike results verified empirically on Godot **4.6.3-stable** (win64), cross-checked with source inspection of `modules/gdscript/gdscript.cpp:callp` (lines ~940; logic identical across 4.3/4.4/4.5/4.6 branches). Decision: **D1 (direct call works) — recommend `script.call("engine_safe_default")` as canonical catalog syntax**.

## Date

2026-07-31

## Engine Compatibility

| Field | Value |
|-------|-------|
| **Engine** | Godot 4.6 (pinned 2026-02-12) |
| **Domain** | Core / GDScript language / Script reference dispatch |
| **Knowledge Risk** | **HIGH** — static function dispatch through a `Script` variable (not a hardcoded `class_name`) is a post-cutoff language behaviour. The LLM's training data (May 2025) predates Godot 4.4/4.5/4.6 GDScript changes including variadic arguments and `@abstract`; whether `Script.method_name()` resolves static methods is undocumented in the project's engine-reference files and must be verified empirically. |
| **References Consulted** | `docs/engine-reference/godot/VERSION.md`; `docs/engine-reference/godot/breaking-changes.md`; `docs/engine-reference/godot/deprecated-apis.md`; ADR-0001 (Config Catalog, Accepted 2026-06-16) and its Engine Spike Follow-Ups table; `design/gdd/config-data-driven.md` D.5 "BaseConfig extensible methods" + Edge Cases "Load-time and validation — double-fallback path"; `design/gdd/input-remapping.md` Section 5.3 (ControlsConfig dependency). |
| **Post-Cutoff APIs Potentially Affected** | Static function resolution on `Script` references; `call()` method behaviour on Script objects; `preload()` return type for `.gd` files. |
| **Verification Required** | Which of four syntax variants successfully invokes a `static func` on a Script loaded at runtime: (a) direct call `script.method_name()`, (b) `script.call("method_name")`, (c) `script.new().method_name()` (instantiate then call), (d) only hardcoded `ClassName.method_name()` works. |

## ADR Dependencies

| Field | Value |
|-------|-------|
| **Depends On** | ADR-0001 (Config Catalog Architecture, Accepted 2026-06-16) |
| **Enables** | Final implementation of the LKG double-fallback path in `ConfigCatalog._lazy_lkg_resolve()`; removal of the "static-dispatch syntax pending engine spike" annotation from `config-data-driven.md` D.5. |
| **Blocks** | Exactly one line of catalog code (the double-fallback dispatch); does **not** block consumer GDDs or stories — the contract (every `*Config` must provide `static engine_safe_default()`) is locked regardless of syntax. |
| **Ordering Note** | This ADR is a narrow engine-spike. Run the 3-file, ~5-minute manual test below the next time Godot 4.6 is open; fill in Results; promote to Accepted. ADR-0003 (`@abstract func` rejection-timing spike) is independent and may be run in parallel. |

## Context

### Problem Statement

The Config Catalog's LKG double-fallback path (Edge Cases, `config-data-driven.md`
lines 1042-1047) requires polymorphic dispatch to a static method:

> *If both the primary `.tres` and the LKG `_safe_default.tres` are missing or
> corrupt, the catalog calls `<TargetClass>.engine_safe_default()`.*

The catalog holds `expected: Script` (the concrete `*Config` class loaded
from `res://src/core/config/tank_movement_config.gd` or similar), not a
hardcoded `class_name` reference. The question is: in GDScript 4.6, what is
the **correct syntax** to invoke a static func through a Script variable?

Four candidate syntaxes exist:
- **(a)** `expected.engine_safe_default()` — direct static call on Script reference
- **(b)** `expected.call("engine_safe_default")` — using `call()` method
- **(c)** `expected.new().engine_safe_default()` — instantiate then call (works but defeats the purpose if constructors are expensive or have side effects)
- **(d)** Only hardcoded `ClassName.engine_safe_default()` works — Script variables cannot dispatch static methods

This is a critical knowledge gap because:
1. The catalog cannot enumerate every `*Config` subclass in a `match` statement (breaks the open/closed principle — new configs would require catalog edits)
2. Instantiation (c) may trigger side effects or allocate resources unnecessarily in the already-degraded failure path
3. If only (d) works, the catalog needs a fallback registry pattern (additional complexity)

### Constraints

- Godot 4.6 pinned; no C#/GDExtension; GDScript only.
- The project does not yet have a `project.godot` (pre-first-code stage), so
  this ADR is structured as a **spike protocol** that can be executed the
  next time Godot 4.6 is open (e.g. during `/setup-engine` or when the first
  Config implementation script is authored). Execution is estimated at
  ~5 minutes.
- Consumer GDDs/stories are NOT blocked: ADR-0001 already locks the contract
  (every `*Config` MUST provide `static engine_safe_default()`). Only the
  invocation syntax is pending.

## Decision

### Spike test protocol

Execute three minimal GDScript test cases in a temporary Godot 4.6 project.
Each test probes one loading mechanism (preload vs runtime load) against the
four syntax variants.

#### Test 1 — Base script with static factory

Create `res://tests/spike/static_dispatch/concrete_config.gd`:

```gdscript
class_name ConcreteConfig extends Resource
# Simulates a real *Config with the required static factory
var value: int = 0

static func engine_safe_default() -> ConcreteConfig:
    var result: ConcreteConfig = ConcreteConfig.new()
    result.value = 42  # Hand-tuned playable value, not zero
    return result
```

#### Test 2 — Preloaded Script reference (static binding)

Create `res://tests/spike/static_dispatch/test_preload.gd` and attach to
a Node in the test scene:

```gdscript
extends Node

# Script reference obtained via preload (static binding known at parse time)
const ConcreteScript: Script = preload("res://tests/spike/static_dispatch/concrete_config.gd")

func _ready() -> void:
    print("=== Test 2: Preloaded Script reference ===")
    
    # Variant (a): Direct static call syntax
    print("Test 2a: script.engine_safe_default()")
    var result_a: ConcreteConfig = ConcreteScript.engine_safe_default()
    print("  Result: value = ", result_a.value, " (expected: 42)")
    
    # Variant (b): call() syntax
    print("Test 2b: script.call('engine_safe_default')")
    var result_b: ConcreteConfig = ConcreteScript.call("engine_safe_default")
    print("  Result: value = ", result_b.value, " (expected: 42)")
    
    # Variant (c): instantiate then call
    print("Test 2c: script.new().engine_safe_default()")
    var result_c: ConcreteConfig = ConcreteScript.new().engine_safe_default()
    print("  Result: value = ", result_c.value, " (expected: 42)")
    
    # Variant (d): hardcoded class_name (control — should always work)
    print("Test 2d: ClassName.engine_safe_default() (control)")
    var result_d: ConcreteConfig = ConcreteConfig.engine_safe_default()
    print("  Result: value = ", result_d.value, " (expected: 42)")
```

#### Test 3 — Runtime-loaded Script reference (dynamic binding)

Create `res://tests/spike/static_dispatch/test_runtime_load.gd` and attach
to the same test scene:

```gdscript
extends Node

func _ready() -> void:
    print("=== Test 3: Runtime-loaded Script reference ===")
    
    # Script reference obtained at runtime (analogous to catalog manifest loading)
    # This is the real-world case the catalog uses — Script path comes from
    # catalog_manifest.tres, not a preload() constant
    var concrete_script: Script = load("res://tests/spike/static_dispatch/concrete_config.gd")
    assert(concrete_script != null, "Script load failed")
    print("Script loaded successfully: ", concrete_script.resource_path)
    
    # Variant (a): Direct static call syntax
    print("Test 3a: script.engine_safe_default()")
    var result_a: ConcreteConfig = concrete_script.engine_safe_default()
    print("  Result: value = ", result_a.value, " (expected: 42)")
    
    # Variant (b): call() syntax
    print("Test 3b: script.call('engine_safe_default')")
    var result_b: ConcreteConfig = concrete_script.call("engine_safe_default")
    print("  Result: value = ", result_b.value, " (expected: 42)")
    
    # Variant (c): instantiate then call
    print("Test 3c: script.new().engine_safe_default()")
    var result_c: ConcreteConfig = concrete_script.new().engine_safe_default()
    print("  Result: value = ", result_c.value, " (expected: 42)")
```

#### Observation procedure

1. Open the test scene in Godot 4.6 editor
2. Run the scene (F5)
3. Record in the Results table below:
   - For each variant: "WORKS" (returns the expected config with value=42) OR
     "ERROR" (records the exact error message)
4. If a variant errors, note whether it errors at parse time (editor shows
   red squiggle and refuses to run) or at runtime (scene runs but errors in
   the Output panel at the specific line)

### Decision rule (after spike results are recorded)

Map the observed (runtime-loaded script variant results) pair to a concrete
action:

| Row | Runtime variant that works | Action |
|---|---|---|
| D1 | **(a)** Direct call `script.method()` works | ✅ **Ideal path.** Use `expected.engine_safe_default()` directly in `_lazy_lkg_resolve()`. Clean, no side effects, no allocation. Annotate ADR-0001 with the chosen syntax. Remove the "pending spike" annotation from config GDD. |
| D2 | **(b)** Only `script.call("method_name")` works | ⚠️ **Acceptable path.** Use `expected.call("engine_safe_default")` in the catalog. Slightly less type-safe (stringly-typed method name) but works without instantiation. Add a CI grep guard to catch method-name drift (e.g. rename refactoring breaks the string). |
| D3 | **(c)** Only `script.new().method()` works (instantiation required) | **Last-resort path.** Use `expected.new().engine_safe_default()` in the failure path only. Document that `*Config` constructors MUST be side-effect-free and cheap (no heavy allocations). This is the fallback if all static-dispatch attempts fail. |
| D4 | **(d)** Only hardcoded `ClassName.method()` works; Script variables cannot dispatch static methods | ❌ **Fallback architecture required.** The catalog needs a registry pattern: each `*Config` registers its factory function in a static dictionary at parse time; the catalog looks up the factory by key. This adds ~20 lines of boilerplate per `*Config` but maintains the open/closed principle. Document the pattern in ADR-0001 amendment. |

For rows where multiple variants work (e.g. both (a) and (b) work), choose
the highest-priority working variant (a > b > c). Document all working
variants in the ADR for future reference.

### Results (verified 2026-07-31)

| Test | Variant | Preloaded Script result | Runtime-loaded Script result | Notes |
|---|---|---|---|---|
| 2/3 | (a) `script.engine_safe_default()` | **WORKS** | **WORKS** | Compiler emits dynamic OPCODE_CALL for Script-typed variables; dispatches through `GDScript::callp` |
| 2/3 | (b) `script.call("engine_safe_default")` | **WORKS** (recommended) | **WORKS** (recommended) | Same `callp` path; explicit dynamic/reflective call; avoids analyzer "method not found on Script" false-positive; arguments work: `script.call("add", 2, 3) == 5` |
| 2/3 | (c) `script.new().engine_safe_default()` | WORKS (but runs constructor) | WORKS (but runs constructor) | Avoid — executes `_init()` which may have side effects or cost |
| 2 | (d) `ConcreteConfig.engine_safe_default()` (control) | WORKS (static binding) | — | Hardcoded class name only; not usable for runtime catalog lookup |

**Additional verifications:**
- Calling a non-static func via `script.call(...)` returns the engine error: `Can't call non-static function '<name>' in script.`
- `Script.has_method("engine_safe_default")` returns `true` for static functions (usable as a pre-check).
- GDScript and NativeScript (GDExtension/C++) behave identically for these paths; C# has its own callp override.

**Selected decision row after spike: D1 (direct call works), with `call()` recommended as the canonical catalog syntax.**

Reasoning: (a) and (b) both work, but (b) `script.call("engine_safe_default")` is preferred because:
1. It is explicit about the dynamic/reflective nature of the dispatch (the catalog holds Script references, not concrete types).
2. It avoids analyzer/LSP "method not found on Script" false positives that could confuse future readers or static-analysis tooling.
3. It matches Godot idioms for data-driven/runtime dispatch.
4. Wrapping with `if expected.has_method("engine_safe_default"):` provides a clean defensive guard.

**Verification method:** Empirical runtime test on Godot **4.6.3-stable** (win64 console) plus source inspection of `modules/gdscript/gdscript.cpp:callp` (line ~940) across branches 4.3 through 4.6 — identical logic (iterates script+base chain looking for static member function, errors `"Can't call non-static function 'X' in script."` if non-static, calls with nullptr instance). On 4.6.3 all four dispatch forms (direct `s.x()`, `s.call("x")`, `s.new().x()`, hardcoded `C.x()`) succeeded; non-static call produced the exact error string above; `has_method("engine_safe_default")` returned true; `call("add", 2, 3)` returned 5.

### Follow-up checklist (D1 + recommended call() syntax)

- [x] Decision row selected (D1) via empirical test + source inspection
- [x] ADR updated with Results; status → Accepted (2026-07-31)
- [ ] Catalog LKG double-fallback uses: `expected.call("engine_safe_default")` wrapped in `has_method` guard
- [ ] ADR-0001 "Engine Spike Follow-Ups" updated to reference ADR-0005 Accepted status
- [ ] Config GDD D.5 "static-dispatch syntax pending engine spike" annotation removed
- [ ] Optional CI grep `tools/ci/check_config_static_method_names.sh` verifies string literals match actual method names (defense in depth)

## Alternatives Considered

### Alternative 1: Always use instantiation + call (variant c) without spike

- **Description**: Skip the spike; unconditionally use `expected.new().engine_safe_default()`
  in the double-fallback path. We know this works because instance methods
  on Script references are a well-established Godot pattern.
- **Pros**: Zero verification effort; guaranteed to work across Godot versions.
- **Cons**: Forces instantiation in the failure path; if `*Config` constructors
  become expensive (e.g. precomputing lookup tables), the degraded boot path
  becomes slower. Requires a "constructor side-effect-free" coding rule that
  may be violated accidentally.
- **Rejection Reason**: The spike costs ~5 minutes and may yield the cleaner
  direct-call pattern. Even if the spike confirms D3, we have the documented
  rationale for why instantiation is necessary.

### Alternative 2: Registry pattern without spike

- **Description**: Skip the spike; implement the D4 registry pattern
  unconditionally. Each `*Config` registers its factory in a static dictionary.
- **Pros**: Guaranteed to work; type-safe (no string method names); no
  instantiation required for dispatch.
- **Cons**: ~20 lines boilerplate per `*Config`; adds indirection; requires
  script initialization order to be correct (registrations must run before
  catalog load).
- **Rejection Reason**: Over-engineering if D1/D2 work. The spike determines
  whether this complexity is needed.

### Alternative 3: Defer until implementation time (no ADR now)

- **Description**: Don't write an ADR; resolve the syntax question when the
  catalog is implemented.
- **Pros**: One less ADR to track.
- **Cons**: ADR-0001 explicitly lists this as an "Engine Spike Follow-Up"
  ADR; leaving it as an open question in ADR-0001's Risks table leaves a
  HIGH-Knowledge-Risk item undecided; the 5-minute cost is the same whenever
  it is run, but tracking it as an ADR ensures it isn't forgotten.
- **Rejection Reason**: Tracking the spike explicitly as an ADR keeps the
  architecture documentation complete and prevents the syntax question from
  becoming a last-minute implementation surprise.

## Consequences

### Positive

- Locks the static-dispatch syntax empirically for Godot 4.6; removes the
  "static-dispatch syntax pending engine spike" annotation from
  `config-data-driven.md` D.5.
- If D1 (direct call) works, the catalog code is clean, type-safe, and
  side-effect-free in the failure path.
- If D2/D3/D4, the decision rationale is documented and the corresponding
  guardrails (CI grep, coding rules, registry pattern) are planned.
- No consumer-GDD or story is blocked while the spike is pending.

### Negative

- Requires ~5 minutes of manual testing in Godot 4.6 the next time the engine
  is open. Until then, the catalog implementation has one line of syntax TBD.

### Neutral

- The double-fallback path is a rarity (both primary `.tres` AND LKG `.tres`
  missing/corrupt). Even if D3 requires instantiation, the performance impact
  is negligible in practice.

## Risks

| Risk | Likelihood | Mitigation |
|---|---|---|
| Godot 4.6 returns D4 (Script variables cannot dispatch static methods) requiring registry pattern | LOW-MEDIUM | Decision rule D4 has a fully-specified fallback architecture. The pattern maintains open/closed principle compliance; boilerplate is acceptable for a rarely-exercised failure path. |
| Godot 4.6 patch release changes behaviour between now and spike run | LOW | Record exact patch version in Results; CI regression test `tests/unit/config/static_dispatch_test.gd` will catch any future change; spike can be re-run in <5 minutes. |
| Variant (a) works for preload but not for runtime load | LOW | The spike explicitly tests both cases. If only preload works, the catalog cannot use direct-call syntax (since catalog loads Scripts from manifest paths at runtime). Falls back to D2/D3 as appropriate. |

## Performance Implications

None in the happy path (this affects only the double-failure path, which
should be vanishingly rare). In the failure path:
- D1/D2: Zero allocation (static factory creates one config, which is required)
- D3: One extra allocation: the temporary instance used to call the static method
- D4: Dictionary lookup cost (~O(1) hash table access)

All are negligible for a failure-path operation that happens at most once
per boot.

## Migration Plan

This is a greenfield spike; no existing production code migrates. After the
spike is run and this ADR is Accepted:

1. Apply the selected decision path (D1/D2/D3/D4) to
   `ConfigCatalog._lazy_lkg_resolve()` when it is first implemented.
2. Update ADR-0001 §"LKG Fallback Policy" to document the chosen syntax.
3. Remove the "static-dispatch syntax pending engine spike" annotation from
   `config-data-driven.md` D.5.
4. If D2: Add `tools/ci/check_config_static_method_names.sh` CI grep guard.
5. If D3: Add "Config constructors MUST be side-effect-free and cheap" to
   coding standards and ADR-0001.
6. If D4: Implement registry pattern and amend ADR-0001 with the architecture.
7. Add `tests/unit/config/static_dispatch_test.gd` as a CI regression guard
   that verifies the chosen syntax continues to work across Godot patches.

## Validation Criteria

This ADR moves to Accepted when:

| Criterion | Verifier |
|---|---|
| Results table has all 7 cells filled with observed result (WORKS/ERROR) and any error text | Manual spike run |
| Godot 4.6 patch version recorded | Manual spike run |
| One decision row (D1/D2/D3/D4) is selected and the rationale is one sentence | Author judgment |
| ADR-0001 §"LKG Fallback Policy" is updated with the chosen syntax | `/architecture-review` cross-check |
| Config GDD D.5 "pending spike" annotation is removed | `/architecture-review` cross-check |
| CI regression test exists and pins the chosen syntax (if applicable for selected row) | CI run |

## GDD Requirements Addressed

| GDD Document | System | Requirement | How This ADR Satisfies It |
|---|---|---|---|
| `design/gdd/config-data-driven.md` | Config (#26) | D.5 "BaseConfig extensible methods" — `static engine_safe_default()` requirement with polymorphic dispatch from catalog | This ADR pins the exact GDScript syntax for the catalog's dispatch call, resolving the last remaining ambiguity in the LKG double-fallback path contract. |
| `design/gdd/config-data-driven.md` | Config (#26) | Edge Cases "Load-time and validation" — double-fallback path when both primary `.tres` and LKG `.tres` fail | The spike empirically verifies which dispatch syntax works on runtime-loaded Script references, ensuring the double-fallback path actually executes as designed. |
| `design/gdd/input-remapping.md` | Input (#2) | Section 5.3 "ControlsConfig" dependency on Config #26 `static engine_safe_default()` pattern | This ADR confirms the pattern is callable from the catalog, enabling Input's emergency fallback values to be reached through the canonical mechanism. |

## Related Decisions

- **ADR-0001**: Config Catalog Architecture (Accepted 2026-06-16) — parent
  ADR; lists this spike in its §"Engine Spike Follow-Ups" table.
- **ADR-0003**: `@abstract func` Rejection-Timing Spike (Accepted 2026-07-31) — sibling
  engine spike; independent, may be run in parallel.
- **ADR-0006** (Accepted 2026-07-31): `duplicate_deep()` cyclic-graph behaviour spike —
  sibling engine spike; independent.
- **GDD**: `design/gdd/config-data-driven.md` (#26, Approved) — D.5
  "BaseConfig extensible methods" + Edge Cases "Load-time and validation"
  are the design-side anchors for this spike.
- **GDD**: `design/gdd/input-remapping.md` (#2, In Progress) — Section 5.3
  references the `engine_safe_default()` pattern for `ControlsConfig`.
- **Engine reference**: `docs/engine-reference/godot/breaking-changes.md`
  (4.5 §GDScript changes; no static dispatch changes documented — this is
  precisely why the spike is needed).
