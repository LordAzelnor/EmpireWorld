class_name ProductSheet
extends VBoxContainer
## Fiche produit « Stock et ventes » : stock disponible, cours, canaux autorisés (Marché / Commerce) avec la raison d'une
## indisponibilité, quantité et prix unitaire, total potentiel, puis suivi des annonces et des rayons du produit.
## Affichage pur : les données viennent de main.gd (`_product_sale_info`) ; la saisie vit dans `draft` (dictionnaire
## conservé par l'appelant) pour rester stable quand la fiche est reconstruite à chaque tick.

signal publish_pressed(product: String, qty: int, unit_cents: int)
signal shelve_pressed(product: String, parcel_id: int, building_id: int, line: int, qty: int, unit_cents: int)
signal cancel_listing_pressed(listing_id: int)
signal relist_pressed(listing_id: int)
signal cancel_sale_pressed(parcel_id: int, building_id: int, line: int)
signal open_shelf_pressed(parcel_id: int, building_id: int, line: int)
signal flow_pressed(product: String)

var _info: Dictionary = {}
var _draft: Dictionary = {}
var _lock: Dictionary = {}
var _qty_edit: LineEdit
var _unit_edit: LineEdit
const M := preload("res://empire/ui/screen_modal.gd")
var shell: ScreenModal
var return_to_products: Callable
var _gross: Label
var _fees: Label
var _total: Label
var _hint: Label
var _err: Label
var _flow: Label
var _go: Button
var show_flow: bool = true   # faux dans la fenêtre du Marché (pas de bâtiment d'où suivre le flux)


## Prix saisi (« 0,65 », « 0.65 », « 1 », « 1,5 ducat ») → centimes entiers ; -1 si invalide (jamais de flottant d'argent).
static func parse_cents(text: String) -> int:
	var s := text.strip_edges().to_lower().trim_suffix("ducats").trim_suffix("ducat").trim_suffix("$")
	s = s.replace(" ", "").replace(Money.NBSP, "").replace("\u202f", "").replace(",", ".")
	if s == "":
		return -1
	var parts: PackedStringArray = s.split(".")
	if parts.size() > 2 or parts[0].length() > 15 or not parts[0].is_valid_int() or parts[0].begins_with("-") or parts[0].begins_with("+"):
		return -1
	var frac: String = parts[1] if parts.size() == 2 else ""
	if frac.length() > 2 or (frac != "" and not frac.is_valid_int()) or frac.begins_with("-") or frac.begins_with("+"):
		return -1
	if frac.length() == 1:
		frac += "0"
	return int(parts[0]) * 100 + (int(frac) if frac != "" else 0)


static func cents_text(cents: int) -> String:
	return "%d,%02d" % [cents / 100, cents % 100]


## `lock` : {"parcel_id","line"} quand le joueur arrive d'un rayon précis (le choix du rayon est alors conservé).
func setup(info: Dictionary, draft: Dictionary, lock: Dictionary = {}) -> void:
	_info = info
	_draft = draft
	_lock = lock
	add_theme_constant_override("separation", UiTheme.sp(5) if UiTheme.compact_mode() else 10)
	if str(_draft.get("pid", "")) != str(info["id"]):
		_draft.clear()
		_draft["pid"] = str(info["id"])
	var shelf: Dictionary = _channel("shelf")
	var market: Dictionary = _channel("market")
	if not _lock.is_empty():
		_draft["chan"] = "shelf"
	elif not _draft.has("chan"):
		_draft["chan"] = "market" if bool(market["ok"]) or not bool(shelf["ok"]) else "shelf"
	if not _draft.has("qty"):
		_draft["qty"] = str(maxi(int(info["stock"]), 0)) if int(info["stock"]) > 0 else ""
	if not _draft.has("unit"):
		_draft["unit"] = cents_text(int(info["ref_cents"]))
	_build()
	_restore_focus()


## Mode « suivi seul » : toutes les annonces et tous les rayons, tous produits confondus.
func setup_tracking(listings: Array, sales: Array) -> void:
	add_theme_constant_override("separation", UiTheme.sp(5) if UiTheme.compact_mode() else 10)
	_build_tracking(listings, sales)


## À appeler avant de reconstruire : mémorise le champ actif et le curseur pour les retrouver après le rafraîchissement.
func capture_focus() -> void:
	var owner: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	_draft["focus"] = ""
	if owner != null and owner == _qty_edit:
		_draft["focus"] = "qty"
		_draft["caret"] = _qty_edit.caret_column
	elif owner != null and owner == _unit_edit:
		_draft["focus"] = "unit"
		_draft["caret"] = _unit_edit.caret_column


