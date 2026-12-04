class_name ProductPortrait
extends Control

var product_id: String
var _texture: Texture2D
static var _frame: StyleBoxFlat


static func make(id: String, side: float) -> ProductPortrait:
	var portrait := ProductPortrait.new()
	portrait.product_id = id
	portrait._texture = ParcelArtCatalog.texture(id)
	portrait.custom_minimum_size = Vector2(side, side)
	portrait.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return portrait


static func caption(id: String, label: Label, side: float) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", maxi(4, roundi(side * 0.12)))
	row.add_child(make(id, side))
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	return row


static func on_button(button: Button, id: String, side: int) -> Button:
	button.icon = ParcelArtCatalog.texture(id)
	button.add_theme_constant_override("icon_max_width", side)
	return button


static func recipe(raw: Dictionary, suffix: String, font_size: int) -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flow.add_theme_constant_override("h_separation", maxi(4, font_size / 3))
	for group in ["inputs", "outputs"]:
		if group == "outputs":
			flow.add_child(UiTheme.a_label("→", font_size, UiTheme.A_SOFT))
		elif raw.inputs.is_empty():
			flow.add_child(UiTheme.a_label("Rien", font_size, UiTheme.A_SOFT))
		for item: Dictionary in raw[group]:
			var id := str(item.product)
			var label := UiTheme.a_label("%d %s" % [item.qty, ParcelArtCatalog.product_name(id)], font_size)
			flow.add_child(caption(id, label, font_size * 1.65))
	flow.add_child(UiTheme.a_label(suffix, font_size, UiTheme.A_SOFT))
	return flow


func _draw() -> void:
	if _texture == null:
		return
	if _frame == null:
		_frame = UiTheme.a_box(Color("#e1dbc2"), Color("#817952"), 0, 5, 0)
	var side := minf(size.x, size.y)
	var rect := Rect2((size - Vector2.ONE * side) * 0.5, Vector2.ONE * side)
	draw_style_box(_frame, rect)
	draw_texture_rect(_texture, rect.grow(-maxf(2, side * 0.07)), false)
