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


func _ready() -> void:
	add_to_group("pickups")
	# Detect nothing but the player layer (PLAYER = bit value 1); occupy no
	# layer ourselves so no bullet/explosion/body ever collides with us.
	collision_layer = 0
	collision_mask = 1
	body_entered.connect(_on_body_entered)
	PowerupDirector.register_pickup(self)


## Set the carried PickupKind. Called right after instantiation.
func configure(pickup_kind: int) -> void:
	kind = pickup_kind


func _physics_process(delta: float) -> void:
	_age_sec += delta
	if _age_sec >= _cfg().lifetime_sec:
		expired.emit()
		# No _picked_up guard: a same-frame body_entered after this tick still
		# wins (edge case 9) — queue_free only deletes at end of frame.
		queue_free()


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
