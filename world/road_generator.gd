class_name RoadGenerator
extends RefCounted
## Deterministic procedural road & terrain chunk builder.
## Road proceeds along -Z starting at z = 0. Curves seamlessly connect across chunk boundaries.

const P = preload("res://world/environment/prop_factory.gd")
const Signs = preload("res://assets/textures/sign_board.gd")

const ROAD_WIDTH_M: float = 11.0
const SHOULDER_WIDTH_M: float = 3.5
const TERRAIN_HALF_WIDTH_M: float = 90.0 # Total flanking ground width = 180m
const SEGMENTS_PER_CHUNK: int = 25 # 10m per longitudinal slice on 250m chunk


static func get_road_center_x(true_z: float, world_seed: int) -> float:
	if true_z >= -150.0:
		return 0.0
	var ramp_t: float = clampf((-150.0 - true_z) / 220.0, 0.0, 1.0)
	var smooth: float = ramp_t * ramp_t * (3.0 - 2.0 * ramp_t)
	var s1: float = float(abs(world_seed) % 997) * 0.17
	var s2: float = float(abs(world_seed) % 613) * 0.29
	var curve: float = sin(true_z * 0.0042 + s1) * 26.0 + sin(true_z * 0.0017 + s2) * 18.0
	return curve * smooth


static func get_road_tangent_x(true_z: float, world_seed: int) -> float:
	var x0: float = get_road_center_x(true_z + 1.0, world_seed)
	var x1: float = get_road_center_x(true_z - 1.0, world_seed)
	return (x1 - x0) * 0.5


static func get_road_yaw(true_z: float, world_seed: int) -> float:
	# Heading angle around Y when moving toward -Z
	var dx_dz: float = get_road_tangent_x(true_z, world_seed)
	return atan2(-dx_dz, 1.0)


static func build_chunk(
	chunk_idx: int,
	world_seed: int,
	world_origin_offset_z: float,
	is_poi_chunk: bool = false
) -> Node3D:
	var chunk := Node3D.new()
	chunk.name = "RoadChunk_%d" % chunk_idx

	var rng := RandomNumberGenerator.new()
	rng.seed = int(world_seed * 73856093) ^ int(chunk_idx * 19349663)

	var chunk_true_z_start: float = -float(chunk_idx) * Contracts.CHUNK_LENGTH_M
	var chunk_local_z_origin: float = chunk_true_z_start + world_origin_offset_z
	chunk.position = Vector3(0.0, 0.0, chunk_local_z_origin)

	# Build unified road + shoulder + terrain meshes and collision
	_build_road_and_terrain_meshes(chunk, chunk_true_z_start, world_seed)
	if is_poi_chunk:
		_build_speed_bumps(chunk, chunk_true_z_start, world_seed)
	_build_roadside_props(chunk, chunk_idx, chunk_true_z_start, world_seed, rng, is_poi_chunk)

	return chunk


static func _build_speed_bumps(chunk: Node3D, true_z_start: float, world_seed: int) -> void:
	var bump_group := Node3D.new()
	bump_group.name = "SpeedBumps"
	var yellow := P.paint(P.AMBER)
	var black := P.paint(P.BLACK)
	for local_z: float in [-42.0, -206.0]:
		var cx: float = get_road_center_x(true_z_start + local_z, world_seed)
		var yaw: float = get_road_yaw(true_z_start + local_z, world_seed)
		var bump := Node3D.new()
		bump.position = Vector3(cx, 0.0, local_z)
		bump.rotation.y = yaw
		# Alternating stripes raised cleanly above y=0.0 asphalt (top y=0.088, bottom y=-0.040 -> >=40mm clear!)
		for s: int in 10:
			var sx: float = -4.5 + float(s) * 1.0
			P._add_box(bump, Vector3(0.96, 0.128, 0.72), Vector3(sx, 0.024, 0.0), yellow if s % 2 == 0 else black, Vector3.ZERO, false)
		P._add_static_box_collider(bump, Vector3(10.0, 0.09, 0.78), Vector3(0.0, 0.043, 0.0))
		bump_group.add_child(bump)
	chunk.add_child(bump_group)


