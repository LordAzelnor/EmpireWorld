class_name PlotSheet
extends PanelContainer
## Fiche de la maquette EW-068, pour la carte et pour la vue parcelle : un titre puis des blocs, dans l'ordre.
##   ["rows", [[libellé, valeur], …]]   ["price", texte]   ["text", texte]   ["heading", texte]   ["bar", 0 à 1]
##   ["button", texte, action, "gold" ou "dark", cible du tutoriel] ; un bouton sans action est grisé
##   ["build", {image, name, note, detail, price, action, preview}] ; une construction, avec son prix pour bouton
##   ["number", valeur, texte pour une valeur] ; une saisie et la phrase qui en dépend

signal chosen(action: String)
signal closed()

const TEXT := Color("#e9f1ff")
const SOFT := Color("#93a4bd")
const NOTE := Color("#b9c6da")
const GOLD := Color("#dcc18c")
const INK := Color("#1e2937")
const WIDTH := 600.0
const TOP := 200.0
const TALLEST := 760.0
const COMPACT_WIDTHS := Vector2(178, 262)   # px réels, au plus près du sélecteur de continent
const COMPACT_CENTER := 330.0               # px réels, fiche au milieu de la vue parcelle

var plot := -1
var on_right := true
var _title: Label
var _scroll: ScrollContainer
var _content: VBoxContainer
var _actions: BoxContainer     # téléphone seulement
var _pinned: VBoxContainer     # téléphone seulement
var _pin_buttons := false
var _unit := 1.0
var _compact := false
var _tight := false            # téléphone étroit : lignes resserrées, prix fixe au-dessus des boutons
var _shown := []               # ce que la fiche affiche déjà


func _init() -> void:
	name = "PlotSheet"
	mouse_filter = MOUSE_FILTER_STOP
	hide()


func _px(desktop: float, compact: float) -> int:
	return UiTheme.sp(compact) if _compact else roundi(desktop)


## `right` : côté de l'écran où la fiche s'ouvre, à l'opposé de la parcelle ; sans effet avec `fit_center`.
## Sans changement, rien n'est reconstruit : un appui en cours sur un bouton n'est pas perdu.
func open(id: int, title: String, blocks: Array, right: bool) -> void:
	var shown := [id, title, blocks, right, UiTheme.compact_mode(), UiTheme.sp(100)]
	if visible and shown == _shown:
		return
	_shown = shown
	var kept := _scroll.scroll_vertical if visible and plot == id else 0
	plot = id
	on_right = right
	_compact = UiTheme.compact_mode()
	_tight = _compact and UiTheme.window_size().x < 800.0
	_unit = UiTheme.sp(1) if _compact else 1.0
	_rebuild(title)
	# Sur téléphone, deux boutons tiennent côte à côte sous la fiche ; au-delà ils suivent le texte.
	var buttons := blocks.filter(func(block: Array) -> bool: return block[0] == "button").size()
	_pin_buttons = _compact and buttons <= 2 and not blocks.any(func(block: Array) -> bool:
		return block[0] == "button" and block[3] == "danger")
	var above := ""
	for block: Array in blocks:
		match block[0]:
			"rows": _add_rows(block[1], _px(14, 4) if above == "button" and not _pin_buttons else (_px(-4, 0) if above == "text" else 0))
			"heading": _add(_text(block[1], 19, 12, GOLD, UiTheme.bold_font(), 29, 18), _px({"": 4}.get(above, 14), 6), _px(2, 1))
			"land_preview":
				var board := preload("res://empire/ui/social_parcels.gd")._board(block[1], _px(190, 82 if _tight else 115))
				board.name = "NextPlotLevel"
				_add(board, 0, _px(8, 3))
			"bar": _add_bar(block[1])
			"build": _add_construction(block[1], _px(12 if above == "" else 8, 5))
			"number": _add_number(block[1], block[2])
			"price":
				var price := _text(block[1], 40, 20 if _tight else 22, GOLD, UiTheme.bold_font(), 60, 25 if _tight else 30)
				if _tight:
					_pinned.add_child(price)
				else:
					_add(price, 0, _px(10, 2))
			"text": _add(_note(block[1]), _px({"": 10, "button": 6, "build": 6}.get(above, 0), 3), _px(6, 3))
			"button": _add_button(block[1], block[2], block[3], block[4] if block.size() > 4 else "")
		above = block[0]
	show()
	_scroll.set_deferred("scroll_vertical", kept)


func close() -> void:
	plot = -1
	hide()
	closed.emit()


