extends Node2D

## Main menu for the minimal playable level.
##
## Self-contained: background art (radar rings, drifting embers, a silhouetted
## player tank, a slowly fusing barrel chain) is drawn in _draw; the title uses
## a SystemFont so Chinese glyphs render on target Windows PCs without bundling
## a font asset (Microsoft YaHei / SimHei / Noto CJK fallback). Enter / left
## click / gamepad A starts the game via GameDirector.
##
## Per "prototype over paper contracts" this is intentionally built in code
## rather than authored as a polished art asset — it sells the tone and is
## playable, and grows from here.

# --- Brand palette (mirrors tank blue / Duang gold / ember orange) ---
const C_BG := Color(0.04, 0.05, 0.085)
const C_BLUE := Color("#1E5AFF")
const C_BLUE_SOFT := Color("#8AB0FF")
const C_GOLD := Color("#FFD24A")
const C_GOLD_DEEP := Color("#E08A1A")
const C_EMBER := Color("#FF8A1A")
const C_INK := Color(0.03, 0.04, 0.06)

const SCREEN_W := 1920
const SCREEN_H := 1080
const CENTER := Vector2(960, 540)

# Barrel chain layout (echoes the core explosion mechanic), in an arc above the
# tank silhouette.
const BARREL_R := 16.0
const CHAIN_Y := 760.0
const CHAIN_SPACING := 150.0
const CHAIN_COUNT := 5

var _t: float = 0.0
var _font: SystemFont
var _embers: Array = []
var _prompt: Label
var _glow: Label

# BGM is owned by the MusicManager autoload (plays the menu track on launch and
# cross-fades on GameDirector state changes); the menu scene stays silent itself.

# Fuse walk timing (loops): a ring shrinks on each barrel in turn and the next
# ignites — a tiny looping echo of the ADR-0013 fuse walk.
const HOP_SEC := 0.55
const FLASH_SEC := 0.18

## Debug-only test-bench entry (BENCH-01): one button per manifest entry.
const BENCH_MANIFEST := "res://config/levels/benches/bench_manifest.tres"
const BENCH_MARGIN := 32.0

var _bench_buttons: Array[Button] = []


func _ready() -> void:
	_build_font()
	_build_background()
	_build_text()
	_spawn_embers()
	if OS.is_debug_build() and DisplayServer.get_name() != "headless":
		_build_bench_entry()
	set_process(true)


func _process(delta: float) -> void:
	_t += delta
	_update_embers(delta)
	_update_prompt()
	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if _focus_bench_on_navigation(event):
		return
	var accept: bool = event.is_action_pressed("ui_accept") and not event.is_echo()
	var click: bool = event is InputEventMouseButton \
		and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT \
		and event.pressed
	if accept or click:
		GameDirector.start_game()


# ---------------------------------------------------------------------------
# Build

func _build_font() -> void:
	_font = SystemFont.new()
	_font.font_names = PackedStringArray([
		"Microsoft YaHei", "SimHei", "DengXian",
		"Noto Sans CJK SC", "Noto Sans SC", "WenQuanYi Micro Hei",
	])
	_font.antialiasing = TextServer.FONT_ANTIALIASING_LCD
	_font.hinting = TextServer.HINTING_LIGHT
	_font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO


func _build_background() -> void:
	var bg := ColorRect.new()
	bg.color = C_BG
	bg.size = Vector2(SCREEN_W, SCREEN_H)
	bg.z_index = -100
	add_child(bg)


func _make_label(text: String, size: int, color: Color, y: float,
		outline: Color = Color(0, 0, 0, 0.85), outline_size: int = 0) -> Label:
	var l := Label.new()
	l.text = text
	l.position = Vector2(0, y)
	l.size = Vector2(SCREEN_W, size * 1.4)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if outline_size > 0:
		l.add_theme_color_override("font_outline_color", outline)
		l.add_theme_constant_override("outline_size", outline_size)
	return l


func _build_text() -> void:
	# Pseudo-glow behind the title (larger, low-alpha, added first so it sits under).
	_glow = _make_label("钢铁怒火", 156, Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.30), 150)
	_glow.modulate.a = 0.0
	add_child(_glow)

	var title := _make_label("钢铁怒火", 132, C_GOLD, 150, Color(0.12, 0.06, 0.0), 10)
	add_child(title)

	var subtitle := _make_label("突 击 核 心", 60, C_BLUE_SOFT, 330, Color(0.02, 0.05, 0.14), 6)
	add_child(subtitle)

	var tagline := _make_label("STEEL  FURY   ·   ASSAULT  CORE", 22,
		Color(0.55, 0.65, 0.85, 0.8), 420)
	tagline.add_theme_constant_override("outline_size", 3)
	tagline.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	add_child(tagline)

	_prompt = _make_label("按  回车  /  点击  /  A  键   开  始", 30,
		Color(0.92, 0.94, 1.0), 600, Color(0, 0, 0, 0.8), 4)
	add_child(_prompt)

	var controls := _make_label(
		"WASD 移动      鼠标瞄准      左键 主炮      右键 充能激光      空格 Duang 弹反      R 重开      Esc 返回菜单",
		18, Color(0.5, 0.56, 0.68, 0.85), 1000)
	add_child(controls)


