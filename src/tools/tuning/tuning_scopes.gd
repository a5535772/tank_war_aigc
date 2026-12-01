class_name TuningScopes
extends RefCounted

## Declarative catalog for the dev tuning panels (FEEL-04).
##
## Every tunable field of every config belongs to exactly one scope, and each
## scope carries its own persistence policy. A panel is then just "these scopes,
## under this key" and a tab is "this scope's groups" — no panel keeps a list of
## another panel's fields.
##
## Three scopes exist today:
##   feel     — FeelConfig presentation knobs, persisted to config/feel.tres
##   boiling  — FEEL-SPIKE-01 pitch scratch, SESSION-ONLY (F3 test bench)
##   magazine — MainGunConfig pacing, persisted to config/main_gun.tres

const FEEL_PATH := "res://config/feel.tres"
const GUN_PATH := "res://config/main_gun.tres"
const LOOP_PATH := "res://config/combat_loop.tres"

## Fields owned by the F3 bench as ephemeral scratch values. The feel scope
## excludes them from its rows and scrubs them back to defaults on save, so a
## value dragged in F3 can never reach config/feel.tres.
const BOILING_FIELDS: Array[String] = [
	"sfx_heat_per_hit",
	"sfx_heat_decay_per_sec",
	"sfx_pitch_ceiling",
	"sfx_heat_jitter",
	"sfx_boiling_default",
	"sfx_ding_volume",
]

## MainGunConfig knobs the feel panel exposes: magazine pacing only. Damage and
## bullet speed stay out on purpose — that panel is for feel, not balance.
const MAGAZINE_FIELDS: Array[String] = [
	"ammo_max", "ammo_regen_per_sec", "fire_cooldown",
]

## LOOP-01 energy knobs shown on F1's 战斗循环 tab. Skill knobs land here when
## LOOP-02..04 consume them.
const COMBAT_LOOP_FIELDS: Array[String] = [
	"charge_rate_per_sec", "duang_bonus_percent", "full_hold_sec",
	"first_drop_ratio", "decay_rate_per_sec", "max_level",
	"level_up_action_sec", "charge_stationary_speed_px",
	"charge_move_deadzone", "level_up_up_threshold",
	"fan_fire_shots", "fan_fire_spread_deg", "fan_fire_cast_sec",
	"ring_barrage_shots", "ring_barrage_range_px", "ring_barrage_cast_sec",
	"skill_seq_threshold", "skill_seq_window_sec", "skill_seq_buffer_sec",
	"skill_damage_mult",
	"blink_strike_distance_px", "blink_strike_duration_sec", "blink_strike_hits",
	"blink_strike_stop_px", "blink_strike_dash_sec",
	"blink_flash_side_offset_px", "blink_flash_up_offset_px",
	"overload_duration_sec", "overload_wave_interval_sec",
	"overload_wave_range_px", "overload_wave_hit_radius_px",
]

## The star ladder (FEEL-08), rendered as one 4-column table instead of eight
## loose sliders.
const STAR_FIELDS: Array[String] = [
	"fire_muzzle_particles_lv0", "fire_muzzle_particles_lv1",
	"fire_muzzle_particles_lv2", "fire_muzzle_particles_lv3",
	"fire_trail_ghosts_lv0", "fire_trail_ghosts_lv1",
	"fire_trail_ghosts_lv2", "fire_trail_ghosts_lv3",
]

## F1 tabs, in display order. A tab is a set of knob groups (and optionally one
## extra scope rendered whole); every feel-scope group must appear exactly once.
const PAGES := [
	{"id": &"fire", "title": "开炮 / 星级",
		"groups": [&"fire", &"trail"], "star": true, "extra_scope": &""},
	{"id": &"hit", "title": "命中",
		"groups": [&"hit"], "star": false, "extra_scope": &""},
	{"id": &"blink", "title": "疾影 / 演出",
		"groups": [&"blink"], "star": false, "extra_scope": &""},
	{"id": &"kill", "title": "击毁",
		"groups": [&"kill"], "star": false, "extra_scope": &""},
	{"id": &"touch", "title": "弹反 / 受伤 / 擦碰",
		"groups": [&"parry", &"hurt", &"impact"], "star": false, "extra_scope": &""},
	{"id": &"misc", "title": "音高 / 全局 / 弹药",
		"groups": [&"sfx", &"global"], "star": false, "extra_scope": &"magazine"},
	{"id": &"loop", "title": "战斗循环",
		"groups": [], "star": false, "extra_scope": &"combat_loop"},
]


## FeelConfig presentation knobs, minus the F3 scratch fields. Persisted.
static func feel(config: BaseConfig) -> TuningScope:
	var scope := TuningScope.new(&"feel", "手感", config, FEEL_PATH)
	scope.session_only_foreign = BOILING_FIELDS.duplicate()
	return scope


## The F3 bench's boiling-pitch scratch knobs. Never written to disk.
static func boiling(config: BaseConfig) -> TuningScope:
	var scope := TuningScope.new(&"boiling", "烧水实验", config)
	scope.only = BOILING_FIELDS.duplicate()
	return scope


## Main-gun magazine pacing. Persisted to its own file.
static func magazine(config: BaseConfig) -> TuningScope:
	var scope := TuningScope.new(&"magazine", "主炮弹药", config, GUN_PATH)
	scope.only = MAGAZINE_FIELDS.duplicate()
	return scope


## Combat Loop v2 energy/level knobs. Persisted to config/combat_loop.tres.
static func combat_loop(config: BaseConfig) -> TuningScope:
	var scope := TuningScope.new(&"combat_loop", "战斗循环", config, LOOP_PATH)
	scope.only = COMBAT_LOOP_FIELDS.duplicate()
	return scope


## Tab Dictionary by [param page_id], or an empty Dictionary when unknown.
static func page(page_id: StringName) -> Dictionary:
	for entry in PAGES:
		if entry.get("id", &"") == page_id:
			return entry
	return {}
