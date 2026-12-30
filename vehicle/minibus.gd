class_name Minibus
extends RigidBody3D

const Art = preload("res://vehicle/attachments/part_visual_factory.gd")
const Signs = preload("res://assets/textures/sign_board.gd")
const Drive = preload("res://vehicle/vehicle_controller.gd")
const Slots = preload("res://vehicle/components/part_slot_manager.gd")
const Fuel = preload("res://vehicle/components/fuel_system.gd")
const Damage = preload("res://vehicle/damage/damage_system.gd")
const Seats = preload("res://vehicle/seats/seat_zone.gd")
const Wheel = preload("res://vehicle/suspension/raycast_wheel.gd")

const YELLOW: Color = Art.YELLOW
const OCHRE: Color = Color("a37924")
const GRIME: Color = Color("735524")
const RUST: Color = Color("873c21")
const BLACK: Color = Art.RUBBER
const METAL: Color = Art.STEEL
const WHITE: Color = Art.CREAM
const GLASS: Color = Color(0.46, 0.70, 0.78, 0.22)
const DOOR_ORIGIN: Vector3 = Vector3(1.01, 0, 0.16)

@onready var controller: Drive = $VehicleController
@onready var parts: Slots = $PartSlotManager
@onready var fuel_system: Fuel = $FuelSystem
@onready var damage_system: Damage = $DamageSystem
@onready var seats: Seats = $SeatZone
@onready var _shell: Node3D = $Coachwork
@onready var _hood: Node3D = $Hood
@onready var _door: Node3D = $SideDoor
@onready var _events: Node = get_node("/root/EventBus")
@onready var _game: Node = get_node("/root/GameManager")
@onready var _network: Node = get_node("/root/NetworkManager")

var engine_running: bool = false
var headlights_on: bool = false
var hood_open: bool = false
var side_door_open: bool = false
var cargo_mass: float = 0.0:
	set(value):
		if is_finite(value):
			cargo_mass = clampf(value, 0.0, 2500.0)
			if is_node_ready():
				_refresh_stats()

var _stats: Dictionary = {}
var _summary: Dictionary = {}
var _mounts: Dictionary[StringName, Node3D] = {}
var _models: Dictionary[StringName, Node3D] = {}
var _zones: Dictionary[StringName, Area3D] = {}
var _lights: Array[SpotLight3D] = []
var _head_lens: StandardMaterial3D
var _tail_lens: StandardMaterial3D
var _dome_light: OmniLight3D
var _dome_lens: StandardMaterial3D
var _axles: Array[Node3D] = []
var _shaft: MeshInstance3D
var _smoke: CPUParticles3D
var _tire_dust: Array[CPUParticles3D] = []
var _reverse_lens: StandardMaterial3D
var _reverse_beep_timer: float = 0.0
var _horn_cooldown: float = 0.0
var _gear_lever: Node3D
var _key: Node3D
var _pedals: Array[Node3D] = []
var _wipers: Array[Node3D] = []
var _wipe_phase := 0.0
var _glass_rain: CPUParticles3D
var _steering: Node3D
var _handbrake: Node3D
var _pine: Node3D
var _sway_phase := 0.0
var _warnings: Array[StandardMaterial3D] = []
var _needles: Array[Node3D] = []
var _tape: Node3D
var _door_progress: float = 0.0
var _active: bool = true
var _authority: bool = true
var _telemetry_timer: float = 0.0
var _last_velocity: Vector3 = Vector3.ZERO
var _impact_cooldown: float = 0.0
var _remote_transform: Transform3D
var _remote_velocity: Vector3 = Vector3.ZERO
var _remote_steer: float = 0.0
var _remote_ready: bool = false
var _last_whitelist: bool = false


func _ready() -> void:
	add_to_group("minibus")
	controller.wheels.assign([$WheelFL, $WheelFR, $WheelRL, $WheelRR])
	controller.gear_changed.connect(_shift_sound)
	# Vehicle rolling resistance is already calculated at each tire.
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.011
	_build_body()
	_build_cabin()
	_build_mounts()
	_build_zones()
	for wheel: Wheel in controller.wheels:
		_build_wheel(wheel)
	for slot: StringName in Contracts.ALL_VEHICLE_SLOTS:
		_update_model(slot, parts.get_part(slot))
	parts.parts_changed.connect(_part_changed)
	_refresh_stats()
	_events.connect(&"peer_disconnected_cleanup", _peer_left)
	set_physics_active(_active)
	_game.call("register_vehicle", self)


func set_physics_active(active: bool) -> void:
	_active = active
	if not _network:
		return
	_authority = bool(_network.call("is_server_authority"))
	freeze = not active or not _authority
	if not active:
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
		_last_velocity = Vector3.ZERO


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if not _active or not _authority:
		return
	# Sample the collision impulse before applying the speed limit, so an RKN
	# slowdown or an ordinary brake application cannot count as a crash.
	if state.get_contact_count() > 0 and _impact_cooldown <= 0.0:
		var change: float = (_last_velocity - state.linear_velocity).length()
		if is_finite(change) and change > 3.8:
			_impact_cooldown = 0.45
			_events.emit_signal(&"sfx_requested", &"impact", global_position)
			apply_damage((change - 3.8) * 3.6, "Столкновение")
			if change > 9.0 and state.get_contact_local_position(0).z < -1.5:
				apply_damage((change - 9.0) * 1.8, "Удар в капот", true)
	controller.limit_velocity(state)
	_last_velocity = state.linear_velocity


