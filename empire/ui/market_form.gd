extends Control
## Formulaires secondaires du marché. Les montants proviennent des règles du monde.
const S := preload("res://empire/ui/management_style.gd")
const D := S.D
const M := preload("res://empire/ui/screen_modal.gd")

signal cancelled
signal offer_confirmed(qty: int)
signal confirmed(unit_cents: int, qty: int)

var _card: PanelContainer
var _head: Label
var _body: VBoxContainer
var _scroller: ScrollContainer
var _go: Button
var _qty_edit: LineEdit
var _unit_edit: LineEdit
var _values: Array[Label] = []
var _hint: Label
var _cfg := {}
var _item := {}
var _info := {}
var _staff := false
var _buy := true
var _count := 1
var _mobile := false
var _target_h := 0
var _reflow_pending := false
var _area := Rect2()
var _choice: Array[Button] = []
var _choice_titles: Array[Label] = []
var _choice_amounts: Array[Label] = []

func _px(pc: int, mobile: int) -> int:
	return mobile if _mobile else pc

func _init() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)

func _create(title: String, height: int) -> void:
	_target_h = height
	var backdrop := ModalBackdrop.new()
	backdrop.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	backdrop.dismissed.connect(cancelled.emit)
	add_child(backdrop)
	_card = S.panel(Color("#223040"),M.GOLD_EDGE,12,1,1)
	_card.clip_contents = true
	backdrop.panel = _card
	add_child(_card)
	var col := S.col(0)
	_card.add_child(col)
	var titlebar := S.panel(Color("#283546"),M.LINE,0,_px(16,12),2)
	var face: StyleBoxFlat = titlebar.get_theme_stylebox("panel")
	face.corner_radius_top_left = 11*D
	face.corner_radius_top_right = 11*D
	face.set_border_width_all(0)
	face.border_width_bottom = D
	titlebar.custom_minimum_size.y = _px(52,45)*D
	col.add_child(titlebar)
	var h := S.row(9)
	titlebar.add_child(h)
	var tile := S.panel(Color("#303e4e"),M.GOLD_EDGE,5,4,4)
	tile.size_flags_vertical = SIZE_SHRINK_CENTER
	h.add_child(tile)
	var icon := S.picture(preload("res://empire/atlas/pictogrammes/market.svg"),_px(17,13))
	icon.modulate = M.GOLD
	tile.add_child(icon)
	_head = S.label(title,_px(21,18),M.TEXT,M.PLAYFAIR)
	S.expand(_head)
	h.add_child(_head)
	var close := _button("×",cancelled.emit)
	close.accessibility_name = "Fermer"
	close.custom_minimum_size.x = 40*D
	h.add_child(close)
	var padding := S.panel(Color.TRANSPARENT,Color.TRANSPARENT,0,_px(16,12),_px(14,10))
	padding.size_flags_vertical = SIZE_EXPAND_FILL
	col.add_child(padding)
	var content := S.col(_px(10,6))
	padding.add_child(content)
	_scroller = S.scroll()
	content.add_child(_scroller)
	_body = S.col(_px(14,9))
	S.expand(_body)
	_scroller.add_child(_body)
	_go = _button("",_confirm,true)
	_go.set_meta("tut","price_ok")
	_go.custom_minimum_size.y = _px(43,36)*D
	content.add_child(_go)
	if not resized.is_connected(_layout):
		resized.connect(_layout)
	_layout()
	close.grab_focus.call_deferred()

func _layout() -> void:
	if not is_instance_valid(_card):
		return
	if _mobile != (UiTheme.phone_layout() or UiTheme.narrow_layout()) and not _reflow_pending:
		_reflow_pending = true
		_reflow.call_deferred()
	_area = UiTheme.available_rect(size)
	var scale_factor := UiTheme.panel_unit(size)
	var limit := _area.size / scale_factor - Vector2(16,10)
	_card.scale = Vector2.ONE * scale_factor / D
	_card.size = Vector2(minf(limit.x,_px(580,570)),minf(limit.y,_target_h)) * D
	_card.position = _area.get_center()-_card.size*_card.scale*0.5

