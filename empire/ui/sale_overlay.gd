class_name SaleOverlay
extends Control
## « Stock et ventes » d'un seul produit, ouvert depuis le stock ou le marché : la même fiche (SaleDesk) que dans un bâtiment.
## Les signaux de vente sont retransmis tels quels à main.gd.

signal closed()
signal publish_pressed(product: String, qty: int, unit_cents: int)
signal shelve_pressed(product: String, parcel_id: int, building_id: int, line: int, qty: int, unit_cents: int)
signal cancel_listing_pressed(listing_id: int)
signal relist_pressed(listing_id: int)
signal cancel_sale_pressed(parcel_id: int, building_id: int, line: int)
signal open_shelf_pressed(parcel_id: int, building_id: int, line: int)
signal market_pressed()

var window := NightWindow.new()
var _pid := ""
var _info := {}
var _drafts := {}
var _desk: SaleDesk


func _init() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	add_child(window)
	window.setup("Stock et ventes")
	window.closed.connect(close_overlay)
	window.refit.connect(refresh.bind({}))
	_desk = SaleDesk.new(window, _drafts)
	_desk.with_flow = false
	_desk.asked.connect(_on_asked)
	add_child(_desk)


func _on_asked(kind: String, args: Array) -> void:
	if kind == "market":
		market_pressed.emit()
	elif kind != "product":
		callv("emit_signal", [kind] + args)


func pid() -> String:
	return _pid


func close_overlay() -> void:
	closed.emit()
	queue_free()


func open(pid: String, info: Dictionary) -> void:
	_pid = pid
	_desk.product = pid
	refresh(info)


func reset_qty(pid: String) -> void:
	(_drafts.get(pid, {}) as Dictionary).erase("qty")


## Données à jour ; la saisie, le champ actif et le défilement restent en place. Vide : seule la taille des textes a changé.
func refresh(info: Dictionary) -> void:
	if not info.is_empty():
		_info = info
	if _info.is_empty():
		return
	window.set_wallet(str(_info.cash))
	_desk.refresh({"products": [{"id": _pid, "name": _info.name, "stock": _info.stock, "reserved": int(_info.reserved_market) + int(_info.reserved_shelf), "sellable_here": true}],
		"sheets": {_pid: _info}, "tracking": {"listings": _info.listings, "sales": _info.sales}}, false)
