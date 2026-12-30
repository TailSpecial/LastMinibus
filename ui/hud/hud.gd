extends Control

const UI = preload("res://ui/theme_factory.gd")
const Sfx = preload("res://assets/audio/sfx_factory.gd")
const Settings = preload("res://ui/settings/settings_ui.tscn")
const CENTER := Vector2(0.5, 0.5)
const TACH_SEGMENTS: int = 24
const RPM_WARN := Color("ff8c35")
const RPM_RED := Color("ff5948")

@onready var _events: Node = get_node("/root/EventBus")
@onready var _game: Node = get_node("/root/GameManager")
@onready var _network: Node = get_node("/root/NetworkManager")

var _health: ProgressBar
var _stamina: ProgressBar
var _money: Label
var _held: Label
var _passengers_lbl: Label
var _radio_channel_lbl: Label
var _dash: VBoxContainer
var _speed: Label
var _fuel: Label
var _temperature: Label
var _gear: Label
var _mode: Label
var _rpm: Label
var _tach: Control
var _lit_segments: int = 0
var _tach_color: Color = UI.LCD
var _details: VBoxContainer
var _condition: Label
var _lamps: Dictionary[String, Label] = {}
var _route: Label
var _navigator: Label
var _reticle: Label
var _prompt: Label
var _secondary: Label
var _radio: VBoxContainer
var _headline: Label
var _copy: Label
var _fade: Tween
var _effects: VBoxContainer
var _timers: Dictionary[StringName, ProgressBar] = {}
var _warning: Label
var _scan: ProgressBar
var _map: ColorRect
var _plot: Control
var _map_status: Label
var _pause: ColorRect
var _settings: Control
var _save_status: Label
var _pause_stats: Label
var _vignette: ColorRect
var _damage_flash: float = 0.0
var _last_hp: float = -1.0
var _last_gear_label: String = ""
var _gear_flash: float = 0.0
var _rkn_scanning: bool = false
var _tick: float = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Reuse the authoritative AudioManager mounted by main.gd so sounds never double-play.
	# Create a local fallback only when hud.tscn / hud.gd is instantiated standalone (e.g. unit tests).
	if get_tree().get_first_node_in_group("audio_manager") == null and get_tree().root.find_child("AudioManager", true, false) == null:
		var audio := Sfx.new()
		audio.name = "AudioManager"
		audio.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(audio)
	_vignette = ColorRect.new()
	_vignette.name = "AlertVignette"
	_vignette.mouse_filter = MOUSE_FILTER_IGNORE
	_vignette.color = Color(0.85, 0.12, 0.08, 0.0)
	add_child(_vignette)
	UI.full(_vignette)
	_ticket()
	_dashboard()
	_signs()
	_announcements()
	_make_map()
	_make_pause()
	_events.player_stats_changed.connect(_stats)
	_events.carried_item_changed.connect(_carry)
	_events.rubles_changed.connect(_cash)
	_events.distance_updated.connect(_distance)
	_events.interact_prompt_changed.connect(_interact)
	_events.vehicle_telemetry_updated.connect(_telemetry)
	_events.active_effect_started.connect(_effect)
	_events.active_effect_ended.connect(_clear_effect)
	_events.rkn_state_changed.connect(_scanner)
	_events.news_broadcast.connect(_news)
	_events.passenger_boarded.connect(func(_id: StringName, _name: String) -> void: _update_passengers())
	_events.passenger_departed.connect(func(_id: StringName, _name: String, _reason: String) -> void: _update_passengers())
	_events.map_toggle_requested.connect(_toggle_map)
	_events.inventory_toggle_requested.connect(_close_map)
	_events.pause_toggle_requested.connect(_toggle_pause)
	_events.game_state_changed.connect(_state)
	_events.local_player_registered.connect(_read_player)
	_cash(_game.rubles)
	_distance(_game.distance_meters, _game.checkpoint_meters)
	_read_player(_game.local_player)
	if is_instance_valid(_game.active_vehicle) and _game.active_vehicle.has_method("get_telemetry"):
		_telemetry(_game.active_vehicle.call("get_telemetry"))
	for id: StringName in _game.active_effects:
		var entry: Dictionary = _game.active_effects[id]
		_effect(id, entry.title, entry.reason, entry.duration, entry.counterplay_hint)
	if _game.distance_meters < 45:
		_news("Рейс № 404   /   Гараж", UI.words().tips[0], "ПАМЯТКА")
	else:
		_news("Рейс № 404   /   В пути", UI.words().tips[1], "ПАМЯТКА")


