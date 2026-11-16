extends "res://tests/mocks/isolated_gut_test.gd"

## TestBenchDefinition + BenchManifest unit tests (BENCH-01).
##
## Covers validate() on default / filled / invalid-health definitions, and that
## every entry in the shipped bench manifest loads as a TestBenchDefinition.

const BENCH_MANIFEST_PATH := "res://config/levels/benches/bench_manifest.tres"


func _filled_bench() -> TestBenchDefinition:
	var bench := TestBenchDefinition.new()
	bench.bench_id = "unit_bench"
	bench.display_name = "Unit Bench"
	bench.dummy_health = 50
	return bench


func test_default_definition_reports_two_errors() -> void:
	var errors := TestBenchDefinition.new().validate()
	assert_eq(errors.size(), 2,
		"default bench must fail on empty bench_id and empty display_name")


func test_filled_definition_is_valid() -> void:
	assert_eq(_filled_bench().validate().size(), 0,
		"a fully authored bench must validate cleanly")


func test_zero_health_adds_an_error() -> void:
	var bench := _filled_bench()
	bench.dummy_health = 0
	assert_eq(bench.validate().size(), 1, "dummy_health = 0 must be rejected")


func test_manifest_entries_load_as_bench_definitions() -> void:
	var manifest := load(BENCH_MANIFEST_PATH) as BenchManifest
	assert_not_null(manifest, "bench manifest must load as BenchManifest")
	if manifest == null:
		return
	assert_gt(manifest.entries.size(), 0, "manifest must register at least one bench")
	for entry in manifest.entries:
		var bench := load(entry.path) as TestBenchDefinition
		assert_not_null(bench, "entry '%s' must load as TestBenchDefinition" % entry.key)
		if bench != null:
			assert_eq(bench.validate().size(), 0,
				"shipped bench '%s' must validate cleanly" % entry.key)
