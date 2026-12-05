class_name OrderDialog
extends Control
## Modale « Démarrer » d'une production ou d'une vente : le joueur choisit le produit, la quantité (et le prix pour une vente),
## voit la durée en direct (« Durée : 30 s ») puis lance. Plafond : `max_hours` heures de jeu (sales.json, max_order_hours).
## La modale ne décide de rien : l'autorité revérifie tout (StartProduction / StartSale). Elle vit sur un instantané des
## données (`ctx`) pris à l'ouverture, donc elle reste stable pendant que le jeu tourne.
##
## ctx = {kind: "production" | "sale", title, go_text, tick_s, max_hours, speed_steps (vente),
##        items: [production : {id: recette, name, unit_mh (millièmes d'heure de jeu par unité, équipe comprise), raw (recette), have: {produit: stock}, names: {produit: nom}}
##                vente      : {id: produit, name, stock, max_qty (stock et place libre), ref_cents, max_unit, base_rate_milli, tol_ref_cents, revenue_permille}]}

signal confirmed(item_id: Variant, qty: int, unit_cents: int)
signal closed()

const MAX_QTY: int = ProductionRules.MAX_ORDER_UNITS

var _ctx: Dictionary = {}
var _sel: int = 0
var _qty_text: String = ""
var _price_text: String = ""
var _body: VBoxContainer
var _qty_edit: LineEdit
var _price_edit: LineEdit
var _dur: Label
var _detail: VBoxContainer
var _go: Button
var _max_btn: Button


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
		return int(item["unit_mh"]) * qty
	var rate: int = sale_rate_milli(item, unit_cents, speed_steps)
	if rate <= 0:
		return -1
	return (qty * 1000000 + rate - 1) / rate


## Plus grande quantité qui tient dans la durée maximale (et dans le stock / la place pour une vente).
static func max_qty(kind: String, item: Dictionary, unit_cents: int, speed_steps: Array, max_hours: int) -> int:
	var by_time: int
	if kind == "production":
		by_time = max_hours * 1000 / maxi(int(item["unit_mh"]), 1)
		return clampi(by_time, 0, MAX_QTY)
	var rate: int = sale_rate_milli(item, unit_cents, speed_steps)
	by_time = rate * max_hours / 1000
	return clampi(mini(by_time, int(item["max_qty"])), 0, MAX_QTY)


## Énergie (millièmes) d'une production de `qty` unités.
static func energy_milli(item: Dictionary, qty: int) -> int:
	return ProductionRules.order_energy_milli(int(item.get("e_cycle_milli", 0)), int(item.get("batch", 1)), qty)


## Plus grande quantité de production que l'énergie disponible permet de lancer.
static func max_qty_energy(item: Dictionary, available_milli: int) -> int:
	var e_cycle: int = int(item.get("e_cycle_milli", 0))
	if e_cycle <= 0:
		return MAX_QTY
	var n: int = available_milli * int(item.get("batch", 1)) / e_cycle
	while n > 0 and energy_milli(item, n) > available_milli:
		n -= 1
	return clampi(n, 0, MAX_QTY)


## « 30 s », « 12 min », « 1,2 h » : durée réelle d'une durée de jeu.
static func real_text(mh: int, tick_s: float) -> String:
	return ProductionRules.real_text(ProductionRules.real_seconds(mh, tick_s)).replace(".", ",")


# --- Construction ---------------------------------------------------------------------------------------------

func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP


var _submitted := false

func open(ctx: Dictionary) -> void:
	_submitted = false
	_ctx = ctx
	var items: Array = ctx["items"]
	_sel = 0
	_build_frame()
	_select(clampi(int(ctx.get("select", 0)), 0, items.size() - 1) if not items.is_empty() else -1)


func _kind() -> String:
	return str(_ctx["kind"])


func _item() -> Dictionary:
	var items: Array = _ctx["items"]
	return items[_sel] if _sel >= 0 and _sel < items.size() else {}


func _steps() -> Array:
	return _ctx.get("speed_steps", [])


func _lbl(text: String, d: int, c: int, color: Color = UiTheme.A_TEXT, bold: bool = false) -> Label:
	var l: Label = UiTheme.a_label(text, UiTheme.fs(d, c), color, bold)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _btn(text: String, role: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, UiTheme.tap())
	UiTheme.atlas_button(b, role, UiTheme.tap(), UiTheme.fs(22, 12))
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.pressed.connect(cb)
	return b


