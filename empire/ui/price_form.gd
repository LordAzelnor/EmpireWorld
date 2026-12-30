class_name PriceForm
extends VBoxContainer
## Fixer un prix : vendre un employé, ou changer le prix d'une annonce. Fiche de droite d'une grande fenêtre ; les actions sont dans
## `foot`. La saisie reste en place quand les données changent.

signal confirmed(unit_cents: int, qty: int)
signal cancelled()

var foot := VBoxContainer.new()
var _k := 1.0
var _cfg := {}
var _text := ""
var _price: NightKit.Stepper
var _unit_edit: LineEdit
var _facts := {}
var _err: Label
var _go: Button


## `cfg` : {name, subtitle, ref_cents, ref_label, confirm, current_cents (facultatif), fixed_qty, market_goods, product ou card, full}.
func setup(cfg: Dictionary) -> void:
	_cfg = cfg
	size_flags_horizontal = SIZE_EXPAND_FILL
	foot.size_flags_horizontal = SIZE_EXPAND_FILL
	_text = ProductSheet.cents_text(int(cfg.get("current_cents", cfg.ref_cents)))
	_build()


func _build() -> void:
	_k = UiNight.unit()
	NightWindow.clear_box(self)
	NightWindow.clear_box(foot)
	add_theme_constant_override("separation", 0)
	foot.add_theme_constant_override("separation", roundi(NightKit.px(10.0, 6.0) * _k))
	var goods := bool(_cfg.get("market_goods", false))
	var side := NightKit.px(96.0, 52.0) * _k
	var medal: Control
	if goods:
		medal = NightMedallion.make(side, 0.0, _k)
		(medal as NightMedallion).show_product(ParcelArtCatalog.texture(str(_cfg.product)))
	else:
		medal = NightKit.Head.new(_cfg.card, side, true).touchable(_cfg.card, _k)
	add_child(NightKit.hero(_k, medal, str(_cfg.name), str(_cfg.get("subtitle", ""))))
	add_child(NightKit.gap(NightKit.px(18.0, 8.0) * _k))
	_price = NightKit.Stepper.new(_k, "Prix à l’unité" if goods else "Prix", NightKit.px(34.0, 22.0), false)
	_unit_edit = _price.field
	_unit_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	_price.edited.connect(_set_unit)
	_price.stepped.connect(func(way: int) -> void:
		_set_unit(ProductSheet.cents_text(maxi(1, maxi(ProductSheet.parse_cents(_text), 0) + way * maxi(1, roundi(int(_cfg.ref_cents) / 100.0))))))
	add_child(_price)
	var back := NightKit.link(_k, str(_cfg.get("ref_label", "Au cours")), func() -> void: _set_unit(ProductSheet.cents_text(int(_cfg.ref_cents))))
	back.size_flags_horizontal = SIZE_SHRINK_END
	add_child(back)
	add_child(NightKit.gap(NightKit.px(8.0, 2.0) * _k))
	var facts := NightKit.Facts.new(_k)
	add_child(facts)
	_facts = {}
	if goods:
		facts.add("Quantité", Money.grouped(int(_cfg.get("fixed_qty", 1))))
		_facts.gross = facts.add("Montant brut", "–", UiNight.TEXT, NightKit.DUCAT)
		_facts.fees = facts.add("Frais de vente", "–", UiNight.TEXT, NightKit.DUCAT)
	_facts.net = facts.add("Tu reçois", "–", UiNight.GOLD_LIGHT, NightKit.DUCAT)
	facts.add("Annonce valable", GameTime.duration(int(_registry().listing_hours()) * GameTime.HOUR_MS))
	add_child(NightKit.gap(8.0 * _k))
	add_child(NightKit.paragraph("L’annonce réserve le lot. Tu es payé à chaque achat." if goods else "Tu es payé dès qu’un joueur l’engage.", NightKit.px(14.0, 12.0) * _k))
	_err = NightKit.paragraph("", NightKit.px(14.0, 12.0) * _k, UiNight.ALERT)
	_err.name = "Error"
	foot.add_child(_err)
	_go = UiNight.button("", "gold", _k, _submit)
	_go.name = "PriceOk"
	_go.clip_text = true
	_go.custom_minimum_size.y = NightKit.px(54.0, 46.0) * _k
	_go.set_meta("tut", "price_ok")
	var no := UiNight.button("Annuler", "neutral", _k, cancelled.emit)
	no.name = "Cancel"
	if UiNight.phone():   # côte à côte : la fiche garde sa hauteur
		var pair := HBoxContainer.new()
		pair.add_theme_constant_override("separation", roundi(8.0 * _k))
		foot.add_child(pair)
		pair.add_child(no)
		pair.add_child(_go)
		_go.size_flags_horizontal = SIZE_EXPAND_FILL
	else:
		foot.add_child(_go)
		foot.add_child(no)
	_update()


func _registry() -> Ruleset:   # par le chemin : les suites compilent ce fichier avant les autoloads
	return (Engine.get_main_loop() as SceneTree).root.get_node("DataRegistry").ruleset


func _set_unit(text: String) -> void:
	_text = text
	_update()


func _update() -> void:
	var goods := bool(_cfg.get("market_goods", false))
	var ref := maxi(int(_cfg.ref_cents), 1)
	var unit := ProductSheet.parse_cents(_text)
	var top := ref * ListingRules.MAX_PRICE_FACTOR
	var why := ""
	if bool(_cfg.get("full", false)):
		why = "Trop d’annonces en cours : retires-en une pour en publier une autre."
	elif unit < 1:
		why = "Écris un prix en ducats, avec 2 décimales au plus (0,65 par exemple)."
	elif unit > top:
		why = "Prix trop élevé : %s au maximum." % Money.amount(top)
	var gap := roundi((float(unit) / ref - 1.0) * 100.0)
	_price.show_text(_text)
	_price.note(("cours %s" if goods else "estimé %s") % ProductSheet.cents_text(ref))
	_price.show_tail("" if unit < 1 or gap == 0 else "%s%d %%" % ["+" if gap > 0 else "−", absi(gap)], UiNight.SELL if gap > 0 else UiNight.MAKE)
	var gross := unit * int(_cfg.get("fixed_qty", 1)) if why.is_empty() else 0
	var net := gross - (int(TradeRules.settlement(_registry(), gross).seller_fee) if goods else 0)
	for pair: Array in [["gross", gross], ["fees", gross - net], ["net", net]]:
		if _facts.has(pair[0]):
			_facts[pair[0]].text = Money.amount(int(pair[1])) if why.is_empty() else "–"
	_err.text = why
	_err.visible = not why.is_empty()
	_go.disabled = not why.is_empty()
	_go.text = str(_cfg.confirm)


## L'envoi a été refusé : on peut recommencer.
func release() -> void:
	_update()


func _submit() -> void:
	if _go.disabled:
		return
	_go.disabled = true
	confirmed.emit(ProductSheet.parse_cents(_text), int(_cfg.get("fixed_qty", 1)))
