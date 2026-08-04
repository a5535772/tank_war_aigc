extends GutTest

## Framework smoke test - proves the GUT harness is vendored, loadable, and runs.
##
## This is the project's first test (Test Infrastructure GDD #27, Q-1 spike).
## It intentionally does NOT test gameplay - there is no production code yet.
## Its job is to confirm the green path end-to-end:
##   godot --headless --path . -s res://addons/gut/gut_cmdln.gd
## finds tests/unit/**, executes this script, and exits 0 on all pass.
##
## CR-6a NOTE: coding-standards require every *_test.gd to extend IsolatedGutTest
## (the project's reset-aware base in tests/mocks/, owned by ADR-0001 D7 / Test
## Infra #27). That base class does not exist yet. This framework-proof test is
## the SOLE permitted exception and extends GutTest directly. Once IsolatedGutTest
## lands, migrate this (and every later test) to extend it - the CI grep guard
## check_isolated_gut_test_extends.sh will then enforce CR-6a.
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
