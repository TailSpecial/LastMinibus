extends Node
## Autoload: GameSettings

signal settings_changed()

const SETTINGS_PATH: String = "user://last_minibus_settings.cfg"

var mouse_sensitivity: float = 0.0025
var fov: float = 75.0
var master_volume_db: float = -4.0
var volumetric_fog_enabled: bool = true
var vsync_enabled: bool = true
var player_name: String = "Водитель"
var ui_scale: float = 1.0


func _ready() -> void:
	load_settings()


func save_settings() -> void:
	apply_settings()
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("controls", "mouse_sensitivity", mouse_sensitivity)
	cfg.set_value("video", "fov", fov)
	cfg.set_value("video", "volumetric_fog_enabled", volumetric_fog_enabled)
	cfg.set_value("video", "vsync_enabled", vsync_enabled)
	cfg.set_value("video", "ui_scale", ui_scale)
	cfg.set_value("audio", "master_volume_db", master_volume_db)
	cfg.set_value("profile", "player_name", player_name)
	if cfg.save(SETTINGS_PATH) != OK:
		push_warning("Не удалось сохранить настройки.")
	settings_changed.emit()


func load_settings() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		mouse_sensitivity = float(cfg.get_value("controls", "mouse_sensitivity", mouse_sensitivity))
		fov = float(cfg.get_value("video", "fov", fov))
		volumetric_fog_enabled = bool(cfg.get_value("video", "volumetric_fog_enabled", volumetric_fog_enabled))
		vsync_enabled = bool(cfg.get_value("video", "vsync_enabled", vsync_enabled))
		ui_scale = float(cfg.get_value("video", "ui_scale", ui_scale))
		master_volume_db = float(cfg.get_value("audio", "master_volume_db", master_volume_db))
		player_name = str(cfg.get_value("profile", "player_name", player_name))
	apply_settings()


func apply_settings() -> void:
	mouse_sensitivity = clampf(mouse_sensitivity, 0.0001, 0.03)
	fov = clampf(fov, 50.0, 120.0)
	ui_scale = clampf(ui_scale, 0.5, 2.0)
	master_volume_db = clampf(master_volume_db, -80.0, 6.0)
	player_name = player_name.strip_edges().left(28)
	if player_name.is_empty():
		player_name = "Водитель"
	if DisplayServer.get_name() != "headless":
		var mode: DisplayServer.VSyncMode = DisplayServer.VSYNC_ENABLED if vsync_enabled else DisplayServer.VSYNC_DISABLED
		DisplayServer.window_set_vsync_mode(mode)
	var bus_idx: int = AudioServer.get_bus_index("Master")
	if bus_idx >= 0:
		AudioServer.set_bus_volume_db(bus_idx, master_volume_db)
