extends "res://tests/mocks/isolated_gut_test.gd"

## Framework smoke test - proves the GUT harness is vendored, loadable, and runs.
##
## This is the project's first test (Test Infrastructure GDD #27, Q-1 spike).
## It intentionally does NOT test gameplay - its job is to confirm the green
## path end-to-end:
##   godot --headless --path . -s res://addons/gut/gut_cmdln.gd
## finds tests/unit/**, executes this script, and exits 0 on all pass.
##
## It extends IsolatedGutTest like every other *_test.gd (CR-6a); the base
## class landed with phase 0 of the src/ rewrite.
##
## Naming: [system]_[feature]_test.gd / test_[scenario]_[expected] (coding-standards).

func test_gut_executes_assertions():
	# Arrange/Act/Assert - the minimal green path a real test follows.
	assert_true(true, "GUT must execute this assertion to prove the harness runs")

func test_gut_numeric_comparison_works():
	# Confirms GUT's comparator is wired (not just pass_test stubbing).
	assert_eq(2 + 2, 4, "equality assertion must compare values correctly")

func test_gut_string_comparison_works():
	# A second real assertion path guards against a comparator regression.
	assert_ne("alpha", "beta", "inequality assertion must distinguish strings")
