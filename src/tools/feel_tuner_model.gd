class_name FeelTunerModel
extends RefCounted

## Pure model behind the F1 feel tuning panel (FEEL-04 / ADR-0022).
##
## Discovers a config's editable `@export` fields, groups them by the
## `{tier}_{channel}_{property}` prefix ADR-0022 mandates, and applies clamped
## values back onto the live resource. No UI and no SceneTree access, so the
## whole thing is unit-tested headlessly.
##
## Live-edit works because `ConfigCatalog` caches the loaded `Resource`
## instance and `Feel` holds a pointer to that same instance: mutating it here
## changes the next `Feel` call with no notification plumbing.

## Where the panel writes tuned values back to.
const SAVE_PATH := "res://config/feel.tres"
const GUN_SAVE_PATH := "res://config/main_gun.tres"

## The only MainGunConfig knobs the panel exposes: magazine pacing. Damage and
## bullet speed stay out on purpose — this panel is for feel, not balance.
const GUN_FIELDS: Array[String] = ["ammo_max", "ammo_regen_per_sec", "fire_cooldown"]
const GUN_GROUP_LABEL := "主炮弹药"

## Display order of prefix groups. Unknown prefixes are appended alphabetically
## so a new channel shows up without touching this list.
const GROUP_ORDER: Array[StringName] = [
	&"fire", &"hit", &"kill", &"impact", &"parry", &"hurt", &"sfx", &"global",
]

## Chinese short name for every knob, shown above its English field name in the
## F1 panel. A missing entry falls back to the English name alone, so a new knob
## still appears (in English) before its translation lands — and the unit test
## `test_every_knob_has_a_chinese_label` fails until one is added.
const FIELD_LABELS := {
	# --- 开炮 FEEL-01 ---
	"fire_recoil_distance": "后坐距离",
	"fire_recoil_return_sec": "后坐回弹时长",
	"fire_muzzle_particles": "炮口焰粒子数",
	"fire_muzzle_color": "炮口焰颜色",
	"fire_muzzle_speed": "炮口焰速度",
	"fire_muzzle_cone": "炮口焰锥角",
	"fire_shake_intensity": "开炮震屏强度",
	"fire_shake_duration": "开炮震屏时长",
	"fire_shake_frequency": "开炮震屏频率",
	"fire_trail_color": "拖尾残影颜色",
	"fire_trail_ghosts": "拖尾残影数",
	"fire_trail_interval_sec": "拖尾残影间隔",
	"fire_trail_duration_sec": "拖尾持续时长",
	"fire_rumble_weak": "开炮弱震动",
	"fire_rumble_strong": "开炮强震动",
	"fire_rumble_duration": "开炮震动时长",
	# --- 星级手感 FEEL-08 ---
	"fire_star_particle_gain": "每级粒子增量",
	"fire_star_impact_gain": "每级冲击增量",
	"fire_star_spark_from": "火星起始星级(4=关)",
	"fire_star_spark_amount": "星级火星数",
	"fire_star_spark_speed": "星级火星速度",
	"fire_star_spark_cone": "星级火星锥角",
	"fire_star_spark_lifetime": "星级火星寿命",
	"fire_star_ring_from": "炮口环起始星级(4=关)",
	"fire_star_ring_radius": "炮口环半径",
	"fire_star_ring_spikes": "炮口环尖刺",
	"fire_star_ring_color": "炮口环颜色",
	"fire_star_beam_from": "光柱起始星级(4=关)",
	"fire_star_beam_amount": "光柱粒子数",
	"fire_star_beam_speed": "光柱速度",
	"fire_star_beam_cone": "光柱锥角",
	"fire_star_beam_lifetime": "光柱寿命",
	"fire_star_beam_color": "光柱颜色",
	"fire_trail_star_from": "拖尾加强起始星级(4=关)",
	"fire_trail_ghosts_star_bonus": "拖尾残影加成",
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
	# --- 烧水音高 FEEL-SPIKE-01 ---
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
}

## Human labels for the known groups. Panels render Chinese through a
## SystemFont (same approach as HUD); unknown groups fall back to the prefix.
const GROUP_LABELS := {
	&"fire": "开炮 FEEL-01",
	&"hit": "命中 T1 FEEL-02",
	&"kill": "击毁 T2 FEEL-03",
	&"impact": "擦碰 T0",
	&"parry": "弹反 T3",
	&"hurt": "受伤 T3",
	&"sfx": "音效随机",
	&"global": "全局 / 节流",
}

## Resource built-ins and the schema version are not tuning knobs.
const HIDDEN := [
	"version",
	"script",
	"resource_local_to_scene",
	"resource_path",
	"resource_name",
	"resource_scene_unique_id",
]

## Fields that live on F3 (bench panel) instead of F1. Their fields are still
## part of FeelConfig but the F1 panel must not render them.
const PANEL_F3_ONLY := [
	"sfx_heat_per_hit",
	"sfx_heat_decay_per_sec",
	"sfx_pitch_ceiling",
	"sfx_heat_jitter",
	"sfx_boiling_default",
	"sfx_ding_volume",
]


