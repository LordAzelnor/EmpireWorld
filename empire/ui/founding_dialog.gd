class_name FoundingDialog
extends Control
## Écran de création de la société : un nom et le premier métier (famille d'activité).

signal founded(society_name: String, family: String)

var _family: String = "agriculture"
var _name_edit: LineEdit
var _start_button: Button
var _unit := UiTheme.panel_unit(UiTheme.view_size())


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
	card.add_theme_stylebox_override("panel", _frame())
	center.add_child(card)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(_px(620, 540), 0)
	box.add_theme_constant_override("separation", _px(11, 5))
	card.add_child(box)

	var title: Label = UiTheme.window_title("Fonde ta société", _px(30, 19))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	box.add_child(_text("Nom de ta société", 14, UiTheme.TEXT_SOFT))
	_name_edit = LineEdit.new()
	_name_edit.text = registered_name if registered_name != "" else "Ma société"
	_name_edit.editable = registered_name == ""
	_name_edit.max_length = 24
	_name_edit.custom_minimum_size = Vector2(0, _px(46, 36))
	_name_edit.add_theme_font_override("font", UiTheme.bold_font())
	_name_edit.add_theme_font_size_override("font_size", _px(18, 16))
	_name_edit.add_theme_color_override("font_color", UiTheme.TEXT)
	_name_edit.text_changed.connect(func(_t: String) -> void: _refresh())
	box.add_child(_name_edit)

	box.add_child(_text("Tu débutes dans l'agriculture, les autres métiers se débloquent avec ton niveau", 14, UiTheme.TEXT_SOFT))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", _px(8, 6))
	grid.add_theme_constant_override("v_separation", _px(8, 6))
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
		b.custom_minimum_size = Vector2(0, _px(92, 60))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_dress_family(b, WorldMapView.FAMILY_COLORS.get(fid, UiTheme.GREY))
		var col := VBoxContainer.new()
		col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, _px(5, 3))
		col.add_theme_constant_override("separation", 0)
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var icon: UiIcon = UiIcon.make(UiIcon.family_kind(fid), _px(34, 20))
		icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(icon)
		var name_label: Label = _text(str(fam["name"]), 14, UiTheme.TEXT)
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(name_label)
		if not unlocked:
			var lock: Label = _text("Niveau %d" % rs.family_unlock_level(fid), 13, UiTheme.GOLD)
			lock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			col.add_child(lock)
		b.add_child(col)
		b.pressed.connect(func() -> void: _family = fid)
		grid.add_child(b)

	var cash_row := HBoxContainer.new()
	cash_row.alignment = BoxContainer.ALIGNMENT_CENTER
	cash_row.add_theme_constant_override("separation", _px(7, 5))
	cash_row.add_child(UiIcon.make(UiIcon.Kind.COINS, _px(24, 20)))
	var capital := _text("Capital de départ : %s" % Money.format_short(rs.starting_cash()), 15, UiTheme.GOLD)
	capital.autowrap_mode = TextServer.AUTOWRAP_OFF
	cash_row.add_child(capital)
	box.add_child(cash_row)

	_start_button = Button.new()
	_start_button.text = "Commencer"
	_start_button.custom_minimum_size = Vector2(0, _px(48, 40))
	UiTheme.style_button(_start_button, UiTheme.GREEN, 26)
	_start_button.add_theme_font_size_override("font_size", _px(18, 16))
	_start_button.pressed.connect(func() -> void: founded.emit(_name_edit.text.strip_edges(), _family))
	box.add_child(_start_button)
	_refresh()


## Taille à l'écran : première valeur sur PC, seconde sur téléphone.
func _px(desktop: float, phone: float) -> int:
	return roundi((phone if UiTheme.compact_mode() else desktop) * _unit)


func _text(value: String, pixels: int, tint: Color) -> Label:
	var label := UiTheme.label(value, _px(pixels, maxi(pixels - 1, 12)), tint, 0)
	label.add_theme_font_override("font", ScreenModal.POPPINS_MEDIUM)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _frame() -> StyleBoxFlat:
	var face := UiTheme.window_frame(_unit)
	face.set_content_margin_all(_px(22, 9))
	return face


## Métier : carte sombre à la couleur de la famille ; doré quand il est choisi.
func _dress_family(b: Button, tint: Color) -> void:
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		var chosen := state in ["pressed", "hover_pressed"]
		var face := StyleBoxFlat.new()
		face.bg_color = Color("#263446").lerp(tint, 0.42 if chosen or state == "hover" else (0.12 if state == "disabled" else 0.28))
		face.border_color = Color("#dcc18c") if chosen or state == "focus" else (Color("#3b4a5c") if state == "disabled" else tint)
		face.set_border_width_all(maxi(1, roundi((2 if chosen else 1) * _unit)))
		face.set_corner_radius_all(roundi(8 * _unit))
		b.add_theme_stylebox_override(state, face)


func _refresh() -> void:
	_start_button.disabled = _name_edit.text.strip_edges().length() < 2
