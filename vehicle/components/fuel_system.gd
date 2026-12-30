class_name FuelSystem
extends Node

@export var max_fuel: float = 70.0
@export var fuel: float = 10.0
@export_range(0, 100) var battery_charge: float = 0.0


func consume(delta: float, throttle_abs: float, speed_kmh: float, fuel_mult: float, engine_running: bool,
		engine_rpm: float = 820.0) -> void:
	if not engine_running or delta <= 0.0 or not is_finite(delta):
		return
	if not is_finite(throttle_abs) or not is_finite(speed_kmh) or not is_finite(fuel_mult) or not is_finite(engine_rpm):
		return
	# Compressed road time. Idle draw, engine load, then travel consumption.
	var rate: float = 0.006 + 0.039 * clampf(throttle_abs, 0.0, 1.0) + absf(speed_kmh) * 0.00029
	rate *= 1.0 + 0.42 * clampf((engine_rpm - 820.0) / 3980.0, 0.0, 1.0)
	fuel = maxf(0.0, fuel - rate * clampf(fuel_mult, 0.0, 8.0) * delta)
	battery_charge = minf(100.0, battery_charge + delta * 0.7)


func refuel(liters: float) -> float:
	if not is_finite(liters) or liters <= 0.0:
		return 0.0
	var added: float = minf(liters, maxf(0.0, max_fuel - fuel))
	fuel += added
	return added


func has_fuel() -> bool:
	return fuel > 0.0


func get_ratio() -> float:
	return clampf(fuel / max_fuel, 0.0, 1.0) if max_fuel > 0.0 else 0.0


func serialize() -> Dictionary:
	return {"fuel": fuel, "max_fuel": max_fuel, "battery_charge": battery_charge}


func deserialize(data: Dictionary) -> void:
	var capacity: float = float(data.get("max_fuel", max_fuel))
	var liters: float = float(data.get("fuel", fuel))
	var charge: float = float(data.get("battery_charge", battery_charge))
	if is_finite(capacity) and is_finite(liters) and is_finite(charge):
		max_fuel = maxf(0.0, capacity)
		fuel = clampf(liters, 0.0, max_fuel)
		battery_charge = clampf(charge, 0.0, 100.0)
