class_name ParcelFilter
extends Control
## Bouton « Filtrer » sous la légende de la vue région : liste déroulante qui choisit quels états de parcelles sont affichés
## (À toi, Achetable, Enchère, Verrouillé). Ne décide de rien : émet `changed` avec les états masqués, la carte les cache.

signal changed(hidden: Dictionary)

## [id d'état (celui de la carte), libellé, couleur du repère] — mêmes couleurs que la légende de la carte.
const OPTIONS: Array = [
	["owned", "À toi", UiTheme.GOLD],
	["buyable", "Achetable", UiTheme.GREEN],
	["auction", "Enchère", UiTheme.ORANGE],
	["locked", "Verrouillé", Color("#6b7785")],
]
const TOP: float = 170.0   # juste sous la légende dessinée par la carte (y 116 + 46) 

var _hidden: Dictionary = {}
var _button: Button
var _catcher: Control
var _panel: PanelContainer
var _rows: Dictionary = {}   # état -> {"button": Button, "dot": Control, "label": Label}
var _all: Button
var _h: float = 52.0
var _w: float = 300.0
var _top: float = -1.0
var top_provider: Callable = Callable()   # → bas (px écran) de la barre du haut du HUD : le bouton ne passe jamais dessous


## Repère d'état : disque + anneau comme dans la légende ; plein quand l'état est affiché, creux quand il est masqué.
class Dot extends Control:
	var color: Color = Color.WHITE
	var on: bool = true

	func _draw() -> void:
		var r: float = minf(size.x, size.y) * 0.5 - 2.0
		var c: Vector2 = size * 0.5
		draw_circle(c, r, Color(color, 0.35 if on else 0.0))
		draw_arc(c, r, 0.0, TAU, 24, Color(color, 1.0 if on else 0.55), 3.0, true)


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	var h: float = maxf(52.0, UiTheme.tap())
	var w: float = maxf(300.0, UiTheme.fs(300, 150))
	_h = h
	_w = w
	_button = Button.new()
	_button.name = "ParcelFilterButton"
	_button.focus_mode = Control.FOCUS_ALL
	_button.custom_minimum_size = Vector2(w, h)
	UiTheme.atlas_button(_button, "secondary", h, UiTheme.fs(22, 14))
	_button.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_button.anchor_left = 0.5
	_button.anchor_right = 0.5
	_button.offset_left = -w * 0.5
	_button.offset_right = w * 0.5
	_button.offset_top = TOP + 8.0
	_button.offset_bottom = TOP + 8.0 + h
	_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_button.pressed.connect(toggle)
	add_child(_button)
	var chevron: UiIcon = UiIcon.make(UiIcon.Kind.DOWN, h * 0.5)   # pictogramme dessiné, pas un glyphe de police
	chevron.name = "Chevron"
	chevron.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	chevron.offset_left = -h * 0.5 - 12.0
	chevron.offset_right = -12.0
	chevron.offset_top = -h * 0.25
	chevron.offset_bottom = h * 0.25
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
	_panel.add_theme_stylebox_override("panel", UiTheme.a_box(UiTheme.A_BG, UiTheme.A_BORDER, 2, 4, UiTheme.sp(8)))
	_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_panel.anchor_left = 0.5
	_panel.anchor_right = 0.5
	var pw: float = 2.0 * UiTheme.fs(300, 128) + UiTheme.sp(12) if UiTheme.compact_mode() else w   # compact : deux colonnes, plus basse, pour ne pas toucher le menu du bas
	_panel.offset_left = -pw * 0.5
	_panel.offset_right = pw * 0.5
	_panel.grow_vertical = Control.GROW_DIRECTION_END
	_panel.hide()
	add_child(_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", UiTheme.sp(4))
	_panel.add_child(box)
	var grid := GridContainer.new()
	grid.columns = 2 if UiTheme.compact_mode() else 1
	grid.add_theme_constant_override("h_separation", UiTheme.sp(4))
	grid.add_theme_constant_override("v_separation", UiTheme.sp(4))
	box.add_child(grid)
	for opt: Array in OPTIONS:
		var row: Button = _make_row(str(opt[0]), str(opt[1]), opt[2], h)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(row)
	_all = Button.new()
	_all.text = "Tout afficher"
	UiTheme.atlas_button(_all, "primary", h, UiTheme.fs(22, 14))
	_all.pressed.connect(show_all)
	box.add_child(_all)
	_refresh()


func _make_row(id: String, text: String, color: Color, h: float) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, h)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	UiTheme.atlas_button(b, "secondary", h, UiTheme.fs(22, 14))
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 12)
	row.add_theme_constant_override("separation", 14)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dot := Dot.new()
	dot.color = color
	dot.custom_minimum_size = Vector2(h * 0.46, h * 0.46)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(dot)
	var label: Label = UiTheme.a_label(text, UiTheme.fs(22, 14), UiTheme.A_TEXT)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	b.add_child(row)
	b.pressed.connect(func() -> void: _toggle_state(id))
	_rows[id] = {"button": b, "dot": dot, "label": label, "text": text}
	return b


func _toggle_state(id: String) -> void:
	if _hidden.has(id):
		_hidden.erase(id)
	else:
		_hidden[id] = true
	_refresh()
	changed.emit(_hidden.duplicate())


func show_all() -> void:
	if _hidden.is_empty():
		return
	_hidden.clear()
	_refresh()
	changed.emit(_hidden.duplicate())


## Masque exactement ces états (outils de capture, tests).
func set_hidden(states: Array) -> void:
	_hidden.clear()
	for s in states:
		_hidden[str(s)] = true
	_refresh()
	changed.emit(_hidden.duplicate())


func hidden() -> Dictionary:
	return _hidden.duplicate()


func _refresh() -> void:
	for id: String in _rows:
		var r: Dictionary = _rows[id]
		var on: bool = not _hidden.has(id)
		(r["dot"] as Dot).on = on
		(r["dot"] as Dot).queue_redraw()
		(r["label"] as Label).add_theme_color_override("font_color", UiTheme.A_TEXT if on else UiTheme.A_SOFT)
		(r["button"] as Button).accessibility_name = "%s : %s" % [str(r["text"]), "affichées" if on else "masquées"]
		(r["button"] as Button).tooltip_text = "Cliquer pour %s" % ("masquer" if on else "afficher")
	var shown: int = OPTIONS.size() - _hidden.size()
	_button.text = "Filtrer les parcelles" if _hidden.is_empty() else "Filtre actif · %d/%d" % [shown, OPTIONS.size()]
	_button.add_theme_color_override("font_color", UiTheme.A_TEXT if _hidden.is_empty() else UiTheme.A_FOCUS)
	_button.accessibility_name = "Filtrer les parcelles" + ("" if _hidden.is_empty() else ", filtre actif")
	_all.disabled = _hidden.is_empty()


func is_open() -> bool:
	return _panel.visible


func toggle() -> void:
	if _panel.visible:
		close()
	else:
		_panel.show()
		_catcher.show()


func close() -> bool:
	if not _panel.visible:
		return false
	_panel.hide()
	_catcher.hide()
	return true


## Affiché seulement quand les parcelles sont visibles (région ouverte, hors vue parcelle).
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
	var top: float = TOP
	if top_provider.is_valid():
		top = maxf(top, float(top_provider.call()) - global_position.y + UiTheme.sp(6))
	if is_equal_approx(top, _top):
		return
	_top = top
	_button.offset_top = top + 8.0
	_button.offset_bottom = top + 8.0 + _h
	_panel.offset_top = top + 8.0 + _h + 6.0
