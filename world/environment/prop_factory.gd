class_name PropFactory
extends RefCounted
## Procedural stylized low-poly post-Soviet prop generator for LastMinibus.
## Produces birch trees, Khrushchevka panel blocks, bus stops, rusted car wrecks,
## streetlamps, road mileage signs, concrete barriers, crates, and workbench props.

const Library = preload("res://assets/materials/material_library.gd")
const Signs = preload("res://assets/textures/sign_board.gd")
const MAT_CACHE_LIMIT := 128
const STEEL := Color("39454a")
const CREAM := Color("e9debb")
const AMBER := Color("ffbf64")
const RED := Color("b74229")
const BLACK := Color("202329")

static var _material_cache: Dictionary = {}


static func make_material(
	key: String,
	albedo: Color,
	roughness: float = 0.85,
	metallic: float = 0.0,
	emission_color: Color = Color.BLACK,
	emission_energy: float = 0.0,
	transparent: bool = false
) -> StandardMaterial3D:
	if _material_cache.has(key):
		return _material_cache[key] as StandardMaterial3D
	var mat := StandardMaterial3D.new()
	mat.albedo_color = albedo
	mat.roughness = roughness
	mat.metallic = metallic
	if emission_energy > 0.0:
		mat.emission_enabled = true
		mat.emission = emission_color
		mat.emission_energy_multiplier = emission_energy
	if transparent or albedo.a < 0.99:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if _material_cache.size() < MAT_CACHE_LIMIT:
		_material_cache[key] = mat
	return mat


