class_name ItemDatabase
extends RefCounted

const Pickup = preload("res://items/item_instance.gd")
const Kind = Contracts.ItemCategory
const Part = Contracts.PartType
const Rarity = Contracts.Rarity
const IDS: Array[StringName] = [
	Contracts.ITEM_FUEL_CAN, Contracts.ITEM_REPAIR_WRENCH, Contracts.ITEM_BLUE_DUCT_TAPE,
	Contracts.ITEM_STD_ENGINE, Contracts.ITEM_TRACTOR_ENGINE, Contracts.ITEM_STD_BATTERY,
	Contracts.ITEM_OLD_NOKIA, Contracts.ITEM_STD_RADIATOR, Contracts.ITEM_STD_FUEL_TANK, Contracts.ITEM_DESK_FAN,
	Contracts.ITEM_STD_WHEEL, Contracts.ITEM_FRIDGE_DOOR, Contracts.ITEM_SOVIET_CARPET,
	Contracts.ITEM_SHOPPING_CART, Contracts.ITEM_DASHBOARD_ICON, Contracts.ITEM_RKN_COUPON,
	Contracts.ITEM_WHEEL_CERTIFICATE, Contracts.ITEM_GRANDMA_PIROZHKI, Contracts.ITEM_PVZ_PARCEL,
	Contracts.ITEM_SPRAVKA_ABOUT_NO_SPRAVKA,
]


static func get_all_item_ids() -> Array[StringName]:
	return IDS.duplicate()


static func create_part(part_id: StringName) -> VehiclePartData:
	var item: ItemData = create_item(part_id)
	return item.part_data if item != null else null


