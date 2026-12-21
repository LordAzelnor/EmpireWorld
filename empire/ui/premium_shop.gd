class_name PremiumShop
extends InfoPanel
## Le catalogue décrit les offres. L'autorité confirme chaque achat avant de modifier le portefeuille.
signal purchase_requested(quote: Dictionary)

const TABS := ["Packs", "Employés", "Ducats", "Skins", "Jetons"]
const SILVER := preload("res://empire/atlas/monnaies/ducat.png")
const TOKEN := preload("res://empire/atlas/monnaies/jeton_empire.png")
const SERIF := ScreenModal.PLAYFAIR
const WINDOW_FRAME := preload("res://empire/atlas/boutique/cadre_boutique.png")
const OFFER_FRAME := preload("res://empire/atlas/boutique/cadre_offre.png")
const PRICE_FRAME := preload("res://empire/atlas/boutique/cadre_prix.png")
const INK := Color("#071a2c")
const GOLD := Color("#e8bf79")
const IVORY := Color("#f9ead1")

var token_balance: Label
var _cash_balance: Label
var _rules: Ruleset
var _quantity := 1
var _selector := HBoxContainer.new()
var _empty: Label
var _cash := 0
var _quote: Dictionary
var _summary: Label
var _catalog: Array
var _purchases := {}
var _frame := PanelContainer.new()
var _initial_unit := 1.0
var _tabs := HBoxContainer.new()
var _cards := HBoxContainer.new()
var _buttons := {}
var _tab := "Packs"
var _free_posts := 0
var _pending := ""
var _tokens := 0
var _overlay: ColorRect
var _selected: Dictionary = {}
var _confirm: Button
var _notice: Label
var _phone := false   # téléphone en paysage : mise en page des maquettes Stitch (EW-030)

func _init(rules: Ruleset) -> void:
	super("Boutique", false)
	_rules = rules
	_catalog = rules.premium_offers
	var dim := ModalBackdrop.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	dim.panel = _frame
	dim.dismissed.connect(_dismiss)
	add_child(_frame)
	_phone = UiTheme.narrow_layout() and UiTheme.window_size().aspect() > 1
	if _phone:
		_build_phone()
	else:
		_build_desktop()
	resized.connect(_layout)
	tree_entered.connect(func() -> void: get_window().size_changed.connect(_layout, CONNECT_DEFERRED))
	_scroll.resized.connect(_fit_cards)
	_show_tab("Packs")


func _build_desktop() -> void:
	_initial_unit = UiTheme.panel_unit((Engine.get_main_loop() as SceneTree).root.get_visible_rect().size)
	_frame.add_theme_stylebox_override("panel", _trim(WINDOW_FRAME, 34, _desktop_px(16)))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", _desktop_px(4))
	_frame.add_child(column)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", _desktop_px(8))
	header.custom_minimum_size.y = _desktop_px(46)
	column.add_child(header)
	var icon := TextureRect.new()
	icon.texture = UiIcon.atlas_texture(UiIcon.Kind.SHOP)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size.x = _desktop_px(20)
	icon.modulate = GOLD
	header.add_child(icon)
	_title = _label("Boutique", 42, 23)
	_title.add_theme_font_override("font", SERIF)
	_title.add_theme_font_size_override("font_size", _desktop_px(UiTheme.PC.title))
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_title.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(_title)
	_cash_balance = _balance(header, SILVER, "Ducats")
	token_balance = _balance(header, TOKEN, "Jetons d’Empire")
	var close := _button("", 26, 18)
	close.name = "CloseShop"
	close.accessibility_name = "Fermer la boutique"
	close.set_meta("tut", "panel_close")
	close.custom_minimum_size = Vector2.ONE * _desktop_px(40)
	close.icon = UiIcon.atlas_texture(UiIcon.Kind.CLOSE)
	close.expand_icon = true
	close.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.add_theme_constant_override("icon_max_width", _desktop_px(18))
	header.add_child(close)
	close.pressed.connect(closed.emit)
	column.add_child(_line())
	column.add_child(_tabs)
	_tabs.custom_minimum_size.y = _desktop_px(37)
	_tabs.add_theme_constant_override("separation", 0)
	for caption: String in TABS:
		var tab := _button(caption, 21, 13)
		tab.name = "Tab" + str(_tabs.get_child_count())
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.pressed.connect(_show_tab.bind(caption))
		_tabs.add_child(tab)
	column.add_child(_line())
	_selector.alignment = BoxContainer.ALIGNMENT_CENTER
	_selector.add_theme_constant_override("separation", _desktop_px(8))
	column.add_child(_selector)
	for count in range(1, 4):
		var btn := _button("%d employé%s" % [count, "" if count == 1 else "s"], 26, 12)
		btn.add_theme_font_size_override("font_size", _desktop_px(14))
		btn.custom_minimum_size = Vector2(_desktop_px(131),_desktop_px(36))
		btn.toggle_mode = true
		btn.pressed.connect(func() -> void:
			_quantity = count
			_show_tab("Employés"))
		_selector.add_child(btn)
	_empty = _label("Bientôt disponible", 40, 20)
	_empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_empty)
	_scroll = ScrollContainer.new()
	_scroll.name = "Catalogue"
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	UiTheme.touch_scroll(_scroll)
	column.add_child(_scroll)
	_cards.add_theme_constant_override("separation", UiTheme.sp(9))
	_cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_cards)



