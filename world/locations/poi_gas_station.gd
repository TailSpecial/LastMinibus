class_name PoiGasStation
extends Node3D
## Abandoned Soviet/2034 Gas Station pull-off on the right side of the highway (Chunk 4, ~1000m).
## Features rusted canopy, interactive fuel pump (reflects EFFECT_DYNAMIC_FUEL_PRICE!),
## kiosk building, and loot spawns.

const P = preload("res://world/environment/prop_factory.gd")
const Signs = preload("res://assets/textures/sign_board.gd")

const BASE_PRICE_PER_LITER: int = 8
const DYNAMIC_PRICE_PER_LITER: int = 18
const REFUEL_BATCH_LITERS: float = 10.0

var chunk_idx: int = 4
var world_generator: Node = null


func build_poi(p_chunk_idx: int, p_world_gen: Node, local_offset: Vector3, rng: RandomNumberGenerator) -> void:
	chunk_idx = p_chunk_idx
	world_generator = p_world_gen
	name = "PoiGasStation_%d" % chunk_idx
	position = local_offset

	P.yard(self, 34)
	var red := P.rust(P.RED)
	var glow := P.paint(P.AMBER, 2.2)
	var white := P.paint(P.CREAM)
	var steel := P.paint(P.STEEL)
	P.box(self, Vector3(10, 0.62, 14), Vector3(5.2, 4.65, 0), red, true)
	P.box(self, Vector3(10.16, 0.17, 14.16), Vector3(5.2, 5.045, 0), white)
	Signs.plate(self, "azs_canopy", Vector2(9.6, 0.56), Vector3(0.16, 4.65, 0), Vector3(0, -90, 0))
	for x: float in [1.4, 9.0]:
		for z: float in [-5.4, 5.4]:
			P.box(self, Vector3(0.42, 4.295, 0.42), Vector3(x, 2.1925, z), white, true)
		P.box(self, Vector3(0.46, 0.12, 6), Vector3(x, 4.28, 0), glow)
	var omni := OmniLight3D.new()
	omni.position = Vector3(5.2, 3.8, 0)
	omni.light_color = P.AMBER
	omni.light_energy = 4
	omni.omni_range = 18
	add_child(omni)
	P.box(self, Vector3(1.2, 0.2, 5), Vector3(5.2, 0.145, 0), P.concrete(), true)
	var hoses := P.Batch.new()
	for side: int in [-1, 1]:
		var z := side * 1.15
		P.box(self, Vector3(0.66, 1.78, 0.92), Vector3(5.2, 1.135, z), red, true)
		P.box(self, Vector3(0.82, 0.28, 1.1), Vector3(5.2, 2.165, z), white)
		P.box(self, Vector3(0.08, 0.46, 0.76), Vector3(4.83, 1.63, z), steel)
		Signs.plate(self, "azs_pump_92" if side > 0 else "azs_pump_inf", Vector2(0.70, 0.42), Vector3(4.77, 1.63, z), Vector3(0, -90, 0))
		var prev := Vector3(5.2, 1.89, z + 0.46)
		for j: int in range(1, 13):
			var t := j / 12.0
			var pt := Vector3(5.2 - t * 0.43, 1.89 - sin(t * PI) * 1.07 - t * 0.65, z + 0.46 + sin(t * PI) * 0.47)
			hoses.span("PumpHoses", P.paint(P.BLACK), prev, pt, 0.052, 0.052)
			prev = pt
		P._add_box(self, Vector3(0.1, 0.32, 0.14), prev, P.paint(P.AMBER), Vector3(-32, 0, 0))
		P._add_cylinder(self, 0.19, 0.25, 0.94, Vector3(5.2, 0.515, side * 3.07), P.concrete())
		P._add_static_box_collider(self, Vector3(0.52, 0.96, 0.52), Vector3(5.2, 0.515, side * 3.07))
	hoses.flush(self, 120)
	var pump_area := Area3D.new()
	pump_area.name = "FuelPumpArea"
	pump_area.collision_layer = Contracts.LAYER_INTERACTABLE
	pump_area.collision_mask = 0
	pump_area.position = Vector3(5.2, 1.15, 0.0)
	var pcol := CollisionShape3D.new()
	var pshape := BoxShape3D.new()
	pshape.size = Vector3(2.2, 2.0, 4.0)
	pcol.shape = pshape
	pump_area.add_child(pcol)
	var pump_int := Interactable.new()
	pump_int.interact_id = &"azs_fuel_pump"
	pump_int.target_node_path = NodePath("../..")
	pump_area.add_child(pump_int)
	add_child(pump_area)


	P.box(self, Vector3(6.5, 3.2, 8), Vector3(13.5, 1.645, 0), P.concrete(), true)
	P.box(self, Vector3(7, 0.3, 8.6), Vector3(13.5, 3.395, 0), red)
	P.box(self, Vector3(0.12, 1.24, 4.2), Vector3(10.19, 1.72, 0), glow)
	P.box(self, Vector3(0.68, 0.15, 4.55), Vector3(9.91, 1.025, 0), steel)
	for z: int in [-1, 1]:
		P.box(self, Vector3(0.09, 1.24, 0.1), Vector3(10.085, 1.72, z), steel)
	Signs.plate(self, "azs_kiosk", Vector2(4.2, 0.72), Vector3(10.21, 2.75, 0), Vector3(0, -90, 0))
	P.box(self, Vector3(3.9, 6.4, 0.48), Vector3(2.4, 3.245, 13.8), steel, true)
	P.box(self, Vector3(4.1, 0.84, 0.62), Vector3(2.4, 6.865, 13.8), red)
	Signs.plate(self, "azs_totem_head", Vector2(3.8, 0.78), Vector3(2.4, 6.865, 14.13))
	Signs.plate(self, "azs_totem_prices", Vector2(3.5, 2.05), Vector3(2.4, 4.79, 14.07))
	for y: float in [3.65, 5.86]:
		P.box(self, Vector3(3.55, 0.12, 0.09), Vector3(2.4, y, 14.085), glow)
	P.box(self, Vector3(0.85, 1.68, 1.12), Vector3(12, 0.885, -7.9), red, true)
	Signs.plate(self, "azs_air", Vector2(0.92, 0.44), Vector3(11.55, 1.32, -7.9), Vector3(0, -90, 0))
	P._add_cylinder(self, 0.26, 0.26, 0.13, Vector3(11.51, 0.82, -7.9), white, 16, Vector3(0, 0, 90))
	P._add_cylinder(self, 0.28, 0.23, 0.86, Vector3(9.64, 0.475, 6.52), steel)
	P._add_static_box_collider(self, Vector3(0.60, 0.88, 0.60), Vector3(9.64, 0.475, 6.52))
	P.place(self, P.create_car_wreck(rng), Vector3(13.2, 0.045, 10.1), -32)
	for i: int in 3:
		P.barrel(self, Vector3(16, 0.045, -7 + i * 0.79), P.RED if i % 2 else P.STEEL)
	P.barrel(self, Vector3(16, 0.985, -7), P.STEEL)
	P.place(self, P.create_road_sign("АЗС СПРАВА", "ТОПЛИВО / КИОСК", Color("39705c")), Vector3(1, -0.15, 25))
	call_deferred("_spawn_loot_items")


