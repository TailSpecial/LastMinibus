class_name EventDirector
extends Node
## Server-authoritative satirical EventDirector.
## Loads events from res://content/memes/events_ru.json (with inline fallback table)
## and radio news from res://content/news/news_ru.json.
## Prevents back-to-back repeats, heavy punishment stacking, and includes anti-softlock aid.

const EffectsScript = preload("res://events/implementations/event_effects.gd")

const EVENTS_JSON_PATH: String = "res://content/memes/events_ru.json"
const NEWS_JSON_PATH: String = "res://content/news/news_ru.json"

@export var min_event_interval_sec: float = 34.0
@export var max_event_interval_sec: float = 56.0
@export var heavy_grace_period_sec: float = 75.0
@export var news_interval_sec: float = 28.0

var world_generator: Node = null
var _events: Array[EventData] = []
var _news: Array[Dictionary] = []
var _event_cooldowns: Dictionary = {} # event_id: StringName -> remaining sec
var _last_event_id: StringName = &""
var _next_event_timer: float = 22.0
var _heavy_grace_timer: float = 0.0
var _news_timer: float = 12.0
var _emergency_aid_cooldown: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	load_content()


func setup(p_world_generator: Node, p_seed: int) -> void:
	world_generator = p_world_generator
	_rng.seed = int(p_seed) ^ 0x51A7BEEF
	_event_cooldowns.clear()
	_last_event_id = &""
	_next_event_timer = 26.0
	_heavy_grace_timer = 15.0
	_news_timer = 10.0
	_emergency_aid_cooldown = 0.0


func load_content() -> void:
	_events = _load_events_from_json_or_fallback()
	_news = _load_news_from_json_or_fallback()


func get_loaded_events() -> Array[EventData]:
	return _events.duplicate()


func trigger_event_by_id(event_id: StringName) -> bool:
	for ev: EventData in _events:
		if ev.id == event_id:
			_fire_event(ev)
			return true
	return false


func _process(delta: float) -> void:
	if GameManager.current_state != Contracts.GameState.PLAYING:
		return
	if not NetworkManager.is_server_authority():
		return

	# Tick cooldowns
	var expired_keys: Array[StringName] = []
	for k: Variant in _event_cooldowns.keys():
		var eid: StringName = k as StringName
		var rem: float = float(_event_cooldowns[eid]) - delta
		if rem <= 0.0:
			expired_keys.append(eid)
		else:
			_event_cooldowns[eid] = rem
	for eid: StringName in expired_keys:
		_event_cooldowns.erase(eid)

	_heavy_grace_timer = maxf(0.0, _heavy_grace_timer - delta)
	_emergency_aid_cooldown = maxf(0.0, _emergency_aid_cooldown - delta)

	# Periodic satirical radio news
	_news_timer -= delta
	if _news_timer <= 0.0:
		_news_timer = news_interval_sec + _rng.randf_range(-5.0, 8.0)
		_broadcast_random_news()

	# Don't trigger random road events while crew is still inside the starting garage
	if GameManager.distance_meters < 45.0:
		return

	# Anti-softlock safeguard check
	if _emergency_aid_cooldown <= 0.0 and _needs_emergency_aid():
		_emergency_aid_cooldown = 110.0
		EffectsScript.spawn_emergency_aid(world_generator)
		_next_event_timer = maxf(_next_event_timer, 25.0)
		return

	_next_event_timer -= delta
	if _next_event_timer <= 0.0:
		var luck_bonus: float = 0.0
		if is_instance_valid(GameManager.active_vehicle) and GameManager.active_vehicle.has_method("get_luck_bonus"):
			luck_bonus = float(GameManager.active_vehicle.call("get_luck_bonus"))
		var picked: EventData = _pick_weighted_event(luck_bonus)
		if picked != null:
			_fire_event(picked)
		_next_event_timer = _rng.randf_range(min_event_interval_sec, max_event_interval_sec)


