extends Node
## Autoload: EventBus
## Frozen typed global signal hub connecting Core, Vehicle, Player, World, Network, Events, Enemies, Passengers, and UI.

# Game lifecycle
signal game_state_changed(old_state: Contracts.GameState, new_state: Contracts.GameState)
signal distance_updated(distance_meters: float, checkpoint_meters: float)
signal checkpoint_reached(distance_meters: float, checkpoint_name: String)
signal rubles_changed(new_amount: int)
signal session_ended(victory: bool, reason: String)

# Player & interaction
signal local_player_registered(player: Node)
signal player_stats_changed(peer_id: int, health: float, max_health: float, stamina: float, max_stamina: float)
signal input_context_changed(new_context: Contracts.InputContext)
signal interact_prompt_changed(primary_text: String, secondary_text: String)
signal carried_item_changed(peer_id: int, item_id: StringName, display_name: String)
signal inventory_updated(peer_id: int)
signal inventory_toggle_requested()
signal map_toggle_requested()
signal pause_toggle_requested()

# Vehicle
signal vehicle_registered(vehicle: Node)
signal vehicle_telemetry_updated(telemetry: Dictionary)
signal vehicle_part_changed(slot_id: StringName, part_id: StringName)
signal vehicle_damaged(amount: float, source: String)
signal vehicle_repaired(amount: float, target: String)
signal vehicle_seat_changed(peer_id: int, seat_index: int)

# Events, RKN, News, Passengers
signal active_effect_started(effect_id: StringName, title: String, reason: String, duration: float, counterplay_hint: String)
signal active_effect_ended(effect_id: StringName)
signal satirical_event_triggered(event_dict: Dictionary)
signal news_broadcast(headline: String, body: String, source_tag: String)
signal notification_posted(title: String, body: String, severity: String, stamp_text: String)
signal rkn_state_changed(state: Contracts.RknState, scan_progress: float, warning_text: String)
signal passenger_boarded(passenger_id: StringName, display_name: String)
signal passenger_departed(passenger_id: StringName, display_name: String, reason: String)

# Network & Lobby
signal network_lobby_updated(players: Dictionary)
signal network_connection_changed(connected: bool, is_host: bool, message: String)
signal network_game_start_requested(world_seed: int)
signal peer_disconnected_cleanup(peer_id: int)

# Audio SFX cue
signal sfx_requested(sfx_id: StringName, world_pos: Vector3)
