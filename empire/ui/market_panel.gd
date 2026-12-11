class_name MarketPanel
extends Control
## Écran « Marché » entre joueurs, en deux onglets : produits et employés (cartes).
## À gauche, les offres des autres vendeurs ; à droite, ce que tu peux vendre et tes annonces.
## Affichage pur : main.gd fournit les données (refresh) et traite les signaux.

# Le canevas du jeu est en 1920 × 1080. Dessiner à cette densité empêche Godot
# de rastériser les petits caractères à quelques pixels avant la mise à l'échelle.
const DENSITY := 3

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


var tab := "products"
var filter := ""
var sort_mode := "cat"
var search := ""
var _info: Dictionary = {}
var _frame: PanelContainer
var _tab_products: Button
var _tab_employees: Button
var _cash_label: Label
var _tokens_label: Label
var _left_title: Label
var _search_edit: LineEdit
var _sort_btn: Button
var _bar_holder: ScrollContainer
var _chips: HBoxContainer
var _left: VBoxContainer
var _right: VBoxContainer
var _expanded: Dictionary = {}
var _mono := SystemFont.new()


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_mono.font_names = PackedStringArray(["Spline Sans Mono", "Consolas", "Roboto Mono", "monospace"])
	var dim := ModalBackdrop.new()
	dim.color = Color(ScreenModal.INK, 0.96)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.dismissed.connect(closed.emit)
	add_child(dim)
	_frame = _panel(ScreenModal.BODY, ScreenModal.GOLD_EDGE, 8, 1, 1)
	_frame.clip_contents = true
	dim.panel = _frame
	add_child(_frame)
	var stack := _column(0)
	_frame.add_child(stack)
	stack.add_child(_header())
	var padding := _panel(ScreenModal.BODY, Color.TRANSPARENT, 0, 12, 12)
	padding.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(padding)
	var columns := _row(12)
	padding.add_child(columns)
	var offers := _column(8)
	_expand(offers, 2.04)
	columns.add_child(offers)
	offers.add_child(_tools())
	_bar_holder = ScrollContainer.new()
	_bar_holder.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_bar_holder.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UiTheme.touch_scroll(_bar_holder)
	_bar_holder.follow_focus = true
	_bar_holder.scroll_deadzone = 5 * DENSITY
	_chips = _row(3)
	_bar_holder.add_child(_chips)
	offers.add_child(_bar_holder)
	var scroll := _scroll()
	offers.add_child(scroll)
	_left = _column(8)
	_expand(_left)
	scroll.add_child(_left)
	var aside := _panel(ScreenModal.CARD, ScreenModal.LINE, 8, 8, 8)
	_expand(aside)
	columns.add_child(aside)
	var personal := _scroll()
	aside.add_child(personal)
	_right = _column(5)
	_expand(_right)
	_right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	personal.add_child(_right)
	resized.connect(_layout)
	_layout()


# Les contrôles utilisent les cotes locales du HTML. Une seule transformation
# conserve les proportions du cadre et des polices dans le canevas Godot.
func _layout() -> void:
	var safe := UiTheme.safe_rect(size)
	if not safe.has_area():
		return
	var k := minf(safe.size.x / 844.0, safe.size.y / 390.0)
	_frame.scale = Vector2.ONE * k / DENSITY
	_frame.position = safe.position + Vector2.ONE * (12.0 * k)
	_frame.size = (safe.size / k - Vector2.ONE * 24.0) * DENSITY


