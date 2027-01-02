class_name MarketContracts
extends Node
## Onglet « Contrats » du marché : les contrats à gauche, le contrat choisi ou la proposition à droite. Affichage et saisie : main.gd
## fournit le modèle (`_contracts_info`) et envoie les commandes portées par `action_pressed` et `proposal_requested`.

signal action_pressed(id: String)
signal proposal_requested(payload: Dictionary)

const FILTERS := [["all", "Tous"], ["proposed", "Propositions"], ["active", "Actifs"], ["ended", "Historique"]]
const ROLES := ["seller", "buyer"]
const TIMES := [["once", "Ponctuelle"], ["daily", "Tous les jours"], ["weekly", "Chaque semaine"]]

var active := false
var tab := "all"
var selected := -1
var target := {}                  # partenaire choisi dans le classement
var model := {}
var proposing := false            # la proposition est ouverte à droite
var _w: NightWindow
var _dialog: NightDialog
var _draft := {}                  # {role, product, times, qty, unit}
var _sending := false
var _error := ""
var _left_key := []
var _right_key := []
var _qty: NightKit.Stepper
var _unit: NightKit.Stepper
var _total: Label
var _power: Label
var _resume := {}
var _hint: Label
var _submit: Button


func _init(window: NightWindow) -> void:
	_w = window


func activate(on: bool) -> void:
	active = on
	_left_key = []
	_right_key = []
	if not on:
		_dismiss()
		proposing = false
		target = {}


func update_view(data: Dictionary) -> void:
	model = data
	draw()


## Montre les contrats avec un joueur choisi dans le classement ; rien n'est proposé tant qu'on ne le demande pas.
func address(partner: Dictionary) -> void:
	target = partner.duplicate()
	target.company_name = partner.get("company_name", partner.name)
	tab = "all"
	proposing = false
	draw()


func back() -> bool:
	if _dismiss():
		return true
	if proposing:
		close_form()
		return true
	return false


func _matches(d: Dictionary) -> bool:
	if target.is_empty():
		return true
	if not target.simulated:
		return int(d.get("peer_id", 0)) == int(target.id)
	return int(d.get("simulated_id", 0)) == int(target.id) or (not d.has("peer_id") and not d.has("simulated_id") and str(d.partner) == str(target.name))


func _deals() -> Array:
	return model.deals.filter(_matches).filter(func(d: Dictionary) -> bool: return tab == "all" or d.status == tab)


func draw() -> void:
	if not active or model.is_empty():
		return
	var deals := _deals()
	if not deals.any(func(d: Dictionary) -> bool: return int(d.id) == selected):
		selected = int(deals[0].id) if not deals.is_empty() else -1
	_w.split(proposing or model.deals.any(_matches))
	_draw_left(deals)
	_draw_right(deals)


# --- Liste ---------------------------------------------------------------------------------------------------

