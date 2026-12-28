class_name MarketPanel
extends Control
## Marché des joueurs. Une seule liste active est construite et triée à la fois.

const S := preload("res://empire/ui/management_style.gd")
const EconomyWindow := preload("res://empire/ui/economy_window.gd")
const Form := preload("res://empire/ui/market_form.gd")
const M := preload("res://empire/ui/screen_modal.gd")
const D := S.D

signal closed
signal contracts_pressed
signal buy_pressed(listing_id: int, qty: int)
signal sell_product_pressed(product_id: String)
signal sell_employee_pressed(employee_id: int)
signal cancel_pressed(listing_id: int)
signal relist_pressed(listing_id: int)

const Auctions = preload("res://empire/ui/auction_market.gd")
signal auction_requested(kind: String, payload: Dictionary)
var auctions: Auctions
var regular: Control
var mode := "buy"
var tab := "products"
var filter := ""
var sort_mode := ""
var descending := false
var search := ""
var _info := {}
var _frame: PanelContainer
var _stack: VBoxContainer
var _tab_products: Button
var _tab_employees: Button
var _category: OptionButton
var shell: EconomyWindow
var _left_title: Label
var _search_edit: LineEdit
var _left: VBoxContainer
var _dialog: Control
var _selected_id: int
var _selected_price: int
var _selected_qty: int
var confirmed_unit := 0
var _busy := false
var _mobile := false
var _header_buttons := {}
var _tabs := {}
var _meter: HBoxContainer
var _heads: Control

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	shell = EconomyWindow.new()
	add_child(shell)
	shell.setup("Marché","market",{"buy":"Acheter","sell":"Vendre","auctions":"Enchères","contracts":"Contrats"})
	shell.closed.connect(closed.emit)
	shell.tab_requested.connect(func(key: String) -> void:
		if key == "contracts":
			contracts_pressed.emit()
		else:
			set_mode(key))
	_header_buttons = shell.tabs
	_header_buttons.sell.set_meta("tut","market_sell")
	_header_buttons.buy.set_meta("tut","market_buy")
	_frame = shell.frame
	_stack = shell.body
	shell.metrics_changed.connect(_layout)
	_layout()

func _layout() -> void:
	if not is_instance_valid(shell.body):
		return
	shell._body_margin.add_theme_constant_override("margin_top", (2 if shell.phone else shell.gap) * D)
	if not is_instance_valid(_left) or _mobile != shell.phone:
		_mobile = shell.phone
		_build()
	elif is_instance_valid(_search_edit):
		_search_edit.custom_minimum_size.x = _search_width()

func _search_width() -> float:
	return (shell.frame.size.x - (2*shell.padding+2)*D) * (0.4 if _mobile else 0.36)

func _size(pc: int, mobile: int) -> int:
	return mobile if _mobile else pc

func _button(caption: String, fn: Callable, gold := false) -> Button:
	var b := S.button(caption, fn, "gold" if gold else "action")
	b.add_theme_font_size_override("font_size", _size(UiTheme.PC.text, 11) * D)
	b.custom_minimum_size.y = _size(UiTheme.PC.field, 35) * D
	return b

func _label(caption: String, strong := false) -> Label:
	var l := S.label(caption, _size(14, 12) if strong else _size(12, 10), M.TEXT if strong else M.SOFT, M.POPPINS_SEMI if strong else M.POPPINS)
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.tooltip_text = caption
	l.mouse_filter = MOUSE_FILTER_PASS
	return l

