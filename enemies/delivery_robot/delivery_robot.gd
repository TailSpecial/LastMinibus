class_name DeliveryRobot
extends "res://enemies/enemy_base.gd"
## Satirical 6-wheeled white/red delivery rover that rolls up during «ПРОВЕРКА ДОКУМЕНТОВ»
## demanding a «Справка о наличии колёс» or 100 ₽ fine. Can also be interacted with or dodged.

const PropFactoryScript = preload("res://world/environment/prop_factory.gd")

@export var drive_speed_mps: float = 6.8
@export var fine_rubles: int = 100

var _resolved: bool = false
var _life_timer: float = 45.0
var _startle_timer: float = 0.0
var _wheels: Array[MeshInstance3D] = []
var _interactable: Interactable = null


func on_horn_heard(pos: Vector3) -> void:
	if _resolved or _startle_timer > 0.0:
		return
	if global_position.distance_to(pos) > 35.0:
		return
	_startle_timer = 3.5
	EventBus.notification_posted.emit(
		"РОБОТ-ПРОВЕРЯЮЩИЙ",
		"Ровер испугался сигнала маршрутки и отъехал за инструкцией!",
		"info",
		"ОТСТУПЛЕНИЕ"
	)


func _ready() -> void:
	enemy_id = &"delivery_robot"
	add_to_group("enemies")
	_build_visual()
	_build_interactable()


func _build_visual() -> void:
	var white_mat := PropFactoryScript.make_material("rover_white", Color(0.92, 0.91, 0.89), 0.55)
	var red_mat := PropFactoryScript.make_material("rover_red", Color(0.84, 0.18, 0.14), 0.50)
	var dark_mat := PropFactoryScript.make_material("rover_dark", Color(0.14, 0.14, 0.15), 0.85)
	var flag_glow := PropFactoryScript.make_material("rover_flag_glow", Color(1.0, 0.25, 0.18), 0.2, 0.0, Color(1.0, 0.22, 0.16), 2.2)

	var body := MeshInstance3D.new()
	var body_mesh := BoxMesh.new()
	body_mesh.size = Vector3(0.85, 0.55, 1.15)
	body.mesh = body_mesh
	body.material_override = white_mat
	body.position = Vector3(0.0, 0.44, 0.0)
	add_child(body)

	var lid := MeshInstance3D.new()
	var lid_mesh := BoxMesh.new()
	lid_mesh.size = Vector3(0.88, 0.12, 1.18)
	lid.mesh = lid_mesh
	lid.material_override = red_mat
	lid.position = Vector3(0.0, 0.72, 0.0)
	add_child(lid)

	# Little red safety flag mast
	var mast := MeshInstance3D.new()
	var mast_mesh := CylinderMesh.new()
	mast_mesh.top_radius = 0.015
	mast_mesh.bottom_radius = 0.02
	mast_mesh.height = 1.1
	mast.mesh = mast_mesh
	mast.material_override = dark_mat
	mast.position = Vector3(0.32, 1.25, 0.42)
	add_child(mast)

	var flag := MeshInstance3D.new()
	var flag_mesh := BoxMesh.new()
	flag_mesh.size = Vector3(0.28, 0.18, 0.04)
	flag.mesh = flag_mesh
	flag.material_override = flag_glow
	flag.position = Vector3(0.18, 1.68, 0.42)
	add_child(flag)

	# 6 wheels
	_wheels.clear()
	for side: float in [-0.46, 0.46]:
		for wz: float in [-0.38, 0.0, 0.38]:
			var wh := MeshInstance3D.new()
			var wh_mesh := CylinderMesh.new()
			wh_mesh.top_radius = 0.16
			wh_mesh.bottom_radius = 0.16
			wh_mesh.height = 0.12
			wh_mesh.radial_segments = 10
			wh.mesh = wh_mesh
			wh.material_override = dark_mat
			wh.position = Vector3(side, 0.16, wz)
			wh.rotation_degrees = Vector3(0.0, 0.0, 90.0)
			add_child(wh)
			_wheels.append(wh)

	var label := Label3D.new()
	label.text = "РОБОТ-ПРОВЕРЯЮЩИЙ\n[E] ПРЕДЪЯВИТЬ СПРАВКУ"
	label.font_size = 32
	label.pixel_size = 0.006
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.modulate = Color(1.0, 0.90, 0.80)
	label.outline_size = 5
	label.position = Vector3(0.0, 2.05, 0.0)
	add_child(label)

	var col_body := StaticBody3D.new()
	col_body.collision_layer = Contracts.LAYER_ENEMY
	col_body.collision_mask = 0
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.95, 0.8, 1.2)
	col.shape = shape
	col.position = Vector3(0.0, 0.45, 0.0)
	col_body.add_child(col)
	add_child(col_body)


