class_name NightWindow
extends Control
## Grande fenêtre de la maquette EW-069 : titre, onglets et croix en haut, puis une colonne, ou une liste à gauche et une fiche à
## droite avec ses actions en bas. Sur PC elle tient entre les deux barres, qui restent utilisables ; sur téléphone elle prend l'écran.
## Échap et Retour passent par l'écran qui l'ouvre. Le contenu lui appartient aussi ; `refit` lui demande de le refaire quand la taille des textes change.

signal closed()
signal tab_picked(id: String)
signal refit()

const OPEN_SECONDS := 0.2
const GROUP := &"night_windows"
const Veil := preload("res://empire/ui/night_veil.gdshader")

var k := 1.0                      # unités du canevas par pixel de la maquette
var small := false                # mise en page du téléphone
var left := VBoxContainer.new()   # colonne de gauche, ou toute la largeur
var side := VBoxContainer.new()   # fiche de droite, défilante
var foot := VBoxContainer.new()   # bas de la fiche : actions toujours visibles
var close_button: Button

var _shade := ModalBackdrop.new()
var _panel := PanelContainer.new()
var _frame: UiNight.Frame
var _stack := VBoxContainer.new()
var _header: Control
var _head: Array = ["", "", [], "", "", ""]   # titre, sous-titre, onglets, onglet actif, ducats, jetons
var _head_key := []
var _columns := HBoxContainer.new()
var _left_scroll := ScrollContainer.new()
var _left_pad := MarginContainer.new()
var _aside := VBoxContainer.new()
var _side_scroll := ScrollContainer.new()
var _side_pad := MarginContainer.new()
var _foot_pad := MarginContainer.new()
var _two := false
var _fitted := []
var _rect := Rect2()
var _slide := 0.0:
	set(value):
		_slide = value
		_place()


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_shade.restrict_to_backdrop = true   # les barres restent utilisables sur PC
	_shade.panel = _panel
	_shade.dismissed.connect(closed.emit)
	add_child(_shade)
	_panel.name = "Window"
	_panel.mouse_filter = MOUSE_FILTER_STOP
	add_child(_panel)
	_stack.add_theme_constant_override("separation", 0)
	_panel.add_child(_stack)
	_columns.name = "Columns"
	_columns.size_flags_vertical = SIZE_EXPAND_FILL
	_columns.add_theme_constant_override("separation", 0)
	_stack.add_child(_columns)
	_columns.add_child(_left_scroll)
	_columns.add_child(_aside)
	_left_scroll.name = "Left"
	_left_scroll.size_flags_horizontal = SIZE_EXPAND_FILL
	_left_scroll.add_child(_left_pad)
	_left_pad.add_child(left)
	_aside.name = "Side"
	_aside.add_theme_constant_override("separation", 0)
	_aside.add_child(_side_scroll)
	_aside.add_child(_foot_pad)
	_side_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_side_scroll.add_child(_side_pad)
	_side_pad.add_child(side)
	_foot_pad.add_child(foot)
	for scroll: ScrollContainer in [_left_scroll, _side_scroll]:
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.follow_focus = true
		UiTheme.touch_scroll(scroll)
	for pad: MarginContainer in [_left_pad, _side_pad]:
		pad.size_flags_horizontal = SIZE_EXPAND_FILL
		pad.size_flags_vertical = SIZE_EXPAND_FILL
	visibility_changed.connect(_open)


func _ready() -> void:
	add_to_group(GROUP)
	_fit()
	_place()
	_open()


## Vrai quand une grande fenêtre est ouverte entre les deux barres : elles restent utilisables.
static func between_bars(tree: SceneTree) -> bool:
	return not UiNight.phone() and tree.get_nodes_in_group(GROUP).any(func(window: Control) -> bool: return window.is_visible_in_tree())


# --- Contenu -------------------------------------------------------------------------------------------

## `tabs` : [[id, texte, repère du tutoriel facultatif], …].
func setup(title: String, subtitle := "", tabs: Array = [], active := "") -> void:
	_head = [title, subtitle, tabs, active, _head[4], _head[5]]
	_fit()
	_show_header()