static func create_item(item_id: StringName) -> ItemData:
	var item: ItemData = ItemData.new()
	item.id = item_id
	item.visual_style_id = item_id
	match item_id:
		Contracts.ITEM_FUEL_CAN:
			_define(item, "Канистра АИ-92", "Вмещает 20 л. Можно наполнить на АЗС.", Kind.FUEL, 17, 200)
			item.max_fuel_amount = 20.0
			item.fuel_amount = 20.0
		Contracts.ITEM_REPAIR_WRENCH:
			_define(item, "Гаечный ключ", "Чинит двигатель или кузов на 28 ед. Многоразовый.", Kind.TOOL, 1.4, 90)
			item.repair_amount = 28.0
		Contracts.ITEM_BLUE_DUCT_TAPE:
			_define(item, "Синяя изолента", "Временно восстанавливает 35 ед. прочности.", Kind.CONSUMABLE, 0.3, 45)
			item.repair_amount = 35.0
			item.accent_color = Color("38bfff")
			_part(item, Part.CONSUMABLE_REPAIR, [Contracts.SLOT_ENGINE, Contracts.SLOT_DOOR_LEFT,
					Contracts.SLOT_DOOR_RIGHT, Contracts.SLOT_BUMPER, Contracts.SLOT_RADIATOR], {"temporary_repair": 35.0})
		Contracts.ITEM_STD_ENGINE:
			_define(item, "Штатный двигатель", "Проверенная четвёрка. Ест бензин по паспорту.", Kind.VEHICLE_PART, 115, 450)
			_part(item, Part.ENGINE, [Contracts.SLOT_ENGINE], {"torque_mult": 1.0, "fuel_consumption_mult": 1.0})
		Contracts.ITEM_TRACTOR_ENGINE:
			_define(item, "Тракторный двигатель", "Тяга +55%, расход +60%, скорость −8%.", Kind.VEHICLE_PART, 255, 750, Rarity.RARE)
			_part(item, Part.ENGINE, [Contracts.SLOT_ENGINE], {"torque_mult": 1.55, "max_speed_mult": 0.92, "fuel_consumption_mult": 1.6})
		Contracts.ITEM_STD_BATTERY:
			_define(item, "Аккумулятор 12 В", "100 ед. заряда для стартера и фар.", Kind.VEHICLE_PART, 18, 180)
			_part(item, Part.BATTERY, [Contracts.SLOT_BATTERY], {"battery_capacity": 100.0})
		Contracts.ITEM_OLD_NOKIA:
			_define(item, "Nokia 3310", "80 ед. заряда. Защищает электронику от помех.", Kind.VEHICLE_PART, 1.5, 550, Rarity.LEGENDARY_SOVIET)
			item.is_domestic = false
			_part(item, Part.BATTERY, [Contracts.SLOT_BATTERY, Contracts.SLOT_ELECTRONICS], {"battery_capacity": 80.0, "electronics_shield": 1.0}, 999)
		Contracts.ITEM_STD_RADIATOR:
			_define(item, "Медный радиатор", "Штатное охлаждение мотора.", Kind.VEHICLE_PART, 12, 160)
			_part(item, Part.RADIATOR, [Contracts.SLOT_RADIATOR], {"cooling_bonus": 1.0})
		Contracts.ITEM_STD_FUEL_TANK:
			_define(item, "Топливный бак 70 л", "Стальной бак маршрутки на 70 литров.", Kind.VEHICLE_PART, 16, 180)
			_part(item, Part.FUEL_TANK, [Contracts.SLOT_FUEL_TANK], {"fuel_capacity": 70.0})
		Contracts.ITEM_DESK_FAN:
			_define(item, "Вентилятор «Ветерок»", "Обдув двигателя усилен на 45%.", Kind.VEHICLE_PART, 4.5, 220, Rarity.UNCOMMON)
			_part(item, Part.RADIATOR, [Contracts.SLOT_RADIATOR, Contracts.SLOT_ELECTRONICS], {"cooling_bonus": 1.45})
		Contracts.ITEM_STD_WHEEL:
			_define(item, "Запасное колесо", "Подходит на любую из четырёх ступиц.", Kind.VEHICLE_PART, 22, 140)
			_part(item, Part.WHEEL, [Contracts.SLOT_WHEEL_FL, Contracts.SLOT_WHEEL_FR, Contracts.SLOT_WHEEL_RL, Contracts.SLOT_WHEEL_RR], {"grip_mult": 1.0})
		Contracts.ITEM_FRIDGE_DOOR:
			_define(item, "Дверца ЗИЛ", "Эмаль, сталь и 45% дополнительной брони.", Kind.VEHICLE_PART, 140, 320, Rarity.RARE)
			_part(item, Part.DOOR, [Contracts.SLOT_DOOR_LEFT, Contracts.SLOT_DOOR_RIGHT, Contracts.SLOT_BUMPER], {"armor_bonus": 0.45})
		Contracts.ITEM_SOVIET_CARPET:
			_define(item, "Советский ковёр", "Броня +18%, удача +10%. Снимать обувь обязательно.", Kind.VEHICLE_PART, 14, 240, Rarity.UNCOMMON)
			_part(item, Part.ROOF, [Contracts.SLOT_ROOF, Contracts.SLOT_DOOR_LEFT, Contracts.SLOT_DOOR_RIGHT], {"armor_bonus": 0.18, "luck_bonus": 0.1})
		Contracts.ITEM_SHOPPING_CART:
			_define(item, "Тележка из универсама", "Добавляет четыре ячейки для груза.", Kind.VEHICLE_PART, 26, 210, Rarity.UNCOMMON)
			_part(item, Part.CARGO, [Contracts.SLOT_CARGO, Contracts.SLOT_ROOF], {"cargo_slots_bonus": 4})
		Contracts.ITEM_DASHBOARD_ICON:
			_define(item, "Дорожная иконка", "Удача +35%. Крепится на торпеду или крышу.", Kind.VEHICLE_PART, 0.8, 390, Rarity.RARE)
			_part(item, Part.ELECTRONICS, [Contracts.SLOT_ELECTRONICS, Contracts.SLOT_ROOF], {"luck_bonus": 0.35})
		Contracts.ITEM_RKN_COUPON:
			_define(item, "Талон на интернет", "Восстанавливает интернет и навигацию.", Kind.COUPON, 0.01, 75)
			item.counterplay_effect_id = Contracts.EFFECT_INTERNET_BY_COUPON
		Contracts.ITEM_WHEEL_CERTIFICATE:
			_define(item, "Справка о наличии колёс", "Снимает госзапрос и проверку документов.", Kind.DOCUMENT, 0.02, 60)
			item.counterplay_effect_id = Contracts.EFFECT_GOVERNMENT_REQUEST
		Contracts.ITEM_GRANDMA_PIROZHKI:
			_define(item, "Бабушкины пирожки", "Здоровье +35, выносливость +50. Ещё тёплые.", Kind.CONSUMABLE, 0.6, 55)
			item.heal_amount = 35.0
			item.stamina_amount = 50.0
		Contracts.ITEM_PVZ_PARCEL:
			_define(item, "Посылка с ПВЗ", "Чужой заказ. Хрупкое, дорогое, импортное.", Kind.PARCEL, 3.2, 120)
			item.is_domestic = false
			item.accent_color = Color("ff80ea")
		Contracts.ITEM_SPRAVKA_ABOUT_NO_SPRAVKA:
			_define(item, "Справка об отсутствии справки", "Действительна до момента выдачи.", Kind.DOCUMENT, 0.01, 1)
		_:
			return null
	return item