func _restore_focus() -> void:
	var f: String = str(_draft.get("focus", ""))
	if f == "":
		return
	var e: LineEdit = _qty_edit if f == "qty" else _unit_edit
	if e == null:
		return
	e.grab_focus.call_deferred()
	e.set_caret_column.call_deferred(int(_draft.get("caret", e.text.length())))


func _channel(id: String) -> Dictionary:
	for c in _info["channels"]:
		if str((c as Dictionary)["id"]) == id:
			return c
	return {"id": id, "ok": false, "reason": "", "name": id}


func _lbl(text: String, d: int, _c: int, color: Color = UiTheme.A_TEXT, bold: bool = false) -> Label:
	var l := M.text(text, clampi(d - 3, 16, 27), color, "semi" if bold else "regular")
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _btn(text: String, role: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, UiTheme.tap())
	M.style_button(b, role, 16)
	b.custom_minimum_size = Vector2(M.rc(44), M.rc(44))
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.pressed.connect(func() -> void:
		_draft["focus"] = ""
		cb.call())
	return b


func _card() -> PanelContainer:
	var c := PanelContainer.new()
	c.add_theme_stylebox_override("panel", M.box(M.BAR, M.LINE, 9, 12, 8))
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c


func _edit(text: String, numeric_kind: int) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.custom_minimum_size = Vector2(0, UiTheme.tap())
	e.custom_minimum_size = Vector2(M.r(50), M.rc(44))
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.virtual_keyboard_type = numeric_kind as LineEdit.VirtualKeyboardType
	e.select_all_on_focus = false
	e.add_theme_stylebox_override("normal", M.box(M.CARD, M.LINE, 5, 6, 0))
	e.add_theme_font_size_override("font_size", M.fs(20))
	e.add_theme_font_override("font", M.POPPINS)
	e.add_theme_color_override("font_color", UiTheme.A_TEXT)
	e.add_theme_color_override("caret_color", UiTheme.A_ACTION)
	var f := M.box(M.CARD, M.GOLD_EDGE, 5, 6, 0)
	f.set_border_width_all(2)
	e.add_theme_stylebox_override("focus", f)
	return e


func _build() -> void:
	if shell:
		shell.clear_footer()
		shell.set_footer_visible(false)
	var info := _info
	var head := HBoxContainer.new()
	add_child(head)
	if return_to_products.is_valid():
		head.add_child(_btn("‹ Produits", "secondary", return_to_products))
	var title := M.text(info.name, 28, M.TEXT, "serif")
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.tooltip_text = str(info.name)
	var cap := HBoxContainer.new()
	cap.add_theme_constant_override("separation", M.r(10))
	cap.add_child(ProductPortrait.make(info.id, M.r(42)))
	cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(cap)
	var name_box := VBoxContainer.new()
	name_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cap.add_child(name_box)
	name_box.add_theme_constant_override("separation", 0)
	name_box.add_child(title)
	name_box.add_child(M.text(str(info.ref_text), 16, M.SOFT))
	var stock_box := VBoxContainer.new()
	stock_box.add_theme_constant_override("separation", 0)
	head.add_child(stock_box)
	stock_box.add_child(M.text("Stock disponible", 15, M.SOFT))
	var stock_chip := M.text("%d unités" % int(info.stock), 24, M.GOLD, "semi")
	stock_chip.tooltip_text = str(info.get("holders_text", ""))
	stock_box.add_child(stock_chip)
	if int(info.stock) <= 0:
		add_child(_lbl("Aucun stock disponible. Les unités en vente sont réservées.", 20, 12, M.ORANGE))
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", M.r(12))
	add_child(columns)
	var left := _card()
	left.size_flags_stretch_ratio = 1.3
	columns.add_child(left)
	var form := VBoxContainer.new()
	left.add_child(form)
	form.add_child(M.text("Mettre en vente", 23, M.TEXT, "semi"))
	var seg := HBoxContainer.new()
	form.add_child(seg)
	var cur: String = str(_draft["chan"])
	for cid in ["market", "shelf"]:
		var cd2: Dictionary = _channel(cid)
		var id2: String = cid
		var label: String = str(cd2["name"]) + ("" if bool(cd2["ok"]) else " · indisponible")
		var b: Button = _btn(label, "primary" if cur == id2 else "secondary", func() -> void:
			_draft["chan"] = id2
			_rebuild())
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if cur == id2:
			M.style_selected(b)
		b.disabled = not _lock.is_empty() and id2 == "market"
		seg.add_child(b)
	var ch: Dictionary = _channel(cur)
	if not bool(ch["ok"]):
		var warn: PanelContainer = _card()
		warn.add_child(_lbl("%s indisponible : %s" % [str(ch["name"]), str(ch["reason"])], 21, 12, UiTheme.A_WARN))
		form.add_child(warn)
		if shell:
			shell.set_footer_visible(true)
			shell.set_status(str(ch.reason))
			var blocked := shell.add_footer_button("Mettre en rayon" if cur == "shelf" else "Publier l'annonce", "primary", func() -> void: pass)
			blocked.disabled = true
	else:
		_build_form(ch, columns, form)
	_build_tracking(_info["listings"], _info["sales"])
	if show_flow:
		add_child(_btn("Voir la vue des flux", "secondary", func() -> void: flow_pressed.emit(str(_info["id"]))))


