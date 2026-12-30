class_name EventEffects
extends RefCounted
## Gameplay effect implementations for all 15 satirical events (Section 14).

const RoadGenScript = preload("res://world/road_generator.gd")
const DeliveryRobotScript = preload("res://enemies/delivery_robot/delivery_robot.gd")


static func apply_event_effect(ev: EventData, world_generator: Node, rng: RandomNumberGenerator) -> void:
	var eff_id: StringName = ev.effect_id
	var vehicle: Node = GameManager.active_vehicle
	var entities_root: Node = _get_entities_root(world_generator)

	# Register timed/informational effect in GameManager for HUD & systems
	GameManager.apply_effect(
		eff_id,
		ev.title,
		ev.description,
		ev.duration,
		ev.counterplay_hint,
		{"event_id": String(ev.id), "severity": ev.severity}
	)

	match eff_id:
		Contracts.EFFECT_SPEED_THROTTLING:
			EventBus.notification_posted.emit(ev.title, ev.description, "danger", "ЗАМЕДЛЕНО")
		Contracts.EFFECT_WHITE_LIST:
			EventBus.notification_posted.emit(ev.title, ev.description, "warning", "СПИСОК")
		Contracts.EFFECT_MAX_INTEGRATION:
			EventBus.news_broadcast.emit("ПРИЛОЖЕНИЕ «МАКСИМУМ»", "На магнитолу автоматически установлено суперприложение «МАКСИМУМ». Удалить его можно только справкой.", "МАГНИТОЛА")
			EventBus.notification_posted.emit(ev.title, "На магнитолу установлено приложение «МАКСИМУМ»! (На управление не влияет, но громко приветствует.)", "warning", "МАКСИМУМ")
		Contracts.EFFECT_GOSUSLUGI_DOWN:
			_give_or_spawn_item(world_generator, Contracts.ITEM_SPRAVKA_ABOUT_NO_SPRAVKA)
			EventBus.notification_posted.emit(ev.title, "Госуслуги недоступны. Вам выдана «Справка об отсутствии справки».", "warning", "502 ERROR")
		Contracts.EFFECT_UTIL_FEE:
			var import_count: int = _count_foreign_parts(vehicle)
			var fee: int = mini(GameManager.rubles, 40 + import_count * 60)
			if fee > 0:
				GameManager.add_rubles(-fee)
			EventBus.notification_posted.emit(ev.title, "Утильсбор повышен на импортные детали! Удержано %d ₽." % fee, "warning", "УТИЛЬСБОР")
		Contracts.EFFECT_DYNAMIC_FUEL_PRICE:
			EventBus.notification_posted.emit(ev.title, "Включено динамическое ценообразование: чем меньше бензина в баке, тем дороже литр на АЗС!", "warning", "АЖИОТАЖ")
		Contracts.EFFECT_FRAUD_CALL:
			EventBus.notification_posted.emit(
				"ЗВОНОК СЛУЖБЫ БЕЗОПАСНОСТИ",
				"«Здравствуйте, это неизвестный сотрудник безопасности маршрутки! Продиктуйте код с приборной панели для спасения карбюратора!»",
				"info",
				"ЗВОНОК"
			)
		Contracts.EFFECT_IMPORT_SUBSTITUTION:
			var roll: float = rng.randf_range(0.85, 1.25)
			if is_instance_valid(vehicle) and vehicle.has_method("repair_vehicle") and roll >= 1.0:
				vehicle.call("repair_vehicle", 8.0, "auto", true)
				EventBus.notification_posted.emit(ev.title, "Местный аналог оказался удачным! Временный прирост прочности +8 ед.", "info", "АНАЛОГ+")
			else:
				_give_or_spawn_item(world_generator, Contracts.ITEM_BLUE_DUCT_TAPE)
				EventBus.notification_posted.emit(ev.title, "Деталь предложена к замене на отечественный аналог. В комплекте выдана синяя изолента.", "warning", "АНАЛОГ")
		Contracts.EFFECT_TOLL_ROAD:
			_spawn_toll_barrier_ahead(world_generator, entities_root)
			EventBus.notification_posted.emit(ev.title, "Впереди установлен автоматический шлагбаум ООО «Платный Воздух» (50 ₽ или объезд).", "warning", "ПЛАТНО")
		Contracts.EFFECT_TECH_WORKS:
			if is_instance_valid(vehicle) and vehicle.has_method("get_telemetry") and vehicle.has_method("toggle_headlights"):
				var tel: Dictionary = vehicle.call("get_telemetry")
				if bool(tel.get("headlights_on", false)):
					vehicle.call("toggle_headlights")
			EventBus.notification_posted.emit(ev.title, "Ведутся технические работы! Навигатор временно показывает неверное направление.", "warning", "ТЕХРАБОТЫ")
		Contracts.EFFECT_RECOMMENDATION_SWAMP:
			EventBus.notification_posted.emit(ev.title, "Рекомендательные алгоритмы советуют свернуть в ближайшее болото! Не верьте стрелке.", "warning", "АЛГОРИТМ")
		Contracts.EFFECT_SEAT_HEATING_SUB:
			var sub_fee: int = 35
			if GameManager.rubles >= sub_fee:
				GameManager.add_rubles(-sub_fee)
				EventBus.notification_posted.emit(ev.title, "Продлена подписка на подогрев сидений (-%d ₽)." % sub_fee, "info", "ПОДПИСКА")
			else:
				EventBus.notification_posted.emit(ev.title, "Подписка не оплачена: подогрев сидений переведён в бесплатный режим «Зима».", "warning", "ОТКЛЮЧЕНО")
		Contracts.EFFECT_PVZ_GLITCH:
			_spawn_pvz_parcels_ahead(world_generator, rng)
			EventBus.notification_posted.emit(ev.title, "Сбой в ПВЗ! Прямо на трассу высыпались десятки случайных посылок!", "info", "СБОЙ ПВЗ")
		Contracts.EFFECT_INDEXATION:
			EventBus.notification_posted.emit(ev.title, "Проведена срочная индексация! Цены на АЗС и в точках обслуживания выросли на 35%.", "warning", "ИНДЕКСАЦИЯ")
		Contracts.EFFECT_DOCUMENT_CHECK:
			_spawn_delivery_robot(world_generator, entities_root)
			EventBus.notification_posted.emit(ev.title, "К маршрутке спешит робот-проверяющий! Готовьте справку о колёсах.", "danger", "ПРОВЕРКА")
		_:
			EventBus.notification_posted.emit(ev.title, ev.description, "info", "СОБЫТИЕ")


