class_name MarketPanel
extends Control
## Écran « Marché » entre joueurs, en deux onglets : produits et employés (cartes).
## À gauche, les offres des autres vendeurs ; à droite, ce que tu peux vendre et tes annonces.
## Affichage pur : main.gd fournit les données (refresh) et traite les signaux.

const BlueprintPaper := preload("res://empire/ui/blueprint_paper.gd")

signal closed()
signal buy_pressed(listing_id: int, qty: int)
signal sell_product_pressed(product_id: String)
signal sell_employee_pressed(employee_id: int)
signal cancel_pressed(listing_id: int)
signal relist_pressed(listing_id: int)


class Sparkline extends Control:
	var values: PackedFloat32Array = PackedFloat32Array()
	var color: Color = UiTheme.GREEN

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(UiTheme.NAVY_DARK, 0.9))
		if values.size() < 2:
			return
		var lo: float = values[0]
		var hi: float = values[0]
		for v in values:
			lo = minf(lo, v)
			hi = maxf(hi, v)
		var span: float = maxf(hi - lo, 0.0001)
		var pts := PackedVector2Array()
		for i in values.size():
			var x: float = 4.0 + (size.x - 8.0) * float(i) / float(values.size() - 1)
			var y: float = size.y - 6.0 - (size.y - 12.0) * (values[i] - lo) / span
			pts.append(Vector2(x, y))
		var area := PackedVector2Array(pts)
		area.append(Vector2(pts[pts.size() - 1].x, size.y))
		area.append(Vector2(pts[0].x, size.y))
		draw_colored_polygon(area, Color(color, 0.22))
		draw_polyline(pts, color, 2.5, true)
		draw_circle(pts[pts.size() - 1], 4.0, color)


var tab: String = "products"
var _info: Dictionary = {}
var _tab_products: Button
var _tab_employees: Button
var _cash_label: Label
var _left_title: Label
var filter: String = ""
var sort_mode: String = "cat"
var search: String = ""
var _search_edit: LineEdit
var _bar_holder: VBoxContainer
var _sort_btn: Button
var _left: VBoxContainer
var _right: VBoxContainer


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ModalBackdrop.new()
	dim.dismissed.connect(closed.emit)
	dim.color = Color(0.03, 0.06, 0.12, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var compact := UiTheme.compact_mode()
	var center: Container = MarginContainer.new() if compact else CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.offset_top = UiTheme.modal_top()   # téléphone : sous la barre du haut
	if compact:
		center.offset_left = ChatDock.tab_target().x + UiTheme.sp(3) if UiTheme.window_size().aspect() > 1 else UiTheme.sp(8)
		center.offset_right = -UiTheme.sp(8)
		center.offset_bottom = -UiTheme.sp(4)
	add_child(center)
	var card := PanelContainer.new()
	dim.panel = card
	card.add_theme_stylebox_override("panel", UiTheme.panel(UiTheme.NAVY, 30))
	center.add_child(card)
	var outer := VBoxContainer.new()
	outer.custom_minimum_size.x = 0 if compact else UiTheme.modal_w(1240)
	outer.add_theme_constant_override("separation", 12)
	card.add_child(outer)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	outer.add_child(top)
	top.add_child(UiIcon.make(UiIcon.Kind.COINS, 52))
	var title: Label = UiTheme.label("Marché", 38, UiTheme.TEXT, 8)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(title)
	_tab_products = _tab_button("Produits", "products")
	top.add_child(_tab_products)
	_tab_employees = _tab_button("Employés", "employees")
	_tab_employees.set_meta("tut", "market_employees")
	top.add_child(_tab_employees)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(spacer)
	_cash_label = UiTheme.label("", 28, UiTheme.GOLD, 6)
	_cash_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(_cash_label)
	var close := Button.new()
	close.custom_minimum_size = Vector2(64, 64)
	UiTheme.style_button(close, UiTheme.RED, 20)
	var x: UiIcon = UiIcon.make(UiIcon.Kind.CLOSE, 36)
	x.position = Vector2(14, 12)
	close.add_child(x)
	close.set_meta("tut", "panel_close")
	close.pressed.connect(func() -> void: closed.emit())
	top.add_child(close)

	_bar_holder = VBoxContainer.new()
	outer.add_child(_bar_holder)

	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 18)
	outer.add_child(cols)
	var lv := VBoxContainer.new()
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lv.add_theme_constant_override("separation", 8)
	cols.add_child(lv)
	var head := HBoxContainer.new()
	lv.add_child(head)
	_left_title = UiTheme.label("", 24, UiTheme.TEXT, 5)
	_left_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head.add_child(_left_title)
	_search_edit = LineEdit.new()
	_search_edit.placeholder_text = "Rechercher…"
	_search_edit.custom_minimum_size = Vector2(260, 44)
	_search_edit.add_theme_font_size_override("font_size", 20)
	_search_edit.clear_button_enabled = true
	_search_edit.text_changed.connect(func(t: String) -> void:
		search = t.strip_edges().to_lower()
		_render_lists())
	head.add_child(_search_edit)
	_sort_btn = Button.new()
	_sort_btn.custom_minimum_size = Vector2(250, 44)
	UiTheme.style_button(_sort_btn, UiTheme.PURPLE, 14)
	_sort_btn.add_theme_font_size_override("font_size", 18)
	_sort_btn.pressed.connect(func() -> void:
		sort_mode = {"cat": "price_asc", "price_asc": "price_desc", "price_desc": "name", "name": "best", "best": "cat"}[sort_mode]
		_render())
	head.add_child(_sort_btn)
	var ls := ScrollContainer.new()
	UiTheme.touch_scroll(ls)
	ls.custom_minimum_size.y = 0 if compact else 500
	ls.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ls.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lv.add_child(ls)
	_left = VBoxContainer.new()
	_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left.add_theme_constant_override("separation", 10)
	ls.add_child(_left)

	var rs := ScrollContainer.new()
	UiTheme.touch_scroll(rs)
	rs.custom_minimum_size = Vector2(UiTheme.view_size().x * 0.33 if compact else 500.0, 0.0 if compact else 530.0)
	rs.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	cols.add_child(rs)
	_right = VBoxContainer.new()
	_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right.add_theme_constant_override("separation", 10)
	rs.add_child(_right)
	BlueprintPaper.illustration(rs, _right, BlueprintPaper.QUAY)
	UiTheme.mobile_fit(card)   # téléphone en paysage : texte lisible, boutons au format du doigt (sans effet sur grand écran)


