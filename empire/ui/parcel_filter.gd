class_name ParcelFilter
extends Control
## Bouton « Filtrer » sous le sélecteur continental : liste déroulante à trois onglets (État, Type, Rareté) qui choisit
## ce qui reste affiché sur la carte. Ne décide de rien : émet `changed` avec ce qui est masqué, la carte le cache.
## filtres = {"state": {id: true}, "family": {id: true}, "rarity": {id: true}} (seuls les éléments masqués sont présents).

signal changed(filters: Dictionary)
signal continent_step(direction: int)
signal opened()

## [id d'état (celui de la carte), libellé, couleur du repère] — mêmes couleurs que la légende de la carte.
const STATES: Array = [
	["owned", "À toi", UiTheme.GOLD],
	["buyable", "Achetable", UiTheme.GREEN],
	["auction", "Enchère", UiTheme.ORANGE],
	["locked", "Verrouillé", Color("#6b7785")],
]
const RARITIES: Array = ["S", "A", "B", "C", "D", "E", "F", "G", "H"]
const TABS: Array = [["state", "État"], ["family", "Type"], ["rarity", "Rareté"]]

var _hidden: Dictionary = {"state": {}, "family": {}, "rarity": {}}
var _families: Array = []   # [[id, libellé, couleur]] fourni par main.gd (types de parcelle du jeu)
var _tab: String = "state"
var _empty_results := false
var _continent_row := HBoxContainer.new()
var _continent_title: Label
var _possessions: Label
var _list_box := VBoxContainer.new()
var _button: Button
var _catcher: Control
var _panel: PanelContainer
var _tab_buttons: Dictionary = {}   # onglet -> Button
var _pages: Dictionary = {}         # onglet -> GridContainer
var _rows: Dictionary = {}          # "onglet:id" -> {"button", "mark", "label", "text"}
var _all: Button
var _h: float = 52.0
var _w: float = 300.0
var _last_layout := Vector4(-1, -1, -1, -1)
var top_provider: Callable = Callable()   # → bas (px écran) de la barre du haut du HUD : le bouton ne passe jamais dessous


## Une parcelle est-elle masquée par ces filtres ? Règle unique, partagée par la carte (dessin, toucher) et main.gd (compteurs).
## `state` : "owned" | "buyable" | "auction" | "locked" | "" (inconnu : jamais masqué par l'état).
## Masquée si son état ou sa rareté est masqué, ou si tous ses types (famille, et seconde famille s'il y en a une) le sont.
static func hides(filters: Dictionary, state: String, rarity: String, family: String, family2: String) -> bool:
	if filters.is_empty():
		return false
	if state != "" and (filters.get("state", {}) as Dictionary).has(state):
		return true
	if (filters.get("rarity", {}) as Dictionary).has(rarity):
		return true
	var fam: Dictionary = filters.get("family", {})
	return fam.has(family) and (family2 == "" or fam.has(family2))


## Case à cocher dessinée : carré plein (couleur d'accent) avec une coche quand l'élément est affiché, carré vide sinon.
class Box extends Control:
	var on: bool = true

	func _draw() -> void:
		var s: float = minf(size.x, size.y)
		var rect := Rect2((size - Vector2(s, s)) * 0.5, Vector2(s, s))
		if on:
			draw_style_box(UiTheme.a_box(UiTheme.A_ACTION, UiTheme.A_ACTION.darkened(0.35), 0, 4, 0), rect)
			var a: Vector2 = rect.position + Vector2(s * 0.24, s * 0.52)
			var b: Vector2 = rect.position + Vector2(s * 0.43, s * 0.70)
			var c: Vector2 = rect.position + Vector2(s * 0.78, s * 0.30)
			draw_polyline(PackedVector2Array([a, b, c]), UiTheme.A_BG, maxf(3.0, s * 0.14), true)
		else:
			draw_style_box(UiTheme.a_box(Color(UiTheme.A_BG, 0.0), UiTheme.A_SOFT, 0, 4, 0), rect)


