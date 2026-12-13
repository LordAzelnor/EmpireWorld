class_name CompaniesPanel
extends Control
## Écran « Entreprises » : tes entreprises (bâtiments, état de production) et l'entrepôt de la
## société avec la vente des produits. Aucun état de jeu ici : il affiche le dictionnaire donné
## par main.gd (refresh) et émet des signaux.

const S := preload("res://empire/ui/management_style.gd")

signal closed()
signal sell_pressed(product_id: String)
signal warehouse_requested(parcel_id: int, slot: int)
signal locate_pressed(parcel_id: int)
signal sell_from_pressed(enterprise_id: int, product_id: String)
signal tab_requested(tab: String)
signal inventory_requested(eid: int, product: String)

var finance: bool
var tab := ""
var location_slot := -1
var report: FinanceReport
var _wallet: HBoxContainer
var _company_scroll: ScrollContainer
var _staff_scroll: ScrollContainer
var _box: VBoxContainer
var _token_label: Label
var _cash_label: Label
var _scroll: ScrollContainer
var _focus: Dictionary = {}
var _focus_nodes: Dictionary = {}
var _tabs: Dictionary = {}
var _info: Dictionary = {}
var _body := VBoxContainer.new()


func _init(is_finance: bool = false) -> void:
	finance = is_finance
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not finance:
		_build_management()
		return
	_build_finance()


func _build_finance() -> void:
	var dim := ModalBackdrop.new()
	dim.color = Color("#07121dd9")
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.dismissed.connect(closed.emit)
	add_child(dim)
	var frame := S.panel(ScreenModal.BODY, ScreenModal.GOLD_EDGE, 8, 1, 1)
	frame.clip_contents = true
	dim.panel = frame
	add_child(frame)
	var stack := S.col(0)
	frame.add_child(stack)
	var bar := S.panel(ScreenModal.BAR, ScreenModal.LINE, 5, 12, 3)
	stack.add_child(bar)
	var top := S.row(8)
	bar.add_child(top)
	var identity := S.row(8)
	S.expand(identity)
	top.add_child(identity)
	var icon := S.panel(ScreenModal.RAISED, ScreenModal.GOLD_EDGE, 4, 4, 4)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	identity.add_child(icon)
	var chart_icon := UiIcon.make(UiIcon.Kind.CHART, 20 * S.D)
	chart_icon.modulate = ScreenModal.GOLD
	icon.add_child(chart_icon)
	identity.add_child(S.label("Finance", 24, ScreenModal.TEXT, ScreenModal.PLAYFAIR))
	var tabs := S.panel(ScreenModal.CARD, ScreenModal.LINE, 5, 3, 0)
	tabs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(tabs)
	var switches := S.row(2)
	tabs.add_child(switches)
	for key: String in ["evolution", "stocks"]:
		var b := S.button("Évolution" if key == "evolution" else "Mes stocks", tab_requested.emit.bind(key), "tab")
		if key == "stocks":
			b.set_meta("tut", "tab_stocks")
		_tabs[key] = b
		switches.add_child(b)
	var balances := S.row(6)
	S.expand(balances)
	balances.alignment = BoxContainer.ALIGNMENT_END
	top.add_child(balances)
	_cash_label = _finance_balance(balances, ScreenModal.DUCAT, "Ducats")
	_token_label = _finance_balance(balances, ScreenModal.TOKEN, "Jetons d’Empire")
	var close := S.button("×", closed.emit)
	close.add_theme_font_size_override("font_size", 19 * S.D)
	S.header_target(close)
	close.accessibility_name = "Fermer"
	close.set_meta("tut", "panel_close")
	balances.add_child(close)
	var body := S.panel(ScreenModal.BODY, Color.TRANSPARENT, 0, 12, 10)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(body)
	report = FinanceReport.new()
	body.add_child(report)
	_scroll = S.scroll()
	body.add_child(_scroll)
	S.expand(_body)
	_scroll.add_child(_body)
	_box = S.col(5)
	_body.add_child(_box)
	UiTheme.mobile_fit(_box)
	var layout := S.layout.bind(self, frame, Vector2(1180, 630))
	resized.connect(layout)
	frame.minimum_size_changed.connect(layout, CONNECT_DEFERRED)
	layout.call()
	select_tab("evolution")


