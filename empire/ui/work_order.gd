extends RefCounted
## Devis de travaux dans une petite fenêtre : le chantier, ses matériaux, puis l'achat de ce qui manque. L'achat et le chantier ont
## chacun leur confirmation et leur reçu.
const Materials := preload("res://empire/core/game/work_materials.gd")

var _game: Node
var _panel: InfoPanel
var _dialog: NightDialog
var _view: ParcelView
var _slot: int
var _args: Dictionary
var _last := {}
var _changes := []        # [texte, couleur] : ce qui a bougé depuis le devis précédent
var _note := ""
var _purchase := false
var _pending := false


func open(game: Node, args: Dictionary) -> void:
	_game = game
	_view = game._parcel_view
	_slot = game._activity_slot
	_args = args
	_compute()
	_game._open_form("Devis de travaux", "", _fill)
	_panel.set_meta("work_order", self)


func _valid() -> bool:
	return is_instance_valid(_game) and is_instance_valid(_panel) and _game._info_panel == _panel and (
		_view == null or (is_instance_valid(_view) and _view == _game._parcel_view and
		_game._parcel_view_id == int(_args.parcel_id) and _game._activity_slot == _slot))


func _reason(code: String) -> String:
	match code:
		"materials_missing": return "Stock modifié. Vérifie les quantités manquantes."
		"warehouse_full": return "Stock plein. Libère assez de place pour tout le devis."
		"insufficient_funds": return "Solde insuffisant pour les achats et le chantier."
		"quantity_unavailable", "listing_gone": return "Offre insuffisante ou retirée. Actualise le devis."
		"quote_changed", "invalid_price", "price_changed": return "Le devis a changé. Vérifie les nouvelles conditions."
		"invalid_materials": return "Cette liste de matériaux est invalide."
		_: return _game._reason_text(code)


func _compute(note := "") -> void:
	var st: GameState = _game._state()
	_take(Materials.quote(DataRegistry.ruleset, st, _args, st.foreign_listings), false, note)


## Retient un devis et ce qui le sépare du précédent.
func _take(q: Dictionary, purchase: bool, note := "") -> void:
	_note = note
	_purchase = purchase
	_changes = _compare(q) if q.reason == "" and not _last.is_empty() and _last.reason == "" else []
	_last = q


func _compare(q: Dictionary) -> Array:
	var lines := []
	if q.stamp != _last.stamp:
		lines.append(["Travaux modifiés : vérifie le nouveau devis.", UiNight.SELL])
		if _last.cost != q.cost:
			lines.append(["Prix : %s → %s" % [Money.amount(_last.cost, true), Money.amount(q.cost, true)], UiNight.SOFT])
		if _last.minutes != q.minutes:
			lines.append(["Durée : %s → %s" % [_time(_last.minutes), _time(q.minutes)], UiNight.SOFT])
		var products: Dictionary = _last.needs.duplicate()
		products.merge(q.needs)
		for product: String in products:
			var old := int(_last.needs.get(product, 0))
			var amount := int(q.needs.get(product, 0))
			if amount != old:
				lines.append(["%s : %d → %d" % [DataRegistry.ruleset.product_name(product), old, amount], UiNight.SOFT])
	elif _last.basket != q.basket and not _last.missing.is_empty():
		lines.append(["Offres ou stock modifiés. Achats : %s → %s" % [Money.amount(_last.total, true), Money.amount(q.total, true)], UiNight.SELL])
	return lines


func _time(minutes: Variant) -> String:
	return GameTime.duration(int(minutes) * GameTime.MINUTE_MS)


func _review(note := "") -> void:
	if not _valid():
		return
	_compute(note)
	_redraw()


func _redraw() -> void:
	_dialog._scroll.scroll_vertical = 0
	_dialog.rebuild()


func _text(message: String, color := UiNight.SOFT) -> void:
	_dialog.body.add_child(NightKit.paragraph(message, NightKit.px(14.0, 13.0) * _dialog.k, color))


## `target` : cible du tutoriel, pour que la confirmation soit désignée plutôt que la croix.
func _button(title: String, role: String, action: Callable, target := "") -> void:
	var button := _dialog.add_action(title, role, action)
	if target != "":
		button.set_meta("tut", target)
	if role == "gold":
		button.size_flags_stretch_ratio = 2.4
	# Une seconde pression du même double-clic ne doit pas confirmer
	# l’étape qui vient de remplacer le devis à cet emplacement.
	button.gui_input.connect(func(event: InputEvent) -> void:
		if (event is InputEventMouseButton and event.double_click) or (event is InputEventScreenTouch and event.double_tap):
			button.accept_event())