## Repère d'une ligne : disque + anneau (état, type) ou badge de rareté ; plein quand l'élément est affiché, estompé sinon.
class Mark extends Control:
	var color: Color = Color.WHITE
	var letter: String = ""   # non vide : badge de rareté
	var on: bool = true

	func _draw() -> void:
		if letter != "":
			var bs: float = minf(size.x, size.y)
			var rect := Rect2((size - Vector2(bs, bs)) * 0.5, Vector2(bs, bs))
			draw_style_box(WorldMapView.rarity_box(letter, 1.0 if on else 0.3), rect)
			var font: Font = UiTheme.bold_font()
			var fs: int = int(bs * 0.62)
			var pos := Vector2(rect.position.x, rect.position.y + bs * 0.5 + fs * 0.35)
			draw_string_outline(font, pos, letter, HORIZONTAL_ALIGNMENT_CENTER, bs, fs, 4, Color("#0a1226", 1.0 if on else 0.3))
			draw_string(font, pos, letter, HORIZONTAL_ALIGNMENT_CENTER, bs, fs, Color(1, 1, 1, 1.0 if on else 0.4))
			return
		var r: float = minf(size.x, size.y) * 0.5 - 2.0
		var c: Vector2 = size * 0.5
		draw_circle(c, r, Color(color, 0.35 if on else 0.0))
		draw_arc(c, r, 0.0, TAU, 24, Color(color, 1.0 if on else 0.55), 3.0, true)


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	var compact: bool = UiTheme.compact_mode()
	_h = maxf(52.0, UiTheme.tap())
	_w = maxf(300.0, UiTheme.fs(300, 190))
	_button = Button.new()
	_button.name = "ParcelFilterButton"
	_button.focus_mode = Control.FOCUS_ALL
	_button.custom_minimum_size = Vector2(_w, _h)
	UiTheme.atlas_button(_button, "secondary", _h, UiTheme.fs(22, 14))
	_button.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_button.anchor_left = 0.5
	_button.anchor_right = 0.5
	_button.offset_left = -_w * 0.5
	_button.offset_right = _w * 0.5
	_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_button.pressed.connect(func() -> void:
		if _empty_results:
			show_all()
		else:
			toggle())
	add_child(_button)
	var chevron: UiIcon = UiIcon.make(UiIcon.Kind.DOWN, _h * 0.5)   # pictogramme dessiné, pas un glyphe de police
	chevron.name = "Chevron"
	chevron.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	chevron.offset_left = -_h * 0.5 - 12.0
	chevron.offset_right = -12.0
	chevron.offset_top = -_h * 0.25
	chevron.offset_bottom = _h * 0.25
	_button.add_child(chevron)
	# Fond transparent : un appui à côté de la liste la ferme sans rien faire d'autre.
	_catcher = Control.new()
	_catcher.name = "FilterCatcher"
	_catcher.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	_catcher.gui_input.connect(func(ev: InputEvent) -> void:
		if (ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed) or (ev is InputEventScreenTouch and (ev as InputEventScreenTouch).pressed):
			close()
			accept_event())
	_catcher.hide()
	add_child(_catcher)
	move_child(_catcher, 0)   # sous le bouton : il reste cliquable (ouvre / referme)
	_panel = PanelContainer.new()
	_panel.name = "ParcelFilterList"
	var face := UiTheme.window_frame(UiTheme.fs(10, 6) / 10.0)
	face.set_content_margin_all(UiTheme.fs(14, 8))
	_panel.add_theme_stylebox_override("panel", face)
	_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_panel.anchor_left = 0.5
	_panel.anchor_right = 0.5
	var pw: float = 2.0 * UiTheme.fs(300, 128) + UiTheme.sp(12) if compact else 780.0
	_panel.offset_left = -pw * 0.5
	_panel.offset_right = pw * 0.5
	_panel.grow_vertical = Control.GROW_DIRECTION_END
	_panel.hide()
	add_child(_panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UiTheme.touch_scroll(scroll)
	_panel.add_child(scroll)
	var box := _list_box
	box.size_flags_horizontal = SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", UiTheme.sp(4))
	scroll.add_child(box)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", UiTheme.sp(4))
	box.add_child(tabs)
	for t: Array in TABS:
		var tb := Button.new()
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.custom_minimum_size = Vector2(0, _h)
		tb.clip_text = true
		var tab_id: String = str(t[0])
		tb.pressed.connect(func() -> void: _show_tab(tab_id))
		tabs.add_child(tb)
		_tab_buttons[tab_id] = tb
	for t: Array in TABS:
		var grid := GridContainer.new()
		grid.columns = 5 if str(t[0]) == "rarity" else 2   # raretés : simples badges (S…H) sur deux rangées
		grid.add_theme_constant_override("h_separation", UiTheme.sp(4))
		grid.add_theme_constant_override("v_separation", UiTheme.sp(4))
		box.add_child(grid)
		_pages[str(t[0])] = grid
	for s: Array in STATES:
		_add_row("state", str(s[0]), str(s[1]), s[2], "")
	for r: String in RARITIES:
		_add_row("rarity", r, "Rareté %s" % r, WorldMapView.RARITY_COLORS.get(r, Color.GRAY), r)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", UiTheme.sp(4))
	box.add_child(actions)
	_all = Button.new()
	_all.text = "Tout afficher"
	UiTheme.atlas_button(_all, "secondary", _h, UiTheme.fs(20, 14))
	_all.pressed.connect(show_all)
	var buyable := Button.new()
	buyable.text = "Achetables"
	UiTheme.atlas_button(buyable, "primary", _h, UiTheme.fs(20, 14))
	buyable.pressed.connect(only_buyable)
	for action: Button in [_all, buyable]:
		action.alignment = HORIZONTAL_ALIGNMENT_CENTER
		action.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		actions.add_child(action)
	_build_continent_row()
	_show_tab("state")
	_refresh()


func _build_continent_row() -> void:
	_continent_row.name = "ContinentSelector"
	_continent_row.mouse_filter = MOUSE_FILTER_IGNORE
	_continent_row.set_anchors_preset(PRESET_CENTER_TOP)
	_continent_row.grow_horizontal = GROW_DIRECTION_BOTH
	_continent_row.add_theme_constant_override("separation", UiTheme.fs(18, 8))
	add_child(_continent_row)
	_continent_row.hide()
	_continent_row.add_child(_continent_arrow(-1))

	var plaque := PanelContainer.new()
	plaque.mouse_filter = MOUSE_FILTER_IGNORE
	var face := UiTheme.a_box(Color(UiTheme.NAVY_DARK, 0.96), UiTheme.OUTLINE, 2, UiTheme.fs(20, 12), UiTheme.sp(8))
	face.content_margin_top = UiTheme.sp(2)
	face.content_margin_bottom = UiTheme.sp(2)
	plaque.add_theme_stylebox_override("panel", face)
	plaque.custom_minimum_size = Vector2(UiTheme.fs(344, 195), UiTheme.fs(82, 46))
	_continent_row.add_child(plaque)
	var lines := VBoxContainer.new()
	lines.mouse_filter = MOUSE_FILTER_IGNORE
	lines.alignment = BoxContainer.ALIGNMENT_CENTER
	lines.add_theme_constant_override("separation", 0)
	plaque.add_child(lines)
	var heading := HBoxContainer.new()
	heading.mouse_filter = MOUSE_FILTER_IGNORE
	heading.alignment = BoxContainer.ALIGNMENT_CENTER
	heading.add_theme_constant_override("separation", UiTheme.fs(14, 7))
	lines.add_child(heading)
	var globe := TextureRect.new()
	globe.texture = preload("res://empire/atlas/navigation/globe_continent.webp")
	globe.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	globe.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	globe.custom_minimum_size = Vector2.ONE * UiTheme.fs(44, 25)
	globe.mouse_filter = MOUSE_FILTER_IGNORE
	heading.add_child(globe)
	_continent_title = UiTheme.a_label("", UiTheme.fs(32, 18), UiTheme.A_TEXT, true)
	heading.add_child(_continent_title)
	_possessions = UiTheme.a_label("", UiTheme.fs(19, 11), UiTheme.A_TEXT)
	_possessions.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lines.add_child(_possessions)
	_continent_row.add_child(_continent_arrow(1))


func _continent_arrow(direction: int) -> Button:
	var button := Button.new()
	button.name = "Previous" if direction < 0 else "Next"
	button.accessibility_name = "Continent précédent" if direction < 0 else "Continent suivant"
	button.tooltip_text = button.accessibility_name
	button.size_flags_vertical = SIZE_SHRINK_CENTER
	button.custom_minimum_size = Vector2(UiTheme.fs(80, 46), UiTheme.fs(66, 39))
	UiTheme.atlas_button(button, "secondary", UiTheme.tap(), 0)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		var face := button.get_theme_stylebox(state) as StyleBoxFlat
		face.set_corner_radius_all(UiTheme.fs(16, 10))
	button.icon = preload("res://empire/atlas/pictogrammes/left.svg") if direction < 0 else preload("res://empire/atlas/pictogrammes/right.svg")
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.add_theme_constant_override("icon_max_width", UiTheme.fs(52, 29))
	button.pressed.connect(continent_step.emit.bind(direction))
	return button


func set_continent(title: String, parcels: int, companies: int) -> void:
	_continent_title.text = title
	_possessions.text = "%d parcelle%s · %d entreprise%s" % [
		parcels, "s" if parcels > 1 else "", companies, "s" if companies > 1 else ""]
	var show_selector := not title.is_empty()
	if _continent_row.visible != show_selector:
		_continent_row.visible = show_selector
		_size_filter_button()
	_place()


## Types de parcelle proposés (onglet Type) : [[id, libellé, couleur], …]. Appelé une fois par main.gd (données du jeu).
func set_families(list: Array) -> void:
	_families = list
	var grid: GridContainer = _pages["family"]
	for c in grid.get_children():
		grid.remove_child(c)
		c.queue_free()
	for k in _rows.keys():
		if str(k).begins_with("family:"):
			_rows.erase(k)
	for f: Array in list:
		_add_row("family", str(f[0]), str(f[1]), f[2], "")
	_refresh()


func _add_row(tab: String, id: String, text: String, color: Color, letter: String) -> void:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, _h)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	UiTheme.atlas_button(b, "secondary", _h, UiTheme.fs(22, 14))
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 12)
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mark := Mark.new()
	mark.color = color
	mark.letter = letter
	mark.custom_minimum_size = Vector2(_h * (0.62 if letter != "" else 0.46), _h * (0.62 if letter != "" else 0.46))
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(mark)
	var label: Label = UiTheme.a_label(letter if letter != "" else text, UiTheme.fs(20, 14), UiTheme.A_TEXT)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(label)
	var box := Box.new()
	box.custom_minimum_size = Vector2(_h * 0.42, _h * 0.42)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(box)
	if letter != "":   # le badge porte déjà la lettre : cellule centrée, sans texte ni case (le fond et le badge disent l'état)
		label.visible = false
		box.visible = false
		row.alignment = BoxContainer.ALIGNMENT_CENTER
	b.add_child(row)
	b.pressed.connect(func() -> void: _toggle(tab, id))
	(_pages[tab] as GridContainer).add_child(b)
	_rows["%s:%s" % [tab, id]] = {"button": b, "mark": mark, "label": label, "box": box, "text": text, "letter": letter}


