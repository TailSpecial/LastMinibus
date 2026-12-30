class_name RaycastWheel
extends RayCast3D

@export var rest_length: float = 0.65
@export var wheel_radius: float = 0.38
@export var spring_stiffness: float = 28000.0
@export var damping: float = 3800.0
@export var is_steerable: bool = false
@export var is_driven: bool = true
@export var is_left: bool = false
@export var slot_id: StringName

var compression: float = 0.0
var roll_angle: float = 0.0
var working: bool = true
var hub: Node3D = Node3D.new()
var tire: Node3D = Node3D.new()
var sparks: Node3D = Node3D.new()
var _warning_time: float = 0.0


func _ready() -> void:
	collision_mask = Contracts.LAYER_WORLD
	collide_with_areas = false
	target_position = Vector3.DOWN * (rest_length + wheel_radius)
	enabled = true
	hub.name = "Hub"
	add_child(hub)
	tire.name = "Tire"
	hub.add_child(tire)
	sparks.name = "Scrape"
	hub.add_child(sparks)
	sparks.visible = false
	hub.position.y = -rest_length * 0.66


func step(body: RigidBody3D, delta: float, steering: float, motor: float, brake: float,
		handbrake: bool, grip: float, simulate: bool, speed: float) -> void:
	if not is_finite(delta) or delta <= 0.0 or not is_finite(speed) or not is_finite(steering):
		return
	hub.rotation.y = steering if is_steerable else 0.0
	tire.visible = working
	var radius: float = wheel_radius if working else 0.17
	var length: float = rest_length
	var up: Vector3 = global_basis.y.normalized()
	var contact: Vector3 = get_collision_point()
	if is_colliding() and contact.is_finite():
		length = clampf((global_position - contact).dot(up) - radius, 0.0, rest_length)
	compression = rest_length - length
	hub.position.y = -length
	sparks.visible = not working and compression > 0.0 and absf(speed) > 1.0 and Engine.get_physics_frames() % 3 != 0
	_warning_time -= delta
	if simulate and sparks.visible and _warning_time <= 0.0:
		_warning_time = 8.0
		get_node("/root/EventBus").emit_signal(&"notification_posted", "Скрежет металла",
			Contracts.get_slot_display_name(slot_id) + " требует замены", "warning", "АВАРИЯ")
		get_node("/root/EventBus").emit_signal(&"sfx_requested", &"scrape", contact)
	if working:
		roll_angle = wrapf(roll_angle - speed * delta / maxf(radius, 0.01), -PI, PI)
		tire.rotation.x = roll_angle
	if not simulate or compression <= 0.0 or not is_colliding():
		return

	var normal: Vector3 = get_collision_normal()
	if not normal.is_finite() or normal.dot(up) < 0.35:
		return
	var offset: Vector3 = contact - body.global_position
	var lever: Vector3 = offset - body.global_basis * body.center_of_mass
	var velocity: Vector3 = body.linear_velocity + body.angular_velocity.cross(lever)
	if not velocity.is_finite():
		return
	var load_n: float = clampf(spring_stiffness * compression - damping * velocity.dot(up), 0.0, 36000.0)
	var forward: Vector3 = (-hub.global_basis.z).slide(normal).normalized()
	var right: Vector3 = forward.cross(normal).normalized()
	var along: float = velocity.dot(forward)
	var corner_mass: float = body.mass * 0.25
	var rolling: float = 0.014 if working else 1.8
	var braking: float = brake * 6800.0
	if handbrake and not is_steerable:
		braking = 11000.0
	var stop_force: float = clampf(-along * corner_mass / delta, -braking, braking)
	var traction: float = stop_force - along * rolling * corner_mass
	if is_driven and working:
		traction += motor
	var lateral: float = -velocity.dot(right) * corner_mass * minf(10.0, 0.45 / delta)
	if handbrake and not is_steerable:
		lateral *= 0.22
	var limit: float = load_n * (clampf(grip, 0.15, 2.0) if working else 0.18)
	var friction: Vector3 = (forward * traction + right * lateral).limit_length(limit)
	var force: Vector3 = normal * load_n + friction
	if force.is_finite() and offset.is_finite():
		body.apply_force(force, offset)
