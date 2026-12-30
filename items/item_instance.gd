class_name ItemInstance
extends RigidBody3D

const Models = preload("res://items/models/item_mesh_factory.gd")

var net_id: String = ""
var item_data: ItemData
var owner_peer_id: int = 0
var is_carried: bool = false
var interactable: Interactable
var visual: MeshInstance3D
var _collider: CollisionShape3D


func _init() -> void:
	collision_layer = Contracts.LAYER_INTERACTABLE
	collision_mask = Contracts.LAYER_WORLD | Contracts.LAYER_VEHICLE
	continuous_cd = true
	interactable = Interactable.new()
	interactable.name = "Interactable"
	interactable.interact_id = &"pickup"
	add_child(interactable)
	_collider = CollisionShape3D.new()
	_collider.name = "CollisionShape3D"
	add_child(_collider)


func _ready() -> void:
	add_to_group("world_items")


func setup(data: ItemData, p_net_id: String = "") -> void:
	if data == null:
		return
	item_data = data
	net_id = p_net_id if not p_net_id.is_empty() else "item_%s_%d" % [data.id, get_instance_id()]
	mass = maxf(0.1, data.mass)
	if visual:
		visual.free()
	visual = Models.create_item_visual(data) as MeshInstance3D
	add_child(visual)
	var bounds: AABB = visual.get_aabb()
	var shape := BoxShape3D.new()
	shape.size = bounds.size.max(Vector3.ONE * 0.065)
	_collider.position = bounds.get_center()
	_collider.shape = shape


func get_interact_prompt(_actor: Node, _interact_id: StringName) -> String:
	return "E  Взять • %s" % item_data.display_name if item_data else ""


func get_secondary_interact_prompt(_actor: Node, _interact_id: StringName) -> String:
	if not item_data:
		return ""
	if item_data.max_fuel_amount > 0.0:
		return "%.1f / %.0f л  ·  ПКМ  В рюкзак" % [item_data.fuel_amount, item_data.max_fuel_amount]
	return "%.2f кг  ·  ПКМ  В рюкзак" % item_data.mass


func can_interact_with(actor: Node, _interact_id: StringName) -> bool:
	return not is_carried and owner_peer_id == 0 and item_data != null and not is_queued_for_deletion() \
			and actor is Node3D and actor.has_method("get_carry_controller") \
			and global_position.distance_to((actor as Node3D).global_position) <= Contracts.MAX_INTERACT_DISTANCE_M


func on_interact(actor: Node, interact_id: StringName, action: StringName) -> bool:
	if not can_interact_with(actor, interact_id):
		return false
	var carry: Node = actor.call("get_carry_controller")
	return carry != null and bool(carry.call("pickup_world_item", self, action == &"secondary"))


func set_carried(carried: bool, holder_peer_id: int) -> void:
	is_carried = carried
	owner_peer_id = holder_peer_id if carried else 0
	interactable.enabled = not carried
	visible = not carried
	freeze = carried
	collision_layer = 0 if carried else Contracts.LAYER_INTERACTABLE
	collision_mask = 0 if carried else Contracts.LAYER_WORLD | Contracts.LAYER_VEHICLE
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	sleeping = false


func apply_throw_impulse(impulse: Vector3) -> void:
	if is_carried:
		set_carried(false, 0)
	sleeping = false
	apply_central_impulse(impulse)
