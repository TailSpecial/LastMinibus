extends Control

const UI = preload("res://ui/theme_factory.gd")

@onready var _events: Node = get_node("/root/EventBus")
@onready var _game: Node = get_node("/root/GameManager")
@onready var _network: Node = get_node("/root/NetworkManager")

var _inventory: Node
var _carry: Node
var _items: VBoxContainer
var _capacity: Label
var _hand: Label
var _hint: Label
var _slot: StringName = Contracts.SLOT_ENGINE
var _mounts: Dictionary[StringName, Button] = {}
var _use: Button
var _drop: Button
var _store: Button
var _fit: Button
var _remove: Button
var _near: bool
var _dirty: bool = true
var _last_hand: ItemData


func _ready() -> void:
	hide()
	UI.shade(self)
	var frame: HBoxContainer = UI.row(self, 22)
	UI.place(frame, Vector2(0.5, 0.5), 1570, 0, 0)
	var left: VBoxContainer = UI.paper(frame, 34, 12)
	left.get_parent().custom_minimum_size.x = 592
	var right: VBoxContainer = UI.paper(frame, 34, 8)
	right.get_parent().size_flags_horizontal = SIZE_EXPAND_FILL
	UI.label(left, "Инвентарь", 44, UI.INK, "display")
	_capacity = UI.label(left, "", 22, UI.BLUE, "mono")
	UI.ticket_line(left)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.custom_minimum_size.y = 355
	left.add_child(scroll)
	_items = UI.column(scroll, 4)
	_items.size_flags_horizontal = SIZE_EXPAND_FILL
	UI.ticket_line(left)
	_hand = UI.label(left, "", 24, UI.BLUE, "bold", true)
	var tools: HBoxContainer = UI.row(left)
	_use = UI.button(tools, "Использовать", _activate.bind(&"use_held_item"), true, 21)
	_store = UI.button(tools, "Убрать", _activate.bind(&"store_in_inventory"), false, 21)
	_drop = UI.button(tools, "Выбросить", _activate.bind(&"drop_item"), false, 21)
	_hint = UI.label(left, "", 21, UI.RED, "bold", true)
	_hint.custom_minimum_size.y = 62
	UI.button(left, "Закрыть   [Tab]", _close)
	UI.label(right, "Ведомость деталей", 42, UI.INK, "display")
	UI.label(right, "УЗЕЛ   /   ДЕТАЛЬ                                  СОСТОЯНИЕ     МАССА", 19, UI.BLUE, "mono")
	UI.ticket_line(right)
	var rows: VBoxContainer = UI.column(right, 3)
	for id: StringName in Contracts.ALL_VEHICLE_SLOTS:
		var b: Button = UI.button(rows, "", _select.bind(id), false, 21)
		b.custom_minimum_size.y = 42
		b.add_theme_stylebox_override("normal", UI.style(Color("f9ebce77"), UI.MUTED, 1, 4))
		b.add_theme_stylebox_override("hover", UI.style(UI.YELLOW, UI.INK, 1, 4))
		b.add_theme_stylebox_override("pressed", UI.style(UI.YELLOW, UI.BLUE, 2, 4))
		b.toggle_mode = true
		var line: HBoxContainer = UI.row(b)
		UI.full(line)
		line.offset_left = 12
		line.offset_right = -12
		line.mouse_filter = MOUSE_FILTER_IGNORE
		UI.label(line, Contracts.get_slot_display_name(id), 20, UI.INK, "bold").custom_minimum_size.x = 198
		var desc: Label = UI.label(line, "", 21)
		desc.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		desc.size_flags_horizontal = SIZE_EXPAND_FILL
		UI.label(line, "", 21, UI.BLUE, "mono").custom_minimum_size.x = 80
		UI.label(line, "", 21, UI.INK, "mono").custom_minimum_size.x = 112
		_mounts[id] = b
	UI.ticket_line(right)
	var actions: HBoxContainer = UI.row(right)
	_fit = UI.button(actions, "Установить выбранную деталь", _install, true, 23)
	_remove = UI.button(actions, "Снять деталь", _uninstall, false, 23)
	_events.inventory_toggle_requested.connect(_toggle)
	_events.map_toggle_requested.connect(hide)
	_events.pause_toggle_requested.connect(hide)
	_events.vehicle_part_changed.connect(func(_id: StringName, _part_id: StringName) -> void: _dirty = true)
	_events.inventory_updated.connect(func(_peer: int) -> void: _dirty = true)
	_events.carried_item_changed.connect(func(_peer: int, _id: StringName, _title: String) -> void: _dirty = true)
	_events.game_state_changed.connect(func(_old: int, state: int) -> void:
		if state != Contracts.GameState.PLAYING:
			hide()
	)


func _input(event: InputEvent) -> void:
	# Intercept Tab before the focused button uses it for focus traversal.
	if visible and event.is_action_pressed("inventory_toggle"):
		get_viewport().set_input_as_handled()
		_close()


func _toggle() -> void:
	if visible:
		_close()
		return
	var actor: Node = _game.local_player
	if _game.current_state != Contracts.GameState.PLAYING or not is_instance_valid(actor):
		return
	if not actor.has_method("get_inventory") or not actor.has_method("get_carry_controller"):
		return
	_inventory = actor.call("get_inventory")
	_carry = actor.call("get_carry_controller")
	if not is_instance_valid(_inventory) or not is_instance_valid(_carry):
		return
	show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_hint.text = ""
	_last_hand = null
	_refresh()


func _close() -> void:
	hide()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(_delta: float) -> void:
	if not visible:
		return
	if not is_instance_valid(_carry) or not is_instance_valid(_inventory):
		_close()
	elif _dirty or _near != UI.near_bus(_game):
		_refresh()


