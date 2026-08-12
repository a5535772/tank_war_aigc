extends Node2D

## Dev playground for phase-1 tank movement (ADR-0009).
##
## Instantiates the player Tank, follows it with a camera, and draws a simple
## arena with bounds the tank is clamped to. Confirms: chassis turns toward
## travel, turret points at the mouse, accel/brake feel matches the validated
## vertical slice, and input is read through InputReader (not direct Input).

const TANK_SCENE := preload("res://src/gameplay/tank/tank.tscn")

const ARENA_HALF := Vector2(620.0, 340.0)

var _tank: Tank


func _ready() -> void:
	# Background.
	var bg := ColorRect.new()
	bg.color = Color(0.08, 0.09, 0.12)
	bg.size = Vector2(1920, 1080)
	bg.position = Vector2(-960, -540)
	add_child(bg)

	_tank = TANK_SCENE.instantiate() as Tank
	_tank.position = Vector2.ZERO
	add_child(_tank)

	# Register the tank as the mouse-aim origin AFTER it is in the tree.
	InputReader.register_aim_source(_tank)

	var cam := Camera2D.new()
	cam.enabled = true
	_tank.add_child(cam)
	cam.make_current()

	var hint := Label.new()
	hint.position = Vector2(-620, -360)
	hint.add_theme_font_size_override("font_size", 20)
	hint.add_theme_color_override("font_color", Color(0.8, 0.85, 0.8))
	hint.text = "WASD move - mouse aim (turret independent of chassis)\nEsc to quit"
	add_child(hint)


func _physics_process(_delta: float) -> void:
	# Simple rectangular arena clamp (walls come with the level system later).
	var r: float = 22.0
	_tank.position.x = clamp(_tank.position.x, -ARENA_HALF.x + r, ARENA_HALF.x - r)
	_tank.position.y = clamp(_tank.position.y, -ARENA_HALF.y + r, ARENA_HALF.y - r)