func _tab_button(text: String, id: String) -> Button:
	var b := Button.new()
	UiTheme.atlas_button(b, "secondary", 56, 20)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.text = text
	b.pressed.connect(func() -> void: set_tab(id))
	return b


func set_tab(t: String) -> void:
	tab = t
	_render()


## info : {cash_text, offers_products, offers_employees, stock, team, my_listings}
## (voir main.gd `_market_info` pour le détail des dictionnaires).
func refresh(info: Dictionary) -> void:
	_info = info
	_render()


func _in_filter(d: Dictionary) -> bool:
	if filter == "manager" and int(d.get("manager_level", 0)) <= 0:
		return false
	if search != "":
		var hay: String = "%s %s %s %s" % [str(d.get("name", d.get("title", ""))), str(d.get("seller", "")), str(d.get("spec_name", "")), str(d.get("skills_text", ""))]
		if not hay.to_lower().contains(search):
			return false
	return filter == "" or filter == "manager" or str(d.get("family", "")) == filter


## Tri : par catégorie (ordre des familles, puis nom) ou par prix.
func _sorted(list: Array, price_key: String) -> Array:
	var order: Array = []
	for f in _info.get("filters", []):
		order.append(str((f as Dictionary)["id"]))
	var out: Array = list.filter(_in_filter)
	match sort_mode:
		"price_asc":
			out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a[price_key]) < int(b[price_key]))
		"price_desc":
			out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a[price_key]) > int(b[price_key]))
		"name":
			out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a.get("name", "")) < str(b.get("name", "")))
		"best":
			# produits : plus grosse quantité d'abord ; employés : plus forte valeur (rareté, compétences) d'abord
			out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return int(b.get("qty", b.get("value_cents", 0))) < int(a.get("qty", a.get("value_cents", 0))))
		_:
			out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				var fa: int = order.find(str(a.get("family", "")))
				var fb: int = order.find(str(b.get("family", "")))
				return fa < fb if fa != fb else str(a.get("name", "")) < str(b.get("name", "")))
	return out