func _show_tab(tab: String) -> void:
	_tab = tab
	for t: String in _pages:
		(_pages[t] as GridContainer).visible = t == tab
	_refresh()


func _toggle(tab: String, id: String) -> void:
	var set: Dictionary = _hidden[tab]
	if set.has(id):
		set.erase(id)
	else:
		set[id] = true
	_refresh()
	changed.emit(hidden())


func only_buyable() -> void:
	set_hidden({"state": ["owned", "auction", "locked"]})
	close()


func show_all() -> void:
	if hidden_count() == 0:
		return
	for t: String in _hidden:
		(_hidden[t] as Dictionary).clear()
	_refresh()
	changed.emit(hidden())


## Masque exactement ces éléments : {"state": […], "family": […], "rarity": […]} (outils de capture, tests).
func set_hidden(spec: Dictionary) -> void:
	for t: String in _hidden:
		var set: Dictionary = _hidden[t]
		set.clear()
		for id in spec.get(t, []):
			set[str(id)] = true
	_refresh()
	changed.emit(hidden())


func hidden() -> Dictionary:
	var out: Dictionary = {}
	for t: String in _hidden:
		out[t] = (_hidden[t] as Dictionary).duplicate()
	return out


func hidden_count() -> int:
	var n: int = 0
	for t: String in _hidden:
		n += (_hidden[t] as Dictionary).size()
	return n


