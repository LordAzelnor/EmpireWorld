class_name PremiumShop
extends InfoPanel
## Boutique. Le catalogue décrit les offres ; l'autorité confirme chaque achat avant de modifier le portefeuille.

signal purchase_requested(quote: Dictionary)
signal skin_picked(payload: Dictionary)

const TABS := ["Packs", "Employés", "Ducats", "Skins", "Jetons"]
const PACKS := preload("res://empire/atlas/boutique/pack_employes.png")
const PACK_COLUMNS := {"releve": 0, "specialistes": 1, "elite": 2}
const PACK_TINTS := [Color("#26bfaa"), Color("#459dfc"), Color("#b952e5")]
const ORIGINAL := {"id": "skin_original", "name": "Original", "tab": "Skins", "currency": "", "skin": "", "rewards": []}
const CARD := [[0.0, Color("#14283a")], [1.0, Color("#0c1a27")]]

var window := NightWindow.new()
var _rules: Ruleset
var _catalog: Array
var _purchases := {}
var _tab := "Packs"
var _quantity := 1
var _cash := 0
var _tokens := 0
var _free_posts := 0
var _skins := []                   # skins achetés
var wardrobe := preload("res://empire/ui/parcel_wardrobe.gd").new()
var _pending := ""                 # offre dont l'achat attend le serveur
var _cards: HBoxContainer
var _mixed := false                # une offre en jetons est à l'écran : son équivalent en euros réserve une ligne sous chaque bouton
var _selector: NightKit.Segments
var _buttons := {}                 # offre → bouton de prix
var _selected: Dictionary = {}
var _quote: Dictionary
var _confirm: Button
var _notice: Label
var _store: StoreFront              # vente en euros ; null hors ligne
var _outcome := {"text": "", "done": false, "over": false}   # réponse à montrer dans le devis ; `over` : il ne reste qu'à fermer


func _init(rules: Ruleset) -> void:
	super("Boutique", false)
	_rules = rules
	_catalog = rules.premium_offers
	add_child(window)
	window.closed.connect(close_top)
	wardrobe.changed.connect(_build)
	wardrobe.review.connect(_review)
	wardrobe.requested.connect(skin_picked.emit)
	wardrobe.confirm_all.connect(_confirm_all)
	wardrobe.back.connect(close_top)
	window.tab_picked.connect(_show_tab)
	window.refit.connect(_build)
	window.split(false)
	window.set_scrolling(false)
	_build()


func title_text() -> String:
	return "Boutique"


func use_store(store: StoreFront) -> void:
	_store = store
	if _store != null:
		_store.changed.connect(_build)
		_build()


func _show_tab(caption: String) -> void:
	_tab = caption
	_build()


func _build() -> void:
	if wardrobe.active:
		_buttons.clear()
		wardrobe.draw(window, _skin_options(), _skins)
		return
	window.split(false)
	var k := window.k
	window.setup("Boutique", "", TABS.map(func(caption: String) -> Array: return [caption, caption]), _tab)
	window.clear()
	_buttons.clear()
	_selector = null
	if _tab == "Employés":
		_selector = NightKit.Segments.new(k, [[1, "1 employé"], [2, "2 employés"], [3, "3 employés"]], func(count: int) -> void:
			_quantity = count
			_build())
		_selector.show_value(_quantity)
		_selector.size_flags_horizontal = SIZE_SHRINK_CENTER
		window.left.add_child(_selector)
		window.left.add_child(NightKit.gap(NightKit.px(14.0, 6.0) * k))
	var offers := _catalog.filter(func(offer: Dictionary) -> bool:
		var here: bool = offer.tab == _tab or (_tab == "Packs" and offer.get("featured", false))
		return here and (_tab != "Employés" or int(offer.get("quantity", _quantity)) == _quantity))
	if _tab == "Skins":
		offers = _wardrobe(offers)
	_scroll = ScrollContainer.new()
	_scroll.name = "Catalogue"
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_scroll.visible = not offers.is_empty()
	UiTheme.touch_scroll(_scroll)
	NightKit.dress_scroll(_scroll, k)
	window.left.add_child(_scroll)
	_cards = HBoxContainer.new()
	_cards.size_flags_vertical = SIZE_EXPAND_FILL
	_cards.size_flags_horizontal = SIZE_EXPAND_FILL
	_cards.add_theme_constant_override("separation", roundi(NightKit.px(20.0, 12.0) * k))
	_scroll.add_child(_cards)
	_scroll.resized.connect(_fit_cards)
	_mixed = offers.any(func(offer: Dictionary) -> bool: return offer.currency == "tokens" and not _usable(offer))
	for i in offers.size():
		_add_offer(offers[i], i, offers.size())
	if offers.is_empty():
		window.left.add_child(NightKit.empty(k, "market", "Bientôt disponible", "Rien à acheter ici pour le moment.",
			UiNight.button("Voir les packs", "gold", k, _show_tab.bind("Packs"))))
	elif _store != null and not _store.view.is_empty():
		var links := HBoxContainer.new()
		links.name = "StoreLinks"
		links.alignment = BoxContainer.ALIGNMENT_CENTER
		links.add_child(NightKit.link(k, "Mes achats", _open_euros.bind({})))
		links.add_child(NightKit.link(k, "Conditions de vente", _store.open_terms))
		window.left.add_child(links)
	_fit_cards()
	_refresh_actions()


