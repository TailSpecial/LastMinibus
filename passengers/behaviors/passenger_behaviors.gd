class_name PassengerBehaviors
extends RefCounted
## Defines all 6 required satirical roadside passengers (Section 15) with Russian dialogue,
## periodic in-bus effects, drop-off conditions, and rewards.

const ID_GRANDMA: StringName = &"grandma"
const ID_UNCLE_SEREZHA: StringName = &"uncle_serezha"
const ID_CRYPTO_BRO: StringName = &"crypto_bro"
const ID_RKN_OFFICER: StringName = &"rkn_officer"
const ID_COURIER: StringName = &"courier"
const ID_STRANGE: StringName = &"strange_passenger"


static func create_passenger_data(passenger_id: StringName) -> PassengerData:
	var p := PassengerData.new()
	match passenger_id:
		ID_GRANDMA:
			p.id = ID_GRANDMA
			p.display_name = "Бабушка"
			p.description = "Везёт тележку с пирожками. Иногда лечит экипаж и просит остановить «у того забора»."
			p.behavior_id = &"grandma_pirozhki"
			p.coat_color = Color(0.54, 0.34, 0.42)
			p.hat_color = Color(0.76, 0.66, 0.56)
			p.greeting_line = "Милок, подбросишь до аптеки? Я пирожков с капустой напекла!"
			p.boarding_line = "Ой, спасибо, деточка! Только не гони, давление..."
			p.dropoff_line = "Вот тут, у столба, высади. Дай Бог здоровья и без штрафов!"
			p.desired_ride_distance_m = 1100.0
			p.reward_rubles = 120
			p.reward_item_id = Contracts.ITEM_GRANDMA_PIROZHKI
			p.tick_interval_sec = 22.0
		ID_UNCLE_SEREZHA:
			p.id = ID_UNCLE_SEREZHA
			p.display_name = "Дядя Серёжа"
			p.description = "Гаражный механик от бога. Чинит двигатель на ходу, но может случайно открутить что-нибудь лишнее."
			p.behavior_id = &"serezha_mechanic"
			p.coat_color = Color(0.24, 0.32, 0.44)
			p.hat_color = Color(0.20, 0.22, 0.25)
			p.greeting_line = "Здорово, мужики! Стучит у вас, конечно, знатно. Возьмёте?"
			p.boarding_line = "Ща послушаем, где подсасывает воздух... О, синяя изолента!"
			p.dropoff_line = "Ну, я дошёл. Если карбюратор отвалится — не пугайтесь, я его на проволочку подвязал!"
			p.desired_ride_distance_m = 1400.0
			p.reward_rubles = 180
			p.reward_item_id = Contracts.ITEM_BLUE_DUCT_TAPE
			p.tick_interval_sec = 18.0
		ID_CRYPTO_BRO:
			p.id = ID_CRYPTO_BRO
			p.display_name = "Криптоинвестор"
			p.description = "Майнит мемкоины прямо от бортового аккумулятора. Иногда делится прибылью в рублях."
			p.behavior_id = &"crypto_mining"
			p.coat_color = Color(0.18, 0.19, 0.24)
			p.hat_color = Color(0.85, 0.56, 0.16)
			p.greeting_line = "Бро, у вас есть прикуриватель? Мне нужно срочно ноду поднять!"
			p.boarding_line = "Ща-ща, памп идёт! Я подключил ферму к вашей печке, норм?"
			p.dropoff_line = "Респект, бро, вот тебе доля с эйрдропа!"
			p.desired_ride_distance_m = 1300.0
			p.reward_rubles = 320
			p.reward_item_id = Contracts.ITEM_RKN_COUPON
			p.tick_interval_sec = 16.0
		ID_RKN_OFFICER:
			p.id = ID_RKN_OFFICER
			p.display_name = "Сотрудник РКН"
			p.description = "Бюрократ в сером плаще. Периодически гасит фары и электронику «для профилактики»."
			p.behavior_id = &"rkn_inspection"
			p.coat_color = Color(0.30, 0.31, 0.34)
			p.hat_color = Color(0.16, 0.17, 0.20)
			p.greeting_line = "Гражданин, подвезите инспектора. В порядке межведомственного взаимодействия."
			p.boarding_line = "Так, фиксирую подозрительную лампочку в салоне..."
			p.dropoff_line = "Нарушений почти нет. Держите талон, в следующий раз не подведёт."
			p.desired_ride_distance_m = 1000.0
			p.reward_rubles = 250
			p.reward_item_id = Contracts.ITEM_WHEEL_CERTIFICATE
			p.tick_interval_sec = 20.0
		ID_COURIER:
			p.id = ID_COURIER
			p.display_name = "Курьер"
			p.description = "Везёт срочную посылку на 1500 м. Обещает щедрую оплату за доставку."
			p.behavior_id = &"courier_delivery"
			p.coat_color = Color(0.82, 0.58, 0.16)
			p.hat_color = Color(0.22, 0.20, 0.18)
			p.greeting_line = "Ребят, заказ горит! 1500 метров — и щедрые чаевые ваши!"
			p.boarding_line = "Отлично! Оценка 5 звёзд, только не разбейте хрупкое."
			p.dropoff_line = "Доставлено вовремя! Вот ваша доля и посылочка в подарок!"
			p.desired_ride_distance_m = 1500.0
			p.reward_rubles = 400
			p.reward_item_id = Contracts.ITEM_PVZ_PARCEL
			p.tick_interval_sec = 26.0
		ID_STRANGE:
			p.id = ID_STRANGE
			p.display_name = "Странный пассажир"
			p.description = "Молчит, пересаживается когда не смотрят, и может исчезнуть, оставив иконку или талон."
			p.behavior_id = &"strange_anomaly"
			p.coat_color = Color(0.22, 0.24, 0.26)
			p.hat_color = Color(0.12, 0.12, 0.14)
			p.greeting_line = "..."
			p.boarding_line = "..."
			p.dropoff_line = ""
			p.desired_ride_distance_m = 900.0
			p.reward_rubles = 0
			p.reward_item_id = Contracts.ITEM_DASHBOARD_ICON
			p.tick_interval_sec = 14.0
		_:
			return create_passenger_data(ID_GRANDMA)
	return p