func _total(tab: String) -> int:
	match tab:
		"state":
			return STATES.size()
		"family":
			return _families.size()
	return RARITIES.size()


func _refresh() -> void:
	for key: String in _rows:
		var r: Dictionary = _rows[key]
		var parts: PackedStringArray = key.split(":")
		var on: bool = not (_hidden[parts[0]] as Dictionary).has(parts[1])
		(r["mark"] as Mark).on = on
		(r["mark"] as Mark).queue_redraw()
		(r["box"] as Box).on = on
		(r["box"] as Box).queue_redraw()
		(r["label"] as Label).add_theme_color_override("font_color", Color.WHITE if on else Color(UiTheme.A_SOFT, 0.6))
		# Affiché : fond teinté d'accent + liseré d'accent + coche pleine. Masqué : fond sombre, texte grisé, case vide.
		var rb: Button = r["button"]
		var on_fill: StyleBoxFlat = UiTheme.a_box(Color(UiTheme.A_ACTION, 0.24), Color(UiTheme.A_ACTION, 0.75), 0, UiTheme.sp(6), 0)
		var off_fill: StyleBoxFlat = UiTheme.a_box(Color(UiTheme.A_BG, 0.55), Color(UiTheme.A_BORDER, 0.6), 0, UiTheme.sp(6), 0)
		for sname in ["normal", "pressed"]:
			rb.add_theme_stylebox_override(sname, on_fill if on else off_fill)
		var hv: StyleBoxFlat = (on_fill if on else off_fill).duplicate()
		hv.bg_color = hv.bg_color.lightened(0.12)
		rb.add_theme_stylebox_override("hover", hv)
		(r["button"] as Button).accessibility_name = "%s : %s" % [str(r["text"]), "affiché" if on else "masqué"]
		(r["button"] as Button).tooltip_text = "Cliquer pour %s" % ("masquer" if on else "afficher")
	for t: Array in TABS:
		var tab: String = str(t[0])
		var tb: Button = _tab_buttons[tab]
		var off: int = (_hidden[tab] as Dictionary).size()
		var total: int = _total(tab)
		tb.text = str(t[1]) if off == 0 else "%s · %d/%d" % [str(t[1]), total - off, total]
		UiTheme.atlas_button(tb, "secondary", _h, UiTheme.fs(20, 14))
		tb.alignment = HORIZONTAL_ALIGNMENT_CENTER
		if tab == _tab:
			var lit := UiTheme.a_box(Color("#324156"), Color.TRANSPARENT, 0, UiTheme.sp(6), 0)
			lit.border_color = UiTheme.GOLD
			lit.border_width_bottom = maxi(2, UiTheme.fs(4, 2))
			for state: String in ["normal", "hover", "pressed"]:
				tb.add_theme_stylebox_override(state, lit)
			tb.add_theme_color_override("font_color", UiTheme.GOLD)
			tb.add_theme_color_override("font_hover_color", UiTheme.GOLD)
		tb.accessibility_name = "Filtrer par %s" % str(t[1]).to_lower() + ("" if off == 0 else ", %d masqués" % off)
	_refresh_caption()


