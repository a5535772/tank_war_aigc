extends Node

## Autoloaded background-music player.
##
## Listens to GameDirector.state_changed and cross-fades between the menu and
## battle tracks, so scenes themselves never touch music code and restarting the
## arena (R) keeps the battle track playing without a gap.
##
## Audio routing: plays on the runtime "Music" bus owned by `AudioRack`
## (-6 dB under Master), leaving headroom for the arena's SFX on the SFX bus.
## Volume and mute live in AudioRack (F2 panel / future settings menu); this
## node only decides WHAT plays and cross-fades it.
##
## Tuning knobs (fade/volume) are constants for now; promote to a data-driven
## config once an in-game volume setting exists.

const MENU_TRACK := preload("res://assets/audio/music/bgm_menu.mp3")
const BATTLE_TRACK := preload("res://assets/audio/music/bgm_battle.mp3")

const FADE_SEC := 0.5
## Volume treated as silence during fades (below the practical -0 dB floor).
const FADE_SILENCE_DB := -40.0

## Time the audio mixer needs to drop a stopped MP3 playback before the process
## may exit (buglist/done/audio/01). Measured minification probe: 50 ms still leaked
## the AudioStreamMP3 + AudioStreamPlaybackMP3; 100 ms was clean, 200 ms clean
## on repeat runs. Quitting earlier leaves `ObjectDB instances leaked at exit`
## because the mixer thread never gets a frame to release the playback.
const SHUTDOWN_RELEASE_SEC := 0.2

var _player: AudioStreamPlayer
var _current: AudioStream = null
var _fade: Tween = null
## True once the close request handed teardown to us (quit is deferred).
var _shutting_down := false


func _ready() -> void:
	# Music keeps ticking during hit-stops / pause; only GameDirector state
	# changes should switch tracks.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_player = AudioStreamPlayer.new()
	_player.bus = String(AudioRack.MUSIC_BUS)
	_player.volume_db = 0.0
	add_child(_player)
	# Own the window-close quit so the process cannot exit before the mixer
	# released the MP3 (buglist/done/audio/01). auto_accept_quit would otherwise kill
	# the tree in the same frame we stop the player.
	get_tree().auto_accept_quit = false
	get_tree().root.close_requested.connect(_on_close_requested)
	GameDirector.state_changed.connect(_on_game_state_changed)
	if _can_play_audio():
		play_menu()


## Headless runs (GUT, CI, dedicated) have no audible output. Starting an MP3
## there leaves an `AudioStreamPlaybackMP3` alive at exit with no mixer frames
## left to release it — the "ObjectDB instances leaked at exit" / "resources
## still in use" warning that polluted every headless test run.
func _can_play_audio() -> bool:
	return DisplayServer.get_name() != "headless"


## True while a track is actually playing. False in headless runs by design.
func is_playing() -> bool:
	return _player != null and _player.playing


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
	# Last-resort teardown for quits that bypass close_requested (tests, an
	# in-engine quit()): stop and release the stream. The mixer may still leak
	# here because no frames remain after _exit_tree (buglist/done/audio/01); the
	# window-close path above is the one that quits cleanly.
	if _shutting_down:
		return
	_stop_and_release()


## Window-close handler (buglist/done/audio/01). Stop the track, give the mixer
## SHUTDOWN_RELEASE_SEC of live frames to release the MP3 playback, then quit.
##
## close_requested arrives from the engine-side DisplayServer event, so it cannot
## be synthesized headlessly — this path is verified in the real window and
## covered by the constant's probe measurement, not by an automated test.
func _on_close_requested() -> void:
	if _shutting_down:
		return
	_shutting_down = true
	_stop_and_release()
	# create_timer counts wall-clock time and keeps ticking during the shutdown
	# state; two bare process_frame awaits were measured too short (felt as
	# ~ms) and still leaked.
	await get_tree().create_timer(SHUTDOWN_RELEASE_SEC).timeout
	get_tree().quit()


func _stop_and_release() -> void:
	if _fade != null and _fade.is_valid():
		_fade.kill()
	if _player != null:
		_player.stop()
		_player.stream = null
		_player.free()


func _on_game_state_changed(state: int) -> void:
	match state:
		GameDirector.GameState.PLAYING:
			play_battle()
		GameDirector.GameState.MENU:
			play_menu()


func _crossfade_to(stream: AudioStream) -> void:
	if not _can_play_audio():
		return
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