static func _add_box(
	parent: Node3D,
	size: Vector3,
	pos: Vector3,
	mat: Material,
	rot_deg: Vector3 = Vector3.ZERO,
	cast_shadow: bool = true
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _add_cylinder(
	parent: Node3D,
	top_radius: float,
	bottom_radius: float,
	height: float,
	pos: Vector3,
	mat: Material,
	radial_segments: int = 8,
	rot_deg: Vector3 = Vector3.ZERO,
	cast_shadow: bool = true
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = top_radius
	mesh.bottom_radius = bottom_radius
	mesh.height = height
	mesh.radial_segments = radial_segments
	mesh.rings = 1
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _add_static_box_collider(parent: Node3D, size: Vector3, pos: Vector3, layer: int = Contracts.LAYER_WORLD) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	body.position = pos
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	parent.add_child(body)
	return body


static func paint(tint: Color, glow: float = 0.0) -> StandardMaterial3D:
	return Library.surface(tint, &"", glow)


static func concrete(tint: Color = Color.WHITE) -> StandardMaterial3D:
	return Library.surface(tint, &"concrete", 0.0, Vector3(0.25, 0.5, 0.25), true)


static func rust(tint: Color = Color.WHITE) -> StandardMaterial3D:
	return Library.surface(tint, &"rust", 0.0, Vector3.ONE * 0.68, true, 0.24)


static func texture_material(pattern: String) -> StandardMaterial3D:
	if _material_cache.has(pattern):
		return _material_cache[pattern]
	var rng := RandomNumberGenerator.new()
	rng.seed = 2034
	var noise := FastNoiseLite.new()
	noise.frequency = 0.031
	var road := pattern == "asphalt_road"
	var w := 512 if road else 192
	var h := 1024 if road else 192
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGB8)
	var asphalt := Library.Textures.texture(&"asphalt").get_image()
	for y: int in h:
		for x: int in w:
			var n := noise.get_noise_2d(x, y)
			var grit := rng.randf_range(-1, 1)
			var color: Color
			match pattern:
				"asphalt_road":
					var dx := absf(x - 255.5)
					var rut := absf(absf(dx - 122.0) - 39.0 + n * 2.0)
					color = asphalt.get_pixel(x % 128, y % 128) * (0.78 + n * 0.19 + 0.18 * smoothstep(2, 22, rut))
					# Repaired asphalt with a ragged bitumen seam.
					var patch := maxf(absf(x - 337) / 37.0, absf(y - 748) / 62.0) + n * 0.15
					if patch < 1:
						color *= 0.74 if patch < 0.94 else 0.45
					if (absf(dx - 240) < 3.6 or (dx < 5 and y % 512 < 172)) and grit + n > -1.02:
						var stripe := Color("dddcd0") if dx > 5 else Color("f0d792")
						color = color.lerp(stripe, clampf(0.84 + grit * 0.22 + n * 0.25, 0.14, 1))
				"dirt_shoulder":
					color = Color("766452").lerp(Color("ac997e"), 0.4 + n * 0.48) * (0.88 + grit * 0.27)
					if grit > 0.94:
						color *= 1.48
				"autumn_ground":
					color = Color("525735").lerp(Color("94713e"), smoothstep(-0.4, 0.6, n)) * (0.88 + grit * 0.28)
					if grit > 0.97:
						color = Color("c48c40")
				"wood":
					var grain := noise.get_noise_2d(x * 0.25, y * 7.0 + n * 4.0)
					color = Color("ae7950") * (0.88 + grain * 0.31 + grit * 0.08)
					if y % 24 < 2:
						color *= 0.5
				"brick":
					color = Color("954934") * (0.97 + n * 0.28 + grit * 0.09)
					if y % 12 == 0 or (x + (y / 12 % 2) * 12) % 24 == 0:
						color = Color("ac8b75")
				"po2":
					var diamond := absi(x % 48 - 24) + absi(y % 48 - 24)
					var light := 0.62 if y % 48 < 24 else 1.12
					if diamond > 24:
						light = 1.74 - light
					color = Color("aaa597") * (light + grit * 0.07 + n * 0.12)
				"mosaic":
					var sun := Vector2(x, y).distance_to(Vector2(96, 76))
					color = Color("eeb247") if sun < 42 else Color("316f88")
					if y > 115 + sin(x * 0.07) * 22:
						color = Color("bc482f") if y < 159 else Color("193e5c")
					color *= 0.55 if x % 6 == 0 or y % 6 == 0 else 0.98 + grit * 0.13
			img.set_pixel(x, y, color)
	if road:
		for i: int in 15:
			var p := Vector2i(rng.randi_range(16, 496), rng.randi_range(25, 980))
			var drift := Vector2i(rng.randi_range(-1, 1), 1)
			for j: int in rng.randi_range(40, 142):
				if p.x < 2 or p.x >= w - 2 or p.y >= h - 2:
					break
				img.fill_rect(Rect2i(p, Vector2i(2, 2)), Color("28272b"))
				p += drift + Vector2i(rng.randi_range(-1, 1), rng.randi_range(-1, 1))
	img.generate_mipmaps()
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.roughness = 0.94
	if pattern == "wood" or pattern == "brick":
		mat.uv1_triplanar = true
		mat.uv1_scale = Vector3.ONE * 0.5
	_material_cache[pattern] = mat
	return mat


static func box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, solid: bool = false) -> MeshInstance3D:
	if solid:
		_add_static_box_collider(parent, size, pos)
	return _add_box(parent, size, pos, mat)


static func label(parent: Node3D, text: String, pos: Vector3, height: float, yaw: float = 0, _tint: Color = CREAM) -> MeshInstance3D:
	## Physically-shaded weathered signboard plate (replaces glowing unshaded Label3D).
	var sign_id: String = Signs.resolve_sign_id(text)
	var aspect: float = 3.2
	var mat: StandardMaterial3D = Signs.material(sign_id)
	if mat.albedo_texture != null:
		var tex_sz: Vector2 = mat.albedo_texture.get_size()
		if tex_sz.y > 0.0:
			aspect = tex_sz.x / tex_sz.y
	var line_count: int = maxi(1, text.split("\n").size())
	var plate_h: float = maxf(0.45, height * (1.55 + float(line_count - 1) * 0.85))
	var plate_w: float = plate_h * aspect
	return Signs.plate(parent, sign_id, Vector2(plate_w, plate_h), pos, Vector3(0.0, yaw, 0.0))


static func place(parent: Node3D, prop: Node3D, pos: Vector3, yaw: float = 0) -> Node3D:
	prop.position = pos
	prop.rotation_degrees.y = yaw
	parent.add_child(prop)
	return prop


