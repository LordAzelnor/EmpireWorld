class_name FlowView
extends Node
## Vue des flux : le chemin d'un produit, du bâtiment au stock commun, puis au marché ou en rayon. Chaque étape s'ouvre au toucher.
## Les traits montrent des mouvements déjà possibles ; un canal refusé est gris, barré d'une croix, avec sa raison.

signal step_pressed(kind: String, data: Dictionary)
signal back_pressed()

const Visuals := preload("res://empire/ui/parcel_visuals.gd")

var _w: NightWindow
var _info := {}
var _sel := {}
var _back := false
var _key := []
var _memory := {}
var _source: Dictionary            # {medal, words} du bâtiment, dont le temps avance


## Trait doré en tirets qui avancent vers la droite ; il se partage en deux à la fin de la chaîne.
class Link extends Control:
	var k := 1.0
	var start: Control              # médaillon de départ
	var ways := []                  # [[médaillon d'arrivée, ouvert], …]
	var _shift := 0.0

	func _init(unit: float, from: Control, targets: Array) -> void:
		k = unit
		start = from
		ways = targets
		mouse_filter = MOUSE_FILTER_IGNORE
		size_flags_horizontal = SIZE_EXPAND_FILL
		custom_minimum_size.x = (34.0 if UiNight.phone() else 56.0) * k

	func _process(delta: float) -> void:
		if not is_visible_in_tree() or UiNight.still():
			return
		_shift = fposmod(_shift + delta * 9.0 * k, 16.0 * k)
		queue_redraw()

	func _level(medal: Control) -> float:
		return medal.get_global_rect().get_center().y - global_position.y

	func _draw() -> void:
		for way: Array in ways:
			var path := Curve2D.new()
			var from := Vector2(6 * k, _level(start))
			var to := Vector2(size.x - 6 * k, _level(way[0]))
			path.add_point(from, Vector2.ZERO, Vector2(size.x * 0.45, 0))
			path.add_point(to, Vector2(-size.x * 0.45, 0))
			var long := path.get_baked_length()
			var open := bool(way[1])
			var color := Color(UiNight.GOLD, 0.7) if open else Color(UiNight.PALE, 0.55)
			var at := (_shift if open else 0.0) - 16.0 * k
			while at < long:
				var a := maxf(at, 0.0)
				var b := minf(at + 8.0 * k, long)
				if b > a:
					draw_line(path.sample_baked(a), path.sample_baked(b), color, 2.0 * k, true)
				at += 16.0 * k
			if not open:
				var mid := path.sample_baked(long * 0.5)
				var arm := 5.0 * k
				draw_circle(mid, 11.0 * k, Color("#142231"), true, -1.0, true)
				draw_line(mid - Vector2(arm, arm), mid + Vector2(arm, arm), UiNight.PALE, 2.0 * k, true)
				draw_line(mid + Vector2(-arm, arm), mid + Vector2(arm, -arm), UiNight.PALE, 2.0 * k, true)


func _init(window: NightWindow) -> void:
	_w = window
	_w.split(false)


## `info` : données de la vue parcelle ; `sel` : {prod, line, target}.
func refresh(info: Dictionary, sel: Dictionary, back: bool) -> void:
	_info = info
	_sel = sel
	_back = back
	var flow: Dictionary = info.sale.flow
	var key := [_w.k, _w.small, back, sel.duplicate(), flow, info.warehouse.used, info.warehouse.capacity, info.building.level]
	if key != _key:
		_key = key.duplicate(true)
		_build(flow)
	_advance()


func _process(_delta: float) -> void:
	if not _info.is_empty() and _w.is_visible_in_tree() and Engine.get_process_frames() % 30 == 0:
		_advance()