# --- Téléphone en paysage (EW-030) : maquettes Stitch ------------------------------------------------------------------
# Cotes de la maquette (fenêtre 844 × 390), mises à l'échelle de l'écran : `_r` pour un décor, `_rc` pour une commande tactile
# (jamais sous 34 px réels), `_fs` pour un texte (jamais sous 11 px réels). Couleurs et polices : ScreenModal.

static func _k() -> float:
	var w := UiTheme.window_size()
	return maxf(minf(w.x / 844.0, w.y / 390.0), 0.2)


static func _r(px: float) -> int:
	return UiTheme.sp(px * _k())


static func _rc(px: float) -> int:
	return UiTheme.sp(maxf(px * _k(), 34.0))


static func _fs(px: float) -> int:
	return UiTheme.sp(maxf(px * _k(), 11.0))


static func _ptext(content: String, px: float, color: Color = ScreenModal.TEXT, weight: String = "regular") -> Label:
	var label := Label.new()
	label.text = content
	label.add_theme_font_override("font", ScreenModal.font_for(weight))
	label.add_theme_font_size_override("font_size", _fs(px))
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


static func _pbox(fill: Color, edge: Color, radius_px: float, pad_x: float = 0.0, pad_y: float = 0.0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(maxi(1, UiTheme.sp(1)) if edge.a > 0.0 else 0)
	style.set_corner_radius_all(_r(radius_px))
	style.content_margin_left = _r(pad_x)
	style.content_margin_right = _r(pad_x)
	style.content_margin_top = _r(pad_y)
	style.content_margin_bottom = _r(pad_y)
	return style


func _build_phone() -> void:
	_frame.clip_contents = true
	_frame.add_theme_stylebox_override("panel", _pbox(ScreenModal.BODY, ScreenModal.GOLD_EDGE, 8.0))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	_frame.add_child(column)
	# en-tête : titre, onglets segmentés, soldes, fermeture
	var bar := PanelContainer.new()
	var flat := StyleBoxFlat.new()
	flat.bg_color = ScreenModal.BAR
	flat.content_margin_left = _r(12)
	flat.content_margin_right = _r(12)
	flat.content_margin_top = _r(8)
	flat.content_margin_bottom = _r(8)
	bar.add_theme_stylebox_override("panel", flat)
	column.add_child(bar)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", _r(8))
	bar.add_child(header)
	_title = _ptext("Boutique", 24, ScreenModal.TEXT, "serif")
	_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_title)
	var gap_a := Control.new()
	gap_a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(gap_a)
	var tabs_frame := PanelContainer.new()
	tabs_frame.add_theme_stylebox_override("panel", _pbox(ScreenModal.CARD, ScreenModal.LINE, 6.0, 4.0, 4.0))
	tabs_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	column.add_child(tabs_frame)
	var strip := HBoxContainer.new()
	tabs_frame.add_child(strip)
	strip.add_child(_tabs)
	var spacer := Control.new()
	spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	strip.add_child(spacer)
	var quantity_label := _ptext("Quantité", 11, ScreenModal.SOFT, "medium")
	quantity_label.name = "QuantityLabel"
	quantity_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	strip.add_child(quantity_label)
	strip.add_child(_selector)
	_tabs.add_theme_constant_override("separation", _r(4))
	for caption: String in TABS:
		var tab := Button.new()
		tab.text = caption
		tab.name = "Tab" + str(_tabs.get_child_count())
		tab.custom_minimum_size.y = _rc(24)
		tab.pressed.connect(_show_tab.bind(caption))
		_style_tab_phone(tab, false)
		_tabs.add_child(tab)
	var gap_b := Control.new()
	gap_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(gap_b)
	var right := HBoxContainer.new()
	right.add_theme_constant_override("separation", _r(8))
	right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(right)
	_cash_balance = _pill(right, SILVER, "Ducats")
	token_balance = _pill(right, TOKEN, "Jetons d’Empire")
	var close := Button.new()
	close.name = "CloseShop"
	close.accessibility_name = "Fermer la boutique"
	close.set_meta("tut", "panel_close")
	close.custom_minimum_size = Vector2.ONE * _rc(32)
	close.icon = UiIcon.atlas_texture(UiIcon.Kind.CLOSE)
	close.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.add_theme_constant_override("icon_max_width", _r(16))
	close.add_theme_color_override("icon_normal_color", ScreenModal.TEXT)
	close.add_theme_color_override("icon_hover_color", ScreenModal.GOLD)
	close.add_theme_color_override("icon_pressed_color", ScreenModal.GOLD)
	var face := _pbox(ScreenModal.BODY, ScreenModal.GOLD_EDGE, 4.0)
	for state: String in ["normal", "hover", "focus"]:
		close.add_theme_stylebox_override(state, face)
	close.add_theme_stylebox_override("pressed", _pbox(ScreenModal.CARD, ScreenModal.GOLD_EDGE, 4.0))
	close.pressed.connect(closed.emit)
	right.add_child(close)
	column.add_child(ScreenModal.rule())
	# corps : choix du nombre d'employés (onglet Employés), « Bientôt disponible » (Skins) ou cartes
	var body := MarginContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for side: String in ["left", "right", "top", "bottom"]:
		body.add_theme_constant_override("margin_" + side, _r(12))
	column.add_child(body)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", _r(8))
	body.add_child(stack)
	_selector.alignment = BoxContainer.ALIGNMENT_CENTER
	_selector.add_theme_constant_override("separation", _r(6))
	for count in range(1, 4):
		var btn := _button(str(count), 21, 12)
		btn.accessibility_name = "%d employé%s" % [count, "" if count == 1 else "s"]
		btn.custom_minimum_size = Vector2(_rc(40), _rc(34))
		btn.add_theme_font_size_override("font_size",_fs(12))
		btn.toggle_mode = true
		btn.pressed.connect(func() -> void:
			_quantity = count
			_show_tab("Employés"))
		_selector.add_child(btn)
	_empty = _ptext("Bientôt disponible", 24, ScreenModal.SOFT, "serif")
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(_empty)
	_scroll = ScrollContainer.new()
	_scroll.name = "Catalogue"
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	UiTheme.touch_scroll(_scroll)
	stack.add_child(_scroll)
	_cards.add_theme_constant_override("separation", _r(12))
	_cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_cards)


