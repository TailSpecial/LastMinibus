extends Node3D

signal new_game_requested()
signal continue_requested()
signal host_requested(port: int)
signal join_requested(address: String, port: int)

const UI = preload("res://ui/theme_factory.gd")
const Materials = preload("res://assets/materials/material_library.gd")
const Signs = preload("res://assets/textures/sign_board.gd")
const Settings = preload("res://ui/settings/settings_ui.tscn")
const RUBBER := Color("14191f")
const GLASS := Color("293e48")
const PAINT := Color("e4b343")
const RUST := Color("78482e")

@onready var _settings: Node = get_node("/root/GameSettings")
var _layer: CanvasLayer
var _network_panel: ColorRect
var _ip: LineEdit
var _port: LineEdit
var _nickname: LineEdit
var _error: Label
var _hosting: bool
var _lamp: OmniLight3D
var _bulb: MeshInstance3D
var _beacon: OmniLight3D
var _signal_glass: MeshInstance3D
var _environment: Environment
var _clock: float = 0.0


func _ready() -> void:
	_scenery()
	_settings.settings_changed.connect(_fog)
	_layer = CanvasLayer.new()
	add_child(_layer)
	var tint := TextureRect.new()
	var gradient := GradientTexture2D.new()
	gradient.gradient = Gradient.new()
	gradient.gradient.colors = PackedColorArray([Color("101b26e6"), Color("101b2600")])
	gradient.fill_to = Vector2(0.54, 0)
	tint.texture = gradient
	_layer.add_child(tint)
	UI.full(tint)
	var sheet: VBoxContainer = UI.paper(_layer, 42, 13)
	var card: Control = sheet.get_parent()
	UI.place(card, Vector2(0.0, 0.5), 535, 86, 0)
	var top: HBoxContainer = UI.row(sheet)
	UI.label(top, "ООО «АВОСЬ ДОЕДЕМ»", 22, UI.BLUE, "bold").size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.label(top, "АБ  2034", 23, UI.RED, "mono")
	UI.ticket_line(sheet, false, UI.BLUE)
	var title: Label = UI.label(sheet, "ПОСЛЕДНЯЯ\nМАРШРУТКА", 76, UI.INK, "display")
	title.add_theme_constant_override("line_spacing", -12)
	var route: HBoxContainer = UI.row(sheet)
	UI.label(route, "№ 404", 35, UI.RED, "bold")
	UI.label(route, "Гараж   →   Нормальск", 25, UI.INK, "bold")
	UI.ticket_line(sheet)
	var menu: Dictionary = UI.words().menu
	var can_resume: bool = get_node("/root/SaveManager").has_save()
	UI.button(sheet, menu.resume, continue_requested.emit, can_resume).disabled = not can_resume
	UI.button(sheet, menu.new_game, new_game_requested.emit, not can_resume)
	UI.button(sheet, menu.host, _connection_form.bind(true))
	UI.button(sheet, menu.join, _connection_form.bind(false))
	UI.button(sheet, menu.settings, _open_settings)
	UI.button(sheet, menu.quit, get_tree().quit)
	UI.ticket_line(sheet)
	var footer: HBoxContainer = UI.row(sheet)
	UI.label(footer, "БИЛЕТ НА 1–4 ЛИЦА", 20, UI.MUTED, "mono").size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.stamp(footer, UI.words().stamps.ok, 23)


func _open_settings() -> void:
	_layer.add_child(Settings.instantiate())


