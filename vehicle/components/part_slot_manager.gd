class_name PartSlotManager
extends Node

signal parts_changed(slot_id: StringName, part_data: VehiclePartData)

const WHEELS: Array[StringName] = [Contracts.SLOT_WHEEL_FL, Contracts.SLOT_WHEEL_FR,
	Contracts.SLOT_WHEEL_RL, Contracts.SLOT_WHEEL_RR]
const MULTIPLIERS: Array[String] = ["torque_mult", "max_speed_mult", "fuel_consumption_mult", "grip_mult"]
var _parts: Dictionary[StringName, VehiclePartData] = {}


func _init() -> void:
	for slot: StringName in Contracts.ALL_VEHICLE_SLOTS:
		_parts[slot] = null
	_stock(Contracts.SLOT_ENGINE, Contracts.ITEM_STD_ENGINE, Contracts.PartType.ENGINE, 115.0)
	_stock(Contracts.SLOT_RADIATOR, Contracts.ITEM_STD_RADIATOR, Contracts.PartType.RADIATOR, 12.0)
	_parts[Contracts.SLOT_RADIATOR].performance_modifiers = {"cooling_bonus": 1.0}
	_stock(Contracts.SLOT_FUEL_TANK, Contracts.ITEM_STD_FUEL_TANK, Contracts.PartType.FUEL_TANK, 16.0)
	_parts[Contracts.SLOT_FUEL_TANK].display_name = "Топливный бак 70 л"
	_parts[Contracts.SLOT_FUEL_TANK].performance_modifiers = {"fuel_capacity": 70.0}
	for slot: StringName in WHEELS:
		_stock(slot, Contracts.ITEM_STD_WHEEL, Contracts.PartType.WHEEL, 22.0)
		_parts[slot].compatible_slots = WHEELS.duplicate()


func _stock(slot: StringName, id: StringName, kind: Contracts.PartType, weight: float) -> void:
	var part: VehiclePartData = VehiclePartData.new()
	part.id = id
	part.visual_style_id = id
	part.display_name = Contracts.get_slot_display_name(slot)
	part.part_type = kind
	part.mass = weight
	part.compatible_slots = [slot]
	_parts[slot] = part


func install_part(slot_id: StringName, part_data: VehiclePartData) -> VehiclePartData:
	if not _parts.has(slot_id) or part_data == null or not part_data.is_compatible_with_slot(slot_id):
		return null
	var old: VehiclePartData = _parts[slot_id]
	if part_data != old and not _parts.values().has(part_data):
		_set_part(slot_id, part_data)
	return old


func remove_part(slot_id: StringName) -> VehiclePartData:
	var old: VehiclePartData = get_part(slot_id)
	if old != null:
		_set_part(slot_id, null)
	return old


func _set_part(slot: StringName, part: VehiclePartData) -> void:
	_parts[slot] = part
	parts_changed.emit(slot, part)
	if is_inside_tree():
		get_node("/root/EventBus").emit_signal(&"vehicle_part_changed", slot, part.id if part else &"")


func get_part(slot_id: StringName) -> VehiclePartData:
	return _parts.get(slot_id)


func working(slot_id: StringName) -> bool:
	var part: VehiclePartData = get_part(slot_id)
	return part != null and not part.is_broken()


func get_all_parts() -> Dictionary:
	return _parts.duplicate()


func get_total_parts_mass() -> float:
	var total: float = 0.0
	for part: VehiclePartData in _parts.values():
		if part and is_finite(part.mass):
			total += maxf(0.0, part.mass)
	return total


func get_aggregated_modifiers() -> Dictionary:
	var whitelist: bool = is_inside_tree() and bool(get_node("/root/GameManager").call("has_effect", Contracts.EFFECT_WHITE_LIST))
	var stats: Dictionary = {"torque_mult": 1.0, "max_speed_mult": 1.0, "fuel_consumption_mult": 1.0,
		"grip_mult": 1.0, "armor_bonus": 0.0, "cooling_bonus": 0.0, "cargo_slots_bonus": 0,
		"luck_bonus": 0.0, "electronics_shield": false, "battery_capacity": 0.0}
	for part: VehiclePartData in _parts.values():
		if not part or part.is_broken() or (whitelist and not part.is_domestic):
			continue
		for key: String in part.performance_modifiers:
			var value: Variant = part.performance_modifiers[key]
			if key == "electronics_shield":
				stats[key] = bool(stats[key]) or bool(value)
			elif is_finite(float(value)):
				if key in MULTIPLIERS:
					stats[key] = float(stats[key]) * float(value)
				else:
					stats[key] = float(stats.get(key, 0.0)) + float(value)
	return stats


func summary() -> Dictionary:
	var result: Dictionary = {}
	for slot: StringName in _parts:
		var part: VehiclePartData = _parts[slot]
		result[slot] = String(part.id) if part else ""
	return result


# Keep the save self-contained, including upgraded parts unknown to the starter kit.
func serialize() -> Dictionary:
	var result: Dictionary = {}
	for slot: StringName in _parts:
		var part: VehiclePartData = _parts[slot]
		if not part:
			result[String(slot)] = {}
			continue
		var record: Dictionary = part.to_dict()
		record.merge({"display_name": part.display_name, "description": part.description,
			"part_type": part.part_type, "mass": part.mass, "compatible_slots": part.compatible_slots.duplicate(),
			"performance_modifiers": part.performance_modifiers.duplicate(), "is_domestic": part.is_domestic,
			"visual_style_id": String(part.visual_style_id), "value": part.value, "rarity": part.rarity})
		result[String(slot)] = record
	return result


func deserialize(data: Dictionary) -> void:
	for slot: StringName in Contracts.ALL_VEHICLE_SLOTS:
		if not data.has(slot):
			continue
		var record: Dictionary = data[slot]
		if record.is_empty():
			remove_part(slot)
			continue
		var part: VehiclePartData = VehiclePartData.new()
		part.id = StringName(record.id)
		part.display_name = str(record.display_name)
		part.description = str(record.description)
		part.part_type = int(record.part_type) as Contracts.PartType
		part.mass = float(record.mass)
		part.compatible_slots.assign(record.compatible_slots)
		part.performance_modifiers = record.performance_modifiers.duplicate()
		part.is_domestic = bool(record.is_domestic)
		part.visual_style_id = StringName(record.visual_style_id)
		part.value = int(record.value)
		part.rarity = int(record.rarity) as Contracts.Rarity
		part.max_durability = float(record.max_durability)
		part.durability = float(record.durability)
		install_part(slot, part)
