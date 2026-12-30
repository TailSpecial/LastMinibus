class_name RknTower
extends "res://enemies/enemy_base.gd"
## Main Threat: 15-meter tall rusty mechanical RKN walking tower («РосКомНадзор за Реальностью»).
## Full 7-state FSM (IDLE, PATROL, DETECT, SCAN, RESTRICT, CHASE, COOLDOWN) with all 6 abilities
## and real counterplay (stealth with lights/engine off, line-of-sight break, old_nokia shield, rkn_coupon, wheel_certificate).

const PropFactoryScript = preload("res://world/environment/prop_factory.gd")

@export var patrol_radius_m: float = 38.0
@export var detect_range_m: float = 95.0
@export var scan_duration_sec: float = 4.2
@export var restrict_cooldown_sec: float = 20.0
@export var walk_speed_mps: float = 5.2
@export var chase_speed_mps: float = 8.4

var current_state: Contracts.RknState = Contracts.RknState.PATROL
var scan_progress: float = 0.0
var _state_timer: float = 0.0
var _patrol_origin: Vector3 = Vector3.ZERO
var _patrol_target: Vector3 = Vector3.ZERO
var _walk_phase: float = 0.0
var _last_stomp_half: int = 0
var _chosen_ability_idx: int = 0
var _last_emitted_state: int = -1
var _rng := RandomNumberGenerator.new()

var _body_pivot: Node3D = null
var _head_pivot: Node3D = null
var _legs: Array[Node3D] = []
var _eye_mesh: MeshInstance3D = null
var _eye_mat: StandardMaterial3D = null
var _scan_spot: SpotLight3D = null
var _scan_cone: MeshInstance3D = null
var _scan_cone_mat: StandardMaterial3D = null
var _beacon_lights: Array[OmniLight3D] = []
var _label_3d: Label3D = null

const ABILITIES: Array[Dictionary] = [
	{
		"effect": Contracts.EFFECT_SPEED_THROTTLING,
		"title": "ЗАМЕДЛЕНИЕ СКОРОСТИ",
		"reason": "Превышен лимит свободного перемещения по федеральной трассе.",
		"warning": "ОБНАРУЖЕНО УСКОРЕНИЕ! Готовится замедление скорости...",
		"duration": 18.0,
		"counterplay": "Заглушите двигатель и выключите фары, или используйте талон РКН.",
	},
	{
		"effect": Contracts.EFFECT_WHITE_LIST,
		"title": "БЕЛЫЙ СПИСОК МАРШРУТОВ",
		"reason": "Отклонение от одобренного списка направлений на Нормальск.",
		"warning": "МАРШРУТ НЕ В БЕЛОМ СПИСКЕ! Идёт проверка навигации...",
		"duration": 20.0,
		"counterplay": "Спрячьтесь вне красного луча или примените справку о наличии колёс.",
	},
	{
		"effect": Contracts.EFFECT_NAVIGATION_BLOCK,
		"title": "БЛОКИРОВКА НАВИГАЦИИ",
		"reason": "GPS-координаты временно заменены рекомендацией «ехать прямо».",
		"warning": "СИГНАЛ ГЛОНАСС/GPS ПЕРЕХВАЧЕН! Скан компаса...",
		"duration": 22.0,
		"counterplay": "Двигайтесь по дорожным знакам или установите «Старую Nokia».",
	},
	{
		"effect": Contracts.EFFECT_ELECTRONICS_BLOCK,
		"title": "БЛОКИРОВКА ЭЛЕКТРОНИКИ",
		"reason": "Профилактическое отключение фар, приборки и радиоприёмника.",
		"warning": "ЗАФИКСИРОВАНА ИМПОРТНАЯ ЭЛЕКТРОНИКА! Идёт скан...",
		"duration": 16.0,
		"counterplay": "Установите «Старую Nokia 3310» в слот электроники для защиты.",
	},
	{
		"effect": Contracts.EFFECT_GOVERNMENT_REQUEST,
		"title": "ЗАПРОС ИЗ ВЕДОМСТВА",
		"reason": "Требуется подтверждение наличия колёс и маршрутного листа.",
		"warning": "ФОРМИРУЕТСЯ МЕЖВЕДОМСТВЕННЫЙ ЗАПРОС! Не дёргайтесь...",
		"duration": 20.0,
		"counterplay": "Предъявите «Справку о наличии колёс» или вырвитесь из зоны скана.",
	},
	{
		"effect": Contracts.EFFECT_INTERNET_BY_COUPON,
		"title": "ИНТЕРНЕТ ПО ТАЛОНАМ",
		"reason": "Лимит радиообмена и телеметрии исчерпан на текущий квартал.",
		"warning": "КАНАЛ СВЯЗИ ПЕРЕГРУЖЕН! Выдаётся талонный режим...",
		"duration": 24.0,
		"counterplay": "Используйте «Талон на интернет» или отъедьте за пределы 100 м.",
	},
]


