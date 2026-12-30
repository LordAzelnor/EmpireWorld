class_name OrderDialog
extends VBoxContainer
## Lancer une production ou une vente, dans la fiche de droite de la fenêtre du bâtiment : produit, quantité, équipe ou prix, puis
## ce que cela donne en direct (« Prêt à », « Énergie », « Valeur ») et le bouton doré. Plafond : `max_hours` heures (sales.json).
## Le formulaire ne décide de rien : l'autorité revérifie tout (StartProduction / StartSale). Il garde la saisie pendant que le jeu
## tourne ; `refresh` lui donne les données à jour. Ses actions sont dans `foot`, que la fenêtre place en bas de la fiche.
##
## ctx = {kind: "production" | "sale", tick_s, max_hours, speed_steps (vente), select, energy_milli, energy_cap_milli, bonus, favored, biome,
##        line, bid, slots, roster, refresh_roster, project_team, launch_team, recipe_revision, pending, error,
##        items: [production : {id: recette, name, stock, unit_mh (millièmes d'heure de jeu par unité, équipe comprise), raw (recette), have: {produit: stock}, names: {produit: nom}}
##                vente      : {id: produit, name, stock, max_qty (stock et place libre), ref_cents, max_unit, base_rate_milli, tol_ref_cents, revenue_permille, tariff (EnergyRules.sale_tariff)}]}

signal confirmed(item_id: Variant, qty: int, unit_cents: int)
signal launched()
signal market_requested()

const MAX_QTY: int = ProductionRules.MAX_ORDER_UNITS
const FACES := 3                  # portraits proposés avant « Toute l'équipe »

var foot := VBoxContainer.new()
var _k := 1.0
var _ctx: Dictionary = {}
var _sel: int = 0
var _qty_text: String = ""
var _price_text: String = ""
var _own_qty := false             # quantité choisie par le joueur : elle ne change plus toute seule
var _all_items := false
var _quantity: NightKit.Stepper
var _price: NightKit.Stepper
var _qty_edit: LineEdit
var _price_edit: LineEdit
var _choices: Control
var _choices_key := []
var _faces: HBoxContainer
var _faces_note: Label
var _shown: Array = []            # portraits proposés, dans un ordre qui ne bouge pas sous le doigt
var _roster_key := []
var _detail: VBoxContainer
var _detail_key := []
var _totals: NightKit.Totals
var _status: Label
var _go: Button
var _go_box: MarginContainer
var _revision_note := ""
var _revision_changed := false
var _margin := {}
var _submitted := false
var _crew: Array = []
var _expected_team: Array = []
var _only_free := true
var _family := ""
var _crew_box: VBoxContainer      # liste complète, à la place du formulaire
var _crew_before: Array = []
var _crew_open: Button
var _crew_accept: Button
var _draft_error := ""
var _reply_error := ""
var _request_key := ""
var _request_id := ""


# --- Calculs (statiques : partagés avec les tests) ---------------------------------------------------------------

## Vitesse d'écoulement d'une vente (millièmes d'unité par heure de jeu) au prix `unit_cents` : même formule que l'autorité.
static func sale_rate_milli(item: Dictionary, unit_cents: int, speed_steps: Array) -> int:
	var ratio: int = unit_cents * 1000 / maxi(int(item["tol_ref_cents"]), 1)
	var pm: int = 0
	for step in speed_steps:
		if ratio <= int((step as Array)[0]):
			pm = int((step as Array)[1])
			break
	return int(item["base_rate_milli"]) * pm / 1000


## Durée (millièmes d'heure de jeu) de `qty` unités ; -1 si elle est infinie (plus personne n'achète à ce prix).
static func duration_mh(kind: String, item: Dictionary, qty: int, unit_cents: int, speed_steps: Array) -> int:
	if kind == "production":
		if item.has("mult") and item.has("raw"):
			return ProductionRules.duration_milli_hours(item.raw,qty,int(item.mult))
		return int(item["unit_mh"]) * qty
	var rate: int = sale_rate_milli(item, unit_cents, speed_steps)
	if rate <= 0:
		return -1
	return (qty * 1000000 + rate - 1) / rate


## Plus grande quantité qui tient dans la durée maximale (et dans le stock / la place pour une vente).
static func max_qty(kind: String, item: Dictionary, unit_cents: int, speed_steps: Array, max_hours: int) -> int:
	var by_time: int
	if kind == "production":
		if item.has("mult") and item.has("raw"):
			by_time = ProductionRules.max_units_for_time(item.raw,int(item.mult),max_hours)
		else:
			by_time = max_hours * 1000 / maxi(int(item["unit_mh"]), 1)
		return clampi(by_time, 0, MAX_QTY)
	var rate: int = sale_rate_milli(item, unit_cents, speed_steps)
	by_time = rate * max_hours / 1000
	return clampi(mini(by_time, int(item["max_qty"])), 0, MAX_QTY)


## Énergie (millièmes) d'une production ou d'une vente de `qty` unités, prise en entier au lancement.
static func energy_milli(item: Dictionary, qty: int) -> int:
	if item.has("tariff"):
		return EnergyRules.tariff_cost(item.tariff, qty)
	return ProductionRules.order_energy_milli(int(item.get("e_cycle_milli", 0)), int(item.get("batch", 1)), qty)


## Plus grande quantité que l'énergie disponible permet de lancer.
static func max_qty_energy(item: Dictionary, available_milli: int) -> int:
	if item.has("tariff"):
		return EnergyRules.tariff_max(item.tariff, available_milli, MAX_QTY)
	var e_cycle: int = int(item.get("e_cycle_milli", 0))
	if e_cycle <= 0:
		return MAX_QTY
	var n: int = available_milli * int(item.get("batch", 1)) / e_cycle
	while n > 0 and energy_milli(item, n) > available_milli:
		n -= 1
	return clampi(n, 0, MAX_QTY)