func _draw_left(deals: Array) -> void:
	var k := _w.k
	var key := [k, _w.small, tab, selected, proposing, target.get("id", 0), target.get("name", ""), model.deals, model.get("quota",{}), _resume]
	if key == _left_key:
		return
	_left_key = key.duplicate(true)
	var kept := _w._left_scroll.scroll_vertical
	NightWindow.clear_box(_w.left)
	var all: Array = model.deals.filter(_matches)
	if all.is_empty() and not proposing and tab == "all":
		if not target.is_empty():
			var bar_top := HBoxContainer.new()
			_who(bar_top)
			_w.left.add_child(bar_top)
		_w.left.add_child(_filler())
		_w.left.add_child(NightKit.empty(k, "contract", "Aucun contrat" if target.is_empty() else "Aucun contrat avec %s" % target.name, "Un contrat livre des marchandises à un autre joueur, ou en reçoit, à un prix convenu d’avance.", _propose_button("gold")))
		_quota_bar()
		_w.left.add_child(_filler())
		return
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", roundi(6.0 * k))
	_w.left.add_child(bar)
	var entries := FILTERS.map(func(entry: Array) -> Array:
		return [entry[0], entry[1], all.size() if entry[0] == "all" else all.filter(func(d: Dictionary) -> bool: return d.status == entry[0]).size()])
	var pills := NightKit.pills(k, entries, tab, _set_tab)
	pills.name = "Groups"
	bar.add_child(pills)
	for i in FILTERS.size():
		pills.get_child(i).name = str(FILTERS[i][0])
	_w.left.add_child(NightKit.gap(NightKit.px(10.0, 6.0) * k))
	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", roundi(8.0 * k))
	_w.left.add_child(tools)
	_who(tools)
	if not proposing:
		tools.add_child(_propose_button("neutral"))
	_quota_bar()
	_w.left.add_child(NightKit.gap(NightKit.px(12.0, 6.0) * k))
	var rows := NightKit.Rows.new(k)
	rows.name = "DealRows"
	_w.left.add_child(rows)
	for d: Dictionary in deals:
		var medal := NightMedallion.make(NightKit.px(54.0, 42.0) * k, 0.0, k)
		medal.show_product(ParcelArtCatalog.texture(str(d.product)))
		var row := NightKit.Row.new(k, medal, str(d.partner), "%s, %s" % ["Tu vends" if d.seller else "Tu achètes", ActivityFeed.amount(int(d.qty), str(d.product_name))])
		row.name = "Deal%d" % int(d.id)
		row.show_value(str(d.amount), str(d.badge), UiNight.MAKE if d.seller else UiNight.SELL, true)
		row.note.add_theme_color_override("font_color", _tint(d))
		row.pressed.connect(func() -> void:
			selected = int(d.id)
			proposing = false
			draw())
		row.pick(not proposing and int(d.id) == selected)
		rows.add_child(row)
	if deals.is_empty():
		_w.left.add_child(NightKit.paragraph("Aucun contrat%s dans cette liste." % ("" if target.is_empty() else " avec %s" % target.name), NightKit.px(15.0, 13.0) * k))
	await _w.get_tree().process_frame
	if active:
		_w._left_scroll.scroll_vertical = kept


## Ces compteurs ne suivent ni le filtre d’état ni le partenaire choisi.
func _quota_bar() -> void:
	var q: Dictionary = model.get("quota", {})
	if q.is_empty():
		return
	if not q.available:
		_w.left.add_child(NightKit.paragraph("Limites de contrats indisponibles.", 13 * _w.k, UiNight.ALERT))
		return
	var entries := [["active","Actifs %d/%d" % [q.active,q.max_active]],
		["proposed","En attente %d/%d" % [q.proposed,q.max_proposals]]]
	var pills := NightKit.pills(_w.k, entries, tab if target.is_empty() else "", _open_quota)
	pills.name = "Quotas"
	for i in entries.size():
		pills.get_child(i).name = "Quota" + str(entries[i][0]).capitalize()
	pills.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if model.deals.is_empty() and not proposing:
		pills.alignment = FlowContainer.ALIGNMENT_CENTER
	_w.left.add_child(pills)
	if q.get("review", false):
		_w.left.add_child(NightKit.paragraph("Un contrat est isolé pour vérification. Contacte l’assistance.", 13 * _w.k, UiNight.ALERT))
	if not _resume.is_empty() and not proposing:
		var resume := NightKit.small_button(_w.k, "Reprendre la proposition", "", func() -> void:
			target = _resume
			_resume = {}
			if model.quota.proposed < model.quota.max_proposals and model.quota.active < model.quota.max_active:
				_error = ""
			proposing = true
			_right_key = []
			_w.scroll_to_top(true)
			draw())
		resume.name = "ResumeProposal"
		_w.left.add_child(resume)


