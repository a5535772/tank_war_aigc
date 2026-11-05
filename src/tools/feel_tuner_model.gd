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

## Display order of prefix groups. Unknown prefixes are appended alphabetically
## so a new channel shows up without touching this list.
const GROUP_ORDER: Array[StringName] = [
	&"fire", &"hit", &"kill", &"impact", &"parry", &"hurt", &"global",
]

## Human labels for the known groups. Panels render Chinese through a
## SystemFont (same approach as HUD); unknown groups fall back to the prefix.
const GROUP_LABELS := {
	&"fire": "开炮 FEEL-01",
	&"hit": "命中 T1 FEEL-02",
	&"kill": "击毁 T2 FEEL-03",
	&"impact": "擦碰 T0",
	&"parry": "弹反 T3",
	&"hurt": "受伤 T3",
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


## Editable fields of [config] as dictionaries, in declaration order.
## Each entry: name, type, group, has_range, min, max, step, value.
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
			out.append(_group_entry(key, buckets[key]))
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
