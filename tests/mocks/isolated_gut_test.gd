extends GutTest

## Base class for all project *_test.gd files (TR-test-004 / CR-6a).
##
## Resets every stateful autoload in before_each so tests are order-independent
## and deterministic, and guarantees Engine.time_scale is restored in
## after_each so a hit-stop test cannot leave the harness frozen.
##
## framework_smoke_test.gd is the SOLE permitted exception that extends GutTest
## directly; every gameplay test must extend this.

func before_each() -> void:
	# Order mirrors autoload registration. Only autoloads that implement the
	# _test_reset() seam are touched (defensive — late-added autoloads without
	# the seam are skipped rather than crashing the whole suite).
	_reset_if_present("ConfigCatalog")
	_reset_if_present("CombatEventBus")
	_reset_if_present("InputReader")
	_reset_if_present("ExplosionSystem")
	_reset_if_present("Resources")
	_reset_if_present("PowerupDirector")
	_reset_if_present("AudioRack")
	_reset_if_present("Feel")


func after_each() -> void:
	# Never let a failed hit-stop test freeze the rest of the run.
	Engine.time_scale = 1.0


func _reset_if_present(autoload_name: String) -> void:
	var node: Node = get_node_or_null("/root/" + autoload_name)
	if node != null and node.has_method("_test_reset"):
		node._test_reset()
