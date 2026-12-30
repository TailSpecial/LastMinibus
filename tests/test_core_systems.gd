extends RefCounted

const Results = preload("res://tests/results.gd")
const Sfx = preload("res://assets/audio/sfx_factory.gd")
const Hud = preload("res://ui/hud/hud.gd")
const IDS := ["fuel_can", "repair_wrench", "blue_duct_tape", "std_engine", "tractor_engine",
	"std_battery", "old_nokia", "std_radiator", "std_fuel_tank", "desk_fan", "std_wheel",
	"fridge_door", "soviet_carpet", "shopping_cart", "dashboard_icon", "rkn_coupon",
	"wheel_certificate", "grandma_pirozhki", "pvz_parcel", "spravka_no_spravka"]
var qa: Results

func run(tree: SceneTree, results: Results) -> bool:
	qa = results
	GameManager.reset_run(123456)
	var ids := ItemDatabase.get_all_item_ids()
	qa.check(ids.size() >= 20, "catalogue size", ids.size())
	for id: StringName in IDS:
		var item := ItemDatabase.create_item(id)
		qa.check(ids.count(id) == 1 and item != null and item.id == id and item.mass > 0
			and not item.display_name.is_empty() and not item.description.is_empty()
			and (item.category != Contracts.ItemCategory.VEHICLE_PART or
				(item.part_data != null and item.part_data.id == id and not item.part_data.compatible_slots.is_empty())),
			"catalogue " + id)
	_inventory()
	_persistence()
	_content()
	for sound: StringName in Sfx.LENGTHS:
		var wave := Sfx.synthesize(sound)
		qa.check(wave is AudioStreamWAV and wave.format == AudioStreamWAV.FORMAT_16_BITS
			and wave.mix_rate == 22050 and absf(wave.get_length() - Sfx.LENGTHS[sound]) < 0.001
			and wave.data.count(0) < wave.data.size(), "PCM " + sound)
	for alias: StringName in Sfx.ALIASES:
		qa.check(Sfx.synthesize(alias) == Sfx.synthesize(Sfx.ALIASES[alias]), "PCM alias " + alias)
	_dashboard_audio(tree)
	_gear_controls(tree)
	_polish_checks(tree)
	GameManager.reset_run()
	return true


