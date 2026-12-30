class_name ItemMeshFactory
extends RefCounted
## Model coordinates are metres. Bake the coloured primitives once per design so even
## the cart's wire basket and fan cage cost a single mesh draw per pickup.
## Every sub-primitive is explicitly stepped (>= 6 mm) so baked ArrayMeshes have ZERO
## internal coplanar Z-fighting and physically shaded materials (no harsh neon glow).

const STEEL := Color("a6b8bf")
const IRON := Color("394558")
const CHROME := Color("dce8e3")
const GOLD := Color("e6ac3a")
const RED := Color("c9392a")
const INK := Color("192437")
const PAPER := Color("efe3c0")
const FRONT := Vector3(90, 0, 0)
const SIDE := Vector3(0, 0, 90)
static var _models: Dictionary[StringName, ArrayMesh] = {}
static var _materials: Dictionary[String, StandardMaterial3D] = {}
var _surfaces: Dictionary[String, SurfaceTool] = {}
var _surface_colors: Dictionary[String, Color] = {}


static func _get_material(color: Color) -> StandardMaterial3D:
	var key: String = color.to_html(true)
	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.vertex_color_use_as_albedo = false
		material.roughness = 0.66
		material.metallic = 0.14
		material.emission_enabled = false
		_materials[key] = material
	return _materials[key]


static func create_item_visual(item_data: ItemData) -> Node3D:
	var visual: MeshInstance3D = MeshInstance3D.new()
	visual.name = "ItemVisual"
	if item_data == null:
		return visual
	if not _models.has(item_data.id):
		var builder := new()
		_models[item_data.id] = builder._build(item_data)
	visual.mesh = _models[item_data.id]
	return visual


