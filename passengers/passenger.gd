class_name PassengerNPC
extends Node3D
## Stylized low-poly roadside passenger NPC.
## Supports inviting aboard via Interactable [E], riding inside the minibus bench slots,
## running server-authoritative periodic behaviors, and dropping off when distance target is reached
## or when the crew dismisses them while slowed down.

const BehaviorsScript = preload("res://passengers/behaviors/passenger_behaviors.gd")
const PropFactoryScript = preload("res://world/environment/prop_factory.gd")

enum PassengerState {
	WAITING,
	BOARDED,
	DEPARTED,
}

@export var passenger_id: StringName = &"grandma"

var data: PassengerData = null
var state: PassengerState = PassengerState.WAITING
var boarded_vehicle: Node = null
var boarded_distance_m: float = 0.0
var _tick_timer: float = 0.0
var _seat_slot_index: int = 0
var _rng := RandomNumberGenerator.new()

var _interact_area: Area3D = null
var _interactable: Interactable = null
var _body_root: Node3D = null
var _name_label: Label3D = null
var _bob_time: float = 0.0

const CABIN_BENCH_OFFSETS: Array[Vector3] = [
	Vector3(-0.78, 0.55, 0.45),
	Vector3(0.78, 0.55, 0.45),
	Vector3(-0.78, 0.55, 1.45),
	Vector3(0.78, 0.55, 1.45),
]


func _ready() -> void:
	add_to_group("passengers")
	_rng.randomize()
	if data == null:
		data = BehaviorsScript.create_passenger_data(passenger_id)
	_build_visual()
	_build_interactable()


func setup(p_id: StringName, custom_data: PassengerData = null) -> void:
	passenger_id = p_id
	data = custom_data if custom_data != null else BehaviorsScript.create_passenger_data(p_id)
	if is_node_ready():
		if _body_root != null:
			_body_root.queue_free()
		_build_visual()


func _build_visual() -> void:
	_body_root = Node3D.new()
	_body_root.name = "BodyVisual"
	add_child(_body_root)

	var coat_mat := PropFactoryScript.make_material("pass_coat_%s" % String(data.id), data.coat_color, 0.85)
	var hat_mat := PropFactoryScript.make_material("pass_hat_%s" % String(data.id), data.hat_color, 0.88)
	var skin_mat := PropFactoryScript.make_material("pass_skin", Color(0.84, 0.70, 0.58), 0.78)
	var dark_mat := PropFactoryScript.make_material("pass_dark", Color(0.16, 0.16, 0.17), 0.90)

	# Legs
	var leg_l := MeshInstance3D.new()
	var leg_mesh := CylinderMesh.new()
	leg_mesh.top_radius = 0.09
	leg_mesh.bottom_radius = 0.08
	leg_mesh.height = 0.72
	leg_mesh.radial_segments = 6
	leg_l.mesh = leg_mesh
	leg_l.material_override = dark_mat
	leg_l.position = Vector3(-0.12, 0.36, 0.0)
	_body_root.add_child(leg_l)

	var leg_r := leg_l.duplicate() as MeshInstance3D
	leg_r.position = Vector3(0.12, 0.36, 0.0)
	_body_root.add_child(leg_r)

	# Coat / torso
	var torso := MeshInstance3D.new()
	var torso_mesh := CylinderMesh.new()
	torso_mesh.top_radius = 0.22
	torso_mesh.bottom_radius = 0.32
	torso_mesh.height = 0.85
	torso_mesh.radial_segments = 8
	torso.mesh = torso_mesh
	torso.material_override = coat_mat
	torso.position = Vector3(0.0, 1.05, 0.0)
	_body_root.add_child(torso)

	# Head
	var head := MeshInstance3D.new()
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.19
	head_mesh.height = 0.38
	head_mesh.radial_segments = 8
	head_mesh.rings = 5
	head.mesh = head_mesh
	head.material_override = skin_mat
	head.position = Vector3(0.0, 1.66, 0.0)
	_body_root.add_child(head)

	# Hat / scarf
	var hat := MeshInstance3D.new()
	var hat_mesh := CylinderMesh.new()
	hat_mesh.top_radius = 0.18
	hat_mesh.bottom_radius = 0.23
	hat_mesh.height = 0.18
	hat_mesh.radial_segments = 8
	hat.mesh = hat_mesh
	hat.material_override = hat_mat
	hat.position = Vector3(0.0, 1.82, 0.0)
	_body_root.add_child(hat)

	# Floating name tag
	_name_label = Label3D.new()
	_name_label.text = data.display_name
	_name_label.font_size = 36
	_name_label.pixel_size = 0.0065
	_name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_label.modulate = Color(0.96, 0.92, 0.78)
	_name_label.outline_size = 5
	_name_label.position = Vector3(0.0, 2.22, 0.0)
	_body_root.add_child(_name_label)


