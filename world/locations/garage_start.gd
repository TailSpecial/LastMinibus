class_name GarageStart
extends Node3D
## Enclosed 3-wall + roof Soviet concrete starting garage centered near z = 0.
## Opens straight onto the highway along -Z. Spawns essential starter items via WorldGenerator.

const P = preload("res://world/environment/prop_factory.gd")
const Signs = preload("res://assets/textures/sign_board.gd")

var world_generator: Node = null
var _gate_panel: Node3D = null
var _gate_collider: StaticBody3D = null
var _gate_open: bool = true


func build_garage(p_world_generator: Node) -> void:
	world_generator = p_world_generator
	name = "GarageStart"

	var concrete := P.concrete()
	var steel_mat := P.rust(P.STEEL)
	var rust_mat := P.rust(Color("955645"))
	var yellow_mat := P.paint(P.AMBER)
	var lamp_mat := P.paint(Color("ffe09c"), 3)
	var height := 5.5

	# Floor ends at the doorway. One solid collision slab bridges the recessed inspection grate.
	var floor_mat := P.concrete(Color("787979"))
	P._add_static_box_collider(self, Vector3(12, 0.26, 14.2), Vector3(0, -0.05, 0.6))
	for side: int in [-1, 1]:
		P.box(self, Vector3(5.3, 0.26, 14.2), Vector3(side * 3.35, -0.05, 0.6), floor_mat)
		P.box(self, Vector3(1.4, 0.26, 4.1), Vector3(0, -0.05, 0.6 + side * 5.05), floor_mat)
	P.box(self, Vector3(1.4, 0.1, 6), Vector3(0, -0.01, 0.6), P.paint(P.BLACK))
	var batch := P.Batch.new()
	for i: int in 40:
		batch.block("InspectionGrate", steel_mat, Vector3(1.4, 0.04, 0.095), Vector3(0, 0.06, -2.325 + i * 0.15))
	P.box(self, Vector3(11.8, 5.42, 0.4), Vector3(0, 2.79, 7.5), concrete, true)
	for side: int in [-1, 1]:
		P.box(self, Vector3(0.4, 5.42, 13.4), Vector3(side * 5.7, 2.79, 0.6), concrete, true)
		P.box(self, Vector3(2.4, 4.07, 0.4), Vector3(side * 4.7, 2.115, -6.3), concrete, true)
	P.box(self, Vector3(11.8, 1.35, 0.4), Vector3(0, 4.825, -6.3), concrete, true)
	P.box(self, Vector3(12.4, 0.35, 14.8), Vector3(0, 5.675, 0.6), concrete, true)
	for z: float in [-4.7, 0.6, 5.9]:
		batch.block("TieBeam", steel_mat, Vector3(11, 0.13, 0.19), Vector3(0, 4.59, z))
		for i: int in 10:
			var a := Vector3(-5.4 + i * 1.08, 4.68 if i % 2 else 5.45, z)
			var b := Vector3(a.x + 1.08, 5.45 if i % 2 else 4.68, z)
			batch.span("Truss", steel_mat, a, b, 0.085, 0.085)
	for x: float in [-3.6, 3.6]:
		for i: int in 24:
			var z := -6.0 + i * 0.55
			batch.span("HangingCables", P.paint(P.BLACK), Vector3(x, 4.66 - absf(sin(i * PI / 8)) * 0.73, z), Vector3(x, 4.66 - absf(sin((i + 1) * PI / 8)) * 0.73, z + 0.55), 0.043, 0.043)
	batch.flush(self, 135, true)

	# Roll-up gate (defaults OPEN so players can immediately drive straight onto highway)
	_gate_panel = Node3D.new()
	_gate_panel.name = "RollupGate"
	_gate_panel.position = Vector3(0.0, 4.15, -6.3)
	var gate_mesh := MeshInstance3D.new()
	var gbox := BoxMesh.new()
	gbox.size = Vector3(6.98, 4.07, 0.14)
	gate_mesh.mesh = gbox
	gate_mesh.material_override = rust_mat
	gate_mesh.position = Vector3(0.0, -2.035, 0.0)
	_gate_panel.add_child(gate_mesh)
	add_child(_gate_panel)

	_gate_collider = StaticBody3D.new()
	_gate_collider.collision_layer = 0
	_gate_collider.collision_mask = 0
	var gcol := CollisionShape3D.new()
	var gshape := BoxShape3D.new()
	gshape.size = Vector3(6.98, 4.07, 0.2)
	gcol.shape = gshape
	gcol.position = Vector3(0.0, 2.115, -6.3)
	_gate_collider.add_child(gcol)
	add_child(_gate_collider)
	_apply_gate_state(true)

	# Gate switch button beside right pillar
	var sw_area := Area3D.new()
	sw_area.name = "GateSwitch"
	sw_area.collision_layer = Contracts.LAYER_INTERACTABLE
	sw_area.collision_mask = 0
	sw_area.position = Vector3(3.95, 1.35, -6.04)
	var sw_col := CollisionShape3D.new()
	var sw_shape := BoxShape3D.new()
	sw_shape.size = Vector3(0.55, 0.65, 0.55)
	sw_col.shape = sw_shape
	sw_area.add_child(sw_col)
	var sw_box := MeshInstance3D.new()
	var sw_mesh := BoxMesh.new()
	sw_mesh.size = Vector3(0.24, 0.34, 0.12)
	sw_box.mesh = sw_mesh
	sw_box.material_override = yellow_mat
	sw_area.add_child(sw_box)
	var sw_int := Interactable.new()
	sw_int.interact_id = &"garage_gate_toggle"
	sw_int.prompt_text = "Открыть / закрыть ворота [E]"
	sw_int.interacted.connect(func(_actor: Node, _action: StringName) -> void:
		EventBus.sfx_requested.emit(&"door_slide", Vector3(0.0, 2.0, -6.3))
		_apply_gate_state(not _gate_open)
	)
	sw_area.add_child(sw_int)
	add_child(sw_area)

	# Warm hanging tungsten lamps
	for lz: float in [-2.0, 3.2]:
		P._add_cylinder(self, 0.025, 0.025, 0.45, Vector3(0, 5.275, lz), steel_mat)
		var shade := MeshInstance3D.new()
		var smesh := CylinderMesh.new()
		smesh.top_radius = 0.08
		smesh.bottom_radius = 0.32
		smesh.height = 0.24
		shade.mesh = smesh
		shade.material_override = steel_mat
		shade.position = Vector3(0.0, height - 0.55, lz)
		add_child(shade)

		var bulb := MeshInstance3D.new()
		var bmesh := SphereMesh.new()
		bmesh.radius = 0.11
		bmesh.height = 0.22
		bulb.mesh = bmesh
		bulb.material_override = lamp_mat
		bulb.position = Vector3(0.0, height - 0.72, lz)
		add_child(bulb)

		var omni := OmniLight3D.new()
		omni.position = Vector3(0.0, height - 0.9, lz)
		omni.light_color = Color(1.0, 0.79, 0.48)
		omni.light_energy = 4.2
		omni.omni_range = 15.0
		omni.shadow_enabled = true
		add_child(omni)

	# Subtle warm fill on the passenger side so the yellow marshrutka reads crisply inside the garage
	var side_fill := OmniLight3D.new()
	side_fill.name = "BusSideFillLight"
	side_fill.position = Vector3(3.4, 2.1, -0.6)
	side_fill.light_color = Color(1.0, 0.86, 0.62)
	side_fill.light_energy = 1.65
	side_fill.omni_range = 9.0
	side_fill.shadow_enabled = false
	add_child(side_fill)

	_workshop()
	Signs.plate(self, "garage_title", Vector2(4.4, 1.65), Vector3(0, 3.65, 7.24), Vector3(0, 180, 0))
	Signs.plate(self, "garage_exit", Vector2(5.4, 1.18), Vector3(0, 4.82, -6.54), Vector3(0, 180, 0))
	P.fence(self, Vector3(16, -0.18, 0), 9, 90)
	P.fence(self, Vector3(-16, -0.18, 0), 9, 90)
	P.dumpster(self, Vector3(10, -0.16, -8))
	var lamp := P.place(self, P.create_streetlamp(), Vector3(-8.5, -0.14, -10))
	lamp.rotation.z = 0.09
	var grove := P.Batch.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 404
	for i: int in 16:
		var tpos := Vector3((19 + i % 3 * 2) * (1 if i % 2 else -1), -0.21, -19 + i * 2.25)
		P.tree(grove, rng, tpos, false, rng.randf_range(0.82, 1.31))
		P._add_static_box_collider(self, Vector3(0.45, 5.0, 0.45), tpos + Vector3(0, 2.5, 0))
	grove.flush(self, 280, true)

	if GameManager.pending_load_data.is_empty():
		spawn_starter_items()