func _build(flow: Dictionary) -> void:
	var k := _w.k
	NightWindow.clear_box(_w.left)
	_source = {}
	var products: Array = flow.products
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", roundi(10.0 * k))
	_w.left.add_child(top)
	if _back:
		top.add_child(NightKit.small_button(k, "Retour", "left", back_pressed.emit))
	if products.is_empty():
		_w.left.add_child(NightKit.empty(k, "stocks", "Rien à suivre", "Produis ou achète une marchandise : son parcours s’affichera ici."))
		return
	var pid := str(_sel.get("prod", ""))
	if not flow.views.has(pid):
		pid = str(products[0].id)
	var view: Dictionary = flow.views[pid]
	var lines: Array = view.lines
	var shelf: Dictionary = view.shelf
	var chosen := int(_sel.get("line", -1))
	if not lines.any(func(entry: Dictionary) -> bool: return int(entry.index) == chosen):
		chosen = int(lines[0].index) if not lines.is_empty() else -1
	if products.size() > 1:
		var entries := products.map(func(entry: Dictionary) -> Array: return [str(entry.id), str(entry.name)])
		if products.size() <= (3 if _w.small else 5):
			top.add_child(NightKit.pills(k, entries, pid, func(id: String) -> void: step_pressed.emit("product", {"id": id})))
		else:
			top.add_child(NightKit.options(k, entries, pid, func(id: String) -> void: step_pressed.emit("product", {"id": id})))
	if lines.size() > 1:
		var entries := lines.map(func(entry: Dictionary) -> Array: return [str(entry.index), str(entry.label)])
		var pick := NightKit.options(k, entries, str(chosen), func(id: String) -> void: step_pressed.emit("line_pick", {"line": int(id)}))
		pick.size_flags_horizontal = Control.SIZE_SHRINK_END
		pick.custom_minimum_size.x = 130.0 * k
		top.add_child(pick)
	var targets: Array = shelf.targets if bool(shelf.compatible) else []
	var target := str(_sel.get("target", ""))
	if targets.size() > 1:
		if not targets.any(func(entry: Dictionary) -> bool: return _key_of(entry) == target):
			target = _key_of(targets[0])
		var entries := targets.map(func(entry: Dictionary) -> Array: return [_key_of(entry), "%s : %d" % [str(entry.label).replace(" · ", ", "), int(entry.qty)]])
		var pick := NightKit.options(k, entries, target, func(id: String) -> void: step_pressed.emit("target_pick", {"target": id}))
		pick.accessibility_name = "Rayon à inspecter"
		top.add_child(pick)
	var chain := HBoxContainer.new()
	chain.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chain.alignment = BoxContainer.ALIGNMENT_CENTER
	chain.add_theme_constant_override("separation", 0)
	_w.left.add_child(chain)
	var shop := _info.has("sales_lines")
	var medal := _medal()
	var here := _node(medal, str(_info.building.name), " ", not lines.is_empty(), func() -> void: step_pressed.emit("line", {"id": pid, "line": chosen}))
	chain.add_child(here)
	_source = {"medal": medal, "words": here.find_child("Detail", true, false), "line": chosen, "product": pid, "text": "Ne se produit pas ici" if lines.is_empty() else ""}
	if shop:
		_source.text = "Vend ce produit" if bool(shelf.compatible) else "Ne vend pas ce produit"
	for entry: Dictionary in lines:
		if int(entry.index) == chosen:
			_source.text = "%s : %s" % [str(entry.label), str(entry.state_text)]
	var stock := _medal()
	chain.add_child(Link.new(k, medal, [[stock, not lines.is_empty()]]))
	stock.show_lot(_building("warehouse"), float(_info.warehouse.used) / maxf(float(_info.warehouse.capacity), 1.0), UiNight.GOLD)
	chain.add_child(_node(stock, "Stock commun", str(view.stock_text), true, func() -> void: step_pressed.emit("stock", {"id": pid})))
	var market := _medal()
	var shop_medal := _medal()
	chain.add_child(Link.new(k, stock, [[market, true], [shop_medal, bool(shelf.compatible)]]))
	var ends := NightKit.column(NightKit.px(22.0, 6.0) * k)
	ends.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ends.alignment = BoxContainer.ALIGNMENT_CENTER
	chain.add_child(ends)
	market.show_product(preload("res://empire/atlas/monnaies/ducat.png"))
	ends.add_child(_node(market, "Marché", str(view.market.text), true, func() -> void: step_pressed.emit("market", {"id": pid})))
	shop_medal.show_product(_building("supermarket"))
	ends.add_child(_node(shop_medal, "Rayons", str(shelf.text) if bool(shelf.compatible) else str(shelf.reason), bool(shelf.compatible), func() -> void: step_pressed.emit("shelf", {"id": pid, "target": str(_sel.get("target", ""))})))
	_w.left.add_child(NightKit.gap(NightKit.px(10.0, 4.0) * k))
	_w.left.add_child(NightKit.paragraph("Les unités en vente ne comptent plus dans le stock. Touche une étape pour l’ouvrir.", NightKit.px(14.0, 12.0) * k))


