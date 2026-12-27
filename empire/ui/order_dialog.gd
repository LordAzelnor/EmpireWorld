class_name OrderDialog
extends Control
## Modale « Démarrer » d'une production ou d'une vente : le joueur choisit le produit, la quantité (et le prix pour une vente),
## voit la durée en direct (« Durée : 30 s ») puis lance. Plafond : `max_hours` heures de jeu (sales.json, max_order_hours).
## La modale ne décide de rien : l'autorité revérifie tout (StartProduction / StartSale). Elle vit sur un instantané des
## données (`ctx`) pris à l'ouverture, donc elle reste stable pendant que le jeu tourne.
##
## ctx = {kind: "production" | "sale", title, go_text, tick_s, max_hours, speed_steps (vente),
##        items: [production : {id: recette, name, unit_mh (millièmes d'heure de jeu par unité, équipe comprise), raw (recette), have: {produit: stock}, names: {produit: nom}}
##                vente      : {id: produit, name, stock, max_qty (stock et place libre), ref_cents, max_unit, base_rate_milli, tol_ref_cents, revenue_permille}]}

signal confirmed(item_id: Variant, qty: int, unit_cents: int)
signal closed()

const MAX_QTY: int = ProductionRules.MAX_ORDER_UNITS

var _ctx: Dictionary = {}
var _sel: int = 0
var _qty_text: String = ""
var _price_text: String = ""
var _body: VBoxContainer
var _qty_edit: LineEdit
var _price_edit: LineEdit
var _dur: Label
var _detail: VBoxContainer
var _go: Button
var _max_btn: Button


# --- Calculs (statiques : partagés avec les tests) ---------------------------------------------------------------

## Vitesse d'écoulement d'une vente (millièmes d'unité par heure de jeu) au prix `unit_cents` : même formule que l'autorité.
static func sale_rate_milli(item: Dictionary, unit_cents: int, speed_steps: Array) -> int:
	var ratio: int = unit_cents * 1000 / maxi(int(item["tol_ref_cents"]), 1)
	var pm: int = 0
	for step in speed_steps:
		if ratio <= int((step as Array)[0]):
			pm = int((step as Array)[1])
			break
	return int(item["base_rate_milli"]) * pm / 1000


## Durée (millièmes d'heure de jeu) de `qty` unités ; -1 si elle est infinie (plus personne n'achète à ce prix).
static func duration_mh(kind: String, item: Dictionary, qty: int, unit_cents: int, speed_steps: Array) -> int:
	if kind == "production":
		if item.has("mult") and item.has("raw"):
			return ProductionRules.duration_milli_hours(item.raw,qty,int(item.mult))
		return int(item["unit_mh"]) * qty
	var rate: int = sale_rate_milli(item, unit_cents, speed_steps)
	if rate <= 0:
		return -1
	return (qty * 1000000 + rate - 1) / rate


## Plus grande quantité qui tient dans la durée maximale (et dans le stock / la place pour une vente).
static func max_qty(kind: String, item: Dictionary, unit_cents: int, speed_steps: Array, max_hours: int) -> int:
	var by_time: int
	if kind == "production":
		if item.has("mult") and item.has("raw"):
			by_time = ProductionRules.max_units_for_time(item.raw,int(item.mult),max_hours)
		else:
			by_time = max_hours * 1000 / maxi(int(item["unit_mh"]), 1)
		return clampi(by_time, 0, MAX_QTY)
	var rate: int = sale_rate_milli(item, unit_cents, speed_steps)
	by_time = rate * max_hours / 1000
	return clampi(mini(by_time, int(item["max_qty"])), 0, MAX_QTY)


## Énergie (millièmes) d'une production de `qty` unités.
static func energy_milli(item: Dictionary, qty: int) -> int:
	return ProductionRules.order_energy_milli(int(item.get("e_cycle_milli", 0)), int(item.get("batch", 1)), qty)


## Plus grande quantité de production que l'énergie disponible permet de lancer.
static func max_qty_energy(item: Dictionary, available_milli: int) -> int:
	var e_cycle: int = int(item.get("e_cycle_milli", 0))
	if e_cycle <= 0:
		return MAX_QTY
	var n: int = available_milli * int(item.get("batch", 1)) / e_cycle
	while n > 0 and energy_milli(item, n) > available_milli:
		n -= 1
	return clampi(n, 0, MAX_QTY)


## « 30 s », « 12 min », « 1,2 h » : durée réelle d'une durée de jeu.
static func real_text(mh: int, tick_s: float) -> String:
	return ProductionRules.real_text(ProductionRules.real_seconds(mh, tick_s)).replace(".", ",")


# --- Construction ---------------------------------------------------------------------------------------------

func _init() -> void:
	name = "OrderDialog"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP


var _revision_note := ""
var _margin := {}
var _margin_modal: ScreenModal


func _process(_delta: float) -> void:
	if _cfg_screen and not _submitted and _ctx.has("project_team") and is_instance_valid(_go):
		var revision := (get_node("/root/DataRegistry").ruleset as Ruleset).recipe_revision
		if revision != int(_ctx.get("recipe_revision", 0)) and revision != int(_ctx.get("observed_revision",-1)):
			_ctx.observed_revision = revision
			_update()


func _recipe_summary(it: Dictionary) -> String:
	var raw: Dictionary = it.raw
	var n := maxi(1, parsed_qty())
	var goods := PackedStringArray()
	for product: Dictionary in ProductionRules.inputs_for(raw, n):
		goods.append("%d %s" % [product.qty, it.names.get(product.product,product.product)])
	var duration := duration_mh("production", it, n, 0, _steps())
	return "%d u./lot · %s · %s · %s énergie" % [ProductionRules.batch_units(raw),
		", ".join(goods) if not goods.is_empty() else "Aucun intrant",
		real_text(duration,float(_ctx.tick_s)), str(energy_milli(it,n)/1000.0).replace(".",",")]


