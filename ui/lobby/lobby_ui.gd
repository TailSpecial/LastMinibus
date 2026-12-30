extends Control

signal back_to_menu_requested()

const UI = preload("res://ui/theme_factory.gd")

@onready var _events: Node = get_node("/root/EventBus")
@onready var _settings: Node = get_node("/root/GameSettings")
@onready var _network: Node = get_node("/root/NetworkManager")
var _status: Label
var _roster: VBoxContainer
var _ready_button: Button
var _start: Button
var _name: LineEdit
var _profile_hint: Label


func _ready() -> void:
	UI.shade(self, Color("18262e"))
	var page: VBoxContainer = UI.paper(self, 44, 16)
	UI.place(page.get_parent(), Vector2(0.5, 0.5), 820, 0, 0)
	var header: HBoxContainer = UI.row(page)
	UI.label(header, "ВЕДОМОСТЬ ЭКИПАЖА", 42, UI.INK, "display").size_flags_horizontal = SIZE_EXPAND_FILL
	UI.stamp(header, "РЕЙС  404")
	_status = UI.label(page, "Комната создана" if _network.is_host else "Подключение…", 25, UI.BLUE, "bold", true)
	UI.label(page, "%s:%d" % [_address(), _network.server_port], 27, UI.INK, "mono", true)
	UI.ticket_line(page)
	_roster = UI.column(page, 8)
	_roster.custom_minimum_size.y = 204
	UI.ticket_line(page)
	var profile: HBoxContainer = UI.row(page)
	_name = UI.field(profile, _settings.player_name)
	_name.text_submitted.connect(func(_value: String) -> void: _save_name())
	UI.button(profile, "Запомнить имя", _save_name, false, 23)
	_profile_hint = UI.label(page, "Новое имя появится при следующем подключении.", 21, UI.MUTED, "text", true)
	_ready_button = UI.button(page, "Готов", _toggle)
	_start = UI.button(page, "Начать рейс", _depart, true)
	_start.visible = _network.is_host
	UI.button(page, "Назад в меню", back_to_menu_requested.emit)
	_events.network_lobby_updated.connect(_refresh)
	_events.network_connection_changed.connect(_connection)
	_refresh(_network.lobby_players)


func _address() -> String:
	if _network.is_host:
		for ip: String in IP.get_local_addresses():
			if ip.begins_with("192.168.") or ip.begins_with("10.") or (ip.begins_with("172.") and int(ip.get_slice(".", 1)) in range(16, 32)):
				return ip
		return "127.0.0.1"
	var peer: ENetMultiplayerPeer = multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		return peer.get_peer(1).get_remote_address()
	return _network.get_meta("join_address", "Сервер")


func _save_name() -> void:
	_settings.player_name = _name.text
	_settings.save_settings()
	_name.text = _settings.player_name
	_profile_hint.text = "Имя сохранено для следующего подключения."


func _connection(connected: bool, host: bool, message: String) -> void:
	_status.text = message
	_start.visible = connected and host
	if not connected:
		_refresh({})


func _refresh(players: Dictionary) -> void:
	for child: Node in _roster.get_children():
		child.queue_free()
	var local_id: int = _network.get_local_peer_id()
	var all_ready: bool = not players.is_empty()
	for id: int in players:
		var profile: Dictionary = players[id]
		var line: HBoxContainer = UI.row(_roster)
		var title: Label = UI.label(line, str(profile.name) + ("  •  вы" if id == local_id else ""), 25, UI.INK, "bold")
		title.size_flags_horizontal = SIZE_EXPAND_FILL
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		if id == 1:
			UI.label(line, "ХОСТ", 21, UI.BLUE, "mono")
		var ready_now: bool = profile.ready
		all_ready = all_ready and ready_now
		UI.label(line, "ГОТОВ" if ready_now else "СБОРЫ", 23, UI.GREEN if ready_now else UI.RED, "bold")
	_ready_button.disabled = not players.has(local_id)
	_ready_button.text = "Готов  /  отменить готовность" if players.get(local_id, {}).get("ready", false) else "Готов"
	_start.disabled = not all_ready
	if players.has(local_id):
		_status.text = "На связи   •   %d из %d   /   %s" % [players.size(), Contracts.MAX_PLAYERS, "все готовы" if all_ready else "ждём экипаж"]


func _toggle() -> void:
	var profile: Dictionary = _network.lobby_players.get(_network.get_local_peer_id(), {})
	_network.set_local_ready(not profile.get("ready", false))


func _depart() -> void:
	if _network.is_host and not _start.disabled:
		_network.request_start_game(randi_range(100000, 999999))
