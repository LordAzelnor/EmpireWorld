class_name SaleDesk
extends Node
## « Stock et ventes » : à gauche les produits en stock et ce qui est en vente, à droite la fiche du produit choisi ou le suivi d'une
## vente. Sert à la fenêtre d'un bâtiment, aux stocks et au marché. `asked` porte le nom du signal à relayer.

signal asked(kind: String, args: Array)

var product := ""                 # produit montré à droite
var tracked := ""                 # vente suivie à droite : « l:12 » (annonce) ou « s:4:1 » (rayon), vide sinon
var lock := {}                    # rayon imposé : {parcel_id, building_id, line}
var with_flow := true             # la vue des flux existe (fenêtre d'un bâtiment)
var box: VBoxContainer            # où dessiner la liste : la colonne de gauche, sauf si l'écran y ajoute ses outils
var sheet: ProductSheet
var form: PriceForm               # nouveau prix d'une annonce, à la place de la fiche
var _w: NightWindow
var _drafts := {}                 # produit → saisie, gardée par l'appelant
var _sale := {}
var _back := false
var _left_key := []
var _right_key := []
var _items := {}
var _live := {}


func _init(window: NightWindow, drafts: Dictionary) -> void:
	_w = window
	_drafts = drafts
	box = window.left
	_w.split(true)


## Fixer un prix à droite ; `cancelled` revient à la fiche.
func show_price(cfg: Dictionary) -> PriceForm:
	form = PriceForm.new()
	form.setup(cfg)
	form.cancelled.connect(close_price)
	_show_right()
	return form


func close_price() -> bool:
	if form == null:
		return false
	form = null
	_right_key = []
	_show_right()
	return true


## `sale` : {products, sheets, tracking: {listings, sales}, places: [occupées, total], note, empty: repère et texte d'une liste vide}.
func refresh(sale: Dictionary, back: bool) -> void:
	_sale = sale
	_back = back
	var offered := _offered()
	if not sale.sheets.has(product) or (not lock.is_empty() and not offered.has(product)):
		product = str(offered[0]) if not offered.is_empty() else ""
	if tracked != "" and _track(tracked).is_empty():
		tracked = ""
	_show_left()
	_show_right()


func _offered() -> Array:
	var ids := []
	for row: Dictionary in _sale.products:
		if lock.is_empty() or bool(row.sellable_here):
			ids.append(str(row.id))
	return ids


## Ventes en cours : [{id, kind, name, product, sold, total, rate, left, …}], annonces puis rayons.
func _tracks() -> Array:
	var rows := []
	for d: Dictionary in _sale.tracking.listings:
		rows.append({"id": "l:%d" % int(d.id), "place": "Marché", "product": str(d.product_id), "name": str(d.name), "sold": int(d.sold), "total": int(d.qty0), "rest": int(d.qty), "rate": int(d.rate_milli), "data": d})
	for d: Dictionary in _sale.tracking.sales:
		rows.append({"id": "s:%d:%d" % [int(d.building_id), int(d.line)], "place": str(d.label), "product": str(d.product_id), "name": str(d.name), "sold": int(d.sold), "total": int(d.qty0), "rest": int(d.left), "rate": int(d.rate_milli), "data": d})
	return rows


func _track(id: String) -> Dictionary:
	for row: Dictionary in _tracks():
		if row.id == id:
			return row
	return {}


## Secondes de jeu pour écouler le reste ; -1 si personne n'achète.
func _left(row: Dictionary) -> float:
	return float(int(row.rest)) * 1000.0 * 3600.0 / float(row.rate) if int(row.rate) > 0 else -1.0


# --- Listes ------------------------------------------------------------------------------------------------

func _show_left() -> void:
	var tracks := _tracks()
	var key := [_w.k, _w.small, _back, lock, product if tracked == "" else tracked, _offered(), _sale.get("empty", ""), tracks.map(func(row: Dictionary) -> String: return row.id)]
	if key != _left_key:
		_left_key = key
		_build_left(tracks)
	for row: Dictionary in _sale.products:
		var item: NightKit.Row = _items.get(str(row.id))
		if item != null:
			var ref := int(_sale.sheets[row.id].ref_cents)
			item.show_detail("%s libres · %s réservés" % [Money.grouped(int(row.stock)), Money.grouped(int(row.reserved))])
			item.show_value(Money.amount(int(row.stock) * ref), "%s l’unité" % ProductSheet.cents_text(ref), UiNight.TEXT, true)
	for row: Dictionary in tracks:
		var item: NightKit.Row = _items[row.id]
		var seconds := _left(row)
		(item.line_box.get_child(0) as NightMedallion).show_lot(ParcelArtCatalog.texture(row.product), float(row.sold) / maxf(row.total, 1.0), UiNight.SELL)
		item.show_detail("%s, %s sur %s vendus" % ["Marché" if row.id.begins_with("l") else "Rayon %d" % (int(row.data.line) + 1), Money.grouped(row.sold), Money.grouped(row.total)])
		item.show_progress(float(row.sold) / maxf(row.total, 1.0), UiNight.SELL)
		item.show_value(ActivityFeed.short(seconds) if seconds >= 0.0 else "À l’arrêt", ActivityFeed.ends(seconds) if seconds >= 0.0 else "prix trop haut", UiNight.TEXT if seconds >= 0.0 else UiNight.ALERT)


