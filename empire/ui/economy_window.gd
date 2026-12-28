extends Control
## Fenêtre des écrans économiques. Les positions sont calculées dans la zone sûre physique.
const S := preload("res://empire/ui/management_style.gd")
const M := preload("res://empire/ui/screen_modal.gd")
const BODY := Color("#1d2937")
const EDGE := Color("#9a8456")
const SOFT := Color("#aab8cb")
const GOLD := Color("#e5c785")
const INK := Color("#e9f1fb")
const LINE := Color("#3a495b")

signal closed
signal tab_requested(key: String)
signal metrics_changed
var body: VBoxContainer
var frame: PanelContainer
var tabs := {}
var phone := false
var tiny := false
var font_px := 14
var gap := 11
var padding := 16
var _dim: ModalBackdrop
var _head: PanelContainer
var _body_margin: MarginContainer
var _identity: HBoxContainer
var _icon_box: PanelContainer
var _icon: TextureRect
var _title: Label
var _switch_box: PanelContainer
var _wallet := HBoxContainer.new()
var _cash_label: Label
var _tokens_label: Label
var _close: Button
var _selected := ""
var _safe_poll := 0.0
var _target := Rect2()
var _last_rect := Rect2()
var _last_window := Vector2.ZERO


func setup(caption: String, icon_id: String, choices: Dictionary) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dim := ModalBackdrop.new()
	_dim = dim
	dim.color = Color("#07121ec4")
	dim.restrict_to_backdrop = true
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.dismissed.connect(closed.emit)
	add_child(dim)
	frame = S.panel(BODY, EDGE, 10, 1, 1)
	frame.add_theme_stylebox_override("panel", _frame_face())
	frame.clip_contents = true
	frame.oversampling_with_scale = OVERSAMPLING_WITH_SCALE_ENABLED
	frame.name = "Frame"
	dim.panel = frame
	add_child(frame)
	var stack := S.col(0)
	frame.add_child(stack)
	_head = S.panel(Color("#283546"), LINE)
	stack.add_child(_head)
	var head_area := Control.new()
	_head.add_child(head_area)
	var identity := S.row(8)
	_identity = identity
	identity.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	identity.grow_vertical = Control.GROW_DIRECTION_BOTH
	head_area.add_child(identity)
	_icon_box = S.panel(Color("#303e4e"), Color("#89764f"), 6, 4, 4)
	_icon_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	identity.add_child(_icon_box)
	var asset := "res://empire/atlas/pictogrammes/%s.svg" % icon_id
	_icon = S.picture(load(asset) if ResourceLoader.exists(asset) else preload("res://empire/atlas/pictogrammes/building.svg"), 20)
	_icon.modulate = GOLD
	_icon_box.add_child(_icon)
	_title = S.label(caption, 24, INK, M.PLAYFAIR)
	identity.add_child(_title)
	_switch_box = S.panel(Color("#1c2836"), Color("#394858"), 7, 3, 3)
	head_area.add_child(_switch_box)
	_switch_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_switch_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_switch_box.grow_vertical = Control.GROW_DIRECTION_BOTH
	var switches := S.row(2)
	_switch_box.add_child(switches)
	for key: String in choices:
		var b := S.button(str(choices[key]), tab_requested.emit.bind(key))
		tabs[key] = b
		switches.add_child(b)
	_switch_box.visible = not choices.is_empty()
	head_area.add_child(_wallet)
	_wallet.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	_wallet.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_wallet.grow_vertical = Control.GROW_DIRECTION_BOTH
	_wallet.add_theme_constant_override("separation", 6 * S.D)
	_cash_label = _currency(M.DUCAT, "Ducats")
	_tokens_label = _currency(M.TOKEN, "Jetons d’Empire")
	_close = UiTheme.close_button(closed.emit, S.D, 36)
	_close.set_meta("tut", "panel_close")
	_wallet.add_child(_close)
	for adjustable: Control in [head_area, identity, _switch_box, _wallet]:
		adjustable.resized.connect(_fit_tabs, CONNECT_DEFERRED)
	_body_margin = MarginContainer.new()
	_body_margin.size_flags_vertical = SIZE_EXPAND_FILL
	stack.add_child(_body_margin)
	body = S.col(0)
	_body_margin.add_child(body)
	resized.connect(_layout)
	frame.minimum_size_changed.connect(_fit_frame, CONNECT_DEFERRED)
	_layout()


func _frame_face() -> StyleBoxFlat:
	var face := UiTheme.window_frame(S.D)
	face.set_content_margin_all(S.D)
	return face


func _currency(texture: Texture2D, caption: String) -> Label:
	var chip := S.panel(Color("#1f2c3b"), Color("#425165"), 6, 7, 0)
	chip.size_flags_vertical = SIZE_SHRINK_CENTER
	_wallet.add_child(chip)
	var pair := S.row(5)
	chip.add_child(pair)
	pair.add_child(S.picture(texture, 17))
	var value := S.label("0", 12, INK, M.POPPINS_MEDIUM)
	value.accessibility_name = caption
	pair.add_child(value)
	return value


func update_wallet(cash: int, tokens: int) -> void:
	_cash_label.text = Money.amount(cash)
	_tokens_label.text = Money.grouped(tokens)
	_fit_tabs.call_deferred()


# Les soldes longs peuvent déplacer les onglets, sans tronquer la valeur des monnaies.
func _fit_tabs() -> void:
	if not is_inside_tree() or not is_instance_valid(_switch_box) or not _switch_box.visible:
		return
	var header := _switch_box.get_parent() as Control
	var ideal := (header.size.x - _switch_box.size.x) * .5
	var low := _identity.get_rect().end.x + 4 * S.D
	var high := _wallet.position.x - 4 * S.D - _switch_box.size.x
	_switch_box.position.x = clampf(ideal, low, maxf(low, high))