## Énergie en texte : « 34 », « 2,5 », « 0,1 » au moins dès qu'elle n'est pas nulle.
static func energy_text(milli: int) -> String:
	if milli % 1000 == 0 or milli >= 100000:
		return Money.grouped(ceili(milli / 1000.0))
	return ("%.1f" % (ceili(milli / 100.0) / 10.0)).trim_suffix(".0").replace(".", ",")


## « 30 s », « 12 min », « 1,2 h » : durée réelle d'une durée de jeu.
static func real_text(mh: int, tick_s: float) -> String:
	return ProductionRules.real_text(ProductionRules.real_seconds(mh, tick_s)).replace(".", ",")


# --- Ouverture et mise à jour --------------------------------------------------------------------------------------

func _init() -> void:
	name = "OrderDialog"
	size_flags_horizontal = SIZE_EXPAND_FILL
	size_flags_vertical = SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 0)
	foot.name = "OrderFoot"
	foot.size_flags_horizontal = SIZE_EXPAND_FILL


func open(ctx: Dictionary) -> void:
	_ctx = ctx
	_crew.clear()
	_expected_team = _assigned_ids()
	for card: Dictionary in ctx.get("roster", []):
		var e: Dictionary = card.person
		if _on_line(e) and not bool(e.suspended) and not EmployeeRules.is_training(e):
			_crew.append(int(e.id))
	var items: Array = ctx["items"]
	_sel = clampi(int(ctx.get("select", 0)), 0, items.size() - 1) if not items.is_empty() else -1
	_start_item()
	rebuild()


## Données à jour, sans toucher à la saisie. Une recette modifiée est signalée par `_refresh_quote`, jamais remplacée en silence.
func refresh(ctx: Dictionary) -> void:
	var chosen: Variant = _item().get("id")
	for key: String in ["tick_s", "max_hours", "speed_steps", "energy_milli", "energy_cap_milli", "bonus", "favored", "biome", "slots", "roster", "refresh_roster", "project_team"]:
		if ctx.has(key):
			_ctx[key] = ctx[key]
	if _kind() == "sale":
		_ctx.items = ctx.items
		_submitted = bool(ctx.get("pending", {}).get(chosen, false))
		_reply_error = str(ctx.get("error", {}).get(chosen, ""))
		_sel = -1
		for i in ctx.items.size():
			if ctx.items[i].id == chosen:
				_sel = i
		if _sel < 0 and not ctx.items.is_empty():
			_sel = 0
			_start_item()
	else:
		for fresh: Dictionary in ctx.items:
			for item: Dictionary in _ctx.items:
				if item.id == fresh.id:
					item.have = fresh.have
					item.stock = fresh.stock
		_follow_team()
	if is_instance_valid(_crew_box):
		_build_crew()
		_update()
	elif _go == null or (_ctx.items as Array).is_empty() != (_detail == null):
		rebuild()
	else:
		_build_choices()
		_build_faces()
		_update()


## Une affectation faite ailleurs entre dans le brouillon ; une personne partie en sort.
func _follow_team() -> void:
	var now := _assigned_ids()
	for id: int in now:
		if not _expected_team.has(id) and not _crew.has(id):
			_crew.append(id)
	for id: int in _expected_team:
		if not now.has(id):
			_crew.erase(id)
	_expected_team = now
	_crew = _crew.filter(func(id: int) -> bool: return not _card(id).is_empty() and _available(_card(id)))


func _process(_delta: float) -> void:
	if not _submitted and _ctx.has("project_team") and is_instance_valid(_go) and is_visible_in_tree():
		var revision := (get_node("/root/DataRegistry").ruleset as Ruleset).recipe_revision
		if revision != int(_ctx.get("recipe_revision", 0)) and revision != int(_ctx.get("observed_revision",-1)):
			_ctx.observed_revision = revision
			_update()


## Ferme la liste de l'équipe si elle est ouverte, sans la valider. Faux s'il n'y avait rien à fermer.
func back() -> bool:
	if not is_instance_valid(_crew_box):
		return false
	_close_crew(false)
	return true


func _assigned_ids() -> Array:
	var ids := []
	for card: Dictionary in _ctx.get("roster", []):
		if _on_line(card.person):
			ids.append(int(card.id))
	return ids


func _on_line(e: Dictionary) -> bool:
	return int(e.assigned) == int(_ctx.bid) and int(e.get("line", 0)) == int(_ctx.line)


func _card(id: int) -> Dictionary:
	for card: Dictionary in _ctx.get("roster", []):
		if int(card.id) == id:
			return card
	return {}


func _available(card: Dictionary) -> bool:
	var e: Dictionary = card.person
	return not (EmployeeRules.is_manager(e) or EmployeeRules.is_training(e) or bool(e.suspended) or (int(e.assigned) != 0 and not _on_line(e)))


## Postes du bâtiment pris par ses autres lignes.
func _occupied() -> int:
	var count := 0
	for card: Dictionary in _ctx.get("roster", []):
		if int(card.person.assigned) == int(_ctx.bid) and not _on_line(card.person):
			count += 1
	return count


func _posts_free() -> int:
	return int(_ctx.get("slots", 0)) - _occupied() - _crew.size()


func _kind() -> String:
	return str(_ctx["kind"])


func _item() -> Dictionary:
	var items: Array = _ctx.get("items", [])
	return items[_sel] if _sel >= 0 and _sel < items.size() else {}


func _steps() -> Array:
	return _ctx.get("speed_steps", [])


func _product_id(item: Dictionary) -> String:
	if _kind() == "sale":
		return str(item.id)
	var outs: Array = item.raw.outputs
	return str(outs[0].product) if not outs.is_empty() else ""


## Choisit un produit : les saisies sont réinitialisées (quantité maximale proposée pour 100 au plus, prix au cours).
func _select(i: int) -> void:
	_sel = i
	_start_item()
	_build_choices()
	_update()