## Onglet Skins : l'original, les offres, puis les skins achetés qui ne sont plus en vente : ils restent utilisables.
func _wardrobe(offers: Array) -> Array:
	var shown := offers.map(_skin_of)
	var kept := []
	for entry: Dictionary in _rules.skins.get("skins", []):
		if entry.id in _skins and entry.id not in shown:
			kept.append({"id": "skin_" + entry.id, "name": entry.name, "tab": "Skins", "currency": "", "skin": entry.id, "rewards": []})
	return [ORIGINAL] + offers + kept


## Skin que donne une offre, null si elle n'en donne pas. "" : l'original.
static func _skin_of(offer: Dictionary) -> Variant:
	if offer.has("skin"):
		return offer.skin
	for reward: Dictionary in offer.rewards:
		if reward.type == "skin":
			return str(reward.skin)
	return null


func _usable(offer: Dictionary) -> bool:
	var skin: Variant = _skin_of(offer)
	return skin != null and (skin == "" or skin in _skins)


func update_skins(owned: Array, land: Dictionary, holdings: String) -> void:
	var changed := wardrobe.update(land, holdings)
	if owned == _skins and not changed:
		return
	_skins = owned.duplicate()
	if _tab == "Skins" or wardrobe.active:
		_build()


func preview_skin(id: String, parcel_id := -1, direct := false) -> void:
	if wardrobe.plots.is_empty():
		return
	wardrobe.enter(parcel_id if parcel_id >= 0 else wardrobe.pid, id, direct)


func close_top() -> void:
	if cancel_confirmation():
		return
	if wardrobe.active and not wardrobe.direct:
		wardrobe.active = false
		_build()
		return
	closed.emit()


func _skin_options() -> Array:
	var result := []
	var seen := {}
	for offer: Dictionary in _wardrobe(_catalog.filter(func(o): return o.tab == "Skins")):
		var id: Variant = _skin_of(offer)
		if id == null or seen.has(id):
			continue
		seen[id] = true
		result.append({"id":id, "name":offer.name, "offer":offer, "blocked":_at_limit(offer) or not _pending.is_empty(),
			"price":"" if _usable(offer) else _price(offer)})
	return result