func _rebuild() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_qty_edit = null
	_unit_edit = null
	_build()


func _amount_row(parent: Control, caption: String) -> Label:
	var row := HBoxContainer.new()
	parent.add_child(row)
	row.add_child(_lbl(caption, 20, 12, M.SOFT))
	var value := _lbl("", 21, 12, M.TEXT, true)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value)
	return value


func _build_form(ch: Dictionary, columns: HBoxContainer, v: VBoxContainer) -> void:
	var is_shelf: bool = str(ch["id"]) == "shelf"
	var estimate := _card()
	columns.add_child(estimate)
	var summary := VBoxContainer.new()
	estimate.add_child(summary)
	summary.add_child(M.text("Revenu estimé", 23, M.TEXT, "semi"))
	var max_qty: int = int(_info["stock"])
	if is_shelf:
		v.add_child(_lbl("Rayon (bâtiment et emplacement)", 20, 11, UiTheme.A_SOFT, true))
		var targets: Array = ch["targets"]
		if not _lock.is_empty():
			var filtered: Array = []
			for t in targets:
				if int((t as Dictionary)["building_id"]) == int(_lock["building_id"]) and int((t as Dictionary)["line"]) == int(_lock["line"]):
					filtered.append(t)
			targets = filtered
		var sel: String = str(_draft.get("target", ""))
		var valid_sel: bool = false
		for t in targets:
			if "%d:%d" % [int((t as Dictionary)["building_id"]), int((t as Dictionary)["line"])] == sel and bool((t as Dictionary)["free"]):
				valid_sel = true
		if not valid_sel:
			sel = ""
			for t in targets:
				if bool((t as Dictionary)["free"]):
					sel = "%d:%d" % [int((t as Dictionary)["building_id"]), int((t as Dictionary)["line"])]
					break
			_draft["target"] = sel
		for t in targets:
			var td: Dictionary = t
			var key: String = "%d:%d" % [int(td["building_id"]), int(td["line"])]
			var tb: Button = _btn("%s%s" % [str(td["label"]), "" if bool(td["free"]) else " · occupé"], "primary" if key == sel else "secondary", func() -> void:
				_draft["target"] = key
				_rebuild())
			tb.disabled = not bool(td["free"])
			v.add_child(tb)
			if key == sel:
				max_qty = mini(max_qty, int(td["capacity_free"]))
				v.add_child(_lbl("Capacité libre dans ce commerce : %d" % int(td["capacity_free"]), 19, 11, UiTheme.A_SOFT))
	var fields := HBoxContainer.new()
	fields.add_theme_constant_override("separation", M.r(10))
	v.add_child(fields)
	var qv := VBoxContainer.new()
	qv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fields.add_child(qv)
	qv.add_child(_lbl("Quantité (max %d)" % maxi(max_qty, 0), 20, 11, UiTheme.A_SOFT))
	_qty_edit = _edit(str(_draft["qty"]), LineEdit.KEYBOARD_TYPE_NUMBER)
	_qty_edit.text_changed.connect(func(t: String) -> void:
		_draft["qty"] = t
		_update())
	var qvrow := HBoxContainer.new()
	qv.add_child(qvrow)
	qvrow.add_child(_qty_edit)
	var mx: Button = _btn("Tout", "secondary", func() -> void:
		_draft["qty"] = str(maxi(max_qty, 0))
		_rebuild())
	qvrow.add_child(mx)
	var pv := VBoxContainer.new()
	pv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fields.add_child(pv)
	pv.add_child(_lbl("Prix unitaire (ducats)", 20, 11, UiTheme.A_SOFT))
	_unit_edit = _edit(str(_draft["unit"]), LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL)
	_unit_edit.text_changed.connect(func(t: String) -> void:
		_draft["unit"] = t
		_update())
	var pvrow := HBoxContainer.new()
	pv.add_child(pvrow)
	pvrow.add_child(_unit_edit)
	var rb: Button = _btn("Au cours", "secondary", func() -> void:
		_draft["unit"] = cents_text(int(_info["ref_cents"]))
		_rebuild())
	pvrow.add_child(rb)
	_hint = _lbl("", 19, 11, UiTheme.A_SOFT)
	v.add_child(_hint)
	v.add_child(_lbl(str(ch.help), 18, 11, M.SOFT))
	if not str(_info.get("holders_text", "")).is_empty():
		v.add_child(_lbl("Par entrepôt · %s" % _info.holders_text, 17, 11, M.SOFT))
	_gross = _amount_row(summary, "Montant brut")
	_fees = _amount_row(summary, "Bonus du commerce" if is_shelf else "Frais de vente")
	summary.add_child(M.rule())
	summary.add_child(M.text("Net estimé", 17, M.SOFT))
	_total = _lbl("—", 30, 16, M.GOLD, true)
	summary.add_child(_total)
	_flow = _lbl("", 19, 11, M.SOFT)
	summary.add_child(_flow)
	_err = _lbl("", 19, 11, M.ORANGE)
	v.add_child(_err)
	var action := "Mettre en rayon" if is_shelf else "Publier l'annonce"
	if shell:
		shell.set_footer_visible(true)
		_go = shell.add_footer_button(action, "primary", _submit)
	else:
		_go = _btn(action, "primary", _submit)
		add_child(_go)
	_go.set_meta("tut", "publish")
	_update()


