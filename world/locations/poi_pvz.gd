class_name PoiPvz
extends Node3D
## Abandoned Pickup Point («ПВЗ ОЗОН-БЕРИЗ 2034») + Soviet mosaic bus stop (Chunk 10, ~2500m).
## Spawns parcel loot and a waiting passenger (grandma or courier).

const P = preload("res://world/environment/prop_factory.gd")
const Signs = preload("res://assets/textures/sign_board.gd")
const PassengerScript = preload("res://passengers/passenger.gd")
const BehaviorsScript = preload("res://passengers/behaviors/passenger_behaviors.gd")

var chunk_idx: int = 10
var world_generator: Node = null


func build_poi(p_chunk_idx: int, p_world_gen: Node, local_offset: Vector3, rng: RandomNumberGenerator) -> void:
	chunk_idx = p_chunk_idx
	world_generator = p_world_gen
	name = "PoiPvz_%d" % chunk_idx
	position = local_offset

	P.yard(self, 32)
	var purple := P.rust(Color("994284"))
	var lilac := P.paint(Color("d579fe"), 1.2)
	var concrete := P.concrete(Color("d0c6d6"))
	P.place(self, P.create_bus_stop("ОСТАНОВКА «ПВЗ-2034»"), Vector3(3.2, 0.045, -11.15), -90)
	P.place(self, P.create_streetlamp(), Vector3(5.7, 0.045, -6.8), 180)
	for side: int in [-1, 1]:
		P.box(self, Vector3(7.2, 3.6, 0.35), Vector3(10.3, 1.845, side * 5.8), concrete, true)
		P.box(self, Vector3(0.35, 3.6, 0.54), Vector3(6.875, 1.845, side * 5.355), purple, true)
	P.box(self, Vector3(0.35, 3.6, 11.95), Vector3(14.075, 1.845, 0), concrete, true)
	P.box(self, Vector3(8.4, 0.35, 12.6), Vector3(10.5, 3.82, 0), purple, true)
	P.box(self, Vector3(0.28, 0.84, 11.95), Vector3(6.16, 3.78, 0), P.paint(Color("682d79")))
	P.box(self, Vector3(0.09, 0.11, 11.58), Vector3(5.975, 4.085, 0), lilac)
	Signs.plate(self, "pvz_banner", Vector2(9.2, 0.72), Vector3(5.99, 3.73, 0), Vector3(0, -90, 0))
	for i: int in 20:
		P._add_box(self, Vector3(1.94, 0.13, 0.56), Vector3(5.77, 2.98, -5.32 + i * 0.56), purple if i % 2 else P.paint(P.CREAM), Vector3(0, 0, 13))
	P.box(self, Vector3(0.17, 2.73, 3.75), Vector3(6.785, 1.41, -3.09), purple, true)
	P.box(self, Vector3(0.11, 1.94, 3.36), Vector3(6.645, 1.55, -3.09), P.paint(Color("618596"), 0.44))
	for z: float in [-4.02, -2.16]:
		P.box(self, Vector3(0.09, 1.94, 0.08), Vector3(6.545, 1.55, z), P.paint(P.CREAM))
	Signs.plate(self, "pvz_pickup", Vector2(1.48, 0.52), Vector3(6.56, 1.64, -3.09), Vector3(0, -90, 0))
	for z: float in [-3.4, 0, 3.4]:
		P.box(self, Vector3(0.9, 1.2, 2.8), Vector3(12.8, 0.645, z), P.rust(P.STEEL), true)
		for j: int in 4:
			P.parcel(self, Vector3(12.8, 1.245, z - 0.91 + j * 0.6))
	for x: float in [7.6, 10.1]:
		P.box(self, Vector3(1.85, 0.18, 1.6), Vector3(x, 0.135, 8), P.texture_material("wood"), true)
		for i: int in 7:
			P.parcel(self, Vector3(x - 0.38 + i % 2 * 0.76, 0.225 + (i / 4) * 0.46, 7.61 + (i / 2 % 2) * 0.68))
	P.bench(self, Vector3(3.4, 0.045, 8.6))
	P.bench(self, Vector3(3.4, 0.045, 11.1))
	P.dumpster(self, Vector3(15, 0.045, 10))
	var omni := OmniLight3D.new()
	omni.position = Vector3(9.5, 3.0, 0)
	omni.light_color = Color("f5c5ff")
	omni.light_energy = 3.2
	omni.omni_range = 14
	add_child(omni)

	# Spawn waiting passenger (Grandma at chunk 10, alternating Courier on later repeats)
	var passenger_id: StringName = BehaviorsScript.ID_GRANDMA if chunk_idx <= 12 or rng.randf() < 0.55 else BehaviorsScript.ID_COURIER
	var npc := PassengerScript.new()
	npc.setup(passenger_id)
	npc.position = Vector3(2.8, 0.05, -6.5)
	npc.rotation_degrees = Vector3(0.0, -90.0, 0.0)
	add_child(npc)

	var road_sign := P.create_road_sign("ПВЗ И ОСТАНОВКА", "ПОСЫЛКИ / ПАССАЖИРЫ", Color(0.42, 0.22, 0.52))
	road_sign.position = Vector3(1.6, -0.14, 21.0)
	add_child(road_sign)

	call_deferred("_spawn_loot_items")


func _spawn_loot_items() -> void:
	if world_generator == null or not world_generator.has_method("spawn_item_authoritative"):
		return
	var spawns: Array[Dictionary] = [
		{"id": Contracts.ITEM_PVZ_PARCEL, "offset": Vector3(11.0, 0.45, -3.2), "key": "pvz_%d_parcel" % chunk_idx},
		{"id": Contracts.ITEM_DESK_FAN, "offset": Vector3(11.2, 0.45, 0.0), "key": "pvz_%d_fan" % chunk_idx},
		{"id": Contracts.ITEM_SOVIET_CARPET, "offset": Vector3(10.4, 0.45, 3.2), "key": "pvz_%d_carpet" % chunk_idx},
		{"id": Contracts.ITEM_SHOPPING_CART, "offset": Vector3(7.6, 0.45, 2.2), "key": "pvz_%d_cart" % chunk_idx},
		{"id": Contracts.ITEM_BLUE_DUCT_TAPE, "offset": Vector3(11.0, 0.45, -1.2), "key": "pvz_%d_tape" % chunk_idx},
	]
	for sp: Dictionary in spawns:
		var net_id: String = str(sp["key"])
		var st: Dictionary = GameManager.visited_chunk_states.get(chunk_idx, {})
		var looted: Array = st.get("looted_net_ids", [])
		if looted.has(net_id):
			continue
		world_generator.call("spawn_item_authoritative", sp["id"] as StringName, to_global(sp["offset"] as Vector3), net_id)