func _polish_checks(tree: SceneTree) -> void:
	# 1. Verify Hud reuses existing AudioManager instead of duplicating it
	GameManager.local_player = null
	var shared_audio := Sfx.new()
	shared_audio.name = "AudioManager"
	tree.root.add_child(shared_audio)
	var hud2 := Hud.new()
	tree.root.add_child(hud2)
	qa.check(hud2.get_node_or_null("AudioManager") == null, "HUD reuses global AudioManager without duplicating")
	hud2.free()
	shared_audio.free()

	# 2. Verify WeatherSystem garage shelter detection
	var ws := WeatherSystem.new()
	tree.root.add_child(ws)
	qa.check(ws._is_point_in_garage(Vector3(-3.0, 1.5, 0.5)) and not ws._is_point_in_garage(Vector3(0.0, 1.5, -50.0)),
		"weather shelter detects garage interior vs highway")
	ws.free()

	# 3. Verify Minibus horn, dome light, and passenger horn rejection
	var bus: Minibus = load("res://vehicle/minibus.tscn").instantiate()
	tree.root.add_child(bus)
	var dome: OmniLight3D = bus.get_node_or_null("Coachwork/CabinDomeLight") as OmniLight3D
	qa.check(dome != null and not dome.visible, "cabin dome light built and off initially")
	bus.install_part(Contracts.SLOT_BATTERY, ItemDatabase.create_part(Contracts.ITEM_STD_BATTERY))
	bus.fuel_system.battery_charge = 50.0
	bus.toggle_headlights()
	qa.check(dome != null and dome.visible, "cabin dome light turns on with headlights")
	qa.check(bus.honk_horn() and not bus.honk_horn(), "horn fires once and respects cooldown")
	bus.free()

	# 4. Verify RKN tower reacts to nearby horn and ignores distant horn
	var tower: Node = (load("res://enemies/rkn_tower/rkn_tower.tscn") as PackedScene).instantiate()
	tree.root.add_child(tower)
	tower.call("on_horn_heard", Vector3(200.0, 0.0, 0.0))
	qa.check(int(tower.get("current_state")) == Contracts.RknState.PATROL, "RKN tower ignores distant horn")
	tower.call("on_horn_heard", Vector3(30.0, 0.0, 0.0))
	qa.check(int(tower.get("current_state")) == Contracts.RknState.DETECT, "RKN tower detects nearby horn")
	tower.free()

	# 5. Verify DeliveryRobot horn startle & WorldEnvironmentController alarm tint
	var rover: Node = load("res://enemies/delivery_robot/delivery_robot.gd").new()
	tree.root.add_child(rover)
	rover.call("on_horn_heard", Vector3(10.0, 0.0, 0.0))
	qa.check(float(rover.get("_startle_timer")) > 0.0, "delivery robot startled by nearby horn")
	rover.free()
	var env_ctrl: Node = load("res://world/environment/world_environment_controller.gd").new()
	tree.root.add_child(env_ctrl)
	EventBus.rkn_state_changed.emit(Contracts.RknState.SCAN, 0.5, "scan")
	var scan_tint: float = float(env_ctrl.get("_alarm_tint_target"))
	EventBus.rkn_state_changed.emit(Contracts.RknState.PATROL, 0.0, "")
	qa.check(scan_tint > 0.5 and float(env_ctrl.get("_alarm_tint_target")) == 0.0, "sky alarm tint tracks RKN scan state")
	env_ctrl.free()

	# 6. Verify Avos-FM radio cycling, looping streams, and RKN jamming
	var radio_sfx := Sfx.new()
	tree.root.add_child(radio_sfx)
	qa.check(radio_sfx.cycle_radio() == 1 and radio_sfx.get_radio_label() == "88.4 Лоуфай"
		and radio_sfx._radio_player.playing, "radio switches to lo-fi channel")
	GameManager.apply_effect(Contracts.EFFECT_ELECTRONICS_BLOCK, "QA", "QA", 5.0)
	radio_sfx._update_radio()
	qa.check(radio_sfx.get_radio_label() == "ПОМЕХИ РКН"
		and radio_sfx._radio_player.stream == Sfx.synthesize(&"radio_static"), "radio jams to RKN static on electronics block")
	GameManager.clear_effect(Contracts.EFFECT_ELECTRONICS_BLOCK)
	qa.check(radio_sfx.cycle_radio() == 2 and radio_sfx.cycle_radio() == 3 and radio_sfx.cycle_radio() == 0
		and not radio_sfx._radio_player.playing, "radio cycles through all channels and turns off")
	radio_sfx.free()