## Valide la saisie (stock, capacité, prix). Retourne {ok, msg, qty, unit}.
func validate() -> Dictionary:
	var ch: Dictionary = _channel(str(_draft["chan"]))
	var is_shelf: bool = str(ch["id"]) == "shelf"
	var max_qty: int = int(_info["stock"])
	var tgt: Dictionary = {}
	if not bool(ch.ok):
		return {"ok": false, "msg": str(ch.reason)}
	if is_shelf:
		var key: String = str(_draft.get("target", ""))
		for t in ch["targets"]:
			if "%d:%d" % [int((t as Dictionary)["building_id"]), int((t as Dictionary)["line"])] == key:
				tgt = t
		if tgt.is_empty() or not bool(tgt.free):
			return {"ok": false, "msg": "Choisis un rayon libre."}
		max_qty = mini(max_qty, int(tgt["capacity_free"]))
	var qt: String = str(_draft.get("qty", "")).strip_edges()
	if not qt.is_valid_int() or int(qt) <= 0:
		return {"ok": false, "msg": "Quantité : saisis un nombre entier positif."}
	var qty: int = int(qt)
	if qty > max_qty:
		return {"ok": false, "msg": "Quantité maximale : %d." % max_qty}
	var unit: int = parse_cents(str(_draft.get("unit", "")))
	if unit < 1:
		return {"ok": false, "msg": "Prix : saisis des ducats avec 2 décimales au plus (ex. 0,65)."}
	if unit > int(_info["max_unit"]):
		return {"ok": false, "msg": "Prix trop élevé : %s au maximum." % Money.format_short(int(_info["max_unit"]))}
	if is_shelf:
		var pmv: int = unit * 1000 / maxi(int(tgt["tol_ref_cents"]), 1)
		var rt: int = int(tgt["base_rate_milli"]) * _speed_pm(pmv) / 1000
		var cap_mh: int = int(_info.get("max_hours", 24)) * 1000
		if rt > 0 and int(ceil(float(qty) * 1000000.0 / float(rt))) > cap_mh:
			return {"ok": false, "msg": "Trop long (max %s) : %d au maximum." % [ProductionRules.real_text(ProductionRules.real_seconds(cap_mh, float(_info.get("tick_s", GameTime.SECONDS_PER_GAME_HOUR)))).replace(".", ","), cap_mh * rt / 1000000]}
	return {"ok": true, "msg": "", "qty": qty, "unit": unit, "target": tgt}


