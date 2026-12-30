extends Node
## Autoload. Keep RPC paths stable across world loads and late connections.
## Gameplay requests are asynchronous. Wait for the authoritative state before
## changing the local seat, consuming an item, or freeing a pickup.

const Events = preload("res://core/event_bus.gd")
const Settings = preload("res://core/game_settings.gd")
const Game = preload("res://core/game_manager.gd")
const Spawner = preload("res://network/player_spawner.gd")
const Vehicle = preload("res://network/replication/vehicle_replicator.gd")
const Avatars = preload("res://network/replication/player_replicator.gd")
const Items = preload("res://network/replication/item_replicator.gd")

var is_multiplayer_active: bool = false
var is_host: bool = true
var local_peer_id: int = 1
var lobby_players: Dictionary = {}
var server_port: int = Contracts.DEFAULT_PORT
var player_spawner: Spawner = Spawner.new()
var vehicle_replicator: Vehicle = Vehicle.new()
var player_replicator: Avatars = Avatars.new()
var item_replicator: Items = Items.new()

var _player_name: String = ""
var _progress_timer: float = 0.0
var _pending_world: Array[int] = []
var _checkpoint_name: String = ""
var _origin_z: float = 0.0
@onready var _events: Events = get_node("/root/EventBus")
@onready var _game: Game = get_node("/root/GameManager")
@onready var _settings: Settings = get_node("/root/GameSettings")


func _ready() -> void:
	player_spawner.name = "PlayerSpawner"
	vehicle_replicator.name = "VehicleReplicator"
	player_replicator.name = "PlayerReplicator"
	item_replicator.name = "ItemReplicator"
	player_replicator.roster = player_spawner
	vehicle_replicator.roster = player_spawner
	vehicle_replicator.avatars = player_replicator
	item_replicator.roster = player_spawner
	item_replicator.avatars = player_replicator
	player_spawner.dropping_item.connect(item_replicator.drop_disconnected)
	add_child(player_spawner)
	add_child(vehicle_replicator)
	add_child(player_replicator)
	add_child(item_replicator)

	multiplayer.peer_connected.connect(_peer_connected)
	multiplayer.peer_disconnected.connect(_peer_disconnected)
	multiplayer.connected_to_server.connect(_connected_to_server)
	multiplayer.connection_failed.connect(_connection_failed)
	multiplayer.server_disconnected.connect(_server_disconnected)
	get_tree().node_added.connect(_node_added)
	_events.active_effect_started.connect(_effect_started)
	_events.active_effect_ended.connect(_effect_ended)
	_events.checkpoint_reached.connect(_checkpoint)
	_events.rubles_changed.connect(_money_changed)
	_events.vehicle_part_changed.connect(func(_slot: StringName, _id: StringName) -> void: vehicle_replicator.mark_dirty(true))
	_events.vehicle_seat_changed.connect(func(_id: int, _seat: int) -> void: vehicle_replicator.mark_dirty())
	_events.vehicle_damaged.connect(func(_amount: float, _source: String) -> void: vehicle_replicator.mark_dirty())
	_events.vehicle_repaired.connect(func(_amount: float, _target: String) -> void: vehicle_replicator.mark_dirty())
	lobby_players[1] = {"name": _settings.player_name, "ready": true}


func is_server_authority() -> bool:
	return not is_multiplayer_active or (multiplayer.has_multiplayer_peer() and multiplayer.is_server())


func get_local_peer_id() -> int:
	return local_peer_id if is_multiplayer_active else 1


func start_singleplayer() -> void:
	disconnect_session()
	lobby_players = {1: {"name": _settings.player_name, "ready": true}}


func _display_name(value: String) -> String:
	var clean: String = value.left(32).replace("\n", " ").replace("\r", " ").strip_edges()
	return clean if not clean.is_empty() else "Пассажир"


func host_game(port: int = Contracts.DEFAULT_PORT, player_name: String = "") -> Error:
	disconnect_session()
	var peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var err: Error = peer.create_server(port, Contracts.MAX_PLAYERS - 1)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	server_port = port
	is_multiplayer_active = true
	_player_name = _display_name(player_name if not player_name.is_empty() else _settings.player_name)
	lobby_players = {1: {"name": _player_name, "ready": true}}
	_events.network_connection_changed.emit(true, true, "Комната создана на порту %d" % port)
	_broadcast_lobby()
	return OK