## Solde près de la croix, sur téléphone, là où l'on dépense ; sur PC la barre du haut le montre déjà.
func set_wallet(cash: String, tokens := "") -> void:
	if [cash, tokens] == _head.slice(4, 6):
		return
	var same: bool = cash.is_empty() == str(_head[4]).is_empty() and tokens.is_empty() == str(_head[5]).is_empty()
	for i in 2:
		_head[4 + i] = [cash, tokens][i]
		var purse := _header.find_child(["Purse", "Tokens"][i], true, false) if is_instance_valid(_header) else null
		if same and purse != null:   # même en-tête : seul le montant change
			purse.get_node("Text").text = _head[4 + i]
			_head_key[4 + i] = _head[4 + i]
	_show_header()


## Liste à gauche et fiche à droite, ou une seule colonne.
func split(two: bool) -> void:
	_two = two
	_aside.visible = two
	_place()


## `scroll` : la colonne défile ; sinon son contenu prend toute la hauteur.
func set_scrolling(scroll: bool) -> void:
	_left_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if scroll else ScrollContainer.SCROLL_MODE_DISABLED


func clear() -> void:
	for box: Control in [left, side, foot]:
		clear_box(box)


static func clear_box(box: Control) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()


func scroll_to_top(right := false) -> void:
	(_side_scroll if right else _left_scroll).scroll_vertical = 0


func title_text() -> String:
	return str(_head[0])


func tab_button(id: String) -> Button:
	for i in (_head[2] as Array).size():
		if str(_head[2][i][0]) == id:
			return _header.get_node("Tabs").get_child(i)
	return null


func _show_header() -> void:
	var key := _head.duplicate(true) + [k, small]
	if key == _head_key:
		return
	_head_key = key
	var kept := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	var had := kept != null and is_instance_valid(_header) and _header.is_ancestor_of(kept)
	if is_instance_valid(_header):
		_stack.remove_child(_header)
		_header.queue_free()
	_header = UiNight.header(_head[0], _head[1], _head[2], _head[3], tab_picked.emit, closed.emit)
	_stack.add_child(_header)
	_stack.move_child(_header, 0)
	close_button = _header.find_child("Close", true, false)
	close_button.set_meta("tut", "modal_close")
	for i in (_head[2] as Array).size():
		if _head[2][i].size() > 2:
			_header.get_node("Tabs").get_child(i).set_meta("tut", _head[2][i][2])
	for i in 2 if small else 0:
		if not str(_head[4 + i]).is_empty():
			var tools := _header.get_node("Tools") as HBoxContainer
			var purse := NightKit.coin_label(str(_head[4 + i]), 15.0 * k, UiNight.TEXT, k, [NightKit.DUCAT, NightKit.TOKEN][i])
			purse.name = ["Purse", "Tokens"][i]
			purse.size_flags_vertical = SIZE_SHRINK_CENTER
			tools.add_child(purse)
			tools.move_child(purse, tools.get_child_count() - 2)
	if had:
		close_button.grab_focus(true)


# --- Place ---------------------------------------------------------------------------------------------

func _hud() -> Node:
	return get_tree().get_first_node_in_group(&"world_navigation") if is_inside_tree() else null


## Textes et marges : à refaire seulement quand l'échelle change.
func _fit() -> void:
	k = UiNight.unit()
	small = UiNight.phone()
	var now := [k, small]
	if now == _fitted:
		return
	var first := _fitted.is_empty()
	_fitted = now
	_frame = UiNight.frame(k, false)
	_panel.add_theme_stylebox_override("panel", _frame)
	_margins(_left_pad, [14.0, 10.0, 12.0, 14.0] if small else [26.0, 20.0, 22.0, 26.0])
	_margins(_side_pad, [18.0, 10.0, 18.0, 4.0] if small else [28.0, 16.0, 28.0, 8.0])
	_margins(_foot_pad, [18.0, 6.0, 18.0, 14.0] if small else [28.0, 12.0, 28.0, 24.0])
	for box: VBoxContainer in [left, side]:
		box.add_theme_constant_override("separation", 0)
	foot.add_theme_constant_override("separation", roundi((6.0 if small else 12.0) * k))
	for scroll: ScrollContainer in [_left_scroll, _side_scroll]:
		NightKit.dress_scroll(scroll, k)
	_shade.color = Color(0.024, 0.047, 0.078, 0.62)
	if small:   # pas de flou en plein écran sur téléphone
		_shade.material = null
	else:
		var glass := ShaderMaterial.new()
		glass.shader = Veil
		glass.set_shader_parameter("tint", _shade.color)
		_shade.material = glass
	if not first:
		_show_header()
		refit.emit()