## Bottom-right column of test-bench buttons. Called only in debug builds with a
## real window; a missing / malformed manifest or entry warns and is skipped.
func _build_bench_entry() -> void:
	var manifest: BenchManifest = null
	if ResourceLoader.exists(BENCH_MANIFEST):
		manifest = load(BENCH_MANIFEST) as BenchManifest
	if manifest == null:
		push_warning("[main_menu] bench manifest missing or invalid: %s" % BENCH_MANIFEST)
		return

	var layer := CanvasLayer.new()
	add_child(layer)
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE)
	column.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	column.grow_vertical = Control.GROW_DIRECTION_BEGIN
	column.offset_left = -BENCH_MARGIN
	column.offset_right = -BENCH_MARGIN
	column.offset_top = -BENCH_MARGIN
	column.offset_bottom = -BENCH_MARGIN
	column.add_theme_constant_override("separation", 6)
	layer.add_child(column)

	var header := Label.new()
	header.text = "测试场"
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	header.add_theme_font_override("font", _font)
	header.add_theme_font_size_override("font_size", 16)
	header.add_theme_color_override("font_color", Color(0.55, 0.62, 0.7))
	column.add_child(header)

	for entry in manifest.entries:
		if entry == null or not ResourceLoader.exists(entry.path):
			push_warning("[main_menu] bench entry has no loadable path; skipped")
			continue
		var bench := load(entry.path) as TestBenchDefinition
		if bench == null:
			push_warning("[main_menu] bench '%s' is not a TestBenchDefinition; skipped" % entry.key)
			continue
		var errors := bench.validate()
		if not errors.is_empty():
			push_warning("[main_menu] bench '%s' invalid: %s" % [entry.key, ", ".join(errors)])
			continue
		var button := Button.new()
		button.text = bench.display_name
		button.add_theme_font_override("font", _font)
		button.add_theme_font_size_override("font_size", 18)
		button.pressed.connect(GameDirector.start_test_bench.bind(bench))
		column.add_child(button)
		_bench_buttons.append(button)


## Nothing is focused by default (Enter / A must still start the campaign), so
## the first navigation press moves keyboard / gamepad focus onto the benches.
func _focus_bench_on_navigation(event: InputEvent) -> bool:
	if _bench_buttons.is_empty() or get_viewport().gui_get_focus_owner() != null:
		return false
	for action: StringName in [&"ui_up", &"ui_down", &"ui_focus_next", &"ui_focus_prev"]:
		if event.is_action_pressed(action):
			_bench_buttons[0].grab_focus()
			get_viewport().set_input_as_handled()
			return true
	return false


func _spawn_embers() -> void:
	for i in 60:
		_embers.append({
			"x": randf() * SCREEN_W,
			"y": randf() * SCREEN_H,
			"speed": randf_range(18.0, 55.0),
			"size": randf_range(1.5, 3.5),
			"seed": randf() * TAU,
			"sway": randf_range(10.0, 30.0),
			"color": [C_GOLD, C_EMBER, C_GOLD_DEEP][randi() % 3],
		})


# ---------------------------------------------------------------------------
# Animation

func _update_embers(delta: float) -> void:
	for e in _embers:
		e.y -= e.speed * delta
		e.x += sin(_t * 1.2 + e.seed) * e.sway * delta
		if e.y < -10.0:
			e.y = SCREEN_H + 10.0
			e.x = randf() * SCREEN_W


func _update_prompt() -> void:
	# Blink the start prompt; breathe the title glow.
	var a: float = 0.45 + 0.55 * (0.5 + 0.5 * sin(_t * 3.0))
	if _prompt != null:
		_prompt.modulate.a = a
	if _glow != null:
		_glow.modulate.a = 0.18 + 0.16 * (0.5 + 0.5 * sin(_t * 1.6))


# ---------------------------------------------------------------------------
# Draw

func _draw() -> void:
	_draw_grid()
	_draw_radar()
	_draw_embers()
	_draw_tank()
	_draw_barrel_chain()


func _draw_grid() -> void:
	# Sparse dot grid for depth (scope/radar feel).
	var step := 120
	var col := Color(C_BLUE.r, C_BLUE.g, C_BLUE.b, 0.05)
	for x in range(0, SCREEN_W + 1, step):
		for y in range(0, SCREEN_H + 1, step):
			draw_circle(Vector2(x, y), 1.5, col)


