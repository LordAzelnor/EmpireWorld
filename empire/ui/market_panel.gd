class_name MarketPanel
extends SaleHost
## Fenêtre « Marché » : acheter, vendre, enchères et contrats dans la même grande fenêtre. Liste à gauche, fiche et action à droite.
## Vendre un produit passe par le comptoir de vente (SaleDesk) ; enchères et contrats dessinent dans la fenêtre quand leur onglet est ouvert.

signal closed()
signal view_changed()                              # onglet ou sous-onglet : main.gd renvoie les données utiles
signal buy_pressed(listing_id: int, qty: int)
signal sell_employee_pressed(employee_id: int)
signal auction_requested(kind: String, payload: Dictionary)
signal map_pressed(parcel_id: int)

const TABS := [["buy", "Acheter", "market_buy"], ["sell", "Vendre", "market_sell"], ["auctions", "Enchères"], ["contracts", "Contrats"]]

var mode := ""
var tab := "products"                              # "products", "employees" ou "listings" (mes annonces)
var auctions: AuctionMarket
var contracts: MarketContracts
var tools: ListTools
var picked := 0                                    # annonce ou employé montré à droite
var form: PriceForm
var confirmed_debit := 0
var confirmed_unit := 0                            # prix affiché au moment de l'achat
var _info := {}
var _state := ListTools.fresh()
var _qty := ""
var _busy := false
var _list: VBoxContainer
var _note: Label
var _head_key := []
var _rows_key := []
var _right_key := []
var _step: NightKit.Stepper
var _facts := {}
var _hint: Label
var _go: Button
var energy_form: Control


func _init() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	add_child(window)
	window.closed.connect(closed.emit)
	window.tab_picked.connect(func(id: String) -> void:
		if id != mode:
			set_mode(id))
	window.refit.connect(func() -> void:
		_forget()
		_show())
	auctions = AuctionMarket.new(window)
	add_child(auctions)
	auctions.requested.connect(auction_requested.emit)
	auctions.map_pressed.connect(map_pressed.emit)
	contracts = MarketContracts.new(window)
	add_child(contracts)
	set_mode("buy")


func set_mode(id: String) -> void:
	mode = id
	tab = "products"
	_state = ListTools.fresh()
	window.setup("Marché", "", TABS, id)
	_reset()


func set_tab(id: String) -> void:
	tab = id
	_state = ListTools.fresh()
	_reset()


func _reset() -> void:
	picked = 0
	_forget()
	window.clear()
	window.scroll_to_top()
	window.scroll_to_top(true)
	auctions.activate(mode == "auctions")
	contracts.activate(mode == "contracts")
	if mode in ["buy", "sell"]:
		window.split(true)
	view_changed.emit()
	_show()


func _forget() -> void:
	form = null
	_head_key = []
	_rows_key = []
	_right_key = []
	_close_desk()


func refresh(info: Dictionary) -> void:
	_info = info
	window.set_wallet(Money.grouped(int(info.get("cash", 0)) / 100))
	_show()


## Retour : ce qui est ouvert dans la fiche se ferme avant la fenêtre.
func back() -> bool:
	if form != null:
		form.cancelled.emit()
		return true
	match mode:
		"auctions": return auctions.back()
		"contracts": return contracts.back()
	return desk != null and desk.close_price()


func show_price(cfg: Dictionary) -> PriceForm:
	if desk != null:
		return desk.show_price(cfg)
	form = PriceForm.new()
	form.setup(cfg)
	form.cancelled.connect(func() -> void:
		form = null
		_right_key = []
		_show_right())
	_show_right()
	return form


func purchase_finished() -> void:
	_busy = false
	_qty = ""
	_right_key = []
	_show()


func _show() -> void:
	if _info.is_empty():
		return
	match mode:
		"auctions": auctions.refresh(_info.get("auction_data", {}))
		"contracts":
			if _info.has("contracts"):
				contracts.update_view(_info.contracts)
		_:
			_show_left()
			_show_right()


# --- Liste -------------------------------------------------------------------------------------------------

