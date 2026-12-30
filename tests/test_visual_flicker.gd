extends RefCounted
## Permanent automated anti-flicker / Z-fighting verification suite for all 3D models & scenes.
## Uses runtime load() so autoload singletons are always resolved cleanly.

const Checker = preload("res://tests/flicker_checker.gd")


func run(tree: SceneTree, results: RefCounted) -> bool:
	await _check_main_menu(tree, results)
	await _check_player(tree, results)
	await _check_items(tree, results)
	await _check_rkn_tower(tree, results)
	await _check_minibus(tree, results)
	await _check_world_and_pois(tree, results)
	_check_real_engine_audio(results)
	return true


func _check_main_menu(tree: SceneTree, results: RefCounted) -> void:
	var scene: PackedScene = load("res://ui/main_menu/main_menu.tscn") as PackedScene
	var menu: Node = scene.instantiate()
	tree.root.add_child(menu)
	await tree.process_frame
	var issues: Array[String] = Checker.audit_subtree(menu, {"min_face_gap": 0.006, "world_horizontal_gap": 0.025})
	results.check(issues.is_empty(), "main_menu diorama zero Z-fighting/flicker", issues.slice(0, 6))
	menu.queue_free()
	await tree.process_frame


func _check_player(tree: SceneTree, results: RefCounted) -> void:
	var scene: PackedScene = load("res://player/player.tscn") as PackedScene
	var player: Node = scene.instantiate()
	tree.root.add_child(player)
	player.call("setup_player", 1, false)
	await tree.process_frame
	var issues: Array[String] = Checker.audit_subtree(player, {"min_face_gap": 0.005})
	results.check(issues.is_empty(), "player camera & avatar zero Z-fighting/flicker", issues.slice(0, 6))
	player.queue_free()
	await tree.process_frame


func _check_items(tree: SceneTree, results: RefCounted) -> void:
	var item_db: Script = load("res://items/item_database.gd") as Script
	var holder := Node3D.new()
	tree.root.add_child(holder)
	var all_issues: Array[String] = []
	for item_id: StringName in item_db.call("get_all_item_ids"):
		var item_node: Node = item_db.call("spawn_world_item", holder, item_id, Vector3.ZERO, "chk_%s" % String(item_id))
		if item_node != null:
			await tree.process_frame
			var item_issues: Array[String] = Checker.audit_subtree(item_node, {"min_face_gap": 0.004, "check_cameras": false})
			for msg: String in item_issues:
				all_issues.append("[%s] %s" % [String(item_id), msg])
			item_node.queue_free()
			await tree.process_frame
	results.check(all_issues.is_empty(), "all 20 procedural items zero Z-fighting/flicker", all_issues.slice(0, 6))
	holder.queue_free()
	await tree.process_frame


func _check_rkn_tower(tree: SceneTree, results: RefCounted) -> void:
	var scene: PackedScene = load("res://enemies/rkn_tower/rkn_tower.tscn") as PackedScene
	var tower: Node = scene.instantiate()
	tree.root.add_child(tower)
	await tree.process_frame
	var issues: Array[String] = Checker.audit_subtree(tower, {"min_face_gap": 0.006, "check_cameras": false})
	results.check(issues.is_empty(), "rkn_tower model zero Z-fighting/flicker", issues.slice(0, 6))
	tower.queue_free()
	await tree.process_frame


