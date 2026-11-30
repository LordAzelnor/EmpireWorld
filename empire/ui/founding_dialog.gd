class_name FoundingDialog
extends Control
## Écran de création de la société : un nom et le premier métier (famille d'activité).

signal founded(society_name: String, family: String)

var _family: String = "agriculture"
var _name_edit: LineEdit
var _start_button: Button


func setup(rs: Ruleset, registered_name: String = "") -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ModalBackdrop.new()
	dim.dismissed.connect(hide)
	dim.color = Color(0.03, 0.06, 0.12, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var card := PanelContainer.new()
	dim.panel = card
	card.add_theme_stylebox_override("panel", UiTheme.panel(UiTheme.NAVY, 34))
	center.add_child(card)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(900, 0)
	box.add_theme_constant_override("separation", 16)
	card.add_child(box)

	var title: Label = UiTheme.label("Fonde ta société", 44, UiTheme.GOLD, 9)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	box.add_child(UiTheme.label("Nom de ta société", 22, UiTheme.TEXT_SOFT, 4))
	_name_edit = LineEdit.new()
	_name_edit.text = registered_name if registered_name != "" else "Ma société"
	_name_edit.editable = registered_name == ""
	_name_edit.max_length = 24
	_name_edit.custom_minimum_size = Vector2(0, 66)
	_name_edit.add_theme_font_override("font", UiTheme.bold_font())
	_name_edit.add_theme_font_size_override("font_size", 30)
	_name_edit.add_theme_color_override("font_color", UiTheme.TEXT)
	var field: StyleBoxFlat = UiTheme.box(UiTheme.NAVY_DARK, 18, 0, UiTheme.NAVY_LIGHT, false)
	field.content_margin_bottom = 10
	_name_edit.add_theme_stylebox_override("normal", field)
	_name_edit.add_theme_stylebox_override("focus", field)
	_name_edit.text_changed.connect(func(_t: String) -> void: _refresh())
	box.add_child(_name_edit)

	box.add_child(UiTheme.label("Tu débutes dans l'agriculture, les autres métiers se débloquent avec ton niveau", 22, UiTheme.TEXT_SOFT, 4))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	box.add_child(grid)
	var group := ButtonGroup.new()
	for entry in rs.families:
		var fam: Dictionary = entry
		var fid: String = str(fam["id"])
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		var unlocked: bool = rs.family_unlocked(1, fid)
		b.button_pressed = fid == _family
		b.disabled = not unlocked
		b.custom_minimum_size = Vector2(280, 150)
		UiTheme.style_button(b, WorldMapView.FAMILY_COLORS.get(fid, UiTheme.GREY), 24)
		var col := VBoxContainer.new()
		col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
		col.offset_bottom -= 6.0
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var icon: UiIcon = UiIcon.make(UiIcon.family_kind(fid), 70)
		icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(icon)
		var name_label: Label = UiTheme.label(str(fam["name"]), 20, UiTheme.TEXT, 5)
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(name_label)
		if not unlocked:
			var lock: Label = UiTheme.label("Niveau %d" % rs.family_unlock_level(fid), 18, UiTheme.GOLD, 4)
			lock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			col.add_child(lock)
		b.add_child(col)
		b.pressed.connect(func() -> void: _family = fid)
		grid.add_child(b)

	var cash_row := HBoxContainer.new()
	cash_row.alignment = BoxContainer.ALIGNMENT_CENTER
	cash_row.add_theme_constant_override("separation", 10)
	cash_row.add_child(UiIcon.make(UiIcon.Kind.COINS, 40))
	cash_row.add_child(UiTheme.label("Capital de départ : %s" % Money.format_short(rs.starting_cash()), 24, UiTheme.GOLD, 5))
	box.add_child(cash_row)

	_start_button = Button.new()
	_start_button.text = "Commencer"
	_start_button.custom_minimum_size = Vector2(0, 84)
	UiTheme.style_button(_start_button, UiTheme.GREEN, 26)
	_start_button.add_theme_font_size_override("font_size", 36)
	_start_button.pressed.connect(func() -> void: founded.emit(_name_edit.text.strip_edges(), _family))
	box.add_child(_start_button)
	_refresh()


func _refresh() -> void:
	_start_button.disabled = _name_edit.text.strip_edges().length() < 2