func _held() -> ItemData:
	return _carry.call("get_held_item") if _carry.has_method("get_held_item") else null


func _refresh() -> void:
	_dirty = false
	_near = UI.near_bus(_game)
	for old: Node in _items.get_children():
		old.queue_free()
	var items: Array = _inventory.call("get_all_items") if _inventory.has_method("get_all_items") else []
	var count: int = _inventory.get("max_slots")
	var total_mass: float = float(_inventory.call("get_total_mass")) if _inventory.has_method("get_total_mass") else 0.0
	_capacity.text = "%d / %d мест  •  %.1f кг  •  Нажмите, чтобы взять" % [items.size(), count, total_mass]
	for index: int in maxi(items.size(), count):
		var item: ItemData = items[index] if index < items.size() else null
		var name_text: String = "%02d    %s" % [index + 1, item.display_name if item else "—"]
		var b: Button = UI.button(_items, name_text, _equip.bind(index), false, 22)
		b.custom_minimum_size.y = 48
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.disabled = item == null
		if item:
			b.tooltip_text = "%s  /  %.1f кг" % [item.description, item.mass]
	var held: ItemData = _held()
	_hand.text = "В руках   /   " + (held.display_name if held else "ничего")
	if held and held.id == Contracts.ITEM_FUEL_CAN:
		_hand.text += "   %.1f л" % held.fuel_amount
	_store.disabled = not held
	_drop.disabled = not held
	_use.disabled = not held or held.part_data != null
	if held and held != _last_hand and held.part_data:
		for id: StringName in held.part_data.compatible_slots:
			_slot = id
			if not _part(id):
				break
	_last_hand = held
	for id: StringName in _mounts:
		var part: VehiclePartData = _part(id)
		var line: Node = _mounts[id].get_child(0)
		line.get_child(1).text = part.display_name if part else "—"
		var ratio: float = part.get_durability_ratio() if part else 1.0
		var dur_lbl: Label = line.get_child(2) as Label
		dur_lbl.text = "%d%%" % roundi(ratio * 100) if part else ""
		var dur_col: Color = UI.RED if ratio <= 0.0 else (Color("c47514") if ratio < 0.5 else UI.BLUE)
		dur_lbl.add_theme_color_override("font_color", dur_col)
		line.get_child(3).text = "%.1f кг" % part.mass if part else ""
		_mounts[id].tooltip_text = part.description if part else "Свободно"
	_select(_slot)


func _part(id: StringName) -> VehiclePartData:
	var bus: Node = _game.active_vehicle
	if is_instance_valid(bus) and bus.has_method("get_installed_part"):
		return bus.call("get_installed_part", id)
	return null


func _select(id: StringName) -> void:
	_slot = id
	for key: StringName in _mounts:
		_mounts[key].set_pressed_no_signal(key == id)
	var item: ItemData = _held()
	_fit.disabled = not (_near and item and item.part_data and item.part_data.is_compatible_with_slot(id))
	_remove.disabled = not _near or _part(id) == null
	_hint.text = "Подойдите к маршрутке для ремонта." if not _near else "Для установки возьмите деталь в руки и выберите узел."


func _equip(index: int) -> void:
	if _carry.has_method("equip_from_inventory") and not _carry.call("equip_from_inventory", index):
		_hint.text = "Не удалось взять предмет."


func _activate(action: StringName) -> void:
	if not _carry.has_method(action):
		return
	var item: ItemData = _held()
	var ok: bool
	if action == &"use_held_item":
		if item and item.part_data:
			return
		ok = _carry.call(action, _game.active_vehicle if UI.near_bus(_game) else null)
		if ok and item and item.id in [Contracts.ITEM_FUEL_CAN, Contracts.ITEM_BLUE_DUCT_TAPE, Contracts.ITEM_REPAIR_WRENCH]:
			var cue: StringName = {Contracts.ITEM_FUEL_CAN: &"refuel", Contracts.ITEM_BLUE_DUCT_TAPE: &"tape", Contracts.ITEM_REPAIR_WRENCH: &"wrench"}[item.id]
			_events.sfx_requested.emit(cue, Vector3.ZERO)
	else:
		ok = _carry.call(action)
	_hint.text = "" if ok else "Сейчас это действие недоступно."
	_dirty = _dirty or ok


func _install() -> void:
	var item: ItemData = _held()
	if UI.near_bus(_game) and item and item.part_data and item.part_data.is_compatible_with_slot(_slot) and _carry.has_method("use_held_item"):
		if _carry.call("use_held_item", _game.active_vehicle, _slot):
			_events.sfx_requested.emit(&"wrench", Vector3.ZERO)


func _uninstall() -> void:
	if not UI.near_bus(_game) or not _part(_slot):
		return
	if _network.is_multiplayer_active:
		_network.request_vehicle_remove_part(_slot)
		return
	var bus: Node = _game.active_vehicle
	if not bus.has_method("remove_part") or not _carry.has_method("restore_held_item"):
		return
	if _held() and (not _carry.has_method("store_in_inventory") or not _carry.call("store_in_inventory")):
		_hint.text = "Освободите руки или место в инвентаре."
		return
	var removed: VehiclePartData = bus.call("remove_part", _slot)
	if not removed:
		return
	var item := ItemData.new()
	item.part_data = removed
	item.id = removed.id
	item.category = Contracts.ItemCategory.VEHICLE_PART
	item.display_name = removed.display_name
	item.description = removed.description
	item.visual_style_id = removed.visual_style_id
	item.mass = removed.mass
	item.value = removed.value
	item.rarity = removed.rarity
	item.is_domestic = removed.is_domestic
	item.is_heavy_carry = item.mass >= 20
	_carry.call("restore_held_item", item)
	_events.sfx_requested.emit(&"wrench", Vector3.ZERO)