func select_tab(key: String) -> void:
	_selected = key
	for id: String in tabs:
		var b: Button = tabs[id]
		var chosen := id == key
		if id in ["buy","sell","contracts","auctions"]:
			var with_icon := not tabs.has("auctions") and not phone and UiTheme.window_size().x >= 1190
			var asset := {"buy":"market","sell":"coin","contracts":"contract"}
			b.icon = load("res://empire/atlas/pictogrammes/%s.svg" % asset[id]) if with_icon else null
			b.add_theme_constant_override("icon_max_width", roundi(font_px * 1.24 * S.D))
			b.add_theme_constant_override("h_separation", 6 * S.D)
		var inset := (8 if id in ["buy","sell","contracts"] else 10) if phone else 14
		if tabs.has("auctions"):
			inset = (6 if tiny else 8) if phone else 10
		for state: String in ["normal", "hover", "pressed"]:
			var fill := Color("#324156") if chosen else Color.TRANSPARENT
			var face := S.box(fill.lightened(.07) if state == "hover" else fill, Color.TRANSPARENT, 6, inset)
			if chosen:
				face.border_color = GOLD
				face.border_width_bottom = 3 * S.D
			b.add_theme_stylebox_override(state, face)
		for state: String in ["font_color", "font_hover_color", "font_pressed_color"]:
			b.add_theme_color_override(state, GOLD if chosen else SOFT)
		b.add_theme_font_size_override("font_size", (roundi(font_px * .95 * S.D) if phone else UiTheme.PC.amount * S.D))
		b.custom_minimum_size.y = (32 if tiny else (35 if phone else UiTheme.PC.tab)) * S.D


func _process(delta: float) -> void:
	_safe_poll -= delta
	if _safe_poll > 0:
		return
	_safe_poll = .15
	if frame and (_last_window != UiTheme.layout_size() or _last_rect != UiTheme.available_rect(size)):
		_layout()


static func frame_rect(view_size: Vector2, usable: Rect2, units_per_pixel: Vector2, compact: bool) -> Rect2:
	if compact:
		var low := usable.position.max(Vector2(8, 7) * units_per_pixel)
		var high := usable.end.min(view_size - Vector2(8, 7) * units_per_pixel)
		return Rect2(low, (high - low).max(Vector2.ONE))
	var target := usable.size * UiTheme.WINDOW_SHARE
	return Rect2(usable.get_center() - target * .5, target)


func _layout() -> void:
	if not frame or size.x < 1:
		return
	var screen := UiTheme.layout_size().max(Vector2.ONE)
	var unit := size / screen
	_last_window = screen
	_last_rect = UiTheme.available_rect(size)
	phone = UiTheme.narrow_layout() or UiTheme.phone_layout()
	tiny = phone and (screen.x < 730 or screen.y < 355)
	var rect := frame_rect(size, _last_rect, unit, phone)
	_target = rect
	frame.scale = unit / S.D
	_fit_frame()
	# Sur ordinateur la navigation mondiale reste au premier plan sous le panneau.
	var nav_height := clampf(UiTheme.window_size().y * .085, 56, 90) / UiTheme.desktop_factor()
	var world_hud = get_tree().get_first_node_in_group("world_navigation") if is_inside_tree() else null
	_dim.offset_bottom = -nav_height * unit.y if not phone and world_hud and not world_hud._parcel_mode else 0
	font_px = (11 if tiny else 12) if phone else UiTheme.PC.text
	padding = (8 if tiny else 12) if phone else UiTheme.PC.padding
	gap = (5 if tiny else 7) if phone else UiTheme.PC.gap
	var face: StyleBoxFlat = _head.get_theme_stylebox("panel")
	face.content_margin_left = padding * S.D
	face.content_margin_right = padding * S.D
	face.corner_radius_top_left = 9 * S.D
	face.corner_radius_top_right = 9 * S.D
	face.set_border_width_all(0)
	face.border_width_bottom = S.D
	_head.custom_minimum_size.y = ((46 if tiny else 52) if phone else UiTheme.PC.header) * S.D
	_title.add_theme_font_size_override("font_size", (roundi(font_px * 1.78 * S.D) if phone else UiTheme.PC.title * S.D))
	_icon.custom_minimum_size = Vector2.ONE * (17 if phone else UiTheme.PC.icon) * S.D
	for label: Label in [_cash_label, _tokens_label]:
		label.add_theme_font_size_override("font_size", (roundi(font_px * .95 * S.D) if phone else UiTheme.PC.amount * S.D))
		label.get_parent().get_parent().custom_minimum_size.y = (maxf(34, screen.y * .0435) if phone else UiTheme.PC.tab) * S.D
	_tokens_label.get_parent().get_parent().visible = not tiny
	if tabs.has("auctions"):
		_cash_label.get_parent().get_parent().visible = not tiny
		_icon_box.visible = not tiny
	_close.custom_minimum_size = Vector2.ONE * ((38 if tiny else 42) if phone else UiTheme.PC.button) * S.D
	for side in ["left","right","top","bottom"]:
		_body_margin.add_theme_constant_override("margin_" + side, (gap if side == "top" else ((4 if phone else 0) if side == "bottom" else padding)) * S.D)
	body.add_theme_constant_override("separation", gap * S.D)
	select_tab(_selected)
	metrics_changed.emit()


# Les minima des listes changent après la notification de redimensionnement du parent.
func _fit_frame() -> void:
	if not is_instance_valid(frame) or not _target.has_area():
		return
	frame.size = _target.size / frame.scale
	frame.position = _target.position