func _show_margin() -> void:
	if is_instance_valid(_margin_modal):
		return
	_margin_modal = ScreenModal.new()
	add_child(_margin_modal)
	_margin_modal.setup("Marge matière", "", "Cours actuels · hors frais et salaires", UiIcon.atlas_texture(UiIcon.Kind.COINS))
	_margin_modal.set_tabs([], "")
	_margin_modal.hide_wallet()
	_margin_modal.hide_status()
	_margin_modal.closed.connect(_hide_margin)
	_margin_modal.add_footer_button("Retour à la préparation","primary",_hide_margin)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UiTheme.touch_scroll(scroll)
	_margin_modal.body.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(list)
	var lines := PackedStringArray()
	for row: Dictionary in _margin.get("detail", []):
		lines.append("%s %d %s × %s = %s" % ["+" if row.output else "−",row.qty,_item().names.get(row.product,row.product),Money.amount(row.rate),Money.format_short(row.amount)])
	lines.append("Marge matière estimée · " + Money.format_short(_margin.margin) if not _margin.is_empty() else "Estimation indisponible")
	lines.append("Les matières déjà en stock sont valorisées au même cours. Frais et salaires exclus.")
	for text in lines:
		var line := ScreenModal.text(text, 18, ScreenModal.TEXT)
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(line)
	_screen_modal.hide()


func _hide_margin() -> void:
	_margin_modal.queue_free()
	_margin_modal = null
	_screen_modal.show()


var _revision_changed := false
var _submitted := false
var _crew: Array = []
var _expected_team: Array = []
var _only_free := true
var _family := ""
var _crew_box: VBoxContainer
var _crew_modal: ScreenModal
var _crew_before: Array = []
var _crew_open: Button
var _crew_accept: Button
var _draft_error := ""
var _reply_error := ""
var _request_key := ""
var _request_id := ""

func open(ctx: Dictionary) -> void:
	_submitted = false
	_ctx = ctx
	_crew.clear()
	_expected_team = _assigned_ids()
	for card: Dictionary in ctx.get("roster", []):
		var e: Dictionary = card.person
		if _on_line(e) and not bool(e.suspended) and not EmployeeRules.is_training(e):
			_crew.append(int(e.id))
	_cfg_screen = str(ctx.get("kind", "")) == "production" and ctx.has("screen")
	var items: Array = ctx["items"]
	_sel = 0
	_build_frame()
	_select(clampi(int(ctx.get("select", 0)), 0, items.size() - 1) if not items.is_empty() else -1)


func _assigned_ids() -> Array:
	var ids := []
	for card: Dictionary in _ctx.get("roster", []):
		if _on_line(card.person):
			ids.append(int(card.id))
	return ids


func _on_line(e: Dictionary) -> bool:
	return int(e.assigned) == int(_ctx.bid) and int(e.get("line", 0)) == int(_ctx.line)


func _kind() -> String:
	return str(_ctx["kind"])


func _item() -> Dictionary:
	var items: Array = _ctx["items"]
	return items[_sel] if _sel >= 0 and _sel < items.size() else {}


func _steps() -> Array:
	return _ctx.get("speed_steps", [])


func _lbl(text: String, d: int, c: int, color: Color = UiTheme.A_TEXT, bold: bool = false) -> Label:
	var l: Label = UiTheme.a_label(text, UiTheme.fs(d, c), color, bold)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _btn(text: String, role: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, UiTheme.tap())
	UiTheme.atlas_button(b, role, UiTheme.tap(), UiTheme.fs(22, 12))
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.pressed.connect(cb)
	return b


func _edit(text: String, numeric_kind: int) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.custom_minimum_size = Vector2(0, UiTheme.tap())
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.virtual_keyboard_type = numeric_kind as LineEdit.VirtualKeyboardType
	e.select_all_on_focus = false
	e.add_theme_font_size_override("font_size", UiTheme.fs(24, 13))
	e.add_theme_color_override("font_color", UiTheme.A_TEXT)
	e.add_theme_color_override("caret_color", UiTheme.A_ACTION)
	e.add_theme_stylebox_override("normal", UiTheme.a_box(UiTheme.A_PANEL, UiTheme.A_BORDER, 0, 4, 10))
	var f: StyleBoxFlat = UiTheme.a_box(UiTheme.A_PANEL, UiTheme.A_FOCUS, 0, 4, 10)
	f.set_border_width_all(2)
	e.add_theme_stylebox_override("focus", f)
	return e


func _build_frame() -> void:
	if _cfg_screen:
		_build_screen_frame()
		return
	for c in get_children():
		c.queue_free()
	var dim := ModalBackdrop.new()
	dim.dismissed.connect(close_dialog)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var comp: bool = UiTheme.compact_mode()
	var m := MarginContainer.new()
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var side: int = UiTheme.sp(90) if comp else 560
	m.add_theme_constant_override("margin_left", side)
	m.add_theme_constant_override("margin_right", side)
	m.add_theme_constant_override("margin_top", UiTheme.sp(14) if comp else 120)
	m.add_theme_constant_override("margin_bottom", UiTheme.sp(14) if comp else 120)
	add_child(m)
	var panel := PanelContainer.new()
	dim.panel = panel
	panel.add_theme_stylebox_override("panel", UiTheme.a_box(UiTheme.A_PANEL, UiTheme.A_BORDER, 0, 4, UiTheme.sp(12) if comp else 22))
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	m.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", UiTheme.sp(6) if comp else 12)
	panel.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var title: Label = UiTheme.a_label(str(_ctx["title"]).to_upper(), UiTheme.fs(20, 12), UiTheme.A_ACTION, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close := Button.new()
	close.text = "Fermer"
	close.custom_minimum_size = Vector2(UiTheme.tap() * 2.0, UiTheme.tap())
	UiTheme.atlas_button(close, "secondary", UiTheme.tap(), UiTheme.fs(22, 12))
	close.alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.set_meta("tut", "modal_close")
	close.pressed.connect(close_dialog)
	head.add_child(close)
	var scroll := ScrollContainer.new()
	UiTheme.touch_scroll(scroll)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, UiTheme.sp(210) if comp else 380)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", UiTheme.sp(6) if comp else 12)
	scroll.add_child(_body)


func close_dialog() -> void:
	if is_instance_valid(_margin_modal):
		_hide_margin()
		return
	if is_instance_valid(_crew_modal):
		_close_crew(false)
		return
	closed.emit()
	queue_free()


