# AGENTS.md — Командная оркестрация LastMinibus

## Состав команды

| Роль | Модель / Исполнитель | Зона владения файлами |
|---|---|---|
| **Главный оркестратор** | Gemini Neon xHigh | `project.godot`, `main.tscn`, `main.gd`, `core/contracts.gd`, `docs/*`, `README.md`, `AGENTS.md`, финальная интеграция и ревью |
| **AGENT CORE** | Astra High (`codex / gpt-6.3-astra / high`) | `core/` (кроме `contracts.gd`), `player/`, `items/` |
| **AGENT VEHICLE** | Astra High (`codex / gpt-6.3-astra / high`) | `vehicle/` (кроме `vehicle_part_data.gd` — замороженный контракт) |
| **AGENT NETWORK** | Astra High (`codex / gpt-6.3-astra / high`) | `network/` |
| **AGENT WORLD** | Gemini Helium (`antigravity / gemini-helium / high`) | `world/`, `passengers/` (кроме `passenger_data.gd`), `enemies/`, `events/` (кроме `event_data.gd`) |
| **AGENT CONTENT** | Gemini Helium (`antigravity / gemini-helium / high`) | `ui/`, `content/`, `assets/` |
| **AGENT QA** | Astra High (`codex / gpt-6.3-astra / high`) | `tests/`, аудит сцен/скриптов/сети/производительности |

## Незыблемые правила владения

1. Два агента никогда не редактируют один и тот же файл одновременно.
2. Только Главный оркестратор изменяет:
   - `project.godot`
   - `main.tscn` и `main.gd`
   - список Autoload
   - глобальные настройки `InputMap`
   - замороженные контракты (`core/contracts.gd`, `core/event_bus.gd`, `core/interaction/interactable.gd`, `items/item_data.gd`, `vehicle/components/vehicle_part_data.gd`, `passengers/passenger_data.gd`, `events/event_data.gd`).
3. Все скрипты используют типизированный GDScript и проверяются на Godot `4.8.stable` (`Godot_v4.8-stable_win64_console.exe --headless --path "D:\games godot\LastMinibus" --quit`).
4. **Обязательная проверка всех 3D-моделей на мерцание (Z-fighting / texture shimmer):**
   - Запрещены компланарные перекрывающиеся грани мешей (минимальный зазор >= `0.008 м` для транспорта/предметов и >= `0.03 м` для дорог/зданий/полов).
   - Углы стен и декоративные накладки не должны пересекаться на одной плоскости (используйте стык впритык без нахлёста или утопленный/выступающий профиль).
   - Все процедурные текстуры обязаны иметь mipmaps (`image.generate_mipmaps()`), а материалы с текстурами — `BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC`.
   - `Camera3D.near >= 0.08`, отношение `far / near <= 12000`.
   - Каждая новая или изменённая 3D-модель/локация обязана проходить `res://tests/test_visual_flicker.gd` (входит в `run_tests.bat`) с `0` нарушениями.
5. Задачи отмечаются `DONE` только после проверки фактическими командами/тестами.
