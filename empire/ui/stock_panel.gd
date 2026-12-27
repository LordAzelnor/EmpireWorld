extends "res://empire/ui/economy_window.gd"

signal sell_product(product_id: String)
const WAREHOUSE := preload("res://empire/atlas/buildings/warehouse.webp")
var tab := "inventory"
var _data := {}
var _query := ""
var _category := ""
var _sort := "qty"
var _descending := true
var _table: VBoxContainer
var _scroll: ScrollContainer
var _rows: VBoxContainer
var _counter: Label
var _strip: HBoxContainer
var _categories: OptionButton
var _search: LineEdit
var _row_height := 0.0
var _filtered_count := 0
var _rebuild_pending := false


func _ready() -> void:
	setup("Stocks", "stocks", {"inventory":"Inventaire", "warehouses":"Entrepôts"})
	tab_requested.connect(show_tab)
	metrics_changed.connect(_schedule_rebuild)
	select_tab(tab)


func refresh(info: Dictionary) -> void:
	update_wallet(info.cash, info.tokens)
	var inventory := info.duplicate()
	inventory.erase("cash")
	inventory.erase("tokens")
	if _data != inventory:
		_data = inventory
		_schedule_rebuild()


func focus_product(product: String) -> void:
	if product.is_empty():
		return
	for p: Dictionary in _data.get("products", []):
		if p.id == product:
			_query = p.name
			_category = ""
			show_tab("inventory")
			return


func show_tab(key: String) -> void:
	tab = key
	select_tab(key)
	_schedule_rebuild()


func _schedule_rebuild() -> void:
	if not _rebuild_pending:
		_rebuild_pending = true
		_rebuild.call_deferred()


func _rebuild() -> void:
	_rebuild_pending = false
	if _data.is_empty() or not is_inside_tree():
		return
	var position_y := _scroll.scroll_vertical if is_instance_valid(_scroll) else 0
	# Garder le même champ dans l’arbre préserve la saisie Android pendant les mises à jour.
	for child in body.get_children():
		if tab == "inventory" and child == _strip:
			continue
		body.remove_child(child)
		child.queue_free()
	_summary()
	if tab == "inventory":
		if not is_instance_valid(_strip):
			_tools()
		body.move_child(_strip, -1)
		_sync_tools()
	else:
		_strip = null
		_search = null
		_categories = null
		_counter = null
		var contributed := int(_data.capacity) - int(_data.base)
		var explanation := S.row(3)
		body.add_child(explanation)
		explanation.add_child(S.label("%s places de base" % Money.grouped(_data.base), font_px - 1, INK, M.POPPINS_SEMI))
		explanation.add_child(S.label("+", font_px - 1, SOFT))
		explanation.add_child(S.label("%s places" % Money.grouped(contributed), font_px - 1, Color("#99d9c0"), M.POPPINS_SEMI))
		var wording := "apportées par tes %d entrepôts." % _data.depots
		if not phone and UiTheme.window_size().x >= 1200:
			wording += " Chaque niveau ajoute %s places avant bonus." % Money.grouped(_data.step)
		explanation.add_child(S.label(wording, font_px - 1, SOFT))
	_table = S.col(0)
	_table.size_flags_vertical = SIZE_EXPAND_FILL
	body.add_child(_table)
	_draw_rows()
	_scroll.set_deferred("scroll_vertical", position_y)


func _sprite(level: int, side: int) -> TextureRect:
	var atlas := AtlasTexture.new()
	atlas.atlas = WAREHOUSE
	var frame_rect := ParcelScene.level_frame(level)
	atlas.region = frame_rect.grow_individual(-frame_rect.size.x * .17, -frame_rect.size.y * .18, -frame_rect.size.x * .17, -frame_rect.size.y * .16)
	var sprite := S.picture(atlas, side)
	sprite.custom_minimum_size.y = side * .65 * S.D
	return sprite