func _draw_radar() -> void:
	# Faint concentric rings + a slow sweep line around the tank.
	var origin := Vector2(CENTER.x, CHAIN_Y + 120.0)
	for r in range(180, 900, 160):
		draw_arc(origin, float(r), 0.0, TAU, 64,
			Color(C_BLUE.r, C_BLUE.g, C_BLUE.b, 0.06), 1.0)
	var ang: float = _t * 0.35
	var tip: Vector2 = origin + Vector2.RIGHT.rotated(ang) * 760.0
	draw_line(origin, tip, Color(C_BLUE.r, C_BLUE.g, C_BLUE.b, 0.10), 2.0)
	# Fade the sweep into a wedge tail with a few stepping arcs.
	for k in 6:
		var a2: float = ang - float(k + 1) * 0.10
		var t2: Vector2 = origin + Vector2.RIGHT.rotated(a2) * 760.0
		draw_line(origin, t2, Color(C_BLUE.r, C_BLUE.g, C_BLUE.b, 0.10 / float(k + 2)), 1.5)


func _draw_embers() -> void:
	for e in _embers:
		draw_circle(Vector2(e.x, e.y), e.size,
			Color(e.color.r, e.color.g, e.color.b, 0.7))


func _draw_tank() -> void:
	# Stylized silhouetted player tank behind the title band, bottom center.
	var pos := Vector2(CENTER.x, 880.0)
	var hull_col := Color(0.04, 0.07, 0.16)
	var rim := Color(C_BLUE.r, C_BLUE.g, C_BLUE.b, 0.5)
	# Hull (rounded-ish via two rects + circle ends).
	draw_rect(Rect2(pos - Vector2(120, 34), Vector2(240, 68)), hull_col, true)
	draw_circle(pos - Vector2(120, 0), 34.0, hull_col)
	draw_circle(pos + Vector2(120, 0), 34.0, hull_col)
	# Rim outline.
	draw_rect(Rect2(pos - Vector2(120, 34), Vector2(240, 68)), rim, false, 2.0)
	draw_arc(pos - Vector2(120, 0), 34.0, -PI / 2.0, PI / 2.0, 16, rim, 2.0)
	draw_arc(pos + Vector2(120, 0), 34.0, PI / 2.0, -PI / 2.0, 16, rim, 2.0)
	# Treads.
	draw_rect(Rect2(pos - Vector2(130, 40), Vector2(260, 12)), Color(0.02, 0.03, 0.07), true)
	draw_rect(Rect2(pos - Vector2(130, -52), Vector2(260, 12)), Color(0.02, 0.03, 0.07), true)
	# Turret + barrel (pointing up-right).
	var dir := Vector2(0.72, -0.72)
	draw_circle(pos, 30.0, hull_col)
	draw_arc(pos, 30.0, 0.0, TAU, 32, rim, 2.0)
	draw_line(pos, pos + dir * 150.0, Color(C_BLUE.r, C_BLUE.g, C_BLUE.b, 0.85), 10.0)
	draw_circle(pos + dir * 150.0, 5.0, C_BLUE_SOFT)


func _draw_barrel_chain() -> void:
	# CHAIN_COUNT barrels in a horizontal line; a gold ring shrinks on the
	# currently-fusing one, and a brief flash marks the hop to the next.
	var total_w := (CHAIN_COUNT - 1) * CHAIN_SPACING
	var start_x := CENTER.x - total_w * 0.5
	var positions: Array[Vector2] = []
	for i in CHAIN_COUNT:
		positions.append(Vector2(start_x + i * CHAIN_SPACING, CHAIN_Y))

	# Connecting chain links; lit when fusing has passed.
	var cycle: float = HOP_SEC * CHAIN_COUNT
	var phase: float = fmod(_t, cycle)
	var active: int = int(phase / HOP_SEC)
	var local_t: float = fmod(phase, HOP_SEC)
	for i in CHAIN_COUNT - 1:
		var lit: bool = i < active or (i == active)
		var col := C_GOLD if lit else Color(0.4, 0.42, 0.5, 0.35)
		draw_line(positions[i], positions[i + 1],
			Color(col.r, col.g, col.b, 0.9 if lit else 0.35), 3.0 if lit else 1.5)

	for i in CHAIN_COUNT:
		var p: Vector2 = positions[i]
		# Barrel body.
		draw_rect(Rect2(p - Vector2(BARREL_R, BARREL_R * 1.3),
			Vector2(BARREL_R * 2, BARREL_R * 2.6)), Color(0.18, 0.12, 0.08), true)
		draw_rect(Rect2(p - Vector2(BARREL_R, BARREL_R * 1.3),
			Vector2(BARREL_R * 2, BARREL_R * 2.6)), C_GOLD_DEEP, false, 2.0)
		# Fuse ring on the active barrel (shrinks gold -> orange), plus flash.
		if i == active:
			var pgr: float = 1.0 - clamp(local_t / HOP_SEC, 0.0, 1.0)
			var rr: float = BARREL_R + 4.0 + pgr * 26.0
			draw_arc(p, rr, 0.0, TAU, 24,
				Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, pgr), 3.0)
		# Hop flash at the newly igniting barrel.
		var flash_age: float = local_t
		if i == active and flash_age < FLASH_SEC:
			var fa: float = 1.0 - flash_age / FLASH_SEC
			draw_circle(p, BARREL_R + 6.0 + (1.0 - fa) * 28.0,
				Color(C_EMBER.r, C_EMBER.g, C_EMBER.b, fa * 0.7))
