class_name CompaniesPanel
extends Control
## Écran « Entreprises » : tes entreprises (bâtiments, état de production) et l'entrepôt de la
## société avec la vente des produits. Aucun état de jeu ici : il affiche le dictionnaire donné
## par main.gd (refresh) et émet des signaux.

const BlueprintPaper := preload("res://empire/ui/blueprint_paper.gd")

signal closed()
signal sell_pressed(product_id: String)
signal locate_pressed(parcel_id: int)
signal sell_from_pressed(enterprise_id: int, product_id: String)   # vente lancée depuis l'entrepôt d'une entreprise

var _box: VBoxContainer
var _cash_label: Label
var _scroll: ScrollContainer
var _focus: Dictionary = {}          # {eid, product} : entrepôt et produit à mettre en évidence (recherche)
var _focus_nodes: Dictionary = {}    # eid -> carte de l'entrepôt


signal tab_requested(tab: String)
signal inventory_requested(eid: int, product: String)

var finance: bool
var tab := ""
var report: FinanceReport
var _employees: EmployeesPanel
var _tabs: Dictionary = {}
var _positions := {}
var _info: Dictionary = {}
var _body := VBoxContainer.new()

func _init(is_finance: bool = false) -> void:
	finance = is_finance
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ModalBackdrop.new()
	dim.dismissed.connect(closed.emit)
	dim.color = Color(0.03, 0.06, 0.12, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.offset_top = UiTheme.modal_top()
	add_child(center)
	var card := PanelContainer.new()
	dim.panel = card
	card.add_theme_stylebox_override("panel", UiTheme.a_box(UiTheme.A_PANEL, UiTheme.A_BORDER, 0, 3, UiTheme.sp(6)))
	center.add_child(card)
	var outer := VBoxContainer.new()
	var dims := UiTheme.window_size()
	outer.custom_minimum_size.x = UiTheme.sp(clampf(dims.x - 156, 250, 760)) if UiTheme.compact_mode() and dims.x > dims.y else UiTheme.modal_w(1150)
	outer.add_theme_constant_override("separation", UiTheme.sp(4))
	card.add_child(outer)
	var top := HBoxContainer.new()
	outer.add_child(top)
	top.add_child(UiIcon.make(UiIcon.Kind.CHART if finance else UiIcon.Kind.FACTORY, UiTheme.fs(48, 20)))
	var title := UiTheme.a_label("Finance" if finance else "Entreprises", UiTheme.fs(32, 14), UiTheme.TEXT, true)
	top.add_child(title)
	var group := ButtonGroup.new()
	var tabs := {"evolution":"Évolution", "stocks":"Mes stocks"} if finance else {"companies":"Entreprises", "employees":"Employés"}
	for key: String in tabs:
		var b := Button.new()
		b.text = tabs[key]
		b.toggle_mode = true
		b.button_group = group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UiTheme.management_tab(b)
		b.pressed.connect(func() -> void: tab_requested.emit(key))
		if key == "stocks":
			b.set_meta("tut", "tab_stocks")
		_tabs[key] = b
		top.add_child(b)
	var close := Button.new()
	close.accessibility_name = "Fermer"
	close.text = "×"
	close.custom_minimum_size.x = UiTheme.tap()
	UiTheme.atlas_button(close, "secondary", UiTheme.tap(), UiTheme.fs(26, 16))
	close.alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.set_meta("tut", "panel_close")
	close.pressed.connect(closed.emit)
	top.add_child(close)
	_scroll = ScrollContainer.new()
	UiTheme.touch_scroll(_scroll)
	_scroll.custom_minimum_size.y = UiTheme.sp(clampf(dims.y - 135, 120, 330)) if UiTheme.compact_mode() else 620.0
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(_scroll)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_body)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 14)
	_body.add_child(_box)
	if not finance:
		BlueprintPaper.illustration(_scroll, _body, BlueprintPaper.WORKS, _box)
	_cash_label = UiTheme.a_label("", UiTheme.fs(24, 13), UiTheme.GOLD)
	_body.add_child(_cash_label)
	_body.move_child(_cash_label, 0)
	if finance:
		report = FinanceReport.new()
		_body.add_child(report)
	select_tab("evolution" if finance else "companies")
	UiTheme.mobile_fit(_box)

func attach_employees(page: EmployeesPanel) -> void:
	_employees = page
	_body.add_child(page)
	page.visible = tab == "employees"

func select_tab(id: String) -> void:
	if not _tabs.has(id) or tab == id:
		return
	_positions[tab] = _scroll.scroll_vertical
	tab = id
	(_tabs[id] as Button).set_pressed_no_signal(true)
	_box.visible = tab in ["companies", "stocks"]
	_cash_label.visible = tab == "companies"
	if report != null:
		report.visible = tab == "evolution"
	if _employees != null:
		_employees.visible = tab == "employees"
	_scroll.set_deferred("scroll_vertical", int(_positions.get(tab, 0)))

