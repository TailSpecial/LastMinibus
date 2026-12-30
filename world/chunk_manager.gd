class_name ChunkManager
extends Node3D
## Manages streaming procedural 250m road chunks along -Z with deterministic POI placement,
## occupancy-safe unloading, visited chunk delta persistence, and floating-origin shifting.

const RoadGenScript = preload("res://world/road_generator.gd")
const PoiGasScript = preload("res://world/locations/poi_gas_station.gd")
const PoiPvzScript = preload("res://world/locations/poi_pvz.gd")
const PoiGaragesScript = preload("res://world/locations/poi_garages.gd")
const PoiCheckpointScript = preload("res://world/locations/poi_checkpoint.gd")
const RknTowerScript = preload("res://enemies/rkn_tower/rkn_tower.gd")

@export var world_seed: int = 20340404

var world_generator: Node = null
var world_origin_offset_z: float = 0.0
var loaded_chunks: Dictionary = {} # chunk_idx: int -> Node3D
var _update_timer: float = 0.0
var _last_center_chunk: int = -99999


func setup(p_world_generator: Node, p_seed: int, initial_origin_z: float = 0.0, initial_center_chunk: int = 0) -> void:
	world_generator = p_world_generator
	world_seed = p_seed
	world_origin_offset_z = initial_origin_z
	clear_all_chunks()
	_last_center_chunk = initial_center_chunk
	_ensure_chunks_around(initial_center_chunk)


func clear_all_chunks() -> void:
	for k: Variant in loaded_chunks.keys():
		var node: Node = loaded_chunks[k] as Node
		if is_instance_valid(node):
			node.queue_free()
	loaded_chunks.clear()
	_last_center_chunk = -99999


func get_chunk_index_for_local_z(local_z: float) -> int:
	var true_z: float = local_z - world_origin_offset_z
	return floori(-true_z / Contracts.CHUNK_LENGTH_M)


func get_road_center_x(local_z: float) -> float:
	var true_z: float = local_z - world_origin_offset_z
	return RoadGenScript.get_road_center_x(true_z, world_seed)


func is_chunk_occupied(chunk_idx: int) -> bool:
	## CRITICAL: Never unload any chunk that currently contains a player or the minibus.
	for group_name: String in ["players", "minibus"]:
		for n: Node in get_tree().get_nodes_in_group(group_name):
			if not is_instance_valid(n) or not (n is Node3D):
				continue
			var n_chunk: int = get_chunk_index_for_local_z((n as Node3D).global_position.z)
			if n_chunk == chunk_idx:
				return true
	return false


func mark_item_looted(chunk_idx: int, net_id: String) -> void:
	if net_id.is_empty():
		return
	var st: Dictionary = GameManager.visited_chunk_states.get(chunk_idx, {})
	var looted: Array = st.get("looted_net_ids", [])
	if not looted.has(net_id):
		looted.append(net_id)
	st["looted_net_ids"] = looted
	GameManager.visited_chunk_states[chunk_idx] = st


func set_poi_flag(chunk_idx: int, flag_name: String, value: Variant = true) -> void:
	var st: Dictionary = GameManager.visited_chunk_states.get(chunk_idx, {})
	var flags: Dictionary = st.get("poi_used_flags", {})
	flags[flag_name] = value
	st["poi_used_flags"] = flags
	GameManager.visited_chunk_states[chunk_idx] = st


func get_poi_flag(chunk_idx: int, flag_name: String, default_val: Variant = false) -> Variant:
	var st: Dictionary = GameManager.visited_chunk_states.get(chunk_idx, {})
	var flags: Dictionary = st.get("poi_used_flags", {})
	return flags.get(flag_name, default_val)


func apply_origin_shift(shift_z: float) -> void:
	## Shifts loaded chunks, garage, and world entities along +Z once per hierarchy for floating-origin precision.
	world_origin_offset_z += shift_z
	GameManager.world_origin_offset_z = world_origin_offset_z
	var shifted_roots: Array[Node] = []
	for k: Variant in loaded_chunks.keys():
		var chunk: Node3D = loaded_chunks[k] as Node3D
		if is_instance_valid(chunk):
			chunk.position.z += shift_z
			shifted_roots.append(chunk)
	if is_instance_valid(world_generator):
		var garage: Variant = world_generator.get("garage_start")
		if garage is Node3D and is_instance_valid(garage as Node3D):
			(garage as Node3D).position.z += shift_z
			shifted_roots.append(garage as Node)
	var seen: Dictionary = {}
	for group_name: String in ["players", "minibus", "world_items", "rkn_towers", "enemies", "passengers"]:
		for n: Node in get_tree().get_nodes_in_group(group_name):
			if not is_instance_valid(n) or not (n is Node3D) or seen.has(n):
				continue
			seen[n] = true
			var inside_shifted_root: bool = false
			for root_node: Node in shifted_roots:
				if root_node == n or root_node.is_ancestor_of(n):
					inside_shifted_root = true
					break
			if not inside_shifted_root:
				(n as Node3D).global_position.z += shift_z
			if n.has_method("on_origin_shift"):
				n.call("on_origin_shift", shift_z)


func _process(delta: float) -> void:
	_update_timer -= delta
	if _update_timer > 0.0:
		return
	_update_timer = 0.25

	var focus_node: Node3D = _get_streaming_focus()
	if focus_node == null:
		return

	# Floating origin trigger past 12 km to avoid float precision jitter
	if focus_node.global_position.z < -12000.0:
		apply_origin_shift(10000.0)

	var center_chunk: int = get_chunk_index_for_local_z(focus_node.global_position.z)
	if center_chunk != _last_center_chunk:
		_last_center_chunk = center_chunk
		_ensure_chunks_around(center_chunk)
		_unload_distant_chunks(center_chunk)