func _finance_balance(parent: Control, texture: Texture2D, currency: String) -> Label:
	var card := S.panel(ScreenModal.CARD, ScreenModal.LINE, 5, 6, 3)
	card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	parent.add_child(card)
	var pair := S.row(4)
	card.add_child(pair)
	pair.add_child(S.picture(texture, 16))
	var value := S.label("", 12, ScreenModal.TEXT, ScreenModal.POPPINS_SEMI)
	value.accessibility_name = currency
	pair.add_child(value)
	return value


func update_wallet(cash: int, tokens: int) -> void:
	_cash_label.text = Money.amount(cash)
	_token_label.text = Money.grouped(tokens)


func _build_management() -> void:
	var dim := ModalBackdrop.new()
	dim.color = Color("#07121dd9")
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.dismissed.connect(closed.emit)
	add_child(dim)
	var frame := S.panel(ScreenModal.BODY, ScreenModal.GOLD_EDGE, 8, 1, 1)
	frame.clip_contents = true
	dim.panel = frame
	add_child(frame)
	var stack := S.col(0)
	frame.add_child(stack)
	var bar := S.panel(ScreenModal.BAR, Color.TRANSPARENT, 6, 12, 3)
	stack.add_child(bar)
	var top := S.row(10)
	bar.add_child(top)
	var identity := S.row(7)
	S.expand(identity)
	top.add_child(identity)
	identity.add_child(UiIcon.make(UiIcon.Kind.FACTORY, 18 * S.D))
	var serif := FontVariation.new()
	serif.base_font = ScreenModal.PLAYFAIR
	serif.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 650}
	identity.add_child(S.label("Entreprise", 20, ScreenModal.TEXT, serif))
	var tabs := S.panel(ScreenModal.CARD, ScreenModal.LINE, 6, 3, 3)
	tabs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(tabs)
	var switches := S.row(4)
	tabs.add_child(switches)
	var group := ButtonGroup.new()
	for key: String in ["companies", "employees"]:
		var b := S.button("Entreprise" if key == "companies" else "Employés", tab_requested.emit.bind(key), "tab")
		b.toggle_mode = true
		b.button_group = group
		_tabs[key] = b
		switches.add_child(b)
	var spacer := Control.new()
	S.expand(spacer)
	top.add_child(spacer)
	_wallet = S.row(5)
	top.add_child(_wallet)
	_wallet.add_child(S.picture(ScreenModal.DUCAT, 20))
	_cash_label = S.label("", 14, ScreenModal.GOLD, ScreenModal.POPPINS_SEMI)
	_wallet.add_child(_cash_label)
	_wallet.add_child(S.picture(ScreenModal.TOKEN, 16))
	_token_label = S.label("", 12, ScreenModal.GOLD, ScreenModal.POPPINS_SEMI)
	_wallet.add_child(_token_label)
	var close := S.button("×", closed.emit)
	close.add_theme_font_size_override("font_size", 20 * S.D)
	close.accessibility_name = "Fermer"
	S.header_target(close)
	close.set_meta("tut", "panel_close")
	top.add_child(close)
	_company_scroll = _management_scroll(stack, _body)
	_scroll = _company_scroll
	_box = S.col(8)
	_body.add_child(_box)
	var layout := S.layout.bind(self, frame, Vector2(1060, 580))
	resized.connect(layout)
	frame.minimum_size_changed.connect(layout, CONNECT_DEFERRED)
	layout.call()
	select_tab("companies")

func _management_scroll(stack: Node, content: Control) -> ScrollContainer:
	var sc := S.scroll()
	stack.add_child(sc)
	var pad := S.panel(ScreenModal.INK, Color.TRANSPARENT, 6, 12, 10)
	S.expand(pad)
	sc.add_child(pad)
	pad.add_child(content)
	return sc


