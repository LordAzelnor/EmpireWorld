class_name AuctionMarket
extends Node
## Onglet « Enchères » du marché : la liste des lots à gauche, le lot choisi et l'offre à droite. L'horloge ne reconstruit jamais le
## formulaire. Affichage et saisie seulement : `requested` porte la commande, les règles sont dans ParcelAuction.

signal requested(kind: String, payload: Dictionary)
signal map_pressed(parcel_id: int)

const Rules = preload("res://empire/core/game/parcel_auction.gd")
const Social = preload("res://empire/ui/social_parcels.gd")
const Visuals := preload("res://empire/ui/parcel_visuals.gd")
const NAMES = {"all":"En cours","bids":"Mes offres","mine":"Mes ventes","sell":"Vendre une parcelle"}
const RESULTS = {"withdrawn":"Retirée","unsold":"Invendue","cancelled":"Annulée","sold":"Vendue"}

var active := false
var st: GameState
var rs: Ruleset
var parcels := {}
var regions := []
var clock: Callable
var status := "loading"
var mode := "all"
var selected := ""
var query := ""
var draft := ""
var busy := false
var message := ""
var _w: NightWindow
var _sale := {}
var _q := {}
var _catalog: VBoxContainer
var _step: NightKit.Stepper
var _amount: LineEdit
var _submit: Button
var _total: Label
var _left: Label
var _warning: Label
var _dialog: NightDialog
var _clock_labels := {}           # texte → lot dont il montre le temps restant
var _last_second := -1
var _stamp := ""
var _expired := false
var _tools_key := []
var _shown := ""                  # lot affiché à droite : le défilement reste s'il ne change pas


func _init(window: NightWindow) -> void:
	_w = window


func activate(on: bool) -> void:
	active = on
	_stamp = ""
	_tools_key = []
	_clock_labels.clear()
	if on:
		_w.split(true)
	else:
		dismiss()


func refresh(data: Dictionary) -> void:
	if data.is_empty():
		draw()
		return
	st = data.state
	rs = data.rs
	parcels = data.parcels
	regions = data.regions
	clock = data.clock
	status = data.status
	if not active:
		return
	# Ne pas perdre le curseur sur une synchronisation sans changement du devis.
	var fingerprint := [_w.k, _w.small, st.world_sales, st.cash(), st.level(), st.owned_count(),status,rs.published]
	if mode == "sell":
		fingerprint.append([st.parcel_development,st.buildings,st.employees,StockRules.used(st)])
	var stamp := JSON.stringify(fingerprint).sha256_text()
	if stamp == _stamp:
		return
	_stamp = stamp
	var newer: Dictionary = st.world_sales.get(selected,{})
	if is_instance_valid(_dialog) and (status != "online" or (_sale.get("status") == "ready" and Rules.preview(rs,st,int(_sale.pid)).quote != _sale.quote)):
		dismiss()
		message = "Le lot a changé : vérifie la vente."
	if _sale.get("status") == "open" and not newer.is_empty() and not _sale.mine and not _sale.lead and not busy:
		var updated := Rules.quote(rs,st,parcels[int(newer.pid)],newer)
		if _q.has("minimum") and (updated.reason != _q.reason or updated.minimum != _q.minimum):
			dismiss()
			message = "Les montants ont changé : vérifie-les."
	if _sale.get("status") == "open" and not busy and int(newer.get("version",-1)) != int(_sale.version):
		dismiss()
		message = "Nouvelle offre : vérifie le minimum." if newer.get("status") == "open" else "Enchère clôturée."
		if not newer.is_empty() and newer.status != "open":
			mode = "mine" if newer.mine else "bids"
	draw()


func focus_sale(id: String) -> void:
	var item: Dictionary = st.world_sales.get(id,{})
	if item.is_empty():
		choose("all")
		message = "Enchère clôturée ou indisponible."
		draw()
		return
	choose("mine" if item.mine else ("bids" if item.seen else "all"),id)


func choose(group: String, id := "") -> void:
	mode = group
	query = ""
	selected = id
	draft = ""
	message = ""
	_tools_key = []
	if active:
		_w.scroll_to_top()
	draw()


