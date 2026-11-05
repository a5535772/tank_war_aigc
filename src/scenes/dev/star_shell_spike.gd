extends Node2D

## Dev spike for M2 story 8 — Lv2 star-shell mini-blast (F-2 / ADR-0020).
##
## Standalone playground to verify the Lv2 main-gun shell by hand, without
## grinding a real level up to 2 stars. The player starts at star level 2, so
## every player round is a shell. Two clusters let you read the two behaviors:
##
##   * Cluster A (right) — F-7 falloff around the direct-hit target (no barrel):
##       shoot "A1-direct"; A2 (40px) eats full splash, A3 (62px) partial, A4
##       (140px) is untouched. Green = direct, yellow = splash (with distance).
##   * Cluster B (left) — 35px barrel ignition: shooting B1 also lights the
##       barrel 20px away (shrinking fuse ring), then the barrel detonates.
##
## Barrel fire VFX/SFX are arena-owned, so this spike shows the fuse ring +
## damage/chain only. The F-2 shell itself publishes no explosion_detonated.
##
## Controls: WASD move, mouse aim, LMB fire (turret independent of chassis), Esc quit.

const TANK_SCENE := preload("res://src/gameplay/tank/tank.tscn")
const TURRET_SCENE := preload("res://src/gameplay/enemies/red_turret.tscn")
const ExplosiveComponent := preload("res://src/gameplay/explosions/explosive_component.gd")

const _COL_HEADER := Color(0.72, 0.75, 0.82)
const _COL_DIRECT := Color(0.45, 0.95, 0.5)
const _COL_SPLASH := Color(0.95, 0.85, 0.35)

var _log: RichTextLabel
## Rolling readout window; each entry is [color, text].
var _log_lines: Array = []


func _ready() -> void:
	# Background.
	var bg := ColorRect.new()
	bg.color = Color(0.08, 0.09, 0.12)
	bg.size = Vector2(1920, 1080)
	bg.position = Vector2(-960, -540)
	add_child(bg)

	# Player tank + camera follow + mouse-aim source.
	var tank: Tank = TANK_SCENE.instantiate() as Tank
	tank.position = Vector2.ZERO
	add_child(tank)
	InputReader.register_aim_source(tank)

	var cam := Camera2D.new()
	cam.enabled = true
	tank.add_child(cam)
	cam.make_current()

	# Every player round is now a shell (F-2 gate).
	PowerupDirector.test_set_star_level(2)

	# Cluster A — F-7 falloff (distances are measured from A1-direct's position,
	# the shell's impact point; radius 70, inner 0.8r = 56 full).
	_spawn_turret("A1-direct", Vector2(240, 0))
	_spawn_turret("A2-40px", Vector2(200, 0))
	_spawn_turret("A3-62px", Vector2(240, 62))
	_spawn_turret("A4-140px", Vector2(240, 140))

	# Cluster B — 35px barrel ignition (barrel 20px from B1).
	_spawn_turret("B1", Vector2(-240, 0))
	_spawn_barrel(Vector2(-240, 20))

	# On-screen HUD (screen space, pinned independent of camera movement).
	var hud := CanvasLayer.new()
	add_child(hud)

	var hint := Label.new()
	hint.position = Vector2(20, 20)
	hint.add_theme_font_size_override("font_size", 18)
	hint.add_theme_color_override("font_color", Color(0.8, 0.85, 0.8))
	hint.text = "WASD move / mouse aim / LMB fire\nStar Lv2 每条玩家弹 = 弹头小爆炸\n打右侧 A1 看溅射衰减;  打左侧 B1 引燃油桶"
	hud.add_child(hint)

	_log = RichTextLabel.new()
	_log.position = Vector2(20, 120)
	_log.size = Vector2(760, 380)
	_log.bbcode_enabled = false
	hud.add_child(_log)

	_push_log("伤害读数  (绿=直击 / 黄=溅射)", _COL_HEADER)
	_push_log("A1 直击靶 · A2 40px 全额 · A3 62px 部分 · A4 140px 无", _COL_HEADER)


func _spawn_turret(tag: String, pos: Vector2) -> void:
	var t: Node2D = TURRET_SCENE.instantiate() as Node2D
	t.name = "Turret_" + tag
	add_child(t)
	t.global_position = pos
	var dc := t.get_node("DamageableComponent2D") as DamageableComponent2D
	dc.damage_taken.connect(_on_damage.bind(tag))


func _spawn_barrel(pos: Vector2) -> void:
	var b: ExplosiveComponent = ExplosiveComponent.new()
	b.name = "Barrel"
	add_child(b)
	b.global_position = pos


## Every hit a turret takes routes here. Blocked hits (friendly fire / invuln)
## are noise and skipped. DIRECT prints green; EXPLOSION (shell splash or barrel
## detonation) prints yellow with the raw pixel distance from the blast center.
func _on_damage(_entity_id: int, ev: DamageEvent, tag: String) -> void:
	if ev.feedback_tier == DamageEvent.FeedbackTier.TIER_C:
		return
	if ev.damage_type == DamageEvent.DamageType.DIRECT:
		_push_log("%s  DIRECT  -%d" % [tag, ev.final_damage], _COL_DIRECT)
	else:
		_push_log("%s  SPLASH  -%d  (d=%dpx)" % [tag, ev.final_damage, int(ev.explosion_distance)], _COL_SPLASH)


func _push_log(text: String, color: Color) -> void:
	_log_lines.append([color, text])
	while _log_lines.size() > 16:
		_log_lines.pop_front()
	_log.clear()
	for entry in _log_lines:
		_log.push_color(entry[0])
		_log.add_text(entry[1])
		_log.pop()
		_log.newline()