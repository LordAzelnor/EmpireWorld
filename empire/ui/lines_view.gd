class_name LinesView
extends Node
## Onglet « Production » ou « Rayons » de la fenêtre d'un bâtiment. À gauche ses lignes ; à droite le formulaire de la ligne libre
## choisie, ou la fiche de celle qui tourne. Entre deux états du jeu, le temps restant et l'avancement suivent l'horloge.
## Affichage pur : chaque geste part par `asked`, la vue parcelle le transmet.

signal asked(kind: String, args: Array)

const Visuals := preload("res://empire/ui/parcel_visuals.gd")

var line := -1                    # ligne montrée à droite
var form: OrderDialog             # formulaire de la ligne libre
var recipe := 0                   # recette proposée en premier
var _w: NightWindow
var _info := {}
var _back := false
var _memory := {}
var _rows := []                   # chaque ligne, lue de l'état du jeu
var _left_key := []
var _right_key := []
var _banner: NightKit.Banner
var _items := {}                  # numéro de ligne → ligne de liste
var _live := {}                   # textes de la fiche qui changent chaque seconde
var _clock := 0.0


func _init(window: NightWindow, first: int) -> void:
	_w = window
	line = first
	_w.split(true)


## `back` : un bouton ramène à la vue précédente.
func refresh(info: Dictionary, back: bool) -> void:
	_info = info
	_back = back
	_read()
	if line < 0 or line >= _rows.size():
		line = 0
		for row: Dictionary in _rows:
			if row.kind == "free":
				line = int(row.line)
				break
	_show_left()
	_show_right()


## Ferme la liste de l'équipe si elle est ouverte. Faux s'il n'y avait rien à fermer.
func back() -> bool:
	return is_instance_valid(form) and form.back()


func _process(delta: float) -> void:
	_clock += delta
	if _clock < 1.0 or _info.is_empty() or not _w.is_visible_in_tree():
		return
	_clock = 0.0
	_read()
	_update_left()
	_update_sheet()


func _shop() -> bool:
	return _info.has("sales_lines")


func _word() -> String:
	return "Rayon" if _shop() else "Ligne"


## Même temps restant que la barre du bas (ActivityFeed) ; la cause d'une pause vient de la vue parcelle.
func _read() -> void:
	var feed := {}
	for live: Dictionary in ActivityFeed.at(_info.get("activity", []), _memory, Time.get_ticks_msec() / 1000.0):
		feed[int(live.line)] = live
	_rows = []
	var works := bool(_info.building.upgrading)
	for d: Dictionary in _info.sales_lines if _shop() else _info.building.lines:
		var live: Dictionary = feed.get(int(d.index), {})
		var row := {"line": int(d.index), "kind": "free", "left": float(live.get("left", -1.0)), "endless": bool(live.get("endless", false)), "cause": "Travaux en cours" if works else ""}
		if _shop() and bool(d.busy):
			row.merge({"kind": "sale", "product": str(d.product_id), "name": str(d.product), "done": int(d.sold), "total": int(d.qty), "ratio": float(d.ratio)}, true)
			if not works and not bool(d.speed_ok):
				row.cause = "Personne n’achète à ce prix"
		elif not _shop() and not (d.queue as Array).is_empty():
			var order: Dictionary = d.queue[0]
			row.merge({"kind": "prod", "product": str(order.product_id), "name": str(order.product), "done": int(order.made), "total": int(order.total), "task": str(order.task_id),
				"ratio": float(live.get("ratio", maxf(float(d.order_ratio), 0.0))), "state": str(d.state), "missing": str(d.missing_id)}, true)
			if not works:
				match str(d.state):
					"no_staff": row.cause = "Aucun employé"
					"missing_input": row.cause = "Manque " + ActivityFeed.amount(int(d.missing_qty), str(d.missing_name))
					"storage_full": row.cause = "Stock plein"
					"energy": row.cause = "Énergie insuffisante"
		_rows.append(row)


# --- Lignes ------------------------------------------------------------------------------------------------

func _show_left() -> void:
	var b: Dictionary = _info.building
	var key := [_w.k, _w.small, line, _back, _info.get("read_only", false), b.type, b.level, b.upgrading, _rows.map(func(row: Dictionary) -> Array: return [row.kind, row.get("product", ""), row.cause == ""])]
	if key != _left_key:
		_left_key = key
		_build_left()
	_update_left()


