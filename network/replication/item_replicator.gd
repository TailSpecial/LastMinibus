class_name ItemReplicator
extends Node
## A network ID is retired on pickup. Even a re-dropped item gets a fresh ID.

const Protocol = preload("res://network/protocol/net_protocol.gd")
const Spawner = preload("res://network/player_spawner.gd")
const Replication = preload("res://network/replication/player_replicator.gd")
const Player = preload("res://player/player.gd")
const Pickup = preload("res://items/item_instance.gd")
const Database = preload("res://items/item_database.gd")

var roster: Spawner
var avatars: Replication
var active: Dictionary[String, Pickup] = {}
var claimed: Dictionary[String, bool] = {}
var _root: Node
var _sequence: int = 0
var _elapsed: float = 0.0


func bind_world(world: Node) -> void:
	active.clear()
	claimed.clear()
	_root = world.get("items_root") as Node if world else null
	if _root and multiplayer.is_server():
		_reconcile()


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_root) or not multiplayer.is_server() or not multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		return
	_elapsed += delta
	if _elapsed >= Protocol.PERIOD:
		_elapsed = fmod(_elapsed, Protocol.PERIOD)
		_reconcile()


## Garage, POI, save restoration and local CarryController may change Items directly.
func _reconcile() -> void:
	for id: String in active.keys():
		var item: Pickup = active[id]
		if not is_instance_valid(item) or item.is_queued_for_deletion() or item.is_carried or item.owner_peer_id != 0:
			_retire(id)
			if is_instance_valid(item) and item.is_carried:
				# CarryController can put the same physical node back on the ground.
				item.net_id = _next_id()
	for node: Node in _root.get_children():
		var item: Pickup = node as Pickup
		if not item or item.is_queued_for_deletion() or item.owner_peer_id != 0 or item.is_carried or not item.item_data:
			continue
		if active.get(item.net_id) == item:
			continue
		if claimed.has(item.net_id) or active.has(item.net_id):
			item.queue_free()
			continue
		_publish(item, item.linear_velocity * item.mass)


func _next_id() -> String:
	_sequence += 1
	var id: String = "net_%d" % _sequence
	while active.has(id) or claimed.has(id):
		_sequence += 1
		id = "net_%d" % _sequence
	return id


func _publish(item: Pickup, impulse: Vector3) -> void:
	active[item.net_id] = item
	for peer: int in roster.ready_peers:
		_send_item(peer, item, impulse)


func _send_item(peer: int, item: Pickup, impulse: Vector3) -> void:
	_rpc_spawn_item.rpc_id(peer, Database.serialize_item(item.item_data), item.global_position, impulse, item.net_id)


func sync_initial(peer: int) -> void:
	if not _root:
		return
	_reconcile()
	for item: Pickup in active.values():
		_send_item(peer, item, item.linear_velocity * item.mass)


func _retire(id: String) -> void:
	active.erase(id)
	claimed[id] = true
	for peer: int in roster.ready_peers:
		_rpc_item_removed.rpc_id(peer, id)


@rpc("authority", "call_remote", "reliable")
func _rpc_item_removed(net_id: String) -> void:
	var item: Pickup = active.get(net_id)
	active.erase(net_id)
	claimed[net_id] = true
	if is_instance_valid(item):
		item.set_carried(true, 0)
		item.queue_free()


func request_pickup_item(net_id: String, to_inventory: bool = false) -> void:
	if multiplayer.is_server():
		_pickup(1, net_id, to_inventory)
	elif roster.client_ready:
		_rpc_pickup.rpc_id(1, net_id, to_inventory)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_pickup(net_id: String, to_inventory: bool) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if roster.accept(sender):
		_pickup(sender, net_id, to_inventory)


