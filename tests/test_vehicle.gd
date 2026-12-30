extends RefCounted

const Results = preload("res://tests/results.gd")
var qa: Results
var bus: Minibus

func run(tree: SceneTree, results: Results) -> bool:
	qa = results
	GameManager.reset_run()
	GameManager.set_game_state(Contracts.GameState.PLAYING)
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(shape)
	tree.root.add_child(floor_body)
	bus = load("res://vehicle/minibus.tscn").instantiate()
	bus.position.y = 1.15
	tree.root.add_child(bus)
	for i: int in 60:
		await tree.physics_frame
	_garage()
	if "--bus-audit" in OS.get_cmdline_user_args():
		bus.set_physics_active(false)
		for mode: int in 3:
			if mode == 1:
				_parts()
				bus.install_part(&"Cargo", ItemDatabase.create_part(&"shopping_cart"))
			if mode == 2:
				bus.install_part(&"Battery", ItemDatabase.create_part(&"old_nokia"))
				bus.install_part(&"DoorRight", ItemDatabase.create_part(&"fridge_door"))
				bus.install_part(&"Roof", ItemDatabase.create_part(&"dashboard_icon"))
				bus.install_part(&"Electronics", ItemDatabase.create_part(&"desk_fan"))
			await tree.process_frame
			var findings := preload("res://tests/flicker_checker.gd").audit_subtree(bus, {"min_face_gap": 0.008})
			print("AUDIT ", mode, " ", findings.size())
			for f: String in findings:
				print(f)
		tree.quit()
		await tree.process_frame
	_seats(tree)
	await _transmission(tree)
	await _drive(tree)
	_parts()
	_damage()
	bus.free()
	floor_body.free()
	GameManager.reset_run()
	return true

func _garage() -> void:
	var tel := bus.get_telemetry()
	qa.check(tel.has_all(["speed_kmh", "fuel", "max_fuel", "body_health", "max_body_health",
		"engine_health", "max_engine_health", "engine_temp", "engine_running", "headlights_on",
		"handbrake", "battery_installed", "battery_charge", "total_mass", "slots_summary",
		"driver_peer_id", "occupied_seats", "gear", "gear_label", "gear_ratio", "engine_rpm", "max_rpm",
		"throttle_load", "shifting", "auto_transmission"]), "telemetry contract")
	qa.check(bus.mass >= 2200 and tel.total_mass == bus.mass and tel.fuel == 10 and tel.max_fuel == 70,
		"garage mass and tank", tel)
	qa.check(tel.body_health == 100 and tel.engine_health == 100, "garage health", tel)
	var stock := bus.get_installed_part(&"FuelTank")
	var replacement := ItemDatabase.create_part(&"std_fuel_tank")
	qa.check(stock.id == replacement.id and stock.mass == replacement.mass,
		"stock and replacement tank agree on mass", [stock.mass, replacement.mass])
	qa.check(tel.slots_summary.size() == 14 and bus.get_installed_part(&"Battery") == null
		and not tel.battery_installed and not bus.try_start_engine().ok and not bus.engine_running,
		"empty battery slot prevents ignition")
	var nokia := ItemDatabase.create_part(&"old_nokia")
	bus.install_part(&"Electronics", nokia)
	qa.check(bus.has_electronics_shield() and bus.get_telemetry().battery_charge == 80
		and bus.try_start_engine().ok, "Nokia backup starts without primary")
	bus.stop_engine()
	qa.check(bus.remove_part(&"Electronics") == nokia and not bus.has_electronics_shield()
		and not bus.try_start_engine().ok, "backup removal")
	bus.install_part(&"Battery", ItemDatabase.create_part(&"std_battery"))
	qa.check(bus.try_start_engine().ok and bus.engine_running and bus.get_telemetry().battery_charge == 98,
		"standard battery starts engine")
	qa.check(bus.try_refuel(20.0) == 20.0 and bus.try_refuel(-5) == 0 and bus.get_telemetry().fuel == 30,
		"refuel to 30 L")

