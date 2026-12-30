extends Node
## Coordination uses lobby readiness and a single measurement RPC. Gameplay always
## goes through production authority, replication, inventory and player code.
const Results = preload("res://tests/results.gd")
const WRENCH := "garage_repair_wrench_1"
const SEED := 781234
var qa: Results
var phase := "startup"
var bus: Minibus
var player: PlayerController
var expected_z := 0.0
var received_start := false

func run(results: Results, role: String, port: int) -> bool:
	qa = results
	var main: Node = load("res://main.tscn").instantiate()
	get_tree().root.add_child(main)
	var host := role == "host"
	if host:
		if not qa.check(NetworkManager.host_game(port, "HostQA") == OK, "ENet listen %d" % port):
			return false
		main.load_world(SEED)
		print("HOST_READY")
	else:
		EventBus.network_game_start_requested.connect(_started, CONNECT_ONE_SHOT)
		if not qa.check(NetworkManager.join_game("127.0.0.1", port, "ClientQA") == OK, "ENet connect %d" % port):
			return false
		main.open_lobby()
	phase = "world binding"
	var roster := NetworkManager.player_spawner
	while roster.players.size() != 2 or (roster.ready_peers.is_empty() if host else not roster.client_ready):
		await get_tree().process_frame
	bus = GameManager.active_vehicle
	player = GameManager.local_player
	var peer := roster.ready_peers[0] if host else NetworkManager.get_local_peer_id()
	if not qa.check(multiplayer.multiplayer_peer is ENetMultiplayerPeer and peer > 1
			and (host or received_start) and GameManager.world_seed == SEED and roster.players.has_all([1, peer])
			and roster.world.players_root.get_child_count() == 2 and player == roster.get_player(multiplayer.get_unique_id())
			and NetworkManager.lobby_players[peer].name == "ClientQA" and NetworkManager.lobby_players[1].name == "HostQA",
			"world seed, both players and local ownership"):
		return false
	if host:
		return await _host(peer)
	return await _client()

func _started(world_seed: int) -> void:
	received_start = world_seed == SEED

func _one_wrench(avatar: PlayerController) -> bool:
	var items := NetworkManager.item_replicator
	return items.claimed.has(WRENCH) and not items.active.has(WRENCH) and avatar.inventory.get_all_items().size() == 1 \
		and avatar.inventory.has_item(&"repair_wrench") and avatar.carry_controller.held_item == null

func _host(peer: int) -> bool:
	var roster := NetworkManager.player_spawner
	var other := roster.get_player(peer)
	phase = "client pickup and ready"
	while not NetworkManager.lobby_players.get(peer, {}).get("ready", false):
		await get_tree().process_frame
	qa.check(_one_wrench(other), "duplicate pickup grants exactly one wrench")
	phase = "ignition"
	var initial_z := bus.global_position.z
	bus.apply_damage(40, "QA")
	bus.install_part(&"Battery", ItemDatabase.create_part(&"std_battery"))
	if not qa.check(player.enter_vehicle(bus, 0) and bus.try_start_engine().ok
			and bus.get_telemetry().body_health == 60, "driver, battery, engine and damaged body"):
		return false
	Input.action_press("vehicle_throttle")
	phase = "passenger seat"
	while bus.seats.get_seat_of_peer(peer) != 1:
		await get_tree().physics_frame
	qa.check(other.in_vehicle and bus.linear_velocity.z < -0.1, "client boarded seat 1 while moving")
	phase = "passenger repair"
	while bus.get_telemetry().body_health < 88:
		await get_tree().physics_frame
	qa.check(bus.get_telemetry().body_health == 88 and bus.linear_velocity.z < -0.1
		and _one_wrench(other), "moving passenger repair 60 -> 88, no extra item")
	phase = "drive 12 m"
	while bus.global_position.z > initial_z - 12:
		await get_tree().physics_frame
	Input.action_release("vehicle_throttle")
	bus.set_physics_active(false)
	var displacement := bus.global_position.z - initial_z
	print("HOST delta_z=%.3f m" % displacement)
	qa.check(displacement <= -12, "authoritative movement along -Z")
	_distance.rpc_id(peer, displacement)
	phase = "client confirmation of replicated displacement"
	while NetworkManager.lobby_players.has(peer) and NetworkManager.lobby_players[peer].ready:
		await get_tree().process_frame
	qa.check(NetworkManager.lobby_players.has(peer) and bus.seats.get_seat_of_peer(peer) == 1,
		"client confirmed replicated movement before disconnect")
	phase = "disconnect cleanup"
	while NetworkManager.lobby_players.has(peer):
		await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	qa.check(roster.get_player(peer) == null and not roster.world.players_root.has_node("Player_%d" % peer)
		and roster.world.players_root.get_child_count() == 1, "disconnected avatar removed")
	qa.check(bus.seats.get_seat_of_peer(peer) == -1 and bus.get_telemetry().occupied_seats == {0: 1},
		"passenger seat released, driver retained")
	return true

@rpc("authority", "call_remote", "reliable")
func _distance(measured: float) -> void:
	expected_z = measured

func _client() -> bool:
	phase = "pickup replication"
	var peer := multiplayer.get_unique_id()
	var initial_z := bus.global_position.z
	qa.check(bus.freeze and NetworkManager.item_replicator.active.has(WRENCH), "replica frozen and wrench present")
	NetworkManager.request_pickup_item(WRENCH, true)
	NetworkManager.request_pickup_item(WRENCH, true)
	while not player.inventory.has_item(&"repair_wrench"):
		await get_tree().process_frame
	qa.check(_one_wrench(player), "duplicate pickup grants exactly one wrench")
	NetworkManager.set_local_ready(true)
	phase = "observe moving damaged bus"
	while bus.get_telemetry().speed_kmh < 1 or bus.get_telemetry().body_health != 60:
		await get_tree().physics_frame
	qa.check(bus.engine_running and bus.get_telemetry().battery_installed, "replicated engine, battery and damage")
	NetworkManager.request_enter_seat(1)
	phase = "seat replication"
	while not player.in_vehicle or player.current_seat_index != 1:
		await get_tree().physics_frame
	qa.check(bus.seats.get_seat_of_peer(peer) == 1 and bus.get_telemetry().speed_kmh > 1,
		"replicated passenger seat while moving")
	NetworkManager.request_vehicle_repair(28.0, "body")
	phase = "repair replication"
	while bus.get_telemetry().body_health <= 60:
		await get_tree().physics_frame
	qa.check(bus.get_telemetry().body_health == 88 and _one_wrench(player), "replicated repair 60 -> 88, no extra item")
	phase = "replicated movement"
	while expected_z == 0 or bus.get_telemetry().speed_kmh > 0.1:
		await get_tree().physics_frame
	# Allow the interpolated transform to settle at the authoritative final pose.
	for i: int in 24:
		await get_tree().physics_frame
	var observed := bus.global_position.z - initial_z
	print("CLIENT delta_z=%.3f m expected=%.3f m" % [observed, expected_z])
	if not qa.check(observed < -10 and absf(observed - expected_z) <= 0.35, "displacement within 0.35 m"):
		return false
	phase = "confirmation echoed by host"
	NetworkManager.set_local_ready(false)
	while NetworkManager.lobby_players.get(peer, {}).get("ready", true):
		await get_tree().process_frame
	NetworkManager.disconnect_session()
	qa.check(not NetworkManager.is_multiplayer_active, "client disconnected")
	return true