func _pick(id: String) -> void:
	if id != selected:
		draft = ""
	message = ""
	selected = id
	draw()


## Retour ferme d'abord la confirmation ouverte.
func back() -> bool:
	return dismiss()


func _now() -> int:
	return int(clock.call()) if clock.is_valid() else 0


func _seconds(sale: Dictionary) -> int:
	return ceili((int(sale.end_ms) - _now()) / 1000.0)


## « 4 h 54 », puis minutes et secondes dans la dernière heure.
static func _left_text(seconds: int) -> String:
	return ActivityFeed.short(seconds) if seconds >= 3600 else ("%d min %02d s" % [seconds / 60, seconds % 60] if seconds >= 60 else "%d s" % seconds)


func _time(sale: Dictionary, sentence := false) -> String:
	if sale.status == "ready":
		return "Disponible" if sale.reason.is_empty() else "Indisponible"
	if sale.status != "open":
		return "Remportée" if sale.lead and sale.status == "sold" else str(RESULTS.get(sale.status, "Terminée"))
	var seconds := _seconds(sale)
	if seconds <= 0:
		return "Clôturée"
	return "fin dans %s" % _left_text(seconds) if sentence else "%s, dans %s" % [ActivityFeed.clock(seconds), _left_text(seconds)]


func _process(_delta: float) -> void:
	if not active or not _w.is_visible_in_tree() or not clock.is_valid():
		return
	var second := _now() / 1000
	if second == _last_second:
		return
	_last_second = second
	for l in _clock_labels.keys():
		if is_instance_valid(l):
			l.text = _time(_clock_labels[l][0], _clock_labels[l][1])
		else:
			_clock_labels.erase(l)
	if not _expired and _sale.get("status") == "open" and int(_sale.end_ms) <= _now():
		dismiss()
		draw()


func _lots() -> Array:
	var items := []
	if mode == "sell":
		for pid in st.owners:
			var preview := Rules.preview(rs,st,int(pid))
			preview.merge({"id":"p%d" % pid,"status":"ready","mine":true})
			items.append(preview)
	else:
		for sale: Dictionary in st.world_sales.values():
			if (mode == "all" and sale.status == "open") or (mode == "mine" and sale.mine) or (mode == "bids" and sale.seen):
				items.append(sale)
		items.sort_custom(func(a,b):
			if (a.status == "open") != (b.status == "open"):
				return a.status == "open"
			return int(a.end_ms)<int(b.end_ms) if a.status == "open" else int(a.end_ms)>int(b.end_ms))
	return items


func _describe(item: Dictionary) -> Dictionary:
	var p: Dictionary = parcels[int(item.pid)]
	return Social.describe(rs,p,regions[int(p.region)].name,"",item.lot)


func draw() -> void:
	if not active or not _w.is_inside_tree():
		return
	_draw_tools()
	if status != "online" or st == null:
		_draw_offline()
		return
	var items := _lots()
	_sale = {}
	for item: Dictionary in items:
		if item.id == selected:
			_sale = item
	if _sale.is_empty() and not items.is_empty():
		_sale = items[0]
		selected = _sale.id
		draft = ""
	_w.split(true)
	_list(items)
	_detail()


# --- Liste --------------------------------------------------------------------------------------------------