func _edit(text: String, numeric_kind: int) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.custom_minimum_size = Vector2(0, UiTheme.tap())
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.virtual_keyboard_type = numeric_kind as LineEdit.VirtualKeyboardType
	e.select_all_on_focus = false
	e.add_theme_font_size_override("font_size", UiTheme.fs(24, 13))
	e.add_theme_color_override("font_color", UiTheme.A_TEXT)
	e.add_theme_color_override("caret_color", UiTheme.A_ACTION)
	e.add_theme_stylebox_override("normal", UiTheme.a_box(UiTheme.A_PANEL, UiTheme.A_BORDER, 0, 4, 10))
	var f: StyleBoxFlat = UiTheme.a_box(UiTheme.A_PANEL, UiTheme.A_FOCUS, 0, 4, 10)
	f.set_border_width_all(2)
	e.add_theme_stylebox_override("focus", f)
	return e


func _build_frame() -> void:
	for c in get_children():
		c.queue_free()
	var dim := ModalBackdrop.new()
	dim.dismissed.connect(close_dialog)
	dim.color = Color(0.03, 0.06, 0.08, 0.8)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var comp: bool = UiTheme.compact_mode()
	var m := MarginContainer.new()
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var side: int = UiTheme.sp(90) if comp else 560
	m.add_theme_constant_override("margin_left", side)
	m.add_theme_constant_override("margin_right", side)
	m.add_theme_constant_override("margin_top", UiTheme.sp(14) if comp else 120)
	m.add_theme_constant_override("margin_bottom", UiTheme.sp(14) if comp else 120)
	add_child(m)
	var panel := PanelContainer.new()
	dim.panel = panel
	panel.add_theme_stylebox_override("panel", UiTheme.a_box(UiTheme.A_PANEL, UiTheme.A_BORDER, 0, 4, UiTheme.sp(12) if comp else 22))
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	m.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", UiTheme.sp(6) if comp else 12)
	panel.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var title: Label = UiTheme.a_label(str(_ctx["title"]).to_upper(), UiTheme.fs(20, 12), UiTheme.A_ACTION, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close := Button.new()
	close.text = "Fermer"
	close.custom_minimum_size = Vector2(UiTheme.tap() * 2.0, UiTheme.tap())
	UiTheme.atlas_button(close, "secondary", UiTheme.tap(), UiTheme.fs(22, 12))
	close.alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.set_meta("tut", "modal_close")
	close.pressed.connect(close_dialog)
	head.add_child(close)
	var scroll := ScrollContainer.new()
	UiTheme.touch_scroll(scroll)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, UiTheme.sp(210) if comp else 380)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", UiTheme.sp(6) if comp else 12)
	scroll.add_child(_body)


func close_dialog() -> void:
	closed.emit()
	queue_free()


## Choisit un produit : les saisies sont réinitialisées (quantité maximale proposée pour 100 au plus, prix au cours).
func _select(i: int) -> void:
	_sel = i
	var it: Dictionary = _item()
	if it.is_empty():
		_render_empty()
		return
	_price_text = ProductSheet.cents_text(int(it["ref_cents"])) if _kind() == "sale" else ""
	var unit: int = ProductSheet.parse_cents(_price_text) if _kind() == "sale" else 0
	var cap: int = max_qty(_kind(), it, unit, _steps(), int(_ctx["max_hours"]))
	_qty_text = str(maxi(mini(100, cap), 1) if cap > 0 else 1)
	_render()


func _render_empty() -> void:
	while _body.get_child_count() > 0:
		_body.get_child(_body.get_child_count() - 1).queue_free()
	_body.add_child(_lbl(str(_ctx.get("empty_text", "Rien à lancer.")), 22, 12, UiTheme.A_WARN))


func _product_id(item: Dictionary) -> String:
	if _kind() == "sale":
		return str(item.id)
	var outs: Array = item.raw.outputs
	return str(outs[0].product) if not outs.is_empty() else ""


