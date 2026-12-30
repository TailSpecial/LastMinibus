class_name Interactable
extends Node3D
## Base class / component for all interactive 3D targets (items, doors, fuel cap, seats, pumps, passengers).
## Attach as a Node3D / Area3D / StaticBody3D descendant on collision layer LAYER_INTERACTABLE (bit 4).

signal interacted(actor: Node, action: StringName)

@export var interact_id: StringName = &""
@export var prompt_text: String = "Взаимодействовать"
@export var secondary_prompt_text: String = ""
@export var interaction_priority: int = 0
@export var enabled: bool = true
@export var target_node_path: NodePath = NodePath("")


func get_prompt(actor: Node) -> String:
	if not enabled:
		return ""
	var target: Node = get_target_node()
	if target != null and target != self and target.has_method("get_interact_prompt"):
		return str(target.call("get_interact_prompt", actor, interact_id))
	return prompt_text


func get_secondary_prompt(actor: Node) -> String:
	if not enabled:
		return ""
	var target: Node = get_target_node()
	if target != null and target != self and target.has_method("get_secondary_interact_prompt"):
		return str(target.call("get_secondary_interact_prompt", actor, interact_id))
	return secondary_prompt_text


func can_interact(actor: Node) -> bool:
	if not enabled:
		return false
	var target: Node = get_target_node()
	if target != null and target != self and target.has_method("can_interact_with"):
		return bool(target.call("can_interact_with", actor, interact_id))
	return true


func interact(actor: Node, action: StringName = &"primary") -> bool:
	if not can_interact(actor):
		return false
	interacted.emit(actor, action)
	var target: Node = get_target_node()
	if target != null and target != self and target.has_method("on_interact"):
		return bool(target.call("on_interact", actor, interact_id, action))
	return true


func get_target_node() -> Node:
	if target_node_path != NodePath(""):
		return get_node_or_null(target_node_path)
	return get_parent()