func _confirm_all() -> void:
	if is_instance_valid(dialog) or wardrobe.pending:
		return
	var count := wardrobe.plots.size()
	var chosen := wardrobe.skin
	var scope := wardrobe.scope
	var label := "Original" if chosen == "" else str(_rules.skin(chosen).name)
	dialog = NightDialog.new("Appliquer à mes %d parcelles ?" % count, label, 490.0, func(box: NightDialog) -> void:
		box.body.add_child(NightKit.paragraph(
			"Les %d apparences actuelles seront remplacées. Les parcelles achetées ensuite commenceront en Original. Cette action est gratuite." % count, NightKit.px(16, 13) * box.k))
		box.add_action("Annuler", "neutral", cancel_confirmation).name = "CancelAll"
		box.add_action("Confirmer", "gold", func() -> void:
			cancel_confirmation()
			if wardrobe.scope != scope or wardrobe.skin != chosen:
				wardrobe.result("Tes parcelles ont changé. Vérifie le nouveau périmètre et confirme à nouveau.")
				return
			wardrobe._send({"skin":chosen,"scope":"all","holdings":scope})).name = "ConfirmAll")
	dialog.dismissed.connect(cancel_confirmation)
	add_child(dialog)
	dialog.find_child("CancelAll", true, false).grab_focus()


## Trois ou quatre cartes de même largeur ; au-delà, le catalogue défile.
func _fit_cards() -> void:
	if _scroll.size.x < 2.0:
		return
	var gap := _cards.get_theme_constant("separation")
	var columns := clampi(_cards.get_child_count(), 3, 4)
	for card: Control in _cards.get_children():
		card.custom_minimum_size.x = floorf((_scroll.size.x - gap * (columns - 1)) / columns)


# --- Cartes ------------------------------------------------------------------------------------------------------------

func _add_offer(offer: Dictionary, index: int, count: int) -> void:
	var k := window.k
	var card := PanelContainer.new()
	card.name = str(offer.id)
	card.size_flags_vertical = SIZE_EXPAND_FILL
	var face := UiNight.frame(k, true, 6.0 * k, 6.0 * k, NightKit.px(24.0, 14.0) * k)
	face.stops = CARD
	card.add_theme_stylebox_override("panel", face)
	_cards.add_child(card)
	var content := NightKit.column()
	card.add_child(content)
	var art := _offer_art(offer, index, count)
	art.name = "Art"
	art.size_flags_vertical = SIZE_EXPAND_FILL
	art.custom_minimum_size.y = 48.0 * k
	content.add_child(art)
	var look: Variant = _skin_of(offer)
	if look != null and not wardrobe.plots.is_empty():
		var inspect := Button.new()
		inspect.name = "Preview"
		inspect.flat = true
		inspect.text = "Aperçu"
		inspect.accessibility_name = "Aperçu · " + offer.name
		inspect.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		inspect.add_theme_font_override("font", UiNight.MEDIUM)
		inspect.add_theme_font_size_override("font_size", roundi(NightKit.px(16, 13) * k))
		inspect.add_theme_color_override("font_color", Color.WHITE)
		inspect.add_theme_color_override("font_outline_color", Color("#102336"))
		inspect.add_theme_constant_override("outline_size", roundi(5 * k))
		inspect.add_theme_stylebox_override("focus", UiNight.focus(k, 12.0*k))
		inspect.pressed.connect(preview_skin.bind(str(look)))
		art.add_child(inspect)
		inspect.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var pad := MarginContainer.new()
	for side: String in ["margin_left", "margin_right"]:
		pad.add_theme_constant_override(side, roundi(NightKit.px(18.0, 9.0) * k))
	content.add_child(pad)
	var words := NightKit.column()
	pad.add_child(words)
	words.add_child(NightKit.gap(NightKit.px(8.0, 2.0) * k))
	var heading := NightKit.paragraph(str(offer.name), NightKit.px(24.0, 18.0) * k, UiNight.TEXT, UiNight.PLAYFAIR)
	var details := NightKit.paragraph(_pitch(offer), NightKit.px(15.0, 12.0) * k)
	details.name = "Rewards"
	for text: Label in [heading, details]:
		text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		words.add_child(text)
	details.custom_minimum_size.y = NightKit.px(46.0, 0.0) * k
	words.add_child(NightKit.gap(NightKit.px(14.0, 6.0) * k))
	var mine := _usable(offer)
	var sold: bool = offer.currency == "tokens" and not mine
	var open := sold or (_store != null and not _store.price(offer.id).is_empty() and not _store.sold_out(offer.id))
	var buy: Button
	if mine:
		var skin: String = _skin_of(offer)
		var worn := not wardrobe.plots.is_empty() and wardrobe.plots.values().all(func(p): return p.skin == skin)
		buy = UiNight.button("Équipé" if worn else ("Possédé" if wardrobe.plots.is_empty() else "Utiliser"), "neutral" if worn else "gold", k, preview_skin.bind(skin))
		buy.disabled = wardrobe.plots.is_empty()
	else:
		buy = UiNight.button(_price(offer), "gold" if open else "neutral", k, _review.bind(offer) if sold else _open_euros.bind(offer))
	buy.name = "Price"
	buy.clip_text = true
	buy.accessibility_name = "%s, %s" % [offer.name, buy.text]
	if sold:
		if look != null and window.small:
			buy.add_theme_font_size_override("font_size", roundi(13 * k))
			for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
				var box := buy.get_theme_stylebox(state).duplicate() as StyleBox
				box.content_margin_left = 6.0 * k
				box.content_margin_right = 6.0 * k
				buy.add_theme_stylebox_override(state, box)
		NightKit.with_picture(buy, NightKit.TOKEN, NightKit.px(22.0, 18.0 if look != null else 20.0) * k, k)
	elif not open and not mine:   # « Bientôt disponible » tient aussi dans quatre cartes
		buy.add_theme_font_size_override("font_size", roundi(NightKit.px(15.0, 13.0) * k))
	words.add_child(buy)
	if _mixed:
		var value := UiNight.label(StoreFront.euro_value(_rules, int(offer.price)) if sold else "", NightKit.px(13.0, 12.0) * k, UiNight.SOFT)
		value.name = "Euros"
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		words.add_child(value)
	_buttons[offer.id] = buy