func _render() -> void:
	_cash_label.text = str(_info.get("cash_text", ""))
	UiTheme.tab_face(_tab_products, tab == "products")
	UiTheme.tab_face(_tab_employees, tab == "employees")
	_sort_btn.text = {"cat": "Tri : catégorie", "price_asc": "Tri : prix ▲", "price_desc": "Tri : prix ▼", "name": "Tri : nom A-Z", "best": "Tri : quantité / niveau"}[sort_mode]
	for c in _bar_holder.get_children():
		c.queue_free()
	var bar_filters: Array = (_info.get("filters", []) as Array).duplicate()
	if tab == "employees":
		bar_filters.append({"id": "manager", "name": "Managers", "color": UiTheme.GOLD})
	elif filter == "manager":
		filter = ""
	_bar_holder.add_child(FilterBar.build(bar_filters, filter, func(id: String) -> void:
		filter = id
		_render()))
	_render_lists()


func _render_lists() -> void:
	for c in _left.get_children():
		c.queue_free()
	for c in _right.get_children():
		c.queue_free()
	var mine: Array = []
	for l in _info.get("my_listings", []):
		if str((l as Dictionary)["kind"]) == ("product" if tab == "products" else "employee") and _in_filter(l):
			mine.append(l)
	if tab == "products":
		var offers: Array = _sorted(_info.get("offers_products", []), "price_cents")
		_left_title.text = "Offres des autres joueurs (%d)" % offers.size()
		if offers.is_empty():
			_left.add_child(UiTheme.label("Aucune offre dans cette catégorie pour l'instant : le marché se renouvelle chaque jour.", 20, UiTheme.TEXT_SOFT, 3))
		for o in offers:
			_left.add_child(_product_offer(o))
		_right.add_child(UiTheme.label("Mon stock · à vendre", 24, UiTheme.GOLD, 5))
		var stock: Array = _sorted(_info.get("stock", []), "price_cents")
		if stock.is_empty():
			_right.add_child(UiTheme.label("Rien à vendre dans cette catégorie.", 19, UiTheme.TEXT_SOFT, 3))
		for s in stock:
			_right.add_child(_stock_row(s))
	else:
		var offers_e: Array = _sorted(_info.get("offers_employees", []), "price_cents")
		_left_title.text = "Employés à vendre (%d)" % offers_e.size()
		if offers_e.is_empty():
			_left.add_child(UiTheme.label("Personne dans cette catégorie : de nouvelles cartes arrivent chaque jour.", 20, UiTheme.TEXT_SOFT, 3))
		for o in offers_e:
			_left.add_child(_employee_offer(o))
		_right.add_child(UiTheme.label("Mon équipe · %s" % str(_info.get("count_text", "")), 24, UiTheme.GOLD, 5))
		for e in _sorted(_info.get("team", []), "value_cents"):
			_right.add_child(_team_row(e))
	_right.add_child(UiTheme.label("Mes annonces (%d)" % mine.size(), 24, UiTheme.GOLD, 5))
	if mine.is_empty():
		_right.add_child(UiTheme.label("Aucune annonce en cours.", 19, UiTheme.TEXT_SOFT, 3))
	for l in mine:
		_right.add_child(_my_listing_row(l))


func _card(color: Color = UiTheme.NAVY_DARK) -> PanelContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiTheme.box(color, 20, 5, UiTheme.OUTLINE, false))
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return card


func _btn(text: String, color: Color, w: float, h: float, cb: Callable, fs: int = 19) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(w, h)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UiTheme.style_button(b, color, 16)
	b.text = text
	b.add_theme_font_size_override("font_size", fs)
	b.pressed.connect(cb)
	return b


func _delta_chip(pct: float, suffix: String) -> Control:
	var good: bool = pct <= 0.0
	var txt: String = "= cours" if absf(pct) < 0.5 else "%s %d %% %s" % ["−" if pct < 0 else "+", int(round(absf(pct))), suffix]
	return UiTheme.chip(txt, UiTheme.GREEN if good else (UiTheme.ORANGE if pct < 15.0 else UiTheme.RED), 16)