func _build_left() -> void:
	var k := _w.k
	var b: Dictionary = _info.building
	NightWindow.clear_box(_w.left)
	_items = {}
	_banner = null
	if _back:
		_w.left.add_child(NightKit.small_button(k, "Retour", "left", asked.emit.bind("back", [])))
		_w.left.add_child(NightKit.gap(NightKit.px(14.0, 6.0) * k))
	if not _w.small:
		var path := Visuals.picture_path(str(b.type), int(b.level))
		_banner = NightKit.Banner.new(k, load(path) if ResourceLoader.exists(path) else null, asked.emit.bind("works" if b.upgrading else "upgrade", []))
		_banner.button.set_meta("tut", "upgrade_site")
		_w.left.add_child(_banner)
		_w.left.add_child(NightKit.gap(12.0 * k))
	_w.left.add_child(NightKit.heading(k, "Rayons" if _shop() else "Lignes de production", ActivityFeed.unit(_rows.size(), "ouvert" if _shop() else "ouverte", "ouverts" if _shop() else "ouvertes")))
	_w.left.add_child(NightKit.gap(NightKit.px(10.0, 4.0) * k))
	var list := NightKit.Rows.new(k)
	_w.left.add_child(list)
	for row: Dictionary in _rows:
		var medal := NightMedallion.make(NightKit.px(54.0, 42.0) * k, NightKit.px(4.0, 3.0) * k, k)
		var free: bool = row.kind == "free"
		var item := NightKit.Row.new(k, medal, "%s %d" % [_word(), int(row.line) + 1] if free else str(row.name), " ")
		item.name = "Line%d" % int(row.line)
		if free:
			medal.show_free()
			item.show_detail("Libre, choisis ce que tu y vends" if _shop() else "Libre, choisis un produit")
			item.show_value("Libre", "", UiNight.GOLD)
			item.button.set_meta("tut", "add_order")
		item.pressed.connect(func() -> void:
			if line != int(row.line):
				asked.emit("pick", [int(row.line)]))
		list.add_child(item)
		item.pick(int(row.line) == line)
		_items[int(row.line)] = {"row": item, "medal": medal}
	if not b.upgrading and not _info.get("read_only", false) and not _info.get("foreign_owner", false):
		var action := NightKit.small_button(k, "Personnel · Affecter à la ligne %d" % (line + 1), "", asked.emit.bind("team", [line]))
		action.name = "AssignLineStaff"
		action.custom_minimum_size.y = maxf(UiTheme.tap(), action.custom_minimum_size.y)
		_w.left.add_child(action)
	for closed: Array in _closed_lines():
		var lock := NightMedallion.make(NightKit.px(44.0, 34.0) * k, NightKit.px(3.0, 2.0) * k, k)
		lock.show_locked()
		var item := NightKit.Row.new(k, lock, "%s %d" % [_word(), int(closed[0]) + 1], "S’ouvre au niveau %d" % int(closed[1]), true)
		item.name = "LineLocked%d" % int(closed[0])
		list.add_child(item)


## Lignes que les prochains niveaux du bâtiment ouvrent : [[numéro, niveau], …].
func _closed_lines() -> Array:
	var rs: Ruleset = get_node("/root/DataRegistry").ruleset
	var def := rs.building(str(_info.building.type))
	var found := []
	for level in range(1, rs.building_max_level() + 1):
		while _rows.size() + found.size() < rs.lines_for(def, level):
			found.append([_rows.size() + found.size(), level])
	return found


func _update_left() -> void:
	if _banner != null:
		var b: Dictionary = _info.building
		_banner.level.text = "Niveau %d" % int(b.level)
		_banner.side_note.text = "sur %d" % int(b.max_level)
		_banner.meter.show_part(float(b.level) / maxf(float(b.max_level), 1.0))
		_banner.button.visible = bool(b.upgrading) or not (b.upgrade as Dictionary).is_empty()
		if b.upgrading:
			_banner.level.text = "Niveau %d" % int(b.upgrade_to)
			_banner.side_note.text = "en travaux, " + str(b.upgrade_left_text)
			_banner.meter.show_part(float(b.up_ratio))
			_banner.button.text = "Accélérer"
	for row: Dictionary in _rows:
		if row.kind == "free" or not _items.has(int(row.line)):
			continue
		var item: NightKit.Row = _items[int(row.line)].row
		var color := _color(row)
		(_items[int(row.line)].medal as NightMedallion).show_lot(ParcelArtCatalog.texture(str(row.product)), float(row.ratio), color)
		item.show_detail(str(row.cause) if row.cause != "" else _count(row), UiNight.ALERT if row.cause != "" else UiNight.SOFT)
		item.show_progress(float(row.ratio), color)
		item.show_value(_time(row), ActivityFeed.ends(row.left) if row.left >= 0.0 else (_count(row) if row.cause != "" else ""))


