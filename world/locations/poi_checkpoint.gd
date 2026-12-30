class_name PoiCheckpoint
extends Node3D
## Fortified Checkpoint Arch across the highway at 5000m (Chunk 20): «Подъезд к Нормальску».
## Includes flashing amber beacons, concrete blocks, guard booth, Area3D victory trigger,
## and interactable barrier button that triggers WorldGenerator.trigger_checkpoint_victory().

const P = preload("res://world/environment/prop_factory.gd")
const Signs = preload("res://assets/textures/sign_board.gd")

var world_generator: Node = null
var _beacons: Array[OmniLight3D] = []
var _beacon_mat: StandardMaterial3D = null
var _triggered: bool = false


func build_poi(p_world_gen: Node, local_offset: Vector3) -> void:
	world_generator = p_world_gen
	name = "PoiCheckpoint_5000m"
	position = local_offset

	var concrete := P.concrete()
	var steel := P.rust(P.STEEL)
	var yellow := P.paint(P.AMBER)
	_beacon_mat = P.paint(P.AMBER, 4.2).duplicate() as StandardMaterial3D
	var beacon_mat := _beacon_mat
	var detail := P.Batch.new()
	for side: int in [-1, 1]:
		var x := 7.4 * side
		P.box(self, Vector3(1.8, 6, 2.2), Vector3(x, 2.9, 0), concrete, true)
		P.box(self, Vector3(1.4, 4.3, 0.18), Vector3(x, 3.18, 1.19), steel)
		for j: int in 5:
			P._add_box(self, Vector3(1.08, 0.24, 0.12), Vector3(x, 1.67 + 0.75 * j, 1.34), yellow, Vector3(0, 0, side * 24))
		for j: int in 3:
			P.place(self, P.create_concrete_barrier(), Vector3(side * 6.72, -0.11, 5 + j * 2.6), 90)
		for z: float in [-0.92, 0.92]:
			var apex := Vector3(x * 0.5, 9.18, z)
			for foot: float in [x, 0.0]:
				detail.span("GantryBraces", steel, Vector3(foot, 8.18, z), apex, 0.16, 0.16)
	for z: float in [-0.92, 0.92]:
		detail.block("GantryTop", steel, Vector3(8, 0.16, 0.2), Vector3(0, 9.26, z))
	P.box(self, Vector3(17.6, 0.28, 2.95), Vector3(0, 6.04, 0), yellow, true)
	P.box(self, Vector3(17.6, 2, 2.8), Vector3(0, 7.18, 0), steel, true)
	Signs.plate(self, "kpp_arch", Vector2(12.8, 1.78), Vector3(0, 7.18, 1.44))
	P.box(self, Vector3(4.4, 3.44, 4.8), Vector3(11.25, 1.58, 0), concrete, true)
	P.box(self, Vector3(4.94, 0.41, 5.34), Vector3(11.25, 3.505, 0), steel)
	P.box(self, Vector3(3.41, 1.18, 0.16), Vector3(11.25, 2.12, 2.48), P.paint(P.AMBER, 1.3))
	P.box(self, Vector3(0.16, 1.18, 3.91), Vector3(8.97, 2.12, 0), P.paint(P.AMBER, 1.3))
	for j: int in 8:
		P.box(self, Vector3(0.07, 1.43, 0.1), Vector3(9.71 + j * 0.44, 2.12, 2.61), steel)
	P.box(self, Vector3(0.31, 1.52, 0.32), Vector3(7.9, 0.66, 2), steel, true)
	P.box(self, Vector3(0.22, 0.2, 0.12), Vector3(7.9, 1.25, 2.22), P.paint(P.RED, 1))
	for i: int in 14:
		detail.add("Sandbags", P.unit("crown"), P.paint(Color("8e805e")), Vector3(1, 0.53, 0.76), Vector3(9.4 + i % 5 * 0.96 + (i / 5 % 2) * 0.4, 0.16 + i / 5 * 0.39, 3.5))
	P._add_static_box_collider(self, Vector3(4.8, 1.2, 0.95), Vector3(11.3, 0.6, 3.5))
	P._add_cylinder(self, 0.055, 0.11, 10.2, Vector3(14.55, 5, 2.1), steel)
	P._add_static_box_collider(self, Vector3(0.3, 5.0, 0.3), Vector3(14.55, 2.5, 2.1))
	for i: int in 3:
		P.box(self, Vector3(2.42, 0.49, 0.07), Vector3(15.82, 9.75 - i * 0.49, 2.1), P.paint([P.CREAM, Color("2a588e"), P.RED][i]))
	P._add_cylinder(self, 0.06, 0.18, 13.2, Vector3(12.55, 10.31, -1), steel)
	for i: int in 4:
		P.box(self, Vector3(2.4 - i * 0.42, 0.11, 0.1), Vector3(12.55, 13.8 + i * 0.82, -1), steel)
	P._add_cylinder(self, 0.38, 0.28, 0.92, Vector3(10, 4.19, 1.4), steel, 16, Vector3(65, -32, 0))
	var spot := SpotLight3D.new()
	spot.position = Vector3(9.7, 3.94, 1.94)
	spot.rotation_degrees = Vector3(-24, 148, 0)
	spot.light_color = P.CREAM
	spot.light_energy = 12
	spot.spot_range = 32
	spot.spot_angle = 20
	add_child(spot)
	P._add_cylinder(self, 0.31, 0.31, 0.1, spot.position, P.paint(P.CREAM, 3), 16, Vector3(65, -32, 0))
	detail.flush(self)
	_skyline()

	# Flashing amber beacons
	_beacons.clear()
	for bx: float in [-7.4, 0.0, 7.4]:
		var bulb := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.28
		sm.height = 0.56
		bulb.mesh = sm
		bulb.material_override = beacon_mat
		bulb.position = Vector3(bx, 8.5, 0.0)
		add_child(bulb)

		var omni := OmniLight3D.new()
		omni.position = Vector3(bx, 8.9, 1.2)
		omni.light_color = Color(1.0, 0.68, 0.16)
		omni.light_energy = 5.0
		omni.omni_range = 24.0
		add_child(omni)
		_beacons.append(omni)

	# Area3D victory trigger spanning the road under the arch
	var trig := Area3D.new()
	trig.name = "VictoryTrigger"
	trig.collision_layer = 0
	trig.collision_mask = Contracts.LAYER_VEHICLE | Contracts.LAYER_PLAYER
	var tcol := CollisionShape3D.new()
	var tshape := BoxShape3D.new()
	tshape.size = Vector3(13.0, 4.5, 8.0)
	tcol.shape = tshape
	tcol.position = Vector3(0.0, 2.25, 0.0)
	trig.add_child(tcol)
	trig.body_entered.connect(_on_victory_body_entered)
	add_child(trig)

	# Interactable checkpoint button at guard booth
	var btn_area := Area3D.new()
	btn_area.name = "CheckpointButton"
	btn_area.collision_layer = Contracts.LAYER_INTERACTABLE
	btn_area.collision_mask = 0
	btn_area.position = Vector3(7.9, 1.3, 2.0)
	var bcol := CollisionShape3D.new()
	var bshape := BoxShape3D.new()
	bshape.size = Vector3(1.2, 1.4, 1.2)
	bcol.shape = bshape
	btn_area.add_child(bcol)
	var inter := Interactable.new()
	inter.interact_id = &"checkpoint_confirm"
	inter.prompt_text = "Зафиксировать прибытие на КПП [E]"
	inter.interacted.connect(func(_actor: Node, _action: StringName) -> void:
		_fire_victory()
	)
	btn_area.add_child(inter)
	add_child(btn_area)


