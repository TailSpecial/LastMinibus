extends RefCounted

const Textures = preload("res://assets/textures/texture_factory.gd")
const PAPER := Color("e6dac0")
const INK := Color("23201b")
const MUTED := Color("635c50")
const LCD := Color("ffae2b")
const RED := Color("b8251e")
const BLUE := Color("174d7b")
const YELLOW := Color("ffca43")
const WHITE := Color("fff5de")
const DARK := Color("161d22ed")
const DIM := Color("0d161ec4")
const GREEN := Color("356450")
static var strings: Dictionary = {}
static var _fonts: Dictionary[String, SystemFont] = {}


static func words() -> Dictionary:
	if strings.is_empty():
		strings = JSON.parse_string(FileAccess.get_file_as_string("res://content/localization/strings_ru.json"))
	return strings


static func font(kind: String) -> SystemFont:
	if not _fonts.has(kind):
		var face := SystemFont.new()
		match kind:
			"display": face.font_names = PackedStringArray(["Impact", "Arial Black", "DejaVu Sans"])
			"mono": face.font_names = PackedStringArray(["Consolas", "DejaVu Sans Mono"])
			_: face.font_names = PackedStringArray(["Segoe UI", "DejaVu Sans"])
		face.font_weight = 400 if kind in ["text", "mono"] else 750
		_fonts[kind] = face
	return _fonts[kind]


static func style(fill: Color, edge: Color = Color.TRANSPARENT, border: int = 0, pad: int = 0) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(border)
	box.set_content_margin_all(pad)
	box.set_corner_radius_all(3)
	return box


static func full(control: Control) -> void:
	control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


static func place(control: Control, anchor: Vector2, width: float, x: float, y: float) -> void:
	control.anchor_left = anchor.x
	control.anchor_right = anchor.x
	control.anchor_top = anchor.y
	control.anchor_bottom = anchor.y
	control.grow_horizontal = Control.GROW_DIRECTION_BOTH if anchor.x == 0.5 else (Control.GROW_DIRECTION_BEGIN if anchor.x == 1 else Control.GROW_DIRECTION_END)
	control.grow_vertical = Control.GROW_DIRECTION_BOTH if anchor.y == 0.5 else (Control.GROW_DIRECTION_BEGIN if anchor.y == 1 else Control.GROW_DIRECTION_END)
	control.offset_left = x - width * anchor.x
	control.offset_right = control.offset_left + width
	control.offset_top = y
	control.offset_bottom = y


static func shade(parent: Node, color: Color = DIM) -> ColorRect:
	var rect := ColorRect.new()
	rect.color = color
	parent.add_child(rect)
	full(rect)
	return rect


static func column(parent: Node, gap: int = 10) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", gap)
	parent.add_child(box)
	return box


static func row(parent: Node, gap: int = 12) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", gap)
	parent.add_child(box)
	return box


static func paper(parent: Node, pad: int = 30, gap: int = 12) -> VBoxContainer:
	var box := PanelContainer.new()
	parent.add_child(box)
	var sheet := StyleBoxTexture.new()
	sheet.texture = Textures.texture(&"paper")
	sheet.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	sheet.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	sheet.set_content_margin_all(pad)
	box.add_theme_stylebox_override("panel", sheet)
	var border := Panel.new()
	border.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var frame := style(Color.TRANSPARENT, Color("564b3b99"), 2)
	frame.set_expand_margin_all(pad * 0.53)
	border.add_theme_stylebox_override("panel", frame)
	box.add_child(border)
	var content := column(box, gap)
	return content


static func panel(parent: Node, fill: Color = DARK, pad: int = 16, edge: Color = Color("65665f")) -> VBoxContainer:
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", style(fill, edge, 2, pad))
	parent.add_child(box)
	return column(box, 6)


static func ticket_line(parent: Node, dashed: bool = true, color: Color = MUTED) -> void:
	var line := Control.new()
	line.custom_minimum_size.y = 5
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(line)
	line.draw.connect(func() -> void:
		if dashed:
			line.draw_dashed_line(Vector2(0, 2), Vector2(line.size.x, 2), color, 2, 8)
		else:
			line.draw_line(Vector2(0, 2), Vector2(line.size.x, 2), color, 3)
	)