func _summary() -> void:
	var box := S.panel(Color("#243445"), Color("#415468"), 7, 0, 0)
	box.custom_minimum_size.y = ((57 if tiny else 67) if phone else clampf(UiTheme.window_size().y * .1225, 95, 140)) * S.D
	body.add_child(box)
	var area := Control.new()
	box.add_child(area)
	var curves := S.picture(preload("res://empire/atlas/blueprint/courbes_parcelle.svg"), 1)
	curves.modulate = Color(1,1,1,.14)
	curves.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	area.add_child(curves)
	var art := _sprite(7, 1)  # Illustration fixe du stock commun.
	area.add_child(art)
	var usage := S.col(1 if phone else 3)
	area.add_child(usage)
	var pair := S.row(2)
	usage.add_child(pair)
	var name_label := S.label("Stock commun", font_px + 1, INK, M.POPPINS_SEMI)
	S.expand(name_label)
	pair.add_child(name_label)
	var used := int(_data.used)
	var cap := int(_data.capacity)
	var percentage := roundi(100.0 * used / maxi(1, cap))
	pair.add_child(S.label("%d %%" % percentage, font_px + 1, GOLD, M.POPPINS_SEMI))
	var meter := ProgressBar.new()
	meter.show_percentage = false
	meter.value = percentage
	meter.custom_minimum_size.y = (6 if phone else 9) * S.D
	meter.add_theme_stylebox_override("background", S.box(Color("#13202d"), Color.TRANSPARENT, 5))
	meter.add_theme_stylebox_override("fill", S.box(Color("#dbb97a"), Color.TRANSPARENT, 5))
	usage.add_child(meter)
	var stats := S.row(4)
	usage.add_child(stats)
	var units := S.label("%s / %s unités" % [Money.grouped(used), Money.grouped(cap)], maxi(10, font_px - 1), SOFT)
	S.expand(units)
	stats.add_child(units)
	var free := cap - used
	stats.add_child(S.label(("%s places libres" if free >= 0 else "%s unités en excédent") % Money.grouped(absi(free)), maxi(10, font_px - 1), SOFT))
	var estimate := S.col(1)
	area.add_child(estimate)
	estimate.add_child(S.label("Valeur du stock", font_px - 1, SOFT))
	var value := S.row(5)
	estimate.add_child(value)
	value.add_child(S.picture(M.DUCAT, 18 if phone else 24))
	value.add_child(S.label(Money.amount(_data.value), font_px + (4 if phone else 6), Color("#f4dfb0"), M.POPPINS_SEMI))
	value.add_child(S.label("ducats", font_px - 2, GOLD))
	var line := ColorRect.new()
	line.color = Color("#435467")
	area.add_child(line)
	var layout := func() -> void:
		var w := area.size.x
		var h := area.size.y
		var left := .125 if phone else .135
		var width := .48 if phone else .46
		curves.size = Vector2(w * left, h)
		art.position = Vector2(8 * S.D, h * .06)
		art.size = Vector2(w * left - 20 * S.D, h * .88)
		usage.size = Vector2(w * width, usage.get_combined_minimum_size().y)
		usage.position = Vector2(w * left, (h - usage.size.y) * .5)
		line.position = Vector2(w * (left + width + .04), h * .19)
		line.size = Vector2(S.D, h * .62)
		estimate.size = estimate.get_combined_minimum_size()
		estimate.position = Vector2(line.position.x + w * .033, (h - estimate.size.y) * .5)
	area.resized.connect(layout)
	layout.call_deferred()


func _tools() -> void:
	_strip = S.row(phone_gap())
	body.add_child(_strip)
	_search = LineEdit.new()
	_search.placeholder_text = "Rechercher un produit…"
	_search.clear_button_enabled = true
	var search_box := S.panel(Color("#192532"), Color("#425267"), 6, 9, 0)
	var search_widgets := S.row(7)
	search_box.add_child(search_widgets)
	search_widgets.add_child(S.picture(preload("res://empire/atlas/pictogrammes/search.svg"), 15))
	S.expand(_search)
	_search.add_theme_stylebox_override("normal", S.box(Color.TRANSPARENT, Color.TRANSPARENT, 0))
	_search.add_theme_font_override("font", M.POPPINS)
	_strip.add_child(search_box)
	search_widgets.add_child(_search)
	_strip.resized.connect(func() -> void: search_box.custom_minimum_size.x = _strip.size.x * .36)
	_search.text_changed.connect(func(value: String) -> void:
		_query = value
		_draw_rows())
	_categories = OptionButton.new()
	_categories.add_theme_font_override("font", M.POPPINS)
	for state in ["normal","hover","pressed"]:
		_categories.add_theme_stylebox_override(state, S.box(Color("#263548"), Color("#425267"), 5, 9))
	_categories.item_selected.connect(func(i: int) -> void:
		_category = "" if i == 0 else _categories.get_item_text(i)
		_draw_rows())
	UiTheme.dress_options(_categories, (font_px - 1) * S.D)
	_strip.add_child(_categories)
	_counter = S.label("", maxi(10, font_px - 1), SOFT)
	S.expand(_counter)
	_counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_strip.add_child(_counter)


