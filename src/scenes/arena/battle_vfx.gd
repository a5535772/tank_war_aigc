class_name BattleVfx
extends Node2D

## Persistent battle decals for the arena (ADR-0021 split).
##
## Transient feel — explosions, sparks, flashes, camera shake, hit-stop — is
## owned by `Feel` -> Juicee. This node keeps only the marks that stay on the
## battlefield after the effect ends:
##   - bullet holes stamped where a projectile hits
##   - tank track prints stamped as the tank moves
##
## Both pools are pre-sized and capped so the render budget stays flat during
## sustained firefights. Pure presentation — no gameplay state, no signals
## beyond what Arena wires.

const TEX_BULLET_HOLE := preload("res://assets/art/decal/bulletSand1.png")
const TEX_TRACKS := preload("res://assets/art/decal/tracksSmall.png")

const DECAL_Z := -40

const MAX_DECALS := 96
const MAX_TRACKS := 64

var _decal_pool: Array[Sprite2D] = []
var _decal_life: Array[float] = []
var _decal_max: Array[float] = []
var _track_pool: Array[Sprite2D] = []
var _track_life: Array[float] = []
var _track_max: Array[float] = []

var _decal_tail: int = 0
var _track_tail: int = 0
var _tracks_since: float = 0.0


func _ready() -> void:
	# Pre-allocate bullet-hole decals.
	for i in MAX_DECALS:
		var s := Sprite2D.new()
		s.texture = TEX_BULLET_HOLE
		s.modulate = Color(1, 1, 1, 0)
		s.z_index = DECAL_Z
		s.centered = true
		s.scale = Vector2(1.4, 1.4)
		add_child(s)
		_decal_pool.append(s)
		_decal_life.append(0.0)
		_decal_max.append(1.0)
	for i in MAX_TRACKS:
		var t := Sprite2D.new()
		t.texture = TEX_TRACKS
		t.modulate = Color(1, 1, 1, 0)
		t.z_index = DECAL_Z - 1
		t.centered = true
		t.scale = Vector2(1.0, 1.0)
		add_child(t)
		_track_pool.append(t)
		_track_life.append(0.0)
		_track_max.append(1.0)


func _process(delta: float) -> void:
	_tick_pool(_decal_pool, _decal_life, _decal_max, delta)
	_tick_pool(_track_pool, _track_life, _track_max, delta)


func _tick_pool(pool: Array[Sprite2D], life: Array[float], mx: Array[float], d: float) -> void:
	for i in pool.size():
		if life[i] > 0.0:
			life[i] -= d
			var a: float = clamp(life[i] / mx[i], 0.0, 1.0) * 0.7
			pool[i].modulate.a = a


# ---------------------------------------------------------------------------
# Public spawn API

## Stamp a fading bullet hole at [pos].
func spawn_bullet_hole(pos: Vector2) -> void:
	_stamp_decal(pos, randf_range(0, TAU), randf_range(2.2, 3.4), 6.0)


## Periodically stamp tank tracks as the tank moves (called by Arena each frame).
func update_tracks(pos: Vector2, heading: float, speed: float, delta: float) -> void:
	_tracks_since += delta * speed
	if _tracks_since < 38.0:
		return
	_tracks_since = 0.0
	var idx := _track_tail % _track_pool.size()
	var s: Sprite2D = _track_pool[idx]
	s.global_position = pos
	s.rotation = heading + PI / 2.0
	s.modulate.a = 0.35
	_track_life[idx] = 7.0
	_track_max[idx] = 7.0
	_track_tail += 1


# ---------------------------------------------------------------------------

func _stamp_decal(pos: Vector2, rot: float, scale_val: float, life: float) -> void:
	var idx := _decal_tail % _decal_pool.size()
	var s: Sprite2D = _decal_pool[idx]
	s.global_position = pos
	s.rotation = rot
	s.scale = Vector2(scale_val, scale_val)
	s.modulate.a = 0.7
	_decal_life[idx] = life
	_decal_max[idx] = life
	_decal_tail += 1