static func label(parent: Node, value: String, px: int = 24, tint: Color = INK, kind: String = "text", wrap: bool = false) -> Label:
	var item := Label.new()
	item.text = value
	item.add_theme_color_override("font_color", tint)
	item.add_theme_font_override("font", font(kind))
	item.add_theme_font_size_override("font_size", px)
	if wrap:
		item.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(item)
	return item


static func stamp(parent: Node, value: String, px: int = 25) -> Label:
	# Containers reset their children's transforms during layout.
	var slot := Control.new()
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.size_flags_horizontal = Control.SIZE_SHRINK_END
	parent.add_child(slot)
	var mark := label(slot, value, px, RED, "bold")
	mark.add_theme_stylebox_override("normal", style(Color.TRANSPARENT, RED, 3, 7))
	mark.rotation_degrees = -5
	var fit := func() -> void:
		mark.size = mark.get_combined_minimum_size()
		mark.pivot_offset = mark.size / 2.0
		slot.custom_minimum_size = mark.size
	mark.minimum_size_changed.connect(fit)
	fit.call()
	return mark


static func button(parent: Node, caption: String, action: Callable, strong: bool = false, px: int = 26) -> Button:
	var b := Button.new()
	b.text = caption
	b.custom_minimum_size.y = 54
	b.add_theme_font_override("font", font("bold"))
	b.add_theme_font_size_override("font_size", px)
	b.add_theme_stylebox_override("normal", style(BLUE if strong else Color("f5ecd592"), BLUE if strong else MUTED, 2, 9))
	b.add_theme_stylebox_override("hover", style(YELLOW, INK, 2, 9))
	b.add_theme_stylebox_override("pressed", style(INK, LCD, 2, 9))
	b.add_theme_stylebox_override("disabled", style(Color("b4a78b59"), Color("a99d87"), 1, 9))
	b.add_theme_stylebox_override("focus", style(Color.TRANSPARENT, RED, 3))
	b.add_theme_color_override("font_color", WHITE if strong else INK)
	b.add_theme_color_override("font_hover_color", INK)
	b.add_theme_color_override("font_pressed_color", LCD)
	b.add_theme_color_override("font_disabled_color", Color("736c60"))
	b.add_theme_color_override("font_focus_color", WHITE if strong else INK)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if action.is_valid():
		b.pressed.connect(action)
	parent.add_child(b)
	return b


static func field(parent: Node, value: String, limit: int = 28) -> LineEdit:
	var edit := LineEdit.new()
	edit.max_length = limit
	edit.text = value
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.add_theme_font_size_override("font_size", 25)
	edit.add_theme_font_override("font", font("mono"))
	edit.add_theme_color_override("font_color", WHITE)
	edit.add_theme_color_override("caret_color", LCD)
	edit.add_theme_stylebox_override("normal", style(INK, MUTED, 1, 12))
	edit.add_theme_stylebox_override("focus", style(Color.TRANSPARENT, LCD, 3))
	parent.add_child(edit)
	return edit


static func bar(parent: Node, tint: Color, height: int = 12) -> ProgressBar:
	var gauge := ProgressBar.new()
	gauge.show_percentage = false
	gauge.custom_minimum_size.y = height
	gauge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gauge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gauge.add_theme_stylebox_override("background", style(Color("817c7388")))
	gauge.add_theme_stylebox_override("fill", style(tint))
	parent.add_child(gauge)
	return gauge


static func near_bus(game: Node) -> bool:
	var actor: Node3D = game.local_player as Node3D
	var bus: Node3D = game.active_vehicle as Node3D
	return is_instance_valid(actor) and is_instance_valid(bus) and (bool(actor.get("in_vehicle")) or actor.global_position.distance_to(bus.global_position) <= Contracts.MAX_INTERACT_DISTANCE_M)


static func menu_from(node: Node) -> void:
	node.get_tree().paused = false
	var router: Node = node.get_tree().current_scene
	if router and router.has_method("open_main_menu"):
		node.get_node("/root/NetworkManager").disconnect_session()
		router.call_deferred("open_main_menu")
