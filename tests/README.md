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

## Installing GUT (DONE 2026-08-03)

GUT **9.6.1** is vendored at `res://addons/gut/` and committed to the repo
(per GDD CR-1, not fetched at runtime). The plugin is enabled in `project.godot`
(`[editor_plugins] enabled=PackedStringArray("res://addons/gut/plugin.cfg")`).
After a fresh clone, run `godot --headless --import` once so Godot registers
GUT's `class_name`s (GutTest, GutMain, etc.) - otherwise the CLI errors
"Some GUT class_names have not been imported."

To re-vendor/upgrade later:
1. Download GUT for Godot 4.x from https://github.com/bitwes/Gut
2. Replace the `addons/gut/` folder
3. `godot --headless --import` to re-register class_names
4. Verify: `res://addons/gut/gut_cmdln.gd` exists (note the `ln` - see Q-1)

> **Q-1 spike DONE (TR-test-001), 2026-08-03 on GUT 9.6.1 / Godot 4.6.3-stable:**
> - **CLI entry is `gut_cmdln.gd`, NOT `gut_cmd.gd`** (the latter does not exist
>   in GUT 9.x; older docs referenced the 7.x name).
> - **Naming convention**: GUT default matches `test_*.gd`; this project uses
>   `[system]_[feature]_test.gd`, so `.gutconfig.json` sets `prefix=""` and
>   `suffix="_test.gd"`.
> - **Config is auto-loaded**: `res://.gutconfig.json` is read by default; no
>   need to pass `-gdir`/`-gprefix`/`-gsuffix` on the canonical command.
> - **Exit codes (GUT 9.6.1)**: 0 = all pass OR empty suite ("Nothing was run");
>   1 = one or more tests failed. The Empty-vs-real-pass distinction (GDD T-4)
>   must be made by parsing output or the future exit-code wrapper, not the
>   exit code alone.
> - **`should_exit`/`should_exit_on_success`**: set in `.gutconfig.json` so the
>   headless run terminates without a window.
> - **Windows headless**: works with the console binary; ObjectDB leak warnings
>   at editor teardown are harmless.
> - NOT yet pinned: order randomization, JUnit XML output, per-test timeout
>   (GUT has no native per-test timeout - CI's 600s job timeout is the backstop
>   per CR-7).

## Running Tests

### Headless (CI + local fast-path)

```bash
# Canonical command (per coding-standards.md + GDD CR-1, Q-1 verified 2026-08-03):
godot --headless --path . -s res://addons/gut/gut_cmdln.gd
```

Reads `.gutconfig.json` (dirs = tests/unit + tests/integration, suffix =
`_test.gd`, include_subdirs, should_exit). On a fresh checkout run
`godot --headless --import` first. The first passing example test is
`tests/unit/framework_smoke_test.gd` (proves the harness).

The exit-code wrapper script (to be implemented with Test Infrastructure #27)
parses GUT output to distinguish Empty vs FilteredEmpty states and standardizes
exit codes per GDD States-and-Transitions (T-4), since GUT 9.6.1 exits 0 for
both all-pass and empty.

### Local fast-path commands (CR-6f, Q-1 verified)

```bash
# Single file:
godot --headless --path . -s res://addons/gut/gut_cmdln.gd -gtest=res://tests/unit/framework_smoke_test.gd

# Single test method by substring:
godot --headless --path . -s res://addons/gut/gut_cmdln.gd -gunit_test_name=test_gut_executes_assertions

# Unit only (override dirs; note: -gdir replaces, does not append):
godot --headless --path . -s res://addons/gut/gut_cmdln.gd -gdir=res://tests/unit

# Integration only:
godot --headless --path . -s res://addons/gut/gut_cmdln.gd -gdir=res://tests/integration
```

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