func _source() -> Array:
	if tab == "listings":
		return _info.get("my_listings", [])
	if mode == "buy":
		return _info.get("offers_products" if tab == "products" else "offers_employees", [])
	return _info.get("team", []) if tab == "employees" else _info.get("stock", [])


## Annonces filtrées et triées, dans l'ordre affiché.
func shown() -> Array:
	return ListTools.apply(_source(), _state, func(item: Dictionary) -> String:
		return "%s %s %s %s" % [item.get("name", item.get("title", "")), item.get("seller", ""), item.get("spec_name", ""), item.get("skills_text", "")],
		func(item: Dictionary, id: String) -> bool: return item.get("family", "") == id or item.get("kind", "") == id or (id == "manager" and int(item.get("manager_level", 0)) > 0))


static func _id(item: Dictionary) -> int:
	return int(item.get("listing_id", item.get("id", 0)))


func _item() -> Dictionary:
	for item: Dictionary in _source():
		if _id(item) == picked:
			return item
	return {}


func _show_left() -> void:
	var k := window.k
	var mine: int = _info.get("my_listings", []).size()
	var key := [k, window.small, mode, tab, mine, _info.get("filters", [])]
	if key != _head_key:
		_head_key = key
		_rows_key = []
		_build_head(mine)
	_note.text = "%s sur %s places" % [Money.grouped(int(_info.get("used", 0))), Money.grouped(int(_info.get("capacity", 0)))] if tab != "employees" else "%s employés" % str(_info.get("count_text", "")).replace("/", " sur ")
	if desk != null:
		_show_desk()
		return
	var items := shown()
	if not items.any(func(item: Dictionary) -> bool: return _id(item) == picked):
		picked = _id(items[0]) if not items.is_empty() else 0
		_qty = ""
	window.split(not items.is_empty() or ListTools.filtering(_state))
	var rows := [picked, items]
	if rows == _rows_key:
		return
	_rows_key = [picked, items.duplicate(true)]
	var kept := window._left_scroll.scroll_vertical
	NightWindow.clear_box(_list)
	var list := NightKit.Rows.new(k)
	_list.add_child(list)
	for item: Dictionary in items:
		list.add_child(_row(item))
	if items.is_empty():
		_list.add_child(NightKit.gap(NightKit.px(20.0, 6.0) * k))
		_list.add_child(_nothing())
	await get_tree().process_frame
	window._left_scroll.scroll_vertical = kept


func _build_head(mine: int) -> void:
	var k := window.k
	NightWindow.clear_box(window.left)
	var kept := [desk.product, desk.tracked] if desk != null else ["", ""]   # l'en-tête change, pas le produit regardé
	_close_desk()
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", roundi(10.0 * k))
	window.left.add_child(bar)
	var entries := [["products", "Produits"], ["employees", "Employés"]]
	if mode == "sell":
		entries.append(["listings", "Mes annonces", mine])
	var pills := NightKit.pills(k, entries, tab, set_tab)
	pills.name = "Tabs"
	bar.add_child(pills)
	for i in entries.size():
		pills.get_child(i).name = str(entries[i][0])
	pills.get_child(0).set_meta("tut", "market_products" if mode == "sell" and tab != "products" else "")
	pills.get_child(1).set_meta("tut", "market_employees")
	_note = UiNight.label("", NightKit.px(15.0, 12.0) * k, UiNight.SOFT)
	_note.name = "Note"
	_note.size_flags_vertical = SIZE_SHRINK_CENTER
	bar.add_child(_note)
	window.left.add_child(NightKit.gap(NightKit.px(12.0, 6.0) * k))
	var groups := [["", "Annonces" if tab == "listings" else "Catégories"]]
	if tab == "listings":
		groups.append_array([["product", "Produits"], ["employee", "Employés"]])
	else:
		for entry: Dictionary in _info.get("filters", []):
			groups.append([str(entry.id), str(entry.name)])
		if tab == "products":
			groups.append(["energy","Énergie"])
		if tab == "employees":
			groups.append(["manager", "Managers"])
	var price := "value_cents" if mode == "sell" and tab == "employees" else "price_cents"
	var sorts := [["", "Trier"], [price, "Moins cher"], ["-" + price, "Plus cher"], ["name", "Nom, A à Z"], ["-name", "Nom, Z à A"]]
	if tab == "employees":
		sorts.append_array([["spec_name", "Par métier"], ["-spec_name", "Métier, Z à A"]])
	else:
		sorts.append_array([["-qty", "Gros lots"], ["qty", "Petits lots"], ["-total_cents", "Gros montant"], ["total_cents", "Petit montant"]])
	tools = ListTools.new(k, _state, "Produit ou vendeur" if mode == "buy" and tab == "products" else str({"employees": "Rechercher un employé", "listings": "Rechercher une annonce", "products": "Rechercher un produit"}[tab]), groups, sorts)
	tools.changed.connect(func() -> void:
		window.scroll_to_top()
		_show())
	window.left.add_child(tools)
	window.left.add_child(NightKit.gap(NightKit.px(12.0, 6.0) * k))
	_list = NightKit.column()
	window.left.add_child(_list)
	if mode == "sell" and tab == "products":
		_open_desk(_list)
		desk.product = kept[0]
		desk.tracked = kept[1]