func _style_tab_phone(tab: Button, on: bool) -> void:
	tab.add_theme_font_override("font", ScreenModal.POPPINS_MEDIUM)
	tab.add_theme_font_size_override("font_size", _fs(11))
	var ink := ScreenModal.GOLD if on else ScreenModal.SOFT
	for color_name: String in ["font_color", "font_pressed_color", "font_focus_color"]:
		tab.add_theme_color_override(color_name, ink)
	tab.add_theme_color_override("font_hover_color", ScreenModal.GOLD if on else ScreenModal.TEXT)
	var face := _pbox(ScreenModal.RAISED if on else Color(0, 0, 0, 0), Color(0, 0, 0, 0), 4.0, 8.0)
	if on:
		face.border_color = ScreenModal.GOLD
		face.border_width_bottom = maxi(2, UiTheme.sp(2))
	for state: String in ["normal", "hover", "pressed", "focus"]:
		tab.add_theme_stylebox_override(state, face)


## Pastille de solde (icône de monnaie + montant).
func _pill(parent: Control, texture: Texture2D, caption: String) -> Label:
	var pill := PanelContainer.new()
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pill.add_theme_stylebox_override("panel", _pbox(ScreenModal.BODY, ScreenModal.LINE, 4.0, 8.0, 4.0))
	parent.add_child(pill)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", _r(4))
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(row)
	var icon := TextureRect.new()
	icon.texture = texture
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2.ONE * _r(16)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var label := _ptext("0", 11, ScreenModal.TEXT, "medium")
	label.tooltip_text = caption
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(label)
	return label


## Bouton des fenêtres de confirmation et du choix du nombre d'employés : discret, doré quand il est actif ou principal.
func _style_button_phone(button: Button, primary: bool = false) -> void:
	var fill := ScreenModal.GOLD if primary else ScreenModal.BODY
	var edge := ScreenModal.GOLD_EDGE if primary else ScreenModal.LINE
	var ink := ScreenModal.INK if primary else ScreenModal.SOFT
	button.add_theme_font_override("font", ScreenModal.POPPINS_MEDIUM)
	var face := _pbox(fill, edge, 6.0, 12.0)
	var lit := _pbox(fill.lightened(0.06), edge, 6.0, 12.0)
	var on := _pbox(ScreenModal.GOLD if primary else ScreenModal.RAISED, ScreenModal.GOLD, 6.0, 12.0)
	button.add_theme_stylebox_override("normal", face)
	button.add_theme_stylebox_override("hover", lit)
	button.add_theme_stylebox_override("focus", lit)
	button.add_theme_stylebox_override("pressed", on)
	button.add_theme_stylebox_override("hover_pressed", on)
	button.add_theme_stylebox_override("disabled", _pbox(ScreenModal.RAISED if not primary else ScreenModal.GOLD.darkened(0.45), edge, 6.0, 12.0))
	for color_name: String in ["font_color", "font_hover_color", "font_focus_color"]:
		button.add_theme_color_override(color_name, ink)
	var active := ScreenModal.INK if primary else ScreenModal.GOLD
	button.add_theme_color_override("font_pressed_color", active)
	button.add_theme_color_override("font_hover_pressed_color", active)
	button.add_theme_color_override("font_disabled_color", Color(ink.r, ink.g, ink.b, 0.6))