func join_game(address: String, port: int = Contracts.DEFAULT_PORT, player_name: String = "") -> Error:
	disconnect_session()
	var peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var err: Error = peer.create_client(address, port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	server_port = port
	is_multiplayer_active = true
	is_host = false
	local_peer_id = peer.get_unique_id()
	_player_name = _display_name(player_name if not player_name.is_empty() else _settings.player_name)
	_events.network_connection_changed.emit(false, false, "Подключение к %s:%d..." % [address, port])
	return OK


func disconnect_session() -> void:
	# Explicit close and server loss can skip peer_disconnected.
	player_spawner.ready_peers.clear()
	for peer: int in player_spawner.players.keys():
		if peer != local_peer_id:
			_events.peer_disconnected_cleanup.emit(peer)
			player_spawner.despawn_player(peer)
	_unbind_world()
	if multiplayer.has_multiplayer_peer():
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	is_multiplayer_active = false
	is_host = true
	local_peer_id = 1
	lobby_players.clear()
	player_spawner.limiter = Spawner.Protocol.new()


func _peer_connected(peer: int) -> void:
	if is_host and lobby_players.size() >= Contracts.MAX_PLAYERS:
		multiplayer.multiplayer_peer.disconnect_peer(peer)


func _connected_to_server() -> void:
	local_peer_id = multiplayer.get_unique_id()
	_rpc_register_player.rpc_id(1, _player_name)
	_events.network_connection_changed.emit(true, false, "Подключено к серверу")


func _connection_failed() -> void:
	disconnect_session()
	_events.network_connection_changed.emit(false, false, "Не удалось подключиться")


func _server_disconnected() -> void:
	disconnect_session()
	_events.network_lobby_updated.emit({})
	_events.network_connection_changed.emit(false, false, "Соединение с сервером потеряно")


func _peer_disconnected(peer: int) -> void:
	_pending_world.erase(peer)
	if not lobby_players.has(peer) and not player_spawner.get_player(peer):
		return
	lobby_players.erase(peer)
	_events.peer_disconnected_cleanup.emit(peer)
	player_spawner.despawn_player(peer)
	if is_host and is_multiplayer_active:
		_broadcast_lobby()
		player_spawner.sync_peers(lobby_players)
	else:
		_events.network_lobby_updated.emit(lobby_players.duplicate(true))


@rpc("any_peer", "call_remote", "reliable")
func _rpc_register_player(player_name: String) -> void:
	var peer: int = multiplayer.get_remote_sender_id()
	if not is_host or peer <= 1 or lobby_players.has(peer) or lobby_players.size() >= Contracts.MAX_PLAYERS:
		return
	lobby_players[peer] = {"name": _display_name(player_name), "ready": false}
	_broadcast_lobby()
	player_spawner.sync_peers(lobby_players)
	if _game.current_state == Contracts.GameState.PLAYING:
		_rpc_start_game.rpc_id(peer, _game.world_seed)


func _broadcast_lobby() -> void:
	if is_multiplayer_active and is_host:
		_rpc_sync_lobby.rpc(lobby_players)
	_events.network_lobby_updated.emit(lobby_players.duplicate(true))


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_lobby(players: Dictionary) -> void:
	lobby_players = players
	_events.network_lobby_updated.emit(players.duplicate(true))


func set_local_ready(ready: bool) -> void:
	if is_host and lobby_players.has(1):
		lobby_players[1].ready = ready
		_broadcast_lobby()
	elif is_multiplayer_active and lobby_players.has(local_peer_id):
		_rpc_set_ready.rpc_id(1, ready)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_set_ready(ready: bool) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if is_host and lobby_players.has(sender) and player_spawner.limiter.allow(sender, &"ready", 3.0, 3.0):
		lobby_players[sender].ready = ready
		_broadcast_lobby()


func request_start_game(world_seed: int = 20340404) -> void:
	if not is_multiplayer_active:
		_rpc_start_game(world_seed)
	elif is_host:
		_rpc_start_game.rpc(world_seed)


@rpc("authority", "call_local", "reliable")
func _rpc_start_game(world_seed: int) -> void:
	_unbind_world()
	_game.world_seed = world_seed
	_events.network_game_start_requested.emit(world_seed)


func _node_added(node: Node) -> void:
	# WorldGenerator adds itself to the group in _ready, after node_added.
	if node.has_method("spawn_player_for_peer") or node.is_in_group("world_root"):
		_detect_world.call_deferred(node)


func _detect_world(node: Node) -> void:
	if is_instance_valid(node) and node.is_in_group("world_root") and not node.is_queued_for_deletion():
		bind_world(node)


## Also safe to call explicitly from the end of WorldGenerator._ready().
func bind_world(world: Node) -> void:
	if not is_instance_valid(world) or world == player_spawner.world:
		return
	if not world.is_node_ready():
		_detect_world.call_deferred(world)
		return
	player_spawner.bind_world(world)
	vehicle_replicator.bind_world(player_spawner.bus)
	item_replicator.bind_world(world)
	_origin_z = _world_origin()
	world.tree_exiting.connect(_world_exiting.bind(world), CONNECT_ONE_SHOT)
	if is_host:
		player_spawner.sync_peers(lobby_players)
		for peer: int in _pending_world:
			_sync_world(peer)
		_pending_world.clear()
	else:
		_rpc_world_ready.rpc_id(1)


func _world_exiting(world: Node) -> void:
	if world == player_spawner.world:
		_unbind_world()


func _unbind_world() -> void:
	player_spawner.bind_world(null)
	vehicle_replicator.bind_world(null)
	item_replicator.bind_world(null)
	_pending_world.clear()
	_checkpoint_name = ""


@rpc("any_peer", "call_remote", "reliable")
func _rpc_world_ready() -> void:
	var peer: int = multiplayer.get_remote_sender_id()
	if not is_host or not lobby_players.has(peer) or peer in player_spawner.ready_peers or peer in _pending_world:
		return
	if is_instance_valid(player_spawner.world):
		_sync_world(peer)
	else:
		_pending_world.append(peer)


func _sync_world(peer: int) -> void:
	player_spawner.ready_peers.append(peer)
	player_spawner.sync_peers(lobby_players)
	_rpc_origin.rpc_id(peer, _world_origin())
	player_replicator.sync_initial(peer)
	vehicle_replicator.sync_initial(peer)
	item_replicator.sync_initial(peer)
	for id: StringName in _game.active_effects:
		var effect: Dictionary = _game.active_effects[id]
		_rpc_effect.rpc_id(peer, id, effect.title, effect.reason, effect.remaining, effect.counterplay_hint, effect.metadata)
	_send_progress(peer)
	_rpc_world_bound.rpc_id(peer)


@rpc("authority", "call_remote", "reliable")
func _rpc_world_bound() -> void:
	player_spawner.client_ready = is_instance_valid(player_spawner.world)


func _effect_started(id: StringName, title: String, reason: String, duration: float, hint: String) -> void:
	var metadata: Dictionary = _game.active_effects.get(id, {}).get("metadata", {})
	for peer: int in player_spawner.ready_peers:
		_rpc_effect.rpc_id(peer, id, title, reason, duration, hint, metadata)


func _effect_ended(id: StringName) -> void:
	for peer: int in player_spawner.ready_peers:
		_rpc_clear_effect.rpc_id(peer, id)


@rpc("authority", "call_remote", "reliable")
func _rpc_effect(id: StringName, title: String, reason: String, duration: float, hint: String, metadata: Dictionary) -> void:
	_game.apply_effect(id, title, reason, duration, hint, metadata)


@rpc("authority", "call_remote", "reliable")
func _rpc_clear_effect(id: StringName) -> void:
	_game.clear_effect(id)


func _process(delta: float) -> void:
	if player_spawner.ready_peers.is_empty():
		return
	var origin: float = _world_origin()
	if origin != _origin_z:
		_origin_z = origin
		for peer: int in player_spawner.ready_peers:
			_rpc_origin.rpc_id(peer, origin)
	_progress_timer += delta
	if _progress_timer >= 0.25:
		_progress_timer = fmod(_progress_timer, 0.25)
		for peer: int in player_spawner.ready_peers:
			_send_progress(peer)


func _world_origin() -> float:
	var chunks: Node = player_spawner.world.get("chunk_manager") as Node
	return float(chunks.get("world_origin_offset_z")) if chunks else 0.0


## Send an absolute origin so that a client which already shifted locally never
## shifts twice, and a late joiner streams the right stretch of road.
@rpc("authority", "call_remote", "reliable")
func _rpc_origin(origin: float) -> void:
	if not is_instance_valid(player_spawner.world):
		return
	var delta_z: float = origin - _world_origin()
	if delta_z != 0.0:
		var chunks: Node = player_spawner.world.get("chunk_manager") as Node
		if chunks and chunks.has_method("apply_origin_shift"):
			chunks.call("apply_origin_shift", delta_z)


func _money_changed(_amount: int) -> void:
	for peer: int in player_spawner.ready_peers:
		_send_progress(peer)


func _checkpoint(_distance: float, title: String) -> void:
	_checkpoint_name = title
	for peer: int in player_spawner.ready_peers:
		_send_progress(peer)


func _send_progress(peer: int) -> void:
	_rpc_progress.rpc_id(peer, _game.distance_meters, _game.checkpoint_meters, _game.rubles,
			_game.checkpoint_reached_flag, _checkpoint_name)


@rpc("authority", "call_remote", "reliable")
func _rpc_progress(distance: float, checkpoint: float, rubles: int, reached: bool, title: String) -> void:
	var announce: bool = reached and not _game.checkpoint_reached_flag
	_game.checkpoint_reached_flag = reached
	if distance != _game.distance_meters or checkpoint != _game.checkpoint_meters:
		_game.distance_meters = distance
		_game.checkpoint_meters = checkpoint
		_events.distance_updated.emit(distance, checkpoint)
	if _game.rubles != rubles:
		_game.rubles = rubles
		_events.rubles_changed.emit(rubles)
	if announce:
		_events.checkpoint_reached.emit(distance, title)


## Public gameplay entry points. Seat -1 selects a free seat. Use an explicit
## seat index for a switch or Contracts.SeatRole.CABIN_WORK for free walk.
func send_driver_input(throttle: float, brake: float, steer: float, handbrake: bool) -> void:
	vehicle_replicator.send_driver_input(throttle, brake, steer, handbrake)


func request_enter_seat(seat_index: int = -1) -> void:
	vehicle_replicator.request(Vehicle.Action.ENTER, seat_index)


func request_exit_seat() -> void:
	vehicle_replicator.request(Vehicle.Action.EXIT)


## The host checks for the wrench or tape in the player's hand or backpack.
func request_vehicle_repair(amount: float, target: String = "auto", temporary: bool = false) -> void:
	vehicle_replicator.request(Vehicle.Action.REPAIR, amount, target, temporary)


func request_vehicle_refuel(liters: float) -> void:
	vehicle_replicator.request(Vehicle.Action.REFUEL, liters)


func request_vehicle_ignition(start_engine: bool = true) -> void:
	vehicle_replicator.request(Vehicle.Action.START if start_engine else Vehicle.Action.STOP)


func request_vehicle_headlights() -> void:
	vehicle_replicator.request(Vehicle.Action.LIGHTS)


func request_vehicle_gear_shift(direction: int) -> void:
	vehicle_replicator.request(Vehicle.Action.GEAR_SHIFT, signi(direction))


func request_vehicle_gear_mode() -> void:
	vehicle_replicator.request(Vehicle.Action.GEAR_MODE)


func request_vehicle_horn() -> void:
	vehicle_replicator.request(Vehicle.Action.HORN)


func request_vehicle_hood() -> void:
	vehicle_replicator.request(Vehicle.Action.HOOD)


func request_vehicle_side_door() -> void:
	vehicle_replicator.request(Vehicle.Action.SIDE_DOOR)


## Use ItemDatabase.serialize_item(held_item). Empty slot selects a compatible mount.
func request_vehicle_install_part(slot_id: StringName, item_dict: Dictionary) -> void:
	vehicle_replicator.request(Vehicle.Action.INSTALL, 0.0, String(slot_id), false, item_dict)


func request_vehicle_remove_part(slot_id: StringName) -> void:
	vehicle_replicator.request(Vehicle.Action.REMOVE, 0.0, String(slot_id))


func request_pickup_item(net_id: String, to_inventory: bool = false) -> void:
	item_replicator.request_pickup_item(net_id, to_inventory)


func request_drop_item(item_dict: Dictionary, world_pos: Vector3, impulse: Vector3 = Vector3.ZERO) -> void:
	item_replicator.request_drop_item(item_dict, world_pos, impulse)


func request_spawn_world_item(item_id: StringName, world_pos: Vector3, net_id: String = "") -> void:
	item_replicator.request_spawn_world_item(item_id, world_pos, net_id)


func request_pass_item(target_peer_id: int, item_dict: Dictionary) -> void:
	player_replicator.request_pass_item(target_peer_id, item_dict)


## Pass -1 to store the current item.
func request_equip_item(index: int) -> void:
	player_replicator.request_equip(index)