func _render() -> void:
	while _body.get_child_count() > 0:
		var c: Node = _body.get_child(_body.get_child_count() - 1)
		_body.remove_child(c)
		c.queue_free()
	var it: Dictionary = _item()
	var items: Array = _ctx["items"]
	var comp: bool = UiTheme.compact_mode()
	var sep: int = UiTheme.sp(6) if comp else 10
	# produits
	if items.size() > 1:
		var chips := HFlowContainer.new()
		chips.add_theme_constant_override("h_separation", sep)
		chips.add_theme_constant_override("v_separation", sep)
		_body.add_child(chips)
		for k in items.size():
			var idx: int = k
			var label: String = str((items[k] as Dictionary)["name"])
			if _kind() == "sale":
				label += " · %d" % int((items[k] as Dictionary)["stock"])
			var button := _btn(label, "primary" if idx == _sel else "secondary", func() -> void: _select(idx))
			chips.add_child(ProductPortrait.on_button(button, _product_id(items[k]), UiTheme.fs(36, 22)))
	else:
		_body.add_child(ProductPortrait.caption(_product_id(it), _lbl(str(it["name"]), 28, 15, UiTheme.A_TEXT, true), UiTheme.fs(40, 24)))
	# saisies
	var fields := HBoxContainer.new()
	fields.add_theme_constant_override("separation", UiTheme.sp(8) if comp else 14)
	_body.add_child(fields)
	var qv := VBoxContainer.new()
	qv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fields.add_child(qv)
	qv.add_child(_lbl("Quantité", 20, 11, UiTheme.A_SOFT))
	_qty_edit = _edit(_qty_text, LineEdit.KEYBOARD_TYPE_NUMBER)
	_qty_edit.set_meta("tut", "order_qty")
	_qty_edit.placeholder_text = "ex. 100"
	_qty_edit.text_changed.connect(func(t: String) -> void:
		_qty_text = t
		_update())
	qv.add_child(_qty_edit)
	if _kind() == "sale":
		var pv := VBoxContainer.new()
		pv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fields.add_child(pv)
		pv.add_child(_lbl("Prix unitaire (ducats)", 20, 11, UiTheme.A_SOFT))
		_price_edit = _edit(_price_text, LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL)
		_price_edit.text_changed.connect(func(t: String) -> void:
			_price_text = t
			_update())
		pv.add_child(_price_edit)
	else:
		_price_edit = null
	var quick := HFlowContainer.new()
	quick.add_theme_constant_override("h_separation", sep)
	quick.add_theme_constant_override("v_separation", sep)
	_body.add_child(quick)
	for n in [10, 50, 100]:
		var nn: int = n
		quick.add_child(_btn(str(nn), "secondary", func() -> void:
			_qty_text = str(nn)
			_qty_edit.text = _qty_text
			_update()))
	_max_btn = _btn("Max", "secondary", func() -> void:
		_qty_text = str(maxi(_cap(), 1))
		_qty_edit.text = _qty_text
		_update())
	quick.add_child(_max_btn)
	if _kind() == "sale":
		quick.add_child(_btn("Au cours", "secondary", func() -> void:
			_price_text = ProductSheet.cents_text(int(_item()["ref_cents"]))
			_price_edit.text = _price_text
			_update()))
	# durée et contreparties
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiTheme.a_box(UiTheme.A_BG, UiTheme.A_ACTION, 0, 4, UiTheme.sp(8) if comp else 14))
	_body.add_child(card)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", UiTheme.sp(3) if comp else 6)
	card.add_child(cv)
	_dur = UiTheme.a_label("", UiTheme.fs(30, 16), UiTheme.A_TEXT, true)
	cv.add_child(_dur)
	_detail = VBoxContainer.new()
	_detail.add_theme_constant_override("separation", UiTheme.sp(2) if comp else 4)
	cv.add_child(_detail)
	_go = _btn(str(_ctx["go_text"]), "primary", _submit)
	_go.set_meta("tut", "add_line")
	_body.add_child(_go)
	_update()


# --- Saisie ------------------------------------------------------------------------------------------------------

func _unit() -> int:
	return ProductSheet.parse_cents(_price_text) if _kind() == "sale" else 0


## Plus grande quantité possible avec le prix saisi.
func _cap() -> int:
	var it: Dictionary = _item()
	if it.is_empty():
		return 0
	var n: int = _cap_time()
	if _kind() == "production":
		n = mini(n, max_qty_energy(it, int(_ctx.get("energy_milli", 0))))
	return n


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