func _seats(tree: SceneTree) -> void:
	var player: PlayerController = load("res://player/player.tscn").instantiate()
	tree.root.add_child(player)
	player.setup_player(1, true)
	qa.check(player.enter_vehicle(bus, 0) and bus.get_telemetry().driver_peer_id == 1
		and bus.request_enter_seat(2, 0) == -1, "driver seat exclusive")
	player.switch_seat(1)
	qa.check(player.current_seat_index == 1 and bus.get_telemetry().driver_peer_id == 0
		and bus.seats.get_seat_of_peer(1) == 1, "switch to passenger")
	player.toggle_cabin_walk()
	qa.check(player.cabin_free_walk and bus.get_cabin_bounds().has_point(player.cabin_local_pos)
		and player.global_position.is_equal_approx(bus.to_global(player.cabin_local_pos)), "walk in cabin")
	player.toggle_cabin_walk()
	qa.check(not player.cabin_free_walk and player.current_seat_index == 1, "return to seat")
	player.exit_vehicle()
	qa.check(not player.in_vehicle and bus.get_telemetry().occupied_seats.is_empty()
		and absf(player.global_position.x) > 1.4 and absf(player.global_position.y) < 0.2,
		"safe exit to ground beside bus", player.global_position)
	player.free()

func _transmission(tree: SceneTree) -> void:
	for i: int in 24:
		await tree.physics_frame
	var tel := bus.get_telemetry()
	qa.check(tel.auto_transmission and tel.gear == 0 and tel.gear_label == "N" and tel.gear_ratio == 0.0
		and tel.engine_rpm > 650 and tel.engine_rpm < 1100 and tel.max_rpm == 4800, "automatic idle", tel)
	qa.check(not bus.toggle_transmission_mode(), "manual selector")
	qa.check(bus.shift_gear_up() == 1 and bus.get_telemetry().shifting and bus.shift_gear_down() == 0,
		"manual first and neutral")
	bus.set_driver_input(1, 0, 0, false)
	var start := bus.global_position
	for i: int in 65:
		await tree.physics_frame
	tel = bus.get_telemetry()
	qa.check(tel.engine_rpm > 2000 and tel.engine_rpm <= tel.max_rpm and tel.gear == 0 and not tel.shifting
		and start.distance_to(bus.global_position) < 0.1, "neutral free revs without drive", tel)
	var snap := bus.get_network_snapshot()
	qa.check(snap.has_all(["gear", "engine_rpm", "throttle_load", "shifting", "auto_transmission"])
		and snap.engine_rpm == tel.engine_rpm and not snap.auto_transmission, "drivetrain snapshot")
	bus.set_driver_input(0, 0, 0, true)
	for i: int in 68:
		await tree.physics_frame
	qa.check(bus.get_telemetry().engine_rpm < 1100 and bus.toggle_transmission_mode(), "returns to automatic idle")


func _drive(tree: SceneTree) -> void:
	var start := bus.global_position
	bus.set_driver_input(1, 0, 0, false)
	var peak := 0.0
	for i: int in 300:
		await tree.physics_frame
		peak = maxf(peak, bus.get_telemetry().speed_kmh)
	var tel := bus.get_telemetry()
	qa.check(bus.global_position.z < start.z - 10 and bus.linear_velocity.z < -4.5
		and peak > 16 and peak <= 111, "forward acceleration and speed bound", tel)
	qa.check(tel.gear >= 2 and tel.gear_label == str(tel.gear), "automatic upshift", tel)
	qa.check(tel.fuel < 29.9 and tel.fuel > 0, "fuel consumed under throttle", tel.fuel)
	GameManager.apply_effect(Contracts.EFFECT_SPEED_THROTTLING, "QA", "QA", 15)
	var restricted_peak := 0.0
	for i: int in 90:
		await tree.physics_frame
		if i >= 5:
			restricted_peak = maxf(restricted_peak, bus.get_telemetry().speed_kmh)
	qa.check(restricted_peak <= 16 and bus.get_telemetry().speed_kmh > 5,
		"speed restriction while powered", restricted_peak)
	print("DRIVE peak=%.2f restricted=%.2f km/h delta_z=%.2f m fuel=%.3f L" %
		[peak, restricted_peak, bus.global_position.z - start.z, tel.fuel])
	GameManager.clear_effect(Contracts.EFFECT_SPEED_THROTTLING)
	bus.set_driver_input(0, 0, 0, true)
	for i: int in 60:
		await tree.physics_frame
	bus.set_driver_input(0, 1, 0, false)
	for i: int in 65:
		await tree.physics_frame
	tel = bus.get_telemetry()
	qa.check(tel.gear == -1 and tel.gear_label == "R" and tel.gear_ratio < 0 and bus.linear_velocity.z > 0.5,
		"automatic reverse drive", tel)
	bus.set_driver_input(0, 0, 0, true)
	bus.stop_engine()
	qa.check(bus.get_telemetry().engine_rpm == 0.0, "stopped engine reports zero RPM")