func _ticket() -> void:
	var ticket: VBoxContainer = UI.paper(self, 22, 7)
	UI.place(ticket.get_parent(), Vector2(0, 1), 410, 28, -28)
	var title: HBoxContainer = UI.row(ticket)
	UI.label(title, "БИЛЕТ  •  № 404", 22, UI.BLUE, "bold").size_flags_horizontal = SIZE_EXPAND_FILL
	_money = UI.label(title, "", 25, UI.INK, "mono")
	UI.ticket_line(ticket)
	_health = _stat_line(ticket, UI.words().hud.health, UI.RED)
	_stamina = _stat_line(ticket, UI.words().hud.stamina, UI.GREEN)
	_held = UI.label(ticket, "Tab  /  Руки свободны", 22, UI.INK, "bold", true)
	_passengers_lbl = UI.label(ticket, "Салон: 0 / 4 пасс.", 19, UI.BLUE, "mono")
	_update_passengers()


func _update_passengers() -> void:
	if _passengers_lbl == null:
		return
	var boarded: int = 0
	for p: Node in get_tree().get_nodes_in_group("passengers"):
		if is_instance_valid(p) and not p.is_queued_for_deletion() and int(p.get("state")) == 1:
			boarded += 1
	_passengers_lbl.text = "Салон: %d / 4 пасс." % boarded


func _stat_line(parent: Node, title: String, color: Color) -> ProgressBar:
	var line: HBoxContainer = UI.row(parent)
	UI.label(line, title, 21).custom_minimum_size.x = 165
	var gauge: ProgressBar = UI.bar(line, color, 14)
	gauge.value = 100
	return gauge


func _read_player(actor: Node) -> void:
	if not is_instance_valid(actor) or not actor.has_method("get_carry_controller"):
		return
	var id: int = _network.get_local_peer_id()
	_stats(id, actor.get("health"), actor.get("max_health"), actor.get("stamina"), actor.get("max_stamina"))
	var carry: Node = actor.call("get_carry_controller")
	if is_instance_valid(carry) and carry.has_method("get_held_item"):
		var item: ItemData = carry.call("get_held_item")
		_carry(id, &"", item.display_name if item else "")


func _stats(peer: int, hp: float, maximum: float, stamina: float, capacity: float) -> void:
	if peer == _network.get_local_peer_id():
		if _last_hp >= 0.0 and hp < _last_hp - 0.5:
			_damage_flash = 0.42
		_last_hp = hp
		_health.max_value = maximum
		_health.value = hp
		_stamina.max_value = capacity
		_stamina.value = stamina


func _carry(peer: int, _id: StringName, title: String) -> void:
	if peer == _network.get_local_peer_id():
		_held.text = "Tab  /  " + (title if title else "Руки свободны")


func _cash(amount: int) -> void:
	_money.text = "%d ₽" % amount