func _offer_art(offer: Dictionary, index: int, count: int) -> Control:
	if _skin_of(offer) != null:
		return Cover.new(load("res://empire/atlas/boutique/skin_%s.webp" % (_skin_of(offer) if _skin_of(offer) != "" else "original")), window.k, Rect2(0, 0, 1, 1), 0.5)
	if offer.has("portrait") or (offer.has("quantity") and not offer.has("illustration")):
		var column := int(PACK_COLUMNS.get(str(offer.id).rsplit("_", true, 1)[0], 0))
		var many := clampi(int(offer.get("quantity", 1)), 1, 3)
		var deck: Control = Deck.new(column, many) if many > 1 else Cover.new(PACKS, window.k, Rect2(0.0103 + 0.3322 * column, 0.0, 0.2941, 1.0), 0.46)
		deck.accessibility_description = "%s, %s" % [offer.name, _pitch(offer)]
		return deck
	var picture: Texture2D = load(offer.illustration) if not str(offer.get("illustration", "")).is_empty() else (NightKit.DUCAT if offer.tab == "Ducats" else NightKit.TOKEN)
	if picture in [NightKit.DUCAT, NightKit.TOKEN]:   # plus la somme est grande, plus la pièce l'est
		return Coin.new(picture, lerpf(0.34, 0.58, float(index) / maxf(count - 1, 1.0)))
	return Cover.new(picture, window.k, Rect2(0, 0, 1, 1), 0.10)


## Ce que contient l'offre, sur une ligne. Quand le nom le dit déjà, le cours d'un jeton le complète.
func _pitch(offer: Dictionary) -> String:
	if _skin_of(offer) != null:
		return "Le décor de départ" if _skin_of(offer) == "" else "Tous les biomes · réutilisable"
	var parts := PackedStringArray()
	for reward: Dictionary in offer.rewards:
		var count := int(reward.qty)
		var unit := str(reward.get("label", ""))
		if reward.type == "recruit":
			var ranks: Array = reward.allowed if reward.get("allowed") is Array else []
			unit = "employé%s, rang %s%s" % ["s" if count > 1 else "", "—" if ranks.is_empty() else ranks.front(), "" if ranks.size() == 1 else " minimum"]
		elif reward.type == "tokens":
			unit = ("jeton" if count == 1 else "jetons") + (" d’Empire" if offer.rewards.size() == 1 else "")
		elif reward.type == "ducats":
			unit = "ducat" if count == 1 else "ducats"
			if offer.rewards.size() == 1 and offer.currency == "tokens" and int(offer.price) > 0 and _bare(offer.name) == _bare(Money.grouped(count) + unit):
				return "%s ducats par jeton" % str(snappedf(float(count) / int(offer.price), 0.1)).replace(".0", "").replace(".", ",")
		parts.append("%s %s" % [Money.grouped(count), unit])
	return ", ".join(parts.slice(0, -1)) + (" et " if parts.size() > 1 else "") + parts[-1] if not parts.is_empty() else ""