func _build_left(tracks: Array) -> void:
	var k := _w.k
	NightWindow.clear_box(box)
	_items = {}
	if _back:
		box.add_child(NightKit.small_button(k, "Retour", "left", asked.emit.bind("back", [])))
		box.add_child(NightKit.gap(NightKit.px(14.0, 6.0) * k))
	if not lock.is_empty():
		box.add_child(NightKit.heading(k, "Rayon %d choisi" % (int(lock.line) + 1), "produits compatibles seulement"))
		box.add_child(NightKit.small_button(k, "Choisir un autre rayon", "", asked.emit.bind("unlock", [])))
		box.add_child(NightKit.gap(NightKit.px(14.0, 8.0) * k))
	var places: Array = _sale.get("places", [])
	box.add_child(NightKit.heading(k, "Produits", str(_sale.get("note", "")) if places.is_empty() else "%s sur %s places" % [Money.grouped(int(places[0])), Money.grouped(int(places[1]))]))
	box.add_child(NightKit.gap(NightKit.px(10.0, 4.0) * k))
	var list := NightKit.Rows.new(k)
	box.add_child(list)
	for row: Dictionary in _sale.products:
		if not _offered().has(str(row.id)):
			continue
		var medal := NightMedallion.make(NightKit.px(54.0, 42.0) * k, 0.0, k)
		if row.id == "energy":
			(medal as NightMedallion).show_energy()
		else:
			medal.show_product(ParcelArtCatalog.texture(str(row.id)))
		_add(list, str(row.id), medal, str(row.name), tracked == "" and product == str(row.id), func() -> void: _choose(str(row.id), ""))
	if list.get_child_count() > 0:
		(list.get_child(0) as NightKit.Row).button.set_meta("tut", "sell_product")
	if list.get_child_count() == 0:
		box.add_child(NightKit.paragraph("Aucun produit en stock pour ce rayon." if not lock.is_empty() else str(_sale.get("empty", "Ton stock est vide.")), NightKit.px(15.0, 13.0) * k))
	if tracks.is_empty():
		return
	box.add_child(NightKit.gap(NightKit.px(16.0, 6.0) * k))
	box.add_child(NightKit.heading(k, "En vente", ActivityFeed.unit(tracks.size(), "vente en cours", "ventes en cours")))
	box.add_child(NightKit.gap(NightKit.px(10.0, 4.0) * k))
	var sold := NightKit.Rows.new(k)
	box.add_child(sold)
	for row: Dictionary in tracks:
		_add(sold, row.id, NightMedallion.make(NightKit.px(54.0, 42.0) * k, NightKit.px(4.0, 3.0) * k, k), row.name, tracked == row.id, func() -> void: _choose(row.product, row.id))


func _add(list: NightKit.Rows, id: String, medal: Control, title: String, picked: bool, action: Callable) -> void:
	var item := NightKit.Row.new(_w.k, medal, title, " ")
	item.name = "Item_" + id.replace(":", "_")
	item.set_meta("item", id)
	item.pressed.connect(action)
	list.add_child(item)
	item.pick(picked)
	_items[id] = item


func _choose(pid: String, track: String) -> void:
	if pid == product and track == tracked and form == null:
		return
	form = null
	product = pid
	tracked = track
	asked.emit("product", [pid])
	_show_left()
	_show_right()


# --- Fiche ---------------------------------------------------------------------------------------------------

var energy_form: Control