## info = { cash_text, enterprises: [{name, family, color, parcel_count, buildings: [{name, status,
## ratio, parcel_id}]}], stock: [{id, name, qty, price_text, value_text}] }
func refresh(info: Dictionary) -> void:
	_cash_label.text = str(info.get("cash_text", ""))
	if _info == info:
		return
	_info = info.duplicate(true)
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	_focus_nodes.clear()
	for e in info.get("enterprises", []):
		_box.add_child(_enterprise_stock(e) if finance else _enterprise_card(e))
	if finance:
		_box.add_child(_stock_card(info.get("stock", [])))


## Ouvre l'entrepôt d'une entreprise : défile jusqu'à lui et met le produit en évidence (recherche « Ouvrir l'entrepôt »).
func focus_stock(eid: int, product_id: String) -> void:
	_focus = {"eid": eid, "product": product_id}
	var saved := _info
	_info = {}
	refresh(saved)
	await get_tree().process_frame
	await get_tree().process_frame
	if is_inside_tree() and _focus_nodes.has(eid):
		var target := (_focus_nodes[eid] as Control).find_child("stock_%d_%s" % [eid,product_id], true, false)
		_scroll.ensure_control_visible(target if target is Control else _focus_nodes[eid])


func focus_company(eid: int) -> void:
	await get_tree().process_frame
	var card := _box.get_node_or_null("Company%d" % eid)
	if card:
		_scroll.ensure_control_visible(card)

func _card(color: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiTheme.box(color, 22, 5, color.darkened(0.5), false))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return p


func _enterprise_card(e: Dictionary) -> Control:
	var color: Color = e["color"]
	var card: PanelContainer = _card(UiTheme.NAVY_LIGHT)
	card.name = "Company%d" % int(e.id)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	card.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	head.add_child(UiIcon.make(UiIcon.family_kind(str(e["family_id"])), 40))
	var n: Label = UiTheme.label(str(e["name"]), 28, UiTheme.TEXT, 5)
	n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(n)
	var count_chip := UiTheme.chip("%d parcelle(s)" % int(e["parcel_count"]), UiTheme.NAVY_DARK)
	var trim := count_chip.get_theme_stylebox("panel") as StyleBoxFlat
	trim.border_color = color
	head.add_child(count_chip)
	var buildings: Array = e["buildings"]
	if buildings.is_empty():
		var empty := UiTheme.label("Aucun bâtiment : choisis une de tes parcelles sur la carte et construis.", 20, UiTheme.TEXT_SOFT, 3)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(empty)
	for b in buildings:
		var bd: Dictionary = b
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		v.add_child(row)
		row.add_child(UiIcon.make(UiIcon.Kind.HAMMER, 30))
		var bn: Label = UiTheme.label("%s · niveau %d" % [str(bd["name"]), int(bd["level"])], 24, UiTheme.TEXT, 4)
		bn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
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
		bl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		bl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row2.add_child(bl)
		row2.add_child(_see_button(int(bpd["parcel_id"])))
	var inventory := Button.new()
	inventory.text = "Ouvrir l’entrepôt"
	UiTheme.atlas_button(inventory, "secondary", UiTheme.tap(), UiTheme.fs(22, 13))
	inventory.pressed.connect(func() -> void: inventory_requested.emit(int(e.id), ""))
	v.add_child(inventory)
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
		row.add_child(ProductPortrait.make(str(sd.id), UiTheme.fs(42, 24)))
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
	var row := BoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.vertical = UiTheme.compact_mode()
	panel.add_child(row)
	row.add_child(UiIcon.make(UiIcon.Kind.LOCK if locked else UiIcon.Kind.GEAR, 28))
	var nm: Label = UiTheme.label("Ligne %d" % (int(ln["index"]) + 1), 20, UiTheme.TEXT_SOFT if locked else UiTheme.GOLD, 4)
	nm.custom_minimum_size = Vector2(90, 0)
	row.add_child(nm)
	if locked:
		var lt: Label = UiTheme.label("Verrouillée · débloquée au niveau %d du bâtiment" % int(ln["unlock_level"]), 19, UiTheme.TEXT_SOFT, 3)
		lt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lt)
		return panel
	var pl: Label = UiTheme.label(str(ln["product"]), 21, UiTheme.TEXT, 4)
	pl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pl.custom_minimum_size.x = 0 if UiTheme.compact_mode() else 250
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
	st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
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
		row.add_child(ProductPortrait.make(str(sd.id), UiTheme.fs(42, 24)))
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