static func _key_of(target: Dictionary) -> String:
	return "%d:%d" % [int(target.parcel_id), int(target.line)]


func _medal() -> NightMedallion:
	return NightMedallion.make(NightKit.px(96.0, 64.0) * _w.k, NightKit.px(5.0, 3.0) * _w.k, _w.k)


static func _building(kind: String) -> Texture2D:
	var path := Visuals.picture_path(kind, 1)
	return load(path) if ResourceLoader.exists(path) else null


func _node(medal: NightMedallion, title: String, detail: String, open: bool, action: Callable) -> Control:
	var k := _w.k
	var made := PanelContainer.new()
	made.custom_minimum_size.x = NightKit.px(210.0, 160.0) * k
	made.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	made.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var button := Button.new()
	button.name = "Step"
	button.accessibility_name = "%s, %s" % [title, detail]
	button.disabled = not open
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.set_meta("step", title)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		button.add_theme_stylebox_override(state, UiNight.box(Color.TRANSPARENT if state in ["normal", "disabled"] else UiNight.TONE, 14.0 * k))
	button.add_theme_stylebox_override("focus", UiNight.focus(k, 14.0 * k))
	button.pressed.connect(action)
	made.add_child(button)
	var pad := MarginContainer.new()
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side: String in ["margin_left", "margin_right"]:
		pad.add_theme_constant_override(side, roundi(8.0 * k))
	for side: String in ["margin_top", "margin_bottom"]:
		pad.add_theme_constant_override(side, roundi(NightKit.px(10.0, 4.0) * k))
	made.add_child(pad)
	var words := NightKit.column(NightKit.px(2.0, 0.0) * k)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(words)
	words.add_child(medal)
	words.add_child(NightKit.gap(NightKit.px(8.0, 2.0) * k))
	var name_label := UiNight.label(title, NightKit.px(18.0, 15.0) * k, UiNight.TEXT if open else UiNight.SOFT, UiNight.SEMI)
	var note := NightKit.paragraph(detail, NightKit.px(14.0, 12.0) * k)
	note.name = "Detail"
	note.custom_minimum_size.y = NightKit.px(42.0, 36.0) * k   # deux lignes partout : les médaillons restent à la même hauteur
	for part: Label in [name_label, note]:
		part.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		words.add_child(part)
	if not open:
		medal.modulate = Color(1, 1, 1, 0.45)
	return made


## Le bâtiment montre l'avancement de la ligne choisie quand elle fait ce produit.
func _advance() -> void:
	if _source.is_empty():
		return
	var medal: NightMedallion = _source.medal
	var text := str(_source.text)
	for row: Dictionary in ActivityFeed.at(_info.get("activity", []), _memory, Time.get_ticks_msec() / 1000.0):
		if int(row.line) == int(_source.line) and row.get("product", "") == _source.product:
			medal.show_lot(ParcelArtCatalog.texture(_source.product), row.ratio, UiNight.MAKE if row.kind == "prod" else UiNight.SELL)
			if row.left >= 0.0:
				text = "Ligne %d, encore %s" % [int(row.line) + 1, ActivityFeed.short(row.left)]
			_source.words.text = text
			return
	medal.show_product(ParcelArtCatalog.texture(_source.product))
	_source.words.text = text