func _physics_process(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0:
		return
	if _authority != bool(_network.call("is_server_authority")):
		set_physics_active(_active)
	if _authority and _active:
		_simulate(delta)
	elif not _authority and _remote_ready:
		var factor: float = 1.0 - exp(-18.0 * delta)
		global_transform = global_transform.interpolate_with(_remote_transform, factor)
		controller.steering_angle = lerpf(controller.steering_angle, _remote_steer, factor)
		controller.forward_speed = -global_basis.z.dot(_remote_velocity)
		for wheel: Wheel in controller.wheels:
			wheel.step(self, delta, controller.steering_angle, 0, 0, false, 1, false, controller.forward_speed)
	_animate_drivetrain()
	_animate_cabin(delta)
	_steering.rotation.z = controller.steering_angle * 3.8
	_needles[0].rotation.z = 2.1 - fuel_system.get_ratio() * 4.2
	_needles[1].rotation.z = 2.1 - clampf(_speed_kmh() / 120.0, 0.0, 1.0) * 4.2
	_needles[2].rotation.z = 2.35 - controller.engine_rpm / 5000.0 * 4.7
	_needles[3].rotation.z = 2.1 - clampf(damage_system.engine_temp / 140.0, 0.0, 1.0) * 4.2
	_hood.rotation.x = move_toward(_hood.rotation.x, 1.12 if hood_open else 0.0, delta * 2.8)
	_zones[&"hood"].position.y = 1.235 + _hood.rotation.x * 0.585
	_zones[&"engine_bay"].collision_layer = Contracts.LAYER_INTERACTABLE if hood_open else 0
	_door_progress = move_toward(_door_progress, 1.0 if side_door_open else 0.0, delta * 1.55)
	_door.position = DOOR_ORIGIN + Vector3(0.212 * minf(1.0, _door_progress * 6.0), 0, smoothstep(0.1, 1.0, _door_progress) * 1.18)
	_tape.visible = damage_system.temporary_repair_bonus + damage_system.temporary_engine_bonus > 0.0
	_tail_lens.emission_energy_multiplier = 3.0 if controller.service_brake > 0.0 and not controller.handbrake else (1.3 if headlights_on else 0.2)
	_reverse_lens.emission_energy_multiplier = 3.4 if controller.reversing else 0.0
	if _horn_cooldown > 0.0:
		_horn_cooldown = maxf(0.0, _horn_cooldown - delta)
	if engine_running and controller.reversing:
		_reverse_beep_timer -= delta
		if _reverse_beep_timer <= 0.0:
			_reverse_beep_timer = 0.62
			_events.emit_signal(&"sfx_requested", &"reverse_beep", global_position)
	else:
		_reverse_beep_timer = 0.0
	_telemetry_timer += delta
	if _telemetry_timer >= 1.0 / 15.0:
		_telemetry_timer = fmod(_telemetry_timer, 1.0 / 15.0)
		_events.emit_signal(&"vehicle_telemetry_updated", get_telemetry())


func _simulate(delta: float) -> void:
	_impact_cooldown -= delta
	if _last_whitelist != bool(_game.call("has_effect", Contracts.EFFECT_WHITE_LIST)):
		_refresh_stats()
	var load_factor := controller.throttle_load
	fuel_system.consume(delta, load_factor, _speed_kmh(), float(_stats.fuel_consumption_mult), engine_running, controller.engine_rpm)
	if _battery_installed():
		fuel_system.battery_charge = minf(fuel_system.battery_charge, _battery_capacity())
	else:
		fuel_system.battery_charge = 0.0
	if not engine_running and headlights_on:
		fuel_system.battery_charge = maxf(0.0, fuel_system.battery_charge - delta * 0.16)
	if not engine_running and (not _battery_installed() or fuel_system.battery_charge <= 0.0):
		_set_lights(false)
	damage_system.update_temperature(delta, engine_running, load_factor, float(_stats.cooling_bonus))
	if engine_running and (not fuel_system.has_fuel() or damage_system.engine_health <= 0.0 or not parts.working(Contracts.SLOT_ENGINE) or not parts.working(Contracts.SLOT_FUEL_TANK)):
		stop_engine()
	for wheel: Wheel in controller.wheels:
		wheel.working = parts.working(wheel.slot_id)
	var condition: float = damage_system.engine_health / maxf(1.0, damage_system.max_engine_health)
	controller.step(self, delta, engine_running, condition, damage_system.engine_temp, _stats,
		bool(_game.call("has_effect", Contracts.EFFECT_SPEED_THROTTLING)))


func _speed_kmh() -> float:
	var v: Vector3 = linear_velocity if _authority else _remote_velocity
	return Vector2(v.x, v.z).length() * 3.6 if v.is_finite() else 0.0


func _shift_sound() -> void:
	_events.emit_signal(&"sfx_requested", &"gear_shift", global_position)


func shift_gear_up() -> int:
	return _shift_manual(1)


func shift_gear_down() -> int:
	return _shift_manual(-1)


func _shift_manual(direction: int) -> int:
	if _authority:
		controller.auto_transmission = false
		controller.select_gear(controller.gear + direction)
	return controller.gear


func toggle_transmission_mode() -> bool:
	if _authority:
		controller.auto_transmission = not controller.auto_transmission
	return controller.auto_transmission


func get_gear_label() -> String:
	return "R" if controller.reversing else ("N" if controller.gear == 0 else str(controller.gear))


func get_telemetry() -> Dictionary:
	return {"speed_kmh": _speed_kmh(), "fuel": fuel_system.fuel, "max_fuel": fuel_system.max_fuel,
		"body_health": damage_system.body_health, "max_body_health": damage_system.max_body_health,
		"engine_health": damage_system.engine_health, "max_engine_health": damage_system.max_engine_health,
		"engine_temp": damage_system.engine_temp, "engine_running": engine_running,
		"headlights_on": headlights_on, "handbrake": controller.handbrake, "battery_installed": _battery_installed(),
		"battery_charge": fuel_system.battery_charge, "total_mass": mass, "slots_summary": _summary,
		"gear": controller.gear, "gear_label": get_gear_label(), "gear_ratio": controller.gear_ratio,
		"engine_rpm": controller.engine_rpm if engine_running else 0.0, "max_rpm": Drive.MAX_RPM,
		"throttle_load": controller.throttle_load, "shifting": controller.shifting,
		"auto_transmission": controller.auto_transmission,
		"driver_peer_id": seats.get_driver_peer_id(), "occupied_seats": seats.get_occupied_map()}


func honk_horn() -> bool:
	if _horn_cooldown > 0.0:
		return false
	_horn_cooldown = 0.55
	_events.emit_signal(&"sfx_requested", &"bus_horn", global_position)
	if _authority and is_inside_tree():
		for group_name: String in ["rkn_towers", "enemies"]:
			for entity: Node in get_tree().get_nodes_in_group(group_name):
				if is_instance_valid(entity) and entity.has_method("on_horn_heard"):
					entity.call("on_horn_heard", global_position)
	return true


func try_refuel(liters: float) -> float:
	if not _authority or not parts.working(Contracts.SLOT_FUEL_TANK):
		return 0.0
	var added: float = fuel_system.refuel(liters)
	if added > 0.05:
		_events.emit_signal(&"sfx_requested", &"refuel", global_position)
	return added


func drain_battery(amount: float) -> float:
	if not _authority or amount <= 0.0 or not is_finite(amount) or not _battery_installed():
		return 0.0
	var before: float = fuel_system.battery_charge
	fuel_system.battery_charge = maxf(0.0, before - amount)
	return before - fuel_system.battery_charge


func _battery_capacity() -> float:
	var battery: VehiclePartData = parts.get_part(Contracts.SLOT_BATTERY)
	if not battery or battery.is_broken():
		battery = parts.get_part(Contracts.SLOT_ELECTRONICS)
	if not battery:
		return 0.0
	return clampf(float(battery.performance_modifiers.get("battery_capacity", 100.0)), 0.0, 100.0)


func _battery_installed() -> bool:
	var backup: VehiclePartData = parts.get_part(Contracts.SLOT_ELECTRONICS)
	return parts.working(Contracts.SLOT_BATTERY) or (backup != null and backup.id == Contracts.ITEM_OLD_NOKIA and not backup.is_broken() and not _last_whitelist)


func try_start_engine() -> Dictionary:
	var reason: String = ""
	if not _authority:
		reason = "Запуск подтверждает сервер"
	elif engine_running:
		return {"ok": true, "reason": ""}
	elif not _battery_installed():
		reason = "Установите аккумулятор под капотом"
	elif fuel_system.battery_charge < 2.0:
		reason = "Аккумулятор разряжен"
	elif not parts.working(Contracts.SLOT_ENGINE) or damage_system.engine_health <= 0.0:
		reason = "Двигатель неисправен"
	elif not parts.working(Contracts.SLOT_FUEL_TANK) or not fuel_system.has_fuel():
		reason = "Нет топлива или бака"
	elif damage_system.engine_temp >= 135.0:
		reason = "Дайте двигателю остыть"
	else:
		fuel_system.battery_charge -= 2.0
		engine_running = true
		controller.engine_rpm = Drive.IDLE_RPM
		_events.emit_signal(&"sfx_requested", &"engine_start", global_position)
	return {"ok": engine_running, "reason": reason}


func stop_engine() -> void:
	if _authority and engine_running:
		engine_running = false
		controller.throttle_load = 0.0
		_events.emit_signal(&"sfx_requested", &"engine_stop", global_position)


func toggle_headlights() -> bool:
	if _authority:
		_set_lights(not headlights_on and (engine_running or (_battery_installed() and fuel_system.battery_charge > 0.0)))
	return headlights_on


func _set_lights(value: bool) -> void:
	if value == headlights_on:
		return
	headlights_on = value
	for light: SpotLight3D in _lights:
		light.visible = value
	_head_lens.emission_energy_multiplier = 3.5 if value else 0.1
	if _dome_light != null:
		_dome_light.visible = value
	if _dome_lens != null:
		_dome_lens.emission_energy_multiplier = 2.0 if value else 0.08


func apply_damage(amount: float, source: String, target_engine: bool = false) -> void:
	if _authority:
		damage_system.apply_damage(amount, source, target_engine)
		if damage_system.engine_health <= 0.0:
			stop_engine()


func repair_vehicle(amount: float, target: String = "auto", temporary: bool = false) -> float:
	return damage_system.repair(amount, target, temporary) if _authority else 0.0


func install_part(slot_id: StringName, part_data: VehiclePartData) -> VehiclePartData:
	if not _authority or not part_data:
		return null
	if part_data.id == Contracts.ITEM_BLUE_DUCT_TAPE:
		repair_vehicle(float(part_data.performance_modifiers.get("temporary_repair", 35.0)), "auto", true)
		return null
	return parts.install_part(slot_id, part_data)


func remove_part(slot_id: StringName) -> VehiclePartData:
	return parts.remove_part(slot_id) if _authority else null


func get_installed_part(slot_id: StringName) -> VehiclePartData:
	return parts.get_part(slot_id)


func get_all_installed_parts() -> Dictionary:
	return parts.get_all_parts()


func _part_changed(slot: StringName, part: VehiclePartData) -> void:
	_refresh_stats()
	_update_model(slot, part)
	if slot in Slots.WHEELS:
		for wheel: Wheel in controller.wheels:
			if slot == wheel.slot_id:
				wheel.working = parts.working(slot)
				wheel.tire.visible = wheel.working
	if _authority and slot in [Contracts.SLOT_BATTERY, Contracts.SLOT_ELECTRONICS]:
		if not _battery_installed():
			fuel_system.battery_charge = 0.0
		elif part and (slot == Contracts.SLOT_BATTERY or part.id == Contracts.ITEM_OLD_NOKIA):
			fuel_system.battery_charge = _battery_capacity()
	if slot == Contracts.SLOT_ENGINE or slot == Contracts.SLOT_FUEL_TANK:
		stop_engine()


func _refresh_stats() -> void:
	_last_whitelist = bool(_game.call("has_effect", Contracts.EFFECT_WHITE_LIST))
	_stats = parts.get_aggregated_modifiers()
	_summary = parts.summary()
	_summary.make_read_only()
	damage_system.armor_bonus = float(_stats.armor_bonus)
	mass = Drive.BASE_MASS + parts.get_total_parts_mass() + cargo_mass


func get_luck_bonus() -> float:
	return float(_stats.luck_bonus)


func has_electronics_shield() -> bool:
	return bool(_stats.electronics_shield)


func get_extra_cargo_slots() -> int:
	return int(_stats.cargo_slots_bonus)


func request_enter_seat(peer_id: int, seat_index: int = -1) -> int:
	var was_driver: bool = seats.get_driver_peer_id() == peer_id
	var index: int = seats.occupy_seat(peer_id, seat_index)
	if index >= 0:
		if was_driver and index != Contracts.SeatRole.DRIVER:
			set_driver_input(0, 0, 0, true)
		_events.emit_signal(&"sfx_requested", &"door_slide", global_position)
		_events.emit_signal(&"vehicle_seat_changed", peer_id, index)
	return index


func _peer_left(peer_id: int) -> void:
	var index: int = seats.release_seat(peer_id)
	if index == Contracts.SeatRole.DRIVER:
		set_driver_input(0, 0, 0, true)
	if index >= 0:
		_events.emit_signal(&"vehicle_seat_changed", peer_id, -1)


func request_exit_seat(peer_id: int) -> Vector3:
	var pos: Vector3 = seats.get_safe_exit_position(peer_id)
	_events.emit_signal(&"sfx_requested", &"door_slide", global_position)
	_peer_left(peer_id)
	return pos


func get_seat_global_transform(seat_index: int) -> Transform3D:
	return seats.get_seat_global_transform(seat_index)


func get_cabin_bounds() -> AABB:
	return seats.cabin_bounds


func get_seat_role(seat_index: int) -> Contracts.SeatRole:
	return clampi(seat_index, 0, Contracts.SeatRole.CABIN_WORK) as Contracts.SeatRole


func set_driver_input(throttle: float, brake: float, steer: float, handbrake: bool) -> void:
	controller.set_input(throttle, brake, steer, handbrake)


func get_network_snapshot() -> Dictionary:
	return {"pos": global_position, "rot": global_basis.get_rotation_quaternion(), "vel": linear_velocity,
		"gear": controller.gear, "engine_rpm": controller.engine_rpm, "throttle_load": controller.throttle_load,
		"shifting": controller.shifting, "auto_transmission": controller.auto_transmission,
		"steer": controller.steering_angle, "wheel_spin": controller.wheels[0].roll_angle,
		"speed_kmh": _speed_kmh(), "brake": controller.brake, "service_brake": controller.service_brake, "handbrake": controller.handbrake,
		"engine_running": engine_running, "headlights_on": headlights_on, "hood_open": hood_open,
		"side_door_open": side_door_open, "fuel": fuel_system.fuel, "battery_charge": fuel_system.battery_charge,
		"body_health": damage_system.body_health, "engine_health": damage_system.engine_health,
		"engine_temp": damage_system.engine_temp, "occupied_seats": seats.get_occupied_map(),
		"slots_summary": _summary, "total_mass": mass, "battery_installed": _battery_installed(),
		"temporary_repair_bonus": damage_system.temporary_repair_bonus,
		"temporary_engine_bonus": damage_system.temporary_engine_bonus,
		"luck_bonus": get_luck_bonus(), "electronics_shield": has_electronics_shield(),
		"cargo_slots_bonus": get_extra_cargo_slots()}


func apply_network_snapshot(snapshot: Dictionary) -> void:
	if bool(_network.call("is_server_authority")):
		return
	if _authority:
		set_physics_active(_active)
	var pos: Vector3 = snapshot.get("pos", global_position)
	var rotation_data: Variant = snapshot.get("rot", global_basis.get_rotation_quaternion())
	var rot: Quaternion
	if rotation_data is Vector3:
		rot = Quaternion.from_euler(rotation_data)
	elif rotation_data is Quaternion:
		rot = rotation_data
	else:
		return
	var vel: Vector3 = snapshot.get("vel", Vector3.ZERO)
	if not pos.is_finite() or not rot.is_finite() or rot.length_squared() < 0.001 or not vel.is_finite():
		return
	_remote_transform = Transform3D(Basis(rot.normalized()), pos)
	_remote_velocity = vel
	var steer: float = float(snapshot.get("steer", 0.0))
	_remote_steer = clampf(steer, -0.6, 0.6) if is_finite(steer) else 0.0
	if not _remote_ready or global_position.distance_squared_to(pos) > 400.0:
		global_transform = _remote_transform
		for wheel: Wheel in controller.wheels:
			var spin: float = float(snapshot.get("wheel_spin", 0.0))
			wheel.roll_angle = spin if is_finite(spin) else 0.0
	_remote_ready = true
	controller.brake = _bounded(snapshot.get("brake"), 0.0, 1.0)
	controller.service_brake = _bounded(snapshot.get("service_brake", controller.brake), 0.0, 1.0)
	var previous := controller.gear
	controller.gear = int(_bounded(snapshot.get("gear"), -1.0, 5.0))
	controller.engine_rpm = _bounded(snapshot.get("engine_rpm"), 0.0, Drive.MAX_RPM)
	controller.throttle_load = _bounded(snapshot.get("throttle_load"), 0.0, 1.0)
	controller.shift_time_left = Drive.SHIFT_TIME if snapshot.get("shifting") is bool and snapshot.shifting else 0.0
	if snapshot.get("auto_transmission") is bool:
		controller.auto_transmission = snapshot.auto_transmission
	if previous != controller.gear:
		_shift_sound()
	if snapshot.has("occupied_seats"):
		seats.restore_occupants(snapshot.occupied_seats)
	if snapshot.has("slots_summary") and snapshot.slots_summary != _summary:
		_sync_remote_slots(snapshot.slots_summary)
	for key: String in ["luck_bonus", "electronics_shield", "cargo_slots_bonus"]:
		if snapshot.has(key):
			_stats[key] = snapshot[key]
	if snapshot.has("total_mass") and is_finite(float(snapshot.total_mass)):
		mass = clampf(float(snapshot.total_mass), Drive.BASE_MASS, 10000.0)
	_restore_systems(snapshot)


func _bounded(value: Variant, low: float, high: float) -> float:
	if (value is float or value is int) and is_finite(float(value)):
		return clampf(float(value), low, high)
	return 0.0


# Lightweight snapshots only carry part IDs. Leave detailed resources to the
# reliable state transfer and use the IDs for immediate client-side rendering.
func _sync_remote_slots(summary: Dictionary) -> void:
	for slot: StringName in Contracts.ALL_VEHICLE_SLOTS:
		if not summary.has(slot) or summary[slot] == _summary.get(slot):
			continue
		var id: StringName = StringName(summary[slot])
		if id == &"":
			parts.remove_part(slot)
		else:
			var part: VehiclePartData = VehiclePartData.new()
			part.id = id
			part.compatible_slots = [slot]
			parts.install_part(slot, part)
	for wheel: Wheel in controller.wheels:
		wheel.working = parts.working(wheel.slot_id)


func serialize_state() -> Dictionary:
	var data: Dictionary = damage_system.serialize()
	data.merge(fuel_system.serialize())
	data.merge({"position": [global_position.x, global_position.y, global_position.z],
		"rotation": [global_rotation.x, global_rotation.y, global_rotation.z],
		"parts": parts.serialize(), "cargo_mass": cargo_mass, "engine_running": engine_running,
		"headlights_on": headlights_on, "hood_open": hood_open, "side_door_open": side_door_open,
		"handbrake": controller.handbrake, "auto_transmission": controller.auto_transmission})
	return data


func deserialize_state(data: Dictionary) -> void:
	if data.has("parts"):
		parts.deserialize(data.parts)
	cargo_mass = float(data.get("cargo_mass", cargo_mass))
	for key: String in ["position", "rotation"]:
		var a: Array = data.get(key, [])
		if a.size() == 3:
			var value: Vector3 = Vector3(float(a[0]), float(a[1]), float(a[2]))
			if value.is_finite():
				if key == "position":
					global_position = value
				else:
					global_rotation = value
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_last_velocity = Vector3.ZERO
	set_driver_input(0, 0, 0, true)
	_restore_systems(data)
	controller.reset_transmission(bool(data.get("auto_transmission", true)), engine_running)


func _restore_systems(data: Dictionary) -> void:
	fuel_system.deserialize(data)
	damage_system.deserialize(data)
	engine_running = bool(data.get("engine_running", engine_running))
	_set_lights(bool(data.get("headlights_on", headlights_on)))
	hood_open = bool(data.get("hood_open", hood_open))
	side_door_open = bool(data.get("side_door_open", side_door_open))
	controller.handbrake = bool(data.get("handbrake", controller.handbrake))


func _build_wheel(wheel: Wheel) -> void:
	var side := -1.0 if wheel.is_left else 1.0
	var tire := wheel.tire
	Art.disc(wheel.hub, Vector3(-0.06 * side, 0, 0), 0.168, 0.188, RUST, Vector3.RIGHT)
	Art.disc(wheel.hub, Vector3(-0.19 * side, 0, 0), 0.055, 0.18, METAL, Vector3.RIGHT)
	var shock := Art.pivot(wheel.hub, "Shock", Vector3(-0.21 * side, 0, 0))
	Art.disc(shock, Vector3(0, 0.19, 0), 0.024, 0.43, METAL, Vector3.UP)
	for i: int in 6:
		Art.ring(shock, Vector3(0, 0.083 + 0.05 * i, 0), 0.048, 0.011, OCHRE).rotation.x = 0
	Art.disc(tire, Vector3.ZERO, 0.351, 0.22, Color("16171a"), Vector3.RIGHT)
	Art.disc(tire, Vector3(0.122 * side, 0, 0), 0.319, 0.024, BLACK, Vector3.RIGHT)
	var rim := Art.pivot(tire, "Rim", Vector3(0.134 * side, 0, 0))
	rim.rotation.y = side * PI * 0.5
	Art.ring(rim, Vector3.ZERO, 0.267, 0.011, Color("393939"))
	Art.disc(rim, Vector3(0, 0, 0.012), 0.211, 0.024, Color("575957"))
	Art.ring(rim, Vector3(0, 0, 0.028), 0.195, 0.017, METAL)
	Art.disc(rim, Vector3(0, 0, 0.036), 0.132, 0.024, METAL)
	Art.disc(rim, Vector3(0, 0, 0.06), 0.083, 0.024, OCHRE)
	var dome := SphereMesh.new()
	dome.radius = 0.079
	dome.height = 0.158
	dome.radial_segments = 16
	dome.rings = 8
	Art.mesh_node(rim, dome, Vector3(0, 0, 0.067), YELLOW).scale.z = 0.46
	for i: int in 6:
		var a := i * TAU / 6.0
		Art.disc(rim, Vector3(0.155, 0, 0.03).rotated(Vector3.BACK, a), 0.02, 0.012, BLACK)
		var lug := Art.disc(rim, Vector3(0.107, 0, 0.063).rotated(Vector3.BACK, a + PI / 6.0), 0.015, 0.03, RUST)
		(lug.mesh as CylinderMesh).radial_segments = 6
	# Chamfered tread follows the 380 mm rolling radius with space between blocks.
	for i: int in 24:
		var a := i * TAU / 24.0
		var block := Art.bevel(tire, Vector3(0, 0.364, 0).rotated(Vector3.RIGHT, a),
			Vector3(0.237, 0.032, 0.073), 0.012, BLACK)
		block.rotation.x = a
	for i: int in 3:
		Art.rod(wheel.sparks, Vector3(0.1 * side, -0.15, 0), Vector3(0.1 * side, -0.15 + 0.04 * i, 0.18 + 0.09 * i), 0.009, Color.ORANGE)


func _build_body() -> void:
	var frame := Art.pivot(_shell, "Chassis", Vector3.ZERO)
	# Top of the floor is the seat anchor height. Only the narrow spine spans the axles.
	Art.box(frame, Vector3(0, 0.42, 0.38), Vector3(1.24, 0.12, 4.28), Color("46423a"))
	for side: float in [-1.0, 1.0]:
		Art.box(frame, Vector3(side * 0.524, 0.266, 0), Vector3(0.117, 0.188, 5.18), BLACK)
		for span: Vector2 in [Vector2(0, 2.32), Vector2(2.36, 0.32)]:
			Art.box(frame, Vector3(side * 0.78, 0.42, span.x), Vector3(0.32, 0.12, span.y), Color("46423a"))
		for z: float in [-1.68, 1.68]:
			Art.box(frame, Vector3(side * 0.636, 0.619, z), Vector3(0.032, 0.518, 1.04), BLACK)
			Art.box(frame, Vector3(side * 0.793, 0.846, z), Vector3(0.258, 0.064, 1.04), BLACK)
			_wheel_arch(side, z)
		_side_panels(side)
	_build_drivetrain(frame)
	_build_roof()
	_build_front()
	_build_rear()
	_build_bay()


func _build_drivetrain(frame: Node3D) -> void:
	var iron := Color("38332f")
	for z: float in [-1.68, 1.68]:
		var axle := Art.pivot(frame, "SolidAxle", Vector3(0, 0.385, z))
		_axles.append(axle)
		Art.disc(axle, Vector3.ZERO, 0.068, 1.28, iron, Vector3.RIGHT)
		Art.disc(axle, Vector3.ZERO, 0.147, 0.198, iron)
		Art.disc(axle, Vector3(0, 0, 0.11), 0.123, 0.04, METAL)
		for i: int in 8:
			var bolt := Vector3(0.094, 0, 0.143).rotated(Vector3.BACK, TAU * i / 8.0)
			Art.disc(axle, bolt, 0.013, 0.026, RUST)
		for side: float in [-1.0, 1.0]:
			var x := side * 0.584
			for i: int in 3:
				var span := 0.57 - i * 0.115
				var y := 0.162 - i * 0.023
				Art.box(frame, Vector3(x, y, z), Vector3(0.084, 0.023, span * 2.0), iron if i != 1 else GRIME)
			for offset: float in [-0.575, 0.575]:
				Art.disc(frame, Vector3(x, 0.178, z + offset), 0.045, 0.107, METAL, Vector3.RIGHT)
			for offset: float in [-0.097, 0.097]:
				Art.rod(axle, Vector3(x, -0.024, offset), Vector3(x, -0.261, offset * 0.71), 0.013, RUST)
			Art.disc(axle, Vector3(x, 0, 0), 0.091, 0.121, BLACK, Vector3.RIGHT)
	var gearbox := Art.pivot(frame, "Gearbox", Vector3(0, 0.244, -1.03))
	Art.disc(gearbox, Vector3.ZERO, 0.124, 0.721, METAL)
	for i: int in 5:
		Art.disc(gearbox, Vector3(0, 0, 0.082 * i - 0.202), 0.15, 0.032, iron)
	_shaft = Art.disc(frame, Vector3(0, 0.262, 0.42), 0.046, 2.29, Color("685a42"))
	for z: float in [-0.696, 1.554]:
		Art.disc(frame, Vector3(0, 0.264, z), 0.082, 0.113, BLACK)
	var pipe := Art.pivot(frame, "Exhaust", Vector3.ZERO)
	Art.rod(pipe, Vector3(-0.302, 0.944, -2.388), Vector3(-0.356, 0.225, -2.13), 0.039, RUST)
	Art.rod(pipe, Vector3(-0.356, 0.225, -2.13), Vector3(-0.32, 0.161, -1.686), 0.039, METAL)
	Art.rod(pipe, Vector3(-0.32, 0.161, -1.686), Vector3(-0.32, 0.209, 0.138), 0.039, METAL)
	Art.disc(pipe, Vector3(-0.32, 0.209, 0.61), 0.106, 0.944, METAL)
	for z: float in [0.195, 1.023]:
		Art.ring(pipe, Vector3(-0.32, 0.209, z), 0.109, 0.013, RUST)
		Art.rod(pipe, Vector3(-0.32, 0.323, z), Vector3(-0.489, 0.298, z), 0.018, BLACK)
	Art.rod(pipe, Vector3(-0.32, 0.209, 1.082), Vector3(-0.343, 0.139, 1.789), 0.041, METAL)
	var tip := Vector3(-0.648, 0.157, 2.855)
	var start := Vector3(-0.343, 0.139, 1.789)
	var axis := (tip - start).normalized()
	Art.rod(pipe, start, tip, 0.047, METAL)
	Art.disc(pipe, tip + axis * 0.01, 0.035, 0.02, BLACK, axis)
	_build_smoke(pipe, tip + axis * 0.064)
	_build_tire_dust()


func _build_tire_dust() -> void:
	_tire_dust.clear()
	var puff := SphereMesh.new()
	puff.radius = 0.09
	puff.height = 0.18
	puff.radial_segments = 6
	puff.rings = 3
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(0.68, 0.63, 0.56, 0.42)
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	puff.material = dmat
	for side: float in [-0.92, 0.92]:
		var dust := CPUParticles3D.new()
		dust.name = "TireDust_%s" % ("R" if side > 0 else "L")
		dust.position = Vector3(side, 0.14, 1.55)
		dust.emitting = false
		dust.amount = 10
		dust.lifetime = 0.65
		dust.local_coords = false
		dust.direction = Vector3(side * 0.15, 0.35, 1.0)
		dust.spread = 22.0
		dust.gravity = Vector3(0.0, 0.45, 0.0)
		dust.initial_velocity_min = 0.8
		dust.initial_velocity_max = 1.9
		dust.mesh = puff
		dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_shell.add_child(dust)
		_tire_dust.append(dust)


func _build_smoke(pipe: Node3D, tip: Vector3) -> void:
	_smoke = CPUParticles3D.new()
	_smoke.name = "DieselPuffs"
	_smoke.position = tip
	_smoke.emitting = false
	_smoke.amount = 12
	_smoke.lifetime = 1.1
	_smoke.local_coords = false
	_smoke.direction = Vector3(-0.28, 0.08, 1)
	_smoke.spread = 14.0
	_smoke.gravity = Vector3(0.0, 0.62, 0.0)
	_smoke.randomness = 0.42
	var puff := SphereMesh.new()
	puff.radius = 0.086
	puff.height = 0.172
	puff.radial_segments = 8
	puff.rings = 4
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puff.material = mat
	_smoke.mesh = puff
	_smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var expansion := Curve.new()
	expansion.add_point(Vector2(0, 0.19))
	expansion.add_point(Vector2(1, 1))
	_smoke.scale_amount_curve = expansion
	var fade := Gradient.new()
	fade.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0)])
	_smoke.color_ramp = fade
	pipe.add_child(_smoke)


