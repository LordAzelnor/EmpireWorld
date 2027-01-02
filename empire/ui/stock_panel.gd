class_name StockPanel
extends SaleHost
## Fenêtre « Stocks » : le stock commun et le comptoir de vente, puis ce que chaque entrepôt apporte. Affichage pur : main.gd fournit
## les données (`_stock_info`) et branche les ventes.

signal closed()
signal parcel_pressed(parcel_id: int)

const Visuals := preload("res://empire/ui/parcel_visuals.gd")
const SORTS := [["-qty", "Gros stock"], ["qty", "Petit stock"], ["name", "Nom, A à Z"], ["-name", "Nom, Z à A"], ["-price", "Plus cher"], ["price", "Moins cher"], ["-value", "Plus de valeur"], ["value", "Moins de valeur"]]

var tab := ""
var tools: ListTools
var _data := {}
var _state := ListTools.fresh("qty", true)
var _head: Capacity
var _list: VBoxContainer
var _tools_key := []
var _rows_key := []


func _init() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	add_child(window)
	window.closed.connect(closed.emit)
	window.tab_picked.connect(show_tab)
	window.refit.connect(func() -> void:
		_tools_key = []
		_rows_key = []
		_show())
	show_tab("inventory")


func refresh(info: Dictionary) -> void:
	_data = info
	_show()


## Choisit un produit : s'il est en stock, sa fiche s'ouvre.
func focus_product(product: String) -> void:
	if not _data.get("sale", {}).get("sheets", {}).has(product):
		return
	_state.query = ""
	_state.category = ""
	_tools_key = []
	show_tab("inventory")
	desk.product = product
	desk.tracked = ""
	_show()


func show_tab(id: String) -> void:
	if tab == id:
		return
	tab = id
	window.setup("Stocks", "", [["inventory", "Inventaire"], ["warehouses", "Entrepôts"]], id)
	window.clear()
	window.scroll_to_top()
	_close_desk()
	_tools_key = []
	_rows_key = []
	_head = null
	window.split(id == "inventory")
	_show()


## Retour : la saisie d'un prix se ferme avant la fenêtre.
func back() -> bool:
	return desk != null and desk.close_price()


func show_price(cfg: Dictionary) -> PriceForm:
	return desk.show_price(cfg)


func _show() -> void:
	if _data.is_empty():
		return
	if tab == "inventory":
		_show_inventory()
	else:
		_show_warehouses()


func _show_inventory() -> void:
	var k := window.k
	var groups := {}
	for row: Dictionary in _data.products:
		groups[str(row.category)] = true
	var names := groups.keys()
	names.sort()
	var key := [k, window.small, names, _data.products.is_empty()]
	if key != _tools_key:
		_tools_key = key
		NightWindow.clear_box(window.left)
		_close_desk()
		_head = Capacity.new(k)
		window.left.add_child(_head)
		window.left.add_child(NightKit.gap(NightKit.px(18.0, 6.0) * k))
		tools = null
		if not _data.products.is_empty():
			tools = ListTools.new(k, _state, "Rechercher un produit", [["", "Catégories"]] + names.map(func(id: String) -> Array: return [id, id]), SORTS)
			tools.changed.connect(_show)
			if UiNight.phone() and UiTheme.window_size().x < 840:
				# Deux rangées lisibles dans le défilement existant de l’inventaire.
				tools.remove_child(tools.search)
				window.left.add_child(tools.search)
				window.left.add_child(NightKit.gap(4 * k))
			window.left.add_child(tools)
			window.left.add_child(NightKit.gap(NightKit.px(14.0, 6.0) * k))
		_list = NightKit.column()
		window.left.add_child(_list)
		_open_desk(_list)
	_head.show_info(_data)
	var shown := ListTools.apply(_data.products, _state, func(row: Dictionary) -> String: return str(row.name), func(row: Dictionary, id: String) -> bool: return row.category == id)
	var sale: Dictionary = _data.sale
	var known := {}
	for row: Dictionary in sale.products:
		known[row.id] = row
	desk.refresh({"products": shown.map(func(row: Dictionary) -> Dictionary: return known[row.id]), "sheets": sale.sheets, "tracking": sale.tracking,
		"empty": "Aucun produit ne correspond à cette recherche." if ListTools.filtering(_state) else "Ton stock est vide.",
		"note": ActivityFeed.unit(shown.size(), "produit", "produits")}, false)


func _show_warehouses() -> void:
	var k := window.k
	var key := [k, window.small, _data.plots, _data.used, _data.capacity, _data.value]
	if key == _rows_key:
		return
	_rows_key = key
	NightWindow.clear_box(window.left)
	_head = Capacity.new(k)
	window.left.add_child(_head)
	_head.show_info(_data)
	window.left.add_child(NightKit.gap(NightKit.px(14.0, 6.0) * k))
	var given := int(_data.capacity) - int(_data.base)
	window.left.add_child(NightKit.paragraph("%s places de base et %s apportées par %s. Chaque niveau d’entrepôt ajoute %s places, avant le bonus de la parcelle." % [
		Money.grouped(int(_data.base)), Money.grouped(given), ActivityFeed.unit(int(_data.depots), "entrepôt", "entrepôts"), Money.grouped(int(_data.step))], NightKit.px(14.0, 12.0) * k))
	window.left.add_child(NightKit.gap(NightKit.px(10.0, 4.0) * k))
	var list := NightKit.Rows.new(k)
	window.left.add_child(list)
	for plot: Dictionary in _data.plots:
		list.add_child(_warehouse_row(plot))
	if _data.plots.is_empty():
		window.left.add_child(NightKit.paragraph("Aucune parcelle pour l’instant : l’entrepôt se construit sur une parcelle.", NightKit.px(15.0, 13.0) * k))