func _dashboard() -> void:
	_dash = UI.panel(self, UI.INK, 19, Color("9b8762"))
	UI.place(_dash.get_parent(), Vector2.ONE, 578, -28, -28)
	var dials: HBoxContainer = UI.row(_dash, 15)
	_speed = _dial(dials, "Скорость")
	var transmission: VBoxContainer = UI.column(dials, 1)
	UI.label(transmission, "КПП", 20, UI.PAPER)
	var gear_row: HBoxContainer = UI.row(transmission, 7)
	_gear = UI.label(gear_row, "1", 29, UI.LCD, "mono")
	_mode = UI.label(gear_row, "АВТО", 16, UI.YELLOW, "bold")
	_mode.custom_minimum_size.x = 57
	_mode.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mode.add_theme_stylebox_override("normal", UI.style(Color("403728"), UI.MUTED, 1, 3))
	_fuel = _dial(dials, "Топливо")
	_temperature = _dial(dials, "Температура")
	var tach_row: HBoxContainer = UI.row(_dash)
	_rpm = UI.label(tach_row, "   0 об/мин", 21, UI.LCD, "mono")
	_tach = Control.new()
	_tach.size_flags_horizontal = SIZE_EXPAND_FILL
	_tach.mouse_filter = MOUSE_FILTER_IGNORE
	tach_row.add_child(_tach)
	_tach.draw.connect(_draw_tachometer)
	_details = UI.column(_dash, 7)
	UI.ticket_line(_details, false, UI.MUTED)
	_condition = UI.label(_details, "", 23, UI.WHITE, "mono")
	var lamps: HBoxContainer = UI.row(_details, 18)
	for key: String in ["engine_running", "headlights_on", "handbrake"]:
		var title: String = {"engine_running":"Зажигание", "headlights_on":"Фары", "handbrake":"Ручник"}[key]
		_lamps[key] = UI.label(lamps, "● " + title, 21, UI.MUTED, "bold")
	UI.label(_details, "Shift/Ctrl — КПП  •  T — Авто/Мех  •  I — Зажигание  •  L — Фары  •  H — Сигнал", 16, Color("c3b79f"))


func _draw_tachometer() -> void:
	var step: float = _tach.size.x / TACH_SEGMENTS
	for index: int in TACH_SEGMENTS:
		var color := Color("494338")
		if index < _lit_segments:
			color = _tach_color
			if _tach_color == UI.LCD and index < 12:
				color = Color("98cd8c")
		var left: float = roundf(index * step)
		var width: float = roundf((index + 1) * step) - left - 3.0
		_tach.draw_rect(Rect2(left, roundf(_tach.size.y / 2.0) - 7, width, 14), color)


func _dial(parent: Node, title: String) -> Label:
	var dial: VBoxContainer = UI.column(parent, 1)
	dial.size_flags_horizontal = SIZE_EXPAND_FILL
	UI.label(dial, title, 20, UI.PAPER)
	return UI.label(dial, "—", 29, UI.LCD, "mono")


func _telemetry(data: Dictionary) -> void:
	_speed.text = "%03d км/ч" % roundi(absf(data.get("speed_kmh", 0)))
	var fuel_val: float = float(data.get("fuel", 0))
	_fuel.text = "%.1f л" % fuel_val
	var low_fuel: bool = fuel_val < 8.0 and (int(Time.get_ticks_msec() / 420) % 2 == 0)
	_fuel.add_theme_color_override("font_color", RPM_RED if low_fuel else UI.LCD)
	var temp_val: float = float(data.get("engine_temp", 0))
	_temperature.text = "%d °C" % roundi(temp_val)
	var overheat: bool = temp_val >= 100.0 and (int(Time.get_ticks_msec() / 380) % 2 == 0)
	_temperature.add_theme_color_override("font_color", RPM_RED if overheat else UI.LCD)
	var gear: int = data.get("gear", 1)
	var g_label: String = data.get("gear_label", "R" if gear < 0 else ("N" if gear == 0 else str(gear)))
	if not _last_gear_label.is_empty() and g_label != _last_gear_label:
		_gear_flash = 0.28
	_last_gear_label = g_label
	_gear.text = g_label
	var tint: Color = {"R": Color("ff7347"), "N": Color("d3b678")}.get(_gear.text, UI.LCD)
	_gear.add_theme_color_override("font_color", Color.WHITE if _gear_flash > 0.0 else tint)
	_mode.text = "АВТО" if data.get("auto_transmission", true) else "МЕХ"
	var max_rpm: float = maxf(820.0, data.get("max_rpm", 4800.0))
	var rpm: float = Sfx.telemetry_rpm(data, max_rpm)
	_rpm.text = "%4d об/мин" % roundi(rpm)
	var color: Color = RPM_RED if rpm >= 4300.0 else (RPM_WARN if rpm >= 3800.0 else UI.LCD)
	var segments: int = roundi(rpm / max_rpm * TACH_SEGMENTS)
	if segments != _lit_segments or color != _tach_color:
		_lit_segments = segments
		_tach_color = color
		_rpm.add_theme_color_override("font_color", color)
		_tach.queue_redraw()
	var body: float = data.get("body_health", 0)
	var engine: float = data.get("engine_health", 0)
	_condition.text = "Кузов %3d%%   Двигатель %3d%%" % [100 * body / maxf(1, data.get("max_body_health", 100)), 100 * engine / maxf(1, data.get("max_engine_health", 100))]
	for key: String in _lamps:
		var on: Color = Color("ff715b") if key == "handbrake" else UI.YELLOW
		_lamps[key].add_theme_color_override("font_color", on if data.get(key, false) else Color("968e81"))