## Le sachet représente la gamme. Le tirage des employés reste indépendant de cette illustration.
const PACKS := preload("res://empire/atlas/boutique/pack_employes.png")
const PACK_COLUMNS := {"releve":0, "specialistes":1, "elite":2}
const PACK_TINTS := [Color("#26bfaa"), Color("#459dfc"), Color("#b952e5")]

func _deck_visual(offer: Dictionary) -> Control:
	var key := str(offer.id).rsplit("_",true,1)[0]
	var column := int(PACK_COLUMNS.get(key,0))
	var amount := clampi(int(offer.get("quantity",1)),1,3)
	var holder := Control.new()
	holder.name = "PackVisual"
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.accessibility_description = str(offer.name) + " · " + _reward_text(offer)
	var region := AtlasTexture.new()
	region.atlas = PACKS
	var cell := Vector2(PACKS.get_width()/3.0, PACKS.get_height())
	region.region = Rect2(Vector2(cell.x*column,0),cell)
	region.filter_clip = true
	var light := GradientTexture2D.new()
	light.fill = GradientTexture2D.FILL_RADIAL
	light.fill_from = Vector2(0.5,0.5)
	light.fill_to = Vector2(0.99,0.5)
	light.gradient = Gradient.new()
	light.gradient.colors = PackedColorArray([Color(PACK_TINTS[column],0.34),Color(PACK_TINTS[column],0.0)])
	var halo := TextureRect.new()
	halo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	halo.texture = light
	halo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(halo)
	halo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for i in amount:
		var wrapper := TextureRect.new()
		wrapper.texture = region
		wrapper.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		wrapper.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		wrapper.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		wrapper.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(wrapper)
	holder.resized.connect(_arrange_packs.bind(holder,amount))
	return holder


func _arrange_packs(holder: Control, amount: int) -> void:
	var center := holder.size * 0.5
	var height := minf(holder.size.y * (0.99 if amount == 1 else 0.91),holder.size.x / [0.55,0.94,1.22][amount-1])
	for i in amount:
		var wrapper := holder.get_child(i+1) as TextureRect
		var side := 0.0
		if amount == 2:
			side = -0.5 if i == 0 else 0.5
		elif amount == 3 and i < 2:
			side = -1.0 if i == 0 else 1.0
		var back := i < amount-1
		var h := height * (0.90 if back else 1.0)
		wrapper.size = Vector2(h*0.5,h)
		wrapper.pivot_offset = wrapper.size * 0.5
		wrapper.position = center - wrapper.pivot_offset + Vector2(side*height*0.30,0)
		wrapper.rotation_degrees = side * (17.0 if amount == 2 else 12.0)
		wrapper.modulate = Color(0.83,0.83,0.88) if back else Color.WHITE


## Illustration recadrée d'une offre (cadre de largeur variable) ; le paquet de cartes remplace le portrait des offres d'employé.
func _offer_illustration(offer: Dictionary) -> Texture2D:
	if not str(offer.get("illustration","")).is_empty():
		return load(offer.illustration)
	return SILVER if offer.tab=="Ducats" else TOKEN


func _offer_art(offer: Dictionary) -> Control:
	if offer.has("portrait") or (offer.has("quantity") and not offer.has("illustration")):
		return _deck_visual(offer)
	var source := _offer_illustration(offer)
	var crop := AtlasTexture.new()
	crop.atlas = source
	var art := TextureRect.new()
	art.texture = crop
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_SCALE
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.resized.connect(_crop_art.bind(art, crop))
	return art


func _price_button_phone(offer: Dictionary) -> Button:
	var tokens: bool = offer.currency == "tokens"
	var buy := Button.new()
	buy.name = "Price"
	buy.custom_minimum_size.y = _rc(34)
	buy.accessibility_name = str(offer.name) + " · " + _price(offer)
	buy.add_theme_font_override("font", ScreenModal.POPPINS_MEDIUM)
	buy.add_theme_font_size_override("font_size", _fs(12))
	if tokens:
		var face := _pbox(ScreenModal.BAR, ScreenModal.GOLD_EDGE, 6.0, 12.0)
		var lit := _pbox(ScreenModal.RAISED, ScreenModal.GOLD_EDGE, 6.0, 12.0)
		buy.add_theme_stylebox_override("normal", face)
		buy.add_theme_stylebox_override("hover", lit)
		buy.add_theme_stylebox_override("focus", lit)
		buy.add_theme_stylebox_override("pressed", _pbox(ScreenModal.BODY, ScreenModal.GOLD_EDGE, 6.0, 12.0))
		buy.add_theme_stylebox_override("disabled", _pbox(ScreenModal.GOLD.darkened(0.45), ScreenModal.GOLD_EDGE, 6.0, 12.0))
		for color_name: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_disabled_color"]:
			buy.add_theme_color_override(color_name, ScreenModal.INK)
		var group := HBoxContainer.new()
		group.name = "TokenPrice"
		group.mouse_filter = Control.MOUSE_FILTER_IGNORE
		group.alignment = BoxContainer.ALIGNMENT_CENTER
		group.add_theme_constant_override("separation", _r(6))
		buy.add_child(group)
		group.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var icon := TextureRect.new()
		icon.texture = TOKEN
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.custom_minimum_size = Vector2.ONE * _r(16)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		group.add_child(icon)
		var label := _ptext(_price(offer), 12, ScreenModal.GOLD, "medium")
		label.tooltip_text = "Prix en jetons"
		label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		group.add_child(label)
	else:
		var face := _pbox(ScreenModal.RAISED, ScreenModal.GOLD_EDGE, 6.0, 12.0)
		for state: String in ["normal", "hover", "focus", "pressed", "disabled"]:
			buy.add_theme_stylebox_override(state, face)
		for color_name: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_disabled_color"]:
			buy.add_theme_color_override(color_name, ScreenModal.GOLD)
	buy.pressed.connect(_review.bind(offer))
	_buttons[offer.id] = buy
	return buy


