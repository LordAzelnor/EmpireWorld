class_name EuroCheckout
extends NightDialog
## Achats en euros : activation, commande, suivi du paiement, « Mes achats », limite et rétractation. Rien n'est crédité ici :
## la fenêtre montre ce que le serveur a vérifié.

const POLL_SECONDS := 3.0
const STATES := {"created": "En attente du paiement", "paid": "Livraison en cours", "credited": "Livré", "refund_requested": "Rétractation demandée",
	"refunding": "Remboursement en cours", "refunded": "Remboursé", "disputed": "En litige"}

var _store: StoreFront
var _rules: Ruleset
var _sold := {}                   # offre commandée ; vide : ouverture par « Mes achats »
var _offer := ""                  # son identifiant
var _step := ""
var _adult := false
var _consent := false
var _limit := ""                  # limite saisie, en euros
var _busy := false
var _notice := ["", UiNight.ALERT]
var _order := {}
var _seen := false                # la commande attendue a été vue dans la liste du serveur
var _rows: Variant = null         # achats du compte ; null : pas encore reçus
var _picked := {}                 # achat dont le joueur veut se rétracter
var _go: Button


func _init(store: StoreFront, rules: Ruleset, offer := {}) -> void:
	super("Mes achats", "", 540.0, _draw_step)
	_store = store
	_rules = rules
	_sold = offer
	_offer = str(offer.get("id", ""))
	_store.stopped.connect(_on_stopped)
	var enabled: bool = store.settings().get("enabled", false)
	_step = "list" if offer.is_empty() else ("order" if enabled else "activate")
	if _step == "list":
		_load_rows()


## Passe à une étape ; `text` s'affiche en bas du contenu.
func show_step(step: String, text := "", color := UiNight.ALERT) -> void:
	_step = step
	_busy = false
	_notice = [text, color]
	rebuild()


func _draw_step(_box: NightDialog) -> void:
	_go = null
	match _step:
		"activate": _draw_activate()
		"order": _draw_order()
		"wait": _draw_wait()
		"done": _draw_done()
		"limit": _draw_limit()
		"withdraw": _draw_withdraw()
		_: _draw_list()
	if not str(_notice[0]).is_empty():
		_text(str(_notice[0]), _notice[1]).name = "Notice"


# --- Étapes ------------------------------------------------------------------------------------------------------------

func _draw_activate() -> void:
	set_heading("Activer les achats", "")
	_text("Les achats en euros sont désactivés sur ton compte.")
	_check("Adult", "J’ai %d ans ou plus." % int(_store.view.adult_age), "", _adult, func(on: bool) -> void:
		_adult = on
		_go.disabled = not on or _busy)
	_draw_limit_field("Limite par mois, facultative")
	add_action("Annuler", "neutral", dismissed.emit)
	_go = _main_action("Activer", _activate, not _adult)


func _draw_order() -> void:
	var known := _store.known(_offer)
	var settings := _store.settings()
	set_heading(str(_sold.name), "")
	_text(str(known.content), UiNight.TEXT).name = "Content"
	for reward: Dictionary in _sold.rewards:
		if reward.type == "recruit":
			PremiumShop.show_odds(self, EmployeeRules.premium_weights(_rules, reward.get("allowed")))
	var facts := NightKit.Facts.new(k)
	facts.name = "Facts"
	body.add_child(facts)
	facts.add("Prix", _store.price(_offer))
	if int(settings.spent_cents) > 0 or settings.cap_cents != null:
		facts.add("Dépensé ce mois-ci", StoreFront.euros(int(settings.spent_cents)), UiNight.TEXT, null, "sur " + StoreFront.euros(int(settings.cap_cents)) if settings.cap_cents != null else "")
	if known.once:
		_text("Un seul achat par compte.")
	_check("Consent", "Je demande la livraison immédiate.", "Je garde 14 jours pour me rétracter, mais les jetons utilisés ne seront pas remboursés.", _consent, func(on: bool) -> void:
		_consent = on
		_go.disabled = not on or _busy)
	_text(_store.channel.NOTE + " Un e-mail confirme la commande.")
	_terms_link()
	add_action("Annuler", "neutral", dismissed.emit)
	_go = _main_action("Commander et payer " + _store.price(_offer), _pay, not _consent)
	_go.name = "Pay"