func _signs() -> void:
	var sign: VBoxContainer = UI.panel(self, UI.BLUE, 12, UI.WHITE)
	UI.place(sign.get_parent(), Vector2(0.5, 0), 745, 0, 23)
	_route = UI.label(sign, "", 25, UI.WHITE, "bold")
	_navigator = UI.label(sign, "", 21, UI.YELLOW, "mono")
	_route.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_navigator.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_reticle = UI.label(self, "•", 32, UI.WHITE)
	_reticle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_reticle.add_theme_color_override("font_outline_color", Color.BLACK)
	_reticle.add_theme_constant_override("outline_size", 4)
	UI.place(_reticle, CENTER, 40, 0, 0)
	var prompts: VBoxContainer = UI.panel(self, UI.DARK, 12)
	UI.place(prompts.get_parent(), CENTER, 615, 0, 132)
	_prompt = UI.label(prompts, "", 25, UI.YELLOW, "bold", true)
	_secondary = UI.label(prompts, "", 21, UI.WHITE, "text", true)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_secondary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_interact("", "")


func _distance(meters: float, goal: float) -> void:
	_route.text = "Пройдено %.2f / %.2f км до КПП «Нормальск»" % [meters / 1000, goal / 1000]
	if meters > goal:
		_route.text = "Пройдено %.2f / 1000 км до Нормальска" % (meters / 1000)
	if _map.visible:
		_plot.queue_redraw()


func _interact(primary: String, secondary: String) -> void:
	_prompt.get_parent().get_parent().visible = not primary.is_empty() or not secondary.is_empty()
	_prompt.text = "[E] " + primary.substr(1).strip_edges() if primary.begins_with("E ") else primary
	_secondary.text = secondary
	_secondary.visible = not secondary.is_empty()


func _announcements() -> void:
	_radio = UI.panel(self, UI.DARK, 16, UI.MUTED)
	UI.place(_radio.get_parent(), Vector2.ZERO, 460, 28, 24)
	var head_row: HBoxContainer = UI.row(_radio)
	_radio_channel_lbl = UI.label(head_row, "●  Радио «Авось-FM»  •  [B] Выкл", 19, UI.LCD, "mono")
	head_row.get_child(0).size_flags_horizontal = SIZE_EXPAND_FILL
	_headline = UI.label(_radio, "", 23, UI.WHITE, "bold", true)
	_copy = UI.label(_radio, "", 21, UI.PAPER, "text", true)
	var stack: VBoxContainer = UI.column(self, 9)
	UI.place(stack, Vector2(1, 0), 435, -28, 24)
	var alarm: VBoxContainer = UI.panel(stack, UI.RED, 14, UI.PAPER)
	_warning = UI.label(alarm, "", 22, UI.WHITE, "bold", true)
	_scan = UI.bar(alarm, UI.YELLOW, 14)
	alarm.get_parent().hide()
	_effects = UI.column(stack, 8)
	UI.label(_effects, "  " + UI.words().hud.effects.to_upper(), 21, UI.WHITE, "bold").add_theme_stylebox_override("normal", UI.style(UI.DARK, UI.RED, 1, 5))
	_effects.hide()


func _news(headline: String, body: String, tag: String) -> void:
	if _fade and _fade.is_valid():
		_fade.kill()
	if tag != "ПАМЯТКА":
		_events.sfx_requested.emit(&"radio_blip", Vector3.ZERO)
	_headline.text = headline
	_copy.text = body
	var box: Control = _radio.get_parent()
	box.modulate.a = 0
	_fade = create_tween()
	_fade.tween_property(box, "modulate:a", 1.0, 0.45)
	_fade.tween_interval(9)
	_fade.tween_property(box, "modulate:a", 0.0, 1.25)