func _update() -> void:
	if _total == null:
		return
	var r: Dictionary = validate()
	var is_shelf: bool = str(_draft["chan"]) == "shelf"
	if bool(r["ok"]):
		var pm0: int
		var rate: int
		var rev_pm: int
		if is_shelf:
			var tg: Dictionary = r["target"]
			pm0 = int(r["unit"]) * 1000 / maxi(int(tg["tol_ref_cents"]), 1)
			rate = int(tg["base_rate_milli"]) * _speed_pm(pm0) / 1000
			rev_pm = int(tg["revenue_permille"])
		else:
			pm0 = int(r["unit"]) * 1000 / maxi(int(_info["ref_cents"]), 1)
			rate = int(_info["market_flow_milli"]) * int(_info["market_quality"]) / 1000 * _speed_pm(pm0) / 1000
			rev_pm = int(_info["market_revenue"])
		var gross := int(r["qty"]) * int(r["unit"])
		var settlement := TradeRules.settlement(get_node("/root/DataRegistry").ruleset, gross)
		var net := gross * rev_pm / 1000 if is_shelf else int(settlement.credit)
		_gross.text = Money.format_short(gross)
		_fees.text = Money.format_short(net - gross if is_shelf else -int(settlement.seller_fee))
		_total.text = Money.format_short(net)
		if rate > 0:
			var mh: int = int(ceil(float(int(r["qty"])) * 1000.0 * 1000.0 / float(rate)))   # millièmes d'heure de jeu pour tout écouler
			var real_t: String = ProductionRules.real_text(ProductionRules.real_seconds(mh, float(_info.get("tick_s", GameTime.SECONDS_PER_GAME_HOUR)))).replace(".", ",")
			_flow.text = "≈ %s u. / h · écoulé en ≈ %s" % [str(snappedf(float(rate) / 1000.0, 0.1)).replace(".", ","), real_t]
			_flow.add_theme_color_override("font_color", UiTheme.A_SOFT)
		else:
			_flow.text = "À ce prix plus personne n'achète : baisse-le pour écouler la quantité."
			_flow.add_theme_color_override("font_color", UiTheme.A_WARN)
		_err.text = ""
		var pm: int = int(r["unit"]) * 1000 / maxi(int(_info["ref_cents"]), 1)
		var diff: int = (pm - 1000) / 10
		var txt: String = "Cours %s · ton prix %s" % [str(_info["ref_text"]), "= au cours" if diff == 0 else "%+d %%" % diff]
		if not is_shelf:
			var chance: int = ListingRules.npc_chance_permille(pm)
			txt += " · " + ("se vendra très vite" if chance >= 600 else ("se vendra vite" if chance >= 330 else ("vente moyenne" if chance >= 140 else ("vente lente" if chance > 0 else "trop cher : personne n'achètera"))))
		else:
			txt += " · le bonus de vente s'ajoute à l'encaissement"
		_hint.text = txt
	else:
		_gross.text = "—"
		_fees.text = "—"
		_total.text = "—"
		_flow.text = ""
		_err.text = str(r["msg"])
		_hint.text = ""
	if not str(_info.get("error", "")).is_empty():
		_err.text = _info.error
	_err.visible = not _err.text.is_empty()
	_go.disabled = not bool(r.ok) or bool(_info.get("pending", false))
	if shell:
		shell.set_status("Envoi en cours…" if _info.get("pending", false) else ("%s unités · %s ducats / unité\nLe paiement intervient lors des ventes." % [_draft.qty, _draft.unit]))


func _submit() -> void:
	if bool(_info.get("pending", false)) or _go.disabled:
		return
	var r: Dictionary = validate()
	if not bool(r["ok"]):
		_update()
		return
	if str(_draft["chan"]) == "shelf":
		var t: Dictionary = r["target"]
		shelve_pressed.emit(str(_info["id"]), int(t["parcel_id"]), int(t["building_id"]), int(t["line"]), int(r["qty"]), int(r["unit"]))
	else:
		publish_pressed.emit(str(_info["id"]), int(r["qty"]), int(r["unit"]))


## Facteur de vitesse (‰) selon l'écart de prix : même table que le moteur (sales.json), fournie par main.gd.
func _speed_pm(ratio_permille: int) -> int:
	for step in _info.get("speed_steps", []):
		if ratio_permille <= int((step as Array)[0]):
			return int((step as Array)[1])
	return 0


