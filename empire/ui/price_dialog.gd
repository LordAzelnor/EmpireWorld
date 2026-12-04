class_name PriceDialog
extends Control
## Fenêtre « Mettre en vente » : le joueur fixe son prix (et la quantité pour une matière première).
## Le cours (prix de référence) sert de repère ; l'indication de rapidité de vente suit l'écart au cours.

signal confirmed(unit_cents: int, qty: int)
signal cancelled()

var _ref: int = 100
var _price: int = 100
var _max_price: int = 500
var _qty: int = 1
var _max_qty: int = 0
var _kind_employee: bool = false
var _market_goods: bool = false
var _fixed_qty: int = 1
var _price_label: Label
var _qty_label: Label
var _info_label: Label
var _speed_label: Label
var _total_label: Label


## cfg : {title, subtitle, ref_cents, qty_max (0 = pas de quantité), ref_label}
func setup(cfg: Dictionary) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ref = maxi(int(cfg["ref_cents"]), 1)
	_price = _ref
	_max_price = _ref * ListingRules.MAX_PRICE_FACTOR
	_max_qty = int(cfg.get("qty_max", 0))
	_kind_employee = _max_qty <= 0
	_market_goods = cfg.get("market_goods", false)
	_fixed_qty = int(cfg.get("fixed_qty", 1))
	_qty = _max_qty
	var dim := ModalBackdrop.new()
	dim.dismissed.connect(cancelled.emit)
	dim.color = Color(0.03, 0.06, 0.12, 0.78)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var card := PanelContainer.new()
	dim.panel = card
	card.add_theme_stylebox_override("panel", UiTheme.panel(UiTheme.NAVY, 30))
	center.add_child(card)
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(760, 0)
	v.add_theme_constant_override("separation", 14)
	card.add_child(v)
	var t: Label = UiTheme.label(str(cfg["title"]), 34, UiTheme.GOLD, 7)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var sub: Label = UiTheme.label(str(cfg.get("subtitle", "")), 20, UiTheme.TEXT_SOFT, 3)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)

	if not _kind_employee:
		v.add_child(UiTheme.label("Quantité", 20, UiTheme.TEXT_SOFT, 3))
		var qrow := HBoxContainer.new()
		qrow.add_theme_constant_override("separation", 8)
		v.add_child(qrow)
		qrow.add_child(_btn("¼", func() -> void: _set_qty(_max_qty / 4), 90))
		qrow.add_child(_btn("½", func() -> void: _set_qty(_max_qty / 2), 90))
		qrow.add_child(_btn("−10", func() -> void: _set_qty(_qty - 10), 90))
		_qty_label = UiTheme.label("", 34, UiTheme.TEXT, 6)
		_qty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_qty_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		qrow.add_child(_qty_label)
		qrow.add_child(_btn("+10", func() -> void: _set_qty(_qty + 10), 90))
		qrow.add_child(_btn("Tout", func() -> void: _set_qty(_max_qty), 110))

	v.add_child(UiTheme.label("Ton prix" + ("" if _kind_employee else " (à l'unité)"), 20, UiTheme.TEXT_SOFT, 3))
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 8)
	v.add_child(prow)
	prow.add_child(_btn("−10 %", func() -> void: _step(-100), 100))
	prow.add_child(_btn("−1 %", func() -> void: _step(-10), 90))
	_price_label = UiTheme.label("", 38, UiTheme.GOLD, 7)
	_price_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_price_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prow.add_child(_price_label)
	prow.add_child(_btn("+1 %", func() -> void: _step(10), 90))
	prow.add_child(_btn("+10 %", func() -> void: _step(100), 100))
	var reset: Button = _btn(str(cfg.get("ref_label", "Au cours")), func() -> void: _set_price(_ref), 0)
	v.add_child(reset)

	_info_label = UiTheme.label("", 20, UiTheme.TEXT_SOFT, 3)
	_info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_info_label)
	_speed_label = UiTheme.label("", 24, UiTheme.GREEN, 4)
	_speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_speed_label)
	_total_label = UiTheme.label("", 26, UiTheme.TEXT, 5)
	_total_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_total_label)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	v.add_child(row)
	var cancel: Button = _btn("Annuler", func() -> void: cancelled.emit(), 0)
	UiTheme.style_button(cancel, UiTheme.GREY, 18)
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(cancel)
	var ok: Button = _btn("Mettre en vente", func() -> void: confirmed.emit(_price, _qty if not _kind_employee else 1), 0)
	UiTheme.style_button(ok, UiTheme.GREEN, 18)
	ok.set_meta("tut", "price_ok")
	ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ok.custom_minimum_size = Vector2(0, 68)
	ok.add_theme_font_size_override("font_size", 26)
	row.add_child(ok)
	_update()


func _btn(text: String, cb: Callable, w: float) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(w, 60)
	UiTheme.style_button(b, UiTheme.BLUE, 16)
	b.text = text
	b.add_theme_font_size_override("font_size", 22)
	b.pressed.connect(cb)
	return b


func _set_qty(q: int) -> void:
	_qty = clampi(q, 1, _max_qty)
	_update()


func _set_price(p: int) -> void:
	_price = clampi(p, 1, _max_price)
	_update()


## Pas relatif au cours, en ‰ ; au moins 1 centime pour les petits prix.
func _step(delta_permille: int) -> void:
	var current_pm: int = _price * 1000 / _ref
	var target: int = maxi(_ref * (current_pm + delta_permille) / 1000, 1)
	if target == _price:
		target = _price + (1 if delta_permille > 0 else -1)
	_set_price(target)


func _update() -> void:
	_price_label.text = Money.format_short(_price)
	if _qty_label != null:
		_qty_label.text = "%d / %d" % [_qty, _max_qty]
	var pm: int = _price * 1000 / _ref
	var diff: int = (pm - 1000) / 10
	_info_label.text = "Cours : %s · ton prix : %s" % [Money.format_short(_ref), "= au cours" if diff == 0 else "%+d %%" % diff]
	var chance: int = ListingRules.npc_chance_permille(pm)
	var txt: String
	var col: Color
	if chance >= 600:
		txt = "Se vendra très vite"
		col = UiTheme.GREEN
	elif chance >= 330:
		txt = "Se vendra vite"
		col = UiTheme.GREEN
	elif chance >= 140:
		txt = "Vente moyenne : quelques heures"
		col = UiTheme.GOLD
	elif chance > 0:
		txt = "Vente lente"
		col = UiTheme.ORANGE
	else:
		txt = "Trop cher : personne n'achètera"
		col = UiTheme.RED
	_speed_label.text = txt
	_speed_label.add_theme_color_override("font_color", col)
	var total := _price * (_qty if _max_qty > 0 else _fixed_qty)
	_total_label.text = Money.format_short(total)
	if _market_goods:
		_total_label.text = TradeRules.quote_text(TradeRules.settlement(get_node("/root/DataRegistry").ruleset, total), false)