func _show_desk() -> void:
	if not _info.has("sale"):
		return
	var sale: Dictionary = _info.sale
	var known := {}
	for row: Dictionary in sale.products:
		known[row.id] = row
	var rows := []
	for item: Dictionary in shown():
		if known.has(item.id):
			rows.append(known[item.id])
	desk.refresh({"products": rows, "sheets": sale.sheets, "tracking": sale.tracking, "note": ActivityFeed.unit(rows.size(), "produit", "produits"),
		"empty": "Aucun produit ne correspond à cette recherche." if ListTools.filtering(_state) else "Ton stock est vide."}, false)


func _nothing() -> Control:
	var k := window.k
	if ListTools.filtering(_state):
		return NightKit.empty(k, "search", "Aucun résultat", "Essaie un autre mot ou une autre catégorie.", UiNight.button("Tout afficher", "neutral", k, set_tab.bind(tab)))
	if tab == "listings":
		return NightKit.empty(k, "contract", "Aucune annonce", "Mets un produit ou un employé en vente : ton annonce apparaîtra ici.", UiNight.button("Vendre un produit", "gold", k, set_tab.bind("products")))
	if mode == "sell":
		return NightKit.empty(k, "people", "Personne dans ton équipe", "Recrute quelqu’un pour faire tourner tes lignes.", UiNight.button("Voir les offres", "gold", k, func() -> void:
			set_mode("buy")
			set_tab("employees")))
	return NightKit.empty(k, "market", "Aucune offre", "De nouvelles offres arrivent chaque jour.")


## « −2 % du cours », « au cours ».
static func _gap(part: float, of: String) -> String:
	var gap := roundi(part)
	return "au %s" % of if gap == 0 and of == "cours" else ("à sa valeur" if gap == 0 else "%s%d %% %s" % ["+" if gap > 0 else "−", absi(gap), "du cours" if of == "cours" else "de sa valeur"])


func _row(item: Dictionary) -> NightKit.Row:
	var k := window.k
	var side := NightKit.px(54.0, 42.0) * k
	var staff: bool = tab == "employees" or item.get("kind", "") == "employee"
	var medal: Control
	if staff:
		medal = NightKit.Head.new(item, side, true)
	else:
		medal = NightMedallion.make(side, 0.0, k)
		if item.get("product") == "energy":
			(medal as NightMedallion).show_energy()
		else:
			(medal as NightMedallion).show_product(ParcelArtCatalog.texture(str(item.get("product", ""))))
	var row := NightKit.Row.new(k, medal, str(item.get("name", item.get("title", ""))), " ")
	var price := int(item.get("price_cents", item.get("value_cents", 0)))
	if tab == "listings":
		row.name = "Listing%d" % _id(item)
		row.show_detail("%s%s" % ["" if staff else "%s en vente, " % Money.grouped(int(item.qty)), str(item.left_text).to_lower()])
		row.show_value(Money.amount(int(item.get("total_cents", price))), "" if staff else "%s l’unité" % ProductSheet.cents_text(price), UiNight.TEXT, true)
	elif staff:
		row.name = "Employee%d" % _id(item)
		var why := str(item.get("sale_status", "") if mode == "sell" else "")
		row.show_detail(why if not why.is_empty() else ("%s, niv. %d" % [EmployeeSheet.role(item), int(item.train_level)]), UiNight.GOLD if not why.is_empty() else UiNight.SOFT)
		row.show_value(Money.amount(price), _gap(float(item.delta_pct), "valeur") if mode == "buy" else "valeur estimée", UiNight.TEXT, true)
	else:
		row.name = "Offer%d" % _id(item)
		row.show_detail("%s chez %s" % [Money.grouped(int(item.qty)), item.seller])
		row.show_value(Money.amount(price), _gap(float(item.delta_pct), "cours"), UiNight.TEXT, true)
	row.pressed.connect(_choose.bind(_id(item)))
	row.pick(_id(item) == picked)
	return row


