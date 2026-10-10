class_name Pickup
extends Area2D

## Field arcade pickup entity (#14 Loot / Pickups; see design/gdd/powerups.md).
##
## Static, arena-owned node (rule A.1): group "pickups", collision_layer 0,
## collision_mask = PLAYER layer only — bullets, explosions, terrain and
## enemies physically ignore it (rule A.5), and it is never in "damageable".
## A player tank overlapping applies the effect immediately via PowerupDirector
## (rule A.3) and frees the node; enemy contact is ignored (rule A.2).
##
## Lifetime is a delta accumulator (not a Timer / wall clock — rule A.4/F-4):
## the node is PAUSABLE so menu pause stops the clock, hit-stop scales it.
## Edge case 9: if expiry and pickup land on the same frame, the pickup path
## wins — body_entered applies even after the expiry tick queued the free.

## Emitted when a player collects the pickup (effects already applied).
signal picked_up(kind: int, player_id: int)
## Emitted when the lifetime expires without pickup (VFX/feedback hook).
signal expired

## PickupKind carried by this entity (set via configure()).
var kind: int = PickupConfig.PickupKind.STAR

var _age_sec: float = 0.0
var _picked_up: bool = false

# --- Placeholder presentation (no art asset yet) ---
# Colored halo + white glyph; the halo color identifies the kind. Programmatic
# drawing until a proper "时空遗物" art set lands with VFX polish (#23/HUD).
const _OUTER_RADIUS := 16.0
const _GLYPH_RADIUS := 8.5
const _HALO_COLORS := {
	PickupConfig.PickupKind.STAR: Color(1.00, 0.84, 0.29),       # gold
	PickupConfig.PickupKind.SHIELD: Color(0.29, 0.72, 1.00),    # blue
	PickupConfig.PickupKind.AIRSTRIKE: Color(1.00, 0.35, 0.29), # red
	PickupConfig.PickupKind.FREEZE: Color(0.44, 0.89, 1.00),    # cyan
}
const _GLYPH_COLOR := Color(1.0, 0.98, 0.92)


func _ready() -> void:
	add_to_group("pickups")
	queue_redraw()
	# Detect nothing but the player layer (PLAYER = bit value 1); occupy no
	# layer ourselves so no bullet/explosion/body ever collides with us.
	collision_layer = 0
	collision_mask = 1
	body_entered.connect(_on_body_entered)
	PowerupDirector.register_pickup(self)


## Set the carried PickupKind. Called right after instantiation (after the
## node is in the tree, so the initial _ready draw used the default kind —
## redraw to show the actual glyph).
func configure(pickup_kind: int) -> void:
	kind = pickup_kind
	queue_redraw()


func _physics_process(delta: float) -> void:
	_age_sec += delta
	# Blink during the final blink_before_expiry_sec (2.5 Hz pulse). Only the
	# pickup ticks (static otherwise), so redraws are confined to expiry.
	if is_in_blink_phase():
		modulate.a = 0.25 if fmod(_age_sec, 0.4) < 0.2 else 1.0
		queue_redraw()
	elif modulate.a < 1.0:
		modulate.a = 1.0
	if _age_sec >= _cfg().lifetime_sec:
		expired.emit()
		# No _picked_up guard: a same-frame body_entered after this tick still
		# wins (edge case 9) — queue_free only deletes at end of frame.
		queue_free()


func _draw() -> void:
	var halo: Color = _HALO_COLORS.get(kind, Color.WHITE)
	# Dark rim keeps the pickup readable on both sand floor and dark walls.
	draw_circle(Vector2.ZERO, _OUTER_RADIUS + 1.5, Color(0.07, 0.06, 0.05, 0.9))
	draw_circle(Vector2.ZERO, _OUTER_RADIUS, Color(halo, 0.28))
	draw_arc(Vector2.ZERO, _OUTER_RADIUS, 0.0, TAU, 28, halo, 2.5, true)
	match kind:
		PickupConfig.PickupKind.STAR:
			_draw_glyph_star()
		PickupConfig.PickupKind.SHIELD:
			_draw_glyph_shield()
		PickupConfig.PickupKind.AIRSTRIKE:
			_draw_glyph_bomb()
		PickupConfig.PickupKind.FREEZE:
			_draw_glyph_freeze()


func _draw_glyph_star() -> void:
	# Five-point star (outer/inner radii alternating), point up.
	var points: PackedVector2Array = PackedVector2Array()
	for i in 10:
		var angle := -PI / 2.0 + float(i) * PI / 5.0
		var r := _GLYPH_RADIUS if i % 2 == 0 else _GLYPH_RADIUS * 0.45
		points.append(Vector2(cos(angle), sin(angle)) * r)
	draw_colored_polygon(points, _GLYPH_COLOR)


func _draw_glyph_shield() -> void:
	# Simple shield silhouette: flat top, rounded shoulders, pointed bottom.
	var r := _GLYPH_RADIUS
	var points := PackedVector2Array([
		Vector2(-r * 0.75, -r * 0.85), Vector2(r * 0.75, -r * 0.85),
		Vector2(r * 0.95, -r * 0.25), Vector2(r * 0.55, r * 0.45),
		Vector2(0.0, r), Vector2(-r * 0.55, r * 0.45),
		Vector2(-r * 0.95, -r * 0.25),
	])
	draw_colored_polygon(points, _GLYPH_COLOR)


func _draw_glyph_bomb() -> void:
	# Fuse line + spark, then the dark bomb body with a light highlight.
	draw_line(Vector2(-1.0, -5.5), Vector2(4.5, -10.0), _GLYPH_COLOR, 2.0)
	draw_circle(Vector2(5.0, -10.5), 2.2, _HALO_COLORS[kind])
	draw_circle(Vector2(0.0, 2.5), 7.0, Color(0.12, 0.10, 0.09))
	draw_circle(Vector2(-2.5, 0.0), 1.8, Color(1.0, 1.0, 1.0, 0.5))


func _draw_glyph_freeze() -> void:
	# Three spokes at 60deg with a center dot — ice crystal.
	for i in 3:
		var dir := Vector2.RIGHT.rotated(float(i) * PI / 3.0)
		draw_line(-dir * _GLYPH_RADIUS, dir * _GLYPH_RADIUS, _GLYPH_COLOR, 2.2)
	draw_circle(Vector2.ZERO, 2.0, _GLYPH_COLOR)


## Remaining lifetime in seconds (delta-accumulator; test seam per F-4).
func get_remaining_time() -> float:
	return maxf(0.0, _cfg().lifetime_sec - _age_sec)


## True while inside the last BLINK_BEFORE_EXPIRY_SEC of life (rule A.4).
func is_in_blink_phase() -> bool:
	return get_remaining_time() <= _cfg().blink_before_expiry_sec


## body_entered handler. Only the player tank (group "player" or
## get_player_index() >= 0) triggers pickup; enemies/bullets are ignored.
func _on_body_entered(body: Node) -> void:
	if _picked_up or not is_instance_valid(body):
		return
	if not _is_player_body(body):
		return
	_picked_up = true
	var player_id: int = 0
	if body.has_method("get_player_index"):
		player_id = maxi(0, int(body.get_player_index()))
	PowerupDirector.apply_pickup(kind, player_id)
	picked_up.emit(kind, player_id)
	queue_free()


func _is_player_body(body: Node) -> bool:
	if body.is_in_group("player"):
		return true
	if body.has_method("get_player_index") and int(body.get_player_index()) >= 0:
		return true
	return false


func _cfg() -> PickupConfig:
	return PowerupDirector.get_pickup_config()
