extends Node

## Top-level game flow director (autoload) — owns the coarse game state and
## scene transitions for the minimal playable level.
##
## State machine:
##   MENU    -> start_game()      -> PLAYING (arena loaded)
##   PLAYING -> return_to_menu()  -> MENU
##   PLAYING -> restart_arena()   -> PLAYING (current scene reloaded)
##
## Win/lose WITHIN a run are owned by the Arena (it shows the overlay and
## offers restart/menu); the director only cares which top-level scene is live.
## It also guarantees Engine.time_scale is restored on any transition so a hit
## stop (time_scale = 0/0.8) can never freeze the next scene.

enum GameState { MENU, PLAYING }

signal state_changed(state: int)

const MENU_SCENE := "res://src/scenes/main_menu/main_menu.tscn"
const ARENA_SCENE := "res://src/scenes/arena/arena.tscn"

var state: int = GameState.MENU


func _ready() -> void:
	# The director must keep ticking even while a hit-stop has frozen physics
	# (Engine.time_scale = 0), so menu/restart input stays responsive.
	process_mode = Node.PROCESS_MODE_ALWAYS


## Leave the main menu and begin a fresh run in the arena.
func start_game() -> void:
	if state == GameState.PLAYING:
		return
	state = GameState.PLAYING
	state_changed.emit(state)
	get_tree().change_scene_to_file(ARENA_SCENE)


## Reload the arena scene for a fresh attempt (same as R on the win/lose screen).
func restart_arena() -> void:
	Engine.time_scale = 1.0
	get_tree().reload_current_scene()


## Return to the main menu from a run.
func return_to_menu() -> void:
	state = GameState.MENU
	state_changed.emit(state)
	Engine.time_scale = 1.0
	# Release the arena's captured mouse so the menu cursor is usable.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file(MENU_SCENE)
