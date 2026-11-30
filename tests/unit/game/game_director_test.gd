extends "res://tests/mocks/isolated_gut_test.gd"

## GameDirector bench-mode unit tests (BENCH-01).
##
## Only the scene-change-free seams are exercised (select_bench /
## test_set_bench). GameDirector is a stateful autoload without a _test_reset
## seam, so each test saves and restores its coarse state itself.

var _saved_state: int = 0


func before_each() -> void:
	super()
	_saved_state = GameDirector.state


func after_each() -> void:
	GameDirector.test_set_bench(null)
	GameDirector.state = _saved_state
	super()


func _bench() -> TestBenchDefinition:
	var bench := TestBenchDefinition.new()
	bench.bench_id = "unit_bench"
	bench.display_name = "Unit Bench"
	return bench


func test_select_bench_enters_bench_mode_without_touching_campaign_index() -> void:
	var index_before := GameDirector.get_current_level_index()
	var bench := _bench()
	GameDirector.select_bench(bench)
	assert_true(GameDirector.is_bench_mode(), "select_bench must enter bench mode")
	assert_eq(GameDirector.get_current_bench(), bench, "the selected bench must be exposed")
	assert_eq(GameDirector.state, GameDirector.GameState.PLAYING, "select_bench must enter PLAYING")
	assert_eq(GameDirector.get_current_level_index(), index_before,
		"bench mode must not alter the campaign level index")


func test_test_set_bench_null_leaves_bench_mode() -> void:
	GameDirector.test_set_bench(_bench())
	assert_true(GameDirector.is_bench_mode(), "sanity: bench mode forced on")
	GameDirector.test_set_bench(null)
	assert_false(GameDirector.is_bench_mode(), "test_set_bench(null) must leave bench mode")
	assert_null(GameDirector.get_current_bench(), "no bench must be exposed after clearing")