func _draw_tools() -> void:
	var k := _w.k
	var counts := {"all": 0, "bids": 0, "mine": 0}
	if st != null and status == "online":
		for sale: Dictionary in st.world_sales.values():
			counts.all += int(sale.status == "open")
			counts.bids += int(sale.seen)
			counts.mine += int(sale.mine)
	var key := [k, _w.small, mode, counts, status]
	if key == _tools_key:
		return
	_tools_key = key
	var typing: bool = is_instance_valid(_catalog) and _w.left.find_child("Search", true, false) == _w.get_viewport().gui_get_focus_owner() and _w.get_viewport().gui_get_focus_owner() != null
	NightWindow.clear_box(_w.left)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", roundi(6.0 * k))
	_w.left.add_child(bar)
	var entries := []
	for id: String in NAMES:
		entries.append([id, "Vendre" if id == "sell" else (NAMES[id].trim_prefix("Mes ").capitalize() if _w.small and id != "all" else NAMES[id])] + ([] if id == "sell" else [counts[id]]))
	var pills := NightKit.pills(k, entries, mode, choose)
	pills.name = "Groups"
	bar.add_child(pills)
	for i in entries.size():
		pills.get_child(i).name = str(entries[i][0])
	(pills.get_node("sell") as Button).accessibility_name = "Vendre une parcelle"
	var help := NightKit.link(k, "Règles", rules)
	help.name = "Rules"
	bar.add_child(help)
	_w.left.add_child(NightKit.gap(NightKit.px(12.0, 6.0) * k))
	if status == "online":
		var search := NightKit.field(k, query, "Nom, région ou numéro")
		search.name = "Search"
		search.clear_button_enabled = true
		search.accessibility_name = "Chercher une parcelle"
		search.custom_minimum_size.y = NightKit.px(40.0, 44.0) * k
		search.text_changed.connect(func(text: String) -> void:
			query = text
			_list(_lots()))
		_w.left.add_child(search)
		_w.left.add_child(NightKit.gap(NightKit.px(12.0, 6.0) * k))
		if typing:
			search.grab_focus.call_deferred()
			search.caret_column = query.length()
	_catalog = NightKit.column()
	_w.left.add_child(_catalog)


func _draw_offline() -> void:
	_w.split(false)
	NightWindow.clear_box(_catalog)
	NightWindow.clear_box(_w.side)
	NightWindow.clear_box(_w.foot)
	var why: Array = {"loading": ["Chargement des enchères", "Les lots arrivent dans un instant."], "solo": ["Enchères entre joueurs", "Les ventes entre joueurs sont disponibles dans le monde en ligne."]}.get(status, ["Connexion interrompue", "Le jeu se reconnecte tout seul."])
	_catalog.add_child(NightKit.empty(_w.k, "market", why[0], why[1]))


func _list(items: Array) -> void:
	var k := _w.k
	var kept := _w._left_scroll.scroll_vertical
	NightWindow.clear_box(_catalog)
	for l in _clock_labels.keys():
		if not is_instance_valid(l) or l.is_queued_for_deletion():
			_clock_labels.erase(l)
	var rows := NightKit.Rows.new(k)
	_catalog.add_child(rows)
	for item: Dictionary in items:
		var data := _describe(item)
		if not query.strip_edges().is_empty() and not SearchRules.matches(SearchRules.norm("%s %s %s" % [data.title, data.region, item.pid]), SearchRules.norm(query)):
			continue
		var row := NightKit.Row.new(k, RankDisc.new(str(data.rarity), NightKit.px(54.0, 42.0) * k), str(data.title).get_slice(" · ", 0),
			"N° %d, %s, niv. %d, %s" % [int(item.pid), str(parcels[int(item.pid)].continent), int(data.level), str(data.specialty).replace(" · ", ", ")])
		row.name = "Lot_" + str(item.id)
		row.pressed.connect(_pick.bind(item.id))
		if item.status == "ready":
			row.show_value(_time(item), "", UiNight.GOLD if item.reason.is_empty() else UiNight.SOFT)
		else:
			row.show_value(Money.amount(int(item.bid if item.count else item.start), true), _time(item, true), UiNight.TEXT, true)
			if item.status == "open":
				_clock_labels[row.note] = [item, true]
			if item.status == "open" and item.lead:
				row.show_detail("Tu es en tête", UiNight.MAKE)
			elif item.status == "open" and item.seen and not item.mine:
				row.show_detail("Ton offre est dépassée", UiNight.SELL)
		row.pick(item.id == selected)
		rows.add_child(row)
	if rows.get_child_count() == 0:
		_catalog.add_child(NightKit.gap(NightKit.px(16.0, 4.0) * k))
		_catalog.add_child(_nothing())
	await _w.get_tree().process_frame
	if active:
		_w._left_scroll.scroll_vertical = kept