func _needs_emergency_aid() -> bool:
	if not is_instance_valid(GameManager.active_vehicle) or not GameManager.active_vehicle.has_method("get_telemetry"):
		return false
	var tel: Dictionary = GameManager.active_vehicle.call("get_telemetry")
	var fuel: float = float(tel.get("fuel", 10.0))
	var body_hp: float = float(tel.get("body_health", 100.0))
	var max_body: float = maxf(1.0, float(tel.get("max_body_health", 100.0)))
	var eng_hp: float = float(tel.get("engine_health", 100.0))
	var max_eng: float = maxf(1.0, float(tel.get("max_engine_health", 100.0)))
	return fuel < 4.0 or (body_hp / max_body) < 0.15 or (eng_hp / max_eng) < 0.15


func _pick_weighted_event(luck_bonus: float) -> EventData:
	var candidates: Array[EventData] = []
	var weights: Array[float] = []
	var total_w: float = 0.0
	var dist: float = GameManager.distance_meters
	var players_count: int = maxi(1, get_tree().get_nodes_in_group("players").size())
	var heavy_active: bool = _heavy_grace_timer > 0.0

	for ev: EventData in _events:
		if not ev.enabled:
			continue
		if ev.id == _last_event_id:
			continue
		if _event_cooldowns.has(ev.id):
			continue
		if ev.severity >= 2 and heavy_active:
			continue

		var min_d: float = float(ev.conditions.get("min_distance", 0.0))
		if dist < min_d:
			continue
		var min_p: int = int(ev.conditions.get("min_players", 1))
		if players_count < min_p:
			continue

		var w: float = maxf(0.1, ev.weight)
		# Dashboard icon luck bonus slightly boosts helpful resource/comedy events and reduces heavy events
		if ev.category == Contracts.EventCategory.RESOURCE:
			w *= (1.0 + luck_bonus * 0.45)
		elif ev.severity >= 2:
			w *= maxf(0.35, 1.0 - luck_bonus * 0.25)

		candidates.append(ev)
		weights.append(w)
		total_w += w

	if candidates.is_empty():
		return null
	var roll: float = _rng.randf() * total_w
	var acc: float = 0.0
	for i: int in range(candidates.size()):
		acc += weights[i]
		if roll <= acc:
			return candidates[i]
	return candidates[0]


func _fire_event(ev: EventData) -> void:
	_last_event_id = ev.id
	_event_cooldowns[ev.id] = maxf(30.0, ev.cooldown)
	if ev.severity >= 2:
		_heavy_grace_timer = heavy_grace_period_sec
	EffectsScript.apply_event_effect(ev, world_generator, _rng)
	EventBus.satirical_event_triggered.emit({
		"id": String(ev.id),
		"title": ev.title,
		"description": ev.description,
		"effect_id": String(ev.effect_id),
		"duration": ev.duration,
		"severity": ev.severity,
	})


func _broadcast_random_news() -> void:
	if _news.is_empty():
		return
	var entry: Dictionary = _news[_rng.randi() % _news.size()]
	EventBus.news_broadcast.emit(
		str(entry.get("headline", "Радио «Авось FM»")),
		str(entry.get("body", "На трассе без перемен: ямы на месте.")),
		str(entry.get("source_tag", "РАДИО 2034"))
	)


func _load_events_from_json_or_fallback() -> Array[EventData]:
	var parsed: Array[EventData] = []
	if FileAccess.file_exists(EVENTS_JSON_PATH):
		var raw: String = FileAccess.get_file_as_string(EVENTS_JSON_PATH)
		var json_val: Variant = JSON.parse_string(raw)
		var items: Array = []
		if json_val is Array:
			items = json_val as Array
		elif json_val is Dictionary:
			var d: Dictionary = json_val as Dictionary
			if d.has("events") and d["events"] is Array:
				items = d["events"] as Array
		for entry: Variant in items:
			if entry is Dictionary:
				parsed.append(EventData.from_dict(entry as Dictionary))
	if not parsed.is_empty():
		return parsed
	return _build_fallback_events()