func attach_employees(page: EmployeesPanel) -> void:
	_staff_scroll = _management_scroll(_company_scroll.get_parent(), page)
	_staff_scroll.visible = tab == "employees"

func select_tab(id: String) -> void:
	if not _tabs.has(id) or tab == id:
		return
	if not finance:
		tab = id
		for key: String in _tabs:
			S.skin(_tabs[key], "selected_tab" if key == id else "tab")
			S.header_target(_tabs[key])
			(_tabs[key] as Button).set_pressed_no_signal(key == id)
		_wallet.visible = id == "companies" and not UiTheme.narrow_layout()
		_company_scroll.visible = id == "companies"
		if _staff_scroll != null:
			_staff_scroll.visible = id == "employees"
		_scroll = _company_scroll if id == "companies" else _staff_scroll
		return
	tab = id
	for key: String in _tabs:
		var b: Button = _tabs[key]
		S.skin(b, "tab")
		S.header_target(b)
		if key == id:
			for state: String in ["normal", "hover", "pressed"]:
				var face: StyleBoxFlat = b.get_theme_stylebox(state)
				face.bg_color = ScreenModal.RAISED
				face.border_color = ScreenModal.GOLD
				face.border_width_bottom = 2 * S.D
			b.add_theme_color_override("font_color", ScreenModal.GOLD)
	_scroll.visible = id == "stocks"
	report.visible = id == "evolution"


## info = { cash_text, enterprises: [{name, family, color, parcel_count, buildings: [{name, status,
## ratio, parcel_id}]}], stock: [{id, name, qty, price_text, value_text}] }
func refresh(info: Dictionary) -> void:
	if not finance:
		_cash_label.text = str(info.get("cash_amount", info.get("cash_text", "")))
		_token_label.text = Money.grouped(int(info.get("tokens", 0)))
	var model := info if finance else {"enterprises": info.get("enterprises", [])}
	if _info == model:
		return
	_info = model.duplicate(true)
	var keep_scroll := _company_scroll.scroll_vertical if not finance else 0
	var focus_path := NodePath()
	var focus := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if focus != null and _box.is_ancestor_of(focus):
		focus_path = _box.get_path_to(focus)
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	_focus_nodes.clear()
	if not finance:
		if info.get("enterprises", []).is_empty():
			_box.add_child(S.label("Aucune entreprise.", 12, ScreenModal.SOFT))
	for e in model.get("enterprises", []):
		_box.add_child(_enterprise_stock(e) if finance else _enterprise_card(e))
	if finance:
		_box.add_child(_stock_card(info.get("stock", [])))

	else:
		_company_scroll.set_deferred("scroll_vertical", keep_scroll)
		if not focus_path.is_empty():
			var target := _box.get_node_or_null(focus_path) as Control
			if target != null:
				target.grab_focus.call_deferred()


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
	if not is_inside_tree() or tab != "companies":
		return
	var card := _box.get_node_or_null("Company%d" % eid)
	if card:
		_scroll.ensure_control_visible(card.find_child("CompanyHeading", true, false))

func _card(color: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiTheme.box(color, 22, 5, color.darkened(0.5), false))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return p


func _enterprise_card(e: Dictionary) -> Control:
	var card := S.panel(ScreenModal.BODY, Color.TRANSPARENT, 6, 0, 0)
	card.name = "Company%d" % int(e.id)
	var v := S.col(5)
	card.add_child(v)
	var header := S.panel(ScreenModal.BODY, Color.TRANSPARENT, 4, 10, 5)
	header.name = "CompanyHeading"
	v.add_child(header)
	var head := S.row(7)
	header.add_child(head)
	var titles := S.flow(6)
	S.expand(titles)
	head.add_child(titles)
	titles.add_child(S.name_label(e.name, 335))
	titles.add_child(S.badge(str(e.get("family_name", e.family_id))))
	head.add_child(S.label("%d parcelle%s" % [e.parcel_count, "s" if e.parcel_count > 1 else ""], 12, ScreenModal.SOFT))
	for plot: Dictionary in e.get("plots", []):
		v.add_child(_plot_row(plot))
	if e.get("plots", []).is_empty():
		v.add_child(S.label("Aucune parcelle.", 12, ScreenModal.SOFT))
	return card