func _nothing() -> Control:
	var k := _w.k
	if not query.strip_edges().is_empty():
		return NightKit.empty(k, "search", "Aucun résultat", "Essaie un autre nom, une région ou un numéro de parcelle.")
	match mode:
		"bids": return NightKit.empty(k, "market", "Aucune offre", "Les enchères où tu proposes un prix apparaîtront ici.", UiNight.button("Voir les enchères", "gold", k, choose.bind("all")))
		"mine": return NightKit.empty(k, "market", "Aucune vente", "Mets une de tes parcelles aux enchères : tu la suivras ici.", UiNight.button("Vendre une parcelle", "gold", k, choose.bind("sell")))
		"sell": return NightKit.empty(k, "pin", "Aucune parcelle à vendre", "Il te faut d’abord une parcelle à toi.")
	return NightKit.empty(k, "market", "Aucune enchère", "Personne ne vend de parcelle en ce moment.", UiNight.button("Vendre une parcelle", "gold", k, choose.bind("sell")))


# --- Lot choisi ----------------------------------------------------------------------------------------------

func _detail() -> void:
	var k := _w.k
	var typing := is_instance_valid(_amount) and _amount.has_focus()
	var kept := _w._side_scroll.scroll_vertical if _shown == selected else 0
	_shown = selected
	NightWindow.clear_box(_w.side)
	NightWindow.clear_box(_w.foot)
	_amount = null
	_step = null
	_submit = null
	_left = null
	_expired = false
	if _sale.is_empty():
		if not message.is_empty():
			_w.side.add_child(NightKit.paragraph(message, NightKit.px(15.0, 13.0) * k, UiNight.GOLD))
		return
	var data := _describe(_sale)
	var parcel: Dictionary = parcels[int(_sale.pid)]
	_w.side.add_child(NightKit.hero(k, RankDisc.new(str(data.rarity), NightKit.px(96.0, 52.0) * k), str(data.title).get_slice(" · ", 0), "%s, %s" % [data.region, parcel.continent]))
	_w.side.add_child(NightKit.gap(NightKit.px(14.0, 6.0) * k))
	if not message.is_empty():
		var note := NightKit.paragraph(message, NightKit.px(14.0, 12.0) * k, UiNight.GOLD)
		note.name = "Message"
		_w.side.add_child(note)
		_w.side.add_child(NightKit.gap(NightKit.px(8.0, 4.0) * k))
	_form(parcel)
	_w.side.add_child(NightKit.gap(NightKit.px(14.0, 8.0) * k))
	_land(data, parcel)
	if typing and is_instance_valid(_amount):
		_amount.grab_focus.call_deferred()
		_amount.caret_column = draft.length()
	await _w.get_tree().process_frame
	if active:
		_w._side_scroll.scroll_vertical = kept


## Le terrain vendu : activité, sol, rang, bonus et bâtiments compris.
func _land(data: Dictionary, parcel: Dictionary) -> void:
	var k := _w.k
	_w.side.add_child(NightKit.heading(k, "La parcelle", "n° %d" % int(data.id)))
	var facts := NightKit.Facts.new(k)
	_w.side.add_child(facts)
	facts.add("Activité", str(data.specialty).replace(" · ", ", "))
	facts.add("Terrain", str(data.biome))
	facts.add("Rang", str(data.rarity))
	facts.add("Niveau", "%d, productivité +%s %%" % [int(data.level), Money.amount(GameState.Land.factor(int(data.level)) - 10000, true)])
	facts.add("Vendeur", "Toi" if _sale.mine else str(_sale.seller_name))
	for family: String in [str(parcel.family), str(parcel.get("family2", ""))]:
		var effect := rs.site_bonus_text(parcel, family) if not family.is_empty() else ""
		if not effect.is_empty():
			_w.side.add_child(NightKit.paragraph(effect, NightKit.px(14.0, 12.0) * k, UiNight.MAKE))
	_w.side.add_child(NightKit.gap(NightKit.px(12.0, 6.0) * k))
	var works: Array = _sale.lot.sites + _sale.lot.pads
	_w.side.add_child(NightKit.heading(k, "Bâtiments compris", str(works.size())))
	for entry: Array in works:
		var kind := str(entry[0])
		var def := rs.building(kind)
		if def.is_empty():
			def = rs.hq_kind(kind)
		var effect := rs.site_bonus_text(parcel, str(def.get("family", ""))) if def.has("family") else ""
		var row := HBoxContainer.new()
		row.name = "Effect_" + kind
		row.add_theme_constant_override("separation", roundi(NightKit.px(12.0, 10.0) * k))
		row.add_child(NightKit.Vignette.new(k, Vector2(NightKit.px(62.0, 50.0), NightKit.px(42.0, 34.0)), Visuals.texture(Visuals.picture_path(kind, int(entry[2])).trim_prefix(Visuals.ROOT)), "building"))
		var words := NightKit.column()
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.alignment = BoxContainer.ALIGNMENT_CENTER
		words.add_child(NightKit.line("%s, niveau %d" % [def.name, int(entry[2])], NightKit.px(15.0, 13.0) * k, UiNight.TEXT, UiNight.MEDIUM))
		if not effect.is_empty():
			words.add_child(NightKit.paragraph(effect, NightKit.px(13.0, 12.0) * k))
		row.add_child(words)
		_w.side.add_child(row)
		_w.side.add_child(NightKit.gap(NightKit.px(8.0, 5.0) * k))
	if works.is_empty():
		_w.side.add_child(NightKit.paragraph("Terrain nu : rien n’est construit.", NightKit.px(14.0, 12.0) * k))
	_w.side.add_child(NightKit.paragraph("Les bâtiments gardent leur niveau. Le personnel et les stocks restent au vendeur.", NightKit.px(13.0, 12.0) * k))