func _warehouse_row(plot: Dictionary) -> NightKit.Row:
	var k := window.k
	var built := int(plot.warehouse)
	var image: Texture2D = Visuals.texture(Visuals.picture_path("warehouse", built).trim_prefix(Visuals.ROOT)) if built > 0 else null
	var detail := "Entrepôt niveau %d" % built
	if built > 0:
		if int(plot.bonus) > 0:
			detail += ", bonus de la parcelle +%s %%" % Money.amount(int(plot.bonus)).trim_suffix(",00")
	elif int(plot.level) < int(_data.opens):
		detail = "S’ouvre au niveau %d de la parcelle, elle est au niveau %d" % [int(_data.opens), int(plot.level)]
	else:
		detail = "Emplacement prêt, entrepôt à construire"
	var row := NightKit.Row.new(k, NightKit.Vignette.new(k, Vector2(NightKit.px(92.0, 60.0), NightKit.px(58.0, 42.0)), image, "stocks"), str(plot.name).get_slice(" · ", 0), "N° %d, %s" % [int(plot.id), detail.left(1).to_lower() + detail.substr(1)])
	row.name = "Plot%d" % int(plot.id)
	row.pressed.connect(parcel_pressed.emit.bind(int(plot.id)))
	if built > 0:
		row.show_value("+%s" % Money.grouped(int(plot.added)), "places", UiNight.MAKE)
	else:
		var go := NightKit.small_button(k, "Voir la parcelle", "", parcel_pressed.emit.bind(int(plot.id)))
		go.size_flags_vertical = SIZE_SHRINK_CENTER
		row.line_box.add_child(go)
	return row


## Le stock commun d'un coup d'œil : image, jauge, places et valeur au cours.
class Capacity extends HBoxContainer:
	var _meter: NightKit.Meter
	var _used: Label
	var _free: Label
	var _value: Label

	func _init(k: float) -> void:
		size_flags_horizontal = SIZE_EXPAND_FILL
		add_theme_constant_override("separation", roundi(NightKit.px(24.0, 14.0) * k))
		var art := NightKit.picture(Visuals.texture(Visuals.picture_path("warehouse", 7).trim_prefix(Visuals.ROOT)), 0.0)
		art.custom_minimum_size = Vector2(NightKit.px(100.0, 62.0), NightKit.px(74.0, 48.0)) * k
		add_child(art)
		var words := NightKit.column(NightKit.px(6.0, 3.0) * k)
		words.alignment = BoxContainer.ALIGNMENT_CENTER
		words.size_flags_horizontal = SIZE_EXPAND_FILL
		add_child(words)
		words.add_child(UiNight.label("Stock commun", NightKit.px(16.0, 14.0) * k, UiNight.TEXT, UiNight.SEMI))
		_meter = NightKit.Meter.new(NightKit.px(9.0, 7.0) * k, UiNight.GOLD)
		words.add_child(_meter)
		var narrow := UiNight.phone() and UiTheme.window_size().x < 840
		var pair: Container = HFlowContainer.new() if narrow else HBoxContainer.new()
		pair.add_theme_constant_override("h_separation" if narrow else "separation", roundi(10 * k))
		words.add_child(pair)
		_used = UiNight.label("", 12 * k, UiNight.SOFT) if narrow else NightKit.line("", NightKit.px(14.0, 12.0) * k, UiNight.SOFT)
		_used.name = "Used"
		pair.add_child(_used)
		_free = UiNight.label("", NightKit.px(14.0, 12.0) * k, UiNight.SOFT)
		_free.name = "Free"
		pair.add_child(_free)
		var worth: BoxContainer = HBoxContainer.new() if narrow else NightKit.column()
		worth.alignment = BoxContainer.ALIGNMENT_CENTER
		if narrow:
			worth.size_flags_horizontal = SIZE_SHRINK_BEGIN
			words.add_child(worth)
		else:
			worth.size_flags_horizontal = SIZE_SHRINK_END
			add_child(worth)
		var caption := UiNight.label("Valeur au cours", NightKit.px(14.0, 12.0) * k, UiNight.SOFT)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		worth.add_child(caption)
		var amount := NightKit.coin_label("", NightKit.px(23.0, 17.0) * k, UiNight.TEXT, k)
		amount.alignment = BoxContainer.ALIGNMENT_END
		worth.add_child(amount)
		_value = amount.get_node("Text")

	func show_info(info: Dictionary) -> void:
		var used := int(info.used)
		var room := int(info.capacity)
		var free := room - used
		_meter.show_part(float(used) / maxf(room, 1.0), UiNight.GOLD if free > 0 else UiNight.ALERT)
		_used.text = "%s sur %s places" % [Money.grouped(used), Money.grouped(room)]
		_free.text = "%s libres" % Money.grouped(free) if free >= 0 else "%s en trop" % Money.grouped(-free)
		_free.add_theme_color_override("font_color", UiNight.SOFT if free > 0 else UiNight.ALERT)
		_value.text = Money.amount(int(info.value))
