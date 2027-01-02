class_name FinanceJournal
extends Node
## Onglet « Transactions » : le journal à gauche, le reçu de l'opération choisie à droite.

const MODE_LABELS := {"hand": "Manuelle", "auto": "Automatique", "away": "Hors ligne"}
const MONTHS := ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"]
const FACTS := {"qty": "Quantité", "unit_cents": "Prix à l’unité", "gross": "Montant brut", "fees": "Frais du marché", "bonus": "Bonus", "level": "Niveau", "parcel_id": "Parcelle", "skill": "Compétence"}
const PEOPLE := ["Salaires", "Recrutement", "Cession d’employé"]

var days := 1
var mode := "all"
var flow := "all"
var selected := -1
var active := false
var entries: Array = []
var _w: NightWindow
var _income := 0
var _expenses := 0
var _since := 0
var _more := false
var _generation := 0
var _signature := ""
var _loading := false
var _error := ""
var _state: GameState
var _remote: RemoteAuthority
var _buttons := {}                # séquence → bouton de la ligne
var _day := ""


func _init(window: NightWindow) -> void:
	_w = window


func _ready() -> void:
	var timer := Timer.new()
	timer.wait_time = 1.0
	timer.autostart = true
	timer.timeout.connect(func() -> void:
		if active and _w.is_visible_in_tree() and _state != null:
			refresh(_state, _remote))
	add_child(timer)


func activate(on: bool) -> void:
	active = on
	if on:
		draw()


func refresh(st: GameState, remote: RemoteAuthority) -> void:
	_state = st
	_remote = remote
	var now := int(remote.server_time_seconds() if remote else Time.get_unix_time_from_system())
	_day = Time.get_date_string_from_unix_time(now)
	var signature := "%s/%d/%s/%s/%d" % [_day, days, mode, flow, int(st.society.get("cash_sequence", 0))]
	if signature == _signature:
		return
	_signature = signature
	_generation += 1
	_fetch(false)


func _filter(key: String, value: Variant) -> void:
	set(key, value)
	selected = -1
	_w.scroll_to_top()
	refresh(_state, _remote)
	draw()


func _local_page(cursor: Dictionary) -> Dictionary:
	var midnight := Time.get_unix_time_from_datetime_string(_day + "T00:00:00") * 1000
	var lower := midnight - (1 if days == -1 else days - 1) * 86400000
	var upper := midnight + (0 if days == -1 else 1) * 86400000
	var rows := []
	var income := 0
	var expenses := 0
	for row: Dictionary in _state.cash_entries:
		var at := int(row.at_ms)
		if at < lower or at >= upper or (mode != "all" and mode != row.mode and not (mode == "auto" and row.mode == "away")):
			continue
		var net := int(row.net)
		income += maxi(0, net)
		expenses += mini(0, net)
		if (flow == "in" and net < 0) or (flow == "out" and net > 0):
			continue
		if not cursor.is_empty() and (at > int(cursor.at_ms) or (at == int(cursor.at_ms) and int(row.seq) >= int(cursor.seq))):
			continue
		rows.append(row)
	rows.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:
		return int(a.seq) > int(b.seq) if int(a.at_ms) == int(b.at_ms) else int(a.at_ms) > int(b.at_ms))
	return {"entries":rows.slice(0, 50), "more": rows.size() > 50, "income":income, "expenses":expenses, "since_ms": _state.society.get("cash_since_ms", 0)}


func _fetch(append: bool) -> void:
	var ticket := _generation
	_loading = true
	_error = ""
	if not append:
		entries = []
		_more = false
	var cursor: Dictionary = entries.back() if append else {}
	var result := await _remote.cash_transactions(days, mode, flow, cursor) if _remote else _local_page(cursor)
	if ticket != _generation or not is_inside_tree() or is_queued_for_deletion():
		return
	_loading = false
	_error = str(result.get("error", ""))
	if _error.is_empty():
		entries.append_array(result.entries)
		_income = int(result.income)
		_expenses = int(result.expenses)
		_since = int(result.get("since_ms", 0))
		_more = result.more
	draw()