func _plot_row(plot: Dictionary) -> Control:
	var pid := int(plot.id)
	var frame := S.panel(ScreenModal.CARD, ScreenModal.LINE, 5, 6, 4)
	frame.name = "Plot%d" % pid
	var row := S.row(5)
	frame.add_child(row)
	var title := S.button(str(plot.name).get_slice(" · ", 0), _locate.bind(pid, -1))
	title.name = "Terrain"
	_plot_button(title, "N° %d · Niv. %d" % [pid, plot.level], "%s · %s" % [plot.name, plot.region])
	row.add_child(title)
	var activities := S.row(4)
	S.expand(activities)
	activities.size_flags_stretch_ratio = 3.2
	row.add_child(activities)
	if plot.units.is_empty():
		activities.add_child(S.label("Aucun bâtiment d’activité", 11, ScreenModal.SOFT, ScreenModal.POPPINS, true))
	for slot in GameState.ACTIVITY_SLOTS:
		if not plot.units.has(slot):
			if not plot.units.is_empty():
				var space := Control.new()
				space.mouse_filter = Control.MOUSE_FILTER_IGNORE
				S.expand(space)
				activities.add_child(space)
			continue
		var bd: Dictionary = plot.units[slot]
		var unit := S.button(str(bd.name), _locate.bind(pid, slot))
		unit.name = "Activity%d" % slot
		if UiTheme.window_size().x > 740:
			unit.icon = _building_portrait(bd)
			unit.expand_icon = true
			unit.add_theme_constant_override("icon_max_width", 26 * S.D)
		_plot_button(unit, "Niv. %d · %s" % [bd.level, bd.status], str(bd.name))
		activities.add_child(unit)
	var slot := int(plot.warehouse_slot)
	var stock := S.button("Entrepôt", warehouse_requested.emit.bind(pid, slot))
	stock.name = "Warehouse"
	stock.icon = UiIcon.atlas_texture(UiIcon.Kind.FACTORY)
	stock.expand_icon = true
	stock.add_theme_constant_override("icon_max_width", 16 * S.D)
	stock.disabled = slot < 0
	_plot_button(stock, "Absent" if slot < 0 else "Niv. %d" % plot.warehouse_level, "Entrepôt local")
	stock.size_flags_horizontal = SIZE_SHRINK_END
	stock.text = "" if UiTheme.window_size().x <= 740 else "Entrepôt"
	stock.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER if stock.text.is_empty() else HORIZONTAL_ALIGNMENT_LEFT
	stock.custom_minimum_size.x = (44 if stock.text.is_empty() else 92) * S.D
	row.add_child(stock)
	return frame


func _plot_button(button: Button, detail: String, description: String) -> void:
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.tooltip_text = "%s · %s" % [description, detail]
	button.accessibility_name = button.tooltip_text
	button.text += "\n" + detail
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.add_theme_font_size_override("font_size", 12 * S.D)
	button.custom_minimum_size = Vector2(0, 44 * S.D)
	S.expand(button)


func _locate(pid: int, slot: int) -> void:
	location_slot = slot
	locate_pressed.emit(pid)


func _building_portrait(bd: Dictionary) -> Texture2D:
	var path := ParcelScene.ROOT + "buildings/%s.webp" % bd.get("type", "")
	if not ResourceLoader.exists(path):
		return UiIcon.atlas_texture(UiIcon.Kind.FACTORY)
	var portrait := AtlasTexture.new()
	portrait.atlas = load(path)
	portrait.region = ParcelScene.level_frame(int(bd.level))
	return portrait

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