func _draw_wait() -> void:
	set_heading(str(_sold.name), "")
	_text(_store.channel.WAIT, UiNight.TEXT)
	_text("Tu peux fermer cette fenêtre : l’achat est livré dès que le paiement est vérifié.")
	add_action("Fermer", "neutral", dismissed.emit)
	if _order.has("url"):
		_main_action("Ouvrir la page de paiement", func() -> void: OS.shell_open(str(_order.url)))


func _draw_done() -> void:
	set_heading("Achat livré", "")
	_text(str(_store.known(_offer).get("content", str(_sold.name))) + ". Merci !", UiNight.MAKE)
	_main_action("Fermer", dismissed.emit)


func _draw_limit() -> void:
	set_heading("Limite par mois", "")
	_draw_limit_field("Limite par mois")
	add_action("Annuler", "neutral", show_step.bind("list"))
	_go = _main_action("Enregistrer", _save_limit)


func _draw_limit_field(caption: String) -> void:
	_text(caption, UiNight.TEXT)
	var field := NightKit.field(k, _limit, "Aucune limite", LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL)
	field.name = "Limit"
	field.max_length = 9
	field.accessibility_name = caption + ", en euros"
	field.text_changed.connect(func(text: String) -> void: _limit = text)
	body.add_child(field)
	_text("En euros. La baisser prend effet tout de suite, l’augmenter au mois suivant.")


func _draw_list() -> void:
	set_heading("Mes achats", "")
	var settings := _store.settings()
	if not settings.is_empty() and (_store.is_open() or settings.enabled):
		var facts := NightKit.Facts.new(k)
		facts.name = "Settings"
		body.add_child(facts)
		var toggle := NightKit.Toggle.new(k, "Achats en euros", _switch)
		toggle.name = "Enabled"
		toggle.show_state(settings.enabled)
		facts.add_control("Achats en euros", toggle)
		if settings.enabled:
			var cap := "Aucune" if settings.cap_cents == null else StoreFront.euros(int(settings.cap_cents))
			facts.add_control("Limite par mois : " + cap, NightKit.link(k, "Modifier", _edit_limit))
			if settings.next_cap_from != null:
				var next := "aucune limite" if settings.next_cap_cents == null else StoreFront.euros(int(settings.next_cap_cents))
				facts.add("À partir du " + _day(str(settings.next_cap_from)), next)
			facts.add("Dépensé ce mois-ci", StoreFront.euros(int(settings.spent_cents)))
	if _rows == null:
		_text("Chargement…")
	elif _rows.is_empty():
		_text("Aucun achat sur ce compte.")
	else:
		var rows := NightKit.Rows.new(k)
		rows.name = "Purchases"
		body.add_child(rows)
		for bought: Dictionary in _rows:
			rows.add_child(_purchase_row(bought))
	_terms_link()
	add_action("Fermer", "neutral", dismissed.emit)


func _purchase_row(bought: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(10.0 * k))
	row.custom_minimum_size.y = NightKit.px(64.0, 50.0) * k
	var words := NightKit.column()
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.size_flags_horizontal = SIZE_EXPAND_FILL
	words.add_child(NightKit.line("%s · %s" % [bought.name, StoreFront.euros(int(bought.price_cents))], NightKit.px(16.0, 14.0) * k, UiNight.TEXT, UiNight.SEMI))
	var state := str(STATES.get(bought.state, bought.state))
	if bought.blocked != null and bought.state == "paid":
		state = "En attente : ton équipe est complète" if bought.blocked == "employee_cap_reached" else "En attente"
	elif bought.state == "credited" and int(bought.tokens) > 0:
		state = "%s · %s non utilisés" % [state, ActivityFeed.unit(int(bought.tokens_left), "jeton", "jetons")] if int(bought.tokens_left) != 1 else state + " · 1 jeton non utilisé"
	if bought.refund_cents != null:
		state += " · " + StoreFront.euros(int(bought.refund_cents))
	words.add_child(NightKit.line("%s · %s" % [_day(str(bought.at)), state], NightKit.px(14.0, 12.0) * k, UiNight.SOFT))
	row.add_child(words)
	if bought.withdraw in ["auto", "request"]:
		var back := NightKit.link(k, "Me rétracter", func() -> void:
			_picked = bought
			show_step("withdraw"))
		back.name = "Withdraw"
		back.size_flags_vertical = SIZE_SHRINK_CENTER
		row.add_child(back)
	return row


