# Замороженные контракты систем (`CONTRACTS.md`)

Все исполнители обязаны строго соблюдать следующие интерфейсы и сигнатуры.

## 1. Общие Autoload-синглтоны

- `EventBus` (`res://core/event_bus.gd`) — глобальные типизированные сигналы.
- `GameSettings` (`res://core/game_settings.gd`) — чувствительность мыши, FOV, громкость, туман, имя игрока.
- `SaveManager` (`res://core/save_manager.gd`) — сохранение/загрузка JSON в `user://last_minibus_save.json`.
- `GameManager` (`res://core/game_manager.gd`) — состояние игры, `world_seed`, `distance_meters`, `rubles`, `active_effects`, `active_vehicle`, `local_player`, `visited_chunk_states`.
- `NetworkManager` (`res://network/network_manager.gd`) — `is_server_authority()`, `get_local_peer_id()`, `host_game()`, `join_game()`, `disconnect_session()`, `set_local_ready()`, `request_start_game()`.

## 2. Физические слои (`Contracts.LAYER_*`)

| Слой | Бит | Имя | Назначение |
|---|---|---|---|
| 1 | 1 | `World` | Дорога, земля, гараж, здания, препятствия |
| 2 | 2 | `Vehicle` | Кузов маршрутки (`RigidBody3D`) |
| 3 | 4 | `Player` | Игроки (`CharacterBody3D`) |
| 4 | 8 | `Interactable` | Предметы, двери, капот, бак, сиденья, пассажиры, колонки |
| 5 | 16 | `VehicleCabin` | Внутренний контур салона |
| 6 | 32 | `Enemy` | Вышка РКН, робот проверки документов |

## 3. Контракт `Minibus` (`res://vehicle/minibus.tscn`, `res://vehicle/minibus.gd`)

Обязательные публичные методы:
- `get_telemetry() -> Dictionary`: ключи `speed_kmh`, `fuel`, `max_fuel`, `body_health`, `max_body_health`, `engine_health`, `max_engine_health`, `engine_temp`, `engine_running`, `headlights_on`, `handbrake`, `battery_installed`, `battery_charge`, `total_mass`, `slots_summary`, `gear`, `gear_label`, `gear_ratio`, `engine_rpm`, `max_rpm`, `throttle_load`, `shifting`, `auto_transmission`, `driver_peer_id`, `occupied_seats`.
- `shift_gear_up() -> int` / `shift_gear_down() -> int` / `toggle_transmission_mode() -> bool` / `get_gear_label() -> String`
- `try_refuel(liters: float) -> float` (возвращает реально залитое кол-во литров).
- `try_start_engine() -> Dictionary` (возвращает `{ "ok": bool, "reason": String }`).
- `stop_engine() -> void`
- `toggle_headlights() -> bool`
- `apply_damage(amount: float, source: String, target_engine: bool = false) -> void`
- `repair_vehicle(amount: float, target: String = "auto", temporary: bool = false) -> float`
- `install_part(slot_id: StringName, part_data: VehiclePartData) -> VehiclePartData` (возвращает снятую старую деталь или `null`).
- `remove_part(slot_id: StringName) -> VehiclePartData`
- `get_installed_part(slot_id: StringName) -> VehiclePartData`
- `get_all_installed_parts() -> Dictionary`
- `request_enter_seat(peer_id: int, seat_index: int = -1) -> int` (возвращает индекс занятого места или `-1`).
- `request_exit_seat(peer_id: int) -> Vector3` (возвращает безопасную мировую точку выхода).
- `get_seat_global_transform(seat_index: int) -> Transform3D`
- `get_cabin_bounds() -> AABB`
- `get_seat_role(seat_index: int) -> Contracts.SeatRole`
- `set_driver_input(throttle: float, brake: float, steer: float, handbrake: bool) -> void`
- `get_network_snapshot() -> Dictionary` / `apply_network_snapshot(snapshot: Dictionary) -> void`
- `serialize_state() -> Dictionary` / `deserialize_state(data: Dictionary) -> void`
- `get_luck_bonus() -> float`
- `has_electronics_shield() -> bool`
- `get_extra_cargo_slots() -> int`

## 4. Контракт `Player` (`res://player/player.tscn`, `res://player/player.gd`)

- Свойства: `peer_id: int`, `health: float`, `max_health: float`, `stamina: float`, `max_stamina: float`, `in_vehicle: bool`, `current_seat_index: int`, `cabin_free_walk: bool`.
- Методы: `setup_player(p_peer_id: int, is_local: bool) -> void`, `get_inventory() -> Node`, `get_carry_controller() -> Node`, `enter_vehicle(vehicle: Node, seat_index: int) -> bool`, `exit_vehicle() -> void`, `switch_seat(target_index: int = -1) -> void`, `toggle_cabin_walk() -> void`, `apply_damage(amount: float, source: String) -> void`, `heal(hp: float, stam: float = 0.0) -> void`, `receive_item(item_data: ItemData) -> bool`, `get_network_snapshot() -> Dictionary`, `apply_network_snapshot(snapshot: Dictionary) -> void`, `serialize_state() -> Dictionary`, `deserialize_state(data: Dictionary) -> void`.

## 5. Контракт `ItemDatabase` (`res://items/item_database.gd`) и `ItemInstance` (`res://items/item_instance.gd`)

- `ItemDatabase.create_item(item_id: StringName) -> ItemData`
- `ItemDatabase.create_part(part_id: StringName) -> VehiclePartData`
- `ItemDatabase.get_all_item_ids() -> Array[StringName]`
- `ItemDatabase.spawn_world_item(parent: Node, item_id: StringName, pos: Vector3, net_id: String = "") -> Node`
- `ItemInstance`: свойства `net_id: String`, `item_data: ItemData`, `owner_peer_id: int`; методы `setup(data: ItemData, p_net_id: String)`, `set_carried(carried: bool, holder_peer_id: int)`.

## 6. Контракт `World` (`res://world/world.tscn`, `res://world/world_generator.gd`)

- Группа узлов: `"world_root"`, `"minibus"`, `"players"`, `"world_items"`, `"rkn_towers"`, `"passengers"`.
- `WorldGenerator` (корень `world.tscn`) экспонирует `minibus: Node`, `chunk_manager: Node`, `event_director: Node`, `players_root: Node`, `items_root: Node`, `get_road_center_x(z_pos: float) -> float`, `spawn_player_for_peer(peer_id: int) -> Node`, `spawn_item_authoritative(item_id: StringName, pos: Vector3, net_id: String = "") -> Node`, `trigger_checkpoint_victory() -> void`.
