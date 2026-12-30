class_name PoiGarages
extends Node3D
## Concrete Garage Co-op + Distant Soviet Panel House + Bus Stop (Chunk 15, ~3750m).
## High-value improvised vehicle parts and waiting passenger (uncle_serezha or crypto_bro).

const P = preload("res://world/environment/prop_factory.gd")
const Signs = preload("res://assets/textures/sign_board.gd")
const PassengerScript = preload("res://passengers/passenger.gd")
const BehaviorsScript = preload("res://passengers/behaviors/passenger_behaviors.gd")

var chunk_idx: int = 15
var world_generator: Node = null


func build_poi(p_chunk_idx: int, p_world_gen: Node, local_offset: Vector3, rng: RandomNumberGenerator) -> void:
	chunk_idx = p_chunk_idx
	world_generator = p_world_gen
	name = "PoiGarages_%d" % chunk_idx
	position = local_offset

	P.yard(self, 39)
	var concrete := P.concrete()
	var steel := P.paint(P.STEEL)
	var paints := [Color("6089a3"), Color("a7513e"), Color("5b8371"), Color("a69145"), Color("77564c")]
	for i: int in 5:
		var z := (i - 2) * 6.4
		var door := P.rust(paints[i])
		for side: int in [-1, 1]:
			P.box(self, Vector3(6.6, 3.2, 0.35), Vector3(13.5, 1.645, z + side * 2.725), concrete, true)
		P.box(self, Vector3(0.35, 3.2, 5.1), Vector3(16.625, 1.645, z), concrete, true)
		P.box(self, Vector3(0.35, 0.61, 5.1), Vector3(10.375, 2.94, z), concrete)
		P.box(self, Vector3(7.22, 0.25, 6.18), Vector3(13.5, 3.37, z), P.rust(P.STEEL))
		Signs.plate(self, "gsk_0%d" % (i + 1), Vector2(0.76, 0.54), Vector3(10.17, 2.94, z), Vector3(0, -90, 0))
		if i == 2:
			continue
		for side: int in [-1, 1]:
			var dz := z + side * 1.285
			P.box(self, Vector3(0.18, 2.59, 2.53), Vector3(10.29, 1.34, dz), door, true)
			for y: float in [0.46, 2.12]:
				P.box(self, Vector3(0.09, 0.14, 0.59), Vector3(10.155, y, z + side * 2.21), steel)
			P.box(self, Vector3(0.13, 0.38, 0.09), Vector3(10.135, 1.09, z + side * 0.21), steel)
	# Open bay 03, with tire rack and a suspended chain block.
	P.box(self, Vector3(1.02, 0.9, 3.9), Vector3(15.8, 0.495, 0), P.texture_material("wood"), true)
	P.box(self, Vector3(0.24, 0.17, 3.1), Vector3(15.8, 3.16, 0), P.paint(P.AMBER, 2.6))
	for z: float in [-1.5, 1.5]:
		P.box(self, Vector3(0.19, 2.58, 0.19), Vector3(12.15, 1.335, z), P.rust(P.RED), true)
	P.box(self, Vector3(0.33, 0.23, 3.5), Vector3(12.15, 2.74, 0), P.rust(P.RED))
	for i: int in 9:
		P._add_cylinder(self, 0.04, 0.04, 0.115, Vector3(12.15, 2.5675 - i * 0.115, 0.04 * (i % 2)), steel)
	P.box(self, Vector3(0.3, 0.3, 0.27), Vector3(12.15, 1.44, 0), P.paint(P.AMBER))
	P.box(self, Vector3(1.12, 0.2, 1.02), Vector3(14.1, 0.145, 1.91), steel, true)
	P.tires(self, Vector3(14.1, 0.245, 1.91), 5)
	P.tires(self, Vector3(8.7, 0.045, -15.8), 3)
	for i: int in 6:
		P._add_box(self, Vector3(1.76, 0.13, 0.34), Vector3(10.4, 0.12 + i * 0.14, -17.5), P.rust(), Vector3(0, i * 29, 0))
	P._add_static_box_collider(self, Vector3(1.85, 0.95, 1.85), Vector3(10.4, 0.48, -17.5))
	P.place(self, P.create_panel_building(rng, 5, 26), Vector3(32, -0.23, 0), -90)
	P.place(self, P.create_bus_stop("ГСК «СОЮЗ-2034»"), Vector3(3.2, 0.045, 12.1), -90)
	P.place(self, P.create_streetlamp(), Vector3(6.2, 0.045, 13.2), 180)

	# Waiting passenger (Uncle Serezha at chunk 15, alternating Crypto Bro later)
	var passenger_id: StringName = BehaviorsScript.ID_UNCLE_SEREZHA if chunk_idx <= 17 or rng.randf() < 0.6 else BehaviorsScript.ID_CRYPTO_BRO
	var npc := PassengerScript.new()
	npc.setup(passenger_id)
	npc.position = Vector3(2.2, 0.05, 6.2)
	npc.rotation_degrees = Vector3(0.0, -90.0, 0.0)
	add_child(npc)

	var road_sign := P.create_road_sign("ГАРАЖНЫЙ КООПЕРАТИВ", "ЗАПЧАСТИ / МЕХАНИК", Color(0.28, 0.36, 0.44))
	road_sign.position = Vector3(1.6, -0.14, 24.0)
	add_child(road_sign)

	call_deferred("_spawn_loot_items")


func _spawn_loot_items() -> void:
	if world_generator == null or not world_generator.has_method("spawn_item_authoritative"):
		return
	var spawns: Array[Dictionary] = [
		{"id": Contracts.ITEM_TRACTOR_ENGINE, "offset": Vector3(8.2, 0.5, -8.5), "key": "gsk_%d_tractor" % chunk_idx},
		{"id": Contracts.ITEM_FRIDGE_DOOR, "offset": Vector3(8.4, 0.5, -3.2), "key": "gsk_%d_fridge" % chunk_idx},
		{"id": Contracts.ITEM_DASHBOARD_ICON, "offset": Vector3(8.6, 0.5, 2.2), "key": "gsk_%d_icon" % chunk_idx},
		{"id": Contracts.ITEM_STD_WHEEL, "offset": Vector3(8.0, 0.5, 5.2), "key": "gsk_%d_wheel" % chunk_idx},
		{"id": Contracts.ITEM_FUEL_CAN, "offset": Vector3(7.6, 0.5, -5.8), "key": "gsk_%d_fuel" % chunk_idx},
	]
	for sp: Dictionary in spawns:
		var net_id: String = str(sp["key"])
		var st: Dictionary = GameManager.visited_chunk_states.get(chunk_idx, {})
		var looted: Array = st.get("looted_net_ids", [])
		if looted.has(net_id):
			continue
		world_generator.call("spawn_item_authoritative", sp["id"] as StringName, to_global(sp["offset"] as Vector3), net_id)
