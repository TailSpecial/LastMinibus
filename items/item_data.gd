class_name ItemData
extends Resource
## Base resource definition for every pickupable/usable item in LastMinibus.
## Frozen shared contract between CORE, VEHICLE, WORLD, CONTENT, and NETWORK.

@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var category: Contracts.ItemCategory = Contracts.ItemCategory.TOOL
@export var mass: float = 2.0
@export var max_stack: int = 1
@export var rarity: Contracts.Rarity = Contracts.Rarity.COMMON
@export var value: int = 50
@export var is_domestic: bool = true
@export var is_heavy_carry: bool = false
@export var fuel_amount: float = 0.0
@export var max_fuel_amount: float = 0.0
@export var repair_amount: float = 0.0
@export var heal_amount: float = 0.0
@export var stamina_amount: float = 0.0
@export var counterplay_effect_id: StringName = &""
@export var part_data: VehiclePartData = null
@export var visual_style_id: StringName = &""
@export var accent_color: Color = Color(0.95, 0.72, 0.15)


func is_vehicle_part() -> bool:
	return part_data != null


func clone_runtime() -> ItemData:
	var cloned: ItemData = duplicate(true) as ItemData
	if part_data != null:
		cloned.part_data = part_data.duplicate_instance()
	return cloned