## Choisit un produit : les saisies sont réinitialisées (quantité maximale proposée pour 100 au plus, prix au cours).
func _select(i: int) -> void:
	_sel = i
	var it: Dictionary = _item()
	if it.is_empty():
		_render_empty()
		return
	_price_text = ProductSheet.cents_text(int(it["ref_cents"])) if _kind() == "sale" else ""
	var unit: int = ProductSheet.parse_cents(_price_text) if _kind() == "sale" else 0
	var cap: int = max_qty(_kind(), it, unit, _steps(), int(_ctx["max_hours"]))
	_qty_text = str(maxi(mini(100, cap), 1) if cap > 0 else 1)
	_render()


func _render_empty() -> void:
	while _body.get_child_count() > 0:
		_body.get_child(_body.get_child_count() - 1).queue_free()
	_body.add_child(_lbl(str(_ctx.get("empty_text", "Rien à lancer.")), 22, 12, UiTheme.A_WARN))


func _product_id(item: Dictionary) -> String:
	if _kind() == "sale":
		return str(item.id)
	var outs: Array = item.raw.outputs
	return str(outs[0].product) if not outs.is_empty() else ""


func _render() -> void:
	if _cfg_screen:
		_render_screen()
		return
	while _body.get_child_count() > 0:
		var c: Node = _body.get_child(_body.get_child_count() - 1)
		_body.remove_child(c)
		c.queue_free()
	var it: Dictionary = _item()
	var items: Array = _ctx["items"]
	var comp: bool = UiTheme.compact_mode()
	var sep: int = UiTheme.sp(6) if comp else 10
	# produits
	if items.size() > 1:
		var chips := HFlowContainer.new()
		chips.add_theme_constant_override("h_separation", sep)
		chips.add_theme_constant_override("v_separation", sep)
		_body.add_child(chips)
		for k in items.size():
			var idx: int = k
			var label: String = str((items[k] as Dictionary)["name"])
			if _kind() == "sale":
				label += " · %d" % int((items[k] as Dictionary)["stock"])
			var button := _btn(label, "primary" if idx == _sel else "secondary", func() -> void: _select(idx))
			chips.add_child(ProductPortrait.on_button(button, _product_id(items[k]), UiTheme.fs(36, 22)))
	else:
		_body.add_child(ProductPortrait.caption(_product_id(it), _lbl(str(it["name"]), 28, 15, UiTheme.A_TEXT, true), UiTheme.fs(40, 24)))
	# saisies
	var fields := HBoxContainer.new()
	fields.add_theme_constant_override("separation", UiTheme.sp(8) if comp else 14)
	_body.add_child(fields)
	var qv := VBoxContainer.new()
	qv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fields.add_child(qv)
	qv.add_child(_lbl("Quantité", 20, 11, UiTheme.A_SOFT))
	_qty_edit = _edit(_qty_text, LineEdit.KEYBOARD_TYPE_NUMBER)
	_qty_edit.set_meta("tut", "order_qty")
	_qty_edit.placeholder_text = "ex. 100"
	_qty_edit.text_changed.connect(func(t: String) -> void:
		_qty_text = t
		_update())
	qv.add_child(_qty_edit)
	if _kind() == "sale":
		var pv := VBoxContainer.new()
		pv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fields.add_child(pv)
		pv.add_child(_lbl("Prix unitaire (ducats)", 20, 11, UiTheme.A_SOFT))
		_price_edit = _edit(_price_text, LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL)
		_price_edit.text_changed.connect(func(t: String) -> void:
			_price_text = t
			_update())
		pv.add_child(_price_edit)
	else:
		_price_edit = null
	var quick := HFlowContainer.new()
	quick.add_theme_constant_override("h_separation", sep)
	quick.add_theme_constant_override("v_separation", sep)
	_body.add_child(quick)
	for n in [10, 50, 100]:
		var nn: int = n
		quick.add_child(_btn(str(nn), "secondary", func() -> void:
			_qty_text = str(nn)
			_qty_edit.text = _qty_text
			_update()))
	_max_btn = _btn("Max", "secondary", func() -> void:
		_qty_text = str(maxi(_cap(), 1))
		_qty_edit.text = _qty_text
		_update())
	quick.add_child(_max_btn)
	if _kind() == "sale":
		quick.add_child(_btn("Au cours", "secondary", func() -> void:
			_price_text = ProductSheet.cents_text(int(_item()["ref_cents"]))
			_price_edit.text = _price_text
			_update()))
	# durée et contreparties
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiTheme.a_box(UiTheme.A_BG, UiTheme.A_ACTION, 0, 4, UiTheme.sp(8) if comp else 14))
	_body.add_child(card)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", UiTheme.sp(3) if comp else 6)
	card.add_child(cv)
	_dur = UiTheme.a_label("", UiTheme.fs(30, 16), UiTheme.A_TEXT, true)
	cv.add_child(_dur)
	_detail = VBoxContainer.new()
	_detail.add_theme_constant_override("separation", UiTheme.sp(2) if comp else 4)
	cv.add_child(_detail)
	_go = _btn(str(_ctx["go_text"]), "primary", _submit)
	_go.set_meta("tut", "add_line")
	_body.add_child(_go)
	_update()


# --- Configuration d'une production en fenêtre (téléphone en paysage) ----------------------------------------------

const TYPE_TEXT := {"raw": "Matière première", "intermediate": "Produit intermédiaire", "finished": "Produit fini"}

var _screen_modal: ScreenModal
var _cfg_screen := false
var _dur_prefix := "Durée : "
var _cap_lbl: Label
var _energy_val: Label
var _energy_sub: Label
var _dur_sub: Label
var _value_val: Label
var _stock_sub: Label
var _quick: Array[Button] = []


func _build_screen_frame() -> void:
	for c in get_children():
		c.queue_free()
	var sc: Dictionary = _ctx["screen"]
	_screen_modal = ScreenModal.new()
	add_child(_screen_modal)
	_screen_modal.setup(str(sc["title"]), str(sc["level"]), str(sc["subtitle"]), sc["icon"])
	_screen_modal.set_wallet(str(sc["cash"]), str(sc["tokens"]))
	_screen_modal.set_tabs(sc["tabs"], "prod")
	_screen_modal.closed.connect(close_dialog)
	_screen_modal.tab_picked.connect(func(id: String) -> void:
		var back: Variant = _ctx.get("on_tab")
		close_dialog()
		if back is Callable and (back as Callable).is_valid():
			(back as Callable).call(id))
	_screen_modal.hide_status()
	_screen_modal.add_footer_button("Retour aux lignes", "secondary", close_dialog)
	_body = _screen_modal.body
	_dur_prefix = ""
	_go = _screen_modal.add_footer_button(str(_ctx["go_text"]), "primary", _submit)
	_go.set_meta("tut", "add_line")