static func spawn_emergency_aid(world_generator: Node) -> void:
	## Anti-softlock humanitarian supply drop ahead on the road when crew is low on fuel/HP.
	var vehicle: Node = GameManager.active_vehicle
	if not is_instance_valid(vehicle) or not (vehicle is Node3D):
		return
	if world_generator == null or not world_generator.has_method("spawn_item_authoritative"):
		return
	var v_pos: Vector3 = (vehicle as Node3D).global_position
	var drop_z: float = v_pos.z - 22.0
	var cx: float = float(world_generator.call("get_road_center_x", drop_z))
	world_generator.call("spawn_item_authoritative", Contracts.ITEM_FUEL_CAN, Vector3(cx + 2.5, 0.45, drop_z), "")
	world_generator.call("spawn_item_authoritative", Contracts.ITEM_BLUE_DUCT_TAPE, Vector3(cx + 3.6, 0.45, drop_z - 1.2), "")
	EventBus.notification_posted.emit(
		"ГУМАНИТАРНАЯ ПОМОЩЬ",
		"ООО «Авось Доедем» сбросило канистру и синюю изоленту впереди по обочине!",
		"info",
		"СПАСЕНИЕ"
	)


static func _spawn_toll_barrier_ahead(world_generator: Node, entities_root: Node) -> void:
	var vehicle: Node = GameManager.active_vehicle
	if not is_instance_valid(vehicle) or not (vehicle is Node3D) or entities_root == null:
		return
	var drop_z: float = (vehicle as Node3D).global_position.z - 55.0
	var cx: float = float(world_generator.call("get_road_center_x", drop_z))
	var barrier: Node3D = RoadGenScript.create_toll_barrier(Vector3(cx, 0.0, drop_z), 0.0)
	entities_root.add_child(barrier)


