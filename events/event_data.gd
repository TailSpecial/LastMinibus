class_name EventData
extends Resource
## Data-driven satirical event / meme definition loaded from content/memes/events_ru.json (Section 14).
## Frozen shared contract between EVENTS, WORLD, CONTENT, and UI.

@export var id: StringName = &""
@export var title: String = ""
@export_multiline var description: String = ""
@export var category: Contracts.EventCategory = Contracts.EventCategory.COMEDY
@export var weight: float = 1.0
@export var cooldown: float = 60.0
@export var duration: float = 20.0
@export var conditions: Dictionary = {}
@export var effect_id: StringName = &""
@export var counterplay_hint: String = ""
@export var enabled: bool = true
@export var severity: int = 1 # 0=flavor, 1=mild, 2=heavy


static func from_dict(data: Dictionary) -> EventData:
	var ev := EventData.new()
	ev.id = StringName(str(data.get("id", "")))
	ev.title = str(data.get("title", "Неизвестное событие"))
	ev.description = str(data.get("description", ""))
	ev.category = _parse_category(str(data.get("category", "Comedy")))
	ev.weight = float(data.get("weight", 1.0))
	ev.cooldown = float(data.get("cooldown", 60.0))
	ev.duration = float(data.get("duration", 20.0))
	var cond: Variant = data.get("conditions", {})
	ev.conditions = cond if cond is Dictionary else {}
	ev.effect_id = StringName(str(data.get("effect_id", "")))
	ev.counterplay_hint = str(data.get("counterplay_hint", ""))
	ev.enabled = bool(data.get("enabled", true))
	ev.severity = int(data.get("severity", 1))
	return ev


static func _parse_category(cat_name: String) -> Contracts.EventCategory:
	match cat_name.to_lower():
		"comedy":
			return Contracts.EventCategory.COMEDY
		"danger":
			return Contracts.EventCategory.DANGER
		"resource":
			return Contracts.EventCategory.RESOURCE
		"passenger":
			return Contracts.EventCategory.PASSENGER
		"anomaly":
			return Contracts.EventCategory.ANOMALY
		"bureaucracy":
			return Contracts.EventCategory.BUREAUCRACY
		"news":
			return Contracts.EventCategory.NEWS
		_:
			return Contracts.EventCategory.COMEDY
