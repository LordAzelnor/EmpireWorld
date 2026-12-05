class_name PremiumShop
extends InfoPanel
## Le catalogue décrit les offres. L'autorité confirme chaque achat avant de modifier le portefeuille.
signal purchase_requested(offer_id: String, price: int)

const TABS := {"Packs": "", "Employés": "employee", "Ducats": "ducats", "Skins": "skin", "Jetons": "tokens"}
const SILVER := preload("res://empire/atlas/monnaies/ducat.png")
const TOKEN := preload("res://empire/atlas/monnaies/jeton_empire.png")
const SERIF := preload("res://empire/fonts/tchat_serif.ttf")
const WINDOW_FRAME := preload("res://empire/atlas/boutique/cadre_boutique.png")
const OFFER_FRAME := preload("res://empire/atlas/boutique/cadre_offre.png")
const PRICE_FRAME := preload("res://empire/atlas/boutique/cadre_prix.png")
const INK := Color("#071a2c")
const GOLD := Color("#e8bf79")
const IVORY := Color("#f9ead1")

var _ornament := TextureRect.new()
var _heading_space := Control.new()
var token_balance: Label
var _cash_balance: Label
var _catalog: Array
var _frame := PanelContainer.new()
var _tabs := HBoxContainer.new()
var _cards := HBoxContainer.new()
var _buttons := {}
var _tab := "Packs"
var _owned: Array = []
var _pending := ""
var _tokens := 0
var _overlay: ColorRect
var _selected: Dictionary = {}
var _confirm: Button
var _notice: Label

func _init(catalog: Array = []) -> void:
	super("Boutique", false)
	_catalog = catalog
	var dim := ModalBackdrop.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.01, 0.04, 0.07, 0.46)
	add_child(dim)
	dim.panel = _frame
	dim.dismissed.connect(_dismiss)
	add_child(_frame)
	_frame.add_theme_stylebox_override("panel", _trim(WINDOW_FRAME, 34, UiTheme.fs(28, 4)))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", UiTheme.sp(2))
	_frame.add_child(column)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", UiTheme.sp(12))
	header.custom_minimum_size.y = UiTheme.fs(76, 35)
	column.add_child(header)
	_title = _label("Boutique", 61, 23)
	var banner := HBoxContainer.new()
	banner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	banner.alignment = BoxContainer.ALIGNMENT_CENTER if UiTheme.compact_mode() else BoxContainer.ALIGNMENT_END
	header.add_child(banner)
	_ornament.texture = preload("res://empire/atlas/boutique/ornement.png")
	_ornament.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_ornament.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_ornament.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ornament.visible = not UiTheme.compact_mode()
	banner.add_child(_ornament)
	banner.add_child(_title)
	banner.add_child(_heading_space)
	_cash_balance = _balance(header, SILVER, "Ducats")
	token_balance = _balance(header, TOKEN, "Jetons d’Empire")
	var close := _button("", 26, 18)
	close.name = "CloseShop"
	close.accessibility_name = "Fermer la boutique"
	close.set_meta("tut", "panel_close")
	close.custom_minimum_size = Vector2.ONE * maxf(UiTheme.tap(), UiTheme.fs(80, 34))
	close.icon = UiIcon.atlas_texture(UiIcon.Kind.CLOSE)
	close.expand_icon = true
	close.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.add_theme_constant_override("icon_max_width", UiTheme.fs(52, 23))
	header.add_child(close)
	close.pressed.connect(closed.emit)
	column.add_child(_line())
	column.add_child(_tabs)
	_tabs.custom_minimum_size.y = UiTheme.fs(78, 35)
	_tabs.add_theme_constant_override("separation", 0)
	for caption: String in TABS:
		var tab := _button(caption, 36, 13)
		tab.name = "Tab" + str(_tabs.get_child_count())
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.pressed.connect(_show_tab.bind(caption))
		_tabs.add_child(tab)
	column.add_child(_line())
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
	resized.connect(_layout)
	_scroll.resized.connect(_fit_cards)
	_show_tab("Packs")


func _layout() -> void:
	var safe := UiTheme.safe_rect(size)
	var compact := UiTheme.compact_mode()
	var inset := Vector2(safe.size.x * (0.024 if compact else 0.095), safe.size.y * 0.014)
	_frame.position = safe.position + inset
	_frame.size = safe.size - inset * 2
	if not compact:
		_ornament.custom_minimum_size.x = _frame.size.x * 0.125
		_heading_space.custom_minimum_size.x = _frame.size.x * 0.075
		_cash_balance.get_parent().custom_minimum_size.x = _frame.size.x * 0.16
		token_balance.get_parent().custom_minimum_size.x = _frame.size.x * 0.12
	_fit_cards()


func _fit_cards() -> void:
	if not is_instance_valid(_scroll) or _scroll.size.x <= 0:
		return
	var gap := _cards.get_theme_constant("separation")
	var width := floorf((_scroll.size.x - gap * 2) / 3.0)
	if UiTheme.compact_mode():
		width = maxf(width, UiTheme.sp(245 if _short_landscape() else 202))
	for card: Control in _cards.get_children():
		card.custom_minimum_size.x = width
		var reward_area := card.find_child("Rewards", true, false) as Control
		var reward_font := UiTheme.fs(34, 12)
		reward_area.custom_minimum_size.y = maxf(reward_font * (2.65 if _short_landscape() else 4.1), _scroll.size.y * 0.18)
		var price_button: Button = card.find_child("Price", true, false)
		price_button.custom_minimum_size.x = width * (0.87 if UiTheme.compact_mode() else 0.78)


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


