class_name MissionsDock
extends Control
## Accès indépendants de la carte. La petite fenêtre « Missions » ne contient que les autres missions du catalogue.
const M := preload("res://empire/ui/screen_modal.gd")
const D := 3   # dessinés trois fois plus grands, puis réduits : textes et traits nets sur un écran dense
signal action_pressed(id: String)

var _hud: Hud
var shortcuts := Control.new()
var _gift: Button
var _other: Button
var _tab: Button
var _badge: Label
var _popup: MissionsPopup         # missions supplémentaires
var _sections: Array = []


func _init(hud: Hud = null) -> void:
	_hud = hud
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	shortcuts.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(shortcuts)
	_tab = _shortcut("Récompenses\nquotidiennes", preload("res://empire/ui/daily_calendar.svg"), "daily")
	_tab.set_meta("tut", "missions_tab")
	_gift = _shortcut("Employé offert", preload("res://empire/ui/employee_gift.svg"), "gift")
	_gift.set_meta("tut", "gift_shortcut")
	_other = _shortcut("Missions", UiIcon.atlas_texture(UiIcon.Kind.TROPHY), "other")
	_badge = Label.new()
	_badge.text = "1"
	_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_badge.add_theme_font_override("font", M.POPPINS_SEMI)
	_badge.add_theme_font_size_override("font_size", (12 if UiTheme.phone_layout() or UiTheme.compact_mode() else 11) * D)
	_badge.add_theme_constant_override("line_spacing", 0)
	_badge.add_theme_color_override("font_color", M.INK)
	_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_badge.add_theme_stylebox_override("normal", _box(M.GOLD, M.GOLD_EDGE, 8, 3))
	_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_badge.offset_left = -16 * D
	_tab.add_child(_badge)
	_gift.hide()
	_other.hide()
	resized.connect(_layout_shortcuts)


func _ready() -> void:
	if is_instance_valid(_hud):
		_hud.status_bar_changed.connect(_layout_shortcuts, CONNECT_DEFERRED)
	_layout_shortcuts()


func _layout_shortcuts() -> void:
	var unit := size.x / maxf(UiTheme.window_size().x, 1)
	if unit <= 0.0:
		return
	var safe := UiTheme.safe_rect(size)
	for button: Button in [_tab, _gift, _other]:
		button.text = ""
		button.tooltip_text = button.accessibility_name
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.custom_minimum_size = Vector2.ONE * 44 * D
	shortcuts.scale = Vector2.ONE * unit / D
	shortcuts.size.x = 44 * D
	var bottom := safe.position.y + (50 if UiTheme.narrow_layout() else 64) * unit
	if is_instance_valid(_hud):
		bottom = maxf(safe.position.y, _hud.status_bottom() - global_position.y)
	# Conserver le filtre centré sur le bord droit, même avec le cadeau.
	# La rangée déborde vers la gauche uniquement si la colonne ne tient pas.
	var first := bottom + 12 * unit
	var band := UiTheme.row_area(size, safe, first, safe.get_center().y - 22 * unit)
	shortcuts.position = Vector2(band.end.x - 56 * unit, first)
	var rows := maxi(1, floori((safe.get_center().y - 17 * unit - first) / (50 * unit)))
	var index := 0
	for button: Button in [_tab, _gift, _other]:
		if button.visible:
			button.size = Vector2.ONE * 44 * D
			button.position = Vector2(-floori(float(index) / rows), index % rows) * 50 * D
			index += 1


static func _box(fill: Color, edge: Color, radius: int, x: int, y := 0) -> StyleBoxFlat:
	var face := StyleBoxFlat.new()
	face.bg_color = fill
	face.border_color = edge
	face.set_border_width_all(D)
	face.set_corner_radius_all(radius * D)
	face.content_margin_left = x * D
	face.content_margin_right = x * D
	face.content_margin_top = y * D
	face.content_margin_bottom = y * D
	return face


func _shortcut(caption: String, icon: Texture2D, id: String) -> Button:
	var btn := Button.new()
	btn.text = caption
	btn.icon = icon
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.expand_icon = true
	btn.accessibility_name = caption.replace("\n", " ")
	btn.custom_minimum_size = Vector2(0, 49) * D
	btn.add_theme_constant_override("icon_max_width", 22 * D)
	btn.add_theme_constant_override("h_separation", 8 * D)
	btn.add_theme_font_override("font", M.POPPINS_MEDIUM)
	btn.add_theme_font_size_override("font_size", 12 * D)
	for key: String in ["normal","hover","pressed","focus"]:
		btn.add_theme_stylebox_override(key, _box(M.RAISED if key != "normal" else M.BAR, M.GOLD_EDGE if id == "gift" or key == "focus" else M.LINE, 5, 9, 2))
	btn.add_theme_color_override("font_color", M.GOLD if id == "gift" else M.TEXT)
	btn.pressed.connect(func() -> void:
		if id == "other":
			open_panel()
		else:
			close_panel()
			action_pressed.emit(id))
	shortcuts.add_child(btn)
	return btn


## Raccourci d'une récompense, pour y accrocher sa petite fenêtre.
func shortcut(id: String) -> Button:
	return {"daily": _tab, "gift": _gift}.get(id, _other)


func open_panel() -> void:
	if is_open():
		close_panel()
		return
	_popup = MissionsPopup.new(_sections, _other, _hud)
	_popup.action_pressed.connect(action_pressed.emit)
	add_child(_popup)


func set_shown(v: bool) -> void:
	shortcuts.visible = v
	if not v:
		close_panel()


func close_panel() -> void:
	if is_open():
		_popup.close()
	_popup = null


func is_open() -> bool:
	return is_instance_valid(_popup) and not _popup.is_queued_for_deletion()


## sections = [{title, rows: [[libellé, valeur], …], buttons: [[id, texte, couleur, désactivé?], …]}] ; pending = nombre de récompenses à récupérer.
func refresh(sections: Array, pending: int, gift_available: bool) -> void:
	var changed := _gift.visible != gift_available or _other.visible == sections.is_empty()
	_gift.visible = gift_available
	_other.visible = not sections.is_empty()
	if changed:
		_layout_shortcuts()
	_badge.visible = pending > 0
	_badge.text = str(pending)
	if str(sections) == str(_sections):
		return
	_sections = sections
	if not is_open():
		return
	if sections.is_empty():
		close_panel()
	else:
		_popup.refresh(sections)