func _spawn_loot_items() -> void:
	if world_generator == null or not world_generator.has_method("spawn_item_authoritative"):
		return
	var spawns: Array[Dictionary] = [
		{"id": Contracts.ITEM_FUEL_CAN, "offset": Vector3(8.5, 0.35, -3.6), "key": "azs_%d_fuel" % chunk_idx},
		{"id": Contracts.ITEM_OLD_NOKIA, "offset": Vector3(9.8, 0.35, 1.6), "key": "azs_%d_nokia" % chunk_idx},
		{"id": Contracts.ITEM_RKN_COUPON, "offset": Vector3(9.8, 0.35, 3.2), "key": "azs_%d_coupon" % chunk_idx},
		{"id": Contracts.ITEM_GRANDMA_PIROZHKI, "offset": Vector3(9.4, 0.35, -1.2), "key": "azs_%d_pirozhki" % chunk_idx},
	]
	for sp: Dictionary in spawns:
		var net_id: String = str(sp["key"])
		if _is_looted(net_id):
			continue
		world_generator.call("spawn_item_authoritative", sp["id"] as StringName, to_global(sp["offset"] as Vector3), net_id)


func _is_looted(net_id: String) -> bool:
	var st: Dictionary = GameManager.visited_chunk_states.get(chunk_idx, {})
	var looted: Array = st.get("looted_net_ids", [])
	return looted.has(net_id)


