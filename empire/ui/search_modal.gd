class_name SearchModal
extends Control
## Modale « tous les résultats » d'une famille de recherche. Elle liste TOUS les résultats du texte saisi (jamais
## réduite à un seul aperçu), paginée par PAGE_SIZE ; chaque ligne porte son propre bouton de destination.
## Aucun état de jeu ici : main.gd fournit les lignes et exécute la destination (go_pressed).

signal go_pressed(group: String, data: Dictionary)
signal closed()

const PAGE_SIZE: int = 25

var group_id: String = ""
var group_title: String = ""
var action_label: String = ""
var query: String = ""
var items: Array = []
var page: int = 0

var _note: String = ""
var _list: VBoxContainer
var _title: Label
var _sub: Label
var _pager: HBoxContainer
var _scroll: ScrollContainer
var _note_label: Label
var _prev_focus: Control = null


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	name = "SearchModal"
	var dim := ModalBackdrop.new()
	dim.dismissed.connect(close_modal)
	dim.color = Color(0.03, 0.06, 0.12, 0.78)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var comp: bool = UiTheme.compact_mode()
	var panel := PanelContainer.new()
	dim.panel = panel
	panel.add_theme_stylebox_override("panel", UiTheme.a_box(UiTheme.A_PANEL, UiTheme.A_BORDER, 0, 4, UiTheme.sp(10) if comp else 24))
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", UiTheme.sp(6) if comp else 12)
	var w: float = float(UiTheme.window_size().x) / UiTheme.design_k() if comp else 1180.0
	box.custom_minimum_size = Vector2(minf(w * 0.86, 1180.0), 0) if comp else Vector2.ZERO
	panel.add_child(box)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	box.add_child(head)
	var tcol := VBoxContainer.new()
	tcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(tcol)
	_title = UiTheme.a_label("", UiTheme.fs(34, 16), UiTheme.A_ACTION, true)
	tcol.add_child(_title)
	_sub = UiTheme.a_label("", UiTheme.fs(20, 12), UiTheme.A_SOFT)
	tcol.add_child(_sub)
	var close := Button.new()
	close.text = "Fermer"
	close.name = "CloseButton"
	close.custom_minimum_size = Vector2(UiTheme.sp(0), UiTheme.tap())
	UiTheme.atlas_button(close, "secondary", UiTheme.tap(), UiTheme.fs(22, 13))
	close.pressed.connect(close_modal)
	head.add_child(close)
	_note_label = UiTheme.a_label("", UiTheme.fs(20, 12), UiTheme.A_WARN, true)
	_note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note_label.visible = false
	box.add_child(_note_label)
	_scroll = ScrollContainer.new()
	UiTheme.touch_scroll(_scroll)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var vh: float = float(UiTheme.window_size().y) / UiTheme.design_k() if comp else 1080.0
	_scroll.custom_minimum_size = Vector2(0, maxf(vh * 0.52, 120.0) if comp else 560.0)
	box.add_child(_scroll)
	if not UiTheme.phone_layout():
		box.custom_minimum_size = Vector2.ZERO
		_scroll.custom_minimum_size = Vector2.ZERO
		_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var fit := func() -> void: panel.custom_minimum_size = UiTheme.modal_rect(size).size
		resized.connect(fit)
		fit.call_deferred()
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", UiTheme.sp(4) if comp else 8)
	_scroll.add_child(_list)
	_pager = HBoxContainer.new()
	_pager.alignment = BoxContainer.ALIGNMENT_CENTER
	_pager.add_theme_constant_override("separation", 12)
	box.add_child(_pager)


## Ouvre la modale pour une famille. `p_items` = TOUS les résultats.
func open_group(p_group: String, p_title: String, p_action: String, p_query: String, p_items: Array) -> void:
	group_id = p_group
	group_title = p_title
	action_label = p_action
	query = p_query
	items = p_items
	page = 0
	_prev_focus = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	_render()


## Actualise la liste (nouveaux résultats pour le même texte) en gardant la page ; `note` explique le changement.
func update_items(p_items: Array, note: String = "") -> void:
	items = p_items
	_note = note
	var last: int = maxi(page_count() - 1, 0)
	page = mini(page, last)
	_render()