# Unit primitives are shared across chunks. Group by shape and finish so each
# set of repeated parts needs only one draw and one scene node.
class Batch:
	var groups: Dictionary[String, Array] = {}

	func add(key: String, mesh: Mesh, mat: Material, size: Vector3, at: Vector3, axes: Basis = Basis.IDENTITY) -> void:
		if not groups.has(key):
			groups[key] = [mesh, mat, []]
		groups[key][2].append(Transform3D(axes.scaled_local(size), at))

	func block(key: String, mat: Material, size: Vector3, at: Vector3, axes: Basis = Basis.IDENTITY) -> void:
		add(key, PropFactory.unit("box"), mat, size, at, axes)

	func span(key: String, mat: Material, a: Vector3, b: Vector3, width: float, height: float) -> void:
		block(key, mat, Vector3(width, height, a.distance_to(b)), (a + b) * 0.5, Basis.looking_at(b - a))

	func flush(parent: Node3D, distance: float = 320, shadows: bool = false) -> void:
		for key: String in groups:
			var group: Array = groups[key]
			var transforms: Array = group[2]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = group[0]
			mm.instance_count = transforms.size()
			for i: int in transforms.size():
				mm.set_instance_transform(i, transforms[i])
			var node := MultiMeshInstance3D.new()
			node.name = key
			node.multimesh = mm
			node.material_override = group[1]
			node.visibility_range_end = distance
			if not shadows:
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(node)
		groups.clear()


static var _primitives: Dictionary[String, Mesh] = {}


static func unit(kind: String) -> Mesh:
	if not _primitives.has(kind):
		if kind == "box":
			_primitives[kind] = BoxMesh.new()
		elif kind == "crown":
			var sphere := SphereMesh.new()
			sphere.radial_segments = 7
			sphere.rings = 2
			_primitives[kind] = sphere
		else:
			var cylinder := CylinderMesh.new()
			cylinder.radial_segments = 7
			cylinder.rings = 1
			cylinder.height = 1
			cylinder.top_radius = 0.0 if kind == "cone" else 0.19
			_primitives[kind] = cylinder
	return _primitives[kind]


static var _bark: StandardMaterial3D
const SPRUCE_PALETTE := [Color("294635"), Color("243c35"), Color("40593d")]
const BIRCH_PALETTE := [Color("b38632"), Color("848539"), Color("b35c28")]


static func tree(batch: Batch, rng: RandomNumberGenerator, at: Vector3, pine: bool, scale: float) -> void:
	if _bark == null:
		_bark = Library.surface(Color.WHITE, &"birch", 0, Vector3(1, 3, 1))
	var trunk := paint(Color("524136")) if pine else _bark
	var key := "Spruce" if pine else "Birch"
	var h := (10.4 if pine else 7.6) * scale
	batch.add(key + "Trunks", unit("trunk"), trunk, Vector3(0.39 * scale, h, 0.39 * scale), at + Vector3.UP * h * 0.5)
	var variant := rng.randi_range(0, 2)
	var palette := SPRUCE_PALETTE if pine else BIRCH_PALETTE
	var leaves := paint(palette[variant])
	var angle := rng.randf() * TAU
	for i: int in 3:
		var axes := Basis(Vector3.UP, angle + i * 2.4)
		var offset := Vector3(0 if pine else 0.85 - i * 0.23, 0, 0)
		var size := Vector3(5 - i, 5.2, 5 - i) if pine else Vector3(3.1, 3.8, 2.9)
		var center := at + Vector3.UP * h * (0.50 + i * 0.21 if pine else 0.57 + i * 0.19)
		batch.add(key + "Crown%d" % variant, unit("cone" if pine else "crown"), leaves, size * scale, center + axes * offset * scale, axes)


