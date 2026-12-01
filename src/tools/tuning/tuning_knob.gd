class_name TuningKnob
extends RefCounted

## One tunable value in a dev-tool panel, discovered from a config's
## `@export_range` metadata (ADR-0022: the range is the single source of truth
## for the Inspector, the panel and its clamping).
##
## A knob is a plain Dictionary so it can cross into the pure view layer without
## a SceneTree:
##
##   { name, label, type, group, has_range, min, max, step, value, default }
##
## `label` is the Chinese short name; when no translation is registered the knob
## falls back to its English name, so a new field always appears (in English)
## before its label lands — and `test_every_knob_has_a_chinese_label` fails until
## one is added.

## Resource built-ins and the schema version are not tuning knobs.
const HIDDEN := [
	"version",
	"script",
	"resource_local_to_scene",
	"resource_path",
	"resource_name",
	"resource_scene_unique_id",
]

## Display group of a knob, decided by name prefix. Ordered: the first matching
## rule wins, so sub-channels (fire_trail_) are split from their parent channel
## (fire_) without a second naming scheme.
const GROUP_RULES := [
	{"key": &"trail", "prefixes": ["fire_trail_"]},
	{"key": &"fire", "prefixes": ["fire_muzzle_", "fire_recoil_",
		"fire_shake_", "fire_rumble_"]},
	{"key": &"hit", "prefixes": ["hit_"]},
	{"key": &"kill", "prefixes": ["kill_"]},
	{"key": &"impact", "prefixes": ["impact_"]},
	{"key": &"parry", "prefixes": ["parry_"]},
	{"key": &"hurt", "prefixes": ["hurt_"]},
	{"key": &"sfx", "prefixes": ["sfx_"]},
	{"key": &"global", "prefixes": ["global_"]},
]

