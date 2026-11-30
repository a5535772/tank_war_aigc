class_name BenchManifest
extends Resource

## The test-bench manifest Resource (BENCH-01).
##
## res://config/levels/benches/bench_manifest.tres is one of these. Registering
## a new [BenchEntry] here is all it takes for a bench to appear in the debug
## main menu.

@export var entries: Array[BenchEntry] = []
