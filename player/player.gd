class_name PlayerController
extends CharacterBody3D

const Run = preload("res://core/game_manager.gd")
const Inventory = preload("res://core/inventory/inventory_component.gd")
const Carry = preload("res://player/carry_controller.gd")
const Interaction = preload("res://player/interaction_controller.gd")
const View = preload("res://player/player_camera.gd")
const Database = preload("res://items/item_database.gd")
const Context = Contracts.InputContext
const ON_FOOT_MASK: int = Contracts.LAYER_WORLD | Contracts.LAYER_VEHICLE | Contracts.LAYER_ENEMY
const WALK_SPEED: float = 4.6
const SPRINT_SPEED: float = 7.4
const JUMP_SPEED: float = 5.2
const STANDING_HEIGHT: float = 1.8
const CROUCH_HEIGHT: float = 1.14
const SEAT_KEYS: Array[StringName] = [&"seat_1", &"seat_2", &"seat_3", &"seat_4"]

var peer_id: int = 1
var is_local_player: bool = false
var health: float = 100.0
var max_health: float = 100.0
var stamina: float = 100.0
var max_stamina: float = 100.0
var in_vehicle: bool = false
var current_vehicle: Node3D
var current_seat_index: int = -1
var cabin_free_walk: bool = false
var cabin_local_pos: Vector3 = Vector3.ZERO
var input_context: Contracts.InputContext = Context.UI
var _spawn_position: Vector3
var _last_seat: int = 1
var _yaw: float = 0.0
var _exhausted: bool = false
var _remote_position: Vector3
var _remote_yaw: float = 0.0
var _has_snapshot: bool = false
var _configured: bool = false
var _ui_panel: StringName = &""
var _stand_probe := CapsuleShape3D.new()
var _step_dist: float = 0.0
var _last_speed_kmh: float = 0.0

@onready var _game: Run = get_node("/root/GameManager")
@onready var _network: Node = get_node("/root/NetworkManager")
@onready var camera: View = $Camera3D
@onready var inventory: Inventory = $Inventory
@onready var carry_controller: Carry = $CarryController
@onready var interaction: Interaction = $Camera3D/InteractionController
@onready var _collider: CollisionShape3D = $CollisionShape3D
@onready var _capsule: CapsuleShape3D = _collider.shape as CapsuleShape3D
@onready var _body: Node3D = $Body
@onready var _label: Label3D = $Body/NameLabel


func _ready() -> void:
	process_priority = 10
	collision_layer = Contracts.LAYER_PLAYER
	collision_mask = ON_FOOT_MASK
	_stand_probe.radius = _capsule.radius
	_stand_probe.height = STANDING_HEIGHT - 0.02
	_spawn_position = global_position
	_yaw = rotation.y
	add_to_group("players")
	_build_body()
	_game.events.game_state_changed.connect(_state_changed)
	if _configured:
		_configure()


func setup_player(p_peer_id: int, is_local: bool) -> void:
	peer_id = p_peer_id
	is_local_player = is_local
	_configured = true
	if is_node_ready():
		_configure()


func _configure() -> void:
	inventory.owner_peer_id = peer_id
	_body.visible = not is_local_player
	interaction.enabled = is_local_player
	camera.current = is_local_player
	var lobby: Dictionary = _network.get("lobby_players")
	var profile: Dictionary = lobby.get(peer_id, {})
	_label.text = str(profile.get("name", "Пассажир %d" % peer_id))
	if is_local_player:
		_spawn_position = global_position
		_yaw = rotation.y
		if _game.local_player != self:
			_game.register_local_player(self)
		_refresh_context()
		_stats_changed()


func get_inventory() -> Node:
	return inventory


func get_carry_controller() -> Node:
	return carry_controller


func receive_item(item_data: ItemData) -> bool:
	return inventory.add_item(item_data)


func _state_changed(_old: Contracts.GameState, state: Contracts.GameState) -> void:
	if state == Contracts.GameState.PLAYING:
		_ui_panel = &""
	_refresh_context()


func _refresh_context() -> void:
	var next: Contracts.InputContext = Context.ON_FOOT
	if _game.current_state != Contracts.GameState.PLAYING or _ui_panel != &"":
		next = Context.UI
	elif cabin_free_walk:
		next = Context.CABIN_WALK
	elif in_vehicle:
		next = Context.DRIVING if _driving() else Context.PASSENGER_SEAT
	var changed: bool = input_context != next
	input_context = next
	if is_local_player:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if next == Context.UI else Input.MOUSE_MODE_CAPTURED
		if changed:
			_game.events.input_context_changed.emit(next)
			if next == Context.UI:
				interaction.update_target(null, false)
				if _driving():
					current_vehicle.call("set_driver_input", 0.0, 0.0, 0.0, true)