func _header() -> Control:
	var bar := _panel(ScreenModal.BAR, Color.TRANSPARENT, 7, 12, 8)
	bar.custom_minimum_size.y = 52 * DENSITY
	var h := _row(8)
	bar.add_child(h)
	var tile := _panel(ScreenModal.RAISED, ScreenModal.GOLD_EDGE, 5, 3, 3)
	tile.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var icon := UiIcon.make(UiIcon.Kind.SHOP, 22 * DENSITY)
	icon.modulate = ScreenModal.GOLD
	tile.add_child(icon)
	h.add_child(tile)
	h.add_child(_label("Marché", 24, ScreenModal.TEXT, ScreenModal.PLAYFAIR))
	_spacer(h)
	var tabs := _panel(ScreenModal.CARD, ScreenModal.LINE, 6, 4, 4)
	tabs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(tabs)
	var switches := _row(4)
	tabs.add_child(switches)
	_tab_products = _button("Produits", set_tab.bind("products"))
	_tab_employees = _button("Employés", set_tab.bind("employees"))
	_tab_employees.set_meta("tut", "market_employees")
	for b: Button in [_tab_products, _tab_employees]:
		b.custom_minimum_size = Vector2(74, 26) * DENSITY
		switches.add_child(b)
	_spacer(h)
	_cash_label = _wallet(h, ScreenModal.DUCAT, "Ducats")
	_tokens_label = _wallet(h, ScreenModal.TOKEN, "Jetons d’Empire")
	var close := _button("×", closed.emit)
	close.custom_minimum_size = Vector2(32, 32) * DENSITY
	close.add_theme_font_size_override("font_size", 20 * DENSITY)
	close.tooltip_text = "Fermer le marché"
	close.accessibility_name = close.tooltip_text
	close.set_meta("tut", "panel_close")
	h.add_child(close)
	return bar


func _wallet(h: HBoxContainer, texture: Texture2D, currency: String) -> Label:
	var badge := _panel(ScreenModal.BODY, ScreenModal.LINE, 6, 7, 3)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.tooltip_text = currency
	h.add_child(badge)
	var row := _row(4)
	badge.add_child(row)
	var coin := TextureRect.new()
	coin.texture = texture
	coin.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	coin.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	coin.custom_minimum_size = Vector2(16, 16) * DENSITY
	coin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(coin)
	var amount := _label("", 12, ScreenModal.TEXT, ScreenModal.POPPINS_SEMI)
	row.add_child(amount)
	return amount


func _tools() -> Control:
	var h := _row(4)
	_left_title = _label("", 13, ScreenModal.TEXT, ScreenModal.POPPINS_MEDIUM)
	_expand(_left_title)
	h.add_child(_left_title)
	_search_edit = LineEdit.new()
	_search_edit.placeholder_text = "Rechercher…"
	_search_edit.accessibility_name = "Rechercher sur le marché"
	_search_edit.custom_minimum_size = Vector2(160, 27) * DENSITY
	_search_edit.add_theme_font_override("font", ScreenModal.POPPINS)
	_search_edit.add_theme_font_size_override("font_size", 11 * DENSITY)
	_search_edit.add_theme_stylebox_override("normal", _box(ScreenModal.CARD, ScreenModal.LINE, 5, 8, 1))
	_search_edit.add_theme_stylebox_override("focus", _box(ScreenModal.CARD, ScreenModal.GOLD_EDGE, 5, 8, 1))
	for state: String in ["normal", "focus"]:
		_search_edit.get_theme_stylebox(state).content_margin_left = 23 * DENSITY
	_search_edit.draw.connect(func() -> void:
		var center := Vector2(11 * DENSITY, _search_edit.size.y / 2.0 - DENSITY)
		_search_edit.draw_arc(center, 3 * DENSITY, 0, TAU, 24, ScreenModal.SOFT, DENSITY, true)
		_search_edit.draw_line(center + Vector2.ONE * 2 * DENSITY, center + Vector2.ONE * 5 * DENSITY, ScreenModal.SOFT, DENSITY, true))
	_search_edit.clear_button_enabled = true
	_search_edit.text_changed.connect(func(t: String) -> void:
		search = t.strip_edges().to_lower()
		_render_lists(true))
	h.add_child(_search_edit)
	_sort_btn = _button("", func() -> void:
		sort_mode = {"cat": "price_asc", "price_asc": "price_desc", "price_desc": "name", "name": "best", "best": "cat"}[sort_mode]
		_render(true))
	_sort_btn.custom_minimum_size.x = 111 * DENSITY
	h.add_child(_sort_btn)
	return h


func set_tab(t: String) -> void:
	if t != tab:
		tab = t
		_render(true)


func refresh(info: Dictionary) -> void:
	if info != _info:
		_info = info
		_render()


func update_wallet(cash: int, tokens: int) -> void:
	_info["cash"] = cash
	_info["tokens"] = tokens
	_cash_label.text = Money.amount(cash)
	_tokens_label.text = Money.grouped(tokens)