func _ready() -> void:
	enemy_id = &"rkn_tower"
	add_to_group("rkn_towers")
	_rng.randomize()
	_patrol_origin = global_position
	_pick_new_patrol_target()
	_build_tower_mesh()
	_transition_to(Contracts.RknState.PATROL, "")


func _build_tower_mesh() -> void:
	# Clear placeholder children if loaded from minimal tscn
	for child: Node in get_children():
		if child.name != "CollisionBody":
			child.queue_free()

	var rust_mat := PropFactoryScript.make_material("rkn_rust", Color(0.36, 0.22, 0.17), 0.88, 0.45)
	var steel_mat := PropFactoryScript.make_material("rkn_steel", Color(0.24, 0.25, 0.26), 0.72, 0.65)
	var dark_mat := PropFactoryScript.make_material("rkn_dark", Color(0.11, 0.11, 0.12), 0.90, 0.3)

	_eye_mat = StandardMaterial3D.new()
	_eye_mat.albedo_color = Color(1.0, 0.16, 0.12)
	_eye_mat.emission_enabled = true
	_eye_mat.emission = Color(1.0, 0.14, 0.10)
	_eye_mat.emission_energy_multiplier = 4.2

	_scan_cone_mat = StandardMaterial3D.new()
	_scan_cone_mat.albedo_color = Color(1.0, 0.12, 0.10, 0.20)
	_scan_cone_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_scan_cone_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_scan_cone_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	_body_pivot = Node3D.new()
	_body_pivot.name = "BodyPivot"
	add_child(_body_pivot)

	# 4 Articulated mechanical legs (~5.8m tall stance)
	var leg_angles: Array[float] = [45.0, 135.0, 225.0, 315.0]
	_legs.clear()
	for i: int in range(4):
		var ang: float = deg_to_rad(leg_angles[i])
		var hip := Node3D.new()
		hip.name = "Leg_%d" % i
		hip.position = Vector3(cos(ang) * 1.4, 5.4, sin(ang) * 1.4)
		hip.rotation.y = -ang

		var upper := MeshInstance3D.new()
		var upper_mesh := BoxMesh.new()
		upper_mesh.size = Vector3(2.4, 0.42, 0.42)
		upper.mesh = upper_mesh
		upper.material_override = rust_mat
		upper.position = Vector3(1.1, -0.7, 0.0)
		upper.rotation_degrees = Vector3(0.0, 0.0, -32.0)
		hip.add_child(upper)

		var lower := MeshInstance3D.new()
		var lower_mesh := BoxMesh.new()
		lower_mesh.size = Vector3(0.36, 4.9, 0.36)
		lower.mesh = lower_mesh
		lower.material_override = steel_mat
		lower.position = Vector3(2.35, -3.1, 0.0)
		lower.rotation_degrees = Vector3(0.0, 0.0, 8.0)
		hip.add_child(lower)

		var foot := MeshInstance3D.new()
		var foot_mesh := BoxMesh.new()
		foot_mesh.size = Vector3(1.1, 0.28, 0.9)
		foot.mesh = foot_mesh
		foot.material_override = dark_mat
		foot.position = Vector3(2.55, -5.3, 0.0)
		hip.add_child(foot)

		_body_pivot.add_child(hip)
		_legs.append(hip)

	# Heavy pelvis platform (y = 5.4m)
	var base := MeshInstance3D.new()
	var base_mesh := CylinderMesh.new()
	base_mesh.top_radius = 1.9
	base_mesh.bottom_radius = 2.2
	base_mesh.height = 1.2
	base_mesh.radial_segments = 8
	base.mesh = base_mesh
	base.material_override = steel_mat
	base.position = Vector3(0.0, 5.5, 0.0)
	_body_pivot.add_child(base)

	# Lattice tower core (5.5m -> 13.0m)
	var corner_offsets: Array[Vector2] = [
		Vector2(-1.1, -1.1),
		Vector2(1.1, -1.1),
		Vector2(-1.1, 1.1),
		Vector2(1.1, 1.1),
	]
	for co: Vector2 in corner_offsets:
		var strut := MeshInstance3D.new()
		var strut_mesh := BoxMesh.new()
		strut_mesh.size = Vector3(0.24, 7.6, 0.24)
		strut.mesh = strut_mesh
		strut.material_override = rust_mat
		strut.position = Vector3(co.x * 0.85, 9.4, co.y * 0.85)
		strut.rotation_degrees = Vector3(co.y * 3.5, 0.0, -co.x * 3.5)
		_body_pivot.add_child(strut)

	for level: int in range(4):
		var y_lvl: float = 6.9 + float(level) * 1.75
		var w: float = lerpf(2.2, 1.5, float(level) / 3.0)
		var ring := MeshInstance3D.new()
		var ring_mesh := BoxMesh.new()
		ring_mesh.size = Vector3(w, 0.2, w)
		ring.mesh = ring_mesh
		ring.material_override = steel_mat
		ring.position = Vector3(0.0, y_lvl, 0.0)
		_body_pivot.add_child(ring)

	# Rotating armored head / eye housing (y = 13.2m)
	_head_pivot = Node3D.new()
	_head_pivot.name = "HeadPivot"
	_head_pivot.position = Vector3(0.0, 13.2, 0.0)
	_body_pivot.add_child(_head_pivot)

	var head_box := MeshInstance3D.new()
	var head_mesh := BoxMesh.new()
	head_mesh.size = Vector3(2.4, 1.8, 2.6)
	head_box.mesh = head_mesh
	head_box.material_override = rust_mat
	_head_pivot.add_child(head_box)

	# Red scanning eye facing -Z
	_eye_mesh = MeshInstance3D.new()
	var eye_sph := SphereMesh.new()
	eye_sph.radius = 0.56
	eye_sph.height = 1.12
	_eye_mesh.mesh = eye_sph
	_eye_mesh.material_override = _eye_mat
	_eye_mesh.position = Vector3(0.0, 0.0, -1.25)
	_head_pivot.add_child(_eye_mesh)

	# Volumetric-style translucent red scan cone
	_scan_cone = MeshInstance3D.new()
	var cone_mesh := CylinderMesh.new()
	cone_mesh.top_radius = 0.45
	cone_mesh.bottom_radius = 7.5
	cone_mesh.height = 38.0
	cone_mesh.radial_segments = 16
	cone_mesh.cap_top = false
	cone_mesh.cap_bottom = false
	_scan_cone.mesh = cone_mesh
	_scan_cone.material_override = _scan_cone_mat
	_scan_cone.position = Vector3(0.0, -2.5, -19.5)
	_scan_cone.rotation_degrees = Vector3(82.0, 0.0, 0.0)
	_scan_cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_head_pivot.add_child(_scan_cone)

	_scan_spot = SpotLight3D.new()
	_scan_spot.light_color = Color(1.0, 0.14, 0.10)
	_scan_spot.light_energy = 7.5
	_scan_spot.spot_range = 62.0
	_scan_spot.spot_angle = 26.0
	_scan_spot.position = Vector3(0.0, 0.0, -1.5)
	_scan_spot.rotation_degrees = Vector3(-16.0, 0.0, 0.0)
	_head_pivot.add_child(_scan_spot)

	# Antennae array reaching ~16m height + loudspeakers
	for ax: float in [-0.75, 0.0, 0.75]:
		var ant := MeshInstance3D.new()
		var ant_mesh := CylinderMesh.new()
		ant_mesh.top_radius = 0.025
		ant_mesh.bottom_radius = 0.055
		ant_mesh.height = 3.2 if absf(ax) < 0.1 else 2.2
		ant.mesh = ant_mesh
		ant.material_override = steel_mat
		ant.position = Vector3(ax, 1.9, 0.4)
		_head_pivot.add_child(ant)

	var speaker_l := MeshInstance3D.new()
	var sp_mesh := CylinderMesh.new()
	sp_mesh.top_radius = 0.42
	sp_mesh.bottom_radius = 0.14
	sp_mesh.height = 0.65
	speaker_l.mesh = sp_mesh
	speaker_l.material_override = dark_mat
	speaker_l.position = Vector3(-1.35, -0.35, -0.95)
	speaker_l.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	_head_pivot.add_child(speaker_l)

	var speaker_r := speaker_l.duplicate() as MeshInstance3D
	speaker_r.position = Vector3(1.35, -0.35, -0.95)
	_head_pivot.add_child(speaker_r)

	# Flashing warning beacons
	_beacon_lights.clear()
	for bx: float in [-1.0, 1.0]:
		var beacon := OmniLight3D.new()
		beacon.light_color = Color(1.0, 0.25, 0.10)
		beacon.light_energy = 2.8
		beacon.omni_range = 14.0
		beacon.position = Vector3(bx, 1.25, 0.8)
		_head_pivot.add_child(beacon)
		_beacon_lights.append(beacon)

	_label_3d = Label3D.new()
	_label_3d.text = "ВЫШКА РКН"
	_label_3d.font_size = 54
	_label_3d.pixel_size = 0.012
	_label_3d.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label_3d.modulate = Color(1.0, 0.34, 0.28)
	_label_3d.outline_size = 8
	_label_3d.position = Vector3(0.0, 16.9, 0.0)
	_body_pivot.add_child(_label_3d)

	# Collision body on LAYER_ENEMY
	if get_node_or_null("CollisionBody") == null:
		var body := StaticBody3D.new()
		body.name = "CollisionBody"
		body.collision_layer = Contracts.LAYER_ENEMY
		body.collision_mask = 0
		var col := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = 2.1
		shape.height = 14.5
		col.shape = shape
		col.position = Vector3(0.0, 7.25, 0.0)
		body.add_child(col)
		add_child(body)