func _margins(pad: MarginContainer, sides: Array) -> void:
	for i in 4:
		pad.add_theme_constant_override(["margin_left", "margin_top", "margin_right", "margin_bottom"][i], roundi(sides[i] * k))


func _process(_delta: float) -> void:
	if is_visible_in_tree():
		_fit()
		_place()


## Place de la fenêtre : entre les barres sur PC, tout l'écran utile sur téléphone, au-dessus du clavier tactile.
func area() -> Rect2:
	var safe := UiTheme.available_rect(size)
	if small:
		return ChatDock.reserve_left(self, phone_area(size, safe, k))
	var bars := bar_limits()
	var wide := minf(1180.0 * k, minf(size.x - 200.0 * k, safe.size.x - 32.0 * k))
	return ChatDock.reserve_left(self, Rect2((size.x - wide) * 0.5, bars.x + 14.0 * k, wide, bars.y - bars.x - 28.0 * k))


## Sur téléphone, tout l'écran utile : la marge ne s'ajoute pas à celle du poinçon, le clavier n'est retiré qu'une fois.
static func phone_area(view: Vector2, safe: Rect2, unit: float) -> Rect2:
	var low := safe.position.max(Vector2(8, 6) * unit)
	return Rect2(low, (safe.end.min(view - Vector2(8, 6) * unit) - low).max(Vector2.ONE))


## Bas de la barre du haut et haut de celle du bas ; tout l'écran quand il n'y a pas de barres.
func bar_limits() -> Vector2:
	var hud := _hud()
	if small or hud == null or not hud.is_visible_in_tree():
		return Vector2(0, size.y)
	return Vector2(hud.status_bottom(), hud.nav_top())


func _place() -> void:
	if size.x < 2.0 or _frame == null:
		return
	var bars := bar_limits()
	_shade.position = Vector2(0, bars.x)
	_shade.size = Vector2(size.x, bars.y - bars.x)
	var wanted := area()
	var aside := 0.0
	if _two:
		aside = minf((336.0 if small else 420.0) * k, wanted.size.x * 0.46)
	_aside.custom_minimum_size.x = roundf(aside)
	if _frame.aside != _aside.custom_minimum_size.x:
		_frame.aside = _aside.custom_minimum_size.x
		_panel.queue_redraw()
	_frame.head = (52.0 if small else 76.0) * k
	wanted.position.y += _slide * 12.0 * k
	wanted = Rect2(wanted.position.round(), wanted.size.round())
	if wanted == _panel.get_rect():
		return
	var shorter := wanted.size.y < _rect.size.y - 1.0
	_rect = wanted
	_panel.position = wanted.position
	_panel.size = wanted.size
	if shorter:
		_reveal_field.call_deferred()


## Le clavier tactile s'ouvre : le champ en cours de saisie reste visible.
func _reveal_field() -> void:
	var field := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if field is LineEdit and is_ancestor_of(field):
		var parent := field.get_parent()
		while parent != self:
			if parent is ScrollContainer:
				await get_tree().process_frame
				if is_instance_valid(field) and field.is_inside_tree():
					(parent as ScrollContainer).ensure_control_visible(field)
				return
			parent = parent.get_parent()


## Ouverture en 0,2 s, léger glissement vers le haut.
func _open() -> void:
	if not is_node_ready() or not is_visible_in_tree():
		return
	_fit()
	_place()
	if UiNight.still():
		return
	_panel.modulate.a = 0.0
	_slide = 1.0
	var rise := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	rise.tween_property(_panel, "modulate:a", 1.0, OPEN_SECONDS)
	rise.tween_property(self, "_slide", 0.0, OPEN_SECONDS)
