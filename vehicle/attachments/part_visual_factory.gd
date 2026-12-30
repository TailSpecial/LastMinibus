class_name PartVisualFactory
extends RefCounted

const Materials = preload("res://assets/materials/material_library.gd")
const YELLOW := Color("ffce56")
const RED := Color("c4412c")
const RUBBER: Color = Color("22242a")
const STEEL: Color = Color("888c89")
const CREAM: Color = Color("f5e6bf")
const TAPE: Color = Color("1474ef")
const BRASS: Color = Color("e6ad44")
static var _paints: Dictionary[Color, StandardMaterial3D] = {}


static func paint(color: Color) -> StandardMaterial3D:
	if color == YELLOW:
		return Materials.surface(YELLOW, &"rust", 0.0, Vector3(2.4, 2.4, 2.4), true)
	if not _paints.has(color):
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.albedo_color = color
		mat.roughness = 0.77
		if color == STEEL:
			mat.metallic = 0.48
			mat.roughness = 0.35
		if color.a < 1.0:
			# Realistic automotive safety glass: visible reflections/tint outside, clear view inside.
			mat.albedo_color = color
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
			mat.roughness = 0.05
			mat.metallic = 0.22
			mat.metallic_specular = 0.95
			mat.clearcoat_enabled = true
			mat.clearcoat = 1.0
			mat.clearcoat_roughness = 0.03
			mat.rim_enabled = true
			mat.rim = 0.35
			mat.rim_tint = 0.25
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_paints[color] = mat
	return _paints[color]


static func pivot(parent: Node3D, title: String, pos: Vector3) -> Node3D:
	var node: Node3D = Node3D.new()
	node.name = title
	node.position = pos
	parent.add_child(node)
	return node


static func mesh_node(parent: Node3D, mesh: Mesh, pos: Vector3, color: Color) -> MeshInstance3D:
	var node: MeshInstance3D = MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = paint(color)
	node.position = pos
	if color.a < 1.0:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	return node