func _choose(id: int) -> void:
	if id == picked and form == null:
		return
	picked = id
	form = null
	_qty = ""
	var row := window.left.find_child("*%d" % id, true, false)
	var had: bool = row is NightKit.Row and row.button.has_focus()
	_show_left()
	_show_right()
	if had:
		for shown_row: Node in _list.find_children("*", "PanelContainer", true, false):
			if shown_row is NightKit.Row and shown_row.picked:
				shown_row.button.grab_focus.call_deferred(true)


# --- Fiche --------------------------------------------------------------------------------------------------

func _show_right() -> void:
	if desk != null:
		return
	var item := _item()
	var goods: bool = mode == "buy" and tab == "products"
	var key := [window.k, window.small, mode, tab, picked, form] + ([item.is_empty()] if goods else [item.duplicate(true), _busy])
	if key == _right_key:
		if goods and item.get("product") == "energy" and is_instance_valid(energy_form):
			energy_form.refresh(_info.energy)
		elif goods and not item.is_empty() and form == null:
			_update_buy()
		return
	if _right_key.is_empty() or _right_key[4] != picked:
		window.scroll_to_top(true)
	_right_key = key
	_step = null
	for box: VBoxContainer in [window.side, window.foot]:
		for child in box.get_children():
			box.remove_child(child)
			if form == null or (child != form and child != form.foot):
				child.queue_free()
	if form != null:
		window.side.add_child(form)
		window.foot.add_child(form.foot)
	elif item.is_empty():
		return
	elif goods and item.get("product") == "energy":
		energy_form = preload("res://empire/ui/energy_trade.gd").new(window, true)
		window.side.add_child(energy_form)
		energy_form.refresh(_info.energy)
	elif goods:
		_build_buy(item)
		_update_buy()
	else:
		_build_sheet(item)


func _main_button(text: String, action: Callable) -> Button:
	_go = UiNight.button(text, "gold", window.k, action)
	_go.name = "Main"
	_go.clip_text = true
	_go.custom_minimum_size.y = NightKit.px(54.0, 46.0) * window.k
	window.foot.add_child(_go)
	return _go


func _rules() -> Ruleset:   # par le chemin : les suites compilent ce fichier avant les autoloads
	return (Engine.get_main_loop() as SceneTree).root.get_node("DataRegistry").ruleset


