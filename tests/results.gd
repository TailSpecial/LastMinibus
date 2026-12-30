extends Logger
## Collect engine errors as failures even if GDScript unwinds only the broken callback.
var passed := 0
var failed := 0
var suite := ""
var start_pass := 0
var start_fail := 0
var errors := 0
var lock := Mutex.new()

func _log_error(_function: String, _file: String, _line: int, _code: String,
		_rationale: String, _editor_notify: bool, _error_type: int,
		_script_backtraces: Array[ScriptBacktrace]) -> void:
	lock.lock()
	errors += 1
	lock.unlock()

func begin(label: String) -> void:
	suite = label
	start_pass = passed
	start_fail = failed

func check(ok: bool, label: String, detail: Variant = "") -> bool:
	if ok:
		passed += 1
		print("PASS ", suite, " / ", label)
	else:
		failed += 1
		print("FAIL ", suite, " / ", label, " ", detail)
	return ok

func finish() -> void:
	lock.lock()
	var count := errors
	errors = 0
	lock.unlock()
	check(count == 0, "no engine errors or warnings", count)
	print("SUMMARY %s PASS=%d FAIL=%d" % [suite, passed - start_pass, failed - start_fail])
