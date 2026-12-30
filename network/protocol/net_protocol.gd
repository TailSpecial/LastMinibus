class_name NetProtocol
extends RefCounted
## Only the server chooses the sender, seat, inventory and player identity.

const INTERACT_GRACE_M: float = 1.5
const PERIOD: float = 1.0 / Contracts.SNAPSHOT_RATE_HZ
var _limits: Dictionary[int, Dictionary] = {}


## Per-peer token buckets. A burst of delayed packets can arrive on the same tick.
func allow(peer: int, stream: StringName, per_second: float, burst: float) -> bool:
	if peer <= 0:
		return false
	var now: float = Time.get_ticks_usec() * 0.000001
	var buckets: Dictionary = _limits.get_or_add(peer, {})
	var previous: Dictionary = buckets.get(stream, {"time": now, "tokens": burst})
	var tokens: float = minf(burst, previous.tokens + (now - previous.time) * per_second)
	if tokens < 1.0:
		return false
	buckets[stream] = {"time": now, "tokens": tokens - 1.0}
	return true


func forget(peer: int) -> void:
	_limits.erase(peer)


static func is_within_interact_range(actor: Node3D, target_pos: Vector3, allow_cabin_vehicle: Node3D = null) -> bool:
	if not is_instance_valid(actor) or not actor.is_inside_tree() or not target_pos.is_finite() or not actor.global_position.is_finite():
		return false
	if is_instance_valid(allow_cabin_vehicle) and actor.get("current_vehicle") == allow_cabin_vehicle and actor.get("in_vehicle") == true:
		return true
	var max_range: float = Contracts.MAX_INTERACT_DISTANCE_M + (INTERACT_GRACE_M if is_instance_valid(allow_cabin_vehicle) else 0.0)
	return actor.global_position.distance_to(target_pos) <= max_range


static func axis(value: float, minimum: float = 0.0) -> float:
	return clampf(value, minimum, 1.0) if is_finite(value) else 0.0


static func valid_vector(value: Variant) -> bool:
	return value is Vector3 and value.is_finite() and value.length_squared() < 4.0e12


static func valid_vehicle(state: Dictionary) -> bool:
	var rot: Variant = state.get("rot")
	if not rot is Quaternion or not rot.is_finite() or not is_equal_approx(rot.length_squared(), 1.0):
		return false
	for value: Variant in state.values():
		if value is float and not is_finite(value):
			return false
	return valid_vector(state.get("pos")) and valid_vector(state.get("vel"))


## Construct a fresh allowlist so unknown fields can never reach apply_network_snapshot.
static func motion(state: Dictionary) -> Dictionary:
	if not valid_vector(state.get("pos")) or not valid_vector(state.get("cabin_local_pos")):
		return {}
	for key: String in ["yaw", "pitch", "height", "stamina"]:
		var value: Variant = state.get(key)
		if not (value is float or value is int) or not is_finite(float(value)):
			return {}
	return {"pos": state.pos, "cabin_local_pos": state.cabin_local_pos,
		"yaw": clampf(state.yaw, -PI, PI), "pitch": clampf(state.pitch, -PI / 2.0, PI / 2.0),
		"height": clampf(state.height, 1.14, 1.8), "stamina": clampf(state.stamina, 0.0, 100.0),
		"flashlight": state.get("flashlight") is bool and state.flashlight}


static func matches_item(item: ItemData, requested: Dictionary) -> bool:
	var id: Variant = requested.get("id")
	return item != null and (id is String or id is StringName) and String(item.id) == String(id)