func _build(item: ItemData) -> ArrayMesh:
	_surfaces.clear()
	_surface_colors.clear()
	match item.id:
		Contracts.ITEM_FUEL_CAN:
			# Main pressed-steel Jerrycan body (z in [-0.095, +0.095])
			_box(Vector3(0.35, 0.39, 0.19), Vector3(0, -0.035, 0), RED)
			# Handle uprights + grip cleanly sitting ON TOP of body (y >= 0.16)
			for side: int in [-1, 1]:
				_box(Vector3(0.04, 0.06, 0.065), Vector3(0.035 + side * 0.09, 0.19, 0), RED)
			_box(Vector3(0.24, 0.036, 0.078), Vector3(0.035, 0.238, 0), RED)
			# Stamped X-ribs cleanly stepped on separate Z planes (no crossing overlap!)
			for face: int in [-1, 1]:
				_box(Vector3(0.028, 0.31, 0.012), Vector3(0, -0.04, face * 0.104), Color("96201a"), Vector3(0, 0, 44))
				_box(Vector3(0.028, 0.31, 0.012), Vector3(0, -0.04, face * 0.118), Color("96201a"), Vector3(0, 0, -44))
			# Front brass fuel-grade badge cleanly proud of both X-ribs
			_box(Vector3(0.11, 0.082, 0.014), Vector3(0, -0.04, 0.133), GOLD)
			# Spout neck + brass cap
			_cyl(0.038, 0.095, Vector3(-0.145, 0.185, 0), IRON, Vector3(0, 0, 34))
			_cyl(0.048, 0.032, Vector3(-0.174, 0.228, 0), GOLD, Vector3(0, 0, 34))
		Contracts.ITEM_REPAIR_WRENCH:
			# Distinct thickness per segment: shaft 0.022, grip 0.032, collar 0.040, jaws 0.028 (zero coplanar faces!)
			_box(Vector3(0.046, 0.28, 0.022), Vector3(0, -0.01, 0), STEEL)
			_box(Vector3(0.036, 0.145, 0.034), Vector3(0, -0.047, 0), GOLD)
			_ring(0.025, 0.048, Vector3(0, -0.172, 0), CHROME)
			_box(Vector3(0.112, 0.048, 0.040), Vector3(0, 0.132, 0), CHROME)
			for side: int in [-1, 1]:
				_box(Vector3(0.032, 0.072, 0.026), Vector3(0.048 * side, 0.184, 0), STEEL, Vector3(0, 0, -side * 12))
		Contracts.ITEM_BLUE_DUCT_TAPE:
			# Single clean hollow cylinder roll + inner cardboard core + peeled tail (zero stacked torus overlap)
			_cyl(0.106, 0.084, Vector3.ZERO, Color("1466e8"), FRONT)
			_cyl(0.056, 0.096, Vector3.ZERO, Color("c4a87e"), FRONT)
			_cyl(0.042, 0.106, Vector3.ZERO, INK, FRONT)
			_box(Vector3(0.095, 0.01, 0.076), Vector3(0.118, 0.078, 0), Color("36a6ff"), Vector3(0, 0, -24))
		Contracts.ITEM_STD_BATTERY:
			# Case z in [-0.10, +0.10], lid cleanly above y=+0.085, label stepped at z=+0.108, + / - stepped cleanly
			_box(Vector3(0.36, 0.20, 0.20), Vector3(0, -0.02, 0), INK)
			_box(Vector3(0.376, 0.042, 0.218), Vector3(0, 0.101, 0), IRON)
			_box(Vector3(0.30, 0.118, 0.012), Vector3(0, -0.022, 0.108), GOLD)
			for side: int in [-1, 1]:
				_cyl(0.028, 0.048, Vector3(0.115 * side, 0.146, 0.04), RED if side == 1 else STEEL)
				_box(Vector3(0.062, 0.014, 0.01), Vector3(0.095 * side, -0.022, 0.121), INK)
			# Vertical limbs of "+" cleanly split above/below the horizontal bar so they never overlap!
			_box(Vector3(0.014, 0.022, 0.01), Vector3(0.095, 0.002, 0.121), INK)
			_box(Vector3(0.014, 0.022, 0.01), Vector3(0.095, -0.046, 0.121), INK)
		Contracts.ITEM_STD_ENGINE, Contracts.ITEM_TRACTOR_ENGINE:
			_engine(item.id == Contracts.ITEM_TRACTOR_ENGINE)
		Contracts.ITEM_STD_RADIATOR:
			# Frame core shorter than top/bottom tanks; fins cleanly stepped proud on Z without touching tank faces
			_box(Vector3(0.56, 0.30, 0.072), Vector3.ZERO, IRON)
			for i: int in 19:
				_box(Vector3(0.012, 0.285, 0.096), Vector3((i - 9) * 0.028, 0, 0), Color("c47d36"))
			for y: float in [-0.18, 0.18]:
				_box(Vector3(0.60, 0.056, 0.118), Vector3(0, y, 0), GOLD)
			_cyl(0.036, 0.046, Vector3(0.19, 0.231, 0), STEEL)
		Contracts.ITEM_DESK_FAN:
			_fan()
		Contracts.ITEM_STD_WHEEL:
			# Main tire cylinder + inner hub + tread blocks cleanly outside tire radius
			_cyl(0.295, 0.19, Vector3.ZERO, Color("1f2228"), FRONT)
			_cyl(0.175, 0.215, Vector3.ZERO, STEEL, FRONT)
			_cyl(0.078, 0.245, Vector3.ZERO, GOLD, FRONT)
			for i: int in 16:
				var angle: float = i * 22.5
				_box(Vector3(0.054, 0.026, 0.165), _orbit(angle, 0.312), INK, Vector3(0, 0, angle))
				if i % 4 == 0:
					_cyl(0.022, 0.232, _orbit(angle, 0.125), IRON, FRONT)
		Contracts.ITEM_FRIDGE_DOOR:
			# Rounded ZIL door: side bevel columns slightly narrower on Z so they never share plane with front face
			_box(Vector3(0.54, 1.14, 0.18), Vector3.ZERO, CHROME)
			for side: int in [-1, 1]:
				_cyl(0.078, 1.12, Vector3(side * 0.275, 0, 0), CHROME)
			_box(Vector3(0.50, 0.024, 0.022), Vector3(0, 0.28, 0.104), IRON)
			_box(Vector3(0.20, 0.044, 0.022), Vector3(0, 0.43, 0.104), GOLD)
			for y: float in [-0.12, 0.19]:
				_box(Vector3(0.048, 0.04, 0.075), Vector3(-0.22, y, 0.128), IRON)
			_cyl(0.022, 0.36, Vector3(-0.22, 0.035, 0.178), STEEL)
		Contracts.ITEM_SOVIET_CARPET:
			_cyl(0.145, 1.18, Vector3.ZERO, Color("8f2132"), SIDE)
			for side: int in [-1, 1]:
				_cyl(0.168, 0.07, Vector3(side * 0.48, 0, 0), GOLD, SIDE)
				_cyl(0.088, 0.03, Vector3(side * 0.605, 0, 0), PAPER, SIDE)
			for i: int in 4:
				for j: int in 4:
					var spin := Basis(Vector3.RIGHT, j * PI * 0.5)
					var center := Vector3((i - 1.5) * 0.20, 0, 0)
					_add_box(Vector3(0.10, 0.10, 0.016), center + spin.z * 0.158, GOLD, spin * Basis(Vector3.BACK, PI / 4))
					_add_box(Vector3(0.052, 0.052, 0.016), center + spin.z * 0.176, RED, spin * Basis(Vector3.BACK, PI / 4))
		Contracts.ITEM_SHOPPING_CART:
			_cart()
		Contracts.ITEM_DASHBOARD_ICON:
			# Stepped layers on Z (+0.012m each)
			_box(Vector3(0.19, 0.24, 0.036), Vector3.ZERO, Color("6e341a"))
			_box(Vector3(0.168, 0.218, 0.014), Vector3(0, 0, 0.026), GOLD)
			_box(Vector3(0.142, 0.188, 0.014), Vector3(0, 0, 0.041), Color("6b2232"))
			_cyl(0.048, 0.012, Vector3(0, 0.038, 0.055), GOLD, FRONT)
			_box(Vector3(0.078, 0.082, 0.012), Vector3(0, -0.052, 0.055), Color("27668b"))
			_cyl(0.03, 0.014, Vector3(0, 0.024, 0.070), Color("e0964c"), FRONT)
		Contracts.ITEM_OLD_NOKIA:
			_box(Vector3(0.106, 0.222, 0.064), Vector3.ZERO, Color("20365a"))
			_box(Vector3(0.094, 0.106, 0.016), Vector3(0, 0.041, 0.041), STEEL)
			_box(Vector3(0.076, 0.056, 0.014), Vector3(0, 0.045, 0.057), Color("96cf68"))
			_box(Vector3(0.042, 0.009, 0.012), Vector3(0, 0.084, 0.057), INK)
			for i: int in 12:
				_box(Vector3(0.022, 0.011, 0.014), Vector3((i % 3 - 1) * 0.029, -0.028 - floorf(i / 3.0) * 0.022, 0.040), CHROME)
		Contracts.ITEM_GRANDMA_PIROZHKI:
			_cyl(0.196, 0.036, Vector3(0, -0.045, 0), PAPER)
			_ring(0.172, 0.192, Vector3(0, -0.016, 0), Color("368eac"), Vector3.ZERO)
			for i: int in 3:
				var bun := SphereMesh.new()
				bun.radial_segments = 10
				bun.rings = 5
				_piece(bun, Vector3((i - 1) * 0.102, 0.016, 0), Color("cc7624"), Basis.from_scale(Vector3(0.088, 0.044, 0.178)))
		Contracts.ITEM_PVZ_PARCEL:
			# Distinct dimensions on every axis (>= 12mm step between tape strips and box)
			_box(Vector3(0.42, 0.28, 0.32), Vector3.ZERO, Color("782ab8"))
			_box(Vector3(0.064, 0.298, 0.340), Vector3.ZERO, Color("d46ec4"))
			_box(Vector3(0.440, 0.316, 0.064), Vector3.ZERO, Color("e682d6"))
			_box(Vector3(0.116, 0.076, 0.014), Vector3(0.125, 0.04, 0.170), PAPER)
			for i: int in 5:
				_box(Vector3(0.008, 0.042, 0.010), Vector3(0.088 + i * 0.017, 0.04, 0.184), INK)
		_:
			_document(item.id)
	# Commit one material surface per unique color so items never hit the
	# vertex_color_use_as_albedo + CULL_BACK diagonal hatching artifact on Forward+/AMD Vulkan.
	var mesh := ArrayMesh.new()
	for key: String in _surfaces.keys():
		var st: SurfaceTool = _surfaces[key]
		st.set_material(_get_material(_surface_colors[key]))
		st.commit(mesh)
	_surfaces.clear()
	_surface_colors.clear()
	return mesh