func _animate_drivetrain() -> void:
	for i: int in 2:
		var left := controller.wheels[i * 2]
		var right := controller.wheels[i * 2 + 1]
		var y1 := left.position.y + left.hub.position.y
		var y2 := right.position.y + right.hub.position.y
		_axles[i].position.y = (y1 + y2) * 0.5
		_axles[i].rotation.z = atan2(y2 - y1, right.position.x - left.position.x)
	var end_height := _axles[1].position.y - 0.073
	_shaft.position.y = (0.25 + end_height) * 0.5
	_shaft.rotation.x = PI * 0.5 - atan2(end_height - 0.25, 2.29)
	_smoke.visible = engine_running
	_smoke.emitting = engine_running
	var skidding: bool = (controller.handbrake or controller.service_brake > 0.7) and _speed_kmh() > 14.0
	for dust: CPUParticles3D in _tire_dust:
		dust.emitting = skidding
		if skidding:
			dust.speed_scale = clampf(_speed_kmh() / 35.0, 0.7, 2.0)
	if engine_running:
		var damage := 1.0 - damage_system.engine_health / maxf(1.0, damage_system.max_engine_health)
		var revs := controller.engine_rpm / Drive.MAX_RPM
		var soot := clampf(0.36 * revs + 0.38 * controller.throttle_load + 0.7 * damage, 0.0, 1.0)
		_smoke.speed_scale = 0.59 + 1.7 * revs + soot
		_smoke.initial_velocity_min = 0.58 + 0.57 * revs
		_smoke.initial_velocity_max = 0.85 + 0.92 * revs
		_smoke.scale_amount_min = 1.23 + soot
		_smoke.scale_amount_max = 1.81 + 1.6 * soot
		_smoke.color = Color("c6c2b9").lerp(Color("302e2b"), soot)
		_smoke.color.a = 0.19 + 0.46 * soot