func _unhandled_input(event: InputEvent) -> void:
	if not is_local_player or not _configured:
		return
	if _game.current_state not in [Contracts.GameState.PLAYING, Contracts.GameState.PAUSED]:
		return
	if event.is_action_pressed("menu_pause") and _ui_panel in [&"map", &"inventory"]:
		if _ui_panel == &"inventory":
			_game.events.inventory_toggle_requested.emit()
		else:
			_game.events.map_toggle_requested.emit()
		_ui_panel = &""
		_refresh_context()
		get_viewport().set_input_as_handled()
		return
	var was_paused: bool = _game.current_state == Contracts.GameState.PAUSED
	if interaction.handle_menu(event):
		var panel: StringName = &"pause"
		if event.is_action_pressed("inventory_toggle"):
			panel = &"inventory"
		elif event.is_action_pressed("map_toggle"):
			panel = &"map"
		_ui_panel = &"" if _ui_panel == panel or was_paused else panel
		_refresh_context()
		get_viewport().set_input_as_handled()
		return
	if input_context == Context.UI:
		return
	if event is InputEventMouseMotion:
		_yaw = wrapf(_yaw + camera.look((event as InputEventMouseMotion).screen_relative), -PI, PI)
		if in_vehicle:
			_follow_vehicle()
		else:
			rotation.y = _yaw
		return
	if not event.is_pressed() or event.is_echo():
		return
	interaction.update_target(current_vehicle, true)
	if in_vehicle and _handle_vehicle_key(event):
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("flashlight"):
		camera.toggle_flashlight()
	elif interaction.handle_action(event):
		get_viewport().set_input_as_handled()


func _handle_vehicle_key(event: InputEvent) -> bool:
	if event.is_action_pressed("vehicle_exit"):
		exit_vehicle()
	elif event.is_action_pressed("vehicle_switch_seat"):
		switch_seat()
	elif _driving() and event.is_action_pressed("vehicle_horn"):
		if not bool(_network.call("is_server_authority")):
			_network.call("request_vehicle_horn")
		elif current_vehicle.has_method("honk_horn"):
			current_vehicle.call("honk_horn")
	elif _driving() and (event.is_action_pressed("vehicle_gear_up") or event.is_action_pressed("vehicle_gear_down")):
		var up: bool = event.is_action_pressed("vehicle_gear_up")
		camera.add_shake(0.18)
		if not bool(_network.call("is_server_authority")):
			_network.call("request_vehicle_gear_shift", 1 if up else -1)
		elif up and current_vehicle.has_method("shift_gear_up"):
			current_vehicle.call("shift_gear_up")
		elif not up and current_vehicle.has_method("shift_gear_down"):
			current_vehicle.call("shift_gear_down")
	elif _driving() and event.is_action_pressed("vehicle_gear_mode"):
		if not bool(_network.call("is_server_authority")):
			_network.call("request_vehicle_gear_mode")
		elif current_vehicle.has_method("toggle_transmission_mode"):
			notify_gear_mode(bool(current_vehicle.call("toggle_transmission_mode")))
	elif _driving() and event.is_action_pressed("vehicle_ignition"):
		var telemetry: Dictionary = current_vehicle.call("get_telemetry")
		var want_start: bool = not bool(telemetry.get("engine_running", false))
		if not bool(_network.call("is_server_authority")):
			_network.call("request_vehicle_ignition", want_start)
		elif not want_start:
			current_vehicle.call("stop_engine")
		else:
			var result: Dictionary = current_vehicle.call("try_start_engine")
			if not bool(result.get("ok", false)):
				_game.events.notification_posted.emit("Зажигание", str(result.get("reason", "")), "warning", "ОТКАЗ")
	elif _driving() and (event.is_action_pressed("vehicle_headlights") or event.is_action_pressed("flashlight")):
		if not bool(_network.call("is_server_authority")):
			_network.call("request_vehicle_headlights")
		else:
			current_vehicle.call("toggle_headlights")
	else:
		for index: int in SEAT_KEYS.size():
			if event.is_action_pressed(SEAT_KEYS[index]):
				switch_seat(index)
				return true
		return false
	return true


