# Трекер задач — LastMinibus (`TASKS.md`)

Статусы: `TODO` | `IN_PROGRESS` | `BLOCKED` | `REVIEW` | `DONE`

## MILESTONE 0 — FOUNDATION
- [DONE] M0.1 Определение версии Godot (`4.8.stable.official.6b1d9928d`) и проверка окружения Orca IDE
- [DONE] M0.2 Структура каталогов `res://` и `project.godot` (InputMap, 6 физических слоёв, Jolt Physics, Autoload)
- [DONE] M0.3 Замороженные контракты (`Contracts`, `EventBus`, `ItemData`, `VehiclePartData`, `PassengerData`, `EventData`, `Interactable`)
- [DONE] M0.4 Документация проекта (`README.md`, `AGENTS.md`, `docs/*`)

## MILESTONE 1 — PLAYABLE GARAGE
- [DONE] M1.1 Полноценная реализация `core/` (`GameManager`, `SaveManager`, `GameSettings`, `InventoryComponent`) — AGENT CORE (`Astra High`)
- [DONE] M1.2 Реестр 20 предметов и деталей (`items/`), 3D процедурные модели предметов — AGENT CORE (`Astra High`) + Главный оркестратор
- [DONE] M1.3 Игрок от первого лица (`player/`): ходьба, бег, прыжок, приседание, выносливость, здоровье, фонарик, перенос/бросок/передача, взаимодействие, посадка/выход/салон — AGENT CORE (`Astra High`)
- [DONE] M1.4 Стартовый гараж (`world/locations/garage_start.gd`) с канистрой, аккумулятором, ключом, изолентой, справкой и воротами — AGENT WORLD (`Gemini Helium`)

## MILESTONE 2 — DRIVE
- [DONE] M2.1 Стилизованная процедурная 3D-маршрутка грязно-жёлтого цвета («ООО Авось Доедем» / «№404 НОРМАЛЬСК») — AGENT VEHICLE (`Astra High`)
- [DONE] M2.2 Подвеска `RigidBody3D + 4×RayCast3D`, двигатель, тормоз, ручник, задний ход, ограничение скорости, антиопрокидывание — AGENT VEHICLE (`Astra High`)
- [DONE] M2.3 Модульная система 14 слотов (`PartSlotManager` + `PartVisualFactory`), топливо (`FuelSystem`: 70 л / старт 10 л), повреждения и ремонт (`DamageSystem`), сиденья и локальная система координат салона (`SeatZone`) — AGENT VEHICLE (`Astra High`)

## MILESTONE 3 — COOP
- [DONE] M3.1 `NetworkManager` (ENet Host/Join/Lobby/Ready/Start/Late-join/Disconnect cleanup) — AGENT NETWORK (`Astra High`)
- [DONE] M3.2 `PlayerSpawner`, `VehicleReplicator`, `PlayerReplicator`, `ItemReplicator`, `NetProtocol` + интеграция клиентских RPC — AGENT NETWORK (`Astra High`) + Главный оркестратор
- [DONE] M3.3 Двухпроцессная проверка Host + Client (синхронизация движения, защита от двойного поднятия, посадка и ремонт пассажиром на ходу, отключение) — AGENT QA (`Astra High`)

## MILESTONE 4 — ROAD TRIP
- [DONE] M4.1 Детерминированный `ChunkManager` (250 м, 6 впереди, 2 позади, защита занятых чанков, persistent state, floating-origin shift + сохранение смещения) + `RoadGenerator` — AGENT WORLD (`Gemini Helium`) + Главный оркестратор
- [DONE] M4.2 3 полноценные точки интереса (АЗС, ПВЗ+остановка, Гаражи+панелька) + КПП «Подъезд к Нормальску» на 5000 м — AGENT WORLD (`Gemini Helium`) + Главный оркестратор
- [DONE] M4.3 Система пассажиров (6 персонажей, посадка/эффекты/разряд АКБ/награды/высадка) — AGENT WORLD (`Gemini Helium`) + Главный оркестратор
- [DONE] M4.4 `EventDirector` + реализации всех 15 сатирических событий + анти-софтлок гуманитарная помощь — AGENT WORLD (`Gemini Helium`) + Главный оркестратор

## MILESTONE 5 — RKN
- [DONE] M5.1 Процедурная 15-метровая шагающая вышка РКН + 7 состояний AI + 6 способностей с предупреждениями и контригрой + робот проверки документов — AGENT WORLD (`Gemini Helium`) + Главный оркестратор

## MILESTONE 6 — POLISH & QA
- [DONE] M6.1 JSON-контент: 15 сатирических событий, 36 новостей радиостанции, диалоги 6 пассажиров, локализация — AGENT CONTENT (`Astra High`)
- [DONE] M6.2 UI: Главное меню с 3D-диорамой, Лобби, HUD, Инвентарь/ведомость 14 слотов, Уведомления с красными штампами, Радио, Карта/Навигатор, Настройки — AGENT CONTENT (`Astra High`)
- [DONE] M6.3 Процедурные материалы, текстуры и 10 синтезируемых WAV-эффектов (`assets/` + `AudioManager`) — AGENT CONTENT (`Astra High`) + Главный оркестратор
- [DONE] M6.4 Финальная интеграция `main.tscn`, `world.tscn`, клиентских RPC и исправление всех 12 QA-регрессий — Главный оркестратор
- [DONE] M6.5 Постоянный пакет автотестов (`tests/`, `run_tests.bat`) — `304 PASS / 0 FAIL` (включая реальный двухпроцессный ENet-тест) — AGENT QA (`Astra High`) + Главный оркестратор