func _color(row: Dictionary) -> Color:
	return UiNight.PALE if row.cause != "" else (UiNight.SELL if row.kind == "sale" else UiNight.MAKE)


func _count(row: Dictionary) -> String:
	if int(row.total) <= 0:
		return "%s produits" % Money.grouped(int(row.done))
	return "%s sur %s%s" % [Money.grouped(int(row.done)), Money.grouped(int(row.total)), " vendus" if row.kind == "sale" else ""]


func _time(row: Dictionary) -> String:
	return "En pause" if row.cause != "" else ActivityFeed.time(row)


# --- Fiche de droite -----------------------------------------------------------------------------------------

func _show_right() -> void:
	var row: Dictionary = _rows[line]
	var key := [_w.k, _w.small, line, row.kind, row.get("task", row.get("product", "")), row.cause, _info.building.upgrading]
	if row.kind == "free":
		key = [_w.k, _w.small, line, row.kind]
	if key == _right_key:
		if is_instance_valid(form):
			form.refresh(_sale_order() if _shop() else _production_order())
		_update_sheet()
		return
	var moved: bool = _right_key.is_empty() or _right_key[2] != line or _right_key[3] != row.kind
	_right_key = key
	NightWindow.clear_box(_w.side)
	NightWindow.clear_box(_w.foot)
	_live = {}
	form = null
	if moved:
		_w.scroll_to_top(true)
	if row.kind != "free":
		_build_sheet(row)
		_update_sheet()
		return
	form = OrderDialog.new()
	_w.side.add_child(form)
	_w.foot.add_child(form.foot)
	form.market_requested.connect(asked.emit.bind("market", []))
	form.confirmed.connect(func(product: Variant, qty: int, unit: int) -> void: asked.emit("sell", [str(product), line, qty, unit]))
	form.open(_sale_order() if _shop() else _production_order())


## Production : un produit par recette du bâtiment, avec l'équipe et les matières de la société.
func _production_order() -> Dictionary:
	var b: Dictionary = _info.building
	var d: Dictionary = b.lines[line]
	var mult := maxi(int(d.mult), 1)
	var items := []
	var chosen := 0
	for rec: Dictionary in b.recipes:
		var names := {}
		var have := {}
		for i: Dictionary in rec.inputs:
			names[str(i.id)] = str(i.name)
			have[str(i.id)] = int(i.have)
		for o: Dictionary in rec.outputs:
			names[str(o.id)] = str(o.name)
		var out: Dictionary = rec.outputs[0]
		var sheet: Dictionary = _info.sale.sheets.get(str(out.id), {})
		if int(rec.idx) == recipe:
			chosen = items.size()
		items.append({"id": int(rec.idx), "name": str(out.name), "stock": int(sheet.get("stock", 0)), "ref_cents": int(sheet.get("ref_cents", 0)), "mult": mult,
			"unit_mh": ProductionRules.unit_milli_hours(rec.raw, mult), "raw": rec.raw, "have": have, "names": names, "e_cycle_milli": int(rec.energy_cycle) * 1000, "batch": int(rec.batch)})
	var site: Dictionary = _info.sites[_info.activity_slot]
	return {"kind": "production", "tick_s": float(_info.tick_s), "max_hours": int(_info.max_hours), "items": items, "select": chosen,
		"energy_milli": int(_info.energy_now_milli), "energy_cap_milli": int(_info.energy_cap_milli), "roster": b.roster, "line": line, "bid": int(b.building_id), "slots": int(b.slots),
		"refresh_roster": b.refresh_roster, "project_team": b.project_team, "launch_team": b.launch_team, "recipe_revision": b.recipe_revision,
		"bonus": ParcelView.cadence_bonus(str(site.get("bonus_text", ""))), "favored": bool(site.get("favored", false)), "biome": str(_info.biome)}