func _text(words: String, color := UiNight.SOFT) -> Label:
	var made := NightKit.paragraph(words, NightKit.px(14.0, 12.0) * _w.k, color)
	_w.side.add_child(made)
	return made


func _action(caption: String, role: String, act: Callable) -> Button:
	var made := UiNight.button(caption, role, _w.k, act)
	made.clip_text = true
	if role == "gold":
		made.custom_minimum_size.y = NightKit.px(54.0, 46.0) * _w.k
	_w.foot.add_child(made)
	return made


## L'offre, la mise en vente ou le résultat, selon l'état du lot.
func _form(parcel: Dictionary) -> void:
	var k := _w.k
	var selling: bool = _sale.status == "ready"
	var price := 0 if selling else int(_sale.bid if _sale.count else _sale.start)
	var facts := NightKit.Facts.new(k)
	facts.name = "Facts"
	_w.side.add_child(facts)
	if not selling:
		facts.add("Offre actuelle" if _sale.count else "Prix de départ", Money.amount(price), UiNight.GOLD_LIGHT, NightKit.DUCAT)
	if not selling and _sale.status != "open":
		facts.add("Résultat", _time(_sale), UiNight.GOLD)
		if not str(_sale.reason).is_empty():
			_text(str(_sale.reason).replace(" · ", " : "))
		if _sale.status == "sold" and _sale.lead:
			_receipt(facts, true)
		if _sale.mine and _sale.status != "sold" and st.owners.has(int(_sale.pid)) and not st.for_sale(int(_sale.pid)):
			_action("Remettre en vente", "gold", choose.bind("sell", "p%d" % _sale.pid))
			_action("Voir les enchères", "neutral", choose.bind("all"))
		else:
			_action("Voir les enchères", "gold", choose.bind("all"))
		return
	_expired = not selling and int(_sale.end_ms) <= _now()
	if not selling:
		var end := facts.add("Fin", _time(_sale))
		_clock_labels[end] = [_sale, false]
		facts.add("Offres reçues", str(int(_sale.count)))
		if _expired:
			_text("Enchère clôturée, le règlement arrive.", UiNight.GOLD)
			return
		if _sale.mine:
			facts.add("Mise à prix", Money.amount(int(_sale.start)), UiNight.TEXT, NightKit.DUCAT)
			facts.add("Tu reçois si elle se vend", Money.amount(price), UiNight.GOLD_LIGHT, NightKit.DUCAT)
			if _sale.count:
				_text("Première offre reçue : la vente est engagée.", UiNight.GOLD)
			else:
				_text("Tu peux retirer l’annonce avant la première offre.")
				_action("Retirer l’annonce", "danger", _withdraw)
			_see_map(parcel)
			return
		if _sale.lead:
			_receipt(facts, false)
			_text("Tu es en tête. Une surenchère te rend ta mise.", UiNight.MAKE)
			_see_map(parcel)
			return
		_q = Rules.quote(rs, st, parcel, _sale)
	else:
		_q = _sale
	if _q.reason != "":
		_text(str(_q.reason).replace(" · ", " : "), UiNight.ALERT)
		if selling:
			_capacity(facts)
			if st.for_sale(int(_sale.pid)):
				_action("Voir l’annonce", "gold", focus_sale.bind(st.sale_on(int(_sale.pid))))
		else:
			_see_map(parcel)
		return
	var initial := rs.parcel_price_cents(str(parcel.rarity)) if selling else int(_q.minimum)
	if draft == "":
		draft = ProductSheet.cents_text(initial)
	_w.side.add_child(NightKit.gap(NightKit.px(12.0, 4.0) * k))
	_step = NightKit.Stepper.new(k, "Prix de départ" if selling else "Ton offre", NightKit.px(30.0, 20.0), false)
	_amount = _step.field
	_amount.name = "AuctionAmount"
	_amount.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	_amount.max_length = 17
	_amount.text_submitted.connect(func(_said: String) -> void: _amount.release_focus())
	_step.edited.connect(_validate)
	_step.stepped.connect(func(way: int) -> void:
		var floor_cents := 1 if selling else int(_q.minimum)
		_validate(ProductSheet.cents_text(maxi(floor_cents, Rules.amount(draft) + way * maxi(100, roundi(initial / 10000.0) * 100)))))
	_step.note("conseillé %s" % Money.amount(initial, true) if selling else "au moins %s" % Money.amount(initial, true))
	_w.side.add_child(_step)
	_w.side.add_child(NightKit.gap(NightKit.px(8.0, 2.0) * k))
	var sums := NightKit.Facts.new(k)
	_w.side.add_child(sums)
	_total = sums.add("Tu reçois au moins" if selling else "Total réservé", "–", UiNight.GOLD_LIGHT, NightKit.DUCAT)
	if selling:
		sums.add("Durée de la vente", "%d h" % int(rs.atelier.bid_hours))
		_capacity(sums)
	else:
		_left = sums.add("Solde restant", "–", UiNight.TEXT, NightKit.DUCAT)
	_text("Le lot sera immobilisé. Tu peux le retirer avant la première offre." if selling else ("Ton offre a été dépassée, ta mise t’a été rendue. " if _sale.seen else "") + "Seule ta mise est bloquée, jusqu’à la fin ou une surenchère.")
	_warning = NightKit.paragraph("", NightKit.px(14.0, 12.0) * k, UiNight.ALERT)
	_warning.name = "Error"
	_w.foot.add_child(_warning)
	_submit = _action("", "gold", _confirm)
	_submit.name = "AuctionSubmit"
	if not selling:
		_see_map(parcel)
	_validate(draft)


