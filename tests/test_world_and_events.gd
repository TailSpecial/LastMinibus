extends RefCounted

const Results = preload("res://tests/results.gd")
const State = Contracts.RknState
const UIs := ["main_menu/main_menu", "lobby/lobby_ui", "hud/hud", "inventory/inventory_ui",
	"notifications/notification_overlay", "settings/settings_ui"]
var qa: Results
var tree: SceneTree
var world: WorldGenerator
var bus: Minibus
var player: PlayerController
var chunks: ChunkManager

func run(scene_tree: SceneTree, results: Results) -> bool:
	qa = results
	tree = scene_tree
	NetworkManager.start_singleplayer()
	GameManager.set_game_state(Contracts.GameState.MAIN_MENU)
	GameManager.reset_run()
	await _ui()
	_road()
	world = load("res://world/world.tscn").instantiate()
	tree.root.add_child(world)
	bus = world.minibus
	player = GameManager.local_player
	chunks = world.chunk_manager
	for i: int in 10:
		await tree.physics_frame
	_garage()
	await _measure()
	bus.set_physics_active(false)
	player.set_physics_process(false)
	_tower()
	_passengers()
	_events()
	await _streaming()
	await _finish()
	await _resume_long_run()
	world.free()
	GameManager.reset_run()
	GameManager.set_game_state(Contracts.GameState.MAIN_MENU)
	return true

func _ui() -> void:
	for path: String in UIs:
		var packed := load("res://ui/" + path + ".tscn") as PackedScene
		if not packed:
			qa.check(false, "load " + path)
			continue
		var previous := qa.errors
		var node := packed.instantiate()
		tree.root.add_child(node)
		await tree.process_frame
		await tree.process_frame
		qa.check(node.is_node_ready() and node.get_script() != null and node.get_child_count() > 0
			and previous == qa.errors, "instantiate " + path)
		node.free()

func _road() -> void:
	var varies := false
	for world_seed: int in [20340404, 42, 81234]:
		var max_gap := 0.0
		var deterministic := true
		for index: int in range(-1, 51):
			var z := -250.0 * index
			var x := RoadGenerator.get_road_center_x(z, world_seed)
			var left := RoadGenerator.get_road_center_x(z - 0.001, world_seed)
			var right := RoadGenerator.get_road_center_x(z + 0.001, world_seed)
			max_gap = maxf(max_gap, maxf(absf(left - x), absf(right - x)))
			varies = varies or absf(x - RoadGenerator.get_road_center_x(z, world_seed + 1)) > 1
			deterministic = deterministic and x == RoadGenerator.get_road_center_x(z, world_seed)
		qa.check(deterministic and max_gap < 0.001, "continuous deterministic road seed %d" % world_seed, max_gap)
	qa.check(varies, "road responds to seed")

func _item(id: String) -> ItemInstance:
	for node: Node in world.items_root.get_children():
		if node is ItemInstance and node.net_id == id and not node.is_queued_for_deletion():
			return node
	return null

func _garage() -> void:
	qa.check(world.is_in_group("world_root") and world.has_node("GarageStart") and bus is Minibus
		and bus == GameManager.active_vehicle and player is PlayerController and player.is_local_player
		and world.players_root.get_child_count() == 1, "garage, live bus and local player")
	for name: String in ["HUD", "InventoryUI", "NotificationOverlay"]:
		qa.check(world.has_node(name) and world.get_node(name).is_node_ready(), "attached " + name)
	for id: String in ["std_battery", "fuel_can", "repair_wrench", "blue_duct_tape", "wheel_certificate"]:
		var key := "wheel_cert" if id == "wheel_certificate" else id
		var item := _item("garage_" + key + "_1")
		qa.check(item and item.item_data.id == id and item.global_position.distance_to(player.global_position) < 6,
			"starter " + id)
	qa.check(NetProtocol.is_within_interact_range(player, player.global_position + Vector3.RIGHT * 5)
		and not NetProtocol.is_within_interact_range(player, player.global_position + Vector3.RIGHT * 6),
		"network item range matches documented 5 m limit")
	qa.check(bus.get_telemetry().fuel == 10 and not bus.try_start_engine().ok, "world starts without battery")