## Vente : les produits en stock que ce rayon accepte, avec le prix et la vitesse propres à l'emplacement.
func _sale_order() -> Dictionary:
	var items := []
	var steps := []
	var pending := {}
	var error := {}
	for entry: Dictionary in _info.get("sellable", []):
		var sheet: Dictionary = _info.sale.sheets.get(str(entry.id), {})
		if sheet.is_empty():
			continue
		steps = sheet.speed_steps
		pending[sheet.id] = sheet.pending
		error[sheet.id] = sheet.error
		for target: Dictionary in sheet.channels[1].targets:
			if int(target.building_id) == int(_info.building.building_id) and int(target.line) == line and bool(target.free) and int(target.capacity_free) > 0:
				items.append({"id": str(sheet.id), "name": str(sheet.name), "stock": int(sheet.stock), "room": int(target.capacity_free), "max_qty": mini(int(sheet.stock), int(target.capacity_free)),
					"ref_cents": int(sheet.ref_cents), "max_unit": int(sheet.max_unit), "base_rate_milli": int(target.base_rate_milli), "tol_ref_cents": int(target.tol_ref_cents), "revenue_permille": int(target.revenue_permille), "tariff": target.tariff})
	return {"kind": "sale", "energy_milli": int(_info.energy_now_milli), "tick_s": float(_info.tick_s), "max_hours": int(_info.max_hours), "speed_steps": steps, "items": items, "pending": pending, "error": error}


## Fiche d'une ligne qui tourne.
func _build_sheet(row: Dictionary) -> void:
	var k := _w.k
	var shop := _shop()
	var medal := NightMedallion.make(NightKit.px(96.0, 52.0) * k, NightKit.px(5.0, 3.0) * k, k)
	var state: String = str(row.cause) if row.cause != "" else ("En vente" if shop else "En production")
	var hero := NightKit.hero(k, medal, str(row.name), state)
	if row.cause != "":
		(hero.find_child("Detail", true, false) as Label).add_theme_color_override("font_color", UiNight.ALERT)
	_w.side.add_child(hero)
	_w.side.add_child(NightKit.gap(NightKit.px(18.0, 6.0) * k))
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", roundi(7.0 * k))
	_w.side.add_child(top)
	var done := UiNight.label("", NightKit.px(32.0, 24.0) * k, UiNight.TEXT, UiNight.SEMI)
	var total := NightKit.line("", NightKit.px(16.0, 13.0) * k, UiNight.SOFT)
	var time := UiNight.label("", NightKit.px(18.0, 15.0) * k, UiNight.TEXT, UiNight.SEMI)
	for part: Label in [done, total, time]:
		top.add_child(part)
	total.size_flags_vertical = Control.SIZE_SHRINK_END
	total.custom_minimum_size.y = NightKit.px(36.0, 26.0) * k
	var meter := NightKit.Meter.new(NightKit.px(6.0, 5.0) * k)
	_w.side.add_child(NightKit.gap(NightKit.px(8.0, 4.0) * k))
	_w.side.add_child(meter)
	_w.side.add_child(NightKit.gap(NightKit.px(12.0, 5.0) * k))
	var facts := NightKit.Facts.new(k)
	_w.side.add_child(facts)
	_live = {"medal": medal, "done": done, "total": total, "time": time, "meter": meter}
	_live.end = facts.add("Fini à", "–")
	_live.pace = facts.add("Cadence", "–", UiNight.TEXT, null, "par heure")
	if shop:
		_live.earned = facts.add("Encaissé", "–", UiNight.GOLD_LIGHT, NightKit.DUCAT)
		_live.unit = facts.add("Prix à l’unité", "–", UiNight.TEXT, NightKit.DUCAT)
		_live.gap = facts.add("Écart avec le cours", "–")
	else:
		_live.worth = facts.add("Valeur à la fin", "–", UiNight.TEXT, NightKit.DUCAT)
	_live.back = facts.add("Énergie rendue à l’arrêt", "–")
	var bonus := ParcelView.cadence_bonus(str(_info.sites[_info.activity_slot].get("bonus_text", "")))
	if bonus != "":
		facts.add("Bonus de la parcelle", bonus)
	var crew: Array = _info.building.roster.filter(func(card: Dictionary) -> bool:
		return int(card.person.assigned) == int(_info.building.building_id) and int(card.person.get("line", 0)) == line)
	if not crew.is_empty():
		var faces := HBoxContainer.new()
		faces.add_theme_constant_override("separation", roundi(NightKit.px(6.0, 16.0) * k))
		var most := 3 if _w.small else 5
		for card: Dictionary in crew.slice(0, most):
			faces.add_child(NightKit.Head.new(card, NightKit.px(36.0, 28.0) * k).touchable(card, k))
		if crew.size() > most or (crew.size() < 3 and not _w.small):
			var names := ", ".join(crew.map(func(card: Dictionary) -> String: return str(card.name).get_slice(" ", 0)))
			faces.add_child(UiNight.label(names if crew.size() < 3 else "+%d" % (crew.size() - most), NightKit.px(15.0, 13.0) * k, UiNight.TEXT, UiNight.MEDIUM))
		facts.add_control("Équipe", faces)
	_build_actions(row)