func _open_quota(key: String) -> void:
	if proposing:
		_resume = target
	target = {}
	selected = -1
	_set_tab(key)
	# Quand les filtres prennent plusieurs lignes, faire apparaître la
	# première ligne demandée au lieu de laisser toute la liste sous le pli.
	await _w.get_tree().process_frame
	if active and tab == key:
		var first := _w.left.find_child("Deal%d" % selected,true,false) as Control
		if first != null:
			_w._left_scroll.ensure_control_visible(first)


## Avec qui : tous les joueurs, ou celui choisi dans le classement et sa croix.
func _who(row: HBoxContainer) -> void:
	var k := _w.k
	row.add_child(NightKit.line("Avec tous les joueurs" if target.is_empty() else "Avec %s" % target.name, NightKit.px(15.0, 13.0) * k, UiNight.SOFT if target.is_empty() else UiNight.GOLD_LIGHT))
	if target.is_empty():
		return
	var clear := UiNight.round_button("x", "Voir tous les joueurs", NightKit.px(40.0, 44.0) * k, NightKit.px(15.0, 14.0) * k)
	clear.name = "ClearTarget"
	clear.pressed.connect(func() -> void:
		target = {}
		proposing = false
		draw())
	row.add_child(clear)


func _filler() -> Control:
	var made := Control.new()
	made.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return made


func _tint(d: Dictionary) -> Color:
	return UiNight.MAKE if d.status == "active" else (UiNight.GOLD if d.status == "proposed" else UiNight.SOFT)


func _propose_button(role: String) -> Button:
	var made: Button
	var text := "Proposer un contrat" if target.is_empty() else "Proposer à %s" % target.name
	var act := func() -> void:
		if target.is_empty():
			action_pressed.emit("choose_partner")
		else:
			open_form()
	made = UiNight.button(text, "gold", _w.k, act) if role == "gold" else NightKit.small_button(_w.k, text, "", act)
	made.name = "Propose"
	return made


func _set_tab(id: String) -> void:
	tab = id
	proposing = false
	_w.scroll_to_top()
	draw()


# --- Contrat choisi --------------------------------------------------------------------------------------------

func _draw_right(deals: Array) -> void:
	var chosen := {}
	for d: Dictionary in deals:
		if int(d.id) == selected:
			chosen = d
	var key := [_w.k, _w.small, proposing, target.get("id", 0)] + ([] if proposing else [chosen, model.pending, model.error])
	if key == _right_key:
		if proposing:
			_update_form()
		return
	_right_key = key.duplicate(true)
	NightWindow.clear_box(_w.side)
	NightWindow.clear_box(_w.foot)
	_submit = null
	if proposing:
		_build_form()
	elif not chosen.is_empty():
		_build_deal(chosen)


func _build_deal(d: Dictionary) -> void:
	var k := _w.k
	var medal := NightMedallion.make(NightKit.px(96.0, 52.0) * k, 0.0, k)
	medal.show_product(ParcelArtCatalog.texture(str(d.product)))
	_w.side.add_child(NightKit.hero(k, medal, str(d.product_name), "%s à %s" % ["Tu vends" if d.seller else "Tu achètes", d.partner]))
	_w.side.add_child(NightKit.gap(NightKit.px(14.0, 6.0) * k))
	var facts := NightKit.Facts.new(k)
	_w.side.add_child(facts)
	facts.add("État", str(d.badge), _tint(d))
	facts.add("Reçu par livraison" if d.seller else "Payé par livraison", str(d.amount), UiNight.MAKE if d.seller else UiNight.SELL, NightKit.DUCAT)
	for pair: Array in d.stats:
		facts.add(str(pair[0]), str(pair[1]))
	_w.side.add_child(NightKit.gap(8.0 * k))
	_w.side.add_child(NightKit.paragraph(str(d.hint), NightKit.px(14.0, 12.0) * k))
	if not str(model.error).is_empty():
		var said := NightKit.paragraph(str(model.error), NightKit.px(14.0, 12.0) * k, UiNight.ALERT)
		said.name = "Error"
		_w.foot.add_child(said)
	var waiting: bool = model.pending.has(int(d.id))
	var pair_box := HBoxContainer.new()
	pair_box.add_theme_constant_override("separation", roundi(10.0 * k))
	if d.status == "proposed" and d.badge == "Reçue":
		for part: Array in [["Refuser", "neutral", _confirm.bind(d, false)], ["Accepter", "gold", action_pressed.emit.bind("ans:%d:1" % d.id)]]:
			var made := UiNight.button(part[0], part[1], k, part[2])
			made.name = "Accept" if part[1] == "gold" else "Refuse"
			made.disabled = waiting
			made.custom_minimum_size.y = NightKit.px(54.0, 46.0) * k
			made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			pair_box.add_child(made)
		_w.foot.add_child(pair_box)
	elif d.status == "active" or (d.status == "proposed" and d.badge == "Envoyée"):
		var withdrawing: bool = d.status == "proposed"
		var stop := UiNight.button("Retirer la demande" if withdrawing else "Résilier le contrat", "danger", k, _confirm.bind(d, true))
		stop.name = "Withdraw" if withdrawing else "Cancel"
		stop.disabled = waiting
		_w.foot.add_child(stop)