func notify_gear_mode(automatic: bool) -> void:
	var message: String = "Автоматическая (АКПП)" if automatic else "Механическая (МКПП): Shift / Ctrl"
	_game.events.notification_posted.emit("КПП", message, "info", "АВТО" if automatic else "МЕХ")


func _physics_process(delta: float) -> void:
	if not _configured:
		return
	if is_local_player and _ui_panel != &"" and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		# A panel may be closed via its own button instead of a key.
		_ui_panel = &""
		_refresh_context()
	if in_vehicle and not is_instance_valid(current_vehicle):
		_leave_cabin(global_position)
	if not is_local_player:
		_interpolate_remote(delta)
		return
	var active: bool = input_context != Context.UI
	if in_vehicle:
		if active and _driving():
			var th: float = Input.get_action_strength("vehicle_throttle")
			var br: float = Input.get_action_strength("vehicle_brake")
			var st: float = Input.get_axis("vehicle_steer_left", "vehicle_steer_right")
			var hb: bool = Input.is_action_pressed("vehicle_handbrake")
			if bool(_network.call("is_server_authority")):
				current_vehicle.call("set_driver_input", th, br, st, hb)
			else:
				_network.call("send_driver_input", th, br, st, hb)
		if active and cabin_free_walk:
			var move_vec: Vector3 = _move_input()
			var step: Vector3 = Basis(Vector3.UP, _yaw) * move_vec * delta * 2.2
			cabin_local_pos = _clamp_to_aisle(cabin_local_pos + step)
			_tick_footsteps(step.length(), 1.1, &"footstep_metal")
		_follow_vehicle()
		var speed_kmh: float = 0.0
		var steer: float = 0.0
		if is_instance_valid(current_vehicle) and current_vehicle.has_method("get_telemetry"):
			var tel: Dictionary = current_vehicle.call("get_telemetry")
			speed_kmh = absf(float(tel.get("speed_kmh", 0.0)))
			if _last_speed_kmh - speed_kmh > 14.0:
				camera.add_shake(clampf((_last_speed_kmh - speed_kmh) / 30.0, 0.2, 0.75))
			_last_speed_kmh = speed_kmh
		if active and _driving():
			steer = Input.get_axis("vehicle_steer_left", "vehicle_steer_right")
		if cabin_free_walk:
			camera.update_view(delta, _seat_height(), 0.0, false)
		else:
			camera.update_driving_view(delta, _seat_height(), speed_kmh, steer)
		_update_stamina(delta, false)
	elif _game.current_state == Contracts.GameState.PLAYING:
		_move_on_foot(delta, active)
	interaction.update_target(current_vehicle, active)


func _process(_delta: float) -> void:
	# Client interpolation can move the bus between physics ticks.
	if in_vehicle and is_instance_valid(current_vehicle):
		_follow_vehicle()


func _move_input() -> Vector3:
	var axes: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	return Vector3(axes.x, 0.0, axes.y)


func _move_on_foot(delta: float, active: bool) -> void:
	var direction: Vector3 = global_basis * _move_input() if active else Vector3.ZERO
	var low: bool = active and Input.is_action_pressed("crouch")
	if not low and _capsule.height < STANDING_HEIGHT:
		low = not _can_stand()
	var target: float = CROUCH_HEIGHT if low else STANDING_HEIGHT
	_set_height(move_toward(_capsule.height, target, delta * 4.8))
	var sprint: bool = active and not low and not _exhausted and stamina > 0.0 and is_on_floor() \
			and not direction.is_zero_approx() and Input.is_action_pressed("sprint")
	_update_stamina(delta, sprint)
	var speed: float = SPRINT_SPEED if sprint else WALK_SPEED
	if low:
		speed = 2.25
	velocity.x = direction.x * speed
	velocity.z = direction.z * speed
	if not is_on_floor():
		velocity += get_gravity() * delta
	elif active and not low and Input.is_action_just_pressed("jump"):
		velocity.y = JUMP_SPEED
	move_and_slide()
	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and horiz_speed > 0.35:
		_tick_footsteps(horiz_speed * delta, 1.35 if low else (1.55 if sprint else 1.75), &"footstep")
	camera.update_view(delta, _capsule.height - 0.16, direction.length() * speed, is_on_floor())
	if global_position.y < -35.0:
		_respawn()


func _tick_footsteps(dist: float, stride: float, sfx_id: StringName) -> void:
	_step_dist += dist
	if _step_dist >= stride:
		_step_dist = fmod(_step_dist, stride)
		_game.events.sfx_requested.emit(sfx_id, global_position)


