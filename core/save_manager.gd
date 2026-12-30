extends Node
## A verified temporary file replaces the primary only after the previous valid run is backed up.

const SAVE_PATH: String = "user://last_minibus_save.json"
const BACKUP_PATH: String = SAVE_PATH + ".bak"
const TEMP_PATH: String = SAVE_PATH + ".tmp"
const SCHEMA_VERSION: int = 1


func has_save() -> bool:
	return not load_game().is_empty()


func save_game(state_dict: Dictionary) -> bool:
	var state: Dictionary = state_dict.duplicate(true)
	if not state.has("version"):
		state["version"] = SCHEMA_VERSION
	if not _valid_schema(state):
		return false
	var file: FileAccess = FileAccess.open(TEMP_PATH, FileAccess.WRITE)
	if file == null:
		return false
	var written: bool = file.store_string(JSON.stringify(state, "\t", true, true))
	file.close()
	if not written or _read(TEMP_PATH).is_empty():
		return false
	if not _read(SAVE_PATH).is_empty():
		if DirAccess.rename_absolute(SAVE_PATH, BACKUP_PATH) != OK:
			return false
	return DirAccess.rename_absolute(TEMP_PATH, SAVE_PATH) == OK


func load_game() -> Dictionary:
	var state: Dictionary = _read(SAVE_PATH)
	return _read(BACKUP_PATH) if state.is_empty() else state


func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var json: JSON = JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return {}
	var state: Dictionary = json.data
	return state if _valid_schema(state) else {}


func _valid_schema(state: Dictionary) -> bool:
	if typeof(state.get("version")) not in [TYPE_INT, TYPE_FLOAT] or state["version"] != SCHEMA_VERSION or not state.has("world_seed"):
		return false
	for key: String in ["world_seed", "distance_meters", "checkpoint_meters", "rubles", "time_of_day_hours"]:
		if state.has(key) and (typeof(state[key]) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(state[key]))):
			return false
	for key: String in ["vehicle", "player", "visited_chunk_states", "active_effects"]:
		if state.has(key) and not state[key] is Dictionary:
			return false
	var player: Dictionary = state.get("player", {})
	if not player.get("inventory", []) is Array or not player.get("held_item", {}) is Dictionary:
		return false
	var vehicle: Dictionary = state.get("vehicle", {})
	if not vehicle.get("parts", {}) is Dictionary or not state.get("loose_items", []) is Array:
		return false
	for entry: Variant in state.get("loose_items", []):
		if not entry is Dictionary or not entry.get("pos") is Array or not entry.get("rot", []) is Array:
			return false
	for effect: Variant in state.get("active_effects", {}).values():
		if not effect is Dictionary or not effect.get("metadata", {}) is Dictionary:
			return false
	return true


func delete_save() -> void:
	for path: String in [SAVE_PATH, BACKUP_PATH, TEMP_PATH]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
