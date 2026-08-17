class_name WaveDefinition
extends Resource

## Pure data for a single wave (wave-system vertical slice).
##
## Wave composition: how many stationary red turrets, mobile EnemyTanks, and
## Bomber (自爆冲撞车) units to spawn. [spawn_delay] spaces the spawns inside
## the wave; [pre_wave_delay] is the banner/rest beat between the previous wave
## clear and this wave starting.
##
## Prototype-stage: waves are authored inline in arena.gd (constants). When
## the wave set stabilises, move these out to .tres files under res://config/.

@export var wave_number: int = 1
@export var turret_count: int = 0
@export var tank_count: int = 0
## Number of Bomber (自爆冲撞车) units in this wave.
@export var bomber_count: int = 0
## Gap (seconds) between spawns inside this wave.
@export var spawn_delay: float = 0.8
## Wait (seconds) before this wave starts spawning after the previous clear.
@export var pre_wave_delay: float = 2.0
## Preview line shown in the wave-transition banner ("⚠️ 警告 · ..."). Generic
## warning copy, authored here so it can be tuned without touching code.
@export var preview_hint: String = ""


## Total enemies spawned by this wave.
func total_enemies() -> int:
	return turret_count + tank_count + bomber_count