static func _bare(text: String) -> String:
	return text.to_lower().replace(" ", "").replace(Money.NBSP, "").replace("\u202f", "")


func _price(offer: Dictionary) -> String:
	if offer.currency == "eur_cents":
		if _store != null and _store.sold_out(offer.id):
			return "Déjà acheté"
		var price := _store.price(offer.id) if _store != null else ""
		return price if not price.is_empty() else "Bientôt disponible"
	return Money.grouped(int(offer.price)) + (" jeton" if int(offer.price) == 1 else " jetons")


func refresh_catalog(purchases: Dictionary) -> void:
	_purchases = purchases
	if _catalog == _rules.premium_offers:
		return
	_catalog = _rules.premium_offers
	if not _selected.is_empty() and not _outcome.over and not _catalog.has(_selected):
		cancel_confirmation()
	_build()


func _at_limit(offer: Dictionary) -> bool:
	return int(offer.get("limit", 0)) > 0 and int(_purchases.get(offer.id, 0)) >= int(offer.limit)


func update_wallet(cash: int, tokens: int, free_posts: int, pending: String) -> void:
	_cash = cash
	_tokens = tokens
	_free_posts = maxi(0, free_posts)
	_pending = pending
	window.set_wallet(_purse(cash / 100), _purse(tokens))
	_refresh_actions()


## Solde de l'en-tête, sur téléphone ; abrégé quand il ne tiendrait plus à côté des onglets.
static func _purse(value: int) -> String:
	return Money.grouped(value) if value < 10_000_000 else UiNight.short_number(value)


func _refresh_actions() -> void:
	for offer: Dictionary in _catalog:
		if not _buttons.has(offer.id) or _usable(offer):
			continue
		var button: Button = _buttons[offer.id]
		button.text = _price(offer)
		button.disabled = true
		if offer.currency != "tokens":
			button.disabled = _store == null or _store.price(offer.id).is_empty() or _store.sold_out(offer.id) or not _pending.is_empty()
			continue
		if _pending == offer.id:
			button.text = "Achat en cours…"
		elif _at_limit(offer):
			button.text = "Limite atteinte"
		else:
			button.disabled = not _pending.is_empty()
		button.get_node("Picture").visible = button.text == _price(offer)
	_refresh_review()


# --- Devis -------------------------------------------------------------------------------------------------------------

func _review(offer: Dictionary) -> void:
	if is_instance_valid(dialog) or not _pending.is_empty() or offer.currency != "tokens":
		return
	_selected = offer
	_answer("")
	_update_quote()
	dialog = NightDialog.new(str(offer.name), _pitch(offer), 480.0, _fill_review)
	add_child(dialog)
	dialog.dismissed.connect(cancel_confirmation)
	(dialog.find_child("CancelPurchase", true, false) as Button).grab_focus()


## Commande en euros d'une offre, ou « Mes achats » quand `offer` est vide.
func _open_euros(offer: Dictionary) -> void:
	if is_instance_valid(dialog) or not _pending.is_empty() or _store == null:
		return
	_selected = offer
	dialog = EuroCheckout.new(_store, _rules, offer)
	add_child(dialog)
	dialog.dismissed.connect(cancel_confirmation)


func _update_quote() -> void:
	var gain := 0
	var gained_tokens := 0
	var weights := {}
	for reward: Dictionary in _selected.rewards:
		if reward.type == "ducats":
			gain += int(reward.qty) * Money.CENTS_PER_UNIT
		elif reward.type == "tokens":
			gained_tokens += int(reward.qty)
		elif reward.type == "recruit":
			weights = EmployeeRules.premium_weights(_rules, reward.get("allowed"))
	_quote = {"offer_id": _selected.id, "price": int(_selected.price), "weights": weights, "rewards": _selected.rewards,
		"after_tokens": _tokens + gained_tokens - int(_selected.price), "after_cash": _cash + gain}