func _see_map(parcel: Dictionary) -> void:
	var made := _action("Sur la carte" if _w.small else "Voir sur la carte", "neutral", map_pressed.emit.bind(int(parcel.id)))
	made.name = "SeeMap"
	if not _w.small or not is_instance_valid(_submit):
		return
	var pair := HBoxContainer.new()   # sur téléphone, côte à côte : la fiche garde sa hauteur
	pair.add_theme_constant_override("separation", roundi(8.0 * _w.k))
	_w.foot.remove_child(made)
	_w.foot.remove_child(_submit)
	_w.foot.add_child(pair)
	made.add_theme_font_size_override("font_size", roundi(14.0 * _w.k))
	pair.add_child(made)
	pair.add_child(_submit)
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_submit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_submit.size_flags_stretch_ratio = 1.35


func _receipt(facts: NightKit.Facts, settled: bool) -> void:
	var receipt: Dictionary = st.society.parcel_offers[_sale.id]
	if settled and int(receipt.get("duty", 0)) > 0:
		facts.add("Supplément historique", Money.amount(int(receipt.duty)), UiNight.TEXT, NightKit.DUCAT)
	facts.add("Total payé" if settled else "Total réservé", Money.amount(int(receipt.total)), UiNight.GOLD_LIGHT, NightKit.DUCAT)