static func _build_road_and_terrain_meshes(chunk: Node3D, true_z_start: float, world_seed: int) -> void:
	var road_half: float = ROAD_WIDTH_M * 0.5
	var shoulder_half: float = road_half + SHOULDER_WIDTH_M

	var road_st := SurfaceTool.new()
	road_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var shoulder_st := SurfaceTool.new()
	shoulder_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var ground_st := SurfaceTool.new()
	ground_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var step_z: float = Contracts.CHUNK_LENGTH_M / float(SEGMENTS_PER_CHUNK)
	for i: int in range(SEGMENTS_PER_CHUNK):
		var local_z0: float = -float(i) * step_z
		var local_z1: float = -float(i + 1) * step_z
		var true_z0: float = true_z_start + local_z0
		var true_z1: float = true_z_start + local_z1
		var cx0: float = get_road_center_x(true_z0, world_seed)
		var cx1: float = get_road_center_x(true_z1, world_seed)

		# Asphalt road deck at y = 0.0
		_add_quad(
			road_st,
			Vector3(cx0 - road_half, 0.0, local_z0),
			Vector3(cx0 + road_half, 0.0, local_z0),
			Vector3(cx1 + road_half, 0.0, local_z1),
			Vector3(cx1 - road_half, 0.0, local_z1),
			Vector2(0, i * 0.4),
			Vector2(1, (i + 1) * 0.4)
		)

		# Dirt shoulders left & right slightly recessed
		_add_quad(
			shoulder_st,
			Vector3(cx0 - shoulder_half, -0.03, local_z0),
			Vector3(cx0 - road_half, 0.0, local_z0),
			Vector3(cx1 - road_half, 0.0, local_z1),
			Vector3(cx1 - shoulder_half, -0.03, local_z1),
			Vector2(0.0, float(i)),
			Vector2(1.0, float(i + 1))
		)
		_add_quad(
			shoulder_st,
			Vector3(cx0 + road_half, 0.0, local_z0),
			Vector3(cx0 + shoulder_half, -0.03, local_z0),
			Vector3(cx1 + shoulder_half, -0.03, local_z1),
			Vector3(cx1 + road_half, 0.0, local_z1),
			Vector2(0.0, float(i)),
			Vector2(1.0, float(i + 1))
		)

		# Flanking terrain (180m total width)
		_add_quad(
			ground_st,
			Vector3(cx0 - TERRAIN_HALF_WIDTH_M, -0.18, local_z0),
			Vector3(cx0 - shoulder_half, -0.03, local_z0),
			Vector3(cx1 - shoulder_half, -0.03, local_z1),
			Vector3(cx1 - TERRAIN_HALF_WIDTH_M, -0.18, local_z1),
			Vector2(0.0, float(i)),
			Vector2(9.0, float(i + 1))
		)
		_add_quad(
			ground_st,
			Vector3(cx0 + shoulder_half, -0.03, local_z0),
			Vector3(cx0 + TERRAIN_HALF_WIDTH_M, -0.18, local_z0),
			Vector3(cx1 + TERRAIN_HALF_WIDTH_M, -0.18, local_z1),
			Vector3(cx1 + shoulder_half, -0.03, local_z1),
			Vector2(0.0, float(i)),
			Vector2(9.0, float(i + 1))
		)

	road_st.generate_normals()
	shoulder_st.generate_normals()
	ground_st.generate_normals()

	var road_mesh: ArrayMesh = road_st.commit()
	var shoulder_mesh: ArrayMesh = shoulder_st.commit()
	var ground_mesh: ArrayMesh = ground_st.commit()

	var road_mat := P.texture_material("asphalt_road")
	var shoulder_mat := P.texture_material("dirt_shoulder")
	var ground_mat := P.texture_material("autumn_ground")

	var road_mi := MeshInstance3D.new()
	road_mi.name = "AsphaltRoad"
	road_mi.mesh = road_mesh
	road_mi.material_override = road_mat
	road_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	chunk.add_child(road_mi)

	var shoulder_mi := MeshInstance3D.new()
	shoulder_mi.name = "DirtShoulders"
	shoulder_mi.mesh = shoulder_mesh
	shoulder_mi.material_override = shoulder_mat
	shoulder_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	chunk.add_child(shoulder_mi)

	var ground_mi := MeshInstance3D.new()
	ground_mi.name = "TerrainGround"
	ground_mi.mesh = ground_mesh
	ground_mi.material_override = ground_mat
	ground_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	chunk.add_child(ground_mi)

	# Build unified StaticBody3D collision for road, shoulders, and ground
	var body := StaticBody3D.new()
	body.name = "ChunkCollision"
	body.collision_layer = Contracts.LAYER_WORLD
	body.collision_mask = 0
	for pair: Array in [
		["RoadCol", road_mesh],
		["ShoulderCol", shoulder_mesh],
		["GroundCol", ground_mesh],
	]:
		var col := CollisionShape3D.new()
		col.name = str(pair[0])
		col.shape = (pair[1] as ArrayMesh).create_trimesh_shape()
		body.add_child(col)
	chunk.add_child(body)


