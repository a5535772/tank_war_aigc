class_name TestBenchDefinition
extends Resource

## Pure data for one reusable test bench (practice / verification level).
##
## A bench reuses the real Arena scene but spawns a single dummy target instead
## of waves, so feel and combat tuning can be iterated without touching campaign
## configs. Add a new bench by authoring one .tres and registering it in
## config/levels/benches/bench_manifest.tres — no code change required.

@export var bench_id: String = ""
@export var display_name: String = ""
@export var subtitle: String = ""
## Dummy spawn offset from the arena centre (arena floor is centred on origin).
@export var dummy_position: Vector2 = Vector2.ZERO
## Health used in normal (non-immortal) mode.
@export var dummy_health: int = 100
## Whether the bench starts in immortal mode (damage feedback plays, never dies).
@export var start_immortal: bool = true


## Return human-readable authoring errors (empty array when the bench is valid).
func validate() -> Array[String]:
	var errors: Array[String] = []
	if bench_id.is_empty():
		errors.append("bench_id must not be empty")
	if display_name.is_empty():
		errors.append("display_name must not be empty")
	if dummy_health < 1:
		errors.append("dummy_health must be >= 1")
	return errors