func _capacity(facts: NightKit.Facts) -> void:
	facts.add("Stock à conserver", ActivityFeed.unit(int(_q.used), "unité", "unités"))
	facts.add("Places après la vente", Money.grouped(int(_q.capacity)))
	_text(_staff_text())


func _staff_text() -> String:
	var text: String = "Aucun employé à détacher." if _q.people.is_empty() else "Employés détachés : %s." % ", ".join(_q.people)
	if not st.manager_of(st.company_id()).is_empty():
		text += " Le manager reste affecté à l’entreprise."
	return text


func _validate(t: String) -> void:
	draft = t
	_step.show_text(t)
	var selling: bool = _sale.status == "ready"
	var cents := Rules.amount(t)
	var valid := cents > 0 and cents <= Rules.MAX_CENTS
	var reason := ""
	if not valid:
		reason = "Écris un montant en ducats, avec 2 décimales au plus."
	elif cents < int(_q.get("minimum", 1)):
		reason = "Il faut au moins %s ducats." % Money.amount(int(_q.minimum))
	elif _left != null and cents > st.cash():
		reason = "Il te manque %s ducats." % Money.amount(cents - st.cash())
	_total.text = Money.amount(cents) if valid else "–"
	if _left != null:
		_left.text = Money.amount(st.cash() - cents) if valid else "–"
	_warning.text = reason
	_warning.visible = reason != ""
	_submit.disabled = busy or reason != ""
	_submit.text = "Envoi en cours…" if busy else ("Mettre aux enchères" if selling else (("Offrir %s" if _w.small else "Offrir %s ducats") % Money.amount(cents, true) if reason.is_empty() else "Change ton offre"))


func _confirm() -> void:
	if busy or _submit.disabled:
		return
	_amount.release_focus()
	var cents := Rules.amount(draft)
	var p: Dictionary = parcels[int(_sale.pid)]
	var data := _describe(_sale)
	var lines := [["Parcelle", "%s, n° %d" % [str(p.name).get_slice(" · ", 0), int(p.id)]], ["Bâtiments compris", str(data.buildings.size())]]
	if _sale.status == "ready":
		var payload := {"parcel_id": int(p.id), "price_cents": cents, "quote": _q.quote, "confirmed": true}
		lines.append_array([["Prix de départ", Money.amount(cents), UiNight.GOLD_LIGHT, NightKit.DUCAT], ["Durée", "%d h, hors prolongation" % int(rs.atelier.bid_hours)]])
		var cap := EnergyRules.total_cap_milli(rs,st)
		var future := cap
		for b: Dictionary in st.buildings:
			if int(b.parcel_id) == int(p.id):
				future -= EnergyRules.cap_milli(rs,b)
		if future < cap:
			lines.append(["Plafond d’énergie après vente",EnergyRules.exact_amount(future)])
			var loss := maxi(0,EnergyRules.now_milli(rs,st) - future)
			lines.append(["Perte au solde actuel",EnergyRules.exact_amount(loss),UiNight.ALERT if loss > 0 else UiNight.TEXT])
			if st.solar_pool > future:
				lines.append(["Dont solaire",EnergyRules.exact_amount(st.solar_pool - future),UiNight.ALERT])
		_popup("Publier l’annonce ?", ("À la vente, ton énergie au-delà du plafond sera perdue. " if future < cap else "") + _staff_text() + " Il restera disponible même sans vente. Le stock reste dans ton entreprise. Le lot sera immobilisé : tu ne pourras plus le retirer dès la première offre.", lines, "Publier", _send.bind("PublishParcelSale", payload))
	else:
		lines.append_array([["Total réservé", Money.amount(cents), UiNight.GOLD_LIGHT, NightKit.DUCAT], ["Solde après l’offre", Money.amount(st.cash() - cents), UiNight.TEXT, NightKit.DUCAT]])
		_popup("Confirmer ton offre ?", "Ton offre t’engage. Une surenchère te rend ta mise.", lines, "Confirmer mon offre", _send.bind("BidParcelSale", Rules.bid_payload(_sale, _q, cents)))