func _process(delta: float) -> void:
	if not active:
		return

	_animate_beacons(delta)

	if not is_authority():
		_animate_walk(delta, false)
		return

	_target_node = find_primary_target()
	var dist: float = distance_to_target(_target_node)
	var stealth_factor: float = _evaluate_target_stealth(_target_node)
	var effective_detect_range: float = detect_range_m * stealth_factor

	match current_state:
		Contracts.RknState.IDLE:
			_state_timer -= delta
			_animate_walk(delta, false)
			if _state_timer <= 0.0:
				_transition_to(Contracts.RknState.PATROL, "")
		Contracts.RknState.PATROL:
			_step_patrol(delta)
			_sweep_head(delta)
			if dist < effective_detect_range:
				_chosen_ability_idx = _rng.randi() % ABILITIES.size()
				var warn: String = str(ABILITIES[_chosen_ability_idx]["warning"])
				_transition_to(Contracts.RknState.DETECT, warn)
		Contracts.RknState.DETECT:
			_state_timer += delta
			_aim_head_at(_target_node, delta)
			_animate_walk(delta, false)
			if dist > effective_detect_range * 1.18:
				_transition_to(Contracts.RknState.PATROL, "Цель скрылась из видимости")
			elif _state_timer >= 1.8:
				scan_progress = 0.0
				_transition_to(Contracts.RknState.SCAN, str(ABILITIES[_chosen_ability_idx]["warning"]))
		Contracts.RknState.SCAN:
			_aim_head_at(_target_node, delta)
			_step_toward_target(delta, walk_speed_mps * 0.45)
			if dist > detect_range_m * 1.15:
				scan_progress = maxf(0.0, scan_progress - delta * 0.5)
				_transition_to(Contracts.RknState.PATROL, "Сканирование сорвано: цель вышла за пределы луча!")
				return
			# Turning off engine + headlights slows scanning dramatically (real counterplay!)
			var scan_rate: float = (1.0 / scan_duration_sec) * stealth_factor
			scan_progress = minf(1.0, scan_progress + delta * scan_rate)
			EventBus.rkn_state_changed.emit(current_state, scan_progress, str(ABILITIES[_chosen_ability_idx]["warning"]))
			if scan_progress >= 1.0:
				_transition_to(Contracts.RknState.RESTRICT, "")
		Contracts.RknState.RESTRICT:
			_apply_selected_ability()
			_transition_to(Contracts.RknState.CHASE, "ОГРАНИЧЕНИЕ ПРИМЕНЕНО!")
		Contracts.RknState.CHASE:
			_state_timer += delta
			_aim_head_at(_target_node, delta)
			_step_toward_target(delta, chase_speed_mps)
			if _state_timer >= 6.5 or dist > detect_range_m * 1.45:
				_state_timer = 0.0
				_transition_to(Contracts.RknState.COOLDOWN, "Вышка ушла на плановую перезагрузку.")
		Contracts.RknState.COOLDOWN:
			_state_timer += delta
			scan_progress = 0.0
			_animate_walk(delta, false)
			_sweep_head(delta * 0.4)
			if _state_timer >= restrict_cooldown_sec:
				_transition_to(Contracts.RknState.PATROL, "")


