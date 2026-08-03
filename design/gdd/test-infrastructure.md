# Test Infrastructure (GUT)

> **Status**: Approved (2026-07-14 third full `/design-review` — 6 blocking precision corrections applied, architecture verified sound)
> **Author**: User + Claude (`/design-system`, manual, with `/design-review` revisions)
> **Last Updated**: 2026-07-14 (post-approval revision, 6 precision fixes from third review applied)
> **Framework**: GUT (user decision, 2026-07-09)
> **Review note**: After the third full review by qa-lead / godot-specialist / devops-engineer / systems-designer / game-designer / creative-director (2026-07-14), 6 additional blocking precision issues were resolved: corrected GUT skip syntax references (removed incorrect `#[Skip]`/`#[feel_critical]` attribute assumptions, deferred exact syntax to Q-1 spike), removed false claim of native per-test timeout (clarified CI 600s hard timeout is primary hang protection), fixed mock conformance parameter count rule (exact total count including defaults instead of minimum count, not minimum), fixed IsolatedGutTest grep guard scope (only applies to `*_test.gd` files, exempts mocks/fixtures/helpers), expanded global state reset list with additional singletons and defined snapshot-and-restore signal disconnection pattern, expanded Q-1 spike scope to cover GUT skip syntax, comprehensive singleton reset enumeration, and input flush mechanism.
>
> 2026-07-09 second review resolution: 9 blocking themes addressed: grep guard capability re-scoped (bash best-effort, .tres parsing moved to integration test, issue-status checks removed from bash guards), T-1a empty-catalog floor added, Empty/FilteredEmpty boundary clarified + minimum executed test count, IsolatedGutTest base class mandated for full global state reset (not just autoloads), mock conformance corrected for GDScript limitations (return types, default params, @abstract enforcement clarified), Collecting→Errored state transition added, ADR breaking-change definition expanded to include behavioral changes, duplicate_deep() caveats for .tscn sub-resources added, T-2 auto-scaling clamped to 80% of CI hard timeout with safety margin.
> **Implements Pillar**: Indirect — pure infrastructure. Protects all five pillars by making Duang reflection windows, damage math, resource loops, and balance values automatically verifiable so feel-critical numbers never regress silently.

## Overview

The Test Infrastructure system is the project's automated-verification foundation:
the single, shared harness that lets every other system prove it works and keeps
working. It is built on **GUT (Godot Unit Testing)** running under Godot 4.6, and
it owns four things the whole team depends on:

1. **A test runner and layout** — a canonical `tests/` tree (`tests/unit/`,
   `tests/integration/`, `tests/mocks/`, `tests/fixtures/`) and a headless entry
   point so tests run identically on a developer machine and in CI.
2. **The shared Mock/seam library** — the concrete implementations of every test
   seam other systems have already contracted for. ADR-0001 (Config Catalog) pins
   seven `Mock*` scripts to this system (`mock_boot_handler`, `mock_logger`,
   `mock_config_provider`, `mock_reload_spy`, `mock_resource_duplicate_spy`,
   `mock_build_mode`, `mock_catalog_invariant_spy`), and ADR-0002 (Input
   Architecture) pins the `MockInputProxy` seam (`inject_event` / `set_mock_clock`
   / device-recovery hooks). This GDD owns their implementation; the ADRs own
   their interface obligations.
3. **The CI quality gate** — the headless invocation (`godot --headless …`), the
   "tests are a blocking merge gate" rule, and the supporting CI grep guards (e.g.
   `check_no_test_imports_in_src.sh` enforcing that production `src/**` never
   references `tests/**`).
4. **Shared test conventions** — naming, determinism, isolation, and independence
   rules (from `coding-standards.md`) made concrete as reusable fixtures and
   helpers.

Players never see this system. Its job is to make the game's feel-critical
numbers — Duang reflection windows, damage resolution, resource refresh, config
boot budget (`boot_load_budget = 500ms`) — automatically verifiable, so a tuning
change or refactor can never silently break them. It exists because the project's
coding standards make automated tests a **hard part of the Definition of Done**
for every Logic and Integration story; without a shared harness, each system would
reinvent its own testing seams and the blocking test gate could not be enforced.

> **Quick reference** — Layer: `Foundation` · Priority: `MVP` · Category: `Meta` ·
> Framework: `GUT (Godot 4.6)` · Key deps: `None` (consumed by all)
>
> **Related ADRs**: ADR-0001 (owns 7 Mock contracts, CI grep guards, headless
> rule) · ADR-0002 (owns MockInputProxy seam) · ADR-0003
> (`abstract_support_test.gd` CI regression guard)

## Player Fantasy

> *Indirect — players never touch the test harness. This section describes the
> player experience it protects, plus the developer/AI-agent experience it must
> deliver, since a test framework's "user" is whoever writes and runs the tests.*

**What the player never sees but always feels:**

- The **Duang reflection window feels fair and consistent** patch after patch,
  because the timing math (`input_buffer_validity`, F-6) and the reflection
  success window have automated tests that fail loudly the moment a tuning change
  shifts them out of spec — Pillar 5 (易上手可精通) depends on that timing never
  drifting silently.
- **Explosions keep landing "on the face"** because damage resolution, chain
  propagation, and resource-refresh math are locked by unit tests; a refactor to
  one weapon can't quietly break another (Pillar 2, 爆炸即反馈).
- **The game boots and stays stable** — the config catalog warm-up stays under
  its `boot_load_budget = 500ms` ceiling because CI asserts it on every push, so
  the player never waits on a regressed load time.

**What the developer / AI agent doing the work must feel** (the real day-to-day
"user" of this system):

- *"I can write a test for a formula or state machine in one obvious place, with
  one obvious command, and it runs the same on my machine and in CI."*
- *"When I need to fake the config catalog, the logger, the build mode, or the
  input device, the Mock already exists in `tests/mocks/` — I don't reinvent a
  seam every time."*
- *"A green suite means I can refactor without fear; a red suite tells me exactly
  which contract I broke, not just that 'something' failed."*
- *"The suite is fast enough that I actually run it — slow tests get skipped, and
  skipped tests protect nothing."*

This system therefore protects **every** pillar indirectly, but most acutely the
two most tuning-sensitive ones — **爆炸即反馈 (Pillar 2)** and **易上手可精通
(Pillar 5)** — by guaranteeing that the numbers behind feel and timing are
continuously, automatically verified.

## Detailed Design

### Core Rules

**CR-1 — Framework.** The project uses **GUT (Godot Unit Testing)**, vendored into
`res://addons/gut/` and committed to the repo. The GUT version is pinned; CI does
not fetch it at runtime. Upgrading GUT is a deliberate, reviewed commit. The GUT
plugin MUST be enabled in the committed `project.godot` (`[editor_plugins]`
section with `enabled=true` for `res://addons/gut/plugin.cfg`) to ensure GUT
classes are registered. Headless invocation uses the script entry point pattern:
`godot --headless --path . -s res://addons/gut/gut_cmd.gd` (plugin enablement is
required but not sufficient for headless runs; the `-s` script invocation is
canonical). GUT does NOT support parallel test execution; all tests run
sequentially in a single Godot instance and CI MUST NOT shard tests across Godot
processes without full process-level isolation. The exact CLI flags (filtering,
directory selection), exit code semantics, plugin auto-enable behavior, and
Windows headless compatibility are verified by the pre-implementation engine
spike (Q-1). An exit-code wrapper script parses GUT output to distinguish Empty
vs FilteredEmpty states and standardize exit codes, as raw GUT exit codes may
not distinguish these cases reliably.