func page_count() -> int:
	return maxi(int(ceil(float(items.size()) / float(PAGE_SIZE))), 1)


func _render() -> void:
	_title.text = "%s · %d résultat%s" % [group_title, items.size(), "s" if items.size() > 1 else ""]
	_sub.text = "pour « %s »" % query
	_note_label.visible = _note != ""
	_note_label.text = _note
	for c in _list.get_children():
		c.queue_free()
	for c in _pager.get_children():
		c.queue_free()
	if items.is_empty():
		_list.add_child(UiTheme.a_label("Plus aucun résultat pour cette recherche.", UiTheme.fs(22, 13), UiTheme.A_SOFT))
	var start: int = page * PAGE_SIZE
	var first_btn: Button = null
	for i in range(start, mini(start + PAGE_SIZE, items.size())):
		var row: Control = _row(items[i] as Dictionary, i)
		_list.add_child(row)
		if first_btn == null:
			first_btn = row.get_node_or_null("Go") as Button
	if page_count() > 1:
		var prev := Button.new()
		prev.text = "‹ Précédent"
		prev.name = "Prev"
		prev.disabled = page <= 0
		UiTheme.atlas_button(prev, "secondary", UiTheme.tap(), UiTheme.fs(20, 12))
		prev.pressed.connect(func() -> void: _goto_page(page - 1))
		_pager.add_child(prev)
		var info: Label = UiTheme.a_label("Page %d / %d · %d–%d sur %d" % [page + 1, page_count(), start + 1, mini(start + PAGE_SIZE, items.size()), items.size()], UiTheme.fs(20, 12), UiTheme.A_SOFT)
		info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_pager.add_child(info)
		var nxt := Button.new()
		nxt.text = "Suivant ›"
		nxt.name = "Next"
		nxt.disabled = page >= page_count() - 1
		UiTheme.atlas_button(nxt, "secondary", UiTheme.tap(), UiTheme.fs(20, 12))
		nxt.pressed.connect(func() -> void: _goto_page(page + 1))
		_pager.add_child(nxt)
	if first_btn != null and is_inside_tree():
		first_btn.call_deferred("grab_focus")


func _goto_page(p: int) -> void:
	page = clampi(p, 0, page_count() - 1)
	_render()
	_scroll.scroll_vertical = 0


func _row(it: Dictionary, index: int) -> Control:
	var comp: bool = UiTheme.compact_mode()
	var pc := PanelContainer.new()
	pc.name = "Row%d" % index
	pc.add_theme_stylebox_override("panel", UiTheme.a_box(UiTheme.A_BG, UiTheme.A_BORDER, 0, 4, UiTheme.sp(8) if comp else 14))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", UiTheme.sp(8) if comp else 14)
	pc.add_child(h)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(col)
	var t: Label = UiTheme.a_label(str(it["title"]), UiTheme.fs(24, 14), UiTheme.A_TEXT, true)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(ProductPortrait.caption(str(it.product_id), t, UiTheme.fs(36, 24)) if it.has("product_id") else t)
	var s: Label = UiTheme.a_label(str(it["sub"]), UiTheme.fs(19, 11), UiTheme.A_SOFT)
	s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(s)
	var b := Button.new()
	b.name = "Go"
	b.text = action_label
	b.custom_minimum_size = Vector2(UiTheme.sp(130) if comp else 250, UiTheme.tap())
	UiTheme.atlas_button(b, "primary", UiTheme.tap(), UiTheme.fs(21, 12))
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var data: Dictionary = it.duplicate()
	b.pressed.connect(func() -> void: go_pressed.emit(group_id, data))
	h.add_child(b)
	return pc


func close_modal() -> void:
	var prev: Control = _prev_focus
	closed.emit()
	if prev != null and is_instance_valid(prev) and prev.is_inside_tree() and prev.focus_mode != Control.FOCUS_NONE and not (prev is LineEdit):
		prev.call_deferred("grab_focus")
	queue_free()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close_modal()