## Carte d'offre des maquettes : grande carte avec visuel et puces (onglet Packs) ou carte centrée (Employés, Ducats, Jetons).
func _add_offer_phone(offer: Dictionary) -> void:
	var card := PanelContainer.new()
	card.name = str(offer.id)
	card.add_theme_stylebox_override("panel", _pbox(ScreenModal.CARD, ScreenModal.GOLD_EDGE if offer.get("featured", false) else ScreenModal.LINE, 8.0, 8.0, 8.0))
	_cards.add_child(card)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", _r(4))
	card.add_child(content)
	var heading := _ptext(str(offer.name), 16, ScreenModal.TEXT, "serif")
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(heading)
	var frame := PanelContainer.new()
	frame.clip_contents = true
	frame.size_flags_vertical = SIZE_EXPAND_FILL
	frame.custom_minimum_size.y = _r(48)
	frame.add_theme_stylebox_override("panel", _pbox(ScreenModal.CARD, Color.TRANSPARENT, 4))
	content.add_child(frame)
	if _tab == "Ducats":
		var coin := TextureRect.new()
		coin.texture = _offer_illustration(offer)
		coin.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		coin.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		coin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.add_child(coin)
	else:
		frame.add_child(_offer_art(offer))
	var detail := _reward_text(offer)
	var details := _ptext(detail, 12, ScreenModal.TEXT, "medium")
	details.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.custom_minimum_size.y = _r(42 if _tab == "Packs" else 22)
	content.add_child(details)
	content.add_child(_price_button_phone(offer))


func _layout() -> void:
	if not size.x > 0:
		return
	var narrow := UiTheme.narrow_layout() and UiTheme.window_size().aspect() > 1
	if narrow != _phone:
		var focused := get_viewport().gui_get_focus_owner()
		var focus_tab := focused != null and _tabs.is_ancestor_of(focused)
		var scroll := _scroll.scroll_horizontal
		_phone = narrow
		for child in _frame.get_children():
			_frame.remove_child(child)
			child.queue_free()
		_tabs = HBoxContainer.new()
		_selector = HBoxContainer.new()
		_cards = HBoxContainer.new()
		_buttons.clear()
		_frame.clip_contents = narrow
		if narrow:
			_build_phone()
		else:
			_build_desktop()
		_scroll.resized.connect(_fit_cards)
		_show_tab(_tab)
		update_wallet(_cash, _tokens, _free_posts, _pending)
		_scroll.set_deferred("scroll_horizontal", scroll)
		if focus_tab:
			_tabs.get_child(TABS.find(_tab)).grab_focus.call_deferred()
	var area := UiTheme.modal_rect(size)
	_frame.position = area.position
	_frame.scale = Vector2.ONE if _phone else Vector2.ONE * UiTheme.panel_unit(size) / maxf(.01, _initial_unit)
	_frame.size = area.size / _frame.scale
	if _phone:
		_fit_cards()
		return
	_fit_cards()


func _fit_cards() -> void:
	if not is_instance_valid(_scroll) or _scroll.size.x <= 0:
		return
	var gap := _cards.get_theme_constant("separation")
	if _phone:   # une colonne par offre (3 à 5), cartes de même largeur ; au-delà, défilement horizontal
		var columns := clampi(_cards.get_child_count(), 3, 5)
		var column_width := floorf((_scroll.size.x - gap * (columns - 1)) / columns)
		for card: Control in _cards.get_children():
			card.custom_minimum_size.x = column_width
		return
	var desktop_columns := 4 if _tab == "Jetons" else 3
	var width := floorf((_scroll.size.x - gap * (desktop_columns - 1)) / desktop_columns)
	var reward_height := _scroll.size.y * 0.18
	for card: Control in _cards.get_children():
		var area := card.find_child("Rewards", true, false)
		var caption := area.get_child(0) as Label
		var font := caption.get_theme_font("font")
		var text_width := maxf(1, width - 2 * _desktop_px(10))
		var font_size := caption.get_theme_font_size("font_size")
		reward_height = maxf(reward_height, font.get_multiline_string_size(caption.text, HORIZONTAL_ALIGNMENT_CENTER, text_width, font_size).y)
	for card: Control in _cards.get_children():
		card.custom_minimum_size.x = width
		var reward_area := card.find_child("Rewards", true, false) as Control
		reward_area.custom_minimum_size.y = reward_height
		var price_button: Button = card.find_child("Price", true, false)
		price_button.custom_minimum_size.x = width - 2 * _desktop_px(12)