func _start_item() -> void:
	_own_qty = false
	var it := _item()
	if it.is_empty():
		return
	_price_text = ProductSheet.cents_text(int(it["ref_cents"])) if _kind() == "sale" else ""
	_refresh_quote(it)
	_suggest()


func _suggest() -> void:
	if not _own_qty:
		_qty_text = str(maxi(mini(100, _cap()), 1))


# --- Mise en place -------------------------------------------------------------------------------------------------

func rebuild() -> void:
	_k = UiNight.unit()
	NightWindow.clear_box(self)
	NightWindow.clear_box(foot)
	foot.add_theme_constant_override("separation", roundi(NightKit.px(12.0, 6.0) * _k))
	_choices_key = []
	_roster_key = []
	_detail_key = []
	_crew_box = null
	_detail = null
	_quantity = null
	_price = null
	_faces = null
	_go = null
	if (_ctx.items as Array).is_empty():
		add_child(NightKit.empty(_k, "stocks", "Rien à vendre", "Aucun produit en stock pour ce rayon. Produis ce qu’il accepte, ou achète-le au marché."))
		var market := UiNight.button("Aller au marché", "gold", _k, market_requested.emit)
		foot.add_child(market)
		return
	var small := UiNight.phone()
	var gap := NightKit.px(12.0, 6.0) * _k
	if not small:
		var top := HBoxContainer.new()
		top.custom_minimum_size.y = 24.0 * _k
		top.add_child(UiNight.label("Produit", 16.0 * _k, UiNight.TEXT, UiNight.SEMI))
		(top.get_child(0) as Control).size_flags_horizontal = SIZE_EXPAND_FILL
		if _ctx.items.size() > 2:
			var all := NightKit.link(_k, "Moins de produits" if _all_items else "Voir les %d produits" % _ctx.items.size(), func() -> void:
				_all_items = not _all_items
				rebuild())
			all.custom_minimum_size.y = 24.0 * _k
			top.add_child(all)
		add_child(top)
		add_child(NightKit.gap(6.0 * _k))
	_choices = NightKit.column()
	add_child(_choices)
	_build_choices()
	add_child(NightKit.gap(10.0 * _k))
	_quantity = NightKit.Stepper.new(_k, "Quantité", NightKit.px(38.0, 24.0), true)
	_qty_edit = _quantity.field
	_qty_edit.set_meta("tut", "order_qty")
	_quantity.edited.connect(func(text: String) -> void:
		_own_qty = true
		_qty_text = text
		_update())
	_quantity.stepped.connect(func(way: int) -> void: _set_qty(clampi(maxi(parsed_qty(), 0) + way, 1, MAX_QTY)))
	add_child(_quantity)
	var fast: Array = []
	for n: int in [10, 50, 100]:
		fast.append([str(n), _set_qty.bind(n)])
	fast.append(["Max", func() -> void: _set_qty(maxi(_cap(), 1))])
	if _kind() == "sale":
		fast.append(["Au cours", func() -> void: _set_price(int(_item().ref_cents))])
	var quick := NightKit.shortcuts(_k, fast)
	if not small:
		add_child(NightKit.gap(6.0 * _k))
		add_child(quick)
	add_child(NightKit.gap(NightKit.px(10.0, 6.0) * _k))
	if _kind() == "sale":
		_price = NightKit.Stepper.new(_k, "Prix à l’unité", NightKit.px(30.0, 22.0), false)
		_price_edit = _price.field
		_price_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
		_price.edited.connect(func(text: String) -> void:
			_price_text = text
			_update())
		_price.stepped.connect(func(way: int) -> void:
			var ref := int(_item().ref_cents)
			_set_price(maxi(maxi(_unit(), 0) + way * maxi(1, roundi(ref / 100.0)), 1)))
		add_child(_price)
	else:
		_build_team_block()
	add_child(NightKit.gap(NightKit.px(12.0, 6.0) * _k))
	if small:
		add_child(quick)
		add_child(NightKit.gap(gap))
	_detail = NightKit.column()
	_detail.name = "Details"
	add_child(_detail)
	_build_foot()
	_update()


func _build_foot() -> void:
	NightWindow.clear_box(foot)
	_status = NightKit.paragraph("", NightKit.px(14.0, 12.0) * _k, UiNight.ALERT)
	_status.name = "Status"
	_status.hide()
	foot.add_child(_status)
	if _kind() == "sale":
		_totals = NightKit.Totals.new(_k, [["Vendu à", null], ["Énergie", null], ["Recette", NightKit.DUCAT]])
	else:
		_totals = NightKit.Totals.new(_k, [["Prêt à", null], ["Énergie", null], ["Valeur", NightKit.DUCAT]])
	foot.add_child(_totals)
	_totals.resized.connect(func() -> void:
		if is_instance_valid(_detail):
			_update())
	_go_box = MarginContainer.new()
	foot.add_child(_go_box)
	_go = UiNight.button("", "gold", _k, _submit)
	_go.name = "Launch"
	_go.custom_minimum_size.y = NightKit.px(54.0, 46.0) * _k
	_go.add_theme_font_size_override("font_size", roundi(NightKit.px(17.0, 15.0) * _k))
	_go.clip_text = true
	_go_box.add_child(_go)


func _build_choices() -> void:
	var items: Array = _ctx["items"]
	var rates := []
	for item: Dictionary in items:
		rates.append(_choice_detail(item))
	var key := [_sel, _all_items, rates, items.map(func(item: Dictionary) -> Variant: return item.id)]
	if key == _choices_key:
		return
	_choices_key = key
	NightWindow.clear_box(_choices)
	var strip := NightKit.strip(_k) if items.size() > 2 and not _all_items else null
	var row: Container = strip.get_child(0) if strip != null else NightKit.grid(_k, mini(2, items.size()))
	_choices.add_child(strip if strip != null else row)
	for i in items.size():
		var card := NightKit.choice(_k, ParcelArtCatalog.texture(_product_id(items[i])), str(items[i].name), rates[i], i == _sel, _select.bind(i))
		row.add_child(card)
		if strip != null:
			card.custom_minimum_size.x = NightKit.px(164.0, 142.0) * _k
		if strip != null and i == _sel:
			strip.ensure_control_visible.call_deferred(card)