func _reflow() -> void:
	_reflow_pending = false
	if not is_inside_tree() or is_queued_for_deletion():
		return
	var current_quantity := _qty_edit.text if is_instance_valid(_qty_edit) else ""
	var current_price := _unit_edit.text if is_instance_valid(_unit_edit) else ""
	var selection := _count
	S.clear(self)
	_choice.clear()
	_choice_titles.clear()
	_choice_amounts.clear()
	_values.clear()
	_qty_edit = null
	_unit_edit = null
	if _cfg.is_empty():
		setup_offer(_item,_info,_staff,_buy)
		_count = selection
		refresh_offer(_item,_info)
	else:
		setup(_cfg)
		if is_instance_valid(_qty_edit):
			_qty_edit.text = current_quantity
		_unit_edit.text = current_price
		_update_quote()

func _process(_delta: float) -> void:
	if is_instance_valid(_card) and _area != UiTheme.available_rect(size):
		_layout()

func _button(caption: String, fn: Callable, gold := false) -> Button:
	var b := S.button(caption,fn,"gold" if gold else "action")
	b.add_theme_font_size_override("font_size",_px(13,11)*D)
	b.custom_minimum_size.y = _px(35,34)*D
	return b

func _text(caption: String, strong := false) -> Label:
	return S.label(caption,_px(15,13) if strong else _px(12,11),M.TEXT if strong else M.SOFT,M.POPPINS_SEMI if strong else M.POPPINS)

func _identity(title: String, subtitle: String, value: String, image: Control) -> void:
	var h := S.row(8)
	h.custom_minimum_size.y = _px(57,44)*D
	_body.add_child(h)
	h.add_child(image)
	var v := S.col(0)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	S.expand(v)
	h.add_child(v)
	for l: Label in [_text(title,true),_text(subtitle)]:
		l.clip_text = true
		l.tooltip_text = l.text
		l.mouse_filter = MOUSE_FILTER_PASS
		v.add_child(l)
	h.add_child(S.picture(M.DUCAT,16))
	h.add_child(_text(value,true))

func _totals(names: Array) -> void:
	var rule := ColorRect.new()
	rule.color = M.LINE
	rule.custom_minimum_size.y = D
	_body.add_child(rule)
	var h := S.row(6)
	_body.add_child(h)
	for i in names.size():
		var v := S.col(0)
		S.expand(v)
		h.add_child(v)
		var heading := _text(names[i])
		var value := _text("",true)
		if i == 2:
			value.add_theme_color_override("font_color",M.GOLD)
		for l: Label in [heading,value]:
			l.horizontal_alignment = [HORIZONTAL_ALIGNMENT_LEFT,HORIZONTAL_ALIGNMENT_CENTER,HORIZONTAL_ALIGNMENT_RIGHT][i]
			l.clip_text = true
			l.mouse_filter = MOUSE_FILTER_PASS
			v.add_child(l)
		_values.append(value)

func _add_hint() -> void:
	_hint = _text("")
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(_hint)

func setup_offer(item: Dictionary, info: Dictionary, staff: bool, buy: bool) -> void:
	_item = item
	_info = info
	_staff = staff
	_buy = buy
	_mobile = UiTheme.phone_layout() or UiTheme.narrow_layout()
	_create(("Recruter" if buy else "Employé") if staff else "Acheter · "+str(item.name), _px(350,278) if staff else _px(377,295))
	var image: Control = EmployeePortrait.make(item,_px(52,44)*D) if staff else ProductPortrait.make(item.product,_px(51,43)*D)
	var price := int(item.get("price_cents",item.get("value_cents",0)))
	_identity(item.name,"Rang %s · Niv. %d" % [item.rarity,item.train_level] if staff else "%s · %s unités" % [item.seller,Money.grouped(item.qty)],Money.amount(price)+("" if staff else " / u."),image)
	if staff:
		var panel := S.panel(M.CARD,M.LINE,6,9,6)
		_body.add_child(panel)
		var facts := S.col(1)
		panel.add_child(facts)
		var facts_rows := [["Spécialité",("Manager · " if int(item.manager_level)>0 else "")+str(item.spec_name)],["Âge","%d ans" % item.age],["Salaire",item.wage_text]]
		if buy and item.has("wage_delta"):
			facts_rows.append(["Prochaine paie", "+" + Money.format_short(item.wage_delta)])
		for pair: Array in facts_rows:
			var row := S.row(5)
			facts.add_child(row)
			var key := _text(pair[0])
			S.expand(key)
			row.add_child(key)
			row.add_child(_text(pair[1],true))
		_add_hint()
		_hint.text = "%s · %s · Écart à la valeur %+d %%" % [item.seller,item.left_text,roundi(item.delta_pct)] if buy else str(item.get("assignment",""))
		image.tooltip_text = "Fiche complète · "+str(item.skills_text)

	else:
		var choices := S.row(10)
		_body.add_child(choices)
		for whole: bool in [false,true]:
			var b := _button("",_choose.bind(whole))
			S.expand(b)
			b.custom_minimum_size.y = _px(66,50)*D
			choices.add_child(b)
			_choice.append(b)
			var inner := S.col(1)
			inner.mouse_filter = MOUSE_FILTER_IGNORE
			inner.alignment = BoxContainer.ALIGNMENT_CENTER
			b.add_child(inner)
			inner.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
			var heading := _text("")
			heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			inner.add_child(heading)
			_choice_titles.append(heading)
			var money := S.row(4)
			money.mouse_filter = MOUSE_FILTER_IGNORE
			money.alignment = BoxContainer.ALIGNMENT_CENTER
			inner.add_child(money)
			money.add_child(S.picture(M.DUCAT,16))
			var value := _text("",true)
			money.add_child(value)
			_choice_amounts.append(value)
		var bps := int(get_node("/root/DataRegistry").ruleset.sales.buyer_fee_bps)
		_totals(["Produits","Frais · %s %%" % _rate(bps),"Total à payer"])
		_add_hint()
		_count = mini(10,int(item.qty))
	refresh_offer(item,info)