func _trim(texture: Texture2D, margin: int, pad: int) -> StyleBoxTexture:
	var style := StyleBoxTexture.new()
	style.texture = texture
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_texture_margin(side, margin)
		style.set_content_margin(side, pad)
	return style


func _face(fill: Color, edge: Color, pad: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_corner_radius_all(UiTheme.sp(6))
	style.set_border_width_all(maxi(1, UiTheme.sp(1)))
	style.content_margin_top = pad
	style.content_margin_bottom = pad
	style.content_margin_left = pad
	style.content_margin_right = pad
	return style


func _desktop_px(value: float) -> int:
	return maxi(1, roundi(value * _initial_unit))


func _label(caption: String, desktop: int, mobile: int) -> Label:
	var label := UiTheme.a_label(caption, UiTheme.fs(desktop, mobile), ScreenModal.TEXT if _phone else IVORY)
	label.add_theme_font_override("font", ScreenModal.POPPINS_MEDIUM)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return label


func _button(caption: String, desktop: int, mobile: int) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = UiTheme.tap()
	if _phone:
		button.add_theme_font_size_override("font_size", UiTheme.fs(desktop, mobile))
		_style_button_phone(button)
		return button
	button.add_theme_font_override("font", ScreenModal.POPPINS_MEDIUM)
	button.add_theme_font_size_override("font_size", UiTheme.fs(desktop, mobile))
	button.add_theme_color_override("font_color", IVORY)
	button.add_theme_color_override("font_disabled_color", GOLD)
	button.add_theme_stylebox_override("normal", _face(Color("#32291c"), GOLD, UiTheme.sp(3)))
	button.add_theme_stylebox_override("disabled", _face(Color("#222a2e"), GOLD.darkened(0.3), UiTheme.sp(3)))
	button.add_theme_stylebox_override("hover", _face(Color("#403724"), GOLD, UiTheme.sp(3)))
	button.add_theme_stylebox_override("pressed", _face(Color("#645035"), GOLD, UiTheme.sp(3)))
	return button


func _line() -> ColorRect:
	var rule := ColorRect.new()
	rule.color = GOLD.darkened(0.35)
	rule.custom_minimum_size.y = maxi(1, UiTheme.sp(1))
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rule


func _balance(parent: Control, texture: Texture2D, caption: String) -> Label:
	var group := HBoxContainer.new()
	group.alignment = BoxContainer.ALIGNMENT_CENTER
	group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(group)
	var icon := TextureRect.new()
	icon.texture = texture
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2.ONE * _desktop_px(19)
	group.add_child(icon)
	var label := _label("0", 18, 14)
	label.add_theme_font_size_override("font_size", _desktop_px(12))
	label.tooltip_text = caption
	group.add_child(label)
	return label


func _show_tab(caption: String) -> void:
	_tab = caption
	for tab: Button in _tabs.get_children():
		var selected := tab.text == caption
		if _phone:
			_style_tab_phone(tab, selected)
			continue
		var face := _face(INK.lightened(0.04) if selected else INK, GOLD if selected else INK, UiTheme.sp(2))
		face.set_border_width_all(0)
		face.border_width_bottom = UiTheme.sp(3) if selected else 0
		tab.add_theme_stylebox_override("normal", face)
		tab.add_theme_color_override("font_color", GOLD if selected else IVORY)
	_buttons.clear()
	for child in _cards.get_children():
		_cards.remove_child(child)
		child.queue_free()
	_selector.visible = caption == "Employés"
	if _phone:
		_selector.get_parent().get_node("QuantityLabel").visible = _selector.visible
	for i in _selector.get_child_count():
		(_selector.get_child(i) as Button).set_pressed_no_signal(_quantity == i + 1)
	for offer: Dictionary in _catalog:
		var matches: bool = offer.tab==caption or (caption=="Packs" and offer.get("featured",false))
		if matches and (caption!="Employés" or int(offer.get("quantity",_quantity))==_quantity):
			_add_offer(offer)
	_empty.visible = _cards.get_child_count()==0
	_scroll.visible = not _empty.visible
	_scroll.scroll_horizontal = 0
	_fit_cards()
	_refresh_actions()


func _add_offer(offer: Dictionary) -> void:
	if _phone:
		_add_offer_phone(offer)
		return
	var card := PanelContainer.new()
	card.name = str(offer.id)
	card.add_theme_stylebox_override("panel", _trim(OFFER_FRAME, 26, _desktop_px(10)))
	_cards.add_child(card)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", UiTheme.sp(3))
	card.add_child(content)
	var heading := _label(offer.name, 27, 16)
	heading.add_theme_font_override("font", SERIF)
	heading.add_theme_font_size_override("font_size", _desktop_px(17))
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	heading.custom_minimum_size.y = _desktop_px(30)
	content.add_child(heading)
	var art: Control
	if offer.tab == "Ducats":
		var coin := TextureRect.new()
		coin.texture = _offer_illustration(offer)
		coin.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		coin.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		coin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art = coin
	else:
		art = _offer_art(offer)
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(art)
	art.custom_minimum_size.y = _desktop_px(28)
	var rewards := _label(_reward_text(offer), 18, 12)
	rewards.add_theme_font_size_override("font_size", _desktop_px(12))
	rewards.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var reward_area := Control.new()
	reward_area.name = "Rewards"
	reward_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(reward_area)
	reward_area.add_child(rewards)
	rewards.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var buy := _button("", 18, 13)
	buy.add_theme_font_size_override("font_size", _desktop_px(12))
	buy.name = "Price"
	buy.custom_minimum_size.y = _desktop_px(38)
	buy.accessibility_name = str(offer.name) + " · " + _price(offer)
	buy.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	for state in ["normal", "disabled"]:
		buy.add_theme_stylebox_override(state, _trim(PRICE_FRAME, 14, UiTheme.sp(2)))
	if offer.currency == "tokens":
		var price_group := HBoxContainer.new()
		price_group.name = "TokenPrice"
		price_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
		price_group.alignment = BoxContainer.ALIGNMENT_CENTER
		buy.add_child(price_group)
		price_group.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var label := _balance(price_group, TOKEN, "Prix en jetons")
		label.text = _price(offer)
	buy.pressed.connect(_review.bind(offer))
	content.add_child(buy)
	_buttons[offer.id] = buy


func _crop_art(art: TextureRect, crop: AtlasTexture) -> void:
	if art.size.x <= 0 or art.size.y <= 0:
		return
	var original := crop.atlas.get_size()
	var factor := maxf(art.size.x / original.x, art.size.y / original.y)
	var visible_part := art.size / factor
	# En paysage étroit, le haut de l’illustration garde le visage et les toits visibles.
	crop.region = Rect2((original - visible_part) * Vector2(0.5, 0.10), visible_part)


func _reward_text(offer: Dictionary) -> String:
	var lines := PackedStringArray()
	for reward: Dictionary in offer.rewards:
		var unit := str(reward.get("label", ""))
		if reward.type == "recruit":
			unit = "employé%s\nRang %s minimum" % ["s" if int(reward.qty) > 1 else "", reward.allowed.front() if reward.get("allowed") is Array and not reward.allowed.is_empty() else "—"]
		elif reward.type == "tokens":
			unit = "jeton d’Empire" if int(reward.qty) == 1 else "jetons d’Empire"
		elif reward.type == "ducats":
			unit = "ducat" if int(reward.qty) == 1 else "ducats"
		lines.append("%s %s" % [Money.grouped(int(reward.qty)), unit])
	return "\n".join(lines)


func _price(offer: Dictionary) -> String:
	if offer.currency == "eur_cents":
		return Money.amount(int(offer.price)) + " €" if OS.is_debug_build() else "Bientôt disponible"
	return Money.grouped(int(offer.price)) + " jetons"


func refresh_catalog(purchases: Dictionary) -> void:
	_purchases=purchases
	if _catalog==_rules.premium_offers:
		return
	_catalog=_rules.premium_offers
	if not _selected.is_empty() and not _catalog.has(_selected):
		cancel_confirmation()
	_show_tab(_tab)


func _at_limit(offer: Dictionary) -> bool:
	return int(offer.get("limit",0))>0 and int(_purchases.get(offer.id,0))>=int(offer.limit)


func update_wallet(cash: int, tokens: int, free_posts: int, pending: String) -> void:
	_cash = cash
	_cash_balance.text = Money.amount(cash)
	token_balance.text = Money.grouped(tokens)
	_free_posts = maxi(0, free_posts)
	_tokens = tokens
	_pending = pending
	_refresh_actions()


func _refresh_actions() -> void:
	for offer: Dictionary in _catalog:
		if not _buttons.has(offer.id):
			continue
		var btn: Button = _buttons[offer.id]
		var price_group := btn.get_node_or_null("TokenPrice") as Control
		if price_group:
			price_group.visible = false
		btn.text = _price(offer)
		btn.disabled = true
		if offer.currency != "tokens":
			btn.tooltip_text = "%s · %s" % [offer.name, _price(offer)]
			btn.text = "Bientôt disponible"
		elif _pending == offer.id:
			btn.text = "Achat en cours…"
		elif _at_limit(offer):
			btn.text = "Limite atteinte"
		else:
			btn.disabled = not _pending.is_empty()
			btn.text = ""
			price_group.show()
	if is_instance_valid(_confirm) and not _selected.is_empty():
		var enough := _tokens >= int(_selected.price)
		var full := int(_selected.get("quantity", 0)) > _free_posts
		_confirm.disabled = _at_limit(_selected) or not enough or full or not _pending.is_empty() or (_selected.has("quantity") and _quote.weights.is_empty())
		if _pending != "":
			_notice.text = "Achat en cours…"
		elif _at_limit(_selected):
			_notice.text = "Limite d’achat atteinte"
		elif full:
			_notice.text = "Places disponibles dans l’effectif · %d" % maxi(0, _free_posts)
		else:
			_notice.text = "Recrutement indisponible" if _selected.has("quantity") and _quote.weights.is_empty() else ("" if enough else "Solde de jetons insuffisant.")


func _review(offer: Dictionary) -> void:
	if is_instance_valid(_overlay) or not _pending.is_empty() or offer.currency != "tokens":
		return
	_selected = offer
	var content := _dialog_content()
	content.add_child(_label(offer.name, 36, 20))
	content.add_child(_label(_reward_text(offer), 25, 14))
	_summary = _label("", 23, 12)
	content.add_child(_summary)
	_update_quote()
	_review_buttons(content)


func _dialog_content() -> VBoxContainer:
	_overlay = ColorRect.new()
	_overlay.color = Color(0.01, 0.04, 0.07, 0.82)
	add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _face(ScreenModal.BAR, ScreenModal.GOLD_EDGE, UiTheme.fs(26, 12)) if _phone else _face(INK, GOLD, UiTheme.fs(26, 12)))
	center.add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", UiTheme.sp(6))
	panel.add_child(content)
	return content


