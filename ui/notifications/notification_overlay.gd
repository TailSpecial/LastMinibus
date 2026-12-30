extends Control

const UI = preload("res://ui/theme_factory.gd")

@onready var _events: Node = get_node("/root/EventBus")
@onready var _game: Node = get_node("/root/GameManager")
@onready var _network: Node = get_node("/root/NetworkManager")
var _popup: VBoxContainer
var _title: Label
var _body: Label
var _stamp: Label
var _fade: Tween
var _queue: Array[Dictionary] = []
var _summary: ColorRect
var _reason: Label
var _saved: Label
var _finished: bool = false
var _dialogues: Dictionary = {}
var _last_title: String
var _last_time: int = -10000


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var dialogue: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://content/dialogues/passengers_ru.json"))
	for passenger: Dictionary in dialogue.passengers:
		_dialogues[passenger.id] = passenger
	_popup = UI.paper(self, 22, 7)
	UI.place(_popup.get_parent(), Vector2(0, 0.5), 455, 28, -20)
	_title = UI.label(_popup, "", 24, UI.INK, "bold", true)
	UI.ticket_line(_popup)
	_body = UI.label(_popup, "", 22, UI.INK, "text", true)
	_stamp = UI.stamp(_popup, "", 21)
	_popup.get_parent().hide()
	_events.notification_posted.connect(_post)
	_events.satirical_event_triggered.connect(_satire)
	_events.checkpoint_reached.connect(_checkpoint)
	_events.session_ended.connect(_end)
	_events.passenger_boarded.connect(_passenger)


func _process(_delta: float) -> void:
	# Keep receipts pending while a player is using a modal panel.
	if not _fade or not _fade.is_valid():
		return
	var reading: bool = Input.mouse_mode == Input.MOUSE_MODE_VISIBLE
	_popup.get_parent().visible = not reading
	if reading and _fade.is_running():
		_fade.pause()
	elif not reading and not _fade.is_running():
		_fade.play()


func _passenger(id: StringName, display_name: String) -> void:
	if _dialogues.has(String(id)):
		_post(display_name, "«%s»" % _dialogues[String(id)].quip, "info", "САЛОН")


func _satire(event: Dictionary) -> void:
	var title: String = event.get("title", "Приказ")
	# The director normally sends a more specific receipt before the event.
	if _last_title == title and Time.get_ticks_msec() - _last_time < 500:
		return
	var danger: bool = int(event.get("severity", 0)) >= 2
	_post(title, event.get("description", ""), "danger" if danger else "info", UI.words().stamps.order)


func _post(title: String, body: String, severity: String, stamp: String) -> void:
	if is_instance_valid(_summary) or (_last_title == title and Time.get_ticks_msec() - _last_time < 800):
		return
	_last_title = title
	_last_time = Time.get_ticks_msec()
	if stamp.is_empty():
		stamp = UI.words().stamps.denied if severity == "danger" else UI.words().stamps.order
	if "РКН" in title.to_upper() and severity != "info":
		stamp = UI.words().stamps.restricted
	var entry := {"title": title, "body": body, "stamp": stamp}
	if severity == "danger":
		_queue.push_front(entry)
	else:
		_queue.append(entry)
	if _queue.size() > 5:
		_queue.pop_back()
	if not _fade or not _fade.is_valid():
		_show_next()


func _show_next() -> void:
	var box: Control = _popup.get_parent()
	if _queue.is_empty():
		box.hide()
		_fade = null
		return
	var entry: Dictionary = _queue.pop_front()
	_title.text = entry.title
	_body.text = entry.body
	_stamp.text = entry.stamp
	box.show()
	box.modulate.a = 0
	_stamp.scale = Vector2.ONE * 1.3
	_events.sfx_requested.emit(&"stamp", Vector3.ZERO)
	_fade = create_tween()
	_fade.tween_property(box, "modulate:a", 1.0, 0.18)
	_fade.parallel().tween_property(_stamp, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_fade.tween_interval(4.5)
	_fade.tween_property(box, "modulate:a", 0.0, 0.5)
	_fade.tween_callback(_show_next)


func _checkpoint(distance: float, title: String) -> void:
	if not _finished:
		_result(true, title, distance)


func _end(victory: bool, reason: String) -> void:
	if is_instance_valid(_summary):
		_reason.text = reason
	elif not _finished or not victory:
		_result(victory, reason, _game.distance_meters)
	elif victory:
		# The physical checkpoint may arrive just after the distance signal.
		_resume.call_deferred()


func _result(victory: bool, reason: String, distance: float) -> void:
	_finished = true
	if _fade and _fade.is_valid():
		_fade.kill()
	_popup.get_parent().hide()
	_queue.clear()
	_game.set_game_state(Contracts.GameState.VICTORY if victory else Contracts.GameState.GAME_OVER)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_summary = UI.shade(self)
	var page: VBoxContainer = UI.paper(_summary, 44, 16)
	UI.place(page.get_parent(), Vector2(0.5, 0.5), 780, 0, 0)
	UI.stamp(page, UI.words().stamps.victory if victory else UI.words().stamps.denied, 34)
	UI.label(page, "КПП пройден" if victory else "Рейс окончен", 54, UI.INK, "display")
	_reason = UI.label(page, reason, 26, UI.INK, "text", true)
	UI.ticket_line(page)
	var time_str: String = str(_game.call("get_formatted_time")) if _game.has_method("get_formatted_time") else "00:00"
	UI.label(page, "ПРОЙДЕНО  %.2f км   •   ВРЕМЯ  %s   •   КАССА  %d ₽" % [distance / 1000, time_str, _game.rubles], 24, UI.BLUE, "mono")
	UI.ticket_line(page)
	if victory:
		UI.button(page, "Продолжить путь к Нормальску", _resume, true)
		if not _network.is_multiplayer_active:
			UI.button(page, UI.words().menu.save, _save)
	UI.button(page, UI.words().menu.back, UI.menu_from.bind(self))
	_saved = UI.label(page, "", 22, UI.BLUE, "bold")
	_events.sfx_requested.emit(&"chime" if victory else &"stamp", Vector3.ZERO)


func _save() -> void:
	_saved.text = "Рейс сохранён" if _game.save_singleplayer() else "Ошибка сохранения"


func _resume() -> void:
	if is_instance_valid(_summary):
		_summary.queue_free()
		_summary = null
	get_tree().paused = false
	_game.set_game_state(Contracts.GameState.PLAYING)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