func _choose(whole: bool) -> void:
	_count = int(_item.qty) if whole else mini(10,int(_item.qty))
	refresh_offer(_item,_info)

func _rate(bps: int) -> String:
	return str(bps / 100) if bps % 100 == 0 else String.num(float(bps)/100.0,2).replace(".",",")

func refresh_offer(item: Dictionary, info: Dictionary) -> void:
	_item = item
	_info = info
	var price := int(item.get("price_cents",item.get("value_cents",0)))
	if _staff:
		var reason := str(item.get("blocked_text","")) if _buy else str(item.get("sale_status",""))
		_go.text = reason if not reason.is_empty() else "Recruter · %s ducats" % Money.amount(price) if _buy else "Vendre cet employé"
		_go.disabled = not reason.is_empty() or (_buy and not bool(item.affordable))
		return
	_count = mini(_count,int(item.qty))
	var rules: Ruleset = get_node("/root/DataRegistry").ruleset
	for i in _choice.size():
		var qty := int(item.qty) if i == 1 else mini(10,int(item.qty))
		_choice[i].visible = i == 0 or int(item.qty)>10
		_choice_titles[i].text = "%d unités" % qty if i == 0 else "Tout le lot · %s u." % Money.grouped(qty)
		_choice_amounts[i].text = Money.amount(TradeRules.settlement(rules,price*qty).debit)
		_choice_amounts[i].add_theme_color_override("font_color",M.GOLD if qty == _count else M.TEXT)
		_choice[i].accessibility_name = _choice_titles[i].text+" · "+_choice_amounts[i].text+" ducats"
		_choice[i].add_theme_stylebox_override("normal",S.box(M.RAISED if qty == _count else M.CARD,M.GOLD if qty == _count else M.LINE,6,5,0))
	var payment := TradeRules.settlement(rules,price*_count)
	_set_values(payment.gross,"+ "+Money.amount(payment.buyer_fee),payment.debit)
	var room := maxi(int(info.capacity)-int(info.used),0)
	var cash := int(info.cash)
	_go.disabled = room < _count or cash < int(payment.debit)
	_hint.text = "Stock commun plein" if room < _count else "Trésorerie insuffisante" if cash < int(payment.debit) else "Après achat · %s places libres · Solde de %s ducats" % [Money.grouped(room-_count),Money.amount(cash-int(payment.debit))]
	_go.text = "Acheter %s unités" % Money.grouped(_count)

func _set_values(gross: int, fee: String, net: int) -> void:
	var values := [Money.amount(gross),fee,Money.amount(net)+" ducats"]
	for i in values.size():
		_values[i].text = values[i]
		_values[i].tooltip_text = values[i]

func _listing_hours() -> int:
	var registry := get_node_or_null("/root/DataRegistry")
	return int(registry.ruleset.listing_hours()) if registry and registry.ruleset else ListingRules.LISTING_HOURS