static func box(parent: Node3D, pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	return mesh_node(parent, mesh, pos, color)


static func disc(parent: Node3D, pos: Vector3, radius: float, depth: float, color: Color, axis: Vector3 = Vector3.BACK) -> MeshInstance3D:
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = depth
	mesh.radial_segments = 16
	mesh.rings = 1
	var node: MeshInstance3D = mesh_node(parent, mesh, pos, color)
	node.quaternion = Quaternion(Vector3.UP, axis.normalized())
	return node


static func ring(parent: Node3D, pos: Vector3, radius: float, thickness: float, color: Color) -> MeshInstance3D:
	var mesh: TorusMesh = TorusMesh.new()
	mesh.inner_radius = radius - thickness
	mesh.outer_radius = radius + thickness
	mesh.rings = 24
	mesh.ring_segments = 6
	var node: MeshInstance3D = mesh_node(parent, mesh, pos, color)
	node.rotation.x = PI * 0.5
	return node


static func label(parent: Node3D, title: String, pos: Vector3, height: float, color: Color, yaw: float = 0.0) -> Label3D:
	var node: Label3D = Label3D.new()
	node.text = title
	node.font_size = 64
	node.pixel_size = height / 64.0
	node.outline_size = 0
	node.modulate = color
	node.position = pos
	node.rotation.y = yaw
	node.double_sided = false
	node.shaded = true
	node.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	return node


static func rod(parent: Node3D, a: Vector3, b: Vector3, radius: float, color: Color) -> MeshInstance3D:
	return disc(parent, (a + b) * 0.5, radius, a.distance_to(b), color, b - a)


# A continuous extruded outline avoids overlapping blocks on curves and wheel openings.
# Geometry2D returns CCW triangles, Godot renders clockwise front faces.
static func profile(parent: Node3D, pos: Vector3, outline: PackedVector2Array, depth: float, color: Color) -> MeshInstance3D:
	if Geometry2D.is_polygon_clockwise(outline):
		outline.reverse()
	var indices := Geometry2D.triangulate_polygon(outline)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: int in [-1, 1]:
		st.set_normal(Vector3.BACK * side)
		for j: int in indices.size():
			var p := outline[indices[j if side < 0 else indices.size() - 1 - j]]
			st.add_vertex(Vector3(p.x, p.y, depth * 0.5 * side))
	var offset := Vector3.BACK * depth * 0.5
	for i: int in outline.size():
		var p := outline[i]
		var q := outline[(i + 1) % outline.size()]
		var a := Vector3(p.x, p.y, 0)
		var b := Vector3(q.x, q.y, 0)
		st.set_normal((b - a).cross(Vector3.BACK).normalized())
		for vertex: Vector3 in [a - offset, a + offset, b + offset, b + offset, b - offset, a - offset]:
			st.add_vertex(vertex)
	st.index()
	return mesh_node(parent, st.commit(), pos, color)


static func bevel(parent: Node3D, pos: Vector3, size: Vector3, cut: float, color: Color) -> MeshInstance3D:
	var x := size.x * 0.5
	var y := size.y * 0.5
	return profile(parent, pos, PackedVector2Array([
		Vector2(-x + cut, -y), Vector2(x - cut, -y), Vector2(x, -y + cut), Vector2(x, y - cut),
		Vector2(x - cut, y), Vector2(-x + cut, y), Vector2(-x, y - cut), Vector2(-x, -y + cut)
	]), size.z, color)


# Vertical attachments face local +Z, roof mounts face +Y.
static func build(mount: Node3D, slot: StringName, part: VehiclePartData) -> Node3D:
	var model := pivot(mount, String(part.id), Vector3.ZERO)
	match part.id:
		Contracts.ITEM_FRIDGE_DOOR:
			_fridge(model)
			if slot == Contracts.SLOT_BUMPER:
				model.rotation.z = PI * 0.5
		Contracts.ITEM_SOVIET_CARPET:
			_carpet(model, slot == Contracts.SLOT_ROOF)
			if slot == Contracts.SLOT_ROOF:
				model.position.y = 0.038
		Contracts.ITEM_DESK_FAN:
			_fan(model)
			if slot == Contracts.SLOT_ELECTRONICS:
				_mount_feet(model, 0.086)
		Contracts.ITEM_STD_ENGINE, Contracts.ITEM_TRACTOR_ENGINE:
			_engine(model, part.id == Contracts.ITEM_TRACTOR_ENGINE)
		Contracts.ITEM_STD_BATTERY:
			_battery(model)
		Contracts.ITEM_STD_RADIATOR:
			_radiator(model)
		Contracts.ITEM_STD_FUEL_TANK:
			bevel(model, Vector3.ZERO, Vector3(0.79, 0.205, 0.6), 0.046, STEEL)
			for x: float in [-0.26, 0.26]:
				box(model, Vector3(x, 0, 0), Vector3(0.063, 0.23, 0.63), RUBBER)
		Contracts.ITEM_SHOPPING_CART:
			_cart(model)
			if slot == Contracts.SLOT_CARGO:
				for x: float in [-0.44, 0.44]:
					rod(model, Vector3(x, -0.151, -0.44), Vector3(x, -0.019, 0.33), 0.031, RUBBER)
					rod(model, Vector3(x, -0.019, -0.34), Vector3(x, -0.019, 0.33), 0.025, STEEL)
		Contracts.ITEM_DASHBOARD_ICON:
			_icon(model)
			if slot == Contracts.SLOT_ROOF:
				_mount_feet(model, 0.123)
		Contracts.ITEM_OLD_NOKIA:
			_phone(model)
		Contracts.ITEM_BLUE_DUCT_TAPE:
			for side: float in [-1.0, 1.0]:
				box(model, Vector3(0, 0, 0.018 + side * 0.009), Vector3(0.36, 0.063, 0.018), TAPE).rotation.z = side * 0.58
	return model


static func _mount_feet(model: Node3D, spacing: float) -> void:
	model.position.y = 0.027
	for x: float in [-spacing, spacing]:
		disc(model, Vector3(x, -0.0135, 0), 0.029, 0.027, RUBBER, Vector3.UP)


static func _fridge(model: Node3D) -> void:
	bevel(model, Vector3.ZERO, Vector3(0.82, 1.13, 0.092), 0.08, Color("81a498"))
	bevel(model, Vector3(0, 0, 0.067), Vector3(0.783, 1.09, 0.042), 0.071, Color("f5f4dd"))
	bevel(model, Vector3(0, 0.346, 0.1), Vector3(0.34, 0.134, 0.024), 0.036, STEEL)
	label(model, "З И Л", Vector3(0, 0.348, 0.128), 0.094, Color("7d2920"))
	for side: float in [-1.0, 1.0]:
		box(model, Vector3(-0.283, side * 0.159, 0.125), Vector3(0.079, 0.052, 0.074), STEEL)
		for y: float in [-0.46, 0.46]:
			disc(model, Vector3(side * 0.316, y, -0.027), 0.027, 0.284, RUBBER)
			disc(model, Vector3(side * 0.316, y, 0.122), 0.016, 0.014, STEEL)
	rod(model, Vector3(-0.283, -0.18, 0.161), Vector3(-0.283, 0.18, 0.161), 0.031, STEEL)
	bevel(model, Vector3(-0.225, 0.102, 0.137), Vector3(0.094, 0.046, 0.032), 0.014, RUBBER)


static func _carpet(model: Node3D, roof: bool) -> void:
	if roof:
		model.rotation.x = -PI * 0.5
		model.scale = Vector3(1.94, 1.72, 1.0)
	for side: float in [-1.0, 1.0]:
		var inset := 0.038 if roof else 0.122
		for edge: float in [-0.38, 0.38]:
			disc(model, Vector3(edge, side * 0.461, -inset * 0.5), 0.022, inset + 0.074, BRASS)
	var wool := Materials.surface(Color.WHITE, &"carpet", 0.0, Vector3(1.0, 1.5, 1))
	box(model, Vector3.ZERO, Vector3(0.93, 1.32, 0.04), Color.WHITE).material_override = wool
	for side: float in [-1.0, 1.0]:
		rod(model, Vector3(-0.465, side * 0.65, 0.013), Vector3(0.465, side * 0.65, 0.013), 0.032, Color("691d2a"))
		box(model, Vector3(side * 0.438, 0, 0.03), Vector3(0.022, 1.246, 0.02), BRASS)
		for i: int in 15:
			rod(model, Vector3(i * 0.061 - 0.427, side * 0.675, 0.015),
				Vector3(i * 0.061 - 0.427, side * 0.715, -0.008), 0.008, CREAM)
	box(model, Vector3(0, 0.55, 0.048), Vector3(0.84, 0.156, 0.056), Color.WHITE).material_override = wool


static func _fan(model: Node3D) -> void:
	var mint := Color("64bfa6")
	bevel(model, Vector3(0, 0.031, 0), Vector3(0.246, 0.062, 0.16), 0.017, mint)
	label(model, "ВЕТЕРОК", Vector3(0, 0.031, 0.096), 0.037, CREAM)
	rod(model, Vector3(0, 0.056, -0.057), Vector3(0, 0.26, -0.094), 0.027, STEEL)
	var cage := pivot(model, "Cage", Vector3(0, 0.264, 0))
	disc(cage, Vector3(0, 0, -0.079), 0.059, 0.091, mint)
	var blades := pivot(cage, "Blades", Vector3.ZERO)
	for i: int in 4:
		var arm := pivot(blades, "Blade", Vector3.ZERO)
		arm.rotation.z = i * PI * 0.5
		bevel(arm, Vector3(0.088, 0, 0), Vector3(0.134, 0.068, 0.014), 0.018, mint).rotation.x = 0.42
	for r: float in [0.062, 0.116, 0.172]:
		ring(cage, Vector3(0, 0, 0.052), r, 0.005, STEEL)
	ring(cage, Vector3(0, 0, -0.047), 0.172, 0.008, STEEL)
	for i: int in 8:
		var outer := Vector3(0.172, 0, 0).rotated(Vector3.BACK, i * TAU / 8.0)
		for side: float in [-1.0, 1.0]:
			rod(cage, Vector3(0, 0, side * 0.065), outer + Vector3.BACK * side * 0.05, 0.004, STEEL)
		rod(cage, outer + Vector3.FORWARD * 0.05, outer + Vector3.BACK * 0.05, 0.005, STEEL)
	disc(cage, Vector3(0, 0, 0.014), 0.037, 0.11, CREAM)
	blades.create_tween().set_loops().tween_property(blades, "rotation:z", TAU, 0.48).from(0.0)


static func _engine(model: Node3D, diesel: bool) -> void:
	var enamel := Color("43754a") if diesel else Color("4c565d")
	var width := 0.665 if diesel else 0.562
	bevel(model, Vector3.ZERO, Vector3(width, 0.32, 0.34), 0.037, enamel)
	bevel(model, Vector3(0, -0.176, 0), Vector3(width - 0.061, 0.032, 0.29), 0.011, RUBBER)
	bevel(model, Vector3(0, 0.18, 0), Vector3(width + 0.03, 0.04, 0.37), 0.012, STEEL)
	bevel(model, Vector3(0, 0.237, 0.035), Vector3(width - 0.024, 0.074, 0.198), 0.022, enamel)
	disc(model, Vector3(-0.177, 0.292, 0.034), 0.052, 0.036, RUBBER, Vector3.UP)
	label(model, "Д-240" if diesel else "ЗМЗ", Vector3(0.074, 0.289, 0.032), 0.069, CREAM).rotation_degrees = Vector3(-90, 0, 180)
	for i: int in 4:
		var x := i * 0.124 - 0.186
		disc(model, Vector3(x, 0.209, -0.138), 0.014, 0.036, BRASS, Vector3.UP)
		rod(model, Vector3(x, 0.094, -0.154), Vector3(x, 0.018, -0.217), 0.026, Color("a36744"))
	rod(model, Vector3(-0.231, 0.014, -0.217), Vector3(0.233, 0.014, -0.217), 0.034, Color("83452d"))
	for x: float in [-0.154, 0.154]:
		disc(model, Vector3(x, -0.079, -0.197), 0.062, 0.047, RUBBER)
		disc(model, Vector3(x, -0.079, -0.23), 0.037, 0.019, STEEL)
	for y: float in [-0.141, -0.017]:
		rod(model, Vector3(-0.154, y, -0.214), Vector3(0.154, y, -0.214), 0.009, RUBBER)
	disc(model, Vector3(0, 0.008, -0.245), 0.035, 0.062, STEEL)
	for i: int in 6:
		var blade := pivot(model, "CoolingBlade", Vector3(0, 0.008, -0.26))
		blade.rotation.z = TAU * i / 6.0
		bevel(blade, Vector3(0, 0.082, 0), Vector3(0.048, 0.113, 0.014), 0.012, CREAM).rotation.y = 0.4
	if diesel:
		ring(model, Vector3(-0.42, 0.123, 0), 0.091, 0.045, STEEL)
		disc(model, Vector3(-0.42, 0.123, -0.038), 0.059, 0.148, RUBBER)
		rod(model, Vector3(-0.413, 0.047, -0.04), Vector3(-1.026, 0.047, -0.04), 0.047, Color("815037"))
		disc(model, Vector3(-1.026, 0.539, -0.04), 0.051, 1.075, STEEL, Vector3.UP)
		disc(model, Vector3(-1.026, 0.469, -0.04), 0.078, 0.41, RUBBER, Vector3.UP)
		disc(model, Vector3(-1.026, 1.101, -0.04), 0.072, 0.017, Color("985737"), Vector3(0.39, 1, 0))


static func _battery(model: Node3D) -> void:
	box(model, Vector3.ZERO, Vector3(0.34, 0.25, 0.24), Color("213352"))
	box(model, Vector3(0, 0.143, 0), Vector3(0.37, 0.036, 0.276), RUBBER)
	box(model, Vector3(0, 0, -0.13), Vector3(0.28, 0.105, 0.02), BRASS)
	label(model, "⚡ 12 В", Vector3(0, 0, -0.156), 0.061, RUBBER, PI)
	for side: float in [-1.0, 1.0]:
		disc(model, Vector3(0.12 * side, 0.185, 0), 0.024, 0.048, STEEL, Vector3.UP)
		box(model, Vector3(side * 0.069, 0.194, 0.043), Vector3(0.017, 0.066, 0.037), STEEL)
	box(model, Vector3(0, 0.239, 0.043), Vector3(0.18, 0.024, 0.045), RUBBER)


static func _radiator(model: Node3D) -> void:
	box(model, Vector3.ZERO, Vector3(0.91, 0.344, 0.061), Color("452f23"))
	for i: int in 22:
		box(model, Vector3(i * 0.041 - 0.43, 0, 0), Vector3(0.016, 0.312, 0.091), Color("ac734b"))
	for side: float in [-1.0, 1.0]:
		box(model, Vector3(0, side * 0.202, 0), Vector3(0.964, 0.06, 0.124), Color("a37c3a"))
	disc(model, Vector3(0.313, 0.251, 0), 0.044, 0.038, STEEL, Vector3.UP)
	rod(model, Vector3(-0.363, 0.2, 0.022), Vector3(-0.293, 0.148, 0.206), 0.035, RUBBER)


static func _cart(model: Node3D) -> void:
	var ladder := Color("b0babb")
	for side: float in [-1.0, 1.0]:
		var z := side * 0.286
		rod(model, Vector3(-0.514, 0.14, z), Vector3(0.514, 0.14, z), 0.019, STEEL)
		rod(model, Vector3(0.378, 0.132, z), Vector3(0.614, 0.68, z), 0.018, STEEL)
		for y: float in [0.26, 0.42, 0.59]:
			rod(model, Vector3(-0.51, y, z), Vector3(0.51, y, z), 0.012, ladder)
			rod(model, Vector3(side * 0.51, y, -0.286), Vector3(side * 0.51, y, 0.286), 0.012, ladder)
		for i: int in 11:
			var x := -0.51 + 0.102 * i
			rod(model, Vector3(x, 0.26, z), Vector3(x, 0.59, z), 0.008, STEEL)
		for i: int in 5:
			var offset := 0.095 * (i - 2)
			rod(model, Vector3(side * 0.51, 0.26, offset), Vector3(side * 0.51, 0.59, offset), 0.008, STEEL)
		for x: float in [-0.44, 0.44]:
			rod(model, Vector3(x, 0.061, z), Vector3(x, 0.26, z), 0.014, STEEL)
			disc(model, Vector3(x, 0.056, z), 0.056, 0.043, RUBBER)
			disc(model, Vector3(x, 0.056, z), 0.027, 0.068, STEEL)
		for edge: float in [-0.314, 0.314]:
			box(model, Vector3(side * 0.296, 0.288, edge), Vector3(0.047, 0.604, 0.023), Color("87402b"))
		box(model, Vector3(side * 0.296, 0.604, 0), Vector3(0.047, 0.028, 0.651), Color("87402b"))
	rod(model, Vector3(0.614, 0.68, -0.324), Vector3(0.614, 0.68, 0.324), 0.031, RED)
	for i: int in 10:
		rod(model, Vector3(i * 0.1 - 0.45, 0.26, -0.286), Vector3(i * 0.1 - 0.45, 0.26, 0.286), 0.009, STEEL)


static func _icon(model: Node3D) -> void:
	box(model, Vector3(0, 0.012, 0), Vector3(0.356, 0.024, 0.108), Color("623b24"))
	for i: int in 3:
		var panel := pivot(model, "Panel", Vector3((i - 1) * 0.108, 0.113, absi(i - 1) * 0.016))
		panel.rotation.y = (1 - i) * 0.3
		bevel(panel, Vector3.ZERO, Vector3(0.104, 0.178, 0.024), 0.01, BRASS)
		bevel(panel, Vector3(0, 0, 0.019), Vector3(0.083, 0.15, 0.014), 0.004, Color("792a22"))
		disc(panel, Vector3(0, 0.033, 0.032), 0.032, 0.012, BRASS)
		disc(panel, Vector3(0, 0.027, 0.044), 0.018, 0.012, Color("b57a50"))
		label(panel, "✝", Vector3(0, -0.036, 0.045), 0.058, CREAM)


static func _phone(model: Node3D) -> void:
	bevel(model, Vector3(0, 0.122, 0), Vector3(0.118, 0.244, 0.055), 0.026, Color("223352"))
	bevel(model, Vector3(0, 0.144, 0.035), Vector3(0.099, 0.161, 0.015), 0.016, Color("8997a8"))
	bevel(model, Vector3(0, 0.167, 0.05), Vector3(0.082, 0.059, 0.015), 0.005, CREAM).material_override = Materials.accent(Color("84b85f"))
	label(model, "80%", Vector3(0, 0.166, 0.074), 0.029, RUBBER)
	label(model, "NOKIA", Vector3(0, 0.21, 0.074), 0.018, RUBBER)
	for i: int in 4:
		for j: int in 3:
			bevel(model, Vector3((j - 1) * 0.03, 0.059 + i * 0.021, 0.049), Vector3(0.024, 0.014, 0.014), 0.004, CREAM)
	box(model, Vector3(0, 0.034, 0.045), Vector3(0.17, 0.029, 0.035), TAPE).rotation.z = 0.08
	box(model, Vector3(0, 0.009, 0), Vector3(0.194, 0.018, 0.083), TAPE)