func _build_interactable() -> void:
	_interact_area = Area3D.new()
	_interact_area.name = "PassengerInteractArea"
	_interact_area.collision_layer = Contracts.LAYER_INTERACTABLE
	_interact_area.collision_mask = 0
	var col := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.55
	shape.height = 1.9
	col.shape = shape
	col.position = Vector3(0.0, 1.0, 0.0)
	_interact_area.add_child(col)

	_interactable = Interactable.new()
	_interactable.interact_id = &"passenger_talk"
	_interactable.target_node_path = NodePath("../..")
	_interact_area.add_child(_interactable)
	add_child(_interact_area)


func get_interact_prompt(_actor: Node, _id: StringName) -> String:
	if state == PassengerState.WAITING:
		return "Пригласить: %s [E]" % data.display_name
	elif state == PassengerState.BOARDED:
		return "Высадить: %s [E]" % data.display_name
	return ""


func can_interact_with(_actor: Node, _id: StringName) -> bool:
	return state != PassengerState.DEPARTED


func on_interact(_actor: Node, _id: StringName, _action: StringName) -> bool:
	if state == PassengerState.WAITING:
		return board_minibus(GameManager.active_vehicle)
	elif state == PassengerState.BOARDED:
		dropoff("Высажен экипажем")
		return true
	return false


func board_minibus(vehicle: Node) -> bool:
	if state != PassengerState.WAITING or not is_instance_valid(vehicle) or not (vehicle is Node3D):
		return false

	# Find unused visual bench slot among currently boarded passengers
	var used_slots: Array[int] = []
	for p: Node in get_tree().get_nodes_in_group("passengers"):
		if p != self and p.get_script() == get_script() and int(p.get("state")) == PassengerState.BOARDED:
			used_slots.append(int(p.get("_seat_slot_index")))

	var chosen: int = -1
	for i: int in range(CABIN_BENCH_OFFSETS.size()):
		if not used_slots.has(i):
			chosen = i
			break
	if chosen < 0:
		EventBus.notification_posted.emit("САЛОН ПЕРЕПОЛНЕН", "Нет свободных мест для %s." % data.display_name, "warning", "МЕСТ НЕТ")
		return false

	_seat_slot_index = chosen
	boarded_vehicle = vehicle
	boarded_distance_m = GameManager.distance_meters
	state = PassengerState.BOARDED
	_tick_timer = data.tick_interval_sec * 0.65

	# Reparent under minibus so passenger rides cleanly inside cabin
	var parent_old: Node = get_parent()
	if parent_old != null:
		parent_old.remove_child(self)
	vehicle.add_child(self)
	position = CABIN_BENCH_OFFSETS[_seat_slot_index]
	rotation_degrees = Vector3(0.0, 90.0 if _seat_slot_index % 2 == 0 else -90.0, 0.0)
	if _body_root != null:
		_body_root.scale = Vector3(0.82, 0.72, 0.82)
	if _name_label != null:
		_name_label.visible = false

	EventBus.sfx_requested.emit(&"door_slide", global_position)
	EventBus.sfx_requested.emit(&"chime", global_position)
	EventBus.passenger_boarded.emit(data.id, data.display_name)
	EventBus.notification_posted.emit(
		"НОВЫЙ ПАССАЖИР: %s" % data.display_name.to_upper(),
		"«%s»" % data.boarding_line if not data.boarding_line.is_empty() else "...",
		"info",
		"ПОСАДКА"
	)
	return true


