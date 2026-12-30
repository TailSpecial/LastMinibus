class_name SeatZone
extends Node3D

# Anchors are local foot positions. The aisle stays between the two rear seats.
const ANCHORS: Array[Vector3] = [Vector3(-0.49, 0.48, -1.02), Vector3(0.49, 0.48, -1.02),
	Vector3(-0.59, 0.48, 1.08), Vector3(0.59, 0.48, 1.08), Vector3(0.0, 0.48, -0.25)]
var cabin_bounds: AABB = AABB(Vector3(-0.31, 0.48, -0.65), Vector3(0.62, 1.68, 2.26))
var _occupied: Dictionary[int, int] = {}


func occupy_seat(peer_id: int, preferred_index: int = -1) -> int:
	if peer_id <= 0 or preferred_index >= ANCHORS.size():
		return -1
	var old: int = get_seat_of_peer(peer_id)
	if preferred_index < 0:
		if old >= 0:
			return old
		for index: int in range(Contracts.MAX_PLAYERS):
			if not _occupied.has(index):
				preferred_index = index
				break
	if preferred_index < 0 or (_occupied.has(preferred_index) and old != preferred_index):
		return -1
	if old >= 0:
		_occupied.erase(old)
	_occupied[preferred_index] = peer_id
	return preferred_index


func release_seat(peer_id: int) -> int:
	var seat: int = get_seat_of_peer(peer_id)
	if seat >= 0:
		_occupied.erase(seat)
	return seat


func get_seat_of_peer(peer_id: int) -> int:
	for index: int in _occupied:
		if _occupied[index] == peer_id:
			return index
	return -1


func get_driver_peer_id() -> int:
	return _occupied.get(Contracts.SeatRole.DRIVER, 0)


func get_seat_global_transform(seat_index: int) -> Transform3D:
	if seat_index < 0 or seat_index >= ANCHORS.size():
		return global_transform
	return global_transform.translated_local(ANCHORS[seat_index])


func get_occupied_map() -> Dictionary:
	return _occupied.duplicate()


func restore_occupants(data: Dictionary) -> void:
	_occupied.clear()
	for key: Variant in data:
		occupy_seat(int(data[key]), int(key))


func get_safe_exit_position(peer_id: int) -> Vector3:
	var side: float = -1.0 if get_seat_of_peer(peer_id) in [0, 2] else 1.0
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = 0.38
	capsule.height = 1.88
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.collision_mask = Contracts.LAYER_WORLD | Contracts.LAYER_PLAYER | Contracts.LAYER_VEHICLE
	var right: Vector3 = global_basis.x.slide(Vector3.UP).normalized() * side
	var ahead: Vector3 = global_basis.z.slide(Vector3.UP).normalized()
	var offsets: Array[Vector3] = [right * 1.75, -right * 1.75, ahead * 3.55, -ahead * 3.55]
	for direction: Vector3 in [right, -right]:
		for z: float in [-1.4, 1.4, 0.0]:
			offsets.append(direction * 2.55 + ahead * z)
	# If all doors are blocked, check the roof for standing room as a last resort.
	offsets.append(Vector3.ZERO)
	for offset: Vector3 in offsets:
		var point: Vector3 = global_position + offset
		var mask: int = Contracts.LAYER_WORLD if offset != Vector3.ZERO else Contracts.LAYER_VEHICLE
		var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			point + Vector3.UP * 3.1, point + Vector3.DOWN * 4.0, mask)
		var hit: Dictionary = space.intersect_ray(ray)
		if hit.is_empty():
			continue
		var normal: Vector3 = hit.normal
		var feet: Vector3 = hit.position + Vector3.UP * 0.08
		if normal.y < 0.7 or (offset != Vector3.ZERO and feet.y > point.y + 1.1):
			continue
		query.transform = Transform3D(Basis.IDENTITY, feet + Vector3.UP * 0.94)
		if space.intersect_shape(query, 1).is_empty():
			return feet
	return global_position + Vector3.UP * 2.7