func _measure() -> void:
	var nodes := world.find_children("*", "", true, false).size() + 1
	var bodies := world.find_children("*", "PhysicsBody3D", true, false).size()
	var rigid := world.find_children("*", "RigidBody3D", true, false).size()
	var start := Time.get_ticks_usec()
	var frames := Engine.get_process_frames()
	for i: int in 60:
		await tree.physics_frame
	var elapsed_ms := (Time.get_ticks_usec() - start) / 1000.0
	var frame_count := maxi(1, Engine.get_process_frames() - frames)
	var after := world.find_children("*", "", true, false).size() + 1
	print("METRIC nodes=%d after=%d physics_bodies=%d rigid=%d wall_ms/physics_step=%.3f wall_ms/frame=%.3f frames=%d" %
		[nodes, after, bodies, rigid, elapsed_ms / 60, elapsed_ms / frame_count, frame_count])
	qa.check(nodes < 30000 and after <= nodes + 50 and bodies < 3000 and rigid < 200, "bounded world and idle growth")

func _tower() -> void:
	var tower: RknTower = load("res://enemies/rkn_tower/rkn_tower.tscn").instantiate()
	tower.position = bus.position + Vector3.RIGHT * 70
	world.add_child(tower)
	tower._rng.seed = 7
	bus.install_part(&"Battery", ItemDatabase.create_part(&"std_battery"))
	bus.try_start_engine()
	bus.toggle_headlights()
	qa.check(tower.is_in_group("rkn_towers") and tower.current_state == State.PATROL, "tower patrol")
	tower._process(0.01)
	qa.check(tower.current_state == State.DETECT, "tower detects lit vehicle")
	bus.stop_engine()
	bus.toggle_headlights()
	tower._process(0.1)
	qa.check(tower.current_state == State.PATROL and GameManager.active_effects.is_empty(), "stealth aborts detection")
	bus.try_start_engine()
	bus.toggle_headlights()
	var states: Array[int] = [tower.current_state]
	for i: int in 180:
		tower._process(0.1)
		if states.back() != tower.current_state:
			states.append(tower.current_state)
		if tower.current_state == State.COOLDOWN:
			break
	qa.check(states == [State.PATROL, State.DETECT, State.SCAN, State.RESTRICT, State.CHASE, State.COOLDOWN],
		"tower state transitions", states)
	var effect: StringName = tower.ABILITIES[tower._chosen_ability_idx].effect
	qa.check(GameManager.has_effect(effect) and GameManager.get_effect_remaining(effect) > 0
		and GameManager.get_effect_metadata(effect).get("source") == "rkn_tower", "tower applies restriction")
	GameManager.clear_effect(effect)
	bus.stop_engine()
	# Exercise the exact items promised by each restriction's in-game hint.
	var counters := {Contracts.EFFECT_INTERNET_BY_COUPON: &"rkn_coupon",
		Contracts.EFFECT_GOVERNMENT_REQUEST: &"wheel_certificate",
		Contracts.EFFECT_SPEED_THROTTLING: &"rkn_coupon", Contracts.EFFECT_WHITE_LIST: &"wheel_certificate"}
	for i: int in tower.ABILITIES.size():
		var id: StringName = tower.ABILITIES[i].effect
		if not counters.has(id):
			continue
		tower._chosen_ability_idx = i
		tower._apply_selected_ability()
		player.carry_controller.restore_held_item(ItemDatabase.create_item(counters[id]))
		qa.check(GameManager.has_effect(id) and player.carry_controller.use_held_item(bus)
			and not GameManager.has_effect(id) and player.carry_controller.held_item == null,
			"counterplay %s clears %s" % [counters[id], id])
		player.carry_controller.restore_held_item(null)
		GameManager.clear_effect(id)
	tower.free()