func _withdraw() -> void:
	var payload := {"parcel_id": int(_sale.pid), "sale_id": _sale.id, "version": int(_sale.version)}
	_popup("Retirer la parcelle ?", "Les bâtiments seront à nouveau disponibles. Le personnel restera détaché.", [], "Retirer", _send.bind("WithdrawParcelSale", payload))


func rules() -> void:
	if rs == null:
		return
	var cfg := rs.atelier
	_popup("Règles des enchères", "Le vendeur fixe le prix de départ. La vente dure %d h réelles. Sans offre, la parcelle redevient disponible.\n\nPour dépasser une offre, ajoute au moins %s %% ou le minimum régional si celui-ci est supérieur. Une surenchère dans les %d dernières minutes ajoute autant de minutes, jusqu’à %d h supplémentaires.\n\nLe prix est commun à tous les joueurs. Seule la mise est réservée. Si tu es dépassé, elle est remboursée. Le vendeur reçoit le montant de la mise gagnante.\n\nLes bâtiments gardent leur niveau. Ni le personnel ni le stock ne changent de propriétaire." % [cfg.bid_hours, Money.amount(int(cfg.bid_increment_bps), true), cfg.bid_extension_minutes, cfg.bid_max_extension_hours], [])


## Petite fenêtre : un texte, les chiffres, puis l'action s'il y en a une.
func _popup(title: String, text: String, lines: Array, action := "", cb := Callable()) -> void:
	dismiss()
	_dialog = NightDialog.new(title, "", 520.0, func(d: NightDialog) -> void:
		if not lines.is_empty():
			var facts := NightKit.Facts.new(d.k)
			d.body.add_child(facts)
			for part: Array in lines:
				facts.add(part[0], part[1], part[2] if part.size() > 2 else UiNight.TEXT, part[3] if part.size() > 3 else null)
		d.body.add_child(NightKit.paragraph(text, NightKit.px(15.0, 13.0) * d.k))
		d.add_action("Annuler" if not action.is_empty() else "Fermer", "neutral", dismiss)
		if not action.is_empty():
			d.add_action(action, "gold", cb).name = "Confirm")
	_dialog.dismissed.connect(dismiss)
	_w.get_parent().add_child(_dialog)


func dismiss() -> bool:
	if not is_instance_valid(_dialog):
		return false
	_dialog.hide()
	_dialog.queue_free()
	_dialog = null
	return true


func _send(kind: String, payload: Dictionary) -> void:
	dismiss()
	if busy or status != "online":
		return
	busy = true
	message = "Validation en cours…"
	draw()
	requested.emit(kind,payload)


func finished(kind: String, payload: Dictionary, result: CommandResult) -> void:
	busy = false
	if result.accepted:
		draft = ""
		if kind == "PublishParcelSale":
			mode = "mine"
			selected = st.sale_on(int(payload.parcel_id))
			message = "Annonce publiée."
		elif kind == "WithdrawParcelSale":
			mode = "sell"
			selected = "p%d" % payload.parcel_id
			message = "Annonce retirée."
		else:
			message = "Offre acceptée."
	else:
		message = result.detail if not result.detail.is_empty() else "Action refusée : vérifie les nouveaux montants."
	draw()


## Rang d'une parcelle : la lettre dans un disque ivoire, cerclé de sa couleur.
class RankDisc extends Control:
	var _letter := ""
	var _tint := UiNight.SOFT

	func _init(letter: String, side: float) -> void:
		_letter = letter
		_tint = WorldMapView.RARITY_COLORS.get(letter, UiNight.SOFT)
		custom_minimum_size = Vector2.ONE * side
		size_flags_vertical = SIZE_SHRINK_CENTER
		mouse_filter = MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var centre := size * 0.5
		var radius := minf(size.x, size.y) * 0.5
		draw_circle(centre, radius, _tint, true, -1.0, true)
		draw_circle(centre, radius - maxf(2.0, radius * 0.08), Color("#f7f3e8"), true, -1.0, true)
		var face := UiNight.font(UiNight.SEMI)
		var height := roundi(radius * 0.72)
		draw_string(face, Vector2(centre.x - radius, centre.y + (face.get_ascent(height) - face.get_descent(height)) * 0.5), _letter, HORIZONTAL_ALIGNMENT_CENTER, radius * 2.0, height, UiNight.INK)
