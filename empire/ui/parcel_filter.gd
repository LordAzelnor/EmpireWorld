class_name ParcelFilter
extends Control
## Filtre latéral, indépendant du sélecteur continental. Panneau à trois onglets (État, Type, Rareté) qui choisit
## ce qui reste affiché sur la carte. Ne décide de rien : émet `changed` avec ce qui est masqué, la carte le cache.
## filtres = {"state": {id: true}, "family": {id: true}, "rarity": {id: true}} (seuls les éléments masqués sont présents).

signal changed(filters: Dictionary)
signal continent_step(direction: int)
signal closed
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
var _choices := VBoxContainer.new()
var _scroll := ScrollContainer.new()
var _button: Button
var _catcher: Button
var _panel: PanelContainer
var _tab_buttons: Dictionary = {}   # onglet -> Button
var _pages: Dictionary = {}         # onglet -> GridContainer
var _rows: Dictionary = {}          # "onglet:id" -> {"button", "mark", "label", "text"}
var _all: Button
var _h: float = 52.0
var shortcuts: Control
var shop: Control
var _badge := Label.new()
var _header_bottom := 0.0
var _last_layout := []
var top_provider: Callable
var bottom_provider: Callable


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
	_h = maxf(52.0, UiTheme.tap())
	_button = Button.new()
	_button.name = "ParcelFilterButton"
	_button.focus_mode = Control.FOCUS_ALL
	_button.toggle_mode = true
	_button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_button.tooltip_text = "Filtrer les parcelles"
	_button.draw.connect(_draw_funnel)
	_badge.mouse_filter = MOUSE_FILTER_IGNORE
	_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_badge.add_theme_font_override("font", UiNight.font(UiNight.SEMI))
	_badge.add_theme_color_override("font_color", UiNight.INK)
	_button.add_child(_badge)
	_button.pressed.connect(func() -> void:
		if _empty_results:
			_button.set_pressed_no_signal(_panel.visible)
			show_all()
		else:
			toggle())
	add_child(_button)
	# Fond transparent : un appui à côté de la liste la ferme sans rien faire d'autre.
	_catcher = Button.new()
	_catcher.name = "FilterCatcher"
	_catcher.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_catcher.mouse_force_pass_scroll_events = false
	_catcher.focus_mode = FOCUS_NONE
	# Attendre la fin du geste, y compris si un toucher génère un clic émulé.
	_catcher.flat = true
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		_catcher.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	_catcher.pressed.connect(close)
	_catcher.hide()
	add_child(_catcher)
	move_child(_catcher, 0)   # sous le bouton : il reste cliquable (ouvre / referme)
	_panel = PanelContainer.new()
	_panel.name = "ParcelFilterList"
	var face := UiTheme.window_frame(UiTheme.fs(10, 6) / 10.0)
	face.set_content_margin_all(UiTheme.fs(14, 8))
	if UiTheme.compact_mode():
		face.content_margin_top = UiTheme.sp(4)
		face.content_margin_bottom = UiTheme.sp(4)
	_panel.add_theme_stylebox_override("panel", face)
	_panel.hide()
	add_child(_panel)
	var box := _list_box
	var gap := UiTheme.sp(2 if UiTheme.compact_mode() else 4)
	box.add_theme_constant_override("separation", gap)
	_panel.add_child(box)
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
	# Dans une région basse, seules les options défilent. Onglets et actions restent accessibles.
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	UiTheme.touch_scroll(_scroll)
	box.add_child(_scroll)
	_choices.size_flags_horizontal = SIZE_EXPAND_FILL
	_scroll.add_child(_choices)
	for t: Array in TABS:
		var grid := GridContainer.new()
		grid.columns = 5 if str(t[0]) == "rarity" else 2   # raretés : simples badges (S…H) sur deux rangées
		grid.add_theme_constant_override("h_separation", UiTheme.sp(4))
		grid.add_theme_constant_override("v_separation", gap)
		_choices.add_child(grid)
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
	move_child(_continent_row, 0)
	_show_tab("state")
	_refresh()


func _build_continent_row() -> void:
	_continent_row.name = "ContinentSelector"
	_continent_row.mouse_filter = MOUSE_FILTER_IGNORE
	_continent_row.set_anchors_preset(PRESET_CENTER_TOP)
	_continent_row.grow_horizontal = GROW_DIRECTION_BOTH
	var tight := UiTheme.compact_mode() and UiTheme.window_size().x <= 720
	_continent_row.add_theme_constant_override("separation", UiTheme.sp(3) if tight else UiTheme.fs(18, 8))
	add_child(_continent_row)
	_continent_row.hide()
	_continent_row.add_child(_continent_arrow(-1))

	var plaque := PanelContainer.new()
	plaque.mouse_filter = MOUSE_FILTER_IGNORE
	var face := UiTheme.a_box(Color(UiTheme.NAVY_DARK, 0.96), UiTheme.OUTLINE, 2, UiTheme.fs(20, 12), UiTheme.sp(8))
	face.content_margin_top = UiTheme.sp(2)
	face.content_margin_bottom = UiTheme.sp(2)
	plaque.add_theme_stylebox_override("panel", face)
	plaque.custom_minimum_size = Vector2(UiTheme.sp(174), UiTheme.sp(44)) if tight else Vector2(UiTheme.fs(344, 195), UiTheme.fs(82, 46))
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
	_continent_title = UiTheme.a_label("", UiTheme.sp(14) if tight else UiTheme.fs(32, 18), UiTheme.A_TEXT, true)
	heading.add_child(_continent_title)
	_possessions = UiTheme.a_label("", UiTheme.sp(11) if tight else UiTheme.fs(19, 11), UiTheme.A_TEXT)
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
	if UiTheme.compact_mode() and UiTheme.window_size().x <= 720:
		button.expand_icon = true
		button.custom_minimum_size = Vector2.ONE * UiTheme.tap()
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
	_scroll.scroll_vertical = 0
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
	_badge.visible = n > 0
	_badge.text = str(n) if n else ""
	_button.accessibility_name = "Filtrer les parcelles"
	if n:
		_button.accessibility_name += ", %d critères masqués" % n
		if _empty_results:
			_button.accessibility_name += ". Aucun résultat. Effacer le filtre"
	_all.disabled = n == 0


