extends ConfigReader

## Production ConfigCatalog autoload (ADR-0001) — must be the FIRST autoload.
##
## Loads res://config/catalog_manifest.tres at startup and serves configs by
## StringName key. Phase-0 minimal build: synchronous load, typed get, has,
## list, and a set_provider()/test seam. The heavy machinery (CSV pipeline,
## LKG safe-defaults, ConfigModifierEngine, schema migration) is deferred and
## grows in when a system needs it.

## Fires once the catalog has finished loading (state == READY or FAILED).
signal ready_completed()

const MANIFEST_PATH := "res://config/catalog_manifest.tres"

var _entries: Dictionary[StringName, BaseConfig] = {}
var _state: int = State.LOADING
var _provider: ConfigReader = null


func _ready() -> void:
	# The catalog is its own provider by default. Tests may inject a different
	# one via set_provider() before _ready runs (autoloads construct early); if
	# one is already injected, respect it.
	if _provider == null:
		_provider = self
	_load_manifest()


## Returns true when the catalog is ready (convenience for await_ready).
func is_ready() -> bool:
	return _state != State.LOADING


## Returns a Signal emitted when loading completes. Lets consumers
## `await ConfigCatalog.await_ready()` regardless of current state.
func await_ready() -> Signal:
	return ready_completed


func get_typed(key: StringName, expected: Script) -> BaseConfig:
	if _provider != self:
		return _provider.get_typed(key, expected)
	return _entries.get(key, null)


func get_list(key: StringName, row_expected: Script) -> Array[BaseConfig]:
	# No list configs in phase 0; list keys are introduced with the first
	# table-driven system. Seam kept for ADR-0001 parity; always empty for now.
	if _provider != self:
		return _provider.get_list(key, row_expected)
	if not _entries.has(key):
		return []
	return []


func has(key: StringName) -> bool:
	if _provider != self:
		return _provider.has(key)
	return _entries.has(key)


func list_all() -> Array[StringName]:
	if _provider != self:
		return _provider.list_all()
	var keys: Array[StringName] = []
	for k in _entries.keys():
		keys.append(k)
	return keys


func state() -> int:
	return _state


# ---------------------------------------------------------------------------
# Test seams (ADR-0001 D6/D7). _test_* is reserved for tests; production code
# must never call it.

## Replace the backing provider with a test double. Pass null to restore self.
func set_provider(reader: ConfigReader) -> void:
	_provider = reader
	if reader != null and reader != self:
		_entries.clear()
		_state = reader.state()


## Reset to a pristine, freshly-loaded catalog (TR-test-004). Reloading the
## manifest (rather than leaving it empty) means real components added to the
## tree by tests resolve their typed configs instead of warning and silently
## falling back to defaults. Does not clear static ConfigKeys.
func _test_reset() -> void:
	_entries.clear()
	_provider = self
	_load_manifest()


# ---------------------------------------------------------------------------

func _load_manifest() -> void:
	# An injected provider owns loading in tests.
	if _provider != self:
		_state = _provider.state()
		ready_completed.emit()
		return

	if not ResourceLoader.exists(MANIFEST_PATH):
		# Empty catalog is valid in phase 0 (no configs authored yet).
		_state = State.READY
		ready_completed.emit()
		return

	var manifest: Resource = load(MANIFEST_PATH)
	if manifest == null or not (manifest is CatalogManifest):
		push_error("ConfigCatalog: manifest missing or not a CatalogManifest: %s" % MANIFEST_PATH)
		_state = State.FAILED
		ready_completed.emit()
		return

	for entry in (manifest as CatalogManifest).entries:
		if entry.key == &"":
			push_error("ConfigCatalog: manifest entry with empty key skipped")
			continue
		var cfg: Resource = load(entry.path)
		if cfg == null or not (cfg is BaseConfig):
			push_error("ConfigCatalog: failed to load config for key %s at %s" % [entry.key, entry.path])
			continue
		_entries[entry.key] = cfg as BaseConfig

	_state = State.READY
	ready_completed.emit()