func _workshop() -> void:
	var steel := P.paint(P.STEEL)
	var wood := P.texture_material("wood")
	P.box(self, Vector3(1.24, 0.16, 4.6), Vector3(-4.65, 0.84, 0.2), wood, true)
	for z: float in [-1.88, 2.28]:
		P.box(self, Vector3(1.06, 0.68, 0.18), Vector3(-4.65, 0.42, z), steel, true)
	# Clean painted Soviet slate pegboard (replaces blotchy rust camo) + frame + overhead worklamp
	P.box(self, Vector3(0.1, 1.86, 4.6), Vector3(-5.45, 2.1, 0.2), P.paint(Color("4c6066")), true)
	for y_rail: float in [1.28, 2.08, 2.88]:
		P.box(self, Vector3(0.024, 0.055, 4.46), Vector3(-5.376, y_rail, 0.2), steel)
	P.box(self, Vector3(0.18, 0.08, 3.6), Vector3(-5.18, 3.07, 0.2), steel)
	P.box(self, Vector3(0.10, 0.036, 3.3), Vector3(-5.14, 2.99, 0.2), P.paint(Color("ffe09c"), 3))
	var bench_light := OmniLight3D.new()
	bench_light.name = "WorkbenchLight"
	bench_light.position = Vector3(-4.55, 2.65, 0.15)
	bench_light.light_color = Color(1.0, 0.88, 0.66)
	bench_light.light_energy = 1.9
	bench_light.omni_range = 6.5
	bench_light.shadow_enabled = false
	add_child(bench_light)
	for i: int in 8:
		var z := -1.72 + i * 0.54
		P.box(self, Vector3(0.06, 0.5 + i % 3 * 0.14, 0.065), Vector3(-5.37, 2.24, z), P.paint(P.BLACK))
		P.box(self, Vector3(0.08, 0.14, 0.28), Vector3(-5.36, 2.58 + i % 3 * 0.07, z), steel)
	P.box(self, Vector3(0.42, 0.19, 0.44), Vector3(-4.28, 1.015, 2.17), steel, true)
	for x: float in [-4.42, -4.14]:
		P.box(self, Vector3(0.11, 0.16, 0.38), Vector3(x, 1.19, 2.17), P.rust())
	P.box(self, Vector3(0.32, 0.3, 0.66), Vector3(-5.02, 1.07, 0.07), P.rust(P.RED), true)
	P.box(self, Vector3(0.1, 0.08, 0.29), Vector3(-5.02, 1.26, 0.07), steel)
	for i: int in 3:
		P._add_cylinder(self, 0.095, 0.095, 0.31, Vector3(-5.03, 1.075, -1.74 + i * 0.26), P.rust(P.AMBER))
	P._add_static_box_collider(self, Vector3(0.98, 2.45, 2.84), Vector3(-5.04, 1.28, 4.85))
	for i: int in 3:
		var y := 0.34 + i * 0.81
		P.box(self, Vector3(0.92, 0.12, 2.8), Vector3(-5.04, y, 4.85), steel)
		P.parcel(self, Vector3(-5, y + 0.06, 4.11))
		P.box(self, Vector3(0.7, 0.54, 1.1), Vector3(-5.03, y + 0.33, 5.45), wood)
	P.tires(self, Vector3(4.66, 0.08, 1.45), 6)
	P.barrel(self, Vector3(4.65, 0.08, 3.2), P.RED)
	P.barrel(self, Vector3(4.65, 0.08, 4.1), Color("42749b"))
	for side: int in [-1, 1]:
		var z := side * 2.63
		P.box(self, Vector3(0.1, 2.1, 3.74), Vector3(5.45, 2.76, z), P.rust(P.STEEL))
		Signs.plate(self, "garage_no_smoking" if side < 0 else "garage_plan", Vector2(3.56, 1.94), Vector3(5.38, 2.76, z), Vector3(0, -90, 0))