static func create_panel_building(rng: RandomNumberGenerator, floors: int = 5, width_m: float = 22.0) -> Node3D:
	var root := Node3D.new()
	root.name = "Khrushchevka"
	var h := floors * 3.1 + 1.2
	var steel := paint(STEEL)
	box(root, Vector3(width_m, h, 11.5), Vector3(0, h / 2, 0), concrete(Color("c8c4ba")), true)
	box(root, Vector3(width_m + 0.6, 0.42, 12), Vector3(0, h + 0.21, 0), steel)
	box(root, Vector3(3.2, 2, 2.6), Vector3(3, h + 1.42, 0), concrete())
	_add_cylinder(root, 0.04, 0.10, 5, Vector3(-3, h + 2.9, 0), steel)
	var batch := Batch.new()
	var cols := maxi(4, int(width_m / 3.2))
	for side: int in [-1, 1]:
		for floor_idx: int in floors:
			var y := 2.1 + floor_idx * 3.1
			for i: int in cols:
				var x := width_m * ((i + 0.5) / cols - 0.5)
				if side > 0 and floor_idx == 0 and absf(x) < 2:
					continue
				var lit := rng.randf() < 0.32
				batch.block("Warm" if lit else "Dark", paint(AMBER, 1.5) if lit else paint(Color("28333c")), Vector3(1.7, 1.54, 0.12), Vector3(x, y, side * 5.81))
				batch.block("Mullions", steel, Vector3(0.09, 1.54, 0.06), Vector3(x + 0.22, y, side * 5.9))
				if floor_idx > 0 and i % 3 == 1:
					batch.block("BalconySlabs", concrete(), Vector3(2.8, 0.19, 1.35), Vector3(x, y - 1.06, side * 6.425))
					batch.block("BalconyFront", rust(Color("709399")), Vector3(2.8, 0.88, 0.11), Vector3(x, y - 0.525, side * 7.04))
					for dx: float in [-1.34, 1.34]:
						batch.block("BalconyEnds", steel, Vector3(0.12, 0.88, 1.235), Vector3(x + dx, y - 0.525, side * 6.3675))
	batch.flush(root, 420)
	box(root, Vector3(3.2, 0.24, 2), Vector3(0, 2.72, 6.75), steel)
	box(root, Vector3(1.8, 2.4, 0.18), Vector3(0, 1.2, 5.84), rust(STEEL))
	return root


static func bench(parent: Node3D, at: Vector3) -> void:
	for x: float in [-0.88, 0.88]:
		box(parent, Vector3(0.12, 0.42, 0.45), at + Vector3(x, 0.21, 0), rust(STEEL))
	for z: float in [-0.15, 0, 0.15]:
		box(parent, Vector3(2.25, 0.09, 0.13), at + Vector3(0, 0.465, z), texture_material("wood"))
	_add_static_box_collider(parent, Vector3(2.25, 0.52, 0.50), at + Vector3(0, 0.26, 0))


static func create_bus_stop(stop_name: String = "ОСТАНОВКА") -> Node3D:
	var root := Node3D.new()
	root.name = "SovietBusStop"
	var slab := concrete()
	var blue := paint(Color("225482"))
	box(root, Vector3(6.4, 0.18, 3.2), Vector3(0, 0.09, 0), slab, true)
	box(root, Vector3(5.56, 2.8, 0.26), Vector3(0, 1.58, -1.25), slab, true)
	box(root, Vector3(4.05, 2.14, 0.1), Vector3(-0.56, 1.69, -1.07), texture_material("mosaic"))
	for side: int in [-1, 1]:
		box(root, Vector3(0.24, 2.8, 2.4), Vector3(2.9 * side, 1.58, -0.18), slab, true)
	box(root, Vector3(6.6, 0.32, 3.4), Vector3(0, 3.14, 0.1), slab)
	box(root, Vector3(6.4, 0.46, 0.12), Vector3(0, 3.07, 1.86), blue)
	Signs.plate(root, Signs.resolve_sign_id(stop_name), Vector2(6.2, 0.44), Vector3(0, 3.07, 1.94))
	bench(root, Vector3(-0.6, 0.18, -0.65))
	box(root, Vector3(1, 1.32, 0.12), Vector3(2.12, 1.77, -1.06), blue)
	Signs.plate(root, "busstop_schedule", Vector2(0.96, 1.28), Vector3(2.12, 1.77, -0.98))
	_add_cylinder(root, 0.05, 0.06, 3.4, Vector3(3.85, 1.7, 0.6), rust())
	_add_static_box_collider(root, Vector3(0.22, 3.4, 0.22), Vector3(3.85, 1.7, 0.6))
	box(root, Vector3(0.76, 0.96, 0.12), Vector3(3.85, 3.1, 0.72), blue)
	Signs.plate(root, "busstop_a", Vector2(0.74, 0.92), Vector3(3.85, 3.1, 0.80))
	return root