func _dashboard_audio(tree: SceneTree) -> void:
	var hud := Hud.new()
	tree.root.add_child(hud)
	var audio: Sfx = hud.get_node("AudioManager")
	for layer: AudioStreamPlayer in [audio._idle, audio._rev]:
		var loop := layer.stream as AudioStreamWAV
		qa.check(loop != null and loop != Sfx.synthesize(&"engine_idle") and loop.loop_mode == AudioStreamWAV.LOOP_FORWARD
			and loop.data.count(0) < loop.data.size(), "recorded engine loop decoded " + str(layer.name))
	EventBus.vehicle_telemetry_updated.emit({"engine_running": false})
	EventBus.sfx_requested.emit(&"engine_start", Vector3.ZERO)
	audio._process(0.10)
	var early_db: float = audio._idle.volume_db
	audio._process(0.35)
	qa.check(audio._starter.stream is AudioStreamOggVorbis and audio._starter.playing
		and audio._idle.volume_db > early_db + 6.0, "starter and idle fade-in")
	EventBus.vehicle_telemetry_updated.emit({"engine_running": true, "speed_kmh": 47.5})
	qa.check(hud._gear.text == "1" and hud._mode.text == "АВТО" and hud._rpm.text == "2810 об/мин"
		and audio._target_rpm == 2810.0, "legacy speed and transmission fallback")
	var data := {"engine_running": true, "gear": 0, "auto_transmission": false,
		"speed_kmh": 0.0, "engine_rpm": 4100.0, "throttle_load": 1.0}
	EventBus.vehicle_telemetry_updated.emit(data)
	audio._process(0.50)
	var pitch: float = audio._rev.pitch_scale
	var gain: float = audio._rev.volume_db
	qa.check(pitch > 1.5 and hud._gear.text == "N" and hud._mode.text == "МЕХ"
		and hud._tach_color == Hud.RPM_WARN, "stationary neutral revs and orange tachometer")
	data.merge({"gear": 1, "engine_rpm": 2400.0, "shifting": true}, true)
	EventBus.vehicle_telemetry_updated.emit(data)
	audio._process(0.22)
	qa.check(audio._rev.pitch_scale < pitch - 0.3 and audio._rev.volume_db < gain - 4.0,
		"shift drops pitch and cuts load")
	data.merge({"gear": -1, "engine_rpm": 4800.0, "shifting": false}, true)
	EventBus.vehicle_telemetry_updated.emit(data)
	audio._process(0.50)
	var cut_db: float = audio._rev.volume_db
	audio._process(0.10)
	qa.check(hud._gear.text == "R" and hud._lit_segments == Hud.TACH_SEGMENTS and hud._tach_color == Hud.RPM_RED
		and audio._rev.volume_db > cut_db + 5.0 and audio._cooldown.has(&"engine_rev_limiter"), "redline governor pulse")
	EventBus.vehicle_telemetry_updated.emit({"engine_running": false})
	audio._process(0.18)
	qa.check(audio._rev.playing and audio._rev.pitch_scale < 1.5 and hud._lit_segments == 0, "shutdown spin-down")
	audio._process(0.18)
	qa.check(not audio._idle.playing and not audio._rev.playing, "engine loops stop after fade")
	hud.free()

func _gear_controls(tree: SceneTree) -> void:
	var bus: Minibus = load("res://vehicle/minibus.tscn").instantiate()
	if not bus.has_method("shift_gear_up") or not bus.has_method("shift_gear_down") or not bus.has_method("toggle_transmission_mode"):
		bus.free()
		return
	tree.root.add_child(bus)
	var player: PlayerController = load("res://player/player.tscn").instantiate()
	tree.root.add_child(player)
	player.setup_player(1, true)
	var action := InputEventKey.new()
	action.pressed = true
	action.physical_keycode = KEY_SHIFT
	qa.check(player.enter_vehicle(bus, 1) and not player._handle_vehicle_key(action), "passenger cannot shift")
	NetworkManager.vehicle_replicator.bind_world(bus)
	NetworkManager.player_spawner.players[1] = player
	NetworkManager.request_vehicle_gear_shift(1)
	NetworkManager.request_vehicle_gear_mode()
	var state := bus.get_telemetry()
	qa.check(state.get("gear", -1) == 0 and state.get("auto_transmission", false), "server rejects passenger gearbox requests")
	player.switch_seat(0)
	qa.check(player._handle_vehicle_key(action) and bus.get_telemetry().get("gear", -1) == 1, "driver shifts up")
	action.physical_keycode = KEY_CTRL
	qa.check(player._handle_vehicle_key(action) and bus.get_telemetry().get("gear", -1) == 0, "driver shifts down")
	action.physical_keycode = KEY_T
	var automatic: bool = bus.get_telemetry().get("auto_transmission", true)
	qa.check(player._handle_vehicle_key(action) and bus.get_telemetry().get("auto_transmission", true) != automatic,
		"driver toggles automatic transmission")
	NetworkManager.request_vehicle_gear_shift(-1)
	qa.check(bus.get_telemetry().get("gear", 0) == -1, "server accepts driver downshift")
	NetworkManager.request_vehicle_gear_shift(1)
	NetworkManager.request_vehicle_gear_mode()
	state = bus.get_telemetry()
	qa.check(state.get("gear", -1) == 0 and state.get("auto_transmission", false), "server accepts driver upshift and mode")
	NetworkManager.player_spawner.players.erase(1)
	NetworkManager.vehicle_replicator.bind_world(null)
	player.exit_vehicle()
	player.free()
	bus.free()

