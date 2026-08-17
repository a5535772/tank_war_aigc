class_name WaveManager
extends Node

## Wave scheduler for the arena (vertical slice).
##
## Owns wave progression and per-wave spawn timing, but NOT the actual
## instantiation of enemies — that stays in the Arena (which knows about
## scenes, parents, markers). The Arena subscribes to [spawn_requested]
## and creates the right enemy type.
##
## Lifecycle:
##   1. Arena calls [setup] with the wave list and spawn positions.
##   2. Arena calls [start]. The manager waits [pre_wave_delay] of wave 0,
##      then emits [wave_started] and begins spawning.
##   3. Each spawn is emitted as [spawn_requested] after [spawn_delay] gaps.
##   4. When all enemies of the current wave are dead (Arena calls
##      [notify_enemy_killed]), the manager advances to the next wave.
##   5. After the last wave is cleared, [all_waves_completed] fires.
##
## The Arena's win condition is: "all waves have been fully spawned AND no
## enemies remain on the field." [is_all_waves_spawned] is the first half;
## the Arena tracks the second via its own _enemies_remaining counter.

enum State { IDLE, PRE_WAVE, WAVE_ACTIVE, BETWEEN_WAVES, ALL_DONE }

signal wave_started(wave_index: int, total_waves: int)
signal wave_completed(wave_index: int)
signal all_waves_completed()
## Asks the Arena to instantiate one enemy. [enemy_type] is &"turret" or
## &"tank"; the Arena owns scene instantiation / wiring.
signal spawn_requested(enemy_type: StringName, position: Vector2)

var _waves: Array[WaveDefinition] = []
var _spawn_points: Array[Vector2] = []
var _state: int = State.IDLE

var _current_wave: int = -1
var _pending_spawns: Array[StringName] = []
var _spawn_timer: float = 0.0
var _pre_wave_timer: float = 0.0

## Number of enemies spawned by the current wave and still expected to be
## killed before the wave completes.
var _alive_in_wave: int = 0


# ---------------------------------------------------------------------------
# Public API

## Configure the wave set and spawn positions. Call before [start].
func setup(waves: Array[WaveDefinition], spawn_points: Array[Vector2]) -> void:
	_waves = waves
	_spawn_points = spawn_points
	_state = State.IDLE
	_current_wave = -1
	_pending_spawns.clear()
	_alive_in_wave = 0


## Begin the first wave (after its pre_wave_delay).
func start() -> void:
	if _waves.is_empty():
		push_warning("WaveManager: no waves configured; nothing to start")
		_state = State.ALL_DONE
		all_waves_completed.emit()
		return
	_state = State.PRE_WAVE
	_current_wave = -1
	_begin_next_wave()


## Arena calls this when any tracked enemy dies. Decrements the alive count
## and advances the wave when every enemy of the current wave is dead.
func notify_enemy_killed() -> void:
	if _alive_in_wave > 0:
		_alive_in_wave -= 1
	if _alive_in_wave == 0 and _state == State.WAVE_ACTIVE and _pending_spawns.is_empty():
		_complete_current_wave()


## True once the final wave has finished spawning (enemies may still be
## alive — the Arena combines this with its own remaining count to decide win).
func is_all_waves_spawned() -> bool:
	if _waves.is_empty():
		return false
	# BETWEEN_WAVES is the rest beat before the final wave begins: _current_wave
	# is already the last index and _pending_spawns is still empty, but the
	# final wave's spawns haven't been built yet. Treating it as "all spawned"
	# would fire the win early — then the manager keeps spawning after AREA
	# CLEARED. Only WAVE_ACTIVE (final wave emitting) or ALL_DONE (finished)
	# actually mean no more enemies will appear.
	return _current_wave >= _waves.size() - 1 and _pending_spawns.is_empty() \
			and (_state == State.WAVE_ACTIVE or _state == State.ALL_DONE)


## Current 0-based wave index (-1 before start).
func get_current_wave_index() -> int:
	return _current_wave


## Total number of configured waves.
func get_total_waves() -> int:
	return _waves.size()


## Wave definition for a 0-based index (null if out of range). Lets the Arena
## read per-wave preview copy and pre-wave pacing for its transition banner.
func get_wave_definition(index: int) -> WaveDefinition:
	if index < 0 or index >= _waves.size():
		return null
	return _waves[index]


## Test seam: direct accessor for the internal state (tests only).
func _test_get_state() -> int:
	return _state


# ---------------------------------------------------------------------------
# Internal

func _process(delta: float) -> void:
	match _state:
		State.PRE_WAVE, State.BETWEEN_WAVES:
			_pre_wave_timer -= delta
			if _pre_wave_timer <= 0.0:
				_start_current_wave_spawns()
		State.WAVE_ACTIVE:
			if not _pending_spawns.is_empty():
				_spawn_timer -= delta
				if _spawn_timer <= 0.0:
					_emit_next_spawn()
		_:
			pass


func _begin_next_wave() -> void:
	_current_wave += 1
	if _current_wave >= _waves.size():
		_state = State.ALL_DONE
		all_waves_completed.emit()
		return
	var wave: WaveDefinition = _waves[_current_wave]
	_pre_wave_timer = wave.pre_wave_delay
	_state = State.PRE_WAVE if _current_wave == 0 else State.BETWEEN_WAVES
	wave_started.emit(_current_wave, _waves.size())


func _start_current_wave_spawns() -> void:
	var wave: WaveDefinition = _waves[_current_wave]
	_pending_spawns.clear()
	for i in wave.turret_count:
		_pending_spawns.append(&"turret")
	for i in wave.tank_count:
		_pending_spawns.append(&"tank")
	for i in wave.bomber_count:
		_pending_spawns.append(&"bomber")
	# Shuffle so turrets and tanks are interleaved (deterministic enough for
	# a prototype; no shuffle_rng on Array in 4.6, so do it by hand).
	_pending_spawns.shuffle()
	_alive_in_wave = _pending_spawns.size()
	_spawn_timer = 0.0  # first spawn is immediate on wave start
	_state = State.WAVE_ACTIVE


func _emit_next_spawn() -> void:
	if _pending_spawns.is_empty():
		return
	var enemy_type: StringName = _pending_spawns.pop_front()
	var pos: Vector2 = _pick_spawn_point()
	spawn_requested.emit(enemy_type, pos)
	if not _pending_spawns.is_empty():
		_spawn_timer = _waves[_current_wave].spawn_delay
	# If that was the last spawn, state stays WAVE_ACTIVE until the Arena
	# notifies us that all enemies are dead (notify_enemy_killed).


func _complete_current_wave() -> void:
	wave_completed.emit(_current_wave)
	if _current_wave >= _waves.size() - 1:
		_state = State.ALL_DONE
		all_waves_completed.emit()
		return
	_begin_next_wave()


func _pick_spawn_point() -> Vector2:
	if _spawn_points.is_empty():
		return Vector2.ZERO
	# Avoid allocating a fresh RNG; randf_range is fine for spawn placement.
	var idx: int = randi() % _spawn_points.size()
	return _spawn_points[idx]