func _build() -> void:
	S.clear(_stack)
	_tabs.clear()
	var body := S.col(0)
	body.size_flags_vertical = SIZE_EXPAND_FILL
	_stack.add_child(body)
	regular = body
	auctions = Auctions.new()
	_stack.add_child(auctions)
	auctions.visible = mode == "auctions"
	auctions.setup(self,shell)
	auctions.requested.connect(auction_requested.emit)
	for key: String in _header_buttons:
		var b: Button = _header_buttons[key]
		b.icon = null
		b.add_theme_constant_override("icon_max_width",16*D)
		b.custom_minimum_size.x = 0
	var nav := S.row(_size(10,5))
	nav.custom_minimum_size.y = _size(31,36) * D
	body.add_child(nav)
	for id: String in ["products","employees","listings"]:
		var caption := str({"products":"Produits","employees":"Employés","listings":"Mes annonces"}[id])
		var b := _button(caption, set_tab.bind(id))
		b.icon = {"products":preload("res://empire/atlas/pictogrammes/stocks.svg"), "employees":preload("res://empire/atlas/pictogrammes/people.svg"), "listings":preload("res://empire/atlas/pictogrammes/contract.svg")}[id]
		b.add_theme_constant_override("icon_max_width", _size(15,13) * D)
		nav.add_child(b)
		_tabs[id] = b
	_tab_products = _tabs.products
	_tab_employees = _tabs.employees
	_tab_employees.set_meta("tut", "market_employees")
	_meter = S.row(6)
	S.expand(_meter)
	_meter.alignment = BoxContainer.ALIGNMENT_END
	nav.add_child(_meter)
	_rule(body)
	_gap(body, _size(11,7))
	var toolbar := S.row(9)
	body.add_child(toolbar)
	_search_edit = LineEdit.new()
	_search_edit.text = search
	_search_edit.clear_button_enabled = true
	var glass := S.picture(preload("res://empire/atlas/pictogrammes/search.svg"), _size(15,13))
	glass.modulate = M.SOFT
	_search_edit.add_child(glass)
	glass.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	glass.grow_vertical = Control.GROW_DIRECTION_BOTH
	glass.offset_left = 11 * D
	glass.offset_right = glass.offset_left + _size(15,13) * D
	_search_edit.add_theme_stylebox_override("normal", S.box(Color("#192532"), M.LINE, 5, 32, 0))
	_search_edit.add_theme_stylebox_override("focus", S.box(Color("#192532"), M.GOLD, 5, 32, 0))
	_search_edit.add_theme_font_override("font", M.POPPINS)
	_search_edit.add_theme_font_size_override("font_size", _size(13,12)*D)
	_search_edit.custom_minimum_size.y = _size(37,35)*D
	_search_edit.custom_minimum_size.x = _search_width()
	toolbar.add_child(_search_edit)
	_search_edit.text_changed.connect(func(value: String) -> void:
		search = value
		_render_list(true))
	_category = OptionButton.new()
	_category.fit_to_longest_item = false
	_category.custom_minimum_size.x = _size(184,170)*D
	_category.add_theme_font_override("font", M.POPPINS_MEDIUM)
	_category.add_theme_font_size_override("font_size", _size(13,12)*D)
	_category.add_theme_stylebox_override("normal", S.box(Color("#263548"), M.LINE, 5, 12, 2))
	_category.item_selected.connect(func(i: int) -> void:
		filter = str(_category.get_item_metadata(i))
		_render_list(true))
	UiTheme.dress_options(_category, _size(13,12)*D)
	toolbar.add_child(_category)
	_left_title = _label("")
	S.expand(_left_title,0.50)
	_left_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	toolbar.add_child(_left_title)
	_gap(body, _size(11,7))
	_heads = S.panel(Color("#263444"), M.LINE, 4)
	_heads.custom_minimum_size.y = _size(35,26)*D
	body.add_child(_heads)
	var scroll := S.scroll()
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	body.add_child(scroll)
	_left = S.col(0)
	S.expand(_left)
	scroll.add_child(_left)
	if not _mobile:
		_gap(body,5)
	_render()

func _gap(box: Control, px: int) -> void:
	var gap := Control.new()
	gap.custom_minimum_size.y = px*D
	gap.mouse_filter = MOUSE_FILTER_IGNORE
	box.add_child(gap)

func _rule(box: Control) -> void:
	var line := ColorRect.new()
	line.custom_minimum_size.y = D
	line.color = M.LINE
	line.mouse_filter = MOUSE_FILTER_IGNORE
	box.add_child(line)

func update_wallet(cash: int, tokens: int) -> void:
	_info.cash = cash
	_info.tokens = tokens
	shell.update_wallet(cash,tokens)

func set_mode(id: String) -> void:
	mode = id
	if is_instance_valid(auctions):
		auctions._stamp = ""
	set_tab("products")

func set_tab(id: String) -> void:
	tab = id
	search = ""
	filter = ""
	sort_mode = ""
	descending = false
	if is_instance_valid(_search_edit):
		_search_edit.text = ""
		_render(true)

func refresh(info: Dictionary) -> void:
	if _info != info:
		_info = info
		if is_instance_valid(_left):
			_render()
		if is_instance_valid(_dialog):
			var item := _selected_item()
			if item.is_empty() or int(item.get("price_cents",item.get("value_cents",0))) != _selected_price or int(item.get("qty",1)) != _selected_qty:
				close_dialog()
			else:
				_dialog.refresh_offer(item, _info)

