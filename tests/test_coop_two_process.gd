extends SceneTree
## --script res://tests/test_coop_two_process.gd -- --role host|client [--port 17779]
const Results = preload("res://tests/results.gd")
var qa := Results.new()
var session: Node
var deadline: int
var done := false

func _initialize() -> void:
	OS.add_logger(qa)
	deadline = Time.get_ticks_msec() + 30000
	_start.call_deferred()

func _start() -> void:
	var args := OS.get_cmdline_user_args()
	var role := ""
	var port := 17779
	for i: int in range(args.size() - 1):
		if args[i] == "--role":
			role = args[i + 1]
		elif args[i] == "--port":
			port = args[i + 1].to_int()
	qa.begin(role)
	if role not in ["host", "client"] or port < 1024 or port > 65535:
		_finish(false, "expected --role host|client and valid port")
		return
	session = load("res://tests/coop_session.gd").new()
	session.name = "CoopProbe"
	root.add_child(session)
	var success: Variant = await session.run(qa, role, port)
	_finish(success == true, session.phase)

func _process(_delta: float) -> bool:
	if not done and Time.get_ticks_msec() > deadline:
		_finish(false, "timeout during " + str(session.get("phase") if session else "startup"))
	return false

func _finish(success: bool, phase: String) -> void:
	done = true
	if not success:
		qa.check(false, phase)
	Input.action_release("vehicle_throttle")
	root.get_node("NetworkManager").disconnect_session()
	# Flush the audio server's pending stop commands before destroying the tree.
	if root.has_node("Main"):
		root.get_node("Main").queue_free()
	await create_timer(0.25).timeout
	qa.finish()
	OS.remove_logger(qa)
	quit(0 if success and qa.failed == 0 else 1)