**CR-2 — Directory layout is the classification.** The `tests/` tree is canonical
and directory location *is* the story-type classification:

```
tests/
  unit/        # Logic stories — pure formulas, state machines, no scene tree, no file I/O
    core/      # e.g. abstract_support_test.gd
    config/    # ConfigCatalog logic tests (use MockConfigProvider)
    input/     # InputReader logic tests (use MockInputProxy)
    <system>/  # one folder per system
  integration/ # Integration stories — multi-system, real ConfigCatalog, isolated scenes
    config/    # csv_pipeline_*_test.gd, boot_budget_test.gd
    input/     # parse_input_event() isolated-scene tests
    <system>/
  mocks/       # shared Mock* seam library (see CR-4)
  fixtures/    # shared test data: .tres/.csv fixtures, positive/negative CI-grep controls
    ci/        # fixtures for CI grep guards
```

`tests/unit/**` = Logic (BLOCKING gate) — pure formulas, state machines, no
scene tree, no file I/O, no `_physics_process`, no touching the Godot `Input`
singleton.
`tests/integration/**` = Integration (BLOCKING gate) — multi-system, allowed
real ConfigCatalog, isolated scenes, `Input.parse_input_event()` only with
`flush_input_events()` teardown, `_physics_process`-driven timing tests.

**Classification boundary rule:** A test belongs in `integration/` if it (a)
instantiates a scene that adds nodes to the tree, (b) touches the real `Input`
singleton, (c) needs `_physics_process` ticks, or (d) loads real config from
disk. When in doubt, start in `unit/` and move to `integration/` if mocking
proves impossible.

**Future directory slots (reserved, not created in MVP unless needed):**
`tests/benchmark/` (performance regressions), `tests/property/` (fuzz/property
tests), `tests/screenshots/` (visual baselines + diffs), `tests/smoke/`
(scripted smoke-test checklists). New test kinds MUST use an agreed directory
rather than inventing ad-hoc locations.

Visual/Feel, UI, and Config/Data evidence live outside `tests/` (in
`production/qa/evidence/` and `production/qa/smoke-*.md`) per coding-standards
and are NOT owned by this system.

**CR-3 — File and function naming.** Files: `[system]_[feature]_test.gd`. Test
functions: `test_[scenario]_[expected]`. Every test file `extends GutTest`.
(Mirrors coding-standards "Automated Test Rules".)

**CR-4 — Shared Mock/seam library.** This system owns the concrete implementations
of every cross-system test seam, all under `tests/mocks/`:

- **From ADR-0001 (7 seams):** `mock_boot_handler.gd`, `mock_logger.gd`,
  `mock_config_provider.gd`, `mock_reload_spy.gd`, `mock_resource_duplicate_spy.gd`,
  `mock_build_mode.gd`, `mock_catalog_invariant_spy.gd`. These are *Fakes*
  (working in-memory implementations with optional spy/assertion helpers), not
  strict expectation mocks; the file prefix `mock_` is retained for
  discoverability. Each MUST mirror the interface of its production counterpart
  as locked in ADR-0001 Decision 6.
  > **Note on GDScript limitations:** `@abstract` base classes in GDScript 4.6
  > prevent direct instantiation but do NOT enforce that subclasses implement all
  > abstract methods at parse time (this is not Java/C# interface enforcement).
  > Where feasible, Fakes extend the same `@abstract` interface base as their
  > production counterpart as a development aid, but the bidirectional
  > conformance test is the primary enforcement mechanism.
  A **mock-conformance test** (`tests/mocks/mock_conformance_test.gd`)
  verifies mirroring BIDIRECTIONALLY:
  1. Every method/field declared in the ADR contract is present on the Fake, AND
  2. Every public method/field on the production wrapper is present on the Fake
     with a matching signature: **total parameter count including default-valued
     parameters must match exactly** (GDScript does not silently ignore extra arguments),
     compatible parameter types (best-effort via GDScript reflection, acknowledging
     duck-typing limitations), and matching return type. The test calls every method
     with all parameters (including defaults) on both production and fake instances
     to verify no argument-count errors occur.
  Adding assertion *helpers* (e.g. `MockLogger.assert_warn_count(n)`) or additive
  spy fields is free and requires no ADR amendment (update only the conformance
  test). **Breaking changes** require an ADR-0001 amendment. Breaking changes
  include:
  - Renaming, removing, or changing the signature (parameters/return type) of an
    existing contract method or observation field
  - Changing the observable behavior/semantics of an existing contract method
    (same signature, different behavior — e.g. clamping values that previously
    returned raw input)
- **From ADR-0002 (1 seam):** `MockInputProxy` implementing
  `inject_event(event, player_slot_override=-1)`, `set_mock_clock(time_seconds)`,
  `device_recovery_accept(player_slot, device_id)`,
  `device_recovery_confirm_reassignment(player_slot, new_device_id)`. Unit tests
  use `MockInputProxy` **exclusively**; `Input.parse_input_event()` is allowed ONLY
  in isolated integration scenes, and any such test MUST call
  `flush_input_events()` in `after_each` to drain the global buffer (CR-6b).

**CR-5 — Production/test isolation (hard rule).** Production code in `src/**` MUST
NOT reference anything under `tests/**` (no `preload("res://tests/...")`, no
`class_name Mock*` reference, no `ClassDB` lookup of `Mock*`, no string-concatenated
paths that resolve under `tests/`). Enforced by CI grep guard
`tools/ci/check_no_test_imports_in_src.sh`, which:
- Explicitly normalizes CRLF line endings to LF in-memory before scanning (not
  relying solely on `.gitattributes`);
- Excludes comment-only lines (lines where `#` appears before any non-whitespace)
  from matching. This is a best-effort regex scan, not a full tokenizer — it
  cannot reliably detect obfuscated paths via string concatenation or `#` inside
  string literals; these cases are caught by code review and the mock-conformance
  test.
- Scans `.tres` / `.tscn` Resource paths as well as `.gd` scripts;
- Accepts an arbitrary target path parameter for self-verification;
- Is self-verifying: CI runs the guard against positive and negative control
  fixtures under `tests/fixtures/ci/` BEFORE running it against production code
  (treating the fixture directory as the target path to ensure the scanning logic
  itself works correctly), and fails the job if the guard does not correctly
  flag the positive controls and pass the negative controls.
Windows developers run the guards via Git Bash (provided by Git for Windows);
native `.bat` variants are NOT provided (guards are bash scripts). Path case
sensitivity is enforced by Linux CI (case-sensitive), which catches incorrect
path casing that Windows would silently accept.
Seams are injected via the sanctioned DI points only (`ConfigCatalog.set_provider(reader)`,
`ConfigModifierEngine.set_deep_copy_seam(callable)`, InputReader test hooks).

**CR-6 — Test discipline (enforced by convention + review).** Every automated test
MUST be:

- **Deterministic** — wall-clock assertions are forbidden in unit tests; time
  comes from injected clocks (`set_mock_clock`, or a fixture clock). All RNG used
  by system code under test MUST be driven from an injectable seed that the test
  sets explicitly per test in `before_each` (and resets in `after_each`).
  Unseeded `randi()` / `randf()` leaking from production code is a test failure.
- **Isolated** — each test sets up and tears down its own state in `before_each` /
  `after_each`; no cross-test shared mutable state.
- **Order-independent** — tests must pass in any execution order. (Verified by
  AC-Iso-02 via GUT's order-selection flag, or via fixed-order + reversed-order
  pair if GUT does not support random order; this is confirmed by the pre-implementation
  engine spike — see Q-2.)
- **No live I/O in unit tests** — no external APIs, DBs, or real file reads; use
  Fakes and in-memory fixtures. (Integration tests MAY touch the real
  ConfigCatalog and load fixture `.tres`/`.csv`.)

**CR-6a — Global state reset (Godot-specific).** Godot has extensive global state
that persists across tests in a single process; isolation requires resetting
all of it, not just autoloads. Every test extends the project-provided
`IsolatedGutTest` base class (extends `GutTest`), which automatically performs
full state reset in `before_each`/`after_each` — isolation is the default, not a
discipline:
- **Autoloads:** Every autoload that exposes mutable state implements a public
  `_test_reset()` method that restores ALL internal fields to initial post-`_ready()`
  conditions. `IsolatedGutTest` calls `_test_reset()` on all registered autoloads
  automatically in `before_each`. New autoloads MUST include `_test_reset()` as a
  condition of acceptance.
- **Engine singletons:** Automatically reset by `IsolatedGutTest` (including but not
  limited to; full enumeration verified in Q-1 spike):
  - `Engine.time_scale = 1.0`
  - Global RNG: `seed(0)` to reset to known state
  - SceneTree: orphan nodes added during tests are freed in `after_each`
  - Signal connections: uses snapshot-and-restore pattern — records all existing
    signal connections in `before_each`, restores that snapshot in `after_each` by
    disconnecting any connections added during the test (preserves production autoload
    wiring)
  - `ProjectSettings`: runtime changes are reverted to defaults
  - Additional singletons verified in Q-1: InputMap (action bindings), AudioServer
    (bus/effect state), PhysicsServer2D (collision layers), RenderingServer (global
    shader params), TranslationServer (locale)
- **Mocks/seams:** All injected mock providers are reset to clean state.
Tests MUST NOT extend `GutTest` directly; CI grep guard enforces that all
`*_test.gd` files (containing test methods) extend `IsolatedGutTest`. Mocks,
fixtures, and helper files without test methods are exempt.

**CR-6b — Input event flush (integration-only).** Integration tests calling
`Input.parse_input_event()` MUST call the shared helper `flush_input_events()`
in `after_each`, which is provided by `IsolatedGutTest` and automatically
invoked for integration-tier tests. Godot 4.6 does not expose a public native
input buffer flush API; this helper drains pending events by advancing at least
one process frame to consume queued events and explicitly resetting any modified
input action state (exact mechanism verified in Q-1 spike), then asserts no
residual input state remains. Unit tests MUST NOT call `Input.parse_input_event()`
at all (use `MockInputProxy` exclusively).

**CR-6c — Fixture cache isolation.** When a test loads a fixture it intends to
mutate:
- For flat `.tres` resources: Call `.duplicate_deep()` on the loaded Resource,
  OR load with `ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)`
  to avoid cross-test contamination from Godot's global Resource cache. Note:
  `duplicate_deep()` does NOT reliably duplicate nested sub-resources within
  `.tscn` scene files.
- For `.tscn` scene fixtures: Prefer `PackedScene.instantiate()` (produces an
  independent instance) or `CACHE_MODE_REPLACE` over `duplicate_deep()`, which
  may leave shared sub-resource references.
- For `.csv` fixtures: Load via the config system's test seam, not direct file I/O.
Read-only fixtures (used purely as input, never mutated) may be loaded normally
but MUST be treated as immutable.

**CR-6d — Contract-referencing assertions.** Every non-trivial assertion MUST
include a contract reference string as its user-message argument (e.g.
`assert_eq(actual, expected, "Contract ARMOR-004: Duang window duration frames")`)
so that failures identify the design contract broken rather than forcing the
reader to reverse-engineer line numbers. Feel-critical tests (Duang windows,
feedback latency, knockback force, input buffers) MUST use the convention
`test_feel_*` naming prefix so they can be selectively run. Additional tagging
mechanism (attribute or helper API) is defined in Q-7 when the first feel-critical
system writes its tests.

**CR-6e — Feel-critical boundary value exception.** Tests asserting the exact
numeric value of a feel guarantee (e.g. "Duang window = 2 physics frames",
"pause-to-suppress latency < 1 tick") MAY hardcode that value directly in the
assertion rather than reading it from a fixture. This carves out an exception
to the "no hardcoded data" rule so that the test itself encodes the design
contract, rather than a reference to external data that could drift silently.
Boundary-value tests (where the exact number IS the point) are explicitly in
this category.

**CR-6f — Local fast-path workflow.** The documented local-dev commands
(in README or contributing doc, not just CI) MUST include at minimum support
for (exact CLI flag names verified in Q-1 spike):
- Single-file: run only tests in one specified file
- Single-test: run only one named test method
- Unit only: run only `tests/unit/**`
- Integration only: run only `tests/integration/**`
The GDD does not mandate a watch mode (implementation convenience) but the
above four MUST be documented so developers can run a relevant subset before
pushing. The empty-suite failure rule (T-4) applies only when running against
a configured root; filter invocations that match zero tests exit zero with a
clear "0 tests matched filter" advisory message (see T-4).

**CR-7 — CI is a blocking merge gate.** The suite runs headless on every push to
`main` and every PR via **GitHub Actions** using the Chickensoft Godot setup action
(`chickensoft-games/setup-godot@v2` pinned to a specific semantic version) with a
pinned Godot 4.6 version. The `.import/` directory is cached with a key tied to
Godot version + asset hashes to avoid stale imports; a `--check-only` import
verification step runs after cache restore. JUnit XML results are written to
`test_results/gut_results.xml` (configured in `.gutconfig.json`) and uploaded
with `EnricoMi/publish-unit-test-result-action@v2` for PR annotations, plus raw
artifact upload for debugging. The CI job has a hard timeout of **10 minutes**
(600s), independent of the T-2 advisory budget, to contain hangs. A red suite blocks merge. Failing
tests are never disabled or skipped to make CI green — the underlying issue is
fixed. (From coding-standards CI/CD Rules.)
> **Note on per-test timeout:** GUT does not natively support per-test timeout,
> and GDScript main-thread execution cannot be interrupted mid-function. The CI
> 600s hard timeout is the primary hang protection; T-3 per-test timing flags
> suspiciously slow tests as advisory warnings only.

**Flaky-test quarantine mechanism.** A genuinely flaky test MAY be moved out of
the blocking set ONLY with (a) a tracked GitHub issue linked in a structured
comment adjacent to GUT's skip mechanism (exact skip syntax verified in Q-1 spike;
example: `# Quarantined — see #123`), and (b) lead sign-off recorded on that issue.
CI enforces this with an additional grep guard that FAILS the job if any test
carries GUT's skip marker without a valid `#NNN` issue reference in the same or
immediately following comment line. Quarantined tests have an SLA: they MUST be
fixed or permanently removed before the next milestone gate (they cannot accumulate
across milestones). Newly-flaky tests (previously stable, suddenly flaky) are
treated as regressions and block the PR that introduced the flakiness; historical
flakiness covered by an open quarantine issue does not block.