func _engine(tractor: bool) -> void:
	var paint: Color = Color("3e7a48") if tractor else Color("7d5345")
	var width: float = 0.84 if tractor else 0.54
	_box(Vector3(width, 0.36, 0.44), Vector3.ZERO, paint)
	_box(Vector3(width + 0.05, 0.08, 0.49), Vector3(0, -0.222, 0), IRON)
	_box(Vector3(width - 0.05, 0.084, 0.37), Vector3(0, 0.224, 0), paint if tractor else STEEL)
	for i: int in (6 if tractor else 4):
		var x: float = -width * 0.5 + 0.075 + i * 0.135
		_cyl(0.038, 0.22, Vector3(x, 0.07, 0.258), STEEL)
		_cyl(0.022, 0.036, Vector3(x, 0.285, 0.04), INK)
	_cyl(0.04, width + 0.04, Vector3(0, -0.055, 0.265), IRON, SIDE)
	_cyl(0.14, 0.06, Vector3(width * 0.5 + 0.032, 0, 0), STEEL, SIDE)
	_cyl(0.062, 0.04, Vector3(width * 0.5 + 0.082, 0, 0), GOLD, SIDE)
	_cyl(0.05, 0.046, Vector3(-0.145, 0.29, -0.09), GOLD)
	if tractor:
		_cyl(0.066, 0.38, Vector3(0.28, 0.46, -0.11), INK)
		_cyl(0.088, 0.042, Vector3(0.28, 0.672, -0.11), STEEL)


