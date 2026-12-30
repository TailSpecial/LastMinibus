extends Node
## Main scene entry router owned by the Main Orchestrator.
## Manages scene transitions between MainMenu, Lobby, and World, plus top-level HUD & Overlays.

var _current_scene: Node = null
var _ui_layer: CanvasLayer = null
var _audio_manager: Node = null


func _ready() -> void:
	_ui_layer = CanvasLayer.new()
	_ui_layer.name = "UILayer"
	_ui_layer.layer = 10
	add_child(_ui_layer)

	var sfx_path: String = "res://assets/audio/sfx_factory.gd"
	if ResourceLoader.exists(sfx_path):
		var sfx_script: Resource = load(sfx_path)
		if sfx_script is Script:
			_audio_manager = (sfx_script as Script).new()
			_audio_manager.name = "AudioManager"
			add_child(_audio_manager)

	EventBus.network_game_start_requested.connect(_on_network_game_start_requested)

	if OS.has_feature("dedicated_server") or _has_cmdline_flag("--auto-host"):
		var port: int = _get_cmdline_int("--port", Contracts.DEFAULT_PORT)
		NetworkManager.host_game(port, "Хост")
		load_world(GameManager.world_seed)
		return
	if _has_cmdline_flag("--auto-join"):
		var host: String = _get_cmdline_str("--host", "127.0.0.1")
		var port: int = _get_cmdline_int("--port", Contracts.DEFAULT_PORT)
		NetworkManager.join_game(host, port, "Пассажир")
		open_lobby()
		return
	if _has_cmdline_flag("--direct-world"):
		NetworkManager.start_singleplayer()
		load_world(GameManager.world_seed)
		return

	open_main_menu()


func open_main_menu() -> void:
	_clear_current_scene()
	GameManager.set_game_state(Contracts.GameState.MAIN_MENU)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	var menu_path: String = "res://ui/main_menu/main_menu.tscn"
	if ResourceLoader.exists(menu_path):
		var packed: PackedScene = load(menu_path) as PackedScene
		if packed != null:
			_current_scene = packed.instantiate()
			add_child(_current_scene)
			_connect_menu_signals(_current_scene)


func open_lobby() -> void:
	_clear_current_scene()
	GameManager.set_game_state(Contracts.GameState.LOBBY)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	var lobby_path: String = "res://ui/lobby/lobby_ui.tscn"
	if ResourceLoader.exists(lobby_path):
		var packed: PackedScene = load(lobby_path) as PackedScene
		if packed != null:
			_current_scene = packed.instantiate()
			add_child(_current_scene)
			_connect_lobby_signals(_current_scene)


func load_world(seed_value: int, load_save: bool = false) -> void:
	_clear_current_scene()
	GameManager.set_game_state(Contracts.GameState.LOADING)
	if load_save and SaveManager.has_save():
		var data: Dictionary = SaveManager.load_game()
		GameManager.reset_run(int(data.get("world_seed", seed_value)))
		GameManager.pending_load_data = data
	else:
		GameManager.reset_run(seed_value)

	var world_path: String = "res://world/world.tscn"
	if ResourceLoader.exists(world_path):
		var packed: PackedScene = load(world_path) as PackedScene
		if packed != null:
			_current_scene = packed.instantiate()
			add_child(_current_scene)
	GameManager.set_game_state(Contracts.GameState.PLAYING)


func _connect_menu_signals(menu: Node) -> void:
	if menu.has_signal("new_game_requested"):
		menu.connect("new_game_requested", _on_new_game_requested)
	if menu.has_signal("continue_requested"):
		menu.connect("continue_requested", _on_continue_requested)
	if menu.has_signal("host_requested"):
		menu.connect("host_requested", _on_host_requested)
	if menu.has_signal("join_requested"):
		menu.connect("join_requested", _on_join_requested)


func _connect_lobby_signals(lobby: Node) -> void:
	if lobby.has_signal("back_to_menu_requested"):
		lobby.connect("back_to_menu_requested", _on_back_to_menu)


func _on_new_game_requested() -> void:
	NetworkManager.start_singleplayer()
	load_world(randi() % 900000 + 100000, false)


func _on_continue_requested() -> void:
	NetworkManager.start_singleplayer()
	load_world(GameManager.world_seed, true)


func _on_host_requested(port: int) -> void:
	if NetworkManager.host_game(port, GameSettings.player_name) == OK:
		open_lobby()


func _on_join_requested(address: String, port: int) -> void:
	if NetworkManager.join_game(address, port, GameSettings.player_name) == OK:
		open_lobby()


func _on_back_to_menu() -> void:
	NetworkManager.disconnect_session()
	open_main_menu()


func _on_network_game_start_requested(world_seed: int) -> void:
	load_world(world_seed, false)


func _clear_current_scene() -> void:
	if is_instance_valid(_current_scene):
		_current_scene.queue_free()
		_current_scene = null


func _has_cmdline_flag(flag: String) -> bool:
	return OS.get_cmdline_user_args().has(flag) or OS.get_cmdline_args().has(flag)


func _get_cmdline_str(flag: String, default_val: String) -> String:
	var all_args: PackedStringArray = OS.get_cmdline_user_args()
	all_args.append_array(OS.get_cmdline_args())
	for i: int in range(all_args.size() - 1):
		if all_args[i] == flag:
			return all_args[i + 1]
	return default_val


func _get_cmdline_int(flag: String, default_val: int) -> int:
	return int(_get_cmdline_str(flag, str(default_val)))
