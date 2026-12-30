class_name InteractionController
extends RayCast3D

const Run = preload("res://core/game_manager.gd")
const Carry = preload("res://player/carry_controller.gd")
const Pickup = preload("res://items/item_instance.gd")

var focus: Interactable
var teammate: Node3D
var vehicle_target: Node3D
var _primary: String = ""
var _secondary: String = ""
@onready var _actor: CharacterBody3D = $"../.."
@onready var _carry: Carry = $"../../CarryController"
@onready var _game: Run = get_node("/root/GameManager")


func _ready() -> void:
	add_exception(_actor)
	collision_mask = Contracts.LAYER_INTERACTABLE | Contracts.LAYER_VEHICLE | Contracts.LAYER_PLAYER
	target_position = Vector3.FORWARD * 4.2
	enabled = false
	process_mode = Node.PROCESS_MODE_ALWAYS


func update_target(inside: Node3D, active: bool) -> void:
	focus = null
	teammate = null
	vehicle_target = inside
	if not active:
		_prompt("", "")
		return
	force_raycast_update()
	var hit: Node = get_collider() as Node
	if hit != null:
		if hit.is_in_group("players") and hit.has_method("receive_item"):
			teammate = hit as Node3D
		for child: Node in hit.get_children():
			if child is Interactable and (child as Interactable).can_interact(_actor):
				var candidate: Interactable = child as Interactable
				if inside and candidate.get_target_node() == inside and candidate.interact_id not in [&"ignition", &"interior_repair"]:
					continue
				focus = candidate
				break
		var ancestor: Node = hit
		while ancestor != null:
			if ancestor is Node3D and ancestor.has_method("request_enter_seat"):
				vehicle_target = ancestor as Node3D
				break
			ancestor = ancestor.get_parent()
	if teammate and _carry.held_item:
		_prompt("E / ПКМ  Передать • " + _carry.held_item.display_name, "")
	elif focus:
		var secondary: String = focus.get_secondary_prompt(_actor)
		if _can_refill():
			secondary = "ЛКМ  Наполнить канистру"
		elif _carry.held_item and focus.get_parent() is Pickup:
			secondary = "ПКМ  Бросить предмет из рук"
		_prompt(focus.get_prompt(_actor), secondary)
	elif inside:
		_prompt("E / V  Выйти", "C  Сменить место   ·   1–4  Сесть   ·   R  Ремонт")
	elif vehicle_target:
		_prompt("E  Сесть в маршрутку", "ЛКМ  Использовать предмет   ·   R  Ремонт")
	else:
		_prompt("", "")


func _prompt(primary: String, secondary: String) -> void:
	if _primary != primary or _secondary != secondary:
		_primary = primary
		_secondary = secondary
		_game.events.interact_prompt_changed.emit(primary, secondary)


func _can_refill() -> bool:
	return is_instance_valid(focus) and focus.interact_id == &"azs_fuel_pump" \
			and _carry.held_item != null and _carry.held_item.id == Contracts.ITEM_FUEL_CAN


func _fits(slot: StringName) -> bool:
	var item: ItemData = _carry.held_item
	return item != null and item.part_data != null and item.part_data.is_compatible_with_slot(slot)


func _slot() -> StringName:
	if is_instance_valid(focus):
		var id: StringName = focus.interact_id
		if id == &"driver_door" and _fits(Contracts.SLOT_DOOR_LEFT):
			return Contracts.SLOT_DOOR_LEFT
		if id == &"side_door" and _fits(Contracts.SLOT_DOOR_RIGHT):
			return Contracts.SLOT_DOOR_RIGHT
		if id in Contracts.ALL_VEHICLE_SLOTS:
			return id
		if String(id).begins_with("slot_"):
			return StringName(String(id).trim_prefix("slot_"))
	return &""


func handle_menu(event: InputEvent) -> bool:
	if event.is_action_pressed("inventory_toggle"):
		_game.events.inventory_toggle_requested.emit()
	elif event.is_action_pressed("map_toggle"):
		_game.events.map_toggle_requested.emit()
	elif event.is_action_pressed("menu_pause"):
		_game.events.pause_toggle_requested.emit()
	else:
		return false
	return true


func handle_action(event: InputEvent) -> bool:
	if event.is_action_pressed("drop_item"):
		_carry.drop_item()
	elif event.is_action_pressed("repair"):
		_carry.quick_repair(vehicle_target, "engine" if _slot() == Contracts.SLOT_ENGINE else "auto")
	elif event.is_action_pressed("use_primary"):
		if is_instance_valid(teammate) and _carry.held_item:
			_carry.pass_to_player(teammate)
		elif _can_refill():
			var pump: Node = focus.get_target_node()
			if pump and pump.has_method("_get_price_per_liter"):
				_carry.refill_can(int(pump.call("_get_price_per_liter")))
		elif _carry.held_item:
			_carry.use_held_item(vehicle_target, _slot())
		elif is_instance_valid(focus):
			focus.interact(_actor)
	elif event.is_action_pressed("interact") or event.is_action_pressed("use_secondary"):
		var secondary: bool = event.is_action_pressed("use_secondary")
		if is_instance_valid(teammate) and _carry.held_item:
			_carry.pass_to_player(teammate)
		elif secondary and _carry.held_item:
			_carry.throw_item()
		elif is_instance_valid(focus):
			focus.interact(_actor, &"secondary" if secondary else &"primary")
		elif not secondary:
			if bool(_actor.get("in_vehicle")):
				_actor.call("exit_vehicle")
			elif is_instance_valid(vehicle_target):
				_actor.call("enter_vehicle", vehicle_target, -1)
	else:
		return false
	return true
