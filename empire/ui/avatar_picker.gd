class_name AvatarPicker
extends Control
## Choix direct dans la planche officielle. Le profil attend la confirmation de son autorité.

signal chosen(index: int)
signal closed()

const GROUPS := ["Tous", "Bestiaire", "Reliques", "Masques et esprits", "Mondes"]

var window := NightWindow.new()
var _current := 0
var _group := 0
var _pending := false
var _await_authority := false
var _can_remove := false
var _pseudo := ""
var _filters: HFlowContainer
var _scroll: ScrollContainer
var _grid: GridContainer
var _status: Label
var _cancel: Button
var _said := ""


## Un avatar à toucher : l'image ronde, cerclée d'or quand c'est le sien.
class Choice extends Button:
	var seal: NightKit.Seal
	var _on := false
	var _k := 1.0

	func _init(k: float, side: float, index: int, pseudo: String, on: bool) -> void:
		_on = on
		_k = k
		custom_minimum_size = Vector2.ONE * side
		mouse_default_cursor_shape = CURSOR_POINTING_HAND
		accessibility_name = ("Retirer l’avatar" if index == 0 else "Avatar %d" % index) + (", choisi" if on else "")
		tooltip_text = "Retirer l’avatar" if index == 0 else "Avatar %d" % index
		for state: String in ["normal", "disabled"]:
			add_theme_stylebox_override(state, StyleBoxEmpty.new())
		for state: String in ["hover", "pressed", "hover_pressed"]:
			add_theme_stylebox_override(state, UiNight.box(UiNight.TONE_UP, side * 0.5))
		add_theme_stylebox_override("focus", UiNight.focus(k, side * 0.5))
		seal = NightKit.Seal.person(side - 10.0 * k, AvatarAtlas.texture(index), pseudo.strip_edges())
		seal.edge = 4.0 * k if on else 0.0
		add_child(seal)
		seal.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, roundi(5.0 * k))


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(window)
	window.closed.connect(close_dialog)
	window.refit.connect(_build)
	window.split(false)
	window.set_scrolling(false)


func open(current: int, can_remove := false, pseudo := "", wait_for_authority := false) -> void:
	_current = current
	_can_remove = can_remove
	_pseudo = pseudo
	_await_authority = wait_for_authority
	_build()
	var first: Control = _grid.get_node_or_null("Avatar%d" % _current)
	if not first:
		first = _filters.get_child(0)
	first.grab_focus.call_deferred(true)


func _build() -> void:
	var k := window.k
	window.setup("Choisir un avatar")
	window.clear()
	_filters = NightKit.pills(k, range(GROUPS.size()).map(func(i: int) -> Array: return [i, GROUPS[i]]), str(_group), _choose_group)
	window.left.add_child(_filters)
	window.left.add_child(NightKit.gap(NightKit.px(12.0, 4.0) * k))
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	UiTheme.touch_scroll(_scroll)
	NightKit.dress_scroll(_scroll, k)
	window.left.add_child(_scroll)
	_grid = GridContainer.new()
	_grid.size_flags_horizontal = SIZE_EXPAND | SIZE_SHRINK_CENTER
	for way: String in ["h_separation", "v_separation"]:
		_grid.add_theme_constant_override(way, roundi(NightKit.px(8.0, 4.0) * k))
	_scroll.add_child(_grid)
	_scroll.resized.connect(_columns)
	window.left.add_child(NightKit.gap(NightKit.px(12.0, 4.0) * k))
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", roundi(12.0 * k))
	window.left.add_child(foot)
	_status = NightKit.line(_said if not _said.is_empty() else ("Tu utilises l’avatar %d. Touche une image pour en changer." % _current if _current else "Touche une image pour choisir ton avatar."), NightKit.px(15.0, 13.0) * k, UiNight.SOFT)
	foot.add_child(_status)
	_cancel = NightKit.small_button(k, "Annuler", "", close_dialog)
	foot.add_child(_cancel)
	_fill()
	if _pending:
		_lock(true)


func _columns() -> void:
	var side := NightKit.px(84.0, 62.0) * window.k
	var gap := float(_grid.get_theme_constant("h_separation"))
	_grid.columns = maxi(1, floori((_scroll.size.x - 10.0 * window.k + gap) / (side + gap)))


func _choose_group(group: int) -> void:
	if _pending:
		return
	_group = group
	_build()
	_filters.get_child(group).grab_focus(true)


func _fill() -> void:
	NightWindow.clear_box(_grid)
	for i in range(0 if _can_remove else 1, AvatarAtlas.COUNT + 1):
		# Chaque série occupe deux rangées et demie de la planche de dix colonnes.
		if _group > 0 and (i == 0 or 1 + floori(float(i - 1) / 25) != _group):
			continue
		var made := Choice.new(window.k, NightKit.px(84.0, 62.0) * window.k, i, _pseudo, i == _current)
		made.name = "Avatar%d" % i
		made.set_meta("avatar", i)
		made.pressed.connect(_pick.bind(i))
		_grid.add_child(made)
	_columns()


func _pick(index: int) -> void:
	if _pending:
		return
	if _await_authority:
		_pending = true
		_say("Modification en cours…", UiNight.SOFT)
		_lock(true)
	chosen.emit(index)
	if not _await_authority:
		close_dialog()


func finish_choice(ok: bool, message: String = "") -> void:
	_pending = false
	if ok:
		close_dialog()
	else:
		_lock(false)
		_say(message, UiNight.ALERT)


func _say(text: String, color: Color) -> void:
	_said = text
	_status.text = text
	_status.add_theme_color_override("font_color", color)


func _lock(on: bool) -> void:
	for container in [_filters, _grid]:
		for button: Button in container.get_children():
			button.disabled = on
	_grid.modulate.a = 0.45 if on else 1.0
	_cancel.disabled = on
	window.close_button.disabled = on


func close_dialog() -> void:
	if _pending or is_queued_for_deletion():
		return
	hide()
	closed.emit()
	queue_free()