func _skin_tab(b: Button, active: bool) -> void:
	var face := S.box(Color.TRANSPARENT, Color.TRANSPARENT, 0, _size(9,5), 1)
	if active:
		face.border_color = M.GOLD
		face.border_width_bottom = 2*D
	for state: String in ["normal","hover","pressed"]:
		b.add_theme_stylebox_override(state, face)
	b.add_theme_color_override("font_color", M.GOLD if active else M.SOFT)
	b.add_theme_font_size_override("font_size", _size(14,12)*D)
	b.custom_minimum_size.y = _size(30,36)*D

func _render(reset := false) -> void:
	update_wallet(int(_info.get("cash",0)),int(_info.get("tokens",0)))
	shell.select_tab(mode)
	_tab_products.set_meta("tut", "market_products" if mode == "sell" and tab != "products" else "")
	shell._body_margin.add_theme_constant_override("margin_bottom",(shell.gap if mode == "auctions" else (4 if shell.phone else 0))*D)
	regular.visible = mode != "auctions"
	auctions.visible = not regular.visible
	if auctions.visible:
		auctions.refresh(_info.get("auction_data",{}))
		return
	for key: String in _tabs:
		_skin_tab(_tabs[key], key == tab)
	_tabs.listings.visible = mode == "sell"
	_tabs.listings.text = "Mes annonces  %d" % _info.get("my_listings",[]).size()
	_search_edit.placeholder_text = "Produit ou vendeur…" if mode == "buy" and tab == "products" else "Rechercher " + str({"employees":"un employé…","listings":"une annonce…","products":"un produit…"}[tab])
	_category.clear()
	var options: Array = [{"id":"","name":"Toutes les annonces" if tab == "listings" else "Toutes les catégories"}]
	if tab == "listings":
		options.append_array([{"id":"product","name":"Produits"},{"id":"employee","name":"Employés"}])
	else:
		options.append_array(_info.get("filters",[]))
		if tab == "employees":
			options.append({"id":"manager","name":"Managers"})
	for opt: Dictionary in options:
		_category.add_item(opt.name)
		var i := _category.item_count-1
		_category.set_item_metadata(i,opt.id)
		if opt.id == filter:
			_category.select(i)
	_render_meter()
	_render_list(reset)

func _render_meter() -> void:
	S.clear(_meter)
	var icon := S.picture(preload("res://empire/atlas/pictogrammes/people.svg") if tab == "employees" else preload("res://empire/atlas/pictogrammes/stocks.svg"),_size(16,14))
	icon.modulate = M.GOLD
	_meter.add_child(icon)
	if tab == "employees":
		_meter.add_child(S.label("Effectif   "+str(_info.get("count_text","")),_size(13,11)))
		return
	var used := int(_info.get("used",0))
	var cap := int(_info.get("capacity",0))
	_meter.add_child(S.label("Stock commun",_size(13,11)))
	var progress := ProgressBar.new()
	progress.custom_minimum_size = Vector2(_size(85,74),6)*D
	progress.size_flags_vertical = SIZE_SHRINK_CENTER
	progress.show_percentage = false
	progress.max_value = maxi(cap,1)
	progress.value = used
	progress.add_theme_stylebox_override("background", S.box(Color("#13202d"),Color.TRANSPARENT,3))
	progress.add_theme_stylebox_override("fill", S.box(M.GOLD,Color.TRANSPARENT,3))
	_meter.add_child(progress)
	_meter.add_child(S.label("%s / %s" % [Money.grouped(used),Money.grouped(cap)],_size(13,11),M.TEXT,M.POPPINS_SEMI))
	if not _mobile:
		_meter.add_child(S.label(" │ %s places libres" % Money.grouped(maxi(cap-used,0)),13,Color("#91d8db")))

func _source() -> Array:
	if tab == "listings":
		return _info.get("my_listings",[])
	if mode == "buy":
		return _info.get("offers_products" if tab == "products" else "offers_employees",[])
	return _info.get("stock" if tab == "products" else "team",[])

func _sorted(list: Array, _unused := "") -> Array:
	var result := []
	for d: Dictionary in list:
		if not filter.is_empty() and not (d.get("family","") == filter or d.get("kind","") == filter or (filter == "manager" and int(d.get("manager_level",0)) > 0)):
			continue
		var text := "%s %s %s %s" % [d.get("name",d.get("title","")),d.get("seller",""),d.get("spec_name",""),d.get("skills_text","")]
		if search.strip_edges().is_empty() or text.to_lower().contains(search.strip_edges().to_lower()):
			result.append(d)
	if sort_mode != "":
		result.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:
			var first: Variant = a.get(sort_mode,0)
			var second: Variant = b.get(sort_mode,0)
			return first > second if descending else first < second)
	return result

