class_name BenchEntry
extends Resource

## One row of res://config/levels/benches/bench_manifest.tres (BENCH-01).
##
## Maps a bench [key] to the TestBenchDefinition Resource at [path]. The main
## menu debug entry iterates these to build one button per bench.

## Bench key (matches the definition's bench_id, e.g. &"dummy_basic").
@export var key: StringName = &""

## Res:// path to the TestBenchDefinition .tres file.
@export var path: String = ""