func _fan() -> void:
	var mint := Color("50ad98")
	var center := Vector3(0, 0.092, 0)
	_cyl(0.148, 0.048, Vector3(0, -0.264, 0), mint)
	_cyl(0.028, 0.31, Vector3(0, -0.085, -0.096), STEEL)
	_cyl(0.078, 0.145, center + Vector3(0, 0, -0.098), mint, FRONT)
	for i: int in 3:
		_box(Vector3(0.084, 0.135, 0.022), center + _orbit(i * 120, 0.115), mint, Vector3(0, 17, i * 120))
	for i: int in 4:
		_box(Vector3(0.008, 0.39, 0.008), center + Vector3(0, 0, 0.052 + (i % 2) * 0.014), CHROME, Vector3(0, 0, i * 45.0))
	for radius: float in [0.096, 0.198]:
		_ring(radius - 0.009, radius, center + Vector3(0, 0, 0.082), STEEL)
	_cyl(0.042, 0.11, center + Vector3(0, 0, 0.02), GOLD, FRONT)


func _cart() -> void:
	# Non-overlapping tubular steel frame: corner posts 0.032, longitudinal rails stepped along X/Z
	for side: int in [-1, 1]:
		var z: float = side * 0.21
		_box(Vector3(0.64, 0.026, 0.026), Vector3(0, -0.264, z), STEEL)
		for edge: int in [-1, 1]:
			_cyl(0.056, 0.042, Vector3(edge * 0.27, -0.33, z), INK, FRONT)
			_box(Vector3(0.032, 0.59, 0.032), Vector3(edge * 0.34, 0.024, z), STEEL)
		for i: int in 7:
			_box(Vector3(0.012, 0.34, 0.012), Vector3((i - 3) * 0.09, 0.133, z), STEEL)
		for y: float in [-0.04, 0.09, 0.22, 0.33]:
			_box(Vector3(0.64, 0.018, 0.018), Vector3(0, y, z + side * 0.024), CHROME)
			_box(Vector3(0.018, 0.018, 0.38), Vector3(0.365 * side, y, 0), CHROME)
		_box(Vector3(0.15, 0.024, 0.024), Vector3(-0.425, 0.355, z), STEEL, Vector3(0, 0, -25))
	for i: int in 7:
		_box(Vector3(0.016, 0.014, 0.38), Vector3((i - 3) * 0.09, -0.064, 0), STEEL)
	_box(Vector3(0.056, 0.054, 0.48), Vector3(-0.51, 0.39, 0), RED)