func _confirm(d: Dictionary, cancel: bool) -> void:
	_dismiss()
	var withdraw: bool = cancel and d.status == "proposed"
	var title := "Retirer la demande ?" if withdraw else ("Résilier le contrat ?" if cancel else "Refuser la proposition ?")
	_dialog = NightDialog.new(title, "", 480.0, func(box: NightDialog) -> void:
		box.body.add_child(NightKit.paragraph("%s, %s. %s" % [d.partner, ActivityFeed.amount(int(d.qty), str(d.product_name)), "Les livraisons s’arrêtent tout de suite." if cancel and not withdraw else "Ton partenaire en sera averti."], NightKit.px(15.0, 13.0) * box.k))
		box.add_action("Garder" if cancel else "Annuler", "neutral", _dismiss)
		box.add_action("Retirer" if withdraw else ("Résilier" if cancel else "Refuser"), "sure", func() -> void:
			_dismiss()
			action_pressed.emit(("withdraw:%d" if withdraw else ("cancel:%d" if cancel else "ans:%d:0")) % d.id)).name = "Confirm")
	_dialog.dismissed.connect(_dismiss)
	_w.get_parent().add_child(_dialog)


func _dismiss() -> bool:
	if not is_instance_valid(_dialog):
		return false
	_dialog.hide()
	_dialog.queue_free()
	_dialog = null
	return true


# --- Proposition ------------------------------------------------------------------------------------------------

func open_form() -> void:
	if target.is_empty() or (not model.is_empty() and model.products.is_empty()):
		return
	proposing = true
	_resume = {}
	_sending = false
	_error = ""
	_draft = {"role": "seller", "product": "", "times": "daily", "qty": "1", "unit": ""}
	_right_key = []
	_w.scroll_to_top(true)
	draw()


func close_form() -> void:
	proposing = false
	_right_key = []
	draw()


func _product() -> Dictionary:
	for p: Dictionary in model.products:
		if str(p.id) == _draft.product:
			return p
	return {}