func _scanner(state: int, progress: float, warning: String) -> void:
	_rkn_scanning = state == Contracts.RknState.SCAN
	_scan.get_parent().get_parent().visible = _rkn_scanning
	_scan.value = progress * 100
	_warning.text = "СКАНИРОВАНИЕ РКН   %d%%\n%s" % [progress * 100, warning]


func _effect(id: StringName, title: String, reason: String, duration: float, hint: String) -> void:
	_clear_effect(id)
	var card: VBoxContainer = UI.panel(_effects, UI.DARK, 12, UI.RED)
	UI.label(card, title, 21, UI.YELLOW, "bold", true)
	var timer: ProgressBar = UI.bar(card, UI.LCD, 7)
	timer.max_value = maxf(0.1, duration)
	timer.value = duration
	timer.visible = duration > 0
	UI.label(card, reason, 20, UI.WHITE, "text", true)
	if not hint.is_empty():
		UI.label(card, hint, 20, Color("a6e2c4"), "bold", true)
	_timers[id] = timer
	_effects.show()


func _clear_effect(id: StringName) -> void:
	if _timers.has(id):
		_timers[id].get_parent().get_parent().queue_free()
		_timers.erase(id)
	_effects.visible = not _timers.is_empty()


func _make_map() -> void:
	_map = UI.shade(self)
	var page: VBoxContainer = UI.paper(_map, 40, 15)
	UI.place(page.get_parent(), CENTER, 1120, 0, 0)
	UI.label(page, UI.words().hud.map, 46, UI.INK, "display")
	UI.ticket_line(page)
	_plot = Control.new()
	_plot.custom_minimum_size.y = 236
	page.add_child(_plot)
	_plot.draw.connect(_draw_map)
	_map_status = UI.label(page, "", 25, UI.BLUE, "bold")
	UI.ticket_line(page)
	UI.button(page, "Закрыть   [M]", _toggle_map)
	_map.hide()


func _draw_map() -> void:
	var start := Vector2(70, 105)
	var span: float = _plot.size.x - 140
	var blocked: bool = _game.has_effect(Contracts.EFFECT_NAVIGATION_BLOCK)
	var swamp: bool = _game.has_effect(Contracts.EFFECT_RECOMMENDATION_SWAMP)
	if blocked:
		_plot.draw_dashed_line(start, start + Vector2.RIGHT * span, UI.RED, 9, 20)
		_plot.draw_string(UI.font("bold"), Vector2(65, 72), "Здесь могла быть ваша дорога", HORIZONTAL_ALIGNMENT_CENTER, span, 32, UI.RED)
		return
	_plot.draw_line(start, start + Vector2.RIGHT * span, UI.INK, 16)
	_plot.draw_dashed_line(start, start + Vector2.RIGHT * span, UI.PAPER, 2, 14)
	var points: Array[float] = [0.0, 1125, 2625, 3875, 5000]
	var chunk_ids: Array[int] = [0, 4, 10, 15, 20]
	var titles: Array[String] = ["Гараж", "АЗС", "ПВЗ", "Гаражи", "КПП"]
	for i: int in points.size():
		var marker: Vector2 = start + Vector2.RIGHT * span * points[i] / 5000.0
		var visited: bool = i > 0 and _game.visited_chunk_states.has(chunk_ids[i])
		_plot.draw_circle(marker, 16, UI.GREEN if visited else UI.BLUE)
		_plot.draw_circle(marker, 8, UI.WHITE)
		var lbl: String = ("✓ " + titles[i]) if visited else titles[i]
		_plot.draw_string(UI.font("bold"), marker + Vector2(-78, 53), lbl, HORIZONTAL_ALIGNMENT_CENTER, 156, 24, UI.GREEN if visited else UI.INK)
		_plot.draw_string(UI.font("mono"), marker + Vector2(-78, 85), "%.2f км" % (points[i] / 1000), HORIZONTAL_ALIGNMENT_CENTER, 156, 21, UI.MUTED)
	var distance: float = _game.distance_meters
	var bus: Node3D = _game.active_vehicle as Node3D
	if is_instance_valid(bus) and distance < 5000:
		distance = -bus.global_position.z
	# Draw active RKN tower markers along the route
	var origin_z: float = float(_game.world_origin_offset_z)
	for tower: Node in get_tree().get_nodes_in_group("rkn_towers"):
		if is_instance_valid(tower) and tower is Node3D:
			var t_dist: float = -((tower as Node3D).global_position.z - origin_z)
			if t_dist >= -50.0 and t_dist <= 5100.0:
				var tx: Vector2 = start + Vector2.RIGHT * span * clampf(t_dist / 5000.0, 0.0, 1.0) + Vector2(0, 22)
				_plot.draw_circle(tx, 9, UI.RED)
				_plot.draw_string(UI.font("bold"), tx + Vector2(-36, 24), "РКН", HORIZONTAL_ALIGNMENT_CENTER, 72, 16, UI.RED)
	var here: Vector2 = start + Vector2.RIGHT * span * clampf(distance / 5000.0, 0, 1)
	if swamp:
		_plot.draw_dashed_line(here, Vector2(490, 28), UI.GREEN, 5, 11)
		_plot.draw_string(UI.font("bold"), Vector2(500, 35), "БОЛОТО  ★★★★★", HORIZONTAL_ALIGNMENT_LEFT, -1, 24, UI.GREEN)
	_plot.draw_colored_polygon(PackedVector2Array([here, here + Vector2(-16, -24), here + Vector2(16, -24)]), UI.RED)
	_plot.draw_string(UI.font("bold"), here + Vector2(-75, -32), "№ 404", HORIZONTAL_ALIGNMENT_CENTER, 150, 25, UI.RED)