func dropoff(reason: String = "Доставлен до остановки") -> void:
	if state != PassengerState.BOARDED:
		return
	state = PassengerState.DEPARTED

	var traveled: float = maxf(0.0, GameManager.distance_meters - boarded_distance_m)
	var completed_trip: bool = traveled >= data.desired_ride_distance_m * 0.85

	if completed_trip and NetworkManager.is_server_authority():
		if data.reward_rubles > 0:
			GameManager.add_rubles(data.reward_rubles)
		if data.reward_item_id != &"":
			var roots: Array[Node] = get_tree().get_nodes_in_group("world_root")
			if not roots.is_empty() and is_instance_valid(boarded_vehicle) and boarded_vehicle is Node3D:
				roots[0].call("spawn_item_authoritative", data.reward_item_id, (boarded_vehicle as Node3D).global_position + Vector3(2.2, 1.0, 0.0), "")
		EventBus.sfx_requested.emit(&"chime", global_position)
		EventBus.notification_posted.emit(
			"%s ВЫШЕЛ(ЛА)" % data.display_name.to_upper(),
			"%s (+%d ₽)" % [data.dropoff_line, data.reward_rubles],
			"info",
			"ОПЛАЧЕНО"
		)
	else:
		EventBus.notification_posted.emit(
			"%s ВЫШЕЛ(ЛА)" % data.display_name.to_upper(),
			reason,
			"info",
			"ВЫСАДКА"
		)

	EventBus.passenger_departed.emit(data.id, data.display_name, reason)
	queue_free()


func _process(delta: float) -> void:
	_bob_time += delta
	if _body_root != null:
		if state == PassengerState.WAITING:
			_body_root.position.y = sin(_bob_time * 2.2) * 0.028
			_body_root.rotation.z = sin(_bob_time * 1.1) * 0.035
		elif state == PassengerState.BOARDED:
			var speed_factor: float = 0.0
			if is_instance_valid(boarded_vehicle) and boarded_vehicle.has_method("get_telemetry"):
				speed_factor = clampf(absf(float((boarded_vehicle.call("get_telemetry") as Dictionary).get("speed_kmh", 0.0))) / 55.0, 0.0, 1.0)
			_body_root.position.y = sin(_bob_time * (2.6 + speed_factor * 4.5)) * (0.01 + speed_factor * 0.025)
			_body_root.rotation.z = sin(_bob_time * 1.9) * (0.02 + speed_factor * 0.045)

	if state != PassengerState.BOARDED:
		return
	if not is_instance_valid(boarded_vehicle):
		return
	if not NetworkManager.is_server_authority():
		return

	# Check destination completion
	var traveled: float = maxf(0.0, GameManager.distance_meters - boarded_distance_m)
	if traveled >= data.desired_ride_distance_m:
		var speed_kmh: float = 0.0
		if boarded_vehicle.has_method("get_telemetry"):
			speed_kmh = float((boarded_vehicle.call("get_telemetry") as Dictionary).get("speed_kmh", 0.0))
		if data.id == BehaviorsScript.ID_STRANGE or speed_kmh < 22.0 or traveled >= data.desired_ride_distance_m + 350.0:
			dropoff("Доехал(а) до нужного столба")
			return

	# Periodic behavior tick
	_tick_timer -= delta
	if _tick_timer <= 0.0:
		_tick_timer = maxf(6.0, data.tick_interval_sec)
		var outcome: Dictionary = BehaviorsScript.execute_periodic_tick(self, data, boarded_vehicle, _rng)
		if bool(outcome.get("vanish", false)):
			state = PassengerState.DEPARTED
			EventBus.passenger_departed.emit(data.id, data.display_name, "Исчез без следа")
			queue_free()
			return
		if bool(outcome.get("shift_seat", false)):
			_shift_to_another_seat()


func _shift_to_another_seat() -> void:
	var next_slot: int = (_seat_slot_index + 1) % CABIN_BENCH_OFFSETS.size()
	_seat_slot_index = next_slot
	position = CABIN_BENCH_OFFSETS[_seat_slot_index]
	rotation_degrees = Vector3(0.0, 90.0 if _seat_slot_index % 2 == 0 else -90.0, 0.0)