## Sous le nom d'un produit : ce que l'équipe choisie en fait par heure, ou le stock.
func _choice_detail(item: Dictionary) -> String:
	if _kind() == "production" and not _crew.is_empty() and _ctx.has("project_team"):
		var quote: Dictionary = _ctx.project_team.call(_crew, int(_ctx.line), int(item.id))
		if quote.has("raw"):
			return "%s par heure" % rate_text(ProductionRules.units_per_hour_milli(quote.raw, int(quote.mult)))
	return "%s en stock" % Money.grouped(maxi(int(item.get("stock", 0)), 0))


## « 34 », ou « 3,4 » sous dix unités par heure.
static func rate_text(milli: int) -> String:
	if milli >= 10000 or milli % 1000 == 0:
		return Money.grouped(milli / 1000)
	return str(snappedf(milli / 1000.0, 0.1 if milli >= 1000 else 0.01)).replace(".", ",")


# --- Équipe --------------------------------------------------------------------------------------------------------

func _build_team_block() -> void:
	var small := UiNight.phone()
	var title := UiNight.label("Équipe", NightKit.px(16.0, 14.0) * _k, UiNight.TEXT, UiNight.SEMI)
	_faces_note = NightKit.line("", NightKit.px(14.0, 12.0) * _k, UiNight.SOFT)
	_faces = HBoxContainer.new()
	_faces.name = "Faces"
	_faces.add_theme_constant_override("separation", roundi(NightKit.px(8.0, 2.0) * _k))
	if small:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", roundi(6.0 * _k))
		add_child(row)
		var words := NightKit.column()
		words.alignment = BoxContainer.ALIGNMENT_CENTER
		words.add_child(title)
		words.add_child(_faces_note)
		row.add_child(words)
		row.add_child(_faces)
	else:
		var head := HBoxContainer.new()
		_faces_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		head.add_child(title)
		head.add_child(_faces_note)
		add_child(head)
		add_child(NightKit.gap(8.0 * _k))
		add_child(_faces)
	_build_faces()


## Portraits : l'équipe de la ligne d'abord, puis les personnes libres les plus efficaces ici.
func _build_faces() -> void:
	if _faces == null:
		return
	var key := [_crew.duplicate(), (_ctx.roster as Array).map(func(card: Dictionary) -> Array: return [card.id, _available(card)])]
	if key == _roster_key:
		return
	var present := func(id: int) -> bool: return not _card(id).is_empty() and _available(_card(id))
	_shown = _shown.filter(present)
	for id: int in _crew:
		if not _shown.has(id) and _shown.size() < FACES:
			_shown.append(id)
	var others: Array = (_ctx.roster as Array).filter(func(card: Dictionary) -> bool: return _available(card) and not _shown.has(int(card.id)))
	others.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _strength(a) > _strength(b))
	while _shown.size() < FACES and not others.is_empty():
		_shown.append(int(others.pop_front().id))
	_roster_key = key
	NightWindow.clear_box(_faces)
	var small := UiNight.phone()
	for id: int in _shown:
		var face := NightKit.Face.new(_k, _card(id), NightKit.px(54.0, 44.0) * _k, not small, _crew.has(id))
		face.name = "Face%d" % id
		face.pressed.connect(_toggle.bind(id))
		_faces.add_child(face)
	if _shown.is_empty():
		var alone := NightKit.paragraph("Toute ton équipe est occupée.", NightKit.px(15.0, 12.0) * _k)
		alone.size_flags_vertical = SIZE_SHRINK_CENTER
		_faces.add_child(alone)
	_crew_open = _team_button()
	_crew_open.name = "ChooseLineTeam"
	_crew_open.pressed.connect(_open_crew)
	_faces.add_child(_crew_open)


## Efficacité d'une personne pour ce métier : sert seulement à proposer les portraits.
func _strength(card: Dictionary) -> int:
	return int(card.person.skills.get(card.context_family, 0)) + (1000 if card.person.spec == card.context_family else 0)


## « Toute l'équipe » : rond de la taille des portraits ; il compte les personnes choisies qui n'y tiennent pas.
func _team_button() -> Button:
	var small := UiNight.phone()
	var side := NightKit.px(54.0, 44.0) * _k
	var hidden := _crew.filter(func(id: int) -> bool: return not _shown.has(id)).size()
	var button := Button.new()
	button.accessibility_name = "Toute l’équipe"
	button.tooltip_text = "Toute l’équipe"
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	button.custom_minimum_size = Vector2(side if small else 88.0 * _k, side if small else side + 24.0 * _k)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	button.add_theme_stylebox_override("focus", UiNight.focus(_k, 12.0 * _k))
	var disc := Panel.new()
	disc.mouse_filter = MOUSE_FILTER_IGNORE
	disc.add_theme_stylebox_override("panel", UiNight.box(UiNight.TONE_UP, side * 0.5))
	button.add_child(disc)
	disc.set_anchors_preset(PRESET_CENTER_TOP)
	disc.offset_left = -side * 0.5
	disc.offset_right = side * 0.5
	disc.offset_bottom = side
	var sign: Control
	if hidden > 0:
		sign = UiNight.label("+%d" % hidden, NightKit.px(17.0, 15.0) * _k, UiNight.GOLD_LIGHT, UiNight.SEMI)
		(sign as Label).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	else:
		sign = UiNight.icon("people", side * 0.42, UiNight.GOLD)
	disc.add_child(sign)
	sign.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, 0 if hidden > 0 else roundi(side * 0.29))
	if not small:
		var words := UiNight.label("Toute l’équipe", 13.0 * _k, UiNight.GOLD)
		words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.add_child(words)
		words.set_anchors_and_offsets_preset(PRESET_BOTTOM_WIDE)
		words.offset_top = -18.0 * _k
		words.offset_bottom = 0.0
	return button