**CI platform scope (MVP).** MVP CI runs on Ubuntu Linux (GitHub Actions
`ubuntu-latest`), the cheapest and strictest anchor (Linux case-sensitivity
catches path case errors that Windows masks). Windows headless behavior is
verified as part of the Q-1 pre-implementation spike; a multi-OS matrix
(Windows, macOS) is DEFERRED to Polish-phase release validation (Steam Deck
Verified, cross-platform release); it is NOT required for MVP.

**CR-8 — CI grep guards are part of the suite.** Beyond GUT tests, the CI job also
runs the static grep guards contracted by ADRs, each with positive/negative control
fixtures under `tests/fixtures/ci/`. Guards are self-verifying (see CR-5): CI
first runs each guard against its control fixtures and FAILS if the guard does
not correctly flag positive controls / pass negative controls, before running
the guard against production code.

- `tools/ci/check_no_test_imports_in_src.sh` (ADR-0001, **BLOCKING**) — no
  `tests/**` refs, no `Mock*` class references, and no string-concatenated
  indirection that resolves under `tests/`, in `src/**` (`.gd`, `.tres`,
  `.tscn` scanned; comment-only lines excluded; CRLF normalized).
- `tests/integration/config/config_keys_manifest_test.gd` (ADR-0001, **BLOCKING** GUT integration test) — every
  key declared in the config manifest has a matching entry in the default
  ConfigCatalog `.tres` and vice-versa. Implemented as an integration test that
  loads resources via Godot (not a bash grep guard, which cannot reliably parse
  `.tres` format).
- Input contract scanner (ADR-0002, **advisory/non-blocking**) — Godot Input API
  allowlist outside `src/core/input/**`.
- `tools/ci/check_quarantine_references.sh` (**BLOCKING**) — every test carrying
  a GUT `#[Skip]` attribute (standardized to line-before-function `#[Skip]`
  syntax) has a syntactically valid `#NNN` GitHub issue reference in an adjacent
  comment. Validation that the referenced issue is open, lead sign-off, and
  milestone SLA enforcement are manual QA gate activities at milestone
  boundaries, not bash-guard responsibilities (require GitHub API auth not
  available in forked PRs).
- `tools/ci/check_isolated_gut_test_extends.sh` (**BLOCKING**) — verifies all test
  files matching `*_test.gd` pattern (files containing `test_` prefixed methods) extend
  `IsolatedGutTest` rather than `GutTest` directly, enforcing the mandatory global
  state reset. Explicitly exempts `tests/mocks/`, `tests/fixtures/`, and helper/utility
  files that do not contain test methods.
- `tools/ci/check_unit_tier_boundaries.sh` (**BLOCKING**) — scans `tests/unit/**`
  for forbidden patterns: `Input.parse_input_event()`, `get_tree()`, `add_child()`,
  direct `ResourceLoader.load()` of non-fixture paths, ensuring unit tests stay
  pure.

### States and Transitions

A test run is the stateful entity. States:

| State | Meaning | Transitions to |
|-------|---------|----------------|
| `Idle` | No run active | `Collecting` (run invoked) |
| `Collecting` | Runner scans `tests/` for matching files | `Running` (tests found) / `Empty` (discovered 0 from configured roots) / `FilteredEmpty` (≥1 discovered, 0 matched filter) / `Errored` (parse/load error during discovery) |
| `Running` | Executing `before_each`→test→`after_each` per test; default 5s per-test timeout via `IsolatedGutTest` | `Passed` / `Failed` / `Errored` |
| `Passed` | All tests + all blocking grep guards succeeded AND executed test count ≥ `ci_minimum_test_count` (default ≥1) | `Idle` (exit 0 → CI merge allowed) |
| `Failed` | ≥1 assertion failed OR a blocking guard failed OR executed test count < `ci_minimum_test_count` | `Idle` (exit ≠0 → CI merge blocked) |
| `Errored` | Test crashed / could not load (e.g. parse error, missing dependency, crash during collection or execution) | `Idle` (exit ≠0 → treated as Failed for the gate) |
| `Empty` | Runner discovered zero tests from the configured roots (`res://tests/unit/`, `res://tests/integration/`) — directory = configured root, not an explicit subdirectory filter | `Idle` (exit ≠0 in CI — a misconfiguration, not a pass) |
| `FilteredEmpty` | Runner discovered ≥1 tests from configured roots but zero matched an explicit filter (single file, single test, arbitrary subdirectory `--gdir`, or name filter) | `Idle` (exit 0 + advisory warning — intentional local-dev fast-path, not a gate failure) |

Advisory guards (input contract scanner) can report findings **without** forcing
`Failed`; they annotate the run but do not change the gate outcome. CI runs always
invoke with the configured root directories and never with filters, so only `Empty`
(never `FilteredEmpty`) is reachable in CI.

### Interactions with Other Systems