func _load_news_from_json_or_fallback() -> Array[Dictionary]:
	var parsed: Array[Dictionary] = []
	if FileAccess.file_exists(NEWS_JSON_PATH):
		var raw: String = FileAccess.get_file_as_string(NEWS_JSON_PATH)
		var json_val: Variant = JSON.parse_string(raw)
		var items: Array = []
		if json_val is Array:
			items = json_val as Array
		elif json_val is Dictionary:
			var d: Dictionary = json_val as Dictionary
			if d.has("news") and d["news"] is Array:
				items = d["news"] as Array
		for entry: Variant in items:
			if entry is Dictionary:
				parsed.append(entry as Dictionary)
	if not parsed.is_empty():
		return parsed
	return [
		{"headline": "НОРМАЛЬСК ЖДЁТ", "body": "КПП на 5-м километре работает в тестовом режиме до особого распоряжения.", "source_tag": "АВОСЬ FM"},
		{"headline": "ПРОГНОЗ ПОГОДЫ", "body": "Местами морось, местами пепел, повсеместно лёгкий бюрократический туман.", "source_tag": "ГИДРОМЕТ-2034"},
		{"headline": "АВТОПРОМ", "body": "Синяя изолента официально признана стратегическим конструкционным материалом.", "source_tag": "ВЕСТИ ТРАССЫ"},
		{"headline": "ЦЕНЫ НА АЗС", "body": "Динамическое ценообразование успешно отреагировало на ваш пустой бак.", "source_tag": "ТОПЛИВО-ИНФО"},
	]


