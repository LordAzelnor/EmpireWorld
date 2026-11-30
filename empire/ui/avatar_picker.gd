class_name AvatarPicker
extends Control
## Modale « Changer d'avatar » : grille des 100 avatars (AvatarAtlas), l'avatar actuel est entouré. Un appui sur un avatar
## émet `chosen(index)` puis ferme la modale ; elle ne décide de rien (l'autorité valide : SetAvatar en solo, compte en ligne).

signal chosen(index: int)
signal closed()

var _current: int = 0


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP


func open(current: int) -> void:
	_current = current
	var dim := ModalBackdrop.new()
	dim.dismissed.connect(close_dialog)
	dim.color = Color(0.03, 0.06, 0.08, 0.8)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var comp: bool = UiTheme.compact_mode()
	var m := MarginContainer.new()
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var side: int = UiTheme.sp(60) if comp else 380
	m.add_theme_constant_override("margin_left", side)
	m.add_theme_constant_override("margin_right", side)
	m.add_theme_constant_override("margin_top", UiTheme.sp(14) if comp else 70)
	m.add_theme_constant_override("margin_bottom", UiTheme.sp(14) if comp else 70)
	add_child(m)
	var panel := PanelContainer.new()
	dim.panel = panel
	panel.add_theme_stylebox_override("panel", UiTheme.a_box(UiTheme.A_PANEL, UiTheme.A_BORDER, 0, 4, UiTheme.sp(12) if comp else 22))
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	m.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", UiTheme.sp(6) if comp else 12)
	panel.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var title: Label = UiTheme.a_label("CHOISIR UN AVATAR", UiTheme.fs(20, 12), UiTheme.A_ACTION, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close := Button.new()
	close.text = "Fermer"
	close.custom_minimum_size = Vector2(UiTheme.tap() * 2.0, UiTheme.tap())
	UiTheme.atlas_button(close, "secondary", UiTheme.tap(), UiTheme.fs(22, 12))
	close.alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.set_meta("tut", "modal_close")
	close.pressed.connect(close_dialog)
	head.add_child(close)
	var scroll := ScrollContainer.new()
	UiTheme.touch_scroll(scroll)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, UiTheme.sp(230) if comp else 600)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 5 if comp else 10
	grid.add_theme_constant_override("h_separation", UiTheme.sp(6) if comp else 8)
	grid.add_theme_constant_override("v_separation", UiTheme.sp(6) if comp else 8)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	center.add_child(grid)
	var cell: float = float(UiTheme.sp(44) if comp else 64)
	for i in range(1, AvatarAtlas.COUNT + 1):
		var b := Button.new()
		b.custom_minimum_size = Vector2(cell, cell)
		b.icon = AvatarAtlas.texture(i)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var on: bool = i == _current
		var normal: StyleBoxFlat = UiTheme.a_box(UiTheme.A_PANEL, UiTheme.A_ACTION if on else UiTheme.A_BORDER, 0, 4, 3)
		normal.set_border_width_all(3 if on else 1)
		b.add_theme_stylebox_override("normal", normal)
		b.add_theme_stylebox_override("hover", normal)
		b.add_theme_stylebox_override("pressed", normal)
		var f: StyleBoxFlat = UiTheme.a_box(UiTheme.A_PANEL, UiTheme.A_FOCUS, 0, 4, 3)
		f.set_border_width_all(3)
		b.add_theme_stylebox_override("focus", f)
		b.set_meta("avatar", i)
		b.pressed.connect(_pick.bind(i))
		grid.add_child(b)


func _pick(index: int) -> void:
	chosen.emit(index)
	close_dialog()


func close_dialog() -> void:
	closed.emit()
	queue_free()