func _connection_form(host: bool) -> void:
	_hosting = host
	_network_panel = UI.shade(_layer)
	var form: VBoxContainer = UI.paper(_network_panel, 38, 14)
	UI.place(form.get_parent(), Vector2(0.5, 0.5), 625, 0, 0)
	var caption: String = UI.words().menu.host if host else UI.words().menu.join
	UI.label(form, caption, 44, UI.INK, "display")
	UI.ticket_line(form)
	UI.label(form, "Имя игрока")
	_nickname = UI.field(form, _settings.player_name)
	if not host:
		UI.label(form, "IP-адрес или имя сервера")
		_ip = UI.field(form, "127.0.0.1", 253)
	UI.label(form, "Порт")
	_port = UI.field(form, str(Contracts.DEFAULT_PORT), 5)
	_port.text_submitted.connect(func(_value: String) -> void: _connect_game())
	_error = UI.label(form, "", 23, UI.RED, "bold", true)
	UI.button(form, caption, _connect_game, true)
	UI.button(form, "Назад", _network_panel.queue_free)


func _connect_game() -> void:
	var port: int = _port.text.to_int()
	if not _port.text.is_valid_int() or port < 1 or port > 65535:
		_error.text = "Укажите порт от 1 до 65535."
		return
	if not _hosting and _ip.text.strip_edges().is_empty():
		_error.text = "Укажите адрес комнаты."
		return
	_settings.player_name = _nickname.text
	_settings.save_settings()
	if _hosting:
		host_requested.emit(port)
	else:
		var address: String = _ip.text.strip_edges()
		get_node("/root/NetworkManager").set_meta("join_address", address)
		join_requested.emit(address, port)
	if not is_queued_for_deletion():
		_error.text = "Не удалось открыть комнату. Проверьте адрес и порт."


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("menu_pause") and is_instance_valid(_network_panel):
		_network_panel.queue_free()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_clock += delta
	var t: float = fmod(_clock, 6.7)
	var lit: bool = not (t > 4.1 and t < 4.23 or t > 4.35 and t < 4.4)
	_lamp.light_energy = (5.0 + 0.1 * sin(t * 19)) if lit else 0.1
	_bulb.visible = lit
	_beacon.light_energy = 16.0 * pow((sin(_clock * 3.2) + 1.0) * 0.5, 3)
	_signal_glass.visible = _beacon.light_energy > 0.5


func _mesh(parent: Node3D, shape: PrimitiveMesh, pos: Vector3, color: Color, pattern: StringName = &"", emission: float = 0.0) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = shape
	part.material_override = Materials.surface(color, pattern, emission)
	part.position = pos
	parent.add_child(part)
	return part


func _box(parent: Node3D, pos: Vector3, size: Vector3, color: Color, pattern: StringName = &"", emission: float = 0.0) -> MeshInstance3D:
	var block := BoxMesh.new()
	block.size = size
	return _mesh(parent, block, pos, color, pattern, emission)


func _rod(parent: Node3D, a: Vector3, b: Vector3, radius: float, color: Color, top: float = -1.0) -> MeshInstance3D:
	var tube := CylinderMesh.new()
	tube.radial_segments = 12
	tube.rings = 1
	tube.bottom_radius = radius
	tube.top_radius = radius if top < 0 else top
	tube.height = a.distance_to(b)
	var part: MeshInstance3D = _mesh(parent, tube, (a + b) * 0.5, color)
	part.quaternion = Quaternion(Vector3.UP, (b - a).normalized())
	return part


func _light(parent: Node3D, pos: Vector3, tint: Color, power: float, radius: float) -> OmniLight3D:
	var light := OmniLight3D.new()
	light.position = pos
	light.light_color = tint
	light.light_energy = power
	light.omni_range = radius
	parent.add_child(light)
	return light


func _print_sign(parent: Node3D, pos: Vector3, text: String, scale_px: float, color: Color) -> Label3D:
	var tag := Label3D.new()
	tag.text = text
	tag.font = UI.font("bold")
	tag.font_size = 60
	tag.pixel_size = scale_px
	tag.modulate = color
	tag.outline_size = 0
	tag.position = pos
	parent.add_child(tag)
	return tag