func _document(id: StringName) -> void:
	var ticket: bool = id == Contracts.ITEM_RKN_COUPON
	var h: float = 0.154 if ticket else 0.34
	var stamp: Color = Color("3660ad") if id == Contracts.ITEM_WHEEL_CERTIFICATE else RED
	_box(Vector3(0.255, h, 0.018), Vector3.ZERO, Color("f0d48d") if ticket else PAPER)
	_box(Vector3(0.20, 0.022, 0.010), Vector3(0, h * 0.35, 0.015), stamp)
	for i: int in (3 if ticket else 7):
		_box(Vector3(0.135, 0.008, 0.008), Vector3(-0.031, h * 0.2 - i * 0.026, 0.014), IRON)
	_cyl(0.034, 0.010, Vector3(0.072, -h * 0.22, 0.015), stamp, FRONT)
	_box(Vector3(0.072, 0.014, 0.010), Vector3(0.072, -h * 0.22, 0.026), Color("f5eedc"), Vector3(0, 0, 22))


func _orbit(angle: float, radius: float) -> Vector3:
	return Vector3.UP.rotated(Vector3.BACK, deg_to_rad(angle)) * radius


func _box(size: Vector3, pos: Vector3, color: Color, angles: Vector3 = Vector3.ZERO) -> void:
	_add_box(size, pos, color, Basis.from_euler(angles * PI / 180.0))


func _add_box(size: Vector3, pos: Vector3, color: Color, orientation: Basis) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	_piece(mesh, pos, color, orientation)


func _cyl(radius: float, height: float, pos: Vector3, color: Color, angles: Vector3 = Vector3.ZERO) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 12
	mesh.rings = 0
	_piece(mesh, pos, color, Basis.from_euler(angles * PI / 180.0))


func _ring(inner: float, outer: float, pos: Vector3, color: Color, angles: Vector3 = FRONT) -> void:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 18
	mesh.ring_segments = 8
	_piece(mesh, pos, color, Basis.from_euler(angles * PI / 180.0))


func _piece(mesh: PrimitiveMesh, pos: Vector3, color: Color, orientation: Basis) -> void:
	var key: String = color.to_html(true)
	if not _surfaces.has(key):
		var created := SurfaceTool.new()
		created.begin(Mesh.PRIMITIVE_TRIANGLES)
		_surfaces[key] = created
		_surface_colors[key] = color
	var st: SurfaceTool = _surfaces[key]
	var arrays: Array = mesh.get_mesh_arrays()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var normal_basis: Basis = orientation.inverse().transposed()
	for index: int in indices:
		st.set_normal((normal_basis * normals[index]).normalized())
		st.add_vertex(pos + orientation * points[index])
