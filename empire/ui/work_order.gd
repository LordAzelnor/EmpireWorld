extends RefCounted
## Les commandes de marché et de travaux ont des confirmations et des reçus distincts.
const Materials := preload("res://empire/core/game/work_materials.gd")

var _game: Node
var _panel: InfoPanel
var _actions: HBoxContainer
var _view: ParcelView
var _slot: int
var _args: Dictionary
var _last := {}
var _pending := false


func open(game: Node, args: Dictionary) -> void:
	_game = game
	_view = game._parcel_view
	_slot = game._activity_slot
	_args = args
	_game._land_form("Confirmer les travaux", int(args.parcel_id))
	_panel = game._info_panel
	_panel.set_meta("work_order", self)
	# Les offres sont défilantes, les actions restent sous le devis.
	_actions = HBoxContainer.new()
	_actions.add_theme_constant_override("separation", UiTheme.sp(6))
	_panel._scroll.get_parent().add_child(_actions)
	var scroll := _panel._scroll
	scroll.custom_minimum_size.y = maxf(0, scroll.custom_minimum_size.y - UiTheme.tap() - 14)
	_review()


func _valid() -> bool:
	return is_instance_valid(_game) and is_instance_valid(_panel) and _game._info_panel == _panel and (
		_view == null or (is_instance_valid(_view) and _view == _game._parcel_view and
		_game._parcel_view_id == int(_args.parcel_id) and _game._activity_slot == _slot))