static func _add_quad(
	st: SurfaceTool,
	p0: Vector3,
	p1: Vector3,
	p2: Vector3,
	p3: Vector3,
	uv0: Vector2,
	uv1: Vector2
) -> void:
	# Counter-clockwise winding facing +Y
	st.set_uv(uv0)
	st.add_vertex(p0)
	st.set_uv(Vector2(uv0.x, uv1.y))
	st.add_vertex(p3)
	st.set_uv(Vector2(uv1.x, uv0.y))
	st.add_vertex(p1)

	st.set_uv(Vector2(uv1.x, uv0.y))
	st.add_vertex(p1)
	st.set_uv(Vector2(uv0.x, uv1.y))
	st.add_vertex(p3)
	st.set_uv(uv1)
	st.add_vertex(p2)


static func _build_roadside_props(chunk: Node3D, idx: int, start: float, world_seed: int, rng: RandomNumberGenerator, poi: bool) -> void:
	var props := Node3D.new()
	props.name = "Props"
	chunk.add_child(props)
	_utilities(props, idx, start, world_seed, poi)
	_forest(props, idx, start, world_seed, rng, poi)
	if idx < 0:
		return

	var dist := float(idx) * Contracts.CHUNK_LENGTH_M
	if idx % 2 == 0:
		var remaining := maxi(1, roundi((Contracts.FULL_JOURNEY_DISTANCE_M - dist) / 1000))
		var km := (Contracts.MVP_CHECKPOINT_DISTANCE_M - dist) / 1000.0
		var bottom := "КПП — %.1f КМ" % km if km > 0 else "ПРОЕХАНО %.1f КМ" % (dist / 1000.0)
		var sign := P.create_road_sign("НОРМАЛЬСК — %d КМ" % remaining, bottom)
		P.place(props, sign, Vector3(get_road_center_x(start - 38, world_seed) + 8.6, -0.05, -38))

	var landmark := P.landmark(idx % 3)
	P.place(props, landmark, Vector3(get_road_center_x(start - 82, world_seed) - 23, -0.12, -82), 68)
	if idx % 3 == 2:
		P.fence(props, landmark.position + Vector3(-5, 0, 0), 6, 90)
	if idx % 3 != 1:
		P.place(props, P.create_panel_building(rng), Vector3(get_road_center_x(start - 174, world_seed) - 39, -0.2, -174), 70)
	if not poi and idx % 4 == 2:
		P.place(props, P.create_bus_stop("ОСТАНОВКА «ТУПИК %d»" % (idx * 3)), Vector3(get_road_center_x(start - 125, world_seed) + 11, -0.16, -125), -90)
	if idx % 2 == 1:
		var truck := idx % 4 == 1
		var offset := 10.4 if truck else 9.5
		P.place(props, P.create_car_wreck(rng, truck), Vector3(get_road_center_x(start - 138, world_seed) - offset, -0.08, -138), rng.randf_range(-20, 20))
	var ad := Node3D.new()
	ad.name = "Billboard"
	P.place(props, ad, Vector3(get_road_center_x(start - 211, world_seed) + 12.5, -0.1, -211), -26)
	for x: int in [-2, 2]:
		P.box(ad, Vector3(0.24, 4, 0.28), Vector3(x, 2, 0), P.rust(P.STEEL), true)
	P.box(ad, Vector3(8.7, 3.1, 0.24), Vector3(0, 5.55, 0), P.rust())
	Signs.plate(ad, "billboard_%d" % (idx % 4), Vector2(8.36, 2.82), Vector3(0, 5.55, 0.16))