func _sort(key: String) -> void:
	descending = not descending if sort_mode == key else false
	sort_mode = key
	_render_list(true)

func _grid(content: Array, height: int) -> Control:
	var grid := Control.new()
	grid.custom_minimum_size.y = height*D
	grid.clip_contents = true
	for item: Control in content:
		grid.add_child(item)
	var ratios := [1.8,.75,.96,.98,.76]
	if tab == "employees":
		ratios = [1.9,1.18,1.1,1.0]
	elif tab == "listings":
		ratios = [1.9,.88,.96,.95,1.3]
	if _mobile:
		ratios = [1.7,1.05,.92,.95] if tab == "employees" else [1.7,.79,.86,.92,1.28] if tab == "listings" else [1.82,.75,1,1.02,.83]
	var total := 0.0
	for weight: float in ratios:
		total += weight
	var pad := _size(9,7)*D
	var end_pad := _size(13,7)*D
	var gap := 0.016 if _mobile else 0.02
	var pos := 0.0
	for i in content.size():
		var c: Control = content[i]
		var part := float(ratios[i])/total*(1-gap*(content.size()-1))
		c.anchor_left = pos
		c.anchor_right = pos+part
		c.anchor_bottom = 1
		c.offset_left = pad - pos*(pad + end_pad)
		c.offset_right = pad - (pos+part)*(pad+end_pad)
		c.offset_top = 0
		c.offset_bottom = 0
		pos += part+gap
	return grid

func _render_list(reset: bool) -> void:
	if reset:
		(_left.get_parent() as ScrollContainer).scroll_vertical = 0
	S.clear(_heads)
	S.clear(_left)
	var employees := tab == "employees"
	var listings := tab == "listings"
	var buy := mode == "buy"
	var column_names := ["Produit","Quantité","Prix / u." if buy else "Cours","Lot avec frais" if buy else "Valeur"]
	var keys := ["name","qty","price_cents","total_cents"]
	if employees:
		column_names = ["Employé","Spécialité","Prix" if buy else "Estimation"]
		keys = ["name","spec_name","price_cents" if buy else "value_cents"]
	elif listings:
		column_names = ["Annonce","Quantité","Prix / u.","Montant"]
	var titles := []
	for i in column_names.size():
		var caption := str(column_names[i])+"  "+("▴" if sort_mode == keys[i] and not descending else "⌄")
		var title := Button.new()
		title.flat = true
		title.text = caption
		title.alignment = HORIZONTAL_ALIGNMENT_LEFT if i == 0 else HORIZONTAL_ALIGNMENT_RIGHT
		title.clip_text = true
		title.add_theme_font_override("font", M.POPPINS)
		title.add_theme_font_size_override("font_size", _size(12,10)*D)
		title.add_theme_color_override("font_color",M.SOFT)
		title.pressed.connect(_sort.bind(keys[i]))
		titles.append(title)
	titles.append(Control.new())
	_heads.add_child(_grid(titles,_size(35,26)))
	var items := _sorted(_source())
	var noun := "annonce" if listings else "employé" if employees else "offre" if buy else "produit"
	_left_title.text = "%d %s%s" % [items.size(),noun,"s" if items.size()>1 else ""]
	if items.is_empty():
		_left.add_child(S.label("Aucun résultat pour cette recherche." if not search.is_empty() or not filter.is_empty() else "Aucun élément disponible.",_size(14,12),M.SOFT))
	for item: Dictionary in items:
		_left.add_child(_item_row(item))

func _cell(value: String, sub := "", coin := false, sub_color := M.SOFT) -> VBoxContainer:
	var col := S.col(0)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	var row := S.row(4)
	row.alignment = BoxContainer.ALIGNMENT_END
	col.add_child(row)
	if coin:
		row.add_child(S.picture(M.DUCAT,_size(18,15)))
	var val := _label(value,true)
	val.clip_text = false
	val.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	row.add_child(val)
	col.tooltip_text = value + (" · "+sub if sub != "" else "")
	col.clip_contents = true
	if sub != "":
		var l := _label(sub)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		l.add_theme_color_override("font_color",sub_color)
		col.add_child(l)
	return col

