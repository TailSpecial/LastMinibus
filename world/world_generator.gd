class_name WorldGenerator
extends Node3D
## Root scene controller for res://world/world.tscn.
## Implements all World contracts from docs/CONTRACTS.md Section 6.
## Dynamically loads sibling scenes (Minibus, Player, ItemDatabase, HUD) so it compiles cleanly standalone
## and integrates automatically once all parallel agents finish.

const EnvControllerScript = preload("res://world/environment/world_environment_controller.gd")
const WeatherSystemScript = preload("res://world/weather/weather_system.gd")
const ChunkManagerScript = preload("res://world/chunk_manager.gd")
const GarageStartScript = preload("res://world/locations/garage_start.gd")
const EventDirectorScript = preload("res://events/event_director.gd")

const MINIBUS_SCENE_PATH: String = "res://vehicle/minibus.tscn"
const PLAYER_SCENE_PATH: String = "res://player/player.tscn"
const ITEM_DB_PATH: String = "res://items/item_database.gd"
const HUD_SCENE_PATH: String = "res://ui/hud/hud.tscn"
const INV_UI_SCENE_PATH: String = "res://ui/inventory/inventory_ui.tscn"
const NOTIF_UI_SCENE_PATH: String = "res://ui/notifications/notification_overlay.tscn"

var minibus: Node = null
var chunk_manager: Node = null
var event_director: Node = null
var players_root: Node = null
var items_root: Node = null
var entities_root: Node = null
var env_controller: Node = null
var weather_system: Node = null
var garage_start: Node = null

var _item_db_script: Script = null
var _victory_fired: bool = false
var _next_item_seq: int = 1


func _ready() -> void:
	add_to_group("world_root")
	if not GameManager.pending_load_data.is_empty():
		var pre_chunks: Variant = GameManager.pending_load_data.get("visited_chunk_states", {})
		if pre_chunks is Dictionary:
			GameManager.visited_chunk_states = (pre_chunks as Dictionary).duplicate(true)
	_build_containers()
	_load_optional_item_db()
	_initialize_world()
	_attach_optional_ui()
	_restore_pending_save_if_any()
	GameManager.set_game_state(Contracts.GameState.PLAYING)
	if NetworkManager.has_method("bind_world"):
		NetworkManager.call("bind_world", self)


func _build_containers() -> void:
	players_root = _ensure_child_node("Players")
	items_root = _ensure_child_node("Items")
	entities_root = _ensure_child_node("Entities")

	env_controller = EnvControllerScript.new()
	env_controller.name = "WorldEnvironmentController"
	add_child(env_controller)

	weather_system = WeatherSystemScript.new()
	weather_system.name = "WeatherSystem"
	weather_system.set("env_controller", env_controller)
	add_child(weather_system)

	chunk_manager = ChunkManagerScript.new()
	chunk_manager.name = "ChunkManager"
	add_child(chunk_manager)

	garage_start = GarageStartScript.new()
	garage_start.name = "GarageStart"
	add_child(garage_start)

	event_director = EventDirectorScript.new()
	event_director.name = "EventDirector"
	add_child(event_director)


func _ensure_child_node(node_name: String) -> Node3D:
	var existing: Node = get_node_or_null(node_name)
	if existing is Node3D:
		return existing as Node3D
	var n := Node3D.new()
	n.name = node_name
	add_child(n)
	return n


func _load_optional_item_db() -> void:
	if ResourceLoader.exists(ITEM_DB_PATH):
		var res: Resource = load(ITEM_DB_PATH)
		if res is Script:
			_item_db_script = res as Script


func _initialize_world() -> void:
	var seed_val: int = GameManager.world_seed
	var initial_origin_z: float = GameManager.world_origin_offset_z
	var initial_chunk: int = 0
	if not GameManager.pending_load_data.is_empty():
		var veh_data: Variant = GameManager.pending_load_data.get("vehicle", {})
		if veh_data is Dictionary:
			var pos_arr: Variant = (veh_data as Dictionary).get("position", [])
			if pos_arr is Array and (pos_arr as Array).size() == 3:
				var true_z: float = float((pos_arr as Array)[2]) - initial_origin_z
				initial_chunk = floori(-true_z / Contracts.CHUNK_LENGTH_M)
	chunk_manager.call("setup", self, seed_val, initial_origin_z, initial_chunk)
	garage_start.call("build_garage", self)
	if initial_origin_z != 0.0 and garage_start is Node3D:
		(garage_start as Node3D).position.z += initial_origin_z
	event_director.call("setup", self, seed_val)

	# Spawn minibus inside garage facing -Z
	_spawn_minibus()

	# Spawn local player inside garage beside workbench facing minibus
	var local_peer: int = NetworkManager.get_local_peer_id()
	spawn_player_for_peer(local_peer)

	if is_instance_valid(minibus) and minibus is Node3D:
		weather_system.set("follow_target", minibus)


func _spawn_minibus() -> void:
	if ResourceLoader.exists(MINIBUS_SCENE_PATH):
		var packed: Resource = load(MINIBUS_SCENE_PATH)
		if packed is PackedScene:
			minibus = (packed as PackedScene).instantiate()
			minibus.name = "Minibus"
			if minibus is Node3D:
				(minibus as Node3D).position = Vector3(0.0, 1.15, 2.0)
			add_child(minibus)
			if not minibus.is_in_group("minibus"):
				minibus.add_to_group("minibus")
			if GameManager.active_vehicle != minibus:
				GameManager.register_vehicle(minibus)
			return

	# Clean fallback placeholder if VEHICLE scene isn't built yet
	var fallback := Node3D.new()
	fallback.name = "MinibusPlaceholder"
	fallback.position = Vector3(0.0, 1.15, 2.0)
	fallback.add_to_group("minibus")
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(2.2, 2.1, 5.2)
	mi.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.84, 0.68, 0.22)
	mi.material_override = mat
	fallback.add_child(mi)
	add_child(fallback)
	minibus = fallback
	GameManager.register_vehicle(minibus)