func _reset() -> void:
	days = 1
	mode = "all"
	_filter("flow", "all")


static func _date_fr(iso: String) -> String:
	return "%d %s %s" % [int(iso.substr(8, 2)), MONTHS[clampi(int(iso.substr(5, 2)) - 1, 0, 11)], iso.left(4)]


static func _tint(cents: int) -> Color:
	return UiNight.MAKE if cents > 0 else UiNight.TEXT


func _title(tx: Dictionary) -> String:
	if tx.details.has("replacement"):
		return "Remplacement de bâtiment"
	return str(tx.reason).replace(" · ", ", ")


func _source(tx: Dictionary) -> String:
	return str(tx.source).replace(" · ", ", ")


func _product(tx: Dictionary) -> String:
	return str((tx.details as Dictionary).get("product", ""))


## Ce que montre l'opération : le produit, ou un pictogramme.
func _medal(tx: Dictionary, side: float) -> Control:
	if not _product(tx).is_empty():
		var medal := NightMedallion.make(side, 0.0, _w.k)
		if _product(tx) == "energy":
			medal.show_energy()
		else:
			medal.show_product(ParcelArtCatalog.texture(_product(tx)))
		return medal
	var reason := str(tx.reason)
	return NightKit.disc(_w.k, "people" if reason in PEOPLE else ("training" if reason == "Formation" else "coin"), side)


func draw() -> void:
	if not active:
		return
	var k := _w.k
	var kept := _w._left_scroll.scroll_vertical
	var path := NodePath()
	var focus := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if focus != null and _w.left.is_ancestor_of(focus):
		path = _w.left.get_path_to(focus)
	NightWindow.clear_box(_w.left)
	_buttons.clear()
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", roundi(NightKit.px(10.0, 4.0) * k))
	NightKit.tools(_w.left, bar, k)
	var pills := NightKit.pill_row(k, [["all", "Toutes"], ["in", "Entrées"], ["out", "Sorties"]], flow, func(id: String) -> void: _filter("flow", id))
	pills.name = "Flow"
	bar.add_child(pills)
	var stretch := Control.new()
	stretch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stretch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(stretch)
	for spec: Array in [["mode", [["all", "Modes" if _w.small else "Tous les modes"], ["auto", "Auto" if _w.small else "Automatiques"], ["away", "Hors ligne"], ["hand", "Manuelles"]], "Mode de transaction"],
			["days", [["1", "Aujourd’hui"], ["-1", "Hier"], ["5", "5 jours"], ["15", "15 jours"], ["30", "30 jours"], ["90", "90 jours"]], "Période"]]:
		var key: String = spec[0]
		var menu := NightKit.options(k, spec[1], str(get(key)), func(id: String) -> void: _filter(key, int(id) if key == "days" else id))
		menu.name = key.capitalize()
		menu.accessibility_name = spec[2]
		menu.size_flags_horizontal = Control.SIZE_SHRINK_END
		menu.custom_minimum_size.x = NightKit.px(180.0 if key == "mode" else 158.0, 98.0 if key == "mode" else 127.0) * k
		bar.add_child(menu)
	_w.left.add_child(NightKit.gap(NightKit.px(16.0, 6.0) * k))
	var totals := NightKit.Totals.new(k, [["Entrées", NightKit.DUCAT], ["Sorties", NightKit.DUCAT], ["Variation nette", NightKit.DUCAT]])
	totals.name = "Totals"
	_w.left.add_child(totals)
	var sums := [_income, _expenses, _income + _expenses]
	var show_sums := func() -> void:
		for i in 3:
			totals.show_part(i, FinanceReport.money(sums[i], true), "", UiNight.MAKE if sums[i] > 0 else UiNight.TEXT)
	show_sums.call()
	totals.resized.connect(show_sums)
	_w.left.add_child(NightKit.gap(NightKit.px(6.0, 4.0) * k))
	if not _error.is_empty():
		_w.left.add_child(NightKit.empty(k, "coin", "Journal indisponible", _error, UiNight.button("Réessayer", "gold", k, _fetch.bind(not entries.is_empty()))))
	elif entries.is_empty():
		if _loading:
			_w.left.add_child(NightKit.empty(k, "clock", "Chargement…", "Le journal arrive."))
		else:
			var plain := days == 1 and mode == "all" and flow == "all"
			var text := "Rien n’est entré ni sorti aujourd’hui. Choisis une période plus longue pour revoir les jours passés." if plain else "Aucune transaction pour ces filtres."
			_w.left.add_child(NightKit.empty(k, "coin", "Aucune transaction", text,
				UiNight.button("Voir les 30 derniers jours", "gold", k, _filter.bind("days", 30)) if plain else UiNight.button("Réinitialiser les filtres", "gold", k, _reset)))
			if _since > 0:
				_w.left.add_child(_since_note())
	_list(k)
	_show_receipt()
	if not path.is_empty():
		var again := _w.left.get_node_or_null(path) as Control
		if again != null:
			again.grab_focus.call_deferred(true)
	await get_tree().process_frame
	if active:
		_w._left_scroll.scroll_vertical = kept