func _passengers() -> void:
	var ids := PassengerBehaviors.get_all_ids()
	qa.check(ids.size() == 6, "six passenger behaviors")
	var notifications: Array[String] = []
	var handler := func(title: String, _body: String, _severity: String, _stamp: String) -> void:
		notifications.append(title)
	EventBus.notification_posted.connect(handler)
	for id: StringName in ids:
		var npc := PassengerNPC.new()
		npc.setup(id)
		world.add_child(npc)
		# Pick a repeatable roll with a successful repair and no random disappearance.
		var probe := RandomNumberGenerator.new()
		probe.seed = 7
		while true:
			var before := probe.state
			var roll := probe.randf()
			if roll > 0.3 and roll < 0.6:
				npc._rng.state = before
				break
		var data := npc.data
		qa.check(data.id == id and data.desired_ride_distance_m > 0 and npc.board_minibus(bus)
			and npc.get_parent() == bus and not npc.board_minibus(bus), "board " + id)
		player.health = 60
		bus.damage_system.engine_health = 60
		if not bus.headlights_on:
			bus.toggle_headlights()
		var charge: float = bus.get_telemetry().battery_charge
		var old_pos := npc.position
		var money := GameManager.rubles
		notifications.clear()
		npc._process(data.tick_interval_sec)
		var changed := false
		match id:
			&"grandma": changed = player.health == 76
			&"uncle_serezha": changed = bus.get_telemetry().engine_health == 72
			&"crypto_bro":
				changed = GameManager.rubles > money
				qa.check(bus.get_telemetry().battery_charge < charge, "crypto mining drains battery",
					[charge, bus.get_telemetry().battery_charge])
			&"rkn_officer": changed = not bus.headlights_on
			&"courier": changed = notifications.has("КУРЬЕР")
			&"strange_passenger": changed = npc.position != old_pos
		qa.check(changed, "periodic tick " + id)
		money = GameManager.rubles
		# Each ride is a separate scenario. Avoid crossing the checkpoint here.
		GameManager.distance_meters = npc.boarded_distance_m + data.desired_ride_distance_m
		npc._process(0.1)
		qa.check(npc.state == PassengerNPC.PassengerState.DEPARTED and npc.is_queued_for_deletion()
			and GameManager.rubles == money + data.reward_rubles, "drop-off and fare " + id)
		GameManager.distance_meters = 0
	EventBus.notification_posted.disconnect(handler)

func _events() -> void:
	var director: EventDirector = world.event_director
	var events := director.get_loaded_events()
	qa.check(events.size() == 15 and director._news.size() >= 30, "director loads events and news")
	var fired: Array[String] = []
	var handler := func(event: Dictionary) -> void: fired.append(event.id)
	EventBus.satirical_event_triggered.connect(handler)
	for event: EventData in events:
		var old_count := fired.size()
		qa.check(director.trigger_event_by_id(event.id) and fired.size() == old_count + 1
			and fired.back() == event.id and GameManager.has_effect(event.effect_id)
			and director._event_cooldowns.get(event.id, 0) > 0, "trigger " + event.id)
		GameManager.clear_effect(event.effect_id)
	EventBus.satirical_event_triggered.disconnect(handler)
	qa.check(fired.size() == 15 and not director.trigger_event_by_id(&"nonexistent"), "15 broadcasts and unknown ID rejection")
	GameManager.distance_meters = 1200
	# Restrict the candidate pool to isolate each exclusion from per-event cooldowns.
	director._event_cooldowns.clear()
	var last := events.back() as EventData
	director._events.assign([last])
	var grace := director._heavy_grace_timer
	director._heavy_grace_timer = 0
	qa.check(director._pick_weighted_event(0) == null, "last event cannot repeat after cooldown")
	director._last_event_id = &""
	qa.check(director._pick_weighted_event(0) == last, "candidate eligible without exclusion")
	director._heavy_grace_timer = grace
	director._events.assign(events.filter(func(ev: EventData) -> bool: return ev.severity >= 2))
	qa.check(grace > 0 and not director._events.is_empty() and director._pick_weighted_event(0) == null,
		"heavy grace period excludes every heavy event")
	director._events.assign(events)
	var light := director._pick_weighted_event(0)
	qa.check(light != null and light.severity < 2, "light events remain eligible")
	var count := world.items_root.get_child_count()
	bus.fuel_system.fuel = 1
	director._process(0.1)
	director._process(0.1)
	qa.check(world.items_root.get_child_count() == count + 2
		and world.items_root.get_child(count).item_data.id == &"fuel_can"
		and world.items_root.get_child(count + 1).item_data.id == &"blue_duct_tape",
		"low fuel drops can and tape once")
	bus.try_refuel(20)
	director.set_process(false)