func spawn_player_for_peer(peer_id: int) -> Node:
	var existing: Node = players_root.get_node_or_null("Player_%d" % peer_id)
	if existing != null:
		return existing

	var spawn_idx: int = players_root.get_child_count()
	var spawn_pos := Vector3(-3.2 + float(spawn_idx) * 0.85, 1.0, 2.5 + float(spawn_idx) * 0.4)
	var is_local: bool = (peer_id == NetworkManager.get_local_peer_id())

	if ResourceLoader.exists(PLAYER_SCENE_PATH):
		var packed: Resource = load(PLAYER_SCENE_PATH)
		if packed is PackedScene:
			var p: Node = (packed as PackedScene).instantiate()
			p.name = "Player_%d" % peer_id
			if p is Node3D:
				(p as Node3D).position = spawn_pos
				(p as Node3D).rotation_degrees = Vector3(0.0, -70.0, 0.0)
			players_root.add_child(p)
			if not p.is_in_group("players"):
				p.add_to_group("players")
			if p.has_method("setup_player"):
				p.call("setup_player", peer_id, is_local)
			if is_local:
				GameManager.register_local_player(p)
			return p

	# Fallback camera/player stub when PLAYER scene isn't built yet
	var stub := Node3D.new()
	stub.name = "Player_%d" % peer_id
	stub.position = spawn_pos
	stub.add_to_group("players")
	if is_local:
		var cam := Camera3D.new()
		cam.position = Vector3(0.0, 1.65, 0.0)
		cam.look_at_from_position(Vector3(0.0, 1.65, 0.0), Vector3(3.2, 0.2, -0.8), Vector3.UP)
		cam.current = true
		stub.add_child(cam)
		GameManager.register_local_player(stub)
	players_root.add_child(stub)
	return stub


func spawn_item_authoritative(item_id: StringName, pos: Vector3, net_id: String = "") -> Node:
	if not NetworkManager.is_server_authority():
		return null
	var final_net_id: String = net_id
	if final_net_id.is_empty():
		final_net_id = "item_%d_%d" % [_next_item_seq, Time.get_ticks_msec()]
		_next_item_seq += 1

	if _item_db_script != null and _item_db_script.has_method("spawn_world_item"):
		var inst: Node = _item_db_script.call("spawn_world_item", items_root, item_id, pos, final_net_id)
		if inst != null and not inst.is_in_group("world_items"):
			inst.add_to_group("world_items")
		return inst

	# Lightweight visual marker when ItemDatabase isn't present yet
	var marker := Node3D.new()
	marker.name = final_net_id
	marker.position = pos
	marker.add_to_group("world_items")
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(0.45, 0.45, 0.45)
	mi.mesh = b
	marker.add_child(mi)
	var lbl := Label3D.new()
	lbl.text = String(item_id)
	lbl.font_size = 24
	lbl.pixel_size = 0.005
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.position = Vector3(0.0, 0.55, 0.0)
	marker.add_child(lbl)
	items_root.add_child(marker)
	return marker


func get_road_center_x(z_pos: float) -> float:
	if chunk_manager != null and chunk_manager.has_method("get_road_center_x"):
		return float(chunk_manager.call("get_road_center_x", z_pos))
	return 0.0


func trigger_checkpoint_victory() -> void:
	if _victory_fired:
		return
	_victory_fired = true
	GameManager.complete_checkpoint_victory("КПП «Подъезд к Нормальску» (5 км)")


func _attach_optional_ui() -> void:
	for path: String in [HUD_SCENE_PATH, INV_UI_SCENE_PATH, NOTIF_UI_SCENE_PATH]:
		if ResourceLoader.exists(path):
			var packed: Resource = load(path)
			if packed is PackedScene:
				var ui_node: Node = (packed as PackedScene).instantiate()
				add_child(ui_node)


func _restore_pending_save_if_any() -> void:
	if GameManager.pending_load_data.is_empty():
		return
	var data: Dictionary = GameManager.pending_load_data.duplicate(true)
	GameManager.pending_load_data.clear()

	if data.has("vehicle") and data["vehicle"] is Dictionary and is_instance_valid(minibus) and minibus.has_method("deserialize_state"):
		minibus.call("deserialize_state", data["vehicle"] as Dictionary)
	if data.has("player") and data["player"] is Dictionary and is_instance_valid(GameManager.local_player) and GameManager.local_player.has_method("deserialize_state"):
		GameManager.local_player.call("deserialize_state", data["player"] as Dictionary)
	if data.has("visited_chunk_states") and data["visited_chunk_states"] is Dictionary:
		GameManager.visited_chunk_states = (data["visited_chunk_states"] as Dictionary).duplicate(true)
	if data.has("distance_meters"):
		GameManager.update_distance(float(data["distance_meters"]))
	if data.has("rubles"):
		GameManager.rubles = int(data["rubles"])
		EventBus.rubles_changed.emit(GameManager.rubles)


func _process(_delta: float) -> void:
	if GameManager.current_state != Contracts.GameState.PLAYING:
		return
	if is_instance_valid(minibus) and minibus is Node3D and is_instance_valid(chunk_manager):
		var offset_z: float = float(chunk_manager.get("world_origin_offset_z"))
		var true_z: float = (minibus as Node3D).global_position.z - offset_z
		var dist_m: float = maxf(0.0, -true_z)
		GameManager.update_distance(dist_m)