## Un portrait touché entre dans l'équipe, ou en sort. Rien n'est affecté avant « Lancer ».
func _toggle(id: int) -> void:
	if _submitted:
		return
	_reply_error = ""
	if _crew.has(id):
		_crew.erase(id)
	elif _posts_free() > 0:
		_crew.append(id)
	else:
		_reply_error = "Tous les postes du bâtiment sont pris (%d). Retire quelqu’un ou améliore le bâtiment." % int(_ctx.slots)
	_after_crew()


func _after_crew() -> void:
	_refresh_quote(_item())
	_suggest()
	if is_instance_valid(_crew_box):
		_build_crew()
	else:
		_build_choices()
		_build_faces()
	_update()


func _team_note() -> String:
	if _crew.is_empty():
		return "Touche pour affecter" if UiNight.phone() else "Touche un employé pour l’affecter"
	return ActivityFeed.unit(_crew.size(), "employé", "employés")


## Liste complète, dans la même fiche : filtres, effets de chacun, « Ajouter » ou « Retirer ».
func _open_crew() -> void:
	if is_instance_valid(_crew_box) or _submitted:
		return
	_crew_before = _crew.duplicate()
	NightWindow.clear_box(self)
	NightWindow.clear_box(foot)
	_detail = null
	_faces = null
	_quantity = null
	_price = null
	_crew_box = NightKit.column()
	_crew_box.name = "CrewList"
	add_child(_crew_box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(10.0 * _k))
	foot.add_child(row)
	var cancel := UiNight.button("Annuler", "neutral", _k, _close_crew.bind(false))
	cancel.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(cancel)
	_crew_accept = UiNight.button("Valider l’équipe", "gold", _k, _close_crew.bind(true))
	_crew_accept.size_flags_horizontal = SIZE_EXPAND_FILL
	_crew_accept.size_flags_stretch_ratio = 1.5
	row.add_child(_crew_accept)
	_build_crew()


func _close_crew(accept: bool) -> void:
	if not accept:
		_crew = _crew_before.duplicate()
	_shown.clear()
	_refresh_quote(_item())
	_suggest()
	rebuild()
	if is_instance_valid(_crew_open):
		_crew_open.grab_focus.call_deferred(true)


func _build_crew() -> void:
	NightWindow.clear_box(_crew_box)
	var free := _posts_free()
	_crew_box.add_child(NightKit.heading(_k, "Équipe de la ligne %d" % (int(_ctx.line) + 1), "%d sur %d postes" % [_occupied() + _crew.size(), int(_ctx.slots)]))
	var rs: Ruleset = get_node("/root/DataRegistry").ruleset
	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", roundi(8.0 * _k))
	_crew_box.add_child(tools)
	tools.add_child(NightKit.pill(_k, "Disponibles", _only_free, func() -> void:
		_only_free = not _only_free
		_build_crew()))
	var jobs := [["", "Tous les métiers"]]
	for f: String in EmployeeRules.FAMILIES:
		jobs.append([f, rs.family_name(f)])
	tools.add_child(NightKit.options(_k, jobs, _family, func(id: String) -> void:
		_family = id
		_build_crew()))
	_crew_box.add_child(NightKit.gap(NightKit.px(10.0, 4.0) * _k))
	var rows := NightKit.Rows.new(_k)
	_crew_box.add_child(rows)
	for card: Dictionary in _ctx.roster:
		var e: Dictionary = card.person
		var selected := _crew.has(int(e.id))
		var free_now := _available(card)
		if not selected and ((_only_free and not free_now) or (_family != "" and _family != e.spec)):
			continue
		var head := NightKit.Head.new(card, NightKit.px(54.0, 42.0) * _k, true)
		head.name = "Portrait%d" % int(e.id)
		var notes := PackedStringArray([str(card.spec_name)])
		for effect: Dictionary in EmployeeRules.effects(e, card.context_family):
			notes.append("%s %s%d %%%s" % [EmployeeRules.EFFECT_LABELS[effect.target], "+" if effect.target == "cadence" else "−", int(effect.pct), "" if effect.active else " (sans effet ici)"])
		var row := NightKit.Row.new(_k, EmployeePortrait.link(head, card), str(e.name), ", ".join(notes) if free_now or selected else str(card.assignment))
		row.sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.sub.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		row.button.name = "Select%d" % int(e.id)
		row.button.disabled = _submitted or (not selected and (free <= 0 or not free_now))
		row.show_value("Retirer" if selected else ("Occupé" if not free_now else ("Complet" if free <= 0 else "Ajouter")), "", UiNight.SOFT if row.button.disabled else UiNight.GOLD)
		row.value.add_theme_font_size_override("font_size", roundi(NightKit.px(15.0, 13.0) * _k))
		row.pick(selected)
		row.pressed.connect(_toggle.bind(int(e.id)))
		rows.add_child(row)
	if rows.get_child_count() == 0:
		_crew_box.add_child(NightKit.paragraph("Personne ne correspond à ces filtres.", NightKit.px(15.0, 13.0) * _k))
	if not _reply_error.is_empty():
		_crew_box.add_child(NightKit.paragraph(_reply_error, NightKit.px(14.0, 12.0) * _k, UiNight.ALERT))


# --- Aperçu de l'autorité --------------------------------------------------------------------------------------------

func _recipe_summary(it: Dictionary) -> String:
	var raw: Dictionary = it.raw
	var n := maxi(1, parsed_qty())
	var goods := PackedStringArray()
	for product: Dictionary in ProductionRules.inputs_for(raw, n):
		goods.append("%d %s" % [product.qty, it.names.get(product.product,product.product)])
	var duration := duration_mh("production", it, n, 0, _steps())
	return "%d u./lot · %s · %s · %s énergie" % [ProductionRules.batch_units(raw),
		", ".join(goods) if not goods.is_empty() else "Aucun intrant",
		real_text(duration,float(_ctx.tick_s)), str(energy_milli(it,n)/1000.0).replace(".",",")]