func _advance(index: int) -> void:
	bus.global_position.z = -index * 250.0 - 20.0
	bus.global_position.x = world.get_road_center_x(bus.global_position.z)
	chunks._process(0.3)
	await tree.process_frame
	await tree.process_frame

func _poi(index: int, name: String) -> void:
	var chunk: Node = chunks.loaded_chunks.get(index)
	var poi: Node = chunk.get_node_or_null(name) if chunk else null
	qa.check(poi != null and poi.is_node_ready() and poi.get_child_count() > 0, "POI " + name)

func _streaming() -> void:
	player.global_position.z = -10
	var original: Node = chunks.loaded_chunks[0]
	await _advance(4)
	_poi(4, "PoiGasStation_4")
	qa.check(chunks.loaded_chunks.has_all(range(2, 11)) and not chunks.loaded_chunks.has(11)
		and Contracts.CHUNKS_BEHIND == 2 and Contracts.CHUNKS_AHEAD == 6, "stream two behind and six ahead")
	qa.check(chunks.is_chunk_occupied(0) and chunks.loaded_chunks.get(0) == original
		and chunks.is_chunk_occupied(4), "occupied player and bus chunks retained")
	_poi(10, "PoiPvz_10")
	var loot := _item("azs_4_fuel")
	if loot:
		player.global_position = loot.global_position + Vector3.RIGHT
	qa.check(loot and player.carry_controller.pickup_world_item(loot, true), "collect fuel at station")
	chunks.set_poi_flag(4, "qa_visited")
	player.global_position = bus.global_position
	await _advance(10)
	qa.check(not chunks.loaded_chunks.has(0) and not chunks.is_chunk_occupied(0), "vacated chunk unloaded")
	_poi(15, "PoiGarages_15")
	player.global_position = bus.global_position
	await _advance(11)
	qa.check(not chunks.loaded_chunks.has(4), "station unloaded")
	await _advance(4)
	qa.check(chunks.get_poi_flag(4, "qa_visited") and _item("azs_4_fuel") == null
		and _item("azs_4_nokia") != null and "azs_4_fuel" in GameManager.visited_chunk_states[4].looted_net_ids,
		"revisit retains POI flags without respawning loot")
	var tower: RknTower = chunks.loaded_chunks[7].get_node("RknTower_7")
	var original_z := tower.global_position.z
	var patrol_z := tower._patrol_origin.z
	var bus_z := bus.global_position.z
	var player_z := player.global_position.z
	var garage_z: float = world.garage_start.global_position.z
	var item := _item("azs_4_nokia")
	var item_z := item.global_position.z
	var x := world.get_road_center_x(bus_z)
	chunks.apply_origin_shift(10000)
	qa.check(chunks.get_chunk_index_for_local_z(bus.global_position.z) == 4 and bus.global_position.z == bus_z + 10000
		and player.global_position.z == player_z + 10000 and is_equal_approx(x, world.get_road_center_x(bus.global_position.z))
		and is_equal_approx(item.global_position.z, item_z + 10000), "origin preserves road, player, bus and item")
	qa.check(is_equal_approx(tower.global_position.z, original_z + 10000), "origin shifts chunk tower exactly once",
		tower.global_position.z - original_z)
	qa.check(is_equal_approx(tower._patrol_origin.z, patrol_z + 10000), "origin shifts patrol coordinates",
		tower._patrol_origin.z - patrol_z)
	qa.check(is_equal_approx(world.garage_start.global_position.z, garage_z + 10000),
		"origin keeps garage at route start", world.garage_start.global_position.z - garage_z)
	chunks.apply_origin_shift(-10000)
	player.global_position = bus.global_position
	await _advance(15)
	_poi(20, "PoiCheckpoint_5000m")
	var kpp: Node3D = chunks.loaded_chunks[20].get_node("PoiCheckpoint_5000m")
	var offset := kpp.global_position.x - world.get_road_center_x(-5000)
	print("CHECKPOINT lateral_offset=%.3f m" % offset)
	qa.check(absf(offset) < 1 and kpp.global_position.z == -5000, "arch centered on 5000 m road", offset)

