class_name NightDialog
extends Control
## Petite fenêtre centrée « nuit et or » (maquette EW-069) : titre, corps qui défile, actions en bas. Elle se pose devant l'écran qui
## l'ouvre et prend la hauteur de son contenu. Croix et appui à côté émettent `dismissed` ; Échap et Retour passent par l'appelant.

signal dismissed()

const OPEN_SECONDS := 0.2

var k := 1.0
var body := VBoxContainer.new()
var foot := HBoxContainer.new()
var close_button: Button
var anchor: Control               # bouton d'origine : la fenêtre s'ouvre à côté, sans voile
var near := Rect2()               # fiche d'origine : la fenêtre s'ouvre à côté d'elle, sans voile
var bars := Vector2.ZERO          # bas de la barre du haut et haut de celle du bas, si la fenêtre doit tenir entre elles
var fill: Callable                # refait le corps et les actions : appelée à l'ouverture, puis quand la taille des textes change

var _title := ""
var _sub := ""
var _wide := 480.0                # largeur de la maquette
var _shade := ModalBackdrop.new()
var _panel := PanelContainer.new()
var _stack := VBoxContainer.new()
var _head := HBoxContainer.new()
var _scroll := ScrollContainer.new()
var _pad := MarginContainer.new()  # le texte s'écarte de la barre de défilement quand elle est là
var _fitted := []
var _slide := 0.0:
	set(value):
		_slide = value
		_place()


func _init(title: String, subtitle := "", wide := 480.0, content := Callable()) -> void:
	_title = title
	_sub = subtitle
	_wide = wide
	fill = content
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_shade.color = Color(0.024, 0.047, 0.078, 0.62)
	_shade.panel = _panel
	_shade.dismissed.connect(dismissed.emit)
	add_child(_shade)
	_panel.name = "Popup"
	_panel.mouse_filter = MOUSE_FILTER_STOP
	add_child(_panel)
	_panel.add_child(_stack)
	_stack.add_child(_head)
	_stack.add_child(_scroll)
	_stack.add_child(foot)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_scroll.follow_focus = true
	UiTheme.touch_scroll(_scroll)
	_scroll.add_child(_pad)
	_pad.size_flags_horizontal = SIZE_EXPAND_FILL
	_pad.add_child(body)
	body.size_flags_horizontal = SIZE_EXPAND_FILL
	foot.name = "Actions"
	foot.alignment = BoxContainer.ALIGNMENT_END


func _ready() -> void:
	if anchor != null or near.has_area():
		_shade.color = Color.TRANSPARENT
	_fit()
	_place()
	close_button.grab_focus(true)
	if UiNight.still():
		return
	_panel.modulate.a = 0.0
	_slide = 1.0
	var rise := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	rise.tween_property(_panel, "modulate:a", 1.0, OPEN_SECONDS)
	rise.tween_property(self, "_slide", 0.0, OPEN_SECONDS)


## Refait le contenu, sans toucher au défilement.
func rebuild() -> void:
	NightWindow.clear_box(body)
	NightWindow.clear_box(foot)
	if fill.is_valid():
		fill.call(self)
	foot.visible = foot.get_child_count() > 0
	_place.call_deferred()


## Bouton du bas : le doré est l'action, à droite des autres.
func add_action(text: String, role: String, action: Callable) -> Button:
	var made := UiNight.button(text, role, k, action)
	made.size_flags_horizontal = SIZE_EXPAND_FILL
	made.clip_text = true
	foot.add_child(made)
	return made


func _fit() -> void:
	k = UiNight.unit()
	var small := UiNight.phone()
	if _fitted == [k, small]:
		return
	_fitted = [k, small]
	_panel.add_theme_stylebox_override("panel", UiNight.frame(k, true, (18.0 if small else 26.0) * k, (13.0 if small else 22.0) * k, (15.0 if small else 24.0) * k))
	_stack.add_theme_constant_override("separation", roundi((8.0 if small else 14.0) * k))
	body.add_theme_constant_override("separation", roundi((6.0 if small else 10.0) * k))
	foot.add_theme_constant_override("separation", roundi(10.0 * k))
	NightKit.dress_scroll(_scroll, k)
	NightWindow.clear_box(_head)
	var words := NightKit.column()
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	var name_label := NightKit.line(_title, (19.0 if small else 24.0) * k, UiNight.TEXT, UiNight.PLAYFAIR)
	name_label.name = "Title"
	words.add_child(name_label)
	var under := NightKit.line(_sub, (12.0 if small else 14.0) * k, UiNight.SOFT)
	under.name = "Subtitle"
	under.visible = not _sub.is_empty()
	words.add_child(under)
	_head.add_child(words)
	close_button = UiNight.close_button(k, true, dismissed.emit)
	close_button.size_flags_vertical = SIZE_SHRINK_BEGIN
	close_button.set_meta("tut", "modal_close")
	_head.add_child(close_button)
	rebuild()