## Editable fields of [config] as dictionaries, in declaration order.
## Each entry: name, label, type, group, has_range, min, max, step, value.
## [code]label[/code] is the Chinese short name, or [code]name[/code] itself
## when no translation is registered yet.
func build_fields(config: BaseConfig) -> Array[Dictionary]:
	var fields: Array[Dictionary] = []
	if config == null:
		return fields
	for prop in config.get_property_list():
		var prop_name: String = String(prop.get("name", ""))
		if prop_name.is_empty() or HIDDEN.has(prop_name):
			continue
		var usage: int = int(prop.get("usage", 0))
		# Script variables only: this drops Resource's own properties.
		if (usage & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0:
			continue
		if (usage & PROPERTY_USAGE_EDITOR) == 0:
			continue
		fields.append(_field_from(config, prop))
	return fields


## Fields bucketed into display groups, ordered by [member GROUP_ORDER] then
## alphabetically for anything new. Entries: group, label, fields.
func grouped(fields: Array[Dictionary]) -> Array[Dictionary]:
	var buckets: Dictionary[StringName, Array] = {}
	for field in fields:
		var key := StringName(String(field.get("group", "")))
		if not buckets.has(key):
			buckets[key] = []
		buckets[key].append(field)

	var out: Array[Dictionary] = []
	var placed: Dictionary[StringName, bool] = {}
	for key in GROUP_ORDER:
		if buckets.has(key):
			# Filter out fields that belong on F3.
			var filtered: Array = []
			for field in buckets[key]:
				if not PANEL_F3_ONLY.has(field.name):
					filtered.append(field)
			if not filtered.is_empty():
				out.append(_group_entry(key, filtered))
			placed[key] = true

	var rest: Array[StringName] = []
	for key in buckets.keys():
		if not placed.has(key):
			rest.append(key)
	# Sort by String, not by StringName: Array.sort() leaves StringName order
	# unchanged, which made the "unknown prefixes are alphabetical" test pass or
	# fail depending on dictionary iteration order.
	rest.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	for key in rest:
		out.append(_group_entry(key, buckets[key]))
	return out


## The main-gun magazine knobs as a single panel group, in [member GUN_FIELDS]
## order. Bypasses prefix grouping: [code]fire_cooldown[/code] would otherwise
## land in the feel "fire" group.
func gun_group(config: BaseConfig) -> Dictionary:
	var picked: Array[Dictionary] = []
	var fields := build_fields(config)
	for wanted in GUN_FIELDS:
		for field in fields:
			if String(field.name) == wanted:
				picked.append(field)
				break
	return {"group": &"main_gun", "label": GUN_GROUP_LABEL, "fields": picked}


## Set [field_name] on [config], clamped to its declared range. Returns false
## when the field is unknown or not an editable script variable.
func apply(config: BaseConfig, field_name: String, value: Variant) -> bool:
	if config == null or not is_editable(config, field_name):
		return false
	var current: Variant = config.get(field_name)
	var range_info := _range_for(config, field_name)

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


## True when [field_name] is one of the fields [method build_fields] reports.
func is_editable(config: BaseConfig, field_name: String) -> bool:
	if config == null:
		return false
	for field in build_fields(config):
		if String(field.name) == field_name:
			return true
	return false


## Copy of every editable value, for the panel's Reset button.
func snapshot(config: BaseConfig) -> Dictionary:
	var out: Dictionary = {}
	for field in build_fields(config):
		out[String(field.name)] = field.value
	return out


## Restore a [method snapshot] without clamping (values came from the config).
func restore(config: BaseConfig, values: Dictionary) -> void:
	if config == null:
		return
	for key in values.keys():
		if is_editable(config, key):
			config.set(key, values[key])


## Persist tuned values back to [param path].
func save(config: BaseConfig, path: String = SAVE_PATH) -> Error:
	if config == null:
		return ERR_INVALID_PARAMETER
	return ResourceSaver.save(config, path, ResourceSaver.FLAG_CHANGE_PATH)


## Validation messages for the panel footer; empty means valid.
func errors(config: BaseConfig) -> Array[String]:
	if config == null:
		return []
	return config.validate()


# ---------------------------------------------------------------------------

func _field_from(config: BaseConfig, prop: Dictionary) -> Dictionary:
	var field_name: String = String(prop["name"])
	var field := {
		"name": field_name,
		"label": String(FIELD_LABELS.get(field_name, field_name)),
		"type": int(prop["type"]),
		"group": field_name.get_slice("_", 0),
		"has_range": false,
		"min": 0.0,
		"max": 0.0,
		"step": 1.0,
		"value": config.get(field_name),
	}
	if int(prop.get("hint", PROPERTY_HINT_NONE)) == PROPERTY_HINT_RANGE:
		# hint_string looks like "min,max,step[,or_greater|or_lesser]".
		var parts := String(prop.get("hint_string", "")).split(",")
		if parts.size() >= 2:
			field.has_range = true
			field.min = parts[0].to_float()
			field.max = parts[1].to_float()
			field.step = parts[2].to_float() if parts.size() > 2 else 1.0
	return field


func _range_for(config: BaseConfig, field_name: String) -> Dictionary:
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


func _group_entry(key: StringName, fields: Array) -> Dictionary:
	return {
		"group": key,
		"label": String(GROUP_LABELS.get(key, String(key))),
		"fields": fields,
	}
