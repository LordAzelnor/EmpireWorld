class_name NightPopup
extends CanvasLayer
## Petite fenêtre ancrée au bouton touché (maquette EW-069). Une seule à la fois : appuyer à côté, sur la croix, sur Échap ou
## Retour la ferme. Elle reste entre les deux barres et défile si son contenu est plus haut que cet espace.

signal closed()

const OPEN_SECONDS := 0.2
const GROUP := &"night_popups"

var beside := false               # à gauche de son bouton, pour les raccourcis du bord droit de la carte
var body: VBoxContainer
var bar: HBoxContainer             # outils au-dessus de la partie qui défile ; cachée tant qu'elle est vide
var foot: VBoxContainer           # action de la fenêtre, sous la partie qui défile ; cachée tant qu'elle est vide
var panel: PanelContainer

var _title := ""
var _wide := 370.0                # largeur de la maquette, sur PC
var _anchor: Control
var _hud: Hud
var _shade := ModalBackdrop.new()
var _scroll: ScrollContainer
var _head: VBoxContainer
var _sub: Label
var _close: Button
var _k := 0.0
var _by_keyboard := false
var _on_anchor := false           # appui en cours sur le bouton qui a ouvert la fenêtre
var _slide := 0.0:
	set(value):
		_slide = value
		_place()


func _init(title: String, wide: float, anchor: Control, hud: Hud) -> void:
	layer = 39   # au-dessus des grandes fenêtres (38), dont les barres restent utilisables sur PC
	_title = title
	_wide = wide
	_anchor = anchor
	_hud = hud


func _ready() -> void:
	for other in get_tree().get_nodes_in_group(GROUP):
		other.close()
	add_to_group(GROUP)
	_shade.color = Color.TRANSPARENT
	_shade.restrict_to_backdrop = true   # les barres restent utilisables
	_shade.dismissed.connect(close)
	add_child(_shade)
	_build()
	get_viewport().size_changed.connect(_rebuild)
	# Le clavier entre dans la fenêtre ; son contour n'apparaît que si le bouton a été choisi au clavier.
	_by_keyboard = _anchor.has_focus(true)
	var first := _first_button()
	if first != null:
		first.grab_focus(not _by_keyboard)
	if UiNight.still():
		return
	panel.modulate.a = 0.0
	_slide = 1.0
	var rise := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	rise.tween_property(panel, "modulate:a", 1.0, OPEN_SECONDS)
	rise.tween_property(self, "_slide", 0.0, OPEN_SECONDS)


func close() -> void:
	if is_queued_for_deletion():
		return
	remove_from_group(GROUP)
	if _by_keyboard and is_instance_valid(_anchor) and _anchor.is_visible_in_tree():
		_anchor.grab_focus()
	hide()
	queue_free()
	closed.emit()


func _first_button() -> Button:
	for button: Button in body.find_children("*", "Button", true, false):
		if not button.disabled:
			return button
	return _close


func set_subtitle(text: String) -> void:
	_sub.text = text
	_sub.visible = not text.is_empty()


## Contenu propre à chaque petite fenêtre, dans `body`, avec l'unité `k`.
func _fill(_unit: float) -> void:
	pass


func _rebuild() -> void:
	if is_queued_for_deletion():
		return
	panel.free()
	_build()