func _refresh_quote(it: Dictionary) -> void:
	if not _ctx.has("project_team") or it.is_empty():
		return
	var quote: Dictionary = _ctx.project_team.call(_crew, int(_ctx.line), int(it.id))
	_draft_error = str(quote.get("error", ""))
	if _draft_error.is_empty():
		if quote.has("raw"):
			var previous := ""
			if int(_ctx.get("recipe_revision",0)) != int(quote.recipe_revision):
				previous = _recipe_summary(it)
				_request_key = ""
				_revision_changed = true
				_reply_error = ""
			_ctx.recipe_revision = quote.recipe_revision
			_ctx.launch_team = quote.launch_team
			it.raw = quote.raw
			it.batch = ProductionRules.batch_units(quote.raw)
			it.mult = quote.mult
			it.names = quote.names
			it.prices = quote.get("prices", {})
			if not previous.is_empty():
				it.unit_mh = quote.unit_mh
				it.e_cycle_milli = quote.e_cycle_milli
				_revision_note = "Avant · %s\nMaintenant · %s" % [previous,_recipe_summary(it)]
		it.unit_mh = quote.unit_mh
		it.e_cycle_milli = quote.e_cycle_milli
		it.have = quote.have
		_ctx.energy_milli = quote.energy


# --- Saisie ------------------------------------------------------------------------------------------------------

func _set_qty(n: int) -> void:
	_own_qty = true
	_qty_text = str(n)
	_update()


func _set_price(cents: int) -> void:
	_price_text = ProductSheet.cents_text(cents)
	_update()


func _unit() -> int:
	return ProductSheet.parse_cents(_price_text) if _kind() == "sale" else 0


## Plus grande quantité possible avec l'équipe ou le prix choisis. Sans équipe, la durée n'est pas connue : elle ne limite pas encore.
func _cap() -> int:
	return int(_limit()[0])


## [quantité, ce qui la limite].
func _limit() -> Array:
	var it: Dictionary = _item()
	if it.is_empty():
		return [0, ""]
	if _kind() == "sale":
		var most := _cap_time()
		var stock := int(it.max_qty)
		var powered := max_qty_energy(it, int(_ctx.get("energy_milli", 0)))
		if powered < most:
			return [powered, "ton énergie"]
		return [most, "ton stock" if most >= int(it.stock) else ("la place en rayon" if most >= stock else "la durée")]
	var n := MAX_QTY
	var why := ""
	if _draft_error.is_empty():
		n = _cap_time()
		why = "la durée"
	elif not _crew.is_empty():
		return [0, ""]
	for i: Dictionary in it.raw.inputs:
		var room := int(it.have.get(i.product, 0)) * int(it.batch) / maxi(1, int(i.qty))
		if room < n:
			n = room
			why = "ton stock"
	var power := max_qty_energy(it, int(_ctx.get("energy_milli", 0)))
	if power < n:
		n = power
		why = "ton énergie"
	return [n, why]


## Plus grande quantité qui tient dans la durée maximale.
func _cap_time() -> int:
	var it: Dictionary = _item()
	return max_qty(_kind(), it, _unit(), _steps(), int(_ctx["max_hours"])) if not it.is_empty() else 0


## Quantité saisie (entier de 1 à MAX_QTY), sinon -1.
func parsed_qty() -> int:
	var t: String = _qty_text.strip_edges()
	if not t.is_valid_int():
		return -1
	var n: int = int(t)
	return n if n >= 1 and n <= MAX_QTY else -1


## Résultat de la validation : {ok, qty, unit, mh, msg, why (mots du bouton)}. Rien n'est lancé tant que `ok` est faux.
func validate() -> Dictionary:
	var it: Dictionary = _item()
	if it.is_empty():
		return {"ok": false, "msg": "", "why": "Choisis un produit"}
	_refresh_quote(it)
	if not _draft_error.is_empty():
		return {"ok": false, "msg": "" if _crew.is_empty() else _draft_error, "why": "Choisis un employé" if _crew.is_empty() else "Équipe à revoir"}
	var n: int = parsed_qty()
	if n < 0:
		return {"ok": false, "msg": "Un nombre entier, de 1 à %s." % Money.grouped(MAX_QTY), "why": "Choisis une quantité"}
	var unit: int = 0
	if _kind() == "sale":
		unit = _unit()
		if unit < 1:
			return {"ok": false, "msg": "Écris un prix en ducats, avec 2 décimales au plus.", "why": "Choisis un prix"}
		if unit > int(it["max_unit"]):
			return {"ok": false, "msg": "Prix trop élevé : %s au maximum." % Money.format_short(int(it["max_unit"])), "why": "Baisse le prix"}
		if n > int(it["max_qty"]):
			if max_qty_energy(it, int(_ctx.get("energy_milli", 0))) < int(it.max_qty):
				return _short_of_energy(it, 0)   # la limite la plus serrée, pas une première qui en cache une autre
			return {"ok": false, "msg": "%s au maximum : c’est %s." % [Money.grouped(int(it["max_qty"])), "tout ton stock" if int(it.max_qty) >= int(it.stock) else "la place libre dans ce commerce"], "why": "Baisse la quantité"}
	var mh: int = duration_mh(_kind(), it, n, unit, _steps())
	if mh < 0:
		return {"ok": false, "msg": "À ce prix, personne n’achète.", "mh": mh, "why": "Baisse le prix"}
	if n > _cap_time():
		return {"ok": false, "msg": "Trop long (%s au plus) : %s au maximum." % [real_text(int(_ctx["max_hours"]) * 1000, float(_ctx["tick_s"])), Money.grouped(_cap_time())], "mh": mh, "why": "Baisse la quantité"}
	if energy_milli(it, n) > int(_ctx.get("energy_milli", 0)):
		return _short_of_energy(it, mh)
	if _ctx.has("roster") and n > _cap():
		return {"ok": false, "msg": "Matières insuffisantes : de quoi en faire %s." % Money.grouped(_cap()) if _cap() > 0 else "Il te manque des matières pour ce produit.", "mh": mh, "why": "Baisse la quantité" if _cap() > 0 else "Matières insuffisantes"}
	return {"ok": true, "qty": n, "unit": unit, "mh": mh, "msg": "", "why": ""}