func _bus() -> void:
	var bus := Node3D.new()
	bus.position = Vector3(2.05, 0, 0.5)
	bus.rotation_degrees.y = -51
	add_child(bus)
	_box(bus, Vector3(0, 0.04, 0), Vector3(1.95, 0.03, 5.15), RUBBER)
	_box(bus, Vector3(0, 0.53, 0), Vector3(1.98, 0.36, 5.38), RUBBER)
	_box(bus, Vector3(0, 1.02, 0), Vector3(2.12, 0.99, 5.5), PAINT, &"rust")
	_box(bus, Vector3(0, 1.98, -0.2), Vector3(2.00, 1.12, 5.05), PAINT)
	_box(bus, Vector3(0, 2.53, -0.2), Vector3(2.16, 0.14, 5.13), Color("ede1bb"), &"rust")
	_box(bus, Vector3(0, 1.98, -2.76), Vector3(1.87, 0.82, 0.06), GLASS)
	for s: float in [-1.0, 1.0]:
		for z: float in [-1.8, 1.76]:
			var center := Vector3(s * 1.05, 0.438, z)
			_rod(bus, center - Vector3.RIGHT * 0.16, center + Vector3.RIGHT * 0.16, 0.436, RUBBER)
			_rod(bus, center + Vector3.RIGHT * s * 0.15, center + Vector3.RIGHT * s * 0.18, 0.255, Color("9b9586"))
			_rod(bus, center + Vector3.RIGHT * s * 0.18, center + Vector3.RIGHT * s * 0.205, 0.105, RUBBER)
			for i: int in 6:
				var p: Vector3 = center + Vector3(s * 0.19, sin(i * TAU / 6) * 0.17, cos(i * TAU / 6) * 0.17)
				_rod(bus, p, p + Vector3.RIGHT * 0.01, 0.032, RUBBER)
		for j: int in 4:
			var z: float = -2.08 + j * 1.245
			_box(bus, Vector3(1.022 * s, 1.98, z), Vector3(0.036, 0.86, 1.15), RUBBER)
			_box(bus, Vector3(1.064 * s, 1.98, z), Vector3(0.02, 0.78, 1.055), GLASS if j == 3 else Color("af8053"), &"", 0.12 if j == 3 else 0.44)
			_box(bus, Vector3(1.092 * s, 2.16, z), Vector3(0.02, 0.037, 1.10), RUBBER)
			if j < 3:
				_box(bus, Vector3(1.116 * s, 1.68, z + 0.19), Vector3(0.02, 0.24, 0.32), Color("382f2a"))
		_box(bus, Vector3(s * 1.078, 1.23, 0), Vector3(0.02, 0.12, 5.48), RUST)
		for z: float in [-0.3, 1.04, 2.29]:
			_box(bus, Vector3(1.098 * s, 1.01, z), Vector3(0.02, 0.91, 0.023), RUBBER)
		for z: float in [0.83, 1.24]:
			_box(bus, Vector3(1.120 * s, 1.36, z), Vector3(0.04, 0.05, 0.18), RUBBER)
		_rod(bus, Vector3(s, 1.82, 2.18), Vector3(1.32 * s, 1.93, 2.36), 0.03, RUBBER)
		_box(bus, Vector3(1.32 * s, 2.01, 2.35), Vector3(0.17, 0.31, 0.09), RUBBER)
		_box(bus, Vector3(0.5 * s, 1.967, 2.39), Vector3(0.965, 0.91, 0.075), GLASS).rotation_degrees.x = -9
		_rod(bus, Vector3(0.5 * s - 0.33, 1.62, 2.53), Vector3(0.5 * s + 0.2, 1.82, 2.49), 0.019, RUBBER)
		_box(bus, Vector3(s * 0.79, 1.03, 2.76), Vector3(0.45, 0.31, 0.06), RUBBER)
		_box(bus, Vector3(s * 0.74, 1.03, 2.799), Vector3(0.29, 0.2, 0.04), Color("ffce81"), &"", 2.5)
		_box(bus, Vector3(s * 0.945, 1.03, 2.799), Vector3(0.09, 0.2, 0.04), Color("ff640f"), &"", 0.78)
		_light(bus, Vector3(s * 0.74, 0.8, 3.26), Color("ffc779"), 1.65, 2.6)
	_box(bus, Vector3(0, 1.0, 2.765), Vector3(1.07, 0.4, 0.04), RUBBER)
	for y: float in [0.89, 0.99, 1.09]:
		_box(bus, Vector3(0, y, 2.8), Vector3(1, 0.025, 0.018), Color("958777"))
	_box(bus, Vector3(0, 0.59, 2.79), Vector3(2.18, 0.23, 0.18), RUBBER)
	_box(bus, Vector3(0, 0.595, 2.89), Vector3(0.68, 0.16, 0.02), Color("eee3cf"))
	Signs.plate(bus, "bus_plate", Vector2(0.65, 0.148), Vector3(0, 0.595, 2.912))
	_box(bus, Vector3(0, 2.51, 2.39), Vector3(1.78, 0.32, 0.12), RUBBER)
	Signs.plate(bus, "bus_route_404", Vector2(1.66, 0.27), Vector3(0, 2.51, 2.464))
	Signs.plate(bus, "bus_num_404", Vector2(0.46, 0.28), Vector3(1.094, 0.96, 0.34), Vector3(0, 90, 0))