func _finish() -> void:
	var checkpoints: Array[float] = []
	var victories: Array[bool] = []
	var checkpoint := func(distance: float, _name: String) -> void: checkpoints.append(distance)
	var ended := func(won: bool, _reason: String) -> void: victories.append(won)
	EventBus.checkpoint_reached.connect(checkpoint)
	EventBus.session_ended.connect(ended)
	bus.global_position = Vector3(world.get_road_center_x(-5001), 1.15, -5001)
	bus.set_physics_active(true)
	for i: int in 10:
		await tree.physics_frame
		await tree.process_frame
	qa.check(GameManager.checkpoint_reached_flag and GameManager.distance_meters >= 5000
		and not checkpoints.is_empty() and checkpoints[0] >= 5000, "reach checkpoint on road", checkpoints)
	qa.check(GameManager.current_state == Contracts.GameState.VICTORY, "victory screen state")
	qa.check(victories == [true], "one successful session end on centerline", victories.duplicate())
	# Cross the physical trigger too, even if it is misplaced on this seed.
	var arch: Node3D = chunks.loaded_chunks[20].get_node("PoiCheckpoint_5000m")
	bus.global_position = arch.global_position + Vector3.UP
	for i: int in 6:
		await tree.physics_frame
	qa.check(checkpoints.size() == 1, "one checkpoint signal including physical trigger", checkpoints)
	qa.check(victories == [true], "physical crossing completes session once", victories)
	EventBus.checkpoint_reached.disconnect(checkpoint)
	EventBus.session_ended.disconnect(ended)

func _resume_long_run() -> void:
	GameManager.set_game_state(Contracts.GameState.PLAYING)
	bus.set_physics_active(false)
	bus.global_position = Vector3(world.get_road_center_x(-12050), 1.15, -12050)
	player.global_position = bus.global_position + Vector3.RIGHT * 3
	world._process(0.1)
	chunks._process(0.3)
	await tree.process_frame
	await tree.process_frame
	qa.check(chunks.get_chunk_index_for_local_z(bus.global_position.z) == 48
		and absf(bus.global_position.z + 2050) < 0.1, "automatic shift beyond 12 km")
	var snapshot: Dictionary = JSON.parse_string(JSON.stringify(GameManager.collect_save_data()))
	world.free()
	GameManager.set_game_state(Contracts.GameState.LOADING)
	GameManager.reset_run()
	GameManager.pending_load_data = snapshot
	world = load("res://world/world.tscn").instantiate()
	tree.root.add_child(world)
	player = GameManager.local_player
	bus = world.minibus
	chunks = world.chunk_manager
	await tree.process_frame
	await tree.process_frame
	qa.check(player.inventory.has_item(&"fuel_can") and bus.get_telemetry().battery_installed
		and chunks.get_poi_flag(4, "qa_visited") and _item("azs_4_fuel") == null,
		"world reload restores inventory, battery and looted POI")
	var true_z := bus.global_position.z - chunks.world_origin_offset_z
	qa.check(absf(true_z + 12050) < 0.1 and chunks.get_chunk_index_for_local_z(bus.global_position.z) == 48
		and chunks.loaded_chunks.has(48), "world reload restores route after origin shift",
		[true_z, GameManager.distance_meters, chunks.loaded_chunks.keys()])