## o : {listing_id, name, seller, qty, unit_text, total_text, delta_pct, affordable, qty_buy_small, small_text}
func _product_offer(o: Dictionary) -> Control:
	var card: PanelContainer = _card()
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	card.add_child(h)
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(250, 0)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(left)
	var product_name := UiTheme.label(str(o["name"]), 28, UiTheme.TEXT, 5)
	product_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	product_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(ProductPortrait.caption(str(o.get("product", "")), product_name, 64))
	var seller := UiTheme.label("%s · %d en vente" % [str(o["seller"]), int(o["qty"])], 17, UiTheme.TEXT_SOFT, 3)
	seller.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(seller)
	left.add_child(UiTheme.label(str(o.get("left_text", "")), 15, UiTheme.TEXT_SOFT, 2))
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(mid)
	mid.add_child(UiTheme.label(str(o["unit_text"]) + " / u.", 28, UiTheme.GOLD, 5))
	mid.add_child(_delta_chip(float(o["delta_pct"]), "vs cours"))
	var lot := UiTheme.label("Lot · " + str(o.get("quote", "")), 17, UiTheme.TEXT_SOFT)
	lot.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mid.add_child(lot)
	if int(o.qty) > 10:
		var ten := UiTheme.label("10 unités · " + str(o.get("small_quote", "")), 17, UiTheme.TEXT_SOFT)
		ten.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		mid.add_child(ten)
	var btns := VBoxContainer.new()
	btns.add_theme_constant_override("separation", 6)
	h.add_child(btns)
	var lid: int = int(o["listing_id"])
	var b_all: Button = _btn("Tout · %s" % str(o["total_text"]), UiTheme.GREEN if bool(o["affordable"]) else UiTheme.GREY, 250, 50, func() -> void: buy_pressed.emit(lid, int(o["qty"])))
	b_all.disabled = not bool(o["affordable"])
	btns.add_child(b_all)
	var small: int = mini(10, int(o["qty"]))
	if int(o["qty"]) > 10:
		var b10: Button = _btn("Acheter 10 · %s" % str(o["small_text"]), UiTheme.BLUE, 250, 42, func() -> void: buy_pressed.emit(lid, small), 17)
		b10.disabled = not bool(o["small_affordable"])
		btns.add_child(b10)
	return card


func _grade_text(e: Dictionary) -> String:
	return "Rang %s · Formation niv. %d" % [str(e.rarity), int(e.train_level)]


## e : carte employé (voir main.gd `_employee_card`) + {listing_id, seller, price_text, delta_pct, affordable}
func _employee_offer(e: Dictionary) -> Control:
	var compact := UiTheme.compact_mode()
	var card: PanelContainer = _card()
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	card.add_child(h)
	h.add_child(EmployeePortrait.make(e, 80))
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(info)
	var line := HFlowContainer.new()
	line.add_theme_constant_override("h_separation", 10)
	info.add_child(line)
	line.add_child(UiTheme.label(str(e["name"]), 26, UiTheme.TEXT, 5))
	line.add_child(UiTheme.chip(str(e["spec_name"]), e["spec_color"], 16))
	if int(e.get("manager_level", 0)) > 0:
		line.add_child(UiTheme.chip("Manager niv. %d" % int(e["manager_level"]), UiTheme.GOLD, 16))
	info.add_child(UiTheme.label("%d ans · %s" % [int(e.age), _grade_text(e)], 18, UiTheme.TEXT_SOFT, 3))
	var skills := UiTheme.label(str(e["skills_text"]), 18, UiTheme.TEXT_SOFT, 3)
	skills.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(skills)
	if int(e.get("manager_level", 0)) > 0:
		var bonus := UiTheme.label(str(e["bonus_text"]), 17, UiTheme.GOLD, 3)
		bonus.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(bonus)
	var seller := UiTheme.label("%s · %s · %s" % [str(e["wage_text"]), str(e["seller"]), str(e.get("left_text", ""))], 17, UiTheme.TEXT_SOFT, 3)
	seller.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(seller)
	var pr := VBoxContainer.new()
	pr.custom_minimum_size = Vector2(190, 0)
	h.add_child(pr)
	pr.add_child(UiTheme.label(str(e["price_text"]), 28, UiTheme.GOLD, 5))
	pr.add_child(_delta_chip(float(e["delta_pct"]), "vs valeur"))
	var lid: int = int(e["listing_id"])
	var action := "Société niv. %d" % int(e.required_level) if e.has("required_level") else "Acheter"
	var buy: Button = _btn(action, UiTheme.GREEN if bool(e["affordable"]) else UiTheme.GREY, 150, 56, func() -> void: buy_pressed.emit(lid, 1), 21)
	if bool(e["affordable"]):
		buy.set_meta("tut", "hire")
	buy.disabled = not bool(e["affordable"])
	if compact:
		pr.add_child(buy)
	else:
		h.add_child(buy)
	return card


