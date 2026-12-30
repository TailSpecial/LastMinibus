class_name WorldEnvironmentController
extends Node3D
## Manages overcast post-Soviet sky, distance/volumetric fog, and smooth day/dusk lighting
## driven by GameManager.time_of_day_hours and GameSettings.volumetric_fog_enabled.

@export var cycle_enabled: bool = true

var world_env: WorldEnvironment = null
var sun_light: DirectionalLight3D = null
var env_resource: Environment = null
var sky_material: ProceduralSkyMaterial = null

var _fog_density_bonus: float = 0.0
var _alarm_tint_strength: float = 0.0
var _alarm_tint_target: float = 0.0


func _ready() -> void:
	_build_environment()
	if GameSettings.has_signal("settings_changed"):
		GameSettings.settings_changed.connect(_apply_settings)
	EventBus.rkn_state_changed.connect(_on_rkn_state_changed)
	_apply_settings()
	_update_lighting(GameManager.time_of_day_hours)


func _on_rkn_state_changed(state: int, _progress: float, _warning: String) -> void:
	if state == Contracts.RknState.SCAN:
		_alarm_tint_target = 0.85
	elif state == Contracts.RknState.DETECT or state == Contracts.RknState.CHASE:
		_alarm_tint_target = 0.45
	else:
		_alarm_tint_target = 0.0


func _build_environment() -> void:
	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"

	sky_material = ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.28, 0.32, 0.38)
	sky_material.sky_horizon_color = Color(0.56, 0.54, 0.50)
	sky_material.ground_bottom_color = Color(0.18, 0.19, 0.17)
	sky_material.ground_horizon_color = Color(0.42, 0.41, 0.38)
	sky_material.sun_angle_max = 18.0
	sky_material.sun_curve = 0.25

	var sky := Sky.new()
	sky.sky_material = sky_material

	env_resource = Environment.new()
	env_resource.background_mode = Environment.BG_SKY
	env_resource.sky = sky
	env_resource.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env_resource.ambient_light_energy = 0.55
	env_resource.ambient_light_sky_contribution = 0.8
	env_resource.tonemap_mode = Environment.TONE_MAPPER_ACES
	env_resource.tonemap_exposure = 1.05
	env_resource.glow_enabled = true
	env_resource.glow_intensity = 0.45
	env_resource.glow_bloom = 0.15

	env_resource.fog_enabled = true
	env_resource.fog_light_color = Color(0.52, 0.53, 0.54)
	env_resource.fog_density = 0.0042
	env_resource.fog_sky_affect = 0.65

	env_resource.volumetric_fog_density = 0.009
	env_resource.volumetric_fog_albedo = Color(0.62, 0.61, 0.58)
	env_resource.volumetric_fog_length = 180.0

	world_env.environment = env_resource
	add_child(world_env)

	sun_light = DirectionalLight3D.new()
	sun_light.name = "SunLight"
	sun_light.shadow_enabled = true
	sun_light.directional_shadow_max_distance = 120.0
	sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun_light.light_energy = 1.15
	sun_light.light_color = Color(0.95, 0.86, 0.74)
	add_child(sun_light)


func _apply_settings() -> void:
	if env_resource != null:
		env_resource.volumetric_fog_enabled = GameSettings.volumetric_fog_enabled and RenderingServer.get_current_rendering_method() == "forward_plus"


func set_fog_density_bonus(bonus: float) -> void:
	_fog_density_bonus = clampf(bonus, 0.0, 0.025)


func set_alarm_tint(strength: float) -> void:
	_alarm_tint_strength = clampf(strength, 0.0, 1.0)
	_alarm_tint_target = _alarm_tint_strength


func _process(delta: float) -> void:
	_alarm_tint_strength = lerpf(_alarm_tint_strength, _alarm_tint_target, 1.0 - exp(-2.2 * delta))
	if cycle_enabled:
		_update_lighting(GameManager.time_of_day_hours)


func _update_lighting(hour: float) -> void:
	if env_resource == null or sky_material == null or sun_light == null:
		return

	# Sun angle across 24h cycle (noon ~13:00, dusk ~18:30, dawn ~6:00)
	var normalized: float = fposmod(hour - 6.0, 24.0) / 24.0
	var elevation_raw: float = sin(normalized * TAU)
	var daylight: float = clampf((elevation_raw + 0.15) / 1.15, 0.0, 1.0)
	var dusk_factor: float = clampf(1.0 - absf(elevation_raw) * 3.2, 0.0, 1.0)

	# Keep post-Soviet overcast autumn tone readable even at night
	var sky_top_day := Color(0.32, 0.37, 0.44)
	var sky_top_dusk := Color(0.24, 0.25, 0.32)
	var sky_top_night := Color(0.08, 0.10, 0.15)
	var sky_top: Color = sky_top_night.lerp(sky_top_day, daylight).lerp(sky_top_dusk, dusk_factor * 0.65)

	var sky_hor_day := Color(0.58, 0.57, 0.54)
	var sky_hor_dusk := Color(0.66, 0.49, 0.36)
	var sky_hor_night := Color(0.14, 0.16, 0.21)
	var sky_hor: Color = sky_hor_night.lerp(sky_hor_day, daylight).lerp(sky_hor_dusk, dusk_factor * 0.58)

	if _alarm_tint_strength > 0.01:
		sky_hor = sky_hor.lerp(Color(0.62, 0.22, 0.18), _alarm_tint_strength * 0.45)

	sky_material.sky_top_color = sky_top
	sky_material.sky_horizon_color = sky_hor
	sky_material.ground_horizon_color = sky_hor * 0.76
	sky_material.ground_bottom_color = Color(0.12, 0.13, 0.12).lerp(Color(0.24, 0.24, 0.21), daylight)

	var fog_col: Color = sky_hor * 0.92
	env_resource.fog_light_color = fog_col
	env_resource.fog_density = 0.0038 + (1.0 - daylight) * 0.002 + _fog_density_bonus
	env_resource.volumetric_fog_density = 0.007 + _fog_density_bonus * 0.8
	env_resource.ambient_light_energy = lerpf(0.32, 0.72, daylight)

	var sun_pitch: float = lerpf(-18.0, -58.0, maxf(0.05, daylight))
	var sun_yaw: float = lerpf(-45.0, 40.0, normalized)
	sun_light.rotation_degrees = Vector3(sun_pitch, sun_yaw, 0.0)
	sun_light.light_energy = lerpf(0.28, 1.35, daylight)
	sun_light.light_color = Color(0.55, 0.65, 0.85).lerp(Color(0.95, 0.90, 0.82), daylight).lerp(Color(0.98, 0.68, 0.44), dusk_factor * 0.55)