func show_empty_results(empty: bool) -> void:
	if empty != _empty_results:
		_empty_results = empty
		_refresh_caption()


func _refresh_caption() -> void:
	var n: int = hidden_count()
	_button.text = "Filtrer les parcelles" if n == 0 else "Filtre actif · %d masqué%s" % [n, "s" if n > 1 else ""]
	_button.add_theme_color_override("font_color", UiTheme.A_TEXT if n == 0 else UiTheme.A_FOCUS)
	_button.accessibility_name = "Filtrer les parcelles" + ("" if n == 0 else ", filtre actif")
	if n > 0 and _empty_results:
		_button.text = "Aucun résultat · Effacer"
		_button.accessibility_name = "Aucun résultat. Effacer le filtre"
	_all.disabled = n == 0
	_size_filter_button()


func _size_filter_button() -> void:
	var font_size := UiTheme.fs(18, 13) if _continent_row.visible else UiTheme.fs(22, 14)
	var width := _w
	var height := _h
	if _continent_row.visible:
		var text_width := UiTheme.bold_font().get_string_size(_button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		width = maxf(UiTheme.fs(178, 136), text_width + _h * 0.5 + 44.0)
		height = maxf(40.0, UiTheme.tap())
	_button.add_theme_font_size_override("font_size", font_size)
	_button.custom_minimum_size = Vector2(width, height)
	_button.offset_left = -width * 0.5
	_button.offset_right = width * 0.5


func button_bottom() -> float:
	return _button.get_global_rect().end.y


## Bord droit du sélecteur de continent, en coordonnées du viewport.
func header_end() -> float:
	return _continent_row.get_global_rect().end.x


func is_open() -> bool:
	return _panel.visible


func toggle() -> void:
	if _panel.visible:
		close()
	else:
		_panel.show()
		_place()
		_catcher.show()
		opened.emit()


func open_tab(tab: String) -> void:
	if _pages.has(tab):
		_show_tab(tab)


func close() -> bool:
	if not _panel.visible:
		return false
	_panel.hide()
	_catcher.hide()
	return true


## Le filtre reste disponible sur la carte, du monde aux parcelles.
func set_available(on: bool) -> void:
	visible = on
	set_process(on)
	if on:
		_place()
	else:
		close()


func _process(_dt: float) -> void:
	_place()


func _place() -> void:
	var top := 8.0
	if top_provider.is_valid():
		top += maxf(0.0, float(top_provider.call()) - global_position.y + UiTheme.sp(6))
	var row_size := _continent_row.get_combined_minimum_size() if _continent_row.visible else Vector2.ZERO
	var button_height := _button.get_combined_minimum_size().y
	var layout := Vector4(top, row_size.x, row_size.y, button_height)
	if layout != _last_layout:
		_last_layout = layout
		if _continent_row.visible:
			_continent_row.offset_left = -row_size.x * 0.5
			_continent_row.offset_right = row_size.x * 0.5
			_continent_row.offset_top = top
			_continent_row.offset_bottom = top + row_size.y
			top += row_size.y + UiTheme.sp(5)
		_button.offset_top = top
		_button.offset_bottom = top + button_height
	if _panel.visible:
		var list_top := _button.offset_bottom + UiTheme.sp(4)
		var content_height := _list_box.get_combined_minimum_size().y + _panel.get_theme_stylebox("panel").get_minimum_size().y
		var list_bottom := minf(size.y - UiTheme.sp(6), list_top + content_height)
		if _panel.offset_top != list_top or _panel.offset_bottom != list_bottom:
			_panel.offset_top = list_top
			_panel.offset_bottom = list_bottom