func _process(delta: float) -> void:
	if _damage_flash > 0.0:
		_damage_flash = maxf(0.0, _damage_flash - delta * 1.4)
	if _gear_flash > 0.0:
		_gear_flash = maxf(0.0, _gear_flash - delta)
	var scan_alpha: float = (0.10 + 0.07 * sin(Time.get_ticks_msec() * 0.009)) if _rkn_scanning else 0.0
	if _vignette != null:
		_vignette.color.a = clampf(maxf(_damage_flash * 0.55, scan_alpha), 0.0, 0.35)
	_tick -= delta
	if _tick > 0:
		return
	_tick = 0.15
	_refresh_radio_label()
	var near: bool = UI.near_bus(_game)
	_details.visible = near
	_dash.get_parent().modulate.a = 1.0 if near else 0.8
	for id: StringName in _timers:
		_timers[id].value = _game.get_effect_remaining(id)
	var direction: String = "↑  СЕВЕР   /   ПРЯМО"
	if _game.has_effect(Contracts.EFFECT_NAVIGATION_BLOCK):
		direction = "×  КООРДИНАТЫ ИЗЪЯТЫ РКН"
	elif _game.has_effect(Contracts.EFFECT_RECOMMENDATION_SWAMP):
		direction = "↗  РЕКОМЕНДУЕМ БОЛОТО"
	elif _game.has_effect(Contracts.EFFECT_TECH_WORKS):
		direction = "↓  РАЗВЕРНИТЕСЬ   /   СБОЙ"
	elif is_instance_valid(_game.active_vehicle) and _game.active_vehicle is Node3D:
		var yaw: float = (_game.active_vehicle as Node3D).global_rotation.y
		var heading: String = ["С", "СВ", "В", "ЮВ", "Ю", "ЮЗ", "З", "СЗ"][posmod(roundi(-yaw * 4 / PI), 8)]
		direction = "Курс  %s   /   Нормальск ↑" % heading
	_navigator.text = direction + "     [M] Карта"
	if _map.visible:
		var range_km: float = 0.0
		if is_instance_valid(_game.active_vehicle) and _game.active_vehicle.has_method("get_telemetry"):
			var f_l: float = float((_game.active_vehicle.call("get_telemetry") as Dictionary).get("fuel", 0.0))
			range_km = f_l * 0.28
		var pax_cnt: int = 0
		for p: Node in get_tree().get_nodes_in_group("passengers"):
			if is_instance_valid(p) and not p.is_queued_for_deletion() and int(p.get("state")) == 1:
				pax_cnt += 1
		_map_status.text = "%s   •   Запас хода ~%.1f км   •   Салон: %d/4" % [direction, range_km, pax_cnt]
		_plot.queue_redraw()