func _draw_withdraw() -> void:
	set_heading("Me rétracter", "")
	_text("%s, acheté le %s." % [_picked.name, _day(str(_picked.at))], UiNight.TEXT)
	if _picked.withdraw == "auto":
		var facts := NightKit.Facts.new(k)
		body.add_child(facts)
		facts.add("Tu es remboursé de", StoreFront.euros(int(_picked.withdraw_cents)))
		if int(_picked.tokens_left) > 0:
			facts.add("Jetons repris", Money.grouped(int(_picked.tokens_left)), UiNight.TEXT, NightKit.TOKEN)
	else:
		_text("Ta demande est transmise à l’éditeur, qui te répond par e-mail avec le montant remboursé.")
	add_action("Annuler", "neutral", show_step.bind("list"))
	_go = _main_action("Confirmer la rétractation", _withdraw)


# --- Actions -----------------------------------------------------------------------------------------------------------

func _activate() -> void:
	var cap := _parsed_limit()
	if cap.has("error"):
		return show_step(_step, cap.error)
	_lock()
	var answer := await _store.configure({"enabled": true, "adult": _adult, "cap_cents": cap.cents})
	if not is_inside_tree():
		return
	if answer.has("error"):
		show_step("activate", answer.error)
	else:
		show_step("list" if _offer.is_empty() else "order")


func _pay() -> void:
	_lock()
	var made := await _store.order(_offer)
	if not is_inside_tree():
		return
	if made.has("error"):
		if made.get("code") in ["offer_changed", "terms_changed", "already_bought", "sales_closed"]:
			_consent = false
			await _store.refresh()
			if not is_inside_tree():
				return
			if _store.price(_offer).is_empty() or _store.sold_out(_offer):
				return show_step("list", made.error)
		return show_step("order", made.error)
	_order = made
	_seen = false
	show_step("wait")
	_follow()


## Attend que le serveur ait vérifié puis livré cette commande.
func _follow() -> void:
	var id := str(_order.id)
	while is_inside_tree() and _step == "wait" and str(_order.get("id", "")) == id:
		await get_tree().create_timer(POLL_SECONDS, true, false, true).timeout
		if not is_inside_tree() or _step != "wait":
			return
		var answer := await _store.request("purchases")
		if not is_inside_tree() or _step != "wait" or answer.has("error"):
			continue
		var mine: Array = answer.purchases.filter(func(p: Dictionary) -> bool: return str(p.id) == id)
		if mine.is_empty():
			if _seen:
				show_step("order", "Paiement non terminé. Rien n’a été débité.")
			continue
		_seen = true
		if mine[0].state == "credited":
			_store.refresh()
			show_step("done")
		elif mine[0].state != "created" and (mine[0].state != "paid" or mine[0].blocked != null):
			_rows = answer.purchases
			show_step("list")


func _on_stopped(message: String) -> void:
	if _step == "wait":
		show_step("order", message, UiNight.SELL)


func _switch(on: bool) -> void:
	if _busy:
		return
	if on and not bool(_store.settings().adult):
		_limit = ""
		return show_step("activate")
	_lock()
	var answer := await _store.configure({"enabled": on})
	if is_inside_tree():
		show_step("list", str(answer.get("error", "")))


func _edit_limit() -> void:
	var cap: Variant = _store.settings().cap_cents
	_limit = "" if cap == null else Money.amount(int(cap), true).replace(Money.NBSP, "")
	show_step("limit")


func _save_limit() -> void:
	var cap := _parsed_limit()
	if cap.has("error"):
		return show_step("limit", cap.error)
	_lock()
	var answer := await _store.configure({"enabled": true, "cap_cents": cap.cents})
	if is_inside_tree():
		show_step("limit" if answer.has("error") else "list", str(answer.get("error", "")))


func _withdraw() -> void:
	_lock()
	var answer := await _store.request("withdraw", {"id": _picked.id})
	if not is_inside_tree():
		return
	if answer.has("error"):
		return show_step("withdraw", answer.error)
	await _load_rows()
	_store.refresh()
	if is_inside_tree():
		show_step("list", "Rétractation enregistrée. Un e-mail te le confirme.", UiNight.MAKE)