func _can_stand() -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _stand_probe
	query.transform = Transform3D(Basis.IDENTITY, global_position + Vector3.UP * 0.91)
	query.collision_mask = ON_FOOT_MASK
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func _set_height(height: float) -> void:
	if not is_equal_approx(_capsule.height, height):
		_capsule.height = height
		_collider.position.y = height * 0.5
		_body.scale.y = height / STANDING_HEIGHT


func _update_stamina(delta: float, sprint: bool) -> void:
	var old: float = stamina
	stamina = clampf(stamina + (-18.0 if sprint else 12.0) * delta, 0.0, max_stamina)
	if stamina <= 0.0 or stamina >= 18.0:
		_exhausted = stamina <= 0.0
	if not is_equal_approx(old, stamina):
		_stats_changed()


func _driving() -> bool:
	return in_vehicle and not cabin_free_walk and is_instance_valid(current_vehicle) \
			and int(current_vehicle.call("get_seat_role", current_seat_index)) == Contracts.SeatRole.DRIVER


func enter_vehicle(vehicle: Node, seat_index: int) -> bool:
	if not vehicle is Node3D or not vehicle.has_method("request_enter_seat") or (in_vehicle and current_vehicle != vehicle):
		return false
	if is_local_player and not bool(_network.call("is_server_authority")):
		_network.call("request_enter_seat", seat_index)
		return true
	var seat: int = int(vehicle.call("request_enter_seat", peer_id, seat_index))
	if seat < 0:
		return false
	_take_seat(vehicle as Node3D, seat)
	return true


func _take_seat(bus: Node3D, seat: int) -> void:
	if in_vehicle and not cabin_free_walk:
		_last_seat = current_seat_index
	var boarding: bool = not in_vehicle
	current_vehicle = bus
	current_seat_index = seat
	in_vehicle = true
	cabin_free_walk = int(bus.call("get_seat_role", seat)) == Contracts.SeatRole.CABIN_WORK
	velocity = Vector3.ZERO
	_yaw = 0.0
	collision_mask = ON_FOOT_MASK & ~Contracts.LAYER_VEHICLE
	if boarding and bus is PhysicsBody3D:
		interaction.add_exception(bus as CollisionObject3D)
		add_collision_exception_with(bus)
	if cabin_free_walk:
		var anchor: Transform3D = bus.call("get_seat_global_transform", seat)
		cabin_local_pos = _clamp_to_aisle(bus.to_local(anchor.origin))
	camera.pitch = 0.0
	_set_height(_seat_height() + 0.14)
	camera.snap_height(_seat_height())
	_follow_vehicle()
	_refresh_context()
	reset_physics_interpolation()


func _seat_height() -> float:
	return 1.47 if cabin_free_walk else 1.16


func _clamp_to_aisle(point: Vector3) -> Vector3:
	var bounds: AABB = current_vehicle.call("get_cabin_bounds")
	point.y = bounds.position.y
	return point.clamp(bounds.position, bounds.end)


func _follow_vehicle() -> void:
	var anchor: Transform3D
	if cabin_free_walk:
		anchor = current_vehicle.global_transform.translated_local(cabin_local_pos)
	else:
		anchor = current_vehicle.call("get_seat_global_transform", current_seat_index)
	global_transform = anchor.rotated_local(Vector3.UP, _yaw)


func switch_seat(target_index: int = -1) -> void:
	if not in_vehicle:
		return
	if is_local_player and not bool(_network.call("is_server_authority")):
		var chosen: int = target_index if target_index >= 0 else (current_seat_index + 1) % Contracts.SeatRole.size()
		_network.call("request_enter_seat", chosen)
		return
	if target_index >= 0:
		enter_vehicle(current_vehicle, target_index)
		return
	for offset: int in range(1, Contracts.SeatRole.size()):
		var seat: int = (current_seat_index + offset) % Contracts.SeatRole.size()
		if enter_vehicle(current_vehicle, seat):
			return


func toggle_cabin_walk() -> void:
	if not in_vehicle:
		return
	if cabin_free_walk:
		if not enter_vehicle(current_vehicle, _last_seat):
			switch_seat()
	else:
		switch_seat(Contracts.SeatRole.CABIN_WORK)


func exit_vehicle() -> void:
	if not in_vehicle:
		return
	if is_local_player and not bool(_network.call("is_server_authority")):
		_network.call("request_exit_seat")
		return
	var point: Vector3 = current_vehicle.call("request_exit_seat", peer_id) if is_instance_valid(current_vehicle) else _spawn_position
	_leave_cabin(point)