func _get_streaming_focus() -> Node3D:
	if is_instance_valid(GameManager.active_vehicle) and GameManager.active_vehicle is Node3D:
		return GameManager.active_vehicle as Node3D
	if is_instance_valid(GameManager.local_player) and GameManager.local_player is Node3D:
		return GameManager.local_player as Node3D
	return null


func _ensure_chunks_around(center_chunk: int) -> void:
	var min_idx: int = maxi(-1, center_chunk - Contracts.CHUNKS_BEHIND)
	var max_idx: int = center_chunk + Contracts.CHUNKS_AHEAD
	for idx: int in range(min_idx, max_idx + 1):
		if not loaded_chunks.has(idx):
			_spawn_chunk(idx)


func _unload_distant_chunks(center_chunk: int) -> void:
	var min_keep: int = maxi(-1, center_chunk - Contracts.CHUNKS_BEHIND - 1)
	var max_keep: int = center_chunk + Contracts.CHUNKS_AHEAD + 1
	var to_remove: Array[int] = []
	for k: Variant in loaded_chunks.keys():
		var idx: int = int(k)
		if idx < min_keep or idx > max_keep:
			if not is_chunk_occupied(idx):
				to_remove.append(idx)
	for idx: int in to_remove:
		var node: Node = loaded_chunks[idx] as Node
		if is_instance_valid(node):
			node.queue_free()
		loaded_chunks.erase(idx)


func _spawn_chunk(chunk_idx: int) -> void:
	var is_poi: bool = _chunk_has_poi(chunk_idx)
	var chunk: Node3D = RoadGenScript.build_chunk(chunk_idx, world_seed, world_origin_offset_z, is_poi)
	add_child(chunk)
	loaded_chunks[chunk_idx] = chunk

	var rng := RandomNumberGenerator.new()
	rng.seed = int(world_seed * 2654435761) ^ int(chunk_idx * 40503)

	_attach_poi_for_chunk(chunk, chunk_idx, rng)


func _chunk_has_poi(chunk_idx: int) -> bool:
	if chunk_idx in [4, 7, 10, 15, 18, 20]:
		return true
	if chunk_idx > 22 and chunk_idx % 12 in [0, 4, 6, 8]:
		return true
	return false


func _attach_poi_for_chunk(chunk: Node3D, chunk_idx: int, rng: RandomNumberGenerator) -> void:
	var true_z_start: float = -float(chunk_idx) * Contracts.CHUNK_LENGTH_M
	var mid_local_z: float = -125.0
	var mid_true_z: float = true_z_start + mid_local_z
	var mid_cx: float = RoadGenScript.get_road_center_x(mid_true_z, world_seed)
	var mid_yaw: float = RoadGenScript.get_road_yaw(mid_true_z, world_seed)

	# First 5 km handcrafted milestones
	if chunk_idx == 4:
		var azs := PoiGasScript.new()
		azs.build_poi(chunk_idx, world_generator, Vector3(mid_cx + 9.65, 0.0, mid_local_z), rng)
		azs.rotation.y = mid_yaw
		chunk.add_child(azs)
	elif chunk_idx == 7 or chunk_idx == 18:
		var tower := RknTowerScript.new()
		tower.name = "RknTower_%d" % chunk_idx
		tower.position = Vector3(mid_cx + (20.0 if chunk_idx == 7 else -20.0), 0.0, mid_local_z)
		chunk.add_child(tower)
	elif chunk_idx == 10:
		var pvz := PoiPvzScript.new()
		pvz.build_poi(chunk_idx, world_generator, Vector3(mid_cx + 9.65, 0.0, mid_local_z), rng)
		pvz.rotation.y = mid_yaw
		chunk.add_child(pvz)
	elif chunk_idx == 15:
		var garages := PoiGaragesScript.new()
		garages.build_poi(chunk_idx, world_generator, Vector3(mid_cx + 9.65, 0.0, mid_local_z), rng)
		garages.rotation.y = mid_yaw
		chunk.add_child(garages)
	elif chunk_idx == 20:
		var start_cx: float = RoadGenScript.get_road_center_x(true_z_start, world_seed)
		var kpp := PoiCheckpointScript.new()
		kpp.build_poi(world_generator, Vector3(start_cx, 0.0, 0.0)) # Right at 5000m mark
		kpp.rotation.y = RoadGenScript.get_road_yaw(true_z_start, world_seed)
		chunk.add_child(kpp)
	elif chunk_idx > 22:
		# Repeating endless highway variants past 5 km
		var mod: int = chunk_idx % 12
		if mod == 0:
			var azs_r := PoiGasScript.new()
			azs_r.build_poi(chunk_idx, world_generator, Vector3(mid_cx + 9.65, 0.0, mid_local_z), rng)
			azs_r.rotation.y = mid_yaw
			chunk.add_child(azs_r)
		elif mod == 4:
			var pvz_r := PoiPvzScript.new()
			pvz_r.build_poi(chunk_idx, world_generator, Vector3(mid_cx + 9.65, 0.0, mid_local_z), rng)
			pvz_r.rotation.y = mid_yaw
			chunk.add_child(pvz_r)
		elif mod == 8:
			var g_r := PoiGaragesScript.new()
			g_r.build_poi(chunk_idx, world_generator, Vector3(mid_cx + 9.65, 0.0, mid_local_z), rng)
			g_r.rotation.y = mid_yaw
			chunk.add_child(g_r)
		elif mod == 6:
			var t_r := RknTowerScript.new()
			t_r.name = "RknTower_%d" % chunk_idx
			t_r.position = Vector3(mid_cx + (22.0 if rng.randf() < 0.5 else -22.0), 0.0, mid_local_z)
			chunk.add_child(t_r)