static func _define(item: ItemData, title: String, description: String, category: Contracts.ItemCategory,
		mass: float, value: int, rarity: Contracts.Rarity = Rarity.COMMON) -> void:
	item.display_name = title
	item.description = description
	item.category = category
	item.mass = mass
	item.is_heavy_carry = mass >= 20.0
	item.value = value
	item.rarity = rarity


static func _part(item: ItemData, kind: Contracts.PartType, slots: Array[StringName], modifiers: Dictionary,
		durability: float = 100.0) -> void:
	var part: VehiclePartData = VehiclePartData.new()
	part.id = item.id
	part.visual_style_id = item.id
	part.display_name = item.display_name
	part.description = item.description
	part.part_type = kind
	part.mass = item.mass
	part.durability = durability
	part.max_durability = durability
	part.compatible_slots = slots
	part.performance_modifiers = modifiers
	part.rarity = item.rarity
	part.value = item.value
	part.is_domestic = item.is_domestic
	item.part_data = part


static func serialize_item(item: ItemData) -> Dictionary:
	if item == null:
		return {}
	var state: Dictionary = {"id": String(item.id)}
	if item.max_fuel_amount > 0.0:
		state["fuel_amount"] = item.fuel_amount
	if item.part_data != null:
		state["durability"] = item.part_data.durability
		state["max_durability"] = item.part_data.max_durability
	return state


static func deserialize_item(state: Variant) -> ItemData:
	if state is String or state is StringName:
		return create_item(StringName(state))
	if not state is Dictionary or not state.has("id"):
		return null
	var item: ItemData = create_item(StringName(str(state["id"])))
	if item != null:
		item.fuel_amount = clampf(float(state.get("fuel_amount", item.fuel_amount)), 0.0, item.max_fuel_amount)
		if item.part_data != null:
			var part: VehiclePartData = item.part_data
			part.max_durability = maxf(1.0, float(state.get("max_durability", part.max_durability)))
			part.durability = clampf(float(state.get("durability", part.durability)), 0.0, part.max_durability)
	return item


static func spawn_world_item(parent: Node, item_id: StringName, pos: Vector3, net_id: String = "") -> Node:
	if not is_instance_valid(parent):
		return null
	# Deferred POI construction and save restoration can request the same pickup
	# in either order. The stable network ID identifies a single physical object.
	if not net_id.is_empty():
		for node: Node in parent.get_children():
			if node is Pickup and not node.is_queued_for_deletion() and (node as Pickup).net_id == net_id:
				return node
	var item: ItemData = create_item(item_id)
	if item == null:
		return null
	var pickup: Pickup = Pickup.new()
	pickup.setup(item, net_id)
	pickup.position = (parent as Node3D).to_local(pos) if parent is Node3D and parent.is_inside_tree() else pos
	parent.add_child(pickup, true)
	return pickup
