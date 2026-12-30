class_name VehicleReplicator
extends Node

const Protocol = preload("res://network/protocol/net_protocol.gd")
const Spawner = preload("res://network/player_spawner.gd")
const Replication = preload("res://network/replication/player_replicator.gd")
const Player = preload("res://player/player.gd")
const Bus = preload("res://vehicle/minibus.gd")
const Database = preload("res://items/item_database.gd")

enum Action { ENTER, EXIT, REPAIR, REFUEL, START, STOP, LIGHTS, HOOD, SIDE_DOOR, INSTALL, REMOVE,
	GEAR_SHIFT, GEAR_MODE, HORN }

var roster: Spawner
var avatars: Replication
var _bus: Bus
var _elapsed: float = 0.0
var _revision: int = 0
var _last_state: Array = []
var _dirty: bool = false
var _parts_dirty: bool = false
var _last_input: int = 0
var _last_fuel: float = 0.0


func bind_world(bus: Bus) -> void:
	_bus = bus
	_last_state.clear()
	_revision = 0
	_last_input = 0
	_last_fuel = 0.0
	_dirty = true
	_parts_dirty = true
	if _bus and not multiplayer.is_server():
		_bus.freeze = true


func mark_dirty(parts_changed: bool = false) -> void:
	_dirty = true
	_parts_dirty = _parts_dirty or parts_changed


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_bus) or not multiplayer.is_server():
		return
	if _last_input > 0 and Time.get_ticks_msec() - _last_input > 600:
		if _bus.seats.get_driver_peer_id() > 1:
			_bus.set_driver_input(0.0, 0.0, 0.0, true)
		_last_input = 0
	if roster.ready_peers.is_empty():
		return
	_elapsed += delta
	if _elapsed < Protocol.PERIOD:
		return
	_elapsed = fmod(_elapsed, Protocol.PERIOD)
	var state: Dictionary = _bus.get_network_snapshot()
	if not Protocol.valid_vehicle(state):
		return
	var discrete: Array = [state.engine_running, state.headlights_on, state.hood_open, state.side_door_open,
			state.handbrake, state.occupied_seats, state.slots_summary,
			state.get("gear", 1), state.get("auto_transmission", true)]
	# Capture direct local refueling too, without making normal consumption reliable.
	if state.fuel > _last_fuel:
		mark_dirty()
	_last_fuel = state.fuel
	if _dirty or discrete != _last_state:
		_last_state = discrete
		_revision += 1
		var parts: Dictionary = _bus.parts.serialize() if _parts_dirty else {}
		for peer: int in roster.ready_peers:
			_send_full(peer, state, parts)
		_dirty = false
		_parts_dirty = false
	else:
		# Seat maps and part tables stay on the reliable stream.
		state.erase("occupied_seats")
		state.erase("slots_summary")
		for peer: int in roster.ready_peers:
			_rpc_snapshot.rpc_id(peer, state, _revision)


func sync_initial(peer: int) -> void:
	if _bus:
		_send_full(peer, _bus.get_network_snapshot(), _bus.parts.serialize())


func _send_full(peer: int, state: Dictionary, parts: Dictionary) -> void:
	if not Protocol.valid_vehicle(state):
		return
	var positions: Dictionary = {}
	for id: int in roster.players:
		var avatar: Player = roster.get_player(id)
		if avatar:
			positions[id] = avatar.global_position
	_rpc_full_state.rpc_id(peer, state, parts, positions, _revision)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_snapshot(state: Dictionary, revision: int) -> void:
	if is_instance_valid(_bus) and revision == _revision and Protocol.valid_vehicle(state):
		_bus.apply_network_snapshot(state)


@rpc("authority", "call_remote", "reliable")
func _rpc_full_state(state: Dictionary, parts: Dictionary, positions: Dictionary, revision: int) -> void:
	if not is_instance_valid(_bus) or not Protocol.valid_vehicle(state):
		return
	_revision = revision
	if not parts.is_empty() and parts != _bus.parts.serialize():
		_bus.parts.deserialize(parts)
	_bus.apply_network_snapshot(state)
	for id: int in roster.players:
		var avatar: Player = roster.get_player(id)
		var seat: int = _bus.seats.get_seat_of_peer(id)
		if avatar and seat != avatar.current_seat_index:
			avatar.apply_network_snapshot({"seat_index": seat, "in_vehicle": seat >= 0,
					"pos": positions.get(id, avatar.global_position)})
			roster.events.vehicle_seat_changed.emit(id, seat)


func send_driver_input(throttle: float, brake: float, steer: float, handbrake: bool) -> void:
	if multiplayer.is_server():
		_drive(1, throttle, brake, steer, handbrake)
	elif roster.client_ready:
		_rpc_drive.rpc_id(1, throttle, brake, steer, handbrake)


@rpc("any_peer", "call_remote", "unreliable_ordered", 2)
func _rpc_drive(throttle: float, brake: float, steer: float, handbrake: bool) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if roster.accept(sender, &"drive", 90.0, 15.0):
		_drive(sender, throttle, brake, steer, handbrake)


func _drive(sender: int, throttle: float, brake: float, steer: float, handbrake: bool) -> void:
	if is_instance_valid(_bus) and _bus.seats.get_driver_peer_id() == sender:
		_last_input = Time.get_ticks_msec() if sender != 1 else 0
		_bus.set_driver_input(Protocol.axis(throttle), Protocol.axis(brake), Protocol.axis(steer, -1.0), handbrake)