func _wheel_arch(side: float, z: float) -> void:
	var arch := Art.pivot(_shell, "WheelArch", Vector3(side * 1.018, 0.39, z))
	arch.rotation.y = side * PI * 0.5
	var skin := PackedVector2Array([Vector2(-0.534, 0), Vector2(-0.534, 0.556), Vector2(0.534, 0.556), Vector2(0.534, 0)])
	var lip := PackedVector2Array()
	for i: int in 17:
		var direction := Vector2.from_angle(PI * i / 16.0)
		skin.append(direction * 0.469)
		lip.append(direction * 0.509)
	for i: int in 17:
		lip.append(Vector2.from_angle(PI * (16 - i) / 16.0) * 0.453)
	Art.profile(arch, Vector3.ZERO, skin, 0.124, YELLOW)
	Art.profile(arch, Vector3(0, 0, 0.081), lip, 0.052, BLACK)
	var flap := Art.pivot(_shell, "Mudflap", Vector3(side * 0.918, 0.229, z + 0.489))
	Art.box(flap, Vector3.ZERO, Vector3(0.282, 0.322, 0.037), BLACK)
	Art.box(flap, Vector3(0, 0.102, 0.029), Vector3(0.24, 0.038, 0.021), METAL)
	for x: float in [-0.088, 0.088]:
		Art.disc(flap, Vector3(x, 0.102, 0.048), 0.011, 0.017, RUST)


func _side_panels(side: float) -> void:
	var x := side * 0.99
	var flank := Art.pivot(_shell, "RightSide" if side > 0 else "LeftSide", Vector3.ZERO)
	# Solid spans stop at the two jambs (-0.38 and +0.70) and at each arch.
	for span: Vector2 in [Vector2(-2.39, 0.38), Vector2(-0.77, 0.78), Vector2(0.93, 0.46), Vector2(2.36, 0.32)]:
		Art.box(flank, Vector3(x, 0.66, span.x), Vector3(0.1, 0.54, span.y), OCHRE)
		Art.box(flank, Vector3(side * 1.054, 0.518, span.x), Vector3(0.028, 0.064, span.y - 0.064), BLACK)
	for span: Vector2 in [Vector2(-1.48, 2.2), Vector2(1.61, 1.82)]:
		Art.box(flank, Vector3(x, 1.13, span.x), Vector3(0.1, 0.4, span.y), YELLOW)
		Art.box(flank, Vector3(side * 1.057, 0.985, span.x), Vector3(0.034, 0.056, span.y - 0.098), BLACK)
		Art.box(flank, Vector3(side * 1.051, 1.293, span.x), Vector3(0.022, 0.039, span.y - 0.04), Color("a64728"))
	for z: float in [-1.53, -0.42, 0.74, 1.62, 2.48]:
		Art.box(flank, Vector3(x, 1.74, z), Vector3(0.1, 0.82, 0.08), YELLOW)
	for span: Vector2 in [Vector2(-0.975, 1.03), Vector2(1.18, 0.8), Vector2(2.05, 0.78)]:
		Art.box(flank, Vector3(x, 1.74, span.x), Vector3(0.021, 0.74, span.y), GLASS)
		for y: float in [1.35, 1.934, 2.13]:
			Art.box(flank, Vector3(x, y, span.x), Vector3(0.076, 0.04, span.y - 0.034), BLACK)
	var quarter := Art.profile(flank, Vector3(x, 0, 0), PackedVector2Array([
		Vector2(-1.583, 1.33), Vector2(-1.583, 2.15), Vector2(-1.91, 1.33)]), 0.014, GLASS)
	quarter.rotation.y = -PI * 0.5
	var panel := _door if side > 0 else Art.pivot(_shell, "LeftPanel", Vector3(-1.01, 0, 0.16))
	Art.box(panel, Vector3(0, 0.86, 0), Vector3(0.096, 0.94, 1.08), YELLOW)
	Art.box(panel, Vector3(0, 1.74, 0), Vector3(0.023, 0.74, 0.96), GLASS)
	for z: float in [-0.51, 0.51]:
		Art.box(panel, Vector3(0, 1.74, z), Vector3(0.094, 0.82, 0.06), OCHRE)
		Art.box(panel, Vector3(side * 0.059, 0.858, z), Vector3(0.022, 0.914, 0.026), BLACK)
	for y: float in [1.35, 2.13]:
		Art.box(panel, Vector3(0, y, 0), Vector3(0.08, 0.04, 0.93), BLACK)
	Art.box(panel, Vector3(side * 0.064, 0.985, 0), Vector3(0.032, 0.056, 0.98), BLACK)
	Art.box(panel, Vector3(-side * 0.06, 0.947, 0), Vector3(0.024, 0.636, 0.943), Color("684733"))
	Art.rod(panel, Vector3(-side * 0.082, 1.15, -0.36), Vector3(-side * 0.082, 1.15, -0.15), 0.021, METAL)
	Signs.plate(panel, "bus_num_404", Vector2(0.42, 0.25), Vector3(side * 0.068, 1.162, 0.04), Vector3(0, side * 90.0, 0))
	Signs.plate(flank, "bus_company", Vector2(1.18, 0.24), Vector3(side * 1.064, 1.151, 1.49), Vector3(0, side * 90.0, 0))
	for base: Node3D in [panel, flank]:
		var pull := Art.pivot(base, "Handle", Vector3(side * (0.048 if base == panel else 1.04), 1.167, -0.35 if base == panel else -0.611))
		pull.rotation.y = side * PI * 0.5
		Art.bevel(pull, Vector3(0, 0, 0.016), Vector3(0.212, 0.066, 0.032), 0.019, BLACK)
		Art.rod(pull, Vector3(-0.087, 0, 0.043), Vector3(0.087, 0, 0.043), 0.019, METAL)
		Art.disc(pull, Vector3(0, -0.074, 0.012), 0.024, 0.024, METAL)
		Art.box(pull, Vector3(0, -0.074, 0.03), Vector3(0.008, 0.024, 0.012), BLACK)
	if side > 0:
		Art.box(flank, Vector3(0.923, 0.329, 0.16), Vector3(0.4, 0.062, 1.08), METAL)
		for z: float in [0.849, 2.288]:
			Art.disc(flank, Vector3(1.093, 0.802, z), 0.026, 0.106, METAL, Vector3.RIGHT)
		Art.box(flank, Vector3(1.156, 0.802, 1.559), Vector3(0.032, 0.072, 1.69), BLACK)
		Art.disc(flank, Vector3(1.176, 0.802, 1.559), 0.016, 1.646, METAL)
		Art.box(panel, Vector3(0.062, 0.802, 0.452), Vector3(0.028, 0.128, 0.105), METAL)
		Art.disc(panel, Vector3(0.093, 0.802, 0.452), 0.037, 0.034, BLACK, Vector3.RIGHT)
	else:
		var filler := Art.pivot(flank, "Filler", Vector3(-1.04, 1.149, 2.329))
		filler.rotation.y = -PI * 0.5
		Art.bevel(filler, Vector3(0, 0, 0.009), Vector3(0.258, 0.207, 0.046), 0.024, BLACK)
		Art.disc(filler, Vector3(0, 0, 0.044), 0.082, 0.024, METAL)
		Art.ring(filler, Vector3(0, 0, 0.06), 0.087, 0.014, OCHRE)
		Art.box(filler, Vector3(0, 0, 0.071), Vector3(0.113, 0.028, 0.03), BLACK)
	var patch := Art.pivot(flank, "WeldedPatch", Vector3(side * 1.04, 0.713, -2.396))
	patch.rotation.y = side * PI * 0.5
	Art.bevel(patch, Vector3(0, 0, 0.006), Vector3(0.284, 0.204, 0.036), 0.032, RUST)
	for i: int in 4:
		Art.disc(patch, Vector3(0.104 if i < 2 else -0.104, 0.067 if i % 2 else -0.067, 0.033), 0.014, 0.018, METAL)


func _build_roof() -> void:
	var roof := Art.pivot(_shell, "Roof", Vector3.ZERO)
	Art.box(roof, Vector3(0, 2.2, 0.51), Vector3(2.086, 0.1, 4.26), YELLOW)
	Art.bevel(roof, Vector3(0, 2.287, 0.534), Vector3(2.018, 0.106, 4.088), 0.043, YELLOW)
	Art.bevel(roof, Vector3(0, 2.277, -1.683), Vector3(2.065, 0.111, 0.27), 0.05, OCHRE).rotation.x = -0.17
	for side: float in [-1.0, 1.0]:
		Art.disc(roof, Vector3(side * 1.053, 2.197, 0.518), 0.023, 4.206, METAL)
		for z: float in [-1.411, 2.473]:
			var marker := Vector3(side * 0.836, 2.362, z)
			Art.bevel(roof, marker, Vector3(0.152, 0.044, 0.107), 0.014, BLACK)
			Art.bevel(roof, marker + Vector3.UP * 0.051, Vector3(0.124, 0.058, 0.08), 0.017,
				WHITE).material_override = Art.Materials.accent(Color("ff9621") if z < 0 else Art.RED)
	var hatch := Art.pivot(roof, "Vent", Vector3(0, 2.34, -1.251))
	Art.box(hatch, Vector3(0, 0.02, 0.329), Vector3(0.868, 0.072, 0.658), BLACK)
	Art.bevel(hatch, Vector3(0, 0.129, 0.33), Vector3(0.922, 0.068, 0.71), 0.022, WHITE).rotation.x = -0.138
	for x: float in [-0.338, 0.338]:
		Art.rod(hatch, Vector3(x, 0.03, 0.548), Vector3(x, 0.173, 0.605), 0.015, METAL)
	var signboard := Art.pivot(roof, "Route404", Vector3(0, 2.182, -1.738))
	signboard.rotation.y = PI
	Art.bevel(signboard, Vector3.ZERO, Vector3(1.711, 0.294, 0.206), 0.052, BLACK)
	Art.bevel(signboard, Vector3(0, 0, 0.116), Vector3(1.654, 0.241, 0.026), 0.036,
		WHITE).material_override = Art.Materials.accent(Color("ffbd57"))
	Art.bevel(signboard, Vector3(0, 0, 0.139), Vector3(1.615, 0.201, 0.02), 0.023, WHITE)
	Signs.plate(signboard, "bus_route_404", Vector2(1.56, 0.185), Vector3(0, 0, 0.162))


func _windshield() -> void:
	var screen := Art.pivot(_shell, "Windshield", Vector3(0, 1.74, -1.74))
	screen.rotation.x = 0.393
	Art.box(screen, Vector3.ZERO, Vector3(1.756, 0.822, 0.018), GLASS)
	for side: float in [-1.0, 1.0]:
		Art.box(screen, Vector3(side * 0.955, 0, 0), Vector3(0.094, 0.94, 0.113), OCHRE)
		Art.box(screen, Vector3(0, side * 0.431, 0), Vector3(1.816, 0.04, 0.064), BLACK)
		Art.box(screen, Vector3(side * 0.893, 0, 0), Vector3(0.03, 0.822, 0.059), BLACK)
		for y: float in [-0.173, 0.173]:
			Art.disc(screen, Vector3(side * 0.951, y, 0.084), 0.021, 0.11, METAL)
		Art.disc(screen, Vector3(side * 0.951, 0, 0.137), 0.018, 0.38, Art.BRASS, Vector3.UP)
		# Swing each blade in the windshield plane, clear of the seal at both ends.
		var foot := Vector3(side * 0.44 - 0.293, -0.42, -0.085)
		Art.disc(screen, foot, 0.03, 0.123, METAL)
		var arm := Art.pivot(screen, "Wiper", foot)
		_wipers.append(arm)
		var tip := Vector3(0.306, 0.092, 0.005)
		Art.rod(arm, Vector3.ZERO, tip, 0.013, BLACK)
		Art.rod(arm, tip, tip + Vector3.BACK * 0.041, 0.016, METAL)
		Art.box(arm, tip + Vector3.BACK * 0.044, Vector3(0.583, 0.023, 0.022), BLACK).rotation.z = 0.09
		var mirror := Art.pivot(_shell, "WingMirror", Vector3(side * 1.254, 1.654, -1.593))
		mirror.rotation.y = -side * 0.31
		Art.bevel(mirror, Vector3.ZERO, Vector3(0.21, 0.381, 0.105), 0.039, BLACK)
		Art.bevel(mirror, Vector3(0, 0, 0.064), Vector3(0.168, 0.331, 0.023), 0.023,
			WHITE).material_override = Art.Materials.surface(Color("b2cbd4"), &"", 0, Vector3.ONE, false, 0.58, 0.13)
		for y: float in [1.496, 1.812]:
			Art.rod(_shell, Vector3(side * 0.985, y - 0.046, -1.515), Vector3(side * 1.233, y, -1.594), 0.023, BLACK)


