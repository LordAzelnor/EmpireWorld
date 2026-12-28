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


var shell := ScreenModal.new()


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shell)
	shell.setup("Stock et vente", "", "", preload("res://empire/atlas/pictogrammes/coin.svg"))
	shell.set_tabs([], "")
	shell.closed.connect(close_overlay)
	_scroll = ScrollContainer.new()
	UiTheme.touch_scroll(_scroll)
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	shell.body.add_child(_scroll)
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
	if is_instance_valid(_sheet) and _sheet._info == info and _drafts.get(_pid, {}).has("qty"):
		return
	var sv: int = _scroll.scroll_vertical
	var draft: Dictionary = _drafts.get(_pid, {})
	if _sheet != null and is_instance_valid(_sheet):
		_sheet.capture_focus()
		_body.remove_child(_sheet)
		_sheet.queue_free()
	_drafts[_pid] = draft
	_sheet = ProductSheet.new()
	_sheet.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_child(_sheet)
	shell.set_wallet(info.cash, info.tokens)
	_sheet.shell = shell
	_sheet.show_flow = false
	_sheet.setup(info, draft)
	_sheet.publish_pressed.connect(func(p: String, q: int, u: int) -> void: publish_pressed.emit(p, q, u))
	_sheet.shelve_pressed.connect(func(p: String, pa: int, bid: int, l: int, q: int, u: int) -> void: shelve_pressed.emit(p, pa, bid, l, q, u))
	_sheet.cancel_listing_pressed.connect(func(i: int) -> void: cancel_listing_pressed.emit(i))
	_sheet.relist_pressed.connect(func(i: int) -> void: relist_pressed.emit(i))
	_sheet.cancel_sale_pressed.connect(func(pa: int, bid: int, l: int) -> void: cancel_sale_pressed.emit(pa, bid, l))
	_sheet.open_shelf_pressed.connect(func(pa: int, bid: int, l: int) -> void: open_shelf_pressed.emit(pa, bid, l))
	_scroll.set_deferred("scroll_vertical", sv)
