# Test Infrastructure

**Engine**: Godot 4.6 (pinned 2026-02-12; spike-verified 4.6.3-stable)
**Test Framework**: GUT (Godot Unit Testing) - vendored at `res://addons/gut/`
**CI**: `.github/workflows/tests.yml`
**Setup date**: 2026-08-03
**Source of truth**: `design/gdd/test-infrastructure.md` (#27, Approved) + `.claude/docs/coding-standards.md`

> **Framework decision (locked):** GUT, NOT GdUnit4. Per Test Infrastructure GDD #27 CR-1
> and `.claude/docs/coding-standards.md` CI/CD Rules. GUT is vendored into
> `res://addons/gut/` and committed to the repo (not fetched at runtime).

## Directory Layout

```
tests/
  unit/           # Logic stories - pure formulas, state machines, NO scene tree,
                  #   NO Input singleton, NO _physics_process, NO file I/O (CR-2)
  integration/    # Integration stories - multi-system, real ConfigCatalog,
                  #   isolated scenes, parse_input_event + flush, _physics_process (CR-2)
  mocks/          # Shared Mock/Fake seam library (CR-4) - MockConfigProvider,
                  #   MockInputProxy, MockBootHandler, etc. (interfaces locked by
                  #   ADR-0001 D6 / ADR-0002)
  fixtures/       # Shared test data: .tres/.csv fixtures, positive/negative CI-grep controls
    ci/           #   CI grep guard control fixtures (CR-5/CR-8)
  smoke/          # Critical path test list for /smoke-check gate
  evidence/       # Screenshot logs and manual test sign-off records (Visual/Feel/UI)
```

**Classification boundary rule (CR-2):** A test belongs in `integration/` if it
(a) instantiates a scene that adds nodes to the tree, (b) touches the real `Input`
singleton, (c) needs `_physics_process` ticks, or (d) loads real config from disk.
When in doubt, start in `unit/` and move to `integration/` if mocking proves impossible.

## Installing GUT (one-time manual step)

GUT must be vendored before tests or CI can run. This is a manual step (requires
the Godot editor or a download); it is NOT automated by `/test-setup`.

1. Download GUT for Godot 4.x from https://github.com/bitwes/Gut
2. Copy the `addons/gut/` folder into the project root so it lands at `res://addons/gut/`
3. Enable the plugin: Project -> Project Settings -> Plugins -> GUT ✓
   (this writes `[editor_plugins] enabled=PackedStringArray("res://addons/gut/plugin.cfg")`
   to `project.godot`)
4. Commit `addons/gut/` and the updated `project.godot` to the repo (GUT is vendored,
   not fetched at runtime - per GDD CR-1)
5. Verify: `res://addons/gut/gut_cmd.gd` exists

> **Q-1 spike pending (TR-test-001):** The exact GUT headless CLI flags, exit-code
> semantics (0/1/2), order-randomization support, plugin auto-enable behavior, and
> Windows headless compatibility must be verified in a ~5-minute engine spike before
> Test Infrastructure implementation stories begin. Until then, `.gutconfig.json`
> contains only stable directory config; advanced flags are deferred.

## Running Tests

### Headless (CI + local fast-path)

```bash
# Canonical command (per coding-standards.md + GDD CR-1):
godot --headless --path . -s res://addons/gut/gut_cmd.gd
```

The exit-code wrapper script (to be implemented with Test Infrastructure #27)
parses GUT output to distinguish Empty vs FilteredEmpty states and standardizes
exit codes per GDD States-and-Transitions (T-4).

### Local fast-path commands (CR-6f, documented once Q-1 verifies exact flags)

- Single-file: run only tests in one specified file
- Single-test: run only one named test method
- Unit only: run only `tests/unit/**`
- Integration only: run only `tests/integration/**`

(Exact GUT CLI flags for these are pinned after the Q-1 spike.)

## Test Naming (coding-standards.md)

- **Files**: `[system]_[feature]_test.gd`
- **Functions**: `test_[scenario]_[expected]`
- **Base class**: Every `*_test.gd` file MUST `extends IsolatedGutTest` (NOT `GutTest`
  directly) - enforced by `tools/ci/check_isolated_gut_test_extends.sh` (CR-6a)
- **Example**: `combat_damage_test.gd` -> `test_base_attack_returns_expected_damage()`

## Story Type -> Test Evidence (coding-standards.md)

| Story Type | Required Evidence | Location | Gate |
|---|---|---|---|
| Logic (formulas, AI, state machines) | Automated unit test - must pass | `tests/unit/[system]/` | BLOCKING |
| Integration (multi-system) | Integration test OR playtest | `tests/integration/[system]/` | BLOCKING |
| Visual/Feel (animation, VFX) | Screenshot + lead sign-off | `tests/evidence/` | ADVISORY |
| UI (menus, HUD) | Manual walkthrough OR interaction test | `tests/evidence/` | ADVISORY |
| Config/Data (balance) | Smoke check pass | `production/qa/smoke-*.md` | ADVISORY |

## Automated Test Rules (coding-standards.md)

- **Determinism**: No wall-clock assertions in unit tests; time from injected clocks
  (`set_mock_clock` / fixture clock). All RNG seeded explicitly per test.
- **Isolation**: Each test sets up and tears down its own state; `IsolatedGutTest`
  calls `_test_reset()` on all autoloads in `before_each` (CR-6a).
- **No hardcoded data**: Test fixtures use constant files or factory functions
  (exception: boundary-value tests where the exact number IS the point - CR-6e).
- **Independence**: Unit tests do not call external APIs, DBs, or file I/O - use DI.

## CI (CR-7)

Tests run automatically on every push to `main` and on every pull request via
`.github/workflows/tests.yml`. CI uses `chickensoft-games/setup-godot@v2` with a
pinned Godot 4.6 version on `ubuntu-latest` (MVP; multi-OS deferred to Polish).
A red suite blocks merge. Hard timeout: 10 minutes (600s).

**CI grep guards (CR-8)** - blocking static checks that run alongside the GUT suite.
These scripts live under `tools/ci/` and are implemented with Test Infrastructure #27:
- `check_no_test_imports_in_src.sh` (ADR-0001) - no `tests/**` refs in `src/**`
- `check_isolated_gut_test_extends.sh` (CR-6a) - all `*_test.gd` extend `IsolatedGutTest`
- `check_unit_tier_boundaries.sh` (CR-6) - unit tests stay pure
- `check_quarantine_references.sh` (CR-7) - quarantined tests cite a `#NNN` issue

> The CI workflow (`.github/workflows/tests.yml`) currently runs only the GUT suite.
> Grep-guard steps are included as commented TODOs, enabled when `tools/ci/` scripts
> land with Test Infrastructure implementation.

## What NOT to Automate (coding-standards.md)

- Visual fidelity (shader output, VFX appearance, animation curves)
- "Feel" qualities (input responsiveness, perceived weight, timing)
- Platform-specific rendering (test on target hardware, not headlessly)
- Full gameplay sessions (covered by playtesting, not automation)
