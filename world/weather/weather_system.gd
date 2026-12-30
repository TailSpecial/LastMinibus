class_name WeatherSystem
extends Node3D
## Atmospheric overcast mist, light falling rain/ash particles following the active camera/minibus,
## and periodic fog density waves integrated with WorldEnvironmentController.

@export var follow_target: Node3D = null
@export var env_controller: Node = null

var _rain_particles: CPUParticles3D = null
var _ash_particles: CPUParticles3D = null
var _cycle_time: float = 0.0
var _intensity: float = 0.45
var rain_audio_level: float = 0.0


func _ready() -> void:
	add_to_group("weather_system")
	_build_particles()


func _build_particles() -> void:
	# Light rain / sleet streaks
	_rain_particles = CPUParticles3D.new()
	_rain_particles.name = "RainParticles"
	_rain_particles.amount = 180
	_rain_particles.lifetime = 1.6
	_rain_particles.preprocess = 1.0
	_rain_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_rain_particles.emission_box_extents = Vector3(32.0, 2.0, 32.0)
	_rain_particles.direction = Vector3(0.08, -1.0, 0.04)
	_rain_particles.spread = 4.0
	_rain_particles.gravity = Vector3(0.6, -14.0, 0.2)
	_rain_particles.initial_velocity_min = 9.0
	_rain_particles.initial_velocity_max = 13.0

	var rain_mesh := BoxMesh.new()
	rain_mesh.size = Vector3(0.02, 0.55, 0.02)
	var rain_mat := StandardMaterial3D.new()
	rain_mat.albedo_color = Color(0.72, 0.78, 0.84, 0.34)
	rain_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rain_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rain_mesh.material = rain_mat
	_rain_particles.mesh = rain_mesh
	add_child(_rain_particles)

	# Drifting ash / dust motes for 2034 atmosphere
	_ash_particles = CPUParticles3D.new()
	_ash_particles.name = "AshParticles"
	_ash_particles.amount = 90
	_ash_particles.lifetime = 5.5
	_ash_particles.preprocess = 2.0
	_ash_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_ash_particles.emission_box_extents = Vector3(26.0, 5.0, 26.0)
	_ash_particles.direction = Vector3(1.0, -0.25, 0.35)
	_ash_particles.spread = 35.0
	_ash_particles.gravity = Vector3(0.15, -0.35, 0.05)
	_ash_particles.initial_velocity_min = 0.6
	_ash_particles.initial_velocity_max = 1.6

	var ash_mesh := BoxMesh.new()
	ash_mesh.size = Vector3(0.06, 0.06, 0.06)
	var ash_mat := StandardMaterial3D.new()
	ash_mat.albedo_color = Color(0.68, 0.66, 0.62, 0.42)
	ash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ash_mesh.material = ash_mat
	_ash_particles.mesh = ash_mesh
	add_child(_ash_particles)


func set_weather_intensity(value: float) -> void:
	_intensity = clampf(value, 0.0, 1.0)
	if _rain_particles != null:
		_rain_particles.emitting = _intensity > 0.22
	if _ash_particles != null:
		_ash_particles.emitting = true


func _is_point_in_garage(pos: Vector3) -> bool:
	var origin_z: float = GameManager.world_origin_offset_z
	var gz: float = pos.z - origin_z
	return absf(pos.x) <= 5.8 and gz >= -6.3 and gz <= 7.5 and pos.y >= -0.4 and pos.y <= 5.75


func _is_player_in_bus() -> bool:
	var p: Node = GameManager.local_player
	return is_instance_valid(p) and bool(p.get("in_vehicle"))


func is_sheltered() -> bool:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if is_instance_valid(cam) and _is_point_in_garage(cam.global_position):
		return true
	return _is_player_in_bus()


func _process(delta: float) -> void:
	_cycle_time += delta

	# Gentle moody fog density oscillation
	var wave: float = (sin(_cycle_time * 0.035) * 0.5 + 0.5)
	_intensity = lerpf(0.20, 0.72, wave)
	var rain_active: bool = _intensity > 0.30

	# Follow active camera if available, else follow_target / minibus
	var target_pos: Vector3 = Vector3.ZERO
	var cam: Camera3D = get_viewport().get_camera_3d()
	if is_instance_valid(cam):
		target_pos = cam.global_position
	elif is_instance_valid(follow_target):
		target_pos = follow_target.global_position
	elif is_instance_valid(GameManager.active_vehicle) and GameManager.active_vehicle is Node3D:
		target_pos = (GameManager.active_vehicle as Node3D).global_position

	var in_garage: bool = _is_point_in_garage(target_pos)
	var in_bus: bool = _is_player_in_bus()
	var sheltered: bool = in_garage or in_bus
	if _rain_particles != null:
		_rain_particles.emitting = rain_active and not sheltered
	if _ash_particles != null:
		_ash_particles.emitting = not in_garage
	rain_audio_level = (_intensity * (0.28 if in_bus else (0.14 if in_garage else 1.0))) if rain_active else 0.0

	if env_controller != null and env_controller.has_method("set_fog_density_bonus"):
		var swamp_bonus: float = 0.008 if GameManager.has_effect(Contracts.EFFECT_RECOMMENDATION_SWAMP) else 0.0
		env_controller.call("set_fog_density_bonus", wave * 0.0032 + swamp_bonus)

	global_position = Vector3(target_pos.x, target_pos.y + 9.0, target_pos.z)