func _build_form() -> void:
	var k := _w.k
	if _product().is_empty():   # d'abord ce que tu as en stock
		var best: Dictionary = model.products[0]
		for p: Dictionary in model.products:
			if int(p.stock) > int(best.stock):
				best = p
		_draft.product = str(best.id)
		_draft.unit = ProductSheet.cents_text(int(best.price))
	var portrait := Portrait.new(target.get("avatar_texture"), str(target.name), NightKit.px(80.0, 48.0) * k)
	_w.side.add_child(NightKit.hero(k, portrait, str(target.name), str(target.company_name)))
	_w.side.add_child(NightKit.gap(NightKit.px(14.0, 6.0) * k))
	var roles := HBoxContainer.new()
	roles.name = "Role"
	roles.add_theme_constant_override("separation", roundi(8.0 * k))
	_w.side.add_child(roles)
	for role: String in ROLES:
		var pill := NightKit.pill(k, "Je vends" if role == "seller" else "J’achète", _draft.role == role, func() -> void:
			_draft.role = role
			_right_key = []
			draw())
		pill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		roles.add_child(pill)
	_w.side.add_child(NightKit.gap(NightKit.px(10.0, 6.0) * k))
	var product := NightKit.options(k, model.products.map(func(p: Dictionary) -> Array: return [str(p.id), str(p.name)]), str(_draft.product), func(id: String) -> void:
		_draft.product = id
		_draft.unit = ProductSheet.cents_text(int(_product().price))
		_update_form())
	product.name = "Product"
	product.accessibility_name = "Produit"
	_w.side.add_child(product)
	_w.side.add_child(NightKit.gap(NightKit.px(8.0, 6.0) * k))
	var times := NightKit.options(k, TIMES, str(_draft.times), func(id: String) -> void:
		_draft.times = id
		_update_form())
	times.name = "Times"
	times.accessibility_name = "Fréquence"
	_w.side.add_child(times)
	_w.side.add_child(NightKit.gap(NightKit.px(12.0, 6.0) * k))
	_qty = NightKit.Stepper.new(k, "Quantité par livraison" if not _w.small else "Quantité", NightKit.px(30.0, 22.0), false)
	_qty.field.name = "Quantity"
	_qty.edited.connect(func(text: String) -> void:
		_draft.qty = text
		_update_form())
	_qty.stepped.connect(func(way: int) -> void:
		_draft.qty = str(maxi(1, _count() + way * (1 if _count() < 20 else 10)))
		_update_form())
	_w.side.add_child(_qty)
	_unit = NightKit.Stepper.new(k, "Prix à l’unité", NightKit.px(30.0, 22.0), false)
	_unit.field.name = "Unit"
	_unit.field.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	_unit.edited.connect(func(text: String) -> void:
		_draft.unit = text
		_update_form())
	_unit.stepped.connect(func(way: int) -> void:
		_draft.unit = ProductSheet.cents_text(maxi(1, maxi(ProductSheet.parse_cents(str(_draft.unit)), 0) + way * maxi(1, roundi(int(_product().price) / 100.0))))
		_update_form())
	_w.side.add_child(_unit)
	_w.side.add_child(NightKit.gap(NightKit.px(8.0, 2.0) * k))
	var facts := NightKit.Facts.new(k)
	_w.side.add_child(facts)
	_total = facts.add("", "–", UiNight.GOLD_LIGHT, NightKit.DUCAT)
	_total.set_meta("caption", _total.get_parent().get_child(0))
	_power = NightKit.paragraph("", NightKit.px(14.0, 12.0) * k)
	_w.side.add_child(_power)
	_w.side.add_child(NightKit.gap(6.0 * k))
	_w.side.add_child(NightKit.paragraph(("Première livraison dès que %s accepte. Rien ne part à l’envoi." if not target.simulated else "%s évalue le prix et les ressources à l’envoi.") % target.name, NightKit.px(14.0, 12.0) * k))
	_hint = NightKit.paragraph("", NightKit.px(14.0, 12.0) * k, UiNight.ALERT)
	_hint.name = "Error"
	_w.foot.add_child(_hint)
	var pair := HBoxContainer.new()
	pair.add_theme_constant_override("separation", roundi(8.0 * k))
	_w.foot.add_child(pair)
	var no := UiNight.button("Annuler", "neutral", k, close_form)
	no.name = "CancelForm"
	pair.add_child(no)
	_submit = UiNight.button("", "gold", k, _send)
	_submit.name = "Submit"
	_submit.clip_text = true
	_submit.custom_minimum_size.y = NightKit.px(54.0, 46.0) * k
	_submit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pair.add_child(_submit)
	_update_form()