static func _spawn_pvz_parcels_ahead(world_generator: Node, rng: RandomNumberGenerator) -> void:
	var vehicle: Node = GameManager.active_vehicle
	if not is_instance_valid(vehicle) or not (vehicle is Node3D):
		return
	if world_generator == null or not world_generator.has_method("spawn_item_authoritative"):
		return
	var drop_z_base: float = (vehicle as Node3D).global_position.z - 32.0
	var loot_pool: Array[StringName] = [
		Contracts.ITEM_PVZ_PARCEL,
		Contracts.ITEM_GRANDMA_PIROZHKI,
		Contracts.ITEM_RKN_COUPON,
		Contracts.ITEM_BLUE_DUCT_TAPE,
		Contracts.ITEM_FUEL_CAN,
	]
	for i: int in range(8):
		var z_p: float = drop_z_base - float(i) * 3.2
		var cx: float = float(world_generator.call("get_road_center_x", z_p))
		var item_id: StringName = Contracts.ITEM_PVZ_PARCEL if i % 2 == 0 else loot_pool[rng.randi() % loot_pool.size()]
		world_generator.call("spawn_item_authoritative", item_id, Vector3(cx + rng.randf_range(-3.6, 3.6), 0.55, z_p), "")


static func _give_or_spawn_item(world_generator: Node, item_id: StringName) -> void:
	var item_db_path: String = "res://items/item_database.gd"
	if is_instance_valid(GameManager.local_player) and GameManager.local_player.has_method("receive_item") and ResourceLoader.exists(item_db_path):
		var db_script: Resource = load(item_db_path)
		if db_script is Script and db_script.has_method("create_item"):
			var item: Variant = db_script.call("create_item", item_id)
			if item is ItemData and bool(GameManager.local_player.call("receive_item", item)):
				return
	if world_generator != null and world_generator.has_method("spawn_item_authoritative") and is_instance_valid(GameManager.active_vehicle) and GameManager.active_vehicle is Node3D:
		var pos: Vector3 = (GameManager.active_vehicle as Node3D).global_position + Vector3(2.2, 0.8, -1.5)
		world_generator.call("spawn_item_authoritative", item_id, pos, "")


static func _count_foreign_parts(vehicle: Node) -> int:
	if not is_instance_valid(vehicle) or not vehicle.has_method("get_all_installed_parts"):
		return 0
	var parts: Dictionary = vehicle.call("get_all_installed_parts")
	var count: int = 0
	for p: Variant in parts.values():
		if p is VehiclePartData and not (p as VehiclePartData).is_domestic:
			count += 1
	return count


static func _spawn_delivery_robot(world_generator: Node, entities_root: Node) -> void:
	var vehicle: Node = GameManager.active_vehicle
	if not is_instance_valid(vehicle) or not (vehicle is Node3D) or entities_root == null:
		return
	var v_pos: Vector3 = (vehicle as Node3D).global_position
	var rover := DeliveryRobotScript.new()
	rover.name = "DeliveryRobot_%d" % Time.get_ticks_msec()
	rover.position = Vector3(v_pos.x + 14.0, 0.05, v_pos.z - 12.0)
	entities_root.add_child(rover)


static func _get_entities_root(world_generator: Node) -> Node:
	if world_generator != null and world_generator.has_node("Entities"):
		return world_generator.get_node("Entities")
	return world_generator