func _get_price_per_liter() -> int:
	var price: float = float(BASE_PRICE_PER_LITER)
	if GameManager.has_effect(Contracts.EFFECT_DYNAMIC_FUEL_PRICE):
		var ratio: float = 0.5
		if is_instance_valid(GameManager.active_vehicle) and GameManager.active_vehicle.has_method("get_telemetry"):
			var tel: Dictionary = GameManager.active_vehicle.call("get_telemetry")
			var max_f: float = maxf(1.0, float(tel.get("max_fuel", 70.0)))
			ratio = clampf(float(tel.get("fuel", 10.0)) / max_f, 0.0, 1.0)
		# Less fuel in tank -> higher dynamic surge price (10..24 RUB/L)
		price = lerpf(24.0, 10.0, ratio)
	if GameManager.has_effect(Contracts.EFFECT_INDEXATION):
		price *= 1.35
	return maxi(1, int(round(price)))


func get_interact_prompt(_actor: Node, _id: StringName) -> String:
	var price: int = _get_price_per_liter()
	var total_cost: int = price * int(REFUEL_BATCH_LITERS)
	var tag: String = " (АЖИОТАЖ!)" if GameManager.has_effect(Contracts.EFFECT_DYNAMIC_FUEL_PRICE) else ""
	return "Заправить +10 л (%d ₽)%s [E]" % [total_cost, tag]


func can_interact_with(_actor: Node, _id: StringName) -> bool:
	return true


func on_interact(_actor: Node, _id: StringName, _action: StringName) -> bool:
	var vehicle: Node = GameManager.active_vehicle
	if not is_instance_valid(vehicle) or not vehicle.has_method("try_refuel"):
		EventBus.notification_posted.emit("АЗС", "Подгоните маршрутку ближе к колонке!", "warning", "ДАЛЕКО")
		return false
	if vehicle is Node3D and (vehicle as Node3D).global_position.distance_to(to_global(Vector3(5.2, 0.0, 0.0))) > 20.0:
		EventBus.notification_posted.emit("АЗС", "Маршрутка слишком далеко от колонки (нужно < 20 м).", "warning", "ДАЛЕКО")
		return false

	var price: int = _get_price_per_liter()
	var cost: int = price * int(REFUEL_BATCH_LITERS)
	if GameManager.rubles < cost:
		# Allow emergency small pity refuel so player isn't softlocked
		if GameManager.rubles >= price * 2:
			var partial_l: float = float(GameManager.rubles / price)
			var filled: float = float(vehicle.call("try_refuel", partial_l))
			if filled > 0.1:
				GameManager.add_rubles(-int(round(filled * float(price))))
				EventBus.sfx_requested.emit(&"refuel", to_global(Vector3(5.2, 1.0, 0.0)))
				EventBus.notification_posted.emit("АЗС", "Залито %.1f л на последние деньги." % filled, "info", "БЕНЗИН")
				return true
		EventBus.notification_posted.emit("НЕДОСТАТОЧНО РУБЛЕЙ", "Нужно %d ₽ за 10 л. Ищите канистры в киоске!" % cost, "warning", "ПУСТО")
		return false

	var actually_filled: float = float(vehicle.call("try_refuel", REFUEL_BATCH_LITERS))
	if actually_filled <= 0.1:
		EventBus.notification_posted.emit("АЗС", "Бак уже полон!", "info", "ПОЛНЫЙ")
		return false
	var actual_cost: int = int(round(actually_filled * float(price)))
	GameManager.add_rubles(-actual_cost)
	EventBus.sfx_requested.emit(&"refuel", to_global(Vector3(5.2, 1.0, 0.0)))
	EventBus.notification_posted.emit("ЗАПРАВКА", "Залито %.1f л за %d ₽." % [actually_filled, actual_cost], "info", "ГОТОВО")
	return true