func _inventory() -> void:
	var bag := InventoryComponent.new()
	bag.base_slots = 2
	var can := ItemDatabase.create_item(&"fuel_can")
	can.fuel_amount = 6.25
	var part := ItemDatabase.create_item(&"std_battery")
	part.part_data.durability = 42
	qa.check(bag.add_item(can) and not bag.add_item(can), "add once per instance")
	qa.check(bag.add_item(part) and not bag.add_item(ItemDatabase.create_item(&"repair_wrench"))
		and bag.get_total_mass() == can.mass + part.mass, "capacity and mass")
	var saved := bag.serialize()
	qa.check(bag.remove_item_at(0) == can and bag.remove_item_by_id(part.id) == part
		and bag.remove_item_at(-1) == null and bag.get_all_items().is_empty(), "remove by slot and ID")
	bag.deserialize(JSON.parse_string(JSON.stringify(saved)))
	qa.check(bag.serialize() == saved and bag.get_item(0) != can and bag.get_item(0).fuel_amount == 6.25
		and bag.get_item(1).part_data.durability == 42, "inventory round trip", bag.serialize())
	bag.clear()
	GameManager.apply_effect(Contracts.EFFECT_WHITE_LIST, "QA", "QA", 10)
	for id: StringName in [&"old_nokia", &"pvz_parcel"]:
		qa.check(not bag.add_item(ItemDatabase.create_item(id)), "white list rejects " + id)
	qa.check(bag.add_item(can), "white list allows domestic fuel")
	GameManager.clear_effect(Contracts.EFFECT_WHITE_LIST)
	qa.check(bag.add_item(ItemDatabase.create_item(&"old_nokia")), "imports unblocked")
	bag.free()

# Compile the original scripts in memory, substituting only their fixed file paths.
# Never move or write the user's primary, temporary, backup or settings files.
func _isolated(path: String, prefix: String) -> Node:
	var script := GDScript.new()
	script.source_code = FileAccess.get_file_as_string(path).replace("user://", prefix)
	if script.reload() != OK:
		return null
	return script.new()