func _draw_funnel() -> void:
	var points := PackedVector2Array([Vector2(12, 13), Vector2(32, 13), Vector2(32, 15),
		Vector2(24, 24), Vector2(24, 30), Vector2(20, 32), Vector2(20, 24), Vector2(12, 15), Vector2(12, 13)])
	var k := _button.size.x / 44.0
	for i in points.size():
		points[i] *= k
	_button.draw_polyline(points, UiNight.INK if _button.button_pressed else UiNight.GOLD_LIGHT, 2 * k, true)


func _dress_button(unit: float) -> void:
	var side := 44 * unit
	_button.custom_minimum_size = Vector2.ONE * side
	_button.size = _button.custom_minimum_size
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		var shape := UiNight.box(UiNight.BAR_TOP[0], 8 * unit)
		shape.set_border_width_all(maxi(1, roundi(unit)))
		shape.border_color = UiNight.FRAME
		if state == "focus":
			shape = UiNight.focus(unit, 8 * unit)
			shape.set_expand_margin_all(0)
		elif state == "hover":
			shape.bg_color = UiNight.BAR_TOP[0].lerp(UiNight.GOLD, 0.1)
			shape.border_color = UiNight.GOLD_LIGHT
		elif state != "normal":
			shape.bg_color = UiNight.GOLD_LIGHT
		_button.add_theme_stylebox_override(state, shape)
	_badge.add_theme_stylebox_override("normal", UiNight.box(UiNight.GOLD_LIGHT, 9 * unit))
	_badge.add_theme_font_size_override("font_size", roundi(10 * unit))
	_badge.size = Vector2.ONE * 16 * unit
	_badge.position = Vector2(side - _badge.size.x, 0)


## Limite haute de la carte, indépendante du bouton latéral.
func button_bottom() -> float:
	return _header_bottom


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
		_button.set_pressed_no_signal(true)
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
	_button.set_pressed_no_signal(false)
	_catcher.hide()
	closed.emit()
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
	if not is_inside_tree():
		return
	var view := get_viewport_rect().size
	var safe := UiTheme.safe_rect(view)
	var unit := maxf(UiNight.pixel(), UiTheme.tap() / 44.0)
	var top := float(top_provider.call()) if top_provider.is_valid() else safe.position.y
	var row := _continent_row.get_combined_minimum_size() if _continent_row.visible else Vector2.ZERO
	var obstacles := []
	if is_instance_valid(shortcuts) and shortcuts.is_visible_in_tree():
		for item: Control in shortcuts.get_children():
			if item.visible:
				obstacles.append(item.get_global_rect())
	if is_instance_valid(shop) and shop.is_visible_in_tree():
		obstacles.append(shop.get_global_rect())
	var layout := [view, safe, UiTheme.window_cutouts(), unit, global_position, top, row, obstacles]
	if layout != _last_layout:
		if _last_layout.is_empty() or _last_layout[3] != unit:
			_dress_button(unit)
		_last_layout = layout.duplicate(true)
		_header_bottom = top
		if _continent_row.visible:
			var y: float = top + (UiTheme.sp(2) if UiTheme.compact_mode() and UiTheme.window_size().y <= 320 else UiTheme.sp(6) + 8.0)
			_continent_row.offset_left = -row.x * 0.5
			_continent_row.offset_right = row.x * 0.5
			_continent_row.offset_top = y - global_position.y
			_continent_row.offset_bottom = _continent_row.offset_top + row.y
			_header_bottom = y + row.y
		var cy := safe.get_center().y
		var band := UiTheme.row_area(view, safe, cy - _button.size.y / 2, cy + _button.size.y / 2)
		var right := minf(view.x - 6 * unit, band.end.x)
		var target := Rect2(Vector2(right - _button.size.x, cy - _button.size.y / 2), _button.size)
		_button.global_position = target.position
	if _panel.visible:
		var margin := 6 * unit
		var right := _button.global_position.x - margin
		var gap := unit if UiTheme.compact_mode() and UiTheme.window_size().y <= 320 else 2 * unit
		var first := maxf(safe.position.y + margin, _header_bottom + gap)
		var last := minf(safe.end.y - margin, float(bottom_provider.call()) - gap) if bottom_provider.is_valid() else safe.end.y - margin
		var preferred := _list_box.get_combined_minimum_size().y + _choices.get_combined_minimum_size().y
		var height := minf(last - first, preferred + _panel.get_theme_stylebox("panel").get_minimum_size().y)
		var y := clampf(safe.get_center().y - height * 0.5, first, last - height)
		for obstacle: Rect2 in obstacles:
			if obstacle.end.y > y and obstacle.position.y < y + height:
				right = minf(right, obstacle.position.x - margin)
		var width := minf(right - safe.position.x - margin, 342 * unit if UiTheme.compact_mode() else 780.0)
		_panel.size = Vector2(width, height)
		_panel.global_position = Vector2(right - width, y)