## Pastille ronde « i » de la barre d'information.
func _info_badge() -> Control:
	var c := PanelContainer.new()
	var st := ScreenModal.box(Color(0, 0, 0, 0), ScreenModal.GOLD, 11.0)
	st.set_border_width_all(maxi(1, UiTheme.sp(1.5)))
	c.add_theme_stylebox_override("panel", st)
	c.custom_minimum_size = Vector2.ONE * ScreenModal.r(20)
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := ScreenModal.text("i", 12, ScreenModal.GOLD, "semi")
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	c.add_child(l)
	return c


## Pastille de choix rapide (×10, ×50, Max, produits) : contour discret, dorée quand elle est active.
func _quick_style(b: Button, on: bool) -> void:
	var face := ScreenModal.box(ScreenModal.RAISED if on else ScreenModal.BODY, ScreenModal.GOLD if on else ScreenModal.LINE, 8.0, 12.0, 0.0)
	for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		b.add_theme_stylebox_override(state, face)
	var ink := ScreenModal.GOLD if on else ScreenModal.SOFT
	b.add_theme_color_override("font_color", ink)
	b.add_theme_color_override("font_hover_color", ScreenModal.GOLD)
	b.add_theme_color_override("font_pressed_color", ScreenModal.GOLD)
	b.add_theme_color_override("font_focus_color", ink)
	b.add_theme_color_override("font_disabled_color", Color(ScreenModal.SOFT, 0.5))