func _check_minibus(tree: SceneTree, results: RefCounted) -> void:
	var item_db: Script = load("res://items/item_database.gd") as Script
	var scene: PackedScene = load("res://vehicle/minibus.tscn") as PackedScene
	var bus: Node = scene.instantiate()
	tree.root.add_child(bus)
	bus.call("set_physics_active", false)
	await tree.process_frame
	var stock_issues: Array[String] = Checker.audit_subtree(bus, {"min_face_gap": 0.005, "check_cameras": false})
	results.check(stock_issues.is_empty(), "minibus stock model zero Z-fighting/flicker", stock_issues.slice(0, 10))
	var glass_count: int = _count_valid_glass_panes(bus)
	results.check(glass_count >= 10, "minibus has visible double-sided clearcoat window glass (%d)" % glass_count)

	var upgrades: Dictionary = {
		Contracts.SLOT_ENGINE: Contracts.ITEM_TRACTOR_ENGINE,
		Contracts.SLOT_BATTERY: Contracts.ITEM_STD_BATTERY,
		Contracts.SLOT_RADIATOR: Contracts.ITEM_DESK_FAN,
		Contracts.SLOT_DOOR_LEFT: Contracts.ITEM_FRIDGE_DOOR,
		Contracts.SLOT_ROOF: Contracts.ITEM_SOVIET_CARPET,
		Contracts.SLOT_CARGO: Contracts.ITEM_SHOPPING_CART,
		Contracts.SLOT_ELECTRONICS: Contracts.ITEM_DASHBOARD_ICON,
	}
	for slot_id: Variant in upgrades.keys():
		var part: VehiclePartData = item_db.call("create_part", upgrades[slot_id] as StringName) as VehiclePartData
		if part != null:
			bus.call("install_part", slot_id as StringName, part)
	await tree.process_frame
	var modded_issues: Array[String] = Checker.audit_subtree(bus, {"min_face_gap": 0.005, "check_cameras": false})
	results.check(modded_issues.is_empty(), "minibus with modular attachments zero Z-fighting/flicker", modded_issues.slice(0, 10))
	bus.queue_free()
	await tree.process_frame


func _check_world_and_pois(tree: SceneTree, results: RefCounted) -> void:
	var gm: Node = tree.root.get_node("/root/GameManager")
	var nm: Node = tree.root.get_node("/root/NetworkManager")
	nm.call("start_singleplayer")
	gm.call("reset_run", 20340404)
	var scene: PackedScene = load("res://world/world.tscn") as PackedScene
	var world: Node = scene.instantiate()
	tree.root.add_child(world)
	await tree.process_frame
	await tree.process_frame

	var garage: Node = world.get("garage_start") as Node
	var chunks: Node = world.get("chunk_manager") as Node
	if is_instance_valid(garage):
		var g_issues: Array[String] = Checker.audit_subtree(garage, {"min_face_gap": 0.008, "world_horizontal_gap": 0.025, "check_cameras": false})
		results.check(g_issues.is_empty(), "garage_start geometry zero Z-fighting/flicker", g_issues.slice(0, 8))
		var g_bodies: int = _count_static_bodies(garage)
		results.check(g_bodies >= 30, "garage_start props have solid StaticBody3D colliders (%d)" % g_bodies)

	if is_instance_valid(chunks):
		var loaded: Dictionary = chunks.get("loaded_chunks")
		if loaded.has(0):
			var c0: Node = loaded[0] as Node
			var c0_issues: Array[String] = Checker.audit_subtree(c0, {"min_face_gap": 0.008, "world_horizontal_gap": 0.025, "check_cameras": false})
			results.check(c0_issues.is_empty(), "road chunk 0 geometry & materials zero Z-fighting/flicker", c0_issues.slice(0, 8))
			var forest_col: StaticBody3D = c0.get_node_or_null("Props/ForestColliders") as StaticBody3D
			var tree_shapes: int = forest_col.get_child_count() if forest_col != null else 0
			results.check(forest_col != null and forest_col.collision_layer == Contracts.LAYER_WORLD and tree_shapes >= 280,
				"road chunk 0 trees/rocks have solid colliders (%d)" % tree_shapes)

		# Check Garage vs Chunk 0 combined (catches garage floor/apron overlapping chunk 0 asphalt!)
		if is_instance_valid(garage) and loaded.has(0):
			var combo_issues: Array[String] = _audit_garage_vs_chunk0(garage, loaded[0] as Node)
			results.check(combo_issues.is_empty(), "garage_start vs chunk 0 zero Z-fighting overlap", combo_issues.slice(0, 8))

		# Audit POI chunks specifically (4=AZS, 10=PVZ, 15=Garages, 20=Checkpoint)
		for poi_chunk: int in [4, 10, 15, 20]:
			chunks.call("_ensure_chunks_around", poi_chunk)
			await tree.process_frame
			var loaded_now: Dictionary = chunks.get("loaded_chunks")
			if loaded_now.has(poi_chunk):
				var pc: Node = loaded_now[poi_chunk] as Node
				var p_issues: Array[String] = Checker.audit_subtree(pc, {"min_face_gap": 0.008, "world_horizontal_gap": 0.025, "check_cameras": false})
				results.check(p_issues.is_empty(), "POI chunk %d zero Z-fighting/flicker" % poi_chunk, p_issues.slice(0, 8))

	world.queue_free()
	await tree.process_frame
	await tree.process_frame