func _leave_cabin(point: Vector3) -> void:
	if is_instance_valid(current_vehicle) and current_vehicle is PhysicsBody3D:
		interaction.remove_exception(current_vehicle as CollisionObject3D)
		remove_collision_exception_with(current_vehicle)
	_yaw = global_rotation.y
	current_vehicle = null
	current_seat_index = -1
	cabin_free_walk = false
	in_vehicle = false
	collision_mask = ON_FOOT_MASK
	velocity = Vector3.ZERO
	global_transform = Transform3D(Basis(Vector3.UP, _yaw), point)
	_set_height(STANDING_HEIGHT)
	camera.snap_height(STANDING_HEIGHT - 0.16)
	_refresh_context()
	reset_physics_interpolation()


func apply_damage(amount: float, source: String) -> void:
	if amount <= 0.0 or not is_finite(amount):
		return
	health = maxf(0.0, health - amount)
	_stats_changed()
	if health <= 0.0:
		if is_local_player:
			_game.events.notification_posted.emit("Снова в пути", source, "warning", "СКОРАЯ")
		_respawn()


func _respawn() -> void:
	var point: Vector3 = _spawn_position
	if in_vehicle:
		exit_vehicle()
		point = global_position
	elif _game.active_vehicle is Node3D:
		point = (_game.active_vehicle as Node3D).to_global(Vector3(2.4, 0.75, 0.0))
	global_position = point if point.is_finite() and point.y > -20.0 else _spawn_position
	velocity = Vector3.ZERO
	heal(max_health, max_stamina)
	reset_physics_interpolation()


func heal(hp: float, stam: float = 0.0) -> void:
	health = clampf(health + maxf(0.0, hp), 0.0, max_health)
	stamina = clampf(stamina + maxf(0.0, stam), 0.0, max_stamina)
	_stats_changed()


func _stats_changed() -> void:
	_game.events.player_stats_changed.emit(peer_id, health, max_health, stamina, max_stamina)


func get_network_snapshot() -> Dictionary:
	return {
		"peer_id": peer_id, "pos": global_position, "yaw": _yaw, "pitch": camera.pitch,
		"in_vehicle": in_vehicle, "seat_index": current_seat_index, "cabin_free_walk": cabin_free_walk,
		"cabin_local_pos": cabin_local_pos, "height": _capsule.height, "flashlight": camera.flashlight.visible,
		"health": health, "stamina": stamina, "held_item": Database.serialize_item(carry_controller.held_item),
	}


func apply_network_snapshot(snapshot: Dictionary) -> void:
	var seat: int = int(snapshot.get("seat_index", current_seat_index))
	var aboard: bool = bool(snapshot.get("in_vehicle", seat >= 0)) and seat >= 0 and seat < Contracts.SeatRole.size()
	var pos: Vector3 = _vector(snapshot.get("pos"), global_position)
	if aboard and _game.active_vehicle is Node3D:
		if current_seat_index != seat or current_vehicle != _game.active_vehicle:
			_take_seat(_game.active_vehicle as Node3D, seat)
		if cabin_free_walk:
			cabin_local_pos = _clamp_to_aisle(_vector(snapshot.get("cabin_local_pos"), cabin_local_pos))
	elif in_vehicle:
		_leave_cabin(pos)
	if not is_local_player:
		_remote_position = pos
		_remote_yaw = float(snapshot.get("yaw", _yaw))
		if in_vehicle or not _has_snapshot:
			_yaw = _remote_yaw
		if not in_vehicle and not _has_snapshot:
			global_position = pos
			rotation.y = _yaw
		_has_snapshot = true
		camera.pitch = float(snapshot.get("pitch", camera.pitch))
		camera.flashlight.visible = bool(snapshot.get("flashlight", false))
		if not in_vehicle:
			_set_height(clampf(float(snapshot.get("height", STANDING_HEIGHT)), CROUCH_HEIGHT, STANDING_HEIGHT))
	if in_vehicle:
		_follow_vehicle()
	_restore_stats(snapshot)
	if snapshot.has("held_item") and snapshot.held_item != Database.serialize_item(carry_controller.held_item):
		carry_controller.restore_held_item(Database.deserialize_item(snapshot.held_item))
	if snapshot.get("inventory") is Array and inventory.serialize() != snapshot.inventory:
		inventory.deserialize(snapshot.inventory)