func _build_interactable() -> void:
	var area := Area3D.new()
	area.name = "RoverInteractArea"
	area.collision_layer = Contracts.LAYER_INTERACTABLE
	area.collision_mask = 0
	var col := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 1.25
	col.shape = shape
	col.position = Vector3(0.0, 0.6, 0.0)
	area.add_child(col)

	_interactable = Interactable.new()
	_interactable.interact_id = &"delivery_robot_check"
	_interactable.target_node_path = NodePath("../..")
	area.add_child(_interactable)
	add_child(area)


func get_interact_prompt(_actor: Node, _id: StringName) -> String:
	return "Предъявить справку / оплатить %d ₽ [E]" % fine_rubles


func can_interact_with(_actor: Node, _id: StringName) -> bool:
	return not _resolved


func on_interact(actor: Node, _id: StringName, _action: StringName) -> bool:
	if _resolved:
		return false
	_resolved = true

	var has_cert: bool = _actor_has_certificate(actor)
	if has_cert:
		EventBus.notification_posted.emit(
			"ПРОВЕРКА ПРОЙДЕНА",
			"Робот отсканировал «Справку о наличии колёс» и вежливо уехал.",
			"info",
			"ОДОБРЕНО"
		)
	elif GameManager.rubles >= fine_rubles:
		GameManager.add_rubles(-fine_rubles)
		EventBus.notification_posted.emit(
			"ШТРАФ ОПЛАЧЕН",
			"Списано %d ₽ за езду без справки о наличии колёс." % fine_rubles,
			"warning",
			"ШТРАФ"
		)
	else:
		EventBus.notification_posted.emit(
			"РОБОТ УДИВИЛСЯ",
			"Денег нет, справки нет... Выписано устное предупреждение на 2035 год.",
			"warning",
			"УСТНО"
		)

	GameManager.clear_effect(Contracts.EFFECT_DOCUMENT_CHECK)
	queue_free()
	return true


func _actor_has_certificate(actor: Node) -> bool:
	if is_instance_valid(actor) and actor.has_method("get_inventory"):
		var inv: Node = actor.call("get_inventory")
		if inv != null and inv.has_method("has_item"):
			return bool(inv.call("has_item", Contracts.ITEM_WHEEL_CERTIFICATE))
	return false


func _process(delta: float) -> void:
	_life_timer -= delta
	if _life_timer <= 0.0:
		queue_free()
		return
	if not is_authority():
		return

	var target: Node3D = find_primary_target()
	if not is_instance_valid(target):
		return
	var to_t: Vector3 = target.global_position - global_position
	to_t.y = 0.0
	var dist: float = to_t.length()
	if dist > 45.0:
		# Player outran / dodged the robot!
		EventBus.notification_posted.emit(
			"УКЛОНЕНИЕ",
			"Вы оторвались от робота-проверяющего!",
			"info",
			"УКЛОНЕНО"
		)
		GameManager.clear_effect(Contracts.EFFECT_DOCUMENT_CHECK)
		queue_free()
		return

	if _startle_timer > 0.0:
		_startle_timer -= delta
		var away: Vector3 = (global_position - target.global_position)
		away.y = 0.0
		if away.length_squared() > 0.01:
			var back_dir: Vector3 = away.normalized()
			global_position += back_dir * (drive_speed_mps * 0.65) * delta
			for wh: MeshInstance3D in _wheels:
				wh.rotate_x(-delta * drive_speed_mps * 3.0)
		return
	if dist > 4.2:
		var dir: Vector3 = to_t.normalized()
		global_position += dir * drive_speed_mps * delta
		rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), delta * 4.5)
		for wh: MeshInstance3D in _wheels:
			wh.rotate_x(delta * drive_speed_mps * 4.5)
