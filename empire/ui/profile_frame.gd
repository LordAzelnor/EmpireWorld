extends Control
## Cadre commun au profil et à ses deux dialogues. Les composants utilisent les mesures logiques d'EW-032.
const S := preload("res://empire/ui/management_style.gd")
const M := preload("res://empire/ui/screen_modal.gd")
const D := S.D

signal dismissed
var panel: PanelContainer
var body: VBoxContainer
var close: Button
var _cash: Label
var _tokens: Label
var _last_rect := Rect2()
var _last_unit := 0.0


func _init(caption: String, wallet := false) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ModalBackdrop.new()
	dim.blueprint_border = false
	dim.color = Color(0.03, 0.06, 0.09, 0.76)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.dismissed.connect(dismissed.emit)
	add_child(dim)
	panel = S.panel(M.INK, M.GOLD_EDGE, 8)
	dim.panel = panel
	panel.clip_contents = true
	add_child(panel)
	var column := S.col(0)
	panel.add_child(column)
	var bar := S.panel(M.BAR, Color.TRANSPARENT, 0, 10 if UiTheme.phone_layout() else 16, 5 if UiTheme.phone_layout() else 8)
	column.add_child(bar)
	var row := S.row(8)
	bar.add_child(row)
	if wallet and not UiTheme.phone_layout():
		row.add_child(S.picture(UiIcon.atlas_texture(UiIcon.Kind.PERSON), 28))
	var heading := S.label(caption, 22 if UiTheme.phone_layout() else 25, M.TEXT, M.PLAYFAIR)
	heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	S.expand(heading)
	row.add_child(heading)
	if wallet:
		_cash = _pill(row, M.DUCAT)
		_tokens = _pill(row, M.TOKEN)
	close = action("", dismissed.emit)
	close.icon = UiIcon.atlas_texture(UiIcon.Kind.CLOSE)
	close.expand_icon = true
	close.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.add_theme_constant_override("icon_max_width", 18 * D)
	close.accessibility_name = "Fermer"
	close.tooltip_text = "Fermer"
	close.set_meta("tut", "panel_close" if wallet else "modal_close")
	row.add_child(close)
	body = S.col(0)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(body)
	resized.connect(_layout)


func _ready() -> void:
	_layout()


func _process(_delta: float) -> void:
	if is_visible_in_tree():
		_layout()


func _layout() -> void:
	var area := UiTheme.modal_rect(size)
	if not area.has_area():
		return
	var unit := size.x / maxf(UiTheme.window_size().x, 1)
	if area == _last_rect and is_equal_approx(unit, _last_unit):
		return
	_last_rect = area
	_last_unit = unit
	panel.scale = Vector2.ONE * unit / D
	panel.size = area.size / panel.scale
	panel.position = area.position


static func action(caption: String, cb: Callable, role := "action") -> Button:
	var b := S.button(caption, cb, role)
	b.custom_minimum_size = Vector2.ONE * 44 * D
	return b


static func segment(b: Button, active: bool) -> void:
	S.skin(b, "selected_filter" if active else "tab")
	b.custom_minimum_size = Vector2.ONE * 44 * D
	if active:
		var face := S.box(M.RAISED, Color.TRANSPARENT, 4, 8)
		face.border_color = M.GOLD
		face.border_width_bottom = 2 * D
		for state: String in ["normal", "pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(state, face)
	b.set_pressed_no_signal(active)


static func progress(value: int, maximum: int) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.max_value = maxi(maximum, 1)
	bar.value = clampi(value, 0, maximum) if maximum > 0 else 0
	bar.custom_minimum_size.y = 5 * D
	bar.add_theme_stylebox_override("background", S.box(Color("#15212f"), Color.TRANSPARENT, 4))
	bar.add_theme_stylebox_override("fill", S.box(M.GOLD, Color.TRANSPARENT, 4))
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return bar


func _pill(row: HBoxContainer, texture: Texture2D) -> Label:
	var p := S.panel(M.CARD, M.LINE, 5, 7, 4)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(p)
	var h := S.row(5)
	p.add_child(h)
	h.add_child(S.picture(texture, 20))
	var l := S.label("", 12, M.TEXT, M.POPPINS_SEMI)
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	h.add_child(l)
	return l


func set_wallet(cash: String, tokens: String) -> void:
	for pair: Array in [[_cash, cash, "Ducats"], [_tokens, tokens, "Jetons d’Empire"]]:
		var label: Label = pair[0]
		label.text = pair[1]
		var width := label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
		label.custom_minimum_size.x = minf(ceilf(width), 112 * D)
		label.tooltip_text = "%s · %s" % [pair[2], label.text]


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventKey or not event.pressed:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		dismissed.emit()
	elif event.keycode == KEY_TAB:
		var targets: Array[Control] = []
		for child: Node in find_children("*", "Control", true, false):
			var c := child as Control
			if c.is_visible_in_tree() and c.focus_mode == Control.FOCUS_ALL and not (c is BaseButton and c.disabled):
				targets.append(c)
		if not targets.is_empty():
			var index := targets.find(get_viewport().gui_get_focus_owner())
			var next := wrapi(index + (-1 if event.shift_pressed else 1), 0, targets.size())
			targets[next].grab_focus()
			get_viewport().set_input_as_handled()