static func create_car_wreck(rng: RandomNumberGenerator, truck: bool = false) -> Node3D:
	var root := Node3D.new()
	root.name = "RustedCarWreck"

	var rust_palette: Array[Color] = [
		Color(0.42, 0.25, 0.18),
		Color(0.38, 0.34, 0.28),
		Color(0.30, 0.38, 0.36),
		Color(0.46, 0.28, 0.22),
	]
	var c: Color = rust_palette[rng.randi() % rust_palette.size()]
	var body_mat := rust(c.lightened(0.21))
	var dark_mat := make_material("wreck_dark", Color(0.11, 0.11, 0.11), 0.95)
	var glass_mat := paint(Color("28343a"))

	if truck:
		root.name = "ZilWreck"
		var wood := texture_material("wood")
		box(root, Vector3(2.2, 0.42, 6.6), Vector3(0, 0.83, 0), dark_mat, true)
		box(root, Vector3(2.24, 1.03, 1.67), Vector3(0, 1.555, 1.08), body_mat)
		box(root, Vector3(2.06, 0.74, 1.54), Vector3(0, 2.44, 1.08), glass_mat)
		box(root, Vector3(2.36, 0.18, 1.87), Vector3(0, 2.9, 1.08), body_mat)
		box(root, Vector3(1.83, 0.79, 1.36), Vector3(0, 1.435, 2.595), body_mat)
		box(root, Vector3(1.24, 0.6, 0.14), Vector3(0, 1.42, 3.345), dark_mat)
		box(root, Vector3(2.38, 0.22, 3.36), Vector3(0, 1.15, -1.62), wood)
		for side: int in [-1, 1]:
			box(root, Vector3(0.13, 0.96, 3.36), Vector3(side * 1.12, 1.74, -1.62), wood)
			_add_cylinder(root, 0.16, 0.16, 0.16, Vector3(side * 0.77, 1.42, 3.355), paint(CREAM), 12, Vector3(90, 0, 0))
			for z: float in [-2.64, -1.42, 2.31]:
				_add_cylinder(root, 0.54, 0.54, 0.35, Vector3(side * 1.12, 0.51, z), dark_mat, 12, Vector3(0, 0, 90))
		return root

	# Classic boxy Zhiguli/Moskvich silhouette
	_add_box(root, Vector3(1.65, 0.62, 4.05), Vector3(0.0, 0.52, 0.0), body_mat)
	_add_box(root, Vector3(1.46, 0.48, 1.95), Vector3(0, 1.07, -0.15), glass_mat)
	_add_box(root, Vector3(1.55, 0.09, 2.08), Vector3(0, 1.355, -0.15), body_mat)
	for side: int in [-1, 1]:
		_add_box(root, Vector3(1.72, 0.14, 0.18), Vector3(0, 0.34, side * 2.115), dark_mat)
		_add_box(root, Vector3(0.1, 0.48, 0.11), Vector3(side * 0.78, 1.07, -0.18), body_mat)
		_add_cylinder(root, 0.105, 0.105, 0.08, Vector3(side * 0.61, 0.61, 2.065), paint(CREAM), 10, Vector3(90, 0, 0))
	box(root, Vector3(0.8, 0.22, 0.09), Vector3(0, 0.62, 2.07), dark_mat)

	# 3 or 4 flattened wheels
	var missing_wheel: int = rng.randi_range(0, 4)
	var wheel_offsets: Array[Vector3] = [
		Vector3(-0.78, 0.26, 1.25),
		Vector3(0.78, 0.26, 1.25),
		Vector3(-0.78, 0.26, -1.25),
		Vector3(0.78, 0.26, -1.25),
	]
	for i: int in range(wheel_offsets.size()):
		if i == missing_wheel:
			continue
		_add_cylinder(root, 0.28, 0.28, 0.2, wheel_offsets[i], dark_mat, 8, Vector3(0.0, 0.0, 90.0))

	_add_static_box_collider(root, Vector3(1.7, 1.3, 4.1), Vector3(0.0, 0.65, 0.0))
	return root