func setup(cfg: Dictionary) -> void:
	_cfg = cfg
	_mobile = UiTheme.phone_layout() or UiTheme.narrow_layout()
	_create(str(cfg.title),_px(394,325))
	var goods := bool(cfg.get("market_goods",false))
	var stock := int(cfg.get("qty_max",0))
	var ref := int(cfg.ref_cents)
	var art: Control = ProductPortrait.make(str(cfg.get("product","")),_px(52,43)*D) if goods else EmployeePortrait.make(cfg.get("card",{}),_px(52,43)*D)
	_identity(str(cfg.get("name",cfg.title)),str(cfg.get("subtitle","")),Money.amount(ref)+(" / u." if goods else ""),art)
	var fields := S.row(12)
	_body.add_child(fields)
	if stock>0:
		_qty_edit = _field(fields,"Quantité","Tout",func() -> void:
			_qty_edit.text = str(stock)
			_update_quote())
		_qty_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
		_qty_edit.text = str(stock)
		_qty_edit.text_changed.connect(func(_t: String) -> void: _update_quote())
	_unit_edit = _field(fields,"Prix unitaire en ducats" if goods else "Prix en ducats",str(cfg.get("ref_label","Au cours")),func() -> void:
		_unit_edit.text = Money.amount(ref)
		_update_quote())
	_unit_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	_unit_edit.text = Money.amount(int(cfg.get("current_cents",ref)))
	_unit_edit.text_changed.connect(func(_t: String) -> void: _update_quote())
	var bps := int(get_node("/root/DataRegistry").ruleset.sales.seller_fee_bps) if goods else 0
	_totals(["Montant brut","Frais estimés · %s %%" % _rate(bps),"Net estimé"])
	_add_hint()
	_update_quote()
	if is_instance_valid(_qty_edit):
		_qty_edit.grab_focus.call_deferred()
		_qty_edit.select_all.call_deferred()

func _field(parent: Control, title: String, shortcut: String, cb: Callable) -> LineEdit:
	var v := S.col(3)
	S.expand(v)
	parent.add_child(v)
	v.add_child(_text(title))
	var box := S.panel(Color("#182532"),M.LINE,5,4,2)
	v.add_child(box)
	var row := S.row(4)
	box.add_child(row)
	var edit := LineEdit.new()
	edit.add_theme_font_override("font",M.POPPINS_MEDIUM)
	edit.add_theme_font_size_override("font_size",_px(14,12)*D)
	edit.add_theme_stylebox_override("normal",S.box(Color.TRANSPARENT,Color.TRANSPARENT,4,4,0))
	edit.add_theme_stylebox_override("focus",S.box(Color.TRANSPARENT,M.GOLD,4,4,0))
	edit.expand_to_text_length = false
	edit.accessibility_name = title
	S.expand(edit)
	row.add_child(edit)
	row.add_child(_button(shortcut,cb))
	return edit

func _update_quote() -> void:
	var unit := ProductSheet.parse_cents(_unit_edit.text)
	_count = int(_qty_edit.text) if is_instance_valid(_qty_edit) and _qty_edit.text.is_valid_int() else 0 if is_instance_valid(_qty_edit) else int(_cfg.get("fixed_qty",1))
	var good := _count>0 and (not is_instance_valid(_qty_edit) or _count<=int(_cfg.qty_max)) and unit>=1 and unit<=int(_cfg.ref_cents)*ListingRules.MAX_PRICE_FACTOR
	var gross := unit*_count if good else 0
	var payment := TradeRules.settlement(get_node("/root/DataRegistry").ruleset,gross)
	var fee := int(payment.seller_fee) if bool(_cfg.get("market_goods",false)) else 0
	_set_values(gross,"− "+Money.amount(fee),gross-fee)
	_go.disabled = not good or bool(_cfg.get("full",false))
	_go.text = str(_cfg.get("confirm","Publier l’annonce"))
	_hint.text = "Limite d’annonces atteinte." if bool(_cfg.get("full",false)) else "Quantité ou prix hors limites." if not good else "L’annonce réserve le lot pendant %s. Tu es payé à chaque achat." % GameTime.duration(_listing_hours() * GameTime.HOUR_MS)

func _confirm() -> void:
	if _go.disabled:
		return
	_go.disabled = true
	if not _cfg.is_empty():
		confirmed.emit(ProductSheet.parse_cents(_unit_edit.text),_count)
	else:
		offer_confirmed.emit(_count)