static func _utilities(props: Node3D, idx: int, start: float, world_seed: int, poi: bool) -> void:
	var batch := P.Batch.new()
	var steel := P.paint(P.STEEL)
	var white := P.paint(P.CREAM)
	var black := P.paint(P.BLACK)
	var wire := P.paint(Color("17181a"))
	# Each pole owns its outgoing span, including the last span into the next chunk.
	for i: int in 5:
		var z := -25.0 - i * 50
		var base := Vector3(get_road_center_x(start + z, world_seed) - 12, -0.12, z)
		var next := Vector3(get_road_center_x(start + z - 50, world_seed) - 12, -0.12, z - 50)
		batch.block("ConcretePoles", P.concrete(), Vector3(0.31, 9.1, 0.31), base + Vector3.UP * 4.55)
		P._add_static_box_collider(props, Vector3(0.36, 6.0, 0.36), base + Vector3.UP * 3.0)
		batch.block("Crossarms", steel, Vector3(3.2, 0.17, 0.23), base + Vector3.UP * 9.185)
		for dx: float in [-1.34, 0, 1.34]:
			var anchor := Vector3(dx, 9.54, 0)
			batch.block("Porcelain", white, Vector3(0.15, 0.3, 0.15), base + Vector3(dx, 9.42, 0))
			var prev := base + anchor
			for j: int in range(1, 9):
				var t := j / 8.0
				var pt := base.lerp(next, t) + anchor - Vector3.UP * (5.8 * t * (1 - t))
				batch.span("PowerLines", wire, prev, pt, 0.042, 0.042)
				prev = pt
		if i % 2 == 0 and idx >= 0 and not (i == 2 and (poi or idx % 4 == 2)):
			P.place(props, P.create_streetlamp(i != 4), Vector3(base.x + 21.6, -0.09, z), 180)
	for side: int in [-1, 1]:
		for i: int in 25:
			var z := -5.0 - i * 10
			if (idx == 0 and z > -32) or (idx == -1 and z < -216) or (idx == 20 and z > -22) or (idx == 19 and z < -228):
				continue
			if poi and side > 0 and z < -55 and z > -195:
				continue
			var x := get_road_center_x(start + z, world_seed)
			var pos := Vector3(x + side * 6.62, 0, z)
			if i % 2 == 0:
				batch.block("WhitePosts", white, Vector3(0.16, 0.78, 0.17), pos + Vector3.UP * 0.33)
				batch.block("BlackBands", black, Vector3(0.16, 0.23, 0.17), pos + Vector3.UP * 0.835)
				batch.block("RedReflectors" if side > 0 else "WhiteReflectors", P.paint(P.RED if side > 0 else P.CREAM, 0.9), Vector3(0.11, 0.11, 0.06), pos + Vector3(0, 0.84, 0.115))
			if i < 6 or i > 18 or (side > 0 and i in [11, 12, 13]):
				continue
			var rail := Vector3(x + side * 7.3, 0.64, z)
			batch.block("RailSupports", steel, Vector3(0.15, 0.84, 0.18), rail + Vector3(side * 0.15, -0.3, 0))
			var end := Vector3(get_road_center_x(start + z - 10, world_seed) + side * 7.3, 0.64, z - 10)
			var joint := (end - rail).normalized() * 0.015
			batch.span("GuardRails", P.rust(Color("afbfc6")), rail + joint, end - joint, 0.14, 0.28)
	batch.flush(props)