func _persistence() -> void:
	var prefix := "res://tests/.qa_%s_%s_" % [OS.get_process_id(), Time.get_ticks_usec()]
	var store: Node = _isolated("res://core/save_manager.gd", prefix)
	var settings: Node = _isolated("res://core/game_settings.gd", prefix)
	if not qa.check(store != null and settings != null and store.SAVE_PATH.begins_with(prefix)
			and store.BACKUP_PATH.begins_with(prefix) and store.TEMP_PATH.begins_with(prefix)
			and settings.SETTINGS_PATH.begins_with(prefix), "isolated temporary paths"):
		return
	GameManager.update_distance(1030.25)
	GameManager.rubles = 731
	GameManager.visited_chunk_states[4] = {"looted_net_ids": ["azs_4_fuel"]}
	GameManager.apply_effect(&"test", "QA", "test", 15, "wait", {"stage": 2})
	var state := GameManager.collect_save_data()
	qa.check(store.save_game(state) and store.has_save(), "save collected run")
	GameManager.reset_run()
	GameManager.restore_run_state(store.load_game())
	qa.check(GameManager.world_seed == 123456 and GameManager.rubles == 731
		and GameManager.distance_meters == 1030.25 and GameManager.visited_chunk_states == state.visited_chunk_states
		and GameManager.get_effect_remaining(&"test") == 15 and GameManager.get_effect_metadata(&"test").stage == 2,
		"restore seed, money, distance, visited chunks and effects")
	qa.check(not store.save_game({"world_seed": "bad"}) and store.save_game({"world_seed": 2})
		and store.load_game().world_seed == 2, "schema rejection and replacement")
	var broken := FileAccess.open(store.SAVE_PATH, FileAccess.WRITE)
	broken.store_string("{")
	broken.close()
	qa.check(store.load_game().get("world_seed") == 123456, "recover backup after damaged primary")
	store.delete_save()
	store.free()
	settings.player_name = "Тест"
	settings.fov = 95
	settings.master_volume_db = -12
	settings.mouse_sensitivity = 0.005
	settings.vsync_enabled = false
	settings.volumetric_fog_enabled = false
	settings.ui_scale = 1.25
	settings.save_settings()
	var reader: Node = _isolated("res://core/game_settings.gd", prefix)
	reader.load_settings()
	qa.check(reader.player_name == "Тест" and reader.fov == 95 and reader.master_volume_db == -12
		and is_equal_approx(reader.mouse_sensitivity, 0.005) and not reader.vsync_enabled
		and not reader.volumetric_fog_enabled and reader.ui_scale == 1.25, "settings round trip")
	DirAccess.remove_absolute(settings.SETTINGS_PATH)
	settings.free()
	reader.free()
	GameSettings.apply_settings()

func _json(path: String) -> Dictionary:
	var json := JSON.new()
	var valid := json.parse(FileAccess.get_file_as_string("res://content/" + path)) == OK and json.data is Dictionary
	qa.check(valid, path, json.get_error_message())
	return json.data if valid else {}

func _strings(row: Dictionary, fields: Array) -> bool:
	for field: String in fields:
		if not row.get(field) is String or row[field].strip_edges().is_empty():
			return false
	return true

func _content() -> void:
	var events: Array = _json("memes/events_ru.json").get("events", [])
	var seen := {}
	qa.check(events.size() == 15, "15 events", events.size())
	for row: Dictionary in events:
		var valid := _strings(row, ["id", "title", "description", "category", "effect_id", "counterplay_hint"])
		valid = valid and not seen.has(row.id) and row.enabled is bool and row.enabled and row.conditions is Dictionary
		valid = valid and Contracts.EventCategory.has(row.category.to_upper()) and row.effect_id == row.id.to_upper()
		for key: String in ["weight", "cooldown", "duration", "severity"]:
			valid = valid and typeof(row.get(key)) in [TYPE_INT, TYPE_FLOAT] and row[key] >= 0
		qa.check(valid and row.weight > 0 and row.duration > 0 and row.severity <= 3,
			"event schema " + str(row.get("id")), row)
		seen[row.get("id")] = true
	var news: Array = _json("news/news_ru.json").get("news", [])
	seen.clear()
	for row: Dictionary in news:
		if _strings(row, ["headline", "body", "source_tag"]):
			seen[row.headline] = true
	qa.check(news.size() >= 30 and seen.size() == news.size(), "unique radio news", news.size())
	var passengers: Array = _json("dialogues/passengers_ru.json").get("passengers", [])
	seen.clear()
	for row: Dictionary in passengers:
		if _strings(row, ["id", "display_name", "greeting_line", "boarding_line", "quip", "dropoff_line"]):
			seen[row.id] = true
	qa.check(seen.size() == 6 and passengers.size() == 6 and seen.has_all(PassengerBehaviors.get_all_ids()),
		"six passenger dialogue sets", seen)
	var ru := _json("localization/strings_ru.json")
	qa.check(_strings(ru.get("menu", {}), ["new_game", "resume", "host", "join", "settings", "quit"])
		and _strings(ru.get("hud", {}), ["health", "stamina", "effects", "map"])
		and _strings(ru.get("stamps", {}), ["victory", "restricted", "ok"])
		and ru.get("tips", []).size() > 0, "Russian menu, HUD, stamps and tips")