func _scenery() -> void:
	var camera := Camera3D.new()
	camera.position = Vector3(0, 1.77, 10.1)
	camera.fov = 39
	camera.near = 0.15
	camera.far = 260.0
	add_child(camera)
	camera.look_at(Vector3(0, 2.03, 0))
	camera.current = true
	var world := WorldEnvironment.new()
	_environment = Environment.new()
	var sky := Sky.new()
	var air := ProceduralSkyMaterial.new()
	air.sky_top_color = Color("172c4c")
	air.sky_horizon_color = Color("cca286")
	air.sky_curve = 0.35
	sky.sky_material = air
	_environment.sky = sky
	_environment.background_mode = Environment.BG_SKY
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_environment.ambient_light_color = Color("91a2bc")
	_environment.ambient_light_energy = 0.88
	_environment.fog_enabled = true
	_environment.fog_light_color = Color("536581")
	_environment.fog_sky_affect = 0.4
	_environment.fog_density = 0.017
	_environment.glow_enabled = true
	_environment.volumetric_fog_density = 0.012
	_fog()
	world.environment = _environment
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-28, 32, 0)
	sun.light_color = Color("ffd8a1")
	sun.light_energy = 0.68
	sun.shadow_enabled = true
	add_child(sun)
	_box(self, Vector3(0, -0.20, -22), Vector3(150, 0.2, 98), Color("555544"))
	for i: int in range(-9, 10):
		_box(self, Vector3(i * 5, -0.05, 2), Vector3(5.0, 0.1, 8), Color.WHITE, &"asphalt")
		_box(self, Vector3(i * 5, 0.032, 3.9), Vector3(2.8, 0.02, 0.105), Color("afa799"))
		_box(self, Vector3(i * 5, 0.10, -2.14), Vector3(4.96, 0.20, 0.27), Color("aba598"), &"concrete")
	var rng := RandomNumberGenerator.new()
	rng.seed = 34
	for i: int in 82:
		var base := Vector3(rng.randf_range(-32.0, 32.0), 0, rng.randf_range(-33, -9))
		var h: float = rng.randf_range(3.2, 7.3)
		_rod(self, base, base + Vector3.UP * h, 0.15, Color("44392e"), 0.06)
		_rod(self, base + Vector3.UP, base + Vector3.UP * h, 1.47, Color("24383b"), 0.02)
		_rod(self, base + Vector3.UP * 2.2, base + Vector3.UP * (h + 0.83), 1.2, Color("2a4242"), 0.02)
	for i: int in 3:
		_box(self, Vector3(11 + i * 0.7, 3.5, -9 - i), Vector3(0.28, 7, 0.28), Color.WHITE, &"birch").rotation_degrees.z = 3 * i
	_stop()
	_tower()
	_bus()


