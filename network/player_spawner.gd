class_name PlayerSpawner
extends Node
## Permanent RPC endpoint. The world and its avatars are disposable.

const Protocol = preload("res://network/protocol/net_protocol.gd")
const Player = preload("res://player/player.gd")
const Bus = preload("res://vehicle/minibus.gd")
const Events = preload("res://core/event_bus.gd")

signal dropping_item(player: Player)

var world: Node
var bus: Bus
var players: Dictionary[int, Player] = {}
var ready_peers: Array[int] = [] # Clients that have acknowledged the current world
var limiter: Protocol = Protocol.new()
var client_ready: bool = false
@onready var events: Events = get_node("/root/EventBus")


func bind_world(root: Node) -> void:
	world = root
	bus = root.get("minibus") as Bus if root else null
	players.clear()
	ready_peers.clear()
	client_ready = false


func get_player(peer: int) -> Player:
	var player: Player = players.get(peer)
	return player if is_instance_valid(player) and not player.is_queued_for_deletion() else null


## All any_peer gameplay RPCs enter through this check, including fast input streams.
func accept(sender: int, stream: StringName = &"action", rate: float = 10.0, burst: float = 12.0) -> bool:
	return multiplayer.is_server() and sender in ready_peers and get_player(sender) != null \
			and limiter.allow(sender, stream, rate, burst)


func sync_peers(lobby: Dictionary) -> void:
	if not is_instance_valid(world) or not multiplayer.is_server():
		return
	var ids: Array[int] = []
	var names: Dictionary = {}
	for id: int in lobby:
		ids.append(id)
		names[id] = lobby[id].name
	_apply_roster(ids, names)
	for peer: int in ready_peers:
		_rpc_sync_spawned_peers.rpc_id(peer, ids, names)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_spawned_peers(peer_ids: Array[int], names: Dictionary) -> void:
	if is_instance_valid(world):
		_apply_roster(peer_ids, names)


func _apply_roster(ids: Array[int], names: Dictionary) -> void:
	for peer: int in players.keys():
		if peer not in ids:
			despawn_player(peer)
	for peer: int in ids:
		if get_player(peer):
			continue
		var avatar: Player = world.call("spawn_player_for_peer", peer) as Player
		if not avatar:
			continue
		players[peer] = avatar
		var label: Label3D = avatar.get_node_or_null("Body/NameLabel") as Label3D
		if label and names.has(peer):
			label.text = names[peer]
		if multiplayer.is_server() and peer != 1 and bus and avatar.global_position.distance_to(bus.global_position) > 5.0:
			avatar.global_position = bus.to_global(Vector3(2.4, 0.75, 0.0))


func despawn_player(peer_id: int) -> void:
	ready_peers.erase(peer_id)
	limiter.forget(peer_id)
	var player: Player = get_player(peer_id)
	players.erase(peer_id)
	if not player:
		return
	if is_instance_valid(bus) and bus.seats.get_seat_of_peer(peer_id) >= 0:
		bus.request_exit_seat(peer_id)
	if multiplayer.is_server() and player.carry_controller.held_item:
		dropping_item.emit(player)
	player.queue_free()