func _update_quote() -> void:
	var gain := 0
	var gained_tokens := 0
	var weights := {}
	for reward: Dictionary in _selected.rewards:
		if reward.type == "ducats":
			gain += int(reward.qty) * Money.CENTS_PER_UNIT
		elif reward.type == "tokens":
			gained_tokens+=int(reward.qty)
		elif reward.type == "recruit":
			weights = EmployeeRules.premium_weights(_rules, reward.get("allowed"))
	_quote = {"offer_id": _selected.id, "price": int(_selected.price), "weights": weights, "rewards": _selected.rewards,
		"after_tokens": _tokens + gained_tokens - int(_selected.price), "after_cash": _cash + gain}
	var lines := PackedStringArray()
	if not weights.is_empty():
		var total := 0
		for w: int in weights.values():
			total += w
		var odds := PackedStringArray()
		for grade: String in weights:
			odds.append("%s %.2f %%" % [grade, 100.0 * int(weights[grade]) / total])
		lines.append("Par recrue · " + " / ".join(odds).replace(".", ","))
	if int(_selected.get("discount",0))>0:
		lines.append("Remise · −%d %%" % int(_selected.discount))
	if int(_selected.get("limit",0))>0:
		lines.append("Achats · %d / %d" % [int(_purchases.get(_selected.id,0)),int(_selected.limit)])
	lines.append("Coût · " + _price(_selected))
	if _quote.after_tokens >= 0:
		lines.append("Après achat · %s jetons" % Money.grouped(_quote.after_tokens))
		if gain > 0:
			lines.append(Money.format(_quote.after_cash))
	_summary.text = "\n".join(lines)


