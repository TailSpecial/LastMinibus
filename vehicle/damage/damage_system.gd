class_name DamageSystem
extends Node

@export var max_body_health: float = 100.0
@export var body_health: float = 100.0
@export var max_engine_health: float = 100.0
@export var engine_health: float = 100.0
@export var engine_temp: float = 55.0

var armor_bonus: float = 0.0
var temporary_repair_bonus: float = 0.0
var temporary_engine_bonus: float = 0.0


func apply_damage(amount: float, source: String, target_engine: bool = false) -> void:
	if amount <= 0.0 or not is_finite(amount):
		return
	if target_engine:
		amount = minf(amount, engine_health)
		engine_health -= amount
		temporary_engine_bonus = maxf(0.0, temporary_engine_bonus - amount)
	else:
		amount = minf(amount * (1.0 - clampf(armor_bonus, 0.0, 0.85)), body_health)
		body_health -= amount
		temporary_repair_bonus = maxf(0.0, temporary_repair_bonus - amount)
	if amount > 0.0 and is_inside_tree():
		get_node("/root/EventBus").emit_signal(&"vehicle_damaged", amount, source)


func repair(amount: float, target: String = "auto", temporary: bool = false) -> float:
	if amount <= 0.0 or not is_finite(amount):
		return 0.0
	if target == "auto":
		target = "engine" if engine_health < body_health else "body"
	var restored: float = 0.0
	if target == "engine":
		restored = clampf(max_engine_health - engine_health, 0.0, amount)
		engine_health += restored
		if temporary:
			temporary_engine_bonus += restored
	elif target == "body":
		restored = clampf(max_body_health - body_health, 0.0, amount)
		body_health += restored
		if temporary:
			temporary_repair_bonus += restored
	if restored > 0.0 and is_inside_tree():
		get_node("/root/EventBus").emit_signal(&"vehicle_repaired", restored, target)
	return restored


func update_temperature(delta: float, engine_running: bool, throttle_abs: float, cooling_mult: float) -> void:
	if delta <= 0.0 or not is_finite(delta) or not is_finite(throttle_abs) or not is_finite(cooling_mult):
		return
	var body_decay: float = minf(temporary_repair_bonus, delta * 0.12)
	var engine_decay: float = minf(temporary_engine_bonus, delta * 0.12)
	temporary_repair_bonus -= body_decay
	temporary_engine_bonus -= engine_decay
	body_health = maxf(0.0, body_health - body_decay)
	engine_health = maxf(0.0, engine_health - engine_decay)
	var load_factor: float = clampf(throttle_abs, 0.0, 1.0)
	var target: float = 35.0
	if engine_running:
		target = 70.0 + 43.0 * load_factor + 55.0 * (1.0 - clampf(cooling_mult, 0.0, 1.5))
	engine_temp = lerpf(engine_temp, target, 1.0 - exp(-0.027 * delta))
	if engine_running and engine_temp > 105.0:
		engine_health = maxf(0.0, engine_health - delta * (engine_temp - 105.0) * 0.055)
		temporary_engine_bonus = minf(engine_health, temporary_engine_bonus)


func serialize() -> Dictionary:
	return {"body_health": body_health, "engine_health": engine_health, "engine_temp": engine_temp,
		"temporary_repair_bonus": temporary_repair_bonus, "temporary_engine_bonus": temporary_engine_bonus}


func deserialize(data: Dictionary) -> void:
	for key: String in serialize():
		var value: float = float(data.get(key, get(key)))
		if is_finite(value):
			set(key, value)
	body_health = clampf(body_health, 0.0, max_body_health)
	engine_health = clampf(engine_health, 0.0, max_engine_health)
	engine_temp = clampf(engine_temp, -50.0, 200.0)
	temporary_repair_bonus = clampf(temporary_repair_bonus, 0.0, body_health)
	temporary_engine_bonus = clampf(temporary_engine_bonus, 0.0, engine_health)
