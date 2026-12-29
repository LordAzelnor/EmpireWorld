class_name SaleHost
extends Control
## Écran qui contient un comptoir de vente (SaleDesk) : ses signaux sont branchés d'un coup par main.gd (`_wire_sale`).

signal publish_pressed(product: String, qty: int, unit_cents: int)
signal shelve_pressed(product: String, parcel_id: int, building_id: int, line: int, qty: int, unit_cents: int)
signal cancel_listing_pressed(listing_id: int)
signal relist_pressed(listing_id: int)
signal cancel_sale_pressed(parcel_id: int, building_id: int, line: int)
signal open_shelf_pressed(parcel_id: int, building_id: int, line: int)
signal market_pressed()

var window := NightWindow.new()
var desk: SaleDesk
var _drafts := {}                 # produit → saisie en cours


func _open_desk(box: VBoxContainer) -> void:
	desk = SaleDesk.new(window, _drafts)
	desk.with_flow = false
	desk.box = box
	desk.asked.connect(func(kind: String, args: Array) -> void:
		if kind == "market":
			market_pressed.emit()
		elif kind != "product":
			callv("emit_signal", [kind] + args))
	add_child(desk)


func _close_desk() -> void:
	if is_instance_valid(desk):
		remove_child(desk)
		desk.queue_free()
	desk = null


func reset_qty(pid: String) -> void:
	(_drafts.get(pid, {}) as Dictionary).erase("qty")
