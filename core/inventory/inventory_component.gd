class_name InventoryComponent
extends Node

signal inventory_changed()

const Database = preload("res://items/item_database.gd")
const Run = preload("res://core/game_manager.gd")

@export var owner_peer_id: int = 1
@export_range(0, 100) var base_slots: int = 8
var max_slots: int:
	get:
		var vehicle: Node = _game.active_vehicle if _game else null
		var extra: int = 0
		if is_instance_valid(vehicle) and vehicle.has_method("get_extra_cargo_slots"):
			extra = int(vehicle.call("get_extra_cargo_slots"))
		return base_slots + maxi(0, extra)
	set(value):
		base_slots = maxi(0, value)

var _items: Array[ItemData] = []
var _game: Run = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("GameManager")


func is_item_allowed_now(item: ItemData) -> bool:
	if item == null:
		return false
	if not item.is_domestic and _game and _game.has_effect(Contracts.EFFECT_WHITE_LIST):
		_game.events.notification_posted.emit("Белый список РКН",
				"«%s» заблокирован. Разрешены только отечественные предметы." % item.display_name, "warning", "ОТКАЗ")
		return false
	return true


func add_item(item: ItemData) -> bool:
	if not is_item_allowed_now(item) or _items.size() >= max_slots or _items.has(item):
		return false
	_items.append(item)
	_changed()
	return true


func remove_item_at(index: int) -> ItemData:
	var item: ItemData = get_item(index)
	if item != null:
		_items.remove_at(index)
		_changed()
	return item


func remove_item_by_id(item_id: StringName) -> ItemData:
	return remove_item_at(find_item_index(item_id))


func get_item(index: int) -> ItemData:
	return _items[index] if index >= 0 and index < _items.size() else null


func has_item(item_id: StringName) -> bool:
	return find_item_index(item_id) >= 0


func find_item_index(item_id: StringName) -> int:
	for index: int in _items.size():
		if _items[index].id == item_id:
			return index
	return -1


func get_all_items() -> Array[ItemData]:
	return _items.duplicate()


func get_total_mass() -> float:
	var total: float = 0.0
	for item: ItemData in _items:
		total += item.mass
	return total


func clear() -> void:
	_items.clear()
	_changed()


func serialize() -> Array:
	var result: Array = []
	for item: ItemData in _items:
		result.append(Database.serialize_item(item))
	return result


func deserialize(arr: Array) -> void:
	# Losing a rack or temporarily banning imports must not destroy existing property.
	_items.clear()
	for state: Variant in arr:
		var item: ItemData = Database.deserialize_item(state)
		if item != null:
			_items.append(item)
	_changed()


func _changed() -> void:
	inventory_changed.emit()
	if _game and _game.events:
		_game.events.inventory_updated.emit(owner_peer_id)