## Acheter un produit : quantité, frais, total, puis ce qu'il restera de place et de ducats.
func _build_buy(item: Dictionary) -> void:
	var k := window.k
	var medal := NightMedallion.make(NightKit.px(96.0, 52.0) * k, 0.0, k)
	medal.show_product(ParcelArtCatalog.texture(str(item.product)))
	window.side.add_child(NightKit.hero(k, medal, str(item.name), str(item.seller)))
	window.side.add_child(NightKit.gap(NightKit.px(18.0, 6.0) * k))
	_step = NightKit.Stepper.new(k, "Quantité", NightKit.px(38.0, 24.0), true, UiNight.phone() and size.x < 800*k)
	_step.edited.connect(_set_qty)
	_step.stepped.connect(func(way: int) -> void: _set_qty(str(clampi(int(_qty) + way, 1, maxi(_most(_item()), 1)))))
	window.side.add_child(_step)
	window.side.add_child(NightKit.gap(NightKit.px(6.0, 0.0) * k))
	var fast := []
	for part: Array in [["¼", 0.25], ["½", 0.5], ["¾", 0.75], ["Max", 1.0]]:
		fast.append([part[0], func() -> void: _set_qty(str(maxi(1, roundi(_most(_item()) * float(part[1])))))])
	window.side.add_child(NightKit.shortcuts(k, fast))
	window.side.add_child(NightKit.gap(NightKit.px(12.0, 4.0) * k))
	var facts := NightKit.Facts.new(k)
	window.side.add_child(facts)
	var bps := int(_rules().sales.buyer_fee_bps)
	_facts = {"gross": facts.add("Sous-total", "–", UiNight.TEXT, NightKit.DUCAT), "total": facts.add("Total à payer", "–", UiNight.GOLD_LIGHT, NightKit.DUCAT), "room": facts.add("Place restante après achat", "–"), "unit": facts.add("Prix à l’unité", "–", UiNight.TEXT, NightKit.DUCAT),
		"gap": facts.add("Par rapport au cours", "–"), "fees": facts.add("Frais de marché, %s %%" % Money.amount(bps, true), "–", UiNight.TEXT, NightKit.DUCAT), "cash": facts.add("Solde après achat", "–", UiNight.TEXT, NightKit.DUCAT),
		"lot": facts.add("Tout le lot, frais compris", "–", UiNight.TEXT, NightKit.DUCAT), "left": facts.add("Offre", "–")}
	_hint = NightKit.paragraph("", NightKit.px(14.0, 12.0) * k, UiNight.ALERT)
	_hint.name = "Error"
	window.foot.add_child(_hint)
	_main_button("", func() -> void:
		if _busy or _go.disabled:
			return
		_busy = true
		_update_buy()
		var id := picked   # copie : l'achat peut changer la ligne choisie avant que tous l'aient reçu
		buy_pressed.emit(id, int(_qty)))


func _room() -> int:
	return maxi(int(_info.capacity) - int(_info.used), 0)


## Ce qu'on peut acheter : le lot, la place libre et le solde, frais compris.
func _most(item: Dictionary) -> int:
	if item.is_empty():
		return 0
	var price := int(item.price_cents)
	var most := mini(int(item.qty), _room())
	return TradeRules.affordable(_rules(),price,_info.cash,most)


func _set_qty(text: String) -> void:
	_qty = text
	_update_buy()


func _update_buy() -> void:
	var item := _item()
	if item.is_empty() or _step == null:
		return
	var most := _most(item)
	var price := int(item.price_cents)
	if _qty.is_empty() and not _step.field.has_focus():
		_qty = str(maxi(1, most / 2))
	var qty := int(_qty) if _qty.is_valid_int() and _qty.length() < 12 else 0
	_step.show_text(_qty, qty if qty > 0 else -1, most)
	_step.note("%s disponibles" % Money.grouped(int(item.qty)) if int(item.qty) > 1 else "1 disponible")
	var bill := TradeRules.settlement(_rules(), price * clampi(qty, 0, int(item.qty)))
	var why := ""
	var short := ""
	if qty < 1:
		why = "Écris une quantité : un nombre entier, au moins 1."
		short = "Choisis une quantité"
	elif qty > int(item.qty):
		why = "%s au maximum dans cette offre." % Money.grouped(int(item.qty))
		short = "Baisse la quantité"
	elif qty > _room():
		why = "Ton stock est plein : vends, ou agrandis un entrepôt." if _room() == 0 else "Il reste %s dans ton stock." % ActivityFeed.unit(_room(), "place", "places")
		short = "Stock plein" if _room() == 0 else "Baisse la quantité"
	elif int(bill.debit) > int(_info.cash):
		why = "Total %s d · Il te manque %s d." % [Money.amount(bill.debit),Money.amount(int(bill.debit) - int(_info.cash))]
		short = "Pas assez de ducats"
	var ok := why.is_empty()
	_facts.unit.text = Money.amount(price)
	_facts.gap.text = _gap(float(item.delta_pct), "cours")
	var priced := qty > 0 and qty <= int(item.qty)
	_facts.gross.text = Money.amount(bill.gross) if priced else "–"
	_facts.fees.text = Money.amount(int(bill.buyer_fee)) if priced else "–"
	_facts.total.text = Money.amount(int(bill.debit)) if priced else "–"
	_facts.room.text = Money.grouped(_room() - qty) if ok else "–"
	_facts.cash.text = Money.amount(int(_info.cash) - int(bill.debit)) if priced else "–"
	_facts.lot.text = Money.amount(int(item.total_cents))
	_facts.left.text = str(item.left_text).to_lower()
	_hint.text = why
	_hint.visible = not ok
	_go.disabled = not ok or _busy
	_go.text = "Achat en cours…" if _busy else ("Acheter %s" % ActivityFeed.amount(qty, str(item.name)) if ok else short)
	confirmed_unit = price
	confirmed_debit = int(bill.debit)