## Barre d'avancement d'une vente : unités écoulées sur la quantité mise en vente.
func _sold_bar(sold: int, total: int) -> ProgressBar:
	var h: float = float(UiTheme.sp(6) if UiTheme.compact_mode() else 12)
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, h)
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.value = float(sold) / float(maxi(total, 1))
	var bg := StyleBoxFlat.new()
	bg.bg_color = UiTheme.NAVY_DARK
	bg.set_corner_radius_all(int(h / 2.0))
	var fill := StyleBoxFlat.new()
	fill.bg_color = UiTheme.A_ACTION
	fill.set_corner_radius_all(int(h / 2.0))
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	return bar


func _build_tracking(listings: Array, sales: Array) -> void:
	var comp: bool = UiTheme.compact_mode()
	add_child(_lbl("Suivi des ventes · %d en cours" % (listings.size() + sales.size()), 22, 13, UiTheme.A_ACTION, true))
	if listings.is_empty() and sales.is_empty():
		add_child(_lbl("Tes annonces et tes rayons de ce produit apparaîtront ici.", 19, 11, UiTheme.A_SOFT))
		return
	for l in listings:
		var d: Dictionary = l
		var card: PanelContainer = _card()
		add_child(card)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", UiTheme.sp(3) if comp else 6)
		card.add_child(v)
		v.add_child(ProductPortrait.caption(str(d.get("product_id", "")), _lbl("Marché · %s · %d encore proposés à %s / u." % [str(d.get("name", "")), int(d["qty"]), str(d["unit_text"])], 21, 12, UiTheme.A_TEXT, true), UiTheme.fs(40, 24)))
		v.add_child(_lbl("Vendu %d sur %d · encaissé %s · %s" % [int(d["sold"]), int(d["qty0"]), str(d["earned_text"]), str(d["left_text"])], 19, 11, UiTheme.A_SOFT))
		v.add_child(_sold_bar(int(d["sold"]), int(d["qty0"])))
		var rate_m: int = int(d.get("rate_milli", 0))
		v.add_child(_lbl("≈ %s u. / h · reste ≈ %s" % [str(snappedf(float(rate_m) / 1000.0, 0.1)).replace(".", ","), ProductionRules.duration_text(int(ceil(float(int(d["qty"])) * 1000000.0 / float(rate_m))))] if rate_m > 0 else "Écoulement nul à ce prix : baisse-le.", 19, 11, UiTheme.A_SOFT if rate_m > 0 else UiTheme.A_WARN))
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", UiTheme.sp(6) if comp else 10)
		v.add_child(row)
		var lid: int = int(d["id"])
		row.add_child(_btn("Retirer l'annonce", "secondary", func() -> void: cancel_listing_pressed.emit(lid)))
		row.add_child(_btn("Remettre en vente", "secondary", func() -> void: relist_pressed.emit(lid)))
	for s in sales:
		var d2: Dictionary = s
		var card2: PanelContainer = _card()
		add_child(card2)
		var v2 := VBoxContainer.new()
		v2.add_theme_constant_override("separation", UiTheme.sp(3) if comp else 6)
		card2.add_child(v2)
		v2.add_child(ProductPortrait.caption(str(d2.get("product_id", "")), _lbl("Rayon · %s · %s" % [str(d2.get("name", "")), str(d2["label"])], 21, 12, UiTheme.A_TEXT, true), UiTheme.fs(40, 24)))
		v2.add_child(_lbl("Vendu %d sur %d · reste %d à %s / u. · encaissé %s (bonus compris)" % [int(d2["sold"]), int(d2["qty0"]), int(d2["left"]), str(d2["unit_text"]), str(d2["earned_text"])], 19, 11, UiTheme.A_SOFT))
		v2.add_child(_sold_bar(int(d2["sold"]), int(d2["qty0"])))
		v2.add_child(_lbl(str(d2["speed_text"]), 19, 11, UiTheme.A_SOFT if bool(d2["speed_ok"]) else UiTheme.A_WARN))
		var row2 := HFlowContainer.new()
		row2.add_theme_constant_override("h_separation", UiTheme.sp(6) if comp else 10)
		v2.add_child(row2)
		var pidn: int = int(d2["parcel_id"])
		var ln: int = int(d2["line"])
		row2.add_child(_btn("Retirer du rayon", "secondary", func() -> void: cancel_sale_pressed.emit(pidn, int(d2.building_id), ln)))
		row2.add_child(_btn("Voir le rayon", "secondary", func() -> void: open_shelf_pressed.emit(pidn, int(d2.building_id), ln)))