func _toggle_map() -> void:
	if _pause.visible or _game.current_state != Contracts.GameState.PLAYING:
		return
	_map.visible = not _map.visible
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _map.visible else Input.MOUSE_MODE_CAPTURED


func _close_map() -> void:
	_map.hide()


func _make_pause() -> void:
	_pause = UI.shade(self)
	var page: VBoxContainer = UI.paper(_pause, 38, 15)
	UI.place(page.get_parent(), CENTER, 570, 0, 0)
	UI.label(page, UI.words().hud.pause, 50, UI.INK, "display")
	_pause_stats = UI.label(page, "", 21, UI.BLUE, "mono")
	UI.ticket_line(page)
	var menu: Dictionary = UI.words().menu
	UI.button(page, menu.resume, _toggle_pause, true)
	if not _network.is_multiplayer_active:
		UI.button(page, menu.save, _save)
	else:
		UI.label(page, "Сетевой рейс продолжается.", 23, UI.RED, "bold")
	UI.button(page, menu.settings, _open_settings)
	UI.button(page, "Выйти в меню", UI.menu_from.bind(self))
	_save_status = UI.label(page, "", 22, UI.BLUE, "bold")
	_pause.hide()


func _save() -> void:
	_save_status.text = "Рейс сохранён" if _game.save_singleplayer() else "Ошибка сохранения"


func _open_settings() -> void:
	_settings = Settings.instantiate()
	add_child(_settings)


func _toggle_pause() -> void:
	if is_instance_valid(_settings) or _game.current_state not in [Contracts.GameState.PLAYING, Contracts.GameState.PAUSED]:
		return
	_close_map()
	_pause.visible = not _pause.visible
	_save_status.text = ""
	if _pause.visible and _pause_stats != null:
		var t_str: String = str(_game.call("get_formatted_time")) if _game.has_method("get_formatted_time") else "00:00"
		_pause_stats.text = "В пути: %s  •  %.2f км  •  %d ₽" % [t_str, _game.distance_meters / 1000.0, _game.rubles]
	if not _network.is_multiplayer_active:
		_game.set_game_state(Contracts.GameState.PAUSED if _pause.visible else Contracts.GameState.PLAYING)
		get_tree().paused = _pause.visible
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _pause.visible else Input.MOUSE_MODE_CAPTURED


func _get_audio_manager() -> Node:
	var found: Node = get_tree().get_first_node_in_group("audio_manager")
	return found if is_instance_valid(found) else get_node_or_null("AudioManager")


func _refresh_radio_label() -> void:
	if _radio_channel_lbl == null:
		return
	var audio: Node = _get_audio_manager()
	var label_text: String = str(audio.call("get_radio_label")) if is_instance_valid(audio) and audio.has_method("get_radio_label") else "Выкл"
	_radio_channel_lbl.text = "●  «Авось-FM»  •  [B] %s" % label_text


func _input(event: InputEvent) -> void:
	if _pause.visible and not is_instance_valid(_settings):
		if event.is_action_pressed("menu_pause"):
			get_viewport().set_input_as_handled()
			_toggle_pause()
		elif event.is_action_pressed("inventory_toggle") or event.is_action_pressed("map_toggle"):
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed("radio_toggle") and _game.current_state == Contracts.GameState.PLAYING and not _pause.visible:
		var audio: Node = _get_audio_manager()
		if is_instance_valid(audio) and audio.has_method("cycle_radio"):
			audio.call("cycle_radio")
			_refresh_radio_label()
			var box: Control = _radio.get_parent()
			if _fade and _fade.is_valid():
				_fade.kill()
			_headline.text = "Частота: %s" % str(audio.call("get_radio_label"))
			_copy.text = "Нажмите [B] для переключения волны."
			box.modulate.a = 1.0
			_fade = create_tween()
			_fade.tween_interval(3.0)
			_fade.tween_property(box, "modulate:a", 0.0, 1.0)
		get_viewport().set_input_as_handled()


func _state(_old: int, state: int) -> void:
	if state in [Contracts.GameState.VICTORY, Contracts.GameState.GAME_OVER]:
		_close_map()
		_pause.hide()
		if is_instance_valid(_settings):
			_settings.queue_free()
