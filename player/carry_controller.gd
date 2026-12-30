class_name CarryController
extends Node
## A pickup keeps its network identity until stored, consumed, handed off or fitted.
## The separate view model never participates in rigid-body simulation.

const Run = preload("res://core/game_manager.gd")
const Inventory = preload("res://core/inventory/inventory_component.gd")
const Database = preload("res://items/item_database.gd")
const Pickup = preload("res://items/item_instance.gd")
const Models = preload("res://items/models/item_mesh_factory.gd")

var held_item: ItemData
var carried_instance: Pickup
var _model: MeshInstance3D
@onready var _actor: CharacterBody3D = get_parent()
@onready var _inventory: Inventory = $"../Inventory"
@onready var _camera: Camera3D = $"../Camera3D"
@onready var _pivot: Node3D = $"../Camera3D/HoldPivot"
@onready var _game: Run = get_node("/root/GameManager")
@onready var _network: Node = get_node("/root/NetworkManager")


func _is_remote_client() -> bool:
	return _network != null and not bool(_network.call("is_server_authority"))


func get_held_item() -> ItemData:
	return held_item


func pickup_world_item(pickup: Pickup, store: bool = false) -> bool:
	if not is_instance_valid(pickup) or not pickup.can_interact_with(_actor, &"pickup"):
		return false
	var item: ItemData = pickup.item_data
	if not _inventory.is_item_allowed_now(item):
		return false
	if _is_remote_client():
		_network.call("request_pickup_item", pickup.net_id, store)
		return true
	if store:
		if not _inventory.add_item(item):
			return false
		_mark_looted(pickup)
		pickup.set_carried(true, _inventory.owner_peer_id)
		pickup.queue_free()
		return true
	if held_item and not store_in_inventory():
		return false
	_mark_looted(pickup)
	pickup.set_carried(true, _inventory.owner_peer_id)
	_set_held(item, pickup)
	return true


func _mark_looted(pickup: Pickup) -> void:
	var world: Node = get_tree().get_first_node_in_group("world_root")
	if not world:
		return
	var chunks: Node = world.get_node_or_null("ChunkManager")
	if chunks and chunks.has_method("mark_item_looted"):
		var index: int = int(chunks.call("get_chunk_index_for_local_z", pickup.global_position.z))
		# POIs can straddle a chunk boundary. Their stable IDs include the source chunk.
		var fields: PackedStringArray = pickup.net_id.split("_")
		if fields.size() >= 3 and fields[0] in ["azs", "pvz", "gsk"] and fields[1].is_valid_int():
			index = fields[1].to_int()
		chunks.call("mark_item_looted", index, pickup.net_id)


func store_in_inventory() -> bool:
	if not held_item:
		return false
	if _is_remote_client():
		_network.call("request_equip_item", -1)
		return true
	if not _inventory.add_item(held_item):
		return false
	_set_held(null)
	return true


func equip_from_inventory(index: int) -> bool:
	var item: ItemData = _inventory.get_item(index)
	if not _inventory.is_item_allowed_now(item):
		return false
	if _is_remote_client():
		_network.call("request_equip_item", index)
		return true
	if held_item and (not _inventory.is_item_allowed_now(held_item) or _inventory.get_all_items().size() > _inventory.max_slots):
		return false
	_inventory.remove_item_at(index)
	if held_item:
		_inventory.add_item(held_item)
	_set_held(item)
	return true


func pass_to_player(other: Node3D) -> bool:
	if not held_item or other == _actor or not is_instance_valid(other) or not other.has_method("receive_item"):
		return false
	if _actor.global_position.distance_to(other.global_position) > Contracts.MAX_INTERACT_DISTANCE_M:
		return false
	if _is_remote_client():
		_network.call("request_pass_item", int(other.get("peer_id")), Database.serialize_item(held_item))
		return true
	if not bool(other.call("receive_item", held_item)):
		return false
	_set_held(null)
	return true


func drop_item(throw_item: bool = false) -> bool:
	if held_item == null:
		return false
	var forward: Vector3 = -_camera.global_basis.z
	var point: Vector3 = _camera.global_position + forward * 0.87
	var vehicle: Node3D = _actor.get("current_vehicle") as Node3D
	if is_instance_valid(vehicle):
		# Keep released rigid bodies outside the bus shell.
		var side: float = 1.0 if forward.dot(vehicle.global_basis.x) >= 0.0 else -1.0
		point = vehicle.global_position + vehicle.global_basis.x * side * 1.96 + Vector3.UP
	if _is_remote_client():
		var impulse: Vector3 = (forward * (4.0 if held_item.is_heavy_carry else 9.0) + Vector3.UP) * maxf(0.1, held_item.mass) if throw_item else Vector3.ZERO
		_network.call("request_drop_item", Database.serialize_item(held_item), point, impulse)
		return true
	var pickup: Pickup = carried_instance
	if not is_instance_valid(pickup):
		var world: Node = get_tree().get_first_node_in_group("world_root")
		if world and world.has_method("spawn_item_authoritative"):
			pickup = world.call("spawn_item_authoritative", held_item.id, point) as Pickup
		else:
			pickup = Database.spawn_world_item(_actor.get_parent(), held_item.id, point) as Pickup
	if not is_instance_valid(pickup):
		return false
	pickup.item_data = held_item
	pickup.global_transform = Transform3D(Basis.IDENTITY, point)
	pickup.set_carried(false, 0)
	if throw_item:
		pickup.apply_throw_impulse((forward * (4.0 if held_item.is_heavy_carry else 9.0) + Vector3.UP) * pickup.mass)
	carried_instance = null
	_set_held(null)
	return true


func throw_item() -> bool:
	return drop_item(true)