func _short_of_energy(it: Dictionary, mh: int) -> Dictionary:
	var emax := max_qty_energy(it, int(_ctx.get("energy_milli", 0)))
	return {"ok": false, "msg": "Énergie insuffisante : %s au maximum." % Money.grouped(emax) if emax > 0 else "Ton énergie se recharge toute seule : reviens un peu plus tard.", "mh": mh, "why": "Baisse la quantité" if emax > 0 else "Énergie insuffisante"}


# --- Résultat en direct ------------------------------------------------------------------------------------------

func _update() -> void:
	if _go == null or not is_instance_valid(_go) or _detail == null:
		return
	var it: Dictionary = _item()
	var r: Dictionary = validate()
	var n := parsed_qty()
	var limit := _limit()
	_quantity.show_text(_qty_text, n, int(limit[0]))
	_quantity.note("jusqu’à %s%s" % [Money.grouped(int(limit[0])), "" if UiNight.phone() or limit[1] == "" else ", selon " + limit[1]] if int(limit[0]) > 0 else "rien de possible")
	var seconds := ProductionRules.real_seconds(int(r.get("mh", 0)), float(_ctx["tick_s"]))
	var timed := int(r.get("mh", 0)) > 0
	_totals.show_part(0, ActivityFeed.clock(seconds) if timed else "–", ActivityFeed.short(seconds) if timed else ("Selon l’équipe" if _crew.is_empty() and _kind() == "production" else ""))
	if _kind() == "sale":
		_update_sale(it, n)
	else:
		_update_production(it, n)
	_mark_tutorial()
	var note := _revision_note if _revision_changed else (_reply_error if not _reply_error.is_empty() else str(r.msg))
	_status.text = note
	_status.visible = not note.is_empty()
	_go.disabled = _submitted or (not _revision_changed and not bool(r["ok"]))
	if _submitted:
		_go.text = "Envoi en cours…"
	elif _revision_changed:
		_go.text = "Vérifier les changements"
	elif bool(r.ok):
		_go.text = "%s %s" % ["Vendre" if _kind() == "sale" else "Lancer", ActivityFeed.amount(n, str(it.name))]
	else:
		_go.text = str(r.why)


func _update_sale(it: Dictionary, n: int) -> void:
	var unit := _unit()
	_price.show_text(_price_text)
	var ref := int(it.ref_cents)
	_price.note("cours %s" % ProductSheet.cents_text(ref))
	var gap := roundi((float(unit) / maxf(ref, 1.0) - 1.0) * 100.0)
	_price.show_tail("" if unit < 1 else ("au cours" if gap == 0 else "%s%d %%" % ["+" if gap > 0 else "−", absi(gap)]), UiNight.SOFT if gap == 0 else (UiNight.SELL if gap > 0 else UiNight.MAKE))
	var rate := sale_rate_milli(it, unit, _steps()) if unit > 0 else 0
	_show_energy(it, n)
	var gross := n * unit if n > 0 and unit > 0 else 0
	var net := gross * int(it["revenue_permille"]) / 1000
	_totals.show_part(2, Money.amount(net) if net > 0 else "–", "bonus compris")
	_show_details([n, unit, it.id, it.stock, it.max_qty, rate], func() -> void:
		var facts := NightKit.Facts.new(_k)
		_detail.add_child(facts)
		facts.add("Cadence", rate_text(rate), UiNight.TEXT if rate > 0 else UiNight.ALERT, null, "par heure")
		facts.add("En stock", Money.grouped(int(it.stock)))
		facts.add("Place libre dans ce commerce", Money.grouped(int(it.get("room", it.max_qty))))
		facts.add("Montant brut", Money.amount(gross), UiNight.TEXT, NightKit.DUCAT)
		facts.add("Bonus du commerce", "%s%s" % ["+" if net >= gross else "", Money.amount(net - gross)], UiNight.TEXT, NightKit.DUCAT)
		facts.add("Durée maximale", real_text(int(_ctx["max_hours"]) * 1000, float(_ctx["tick_s"])))
		_detail.add_child(NightKit.gap(8.0 * _k))
		_detail.add_child(NightKit.paragraph("La quantité et l’énergie partent tout de suite. Les ducats rentrent à chaque vente. Retirer la vente rend les invendus et leur part d’énergie.", NightKit.px(14.0, 12.0) * _k)))


## Énergie que le bouton doré va prendre, sur ce qui reste dans la réserve.
func _show_energy(it: Dictionary, n: int) -> void:
	var avail := int(_ctx.get("energy_milli", 0))
	var need := energy_milli(it, n) if n > 0 else 0
	_totals.show_part(1, energy_text(need) if n > 0 else "–", "sur %s" % Money.grouped(avail / 1000), UiNight.TEXT if need <= avail else UiNight.ALERT)


func _update_production(it: Dictionary, n: int) -> void:
	_faces_note.text = _team_note()
	_show_energy(it, n)
	_margin = ProductionRules.material_margin(it.raw, maxi(n, 0), it.get("prices", {})) if n > 0 else {}
	var worth := int(_margin.get("value", 0)) if not _margin.is_empty() else maxi(n, 0) * maxi(int(it.get("ref_cents", 0)), 0)
	_totals.show_part(2, Money.amount(worth) if worth > 0 else "–", "au cours")
	_show_details([n, it.id, it.have, _margin, _crew.size(), _occupied(), int(_ctx.get("slots", 0)), it.get("mult", 0), _ctx.get("recipe_revision", 0)], _fill_details.bind(it, n))