func spawn_starter_items() -> void:
	if world_generator == null or not world_generator.has_method("spawn_item_authoritative"):
		return
	# Fuel can on floor near workbench
	world_generator.call("spawn_item_authoritative", Contracts.ITEM_FUEL_CAN, Vector3(-3.35, 0.42, -0.8), "garage_fuel_can_1")
	# Standard battery on workbench (players MUST pick up and install it in minibus!)
	world_generator.call("spawn_item_authoritative", Contracts.ITEM_STD_BATTERY, Vector3(-4.55, 1.18, 0.65), "garage_std_battery_1")
	# Repair wrench on workbench
	world_generator.call("spawn_item_authoritative", Contracts.ITEM_REPAIR_WRENCH, Vector3(-4.55, 1.10, -0.6), "garage_repair_wrench_1")
	# Blue duct tape on workbench
	world_generator.call("spawn_item_authoritative", Contracts.ITEM_BLUE_DUCT_TAPE, Vector3(-4.55, 1.08, 1.55), "garage_blue_duct_tape_1")
	# Wheel certificate on desk/workbench corner
	world_generator.call("spawn_item_authoritative", Contracts.ITEM_WHEEL_CERTIFICATE, Vector3(-4.55, 1.08, -1.45), "garage_wheel_cert_1")


func _apply_gate_state(open: bool) -> void:
	_gate_open = open
	if _gate_panel != null:
		_gate_panel.scale.y = 0.08 if open else 1.0
	if _gate_collider != null:
		_gate_collider.collision_layer = 0 if open else Contracts.LAYER_WORLD