func _since_note() -> Label:
	return NightKit.paragraph("Journal disponible depuis le " + _date_fr(Time.get_date_string_from_unix_time(_since / 1000)), NightKit.px(14.0, 12.0) * _w.k)


func _list(k: float) -> void:
	var previous := ""
	var rows: NightKit.Rows
	for tx: Dictionary in entries:
		var date := Time.get_date_string_from_unix_time(int(tx.at_ms) / 1000)
		if date != previous:
			_w.left.add_child(NightKit.heading(k, "Aujourd’hui" if date == _day else _date_fr(date), "heure UTC" if previous.is_empty() else ""))
			rows = NightKit.Rows.new(k)
			_w.left.add_child(rows)
			previous = date
		var product := _product(tx)
		var detail := _source(tx) if product.is_empty() else "%s, %s" % [_product_name(product), _source(tx)]
		var row := NightKit.Row.new(k, _medal(tx, NightKit.px(52.0, 40.0) * k), _title(tx), detail)
		row.name = "Entry%d" % int(tx.seq)
		var hour := Time.get_time_string_from_unix_time(int(tx.at_ms) / 1000).left(5)
		row.show_value(FinanceReport.money(int(tx.net), true), hour + {"auto": ", automatique", "away": ", hors ligne"}.get(str(tx.mode), ""), _tint(int(tx.net)))
		row.pressed.connect(_choose.bind(int(tx.seq)))
		rows.add_child(row)
		_buttons[int(tx.seq)] = row.button
	if entries.is_empty():
		return
	if _more:
		var next := UiNight.button("Chargement…" if _loading else "Afficher la suite", "neutral", k, func() -> void:
			if not _loading:
				_fetch(true))
		next.name = "More"
		next.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_w.left.add_child(NightKit.gap(8.0 * k))
		_w.left.add_child(next)
	elif _since > 0 and _since / 1000 > Time.get_unix_time_from_datetime_string(_day + "T00:00:00") - (1 if days == -1 else days - 1) * 86400:
		_w.left.add_child(NightKit.gap(8.0 * k))
		_w.left.add_child(_since_note())


func _product_name(id: String) -> String:
	if id == "energy":
		return "Énergie"
	return str(get_node("/root/DataRegistry").ruleset.product_name(id))


func _choose(id: int) -> void:
	selected = id
	_w.scroll_to_top(true)
	_show_receipt()