static func _box(fill: Color, edge: Color, radius: int, x: int, y: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = edge
	s.set_border_width_all(DENSITY if edge.a > 0 else 0)
	s.set_corner_radius_all(radius * DENSITY)
	s.content_margin_left = x * DENSITY
	s.content_margin_right = x * DENSITY
	s.content_margin_top = y * DENSITY
	s.content_margin_bottom = y * DENSITY
	return s


static func _panel(fill: Color, edge: Color, radius: int, x: int, y: int) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _box(fill, edge, radius, x, y))
	return p


static func _row(gap: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", gap * DENSITY)
	return row


static func _column(gap: int) -> VBoxContainer:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", gap * DENSITY)
	return col


static func _expand(control: Control, weight: float = 1.0) -> void:
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	control.size_flags_stretch_ratio = weight


static func _spacer(parent: HBoxContainer) -> void:
	var space := Control.new()
	_expand(space)
	space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(space)


static func _label(value: String, px: int = 11, color: Color = ScreenModal.SOFT, font: Font = ScreenModal.POPPINS) -> Label:
	var l := Label.new()
	l.text = value
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", px * DENSITY)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("line_spacing", 0)
	return l


static func _wrap(value: String, px: int = 11, color: Color = ScreenModal.SOFT, font: Font = ScreenModal.POPPINS) -> Label:
	var l := _label(value, px, color, font)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_expand(l)
	return l


# Largeur naturelle dans une rangée de badges, avec retour à la ligne pour les valeurs longues.
static func _bounded_label(value: String, px: int, color: Color, font: Font, max_width: int) -> Label:
	var l := _wrap(value, px, color, font)
	l.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var natural := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px * DENSITY).x
	l.custom_minimum_size.x = minf(ceilf(natural) + DENSITY, max_width * DENSITY)
	return l


static func _skin(b: Button, fill: Color, edge: Color, ink: Color, pad: int) -> void:
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var bg := fill
		match state:
			"hover": bg = fill.lightened(0.08)
			"pressed": bg = fill.darkened(0.10)
			"disabled": bg = ScreenModal.BAR
		b.add_theme_stylebox_override(state, _box(bg, edge, 5, pad, 2))
	var focus := _box(Color.TRANSPARENT, ScreenModal.GOLD, 5, pad, 2)
	b.add_theme_stylebox_override("focus", focus)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(state, ink)
	b.add_theme_color_override("font_disabled_color", ScreenModal.SOFT)


static func _button(value: String, cb: Callable, primary: bool = false, pad: int = 8) -> Button:
	var b := Button.new()
	b.text = value
	b.custom_minimum_size.y = 26 * DENSITY
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_override("font", ScreenModal.POPPINS_MEDIUM)
	b.add_theme_font_size_override("font_size", 11 * DENSITY)
	_skin(b, ScreenModal.GOLD if primary else ScreenModal.BODY, ScreenModal.GOLD_EDGE if primary else ScreenModal.LINE, ScreenModal.INK if primary else ScreenModal.TEXT, pad)
	b.pressed.connect(cb)
	return b


static func _scroll() -> ScrollContainer:
	var sc := ScrollContainer.new()
	UiTheme.touch_scroll(sc)
	sc.scroll_deadzone = 5 * DENSITY
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER if UiTheme.compact_mode() else ScrollContainer.SCROLL_MODE_AUTO
	return sc


