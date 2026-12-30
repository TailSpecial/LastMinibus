class_name PlayerReplicator
extends Node

const Protocol = preload("res://network/protocol/net_protocol.gd")
const Spawner = preload("res://network/player_spawner.gd")
const Player = preload("res://player/player.gd")
const Database = preload("res://items/item_database.gd")

var roster: Spawner
var _elapsed: float = 0.0


func _physics_process(delta: float) -> void:
	if not roster or (not roster.client_ready and roster.ready_peers.is_empty()):
		return
	_elapsed += delta
	if _elapsed < Protocol.PERIOD:
		return
	_elapsed = fmod(_elapsed, Protocol.PERIOD)
	if multiplayer.is_server():
		var snapshots: Dictionary = {}
		for peer: int in roster.players:
			var avatar: Player = roster.get_player(peer)
			if avatar:
				snapshots[peer] = avatar.get_network_snapshot()
		for peer: int in roster.ready_peers:
			_rpc_players.rpc_id(peer, snapshots)
	else:
		var avatar: Player = roster.get_player(multiplayer.get_unique_id())
		if avatar:
			_rpc_motion.rpc_id(1, Protocol.motion(avatar.get_network_snapshot()))


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _rpc_motion(snapshot: Dictionary) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if not roster.accept(sender, &"movement", 30.0, 8.0):
		return
	var state: Dictionary = Protocol.motion(snapshot)
	if state.is_empty():
		return
	var avatar: Player = roster.get_player(sender)
	if avatar.in_vehicle:
		# Server owns the anchor. PlayerController clamps aisle coordinates.
		state.pos = avatar.global_position
	else:
		var offset: Vector3 = state.pos - avatar.global_position
		if Vector2(offset.x, offset.z).length() > 5.0 or absf(offset.y) > 10.0:
			_rpc_correct_position.rpc_id(sender, avatar.global_position)
			return
	avatar.apply_network_snapshot(state)


@rpc("authority", "call_remote", "reliable")
func _rpc_correct_position(pos: Vector3) -> void:
	var player: Player = roster.get_player(multiplayer.get_unique_id())
	if player and not player.in_vehicle and Protocol.valid_vector(pos):
		player.global_position = pos
		player.velocity = Vector3.ZERO
		player.reset_physics_interpolation()


func sync_initial(peer: int) -> void:
	var avatar: Player = roster.get_player(peer)
	if avatar:
		_rpc_correct_position.rpc_id(peer, avatar.global_position)
		sync_inventory(peer)


@rpc("authority", "call_remote", "unreliable_ordered", 1)
func _rpc_players(snapshots: Dictionary) -> void:
	for peer: int in snapshots:
		var avatar: Player = roster.get_player(peer)
		if not avatar or avatar.is_local_player:
			continue
		var state: Dictionary = snapshots[peer]
		# Wait for the reliable seat change before interpolating this pose.
		if state.seat_index == avatar.current_seat_index and not Protocol.motion(state).is_empty():
			avatar.apply_network_snapshot(state)


## Reliable, idempotent grant. Never trust a client's copy of the backpack or hand.
func sync_inventory(peer: int) -> void:
	var avatar: Player = roster.get_player(peer)
	if avatar and peer in roster.ready_peers:
		_rpc_grant_inventory.rpc_id(peer, Database.serialize_item(avatar.carry_controller.held_item), avatar.inventory.serialize())


@rpc("authority", "call_remote", "reliable")
func _rpc_grant_inventory(held: Dictionary, inventory: Array) -> void:
	var avatar: Player = roster.get_player(multiplayer.get_unique_id())
	if avatar:
		avatar.apply_network_snapshot({"held_item": held, "inventory": inventory})


func request_pass_item(target_peer_id: int, item_dict: Dictionary) -> void:
	if multiplayer.is_server():
		_pass(1, target_peer_id, item_dict)
	elif roster.client_ready:
		_rpc_pass_item.rpc_id(1, target_peer_id, item_dict)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_pass_item(target: int, item: Dictionary) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if roster.accept(sender):
		_pass(sender, target, item)


func _pass(sender: int, target: int, item: Dictionary) -> void:
	var giver: Player = roster.get_player(sender)
	var recipient: Player = roster.get_player(target)
	if not giver or not recipient or not Protocol.matches_item(giver.carry_controller.held_item, item):
		return
	if giver.carry_controller.pass_to_player(recipient):
		sync_inventory(sender)
		sync_inventory(target)


## An index of -1 stows the held item.
func request_equip(index: int) -> void:
	if multiplayer.is_server():
		_equip(1, index)
	elif roster.client_ready:
		_rpc_equip.rpc_id(1, index)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_equip(index: int) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if roster.accept(sender):
		_equip(sender, index)


func _equip(peer: int, index: int) -> void:
	var avatar: Player = roster.get_player(peer)
	if not avatar:
		return
	if index == -1:
		avatar.carry_controller.store_in_inventory()
	elif index >= 0:
		avatar.carry_controller.equip_from_inventory(index)
	sync_inventory(peer)