func _fog() -> void:
	_environment.volumetric_fog_enabled = _settings.volumetric_fog_enabled and RenderingServer.get_current_rendering_method() == "forward_plus"


func _stop() -> void:
	var stop := Node3D.new()
	stop.position = Vector3(6.7, 0, -3.4)
	add_child(stop)
	_box(stop, Vector3(0, 1.4, -0.94), Vector3(4.68, 2.8, 0.17), Color("9bbdc5"), &"concrete")
	for side: int in [-1, 1]:
		_box(stop, Vector3(2.42 * side, 1.4, 0), Vector3(0.15, 2.8, 2.04), Color("9bbdc5"), &"concrete")
		_box(stop, Vector3(side, 0.27, 0), Vector3(0.16, 0.54, 0.38), RUBBER)
	_box(stop, Vector3(0, 0.60, 0), Vector3(3.3, 0.12, 0.56), RUST)
	_box(stop, Vector3(0, 2.96, 0), Vector3(5.52, 0.31, 2.42), Color("597b91"), &"rust")
	_box(stop, Vector3(0, 3.37, 1.03), Vector3(3.5, 0.51, 0.11), Materials.BLUE)
	Signs.plate(stop, "menu_stop", Vector2(3.38, 0.45), Vector3(0, 3.37, 1.105))
	for j: int in 7:
		_box(stop, Vector3(0.68 + j * 0.25, 1.62 + sin(j) * 0.15, -0.82 + j * 0.012), Vector3(0.20, 0.30, 0.01), UI.PAPER).rotation_degrees.z = sin(j) * 14
	var pole := Vector3(4.62, 0, -1.7)
	var tip: Vector3 = pole + Vector3(-1.5, 5.32, 0.6)
	_rod(self, pole, pole + Vector3.UP * 5.1, 0.093, Materials.STEEL, 0.062)
	_rod(self, pole + Vector3.UP * 5.02, tip, 0.059, Materials.STEEL)
	_box(self, tip, Vector3(0.79, 0.14, 0.39), RUBBER)
	_bulb = _box(self, tip - Vector3.UP * 0.094, Vector3(0.68, 0.07, 0.3), Color("ffce7e"), &"", 6)
	_lamp = _light(self, tip - Vector3.UP * 0.3, Color("ffc169"), 5, 8.5)


func _tower() -> void:
	var base := Vector3(1.0, 0, -26)
	for s: float in [-1, 1]:
		_rod(self, base + Vector3.RIGHT * s * 2.1, base + Vector3.UP * 11, 0.18, RUBBER)
		for j: int in 5:
			var bottom: float = j * 2
			_rod(self, base + Vector3(s * (2.1 - j * 0.38), bottom, 0), base + Vector3(-s * (1.72 - j * 0.38), bottom + 2, 0), 0.075, RUBBER)
		_rod(self, base + Vector3(s * 1.55, 9.0, 0), base + Vector3(s * 1.55, 12.1, 0), 0.07, RUBBER)
	_box(self, base + Vector3.UP * 9.5, Vector3(3.8, 1.5, 1.1), RUBBER)
	Signs.plate(self, "menu_rkn", Vector2(3.4, 1.2), base + Vector3(0, 9.5, 0.575))
	var tip: Vector3 = base + Vector3.UP * 13.0
	_rod(self, base + Vector3.UP * 10, tip, 0.14, RUBBER)
	_signal_glass = _box(self, tip, Vector3.ONE * 0.47, Color("ff0300"), &"", 4.0)
	_beacon = _light(self, tip + Vector3.FORWARD * -0.42, Color("ff1e0a"), 10, 4)