func _item_row(item: Dictionary) -> Control:
	var staff := tab == "employees"
	var listing := tab == "listings"
	var buy := mode == "buy"
	var identity := S.row(_size(12,7))
	var is_person: bool = staff or item.get("kind","") == "employee"
	var side := _size(40,36)*D
	identity.add_child(EmployeePortrait.make(item,side) if is_person else ProductPortrait.make(str(item.get("product",item.get("id",""))),side))
	var labels := S.col(0)
	labels.alignment = BoxContainer.ALIGNMENT_CENTER
	S.expand(labels)
	identity.add_child(labels)
	labels.add_child(_label(str(item.get("name",item.get("title",""))),true))
	var detail := str(item.get("seller","")) if buy else str(item.get("family_name",item.get("family","")))
	if listing:
		detail = item.left_text
	elif staff:
		detail = "Rang %s · Niv. %d" % [item.rarity,item.train_level]
	labels.add_child(_label(detail))
	var cells := [identity]
	var price := int(item.get("price_cents",item.get("value_cents",0)))
	if staff:
		var spec := _cell(("Manager · " if int(item.manager_level)>0 else "") + str(item.spec_name))
		var details := Button.new()
		details.flat = true
		details.text = "Détails ›"
		details.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		details.add_theme_font_override("font",M.POPPINS)
		details.add_theme_font_size_override("font_size",_size(12,10)*D)
		details.add_theme_stylebox_override("normal",S.box(Color.TRANSPARENT,Color.TRANSPARENT,0))
		details.pressed.connect(_open_detail.bind(item))
		spec.add_child(details)
		cells.append(spec)
		cells.append(_cell(Money.amount(price),"",true))
	else:
		cells.append(_cell(Money.grouped(int(item.get("qty",1))),str(item.get("remaining","")) if buy else ""))
		var delta := roundi(float(item.get("delta_pct",0)))
		var note := ("Au cours" if delta == 0 else "%+d %%" % delta) if buy else ""
		cells.append(_cell(Money.amount(price),note,true,Color("#99dddd") if delta < 0 else Color("#ffb49a") if delta > 0 else M.SOFT))
		cells.append(_cell(Money.amount(int(item.get("total_cents",price * int(item.get("qty",1))))),"",true))
	var actions := S.row(5)
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	cells.append(actions)
	if listing:
		for pair: Array in [["Prix",relist_pressed],["Retirer",cancel_pressed]]:
			var b := _button(pair[0],pair[1].emit.bind(int(item.listing_id)))
			S.expand(b)
			actions.add_child(b)
	elif not buy and not str(item.get("sale_status","")).is_empty():
		var why := _label(item.sale_status)
		why.add_theme_color_override("font_color",M.GOLD)
		actions.add_child(why)
	else:
		var caption := "Recruter" if staff and buy else "Acheter" if buy else "Vendre"
		var action := _button(caption, _open_detail.bind(item) if buy else sell_employee_pressed.emit.bind(int(item.id)) if staff else sell_product_pressed.emit.bind(str(item.id)), true)
		if staff and buy:
			action.set_meta("tut","hire")
		if not buy and not staff:
			action.set_meta("tut","sell_product")
		S.expand(action)
		actions.add_child(action)
	var col := S.col(0)
	col.add_child(_grid(cells,_size(60,50)))
	_rule(col)
	return col

func _selected_item() -> Dictionary:
	for item: Dictionary in _source():
		if int(item.get("listing_id",item.get("id",-1))) == _selected_id:
			return item
	return {}

func _open_detail(item: Dictionary) -> void:
	if _busy:
		return
	close_dialog()
	_selected_id = int(item.get("listing_id",item.get("id",-1)))
	_selected_price = int(item.get("price_cents",item.get("value_cents",0)))
	_selected_qty = int(item.get("qty",1))
	_dialog = Form.new()
	add_child(_dialog)
	_dialog.cancelled.connect(close_dialog)
	_dialog.offer_confirmed.connect(func(qty: int) -> void:
		if _busy:
			return
		var id := _selected_id
		confirmed_unit = _selected_price
		close_dialog()
		if mode == "sell":
			sell_employee_pressed.emit(id)
		else:
			_busy = true
			buy_pressed.emit(id, qty))
	_dialog.setup_offer(item,_info,tab == "employees",mode == "buy")

func purchase_finished() -> void:
	_busy = false

func close_dialog() -> bool:
	if mode == "auctions" and is_instance_valid(auctions) and auctions.back():
		return true
	if not is_instance_valid(_dialog):
		return false
	_dialog.queue_free()
	_dialog = null
	return true