func _rebuild(title: String) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	var face := UiTheme.map_panel(1.0 if not _compact else _unit * 0.7)
	face.set_content_margin_all(1)
	add_theme_stylebox_override("panel", face)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	add_child(column)
	column.add_child(_header(title))
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	UiTheme.touch_scroll(_scroll)
	column.add_child(_scroll)
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 0)
	_scroll.add_child(_inset(_content, _px(12, 4 if _tight else 6), _px(22, 4), _px(22, 10)))
	# Sur téléphone les boutons sont côte à côte, sous le texte qui défile ; sinon ils suivent l'ordre des blocs.
	if _compact:
		_pinned = VBoxContainer.new()
		column.add_child(_inset(_pinned, 0, 0, _px(22, 10)))
		_actions = HBoxContainer.new()
		_actions.add_theme_constant_override("separation", _px(10, 6))
		column.add_child(_inset(_actions, 0, _px(22, 8), _px(22, 10)))


func _inset(child: Control, top: int, bottom: int, side: int) -> MarginContainer:
	var inset := MarginContainer.new()
	inset.mouse_filter = MOUSE_FILTER_PASS
	inset.size_flags_horizontal = SIZE_EXPAND_FILL
	inset.add_theme_constant_override("margin_left", side)
	inset.add_theme_constant_override("margin_right", side)
	inset.add_theme_constant_override("margin_top", top)
	inset.add_theme_constant_override("margin_bottom", bottom)
	inset.add_child(child)
	return inset


func _add(child: Control, top: int, bottom: int) -> void:
	_content.add_child(_inset(child, top, bottom, 0))


func _header(title: String) -> PanelContainer:
	var band := PanelContainer.new()
	var face := StyleBoxFlat.new()
	face.bg_color = Color("#e8a04a")
	face.corner_radius_top_left = _px(9, 6)
	face.corner_radius_top_right = _px(9, 6)
	face.content_margin_left = _px(22, 10)
	face.content_margin_right = _px(14, 0)
	face.content_margin_top = _px(12, 0)
	face.content_margin_bottom = _px(12, 0)
	band.add_theme_stylebox_override("panel", face)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", _px(12, 6))
	band.add_child(row)
	_title = _text(title, 27, 14, INK, UiTheme.bold_font(), 0, 0)
	_title.size_flags_horizontal = SIZE_EXPAND_FILL
	_title.size_flags_vertical = SIZE_SHRINK_CENTER
	_title.add_theme_constant_override("line_spacing", _px(-4, -2))
	row.add_child(_title)
	var close_button := Button.new()
	close_button.name = "Close"
	close_button.text = "×"
	close_button.accessibility_name = "Fermer"
	close_button.set_meta("tut", "parcel_preview_close")
	close_button.custom_minimum_size = Vector2.ONE * _px(48, 44)
	close_button.size_flags_vertical = SIZE_SHRINK_CENTER
	_dress(close_button, Color("#d9534f"), Color("#9b3330"), Color.WHITE, _px(28, 22))
	close_button.pressed.connect(close)
	row.add_child(close_button)
	return band


## Texte dont la ligne occupe `line` unités, comme dans la page de la maquette.
func _text(text: String, px: int, compact_px: int, color: Color, font: Font, line: int, compact_line: int) -> Label:
	var label := UiTheme.label(text, _px(px, compact_px), color, 0)
	label.add_theme_font_override("font", font)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.custom_minimum_size.y = _px(line, compact_line)
	label.mouse_filter = MOUSE_FILTER_PASS
	label.add_theme_constant_override("line_spacing", 1)
	return label


func _note(text: String) -> Label:
	var label := _text(text, 16, 11, NOTE, ScreenModal.POPPINS_MEDIUM, 25, 17)
	if not _compact:
		label.add_theme_constant_override("line_spacing", 2)
	return label


func _add_rows(rows: Array, gap: int) -> void:
	var table := VBoxContainer.new()
	table.mouse_filter = MOUSE_FILTER_PASS
	table.add_theme_constant_override("separation", 0)
	_add(table, gap, _px(12, 4))
	for row: Array in rows:
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", _px(22, 8))
		line.custom_minimum_size.y = _px(37, 17 if _tight else 20)
		line.mouse_filter = MOUSE_FILTER_PASS
		var key := UiTheme.label(row[0], _px(19, 11 if _tight else 12), SOFT, 0)
		key.add_theme_font_override("font", ScreenModal.POPPINS_MEDIUM)
		line.add_child(key)
		var value := _text(row[1], 19, 11 if _tight else 12, TEXT, UiTheme.bold_font(), 0, 0)
		value.size_flags_horizontal = SIZE_EXPAND_FILL
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		line.add_child(value)
		table.add_child(line)