func _build_fallback_events() -> Array[EventData]:
	var table: Array[Dictionary] = [
		{"id": "SPEED_THROTTLING", "title": "ЗАМЕДЛЕНИЕ СКОРОСТИ", "description": "Федеральная сеть ограничила скорость маршрутки для вашего комфорта.", "category": "Danger", "weight": 0.9, "cooldown": 90.0, "duration": 18.0, "effect_id": "SPEED_THROTTLING", "counterplay_hint": "Используйте талон РКН или переждите таймер.", "severity": 2, "conditions": {"min_distance": 200}},
		{"id": "WHITE_LIST", "title": "БЕЛЫЙ СПИСОК МАРШРУТОВ", "description": "Разрешено движение только в сторону Нормальска. Повороты временно не рекомендованы.", "category": "Bureaucracy", "weight": 0.9, "cooldown": 85.0, "duration": 18.0, "effect_id": "WHITE_LIST", "counterplay_hint": "Держитесь трассы и приготовьте справку о колёсах.", "severity": 1, "conditions": {"min_distance": 150}},
		{"id": "MAX_INTEGRATION", "title": "ИНТЕГРАЦИЯ С MAX", "description": "Приборная панель предлагает срочно войти через единый суперприложение-портал.", "category": "Comedy", "weight": 1.3, "cooldown": 75.0, "duration": 14.0, "effect_id": "MAX_INTEGRATION", "counterplay_hint": "Просто игнорируйте и жмите на газ.", "severity": 0, "conditions": {"min_distance": 80}},
		{"id": "GOSUSLUGI_DOWN", "title": "ГОСУСЛУГИ ПРИЛЕГЛИ", "description": "Сервис проверки маршрутных листов ушёл на внеплановую перезагрузку.", "category": "Bureaucracy", "weight": 1.2, "cooldown": 80.0, "duration": 16.0, "effect_id": "GOSUSLUGI_DOWN", "counterplay_hint": "Едьте пока никто не проверяет.", "severity": 0, "conditions": {"min_distance": 80}},
		{"id": "UTIL_FEE", "title": "УТИЛЬСБОР 2034", "description": "Автоматическое списание символического сбора за возраст кузова.", "category": "Bureaucracy", "weight": 0.85, "cooldown": 110.0, "duration": 8.0, "effect_id": "UTIL_FEE", "counterplay_hint": "Подвозите пассажиров, чтобы восполнять кассу.", "severity": 1, "conditions": {"min_distance": 250}},
		{"id": "DYNAMIC_FUEL_PRICE", "title": "ДИНАМИЧЕСКИЕ ЦЕНЫ НА АЗС", "description": "Из-за повышенного спроса на 1 маршрутку цена литра временно выросла.", "category": "Comedy", "weight": 1.0, "cooldown": 95.0, "duration": 26.0, "effect_id": "DYNAMIC_FUEL_PRICE", "counterplay_hint": "Ищите бесплатные канистры или дождитесь конца акции.", "severity": 1, "conditions": {"min_distance": 150}},
		{"id": "FRAUD_CALL", "title": "ЗВОНОК ИЗ СБ БАНКА", "description": "Неизвестные просят продиктовать три цифры с аккумулятора.", "category": "Comedy", "weight": 1.4, "cooldown": 70.0, "duration": 12.0, "effect_id": "FRAUD_CALL", "counterplay_hint": "Не давайте никому свой аккумулятор!", "severity": 0, "conditions": {"min_distance": 60}},
		{"id": "IMPORT_SUBSTITUTION", "title": "ИМПОРТОЗАМЕЩЕНИЕ", "description": "Один из болтов заменился на березовый чопик. Незначительный износ кузова.", "category": "Danger", "weight": 0.85, "cooldown": 100.0, "duration": 12.0, "effect_id": "IMPORT_SUBSTITUTION", "counterplay_hint": "Чинитесь гаечным ключом или синей изолентой.", "severity": 1, "conditions": {"min_distance": 250}},
		{"id": "TOLL_ROAD", "title": "ПЛАТНАЯ ДОРОГА", "description": "Впереди внезапный шлагбаум. Проезд 50 ₽ или аккуратный объезд.", "category": "Bureaucracy", "weight": 0.8, "cooldown": 120.0, "duration": 25.0, "effect_id": "TOLL_ROAD", "counterplay_hint": "Подойдите к терминалу [E] или объедьте по обочине.", "severity": 1, "conditions": {"min_distance": 300}},
		{"id": "TECH_WORKS", "title": "ТЕХНИЧЕСКИЕ РАБОТЫ", "description": "Кратковременное отключение освещения для оптимизации темноты.", "category": "Anomaly", "weight": 1.0, "cooldown": 90.0, "duration": 14.0, "effect_id": "TECH_WORKS", "counterplay_hint": "Включите фары повторно клавишей [L].", "severity": 1, "conditions": {"min_distance": 150}},
		{"id": "RECOMMENDATION_SWAMP", "title": "БОЛОТО РЕКОМЕНДАЦИЙ", "description": "Трассу заволокло густым туманом непрошеных советов.", "category": "Anomaly", "weight": 1.1, "cooldown": 85.0, "duration": 22.0, "effect_id": "RECOMMENDATION_SWAMP", "counterplay_hint": "Сбавьте скорость и держитесь центральных полос.", "severity": 1, "conditions": {"min_distance": 180}},
		{"id": "SEAT_HEATING_SUB", "title": "ПОДПИСКА НА ПОДОГРЕВ", "description": "Продление комфортной температуры водительского сиденья.", "category": "Comedy", "weight": 1.1, "cooldown": 95.0, "duration": 15.0, "effect_id": "SEAT_HEATING_SUB", "counterplay_hint": "Накиньте советский ковёр на крышу для морального тепла.", "severity": 0, "conditions": {"min_distance": 150}},
		{"id": "PVZ_GLITCH", "title": "СБОЙ ПВЗ НА ТРАССЕ", "description": "Перед вами на асфальт выпало несколько бесхозных посылок!", "category": "Resource", "weight": 1.35, "cooldown": 80.0, "duration": 20.0, "effect_id": "PVZ_GLITCH", "counterplay_hint": "Остановитесь и заберите лут!", "severity": 0, "conditions": {"min_distance": 120}},
		{"id": "INDEXATION", "title": "ИНДЕКСАЦИЯ ТАРИФА", "description": "Касса маршрутки неожиданно пополнилась за счёт надбавки.", "category": "Resource", "weight": 1.25, "cooldown": 90.0, "duration": 12.0, "effect_id": "INDEXATION", "counterplay_hint": "Потратьте рубли на следующей АЗС.", "severity": 0, "conditions": {"min_distance": 100}},
		{"id": "DOCUMENT_CHECK", "title": "ПРОВЕРКА ДОКУМЕНТОВ", "description": "Робот-проверяющий требует справку о наличии колёс!", "category": "Danger", "weight": 0.9, "cooldown": 110.0, "duration": 30.0, "effect_id": "DOCUMENT_CHECK", "counterplay_hint": "Предъявите справку [E], оплатите штраф 100 ₽ или оторвитесь.", "severity": 2, "conditions": {"min_distance": 260}},
	]
	var out: Array[EventData] = []
	for d: Dictionary in table:
		out.append(EventData.from_dict(d))
	return out
