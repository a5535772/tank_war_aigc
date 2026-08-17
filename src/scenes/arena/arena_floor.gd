class_name ArenaFloor
extends Node2D

## Procedural arena ground + boundary for the battle scene.
##
## Lays down a grid of Kenney sand tiles (tileSand1/2), stamps a cross of road
## tiles through the middle, rings the play area with fence sprites backed by
## StaticBody2D walls (so tanks/bullets can't leave), and scatters a few crates
## / sandbags as visual anchors and cover. Pure presentation + static collision —
## no gameplay state. Tiles are 64x64 (Kenney "Default size"); build is driven by
## [bounds_half] so the camera clamp and markers can match the same rectangle.

const TILE := 64
const TEX_SAND_A := preload("res://assets/art/terrain/tileSand1.png")
const TEX_SAND_B := preload("res://assets/art/terrain/tileSand2.png")
const TEX_ROAD_EW := preload("res://assets/art/terrain/tileSand_roadEast.png")
const TEX_ROAD_NS := preload("res://assets/art/terrain/tileSand_roadNorth.png")
const TEX_ROAD_CROSS := preload("res://assets/art/terrain/tileSand_roadCrossing.png")
const TEX_FENCE := preload("res://assets/art/props/fenceRed.png")
const TEX_CRATE_WOOD := preload("res://assets/art/props/crateWood.png")
const TEX_CRATE_METAL := preload("res://assets/art/props/crateMetal.png")
const TEX_SANDBAG := preload("res://assets/art/props/sandbagBeige.png")

## Half-extents of the playable rectangle (centered on origin).
@export var bounds_half: Vector2 = Vector2(1216, 832)

const GROUND_Z := -60
const PROP_Z := -10


func _ready() -> void:
	_build_ground()
	_build_road()
	_build_boundary()
	_build_props()


# ---------------------------------------------------------------------------

func _sprite(tex: Texture2D, at: Vector2, z: int) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = tex
	s.centered = false
	s.position = at
	s.z_index = z
	add_child(s)
	return s


func _build_ground() -> void:
	var n_x := int(ceil(bounds_half.x / TILE))
	var n_y := int(ceil(bounds_half.y / TILE))
	for gy in range(-n_y, n_y + 1):
		for gx in range(-n_x, n_x + 1):
			var at := Vector2(gx, gy) * TILE
			# Deterministic-looking but cheap variation: B tile on a scattered
			# subset (no two adjacent Bs).
			var use_b := (gx * 73856093 ^ gy * 19349663) % 7 == 0
			_sprite(TEX_SAND_B if use_b else TEX_SAND_A, at, GROUND_Z)


func _build_road() -> void:
	var n_x := int(ceil(bounds_half.x / TILE))
	var n_y := int(ceil(bounds_half.y / TILE))
	# Snap the cross to the tile grid nearest the origin.
	var row := 0
	var col := 0
	for gx in range(-n_x, n_x + 1):
		_sprite(TEX_ROAD_EW, Vector2(gx, row) * TILE, GROUND_Z + 1)
	for gy in range(-n_y, n_y + 1):
		_sprite(TEX_ROAD_NS, Vector2(col, gy) * TILE, GROUND_Z + 1)
	_sprite(TEX_ROAD_CROSS, Vector2(col, row) * TILE, GROUND_Z + 2)


func _build_boundary() -> void:
	# Four static walls just inside the visual edge.
	var t := 24.0
	var walls := [
		{"pos": Vector2(0, -bounds_half.y), "size": Vector2(bounds_half.x * 2, t)},
		{"pos": Vector2(0, bounds_half.y), "size": Vector2(bounds_half.x * 2, t)},
		{"pos": Vector2(-bounds_half.x, 0), "size": Vector2(t, bounds_half.y * 2)},
		{"pos": Vector2(bounds_half.x, 0), "size": Vector2(t, bounds_half.y * 2)},
	]
	for w in walls:
		var body := StaticBody2D.new()
		body.collision_layer = 0x4  # walls layer (bit 2, in bullet mask)
		body.collision_mask = 0
		body.position = w.pos
		add_child(body)
		var shape := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = w.size
		shape.shape = rect
		body.add_child(shape)

	# Fence sprites along the top/bottom edges (visual only; collision is above).
	var step := TILE
	for gx in range(-int(bounds_half.x), int(bounds_half.x) + 1, int(step)):
		var f_top := _sprite(TEX_FENCE, Vector2(gx - TILE * 0.5, -bounds_half.y - 8), PROP_Z)
		f_top.centered = true
		var f_bot := _sprite(TEX_FENCE, Vector2(gx - TILE * 0.5, bounds_half.y - 8), PROP_Z)
		f_bot.centered = true
		f_bot.flip_v = true


func _build_props() -> void:
	# A handful of cover pieces well away from the center spawn and road cross.
	# [texture, position, collision-size]. Positions kept inside the bounds and
	# off the main TankSpawn (origin) and road bands.
	var layout := [
		{"tex": TEX_CRATE_WOOD, "pos": Vector2(-560, -300), "sz": Vector2(44, 44)},
		{"tex": TEX_CRATE_METAL, "pos": Vector2(620, 320), "sz": Vector2(44, 44)},
		{"tex": TEX_SANDBAG, "pos": Vector2(480, -360), "sz": Vector2(56, 36)},
		{"tex": TEX_SANDBAG, "pos": Vector2(-640, 360), "sz": Vector2(56, 36)},
		{"tex": TEX_CRATE_WOOD, "pos": Vector2(-760, -60), "sz": Vector2(44, 44)},
		{"tex": TEX_CRATE_METAL, "pos": Vector2(780, -120), "sz": Vector2(44, 44)},
	]
	for p in layout:
		var body := StaticBody2D.new()
		body.collision_layer = 0x4  # walls layer
		body.collision_mask = 0
		body.position = p.pos
		add_child(body)
		var spr := Sprite2D.new()
		spr.texture = p.tex
		spr.centered = true
		spr.z_index = PROP_Z
		body.add_child(spr)
		var cs := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = p.sz
		cs.shape = rect
		body.add_child(cs)
