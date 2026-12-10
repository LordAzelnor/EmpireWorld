class_name AvatarPicker
extends Control
## Choix direct dans l'atlas officiel. Le profil attend la confirmation de son autorité.
const Frame := preload("res://empire/ui/profile_frame.gd")
const S := preload("res://empire/ui/management_style.gd")
const M := preload("res://empire/ui/screen_modal.gd")
const D := S.D
const GROUPS := ["Tous", "Bestiaire", "Reliques", "Masques et esprits", "Mondes"]

signal chosen(index: int)
signal closed()

var frame: Frame
var _current := 0
var _group := 0
var _pending := false
var _await_authority := false
var _can_remove := false
var _pseudo := ""
var _filters: HBoxContainer
var _scroll: ScrollContainer
var _grid: GridContainer
var _status: Label
var _cancel: Button


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func open(current: int, can_remove := false, pseudo := "", wait_for_authority := false) -> void:
	_current = current
	_can_remove = can_remove
	_pseudo = pseudo
	_await_authority = wait_for_authority
	frame = Frame.new("Choisir un avatar")
	add_child(frame)
	frame.dismissed.connect(close_dialog)
	var nav := S.panel(M.BODY, M.LINE, 0, 8, 3)
	frame.body.add_child(nav)
	_filters = S.row(4)
	nav.add_child(_filters)
	for i in GROUPS.size():
		var b := Frame.action(GROUPS[i], _choose_group.bind(i), "tab")
		b.toggle_mode = true
		_filters.add_child(b)
	_scroll = S.scroll()
	frame.body.add_child(_scroll)
	var pad := S.panel(M.INK, Color.TRANSPARENT, 0, 12, 8)
	S.expand(pad)
	_scroll.add_child(pad)
	_grid = GridContainer.new()
	_grid.add_theme_constant_override("h_separation", 6 * D)
	_grid.add_theme_constant_override("v_separation", 6 * D)
	pad.add_child(_grid)
	_scroll.resized.connect(_columns)
	var footer := S.panel(M.BAR, M.LINE, 0, 12, 4)
	frame.body.add_child(footer)
	var row := S.row(8)
	footer.add_child(row)
	_status = S.label("Avatar actuel · %d" % _current if _current else "Aucun avatar", 12, M.SOFT, M.POPPINS, true)
	row.add_child(_status)
	_cancel = Frame.action("Annuler", close_dialog)
	row.add_child(_cancel)
	_choose_group(0)
	var first: Control = _grid.get_node_or_null("Avatar%d" % _current)
	if not first:
		first = _filters.get_child(0)
	first.grab_focus.call_deferred()


func _columns() -> void:
	_grid.columns = maxi(1, floori((_scroll.size.x / D - 24) / 62))


func _choose_group(group: int) -> void:
	if _pending:
		return
	_group = group
	for i in _filters.get_child_count():
		Frame.segment(_filters.get_child(i), i == _group)
	S.clear(_grid)
	_scroll.scroll_vertical = 0
	for i in range(0 if _can_remove else 1, AvatarAtlas.COUNT + 1):
		# Chaque série occupe deux rangées et demie de l'atlas de dix colonnes.
		if group > 0 and (i == 0 or 1 + floori(float(i - 1) / 25) != group):
			continue
		var b := Frame.action("", _pick.bind(i))
		b.name = "Avatar%d" % i
		b.custom_minimum_size = Vector2.ONE * 56 * D
		b.icon = AvatarAtlas.texture(i)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		if i == 0:
			b.text = _pseudo.strip_edges().left(1).to_upper()
		b.accessibility_name = "Retirer l’avatar" if i == 0 else "Avatar %d" % i
		b.tooltip_text = b.accessibility_name
		b.set_meta("avatar", i)
		var style := S.box(M.BAR, M.GOLD if i == _current else M.LINE, 7, 3, 3)
		style.set_border_width_all((2 if i == _current else 1) * D)
		b.add_theme_stylebox_override("normal", style)
		_grid.add_child(b)
	_columns()


func _pick(index: int) -> void:
	if _pending:
		return
	if _await_authority:
		_pending = true
		_status.text = "Modification en cours…"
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
		_status.text = message
		_status.add_theme_color_override("font_color", M.GOLD)


func _lock(on: bool) -> void:
	for container in [_filters, _grid]:
		for b: Button in container.get_children():
			b.disabled = on
	_cancel.disabled = on
	frame.close.disabled = on


func close_dialog() -> void:
	if _pending or is_queued_for_deletion():
		return
	hide()
	closed.emit()
	queue_free()