func _label(parent: Control, message: String, color := UiTheme.TEXT) -> void:
	var label := UiTheme.label(message, UiTheme.fs(22, 12), color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(label)


## `target` : cible du tutoriel, pour que la confirmation soit désignée plutôt que la croix.
func _button(title: String, action: Callable, target := "") -> void:
	var primary := _actions.get_child_count() == 0
	var button := Button.new()
	if target != "":
		button.set_meta("tut", target)
	button.text = title
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.size_flags_stretch_ratio = 2.5 if primary else 1.0
	UiTheme.atlas_button(button, "primary" if primary else "secondary", UiTheme.tap(), UiTheme.fs(24,14))
	# Une seconde pression du même double-clic ne doit pas confirmer
	# l’étape qui vient de remplacer le devis à cet emplacement.
	button.gui_input.connect(func(event: InputEvent) -> void:
		if (event is InputEventMouseButton and event.double_click) or (event is InputEventScreenTouch and event.double_tap):
			button.accept_event())
	button.pressed.connect(action)
	_actions.add_child(button)


func _new_form(name: String) -> VBoxContainer:
	for child in _actions.get_children():
		_actions.remove_child(child)
		child.queue_free()
	_panel._scroll.scroll_vertical = 0
	return _panel.form_card(name + " · Parcelle n° %d" % _args.parcel_id)


func _reason(code: String) -> String:
	match code:
		"materials_missing": return "Stock modifié. Vérifiez les quantités manquantes."
		"warehouse_full": return "Stock plein. Libérez assez de place pour tout le devis."
		"insufficient_funds": return "Solde insuffisant pour les achats et le chantier."
		"quantity_unavailable", "listing_gone": return "Offre insuffisante ou retirée. Actualisez le devis."
		"quote_changed", "invalid_price", "price_changed": return "Le devis a changé. Vérifiez les nouvelles conditions."
		"invalid_materials": return "Cette liste de matériaux est invalide."
		_: return _game._reason_text(code)


func _changes(form: VBoxContainer, q: Dictionary) -> void:
	if _last.is_empty():
		return
	if q.stamp != _last.stamp:
		_label(form, "Travaux modifiés · vérifiez le nouveau devis.", UiTheme.ORANGE)
		if _last.cost != q.cost:
			_label(form, "Coût · %s → %s" % [Money.format(_last.cost), Money.format(q.cost)])
		if _last.minutes != q.minutes:
			_label(form, "Durée · %s → %s" % [GameTime.duration(int(_last.minutes) * 60000), GameTime.duration(int(q.minutes) * 60000)])
		var products: Dictionary = _last.needs.duplicate()
		products.merge(q.needs)
		for product: String in products:
			var old := int(_last.needs.get(product, 0))
			var amount := int(q.needs.get(product, 0))
			if amount != old:
				_label(form, "%s · %d → %d" % [DataRegistry.ruleset.product_name(product), old, amount])
	elif _last.basket != q.basket and not _last.missing.is_empty():
		_label(form, "Offres ou stock modifiés · achats %s → %s" % [Money.format(_last.total), Money.format(q.total)], UiTheme.ORANGE)


func _review(note := "") -> void:
	if not _valid():
		return
	var st: GameState = _game._state()
	var q := Materials.quote(DataRegistry.ruleset, st, _args, st.foreign_listings)
	_show(q, false, note)


func _show(q: Dictionary, purchase: bool, note := "") -> void:
	var rs: Ruleset = DataRegistry.ruleset
	var st: GameState = _game._state()
	var form := _new_form("Achat des matériaux" if purchase else "Devis de travaux")
	if note != "":
		_label(form, note, UiTheme.ORANGE)
	if q.reason != "":
		_label(form, _reason(q.reason), UiTheme.ORANGE)
		_button("Fermer", _game._close_info)
		return
	var def := rs.hq_kind(q.kind) if _args.action == "UpgradeHq" else rs.building(q.kind)
	_label(form, "%s · niveau %d · %s" % [def.name, q.target, GameTime.duration(int(q.minutes) * GameTime.MINUTE_MS)], UiTheme.GOLD)
	_changes(form, q)
	_last = q
	_label(form, "Chantier · %s" % Money.format(q.cost))
	var held := 0
	for product: String in q.needs:
		var qty := int(q.needs[product])
		var have := st.stock(product)
		var deficit := int(q.missing.get(product, 0))
		held += mini(have, qty) * MarketRules.price_cents(rs, st, _game.SEED, product)
		var row := HBoxContainer.new()
		form.add_child(row)
		var icon := TextureRect.new()
		icon.texture = ParcelArtCatalog.texture(product)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.custom_minimum_size = Vector2.ONE * UiTheme.fs(32, 24)
		row.add_child(icon)
		_label(row, "%s · besoin %d · disponible %d · manque %d" % [rs.product_name(product), qty, have, deficit],
			UiTheme.ORANGE if deficit > 0 else UiTheme.TEAL)
		if purchase:
			for item: Dictionary in q.lines:
				if item.product == product:
					_label(form, "%d × %s · frais %s · total %s" % [item.qty, Money.format(item.expected_unit_cents),
						Money.format(item.fee), Money.format(int(item.gross) + int(item.fee))])
			if q.shortfall.has(product):
				_label(form, "%d unités sans offre" % q.shortfall[product], UiTheme.ORANGE)
	if not q.needs.is_empty():
		_label(form, "Stock utilisé au cours actuel · %s (déjà détenu)" % Money.format(held), UiTheme.TEXT_SOFT)
	if not q.missing.is_empty():
		if q.shortfall.is_empty():
			_label(form, "Achats · %s dont %s de frais" % [Money.format(q.total), Money.format(q.fees)])
			_label(form, "Solde après achat · %s" % Money.format(st.cash() - int(q.total)))
		_label(form, "L’achat dépose les produits en stock. Le lancement du chantier reste à confirmer.", UiTheme.TEXT_SOFT)
	if q.shortfall.is_empty():
		_label(form, "Solde après travaux · %s" % Money.format(q.balance), UiTheme.GOLD)
	if q.blocked != "":
		_label(form, _reason(q.blocked), UiTheme.ORANGE)
	if not q.missing.is_empty():
		if not purchase:
			_button("Acheter les matériaux manquants", _submit.bind("QuoteMaterials"), "work_ok")
		elif q.blocked == "":
			_button("Confirmer l’achat · %s" % Money.format(q.total), _submit.bind("BuyMaterials"), "work_ok")
		else:
			_button("Nouveau devis", _submit.bind("QuoteMaterials"))
		if purchase:
			_button("Retour", _review)
			return
	elif q.blocked == "":
		_button("Confirmer", _submit.bind(_args.action), "work_ok")
	else:
		_button("Nouveau devis", _review)
	_button("Annuler", _game._close_info)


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
		_show(result.events[0].payload, true)
		return
	if action == "BuyMaterials":
		_last = {}
		_review("Achats terminés. Les matériaux restent en stock si vous fermez cette fenêtre.")
		return
	_game._close_info()
	_game._hud.toast("Bâtiment construit !" if int(_last.minutes) == 0 else "Chantier lancé")
	if is_instance_valid(_view) and _view == _game._parcel_view:
		_view.refresh(_game._parcel_view_info(_game._state(), int(_args.parcel_id), _slot))
		if action == "UpgradeHq":
			_view.hq_slot = int(_args.slot)
			_view.set_section("hq")