static func create_streetlamp(lit: bool = true, warm: bool = true) -> Node3D:
	var root := Node3D.new()
	root.name = "Streetlamp"

	var pole_mat := make_material("lamp_pole", Color(0.28, 0.29, 0.30), 0.78, 0.45)
	_add_cylinder(root, 0.06, 0.10, 6.4, Vector3(0.0, 3.2, 0.0), pole_mat, 7)
	_add_box(root, Vector3(1.6, 0.10, 0.12), Vector3(0.75, 6.35, 0.0), pole_mat)
	_add_box(root, Vector3(0.45, 0.16, 0.28), Vector3(1.48, 6.26, 0.0), pole_mat)

	if lit:
		var glow_col: Color = Color(1.0, 0.76, 0.40) if warm else Color(0.85, 0.90, 1.0)
		var bulb_mat := make_material("lamp_bulb_%s" % ("w" if warm else "c"), glow_col, 0.1, 0.0, glow_col, 3.2)
		_add_box(root, Vector3(0.32, 0.06, 0.18), Vector3(1.48, 6.16, 0.0), bulb_mat, Vector3.ZERO, false)
		var omni := OmniLight3D.new()
		omni.position = Vector3(1.48, 5.9, 0.0)
		omni.light_color = glow_col
		omni.light_energy = 1.65
		omni.omni_range = 14.0
		omni.omni_attenuation = 1.5
		omni.distance_fade_enabled = true
		omni.distance_fade_begin = 64
		omni.shadow_enabled = false
		root.add_child(omni)

	_add_static_box_collider(root, Vector3(0.28, 6.4, 0.28), Vector3(0.0, 3.2, 0.0))
	return root


static func create_road_sign(text_top: String, text_bottom: String = "", bg_color: Color = Color(0.14, 0.36, 0.64)) -> Node3D:
	var root := Node3D.new()
	root.name = "RoadSign"

	var pole_mat := make_material("sign_pole", Color(0.36, 0.36, 0.35), 0.75, 0.5)
	var border_mat := make_material("sign_border", Color(0.72, 0.72, 0.70), 0.78, 0.2)

	_add_cylinder(root, 0.045, 0.055, 3.2, Vector3(-0.9, 1.6, 0.0), pole_mat, 6)
	_add_cylinder(root, 0.045, 0.055, 3.2, Vector3(0.9, 1.6, 0.0), pole_mat, 6)
	_add_box(root, Vector3(3.85, 1.48, 0.14), Vector3(0.0, 2.75, 0.0), border_mat)
	var combined: String = text_top if text_bottom.is_empty() else "%s\n%s" % [text_top, text_bottom]
	var sign_id: String = Signs.resolve_sign_id(combined)
	Signs.plate(root, sign_id, Vector2(3.72, 1.38), Vector3(0.0, 2.75, 0.09))
	Signs.plate(root, sign_id, Vector2(3.72, 1.38), Vector3(0.0, 2.75, -0.09), Vector3(0.0, 180.0, 0.0))
	_add_static_box_collider(root, Vector3(2.0, 3.3, 0.28), Vector3(0.0, 1.65, 0.0))

	return root


static func create_concrete_barrier(striped: bool = true) -> Node3D:
	var root := Node3D.new()
	root.name = "ConcreteBarrier"

	var concrete_mat := concrete()
	var stripe_mat := make_material("barrier_stripe_red", Color(0.76, 0.20, 0.16), 0.72)

	_add_box(root, Vector3(2.2, 0.85, 0.6), Vector3(0.0, 0.425, 0.0), concrete_mat)
	_add_box(root, Vector3(2.2, 0.24, 0.36), Vector3(0.0, 0.97, 0.0), concrete_mat)
	if striped:
		_add_box(root, Vector3(0.45, 0.26, 0.72), Vector3(-0.6, 0.68, 0.0), stripe_mat, Vector3.ZERO, false)
		_add_box(root, Vector3(0.45, 0.26, 0.72), Vector3(0.6, 0.68, 0.0), stripe_mat, Vector3.ZERO, false)

	_add_static_box_collider(root, Vector3(2.2, 1.1, 0.6), Vector3(0.0, 0.55, 0.0))
	return root