func quick_repair(vehicle: Node, target: String = "auto") -> bool:
	if not is_instance_valid(vehicle) or not vehicle.has_method("repair_vehicle"):
		return false
	var tool: ItemData = held_item
	var index: int = -1
	if tool == null or tool.repair_amount <= 0.0:
		index = _inventory.find_item_index(Contracts.ITEM_REPAIR_WRENCH)
		if index < 0:
			index = _inventory.find_item_index(Contracts.ITEM_BLUE_DUCT_TAPE)
		tool = _inventory.get_item(index)
	if not tool:
		_game.events.notification_posted.emit("Ремонт", "Нужен гаечный ключ или синяя изолента.", "warning", "НЕТ ИНСТРУМЕНТА")
		return false
	var temporary: bool = tool.id == Contracts.ITEM_BLUE_DUCT_TAPE
	if _is_remote_client():
		_network.call("request_vehicle_repair", tool.repair_amount, target, temporary)
		return true
	var fixed: float = float(vehicle.call("repair_vehicle", tool.repair_amount, target, temporary))
	if fixed <= 0.0:
		return false
	if temporary:
		if index >= 0:
			_inventory.remove_item_at(index)
		else:
			_set_held(null)
	return true


func use_held_item(vehicle: Node = null, slot: StringName = &"") -> bool:
	if not _inventory.is_item_allowed_now(held_item):
		return false
	if not is_instance_valid(vehicle):
		vehicle = _actor.get("current_vehicle") as Node
	match held_item.id:
		Contracts.ITEM_GRANDMA_PIROZHKI:
			_actor.call("heal", held_item.heal_amount, held_item.stamina_amount)
			_set_held(null)
			return true
		Contracts.ITEM_RKN_COUPON, Contracts.ITEM_WHEEL_CERTIFICATE:
			var targets: Array[StringName] = []
			if held_item.id == Contracts.ITEM_RKN_COUPON:
				targets = [Contracts.EFFECT_INTERNET_BY_COUPON, Contracts.EFFECT_NAVIGATION_BLOCK, Contracts.EFFECT_SPEED_THROTTLING]
			else:
				targets = [Contracts.EFFECT_GOVERNMENT_REQUEST, Contracts.EFFECT_DOCUMENT_CHECK, Contracts.EFFECT_WHITE_LIST]
			var cleared_any: bool = false
			for eff_id: StringName in targets:
				if _game.has_effect(eff_id):
					_game.clear_effect(eff_id)
					cleared_any = true
			if not cleared_any:
				return false
			_set_held(null)
			return true
	if not is_instance_valid(vehicle):
		return false
	if held_item.id == Contracts.ITEM_FUEL_CAN:
		if _is_remote_client():
			_network.call("request_vehicle_refuel", held_item.fuel_amount)
			return held_item.fuel_amount > 0.0
		var filled: float = float(vehicle.call("try_refuel", held_item.fuel_amount))
		held_item.fuel_amount = maxf(0.0, held_item.fuel_amount - filled)
		_notify()
		return filled > 0.0
	if held_item.repair_amount > 0.0:
		return quick_repair(vehicle, "engine" if slot == Contracts.SLOT_ENGINE else "auto")
	if held_item.part_data:
		return _install(vehicle, slot)
	return false


func refill_can(price_per_liter: int) -> bool:
	if not held_item or held_item.id != Contracts.ITEM_FUEL_CAN or price_per_liter <= 0:
		return false
	var liters: float = minf(held_item.max_fuel_amount - held_item.fuel_amount, float(_game.rubles) / price_per_liter)
	if liters <= 0.0:
		return false
	_game.add_rubles(-ceili(liters * price_per_liter))
	held_item.fuel_amount += liters
	_notify()
	return true


func _install(vehicle: Node, slot: StringName) -> bool:
	var part: VehiclePartData = held_item.part_data
	if part.compatible_slots.is_empty():
		return false
	if slot == &"":
		slot = part.compatible_slots[0]
		for candidate: StringName in part.compatible_slots:
			if vehicle.call("get_installed_part", candidate) == null:
				slot = candidate
				break
	if not part.is_compatible_with_slot(slot):
		return false
	if _is_remote_client():
		_network.call("request_vehicle_install_part", slot, Database.serialize_item(held_item))
		return true
	var old: VehiclePartData = vehicle.call("install_part", slot, part)
	var installed: VehiclePartData = vehicle.call("get_installed_part", slot)
	if installed == null or installed.id != part.id:
		return false
	var replacement: ItemData = null
	if old:
		replacement = Database.create_item(old.id)
		if not replacement:
			replacement = ItemData.new()
			replacement.id = old.id
			replacement.category = Contracts.ItemCategory.VEHICLE_PART
		replacement.part_data = old
		replacement.display_name = old.display_name
		replacement.mass = old.mass
		replacement.is_domestic = old.is_domestic
	_set_held(replacement)
	return true


func restore_held_item(item: ItemData) -> void:
	_set_held(item)


func _set_held(item: ItemData, pickup: Pickup = null) -> void:
	if is_instance_valid(carried_instance) and carried_instance != pickup:
		carried_instance.queue_free()
	carried_instance = pickup
	held_item = item
	if is_instance_valid(_model):
		_model.free()
	if held_item:
		_model = Models.create_item_visual(item) as MeshInstance3D
		_pivot.add_child(_model)
		var bounds: AABB = _model.get_aabb()
		var factor: float = clampf(0.292 / bounds.size[bounds.size.max_axis_index()], 0.1, 1.2)
		_model.scale = Vector3.ONE * factor
		_model.position = -bounds.get_center() * factor
		_model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_notify()


func _notify() -> void:
	_game.events.carried_item_changed.emit(_inventory.owner_peer_id,
			held_item.id if held_item else &"", held_item.display_name if held_item else "")