static func _clear(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()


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


func _render(reset_scroll: bool = false) -> void:
	update_wallet(int(_info.get("cash", 0)), int(_info.get("tokens", 0)))
	for b: Button in [_tab_products, _tab_employees]:
		var selected := (b == _tab_products) == (tab == "products")
		_skin(b, ScreenModal.RAISED if selected else ScreenModal.CARD, Color.TRANSPARENT, ScreenModal.GOLD if selected else ScreenModal.SOFT, 8)
		if selected:
			var face: StyleBoxFlat = b.get_theme_stylebox("normal")
			face.border_color = ScreenModal.GOLD
			face.border_width_bottom = 2 * DENSITY
	_sort_btn.text = "≡  Tri · " + str({"cat":"catégorie", "price_asc":"prix ↑", "price_desc":"prix ↓", "name":"nom A–Z", "best":"quantité" if tab == "products" else "valeur"}[sort_mode])
	var options: Array = [{"id":"", "name":"Toutes" if tab == "products" else "Tous"}]
	options.append_array(_info.get("filters", []))
	if tab == "employees":
		options.append({"id":"manager", "name":"Managers"})
	elif filter == "manager":
		filter = ""
	_clear(_chips)
	for item: Dictionary in options:
		var caption := str({"manufacturing":"Industrie", "services_tech":"Services"}.get(item.id, item.name))
		var pad := 6 if tab == "products" else 3
		var chip := _button(caption, _select_filter.bind(item.id), filter == item.id, pad)
		chip.tooltip_text = str(item.name)
		chip.accessibility_name = str(item.name)
		if filter != item.id:
			_skin(chip, ScreenModal.CARD, ScreenModal.LINE, ScreenModal.SOFT, pad)
		_chips.add_child(chip)
	_render_lists(reset_scroll)


func _select_filter(id: String) -> void:
	filter = id
	_render(true)


func _render_lists(reset_scroll: bool = false) -> void:
	_clear(_left)
	_clear(_right)
	if reset_scroll:
		(_left.get_parent() as ScrollContainer).scroll_vertical = 0
		(_right.get_parent() as ScrollContainer).scroll_vertical = 0
	var products := tab == "products"
	var offers := _sorted(_info.get("offers_products" if products else "offers_employees", []), "price_cents")
	_left_title.text = "%s (%d)" % ["Offres des autres joueurs" if products else "Employés en vente", offers.size()]
	if offers.is_empty():
		_left.add_child(_wrap("Aucune offre pour cette recherche." if filter != "" or search != "" else "Aucune offre pour le moment. Le marché se renouvelle chaque jour.", 13))
	for offer: Dictionary in offers:
		_left.add_child(_product_offer(offer) if products else _employee_offer(offer))
	var personal := _sorted(_info.get("stock" if products else "team", []), "price_cents" if products else "value_cents")
	var head := _row(4)
	_right.add_child(head)
	head.add_child(_wrap("Mon stock · à vendre" if products else "Mon personnel · à vendre", 13, ScreenModal.GOLD, ScreenModal.POPPINS_MEDIUM))
	var count := "%d lot%s" % [personal.size(), "s" if personal.size() > 1 else ""]
	if not products:
		var available := personal.filter(func(e: Dictionary) -> bool: return str(e.sale_status).is_empty()).size()
		count = "%d à vendre" % available
	var counter := _label(count, 11, ScreenModal.SOFT, _mono)
	counter.tooltip_text = "Effectif · %s" % _info.get("count_text", "") if not products else "Lots en stock"
	head.add_child(counter)
	var items := _column(7)
	items.alignment = BoxContainer.ALIGNMENT_CENTER
	items.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right.add_child(items)
	if personal.is_empty():
		items.add_child(_wrap("Rien à vendre dans cette catégorie." if products else "Aucun employé dans cette catégorie."))
	for item: Dictionary in personal:
		items.add_child(_stock_row(item) if products else _team_row(item))
	var line := ColorRect.new()
	line.color = ScreenModal.LINE
	line.custom_minimum_size.y = 1 * DENSITY
	_right.add_child(line)
	var mine: Array = []
	for listing: Dictionary in _info.get("my_listings", []):
		if listing.kind == ("product" if products else "employee") and _in_filter(listing):
			mine.append(listing)
	var footer := _row(4)
	_right.add_child(footer)
	footer.add_child(_label("Mes annonces (%d)" % mine.size(), 11, ScreenModal.GOLD))
	if mine.is_empty():
		_spacer(footer)
		footer.add_child(_label("Aucune en cours."))
	for listing: Dictionary in mine:
		_right.add_child(_listing_row(listing))


static func _action(value: String, cb: Callable, affordable: bool, primary: bool) -> Button:
	var b := _button(value, cb, primary, 4)
	b.disabled = not affordable
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_expand(b)
	return b


func _product_offer(o: Dictionary) -> Control:
	var card := _panel(ScreenModal.CARD, ScreenModal.LINE, 8, 8, 8)
	card.custom_minimum_size.y = 105 * DENSITY
	var h := _row(8)
	card.add_child(h)
	var identity := _row(4)
	_expand(identity)
	h.add_child(identity)
	identity.add_child(ProductPortrait.make(o.product, 36 * DENSITY))
	var description := _column(1)
	description.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_expand(description)
	identity.add_child(description)
	description.add_child(_wrap(o.name, 16, ScreenModal.TEXT, ScreenModal.PLAYFAIR))
	description.add_child(_wrap("%s · %s" % [o.seller, Money.grouped(o.qty)]))
	description.add_child(_wrap(o.left_text, 11, ScreenModal.SOFT, _mono))
	var prices := _column(3)
	_expand(prices)
	prices.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	prices.tooltip_text = "Montant des produits + frais d’achat"
	h.add_child(prices)
	var rate := _row(3)
	rate.alignment = BoxContainer.ALIGNMENT_BEGIN
	prices.add_child(rate)
	rate.add_child(_bounded_label("%s/u." % o.unit_text, 13, ScreenModal.TEXT, ScreenModal.POPPINS_MEDIUM, 106))
	var delta := _panel(ScreenModal.RAISED, ScreenModal.GOLD_EDGE, 4, 3, 0)
	delta.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	delta.tooltip_text = "Écart par rapport au cours"
	delta.add_child(_label("%+d %%" % roundi(o.delta_pct), 10, ScreenModal.GOLD))
	rate.add_child(delta)
	prices.add_child(_wrap("Lot %s" % o.quote, 11, ScreenModal.SOFT, _mono))
	var actions := _column(4)
	_expand(actions)
	actions.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(actions)
	actions.add_child(_action("Tout · %s" % o.total_text, buy_pressed.emit.bind(int(o.listing_id), int(o.qty)), o.affordable, true))
	if int(o.qty) > 10:
		prices.add_child(_wrap("10 u. %s" % o.small_quote, 11, ScreenModal.SOFT, _mono))
		actions.add_child(_action("Acheter 10 · %s" % o.small_text, buy_pressed.emit.bind(int(o.listing_id), 10), o.small_affordable, false))
	return card


static func _grade_text(e: Dictionary) -> String:
	return "Rang %s · Formation niv. %d" % [e.rarity, e.train_level]


func _employee_offer(e: Dictionary) -> Control:
	var card := _panel(ScreenModal.CARD, ScreenModal.LINE, 8, 8, 5)
	card.custom_minimum_size.y = 67 * DENSITY
	var stack := _column(4)
	card.add_child(stack)
	var h := _row(7)
	stack.add_child(h)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h.add_child(EmployeePortrait.make(e, 36 * DENSITY))
	var identity := _column(0)
	_expand(identity, 1.30)
	identity.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(identity)
	var name_row := HFlowContainer.new()
	name_row.add_theme_constant_override("h_separation", 3 * DENSITY)
	name_row.add_theme_constant_override("v_separation", 0)
	identity.add_child(name_row)
	name_row.add_child(EmployeePortrait.link(_bounded_label(e.name, 15, ScreenModal.TEXT, ScreenModal.PLAYFAIR, 147), e))
	var rank := _panel(ScreenModal.RAISED, ScreenModal.GOLD_EDGE, 4, 3, 0)
	rank.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rank.add_child(_label("Rang %s" % e.rarity, 10, ScreenModal.GOLD))
	name_row.add_child(rank)
	identity.add_child(_wrap("Formation niv. %d" % e.train_level, 11))
	var specialty := str(e.spec_name)
	if int(e.manager_level) > 0:
		specialty = "Manager niv. %d · %s" % [e.manager_level, specialty]
	identity.add_child(_wrap(specialty))
	var price := _column(0)
	_expand(price, 1.24)
	price.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(price)
	price.add_child(_wrap(e.price_text, 13, ScreenModal.TEXT, ScreenModal.POPPINS_SEMI))
	price.add_child(_wrap(e.seller, 11, ScreenModal.SOFT, _mono))
	var actions := _column(2)
	_expand(actions, 0.96)
	actions.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(actions)
	var id := int(e.listing_id)
	var caption := "Société niv. %d" % e.required_level if e.has("required_level") else "Recruter"
	var hire := _action(caption, buy_pressed.emit.bind(id, 1), e.affordable, true)
	if e.affordable:
		hire.set_meta("tut", "hire")
	actions.add_child(hire)
	var detail := _wrap(("%d ans · %s · %s\n%s · Écart à la valeur %+d %%\n%s" % [e.age, e.wage_text, e.left_text, e.skills_text, roundi(e.delta_pct), e.bonus_text]).strip_edges())
	stack.add_child(detail)
	detail.visible = _expanded.has(id)
	var more := _button("Détails", func() -> void:
		detail.visible = not detail.visible
		if detail.visible:
			_expanded[id] = true
		else:
			_expanded.erase(id))
	more.custom_minimum_size.y = 0
	more.flat = true
	actions.add_child(more)
	return card


func _stock_row(s: Dictionary) -> Control:
	var card := _panel(ScreenModal.BODY, ScreenModal.LINE, 6, 8, 8)
	card.custom_minimum_size.y = 74 * DENSITY
	var sale := sell_product_pressed.emit.bind(str(s.id))
	var h := _row(4)
	card.add_child(h)
	var identity := _column(2)
	identity.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_expand(identity)
	h.add_child(identity)
	identity.add_child(ProductPortrait.caption(s.id, _wrap("%s × %s" % [s.name, Money.grouped(s.qty)], 12, ScreenModal.TEXT, ScreenModal.POPPINS_MEDIUM), 19 * DENSITY))
	identity.add_child(_wrap("Dispo · %s u." % Money.grouped(s.qty), 11, ScreenModal.SOFT, _mono))
	var course := _wrap("%s  %s" % [s.price_text, ("%+.1f %%" % s.change_pct).replace(".", ",")], 11, ScreenModal.GOLD)
	identity.add_child(course)
	if s.hist.size() > 1:
		var spark := Sparkline.new()
		spark.values = s.hist
		spark.color = ScreenModal.GOLD
		spark.custom_minimum_size = Vector2(30, 18) * DENSITY
		spark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		spark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(spark)
	var sell := _button("Vendre", sale, true)
	sell.set_meta("tut", "sell_product")
	h.add_child(sell)
	# Le bouton sous la ligne s'annule aussi quand le joueur fait défiler son stock.
	var target := Button.new()
	target.flat = true
	target.focus_mode = Control.FOCUS_NONE
	target.tooltip_text = str(s.detail)
	target.accessibility_name = "Vendre · %s" % s.name
	target.pressed.connect(sale)
	card.add_child(target)
	card.move_child(target, 0)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	identity.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return card


func _team_row(e: Dictionary) -> Control:
	var card := _panel(ScreenModal.BODY, ScreenModal.LINE, 6, 8, 6)
	var h := _row(5)
	card.add_child(h)
	h.add_child(EmployeePortrait.make(e, 28 * DENSITY))
	var info := _column(1)
	_expand(info)
	h.add_child(info)
	info.add_child(_wrap(e.name, 12, ScreenModal.TEXT, ScreenModal.POPPINS_MEDIUM))
	info.add_child(_wrap("%s%s · %s" % ["Manager · " if int(e.manager_level) > 0 else "", e.spec_name, _grade_text(e)], 11, ScreenModal.GOLD))
	info.add_child(_wrap("Est. %s" % e.value_text, 11, ScreenModal.SOFT, _mono))
	if str(e.sale_status).is_empty():
		var sell := _button("Vendre", sell_employee_pressed.emit.bind(int(e.id)))
		sell.tooltip_text = e.assignment
		h.add_child(sell)
	else:
		info.add_child(_wrap(e.sale_status, 11, ScreenModal.GOLD))
	return card


func _listing_row(l: Dictionary) -> Control:
	var card := _panel(ScreenModal.BODY, ScreenModal.LINE, 6, 6, 4)
	var stack := _column(2)
	card.add_child(stack)
	var title := _wrap(l.title, 12, ScreenModal.TEXT, ScreenModal.POPPINS_MEDIUM)
	if l.kind == "product":
		stack.add_child(ProductPortrait.caption(l.product, title, 20 * DENSITY))
	else:
		var who := _row(4)
		stack.add_child(who)
		who.add_child(EmployeePortrait.make(l, 24 * DENSITY))
		who.add_child(title)
	var description := str(l.detail) if l.kind == "product" else "%s · %s" % [l.spec_name, _grade_text(l)]
	stack.add_child(_wrap("%s · %s" % [l.price_text, description], 11, ScreenModal.GOLD))
	var actions := _row(4)
	stack.add_child(actions)
	actions.add_child(_wrap(l.left_text, 11, ScreenModal.SOFT, _mono))
	actions.add_child(_button("Prix", relist_pressed.emit.bind(int(l.listing_id)), false, 5))
	actions.add_child(_button("Retirer", cancel_pressed.emit.bind(int(l.listing_id)), false, 5))
	return card
