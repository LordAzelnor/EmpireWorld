class_name SaleOverlay
extends Control
## Fiche produit « Stock et ventes » en fenêtre, ouverte depuis le stock du Marché : même composant (ProductSheet)
## que dans la parcelle. Les signaux de vente sont retransmis tels quels à main.gd.

signal closed()
signal publish_pressed(product: String, qty: int, unit_cents: int)
signal shelve_pressed(product: String, parcel_id: int, building_id: int, line: int, qty: int, unit_cents: int)
signal cancel_listing_pressed(listing_id: int)
signal relist_pressed(listing_id: int)
signal cancel_sale_pressed(parcel_id: int, building_id: int, line: int)
signal open_shelf_pressed(parcel_id: int, building_id: int, line: int)

var _pid: String = ""
var _drafts: Dictionary = {}
var _body: VBoxContainer
var _sheet: ProductSheet
var _scroll: ScrollContainer


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ModalBackdrop.new()
	dim.dismissed.connect(close_overlay)
	dim.color = Color(0.03, 0.06, 0.08, 0.8)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var comp: bool = UiTheme.compact_mode()
	var m := MarginContainer.new()
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var side: int = UiTheme.sp(90) if comp else 560
	m.add_theme_constant_override("margin_left", side)
	m.add_theme_constant_override("margin_right", side)
	m.add_theme_constant_override("margin_top", UiTheme.sp(14) if comp else 50)
	m.add_theme_constant_override("margin_bottom", UiTheme.sp(14) if comp else 50)
	add_child(m)
	var panel := PanelContainer.new()
	dim.panel = panel
	panel.add_theme_stylebox_override("panel", UiTheme.a_box(UiTheme.A_PANEL, UiTheme.A_BORDER, 0, 4, UiTheme.sp(12) if comp else 22))
	m.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", UiTheme.sp(6) if comp else 12)
	panel.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var title: Label = UiTheme.a_label("VENDRE UN PRODUIT", UiTheme.fs(20, 12), UiTheme.A_ACTION, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close := Button.new()
	close.text = "Fermer"
	close.custom_minimum_size = Vector2(UiTheme.tap() * 2.0, UiTheme.tap())
	UiTheme.atlas_button(close, "secondary", UiTheme.tap(), UiTheme.fs(22, 12))
	close.alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.set_meta("tut", "modal_close")
	close.pressed.connect(close_overlay)
	head.add_child(close)
	_scroll = ScrollContainer.new()
	UiTheme.touch_scroll(_scroll)
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(_scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_body)


func pid() -> String:
	return _pid


func close_overlay() -> void:
	closed.emit()
	queue_free()


func open(pid: String, info: Dictionary) -> void:
	_pid = pid
	refresh(info)


func reset_qty(pid: String) -> void:
	(_drafts.get(pid, {}) as Dictionary).erase("qty")


## Reconstruit la fiche (à chaque tick) en gardant la saisie, le champ actif et le défilement.
func refresh(info: Dictionary) -> void:
	var sv: int = _scroll.scroll_vertical
	var draft: Dictionary = _drafts.get(_pid, {})
	if _sheet != null and is_instance_valid(_sheet):
		_sheet.capture_focus()
		_sheet.queue_free()
	_drafts[_pid] = draft
	_sheet = ProductSheet.new()
	_sheet.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_child(_sheet)
	_sheet.show_flow = false
	_sheet.setup(info, draft)
	_sheet.publish_pressed.connect(func(p: String, q: int, u: int) -> void: publish_pressed.emit(p, q, u))
	_sheet.shelve_pressed.connect(func(p: String, pa: int, bid: int, l: int, q: int, u: int) -> void: shelve_pressed.emit(p, pa, bid, l, q, u))
	_sheet.cancel_listing_pressed.connect(func(i: int) -> void: cancel_listing_pressed.emit(i))
	_sheet.relist_pressed.connect(func(i: int) -> void: relist_pressed.emit(i))
	_sheet.cancel_sale_pressed.connect(func(pa: int, bid: int, l: int) -> void: cancel_sale_pressed.emit(pa, bid, l))
	_sheet.open_shelf_pressed.connect(func(pa: int, bid: int, l: int) -> void: open_shelf_pressed.emit(pa, bid, l))
	_scroll.set_deferred("scroll_vertical", sv)
