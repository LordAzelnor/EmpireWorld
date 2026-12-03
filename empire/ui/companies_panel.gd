class_name CompaniesPanel
extends Control
## Écran « Entreprises » : tes entreprises (bâtiments, état de production) et l'entrepôt de la
## société avec la vente des produits. Aucun état de jeu ici : il affiche le dictionnaire donné
## par main.gd (refresh) et émet des signaux.

signal closed()
signal sell_pressed(product_id: String)
signal locate_pressed(parcel_id: int)
signal sell_from_pressed(enterprise_id: int, product_id: String)   # vente lancée depuis l'entrepôt d'une entreprise

var _box: VBoxContainer
var _cash_label: Label
var _scroll: ScrollContainer
var _focus: Dictionary = {}          # {eid, product} : entrepôt et produit à mettre en évidence (recherche)
var _focus_nodes: Dictionary = {}    # eid -> carte de l'entrepôt


var _stocks_only: bool

func _init(stocks_only: bool = false) -> void:
	_stocks_only = stocks_only
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ModalBackdrop.new()
	dim.dismissed.connect(closed.emit)
	dim.color = Color(0.03, 0.06, 0.12, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.offset_top = UiTheme.modal_top()   # téléphone : sous la barre du haut
	add_child(center)
	var card := PanelContainer.new()
	dim.panel = card
	card.add_theme_stylebox_override("panel", UiTheme.panel(UiTheme.NAVY, 30))
	center.add_child(card)
	var outer := VBoxContainer.new()
	outer.custom_minimum_size = Vector2(UiTheme.modal_w(1100), 0)
	outer.add_theme_constant_override("separation", 14)
	card.add_child(outer)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	outer.add_child(top)
	top.add_child(UiIcon.make(UiIcon.Kind.FACTORY, 52))
	var title: Label = UiTheme.label("Mes stocks" if _stocks_only else "Entreprises et parcelles", UiTheme.fs(38, 18), UiTheme.GOLD, 8)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(title)
	_cash_label = UiTheme.label("", UiTheme.fs(30, 15), UiTheme.GOLD, 6)
	_cash_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(_cash_label)
	var close := Button.new()
	close.custom_minimum_size = Vector2.ONE * maxf(64, UiTheme.tap())
	UiTheme.style_button(close, UiTheme.RED, 20)
	var x: UiIcon = UiIcon.make(UiIcon.Kind.CLOSE, 36)
	x.position = (close.custom_minimum_size - x.custom_minimum_size) * 0.5
	close.add_child(x)
	close.set_meta("tut", "panel_close")
	close.pressed.connect(func() -> void: closed.emit())
	top.add_child(close)

	var scroll := ScrollContainer.new()
	_scroll = scroll
	UiTheme.touch_scroll(scroll)
	scroll.custom_minimum_size = Vector2(0, UiTheme.modal_h(560, 215))
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	_box = VBoxContainer.new()
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override("separation", 14)
	scroll.add_child(_box)
	UiTheme.mobile_fit(card)   # téléphone en paysage : texte lisible, boutons au format du doigt (sans effet sur grand écran)


## info = { cash_text, enterprises: [{name, family, color, parcel_count, buildings: [{name, status,
## ratio, parcel_id}]}], stock: [{id, name, qty, price_text, value_text}] }
func refresh(info: Dictionary) -> void:
	_cash_label.text = str(info.get("cash_text", ""))
	for c in _box.get_children():
		c.queue_free()
	_focus_nodes.clear()
	for e in info.get("enterprises", []):
		_box.add_child(_enterprise_stock(e) if _stocks_only else _enterprise_card(e))
	if not _stocks_only:
		_box.add_child(_stock_card(info.get("stock", [])))


## Ouvre l'entrepôt d'une entreprise : défile jusqu'à lui et met le produit en évidence (recherche « Ouvrir l'entrepôt »).
func focus_stock(eid: int, product_id: String) -> void:
	_focus = {"eid": eid, "product": product_id}
	await get_tree().process_frame
	await get_tree().process_frame
	if _focus_nodes.has(eid) and is_instance_valid(_focus_nodes[eid]) and _scroll != null:
		_scroll.scroll_vertical = int((_focus_nodes[eid] as Control).position.y)


func _card(color: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiTheme.box(color, 22, 5, color.darkened(0.5), false))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return p


func _enterprise_card(e: Dictionary) -> Control:
	var color: Color = e["color"]
	var card: PanelContainer = _card(color.darkened(0.35))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	card.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	head.add_child(UiIcon.make(UiIcon.family_kind(str(e["family_id"])), 40))
	var n: Label = UiTheme.label(str(e["name"]), 28, UiTheme.TEXT, 5)
	n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(n)
	head.add_child(UiTheme.chip("%d parcelle(s)" % int(e["parcel_count"]), color))
	var buildings: Array = e["buildings"]
	if buildings.is_empty():
		v.add_child(UiTheme.label("Aucun bâtiment : choisis une de tes parcelles sur la carte et construis.", 20, UiTheme.TEXT_SOFT, 3))
	for b in buildings:
		var bd: Dictionary = b
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		v.add_child(row)
		row.add_child(UiIcon.make(UiIcon.Kind.HAMMER, 30))
		var bn: Label = UiTheme.label("%s · niveau %d" % [str(bd["name"]), int(bd["level"])], 24, UiTheme.TEXT, 4)
		bn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(bn)
		row.add_child(UiTheme.label("Parcelle n° %d" % int(bd["parcel_id"]), 18, UiTheme.TEXT_SOFT, 3))
		row.add_child(_see_button(int(bd["parcel_id"])))
		for ln in bd["lines"]:
			v.add_child(_line_row(ln))
	for bp in e.get("bare", []):
		var bpd: Dictionary = bp
		var row2 := HBoxContainer.new()
		row2.add_theme_constant_override("separation", 12)
		v.add_child(row2)
		row2.add_child(UiIcon.make(UiIcon.Kind.PIN, 30))
		var bl: Label = UiTheme.label("%s · terrain nu" % str(bpd["name"]), 22, UiTheme.TEXT_SOFT, 4)
		bl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row2.add_child(bl)
		row2.add_child(_see_button(int(bpd["parcel_id"])))
	v.add_child(_enterprise_stock(e))
	return card


## Entrepôt propre à l'entreprise : ses produits et sa capacité par produit.
func _enterprise_stock(e: Dictionary) -> Control:
	var eid: int = int(e["id"])
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.NAVY_DARK, 14, 3, UiTheme.OUTLINE, false))
	_focus_nodes[eid] = box
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	box.add_child(v)
	var stock: Array = e.get("stock", [])
	v.add_child(UiTheme.label("%s · capacité %d par produit" % [str(e.name), int(e.get("capacity", 0))], UiTheme.fs(20, 14), UiTheme.GOLD, 4))
	if stock.is_empty():
		v.add_child(UiTheme.label("Vide : la production de cette entreprise y arrive unité par unité.", UiTheme.fs(18, 12), UiTheme.TEXT_SOFT, 3))
	for sv in stock:
		var sd: Dictionary = sv
		var hl: bool = int(_focus.get("eid", -1)) == eid and str(_focus.get("product", "")) == str(sd["id"])
		var row := HBoxContainer.new()
		row.name = "stock_%d_%s" % [eid, str(sd["id"])]
		row.add_theme_constant_override("separation", 12)
		var holder: Control = row
		if hl:
			var pc := PanelContainer.new()
			pc.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.GOLD.darkened(0.6), 10, 3, UiTheme.GOLD, false))
			pc.add_child(row)
			holder = pc
		v.add_child(holder)
		var nl: Label = UiTheme.label("%s × %d" % [str(sd["name"]), int(sd["qty"])], UiTheme.fs(22, 14), UiTheme.GOLD if hl else UiTheme.TEXT, 4)
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nl)
		row.add_child(UiTheme.label("%s l'unité" % str(sd["price_text"]), UiTheme.fs(18, 12), UiTheme.TEXT_SOFT, 3))
		var sell := Button.new()
		sell.custom_minimum_size = Vector2(160, maxf(48, UiTheme.tap()))
		UiTheme.style_button(sell, UiTheme.GREEN, 14)
		sell.text = "Vendre"
		sell.add_theme_font_size_override("font_size", UiTheme.fs(20, 14))
		var spid: String = str(sd["id"])
		sell.pressed.connect(func() -> void: sell_from_pressed.emit(eid, spid))
		sell.set_meta("tut", "sell_product")
		row.add_child(sell)
	return box