func _sync_tools() -> void:
	_strip.add_theme_constant_override("separation", phone_gap() * S.D)
	_search.add_theme_font_size_override("font_size", (font_px - 1) * S.D)
	_search.custom_minimum_size = Vector2(90, 35 if phone else 38) * S.D
	if _search.text != _query:
		_search.text = _query
	_categories.custom_minimum_size.x = (152 if tiny else (170 if phone else 189)) * S.D
	_categories.add_theme_font_size_override("font_size", (font_px - 1) * S.D)
	_counter.add_theme_font_size_override("font_size", maxi(10, font_px - 1) * S.D)
	var options := {}
	for p: Dictionary in _data.products:
		options[p.category] = true
	var names := options.keys()
	names.sort()
	names.push_front("Toutes les catégories")
	var current := []
	for i in _categories.item_count:
		current.append(_categories.get_item_text(i))
	if current != names:
		_categories.clear()
		for caption: String in names:
			_categories.add_item(caption)
	if not options.has(_category):
		_category = ""
	_categories.selected = maxi(0, names.find(_category))


func phone_gap() -> int:
	return 5 if tiny else 9


func _draw_rows() -> void:
	if not is_instance_valid(_table):
		return
	S.clear(_table)
	var warehouse := tab == "warehouses"
	var head := _line(true)
	_table.add_child(head)
	var cells := head.get_child(0) as HBoxContainer
	var titles := ["Parcelle","Entrepôt","Bonus parcelle","Places ajoutées"] if warehouse else ["Produit","Quantité","Cours / u.","Valeur",""]
	var keys := ["name","qty","price","value",""]
	for i in titles.size():
		if warehouse or i == 4:
			_cell(cells, _text(titles[i], false, false, i > 0), i)
		else:
			var sort_key: String = keys[i]
			var label := str(titles[i]) + ("  ⌄" if sort_key != _sort or _descending else "  ⌃")
			var b := S.button(label, _change_sort.bind(sort_key), "tab")
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT if i == 0 else HORIZONTAL_ALIGNMENT_RIGHT
			b.add_theme_font_size_override("font_size", maxi(9,font_px - 2) * S.D)
			b.add_theme_stylebox_override("normal", S.box(Color.TRANSPARENT, Color.TRANSPARENT, 0))
			b.add_theme_color_override("font_color", GOLD if sort_key == _sort else SOFT)
			b.custom_minimum_size.y = 0
			_cell(cells,b,i)
	_scroll = S.scroll()
	_table.add_child(_scroll)
	_rows = S.col(0)
	S.expand(_rows)
	_scroll.add_child(_rows)
	var query_norm := SearchRules.norm(_query)
	var items: Array = _data.plots.duplicate() if warehouse else _data.products.filter(func(p: Dictionary) -> bool:
		return (_category.is_empty() or p.category == _category) and (query_norm.is_empty() or SearchRules.matches(SearchRules.norm(p.name), query_norm)))
	if not warehouse:
		items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if a[_sort] == b[_sort]:
				return str(a.name).naturalnocasecmp_to(b.name) < 0
			return a[_sort] > b[_sort] if _descending else a[_sort] < b[_sort])
	for item: Dictionary in items:
		_add_row(item, warehouse)
	_filtered_count = items.size()
	if warehouse:
		var footer := S.panel(Color("#223041"), LINE, 0, font_px, font_px)
		_rows.add_child(footer)
		var total := S.row(8)
		footer.add_child(total)
		var caption := _text("Capacité commune à toutes les entreprises", false, false, false)
		S.expand(caption)
		total.add_child(caption)
		total.add_child(S.label("%s places" % Money.grouped(_data.capacity), font_px, GOLD, M.POPPINS_SEMI))
		var note := S.panel(BODY, Color.TRANSPARENT, 0, 12, 12)
		note.add_child(S.label("Chaque niveau d’entrepôt apporte %s places avant le bonus de la parcelle." % Money.grouped(_data.step), font_px - 1, SOFT))
		_rows.add_child(note)
	if items.is_empty():
		_rows.add_child(S.label("Aucune parcelle." if warehouse else "Aucun produit.", font_px, SOFT))
	_scroll.get_v_scroll_bar().value_changed.connect(func(_v: float) -> void: _count())
	_scroll.resized.connect(_count)
	_count.call_deferred()


func _change_sort(key: String) -> void:
	_descending = not _descending if _sort == key else key != "name"
	_sort = key
	_draw_rows()