func _evaluate_target_stealth(target: Node3D) -> float:
	if not is_instance_valid(target):
		return 1.0
	if target.has_method("get_telemetry"):
		var tel: Dictionary = target.call("get_telemetry")
		var lights_on: bool = bool(tel.get("headlights_on", false))
		var eng_on: bool = bool(tel.get("engine_running", false))
		if not lights_on and not eng_on:
			return 0.42
		elif not lights_on or not eng_on:
			return 0.72
	return 1.0


func _apply_selected_ability() -> void:
	var ab: Dictionary = ABILITIES[_chosen_ability_idx]
	var eff_id: StringName = ab["effect"] as StringName
	var title: String = str(ab["title"])
	var reason: String = str(ab["reason"])
	var duration: float = float(ab["duration"])
	var counterplay: String = str(ab["counterplay"])

	# Counterplay check: old_nokia electronics shield blocks electronics/navigation restrictions
	if is_instance_valid(GameManager.active_vehicle) and GameManager.active_vehicle.has_method("has_electronics_shield"):
		if bool(GameManager.active_vehicle.call("has_electronics_shield")) and (
			eff_id == Contracts.EFFECT_ELECTRONICS_BLOCK or eff_id == Contracts.EFFECT_NAVIGATION_BLOCK
		):
			EventBus.notification_posted.emit(
				"ЗАЩИТА «СТАРАЯ NOKIA»",
				"Вышка пыталась наложить «%s», но Nokia 3310 отразила сигнал!" % title,
				"info",
				"ОТРАЖЕНО"
			)
			return

	GameManager.apply_effect(eff_id, title, reason, duration, counterplay, {"source": "rkn_tower"})
	EventBus.notification_posted.emit("РКН: %s" % title, "%s %s" % [reason, counterplay], "danger", "ОГРАНИЧЕНО")

	# Direct gentle vehicle reaction for electronics block
	if eff_id == Contracts.EFFECT_ELECTRONICS_BLOCK and is_instance_valid(GameManager.active_vehicle):
		if GameManager.active_vehicle.has_method("get_telemetry") and GameManager.active_vehicle.has_method("toggle_headlights"):
			var tel: Dictionary = GameManager.active_vehicle.call("get_telemetry")
			if bool(tel.get("headlights_on", false)):
				GameManager.active_vehicle.call("toggle_headlights")