## Chinese short name for every knob. A missing entry falls back to the English
## name (see the class comment).
const LABELS := {
	# --- 开炮 FEEL-01 ---
	"fire_recoil_distance": "后坐距离",
	"fire_recoil_return_sec": "后坐回弹时长",
	"fire_muzzle_particles_lv0": "炮口焰粒子数 Lv0",
	"fire_muzzle_particles_lv1": "炮口焰粒子数 Lv1",
	"fire_muzzle_particles_lv2": "炮口焰粒子数 Lv2",
	"fire_muzzle_particles_lv3": "炮口焰粒子数 Lv3",
	"fire_muzzle_color": "炮口焰颜色",
	"fire_muzzle_speed": "炮口焰速度",
	"fire_muzzle_cone": "炮口焰锥角",
	"fire_shake_intensity": "开炮震屏强度",
	"fire_shake_duration": "开炮震屏时长",
	"fire_shake_frequency": "开炮震屏频率",
	"fire_trail_color": "拖尾残影颜色",
	"fire_trail_ghosts_lv0": "拖尾残影数 Lv0",
	"fire_trail_ghosts_lv1": "拖尾残影数 Lv1",
	"fire_trail_ghosts_lv2": "拖尾残影数 Lv2",
	"fire_trail_ghosts_lv3": "拖尾残影数 Lv3",
	"fire_trail_interval_sec": "拖尾残影间隔",
	"fire_trail_duration_sec": "拖尾持续时长",
	"fire_rumble_weak": "开炮弱震动",
	"fire_rumble_strong": "开炮强震动",
	"fire_rumble_duration": "开炮震动时长",
	# --- 命中 T1 FEEL-02 ---
	"hit_spark_amount": "命中火花数",
	"hit_spark_speed": "命中火花速度",
	"hit_spark_cone": "命中火花锥角",
	"hit_flash_duration": "命中闪白时长",
	"hit_shake_intensity": "命中震屏强度",
	"hit_shake_duration": "命中震屏时长",
	"hit_shake_frequency": "命中震屏频率",
	"hit_weakpoint_shake_mult": "弱点震屏倍率",
	"hit_stop_ms": "命中顿帧时长(毫秒)",
	"hit_flash_color": "命中闪白颜色",
	"hit_weakpoint_flash_color": "弱点闪白颜色",
	"hit_weakpoint_spark_mult": "弱点火花倍率",
	"hit_jelly_amount": "命中挤压幅度",
	"hit_jelly_duration": "命中挤压时长",
	"hit_jelly_frequency": "命中挤压频率",
	"hit_jelly_decay": "命中挤压收敛",
	"hit_rumble_weak": "命中弱震动",
	"hit_rumble_strong": "命中强震动",
	"hit_rumble_duration": "命中震动时长",
	# --- 音效随机 ADR-0022 §4 ---
	"sfx_pitch_min": "音高下限",
	"sfx_pitch_max": "音高上限",
	# --- 烧水音高 FEEL-SPIKE-01（F3 试验台，仅本次运行）---
	"sfx_heat_per_hit": "每发热量",
	"sfx_heat_decay_per_sec": "热量冷却速率",
	"sfx_pitch_ceiling": "音高天花板",
	"sfx_heat_jitter": "热度抖动",
	"sfx_boiling_default": "默认烧水音高",
	"sfx_ding_volume": "叮声最大音量",
	# --- 击毁 T2 FEEL-03 ---
	"kill_burst_amount": "击毁爆散粒子数",
	"kill_burst_color": "击毁爆散颜色",
	"kill_reference_radius": "爆散基准半径",
	"kill_shake_intensity": "击毁震屏强度",
	"kill_shake_duration": "击毁震屏时长",
	"kill_shake_frequency": "击毁震屏频率",
	"kill_stop_ms": "击毁顿帧时长(毫秒)",
	"kill_impact_ring_radius": "击毁冲击环半径",
	"kill_impact_ring_spikes": "击毁冲击环尖刺",
	"kill_impact_ring_color": "击毁冲击环颜色",
	"kill_zoom_factor": "击毁推拉倍率",
	"kill_zoom_duration": "击毁推拉时长",
	"kill_duck_db": "击毁音乐duck",
	"kill_duck_duration": "击毁duck时长",
	"kill_rumble_weak": "击毁弱震动",
	"kill_rumble_strong": "击毁强震动",
	"kill_rumble_duration": "击毁震动时长",
	# --- 弹反 T3 ---
	"parry_burst_amount": "弹反爆散粒子数",
	"parry_color": "弹反颜色",
	"parry_shake_intensity": "弹反震屏强度",
	"parry_shake_duration": "弹反震屏时长",
	"parry_shake_frequency": "弹反震屏频率",
	# --- 受伤 T3 ---
	"hurt_shake_intensity": "受伤震屏强度",
	"hurt_shake_duration": "受伤震屏时长",
	"hurt_shake_frequency": "受伤震屏频率",
	"hurt_flash_color": "受伤闪红颜色",
	"hurt_flash_duration": "受伤闪红时长",
	# --- 擦碰 T0 ---
	"impact_spark_amount": "擦碰火花数",
	"impact_spark_speed": "擦碰火花速度",
	"impact_spark_cone": "擦碰火花锥角",
	# --- 全局 ---
	"global_slow_scale": "慢镜时间缩放",
	# --- 主炮弹药 (MainGunConfig) ---
	"ammo_max": "弹匣容量",
	"ammo_regen_per_sec": "每秒回弹数",
	"fire_cooldown": "连发间隔(秒)",
	# --- 战斗循环 LOOP-01 (CombatLoopConfig) ---
	"charge_rate_per_sec": "充能速率(%/秒)",
	"duang_bonus_percent": "弹反充能(%)",
	"full_hold_sec": "满槽维持(秒)",
	"first_drop_ratio": "满槽掉落比例",
	"decay_rate_per_sec": "衰减速率(%/秒)",
	"max_level": "等级上限",
	"level_up_action_sec": "升阶动作时长",
	"charge_stationary_speed_px": "充能静止速度阈值",
	"charge_move_deadzone": "充能移动死区",
	"level_up_up_threshold": "上推判定阈值",
	# --- 必杀技 LOOP-02.. (CombatLoopConfig) ---
	"fan_fire_shots": "扇火发数",
	"fan_fire_spread_deg": "扇火总角度",
	"fan_fire_cast_sec": "扇火动作锁",
	"ring_barrage_shots": "八方发数",
	"ring_barrage_range_px": "八方射程",
	"ring_barrage_cast_sec": "八方动作锁",
	"skill_seq_threshold": "序列输入阈值",
	"skill_seq_window_sec": "序列输入窗口",
	"skill_seq_buffer_sec": "序列方向缓冲时长",
	"skill_damage_mult": "技能伤害倍率",
	"blink_strike_distance_px": "疾影冲刺距离",
	"blink_strike_duration_sec": "疾影演出时长",
	"blink_strike_hits": "疾影伤害段数",
	"blink_strike_stop_px": "疾影停位距离",
	"blink_strike_dash_sec": "疾影冲刺位移时长",
	"blink_flash_side_offset_px": "疾影侧向偏移",
	"blink_flash_up_offset_px": "疾影上方偏移",
	# --- 疾影演出 LOOP-02 (FeelConfig) ---
	"blink_ghost_count": "疾影残影数量",
	"blink_ghost_lifetime_sec": "疾影残影寿命",
	"blink_ghost_alpha": "疾影残影不透明度",
	"blink_ghost_color": "疾影残影颜色",
	"blink_muzzle_offset_px": "疾影炮口偏移",
	"blink_flare_scale": "疾影枪口光斑缩放",
	"blink_shot_travel_sec": "疾影子弹飞行时长",
	"blink_shot_flare_sec": "疾影枪口光斑时长",
	"blink_shot_spark_amount": "疾影命中火花数",
	"blink_charge_sec": "疾影蓄能时长",
	"blink_finisher_scale": "疾影收尾爆闪倍率",
	"blink_finisher_sec": "疾影收尾爆闪时长",
	"blink_finisher_shake_intensity": "疾影收尾震屏强度",
	"blink_settle_spark_amount": "疾影结算火花数",
	"blink_settle_shake_intensity": "疾影结算震屏强度",
	"blink_settle_stop_ms": "疾影结算顿帧(毫秒)",
	"overload_duration_sec": "破军持续时长",
	"overload_wave_interval_sec": "破军冲击波间隔",
	"overload_wave_range_px": "破军冲击波射程",
	"overload_wave_hit_radius_px": "破军冲击波宽度",
}