func _fill(dialog: NightDialog) -> void:
	_dialog = dialog
	_panel = _game._info_panel
	var q := _last
	var rs: Ruleset = DataRegistry.ruleset
	var st: GameState = _game._state()
	var place := "parcelle n° %d" % _args.parcel_id
	if q.reason != "":
		dialog.set_heading("Devis de travaux", place.capitalize())
		if _note != "":
			_text(_note, UiNight.SELL)
		_text(_reason(q.reason), UiNight.ALERT)
		_button("Fermer", "neutral", _game._close_info)
		return
	var def := rs.hq_kind(q.kind) if _args.action == "UpgradeHq" else rs.building(q.kind)
	var first := int(q.target) <= 1
	dialog.set_heading("Achat des matériaux" if _purchase else str(def.name),
		("Pour %s, niveau %d" % [str(def.name), q.target] if _purchase else ("Construction" if first else "Du niveau %d au niveau %d" % [int(q.target) - 1, q.target])) + ", " + place)
	if _note != "":
		_text(_note, UiNight.GOLD_LIGHT)
	for line: Array in _changes:
		_text(line[0], line[1])
	var facts := NightKit.Facts.new(dialog.k)
	dialog.body.add_child(facts)
	if not _purchase:
		facts.add("Prix", Money.amount(q.cost, true), UiNight.GOLD_LIGHT, NightKit.DUCAT)
		facts.add("Durée", _time(q.minutes))
	var held := 0
	for product: String in q.needs:
		var qty := int(q.needs[product])
		var have := st.stock(product)
		var deficit := int(q.missing.get(product, 0))
		held += mini(have, qty) * MarketRules.price_cents(rs, st, _game.SEED, product)
		var value := facts.add_product(product, rs.product_name(product), "%s sur %s" % [Money.grouped(mini(have, qty)), Money.grouped(qty)],
			UiNight.SELL if deficit > 0 else UiNight.MAKE, "manque %s" % Money.grouped(deficit) if deficit > 0 else "")
		value.tooltip_text = "%s en stock, %s nécessaires" % [Money.grouped(have), Money.grouped(qty)]
		if _purchase:
			for item: Dictionary in q.lines:
				if item.product == product:
					facts.add("%s à %s, frais %s" % [Money.grouped(item.qty), Money.amount(item.expected_unit_cents), Money.amount(item.fee)],
						Money.amount(int(item.gross) + int(item.fee)), UiNight.TEXT, NightKit.DUCAT)
			if q.shortfall.has(product):
				facts.add("Sans offre au marché", Money.grouped(q.shortfall[product]), UiNight.ALERT)
	if not q.needs.is_empty() and held > 0:
		facts.add("Valeur du stock utilisé", Money.amount(held, true), UiNight.SOFT, NightKit.DUCAT)
	if not q.missing.is_empty() and q.shortfall.is_empty():
		facts.add("Achats, dont %s de frais" % Money.amount(q.fees, true), Money.amount(q.total, true), UiNight.GOLD_LIGHT, NightKit.DUCAT)
		facts.add("Solde après l’achat", Money.amount(st.cash() - int(q.total), true), UiNight.TEXT, NightKit.DUCAT)
	if q.shortfall.is_empty():
		facts.add("Solde après les travaux", Money.amount(q.balance, true), UiNight.TEXT if int(q.balance) >= 0 else UiNight.ALERT, NightKit.DUCAT)
	if not q.missing.is_empty():
		_text("L’achat remplit ton stock. Le chantier reste à lancer ensuite.")
	if q.blocked != "":
		_text(_reason(q.blocked), UiNight.ALERT)
	if _purchase:
		_button("Retour", "neutral", _review)
	else:
		_button("Annuler", "neutral", _game._close_info)
	if not q.missing.is_empty():
		if not _purchase:
			_button("Acheter les matériaux", "gold", _submit.bind("QuoteMaterials"), "work_ok")
		elif q.blocked == "":
			_button("Acheter pour %s" % Money.amount(q.total, true), "gold", _submit.bind("BuyMaterials"), "work_ok")
		else:
			_button("Nouveau devis", "gold", _submit.bind("QuoteMaterials"))
	elif q.blocked == "":
		_button("Construire" if first else "Améliorer", "gold", _submit.bind(_args.action), "work_ok")
	else:
		_button("Nouveau devis", "gold", _review)


func _submit(action: String) -> void:
	if _pending or not _valid():
		return
	_pending = true
	var payload := _args.duplicate()
	payload.merge({"target":_last.target, "cost":_last.cost, "epoch":_last.epoch, "work_quote":_last.stamp})
	if action == "BuyMaterials":
		payload.basket = _last.basket
		payload.confirmed = true
	Authority.send(GameCommand.make(action, payload), _done.bind(action))


func _done(result: CommandResult, action: String) -> void:
	_pending = false
	if not _valid():
		return
	if not result.accepted:
		_review(result.detail if result.detail != "" else _reason(result.reason_code))
		return
	if action == "QuoteMaterials":
		_take(result.events[0].payload, true)
		_redraw()
		return
	if action == "BuyMaterials":
		_last = {}
		_review("Achats terminés. Les matériaux restent en stock si tu fermes cette fenêtre.")
		return
	_game._close_info()
	_game._hud.toast("Bâtiment construit !" if int(_last.minutes) == 0 else "Chantier lancé")
	if is_instance_valid(_view) and _view == _game._parcel_view:
		_view.refresh(_game._parcel_view_info(_game._state(), int(_args.parcel_id), _slot))
		if action == "UpgradeHq":
			_view.hq_slot = int(_args.slot)
			_view.set_section("hq")