func _show_details(key: Array, fill: Callable) -> void:
	key = key.duplicate(true)
	if key == _detail_key:
		return
	_detail_key = key
	NightWindow.clear_box(_detail)
	fill.call()


## Sous l'équipe : matières, autres produits obtenus, postes, terrain, limite de temps et marge.
func _fill_details(it: Dictionary, n: int) -> void:
	var raw: Dictionary = it["raw"]
	var names: Dictionary = it["names"]
	n = maxi(n, 0)
	var facts := NightKit.Facts.new(_k)
	_detail.add_child(facts)
	var inputs := ProductionRules.inputs_for(raw, n, 0)
	if (raw.inputs as Array).is_empty():
		facts.add("Matières", "Aucune")
	for i: Dictionary in inputs:
		var have := int((it["have"] as Dictionary).get(str(i.product), 0))
		var enough := have >= int(i.qty)
		facts.add_product(str(i.product), str(names.get(str(i.product), i.product)), "−%s" % Money.grouped(int(i.qty)), UiNight.TEXT if enough else UiNight.ALERT, "sur %s en stock" % Money.grouped(have))
	var batch: int = ProductionRules.batch_units(raw)
	if (raw["outputs"] as Array).size() > 1:
		for o: Dictionary in raw["outputs"]:
			facts.add_product(str(o.product), str(names.get(str(o.product), o.product)), "+%s" % Money.grouped(n * int(o.qty) / batch), UiNight.MAKE)
	if not _crew.is_empty() and _draft_error.is_empty():
		facts.add("Cadence", rate_text(ProductionRules.units_per_hour_milli(raw, int(it.mult))), UiNight.TEXT, null, "par heure")
	facts.add("Postes du bâtiment", "%d sur %d" % [_occupied() + _crew.size(), int(_ctx.get("slots", 0))])
	var bonus := str(_ctx.get("bonus", ""))
	if not bonus.is_empty():
		facts.add("Terrain %s" % str(_ctx.get("biome", "")).to_lower() if bool(_ctx.get("favored", false)) else "Bonus du terrain", bonus, UiNight.MAKE if bool(_ctx.get("favored", false)) else UiNight.TEXT)
	facts.add("Durée maximale", real_text(int(_ctx["max_hours"]) * 1000, float(_ctx["tick_s"])))
	if not _margin.is_empty():
		var rows: Array = _margin.get("detail", [])
		if rows.size() > 1:
			for row: Dictionary in rows:
				facts.add("%s %s × %s" % [names.get(row.product, row.product), Money.grouped(int(row.qty)), Money.amount(row.rate)], "%s%s" % ["+" if row.output else "−", Money.amount(absi(int(row.amount)))], UiNight.TEXT, NightKit.DUCAT)
		var value := facts.add("Marge matière", Money.amount(_margin.margin), UiNight.GOLD_LIGHT if int(_margin.margin) >= 0 else UiNight.ALERT, NightKit.DUCAT)
		value.name = "MaterialMargin"
		_detail.add_child(NightKit.gap(6.0 * _k))
		_detail.add_child(NightKit.paragraph("Au cours actuel, matières en stock comprises. Frais et salaires exclus.", NightKit.px(14.0, 12.0) * _k))
	elif n > 0 and not _crew.is_empty():
		facts.add("Marge matière", "Pas de cours")


## Le tutoriel désigne d'abord un portrait, puis le bouton doré : lancer affecte aussi l'équipe.
func _mark_tutorial() -> void:
	if _kind() == "sale" or _faces == null:
		_go.set_meta("tut", "add_line")
		return
	var first: Control = _faces.get_child(0) if not _shown.is_empty() else _crew_open
	for control: Control in [_faces, first, _go, _go_box]:
		if control.has_meta("tut"):
			control.remove_meta("tut")
	if _crew.is_empty():
		_faces.set_meta("tut", "add_line")
		first.set_meta("tut", "assign")
	else:
		_go_box.set_meta("tut", "assign")
		_go.set_meta("tut", "add_line")


# --- Envoi --------------------------------------------------------------------------------------------------------

func _submit() -> void:
	if _submitted:
		return
	var recognized := _revision_changed
	var revision := int(_ctx.get("recipe_revision",0))
	var r: Dictionary = validate()
	if _revision_changed:
		if recognized and revision == int(_ctx.get("recipe_revision",0)):
			_revision_changed = false
			_revision_note = ""
			_reply_error = ""
		_update()
		return
	if not bool(r["ok"]):
		_update()
		return
	var it: Dictionary = _item()
	_submitted = true
	_reply_error = ""
	_update()
	if _ctx.has("launch_team"):
		var key := JSON.stringify([_crew, int(it.id), int(r.qty)])
		if key != _request_key:
			_request_id = GameCommand.new_id()
			_request_key = key
		_ctx.launch_team.call(_crew, _expected_team, int(_ctx.line), int(it.id), int(r.qty), _request_id, _on_launch_reply)
		return
	confirmed.emit(it["id"], int(r["qty"]), int(r["unit"]))


func _on_launch_reply(ok: bool, message: String, code: String) -> void:
	_submitted = false
	if ok:
		launched.emit()
		return
	if code not in ["timeout", "disconnected", "network_error", "connection_lost"]:
		_request_key = ""
	_reply_error = message
	if _ctx.has("refresh_roster"):
		_ctx.roster = _ctx.refresh_roster.call()
		_expected_team = _assigned_ids()
		var present := []
		for card: Dictionary in _ctx.roster:
			present.append(int(card.id))
		_crew = _crew.filter(func(id: int) -> bool: return present.has(id))
	if is_instance_valid(_crew_box):
		_build_crew()
	else:
		_build_choices()
		_build_faces()
	_update()