static func get_all_ids() -> Array[StringName]:
	return [
		ID_GRANDMA,
		ID_UNCLE_SEREZHA,
		ID_CRYPTO_BRO,
		ID_RKN_OFFICER,
		ID_COURIER,
		ID_STRANGE,
	]


static func execute_periodic_tick(passenger_node: Node3D, data: PassengerData, vehicle: Node, rng: RandomNumberGenerator) -> Dictionary:
	## Runs server-authoritative periodic behavior for a riding passenger.
	## Returns { "vanish": bool, "shift_seat": bool }
	var result: Dictionary = {"vanish": false, "shift_seat": false}
	match data.behavior_id:
		&"grandma_pirozhki":
			var healed_any: bool = false
			for pl: Node in passenger_node.get_tree().get_nodes_in_group("players"):
				if is_instance_valid(pl) and pl.has_method("heal"):
					pl.call("heal", 16.0, 20.0)
					healed_any = true
			if rng.randf() < 0.45:
				var world_gen: Node = _get_world_root(passenger_node)
				if world_gen != null and is_instance_valid(vehicle) and vehicle is Node3D:
					var spawn_pos: Vector3 = (vehicle as Node3D).global_position + Vector3(0.0, 1.4, 0.0)
					world_gen.call("spawn_item_authoritative", Contracts.ITEM_GRANDMA_PIROZHKI, spawn_pos, "")
				EventBus.notification_posted.emit("БАБУШКА", "«Кушайте пирожочек, а то похудели совсем!»", "info", "ЗАБОТА")
			elif healed_any:
				EventBus.notification_posted.emit("БАБУШКА", "«Нате-ка горячего чаю из термоса.» (+16 HP)", "info", "ЧАЙ")
		&"serezha_mechanic":
			if is_instance_valid(vehicle) and vehicle.has_method("repair_vehicle"):
				var roll: float = rng.randf()
				if roll < 0.78:
					vehicle.call("repair_vehicle", 12.0, "engine", true)
					EventBus.notification_posted.emit("ДЯДЯ СЕРЁЖА", "«Подкрутил тут проволочкой — двигатель ожил!» (+12 HP)", "info", "РЕМОНТ")
				else:
					# Humorously loosens a non-essential comment or warns without bricking the bus
					EventBus.notification_posted.emit(
						"ДЯДЯ СЕРЁЖА",
						"«Ой... А откуда эта лишняя гайка? Ну, наверное, запасная!»",
						"warning",
						"МЕХАНИК"
					)
					if vehicle.has_method("apply_damage"):
						vehicle.call("apply_damage", 3.0, "Лишняя гайка дяди Серёжи", false)
		&"crypto_mining":
			if is_instance_valid(vehicle) and vehicle.has_method("drain_battery"):
				vehicle.call("drain_battery", 4.0)
			if rng.randf() < 0.65:
				var payout: int = rng.randi_range(150, 400)
				GameManager.add_rubles(payout)
				EventBus.notification_posted.emit(
					"КРИПТОИНВЕСТОР",
					"«Бро, токен $AVOS дал иксы! Держи +%d ₽.»" % payout,
					"info",
					"ПРОФИТ"
				)
			else:
				EventBus.notification_posted.emit(
					"КРИПТОИНВЕСТОР",
					"«Аккумулятор чуть подсел, но скоро туземун!»",
					"warning",
					"МАЙНИНГ"
				)
		&"rkn_inspection":
			if is_instance_valid(vehicle) and vehicle.has_method("get_telemetry"):
				var tel: Dictionary = vehicle.call("get_telemetry")
				if bool(tel.get("headlights_on", false)) and vehicle.has_method("toggle_headlights"):
					vehicle.call("toggle_headlights")
					EventBus.notification_posted.emit(
						"СОТРУДНИК РКН",
						"«Слишком яркий дальний свет. Временно деактивировано в целях безопасности.»",
						"warning",
						"РЕГЛАМЕНТ"
					)
				else:
					EventBus.notification_posted.emit(
						"СОТРУДНИК РКН",
						"«Зафиксирована корректная езда в темноте. Продолжайте движение.»",
						"info",
						"НОРМА"
					)
		&"courier_delivery":
			EventBus.notification_posted.emit(
				"КУРЬЕР",
				"«Посылка в сохранности! Везите дальше, чаевые растут!»",
				"info",
				"ЗАКАЗ"
			)
		&"strange_anomaly":
			result["shift_seat"] = true
			if rng.randf() < 0.30:
				result["vanish"] = true
				var world_gen: Node = _get_world_root(passenger_node)
				var gift: StringName = Contracts.ITEM_DASHBOARD_ICON if rng.randf() < 0.55 else Contracts.ITEM_RKN_COUPON
				if world_gen != null and is_instance_valid(vehicle) and vehicle is Node3D:
					world_gen.call("spawn_item_authoritative", gift, (vehicle as Node3D).global_position + Vector3(0.0, 1.3, 0.0), "")
				EventBus.notification_posted.emit(
					"СТРАННЫЙ ПАССАЖИР",
					"Он просто исчез из салона. На сиденье остался странный сувенир...",
					"warning",
					"АНОМАЛИЯ"
				)
	return result


static func _get_world_root(node: Node) -> Node:
	var roots: Array[Node] = node.get_tree().get_nodes_in_group("world_root")
	return roots[0] if not roots.is_empty() else null