## Une ligne de production du bâtiment : produit en cours, avancement, ou cadenas avec la condition de déblocage.
func _line_row(ln: Dictionary) -> Control:
	var panel := PanelContainer.new()
	var locked: bool = bool(ln["locked"])
	panel.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.NAVY_DARK.darkened(0.25) if locked else UiTheme.NAVY_DARK, 14, 3, UiTheme.OUTLINE, false))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	panel.add_child(row)
	row.add_child(UiIcon.make(UiIcon.Kind.LOCK if locked else UiIcon.Kind.GEAR, 28))
	var nm: Label = UiTheme.label("Ligne %d" % (int(ln["index"]) + 1), 20, UiTheme.TEXT_SOFT if locked else UiTheme.GOLD, 4)
	nm.custom_minimum_size = Vector2(90, 0)
	row.add_child(nm)
	if locked:
		var lt: Label = UiTheme.label("Verrouillée · débloquée au niveau %d du bâtiment" % int(ln["unlock_level"]), 19, UiTheme.TEXT_SOFT, 3)
		lt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lt)
		return panel
	var pl: Label = UiTheme.label(str(ln["product"]), 21, UiTheme.TEXT, 4)
	pl.custom_minimum_size = Vector2(250, 0)
	row.add_child(pl)
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(200, 16)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.value = float(ln["ratio"])
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTheme.NAVY
	sb.set_corner_radius_all(8)
	var fb := StyleBoxFlat.new()
	fb.bg_color = UiTheme.GREEN if bool(ln["running"]) else UiTheme.ORANGE
	fb.set_corner_radius_all(8)
	bar.add_theme_stylebox_override("background", sb)
	bar.add_theme_stylebox_override("fill", fb)
	row.add_child(bar)
	var st: Label = UiTheme.label(str(ln["status"]), 18, UiTheme.GREEN if bool(ln["running"]) else UiTheme.TEXT_SOFT, 3)
	st.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(st)
	return panel