func _build() -> void:
	_k = UiNight.unit()
	var small := UiNight.phone()
	panel = PanelContainer.new()
	panel.name = "Popup"
	panel.add_theme_stylebox_override("panel", UiNight.frame(_k, true, (16.0 if small else 22.0) * _k, (13.0 if small else 20.0) * _k, (15.0 if small else 22.0) * _k))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(panel)
	_shade.panel = panel
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", roundi((8.0 if small else 14.0) * _k))
	panel.add_child(column)
	var top := HBoxContainer.new()
	column.add_child(top)
	_head = VBoxContainer.new()
	_head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_head.add_theme_constant_override("separation", 0)
	top.add_child(_head)
	var title := UiNight.label(_title, (19.0 if small else 23.0) * _k, UiNight.TEXT, UiNight.PLAYFAIR)
	title.name = "Title"
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_head.add_child(title)
	_sub = UiNight.label("", 13.0 * _k, UiNight.SOFT)
	_sub.name = "Subtitle"
	_sub.hide()
	_head.add_child(_sub)
	_close = UiNight.close_button(_k, true, close)
	_close.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_close.set_meta("tut", "modal_close")
	top.add_child(_close)
	bar = HBoxContainer.new()
	bar.name = "Bar"
	bar.hide()
	column.add_child(bar)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if small:   # au doigt : la dernière ligne coupée montre qu'il y a une suite
		_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UiTheme.touch_scroll(_scroll)
	column.add_child(_scroll)
	body = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 0)
	_scroll.add_child(body)
	foot = VBoxContainer.new()
	foot.name = "Actions"
	foot.hide()
	column.add_child(foot)
	_fill(_k)
	_place()


func _process(_delta: float) -> void:
	_place()


## Entre les deux barres, centrée sur son bouton, à distance des bords.
func _place() -> void:
	if not is_instance_valid(panel) or not is_instance_valid(_anchor) or not is_instance_valid(_hud):
		return
	var small := UiNight.phone()
	var view := get_viewport().get_visible_rect().size
	var safe := UiTheme.available_rect(view)
	var top := _hud.status_bottom()
	var bottom := minf(_hud.nav_top(), safe.end.y)
	_shade.position = Vector2(0, top)
	_shade.size = Vector2(view.x, _hud.nav_top() - top)
	var gap := (8.0 if small else 16.0) * _k
	var edge := (8.0 if small else 20.0) * _k
	var room := Rect2(safe.position.x + edge, top + gap, safe.size.x - edge * 2.0, bottom - top - gap * 2.0)
	room = ChatDock.reserve_left(self, room)
	var wide := minf(_wide * _k * (0.8 if small else 1.0), room.size.x)
	var frame := panel.get_theme_stylebox("panel")
	body.custom_minimum_size.x = 0.0
	wide = minf(maxf(wide, panel.get_combined_minimum_size().x), room.size.x)   # un titre ou des filtres longs l'élargissent
	var head := (panel.get_child(0) as Control).get_combined_minimum_size().y - _scroll.get_combined_minimum_size().y
	var tall := minf(ceilf(head + body.get_combined_minimum_size().y + frame.get_minimum_size().y) + 1.0, room.size.y)
	var spot := _anchor.get_global_rect()
	var above := spot.get_center().y > view.y * 0.5
	var at := Vector2(clampf(spot.get_center().x - wide * 0.5, room.position.x, room.end.x - wide), room.end.y - tall if above else room.position.y)
	if beside:
		at = NightDialog.beside(spot, Vector2(wide, tall), room, (6.0 if small else 10.0) * _k)
	at.y += _slide * 12.0 * _k
	var wanted := Rect2(at.round(), Vector2(wide, tall).round())
	if panel.get_rect() != wanted:
		panel.position = wanted.position
		panel.size = wanted.size


## Un appui sur une barre ferme la fenêtre et garde son effet, sauf sur le bouton qui l'a ouverte : il ne fait que la fermer.
func _input(event: InputEvent) -> void:
	if ChatDock.owns_input(self, event):
		return
	var mouse := event as InputEventMouseButton
	if mouse == null and not event is InputEventScreenTouch or is_queued_for_deletion() or not is_instance_valid(panel):
		return
	if mouse != null and mouse.button_index != MOUSE_BUTTON_LEFT:
		return
	if _on_anchor:   # la suite du même appui : le toucher et la souris émulée sont tous deux retenus
		get_viewport().set_input_as_handled()
		if mouse != null and not mouse.pressed:
			close()
		return
	if not event.pressed or panel.get_global_rect().has_point(event.position) or _shade.get_global_rect().has_point(event.position):
		return
	if is_instance_valid(_anchor) and _anchor.get_global_rect().has_point(event.position):
		_on_anchor = true
		get_viewport().set_input_as_handled()
		return
	close()