## Le clavier reste dans le dialogue : Tabulation y tourne en rond, les flèches n'en sortent pas.
func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.is_pressed() or not is_visible_in_tree():
		return
	var owner_now := get_viewport().gui_get_focus_owner()
	if owner_now == null or not is_ancestor_of(owner_now):
		return
	if event.is_action("ui_focus_next", true) or event.is_action("ui_focus_prev", true):
		var stops := find_children("*", "Control", true, false).filter(func(c: Control) -> bool:
			return c.focus_mode == FOCUS_ALL and c.is_visible_in_tree() and not (c is BaseButton and c.disabled))
		if not stops.is_empty():
			var step := 1 if event.is_action("ui_focus_next", true) else -1
			(stops[posmod(stops.find(owner_now) + step, stops.size())] as Control).grab_focus()
		get_viewport().set_input_as_handled()
		return
	for way: Array in [["ui_left", SIDE_LEFT], ["ui_right", SIDE_RIGHT], ["ui_up", SIDE_TOP], ["ui_down", SIDE_BOTTOM]]:
		if event.is_action(way[0], true):
			if (owner_now is LineEdit or owner_now is TextEdit or owner_now is Range) and way[1] in [SIDE_LEFT, SIDE_RIGHT]:
				return
			var next := owner_now.find_valid_focus_neighbor(way[1])
			if next == null or not is_ancestor_of(next):
				get_viewport().set_input_as_handled()
			return


func _process(_delta: float) -> void:
	_fit()
	_place()


func _place() -> void:
	if not is_inside_tree() or size.x < 2.0 or _fitted.is_empty():
		return
	var small := UiNight.phone()
	var room := UiTheme.available_rect(size).grow(-(8.0 if small else 24.0) * k)
	var center_x := room.get_center().x
	room = ChatDock.reserve_left(self, room)
	if bars.y > bars.x:
		room = Rect2(room.position.x, bars.x + 8.0 * k, room.size.x, bars.y - bars.x - 16.0 * k)
	var wide := minf(_wide * k * (0.92 if small else 1.0), room.size.x)
	var frame := _panel.get_theme_stylebox("panel")
	_panel.size.x = wide
	var around := _stack.get_combined_minimum_size().y - _scroll.get_combined_minimum_size().y + frame.get_minimum_size().y
	var tall := minf(ceilf(around + body.get_combined_minimum_size().y) + 1.0, room.size.y)
	var at := room.get_center() - Vector2(wide, tall) * 0.5
	at.x = maxf(room.position.x, center_x - wide * 0.5)
	if is_instance_valid(anchor) and anchor.size.x > 0.0:
		at = beside(anchor.get_global_rect(), Vector2(wide, tall), room, 10.0 * k)
	elif near.has_area():
		at = alongside(near, Vector2(wide, tall), room, 10.0 * k)
	at.y += _slide * 12.0 * k
	var wanted := Rect2(at.round(), Vector2(wide, tall).round())
	var aside := roundi(12.0 * k) if _scroll.get_v_scroll_bar().visible else 0
	if _pad.get_theme_constant("margin_right") != aside:
		_pad.add_theme_constant_override("margin_right", aside)
	if _panel.get_rect() != wanted:
		_panel.position = wanted.position
		_panel.size = wanted.size


## Change le titre d'une fenêtre ouverte.
func set_heading(title: String, subtitle: String) -> void:
	_title = title
	_sub = subtitle
	for part: Array in [["Title", title], ["Subtitle", subtitle]]:
		var label := _head.find_child(part[0], true, false) as Label
		if label != null:
			label.text = part[1]
			label.visible = not str(part[1]).is_empty()


## Place d'une petite fenêtre à gauche d'un raccourci du bord droit, sans sortir de `room`.
static func beside(spot: Rect2, wanted: Vector2, room: Rect2, gap: float) -> Vector2:
	return Vector2(clampf(spot.position.x - gap - wanted.x, room.position.x, maxf(room.position.x, room.end.x - wanted.x)),
		clampf(spot.position.y, room.position.y, maxf(room.position.y, room.end.y - wanted.y)))


## Place d'un devis à côté de sa fiche : à droite, sinon à gauche, sinon contre le bord droit.
static func alongside(card: Rect2, wanted: Vector2, room: Rect2, gap: float) -> Vector2:
	var x := card.end.x + gap
	if x + wanted.x > room.end.x:
		x = card.position.x - gap - wanted.x
	if x < room.position.x:
		x = room.end.x - wanted.x
	return Vector2(x, clampf(card.get_center().y - wanted.y * 0.5, room.position.y, maxf(room.position.y, room.end.y - wanted.y)))


func title_text() -> String:
	return _title