static func _forest(props: Node3D, idx: int, start: float, world_seed: int, rng: RandomNumberGenerator, poi: bool) -> void:
	var canopy := P.Batch.new()
	var understory := P.Batch.new()
	var grass := P.Batch.new()
	var dry_grass := P.paint(Color("a78948"))
	var bushes := P.paint(Color("706630"))
	var stone := P.paint(Color("656361"))
	var colliders := StaticBody3D.new()
	colliders.name = "ForestColliders"
	colliders.collision_layer = Contracts.LAYER_WORLD
	colliders.collision_mask = 0
	props.add_child(colliders)
	for side: int in [-1, 1]:
		for i: int in 520:
			var z := -rng.randf_range(1, 249)
			var d := rng.randf_range(14, 76) if i < 178 else rng.randf_range(9.3, 36)
			if side < 0 and absf(z + 138) < 4 and d < 13:
				continue
			if (idx == 0 and z > -32 or idx == -1 and z < -218) and d < 28:
				continue
			if poi and side > 0 and z > -195 and z < -55 and d < 53:
				continue
			if (idx == 20 and z > -30 or idx == 19 and z < -230) and d < 24:
				continue
			if side < 0 and ((absf(z + 82) < 14 and d < 33) or (absf(z + 174) < 17 and d < 52)):
				continue
			if side > 0 and d < 19 and (absf(z + 125) < 7 or absf(z + 211) < 6):
				continue
			var pos := Vector3(get_road_center_x(start + z, world_seed) + d * side, -0.11 - d * 0.0015, z)
			var axes := Basis(Vector3.UP, rng.randf() * TAU)
			var scale := rng.randf_range(0.74, 1.46)
			if i < 178:
				P.tree(canopy, rng, pos, rng.randf() < (0.32 if d < 36 else 0.68), scale)
				var tcol := CollisionShape3D.new()
				var tshape := CylinderShape3D.new()
				tshape.radius = 0.21 * scale
				tshape.height = 5.5 * scale
				tcol.shape = tshape
				tcol.position = pos + Vector3.UP * (2.75 * scale)
				colliders.add_child(tcol)
			elif i < 240:
				understory.add("Bushes", P.unit("crown"), bushes, Vector3(2.4, 1.5, 1.9) * scale, pos + Vector3.UP * 0.47, axes)
			elif i < 260:
				understory.add("Boulders", P.unit("crown"), stone, Vector3(1.5, 1.1, 1.8) * scale, pos, axes)
				var bcol := CollisionShape3D.new()
				var bshape := SphereShape3D.new()
				bshape.radius = 0.62 * scale
				bcol.shape = bshape
				bcol.position = pos + Vector3.UP * 0.15
				colliders.add_child(bcol)
			elif i < 270 and d > 15:
				var log_basis := axes * Basis(Vector3.RIGHT, PI / 2)
				understory.add("Logs", P.unit("trunk"), P.texture_material("wood"), Vector3(0.48, 4.5, 0.48), pos + Vector3.UP * 0.21, log_basis)
				var lcol := CollisionShape3D.new()
				var lshape := BoxShape3D.new()
				lshape.size = Vector3(0.46, 4.4, 0.46)
				lcol.shape = lshape
				lcol.transform = Transform3D(log_basis, pos + Vector3.UP * 0.21)
				colliders.add_child(lcol)
			else:
				for blade: int in 3:
					var tilt := (blade - 1) * 0.41
					grass.add("DryGrass", P.unit("cone"), dry_grass, Vector3(0.19, 0.84, 0.14) * scale, pos + axes * Vector3(-tilt * 0.56, 0.31, 0), axes * Basis(Vector3.BACK, tilt))
	canopy.flush(props, 395, true)
	understory.flush(props, 240)
	grass.flush(props, 245)