func _pickup(sender: int, id: String, store: bool) -> void:
	var player: Player = roster.get_player(sender)
	if not player or not _root or id.is_empty() or id.length() > 160 or claimed.has(id):
		return
	if not active.has(id):
		_reconcile()
	if claimed.has(id):
		return
	var item: Pickup = active.get(id)
	if not is_instance_valid(item) or item.is_queued_for_deletion() or item.owner_peer_id != 0 or item.is_carried:
		return
	if not Protocol.is_within_interact_range(player, item.global_position) or not player.inventory.is_item_allowed_now(item.item_data):
		return
	# Reserve before any inventory callbacks, and roll back if storage is full.
	claimed[id] = true
	if store:
		if not player.receive_item(item.item_data):
			claimed.erase(id)
			return
	else:
		if player.carry_controller.held_item and not player.carry_controller.store_in_inventory():
			claimed.erase(id)
			return
		player.carry_controller.restore_held_item(item.item_data)
	var chunks: Node = roster.world.get("chunk_manager") as Node
	if chunks and chunks.has_method("mark_item_looted"):
		var index: int = chunks.call("get_chunk_index_for_local_z", item.global_position.z)
		var fields: PackedStringArray = id.split("_")
		if fields.size() >= 3 and fields[0] in ["azs", "pvz", "gsk"] and fields[1].is_valid_int():
			index = fields[1].to_int()
		chunks.call("mark_item_looted", index, id)
	item.set_carried(true, sender)
	item.queue_free()
	_retire(id)
	avatars.sync_inventory(sender)


func request_drop_item(item_dict: Dictionary, pos: Vector3, impulse: Vector3 = Vector3.ZERO) -> void:
	if multiplayer.is_server():
		_drop(1, item_dict, pos, impulse)
	elif roster.client_ready:
		_rpc_drop.rpc_id(1, item_dict, pos, impulse)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_drop(item_dict: Dictionary, pos: Vector3, impulse: Vector3) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if roster.accept(sender):
		_drop(sender, item_dict, pos, impulse)


func _drop(sender: int, state: Dictionary, pos: Vector3, impulse: Vector3) -> void:
	var player: Player = roster.get_player(sender)
	if not player or not Protocol.is_within_interact_range(player, pos) or not Protocol.valid_vector(impulse):
		return
	var held: ItemData = player.carry_controller.held_item
	if not Protocol.matches_item(held, state):
		return
	var max_speed: float = 5.0 if held.is_heavy_carry else 10.0
	if _spawn(held, pos, impulse.limit_length(max_speed * maxf(held.mass, 0.1))):
		player.carry_controller.restore_held_item(null)
		avatars.sync_inventory(sender)


func drop_disconnected(player: Player) -> void:
	var point: Vector3 = player.global_position + Vector3.UP
	if roster.bus and (player.in_vehicle or not Protocol.valid_vector(point) or point.y < -20.0):
		point = roster.bus.to_global(Vector3(2.2, 1.0, 0.0))
	if _spawn(player.carry_controller.held_item, point, Vector3.ZERO):
		player.carry_controller.restore_held_item(null)


## Only the host creates new loot. A client spawn consumes its matching held item.
func request_spawn_world_item(item_id: StringName, pos: Vector3, net_id: String = "") -> void:
	if multiplayer.is_server():
		_spawn(Database.create_item(item_id), pos, Vector3.ZERO, net_id)
	else:
		request_drop_item({"id": String(item_id)}, pos)


func _spawn(data: ItemData, pos: Vector3, impulse: Vector3, id: String = "") -> bool:
	if not data or not is_instance_valid(_root) or not Protocol.valid_vector(pos) or not Protocol.valid_vector(impulse):
		return false
	if id.is_empty():
		id = _next_id()
	if active.has(id) or claimed.has(id):
		return false
	var item: Pickup = Database.spawn_world_item(_root, data.id, pos, id) as Pickup
	if not item:
		return false
	item.item_data = data
	if not impulse.is_zero_approx():
		item.apply_throw_impulse(impulse)
	_publish(item, impulse)
	return true


@rpc("authority", "call_remote", "reliable")
func _rpc_spawn_item(item_dict: Dictionary, pos: Vector3, impulse: Vector3, net_id: String) -> void:
	_spawn(Database.deserialize_item(item_dict), pos, impulse, net_id)
