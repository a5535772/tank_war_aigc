extends Node

## Runtime audio-bus owner and the single volume/mute API (dev audio panel,
## F2; a future in-game settings menu drives the same methods).
##
## Two buses are created on every launch under Master, so no bus-layout .tres
## has to be authored or committed:
##   Master
##   +-- Music  (-6 dB headroom; MusicManager plays here)
##   +-- SFX    ( 0 dB; every arena one-shot / loop player plays here)
##
## Scope: presentation only. Gameplay never reads volume or mute state.
## Values are session-only for now; persistence lands with the settings menu.
##
## NOTE: autoloads cannot declare `class_name` (it would hide the singleton),
## so callers reach this through the `AudioRack` autoload identifier.

const MUSIC_BUS := &"Music"
const SFX_BUS := &"SFX"

## Music bus sits 6 dB under Master so SFX stay punchy on top of the BGM.
## The slider adds gain ON TOP of this baseline, so 100 % keeps the validated
## mix instead of jumping the BGM by 6 dB.
const MUSIC_BUS_VOLUME_DB := -6.0
## Per-bus baseline gain; the 0..1 volume slider is added on top.
const BASE_VOLUME_DB := {
	MUSIC_BUS: MUSIC_BUS_VOLUME_DB,
	SFX_BUS: 0.0,
}
## Linear volume floor: linear_to_db(0.0) is -inf, which some mixer paths
## reject; -80 dB is effectively silence.
const MIN_LINEAR := 0.0001

## Default slider levels (linear 0..1). BGM opens at 50 % (playtest 2026-11-30:
## the menu/battle tracks read too loud against SFX at 100 %); SFX stays full.
const DEFAULT_BGM_VOLUME := 0.5
const DEFAULT_SFX_VOLUME := 1.0
const DEFAULT_MUTED := false

var _bgm_volume: float = DEFAULT_BGM_VOLUME
var _sfx_volume: float = DEFAULT_SFX_VOLUME
var _bgm_muted: bool = DEFAULT_MUTED
var _sfx_muted: bool = DEFAULT_MUTED
## Transient music duck (dB, negative). Orthogonal to [_bgm_volume]: it adds on
## top of the user level and returns to 0 when the duck window ends.
var _duck_db: float = 0.0
## Monotonic token so an earlier duck's timer never cancels a newer overlap.
var _duck_generation: int = 0


func _ready() -> void:
	# Buses may already exist when a scene is re-instantiated inside one run
	# (e.g. arena restart); never duplicate them.
	_ensure_bus(MUSIC_BUS, MUSIC_BUS_VOLUME_DB)
	_ensure_bus(SFX_BUS, 0.0)
	_apply_bus(MUSIC_BUS, _bgm_volume, _bgm_muted)
	_apply_bus(SFX_BUS, _sfx_volume, _sfx_muted)


func _exit_tree() -> void:
	# Remove the runtime buses last. MusicManager frees its own player first
	# (autoloads shut down in reverse registration order and AudioRack is
	# registered before it), so the MP3 resource can be released cleanly.
	_remove_bus(SFX_BUS)
	_remove_bus(MUSIC_BUS)


# ---------------------------------------------------------------------------
# Public API — the surface the F2 panel and the future settings menu share.

## BGM linear volume in 0..1 (0 = silent, 1 = full bus volume).
func set_bgm_volume(linear: float) -> void:
	_bgm_volume = clampf(linear, 0.0, 1.0)
	_apply_bus(MUSIC_BUS, _bgm_volume, _bgm_muted)


func get_bgm_volume() -> float:
	return _bgm_volume


## SFX linear volume in 0..1 (0 = silent, 1 = full bus volume).
func set_sfx_volume(linear: float) -> void:
	_sfx_volume = clampf(linear, 0.0, 1.0)
	_apply_bus(SFX_BUS, _sfx_volume, _sfx_muted)


func get_sfx_volume() -> float:
	return _sfx_volume


## Mute keeps the volume value, so unmuting restores the previous level.
func set_bgm_muted(muted: bool) -> void:
	_bgm_muted = muted
	_apply_bus(MUSIC_BUS, _bgm_volume, _bgm_muted)


func is_bgm_muted() -> bool:
	return _bgm_muted


func set_sfx_muted(muted: bool) -> void:
	_sfx_muted = muted
	_apply_bus(SFX_BUS, _sfx_volume, _sfx_muted)


func is_sfx_muted() -> bool:
	return _sfx_muted


## Temporarily duck the Music bus by [cut_db] (negative, e.g. -6) for
## [duration_sec], then restore it. Overlapping ducks keep the deepest cut and
## hold until the latest window ends. The user BGM level is never overwritten.
func duck_music(cut_db: float, duration_sec: float) -> void:
	if cut_db >= 0.0 or duration_sec <= 0.0:
		return
	_duck_db = minf(_duck_db, cut_db)
	_apply_bus(MUSIC_BUS, _bgm_volume, _bgm_muted)
	_duck_generation += 1
	var gen := _duck_generation
	get_tree().create_timer(duration_sec).timeout.connect(func() -> void:
		if gen == _duck_generation:
			_duck_db = 0.0
			_apply_bus(MUSIC_BUS, _bgm_volume, _bgm_muted)
	)


# ---------------------------------------------------------------------------
# Internals

func _ensure_bus(bus_name: StringName, volume_db: float) -> void:
	if AudioServer.get_bus_index(String(bus_name)) != -1:
		return
	AudioServer.add_bus()
	var idx: int = AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, String(bus_name))
	AudioServer.set_bus_volume_db(idx, volume_db)
	# New buses send to Master by default; set it explicitly for clarity.
	AudioServer.set_bus_send(idx, "Master")


func _remove_bus(bus_name: StringName) -> void:
	var idx: int = AudioServer.get_bus_index(String(bus_name))
	# Bus 0 is Master and must never be removed.
	if idx > 0:
		AudioServer.remove_bus(idx)


func _apply_bus(bus_name: StringName, linear: float, muted: bool) -> void:
	var idx: int = AudioServer.get_bus_index(String(bus_name))
	if idx == -1:
		return
	AudioServer.set_bus_mute(idx, muted)
	var base_db: float = float(BASE_VOLUME_DB.get(bus_name, 0.0))
	var db: float = base_db + linear_to_db(maxf(linear, MIN_LINEAR))
	# The transient duck rides only the Music bus, on top of the user level.
	if bus_name == MUSIC_BUS:
		db += _duck_db
	AudioServer.set_bus_volume_db(idx, db)


## Test seam: restore the panel's opening state (isolated_gut_test.gd).
func _test_reset() -> void:
	_bgm_volume = DEFAULT_BGM_VOLUME
	_sfx_volume = DEFAULT_SFX_VOLUME
	_bgm_muted = DEFAULT_MUTED
	_sfx_muted = DEFAULT_MUTED
	_duck_db = 0.0
	_duck_generation += 1  # invalidate any pending duck timer
	_apply_bus(MUSIC_BUS, _bgm_volume, _bgm_muted)
	_apply_bus(SFX_BUS, _sfx_volume, _sfx_muted)
