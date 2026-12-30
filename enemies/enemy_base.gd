class_name EnemyBase
extends Node3D
## Base class for server-authoritative enemies / threats in LastMinibus.

@export var enemy_id: StringName = &"enemy_base"
@export var active: bool = true

var _target_node: Node3D = null


func is_authority() -> bool:
	return NetworkManager.is_server_authority()


func find_primary_target() -> Node3D:
	if is_instance_valid(GameManager.active_vehicle) and GameManager.active_vehicle is Node3D:
		return GameManager.active_vehicle as Node3D
	var players: Array[Node] = get_tree().get_nodes_in_group("players")
	for p: Node in players:
		if is_instance_valid(p) and p is Node3D:
			return p as Node3D
	return null


func distance_to_target(target: Node3D) -> float:
	if not is_instance_valid(target):
		return INF
	return global_position.distance_to(target.global_position)
