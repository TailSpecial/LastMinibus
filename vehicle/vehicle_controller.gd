class_name VehicleController
extends Node

const Wheel = preload("res://vehicle/suspension/raycast_wheel.gd")
const BASE_MASS: float = 2200.0
const TOP_SPEED: float = 110.0 / 3.6
const RESTRICTED_SPEED: float = 15.0 / 3.6

var wheels: Array[Wheel] = []
var throttle: float = 0.0
var brake: float = 0.0
var steer: float = 0.0
var handbrake: bool = true
var steering_angle: float = 0.0
var forward_speed: float = 0.0
signal gear_changed

const GEAR_RATIOS: Array[float] = [-3.65, 0.0, 3.85, 2.38, 1.58, 1.14, 0.85]
const FINAL_DRIVE := 4.05
const MAX_RPM := 4800.0
const IDLE_RPM := 820.0
const SHIFT_TIME := 0.22
const PEAK_TORQUE_NM := 415.0

var gear := 0
var auto_transmission := true
var engine_rpm := 0.0
var throttle_load := 0.0
var shift_time_left := 0.0
var shifting: bool:
	get:
		return shift_time_left > 0.0
var gear_ratio: float:
	get:
		return GEAR_RATIOS[gear + 1]
var reversing: bool:
	get:
		return gear == -1
var service_brake := 0.0
var _cooldown := 0.0
var _phase := 0.0
var _limiting := false
var speed_limit: float = TOP_SPEED


func set_input(power: float, braking: float, turn: float, parking: bool) -> void:
	throttle = clampf(power, 0.0, 1.0) if is_finite(power) else 0.0
	brake = clampf(braking, 0.0, 1.0) if is_finite(braking) else 0.0
	steer = clampf(turn, -1.0, 1.0) if is_finite(turn) else 0.0
	handbrake = parking


func select_gear(request: int) -> void:
	var next := clampi(request, -1, 5)
	if next == gear:
		return
	gear = next
	shift_time_left = SHIFT_TIME
	_cooldown = 0.55
	_limiting = false
	gear_changed.emit()


func reset_transmission(automatic: bool, running: bool) -> void:
	auto_transmission = automatic
	gear = 0
	shift_time_left = 0.0
	_cooldown = 0.0
	throttle_load = 0.0
	service_brake = 0.0
	_limiting = false
	engine_rpm = IDLE_RPM if running else 0.0


func _automatic(speed: float, restricted: bool) -> void:
	if handbrake:
		return
	if brake > 0.0 and throttle == 0.0 and speed < 0.45:
		select_gear(-1)
	elif gear <= 0 and throttle > 0.0 and forward_speed > -0.45:
		select_gear(1)
	elif gear > 0 and _cooldown <= 0.0:
		# Fourth reaches the road speed limit before its usual shift point.
		var upshift := 3280.0 if gear == 4 else 4050.0
		var downshift := 2250.0 if throttle > 0.92 else 1740.0
		if restricted and gear > 1:
			select_gear(1)
		elif gear < 5 and not restricted and engine_rpm >= upshift and speed > 4.0:
			select_gear(gear + 1)
		elif gear > 1 and engine_rpm < downshift:
			select_gear(gear - 1)