func _quick_button(text: String, cb: Callable, width_px: float = 52.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(ScreenModal.rc(width_px), ScreenModal.rc(34))
	b.add_theme_font_override("font", ScreenModal.POPPINS_MEDIUM)
	b.add_theme_font_size_override("font_size", ScreenModal.fs(15))
	_quick_style(b, false)
	b.pressed.connect(cb)
	return b


## Bouton « − » ou « + » du sélecteur de quantité : sans cadre propre, dans le cadre commun du sélecteur.
func _step_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.custom_minimum_size = Vector2(ScreenModal.rc(44), ScreenModal.rc(46))
	b.add_theme_font_override("font", ScreenModal.POPPINS_MEDIUM)
	b.add_theme_font_size_override("font_size", ScreenModal.fs(22))
	for c: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, ScreenModal.TEXT)
	var none := StyleBoxEmpty.new()
	for state: String in ["normal", "hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(state, none)
	b.pressed.connect(cb)
	return b


func _set_qty(n: int) -> void:
	_qty_text = str(n)
	_qty_edit.text = _qty_text
	_update()


## Carte de statistique (Durée, Énergie, Valeur estimée) : icône dorée + titre, valeur, détail. Retourne [carte, valeur, détail, ligne de valeur].
func _stat_card(title: String, icon_kind: int) -> Array:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_stretch_ratio = 1.0
	card.custom_minimum_size.x = UiTheme.sp(40)
	var compact: bool = UiTheme.phone_layout() and not _item().raw.inputs.is_empty()
	card.add_theme_stylebox_override("panel", ScreenModal.box(ScreenModal.CARD, ScreenModal.LINE, 10.0, 14.0, 6.0 if compact else 12.0))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", ScreenModal.r(4 if compact else 7))
	card.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", ScreenModal.r(8))
	v.add_child(head)
	var ic := UiIcon.make(icon_kind, ScreenModal.r(18))
	ic.modulate = ScreenModal.GOLD
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(ic)
	head.add_child(ScreenModal.text(title, 15, ScreenModal.SOFT))
	var vrow := HBoxContainer.new()
	vrow.add_theme_constant_override("separation", ScreenModal.r(8))
	v.add_child(vrow)
	var value := ScreenModal.text("—", 24, ScreenModal.TEXT, "semi")
	vrow.add_child(value)
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(gap)
	var sub := ScreenModal.text("", 14, ScreenModal.SOFT, "medium")
	v.add_child(sub)
	return [card, value, sub, vrow]


func _render_screen() -> void:
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
	_quick.clear()
	var it: Dictionary = _item()
	var items: Array = _ctx["items"]
	var sc: Dictionary = _ctx["screen"]
	var pid := _product_id(it)
	_screen_modal.set_body_padding(21, 13, 21, 20)
	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", ScreenModal.r(20))
	_body.add_child(cols)
	# colonne gauche : présentation du produit
	var left := PanelContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 357.0
	left.custom_minimum_size.x = UiTheme.sp(80)
	left.add_theme_stylebox_override("panel", ScreenModal.box(ScreenModal.CARD, ScreenModal.LINE, 10.0, 13.0, 12.0))
	cols.add_child(left)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", ScreenModal.r(8))
	left.add_child(lv)
	var top := HBoxContainer.new()
	lv.add_child(top)
	var chip := PanelContainer.new()
	chip.add_theme_stylebox_override("panel", ScreenModal.box(ScreenModal.BAR, ScreenModal.GOLD_EDGE, 8.0, 12.0, 6.0))
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.add_child(ScreenModal.text(str(sc.get("line_text", "")), 14, ScreenModal.GOLD))
	top.add_child(chip)
	var fam := ScreenModal.text(str(sc.get("family", "")), 15, ScreenModal.SOFT)
	fam.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fam.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	fam.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(fam)
	if items.size() > 1:
		var chips := HFlowContainer.new()
		chips.add_theme_constant_override("h_separation", ScreenModal.r(5))
		chips.add_theme_constant_override("v_separation", ScreenModal.r(5))
		lv.add_child(chips)
		for k in items.size():
			var idx: int = k
			var b := _quick_button(str((items[k] as Dictionary)["name"]), func() -> void: _select(idx), 0.0)
			_quick_style(b, idx == _sel)
			chips.add_child(b)
	var art_frame := PanelContainer.new()
	art_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art_frame.clip_contents = true
	art_frame.custom_minimum_size.y = UiTheme.sp(50)
	art_frame.add_theme_stylebox_override("panel", ScreenModal.box(ScreenModal.BODY, ScreenModal.LINE, 8.0))
	lv.add_child(art_frame)
	var art := TextureRect.new()
	art.name = "RecipePortrait"
	art.texture = ParcelArtCatalog.texture(pid)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED if UiTheme.narrow_layout() else TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art_frame.add_child(art)
	var pdata: Dictionary = (get_node("/root/DataRegistry").ruleset as Ruleset).product(pid)   # accès par le chemin : les outils lancés en --script compilent ce fichier avant les autoloads
	var name_l := ScreenModal.text(str(it["name"]), 34, ScreenModal.TEXT, "serif")
	lv.add_child(name_l)
	lv.add_child(ScreenModal.text(str(TYPE_TEXT.get(str(pdata.get("type", "")), "")), 15, ScreenModal.SOFT, "medium"))
	# colonne droite : configuration (défile si la fenêtre est trop basse, sinon réparties sur toute la hauteur)
	var right := ScrollContainer.new()
	UiTheme.touch_scroll(right)
	right.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 728.0
	cols.add_child(right)
	var rv := VBoxContainer.new()
	rv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_theme_constant_override("separation", 0)
	right.add_child(rv)
	var qcard := PanelContainer.new()
	qcard.add_theme_stylebox_override("panel", ScreenModal.box(ScreenModal.CARD, ScreenModal.LINE, 10.0, 16.0, 12.0))
	rv.add_child(qcard)
	var qrow := HBoxContainer.new()
	qrow.add_theme_constant_override("separation", ScreenModal.r(6))
	qcard.add_child(qrow)
	var qhead := VBoxContainer.new()
	qhead.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	qhead.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	qhead.custom_minimum_size.x = UiTheme.sp(70)
	qhead.add_theme_constant_override("separation", 0)
	qrow.add_child(qhead)
	qhead.add_child(ScreenModal.text("Quantité à fabriquer", 20, ScreenModal.TEXT, "semi"))
	_cap_lbl = ScreenModal.text("", 14, ScreenModal.SOFT, "medium")
	qhead.add_child(_cap_lbl)
	var stepper := PanelContainer.new()
	stepper.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stepper.add_theme_stylebox_override("panel", ScreenModal.box(ScreenModal.BODY, ScreenModal.LINE, 10.0, 0.0, 0.0))
	qrow.add_child(stepper)
	var sh := HBoxContainer.new()
	sh.add_theme_constant_override("separation", 0)
	stepper.add_child(sh)
	sh.add_child(_step_button("−", func() -> void: _set_qty(maxi(maxi(parsed_qty(), 1) - 1, 1))))
	_qty_edit = LineEdit.new()
	_qty_edit.text = _qty_text
	_qty_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_qty_edit.custom_minimum_size = Vector2(ScreenModal.r(64), ScreenModal.rc(46))
	_qty_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	_qty_edit.select_all_on_focus = false
	_qty_edit.add_theme_font_override("font", ScreenModal.POPPINS_SEMI)
	_qty_edit.add_theme_font_size_override("font_size", ScreenModal.fs(22))
	_qty_edit.add_theme_color_override("font_color", ScreenModal.GOLD)
	_qty_edit.add_theme_color_override("caret_color", ScreenModal.GOLD)
	var flat := StyleBoxFlat.new()
	flat.bg_color = Color(0, 0, 0, 0)
	for state: String in ["normal", "focus", "read_only"]:
		_qty_edit.add_theme_stylebox_override(state, flat)
	_qty_edit.set_meta("tut", "order_qty")
	_qty_edit.placeholder_text = "ex. 100"
	_qty_edit.text_changed.connect(func(t: String) -> void:
		_qty_text = t
		_update())
	sh.add_child(_qty_edit)
	sh.add_child(_step_button("+", func() -> void: _set_qty(mini(maxi(parsed_qty(), 0) + 1, MAX_QTY))))
	for n in [10, 50, 100]:
		var nn: int = n
		var qb := _quick_button("×%d" % nn, func() -> void: _set_qty(nn), 52.0 if nn < 100 else 56.0)
		qb.set_meta("qty", nn)
		_quick.append(qb)
		qrow.add_child(qb)
	_max_btn = _quick_button("Max", func() -> void: _set_qty(maxi(_cap(), 1)), 56.0)
	qrow.add_child(_max_btn)
	for q in qrow.get_children():
		if q is Button:
			(q as Control).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# durée, énergie, valeur : réparties entre la carte de quantité et la barre d'information
	var space1 := Control.new()
	space1.size_flags_vertical = Control.SIZE_EXPAND_FILL
	space1.custom_minimum_size.y = ScreenModal.r(8)
	rv.add_child(space1)
	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", ScreenModal.r(12))
	stats.custom_minimum_size.y = ScreenModal.r(90 if UiTheme.phone_layout() and not it.raw.inputs.is_empty() else 110)
	rv.add_child(stats)
	var dc := _stat_card("Durée", UiIcon.Kind.CLOCK)
	_dur = dc[1]
	_dur_sub = dc[2]
	_dur_sub.add_theme_color_override("font_color", ScreenModal.GOLD)
	stats.add_child(dc[0])
	var ec := _stat_card("Énergie", UiIcon.Kind.BOLT)
	_energy_val = ec[1]
	_energy_sub = ec[2]
	var bolt := UiIcon.make(UiIcon.Kind.BOLT, ScreenModal.r(20))
	bolt.modulate = ScreenModal.ORANGE
	bolt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	(ec[3] as Control).add_child(bolt)
	stats.add_child(ec[0])
	var vc := _stat_card("Valeur de sortie ›", UiIcon.Kind.COINS)
	_value_val = vc[1]
	_stock_sub = vc[2]
	stats.add_child(vc[0])
	var hit := Button.new()
	hit.name = "MaterialMargin"
	hit.flat = true
	hit.tooltip_text = "Marge matière au cours actuel · frais et salaires exclus"
	hit.accessibility_name = hit.tooltip_text
	vc[0].add_child(hit)
	hit.pressed.connect(_show_margin)
	_stock_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var space2 := Control.new()
	space2.size_flags_vertical = Control.SIZE_EXPAND_FILL
	space2.custom_minimum_size.y = ScreenModal.r(8)
	rv.add_child(space2)
	if _ctx.has("roster"):
		_crew_open = _quick_button("", _open_crew)
		_crew_open.name = "ChooseLineTeam"
		_crew_open.custom_minimum_size.y = maxf(UiTheme.tap(), _crew_open.custom_minimum_size.y)
		rv.add_child(_crew_open)
		_build_crew()
	_detail = VBoxContainer.new()
	_detail.add_theme_constant_override("separation", ScreenModal.r(4))
	rv.add_child(_detail)
	if bool(sc.get("favored", false)) and str(sc.get("bonus", "")) != "":
		var info := PanelContainer.new()
		info.add_theme_stylebox_override("panel", ScreenModal.box(ScreenModal.BAR, ScreenModal.LINE, 8.0, 14.0, 7.0))
		rv.add_child(info)
		var irow := HBoxContainer.new()
		irow.add_theme_constant_override("separation", ScreenModal.r(12))
		info.add_child(irow)
		irow.add_child(_info_badge())
		var itxt := ScreenModal.text("Terrain favorable (%s) : %s" % [str(sc.get("biome", "")), str(sc["bonus"])], 15, ScreenModal.SOFT, "medium")
		itxt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		itxt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		irow.add_child(itxt)
	_update()


func _open_crew() -> void:
	if is_instance_valid(_crew_modal) or _submitted:
		return
	_crew_before = _crew.duplicate()
	_crew_modal = ScreenModal.new()
	add_child(_crew_modal)
	var sc: Dictionary = _ctx.screen
	_crew_modal.setup("Affectation", "", "%s · Ligne %d" % [sc.title, int(_ctx.line) + 1], UiIcon.atlas_texture(UiIcon.Kind.PERSON))
	_crew_modal.set_tabs([], "")
	_crew_modal.closed.connect(_close_crew.bind(false))
	_crew_modal.set_wallet(str(sc.cash), str(sc.tokens))
	_crew_accept = _crew_modal.add_footer_button("Valider l’équipe", "primary", _close_crew.bind(true))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UiTheme.touch_scroll(scroll)
	_crew_modal.body.add_child(scroll)
	_crew_box = VBoxContainer.new()
	_crew_box.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(_crew_box)
	_screen_modal.hide()
	_build_crew()


func _close_crew(accept: bool) -> void:
	if not accept:
		_crew = _crew_before.duplicate()
	_crew_modal.queue_free()
	_crew_modal = null
	_crew_box = null
	_screen_modal.show()
	_build_crew()
	_update()
	_crew_open.grab_focus.call_deferred()


func _build_crew() -> void:
	if is_instance_valid(_crew_open):
		_crew_open.text = "Affecter des employés · %d / %d  ›" % [_crew.size(), int(_ctx.slots)]
	if not is_instance_valid(_crew_box):
		return
	for child in _crew_box.get_children():
		_crew_box.remove_child(child)
		child.queue_free()
	var occupied := 0
	for card: Dictionary in _ctx.roster:
		var e: Dictionary = card.person
		if int(e.assigned) == int(_ctx.bid) and not _on_line(e):
			occupied += 1
	var free := int(_ctx.slots) - occupied - _crew.size()
	_crew_modal.set_status("Capacité du bâtiment · %d poste%s" % [int(_ctx.slots), "s" if int(_ctx.slots) > 1 else ""])
	_crew_box.add_child(ScreenModal.text("Équipe de la ligne %d · %d employé%s" % [int(_ctx.line) + 1, _crew.size(), "s" if _crew.size() > 1 else ""], 18, ScreenModal.GOLD, "semi"))
	_crew_box.add_child(ScreenModal.text("%d / %d postes utilisés · %d disponibles" % [occupied + _crew.size(), int(_ctx.slots), free], 14, ScreenModal.SOFT))
	var filters := HFlowContainer.new()
	_crew_box.add_child(filters)
	var toggle := CheckButton.new()
	toggle.text = "Disponibles uniquement"
	toggle.button_pressed = _only_free
	toggle.add_theme_font_size_override("font_size", ScreenModal.fs(14))
	toggle.toggled.connect(func(on: bool) -> void:
		_only_free = on
		_build_crew())
	toggle.custom_minimum_size.y = UiTheme.tap()
	filters.add_child(toggle)
	var families := OptionButton.new()
	families.add_theme_font_size_override("font_size", ScreenModal.fs(14))
	families.add_item("Toutes les spécialités")
	var rs: Ruleset = get_node("/root/DataRegistry").ruleset
	for f: String in EmployeeRules.FAMILIES:
		families.add_item(rs.family_name(f))
		if f == _family:
			families.select(families.item_count - 1)
	families.item_selected.connect(func(i: int) -> void:
		_family = "" if i == 0 else str(EmployeeRules.FAMILIES[i - 1])
		_build_crew())
	families.custom_minimum_size.y = UiTheme.tap()
	UiTheme.dress_options(families, ScreenModal.fs(14))
	filters.add_child(families)
	for card: Dictionary in _ctx.roster:
		var e: Dictionary = card.person
		var selected := _crew.has(int(e.id))
		var unavailable := EmployeeRules.is_manager(e) or EmployeeRules.is_training(e) or bool(e.suspended) or (int(e.assigned) != 0 and not _on_line(e))
		if not selected and ((_only_free and unavailable) or (_family != "" and _family != e.spec)):
			continue
		var row := HBoxContainer.new()
		_crew_box.add_child(row)
		var portrait := EmployeePortrait.make(card, maxf(UiTheme.tap(), ScreenModal.r(36)))
		portrait.name = "Portrait%d" % int(e.id)
		row.add_child(portrait)
		var details := VBoxContainer.new()
		details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(details)
		var heading := ScreenModal.text("%s · %s" % [e.name, card.spec_name], 15, ScreenModal.TEXT, "semi")
		heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		details.add_child(EmployeePortrait.link(heading, card))
		var notes := PackedStringArray()
		for effect: Dictionary in EmployeeRules.effects(e, card.context_family):
			notes.append("%s %s%d %% · %s" % [EmployeeRules.EFFECT_LABELS[effect.target], "+" if effect.target == "cadence" else "−", int(effect.pct), "actif" if effect.active else "inactif"])
		var detail := ScreenModal.text(str(card.assignment) if unavailable else "   ".join(notes), 13, ScreenModal.SOFT)
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		details.add_child(detail)
		var action := _quick_button("Retirer" if selected else ("Occupé" if unavailable else "Ajouter"), func() -> void:
			if selected:
				_crew.erase(int(e.id))
			else:
				_crew.append(int(e.id))
			_reply_error = ""
			_build_crew()
			_update())
		action.name = "Select%d" % int(e.id)
		action.disabled = _submitted or (not selected and (free <= 0 or unavailable))
		action.custom_minimum_size.y = maxf(UiTheme.tap(), action.custom_minimum_size.y)
		action.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(action)


func _refresh_quote(it: Dictionary) -> void:
	if not _ctx.has("project_team") or it.is_empty():
		return
	var quote: Dictionary = _ctx.project_team.call(_crew, int(_ctx.line), int(it.id))
	_draft_error = str(quote.get("error", ""))
	if _draft_error.is_empty():
		if quote.has("raw"):
			var previous := ""
			if int(_ctx.get("recipe_revision",0)) != int(quote.recipe_revision):
				previous = _recipe_summary(it)
				_request_key = ""
				_revision_changed = true
				_reply_error = ""
			_ctx.recipe_revision = quote.recipe_revision
			_ctx.launch_team = quote.launch_team
			it.raw = quote.raw
			it.batch = ProductionRules.batch_units(quote.raw)
			it.mult = quote.mult
			it.names = quote.names
			it.prices = quote.get("prices", {})
			if not previous.is_empty():
				it.unit_mh = quote.unit_mh
				it.e_cycle_milli = quote.e_cycle_milli
				_revision_note = "Avant · %s\nMaintenant · %s" % [previous,_recipe_summary(it)]
		it.unit_mh = quote.unit_mh
		it.e_cycle_milli = quote.e_cycle_milli
		it.have = quote.have
		_ctx.energy_milli = quote.energy


func _update_screen(it: Dictionary, r: Dictionary) -> void:
	var n := parsed_qty()
	var cap := _cap()
	_cap_lbl.text = "Max. du lot : %d unité%s" % [cap, "s" if cap > 1 else ""]
	var sc: Dictionary = _ctx["screen"]
	var cad := str(sc.get("cadence", ""))
	_dur_sub.text = "Cadence %s incluse" % cad if cad != "" and bool(r["ok"]) else ""
	var avail := int(_ctx.get("energy_milli", 0))
	var cap_e := int(_ctx.get("energy_cap_milli", 0))
	_energy_val.text = str((energy_milli(it, n) + 999) / 1000) if n > 0 else "—"
	_energy_sub.text = "Disponible : %d/%d" % [avail / 1000, cap_e / 1000] if cap_e > 0 else "Disponible : %d" % (avail / 1000)
	_energy_val.add_theme_color_override("font_color", ScreenModal.TEXT if n <= 0 or energy_milli(it, n) <= avail else UiTheme.A_WARN)
	_margin = ProductionRules.material_margin(it.raw, n, it.get("prices",{}))
	_value_val.text = Money.format_short(_margin.value) if not _margin.is_empty() else "—"
	_stock_sub.text = "Marge · %s" % Money.format_short(_margin.margin) if not _margin.is_empty() else "Estimation indisponible"
	for qb in _quick:
		_quick_style(qb, n == int(qb.get_meta("qty")))


# --- Saisie ------------------------------------------------------------------------------------------------------

func _unit() -> int:
	return ProductSheet.parse_cents(_price_text) if _kind() == "sale" else 0


## Plus grande quantité possible avec le prix saisi.
func _cap() -> int:
	var it: Dictionary = _item()
	if it.is_empty():
		return 0
	var n: int = _cap_time()
	if _ctx.has("roster"):
		if not _draft_error.is_empty():
			return 0
		for i: Dictionary in it.raw.inputs:
			n = mini(n, int(it.have.get(i.product, 0)) * int(it.batch) / maxi(1, int(i.qty)))
	if _kind() == "production":
		n = mini(n, max_qty_energy(it, int(_ctx.get("energy_milli", 0))))
	return n


## Plus grande quantité qui tient dans la durée maximale.
func _cap_time() -> int:
	var it: Dictionary = _item()
	return max_qty(_kind(), it, _unit(), _steps(), int(_ctx["max_hours"])) if not it.is_empty() else 0


## Quantité saisie (entier de 1 à MAX_QTY), sinon -1.
func parsed_qty() -> int:
	var t: String = _qty_text.strip_edges()
	if not t.is_valid_int():
		return -1
	var n: int = int(t)
	return n if n >= 1 and n <= MAX_QTY else -1


## Résultat de la validation : {ok, qty, unit, mh, msg}. Rien n'est lancé tant que `ok` est faux.
func validate() -> Dictionary:
	var it: Dictionary = _item()
	if it.is_empty():
		return {"ok": false, "msg": ""}
	_refresh_quote(it)
	if not _draft_error.is_empty():
		return {"ok": false, "msg": _draft_error}
	var n: int = parsed_qty()
	if n < 0:
		return {"ok": false, "msg": "Quantité : un nombre entier, de 1 à %d." % MAX_QTY}
	var unit: int = 0
	if _kind() == "sale":
		unit = _unit()
		if unit < 1:
			return {"ok": false, "msg": "Prix : des ducats, 2 décimales au plus."}
		if unit > int(it["max_unit"]):
			return {"ok": false, "msg": "Prix : %s au maximum." % Money.format_short(int(it["max_unit"]))}
		if n > int(it["max_qty"]):
			return {"ok": false, "msg": "Maximum : %d." % int(it["max_qty"])}
	var mh: int = duration_mh(_kind(), it, n, unit, _steps())
	if mh < 0:
		return {"ok": false, "msg": "À ce prix, personne n'achète.", "mh": mh}
	if n > _cap_time():
		return {"ok": false, "msg": "Trop long (max %s) : %d au maximum." % [real_text(int(_ctx["max_hours"]) * 1000, float(_ctx["tick_s"])), _cap_time()], "mh": mh}
	if _kind() == "production" and energy_milli(it, n) > int(_ctx.get("energy_milli", 0)):
		var emax: int = max_qty_energy(it, int(_ctx.get("energy_milli", 0)))
		return {"ok": false, "msg": "Énergie insuffisante : %d au maximum." % emax if emax > 0 else "Énergie insuffisante.", "mh": mh}
	if _ctx.has("roster") and n > _cap():
		return {"ok": false, "msg": "Matières premières insuffisantes · maximum %d." % _cap(), "mh": mh}
	return {"ok": true, "qty": n, "unit": unit, "mh": mh, "msg": ""}


func _update() -> void:
	if _dur == null or not is_instance_valid(_dur):
		return
	var it: Dictionary = _item()
	var r: Dictionary = validate()
	var tick_s: float = float(_ctx["tick_s"])
	for c in _detail.get_children():
		_detail.remove_child(c)
		c.queue_free()
	if bool(r["ok"]):
		_dur.text = "%s%s" % [_dur_prefix, real_text(int(r["mh"]), tick_s)]
		_dur.add_theme_color_override("font_color", UiTheme.A_TEXT)
	else:
		var mh: int = int(r.get("mh", 0))
		if mh > 0:
			_dur.text = "%s%s" % [_dur_prefix, real_text(mh, tick_s)]
		else:
			_dur.text = "%s—" % _dur_prefix
		_dur.add_theme_color_override("font_color", UiTheme.A_WARN)
		if str(r["msg"]) != "":
			_detail.add_child(_lbl(str(r["msg"]), 20, 11, UiTheme.A_WARN))
	if not it.is_empty() and parsed_qty() > 0:
		_fill_detail(it, parsed_qty(), r)
	_go.disabled = _submitted or (not _revision_changed and not bool(r["ok"]))
	_go.text = "Vérifier les changements" if _revision_changed else str(_ctx.go_text)
	if _cfg_screen and _ctx.has("roster"):
		var note := _reply_error if not _reply_error.is_empty() else str(r.get("msg", ""))
		if _revision_changed:
			note = _revision_note
		if note.is_empty():
			_screen_modal.hide_status()
		else:
			_screen_modal.set_status(note, UiTheme.A_WARN)
	_max_btn.disabled = _cap() < 1
	if _cfg_screen:
		_update_screen(it, r)


## Lignes de contrepartie, sans texte superflu : intrants (en alerte si le stock ne suffit pas), produits obtenus ou encaissement.
func _fill_detail(it: Dictionary, n: int, r: Dictionary) -> void:
	if _kind() == "sale":
		if bool(r["ok"]):
			_detail.add_child(_lbl("+ %s" % Money.format_short(n * int(r["unit"]) * int(it["revenue_permille"]) / 1000), 24, 13, UiTheme.A_ACTION, true))
		return
	var raw: Dictionary = it["raw"]
	var have: Dictionary = it["have"]
	var names: Dictionary = it["names"]
	for i in ProductionRules.inputs_for(raw, n, 0):
		var pid: String = str((i as Dictionary)["product"])
		var need: int = int((i as Dictionary)["qty"])
		var ok: bool = int(have.get(pid, 0)) >= need
		_detail.add_child(ProductPortrait.caption(pid, _lbl("− %d %s%s" % [need, str(names.get(pid, pid)), "" if ok else " (stock %d)" % int(have.get(pid, 0))], 20, 11, UiTheme.A_TEXT if ok else UiTheme.A_WARN), UiTheme.fs(36, 22)))
	var e_need: int = energy_milli(it, n)
	if e_need > 0 and not _cfg_screen:
		var e_ok: bool = e_need <= int(_ctx.get("energy_milli", 0))
		_detail.add_child(_lbl("− %d énergie%s" % [(e_need + 999) / 1000, "" if e_ok else " (dispo %d)" % (int(_ctx.get("energy_milli", 0)) / 1000)], 20, 11, UiTheme.A_TEXT if e_ok else UiTheme.A_WARN))
	var q_u: int = ProductionRules.batch_units(raw)
	for o in raw["outputs"]:
		if _cfg_screen and (raw["outputs"] as Array).size() == 1:
			break   # un seul produit : il est déjà présenté dans la colonne de gauche
		var got: int = n * int((o as Dictionary)["qty"]) / q_u
		if got > 0:
			_detail.add_child(ProductPortrait.caption(str(o.product), _lbl("+ %d %s" % [got, str(names.get(str((o as Dictionary)["product"]), (o as Dictionary)["product"]))], 22, 12, UiTheme.A_TEXT, true), UiTheme.fs(36, 22)))


func _submit() -> void:
	if _submitted:
		return
	var recognized := _revision_changed
	var revision := int(_ctx.get("recipe_revision",0))
	var r: Dictionary = validate()
	if _revision_changed:
		if recognized and revision == int(_ctx.get("recipe_revision",0)):
			_revision_changed = false
			_revision_note = ""
			_reply_error = ""
		_update()
		return
	if not bool(r["ok"]):
		_update()
		return
	var it: Dictionary = _item()
	_submitted = true
	if _ctx.has("launch_team"):
		var key := JSON.stringify([_crew, int(it.id), int(r.qty)])
		if key != _request_key:
			_request_id = GameCommand.new_id()
			_request_key = key
		_go.disabled = true
		_ctx.launch_team.call(_crew, _expected_team, int(_ctx.line), int(it.id), int(r.qty), _request_id, _on_launch_reply)
		return
	confirmed.emit(it["id"], int(r["qty"]), int(r["unit"]))
	close_dialog()


func _on_launch_reply(ok: bool, message: String, code: String) -> void:
	if ok:
		close_dialog()
		return
	_submitted = false
	if code not in ["timeout", "disconnected", "network_error", "connection_lost"]:
		_request_key = ""
	_reply_error = message
	if _ctx.has("refresh_roster"):
		_ctx.roster = _ctx.refresh_roster.call()
		_expected_team = _assigned_ids()
		var present := []
		for card: Dictionary in _ctx.roster:
			present.append(int(card.id))
		_crew = _crew.filter(func(id: int) -> bool: return present.has(id))
	_build_crew()
	_update()
