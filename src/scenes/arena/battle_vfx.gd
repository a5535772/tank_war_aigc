class_name BattleVfx
extends Node2D

## Centralized in-battle visual effects for the arena.
##
## Replaces the old drawn circles/squares with sprite-based particles and decals:
##   - explosion: one-frame white flash + expanding CPUParticles2D spark burst
##   - sparks:    small directional burst on bullet / wall impacts
##   - decals:    pooled bullet holes and tank track prints that fade out
##
## All pools are pre-sized and capped so the render budget stays flat during
## sustained firefights. Pure presentation — no gameplay state, no signals
## beyond what Arena wires. Z-ordering sits just above the ground (-50..-20).

const TEX_BULLET_HOLE := preload("res://assets/art/decal/bulletSand1.png")
const TEX_TRACKS := preload("res://assets/art/decal/tracksSmall.png")

const DECAL_Z := -40
const VFX_Z := 5

const MAX_DECALS := 96
const MAX_TRACKS := 64
const FLASH_TIME := 0.12

var _decal_pool: Array[Sprite2D] = []
var _decal_life: Array[float] = []
var _decal_max: Array[float] = []
var _track_pool: Array[Sprite2D] = []
var _track_life: Array[float] = []
var _track_max: Array[float] = []
var _flashes: Array[Sprite2D] = []
var _flash_life: Array[float] = []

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
	var i := _flashes.size() - 1
	while i >= 0:
		_flash_life[i] -= delta
		var p: float = clamp(1.0 - _flash_life[i] / FLASH_TIME, 0.0, 1.0)
		var f: Sprite2D = _flashes[i]
		f.modulate.a = (1.0 - p) * 0.9
		f.scale = Vector2.ONE * lerp(0.6, 1.6, p)
		if _flash_life[i] <= 0.0:
			f.queue_free()
			_flashes.remove_at(i)
			_flash_life.remove_at(i)
		i -= 1


func _tick_pool(pool: Array[Sprite2D], life: Array[float], mx: Array[float], d: float) -> void:
	for i in pool.size():
		if life[i] > 0.0:
			life[i] -= d
			var a: float = clamp(life[i] / mx[i], 0.0, 1.0) * 0.7
			pool[i].modulate.a = a


# ---------------------------------------------------------------------------
# Public spawn API
# ---------------------------------------------------------------------------

## Big explosion at [pos]: flash + outward spark/ember particles.
func spawn_explosion(pos: Vector2, radius: float) -> void:
	_spawn_flash(pos, radius * 0.5)
	_spawn_burst(pos, radius, Color(1.0, 0.85, 0.4), Color(1.0, 0.4, 0.1), 22)
	# Smoke ring (slower, darker).
	_spawn_burst(pos, radius * 1.1, Color(0.35, 0.32, 0.30), Color(0.2, 0.2, 0.2), 10, 0.6)


## Small impact spark (bullet meeting wall / armor).
func spawn_spark(pos: Vector2, normal: Vector2, big: bool = false) -> void:
	var count := 10 if big else 6
	var spread: float = 1.4
	var base: float = normal.angle()
	var p := _new_particles(pos, 60.0 if big else 40.0, count,
		Color(1.0, 0.9, 0.6), Color(1.0, 0.55, 0.2), spread, base, 0.3)
	p.scale_amount_max = 4.0
	p.scale_amount_min = 1.5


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


func _spawn_flash(pos: Vector2, radius: float) -> void:
	var f := Sprite2D.new()
	# Soft white disc built from a generated radial texture would be ideal; use a
	# tinted square particle via CPUParticles2D below. This sprite uses a scaled
	# ColorRect-like look through a small white texture fallback.
	f.texture = _white_circle()
	f.centered = true
	f.global_position = pos
	f.modulate = Color(1.0, 0.95, 0.8, 0.9)
	f.z_index = VFX_Z + 1
	f.scale = Vector2.ONE * (radius / 32.0) * 0.6
	add_child(f)
	_flashes.append(f)
	_flash_life.append(FLASH_TIME)


func _white_circle() -> Texture2D:
	# Build a 64px soft white radial texture once (cached on the node).
	if _cache != null:
		return _cache
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	var c := Vector2(32, 32)
	for y in 64:
		for x in 64:
			var d: float = Vector2(x, y).distance_to(c) / 32.0
			var a: float = clamp(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	_cache = ImageTexture.create_from_image(img)
	return _cache


var _cache: Texture2D = null


func _spawn_burst(pos: Vector2, radius: float, inner: Color, outer: Color,
		count: int, gravity_scale: float = 1.0) -> void:
	var p := _new_particles(pos, radius * 1.6, count, inner, outer, TAU, 0.0, 0.45)
	p.gravity = Vector2(0, 120.0 * gravity_scale)
	p.scale_amount_max = 6.0
	p.scale_amount_min = 2.0


func _new_particles(pos: Vector2, spread_px: float, count: int,
		inner: Color, outer: Color, spread_angle: float, base_angle: float,
		life: float) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.emitting = true
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = count
	p.position = pos
	p.z_index = VFX_Z
	p.texture = _white_circle()
	p.direction = Vector2.RIGHT.rotated(base_angle)
	p.spread = rad_to_deg(spread_angle) * 0.5
	p.initial_velocity_min = spread_px * 0.5
	p.initial_velocity_max = spread_px
	p.scale_amount_min = 3.0
	p.scale_amount_max = 5.0
	p.color = inner
	p.lifetime = life
	p.hue_variation_min = 0.0
	p.hue_variation_max = 0.0
	# Color ramp from bright inner to dark outer.
	var grad := Gradient.new()
	grad.set_color(0, inner)
	grad.set_color(1, Color(outer.r, outer.g, outer.b, 0.0))
	p.color_ramp = grad
	p.finished.connect(p.queue_free)
	add_child(p)
	p.emitting = true
	return p