func _on_victory_body_entered(body: Node3D) -> void:
	if body.is_in_group("minibus") or body.is_in_group("players"):
		_fire_victory()


func _fire_victory() -> void:
	if _triggered:
		return
	_triggered = true
	var green := Color(0.24, 1.0, 0.45)
	if _beacon_mat != null:
		_beacon_mat.albedo_color = green
		_beacon_mat.emission = green
	for omni: OmniLight3D in _beacons:
		omni.light_color = green
	if world_generator != null and world_generator.has_method("trigger_checkpoint_victory"):
		world_generator.call("trigger_checkpoint_victory")


func _process(_delta: float) -> void:
	var pulse: float = 1.0 if Time.get_ticks_msec() % 1250 < 540 else 0.0
	for omni: OmniLight3D in _beacons:
		omni.light_energy = 0.3 + pulse * 8.0


func _skyline() -> void:
	var city := P.Batch.new()
	for side: int in [-1, 1]:
		for i: int in 7:
			var height := 24 + (i * 13 + side * 9) % 29
			var x := side * (59 + i * 13)
			var z := -172 - (i * 37) % 64
			city.block("Skyline", P.paint(Color("38434b")), Vector3(11, height, 12), Vector3(x, height / 2.0 - 0.4, z))
			for j: int in range(4, height - 2, 4):
				city.block("CityGlow", P.paint(P.AMBER, 1.5), Vector3(4.2, 1.3, 0.2), Vector3(x + 2 * (1 if j % 8 else -1), j, z + 6.1))
	city.flush(self, 505)
