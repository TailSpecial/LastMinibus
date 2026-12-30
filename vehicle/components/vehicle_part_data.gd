class_name VehiclePartData
extends Resource
## Modular vehicle component resource (Section 10).
## Frozen shared contract between AGENT CORE (items) and AGENT VEHICLE (slots/stats/visuals).

@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var part_type: Contracts.PartType = Contracts.PartType.ENGINE
@export var durability: float = 100.0
@export var max_durability: float = 100.0
@export var mass: float = 10.0
@export var compatible_slots: Array[StringName] = []
## Keys supported by Minibus/PartSlotManager:
## torque_mult, max_speed_mult, fuel_consumption_mult, cooling_bonus, armor_bonus,
## cargo_slots_bonus, luck_bonus, electronics_shield, battery_capacity, grip_mult, temporary_repair
@export var performance_modifiers: Dictionary = {}
@export var visual_scene: PackedScene = null
@export var visual_style_id: StringName = &""
@export var rarity: Contracts.Rarity = Contracts.Rarity.COMMON
@export var value: int = 100
@export var is_domestic: bool = true


func duplicate_instance() -> VehiclePartData:
	var copy: VehiclePartData = duplicate(true) as VehiclePartData
	return copy


func is_compatible_with_slot(slot_id: StringName) -> bool:
	return compatible_slots.has(slot_id)


func get_durability_ratio() -> float:
	if max_durability <= 0.0:
		return 0.0
	return clampf(durability / max_durability, 0.0, 1.0)


func is_broken() -> bool:
	return durability <= 0.01


func to_dict() -> Dictionary:
	return {
		"id": String(id),
		"durability": durability,
		"max_durability": max_durability,
	}