func _add_bar(fraction: float) -> void:
	var bar := UiTheme.work_bar()
	bar.value = fraction
	bar.custom_minimum_size.y = _px(14, 8)
	bar.show()
	_add(bar, _px(4, 2), _px(8, 4))


## Une construction possible : son image (toucher : aperçu sur le terrain), son nom, ce qu'elle produit, son prix.
func _add_construction(item: Dictionary, gap: int) -> void:
	var row := PanelContainer.new()
	row.mouse_filter = MOUSE_FILTER_PASS
	var face := StyleBoxFlat.new()
	face.draw_center = false
	face.border_color = Color("#3b4a5c")
	face.set_border_width_all(1)
	face.set_corner_radius_all(_px(8, 5))
	face.content_margin_left = _px(11, 5)
	face.content_margin_right = _px(11, 5)
	face.content_margin_top = _px(9, 4)
	face.content_margin_bottom = _px(9, 4)
	row.add_theme_stylebox_override("panel", face)
	var line := HBoxContainer.new()
	line.mouse_filter = MOUSE_FILTER_PASS
	line.add_theme_constant_override("separation", _px(14, 7))
	row.add_child(line)
	var picture := Button.new()
	picture.flat = true
	picture.icon = item.image
	picture.expand_icon = true
	picture.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	picture.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	picture.custom_minimum_size = Vector2(_px(96, 58), _px(72, 44))
	picture.tooltip_text = "Aperçu sur le terrain"
	picture.accessibility_name = "Aperçu · " + str(item.name)
	picture.disabled = str(item.get("preview", "")).is_empty()
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		picture.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	picture.add_theme_color_override("icon_disabled_color", Color.WHITE)
	picture.pressed.connect(func() -> void: chosen.emit(item.preview))
	line.add_child(picture)
	var texts := VBoxContainer.new()
	texts.mouse_filter = MOUSE_FILTER_PASS
	texts.size_flags_horizontal = SIZE_EXPAND_FILL
	texts.size_flags_vertical = SIZE_SHRINK_CENTER
	texts.add_theme_constant_override("separation", 0)
	texts.add_child(_text(item.name, 19, 12, TEXT, ScreenModal.POPPINS_MEDIUM, 25, 16))
	for part: String in ["note", "detail"]:
		if str(item.get(part, "")) != "":
			texts.add_child(_text(item[part], 15 if part == "note" else 13, 10, SOFT, ScreenModal.POPPINS_MEDIUM, 20 if part == "note" else 18, 14))
	line.add_child(texts)
	var buy := Button.new()
	buy.text = item.price
	buy.custom_minimum_size = Vector2(0, _px(46, 44))
	buy.size_flags_vertical = SIZE_SHRINK_CENTER
	buy.disabled = str(item.action).is_empty()
	buy.accessibility_name = "%s · %s" % [item.name, item.price]
	buy.set_meta("atlas_action", item.action if not buy.disabled else "locked")
	_dress(buy, GOLD, Color("#a8905f"), INK, _px(17, 12))
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var side := buy.get_theme_stylebox(state)
		side.content_margin_left = _px(14, 8)
		side.content_margin_right = _px(14, 8)
	if not buy.disabled:
		buy.set_meta("tut", "build")
		buy.pressed.connect(chosen.emit.bind(item.action))
	line.add_child(buy)
	_add(row, gap, 0)


func _add_number(value: int, sentence: Callable) -> void:
	var entry := SpinBox.new()
	entry.min_value = 1
	entry.max_value = 1000000
	entry.value = value
	entry.custom_minimum_size.y = _px(46, 44)
	_add(entry, 0, _px(6, 4))
	var result := _note(sentence.call(value))
	_add(result, 0, _px(6, 3))
	entry.value_changed.connect(func(amount: float) -> void: result.text = sentence.call(int(amount)))


