class_name Contracts
extends RefCounted
## Frozen shared constants, enums, layers, slot IDs, effect IDs, and protocol constants
## owned by the Main Orchestrator. All subsystems import from Contracts without duplicating enums.

const GAME_TITLE: String = "Последняя маршрутка"
const INTERNAL_NAME: String = "LastMinibus"
const GODOT_TARGET_VERSION: String = "4.8.stable"
const DEFAULT_PORT: int = 7777
const MAX_PLAYERS: int = 4
const CHUNK_LENGTH_M: float = 250.0
const CHUNKS_AHEAD: int = 6
const CHUNKS_BEHIND: int = 2
const MVP_CHECKPOINT_DISTANCE_M: float = 5000.0
const FULL_JOURNEY_DISTANCE_M: float = 1000000.0
const MAX_INTERACT_DISTANCE_M: float = 5.0
const SNAPSHOT_RATE_HZ: float = 20.0

## Physics collision layer bitmasks (1-indexed layers matching project.godot [layer_names])
const LAYER_WORLD: int = 1 << 0
const LAYER_VEHICLE: int = 1 << 1
const LAYER_PLAYER: int = 1 << 2
const LAYER_INTERACTABLE: int = 1 << 3
const LAYER_VEHICLE_CABIN: int = 1 << 4
const LAYER_ENEMY: int = 1 << 5

enum GameState {
	MAIN_MENU,
	LOBBY,
	LOADING,
	PLAYING,
	PAUSED,
	VICTORY,
	GAME_OVER,
}

enum InputContext {
	UI,
	ON_FOOT,
	DRIVING,
	PASSENGER_SEAT,
	CABIN_WALK,
}

enum SeatRole {
	DRIVER,
	PASSENGER_FRONT,
	PASSENGER_REAR_LEFT,
	PASSENGER_REAR_RIGHT,
	CABIN_WORK,
}

enum PartType {
	ENGINE,
	BATTERY,
	RADIATOR,
	FUEL_TANK,
	WHEEL,
	DOOR,
	ROOF,
	BUMPER,
	ELECTRONICS,
	CARGO,
	CONSUMABLE_REPAIR,
}

enum Rarity {
	COMMON,
	UNCOMMON,
	RARE,
	LEGENDARY_SOVIET,
}

enum ItemCategory {
	TOOL,
	FUEL,
	VEHICLE_PART,
	CONSUMABLE,
	DOCUMENT,
	COUPON,
	PARCEL,
}

enum EventCategory {
	COMEDY,
	DANGER,
	RESOURCE,
	PASSENGER,
	ANOMALY,
	BUREAUCRACY,
	NEWS,
}

enum RknState {
	IDLE,
	PATROL,
	DETECT,
	SCAN,
	RESTRICT,
	CHASE,
	COOLDOWN,
}

## Canonical 14 modular vehicle slot IDs (Section 10)
const SLOT_ENGINE: StringName = &"Engine"
const SLOT_BATTERY: StringName = &"Battery"
const SLOT_RADIATOR: StringName = &"Radiator"
const SLOT_FUEL_TANK: StringName = &"FuelTank"
const SLOT_WHEEL_FL: StringName = &"WheelFL"
const SLOT_WHEEL_FR: StringName = &"WheelFR"
const SLOT_WHEEL_RL: StringName = &"WheelRL"
const SLOT_WHEEL_RR: StringName = &"WheelRR"
const SLOT_DOOR_LEFT: StringName = &"DoorLeft"
const SLOT_DOOR_RIGHT: StringName = &"DoorRight"
const SLOT_ROOF: StringName = &"Roof"
const SLOT_BUMPER: StringName = &"Bumper"
const SLOT_ELECTRONICS: StringName = &"Electronics"
const SLOT_CARGO: StringName = &"Cargo"

const ALL_VEHICLE_SLOTS: Array[StringName] = [
	SLOT_ENGINE,
	SLOT_BATTERY,
	SLOT_RADIATOR,
	SLOT_FUEL_TANK,
	SLOT_WHEEL_FL,
	SLOT_WHEEL_FR,
	SLOT_WHEEL_RL,
	SLOT_WHEEL_RR,
	SLOT_DOOR_LEFT,
	SLOT_DOOR_RIGHT,
	SLOT_ROOF,
	SLOT_BUMPER,
	SLOT_ELECTRONICS,
	SLOT_CARGO,
]