func _drive_force(delta: float, running: bool, restricted: bool, speed: float) -> float:
	shift_time_left = maxf(0.0, shift_time_left - delta)
	_cooldown = maxf(0.0, _cooldown - delta)
	if running and auto_transmission:
		_automatic(speed, restricted)
	# Automatic S doubles as reverse power. With a manual selector the gas
	# pedal drives the chosen direction and the brake always stops the bus.
	var reverse_input := reversing and auto_transmission
	var pedal := brake if reverse_input else throttle
	service_brake = throttle if reverse_input else brake
	if gear != 0 and forward_speed * signf(gear_ratio) < -0.45:
		service_brake = maxf(service_brake, pedal)
		pedal = 0.0
	if handbrake and speed < 0.6:
		service_brake = 1.0
	if not running:
		engine_rpm = move_toward(engine_rpm, 0.0, delta * 5100.0)
		throttle_load = 0.0
		_limiting = false
		return 0.0

	var radius := maxf(0.01, wheels[0].wheel_radius)
	var reduction := gear_ratio * FINAL_DRIVE
	var coupled := speed / radius * absf(reduction) * 60.0 / TAU
	_phase = fmod(_phase + delta * 22.0, TAU * 2.0)
	var idle := IDLE_RPM + 24.0 * sin(_phase) + 10.0 * sin(1.5 * _phase)
	var free := handbrake or gear == 0
	var demand := throttle if free else pedal
	if shifting:
		demand = 0.0
	throttle_load = lerpf(throttle_load, demand, 1.0 - exp(-10.0 * delta))
	var launch := idle + demand * (630.0 + 760.0 * smoothstep(0.0, 3.4, speed))
	var target := maxf(coupled, lerpf(launch, idle, smoothstep(2.8, 6.0, speed)))
	if free:
		target = lerpf(idle, MAX_RPM, demand)
	if shifting:
		target = maxf(idle, minf(coupled, engine_rpm - 1500.0))
	_limiting = engine_rpm >= (4720.0 if _limiting else 4790.0)
	if _limiting:
		target = minf(target, 4700.0)
	var rate := 8400.0 if shifting or not free else (6900.0 if target > engine_rpm else 3900.0)
	engine_rpm = move_toward(engine_rpm, minf(target, MAX_RPM), rate * delta)
	if free or shifting or _limiting or coupled >= MAX_RPM or service_brake > 0.0:
		return 0.0
	var curve := 0.58 + 0.42 * smoothstep(800.0, 2200.0, engine_rpm) - 0.28 * smoothstep(3200.0, MAX_RPM, engine_rpm)
	var clutch := lerpf(0.48, 1.0, smoothstep(0.0, 1250.0, coupled))
	var force := PEAK_TORQUE_NM * curve * reduction * clutch / (radius * wheels.size())
	var limit := minf(7.5, speed_limit) if reversing else speed_limit
	return force * pedal * clampf((limit - speed) / 0.55, 0.0, 1.0)


func step(body: RigidBody3D, delta: float, running: bool, health: float, temp: float,
		stats: Dictionary, throttled: bool) -> void:
	if not body.global_transform.is_finite() or not is_finite(delta) or delta <= 0.0:
		return
	if not body.linear_velocity.is_finite() or not body.angular_velocity.is_finite():
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
		return
	forward_speed = -body.global_basis.z.dot(body.linear_velocity)
	var speed: float = absf(forward_speed)
	var steer_limit: float = 0.53 / (1.0 + speed * 0.105)
	steering_angle = move_toward(steering_angle, -steer * steer_limit, delta * 1.35)
	speed_limit = RESTRICTED_SPEED if throttled else TOP_SPEED * clampf(float(stats.max_speed_mult), 0.3, 1.55)
	var drive := _drive_force(delta, running, throttled, speed)
	var output: float = clampf(health, 0.0, 1.0) * clampf(1.0 - (temp - 105.0) * 0.023, 0.2, 1.0)
	var motor := drive * output * clampf(float(stats.torque_mult), 0.0, 2.5)
	var contacts: int = 0
	for wheel: Wheel in wheels:
		wheel.step(body, delta, steering_angle, motor, service_brake, handbrake, float(stats.grip_mult), true, forward_speed)
		if wheel.compression > 0.0:
			contacts += 1
	if contacts > 0:
		var up: Vector3 = body.global_basis.y
		var tilt: Vector3 = up.cross(Vector3.UP)
		var torque: Vector3 = tilt * 19000.0 - body.angular_velocity.slide(up) * 5200.0
		if torque.is_finite():
			body.apply_torque(torque.limit_length(28000.0))


func limit_velocity(state: PhysicsDirectBodyState3D) -> void:
	var v: Vector3 = state.linear_velocity
	if not v.is_finite() or not state.angular_velocity.is_finite():
		state.linear_velocity = Vector3.ZERO
		state.angular_velocity = Vector3.ZERO
		return
	var flat: Vector3 = Vector3(v.x, 0.0, v.z).limit_length(speed_limit)
	state.linear_velocity = Vector3(flat.x, clampf(v.y, -60.0, 60.0), flat.z)
	state.angular_velocity = state.angular_velocity.limit_length(5.5)
