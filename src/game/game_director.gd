extends Node

## Top-level game flow director (autoload) — owns the coarse game state, the
## run-level progression, and scene transitions.
##
## State machine:
##   MENU    -> start_game()       -> PLAYING (arena loaded at level 0)
##   PLAYING -> return_to_menu()   -> MENU
##   PLAYING -> restart_arena()    -> PLAYING (same level reloaded)
##   PLAYING -> level cleared      -> advance_to_next_level() (next level
##                                    reloaded; on the final level the Arena
##                                    shows the chapter-complete result)
##
## Win/lose WITHIN a level are owned by the Arena (overlay + restart/menu). The
## director only tracks which level index the run is on and performs the scene
## reload between levels. It also guarantees Engine.time_scale is restored on any
## transition so a hit stop (time_scale = 0/0.8) can never freeze the next scene.
##
## The level index rules live in [RunProgression] (pure, unit-tested); this node
## wraps them with scene transitions. The freshly loaded Arena reads
## [get_current_level] in _ready to know which [LevelDefinition] to play.

enum GameState { MENU, PLAYING }

signal state_changed(state: int)
## Emitted when the run advances to a new level (before the scene reloads), so
## listeners (HUD/audio) can react if needed.
signal level_changed(level_index: int, level: LevelDefinition)

const MENU_SCENE := "res://src/scenes/main_menu/main_menu.tscn"
const ARENA_SCENE := "res://src/scenes/arena/arena.tscn"
## The ordered level list for one MVP run (M1).
const CAMPAIGN := preload("res://config/levels/campaign_ch1.tres")

var state: int = GameState.MENU

var _progression: RunProgression = RunProgression.new()
var _bench: TestBenchDefinition = null


func _ready() -> void:
	# The director must keep ticking even while a hit-stop has frozen physics
	# (Engine.time_scale = 0), so menu/restart input stays responsive.
	process_mode = Node.PROCESS_MODE_ALWAYS


## Leave the main menu and begin a fresh run at the first level.
func start_game() -> void:
	if state == GameState.PLAYING:
		return
	_bench = null
	_progression.start(CAMPAIGN)
	state = GameState.PLAYING
	state_changed.emit(state)
	get_tree().change_scene_to_file(ARENA_SCENE)


## Reload the arena scene for a fresh attempt at the CURRENT level (R on the
## win/lose screen). Does not advance the level index.
func restart_arena() -> void:
	Feel.reset_time()
	get_tree().reload_current_scene()


## Called by the Arena when the current level is cleared. Advances the run and
## reloads the arena into the next level. On the final level this is a no-op —
## the Arena shows the chapter-complete result instead of advancing.
func advance_to_next_level() -> void:
	if state != GameState.PLAYING:
		return
	if not _progression.can_advance():
		return
	_progression.advance()
	var level := _progression.get_current_level()
	level_changed.emit(_progression.get_current_index(), level)
	Feel.reset_time()
	get_tree().reload_current_scene()


## Return to the main menu, abandoning the current run.
func return_to_menu() -> void:
	state = GameState.MENU
	state_changed.emit(state)
	Feel.reset_time()
	# Release the arena's captured mouse so the menu cursor is usable.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file(MENU_SCENE)


## The level the freshly loaded Arena should play (null on a failed start / at
## menu). The Arena reads this once in _ready.
func get_current_level() -> LevelDefinition:
	return _progression.get_current_level()


## 0-based index of the level currently being played (-1 before a run starts).
func get_current_level_index() -> int:
	return _progression.get_current_index()


## Total levels in the active campaign.
func get_total_levels() -> int:
	return _progression.get_total_levels()


## True when the current level is the last one in the campaign (the Arena shows
## chapter-complete instead of advancing).
func is_current_level_final() -> bool:
	return _progression.is_final_level()


## True while a test bench is loaded instead of a campaign level.
func is_bench_mode() -> bool:
	return _bench != null


## The bench currently loaded (null in campaign mode).
func get_current_bench() -> TestBenchDefinition:
	return _bench


## Select a bench and enter PLAYING without touching the campaign progression.
## Split from start_test_bench so tests can select without a scene change.
func select_bench(bench: TestBenchDefinition) -> void:
	_bench = bench
	state = GameState.PLAYING
	state_changed.emit(state)


## Load the arena for [bench]. Campaign indexing is untouched, so returning to
## the menu or restarting never corrupts a real run.
func start_test_bench(bench: TestBenchDefinition) -> void:
	select_bench(bench)
	Feel.reset_time()
	get_tree().change_scene_to_file(ARENA_SCENE)


## Test seam (TR-test-004): force or clear bench mode without a scene change.
func test_set_bench(bench: TestBenchDefinition) -> void:
	_bench = bench
