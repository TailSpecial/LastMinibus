extends Node
## Autoload: GameManager
const Database = preload("res://items/item_database.gd")
const Pickup = preload("res://items/item_instance.gd")
const SignalHub = preload("res://core/event_bus.gd")
const SaveStore = preload("res://core/save_manager.gd")

@onready var events: SignalHub = get_node("/root/EventBus")
@onready var _saves: SaveStore = get_node("/root/SaveManager")

var current_state: Contracts.GameState = Contracts.GameState.MAIN_MENU
var world_seed: int = 20340404
var world_origin_offset_z: float = 0.0
var distance_meters: float = 0.0
var checkpoint_meters: float = Contracts.MVP_CHECKPOINT_DISTANCE_M
var checkpoint_reached_flag: bool = false
var rubles: int = 350
var elapsed_seconds: float = 0.0
var time_of_day_hours: float = 17.5
var active_effects: Dictionary = {} # effect_id: StringName -> Dictionary
var active_vehicle: Node = null
var local_player: Node = null
var pending_load_data: Dictionary = {}:
	set(value):
		pending_load_data = value
		if not value.is_empty():
			restore_run_state(value)
			pending_load_data["visited_chunk_states"] = visited_chunk_states.duplicate(true)
var _loose_items: Array = []
var visited_chunk_states: Dictionary = {} # chunk_idx: int -> Dictionary


func set_game_state(new_state: Contracts.GameState) -> void:
	if current_state == new_state:
		return
	var old_state: Contracts.GameState = current_state
	current_state = new_state
	if new_state == Contracts.GameState.PLAYING and not pending_load_data.is_empty():
		restore_pending_state()
	if new_state == Contracts.GameState.PLAYING and not _loose_items.is_empty():
		_restore_loose_items()
	events.game_state_changed.emit(old_state, new_state)


func reset_run(new_seed: int = 20340404) -> void:
	world_seed = new_seed
	world_origin_offset_z = 0.0
	distance_meters = 0.0
	checkpoint_meters = Contracts.MVP_CHECKPOINT_DISTANCE_M
	checkpoint_reached_flag = false
	rubles = 350
	elapsed_seconds = 0.0
	time_of_day_hours = 17.5
	active_vehicle = null
	local_player = null
	for key: Variant in active_effects.keys():
		clear_effect(StringName(key))
	visited_chunk_states.clear()
	pending_load_data.clear()
	_loose_items.clear()
	events.distance_updated.emit(distance_meters, checkpoint_meters)
	events.rubles_changed.emit(rubles)


func update_distance(meters: float) -> void:
	var clamped: float = maxf(distance_meters, maxf(0.0, meters))
	if absf(clamped - distance_meters) >= 0.25 or (not checkpoint_reached_flag and clamped >= checkpoint_meters):
		distance_meters = clamped
		events.distance_updated.emit(distance_meters, checkpoint_meters)
		if not checkpoint_reached_flag and distance_meters >= checkpoint_meters:
			complete_checkpoint_victory("КПП «Подъезд к Нормальску» (5 км)")


func complete_checkpoint_victory(checkpoint_name: String = "КПП «Подъезд к Нормальску» (5 км)") -> bool:
	if checkpoint_reached_flag:
		return false
	checkpoint_reached_flag = true
	events.checkpoint_reached.emit(distance_meters, checkpoint_name)
	events.session_ended.emit(true, "Вы доехали до %s! Дальнейшие 995 км открыты для свободной езды." % checkpoint_name)
	set_game_state(Contracts.GameState.VICTORY)
	return true


func add_rubles(delta: int) -> void:
	rubles = maxi(0, rubles + delta)
	events.rubles_changed.emit(rubles)


func apply_effect(effect_id: StringName, title: String, reason: String, duration: float, counterplay_hint: String = "", metadata: Dictionary = {}) -> void:
	active_effects[effect_id] = {
		"id": effect_id,
		"title": title,
		"reason": reason,
		"remaining": duration,
		"duration": duration,
		"counterplay_hint": counterplay_hint,
		"metadata": metadata,
	}
	events.active_effect_started.emit(effect_id, title, reason, duration, counterplay_hint)