func _lens(color: Color, strength: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = strength
	mat.roughness = 0.25
	return mat


func _build_front() -> void:
	_windshield()
	_head_lens = _lens(Color("ffedb9"), 0.1)
	_tail_lens = _lens(Color("d22618"), 0.2)
	_reverse_lens = _lens(Color("fff7e2"), 0.0)
	_reverse_lens.albedo_color = Color("a3a6a1")
	Art.bevel(_hood, Vector3(0, -0.006, -0.38), Vector3(1.844, 0.087, 0.76), 0.027, YELLOW).rotation.x = -0.055
	for side: float in [-1.0, 1.0]:
		Art.box(_hood, Vector3(side * 0.443, 0.039, -0.376), Vector3(0.048, 0.041, 0.565), OCHRE).rotation.x = -0.055
	var nose := Art.pivot(_shell, "RadiatorGrille", Vector3(0, 0, -2.58))
	nose.rotation.y = PI
	Art.bevel(nose, Vector3(0, 0.853, 0.035), Vector3(2.018, 0.744, 0.094), 0.064, YELLOW)
	Art.bevel(nose, Vector3(0, 0.921, 0.103), Vector3(1.121, 0.428, 0.042), 0.038, BLACK)
	for i: int in 5:
		Art.box(nose, Vector3(0, 0.766 + i * 0.076, 0.133), Vector3(1.047, 0.026, 0.046), METAL)
	Art.disc(nose, Vector3(0, 0.918, 0.171), 0.098, 0.03, RUST)
	Signs.plate(nose, "bus_emblem_a", Vector2(0.145, 0.145), Vector3(0, 0.918, 0.201))
	Art.bevel(nose, Vector3(0, 0.524, 0.131), Vector3(2.131, 0.212, 0.182), 0.046, Color("4a5050"))
	_plate(nose, 0.524, 0.222)
	for side: float in [-1.0, 1.0]:
		var x := side * 0.777
		Art.bevel(nose, Vector3(x, 0.946, 0.104), Vector3(0.386, 0.354, 0.076), 0.044, BLACK)
		Art.disc(nose, Vector3(x, 0.946, 0.166), 0.156, 0.048, METAL)
		Art.disc(nose, Vector3(x, 0.946, 0.205), 0.128, 0.03, WHITE).material_override = _head_lens
		Art.ring(nose, Vector3(x, 0.946, 0.206), 0.14, 0.017, METAL)
		Art.bevel(nose, Vector3(x, 0.703, 0.093), Vector3(0.312, 0.081, 0.118), 0.014, Color("ff841c"))
		Art.bevel(nose, Vector3(0.49 * side, 0.532, 0.204), Vector3(0.13, 0.294, 0.17), 0.028, BLACK)
		Art.disc(nose, Vector3(x, 0.524, 0.241), 0.089, 0.038, BLACK)
		Art.disc(nose, Vector3(x, 0.524, 0.271), 0.064, 0.022, Art.BRASS)
		Art.ring(nose, Vector3(side * 0.49, 0.352, 0.194), 0.061, 0.017, Art.RED)
		var light := SpotLight3D.new()
		light.position = Vector3(x, 0.946, -2.836)
		light.rotation.x = -0.086
		light.light_color = Color("ffe6af")
		light.light_energy = 8.0
		light.spot_range = 42.0
		light.spot_angle = 26.0
		light.visible = false
		_shell.add_child(light)
		_lights.append(light)


func _plate(parent: Node3D, y: float, z: float) -> void:
	var plate := Art.pivot(parent, "Plate", Vector3(0, y, z))
	Art.bevel(plate, Vector3(0, 0, 0.016), Vector3(0.704, 0.174, 0.032), 0.017, BLACK)
	Art.box(plate, Vector3(0, 0, 0.035), Vector3(0.656, 0.138, 0.034), WHITE)
	Signs.plate(plate, "bus_plate", Vector2(0.635, 0.132), Vector3(0, 0, 0.064))


func _build_rear() -> void:
	var rear := Art.pivot(_shell, "RearDoors", Vector3(0, 0, 2.52))
	Art.box(rear, Vector3(0, 1.27, 0.064), Vector3(0.06, 1.76, 0.128), BLACK)
	for side: float in [-1.0, 1.0]:
		Art.box(rear, Vector3(side * 0.525, 0.86, 0.056), Vector3(0.99, 0.94, 0.112), YELLOW)
		Art.box(rear, Vector3(side * 0.525, 1.74, 0.047), Vector3(0.862, 0.716, 0.021), GLASS)
		for x: float in [0.062, 0.988]:
			Art.box(rear, Vector3(side * x, 1.74, 0.056), Vector3(0.064, 0.82, 0.112), YELLOW)
		for y: float in [1.356, 2.124]:
			Art.box(rear, Vector3(side * 0.525, y, 0.055), Vector3(0.862, 0.052, 0.079), BLACK)
		for y: float in [0.647, 1.289]:
			Art.box(rear, Vector3(side * 0.897, y, 0.133), Vector3(0.218, 0.061, 0.042), METAL)
			Art.disc(rear, Vector3(side * 0.994, y, 0.166), 0.03, 0.108, BLACK, Vector3.UP)
		var lamps := Art.pivot(rear, "TailLights", Vector3(side * 0.866, 0.963, 0.112))
		Art.bevel(lamps, Vector3(0, 0, 0.024), Vector3(0.206, 0.514, 0.076), 0.027, BLACK)
		Art.box(lamps, Vector3(0, 0.167, 0.077), Vector3(0.152, 0.123, 0.058), Color("ef8120"))
		Art.box(lamps, Vector3(0, -0.009, 0.077), Vector3(0.152, 0.186, 0.058), RUST).material_override = _tail_lens
		Art.box(lamps, Vector3(0, -0.176, 0.077), Vector3(0.152, 0.094, 0.058), WHITE).material_override = _reverse_lens
	for y: float in [0.689, 1.208]:
		for x: float in [0.355, 0.69]:
			Art.rod(rear, Vector3(x, y, 0.11), Vector3(x, y, 0.227), 0.021, METAL)
	Art.ring(rear, Vector3(-0.448, 0.976, 0.149), 0.241, 0.025, BLACK)
	for i: int in 3:
		Art.rod(rear, Vector3(-0.448, 0.976, 0.146),
			Vector3(-0.448, 0.976, 0.146) + Vector3(0, 0.24, 0).rotated(Vector3.BACK, TAU * i / 3), 0.019, METAL)
	Art.disc(rear, Vector3(-0.448, 0.976, 0.15), 0.079, 0.076, METAL)
	Art.rod(rear, Vector3(0.69, 0.67, 0.226), Vector3(0.69, 1.26, 0.226), 0.024, METAL)
	Art.rod(rear, Vector3(0.355, 0.67, 0.226), Vector3(0.355, 1.26, 0.226), 0.024, METAL)
	for i: int in 3:
		Art.rod(rear, Vector3(0.355, 0.736 + 0.227 * i, 0.226), Vector3(0.69, 0.736 + 0.227 * i, 0.226), 0.019, METAL)
	Art.box(rear, Vector3(0.161, 1.179, 0.153), Vector3(0.212, 0.059, 0.082), BLACK)
	Art.bevel(rear, Vector3(0, 0.517, 0.177), Vector3(2.094, 0.2, 0.275), 0.038, BLACK)
	_plate(rear, 0.517, 0.3145)
	Art.box(rear, Vector3(0, 0.631, 0.334), Vector3(0.252, 0.028, 0.073), WHITE).material_override = Art.Materials.accent(WHITE)
	_tape = Art.pivot(rear, "TemporaryPatch", Vector3(0.21, 0.924, 0.112))
	var tape_part := VehiclePartData.new()
	tape_part.id = Contracts.ITEM_BLUE_DUCT_TAPE
	Art.build(_tape, Contracts.SLOT_BUMPER, tape_part)
	_tape.visible = false


func _build_bay() -> void:
	var bay := Art.pivot(_shell, "EngineBay", Vector3.ZERO)
	Art.box(bay, Vector3(0, 0.708, -2.19), Vector3(1.237, 0.08, 0.81), BLACK)
	Art.box(bay, Vector3(0, 0.824, -1.814), Vector3(1.278, 0.88, 0.108), Color("484438"))
	for side: float in [-1.0, 1.0]:
		Art.box(bay, Vector3(side * 0.903, 1.217, -2.19), Vector3(0.068, 0.074, 0.761), METAL)
		Art.box(bay, Vector3(side * 0.798, 0.914, -2.18), Vector3(0.252, 0.042, 0.704), Color("454648"))
		Art.disc(bay, Vector3(side * 0.852, 1.109, -2.176), 0.022, 0.723, BLACK)
		for z: float in [-2.461, -2.251, -2.043]:
			Art.disc(bay, Vector3(side * 0.852, 1.109, z), 0.042, 0.023, METAL)
	var tray := Art.pivot(bay, "BatteryTray", Vector3(0.583, 0.875, -2.166))
	Art.box(tray, Vector3(0, 0.015, 0), Vector3(0.431, 0.03, 0.348), METAL)
	Signs.plate(tray, "bus_akb", Vector2(0.28, 0.14), Vector3(0, 0.044, 0), Vector3(-90, 0, 180))
	for side: float in [-1.0, 1.0]:
		var color := Art.RED if side < 0 else BLACK
		Art.rod(tray, Vector3(side * 0.12, 0.345, -0.024), Vector3(side * 0.19, 0.084, -0.141), 0.015, color)
		Art.disc(tray, Vector3(side * 0.12, 0.344, 0), 0.044, 0.029, color, Vector3.UP)
	Art.bevel(bay, Vector3(0.676, 1.012, -2.45), Vector3(0.205, 0.192, 0.151), 0.036, Color("d5d9bb"))
	Art.disc(bay, Vector3(0.676, 1.129, -2.45), 0.048, 0.042, Color("2865a3"), Vector3.UP)
	Art.disc(bay, Vector3(-0.704, 1.034, -2.392), 0.106, 0.208, BLACK, Vector3.UP)
	Art.disc(bay, Vector3(-0.704, 1.154, -2.392), 0.13, 0.032, METAL, Vector3.UP)
	Art.rod(bay, Vector3(-0.704, 1.033, -2.392), Vector3(-0.288, 1.039, -2.212), 0.045, BLACK)
	for pad: Vector3 in [Vector3(-0.105, 0.748, -2.152), Vector3(0, 0.748, -2.484)]:
		Art.box(bay, pad + Vector3.UP * 0.008, Vector3(0.531, 0.016, 0.088), METAL)
		Signs.plate(bay, "bus_motor" if pad.x < 0 else "bus_radiator", Vector2(0.26, 0.075), pad + Vector3.UP * 0.025, Vector3(-90, 0, 180))


func _build_cabin() -> void:
	for i: int in 4:
		_seat(i)
	_dashboard()
	_controls()
	_overhead()
	_passenger_fittings()
	var aisle := Art.pivot(_shell, "Aisle", Vector3(0, 0.48, 0.91))
	Art.box(aisle, Vector3(0, 0.01, 0), Vector3(0.56, 0.02, 2.946), BLACK)
	for i: int in 10:
		Art.disc(aisle, Vector3(i * 0.054 - 0.243, 0.024, 0), 0.009, 2.91, Color("413f3d"))
	for side: float in [-1.0, 1.0]:
		Art.box(aisle, Vector3(side * 0.294, 0.016, 0), Vector3(0.028, 0.032, 2.946), METAL)
		var rail := Art.pivot(_shell, "Handrail", Vector3(side * 0.52, 2.033, 0.681))
		Art.disc(rail, Vector3.ZERO, 0.021, 2.859, Art.BRASS)
		for z: float in [-1.372, 0.0, 1.372]:
			Art.disc(rail, Vector3(0, 0.063, z), 0.018, 0.126, METAL, Vector3.UP)
		for z: float in [-0.92, -0.307, 0.307, 0.92]:
			Art.box(rail, Vector3(0, -0.042, z), Vector3(0.041, 0.134, 0.034), Color("764732"))
			Art.ring(rail, Vector3(0, -0.157, z), 0.068, 0.013, WHITE)
		var doorcard := Art.pivot(_shell, "DoorCard", Vector3(0.94 * side, 1.085, -0.941))
		doorcard.rotation.y = -side * PI * 0.5
		Art.box(doorcard, Vector3(0, 0, 0.017), Vector3(0.887, 0.274, 0.034), Color("664438"))
		Art.rod(doorcard, Vector3(-0.175, 0, 0.057), Vector3(0.175, 0, 0.057), 0.027, BLACK)
		Art.disc(doorcard, Vector3(0.317, 0.031, 0.062), 0.041, 0.056, METAL)
	_dome_lens = _lens(Color("ffd18c"), 0.08)
	for z: float in [-0.721, 0.594, 1.875]:
		Art.box(_shell, Vector3(0, 2.102, z), Vector3(0.265, 0.048, 0.171), BLACK)
		Art.box(_shell, Vector3(0, 2.063, z), Vector3(0.223, 0.03, 0.132), WHITE).material_override = _dome_lens
	_dome_light = OmniLight3D.new()
	_dome_light.name = "CabinDomeLight"
	_dome_light.position = Vector3(0, 1.94, 0.15)
	_dome_light.light_color = Color(1.0, 0.84, 0.55)
	_dome_light.light_energy = 1.65
	_dome_light.omni_range = 5.2
	_dome_light.shadow_enabled = false
	_dome_light.visible = false
	_shell.add_child(_dome_light)


func _passenger_fittings() -> void:
	var partition := Art.pivot(_shell, "DriverPartition", Vector3(-0.599, 0.48, -0.51))
	for x: float in [-0.258, 0.258]:
		Art.disc(partition, Vector3(x, 0.81, 0), 0.021, 1.62, Art.BRASS, Vector3.UP)
		for y: float in [0.02, 1.619]:
			Art.disc(partition, Vector3(x, y, 0), 0.046, 0.05, BLACK, Vector3.UP)
	for y: float in [0.53, 1.284]:
		Art.disc(partition, Vector3(0, y, 0), 0.019, 0.521, METAL, Vector3.RIGHT)
	Art.bevel(partition, Vector3(0, 1.013, 0.026), Vector3(0.546, 0.409, 0.034), 0.024, Color("6c2919"))
	Signs.plate(partition, "bus_safety_rules", Vector2(0.514, 0.384), Vector3(0, 1.013, 0.056))
	var kit := Art.pivot(_shell, "FirstAid", Vector3(-0.922, 0.921, 0.219))
	kit.rotation.y = PI * 0.5
	Art.bevel(kit, Vector3(0, 0, 0.056), Vector3(0.411, 0.28, 0.112), 0.022, WHITE)
	Art.bevel(kit, Vector3(0, 0, 0.129), Vector3(0.428, 0.297, 0.034), 0.025, Color("ece9d9"))
	Signs.plate(kit, "bus_aptechka", Vector2(0.35, 0.232), Vector3(0, 0, 0.159))
	for x: float in [-0.145, 0.145]:
		Art.box(kit, Vector3(x, 0.147, 0.112), Vector3(0.046, 0.033, 0.099), METAL)
	var extinguisher := Art.pivot(_shell, "Extinguisher", Vector3(-0.787, 0.836, -0.164))
	extinguisher.rotation.y = PI * 0.5
	Art.box(extinguisher, Vector3(0, 0, -0.109), Vector3(0.103, 0.46, 0.052), BLACK)
	Art.disc(extinguisher, Vector3.ZERO, 0.094, 0.433, Art.RED, Vector3.UP)
	for y: float in [-0.159, 0.159]:
		Art.ring(extinguisher, Vector3(0, y, 0), 0.095, 0.011, METAL).rotation.x = 0.0
	Art.disc(extinguisher, Vector3(0, 0.231, 0), 0.052, 0.047, Art.BRASS, Vector3.UP)
	Art.bevel(extinguisher, Vector3(-0.033, 0.271, 0), Vector3(0.173, 0.033, 0.042), 0.01, BLACK)
	Art.rod(extinguisher, Vector3(0.037, 0.265, 0), Vector3(0.125, 0.236, 0), 0.013, METAL)
	Art.rod(extinguisher, Vector3(0.125, 0.236, 0), Vector3(0.136, -0.04, 0.024), 0.022, BLACK)
	Signs.plate(extinguisher, "bus_fire_ext", Vector2(0.149, 0.187), Vector3(0, 0, 0.106))
	Art.disc(_shell, Vector3(0, 1.985, 2.351), 0.024, 1.536, Art.BRASS, Vector3.RIGHT)
	for side: float in [-1.0, 1.0]:
		Art.disc(_shell, Vector3(side * 0.735, 2.055, 2.351), 0.018, 0.14, METAL, Vector3.UP)
		var rail := Art.pivot(_shell, "CurtainRail", Vector3(side * 0.882, 2.045, 1.608))
		Art.disc(rail, Vector3.ZERO, 0.013, 1.674, Art.BRASS)
		for z: float in [-0.802, 0.0, 0.802]:
			Art.rod(rail, Vector3(0, 0, z), Vector3(side * 0.094, 0, z), 0.014, METAL)
			var bundle := Art.pivot(rail, "GatheredCurtain", Vector3(0, 0, z))
			for fold: int in 4:
				var pos := Vector3((fold % 2) * 0.022, -0.348, (fold - 1.5) * 0.038)
				Art.disc(bundle, pos, 0.022, 0.67, Color("7c4031") if fold % 2 else Color("ad6650"), Vector3.UP)
				Art.ring(bundle, Vector3(0, -0.016, pos.z), 0.021, 0.005, WHITE)
			Art.bevel(bundle, Vector3(0.011, -0.44, 0), Vector3(0.083, 0.052, 0.172), 0.016, Art.BRASS)


func _seat(i: int) -> void:
	var chair := Art.pivot(_shell, "Seat%d" % i, Seats.ANCHORS[i])
	var vinyl := Color("754434") if i == 0 else Color("285658")
	var fabric := Color("a96847") if i == 0 else Color("487b73")
	var width := 0.557 if i == 0 else 0.585
	for side: float in [-1.0, 1.0]:
		var x := side * 0.19
		Art.rod(chair, Vector3(x, 0.02, -0.167), Vector3(x, 0.322, -0.167), 0.021, METAL)
		Art.rod(chair, Vector3(x, 0.02, -0.167), Vector3(x, 0.02, 0.164), 0.021, METAL)
		Art.rod(chair, Vector3(x, 0.02, 0.164), Vector3(x, 0.32, 0.164), 0.021, METAL)
		Art.rod(chair, Vector3(x, 0.329, 0.268), Vector3(x, 1.134, 0.348), 0.016, METAL)
	Art.rod(chair, Vector3(-0.202, 1.134, 0.348), Vector3(0.202, 1.134, 0.348), 0.02, Art.BRASS)
	Art.bevel(chair, Vector3(0, 0.387, -0.029), Vector3(width, 0.15, 0.465), 0.044, vinyl)
	Art.bevel(chair, Vector3(0, 0.446, -0.064), Vector3(width - 0.088, 0.084, 0.368), 0.029, fabric)
	# Inboard padded armrest and rear grab rail with molded rubber grip.
	var arm_x := (width * 0.5 - 0.022) * (1 if i == 2 else -1)
	Art.rod(chair, Vector3(arm_x, 0.42, 0.128), Vector3(arm_x, 0.64, 0.128), 0.018, METAL)
	Art.bevel(chair, Vector3(arm_x, 0.642, 0.004), Vector3(0.066, 0.054, 0.32), 0.021, vinyl)
	Art.disc(chair, Vector3(0, 1.134, 0.348), 0.04, 0.224, BLACK, Vector3.RIGHT)
	var back := Art.pivot(chair, "Backrest", Vector3(0, 0.732, 0.252))
	back.rotation.x = 0.102
	Art.bevel(back, Vector3.ZERO, Vector3(width - 0.031, 0.648, 0.126), 0.061, vinyl)
	Art.bevel(back, Vector3(0, 0.021, -0.078), Vector3(width - 0.108, 0.537, 0.03), 0.047, fabric)
	for rib: int in 4:
		Art.disc(back, Vector3(0, -0.155 + rib * 0.108, -0.095), 0.009, width - 0.174, vinyl, Vector3.RIGHT)
	Art.bevel(back, Vector3(0, -0.097, 0.076), Vector3(0.308, 0.224, 0.026), 0.024, fabric)
	Art.rod(back, Vector3(-0.15, 0.002, 0.092), Vector3(0.15, 0.002, 0.092), 0.012, vinyl)
	if i == 0:
		Art.bevel(back, Vector3(0, 0.427, 0), Vector3(0.309, 0.206, 0.158), 0.038, vinyl)


func _dashboard() -> void:
	var dash := Art.pivot(_shell, "Dashboard", Vector3(0, 1.163, -1.692))
	Art.bevel(dash, Vector3.ZERO, Vector3(1.838, 0.236, 0.286), 0.054, Color("413831"))
	Art.box(dash, Vector3(0, 0.119, -0.023), Vector3(1.76, 0.042, 0.275), BLACK)
	Art.bevel(dash, Vector3(-0.476, 0.139, 0.101), Vector3(0.792, 0.243, 0.183), 0.061, Color("363937"))
	Art.bevel(dash, Vector3(-0.476, 0.147, 0.205), Vector3(0.754, 0.207, 0.025), 0.039, BLACK)
	Art.bevel(dash, Vector3(-0.476, 0.264, 0.177), Vector3(0.771, 0.027, 0.234), 0.011, BLACK)
	for x: float in [-0.485, 0.46]:
		var vent := Art.pivot(dash, "Demister", Vector3(x, 0.14, -0.108))
		Art.box(vent, Vector3(0, 0.009, 0), Vector3(0.445, 0.018, 0.073), Color("171715"))
		for i: int in 10:
			Art.box(vent, Vector3(0.043 * i - 0.194, 0.027, 0), Vector3(0.014, 0.018, 0.056), METAL).rotation.z = 0.28
	var gauge_ids: Array[String] = ["bus_gauge_fuel", "bus_gauge_speed", "bus_gauge_rpm", "bus_gauge_temp"]
	var centers: Array[float] = [-0.748, -0.577, -0.375, -0.204]
	for i: int in gauge_ids.size():
		var gauge := Art.pivot(dash, "Gauge%d" % i, Vector3(centers[i], 0.149, 0.2175))
		var r := 0.089 if i in [1, 2] else 0.064
		Art.disc(gauge, Vector3(0, 0, 0.009), r, 0.018, BLACK)
		Art.ring(gauge, Vector3(0, 0, 0.026), r, 0.007, METAL)
		Signs.plate(gauge, gauge_ids[i], Vector2(r * 1.84, r * 1.84), Vector3(0, 0, 0.034), Vector3.ZERO, false, 0.22)
		var needle := Art.pivot(gauge, "Needle", Vector3(0, 0, 0.052))
		_needles.append(needle)
		Art.box(needle, Vector3(0, r * 0.33, 0), Vector3(0.006, r * 0.78, 0.01), WHITE).material_override = Art.Materials.accent(Color("ff4a1f"))
		Art.disc(gauge, Vector3(0, 0, 0.050), 0.011, 0.034, Art.BRASS)
	for i: int in 4:
		var x := -0.775 + i * 0.088
		var lamp := _lens([Art.RED, Color("ff8e1e"), Color("28bc7c"), Art.RED][i], 0.0)
		lamp.albedo_color = lamp.emission.darkened(0.68)
		_warnings.append(lamp)
		Art.disc(dash, Vector3(x, -0.043, 0.155), 0.028, 0.024, BLACK)
		Art.disc(dash, Vector3(x, -0.043, 0.174), 0.019, 0.014, WHITE).material_override = lamp
	Signs.plate(dash, "bus_dash_lamps", Vector2(0.35, 0.042), Vector3(-0.643, -0.091, 0.158))
	for i: int in 4:
		var x := -0.39 + 0.051 * i
		Art.disc(dash, Vector3(x, -0.041, 0.155), 0.018, 0.024, METAL)
		Art.rod(dash, Vector3(x, -0.041, 0.163), Vector3(x, -0.022 if i % 2 else -0.064, 0.204), 0.009, WHITE)
	Art.disc(dash, Vector3(-0.17, -0.034, 0.166), 0.041, 0.046, Art.BRASS)
	_key = Art.pivot(dash, "IgnitionKey", Vector3(-0.17, -0.034, 0.189))
	Art.disc(_key, Vector3(0, 0, 0.012), 0.022, 0.024, METAL)
	Art.box(_key, Vector3(0, 0, 0.04), Vector3(0.012, 0.022, 0.032), Art.BRASS)
	Art.bevel(_key, Vector3(0, 0, 0.068), Vector3(0.026, 0.059, 0.033), 0.009, BLACK)
	Art.ring(_key, Vector3(0, -0.042, 0.071), 0.021, 0.004, METAL).rotation.y = 0.64
	var radio := Art.pivot(dash, "Cassette", Vector3(0.121, -0.013, 0.143))
	Art.bevel(radio, Vector3(0, 0, 0.022), Vector3(0.423, 0.164, 0.044), 0.021, BLACK)
	Signs.plate(radio, "bus_radio", Vector2(0.25, 0.064), Vector3(0, 0.038, 0.062), Vector3.ZERO, false, 0.18)
	Art.box(radio, Vector3(0, -0.027, 0.049), Vector3(0.214, 0.032, 0.039), Color("534b3f"))
	for i: int in 6:
		Art.box(radio, Vector3(i * 0.035 - 0.0875, -0.05, 0.075), Vector3(0.029, 0.017, 0.026), WHITE)
	for x: float in [-0.167, 0.167]:
		Art.disc(radio, Vector3(x, 0, 0.069), 0.031, 0.05, METAL)
	Art.bevel(dash, Vector3(0.617, -0.015, 0.158), Vector3(0.486, 0.167, 0.03), 0.021, Color("5b5146"))
	Art.bevel(dash, Vector3(0.617, 0.018, 0.189), Vector3(0.138, 0.044, 0.032), 0.012, METAL)


func _controls() -> void:
	var column := Art.pivot(_shell, "SteeringColumn", Vector3(-0.49, 1.093, -1.28))
	column.rotation.x = -0.54
	Art.disc(column, Vector3(0, 0, -0.202), 0.049, 0.404, BLACK)
	Art.rod(column, Vector3(0, 0, -0.094), Vector3(-0.232, 0.041, -0.065), 0.013, METAL)
	Art.rod(column, Vector3(-0.229, 0.038, -0.068), Vector3(-0.29, 0.049, -0.059), 0.024, BLACK)
	_steering = Art.pivot(column, "SteeringWheel", Vector3.ZERO)
	Art.ring(_steering, Vector3.ZERO, 0.202, 0.019, Color("2a201c"))
	for angle: float in [-0.27, PI + 0.27, -PI * 0.5]:
		var spoke := Art.pivot(_steering, "Spoke", Vector3.ZERO)
		spoke.rotation.z = angle
		Art.bevel(spoke, Vector3(0.113, 0, -0.014), Vector3(0.176, 0.035, 0.024), 0.011, METAL).rotation.y = -0.16
	Art.disc(_steering, Vector3.ZERO, 0.067, 0.089, BLACK)
	Art.disc(_steering, Vector3(0, 0, 0.057), 0.046, 0.025, RUST)
	Signs.plate(_steering, "bus_emblem_a", Vector2(0.064, 0.064), Vector3(0, 0, 0.082))
	for i: int in 3:
		var pedal := Art.pivot(_shell, ["Clutch", "Brake", "Accelerator"][i], Vector3(-0.563 + 0.12 * i, 0.91, -1.732))
		_pedals.append(pedal)
		Art.rod(pedal, Vector3.ZERO, Vector3(0, -0.279, 0.237), 0.014, METAL)
		var pad := Art.pivot(pedal, "Pad", Vector3(0, -0.275, 0.255))
		pad.rotation.x = -0.38
		var width := 0.065 if i == 2 else 0.09
		Art.bevel(pad, Vector3.ZERO, Vector3(width, 0.124, 0.036), 0.012, BLACK)
		for groove: int in 3:
			Art.disc(pad, Vector3(0, groove * 0.037 - 0.037, 0.022), 0.006, width - 0.017, Color("58554b"), Vector3.RIGHT)
	var tunnel := Art.pivot(_shell, "MaintenanceHatch", Vector3(0, 0.48, -0.983))
	Art.box(tunnel, Vector3(0, 0.2, 0), Vector3(0.36, 0.4, 0.711), Color("655747"))
	Art.box(tunnel, Vector3(0, 0.421, 0), Vector3(0.387, 0.042, 0.743), BLACK)
	Signs.plate(tunnel, "bus_motor", Vector2(0.22, 0.11), Vector3(0, 0.22, 0.372))
	for x: float in [-0.147, 0.147]:
		Art.box(tunnel, Vector3(x, 0.344, 0.379), Vector3(0.046, 0.142, 0.047), METAL)
		Art.disc(tunnel, Vector3(x, 0.341, 0.416), 0.013, 0.027, BLACK)
	var tray := Art.pivot(tunnel, "Fares", Vector3(0, 0.442, 0.155))
	Art.box(tray, Vector3(0, 0.014, 0), Vector3(0.294, 0.028, 0.246), Color("885431"))
	for side: float in [-1.0, 1.0]:
		Art.box(tray, Vector3(0, 0.052, side * 0.108), Vector3(0.294, 0.048, 0.03), OCHRE)
		Art.box(tray, Vector3(side * 0.133, 0.052, 0), Vector3(0.028, 0.048, 0.186), OCHRE)
	for i: int in 4:
		Art.disc(tray, Vector3(-0.078 + 0.05 * i, 0.036, sin(i * 5.0) * 0.044), 0.023, 0.016, Art.BRASS if i % 2 else METAL, Vector3.UP)
	var tickets := Art.pivot(tunnel, "TicketRoll", Vector3(0.111, 0.502, -0.108))
	Art.disc(tickets, Vector3.ZERO, 0.06, 0.11, WHITE, Vector3.RIGHT)
	Art.disc(tickets, Vector3.ZERO, 0.022, 0.131, Color("694120"), Vector3.RIGHT)
	Art.box(tickets, Vector3(0, -0.012, 0.057), Vector3(0.096, 0.09, 0.012), Color("d8b381")).rotation.x = -0.32
	var boot := Art.pivot(tunnel, "ShiftBoot", Vector3(-0.043, 0.442, -0.199))
	for i: int in 4:
		Art.disc(boot, Vector3(0, 0.015 + i * 0.03, 0), 0.104 - i * 0.019, 0.03, BLACK, Vector3.UP)
		Art.ring(boot, Vector3(0, 0.014 + i * 0.03, 0), 0.101 - i * 0.019, 0.011, Color("353332")).rotation.x = 0.0
	_gear_lever = Art.pivot(boot, "GearLever", Vector3(0, 0.107, 0))
	Art.disc(_gear_lever, Vector3(0, 0.108, 0), 0.014, 0.231, METAL, Vector3.UP)
	Art.disc(_gear_lever, Vector3(0, 0.201, 0), 0.034, 0.041, Art.BRASS, Vector3.UP)
	Art.disc(_gear_lever, Vector3(0, 0.243, 0), 0.053, 0.065, Color("713819"), Vector3.UP)
	Art.ring(_gear_lever, Vector3(0, 0.266, 0), 0.051, 0.007, METAL).rotation.x = 0.0
	Signs.plate(_gear_lever, "bus_gear_diagram", Vector2(0.077, 0.077), Vector3(0, 0.286, 0), Vector3(-90, 0, 0))
	_handbrake = Art.pivot(_shell, "Handbrake", Vector3(-0.217, 0.95, -0.834))
	Art.disc(_handbrake, Vector3.ZERO, 0.04, 0.075, METAL, Vector3.RIGHT)
	Art.disc(_handbrake, Vector3(0, 0, -0.097), 0.016, 0.194, METAL)
	Art.disc(_handbrake, Vector3(0, 0, -0.26), 0.027, 0.145, BLACK)


func _overhead() -> void:
	Art.box(_shell, Vector3(0, 2.138, 0.524), Vector3(1.834, 0.024, 3.918), Color("bca989"))
	for z: float in [-0.353, 0.997, 2.273]:
		Art.box(_shell, Vector3(0, 2.111, z), Vector3(1.858, 0.03, 0.046), Color("766452"))
	var shelf := Art.pivot(_shell, "ParcelShelf", Vector3(0, 2.084, -1.454))
	Art.box(shelf, Vector3.ZERO, Vector3(1.776, 0.094, 0.242), Color("5b5146"))
	for side: float in [-1.0, 1.0]:
		var visor := Art.pivot(shelf, "Visor", Vector3(side * 0.513, -0.069, 0.055))
		visor.rotation.x = -0.218
		Art.bevel(visor, Vector3.ZERO, Vector3(0.615, 0.144, 0.038), 0.022, Color("b49867"))
		Signs.plate(visor, "bus_visor_pay" if side < 0 else "bus_visor_door", Vector2(0.54, 0.115), Vector3(0, 0, 0.034))
	Art.disc(shelf, Vector3(0, -0.116, 0.089), 0.014, 0.147, METAL, Vector3.UP)
	Art.bevel(shelf, Vector3(0, -0.186, 0.092), Vector3(0.326, 0.122, 0.049), 0.023, BLACK)
	Art.bevel(shelf, Vector3(0, -0.186, 0.127), Vector3(0.292, 0.089, 0.021), 0.017, Color("8ba3aa"))
	_pine = Art.pivot(shelf, "PineFreshener", Vector3(0, -0.244, 0.107))
	Art.disc(_pine, Vector3(0, -0.05, 0), 0.003, 0.105, WHITE, Vector3.UP)
	Art.profile(_pine, Vector3(0, -0.1, 0), PackedVector2Array([
		Vector2.ZERO, Vector2(0.038, -0.052), Vector2(0.021, -0.052), Vector2(0.054, -0.099),
		Vector2(0.028, -0.099), Vector2(0.063, -0.151), Vector2(0.013, -0.151), Vector2(0.013, -0.174),
		Vector2(-0.013, -0.174), Vector2(-0.013, -0.151), Vector2(-0.063, -0.151), Vector2(-0.028, -0.099),
		Vector2(-0.054, -0.099), Vector2(-0.021, -0.052), Vector2(-0.038, -0.052)]), 0.013, Color("20784a"))


func _animate_controls(delta: float) -> void:
	# Return through the central gate before crossing lanes. R is left of 1.
	var lane := 0.0
	var depth := 0.0
	match controller.gear:
		-1: lane = 0.36
		1, 2: lane = 0.18
		5: lane = -0.18
	if controller.gear != 0:
		depth = 0.25 if controller.gear in [2, 4] else -0.25
	if not is_equal_approx(_gear_lever.rotation.z, lane):
		depth = 0.0
		if absf(_gear_lever.rotation.x) < 0.015:
			_gear_lever.rotation.z = move_toward(_gear_lever.rotation.z, lane, delta * 4.9)
	_gear_lever.rotation.x = move_toward(_gear_lever.rotation.x, depth, delta * 4.8)
	_key.rotation.z = move_toward(_key.rotation.z, -1.08 if engine_running else 0.0, 8.0 * delta)
	var gas := controller.throttle_load if not _authority else controller.throttle
	if _authority and controller.reversing and controller.auto_transmission and not controller.handbrake:
		gas = controller.brake
	_pedals[0].rotation.x = move_toward(_pedals[0].rotation.x, 0.32 if controller.shifting else 0.0, 4.0 * delta)
	_pedals[1].rotation.x = move_toward(_pedals[1].rotation.x, 0.24 * controller.service_brake if not controller.handbrake else 0.0, 3.0 * delta)
	_pedals[2].rotation.x = move_toward(_pedals[2].rotation.x, 0.23 * gas, 3.0 * delta)
	# Weather-synced wipers: brisk cadence in rain, calm parked rest in dry garage.
	var raining: bool = _is_raining_outside()
	if _glass_rain != null:
		_glass_rain.emitting = raining
	var cycle_pause: float = 2.4 if raining else 9.0
	if (engine_running and raining) or _wipe_phase > 0.0:
		_wipe_phase += delta
		if _wipe_phase >= 1.68 and (not engine_running or not raining or _wipe_phase >= cycle_pause):
			_wipe_phase = 0.0
		for arm: Node3D in _wipers:
			arm.rotation.z = 0.664 * (1.0 - cos(TAU * minf(_wipe_phase / 1.68, 1.0)))


func _is_raining_outside() -> bool:
	if not is_inside_tree():
		return false
	var weather: Node = get_tree().get_first_node_in_group("weather_system")
	if not is_instance_valid(weather):
		return false
	var in_garage: bool = bool(weather.call("_is_point_in_garage", global_position))
	if in_garage:
		return false
	var lvl: Variant = weather.get("rain_audio_level")
	return (lvl is float or lvl is int) and float(lvl) > 0.12


func _windshield_rain() -> void:
	if _glass_rain != null or not is_instance_valid(_shell):
		return
	_glass_rain = CPUParticles3D.new()
	_glass_rain.name = "WindshieldRain"
	_glass_rain.position = Vector3(0.0, 2.02, -1.82)
	_glass_rain.amount = 36
	_glass_rain.lifetime = 0.42
	_glass_rain.emitting = false
	_glass_rain.local_coords = true
	_glass_rain.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_glass_rain.emission_box_extents = Vector3(0.82, 0.05, 0.08)
	_glass_rain.direction = Vector3(0.0, -1.0, 0.22)
	_glass_rain.spread = 3.0
	_glass_rain.gravity = Vector3(0.0, -4.5, 1.2)
	_glass_rain.initial_velocity_min = 0.9
	_glass_rain.initial_velocity_max = 1.6
	_glass_rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var drop := BoxMesh.new()
	drop.size = Vector3(0.012, 0.075, 0.012)
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(0.78, 0.86, 0.94, 0.48)
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	drop.material = dmat
	_glass_rain.mesh = drop
	_shell.add_child(_glass_rain)


func _animate_cabin(delta: float) -> void:
	_windshield_rain()
	_animate_controls(delta)
	var motion := clampf(_speed_kmh() / 65.0, 0.0, 1.0)
	_sway_phase = fmod(_sway_phase + delta * (2.6 + motion), TAU)
	var lean := motion * (sin(_sway_phase) * 0.075 - controller.steering_angle * 0.52)
	_pine.rotation.z = lerpf(_pine.rotation.z, lean, 1.0 - exp(-5.0 * delta))
	_handbrake.rotation.x = move_toward(_handbrake.rotation.x, 0.65 if controller.handbrake else 0.08, 3.2 * delta)
	_warnings[0].emission_energy_multiplier = 1.8 if fuel_system.battery_charge < 15 else 0.0
	_warnings[1].emission_energy_multiplier = 1.8 if damage_system.engine_temp > 110 or damage_system.engine_health < 30 else 0.0
	_warnings[2].emission_energy_multiplier = 1.8 if headlights_on else 0.0
	_warnings[3].emission_energy_multiplier = 1.8 if controller.handbrake else 0.0


func _build_mounts() -> void:
	_mounts[Contracts.SLOT_ENGINE] = Art.pivot(_shell, "EngineMount", Vector3(-0.105, 0.976, -2.152))
	_mounts[Contracts.SLOT_BATTERY] = Art.pivot(_shell, "BatteryMount", Vector3(0.583, 1.03, -2.166))
	_mounts[Contracts.SLOT_RADIATOR] = Art.pivot(_shell, "RadiatorMount", Vector3(0, 1.004, -2.489))
	_mounts[Contracts.SLOT_FUEL_TANK] = Art.pivot(_shell, "TankMount", Vector3(0.262, 0.235, 0.676))
	_mounts[Contracts.SLOT_FUEL_TANK].scale = Vector3(0.47, 1.0, 1.65)
	_mounts[Contracts.SLOT_DOOR_LEFT] = Art.pivot(_shell, "LeftDoorMount", Vector3(-1.16, 1.16, -0.99))
	_mounts[Contracts.SLOT_DOOR_LEFT].rotation.y = -PI * 0.5
	_mounts[Contracts.SLOT_DOOR_RIGHT] = Art.pivot(_door, "RightDoorMount", Vector3(0.164, 1.16, 0))
	_mounts[Contracts.SLOT_DOOR_RIGHT].rotation.y = PI * 0.5
	_mounts[Contracts.SLOT_BUMPER] = Art.pivot(_shell, "BumperMount", Vector3(0, 0.981, -2.954))
	_mounts[Contracts.SLOT_BUMPER].rotation.y = PI
	_mounts[Contracts.SLOT_ROOF] = Art.pivot(_shell, "RoofMount", Vector3(0, 2.34, 0.876))
	_mounts[Contracts.SLOT_CARGO] = Art.pivot(_shell, "CargoMount", Vector3(0, 0.675, 3.115))
	_mounts[Contracts.SLOT_ELECTRONICS] = Art.pivot(_shell, "DashboardMount", Vector3(0.237, 1.303, -1.656))
	_mounts[&"Phone"] = Art.pivot(_shell, "PhoneMount", Vector3(0.643, 1.303, -1.648))
	_mounts[&"Fan"] = Art.pivot(_hood, "FanMount", Vector3(0.667, 0.012, -0.472))
	_mounts[&"Fan"].rotation = Vector3(0.055, PI, 0)


func _update_model(slot: StringName, part: VehiclePartData) -> void:
	if _models.has(slot):
		_models[slot].hide()
		_models[slot].queue_free()
		_models.erase(slot)
	if not part or not _mounts.has(slot):
		return
	var mount: Node3D = _mounts[slot]
	if part.id == Contracts.ITEM_OLD_NOKIA and slot == Contracts.SLOT_BATTERY:
		mount = _mounts[&"Phone"]
	elif part.id == Contracts.ITEM_DESK_FAN and slot == Contracts.SLOT_RADIATOR:
		mount = _mounts[&"Fan"]
	_models[slot] = Art.build(mount, slot, part)


func _zone(id: StringName, pos: Vector3, size: Vector3) -> void:
	var area: Area3D = Area3D.new()
	area.name = String(id)
	area.position = pos
	area.collision_layer = Contracts.LAYER_INTERACTABLE
	area.collision_mask = 0
	area.monitoring = false
	add_child(area)
	_zones[id] = area
	var collider: CollisionShape3D = CollisionShape3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	area.add_child(collider)
	var target: Interactable = Interactable.new()
	target.name = "Interactable"
	target.interact_id = id
	target.target_node_path = ^"../.."
	area.add_child(target)


func _build_zones() -> void:
	_zone(&"driver_door", Vector3(-1.06, 1.25, -1.05), Vector3(0.27, 1.43, 1.24))
	_zone(&"side_door", Vector3(1.065, 1.25, 0.16), Vector3(0.27, 1.66, 1.13))
	_zone(&"fuel_cap", Vector3(-1.079, 1.186, 2.316), Vector3(0.26, 0.553, 0.55))
	_zone(&"hood", Vector3(0, 1.235, -2.372), Vector3(1.975, 0.396, 0.922))
	_zone(&"engine_bay", Vector3(0, 1.117, -2.356), Vector3(1.875, 0.659, 0.947))
	_zone(&"ignition", Vector3(-0.233, 1.258, -1.477), Vector3(0.51, 0.27, 0.223))
	_zone(&"interior_repair", Vector3(0, 0.807, -0.917), Vector3(0.531, 0.545, 0.809))
	_zone(&"cargo_bay", Vector3(0, 1.086, 2.651), Vector3(1.701, 1.019, 0.42))
	for wheel: Wheel in controller.wheels:
		_zone(wheel.slot_id, Vector3(wheel.position.x * 1.119, 0.395, wheel.position.z), Vector3(0.279, 0.715, 0.782))


func can_interact_with(actor: Node, id: StringName) -> bool:
	if not actor is Node3D or not _zones.has(id):
		return false
	if id == &"engine_bay" and not hood_open:
		return false
	if id in [&"ignition", &"interior_repair"] and not bool(actor.get("in_vehicle")):
		return false
	return (actor as Node3D).global_position.distance_to(_zones[id].global_position) <= Contracts.MAX_INTERACT_DISTANCE_M


func _held(actor: Node) -> ItemData:
	if actor and actor.has_method("get_carry_controller"):
		var carry: Node = actor.call("get_carry_controller")
		if carry and carry.has_method("get_held_item"):
			return carry.call("get_held_item") as ItemData
	return null


func _fit_slot(id: StringName, item: ItemData) -> StringName:
	if not item or not item.part_data or item.repair_amount > 0.0:
		return &""
	var choices: Array = []
	match id:
		&"engine_bay":
			choices = [Contracts.SLOT_BATTERY, Contracts.SLOT_ENGINE, Contracts.SLOT_RADIATOR, Contracts.SLOT_ELECTRONICS]
		&"cargo_bay":
			choices = [Contracts.SLOT_CARGO, Contracts.SLOT_ROOF, Contracts.SLOT_BUMPER]
		&"driver_door":
			choices = [Contracts.SLOT_DOOR_LEFT]
		&"side_door":
			choices = [Contracts.SLOT_DOOR_RIGHT]
		&"interior_repair":
			choices = [Contracts.SLOT_ELECTRONICS]
		&"fuel_cap":
			choices = [Contracts.SLOT_FUEL_TANK]
		_:
			choices = [id]
	for slot: StringName in choices:
		if item.part_data.is_compatible_with_slot(slot):
			return slot
	return &""


func get_interact_prompt(actor: Node, id: StringName) -> String:
	var item: ItemData = _held(actor)
	var slot: StringName = _fit_slot(id, item)
	if slot != &"":
		return "E  Установить • " + item.display_name
	match id:
		&"driver_door":
			return "E  За руль"
		&"side_door":
			if side_door_open and bool(actor.get("in_vehicle")):
				return "E  Закрыть дверь"
			return "E  Сесть пассажиром" if side_door_open else "E  Открыть дверь"
		&"hood":
			return "E  Закрыть капот" if hood_open else "E  Открыть капот"
		&"fuel_cap":
			return "E  Заправить • %.1f / %.0f л" % [fuel_system.fuel, fuel_system.max_fuel]
		&"engine_bay":
			return "E  Ремонт" if item and item.repair_amount > 0.0 else "E  Осмотреть моторный отсек"
		&"interior_repair":
			return "E  Ремонт из салона"
		&"ignition":
			return "E  Заглушить" if engine_running else "E  Запустить двигатель"
		&"cargo_bay":
			return "E  Осмотреть багажник"
	return "E  Осмотреть • " + Contracts.get_slot_display_name(id)


func get_secondary_interact_prompt(_actor: Node, id: StringName) -> String:
	match id:
		&"side_door":
			return "ПКМ  Закрыть дверь" if side_door_open else "ПКМ  Сесть пассажиром"
		&"fuel_cap":
			return "Возьмите канистру в руки"
		&"engine_bay":
			return "АКБ не установлен" if not _battery_installed() else "Двигатель • %.0f °C" % damage_system.engine_temp
		&"interior_repair":
			return "Гаечный ключ или синяя изолента"
		&"cargo_bay":
			return "Багажник • Крыша • Бампер"
	return ""


func _notice(title: String, message: String) -> void:
	_events.emit_signal(&"notification_posted", title, message, "info", "ОСМОТР")


func on_interact(actor: Node, interact_id: StringName, action: StringName = &"primary") -> bool:
	if not can_interact_with(actor, interact_id):
		return false
	var item: ItemData = _held(actor)
	var slot: StringName = _fit_slot(interact_id, item)
	var carry: Node = actor.call("get_carry_controller") if actor.has_method("get_carry_controller") else null
	if slot != &"" and carry:
		return bool(carry.call("use_held_item", self, slot))
	if not _authority:
		match interact_id:
			&"driver_door":
				_network.call("request_enter_seat", 0)
				return true
			&"side_door":
				var toggle_door_remote: bool = action == &"secondary" if side_door_open else action != &"secondary"
				if toggle_door_remote or bool(actor.get("in_vehicle")):
					_network.call("request_vehicle_side_door")
					return true
				_network.call("request_enter_seat", -1)
				return true
			&"fuel_cap":
				if item and item.id == Contracts.ITEM_FUEL_CAN and carry:
					return bool(carry.call("use_held_item", self, Contracts.SLOT_FUEL_TANK))
				_notice("Топливный бак", "Возьмите канистру в руки")
				return true
			&"hood":
				_network.call("request_vehicle_hood")
				return true
			&"engine_bay", &"interior_repair":
				if carry and (interact_id == &"interior_repair" or (item and item.repair_amount > 0.0)):
					return bool(carry.call("quick_repair", self, "auto"))
				_notice("Моторный отсек", "Двигатель %.0f%% • %s • %s" % [damage_system.engine_health,
					"АКБ установлен" if _battery_installed() else "Нет АКБ",
					"Радиатор в норме" if parts.working(Contracts.SLOT_RADIATOR) else "Нет охлаждения"])
				return true
			&"ignition":
				_network.call("request_vehicle_ignition", not engine_running)
				return true
			&"cargo_bay":
				_notice("Багажник", "Груз %.0f кг • Доп. мест %d" % [cargo_mass, get_extra_cargo_slots()])
				return true
			_:
				if interact_id in Slots.WHEELS:
					_notice(Contracts.get_slot_display_name(interact_id), "Исправно" if parts.working(interact_id) else "Нужна замена")
					return true
				return false
	match interact_id:
		&"driver_door":
			return actor.has_method("enter_vehicle") and bool(actor.call("enter_vehicle", self, 0))
		&"side_door":
			var toggle_door: bool = action == &"secondary" if side_door_open else action != &"secondary"
			if toggle_door or bool(actor.get("in_vehicle")):
				side_door_open = not side_door_open
				return true
			for i: int in range(1, Contracts.MAX_PLAYERS):
				if not seats.get_occupied_map().has(i) and actor.has_method("enter_vehicle"):
					return bool(actor.call("enter_vehicle", self, i))
			return false
		&"fuel_cap":
			if item and item.id == Contracts.ITEM_FUEL_CAN:
				return bool(carry.call("use_held_item", self, Contracts.SLOT_FUEL_TANK))
			_notice("Топливный бак", "Возьмите канистру в руки")
		&"hood":
			hood_open = not hood_open
		&"engine_bay", &"interior_repair":
			if carry and (interact_id == &"interior_repair" or (item and item.repair_amount > 0.0)):
				return bool(carry.call("quick_repair", self, "auto"))
			_notice("Моторный отсек", "Двигатель %.0f%% • %s • %s" % [damage_system.engine_health,
				"АКБ установлен" if _battery_installed() else "Нет АКБ",
				"Радиатор в норме" if parts.working(Contracts.SLOT_RADIATOR) else "Нет охлаждения"])
		&"ignition":
			if engine_running:
				stop_engine()
			else:
				var result: Dictionary = try_start_engine()
				if not result.ok:
					_notice("Зажигание", str(result.reason))
					return false
		&"cargo_bay":
			_notice("Багажник", "Груз %.0f кг • Доп. мест %d" % [cargo_mass, get_extra_cargo_slots()])
		_:
			if interact_id not in Slots.WHEELS:
				return false
			_notice(Contracts.get_slot_display_name(interact_id), "Исправно" if parts.working(interact_id) else "Нужна замена")
	return true