## s : {id, name, qty, price_text, change_pct, hist}
func _stock_row(s: Dictionary) -> Control:
	var card: PanelContainer = _card()
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	card.add_child(h)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(left)
	var name_label := UiTheme.label("%s  × %d" % [str(s.name), int(s.qty)], 24, UiTheme.TEXT, 5)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(ProductPortrait.caption(str(s.id), name_label, 46))
	var avail: String = "Disponible au total : %d" % int(s["qty"])
	if str(s.get("detail", "")) != "":
		avail += "\n" + str(s["detail"])
	var al: Label = UiTheme.label(avail, 16, UiTheme.TEXT_SOFT, 3)
	al.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	al.custom_minimum_size = Vector2(200, 0)
	left.add_child(al)
	var pct: float = float(s["change_pct"])
	var rate := UiTheme.label("Cours %s %s %.1f %%" % [str(s["price_text"]), "▲" if pct >= 0.0 else "▼", absf(pct)], 17, UiTheme.GREEN if pct >= 0.0 else UiTheme.RED, 3)
	rate.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(rate)
	var spark := Sparkline.new()
	spark.custom_minimum_size = Vector2(110, 52)
	spark.values = s["hist"]
	spark.color = UiTheme.GREEN if pct >= 0.0 else UiTheme.RED
	h.add_child(spark)
	var pid: String = str(s["id"])
	var sell_btn: Button = _btn("Vendre", UiTheme.ORANGE, 118, 52, func() -> void: sell_product_pressed.emit(pid), 20)
	sell_btn.set_meta("tut", "sell_product")
	h.add_child(sell_btn)
	spark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card.gui_input.connect(func(ev: InputEvent) -> void:   # toucher le produit ouvre sa fiche « Stock et ventes »
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			sell_product_pressed.emit(pid))
	return card


func _team_row(e: Dictionary) -> Control:
	var card: PanelContainer = _card()
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	card.add_child(h)
	h.add_child(EmployeePortrait.make(e, 64))
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(left)
	left.add_child(UiTheme.label(str(e["name"]), 22, UiTheme.TEXT, 4))
	var role := "Manager · " if int(e.manager_level) > 0 else ""
	var summary := UiTheme.label("%s%s · %s\n%s" % [role, str(e.spec_name), str(e.value_text), _grade_text(e)], 16, UiTheme.TEXT_SOFT, 3)
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(summary)
	var id: int = int(e["id"])
	h.add_child(_btn("Vendre", UiTheme.ORANGE, 118, 50, func() -> void: sell_employee_pressed.emit(id), 20))
	return card


## l : {listing_id, kind, title, detail, price_text, delta_pct}
func _my_listing_row(l: Dictionary) -> Control:
	var card: PanelContainer = _card(UiTheme.NAVY_LIGHT.darkened(0.45))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	card.add_child(h)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(left)
	var title := UiTheme.label(str(l.title), 21, UiTheme.TEXT, 4)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(ProductPortrait.caption(str(l.get("product", "")), title, 46) if l.kind == "product" else title)
	var description := str(l.detail)
	if l.kind == "employee":
		var role := "Manager · " if int(l.manager_level) > 0 else ""
		description = "%s%s · %s" % [role, str(l.spec_name), _grade_text(l)]
	var detail := UiTheme.label("%s · %s" % [str(l.price_text), description], 16, UiTheme.GOLD, 3)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(detail)
	left.add_child(UiTheme.label(str(l.get("left_text", "")), 15, UiTheme.ORANGE if int(l.get("hours_left", 99)) <= 12 else UiTheme.TEXT_SOFT, 2))
	var lid: int = int(l["listing_id"])
	h.add_child(_btn("Prix", UiTheme.BLUE, 90, 46, func() -> void: relist_pressed.emit(lid), 18))
	h.add_child(_btn("Retirer", UiTheme.GREY, 118, 46, func() -> void: cancel_pressed.emit(lid), 18))
	return card