func _transition_to(new_state: Contracts.RknState, warning_text: String) -> void:
	current_state = new_state
	_state_timer = 0.0
	if new_state == Contracts.RknState.IDLE:
		_state_timer = 2.0
	elif new_state == Contracts.RknState.PATROL:
		scan_progress = 0.0
	if _last_emitted_state != int(new_state):
		_last_emitted_state = int(new_state)
		EventBus.rkn_state_changed.emit(new_state, scan_progress, warning_text)
	if not warning_text.is_empty() and new_state == Contracts.RknState.DETECT:
		EventBus.notification_posted.emit("ВНИМАНИЕ: ВЫШКА РКН", warning_text, "danger", "СКАН")


func _pick_new_patrol_target() -> void:
	var ang: float = _rng.randf() * TAU
	var r: float = _rng.randf_range(12.0, patrol_radius_m)
	_patrol_target = _patrol_origin + Vector3(cos(ang) * r, 0.0, sin(ang) * r)


func on_origin_shift(shift_z: float) -> void:
	_patrol_origin.z += shift_z
	_patrol_target.z += shift_z


func on_horn_heard(pos: Vector3) -> void:
	if not is_authority() or not active:
		return
	if global_position.distance_to(pos) > 110.0:
		return
	if current_state in [Contracts.RknState.IDLE, Contracts.RknState.PATROL]:
		_chosen_ability_idx = _rng.randi() % ABILITIES.size()
		_transition_to(Contracts.RknState.DETECT, "ЗАФИКСИРОВАН НЕАВТОРИЗОВАННЫЙ ЗВУКОВОЙ СИГНАЛ!")