func clear_effect(effect_id: StringName) -> void:
	if active_effects.has(effect_id):
		active_effects.erase(effect_id)
		events.active_effect_ended.emit(effect_id)


func has_effect(effect_id: StringName) -> bool:
	return active_effects.has(effect_id)


func _process(delta: float) -> void:
	if current_state != Contracts.GameState.PLAYING:
		return
	elapsed_seconds += delta
	time_of_day_hours = fmod(time_of_day_hours + delta * 0.015, 24.0)
	var expired: Array[StringName] = []
	for key: Variant in active_effects.keys():
		var eff_id: StringName = StringName(key)
		var entry: Dictionary = active_effects[eff_id]
		var dur: float = float(entry.get("duration", 0.0))
		if dur > 0.0:
			var rem: float = float(entry.get("remaining", 0.0)) - delta
			entry["remaining"] = rem
			if rem <= 0.0:
				expired.append(eff_id)
	for eff_id: StringName in expired:
		clear_effect(eff_id)


func register_vehicle(vehicle: Node) -> void:
	if active_vehicle == vehicle:
		return
	active_vehicle = vehicle
	events.vehicle_registered.emit(vehicle)


func register_local_player(player: Node) -> void:
	if local_player == player:
		return
	local_player = player
	events.local_player_registered.emit(player)


func collect_save_data() -> Dictionary:
	var origin_z: float = world_origin_offset_z
	var world_root: Node = get_tree().get_first_node_in_group("world_root")
	if is_instance_valid(world_root):
		var cm: Variant = world_root.get("chunk_manager")
		if cm is Node and is_instance_valid(cm as Node):
			origin_z = float((cm as Node).get("world_origin_offset_z"))
			world_origin_offset_z = origin_z
	var data: Dictionary = {
		"version": 1,
		"world_seed": world_seed,
		"world_origin_offset_z": origin_z,
		"distance_meters": distance_meters,
		"checkpoint_meters": checkpoint_meters,
		"checkpoint_reached": checkpoint_reached_flag,
		"rubles": rubles,
		"elapsed_seconds": elapsed_seconds,
		"time_of_day_hours": time_of_day_hours,
		"visited_chunk_states": visited_chunk_states.duplicate(true),
		"active_effects": active_effects.duplicate(true),
		"loose_items": _collect_loose_items(),
	}
	if is_instance_valid(active_vehicle) and active_vehicle.has_method("serialize_state"):
		data["vehicle"] = active_vehicle.call("serialize_state")
	if is_instance_valid(local_player) and local_player.has_method("serialize_state"):
		data["player"] = local_player.call("serialize_state")
	return data


func save_singleplayer() -> bool:
	return _saves.save_game(collect_save_data())


func get_effect_remaining(effect_id: StringName) -> float:
	var effect: Dictionary = active_effects.get(effect_id, {})
	return float(effect.get("remaining", 0.0))


func get_effect_metadata(effect_id: StringName) -> Dictionary:
	var effect: Dictionary = active_effects.get(effect_id, {})
	return effect.get("metadata", {})


func get_formatted_time() -> String:
	var total: int = maxi(0, int(floor(elapsed_seconds)))
	var mins: int = total / 60
	var secs: int = total % 60
	return "%02d:%02d" % [mins, secs]


func get_luck_bonus() -> float:
	if is_instance_valid(active_vehicle) and active_vehicle.has_method("get_luck_bonus"):
		return float(active_vehicle.call("get_luck_bonus"))
	return 0.0


## Last resort for an empty tank. Never removes existing fuel or awards money.
func grant_emergency_fuel(liters: float = 5.0) -> float:
	if not is_instance_valid(active_vehicle) or not active_vehicle.has_method("try_refuel"):
		return 0.0
	var telemetry: Dictionary = active_vehicle.call("get_telemetry")
	if float(telemetry.get("fuel", 0.0)) > 0.01:
		return 0.0
	var amount: float = float(active_vehicle.call("try_refuel", clampf(liters, 0.0, 5.0)))
	if amount > 0.0:
		events.notification_posted.emit("Аварийный запас", "В бак долили %.1f л." % amount, "info", "МЧС")
	return amount