func _count() -> void:
	if not is_instance_valid(_counter) or not is_instance_valid(_scroll):
		return
	var first := mini(_filtered_count, int(_scroll.scroll_vertical / maxf(_row_height,1)) + 1)
	var last := mini(_filtered_count, maxi(first, floori((_scroll.scroll_vertical + _scroll.size.y + S.D) / maxf(_row_height, 1))))
	_counter.text = "%d–%d sur %d produits" % [first,last,_filtered_count] if _filtered_count else "0 produit"


func _line(header: bool) -> PanelContainer:
	var face := S.box(Color("#263444") if header else Color.TRANSPARENT, LINE, 3 if header else 0, 8, 0)
	face.set_border_width_all(0)
	face.border_width_bottom = S.D
	face.border_width_top = S.D if header else 0
	var line := PanelContainer.new()
	line.add_theme_stylebox_override("panel", face)
	face.content_margin_right = (8 if phone else 12) * S.D
	var columns_gap := font_px if tab == "warehouses" else roundi((frame.size.x / S.D - 2*padding) * (.018 if phone else .024))
	var slots := S.row(columns_gap)
	line.add_child(slots)
	if header:
		line.custom_minimum_size.y = ((23 if tiny else 26) if phone else font_px * 2.5) * S.D
	else:
		var height: float = (61 if phone else 65) if tab == "warehouses" else ((38 if tiny else 42) if phone else clampf(UiTheme.window_size().y * .0705, 60, 78))
		_row_height = height * S.D
		line.custom_minimum_size.y = _row_height
	return line


func _cell(cells: Control, item: Control, i: int) -> void:
	if tab == "inventory" and i == 4:
		item.custom_minimum_size.x = (66 if tiny else (78 if phone else clampf(UiTheme.window_size().x*.07,78,114))) * S.D
	else:
		var weights := [2.,1.15,1.,1.] if tab == "warehouses" else [1.9,.81,.9,1.]
		S.expand(item, weights[i])
	cells.add_child(item)


func _text(value: String, strong: bool, positive: bool, right: bool) -> Label:
	var label := S.label(value, font_px if strong else maxi(10, font_px - 1), Color("#95d8c0") if positive else (INK if strong else SOFT), M.POPPINS_SEMI if strong else M.POPPINS)
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.tooltip_text = value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if right else HORIZONTAL_ALIGNMENT_LEFT
	return label


func _add_row(item: Dictionary, warehouse: bool) -> void:
	var row := _line(false)
	row.name = ("Plot" if warehouse else "Product") + str(item.id)
	_rows.add_child(row)
	var cells := row.get_child(0) as HBoxContainer
	var product := S.row(8)
	_cell(cells, product, 0)
	if warehouse and item.warehouse == 0:
		var empty_holder := CenterContainer.new()
		empty_holder.custom_minimum_size.x = (46 if phone else 62) * S.D
		product.add_child(empty_holder)
		var empty := S.picture(preload("res://empire/atlas/pictogrammes/pin.svg"), 17)
		empty.modulate = SOFT
		empty_holder.add_child(empty)
	else:
		product.add_child(_sprite(int(item.warehouse), 46 if phone else 62) if warehouse else ProductPortrait.make(item.id, (32 if tiny else (36 if phone else 42)) * S.D))
	var words := S.col(0)
	words.size_flags_vertical = SIZE_SHRINK_CENTER
	S.expand(words)
	product.add_child(words)
	words.add_child(_text(item.name, true, false, false))
	words.add_child(_text("N° %d · Niv. %d" % [item.id,item.level] if warehouse else str(item.category), false, false, false))
	if warehouse:
		_cell(cells, _text("Niveau %d" % item.warehouse if item.warehouse else "Non construit", true, false, true), 1)
		_cell(cells, _text("+%s %%" % Money.amount(item.bonus).trim_suffix(",00") if item.warehouse else "—", false, false, true), 2)
		_cell(cells, _text("+%s" % Money.grouped(item.added) if item.warehouse else "—", true, item.added > 0, true), 3)
	else:
		_cell(cells, _text(Money.grouped(item.qty), true, false, true), 1)
		for index in [2,3]:
			var amount := S.row(4)
			amount.alignment = BoxContainer.ALIGNMENT_END
			amount.add_child(S.picture(M.DUCAT, 13 if phone else 17))
			var number := _text(Money.amount(item.price if index == 2 else item.value), index == 3, false, true)
			number.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
			amount.add_child(number)
			_cell(cells, amount, index)
		var sell := S.button("Vendre", sell_product.emit.bind(str(item.id)), "gold")
		sell.set_meta("tut","sell_product")
		sell.custom_minimum_size.y = (32 if tiny else (34 if phone else 39)) * S.D
		_cell(cells, sell, 4)
