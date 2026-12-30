extends Control

const UI = preload("res://ui/theme_factory.gd")

@onready var _settings: Node = get_node("/root/GameSettings")
var _name: LineEdit
var _sensitivity: HSlider
var _fov: HSlider
var _volume: HSlider
var _fog: CheckBox
var _vsync: CheckBox


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	UI.shade(self)
	var page: VBoxContainer = UI.paper(self, 38, 17)
	UI.place(page.get_parent(), Vector2(0.5, 0.5), 680, 0, 0)
	UI.label(page, "ФОРМА  04     /     ЛИЧНОЕ ДЕЛО", 21, UI.BLUE, "mono")
	UI.label(page, "Настройки", 48, UI.INK, "display")
	UI.ticket_line(page)
	UI.label(page, "Имя игрока", 24, UI.INK, "bold")
	_name = UI.field(page, _settings.player_name)
	_sensitivity = _slider(page, "Чувствительность мыши", 1, 300, _settings.mouse_sensitivity * 10000)
	_fov = _slider(page, "Угол обзора, °", 50, 120, _settings.fov)
	_volume = _slider(page, "Общая громкость, дБ", -80, 6, _settings.master_volume_db)
	_fog = _check(page, "Объёмный туман", _settings.volumetric_fog_enabled)
	_vsync = _check(page, "Вертикальная синхронизация", _settings.vsync_enabled)
	UI.ticket_line(page)
	var actions: HBoxContainer = UI.row(page)
	UI.button(actions, UI.words().menu.save, _save, true)
	UI.button(actions, UI.words().menu.close, queue_free)


func _slider(parent: Node, title: String, low: float, high: float, initial: float) -> HSlider:
	var line: HBoxContainer = UI.row(parent)
	UI.label(line, title, 23, UI.INK, "bold").size_flags_horizontal = SIZE_EXPAND_FILL
	var number: Label = UI.label(line, str(roundi(initial)), 25, UI.BLUE, "mono")
	var slider := HSlider.new()
	slider.min_value = low
	slider.max_value = high
	slider.step = 1
	slider.value = initial
	slider.custom_minimum_size.y = 25
	slider.value_changed.connect(func(value: float) -> void: number.text = str(roundi(value)))
	slider.add_theme_stylebox_override("slider", UI.style(UI.MUTED, Color.TRANSPARENT, 0, 4))
	slider.add_theme_stylebox_override("grabber_area", UI.style(UI.BLUE, Color.TRANSPARENT, 0, 4))
	parent.add_child(slider)
	return slider


func _check(parent: Node, title: String, enabled: bool) -> CheckBox:
	var box := CheckBox.new()
	box.text = title
	box.button_pressed = enabled
	box.add_theme_font_size_override("font_size", 23)
	box.add_theme_stylebox_override("normal", UI.style(UI.INK, UI.MUTED, 1, 8))
	box.add_theme_stylebox_override("hover", UI.style(UI.BLUE, UI.INK, 1, 8))
	box.add_theme_stylebox_override("pressed", UI.style(UI.BLUE, UI.INK, 1, 8))
	box.add_theme_stylebox_override("hover_pressed", UI.style(UI.INK, UI.MUTED, 1, 8))
	parent.add_child(box)
	return box


func _save() -> void:
	_settings.player_name = _name.text
	_settings.mouse_sensitivity = _sensitivity.value / 10000.0
	_settings.fov = _fov.value
	_settings.master_volume_db = _volume.value
	_settings.volumetric_fog_enabled = _fog.button_pressed
	_settings.vsync_enabled = _vsync.button_pressed
	_settings.save_settings()
	queue_free()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("menu_pause"):
		get_viewport().set_input_as_handled()
		queue_free()