func _show_right() -> void:
	var key := [_w.k, _w.small, product, tracked, lock, form]
	if key == _right_key and (product != "" or tracked != ""):
		if form != null:
			return
		if tracked != "":
			_update_track()
		elif product == "energy" and is_instance_valid(energy_form):
			energy_form.refresh(_sale.sheets.energy)
		elif is_instance_valid(sheet):
			sheet.refresh(_sale.sheets[product])
		return
	_right_key = key
	NightWindow.clear_box(_w.side)
	NightWindow.clear_box(_w.foot)
	_w.scroll_to_top(true)
	sheet = null
	_live = {}
	if form != null:
		_w.side.add_child(form)
		_w.foot.add_child(form.foot)
	elif tracked != "":
		_build_track(_track(tracked))
		_update_track()
	elif product == "energy":
		energy_form = preload("res://empire/ui/energy_trade.gd").new(_w, false)
		_w.side.add_child(energy_form)
		energy_form.refresh(_sale.sheets.energy)
	elif product == "":
		_w.side.add_child(NightKit.empty(_w.k, "stocks", "Rien en stock", "Lance une production, ou achète ce qu’il te faut au marché."))
		_w.foot.add_child(UiNight.button("Aller au marché", "gold", _w.k, asked.emit.bind("market", [])))
	else:
		if not _drafts.has(product):
			_drafts[product] = {}
		sheet = ProductSheet.new()
		sheet.asked.connect(asked.emit)
		_w.side.add_child(sheet)
		_w.foot.add_child(sheet.foot)
		sheet.setup(_sale.sheets[product], _drafts[product], lock, with_flow)


## Suivi d'une annonce ou d'un rayon : avancement, prix, encaissé, puis « Retirer ».
func _build_track(row: Dictionary) -> void:
	var k := _w.k
	var market: bool = row.id.begins_with("l")
	var medal := NightMedallion.make(NightKit.px(96.0, 52.0) * k, NightKit.px(5.0, 3.0) * k, k)
	_w.side.add_child(NightKit.hero(k, medal, row.name, "En vente au marché" if market else str(row.place).replace(" · ", ", ")))
	_w.side.add_child(NightKit.gap(NightKit.px(16.0, 6.0) * k))
	var meter := NightKit.Meter.new(NightKit.px(6.0, 5.0) * k, UiNight.SELL)
	_w.side.add_child(meter)
	_w.side.add_child(NightKit.gap(NightKit.px(10.0, 5.0) * k))
	var facts := NightKit.Facts.new(k)
	_w.side.add_child(facts)
	_live = {"medal": medal, "meter": meter, "sold": facts.add("Vendus", ""), "rest": facts.add("Encore en vente", ""), "unit": facts.add("Prix à l’unité", "", UiNight.TEXT, NightKit.DUCAT),
		"earned": facts.add("Encaissé", "", UiNight.GOLD_LIGHT, NightKit.DUCAT), "pace": facts.add("Cadence", "", UiNight.TEXT, null, "par heure"), "end": facts.add("Fini à", "")}
	if market:
		_live.expires = facts.add("Annonce valable", "")
	_live.warn = NightKit.paragraph("Personne n’achète à ce prix : retire la vente et baisse-le.", NightKit.px(14.0, 12.0) * k, UiNight.ALERT)
	_w.foot.add_child(_live.warn)
	var pair := HBoxContainer.new()
	pair.add_theme_constant_override("separation", roundi(10.0 * k))
	_w.foot.add_child(pair)
	var d: Dictionary = row.data
	var place := [] if market else [int(d.parcel_id), int(d.building_id), int(d.line)]
	var off := UiNight.button("Retirer l’annonce" if market else "Retirer du rayon", "danger", k, func() -> void: asked.emit("cancel_listing_pressed" if market else "cancel_sale_pressed", [int(d.id)] if market else place))
	var other := UiNight.button("Changer le prix" if market else "Voir le rayon", "neutral", k, func() -> void: asked.emit("relist_pressed" if market else "open_shelf_pressed", [int(d.id)] if market else place))
	for button: Button in [off, other]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.clip_text = true
		button.add_theme_font_size_override("font_size", roundi(NightKit.px(15.0, 13.0) * k))
		pair.add_child(button)


func _update_track() -> void:
	var row := _track(tracked)
	if row.is_empty() or _live.is_empty():
		return
	var part := float(row.sold) / maxf(row.total, 1.0)
	var seconds := _left(row)
	(_live.medal as NightMedallion).show_lot(ParcelArtCatalog.texture(row.product), part, UiNight.SELL)
	(_live.meter as NightKit.Meter).show_part(part)
	_live.sold.text = "%s sur %s" % [Money.grouped(row.sold), Money.grouped(row.total)]
	_live.rest.text = Money.grouped(row.rest)
	_live.unit.text = str(row.data.unit_text)
	_live.earned.text = str(row.data.earned_text)
	_live.pace.text = OrderDialog.rate_text(row.rate)
	_live.end.text = "%s, dans %s" % [ActivityFeed.clock(seconds), ActivityFeed.short(seconds)] if seconds >= 0.0 else "–"
	if _live.has("expires"):
		_live.expires.text = str(row.data.left_text)
	_live.warn.visible = seconds < 0.0