static func create_toll_barrier(world_pos: Vector3, yaw_rad: float = 0.0) -> Node3D:
	## Spawns an interactive toll barrier for the «ПЛАТНАЯ ДОРОГА» event.
	var barrier := Node3D.new()
	barrier.name = "TollBarrier"
	barrier.position = world_pos
	barrier.rotation.y = yaw_rad

	var booth_mat := P.make_material("toll_booth", Color(0.55, 0.56, 0.52), 0.85)
	var stripe_mat := P.make_material("toll_red", Color(0.85, 0.16, 0.12), 0.6)
	var white_mat := P.make_material("toll_white", Color(0.92, 0.92, 0.90), 0.6)

	var booth := MeshInstance3D.new()
	var booth_mesh := BoxMesh.new()
	booth_mesh.size = Vector3(2.2, 2.8, 2.2)
	booth.mesh = booth_mesh
	booth.material_override = booth_mat
	booth.position = Vector3(6.4, 1.4, 0.0)
	barrier.add_child(booth)

	var arm_pivot := Node3D.new()
	arm_pivot.name = "ArmPivot"
	arm_pivot.position = Vector3(5.3, 1.15, 0.0)
	barrier.add_child(arm_pivot)

	for i: int in range(6):
		var seg := MeshInstance3D.new()
		var seg_mesh := BoxMesh.new()
		seg_mesh.size = Vector3(1.8, 0.16, 0.16)
		seg.mesh = seg_mesh
		seg.material_override = stripe_mat if i % 2 == 0 else white_mat
		seg.position = Vector3(-0.9 - float(i) * 1.8, 0.0, 0.0)
		arm_pivot.add_child(seg)

	var body := StaticBody3D.new()
	body.name = "BarrierCollider"
	body.collision_layer = Contracts.LAYER_WORLD
	body.collision_mask = 0
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(10.8, 1.4, 0.4)
	col.shape = shape
	col.position = Vector3(0.0, 0.7, 0.0)
	body.add_child(col)
	barrier.add_child(body)

	var interact_area := Area3D.new()
	interact_area.name = "PayTerminal"
	interact_area.collision_layer = Contracts.LAYER_INTERACTABLE
	interact_area.collision_mask = 0
	interact_area.position = Vector3(5.2, 1.2, 0.8)
	var area_col := CollisionShape3D.new()
	var area_shape := BoxShape3D.new()
	area_shape.size = Vector3(1.4, 1.6, 1.4)
	area_col.shape = area_shape
	interact_area.add_child(area_col)

	var inter := Interactable.new()
	inter.interact_id = &"toll_barrier_pay"
	inter.prompt_text = "Оплатить проезд (50 ₽) [E]"
	inter.secondary_prompt_text = "Сломать / объехать"
	inter.interacted.connect(func(_actor: Node, _action: StringName) -> void:
		if GameManager.rubles >= 50:
			GameManager.add_rubles(-50)
			EventBus.notification_posted.emit("ПРОЕЗД ОПЛАЧЕН", "Шлагбаум ООО «Платный Воздух» открыт.", "info", "ОПЛАЧЕНО")
		else:
			EventBus.notification_posted.emit("ЛЬГОТНЫЙ ПРОПУСК", "Денег нет, но вы держитесь. Шлагбаум поднят в долг.", "warning", "ДОЛГ")
		arm_pivot.rotation_degrees = Vector3(0.0, 0.0, -78.0)
		body.collision_layer = 0
		inter.enabled = false
		GameManager.clear_effect(Contracts.EFFECT_TOLL_ROAD)
	)
	interact_area.add_child(inter)
	barrier.add_child(interact_area)

	var sign_node := P.create_road_sign("ПЛАТНАЯ ДОРОГА", "50 ₽ ЗА ПОЛОСУ", Color(0.70, 0.22, 0.16))
	sign_node.position = Vector3(-6.8, 0.0, 0.0)
	barrier.add_child(sign_node)

	return barrier
