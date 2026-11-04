extends Node

## Autoloaded background-music player.
##
## Listens to GameDirector.state_changed and cross-fades between the menu and
## battle tracks, so scenes themselves never touch music code and restarting the
## arena (R) keeps the battle track playing without a gap.
##
## Audio routing: plays on a runtime-created "Music" bus (-6 dB under Master),
## leaving headroom for the arena's SFX on Master. The bus is recreated on every
## launch, so no bus-layout .tres needs to be authored or committed.
##
## Tuning knobs (fade/volume) are constants for now; promote to a data-driven
## config once an in-game volume setting exists.

const MENU_TRACK := preload("res://assets/audio/music/bgm_menu.mp3")
const BATTLE_TRACK := preload("res://assets/audio/music/bgm_battle.mp3")

const MUSIC_BUS := &"Music"
const BUS_VOLUME_DB := -6.0
const FADE_SEC := 0.5
## Volume treated as silence during fades (below the practical -0 dB floor).
const FADE_SILENCE_DB := -40.0

var _player: AudioStreamPlayer
var _current: AudioStream = null
var _fade: Tween = null


func _ready() -> void:
	# Music keeps ticking during hit-stops / pause; only GameDirector state
	# changes should switch tracks.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_music_bus()
	_player = AudioStreamPlayer.new()
	_player.bus = String(MUSIC_BUS)
	_player.volume_db = 0.0
	add_child(_player)
	GameDirector.state_changed.connect(_on_game_state_changed)
	play_menu()


## Start (or cross-fade to) the main-menu track.
func play_menu() -> void:
	_crossfade_to(MENU_TRACK)


## Start (or cross-fade to) the battle track.
func play_battle() -> void:
	_crossfade_to(BATTLE_TRACK)


## Fade the current track out to silence.
func stop() -> void:
	_current = null
	_start_fade(FADE_SILENCE_DB, FADE_SEC, _player.stop)


func _exit_tree() -> void:
	# Stop playback and drop the runtime bus so the MP3 resource is released
	# cleanly at shutdown (avoids a "resource still in use" exit leak).
	if _fade != null and _fade.is_valid():
		_fade.kill()
	if _player != null:
		_player.stop()
		_player.stream = null
		_player.free()
	var idx: int = AudioServer.get_bus_index(String(MUSIC_BUS))
	if idx > 0:
		AudioServer.remove_bus(idx)


func _on_game_state_changed(state: int) -> void:
	match state:
		GameDirector.GameState.PLAYING:
			play_battle()
		GameDirector.GameState.MENU:
			play_menu()


func _crossfade_to(stream: AudioStream) -> void:
	# Same track already live (e.g. arena restart) — leave it playing.
	if stream == _current:
		return
	_current = stream
	if not _player.playing:
		_player.stream = stream
		_player.volume_db = FADE_SILENCE_DB
		_player.play()
		_start_fade(0.0, FADE_SEC)
		return
	# Fade out, swap at the bottom, then fade the new track in.
	_start_fade(FADE_SILENCE_DB, FADE_SEC, func() -> void:
		_player.stream = stream
		_player.play()
		_start_fade(0.0, FADE_SEC))


func _start_fade(target_db: float, duration: float, on_finished: Callable = Callable()) -> void:
	if _fade != null and _fade.is_valid():
		_fade.kill()
	_fade = create_tween()
	_fade.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_fade.tween_property(_player, "volume_db", target_db, duration)
	if on_finished.is_valid():
		_fade.tween_callback(on_finished)


func _ensure_music_bus() -> void:
	if AudioServer.get_bus_index(String(MUSIC_BUS)) != -1:
		return
	AudioServer.add_bus()
	var idx: int = AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, String(MUSIC_BUS))
	AudioServer.set_bus_volume_db(idx, BUS_VOLUME_DB)
	# New buses send to Master by default; set it explicitly for clarity.
	AudioServer.set_bus_send(idx, "Master")