func _add_button(text: String, action: String, role: String, target: String) -> void:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = _px(61, 44)
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if _compact else TextServer.AUTOWRAP_OFF
	button.disabled = action.is_empty()
	button.set_meta("atlas_action", action if not action.is_empty() else "locked")
	if not target.is_empty():
		button.set_meta("tut", target)
	if role == "danger":
		_dress(button, Color("#392833"), Color("#201921"), UiNight.ALERT, _px(21, 13), Color("#784548"))
	elif role == "dark":
		_dress(button, Color("#27354a"), Color("#172030"), TEXT, _px(21, 12), Color("#3b4a5c"))
	else:
		_dress(button, GOLD, Color("#a8905f"), INK, _px(21, 12))
	if not action.is_empty():
		button.pressed.connect(chosen.emit.bind(action))
	if _pin_buttons:
		_actions.add_child(button)
	else:
		_add(button, _px(24, 14) if role == "danger" else _px(10, 6), 0)


func _dress(button: Button, fill: Color, lip: Color, ink: Color, px: int, edge: Color = Color.TRANSPARENT) -> void:
	dress(button, fill, lip, ink, px, edge, _px(6, 5), _px(4, 3), _px(12, 4))


## Bouton de la maquette, aussi porté par la vue parcelle : couleurs, arrondi, bord inférieur et marges de côté.
static func dress(button: Button, fill: Color, lip: Color, ink: Color, px: int, edge: Color, radius: int, depth: int, side: int) -> void:
	button.focus_mode = FOCUS_ALL
	button.add_theme_font_override("font", UiTheme.bold_font())
	button.add_theme_font_size_override("font_size", px)
	button.add_theme_constant_override("outline_size", 0)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(state, ink)
	button.add_theme_color_override("font_disabled_color", Color("#94a3b8"))
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var off := state == "disabled"
		button.add_theme_stylebox_override(state, _lipped(Color("#3a4758") if off else fill, Color("#2c3847") if off else lip, edge, radius, depth, side))
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.border_color = Color("#ffd687")
	focus.set_border_width_all(3)
	focus.set_corner_radius_all(8)
	focus.set_expand_margin_all(5)
	button.add_theme_stylebox_override("focus", focus)


## Bouton de la maquette : fond uni et bord inférieur de 4 px d'une autre teinte.
static func _lipped(fill: Color, lip: Color, edge: Color, radius: int, depth: int, side: int) -> StyleBox:
	var face := Lip.new()
	face.lip = depth
	face.base.bg_color = lip
	face.base.set_corner_radius_all(radius)
	face.top.bg_color = fill
	face.top.set_corner_radius_all(radius)
	if edge.a > 0.0:
		face.top.border_color = edge
		face.top.set_border_width_all(1)
		face.top.border_width_bottom = 0
	face.content_margin_left = side
	face.content_margin_right = side
	face.content_margin_bottom = depth
	return face


class Lip extends StyleBox:
	var base := StyleBoxFlat.new()
	var top := StyleBoxFlat.new()
	var lip := 4

	func _draw(item: RID, rect: Rect2) -> void:
		base.draw(item, rect)
		top.draw(item, Rect2(rect.position, rect.size - Vector2(0, lip)))


## Place la fiche entre la barre du haut et celle du bas ; sa hauteur suit son contenu.
## Sur téléphone, elle s'arrête avant le sélecteur de continent (`header_end`).
func fit(view: Vector2, top: float, bottom: float, header_end: float, left_limit := 0.0) -> void:
	if not visible:
		return
	var edge := UiTheme.sp(6)
	var wide := clampf(view.x - header_end - 2 * edge, UiTheme.sp(COMPACT_WIDTHS.x), UiTheme.sp(COMPACT_WIDTHS.y)) if _compact else WIDTH
	var left := maxf(edge if _compact else 100.0, left_limit)
	var right := view.x - wide - edge if _compact else view.x - 700.0
	_settle(right if on_right else left, wide, top, bottom)


## Place la fiche au milieu de la vue parcelle.
func fit_center(view: Vector2, top: float, bottom: float) -> void:
	if not visible:
		return
	var wide := minf(UiTheme.sp(COMPACT_CENTER), view.x - UiTheme.sp(12)) if _compact else WIDTH
	_settle((view.x - wide) * 0.5, wide, top, bottom)


func _settle(left: float, wide: float, top: float, bottom: float) -> void:
	var start := top + UiTheme.sp(4) if _compact else TOP
	var tallest := bottom - UiTheme.sp(4) - start if _compact else minf(TALLEST, bottom - 20.0 - start)
	custom_minimum_size.x = wide
	var inner := _scroll.get_child(0) as Control
	var needed := get_combined_minimum_size().y + inner.get_combined_minimum_size().y
	size = Vector2(wide, minf(needed, tallest))
	position = Vector2(left, start).round()