func _interpolate_remote(delta: float) -> void:
	if in_vehicle:
		_follow_vehicle()
	elif _has_snapshot:
		var blend: float = 1.0 - exp(-18.0 * delta)
		global_position = global_position.lerp(_remote_position, blend)
		_yaw = lerp_angle(_yaw, _remote_yaw, blend)
		rotation.y = _yaw


func serialize_state() -> Dictionary:
	var state: Dictionary = get_network_snapshot()
	state["pos"] = [global_position.x, global_position.y, global_position.z]
	state["cabin_local_pos"] = [cabin_local_pos.x, cabin_local_pos.y, cabin_local_pos.z]
	state["inventory"] = inventory.serialize()
	return state


func deserialize_state(data: Dictionary) -> void:
	var pos: Vector3 = _vector(data.get("pos", data.get("position")), _spawn_position)
	var seat: int = int(data.get("seat_index", -1))
	if in_vehicle:
		exit_vehicle()
	var aboard: bool = bool(data.get("in_vehicle", false)) and seat >= 0 and seat < Contracts.SeatRole.size()
	if aboard and is_instance_valid(_game.active_vehicle) and enter_vehicle(_game.active_vehicle, seat):
		if cabin_free_walk:
			cabin_local_pos = _clamp_to_aisle(_vector(data.get("cabin_local_pos"), cabin_local_pos))
	else:
		global_position = pos
	velocity = Vector3.ZERO
	_yaw = float(data.get("yaw", 0.0))
	if in_vehicle:
		_follow_vehicle()
	else:
		rotation.y = _yaw
	camera.pitch = float(data.get("pitch", 0.0))
	camera.flashlight.visible = bool(data.get("flashlight", false))
	inventory.deserialize(data.get("inventory", []))
	carry_controller.restore_held_item(Database.deserialize_item(data.get("held_item")))
	_restore_stats(data)
	reset_physics_interpolation()


func _restore_stats(data: Dictionary) -> void:
	var old_hp: float = health
	var old_stamina: float = stamina
	health = clampf(float(data.get("health", health)), 0.0, max_health)
	stamina = clampf(float(data.get("stamina", stamina)), 0.0, max_stamina)
	if old_hp != health or old_stamina != stamina:
		_stats_changed()


func _vector(value: Variant, fallback: Vector3) -> Vector3:
	if value is Vector3 and value.is_finite():
		return value
	if value is Array and value.size() == 3:
		var vector := Vector3(float(value[0]), float(value[1]), float(value[2]))
		if vector.is_finite():
			return vector
	return fallback


func _build_body() -> void:
	var jacket := Color("236676")
	var trim := Color("ffbf4a")
	var navy := Color("203349")
	var face := Color("c98861")
	_block(Vector3(0.44, 0.56, 0.28), Vector3(0, 1.136, 0), jacket)
	_block(Vector3(0.464, 0.068, 0.304), Vector3(0, 1.22, 0), trim)
	_block(Vector3(0.032, 0.50, 0.02), Vector3(0, 1.14, -0.156), navy)
	_block(Vector3(0.30, 0.11, 0.30), Vector3(0, 1.47, 0), navy)
	_block(Vector3(0.25, 0.27, 0.25), Vector3(0, 1.66, -0.02), face)
	_block(Vector3(0.29, 0.12, 0.28), Vector3(0, 1.795, -0.02), trim)
	_block(Vector3(0.27, 0.036, 0.14), Vector3(0, 1.74, -0.22), navy)
	for side: int in [-1, 1]:
		_block(Vector3(0.028, 0.028, 0.02), Vector3(0.058 * side, 1.67, -0.158), navy)
		_block(Vector3(0.165, 0.72, 0.20), Vector3(0.116 * side, 0.51, 0), navy)
		_block(Vector3(0.185, 0.15, 0.30), Vector3(0.116 * side, 0.075, -0.045), Color("362f31"))
		_block(Vector3(0.13, 0.44, 0.18), Vector3(0.305 * side, 1.186, -0.02), jacket)
		_block(Vector3(0.154, 0.056, 0.204), Vector3(0.305 * side, 1.074, -0.02), trim)
		_block(Vector3(0.11, 0.15, 0.14), Vector3(0.305 * side, 0.89, -0.03), navy)


func _block(size: Vector3, pos: Vector3, color: Color) -> void:
	var piece := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	box.material = material
	piece.mesh = box
	piece.position = pos
	_body.add_child(piece)
