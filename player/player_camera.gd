class_name PlayerCamera
extends Camera3D

const Settings = preload("res://core/game_settings.gd")
const MAX_PITCH: float = deg_to_rad(82.0)
var pitch: float = 0.0:
	set(value):
		pitch = clampf(value, -MAX_PITCH, MAX_PITCH)
		rotation.x = pitch
var _phase: float = 0.0
var _bob: float = 0.0
var _eye_height: float = 1.64
var _shake: float = 0.0
var _shake_time: float = 0.0
var _base_fov: float = 75.0
var _roll: float = 0.0
@onready var settings: Settings = get_node("/root/GameSettings")
@onready var flashlight: SpotLight3D = $Flashlight


func _ready() -> void:
	settings.settings_changed.connect(_refresh)
	_refresh()


func _refresh() -> void:
	_base_fov = settings.fov
	fov = _base_fov


func add_shake(strength: float) -> void:
	_shake = minf(1.0, _shake + maxf(0.0, strength))


func look(relative: Vector2) -> float:
	pitch -= relative.y * settings.mouse_sensitivity
	return -relative.x * settings.mouse_sensitivity


func update_view(delta: float, height: float, speed: float, grounded: bool) -> void:
	var blend: float = 1.0 - exp(-16.0 * delta)
	_eye_height = lerpf(_eye_height, height, blend)
	_bob = lerpf(_bob, minf(speed * 0.004, 0.03) if grounded else 0.0, blend)
	_phase = fmod(_phase + speed * 2.45 * delta, TAU * 2.0)
	_roll = lerpf(_roll, 0.0, blend)
	fov = lerpf(fov, _base_fov, 1.0 - exp(-6.0 * delta))
	var shake_off := _step_shake(delta)
	position = Vector3(sin(_phase * 0.5) * _bob * 0.5, _eye_height + sin(_phase) * _bob, 0.0) + shake_off
	rotation.z = _roll + shake_off.x * 0.6


func update_driving_view(delta: float, height: float, speed_kmh: float, steer: float) -> void:
	var blend: float = 1.0 - exp(-10.0 * delta)
	_eye_height = lerpf(_eye_height, height, blend)
	var speed_ratio: float = clampf(speed_kmh / 75.0, 0.0, 1.0)
	fov = lerpf(fov, _base_fov + speed_ratio * 6.5, 1.0 - exp(-4.5 * delta))
	_roll = lerpf(_roll, clampf(-steer * speed_ratio * 0.022, -0.026, 0.026), 1.0 - exp(-6.5 * delta))
	var road_vib: float = sin(Time.get_ticks_msec() * 0.045) * 0.0022 * speed_ratio
	var shake_off := _step_shake(delta)
	position = Vector3(shake_off.x, _eye_height + road_vib + shake_off.y, 0.0)
	rotation.z = _roll + shake_off.x * 0.6


func _step_shake(delta: float) -> Vector3:
	if _shake <= 0.001:
		_shake = 0.0
		return Vector3.ZERO
	_shake_time += delta * 42.0
	_shake = maxf(0.0, _shake - delta * 2.6)
	var amp: float = _shake * _shake * 0.055
	return Vector3(sin(_shake_time * 1.13) * amp, cos(_shake_time * 1.71) * amp, 0.0)


func snap_height(height: float) -> void:
	_eye_height = height
	_bob = 0.0
	position = Vector3.UP * height


func toggle_flashlight() -> void:
	flashlight.visible = not flashlight.visible
