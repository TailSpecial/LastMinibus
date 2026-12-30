extends SceneTree
## Load after autoload registration so --script works with game singletons.
const Results = preload("res://tests/results.gd")
var results := Results.new()
var reference := RegEx.new()
var scripts := 0
var scenes := 0
var deadline: int

func _initialize() -> void:
	OS.add_logger(results)
	deadline = Time.get_ticks_msec() + 90000
	_run.call_deferred()

func _process(_delta: float) -> bool:
	if Time.get_ticks_msec() > deadline:
		results.check(false, "suite timed out")
		quit(1)
	return false

func _run() -> void:
	results.begin("static")
	reference.compile("[\"'](res://[^\"'\\n%]+\\.(?:gd|tscn|tres|json|svg|png|wav))[\"']")
	_scan("res://")
	print("RESOURCES scripts=%d scenes=%d" % [scripts, scenes])
	results.finish()
	for label: String in ["core_systems", "vehicle", "world_and_events", "visual_flicker"]:
		results.begin(label)
		var script := load("res://tests/test_" + label + ".gd") as GDScript
		if script and script.can_instantiate():
			var suite: RefCounted = script.new()
			var completed: Variant = await suite.run(self, results)
			results.check(completed == true, "suite completed")
		else:
			results.check(false, "load suite")
		await process_frame
		results.finish()
	print("TOTAL PASS=%d FAIL=%d" % [results.passed, results.failed])
	OS.remove_logger(results)
	quit(0 if results.failed == 0 else 1)

func _scan(folder: String) -> void:
	for subdir: String in DirAccess.get_directories_at(folder):
		if not subdir.begins_with("."):
			_scan(folder.path_join(subdir))
	for file: String in DirAccess.get_files_at(folder):
		var path := folder.path_join(file)
		var good := true
		match file.get_extension():
			"gd":
				scripts += 1
				var script := load(path) as GDScript
				good = script != null and script.can_instantiate()
			"tscn":
				scenes += 1
				var scene := load(path) as PackedScene
				good = scene != null and scene.can_instantiate()
			"godot", "tres":
				pass
			_:
				continue
		var missing: Array[String] = []
		for hit: RegExMatch in reference.search_all(FileAccess.get_file_as_string(path)):
			if not FileAccess.file_exists(hit.get_string(1)):
				missing.append(hit.get_string(1))
		results.check(good and missing.is_empty(), path, missing)
