extends VBoxContainer
## Fiche intégrée aux deux comptoirs du marché. Le serveur recalcule ce même devis.
var stepper: NightKit.Stepper
var confirm: Button
var hint: Label
var facts := {}
var buy := true
var quote := {}
var _data := {}
var _text := "1"
var _pending := false
var _changed := false


func _init(window: NightWindow, purchasing: bool) -> void:
	buy = purchasing
	var k := window.k
	var head := HBoxContainer.new()
	head.add_child(UiNight.icon("bolt", 26 * k, UiNight.GOLD_LIGHT))
	head.add_child(UiNight.label("Énergie" if buy else "Énergie solaire", NightKit.px(21, 17) * k, UiNight.TEXT, UiNight.SEMI))
	add_child(head)
	stepper = NightKit.Stepper.new(k, "Quantité", NightKit.px(38, 24), true, UiNight.phone())
	stepper.edited.connect(_edit)
	stepper.stepped.connect(func(n: int) -> void: _edit(str(clampi(int(_text)+n, 1, maxi(1,quote.most)))))
	add_child(stepper)
	var fast := []
	for part: Array in [["¼", 0.25], ["½", 0.5], ["¾", 0.75], ["Max", 1.0]]:
		fast.append([part[0], func() -> void: _edit(str(maxi(1,roundi(int(quote.most)*float(part[1])))))])
	add_child(NightKit.shortcuts(k, fast))
	var grid := NightKit.Facts.new(k)
	add_child(grid)
	facts.unit = grid.add("Cours à l’unité", "", UiNight.TEXT, NightKit.DUCAT)
	facts.gross = grid.add("Sous-total" if buy else "Brut après saturation", "", UiNight.TEXT, NightKit.DUCAT)
	facts.fee = grid.add("Frais de marché", "", UiNight.TEXT, NightKit.DUCAT)
	facts.net = grid.add("Total payé" if buy else "Net reçu", "", UiNight.GOLD_LIGHT, NightKit.DUCAT)
	facts.cash = grid.add("Solde après échange", "", UiNight.TEXT, NightKit.DUCAT)
	facts.capacity = grid.add("Réserve après échange", "")
	facts.volume = grid.add("Volume disponible", "")
	add_child(NightKit.paragraph("L’énergie achetée ne peut pas être revendue." if buy else "Seule la part solaire stockée est revendable. Le cours baisse avec le volume vendu.", NightKit.px(15,13)*k))
	hint = NightKit.paragraph("", NightKit.px(14,12)*k, UiNight.ALERT)
	window.foot.add_child(hint)
	confirm = UiNight.button("", "gold", k, _send)
	confirm.custom_minimum_size.y = NightKit.px(54,46)*k
	window.foot.add_child(confirm)


func _edit(value: String) -> void:
	_text = value
	quote = {}
	_changed = false
	refresh(_data)


func refresh(data: Dictionary) -> void:
	_data = data
	var qty := int(_text) if _text.is_valid_int() and _text.length() <= 9 else 0
	var latest := TradeRules.energy_quote(data.rs, data.state, data.seed_value, buy, qty)
	if not quote.is_empty() and not _pending and latest.request != quote.request:
		_changed = true
	quote = latest
	stepper.show_text(_text, qty if qty > 0 else -1, quote.most)
	stepper.note(("Place libre · %d" if buy else "Revendable · %d") % quote.free)
	var valid: bool = qty > 0 and qty <= quote.volume
	for key: String in ["unit","gross","fee","net","cash"]:
		var value: int = {"unit":quote.price,"gross":quote.gross,"fee":quote.fee,"net":absi(quote.delta),"cash":quote.balance}[key]
		facts[key].text = Money.amount(value) if valid or key == "unit" else "–"
	facts.capacity.text = "%s / %s" % [EnergyRules.exact_amount(quote.now + (qty if buy else -qty)*1000), EnergyRules.exact_amount(quote.cap)] if valid and qty <= quote.free else "–"
	facts.volume.text = Money.grouped(quote.volume)
	hint.text = quote.reason if not quote.reason.is_empty() else ("Cours mis à jour. Vérifie le montant." if _changed else "")
	hint.visible = not hint.text.is_empty()
	confirm.disabled = _pending or quote.reason != ""
	confirm.text = "Échange en cours…" if _pending else ("Revoir le devis" if _changed else ("Acheter" if buy else "Vendre") + " · " + Money.amount(absi(quote.delta)) + " d")


func _send() -> void:
	if _pending or confirm.disabled:
		return
	refresh(_data)
	if _changed:
		_changed = false
		refresh(_data)
		return
	if confirm.disabled:
		return
	_pending = true
	refresh(_data)
	_data.action.call(quote.request.duplicate(), self)


func finish(ok: bool) -> void:
	_pending = false
	_changed = not ok
	if ok:
		_text = "1"
		quote = {}
	refresh(_data)