## Employé à recruter ou à vendre, ou annonce à moi : ce que c'est, puis l'action.
func _build_sheet(item: Dictionary) -> void:
	var k := window.k
	var staff: bool = tab == "employees" or item.get("kind", "") == "employee"
	var medal: Control
	if staff:
		medal = NightKit.Head.new(item, NightKit.px(96.0, 60.0) * k, true)
	else:
		medal = NightMedallion.make(NightKit.px(96.0, 52.0) * k, 0.0, k)
		(medal as NightMedallion).show_product(ParcelArtCatalog.texture(str(item.product)))
	window.side.add_child(NightKit.hero(k, medal, str(item.get("name", "")), EmployeeSheet.role(item) if staff else "En vente au marché"))
	window.side.add_child(NightKit.gap(NightKit.px(14.0, 6.0) * k))
	var price := int(item.get("price_cents", item.get("value_cents", 0)))
	var lead := []
	if tab == "listings":
		lead = [["Prix demandé" if staff else "Prix à l’unité", Money.amount(price), UiNight.GOLD_LIGHT, NightKit.DUCAT]]
		if not staff:
			lead.append_array([["Encore en vente", Money.grouped(int(item.qty))], ["Montant de l’annonce", Money.amount(int(item.total_cents)), UiNight.TEXT, NightKit.DUCAT]])
		lead.append(["Annonce", str(item.left_text).to_lower()])
	elif mode == "buy":
		lead = [["Prix", Money.amount(price), UiNight.GOLD_LIGHT, NightKit.DUCAT, _gap(float(item.delta_pct), "valeur")], ["Vendeur", str(item.seller)], ["Offre", str(item.left_text).to_lower()]]
		if item.has("wage_delta"):
			lead.append(["Prochaine paie", "+" + Money.amount(int(item.wage_delta)), UiNight.TEXT, NightKit.DUCAT])
	else:
		lead = [["Valeur estimée", Money.amount(price), UiNight.GOLD_LIGHT, NightKit.DUCAT], ["Poste", str(item.assignment).replace(" → ", ", ").replace(" : ", ", ").replace(" · ", ", ")]]
	if staff:
		EmployeeSheet.fill(window.side, k, item, lead)
	else:
		var facts := NightKit.Facts.new(k)
		window.side.add_child(facts)
		for part: Array in lead:
			facts.add(part[0], part[1], part[2] if part.size() > 2 else UiNight.TEXT, part[3] if part.size() > 3 else null)
	if tab == "listings":
		_main_button("Changer le prix", relist_pressed.emit.bind(picked))
		var off := UiNight.button("Retirer l’annonce", "danger", k, cancel_listing_pressed.emit.bind(picked))
		off.name = "Cancel"
		window.foot.add_child(off)
	elif mode == "buy":
		var why := str(item.get("blocked_text", ""))
		_main_button("Recrutement en cours…" if _busy else (why if not why.is_empty() else "Recruter pour %s ducats" % Money.amount(price)), func() -> void:
			if _busy:
				return
			_busy = true
			confirmed_unit = price
			_show_right()
			var id := picked
			buy_pressed.emit(id, 1))
		_go.disabled = _busy or not why.is_empty() or not bool(item.affordable)
		_go.set_meta("tut", "hire")
	else:
		var why := str(item.get("sale_status", ""))
		_main_button(why if not why.is_empty() else "Fixer son prix de vente", sell_employee_pressed.emit.bind(picked))
		_go.disabled = not why.is_empty()