func _audit_garage_vs_chunk0(garage: Node, chunk0: Node) -> Array[String]:
	var faces: Array[Dictionary] = []
	var cyls: Array[Dictionary] = []
	var lbls: Array[Dictionary] = []
	var mats: Dictionary = {}
	var issues: Array[String] = []
	Checker._collect_nodes(garage, garage, faces, cyls, lbls, mats, issues, false, 20)
	var g_count: int = faces.size()
	Checker._collect_nodes(chunk0, chunk0, faces, cyls, lbls, mats, issues, false, 20)
	for i: int in range(g_count):
		var a: Dictionary = faces[i]
		var an: Vector3 = a["normal"] as Vector3
		var ac: Vector3 = a["center"] as Vector3
		for j: int in range(g_count, faces.size()):
			var b: Dictionary = faces[j]
			var bn: Vector3 = b["normal"] as Vector3
			if an.dot(bn) < Checker.NORMAL_DOT_THRESHOLD:
				continue
			var diff: Vector3 = (b["center"] as Vector3) - ac
			var gap: float = absf(diff.dot(an))
			var thr: float = 0.025 if absf(an.y) > 0.95 else 0.008
			if gap >= thr:
				continue
			var au: Vector3 = a["u"] as Vector3
			var av: Vector3 = a["v"] as Vector3
			var bu: Vector3 = b["u"] as Vector3
			var bv: Vector3 = b["v"] as Vector3
			var ahu: float = float(a["hu"])
			var ahv: float = float(a["hv"])
			var bhu: float = float(b["hu"])
			var bhv: float = float(b["hv"])
			var ov_au: float = (ahu + absf(bu.dot(au)) * bhu + absf(bv.dot(au)) * bhv) - absf(diff.dot(au))
			var ov_av: float = (ahv + absf(bu.dot(av)) * bhu + absf(bv.dot(av)) * bhv) - absf(diff.dot(av))
			if ov_au > 0.05 and ov_av > 0.05:
				issues.append("Z-FIGHTING garage vs chunk0 gap=%.4fm (<%.3fm) between %s and %s" % [
					gap, thr, str(a["path"]), str(b["path"])
				])
				if issues.size() >= 10:
					return issues
	return issues


func _count_valid_glass_panes(node: Node) -> int:
	var n: int = 0
	if node is MeshInstance3D:
		var mat: Material = (node as MeshInstance3D).material_override
		if mat is StandardMaterial3D:
			var sm := mat as StandardMaterial3D
			if sm.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA and sm.clearcoat_enabled \
					and sm.cull_mode == BaseMaterial3D.CULL_DISABLED and sm.albedo_color.a >= 0.20:
				n += 1
	for child: Node in node.get_children():
		n += _count_valid_glass_panes(child)
	return n


func _count_static_bodies(node: Node) -> int:
	var n: int = 1 if node is StaticBody3D else 0
	for child: Node in node.get_children():
		n += _count_static_bodies(child)
	return n


func _check_real_engine_audio(results: RefCounted) -> void:
	for path: String in [
		"res://assets/audio/bus_engine_idle.ogg",
		"res://assets/audio/bus_engine_start.ogg",
		"res://assets/audio/bus_engine_rev.ogg",
	]:
		var res: Resource = load(path)
		var ok: bool = res is AudioStream and (res as AudioStream).get_length() > 1.0
		results.check(ok, "real engine audio loaded (%s)" % path.get_file())