## Chances de chaque rang, telles que le tirage les applique : à montrer avant tout achat d'une recrue au hasard.
static func show_odds(box: NightDialog, weights: Dictionary) -> void:
	if weights.is_empty():
		return
	var k := box.k
	var total := 0
	for w: int in weights.values():
		total += w
	box.body.add_child(NightKit.heading(k, "Chances par recrue", "", false))
	var odds := HBoxContainer.new()
	odds.name = "Odds"
	odds.add_theme_constant_override("separation", roundi(NightKit.px(10.0, 8.0) * k))
	box.body.add_child(odds)
	for grade: String in weights:
		var cell := PanelContainer.new()
		cell.size_flags_horizontal = SIZE_EXPAND_FILL
		cell.add_theme_stylebox_override("panel", UiNight.box(UiNight.TONE, 10.0 * k, 4.0 * k, NightKit.px(9.0, 5.0) * k))
		odds.add_child(cell)
		var words := NightKit.column()
		cell.add_child(words)
		for text: Label in [UiNight.label("Rang " + grade, NightKit.px(14.0, 12.0) * k, UiNight.SOFT),
				UiNight.label(("%.2f %%" % (100.0 * int(weights[grade]) / total)).replace(".", ","), NightKit.px(16.0, 14.0) * k, UiNight.TEXT, UiNight.SEMI)]:
			text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			words.add_child(text)


func _fill_review(box: NightDialog) -> void:
	if _selected.is_empty():   # devis en train de se fermer
		return
	var k := box.k
	var weights: Dictionary = _quote.weights
	show_odds(box, weights)
	var facts := NightKit.Facts.new(k)
	facts.name = "Facts"
	box.body.add_child(facts)
	facts.add("Prix", _price(_selected), UiNight.TEXT, NightKit.TOKEN, StoreFront.euro_value(_rules, int(_selected.price)))
	if int(_selected.get("discount", 0)) > 0:
		facts.add("Remise", "−%d %%" % int(_selected.discount), UiNight.MAKE)
	if int(_selected.get("limit", 0)) > 0:
		facts.add("Déjà achetés", str(int(_purchases.get(_selected.id, 0))), UiNight.TEXT, null, "sur %d" % int(_selected.limit))
	if _quote.after_tokens >= 0:
		facts.add("Jetons après achat", Money.grouped(_quote.after_tokens), UiNight.TEXT, NightKit.TOKEN)
		if _quote.after_cash != _cash:
			facts.add("Ducats après achat", Money.amount(_quote.after_cash), UiNight.TEXT, NightKit.DUCAT)
	if _skin_of(_selected) != null:
		box.body.add_child(NightKit.paragraph("Un décor, sans aucun bonus. Tu le gardes, et tu peux revenir à l’original quand tu veux. Les visiteurs le voient aussi.", NightKit.px(14.0, 12.0) * k))
	_notice = NightKit.paragraph("", NightKit.px(15.0, 13.0) * k, UiNight.ALERT)
	_notice.name = "Notice"
	box.body.add_child(_notice)
	box.add_action("Annuler", "neutral", cancel_confirmation).name = "CancelPurchase"
	_confirm = box.add_action("Acheter", "gold", _confirm_purchase)
	_confirm.name = "ConfirmPurchase"
	_refresh_review()