## Bas de la fiche : ce qui débloque une pause, puis « Arrêter » (deux appuis) et « Accélérer ».
func _build_actions(row: Dictionary) -> void:
	var k := _w.k
	if row.get("state", "") == "no_staff" and not _info.building.upgrading:
		var assign := UiNight.button("Affecter un employé", "gold", k, asked.emit.bind("team", [line]))
		assign.set_meta("tut", "goto_team")
		_w.foot.add_child(assign)
	elif row.cause != "" and row.get("state", "") in ["missing_input", "storage_full"]:
		_w.foot.add_child(UiNight.button("Voir le stock", "gold", k, asked.emit.bind("stock", [str(row.missing)])))
	var pair := HBoxContainer.new()
	pair.add_theme_constant_override("separation", roundi(10.0 * k))
	_w.foot.add_child(pair)
	var stop := NightKit.Sure.new(k, "Arrêter")
	stop.name = "Stop"
	stop.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stop.confirmed.connect(asked.emit.bind("stop_sale" if _shop() else "stop", [line]))
	pair.add_child(stop)
	if not _shop():
		var boost := NightKit.with_picture(UiNight.button("Accélérer", "neutral", k, asked.emit.bind("boost", [line, str(row.task)])), NightKit.TOKEN, 22.0 * k, k)
		boost.name = "Boost"
		boost.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		boost.size_flags_stretch_ratio = 1.5
		pair.add_child(boost)


func _update_sheet() -> void:
	if _live.is_empty() or line >= _rows.size() or _rows[line].kind == "free":
		return
	var row: Dictionary = _rows[line]
	var color := _color(row)
	(_live.medal as NightMedallion).show_lot(ParcelArtCatalog.texture(str(row.product)), float(row.ratio), color)
	(_live.meter as NightKit.Meter).show_part(float(row.ratio), color)
	_live.done.text = Money.grouped(int(row.done))
	_live.total.text = ("sur %s%s" % [Money.grouped(int(row.total)), " vendus" if row.kind == "sale" else ""]) if int(row.total) > 0 else "produits"
	_live.time.text = _time(row)
	_live.end.text = ActivityFeed.clock(row.left) if row.left >= 0.0 else "–"
	_live.back.text = OrderDialog.energy_text(int((_info.sales_lines if row.kind == "sale" else _info.building.lines)[line].energy_back))
	if row.kind == "sale":
		var d: Dictionary = _info.sales_lines[line]
		_live.pace.text = OrderDialog.rate_text(int(d.rate_milli))
		_live.earned.text = str(d.earned_text)
		_live.unit.text = str(d.price_text)
		_live.gap.text = "aucun" if int(d.price_gap) == 0 else "%s%d %%" % ["+" if int(d.price_gap) > 0 else "−", absi(int(d.price_gap))]
	else:
		_live.pace.text = OrderDialog.rate_text(int(_info.building.lines[line].rate_milli))
		var ref := int(_info.sale.sheets.get(str(row.product), {}).get("ref_cents", 0))
		_live.worth.text = Money.amount(int(row.total) * ref) if int(row.total) > 0 and ref > 0 else "–"