func restore_run_state(data: Dictionary) -> void:
	_loose_items = data.get("loose_items", []).duplicate(true)
	world_seed = int(data.get("world_seed", world_seed))
	world_origin_offset_z = float(data.get("world_origin_offset_z", 0.0))
	distance_meters = maxf(0.0, float(data.get("distance_meters", 0.0)))
	checkpoint_meters = float(data.get("checkpoint_meters", Contracts.MVP_CHECKPOINT_DISTANCE_M))
	checkpoint_reached_flag = bool(data.get("checkpoint_reached", distance_meters >= checkpoint_meters))
	rubles = maxi(0, int(data.get("rubles", 350)))
	elapsed_seconds = maxf(0.0, float(data.get("elapsed_seconds", 0.0)))
	time_of_day_hours = fposmod(float(data.get("time_of_day_hours", 17.5)), 24.0)
	visited_chunk_states.clear()
	var chunks: Dictionary = data.get("visited_chunk_states", {})
	for key: Variant in chunks:
		if str(key).is_valid_int():
			visited_chunk_states[int(key)] = chunks[key]
	for key: Variant in active_effects.keys():
		clear_effect(StringName(key))
	var effects: Dictionary = data.get("active_effects", {})
	for key: Variant in effects:
		if effects[key] is Dictionary:
			var entry: Dictionary = effects[key]
			apply_effect(StringName(key), str(entry.get("title", "")), str(entry.get("reason", "")),
					float(entry.get("remaining", 0.0)), str(entry.get("counterplay_hint", "")), entry.get("metadata", {}))
			active_effects[StringName(key)]["duration"] = float(entry.get("duration", get_effect_remaining(StringName(key))))
	events.distance_updated.emit(distance_meters, checkpoint_meters)
	events.rubles_changed.emit(rubles)


## Restore the bus first so occupied seats and cargo capacity exist before the player loads.
func restore_pending_state() -> void:
	if pending_load_data.has("vehicle"):
		if not is_instance_valid(active_vehicle) or not active_vehicle.has_method("deserialize_state"):
			return
		active_vehicle.call("deserialize_state", pending_load_data["vehicle"])
		pending_load_data.erase("vehicle")
	if pending_load_data.has("player"):
		if not is_instance_valid(local_player) or not local_player.has_method("deserialize_state"):
			return
		local_player.call("deserialize_state", pending_load_data["player"])
	pending_load_data.clear()


func _collect_loose_items() -> Array:
	var result: Array = []
	for node: Node in get_tree().get_nodes_in_group("world_items"):
		var pickup: Pickup = node as Pickup
		if not pickup or pickup.is_carried or pickup.is_queued_for_deletion() or not pickup.item_data:
			continue
		var pos: Vector3 = pickup.global_position
		var rot: Vector3 = pickup.global_rotation
		result.append({"net_id": pickup.net_id, "item": Database.serialize_item(pickup.item_data),
				"pos": [pos.x, pos.y, pos.z], "rot": [rot.x, rot.y, rot.z]})
	return result


func _restore_loose_items() -> void:
	var world: Node = get_tree().get_first_node_in_group("world_root")
	if not world or not world.has_method("spawn_item_authoritative"):
		return
	# POIs can have spawned some of these IDs while constructing the initial chunks.
	var existing: Dictionary[String, Node] = {}
	for node: Node in get_tree().get_nodes_in_group("world_items"):
		if node is Pickup and world.is_ancestor_of(node):
			existing[(node as Pickup).net_id] = node
	for entry: Dictionary in _loose_items:
		var item: ItemData = Database.deserialize_item(entry.get("item"))
		var id: String = str(entry.get("net_id", ""))
		var pos: Array = entry.get("pos", [])
		var rot: Array = entry.get("rot", [])
		if not item or id.is_empty() or pos.size() != 3:
			continue
		var point := Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
		var pickup: Pickup = existing.get(id) as Pickup
		if not pickup:
			pickup = world.call("spawn_item_authoritative", item.id, point, id) as Pickup
		if pickup:
			pickup.item_data = item
			pickup.global_position = point
			if rot.size() == 3:
				pickup.global_rotation = Vector3(float(rot[0]), float(rot[1]), float(rot[2]))
			existing[id] = pickup
	_loose_items.clear()