func _count() -> int:
	var text := str(_draft.qty).strip_edges()
	return maxi(int(text), 0) if text.is_valid_int() and text.length() <= 15 else 0


func _update_form() -> void:
	if not is_instance_valid(_submit):
		return
	var p := _product()
	var qty := _count()
	var cents := ProductSheet.parse_cents(str(_draft.unit))
	var most := int(p.price) * ListingRules.MAX_PRICE_FACTOR
	var why := ""
	if qty < 1:
		why = "Écris une quantité : un nombre entier, au moins 1."
	elif cents < 1:
		why = "Écris un prix en ducats, avec 2 décimales au plus (0,65 par exemple)."
	elif cents > most:
		why = "Prix trop élevé : %s au maximum." % Money.amount(most)
	elif qty > 9007199254740991 / maxi(1, cents):
		why = "Quantité trop grande."
	_qty.show_text(str(_draft.qty))
	_qty.note("%s en stock" % Money.grouped(int(p.stock)))
	_unit.show_text(str(_draft.unit))
	_unit.note("cours %s" % ProductSheet.cents_text(int(p.price)))
	(_total.get_meta("caption") as Label).text = "Reçu par livraison" if _draft.role == "seller" else "Payé par livraison"
	_total.text = Money.amount(qty * cents) if why.is_empty() else "–"
	_power.visible = why.is_empty() and _draft.role == "seller" and model.has("energy_cost")
	if _power.visible:
		_power.text = "Énergie par livraison · %d" % model.energy_cost.call(p.id, qty)
	_hint.text = _error if why.is_empty() else why
	_hint.visible = not _hint.text.is_empty()
	_submit.disabled = _sending or not why.is_empty()
	_submit.text = "Envoi en cours…" if _sending else ("Proposer" if _w.small else "Envoyer la proposition")


func _send() -> void:
	if _submit.disabled:
		return
	var payload := {"role": _draft.role, "product": _draft.product, "qty": _count(), "unit_cents": ProductSheet.parse_cents(str(_draft.unit)), "recurrence": _draft.times}
	if target.simulated:
		payload.merge({"partner": target.name, "simulated_id": target.id})
	else:
		payload.partner_id = target.id
	_sending = true
	_error = ""
	_update_form()
	proposal_requested.emit(payload)


func proposal_completed(accepted: bool, error: String) -> void:
	_sending = false
	_error = error
	if accepted:
		_resume = {}
	if not proposing:
		return
	if accepted:
		close_form()
	else:
		_update_form()


## Portrait d'un joueur, ou son initiale.
class Portrait extends Control:
	var _image: Texture2D
	var _letter := ""

	func _init(image: Texture2D, player: String, side: float) -> void:
		_image = image
		_letter = player.left(1).to_upper()
		custom_minimum_size = Vector2.ONE * side
		size_flags_vertical = SIZE_SHRINK_CENTER
		mouse_filter = MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var centre := size * 0.5
		var radius := minf(size.x, size.y) * 0.5
		var outline := PackedVector2Array()
		var spots := PackedVector2Array()
		for i in 48:
			var way := Vector2.from_angle(TAU * i / 48.0)
			outline.append(centre + way * (radius - 1.0))
			spots.append(Vector2(0.5, 0.5) + way * 0.5)
		if _image != null:
			draw_polygon(outline, PackedColorArray([Color.WHITE]), spots, _image)
		else:
			draw_colored_polygon(outline, Color("#0d1722"))
			var face := UiNight.font(UiNight.PLAYFAIR)
			var height := roundi(radius)
			draw_string(face, Vector2(centre.x - radius, centre.y + (face.get_ascent(height) - face.get_descent(height)) * 0.5), _letter, HORIZONTAL_ALIGNMENT_CENTER, radius * 2.0, height, UiNight.GOLD_LIGHT)
		draw_arc(centre, radius - 1.0, 0.0, TAU, 48, UiNight.GOLD, maxf(1.5, radius * 0.05), true)