func _see_button(parcel_id: int) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(140, 54)
	UiTheme.style_button(b, UiTheme.BLUE, 16)
	b.text = "Voir"
	b.add_theme_font_size_override("font_size", 20)
	b.pressed.connect(func() -> void: locate_pressed.emit(parcel_id))
	return b


func _stock_card(stock: Array) -> Control:
	var card: PanelContainer = _card(UiTheme.NAVY_DARK)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	card.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	head.add_child(UiIcon.make(UiIcon.Kind.COINS, 40))
	head.add_child(UiTheme.label("Disponible au total (toutes les entreprises)", 28, UiTheme.GOLD, 5))
	if stock.is_empty():
		v.add_child(UiTheme.label("Vide pour l'instant : la production arrive dès la première unité terminée.", 20, UiTheme.TEXT_SOFT, 3))
	for s in stock:
		var sd: Dictionary = s
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		v.add_child(row)
		var name_l: Label = UiTheme.label(str(sd["name"]), 24, UiTheme.TEXT, 4)
		name_l.custom_minimum_size = Vector2(200, 0)
		row.add_child(name_l)
		var qty: Label = UiTheme.label("× %d" % int(sd["qty"]), 24, UiTheme.GOLD, 4)
		qty.custom_minimum_size = Vector2(130, 0)
		row.add_child(qty)
		var price: Label = UiTheme.label("%s l'unité" % str(sd["price_text"]), 20, UiTheme.TEXT_SOFT, 3)
		price.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		price.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if str(sd.get("detail", "")) != "":
			price.text += "  ·  " + str(sd["detail"])
			price.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(price)
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(260, 56)
		UiTheme.style_button(btn, UiTheme.GREEN, 18)
		btn.text = "Vendre · %s" % str(sd["value_text"])
		btn.add_theme_font_size_override("font_size", 22)
		btn.disabled = int(sd["qty"]) <= 0
		var pid: String = str(sd["id"])
		btn.pressed.connect(func() -> void: sell_pressed.emit(pid))
		row.add_child(btn)
	return card