## Pourquoi l'achat est possible, attend ou est refusé.
func _refresh_review() -> void:
	if not is_instance_valid(_confirm) or _selected.is_empty():
		return
	var enough := _tokens >= int(_selected.price)
	var full := int(_selected.get("quantity", 0)) > _free_posts
	var nobody: bool = _selected.has("quantity") and _quote.weights.is_empty()
	var over: bool = _outcome.over
	var ready: bool = over and _outcome.done and _usable(_selected) and not wardrobe.plots.is_empty()
	_confirm.text = "Utiliser" if ready else "Acheter"
	_confirm.disabled = not ready and (over or _at_limit(_selected) or not enough or full or nobody or not _pending.is_empty())
	_confirm.visible = not over or ready
	(dialog.foot.get_node("CancelPurchase") as Button).text = "Fermer" if over else "Annuler"
	var text := str(_outcome.text)
	if over:
		pass
	elif _pending != "":
		text = "Achat en cours…"
	elif text.is_empty() and _at_limit(_selected):
		text = "Limite d’achat atteinte."
	elif text.is_empty() and full:
		text = "Il te reste %s dans l’effectif." % ActivityFeed.unit(_free_posts, "place", "places") if _free_posts > 0 else "Ton effectif est complet."
	elif text.is_empty() and nobody:
		text = "Recrutement indisponible."
	elif text.is_empty() and not enough:
		text = "Solde de jetons insuffisant."
	_say(text, UiNight.MAKE if _outcome.done else (UiNight.SOFT if _pending != "" and not over else UiNight.ALERT))


func _answer(text: String, done := false, over := false) -> void:
	_outcome = {"text": text, "done": done, "over": over}


func _say(text: String, color: Color) -> void:
	_notice.text = text
	_notice.visible = not text.is_empty()
	_notice.add_theme_color_override("font_color", color)


func _confirm_purchase() -> void:
	if _selected.is_empty() or not is_instance_valid(_confirm) or _confirm.disabled:
		return
	if _outcome.done:
		var chosen := str(_skin_of(_selected))
		cancel_confirmation()
		preview_skin(chosen, wardrobe.pid, wardrobe.active and wardrobe.direct)
		return
	var agreed := _quote
	_update_quote()
	if _quote.after_tokens < agreed.after_tokens or _quote.after_cash < agreed.after_cash or _quote.weights != agreed.weights or _quote.price > agreed.price:
		_answer("Le devis a changé. Vérifie les soldes et confirme à nouveau.")
		dialog.rebuild()
		_confirm.grab_focus.call_deferred(true)
		return
	_answer("")
	purchase_requested.emit(_quote.duplicate(true))


func pending_connection(status: String) -> void:
	if is_instance_valid(_notice) and not _pending.is_empty():
		_say("Connexion interrompue. En attente de la confirmation du serveur…" if status == "reconnecting" else "Achat en cours…", UiNight.SOFT)


func purchase_result(message: String, accepted: bool, review_again: bool = false) -> void:
	if not is_instance_valid(dialog):
		return
	_answer(message, accepted, not review_again)
	if review_again:
		_update_quote()
	dialog.rebuild()
	(dialog.foot.get_node("CancelPurchase") as Button).grab_focus(true)


func cancel_confirmation() -> bool:
	if not is_instance_valid(dialog):
		return false
	var opener: Variant = _buttons.get(_selected.get("id", ""))
	dialog.hide()
	dialog.queue_free()
	dialog = null
	_confirm = null
	_notice = null
	_selected = {}
	if is_instance_valid(opener) and opener.is_inside_tree() and not opener.disabled:
		opener.grab_focus(true)
	return true


# --- Illustrations -----------------------------------------------------------------------------------------------------

static var _halo: GradientTexture2D

## Lueur ronde, à teinter.
static func halo() -> Texture2D:
	if _halo == null:
		_halo = GradientTexture2D.new()
		_halo.gradient = Gradient.new()
		_halo.gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0)])
		_halo.fill = GradientTexture2D.FILL_RADIAL
		_halo.fill_from = Vector2(0.5, 0.5)
		_halo.fill_to = Vector2(1.0, 0.5)
		_halo.width = 128
		_halo.height = 128
	return _halo