## Résultat de la validation : {ok, qty, unit, mh, msg}. Rien n'est lancé tant que `ok` est faux.
func validate() -> Dictionary:
	var it: Dictionary = _item()
	if it.is_empty():
		return {"ok": false, "msg": ""}
	var n: int = parsed_qty()
	if n < 0:
		return {"ok": false, "msg": "Quantité : un nombre entier, de 1 à %d." % MAX_QTY}
	var unit: int = 0
	if _kind() == "sale":
		unit = _unit()
		if unit < 1:
			return {"ok": false, "msg": "Prix : des ducats, 2 décimales au plus."}
		if unit > int(it["max_unit"]):
			return {"ok": false, "msg": "Prix : %s au maximum." % Money.format_short(int(it["max_unit"]))}
		if n > int(it["max_qty"]):
			return {"ok": false, "msg": "Maximum : %d." % int(it["max_qty"])}
	var mh: int = duration_mh(_kind(), it, n, unit, _steps())
	if mh < 0:
		return {"ok": false, "msg": "À ce prix, personne n'achète.", "mh": mh}
	if mh > int(_ctx["max_hours"]) * 1000:
		return {"ok": false, "msg": "Trop long (max %s) : %d au maximum." % [real_text(int(_ctx["max_hours"]) * 1000, float(_ctx["tick_s"])), _cap_time()], "mh": mh}
	if _kind() == "production" and energy_milli(it, n) > int(_ctx.get("energy_milli", 0)):
		var emax: int = max_qty_energy(it, int(_ctx.get("energy_milli", 0)))
		return {"ok": false, "msg": "Énergie insuffisante : %d au maximum." % emax if emax > 0 else "Énergie insuffisante.", "mh": mh}
	return {"ok": true, "qty": n, "unit": unit, "mh": mh, "msg": ""}


func _update() -> void:
	if _dur == null or not is_instance_valid(_dur):
		return
	var it: Dictionary = _item()
	var r: Dictionary = validate()
	var tick_s: float = float(_ctx["tick_s"])
	for c in _detail.get_children():
		_detail.remove_child(c)
		c.queue_free()
	if bool(r["ok"]):
		_dur.text = "Durée : %s" % real_text(int(r["mh"]), tick_s)
		_dur.add_theme_color_override("font_color", UiTheme.A_TEXT)
	else:
		var mh: int = int(r.get("mh", 0))
		if mh > 0:
			_dur.text = "Durée : %s" % real_text(mh, tick_s)
		else:
			_dur.text = "Durée : —"
		_dur.add_theme_color_override("font_color", UiTheme.A_WARN)
		if str(r["msg"]) != "":
			_detail.add_child(_lbl(str(r["msg"]), 20, 11, UiTheme.A_WARN))
	if not it.is_empty() and parsed_qty() > 0:
		_fill_detail(it, parsed_qty(), r)
	_go.disabled = not bool(r["ok"])
	_max_btn.disabled = _cap() < 1


## Lignes de contrepartie, sans texte superflu : intrants (en alerte si le stock ne suffit pas), produits obtenus ou encaissement.
func _fill_detail(it: Dictionary, n: int, r: Dictionary) -> void:
	if _kind() == "sale":
		if bool(r["ok"]):
			_detail.add_child(_lbl("+ %s" % Money.format_short(n * int(r["unit"]) * int(it["revenue_permille"]) / 1000), 24, 13, UiTheme.A_ACTION, true))
		return
	var raw: Dictionary = it["raw"]
	var have: Dictionary = it["have"]
	var names: Dictionary = it["names"]
	for i in ProductionRules.inputs_for(raw, n, 0):
		var pid: String = str((i as Dictionary)["product"])
		var need: int = int((i as Dictionary)["qty"])
		var ok: bool = int(have.get(pid, 0)) >= need
		_detail.add_child(ProductPortrait.caption(pid, _lbl("− %d %s%s" % [need, str(names.get(pid, pid)), "" if ok else " (stock %d)" % int(have.get(pid, 0))], 20, 11, UiTheme.A_TEXT if ok else UiTheme.A_WARN), UiTheme.fs(36, 22)))
	var e_need: int = energy_milli(it, n)
	if e_need > 0:
		var e_ok: bool = e_need <= int(_ctx.get("energy_milli", 0))
		_detail.add_child(_lbl("− %d énergie%s" % [(e_need + 999) / 1000, "" if e_ok else " (dispo %d)" % (int(_ctx.get("energy_milli", 0)) / 1000)], 20, 11, UiTheme.A_TEXT if e_ok else UiTheme.A_WARN))
	var q_u: int = ProductionRules.batch_units(raw)
	for o in raw["outputs"]:
		var got: int = n * int((o as Dictionary)["qty"]) / q_u
		if got > 0:
			_detail.add_child(ProductPortrait.caption(str(o.product), _lbl("+ %d %s" % [got, str(names.get(str((o as Dictionary)["product"]), (o as Dictionary)["product"]))], 22, 12, UiTheme.A_TEXT, true), UiTheme.fs(36, 22)))


func _submit() -> void:
	if _submitted:
		return
	var r: Dictionary = validate()
	if not bool(r["ok"]):
		_update()
		return
	var it: Dictionary = _item()
	_submitted = true
	confirmed.emit(it["id"], int(r["qty"]), int(r["unit"]))
	close_dialog()
