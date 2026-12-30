# Архитектура проекта — LastMinibus

## Принципы

- **Композиция вместо монолитов:** маршрутка, игрок, мир и события разделены на узкоспециализированные компоненты.
- **Единый путь авторитетности:** `NetworkManager.is_server_authority()` возвращает `true` как в одиночной игре, так и у хоста. Все изменения состояния (топливо, слоты, урон, предметы, события, пассажиры, РКН) проходят через серверный/авторитетный путь.
- **Слой контрактов:** `core/contracts.gd`, `core/event_bus.gd` и `Resource`-классы (`ItemData`, `VehiclePartData`, `PassengerData`, `EventData`, `Interactable`) не зависят от сцен и исключают циклические зависимости.
- **Ориентация мира:** трасса уходит вдоль оси `-Z` (вперёд в Godot 3D). Пройденная дистанция = `max(0.0, -minibus.global_position.z)` с учётом возможного смещения начала координат (`world_origin_offset_z`).

## Подсистемы

1. **Core (`core/`):** `EventBus`, `GameManager`, `SaveManager`, `GameSettings`, `Contracts`, `Interactable`, `InventoryComponent`.
2. **Items (`items/`):** `ItemData`, `ItemInstance` (физический 3D-предмет с уникальным `net_id`), `ItemDatabase` (реестр 19 предметов и деталей), `ItemMeshFactory` (процедурные low-poly модели).
3. **Player (`player/`):** `CharacterBody3D` с камерой от первого лица, выносливостью/здоровьем, контроллером взаимодействия и переноса/броска/передачи предметов, контекстами ввода (`ON_FOOT`, `DRIVING`, `PASSENGER_SEAT`, `CABIN_WALK`, `UI`).
4. **Vehicle (`vehicle/`):** `RigidBody3D` (2200 кг) + 4×`RayCast3D` подвески (`RaycastWheel`), `VehicleController`, `PartSlotManager` (14 слотов), `FuelSystem`, `DamageSystem`, `SeatZone` (локальная система координат салона без столкновений с корпусом), `PartVisualFactory`.
5. **World (`world/`):** детерминированный `WorldGenerator` + `ChunkManager` (чанки по 250 м, 6 впереди / 2 позади, защита занятых чанков, сохранение изменений, поддержка переноса начала координат), `RoadGenerator` (непрерывная кривая дороги, ямы, шлагбаум), стартовый гараж, 3 полные локации (АЗС, ПВЗ+остановка, Гаражи+панелька), КПП на 5000 м, погода и освещение.
6. **Entities (`passengers/`, `enemies/`, `events/`):** 6 типов пассажиров, 15-метровая вышка РКН (7 состояний AI, 6 способностей), робот-доставщик проверки документов, `EventDirector` + 15 сатирических эффектов.
7. **Network (`network/`):** `NetworkManager`, `PlayerSpawner`, `VehicleReplicator`, `PlayerReplicator`, `ItemReplicator`, `NetProtocol`.
8. **UI & Content (`ui/`, `content/`, `assets/`):** советская бумажно-билетная тема, 3D-диорама главного меню, лобби, HUD, инвентарь/слоты, уведомления с красными штампами, радиолента, настройки, процедурные текстуры, материалы и WAV-эффекты.