## Illustration qui remplit le haut de la carte et se fond dans son papier. `part` : morceau de l'image à montrer ; `rise` : 0 garde
## le haut de l'image quand elle est trop haute, 1 le bas.
class Cover extends Control:
	var _image: Texture2D
	var _part: Rect2
	var _rise := 0.5
	var _k := 1.0

	func _init(image: Texture2D, k: float, part: Rect2, rise: float) -> void:
		_image = image
		_part = part
		_rise = rise
		_k = k
		mouse_filter = MOUSE_FILTER_IGNORE
		texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

	func _draw() -> void:
		if size.x < 4.0 or size.y < 4.0:
			return
		var whole := _image.get_size()
		var shown := _part.size * whole
		var wide := size.x / size.y
		var seen := Vector2(shown.x, shown.x / wide) if shown.x / wide <= shown.y else Vector2(shown.y * wide, shown.y)
		var from := _part.position * whole + (shown - seen) * Vector2(0.5, _rise)
		var radius := minf(18.0 * _k, size.x * 0.25)
		var fade := size.y * 0.78
		var points := PackedVector2Array([Vector2(size.x, fade), Vector2(0, fade)])
		for i in 9:
			points.append(Vector2(radius, radius) + Vector2.from_angle(PI + PI * 0.5 * i / 8.0) * radius)
		for i in 9:
			points.append(Vector2(size.x - radius, radius) + Vector2.from_angle(PI * 1.5 + PI * 0.5 * i / 8.0) * radius)
		var at := func(point: Vector2) -> Vector2: return (from + point / size * seen) / whole
		var spots := PackedVector2Array()
		for point in points:
			spots.append(at.call(point))
		draw_polygon(points, PackedColorArray([Color.WHITE]), spots, _image)
		var low := PackedVector2Array([Vector2(0, fade), Vector2(size.x, fade), size, Vector2(0, size.y)])
		var clear := Color(1, 1, 1, 0)
		draw_polygon(low, PackedColorArray([Color.WHITE, Color.WHITE, clear, clear]), PackedVector2Array([at.call(low[0]), at.call(low[1]), at.call(low[2]), at.call(low[3])]), _image)


## Une pièce posée sur un halo.
class Coin extends Control:
	var _image: Texture2D
	var _share := 0.5

	func _init(image: Texture2D, share: float) -> void:
		_image = image
		_share = share
		mouse_filter = MOUSE_FILTER_IGNORE
		texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

	func _draw() -> void:
		var glow := minf(size.x, size.y) * 1.05
		draw_texture_rect(PremiumShop.halo(), Rect2((size - Vector2.ONE * glow) * 0.5, Vector2.ONE * glow), false, Color(UiNight.GOLD, 0.24))
		var side := minf(size.x * _share, size.y * _share * 1.4)
		draw_texture_rect(_image, Rect2((size - Vector2.ONE * side) * 0.5, Vector2.ONE * side), false)


## Deux ou trois sachets en éventail : autant que d'employés dans l'offre.
class Deck extends Control:
	func _init(column: int, amount: int) -> void:
		mouse_filter = MOUSE_FILTER_IGNORE
		var region := AtlasTexture.new()
		region.atlas = PACKS
		var cell := Vector2(PACKS.get_width() / 3.0, PACKS.get_height())
		region.region = Rect2(Vector2(cell.x * column, 0), cell)
		region.filter_clip = true
		var light := NightKit.picture(PremiumShop.halo(), 0.0)
		light.modulate = Color(PACK_TINTS[column], 0.5)
		add_child(light)
		light.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		for i in amount:
			var pack := NightKit.picture(region, 0.0)
			pack.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			add_child(pack)
		resized.connect(_arrange)

	func _arrange() -> void:
		var amount := get_child_count() - 1
		var height := minf(size.y * 0.94, size.x / [0.55, 0.94, 1.22][amount - 1])
		for i in amount:
			var pack := get_child(i + 1) as Control
			var side := 0.0
			if amount == 2:
				side = -0.5 if i == 0 else 0.5
			elif i < 2:
				side = -1.0 if i == 0 else 1.0
			var back := i < amount - 1
			var tall := height * (0.9 if back else 1.0)
			pack.size = Vector2(tall * 0.5, tall)
			pack.pivot_offset = pack.size * 0.5
			pack.position = size * 0.5 - pack.pivot_offset + Vector2(side * height * 0.30, 0)
			pack.rotation_degrees = side * (17.0 if amount == 2 else 12.0)
			pack.modulate = Color(0.83, 0.83, 0.88) if back else Color.WHITE