func _parts() -> void:
	var slots := {&"Engine": &"tractor_engine", &"DoorLeft": &"fridge_door", &"Roof": &"soviet_carpet",
		&"Radiator": &"desk_fan", &"Cargo": &"shopping_cart", &"Electronics": &"dashboard_icon"}
	for slot: StringName in slots:
		var old := bus.get_installed_part(slot)
		var fresh := ItemDatabase.create_part(slots[slot])
		var expected := bus.mass + fresh.mass - (old.mass if old else 0.0)
		var returned := bus.install_part(slot, fresh)
		qa.check(returned == old and bus.get_installed_part(slot) == fresh and is_equal_approx(bus.mass, expected),
			"swap and mass " + slot, [bus.mass, expected])
	var stats := bus.parts.get_aggregated_modifiers()
	qa.check(is_equal_approx(stats.torque_mult, 1.55) and is_equal_approx(stats.cooling_bonus, 1.45)
		and is_equal_approx(stats.fuel_consumption_mult, 1.6), "engine and cooling", stats)
	var bag := InventoryComponent.new()
	qa.check(bus.get_extra_cargo_slots() == 4 and bag.max_slots == bag.base_slots + 4
		and is_equal_approx(bus.get_luck_bonus(), 0.45), "cargo and luck", stats)
	var cart := bus.get_installed_part(&"Cargo")
	qa.check(bus.remove_part(&"Cargo") == cart and bus.get_installed_part(&"Cargo") == null
		and bag.max_slots == bag.base_slots, "remove cart and restore capacity")
	bag.free()
	bus.toggle_transmission_mode()
	var state := GameManager.collect_save_data()
	bus.toggle_transmission_mode()
	bus.remove_part(&"Roof")
	bus.deserialize_state(JSON.parse_string(JSON.stringify(state.vehicle)))
	qa.check(not bus.get_telemetry().auto_transmission, "manual transmission saved and restored")
	qa.check(bus.get_installed_part(&"Roof").id == &"soviet_carpet"
		and is_equal_approx(bus.get_luck_bonus(), 0.45), "load modular parts from JSON")

func _damage() -> void:
	bus.apply_damage(50, "QA")
	var hp: float = bus.get_telemetry().body_health
	qa.check(is_equal_approx(hp, 81.5), "63 percent armor mitigation", hp)
	bus.remove_part(&"DoorLeft")
	bus.remove_part(&"Roof")
	bus.apply_damage(30, "QA")
	qa.check(is_equal_approx(bus.get_telemetry().body_health, hp - 30), "unarmored damage")
	var wrench := ItemDatabase.create_item(&"repair_wrench")
	qa.check(bus.repair_vehicle(wrench.repair_amount, "body") == 28
		and is_equal_approx(bus.get_telemetry().body_health, hp - 2), "wrench repair")
	bus.apply_damage(50, "QA", true)
	var tape := ItemDatabase.create_item(&"blue_duct_tape")
	qa.check(bus.repair_vehicle(tape.repair_amount, "engine", true) == 35
		and bus.get_telemetry().engine_health == 85, "temporary tape repair")
	bus.damage_system.update_temperature(300, false, 0, 1)
	qa.check(bus.get_telemetry().engine_health == 50 and is_equal_approx(bus.get_telemetry().body_health, hp - 2),
		"temporary repair decays, wrench repair persists")