## Canonical RKN & satirical effect IDs (Sections 13 & 14)
const EFFECT_SPEED_THROTTLING: StringName = &"SPEED_THROTTLING"
const EFFECT_WHITE_LIST: StringName = &"WHITE_LIST"
const EFFECT_NAVIGATION_BLOCK: StringName = &"NAVIGATION_BLOCK"
const EFFECT_ELECTRONICS_BLOCK: StringName = &"ELECTRONICS_BLOCK"
const EFFECT_GOVERNMENT_REQUEST: StringName = &"GOVERNMENT_REQUEST"
const EFFECT_INTERNET_BY_COUPON: StringName = &"INTERNET_BY_COUPON"

const EFFECT_MAX_INTEGRATION: StringName = &"MAX_INTEGRATION"
const EFFECT_GOSUSLUGI_DOWN: StringName = &"GOSUSLUGI_DOWN"
const EFFECT_UTIL_FEE: StringName = &"UTIL_FEE"
const EFFECT_DYNAMIC_FUEL_PRICE: StringName = &"DYNAMIC_FUEL_PRICE"
const EFFECT_FRAUD_CALL: StringName = &"FRAUD_CALL"
const EFFECT_IMPORT_SUBSTITUTION: StringName = &"IMPORT_SUBSTITUTION"
const EFFECT_TOLL_ROAD: StringName = &"TOLL_ROAD"
const EFFECT_TECH_WORKS: StringName = &"TECH_WORKS"
const EFFECT_RECOMMENDATION_SWAMP: StringName = &"RECOMMENDATION_SWAMP"
const EFFECT_SEAT_HEATING_SUB: StringName = &"SEAT_HEATING_SUB"
const EFFECT_PVZ_GLITCH: StringName = &"PVZ_GLITCH"
const EFFECT_INDEXATION: StringName = &"INDEXATION"
const EFFECT_DOCUMENT_CHECK: StringName = &"DOCUMENT_CHECK"

## Canonical Item / Part IDs (17 items >= 12 required)
const ITEM_FUEL_CAN: StringName = &"fuel_can"
const ITEM_REPAIR_WRENCH: StringName = &"repair_wrench"
const ITEM_BLUE_DUCT_TAPE: StringName = &"blue_duct_tape"
const ITEM_STD_ENGINE: StringName = &"std_engine"
const ITEM_TRACTOR_ENGINE: StringName = &"tractor_engine"
const ITEM_STD_BATTERY: StringName = &"std_battery"
const ITEM_OLD_NOKIA: StringName = &"old_nokia"
const ITEM_STD_RADIATOR: StringName = &"std_radiator"
const ITEM_STD_FUEL_TANK: StringName = &"std_fuel_tank"
const ITEM_DESK_FAN: StringName = &"desk_fan"
const ITEM_STD_WHEEL: StringName = &"std_wheel"
const ITEM_FRIDGE_DOOR: StringName = &"fridge_door"
const ITEM_SOVIET_CARPET: StringName = &"soviet_carpet"
const ITEM_SHOPPING_CART: StringName = &"shopping_cart"
const ITEM_DASHBOARD_ICON: StringName = &"dashboard_icon"
const ITEM_RKN_COUPON: StringName = &"rkn_coupon"
const ITEM_WHEEL_CERTIFICATE: StringName = &"wheel_certificate"
const ITEM_GRANDMA_PIROZHKI: StringName = &"grandma_pirozhki"
const ITEM_PVZ_PARCEL: StringName = &"pvz_parcel"
const ITEM_SPRAVKA_ABOUT_NO_SPRAVKA: StringName = &"spravka_no_spravka"


static func get_slot_display_name(slot_id: StringName) -> String:
	match slot_id:
		SLOT_ENGINE:
			return "Двигатель"
		SLOT_BATTERY:
			return "Аккумулятор"
		SLOT_RADIATOR:
			return "Радиатор"
		SLOT_FUEL_TANK:
			return "Топливный бак"
		SLOT_WHEEL_FL:
			return "Колесо ПЛ"
		SLOT_WHEEL_FR:
			return "Колесо ПП"
		SLOT_WHEEL_RL:
			return "Колесо ЗЛ"
		SLOT_WHEEL_RR:
			return "Колесо ЗП"
		SLOT_DOOR_LEFT:
			return "Левая дверь"
		SLOT_DOOR_RIGHT:
			return "Боковая дверь"
		SLOT_ROOF:
			return "Крыша"
		SLOT_BUMPER:
			return "Бампер"
		SLOT_ELECTRONICS:
			return "Электроника"
		SLOT_CARGO:
			return "Багажник"
		_:
			return String(slot_id)