func _step_patrol(delta: float) -> void:
	var to_target: Vector3 = _patrol_target - global_position
	to_target.y = 0.0
	if to_target.length() < 3.0:
		_pick_new_patrol_target()
		return
	var dir: Vector3 = to_target.normalized()
	global_position += dir * walk_speed_mps * delta
	var target_yaw: float = atan2(-dir.x, -dir.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, delta * 1.6)
	_animate_walk(delta, true)


func _step_toward_target(delta: float, speed: float) -> void:
	if not is_instance_valid(_target_node):
		return
	var to_target: Vector3 = _target_node.global_position - global_position
	to_target.y = 0.0
	if to_target.length() < 16.0:
		_animate_walk(delta, false)
		return
	var dir: Vector3 = to_target.normalized()
	global_position += dir * speed * delta
	var target_yaw: float = atan2(-dir.x, -dir.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, delta * 2.2)
	_animate_walk(delta, true)


func _sweep_head(delta: float) -> void:
	if _head_pivot != null:
		_head_pivot.rotation.y = sin(_walk_phase * 0.55) * 0.9
		_head_pivot.rotation.x = lerpf(_head_pivot.rotation.x, 0.0, delta * 2.0)


func _aim_head_at(target: Node3D, delta: float) -> void:
	if _head_pivot == null or not is_instance_valid(target):
		return
	var local_t: Vector3 = _body_pivot.to_local(target.global_position)
	var target_yaw: float = atan2(-local_t.x, -local_t.z)
	_head_pivot.rotation.y = lerp_angle(_head_pivot.rotation.y, target_yaw, delta * 3.5)


func _animate_walk(delta: float, moving: bool) -> void:
	_walk_phase += delta * (3.6 if moving else 0.7)
	if moving:
		var half: int = int(floor(_walk_phase / PI))
		if half != _last_stomp_half:
			_last_stomp_half = half
			EventBus.sfx_requested.emit(&"rkn_stomp", global_position)
	if _body_pivot != null:
		_body_pivot.position.y = absf(sin(_walk_phase)) * (0.28 if moving else 0.03)
	for i: int in range(_legs.size()):
		var leg: Node3D = _legs[i]
		var sign_val: float = 1.0 if i % 2 == 0 else -1.0
		var swing: float = sin(_walk_phase + float(i) * PI * 0.5) * (14.0 if moving else 1.5)
		leg.rotation_degrees.z = swing * sign_val * 0.65


func _animate_beacons(_delta: float) -> void:
	var pulse: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.008)
	var scanning: bool = current_state == Contracts.RknState.SCAN or current_state == Contracts.RknState.DETECT
	if _eye_mat != null:
		_eye_mat.emission_energy_multiplier = lerpf(2.8, 7.5 if scanning else 4.2, pulse)
	if _scan_cone_mat != null:
		_scan_cone_mat.albedo_color.a = lerpf(0.14, 0.34 if scanning else 0.22, pulse)
	for b: OmniLight3D in _beacon_lights:
		b.light_energy = 1.5 + pulse * (4.0 if scanning else 1.8)
	if _scan_spot != null:
		_scan_spot.light_energy = 6.0 + pulse * (6.0 if scanning else 2.5)