static func fence(parent: Node3D, at: Vector3, panels: int, yaw: float = 0) -> void:
	var batch := Batch.new()
	var axes := Basis(Vector3.UP, deg_to_rad(yaw))
	for i: int in panels:
		var p := at + axes.x * (i - (panels - 1) * 0.5) * 3.2
		batch.block("PO2", texture_material("po2"), Vector3(3.02, 2.2, 0.17), p + Vector3.UP * 1.15, axes)
		batch.block("PanelFeet", concrete(), Vector3(2.6, 0.35, 0.48), p + Vector3.UP * 0.125, axes)
	for i: int in panels + 1:
		var p := at + axes.x * (i - panels * 0.5) * 3.2
		batch.block("FencePosts", concrete(), Vector3(0.18, 2.37, 0.29), p + Vector3.UP * 1.15, axes)
	batch.flush(parent, 240, true)
	var fbody := StaticBody3D.new()
	fbody.name = "FenceCollider"
	fbody.collision_layer = Contracts.LAYER_WORLD
	fbody.collision_mask = 0
	fbody.position = at + Vector3.UP * 1.15
	fbody.rotation_degrees.y = yaw
	var fcol := CollisionShape3D.new()
	var fshape := BoxShape3D.new()
	fshape.size = Vector3(float(panels) * 3.2 + 0.3, 2.35, 0.42)
	fcol.shape = fshape
	fbody.add_child(fcol)
	parent.add_child(fbody)


static func dumpster(parent: Node3D, at: Vector3) -> void:
	var green := rust(Color("568276"))
	box(parent, Vector3(2.1, 1.12, 1.25), at + Vector3.UP * 0.56, green, true)
	box(parent, Vector3(2.25, 0.12, 1.4), at + Vector3.UP * 1.18, rust(STEEL))
	for i: int in 4:
		var bag := MeshInstance3D.new()
		bag.mesh = unit("crown")
		bag.material_override = paint(BLACK if i % 2 else STEEL)
		bag.scale = Vector3(0.68, 0.58 + 0.15 * i, 0.82)
		bag.position = at + Vector3(-0.74 + i * 0.48, 1.24, 0.21 * (1 if i % 2 else -1))
		parent.add_child(bag)


static func barrel(parent: Node3D, at: Vector3, tint: Color) -> void:
	_add_cylinder(parent, 0.33, 0.33, 0.94, at + Vector3.UP * 0.47, rust(tint), 14)
	for y: float in [0.21, 0.73]:
		_add_cylinder(parent, 0.365, 0.365, 0.06, at + Vector3.UP * y, paint(STEEL), 14)
	_add_static_box_collider(parent, Vector3(0.70, 0.96, 0.70), at + Vector3.UP * 0.48)


static func tires(parent: Node3D, at: Vector3, count: int) -> void:
	var mesh := TorusMesh.new()
	mesh.inner_radius = 0.2
	mesh.outer_radius = 0.44
	mesh.rings = 16
	mesh.ring_segments = 8
	for i: int in count:
		var tire := MeshInstance3D.new()
		tire.mesh = mesh
		tire.material_override = paint(BLACK)
		tire.position = at + Vector3(0.04 * (i % 2), 0.12 + i * 0.24, 0)
		parent.add_child(tire)
	var stack_h: float = maxf(0.24, float(count) * 0.24)
	_add_static_box_collider(parent, Vector3(0.92, stack_h, 0.92), at + Vector3(0.0, stack_h * 0.5, 0.0))


static func parcel(parent: Node3D, at: Vector3) -> void:
	box(parent, Vector3(0.61, 0.42, 0.49), at + Vector3.UP * 0.21, paint(Color("ba8956")), true)
	box(parent, Vector3(0.09, 0.04, 0.49), at + Vector3.UP * 0.44, paint(Color("93613e")))
	box(parent, Vector3(0.04, 0.13, 0.2), at + Vector3(-0.325, 0.24, 0), paint(CREAM))