func _show_receipt() -> void:
	NightWindow.clear_box(_w.side)
	_w.split(not entries.is_empty())
	if entries.is_empty():
		return
	var index := entries.find_custom(func(tx: Dictionary) -> bool: return int(tx.seq) == selected)
	var tx: Dictionary = entries[maxi(0, index)]
	selected = int(tx.seq)
	for seq: int in _buttons:
		var row := (_buttons[seq] as Button).get_parent() as NightKit.Row
		if row.picked != (seq == selected):
			row.pick(seq == selected)
	var k := _w.k
	var net := int(tx.net)
	_w.side.add_child(NightKit.hero(k, _medal(tx, NightKit.px(96.0, 52.0) * k), _title(tx), _source(tx)))
	_w.side.add_child(NightKit.gap(NightKit.px(14.0, 4.0) * k))
	var sum := HBoxContainer.new()
	sum.add_theme_constant_override("separation", roundi(8.0 * k))
	_w.side.add_child(sum)
	var figure := UiNight.label(FinanceReport.money(net, true), NightKit.px(32.0, 23.0) * k, _tint(net), UiNight.SEMI)
	figure.name = "Net"
	sum.add_child(figure)
	var unit := UiNight.label("ducats encaissés" if net >= 0 else "ducats dépensés", NightKit.px(15.0, 13.0) * k, UiNight.SOFT)
	unit.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sum.add_child(unit)
	_w.side.add_child(NightKit.gap(NightKit.px(8.0, 2.0) * k))
	var facts := NightKit.Facts.new(k)
	facts.name = "Receipt"
	_w.side.add_child(facts)
	var date := Time.get_datetime_string_from_unix_time(int(tx.at_ms) / 1000, true)
	facts.add("Date", _date_fr(date.left(10)))
	facts.add("Heure", date.substr(11, 5), UiNight.TEXT, null, "UTC")
	facts.add("Mode", MODE_LABELS.get(str(tx.mode), "Manuelle"))
	var details: Dictionary = tx.details
	if tx.reason == "Remboursement de démolition":
		facts.add("Construction", Money.amount(int(details.construction)), UiNight.TEXT, NightKit.DUCAT)
		facts.add("Améliorations", Money.amount(int(details.upgrades)), UiNight.TEXT, NightKit.DUCAT)
		if int(details.get("energy_lost_milli", 0)) > 0:
			facts.add("Énergie perdue", EnergyRules.exact_amount(int(details.energy_lost_milli)), UiNight.ALERT)
		if int(details.get("solar_lost_milli", 0)) > 0:
			facts.add("Dont solaire", EnergyRules.exact_amount(int(details.solar_lost_milli)), UiNight.ALERT)
		if int(details.estimated) > 0:
			facts.add("Dont estimation", Money.amount(int(details.estimated)), UiNight.SELL, NightKit.DUCAT)
		if int(details.unknown) > 0:
			facts.add("Niveaux non chiffrables", str(int(details.unknown)), UiNight.SELL)
		facts.add("Taux", "%d %%" % int(details.percent))
		if details.has("replacement"):
			facts.add("Remboursement", Money.amount(int(details.refund)), UiNight.MAKE, NightKit.DUCAT)
			facts.add(str(details.replacement_name), FinanceReport.money(-int(details.new_cost)), UiNight.SELL, NightKit.DUCAT)
	if not _product(tx).is_empty():
		facts.add("Produit", _product_name(_product(tx)))
	for person: Dictionary in details.get("employees", []):
		facts.add(str(person.name), FinanceReport.money(-int(person.wage)), UiNight.TEXT, NightKit.DUCAT)
	for key: String in FACTS:
		if not details.has(key) or (key == "bonus" and int(details.bonus) == 0) or (key == "gross" and details.has("employees") and int(details.get("bonus", 0)) == 0):
			continue
		match key:
			"unit_cents", "gross": facts.add(FACTS[key], FinanceReport.money(int(details[key])), UiNight.TEXT, NightKit.DUCAT)
			"fees": facts.add(FACTS[key], FinanceReport.money(-int(details[key])), UiNight.TEXT, NightKit.DUCAT)
			"bonus": facts.add(FACTS[key], FinanceReport.money(int(details[key]), true), UiNight.MAKE, NightKit.DUCAT)
			"qty": facts.add(FACTS[key], Money.grouped(int(details[key])))
			"parcel_id": facts.add(FACTS[key], "n° %s" % str(details[key]))
			_: facts.add(FACTS[key], str(details[key]))
	facts.add("Solde avant", FinanceReport.money(int(tx.before_cents)), UiNight.TEXT, NightKit.DUCAT)
	facts.add("Solde après", FinanceReport.money(int(tx.after_cents)), UiNight.GOLD_LIGHT, NightKit.DUCAT)