| System | Direction | Interface / data flow | Owner |
|--------|-----------|----------------------|-------|
| **Config / Data-Driven (#26)** | Config → Test | Config owns production wrappers (`BootHandler`, `Logger`, `ConfigReader`, `ConfigCatalog`, `CatalogInvariant`, `ConfigModifierEngine`); Test owns their `Mock*` mirrors. Injection via `ConfigCatalog.set_provider()` / `ConfigModifierEngine.set_deep_copy_seam()`. Config's `boot_budget_test.gd` asserts `boot_load_budget = 500ms`. | Interface: ADR-0001 · Mock impl: #27 |
| **Input / Remapping (#25)** | Input → Test | InputReader exposes `inject_event` / `set_mock_clock` / `device_recovery_*` seams; Test owns `MockInputProxy` wrapping them. Unit tests never touch the Godot `Input` singleton. | Interface: ADR-0002 · Mock impl: #27 |
| **Core spike guard (ADR-0003)** | Test → Core | `tests/unit/core/abstract_support_test.gd` is a CI regression guard for `@abstract func` engine behavior. | #27 hosts; ADR-0003 defines |
| **Every future Logic/Integration system** | System → Test | Each provides testable seams (DI over singletons, per coding-standards); Test provides the runner, layout, shared Mocks, fixtures, and helper base so systems don't reinvent them. | #27 provides harness; consumer owns its own tests |
| **CI / Deployment** | Test → CI | GitHub Actions invokes the headless runner + grep guards; exit code gates merge. | #27 defines invocation; deploy config wires it |

**Cross-reference note:** This GDD does *not* redefine any Mock interface — it
implements the signatures locked in ADR-0001 / ADR-0002. If an implementation need
arises that requires a new public observation field, that is surfaced as an ADR
amendment, not a silent GDD change.

## Formulas

This system performs no gameplay math — no damage, resource, or timing formulas of
its own. What it owns are **measurable gate thresholds**: numeric limits CI asserts
on every run. They are budgets, not formulas, so no variable table applies.

| ID | Threshold | Value (default) | Where asserted | Rationale |
|----|-----------|-----------------|----------------|-----------|
| T-1a | Config catalog **structural** boot budget (BLOCKING gate) | Three deterministic checks: (1) registry-declared config count ≥ 1 (non-empty catalog); (2) count of registered config entries loaded = registry-declared count; (3) every registered entry passes validation with zero structural errors | `tests/integration/config/boot_budget_test.gd` | A deterministic gate that cannot false-fail on noisy CI runners. Prevents empty-catalog false passes. Structural integrity (all declared configs load + validate) is what actually breaks the player's boot experience — wall-clock regressions are caught by T-1b. |
| T-1b | Config catalog wall-clock boot time (ADVISORY, nightly self-hosted) | `boot_load_budget_reference_ms = 500 ms` measured on a pinned-reference runner, p90 over 5 warm-up runs | Nightly self-hosted CI job (advisory) | Timing regressions are real but noisy on shared CI; they are tracked against a known reference machine rather than gating PRs. Knob `boot_budget_reference_ms` ∈ [50, 1000]. |
| T-2 | Full CI suite wall-clock ceiling | `ci_suite_budget_s = 60 s` — advisory in MVP (auto-scales: `min(ceil(test_count × 0.5 s), ci_job_timeout_s × 0.8)` once test count is known, preserving 20% safety margin from hard timeout) | CI job summary (advisory) | A suite slow enough to skip protects nothing (Player Fantasy). At MVP scale (<100 tests) 60s is a meaningful ceiling; auto-scales clamped to 80% of hard CI timeout to prevent hitting the kill switch unexpectedly. Promotable to blocking once advisory breaches persist across 10 consecutive main-branch runs per Q-6. |
| T-3 | Single unit-test time ceiling | `unit_test_warn_ms = 50 ms` per test — advisory | Runner per-test timing report (`-glog=2`) | Flags accidental I/O, scene instantiation, or `await` in a "unit" test — usually a missing seam. A pure-logic unit test completes in <1ms; a test exceeding 50ms is almost certainly doing something it shouldn't in the unit tier. A breach is a smell, reviewed case-by-case, not an auto-fail. |
| T-4 | Empty-suite outcome | Distinguishes discovered=0 from filtered=0: (a) ≥1 test discovered from configured roots AND executed count ≥ `ci_minimum_test_count` (default ≥1) → required (exit ≠0 on `Empty` or low count); (b) ≥1 discovered but 0 matched an explicit filter → pass with advisory | Runner exit code + wrapper script | Zero discovered tests or suspiciously few executed tests exit non-zero (States `Empty`/`Failed`). Zero matched tests after an explicit filter exits 0 with an advisory (States `FilteredEmpty`), so local-dev fast-path TDD works. Configured roots = `tests/unit/` + `tests/integration/`; arbitrary subdirectory `--gdir` counts as a filter. |

**Ownership rule:** T-1a's expected config count and T-1b's reference budget are
owned by Config #26 and the entity registry — Test Infrastructure must assert the
registry values, never different numbers. Bumping T-1b's default requires updating
the registry entry, `boot_budget_test.gd`, and CatalogConfig together. T-2 / T-3 are
owned by this GDD and may be tuned here (see Tuning Knobs).

**Determinism note:** Blocking gates (T-1a, T-4) rely on deterministic counts and
structural checks, not wall-clock time. Advisory timing gates (T-1b, T-2, T-3)
report numbers for human triage but never block a PR based on a single wall-clock
measurement. Per-test time in T-3 is measured by the GUT runner itself (not by
`Time.get_ticks_msec()` in test code), consistent with CR-6.

**Not formalized as formulas (intentional):** pass/fail counting, exit-code
derivation, and grep-guard matching are deterministic procedures defined in
Section C (States) and the Acceptance Criteria, not mathematical formulas requiring
variable tables.

## Edge Cases

- **If a test file fails to parse or load** (syntax error, `@abstract` class
  instantiation, missing dependency): the run enters `Errored`, CI exits non-zero,
  and the merge is blocked. A load error is treated as a failure, never silently
  skipped.
- **If the runner collects zero tests** (misconfigured path, wrong glob): CI exits
  non-zero (`Empty` state, T-4). Locally, the runner prints a clear "0 tests
  collected — check `tests/` layout" message rather than a green "pass".
- **If a test leaves global state dirty** (e.g. mutates the real `Input`
  singleton, leaves an autoload field modified, leaves RNG seeded, leaves nodes
  in the SceneTree): it is a CR-6 violation. `after_each` MUST call
  `_test_reset()` (CR-6a) on every autoload touched, `flush_input_events()` (CR-6b)
  if `parse_input_event()` was used, and free any nodes added to the tree. RNG is
  reset via `seed(0)` or the injected test seed in `before_each`. Where a test
  genuinely needs global state it cannot fully reset, it belongs in
  `tests/integration/` in an isolated scene that frees itself on exit. A
  "dirty-state detector" fixture (paired with AC-Iso-03) catches this.
- **If a unit test needs the Godot `Input` singleton**: it MUST use `MockInputProxy`
  instead (CR-4). Direct `Input.parse_input_event()` in a unit test is forbidden
  and is flagged by the advisory input contract scanner. Only isolated integration
  scenes may use `parse_input_event()`.
- **If a test modifies a Resource fixture loaded from disk**: CR-6c requires
  `duplicate_deep()` or `CACHE_MODE_REPLACE`; without this, subsequent tests
  loading the same path see the mutated cached version (Godot global
  ResourceLoader cache). A test that mutates a fixture without duplicating is
  an isolation failure.
- **If production `src/**` code references a `tests/**` path, a `Mock*` class, or uses string-concatenated indirection to load test code**:
  the blocking grep guard `check_no_test_imports_in_src.sh` fails the CI job
  (BLOCKING). The guard is self-verifying against positive/negative fixtures
  (CR-5), scans `.gd`, `.tres`, and `.tscn`, excludes comment-only lines, and
  normalizes CRLF. Prohibited references can never reach `main`.
- **If two tests depend on execution order** (one leaves data the next reads): a
  CR-6 violation. Because GUT may run files/methods in any order (and AC-Iso-02
  actively verifies order-independence), order-dependence surfaces as a flaky
  failure. Resolution: each test fully sets up its own preconditions in
  `before_each`, including `_test_reset()` on touched autoloads.
- **If a Mock drifts from its production wrapper's interface** (e.g. `ConfigReader`
  gains a method but `MockConfigProvider` doesn't): the bidirectional
  mock-conformance test (`tests/mocks/mock_conformance_test.gd`) catches the drift
  at CI time. GDScript is duck-typed — relying on consumer tests to hit every
  new method is unreliable, so the conformance test is the primary guard
  (CR-4). Resolution: the Mock is updated to match. Additive changes (new spy
  helpers, observation fields) need no ADR amendment; only breaking/signature
  changes do (CR-4).
- **If the CI suite exceeds `ci_suite_budget_s` (60s at MVP, scales with test
  count)**: advisory only — CI logs a warning and the run still passes (T-2). It
  does not block merge in MVP. Persistent breaches are triaged by moving slow
  tests to integration, adding Fakes, or splitting files.
- **If a single unit test exceeds `unit_test_warn_ms` (50ms)**: advisory — flagged
  in the GUT per-test timing report (T-3), reviewed case-by-case, not
  auto-failed. A pure-logic unit test runs in <1ms; a breach almost always
  indicates accidental I/O, scene instantiation, or `await` in a unit test — a
  seam or tier-placement issue.
- **If GUT itself is missing, the vendored version mismatches, or the plugin is
  not enabled in `project.godot`** (`res://addons/gut/` absent or altered): the
  runner fails to launch → CI job errors out (BLOCKING, treated as a failed
  gate). GUT is vendored and pinned (CR-1); a mismatch is a repo-integrity
  problem surfaced immediately, not a silent skip.
- **If a flaky test fails intermittently in CI**: it is never "retried until
  green" as a policy. Per coding-standards, failing tests are fixed, not
  skipped. A genuinely flaky test is quarantined ONLY by adding a GUT `[Skip]`
  attribute with a valid `#NNN` GitHub issue reference in an adjacent comment
  (CR-7). CI's `check_quarantine_references.sh` grep guard fails the job if the
  reference is missing or malformed, or if quarantined tests accumulate across
  a milestone boundary without resolution. New flakiness blocks the PR that
  introduced it.
- **If a test asserts on wall-clock time** (e.g. `assert real_elapsed < X` in a
  unit test): a CR-6 determinism violation. Resolution: inject the clock
  (`set_mock_clock`) or a fixture clock so timing is deterministic across
  machines and CI load. Wall-clock measurements belong only to advisory
  nightly/reference-machine runs (T-1b), never to blocking PR gates (T-1a).
- **If a fixture's schema changes (`.tres`/`.csv` columns added/renamed)**: old
  fixtures will parse but yield wrong values silently. Resolution: fixtures
  carry a `schema_version` field (or the loader asserts an expected column
  count/name header for CSVs) and fail loudly on mismatch rather than silently
  producing default values.

## Dependencies

This is a Foundation-layer system with **no upstream gameplay dependencies** — it
does not consume any other system to function. Its relationships are: (a) hard
dependencies on tooling/engine, and (b) a large set of downstream dependents that
consume its harness.

### Hard dependencies (system cannot function without)

| Dependency | Nature | Interface |
|-----------|--------|-----------|
| **Godot 4.6 engine** | Hard | Provides `--headless` execution, script VM, `SceneTree`. Version-pinned per `VERSION.md`. |
| **GUT addon (vendored)** | Hard | `res://addons/gut/` — the test runner, `GutTest` base class, assertion API, CLI. Pinned + committed (CR-1). |
| **Git repo + CI (GitHub Actions)** | Hard (for the gate) | CI invokes the headless runner + grep guards; exit code gates merge (CR-7). Local runs work without CI, but the *blocking gate* needs it. |

### Soft / contract dependencies (interface contracts this system implements)

| Dependency | Nature | Interface / who owns it |
|-----------|--------|------------------------|
| **Config / Data-Driven (#26)** | Soft (implements its Mock mirrors) | Config owns production wrappers + the `boot_load_budget` constant; Test implements the 7 `Mock*` mirrors (ADR-0001 Decision 6) and hosts `boot_budget_test.gd`. If Config's wrapper interfaces change, the Mocks must follow. |
| **Input / Remapping (#25)** | Soft (implements MockInputProxy) | Input owns the seam signatures (`inject_event` / `set_mock_clock` / `device_recovery_*`, ADR-0002); Test implements `MockInputProxy` against them. |
| **ADR-0003 (@abstract spike)** | Soft | Test hosts `tests/unit/core/abstract_support_test.gd` as the CI regression guard; ADR-0003 defines what it must assert. |

### Downstream dependents (systems that consume this harness)

**Every MVP system with a Logic or Integration story** depends on this system for
its test evidence gate — Tank Movement (#1), Damage Resolution (#12), Resources
(#13), Armor Counter (#4), Primary/Charged Weapon (#2/#3), Explosions (#5), Enemy
AI (#11), and all others. They each own their own test files under
`tests/unit/<system>/` or `tests/integration/<system>/`; this system owns only the
shared runner, layout, Mock library, fixtures, and helper base they build on.

**Bidirectional consistency note:** Config (#26) and Input (#25) GDDs list Test
Infrastructure (#27) as a downstream consumer of their test seams — matching the
"Config → Test" / "Input → Test" directions in Section C. No one-directional
dependency detected.

## Tuning Knobs

These are the developer-adjustable values for the harness itself. Note: unlike
gameplay systems, most of these are **CI/tooling config**, not gameplay `.tres`
config — they live in the CI workflow file or a test-runner config, not in the
Config catalog.

| Knob | Default | Safe range | Owner | Too high | Too low |
|------|---------|-----------|-------|----------|---------|
| `boot_budget_reference_ms` (T-1b, advisory nightly) | 500 | [50, 1000] | **Config #26** (referenced here) | Boot regressions slip through unnoticed on the reference machine | False failures on the reference machine |
| `boot_config_count` (T-1a, structural) | registry count | exact match required | **Config #26** (referenced here) | Structural drift (new config not registered) goes unnoticed | Test needs updating for every new Config entry (by design) |
| `ci_suite_budget_s` (T-2, advisory) | 60 (MVP); auto = `min(ceil(test_count × 0.5), ci_job_timeout_s × 0.8)` post-MVP (clamped to 80% of hard timeout for safety margin) | [30, 480] | This GDD | Slow suite tolerated → devs skip running it | Noisy warnings on every MVP run |
| `unit_test_warn_ms` (T-3, advisory) | 50 | [5, 500] | This GDD | Genuinely-slow unit tests (await, accidental I/O) never flagged | Every pure-logic test spuriously flagged |
| `ci_job_timeout_s` (hard CI cap) | 600 | [300, 1800] | This GDD | Hung tests stall the pipeline and burn minutes forever | Legitimate full-suite runs time out |
| `ci_runs_on` | `[push:main, pull_request]` | — | This GDD | Wasteful CI minutes if too broad | Missed regressions if too narrow |
| `ci_platform_matrix` | `[ubuntu-latest]` (MVP); add windows/macos at Polish | — | This GDD | Triples CI cost before core loop is proven | Platform-specific path/case bugs not caught until release |
| `advisory_scanner_enabled` | true | bool | This GDD (per ADR-0002) | — | Input contract drift goes unwatched |
| `fail_on_empty_suite` | true (discovered=0 only) | bool | This GDD | — | Misconfigured runs falsely "pass" (dangerous — keep true) |
| `quarantine_sla_milestones` | 1 | positive integer | This GDD + lead | Quarantined tests accumulate indefinitely (test debt) | Quarantined tests must be fixed mid-milestone, slowing current work |
| `ci_minimum_test_count` | 1 | positive integer | This GDD | Misconfigured discovery that runs almost no tests passes silently | CI fails falsely when intentionally running empty subset (only applies to full CI runs, not filter invocations) |

**Interaction warnings:**

- `boot_budget_reference_ms` and `boot_config_count` are **not** Test-owned
  knobs — they are surfaced here for visibility but changing them must go
  through Config #26 + the registry + `boot_budget_test.gd` together (T-1
  ownership rule). Do not tune them in isolation.
- `unit_test_warn_ms` and `ci_suite_budget_s` are both advisory; raising them
  hides slowness rather than fixing it. Prefer moving slow tests to the
  integration tier over inflating these.
- `fail_on_empty_suite` should never be set false in CI — it is the only thing
  preventing a silently-broken runner from reporting green. Listed as a knob
  for completeness, not because it should be changed. It applies only to
  discovery-mode runs; filter invocations that match zero tests are `FilteredEmpty`
  (exit 0 + warning) per T-4.
- `ci_platform_matrix` expansion to Windows + macOS is explicitly deferred to
  the Polish phase (cross-platform release validation, Steam Deck). Adding it
  earlier triples CI cost without materially improving MVP quality.

## Acceptance Criteria

**Runner & layout**

- **AC-Run-01 (CR-1/CR-2):** GIVEN a fresh clone with `res://addons/gut/` vendored
  AND the plugin enabled in committed `project.godot`, WHEN a developer runs the
  documented headless command pinned in `.gutconfig.json`, THEN GUT launches,
  discovers tests under `tests/unit/**` and `tests/integration/**` via the configured
  directories, and exits 0 if all pass.
- **AC-Run-02 (CR-2):** GIVEN the `tests/` tree, WHEN the runner collects tests,
  THEN files under `tests/unit/**` are reported as Logic and files under
  `tests/integration/**` as Integration, determinable from the path alone (directory
  = classification; no runner metadata needed).
- **AC-Run-03 (T-4/Empty):** GIVEN CI running with configured root directories
  discovering zero tests (misconfigured path, wrong glob, GUT missing), WHEN CI
  runs, THEN the job exits non-zero and prints "0 tests collected", never a green
  pass.
- **AC-Run-04 (T-4/FilteredEmpty, local-dev only):** GIVEN a local filter
  invocation (`--gfile`, `--gname`, single-file glob with no `test_` methods)
  matching zero tests, THEN GUT exits 0 with an explicit "0 tests matched filter"
  advisory message (not a gate failure).
- **AC-Run-05 (CR-1 verified behavior):** GIVEN the canonical command documented
  in `.gutconfig.json`, WHEN executed headless, THEN exit codes match the verified
  Q-1 spike behavior (0 = all pass, 1 = test failure/zero-tests from configured
  roots, 2 = GUT internal error). Spike completion is a pre-implementation gate.
- **AC-Run-06 (CR-6f fast-path):** GIVEN the documented local-dev commands, THEN
  single-file, single-test, unit-only, and integration-only invocations each run
  the targeted subset and produce a result without requiring the full suite.

**Mock/seam library**

- **AC-Mock-01 (CR-4, ADR-0001):** GIVEN a consumer unit test, WHEN it injects
  `MockConfigProvider` via `ConfigCatalog.set_provider()`, THEN it reads config
  values with no real catalog load and no file I/O.
- **AC-Mock-02 (CR-4, ADR-0001):** GIVEN the bidirectional mock-conformance test
  `tests/mocks/mock_conformance_test.gd`, WHEN CI runs, THEN it verifies BOTH
  directions for every Fake: (a) every method/field declared in the ADR contract is
  present on the Fake, AND (b) every public method/field on the production wrapper
  is present on the Fake with matching total parameter count including default-valued
  parameters (GDScript does not silently ignore extra arguments), best-effort parameter
  type checking (via GDScript reflection, acknowledging duck-typing limitations), and
  matching return type. The test calls every method with all parameters to verify no
  argument-count errors occur. Drifting
  either direction fails the test (BLOCKING). `@abstract` base class inheritance is
  used as a development aid where possible but is not the primary enforcement
  mechanism (GDScript does not enforce abstract method implementation at parse time).
- **AC-Mock-03 (CR-4, ADR-0002):** GIVEN a unit test needing input, WHEN it uses
  `MockInputProxy.inject_event()` and `set_mock_clock()`, THEN input frames are
  produced deterministically without touching the Godot `Input` singleton.
- **AC-Mock-04 (CR-4, ADR-0002):** GIVEN a unit test file, WHEN it calls
  `Input.parse_input_event()`, THEN the input contract scanner flags it as a
  violation (allowed only in isolated integration scenes).
- **AC-Mock-05 (CR-6d contract references):** GIVEN a test asserting behavior tied
  to a specific ADR/GDD contract (Duang window, input buffer, boot budget, etc.),
  WHEN the assertion fires on failure, THEN its message string includes a contract
  identifier (e.g. `"Contract ARMOR-004: Duang window duration frames"`) that maps
  directly to the originating design document.

**Isolation & discipline**

- **AC-Iso-01 (CR-5, ADR-0001):** GIVEN production code in `src/**` that references
  a `tests/**` path, a `Mock*` class, uses `ClassDB` to find a Mock, or builds a
  test path via string concatenation, WHEN `check_no_test_imports_in_src.sh` runs
  in CI (with self-verification against positive/negative fixtures first), THEN
  the job fails (BLOCKING). The guard scans `.gd`, `.tres`, and `.tscn`, excludes
  comment-only lines, normalizes CRLF, and passes on clean `src/**`.
- **AC-Iso-02 (CR-6):** GIVEN the full suite, WHEN it is run twice in different
  execution orders (using GUT's order-selection flag if available, otherwise a
  fixed-order + reversed-order harness), THEN results are identical
  (order-independence + determinism). The exact mechanism is confirmed by the
  pre-implementation spike (AC-Run-05).
- **AC-Iso-03 (CR-6, CR-6a/b/c):** GIVEN a deliberate dirty/clean fixture pair
  (one test mutates an autoload, injects events via `parse_input_event()`, and
  mutates a loaded Resource fixture without duplicating; a second test immediately
  follows), WHEN run, THEN the second test observes clean initial state (proving
  `_test_reset()`, `flush_input_events()`, and `duplicate_deep()`/`CACHE_MODE_REPLACE`
  are used in `after_each`).
- **AC-Iso-04 (CR-8):** GIVEN each CI grep guard, WHEN CI runs, THEN the guard is
  first executed against its positive and negative control fixtures under
  `tests/fixtures/ci/` (with the fixture directory passed as target path to verify
  scanning logic itself), and the CI job fails if any guard does not correctly
  flag its positive controls and pass its negative controls (self-verification).
- **AC-Iso-05 (CR-6a):** GIVEN any test file in the repository, WHEN scanned by CI,
  THEN it extends `IsolatedGutTest` rather than `GutTest` directly (enforced by
  grep guard), ensuring global state reset is applied by default.
- **AC-Iso-06 (CR-6 tier boundaries):** GIVEN any test file under `tests/unit/**`,
  WHEN scanned by CI, THEN it contains no forbidden patterns: `Input.parse_input_event()`,
  `get_tree()`/`add_child()` (scene tree access), or direct `ResourceLoader.load()` of
  non-fixture paths, ensuring unit tests remain pure logic tests.

**CI gate**

- **AC-CI-01 (CR-7):** GIVEN a PR whose changes make ≥1 test fail, WHEN CI runs,
  THEN merge is blocked (non-zero exit).
- **AC-CI-02 (CR-8):** GIVEN a PR, WHEN CI runs, THEN the GUT suite AND all
  blocking grep guards (test-imports, config-keys-manifest, quarantine-references)
  execute; failure of any blocking check blocks merge, while the advisory input
  scanner reports findings without blocking.
- **AC-CI-03 (CR-1/CR-7):** GIVEN `res://addons/gut/` is absent, altered from the
  pinned version, or the plugin is not enabled in `project.godot`, WHEN CI runs,
  THEN the job errors out (treated as a failed gate), not a silent skip.
- **AC-CI-04 (CR-7):** GIVEN the CI workflow, WHEN it executes, THEN the job has a
  hard timeout of `ci_job_timeout_s` (default 600s/10 min) that terminates hung
  runs (e.g. stuck `await` with no signal).
- **AC-CI-05 (CR-7):** GIVEN a test carrying GUT's skip marker (exact syntax verified
  in Q-1 spike), WHEN CI runs, THEN `check_quarantine_references.sh` verifies the
  test has a syntactically valid `#NNN` GitHub issue reference in an adjacent comment;
  missing or malformed references fail the job (BLOCKING).
  Validation that the referenced issue is open, lead sign-off, and milestone SLA
  enforcement are manual QA gate activities, not bash-guard responsibilities.
- **AC-CI-06 (CR-7):** GIVEN the MVP CI workflow, WHEN it runs, THEN it uses
  `chickensoft-games/setup-godot@v2` pinned to a specific semantic version with a
  pinned Godot 4.6 version, caches `.import/` with a version+asset-hash key and
  runs import verification after restore, runs on `ubuntu-latest` only (multi-OS
  deferred to Polish), uses the CI 600s hard timeout as primary hang protection,
  and uploads JUnit XML results from `test_results/gut_results.xml` for PR annotation.

**Thresholds**

- **AC-Thr-01a (T-1a, BLOCKING structural):** GIVEN the real config catalog, WHEN
  `boot_budget_test.gd` runs in CI, THEN it asserts (a) registry-declared config
  count ≥ 1 (non-empty catalog floor), (b) the count of registered config entries
  loaded equals the registry-declared count AND (c) every registered entry passes
  validation with zero structural errors. Drift fails the gate. The asserted
  count equals the registry value (owned by Config #26).
- **AC-Thr-01b (T-1b, advisory nightly):** GIVEN the nightly reference-machine
  job, WHEN `boot_budget_test.gd` runs, THEN it measures Σ(load_ms)+Σ(validate_ms)
  over 5 warm-up runs on the pinned reference runner and reports p90 against
  `boot_budget_reference_ms` (500ms default). This is advisory; it does not
  block PR merges.
- **AC-Thr-02 (T-2, advisory):** GIVEN a suite run exceeding `ci_suite_budget_s`
  (60s at MVP, scaling with test count post-MVP), WHEN CI completes, THEN a
  warning is logged and the run still passes (advisory, non-blocking in MVP).
- **AC-Thr-03 (T-3, advisory):** GIVEN a unit test exceeding `unit_test_warn_ms`
  (50ms), WHEN the run completes with per-test timing (`-glog=2`), THEN that test
  is flagged in the per-test timing report without failing the gate.

**Spike guards**

- **AC-Spk-01 (ADR-0003):** GIVEN `tests/unit/core/abstract_support_test.gd`, WHEN
  CI runs, THEN it asserts the `@abstract func` engine behavior recorded in ADR-0003
  and fails if a future Godot upgrade changes it. (This test is written after the
  ADR-0003 spike is executed and the ADR moves to Accepted.)
- **AC-Spk-02 (CR-6c fixture integrity):** GIVEN a test mutating a `.tres` fixture
  without `duplicate_deep()` or `CACHE_MODE_REPLACE`, WHEN a subsequent test loads
  the same fixture path, THEN the dirty-state detector (paired with AC-Iso-03)
  fails the polluting test.

**Performance budget:** The harness itself has no runtime frame budget (it does not
run in-game). Its budget is the CI job wall-clock (AC-CI-04 hard timeout, T-2
advisory), per-unit-test time (T-3 advisory), and the nightly reference-machine
boot timing (T-1b advisory). Blocking gates (T-1a, T-4) are structural/count-based
and deterministic across machines.

**First thing a QA tester checks:** clone clean, run the documented headless
command, confirm a green suite with >0 tests discovered; run a single-file fast-path
command and confirm it works; then intentionally break one test and confirm CI goes
red; then intentionally add a GUT skip marker without an issue reference and confirm
`check_quarantine_references.sh` fails the job.

## Open Questions

| # | Question | Owner | Target resolution |
|---|----------|-------|-------------------|
| Q-1 | **GUT headless command + exit codes need spike verification.** The canonical invocation form is resolved (`-s res://addons/gut/gut_cmd.gd` pattern + `.gutconfig.json` for maintainability), but the exact CLI flags, exit code semantics (0/1/2), order-selection support (for AC-Iso-02), plugin behavior for headless runs, input buffer flush mechanism (no native flush API assumed; frame advancement + explicit state reset fallback), Windows headless compatibility, empty/filtered output strings, GUT skip mechanism exact syntax, and comprehensive global state reset enumeration (InputMap, AudioServer, PhysicsServer2D, etc.) must be verified against Godot 4.6 + vendored GUT in a ~5-minute engine spike before implementation (on both Linux and Windows). This spike also covers ADR-0003's `@abstract` behavior verification and autoload persistence confirmation. | lead-programmer / godot-specialist | Immediately before #27 implementation (stories blocked on this) |
| Q-2 | **`coding-standards.md` CI command reconciliation.** GUT is the chosen framework (user decision, 2026-07-09), but `.claude/docs/coding-standards.md` CI/CD Rules still reference `godot --headless --script tests/gdunit4_runner.gd` (GdUnit4). This must be updated to the pinned GUT command from `.gutconfig.json` once Q-1 lands. | lead-programmer / user | Immediately after Q-1 spike, before first implementation story |
| Q-3 | **ADR-0001 narrow amendment for additive seam changes.** Per this review's creative-director resolution, ADR-0001 Decision 6 must be amended to narrow its scope: only breaking/signature changes to existing Mock contracts require an ADR amendment; additive observation fields and assertion helpers require only a conformance-test update with normal code review. | lead-programmer | Before first story that adds an additive helper (can be done alongside implementation) |
| Q-4 | **`_test_reset()` addition to ADR-0001/ADR-0002 autoload contracts.** CR-6a requires every autoload with mutable state to expose `_test_reset()`. This is a new interface requirement on ConfigCatalog (ADR-0001) and InputReader (ADR-0002) that must be added to their respective contracts (small additive changes to both ADRs). | lead-programmer | #27 implementation (when adding the reset methods) |
| Q-5 | **T-1b nightly reference-machine selection.** The advisory wall-clock boot-budget measurement needs a pinned reference runner (self-hosted with known hardware, or a cloud instance type pinned in the workflow). Selection is deferred until the CI pipeline is being built. | devops-engineer | #27 implementation (CI workflow authoring) |
| Q-6 | **T-2 / T-3 promotion to blocking.** `ci_suite_budget_s` and `unit_test_warn_ms` are advisory in MVP. Revisit whether either should become blocking once the suite has meaningful size (post first few systems) — explicit promotion criterion: when advisory breaches persist across 10 consecutive main-branch runs, promote to blocking for a milestone. | qa-lead | Post-MVP-foundation |
| Q-7 | **Feel-critical test helper shape.** The exact API for `assert_frame_window()`, `assert_feedback_latency()`, and any additional tagging mechanism beyond the `test_feel_*` naming prefix should be designed when the first feel-critical system (Tank Movement #1 or Armor Counter #4) writes its tests, so the helpers are shaped by real usage rather than speculated. | lead-programmer + gameplay-programmer | When authoring #1 or #4 tests |

### Resolved in this revision

- **Framework choice**: GUT (user decision, 2026-07-09).
- **CI runner action**: `chickensoft-games/setup-godot@v2` (pinned Godot 4.6, cached `.import/`).
- **CI platform scope (MVP)**: Ubuntu Linux only; Win/Mac deferred to Polish.
- **T-1 blocking gate strategy**: Structural/proxy deterministic (config count + validation pass count), wall-clock advisory on nightly reference machine.
- **T-2 (60s MVP, scales) / T-3 (50ms)**: Set.
- **Flaky quarantine mechanism**: `[Skip]` + adjacent `#NNN` issue reference, enforced by `check_quarantine_references.sh`; 1-milestone SLA.
- **Mock vs Fake terminology**: Fakes with optional spy helpers; file prefix retains `mock_` for discoverability; bidirectional conformance test required.

**Immediate follow-up (non-blocking to this GDD but blocking to implementation):**
Run the Q-1 engine spike (GUT headless verification + ADR-0003 `@abstract` behavior + autoload persistence) when #27 implementation begins.