static func yard(parent: Node3D, depth: float) -> void:
	# Local x=0 is already outside the shoulder. Match collision to the finished slab.
	box(parent, Vector3(19, 0.19, depth), Vector3(9.5, -0.05, 0), concrete(Color("858184")), true)
	fence(parent, Vector3(19.4, -0.1, 0), int(depth / 3.2), 90)


static func landmark(kind: int) -> Node3D:
	var root := Node3D.new()
	var steel := paint(STEEL)
	var wood := texture_material("wood")
	match kind:
		0:
			root.name = "Izba"
			box(root, Vector3(8, 3.4, 6), Vector3(0, 1.7, 0), wood, true)
			for side: int in [-1, 1]:
				_add_box(root, Vector3(5.24, 0.22, 7.3), Vector3(2.35 * side, 4.52, 0), rust(Color("547272")), Vector3(0, 0, -29 * side))
				box(root, Vector3(1.7, 1.8, 0.16), Vector3(2.1 * side, 1.87, 3.08), paint(CREAM))
				box(root, Vector3(1.35, 1.42, 0.1), Vector3(2.1 * side, 1.87, 3.21), paint(AMBER, 0.85))
				box(root, Vector3(0.09, 1.42, 0.08), Vector3(2.1 * side, 1.87, 3.30), steel)
			for i: int in 11:
				box(root, Vector3(7.7 - 0.69 * i, 0.21, 6), Vector3(0, 3.505 + i * 0.21, 0), wood)
			box(root, Vector3(0.7, 2.7, 0.72), Vector3(-2, 5.2, 0), texture_material("brick"))
			box(root, Vector3(1.2, 2.42, 0.24), Vector3(0, 1.21, 3.12), rust(Color("508484")))
			var yard_fence := Batch.new()
			for i: int in 37:
				if abs(i - 18) > 2:
					yard_fence.block("Pickets", wood, Vector3(0.23, 1.5, 0.13), Vector3((i - 18) * 0.36, 0.75, 6))
			for x: int in [-1, 1]:
				yard_fence.block("FenceRail", wood, Vector3(5.82, 0.18, 0.14), Vector3(x * 3.86, 0.98, 5.865))
			yard_fence.flush(root)
			_add_static_box_collider(root, Vector3(5.82, 1.5, 0.3), Vector3(-3.86, 0.75, 5.95))
			_add_static_box_collider(root, Vector3(5.82, 1.5, 0.3), Vector3(3.86, 0.75, 5.95))
		1:
			root.name = "WaterTower"
			_add_cylinder(root, 2.2, 3, 13, Vector3(0, 6.5, 0), texture_material("brick"), 16)
			_add_static_box_collider(root, Vector3(5.4, 13.0, 5.4), Vector3(0, 6.5, 0))
			_add_cylinder(root, 3.7, 2.2, 1.4, Vector3(0, 13.7, 0), concrete(), 16)
			_add_cylinder(root, 3.7, 3.7, 4, Vector3(0, 16.4, 0), rust(Color("878990")), 16)
			_add_cylinder(root, 0.28, 4, 2, Vector3(0, 19.4, 0), rust(RED), 16)
			for y: float in [3, 7, 11]:
				box(root, Vector3(0.68, 1.5, 0.44), Vector3(0, y, 3 - y * 0.06), steel)
		_:
			root.name = "Transformer"
			box(root, Vector3(5, 3.7, 4), Vector3(0, 1.85, 0), concrete(), true)
			box(root, Vector3(5.6, 0.32, 4.6), Vector3(0, 3.86, 0), rust(STEEL))
			for side: int in [-1, 1]:
				box(root, Vector3(1.68, 2.65, 0.14), Vector3(side, 1.38, 2.07), rust(Color("627775")))
				for i: int in 5:
					box(root, Vector3(1.33, 0.08, 0.08), Vector3(side, 0.42 + i * 0.16, 2.18), steel)
			Signs.plate(root, "tp_2034", Vector2(2.2, 0.82), Vector3(0, 3.17, 2.04))
			Signs.plate(root, "tp_hazard", Vector2(0.86, 0.86), Vector3(1, 1.91, 2.18))
	return root