func _label(caption: String, desktop: int, mobile: int) -> Label:
	var label := UiTheme.a_label(caption, UiTheme.fs(desktop, mobile), IVORY)
	label.add_theme_font_override("font", SERIF)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return label


func _button(caption: String, desktop: int, mobile: int) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = UiTheme.tap()
	button.add_theme_font_override("font", SERIF)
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
	icon.custom_minimum_size = Vector2.ONE * UiTheme.fs(58, 21)
	group.add_child(icon)
	var label := _label("0", 37, 14)
	label.tooltip_text = caption
	group.add_child(label)
	return label


func _show_tab(caption: String) -> void:
	_tab = caption
	for tab: Button in _tabs.get_children():
		var selected := tab.text == caption
		var face := _face(INK.lightened(0.04) if selected else INK, GOLD if selected else INK, UiTheme.sp(2))
		face.set_border_width_all(0)
		face.border_width_bottom = UiTheme.sp(3) if selected else 0
		tab.add_theme_stylebox_override("normal", face)
		tab.add_theme_color_override("font_color", GOLD if selected else IVORY)
	_buttons.clear()
	for child in _cards.get_children():
		_cards.remove_child(child)
		child.queue_free()
	for offer: Dictionary in _catalog:
		if TABS[caption] == "" or offer.rewards.any(func(r: Dictionary) -> bool: return r.type == TABS[caption]):
			_add_offer(offer)
	_scroll.scroll_horizontal = 0
	_fit_cards()
	_refresh_actions()


func _short_landscape() -> bool:
	return UiTheme.compact_mode() and UiTheme.window_size().y <= 335


func _add_offer(offer: Dictionary) -> void:
	var card := PanelContainer.new()
	card.name = str(offer.id)
	card.add_theme_stylebox_override("panel", _trim(OFFER_FRAME, 26, UiTheme.fs(20, 6)))
	_cards.add_child(card)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", UiTheme.sp(3))
	card.add_child(content)
	var heading := _label(offer.name, 48, 16)
	heading.custom_minimum_size.y = UiTheme.fs(65, 20)
	content.add_child(heading)
	var art := TextureRect.new()
	var source: Texture2D = load(offer.illustration)
	var crop := AtlasTexture.new()
	crop.atlas = source
	art.texture = crop
	art.resized.connect(_crop_art.bind(art, crop))
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_SCALE
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(art)
	var reward_caption := _reward_text(offer)
	if _short_landscape() and offer.rewards.size() == 3:
		reward_caption = " · ".join(reward_caption.split("\n").slice(0, 2)) + "\n" + reward_caption.get_slice("\n", 2)
	var rewards := _label(reward_caption, 34, 12)
	var reward_area := Control.new()
	reward_area.name = "Rewards"
	reward_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(reward_area)
	reward_area.add_child(rewards)
	rewards.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var buy := _button("", 34, 13)
	buy.name = "Price"
	buy.custom_minimum_size.y = maxf(UiTheme.tap(), UiTheme.fs(85, 32))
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
		if reward.type == "tokens":
			unit = "jeton d’Empire" if int(reward.qty) == 1 else "jetons d’Empire"
		elif reward.type == "ducats":
			unit = "ducat" if int(reward.qty) == 1 else "ducats"
		lines.append("%s %s" % [Money.grouped(int(reward.qty)), unit])
	return "\n".join(lines)


func _price(offer: Dictionary) -> String:
	if offer.currency == "eur_cents":
		return Money.amount(int(offer.price)) + " €"
	return Money.grouped(int(offer.price)) + " jetons"


func update_wallet(cash: int, tokens: int, skins: Array, pending: String) -> void:
	_cash_balance.text = Money.amount(cash)
	token_balance.text = Money.grouped(tokens)
	_owned = skins
	_tokens = tokens
	_pending = pending
	_refresh_actions()


func _has_skin(offer: Dictionary) -> bool:
	return offer.rewards.any(func(r: Dictionary) -> bool: return r.type == "skin" and _owned.has(r.id))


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
			btn.text += "\nBientôt disponible"
		elif _has_skin(offer):
			btn.text = "Déjà possédé"
		elif _pending == offer.id:
			btn.text = "Achat en cours…"
		else:
			btn.disabled = not _pending.is_empty()
			btn.text = ""
			price_group.show()
	if is_instance_valid(_confirm) and not _selected.is_empty():
		var enough := _tokens >= int(_selected.price)
		_confirm.disabled = not enough or not _pending.is_empty() or _has_skin(_selected)
		if _pending != "":
			_notice.text = "Achat en cours…"
		elif _has_skin(_selected):
			_notice.text = "Déjà possédé"
		else:
			_notice.text = "" if enough else "Solde de jetons insuffisant."


func _review(offer: Dictionary) -> void:
	if is_instance_valid(_overlay) or not _pending.is_empty() or offer.currency != "tokens" or _has_skin(offer):
		return
	_selected = offer
	_overlay = ColorRect.new()
	_overlay.color = Color(0.01, 0.04, 0.07, 0.82)
	add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _face(INK, GOLD, UiTheme.fs(26, 12)))
	center.add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", UiTheme.sp(6))
	panel.add_child(content)
	content.add_child(_label(offer.name, 36, 20))
	content.add_child(_label(_reward_text(offer), 25, 14))
	content.add_child(_label("Coût · " + _price(offer), 26, 15))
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
	_confirm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_confirm.pressed.connect(_confirm_purchase)
	actions.add_child(_confirm)
	_refresh_actions()
	cancel.grab_focus()


func _confirm_purchase() -> void:
	if not _selected.is_empty() and not _confirm.disabled:
		purchase_requested.emit(str(_selected.id), int(_selected.price))


func purchase_result(message: String, accepted: bool) -> void:
	if is_instance_valid(_overlay):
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