## Typed arguments keep the request independent of client-supplied snapshot fields.
func request(action: Action, amount: float = 0.0, key: String = "", temporary: bool = false, item: Dictionary = {}) -> void:
	if multiplayer.is_server():
		_apply(1, action, amount, key, temporary, item)
	elif roster.client_ready:
		_rpc_action.rpc_id(1, action, amount, key, temporary, item)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_action(action: int, amount: float, key: String, temporary: bool, item: Dictionary) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if roster.accept(sender) and key.length() <= 32:
		_apply(sender, action, amount, key, temporary, item)


func _apply(sender: int, action: int, amount: float, key: String, temporary: bool, item: Dictionary) -> void:
	var player: Player = roster.get_player(sender)
	if not player or not is_instance_valid(_bus) or not is_finite(amount):
		return
	if not Protocol.is_within_interact_range(player, _bus.global_position, _bus):
		return
	var driver: bool = _bus.seats.get_driver_peer_id() == sender
	var held: ItemData = player.carry_controller.held_item
	match action:
		Action.ENTER:
			if amount < -1.0 or amount >= Contracts.SeatRole.size() or amount != floorf(amount):
				return
			if not player.enter_vehicle(_bus, int(amount)):
				return
		Action.EXIT:
			if _bus.seats.get_seat_of_peer(sender) < 0:
				return
			player.exit_vehicle()
			# Reset the remote interpolation target to the safe exit point.
			player.apply_network_snapshot({"pos": player.global_position, "seat_index": -1})
		Action.REPAIR:
			if amount <= 0.0 or key not in ["auto", "body", "engine"]:
				return
			var tool_id: StringName = Contracts.ITEM_BLUE_DUCT_TAPE if temporary else Contracts.ITEM_REPAIR_WRENCH
			var tool: ItemData = held if held and held.id == tool_id else player.inventory.get_item(player.inventory.find_item_index(tool_id))
			if not tool or _bus.repair_vehicle(minf(tool.repair_amount, amount), key, temporary) <= 0.0:
				return
			if temporary:
				if tool == held:
					player.carry_controller.restore_held_item(null)
				else:
					player.inventory.remove_item_by_id(tool_id)
				avatars.sync_inventory(sender)
		Action.REFUEL:
			if not held or held.id != Contracts.ITEM_FUEL_CAN or amount <= 0.0:
				return
			held.fuel_amount -= _bus.try_refuel(minf(amount, held.fuel_amount))
			avatars.sync_inventory(sender)
		Action.START, Action.STOP, Action.LIGHTS:
			if not driver:
				return
			if action == Action.START:
				var result: Dictionary = _bus.try_start_engine()
				if not result.ok:
					if sender == 1:
						_rpc_ignition_denied(result.reason)
					else:
						_rpc_ignition_denied.rpc_id(sender, result.reason)
					return
			elif action == Action.STOP:
				_bus.stop_engine()
			else:
				_bus.toggle_headlights()
		Action.GEAR_SHIFT:
			if not driver:
				return
			if amount > 0.0 and _bus.has_method("shift_gear_up"):
				_bus.call("shift_gear_up")
			elif amount < 0.0 and _bus.has_method("shift_gear_down"):
				_bus.call("shift_gear_down")
			else:
				return
		Action.GEAR_MODE:
			if not driver or not _bus.has_method("toggle_transmission_mode"):
				return
			var automatic: bool = _bus.call("toggle_transmission_mode")
			if sender == 1:
				player.notify_gear_mode(automatic)
			else:
				_rpc_gear_mode.rpc_id(sender, automatic)
		Action.HORN:
			if not driver or not _bus.has_method("honk_horn"):
				return
			if bool(_bus.call("honk_horn")):
				for peer: int in roster.ready_peers:
					_rpc_horn.rpc_id(peer, _bus.global_position)
			return
		Action.HOOD:
			_bus.hood_open = not _bus.hood_open
		Action.SIDE_DOOR:
			_bus.side_door_open = not _bus.side_door_open
		Action.INSTALL:
			if not Protocol.matches_item(held, item) or not held.part_data or held.repair_amount > 0.0:
				return
			if key != "" and StringName(key) not in Contracts.ALL_VEHICLE_SLOTS:
				return
			if not player.carry_controller.use_held_item(_bus, StringName(key)):
				return
			avatars.sync_inventory(sender)
		Action.REMOVE:
			var slot: StringName = StringName(key)
			if slot not in Contracts.ALL_VEHICLE_SLOTS:
				return
			var part: VehiclePartData = _bus.get_installed_part(slot)
			if not part:
				return
			var removed: ItemData = Database.create_item(part.id)
			if removed == null or (held and not player.carry_controller.store_in_inventory()):
				return
			removed.part_data = _bus.remove_part(slot)
			player.carry_controller.restore_held_item(removed)
			avatars.sync_inventory(sender)
		_:
			return
	mark_dirty(action == Action.INSTALL or action == Action.REMOVE)


@rpc("authority", "call_remote", "reliable")
func _rpc_horn(pos: Vector3) -> void:
	roster.events.sfx_requested.emit(&"bus_horn", pos)


@rpc("authority", "call_remote", "reliable")
func _rpc_gear_mode(automatic: bool) -> void:
	var player: Player = roster.get_player(multiplayer.get_unique_id())
	if player:
		player.notify_gear_mode(automatic)


@rpc("authority", "call_remote", "reliable")
func _rpc_ignition_denied(reason: String) -> void:
	roster.events.notification_posted.emit("Зажигание", reason, "warning", "ОТКАЗ")