func _load_rows() -> void:
	var answer := await _store.request("purchases")
	_rows = answer.get("purchases", [])
	if is_inside_tree() and _step == "list":
		show_step("list", str(answer.get("error", "")))


## { cents } (null : aucune limite) ou { error }.
func _parsed_limit() -> Dictionary:
	var text := _limit.strip_edges().replace(" ", "").replace(Money.NBSP, "").replace("€", "").replace(",", ".")
	if text.is_empty():
		return {"cents": null}
	if not text.is_valid_float() or text.to_float() < 1.0 or text.to_float() > 10000.0:
		return {"error": "Choisis une limite entre 1 € et 10 000 €, ou laisse vide."}
	return {"cents": roundi(text.to_float() * 100.0)}


# --- Éléments ----------------------------------------------------------------------------------------------------------

func _lock() -> void:
	_busy = true
	if is_instance_valid(_go):
		_go.disabled = true


static func _day(iso: String) -> String:
	var parts := iso.left(10).split("-")
	return "%s/%s/%s" % [parts[2], parts[1], parts[0]] if parts.size() == 3 else iso


func _text(text: String, color := UiNight.SOFT) -> Label:
	var label := NightKit.paragraph(text, NightKit.px(15.0, 13.0) * k, color)
	body.add_child(label)
	return label


func _main_action(text: String, action: Callable, closed := false) -> Button:
	var made := add_action(text, "gold", action)
	made.size_flags_stretch_ratio = 1.8
	made.disabled = closed or _busy
	return made


func _terms_link() -> void:
	var made := NightKit.link(k, "Conditions générales de vente", _store.open_terms)
	made.name = "Legal"
	made.size_flags_horizontal = SIZE_SHRINK_BEGIN
	body.add_child(made)


func _check(id: String, text: String, detail: String, on: bool, action: Callable) -> void:
	var made := Check.new(k, text, detail, on, action)
	made.name = id
	body.add_child(made)


## Case à cocher avec son texte : toute la ligne répond, au doigt comme au clavier.
class Check extends PanelContainer:
	var box := Button.new()
	var _k := 1.0

	func _init(k: float, text: String, detail: String, on: bool, action: Callable) -> void:
		_k = k
		add_theme_stylebox_override("panel", UiNight.box(UiNight.TONE, 10.0 * k))
		box.toggle_mode = true
		box.button_pressed = on
		box.accessibility_name = text
		box.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			box.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		box.add_theme_stylebox_override("focus", UiNight.focus(k, 10.0 * k))
		box.toggled.connect(func(value: bool) -> void:
			box.queue_redraw()
			action.call(value))
		box.draw.connect(_draw_box)
		add_child(box)
		var pad := MarginContainer.new()
		pad.mouse_filter = MOUSE_FILTER_IGNORE
		for side: Array in [["margin_left", 46.0], ["margin_right", 12.0], ["margin_top", 11.0], ["margin_bottom", 11.0]]:
			pad.add_theme_constant_override(side[0], roundi(float(side[1]) * k))
		add_child(pad)
		var words := NightKit.column()
		words.mouse_filter = MOUSE_FILTER_IGNORE
		words.alignment = BoxContainer.ALIGNMENT_CENTER
		pad.add_child(words)
		words.add_child(NightKit.paragraph(text, NightKit.px(15.0, 14.0) * k, UiNight.TEXT, UiNight.MEDIUM))
		if not detail.is_empty():
			words.add_child(NightKit.paragraph(detail, NightKit.px(13.0, 12.0) * k))
		for label: Label in words.get_children():
			label.mouse_filter = MOUSE_FILTER_IGNORE

	func _draw_box() -> void:
		var side := 22.0 * _k
		var spot := Rect2(Vector2(12.0 * _k, (box.size.y - side) * 0.5), Vector2.ONE * side)
		var face := UiNight.box(UiNight.GOLD if box.button_pressed else UiNight.FIELD, 5.0 * _k)
		face.border_color = UiNight.GOLD
		face.set_border_width_all(maxi(1, roundi(1.5 * _k)))
		box.draw_style_box(face, spot)
		if box.button_pressed:
			var at := func(x: float, y: float) -> Vector2: return spot.position + Vector2(x, y) * side
			box.draw_polyline(PackedVector2Array([at.call(0.24, 0.52), at.call(0.43, 0.70), at.call(0.77, 0.30)]), UiNight.INK, 2.6 * _k, true)
