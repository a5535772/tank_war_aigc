class_name ExplosionConfig
extends BaseConfig

## Data-driven config for Explosions (#5) per ADR-0013 and explosions GDD.
##
## All numeric values come from explosions.tres. Schema version starts at 1.
## Fields map directly to the GDD tuning table; names match the document for
## designer traceability.

# --- Damage & radius (Core Rules 1-3) ---
## Pixel radius of the damage zone. Safe range: 48-256.
@export var explosion_radius: float = 120.0
## Base damage at the center before F-7 falloff. Safe range: 10-200.
@export var base_damage: float = 50.0
## Inner ring multiplier: d ≤ explosion_radius * inner_ratio ⇒ full damage.
## Owned by Damage Resolution (#12) F-7; stored here so both systems share one
## source of truth. Safe range: 0.5-0.95.
@export var explosion_inner_ratio: float = 0.8

# --- Chain propagation (Core Rules 4-6) ---
## Pixel radius within which a neighboring explosive is reachable.
## 0 = no chaining. Safe range: 0-256.
@export var chain_radius: float = 200.0
## Maximum BFS hop depth (source = 0, children depth 1..max). Safe range: 0-8.
@export var max_chain_depth: int = 4
## Hard cap on total barrels detonated in one chain (phase 2). Safe range: 8-128.
@export var max_total_explosions_per_chain: int = 32

# --- Fuse-walk timing (vertical-slice main.gd:55-63) ---
## Wind-up (seconds) a player-ignited source barrel fuses before blowing.
## Gives a readable beat before the chain starts walking. Safe range: 0-1.
@export var fuse_warn_sec: float = 0.22
## Base hop delay (seconds) for each chain barrel, scaled by its distance from
## the blowing barrel: hop = fuse_hop_delay_sec * clamp(d/chain_radius, 0.3, 1.0)
## (~39-130ms), so the blast visibly WALKS along a line instead of all popping.
## Safe range: 0-0.5.
@export var fuse_hop_delay_sec: float = 0.13

# --- Performance budgets (Core Rules 7-9) ---
## Max occlusion raycasts per single explosion. Candidates beyond this skip
## occlusion and are treated as visible (perf tradeoff). Safe range: 0-32.
@export var max_raycasts_per_explosion: int = 8
## Hard cap on total raycasts across all chains in one frame. Safe range: 64-2048.
@export var max_total_raycasts_per_frame: int = 512
## Hard cap on intersect_shape calls per frame. Invariant: ≥ max_total + margin.
## Safe range: 32-64.
@export var max_intersect_shapes_per_frame: int = 48
## Max damage-event signal dispatches per frame. Overflow drains next frame −100.
## Damage VALUES are never clipped — only signal dispatch is deferred. Safe range: 64-512.
@export var max_damage_dispatch_per_frame: int = 128

# --- Hit-stop & screen shake (Core Rules 10-11) ---
## Global slow-mo duration in ms (0.8× time_scale) on kill or ≥2 enemies hit.
## Safe range: 0-120.
@export var hitstop_ms: int = 60
## Screen shake magnitude in px (±). Safe range: 0-12.
@export var shake_magnitude: float = 5.0
## Screen shake duration in ms. Safe range: 100-600.
@export var shake_duration: int = 300

# --- VFX / audio budgets (deferred to VFX #24 / Audio #23, stored here
#     so ExplosionSystem can enforce caps) ---
@export var max_concurrent_explosions: int = 8
@export var max_alive_particles: int = 1536
@export var max_scorch_decals: int = 128
@export var max_real_booms: int = 6

# --- Feature toggles ---
## When true, barrels that are occluded by WALLS layer take no damage and are
## excluded from the chain graph.
@export var occlusion_raycast: bool = true

# --- Photosafety (Core Rule VI, deferred to cross-system PhotosafetyBudget) ---
## Fraction of the screen area above which chain brightness rolloff activates.
@export var large_chain_area_threshold: float = 0.10


func validate() -> Array[String]:
	var errors: Array[String] = []
	# AC-Exp-21 boundary clamping.
	if explosion_radius < 2.0:
		errors.append("explosion_radius must be >= 2.0 (EPSILON guard)")
	if explosion_radius > 256.0:
		errors.append("explosion_radius must be <= 256")
	if base_damage < 0.0:
		errors.append("base_damage must be >= 0")
	if base_damage > 200.0:
		errors.append("base_damage must be <= 200")
	if explosion_inner_ratio < 0.5 or explosion_inner_ratio > 0.95:
		errors.append("explosion_inner_ratio must be in [0.5, 0.95]")
	if chain_radius < 0.0:
		errors.append("chain_radius must be >= 0 (0 = no chaining)")
	if chain_radius > 256.0:
		errors.append("chain_radius must be <= 256")
	if max_chain_depth < 0:
		errors.append("max_chain_depth must be >= 0")
	if max_chain_depth > 8:
		errors.append("max_chain_depth must be <= 8")
	if fuse_warn_sec < 0.0:
		errors.append("fuse_warn_sec must be >= 0")
	if fuse_hop_delay_sec < 0.0:
		errors.append("fuse_hop_delay_sec must be >= 0")
	if max_total_explosions_per_chain < 1:
		errors.append("max_total_explosions_per_chain must be >= 1")
	if max_total_explosions_per_chain > 128:
		errors.append("max_total_explosions_per_chain must be <= 128")
	if max_raycasts_per_explosion < 0:
		errors.append("max_raycasts_per_explosion must be >= 0")
	if max_total_raycasts_per_frame < 64:
		errors.append("max_total_raycasts_per_frame must be >= 64")
	if max_intersect_shapes_per_frame < max_total_explosions_per_chain:
		errors.append("max_intersect_shapes_per_frame must be >= max_total_explosions_per_chain (invariant)")
	if max_damage_dispatch_per_frame < 64:
		errors.append("max_damage_dispatch_per_frame must be >= 64")
	if hitstop_ms < 0:
		errors.append("hitstop_ms must be >= 0")
	if shake_magnitude < 0.0:
		errors.append("shake_magnitude must be >= 0")
	return errors