func _review_buttons(content: VBoxContainer) -> void:
	_notice = _label("", 23, 13)
	content.add_child(_notice)
	var actions := HBoxContainer.new()
	content.add_child(actions)
	var cancel := _button("Annuler", 26, 14)
	cancel.name = "CancelPurchase"
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel.pressed.connect(cancel_confirmation)
	actions.add_child(cancel)
	_confirm = _button("Confirmer", 26, 14)
	_confirm.name = "ConfirmPurchase"
	if _phone:
		_style_button_phone(_confirm, true)
	_confirm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_confirm.pressed.connect(_confirm_purchase)
	actions.add_child(_confirm)
	_refresh_actions()
	cancel.grab_focus()


func _confirm_purchase() -> void:
	if _selected.is_empty() or not is_instance_valid(_confirm) or _confirm.disabled:
		return
	var agreed := _quote
	_update_quote()
	if _quote.after_tokens < agreed.after_tokens or _quote.after_cash < agreed.after_cash or _quote.weights != agreed.weights or _quote.price > agreed.price:
		_notice.text = "Le devis a changé. Vérifie les soldes et confirme à nouveau."
		return
	purchase_requested.emit(_quote.duplicate(true))


func pending_connection(status: String) -> void:
	if is_instance_valid(_notice) and not _pending.is_empty():
		_notice.text = "Connexion interrompue. En attente de la confirmation du serveur…" if status == "reconnecting" else "Achat en cours…"


func purchase_result(message: String, accepted: bool, review_again: bool = false) -> void:
	if is_instance_valid(_confirm):
		if review_again and not _selected.is_empty():
			_update_quote()
			_refresh_actions()
			_notice.text = message
			return
		_selected = {}
		_confirm.disabled = true
		_notice.text = message
		_notice.add_theme_color_override("font_color", GOLD if accepted else UiTheme.RED)
		var cancel := _overlay.find_child("CancelPurchase", true, false) as Button
		cancel.text = "Fermer"
		cancel.grab_focus()


func cancel_confirmation() -> bool:
	if not is_instance_valid(_overlay):
		return false
	_overlay.hide()
	_overlay.queue_free()
	_overlay = null
	_confirm = null
	_selected = {}
	return true


func _dismiss() -> void:
	if not cancel_confirmation():
		closed.emit()