## Human title for each group, rendered as the panel's section header.
const GROUP_TITLES := {
	&"fire": "开炮 FEEL-01",
	&"trail": "子弹拖尾 FEEL-07",
	&"hit": "命中 T1 FEEL-02",
	&"kill": "击毁 T2 FEEL-03",
	&"impact": "擦碰 T0",
	&"parry": "弹反 T3",
	&"hurt": "受伤 T3",
	&"sfx": "音效",
	&"blink": "疾影演出 LOOP-02",
	&"global": "全局 / 节流",
}

## Cached script-default snapshots, keyed by script path (see default_value).
static var _defaults_cache: Dictionary = {}


## Every editable field of [param config] as a knob Dictionary, in declaration
## order. Fields are discovered from script variables carrying
## PROPERTY_USAGE_EDITOR, so Resource's own properties never leak in.
static func build_all(config: BaseConfig) -> Array[Dictionary]:
	var knobs: Array[Dictionary] = []
	if config == null:
		return knobs
	for prop in config.get_property_list():
		var prop_name: String = String(prop.get("name", ""))
		if prop_name.is_empty() or HIDDEN.has(prop_name):
			continue
		var usage: int = int(prop.get("usage", 0))
		if (usage & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0:
			continue
		if (usage & PROPERTY_USAGE_EDITOR) == 0:
			continue
		knobs.append(build(config, prop))
	return knobs


## One knob Dictionary from a property-list entry.
static func build(config: BaseConfig, prop: Dictionary) -> Dictionary:
	var field_name: String = String(prop["name"])
	var knob := {
		"name": field_name,
		"label": String(LABELS.get(field_name, field_name)),
		"type": int(prop["type"]),
		"group": group_for(field_name),
		"has_range": false,
		"min": 0.0,
		"max": 0.0,
		"step": 1.0,
		"value": config.get(field_name),
		"default": default_value(config, field_name),
	}
	var range_info := range_for(config, field_name)
	knob.has_range = bool(range_info.get("has_range", false))
	knob.min = float(range_info.get("min", 0.0))
	knob.max = float(range_info.get("max", 0.0))
	knob.step = float(range_info.get("step", 1.0))
	return knob


## Display group for [param field_name], from [constant GROUP_RULES]; anything
## unmatched falls back to its prefix token so a new channel still groups.
static func group_for(field_name: String) -> StringName:
	for rule in GROUP_RULES:
		for prefix: String in rule.get("prefixes", []):
			if field_name.begins_with(prefix):
				return rule.get("key", &"")
	return StringName(field_name.get_slice("_", 0))


## Set [param field_name] on [param config], clamped to its declared range.
## Returns false when the field is unknown or not an editable script variable.
static func apply(config: BaseConfig, field_name: String, value: Variant) -> bool:
	if config == null or not has_knob(config, field_name):
		return false
	var current: Variant = config.get(field_name)
	var range_info := range_for(config, field_name)

	if typeof(current) == TYPE_INT:
		var as_int: int = int(round(float(value)))
		if range_info.has_range:
			as_int = clampi(as_int, int(range_info.min), int(range_info.max))
		config.set(field_name, as_int)
		return true
	if typeof(current) == TYPE_FLOAT:
		var as_float: float = float(value)
		if range_info.has_range:
			as_float = clampf(as_float, range_info.min, range_info.max)
		config.set(field_name, as_float)
		return true
	config.set(field_name, value)
	return true


## True when [param field_name] is an editable knob of [param config].
static func has_knob(config: BaseConfig, field_name: String) -> bool:
	if config == null:
		return false
	for prop in config.get_property_list():
		if String(prop.get("name", "")) != field_name:
			continue
		var usage: int = int(prop.get("usage", 0))
		if HIDDEN.has(field_name):
			return false
		if (usage & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0:
			return false
		return (usage & PROPERTY_USAGE_EDITOR) != 0
	return false


## Value a knob carries before anyone tunes it: a fresh instance of the config's
## script. Used for per-knob reset and for scrubbing session-only fields on save.
##
## Cached per script because panels rebuild knob lists on every edit tick; one
## new() per field per frame would be pointless churn.
static func default_value(config: BaseConfig, field_name: String) -> Variant:
	var script: Script = config.get_script() as Script
	if script == null:
		return config.get(field_name)
	var defaults := _defaults_for(script)
	if defaults.has(field_name):
		return defaults[field_name]
	return config.get(field_name)


static func _defaults_for(script: Script) -> Dictionary:
	var key: String = script.resource_path
	if key.is_empty():
		key = "id:%d" % script.get_instance_id()
	if _defaults_cache.has(key):
		return _defaults_cache[key]
	var fresh: Variant = script.new()
	var out: Dictionary = {}
	if fresh != null:
		for prop in fresh.get_property_list():
			var prop_name := String(prop.get("name", ""))
			if prop_name.is_empty() or HIDDEN.has(prop_name):
				continue
			if (int(prop.get("usage", 0)) & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0:
				continue
			out[prop_name] = fresh.get(prop_name)
	_defaults_cache[key] = out
	return out


## Panel readout string for [param value]: colour as hex, int as-is, float to
## three decimals (matching the ranges the knobs declare).
static func format(value: Variant) -> String:
	if value is Color:
		return (value as Color).to_html(false)
	if typeof(value) == TYPE_INT:
		return str(int(value))
	if typeof(value) == TYPE_FLOAT:
		return "%.3f" % float(value)
	return str(value)


## Range metadata for [param field_name] as
## {has_range, min, max, step}.
static func range_for(config: BaseConfig, field_name: String) -> Dictionary:
	for prop in config.get_property_list():
		if String(prop.get("name", "")) != field_name:
			continue
		if int(prop.get("hint", PROPERTY_HINT_NONE)) != PROPERTY_HINT_RANGE:
			return {"has_range": false}
		var parts := String(prop.get("hint_string", "")).split(",")
		if parts.size() < 2:
			return {"has_range": false}
		return {
			"has_range": true,
			"min": parts[0].to_float(),
			"max": parts[1].to_float(),
			"step": parts[2].to_float() if parts.size() > 2 else 1.0,
		}
	return {"has_range": false}
