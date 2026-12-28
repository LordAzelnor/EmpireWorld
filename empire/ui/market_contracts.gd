extends InfoPanel
signal proposal_requested(payload: Dictionary)

const S := preload("res://empire/ui/management_style.gd")
const M := preload("res://empire/ui/screen_modal.gd")
const W := preload("res://empire/ui/economy_window.gd")
const V := preload("res://empire/ui/economy_detail.gd")
const Ranks := preload("res://empire/ui/rank_banners/bandeau_classement.gd")
var shell := W.new()
var tab := "all"
var selected := -1
var target := {}
var model := {}
var list: ScrollContainer
var overlay: ModalBackdrop
var dialog: PanelContainer
var inputs: GridContainer
var _form_scroll: ScrollContainer
var _compact := false
var _dialog_form := false
var _sending := false
var _submit: Button
var _form_hint: Label

func _init() -> void:
	super("", false)
	add_child(shell)
	shell.setup("Marché","market",{"buy":"Acheter","sell":"Vendre","auctions":"Enchères","contracts":"Contrats"})
	shell.select_tab("contracts")
	shell.tab_requested.connect(func(key: String) -> void:
		if key != "contracts":
			action_pressed.emit("market:" + key))
	shell.closed.connect(closed.emit)
	_compact = V.compact()
	shell.metrics_changed.connect(_spacing)
	shell.metrics_changed.connect(_layout_dialog,CONNECT_DEFERRED)
	_spacing()
	resized.connect(_resize,CONNECT_DEFERRED)

func title_text() -> String:
	return "Contrats"

func update_view(data: Dictionary) -> void:
	if model == data:
		return
	model = data
	shell.update_wallet(int(data.cash),int(data.tokens))
	_draw()

func _spacing() -> void:
	var compact := V.compact()
	shell.body.add_theme_constant_override("separation",0)
	shell._body_margin.add_theme_constant_override("margin_top",(2 if compact else 10) * S.D)
	shell._body_margin.add_theme_constant_override("margin_bottom",(7 if compact else 11) * S.D)

func _resize() -> void:
	if _compact != V.compact():
		_compact = V.compact()
		_draw()
	_layout_dialog()

func _matches(d: Dictionary) -> bool:
	if target.is_empty():
		return true
	if not target.simulated:
		return int(d.get("peer_id",0)) == int(target.id)
	return int(d.get("simulated_id",0)) == int(target.id) or (not d.has("peer_id") and not d.has("simulated_id") and str(d.partner) == str(target.name))

func _draw() -> void:
	if model.is_empty():
		return
	var before := list.scroll_vertical if is_instance_valid(list) else 0
	S.clear(shell.body)
	var bar := S.row(2 if _compact else 8)
	shell.body.add_child(bar)
	bar.custom_minimum_size.y = (36 if _compact else 37) * S.D
	var filtered: Array = model.deals.filter(_matches)
	for pair: Array in [["all","Tous"],["proposed","Propositions"],["active","Actifs"],["ended","Historique"]]:
		var key := str(pair[0])
		var count := filtered.size() if key == "all" else filtered.filter(func(d: Dictionary)->bool: return d.status == key).size()
		var choice := V.choice(str(pair[1]),tab == key,func() -> void:
			tab = key
			list.scroll_vertical = 0
			_draw())
		var badge := S.panel(Color("#38495d"),Color.TRANSPARENT,3,4,0)
		badge.mouse_filter = MOUSE_FILTER_IGNORE
		badge.add_child(V.text(str(count),10,12,M.TEXT,M.POPPINS_SEMI))
		bar.add_child(choice)
		choice.add_child(badge)
		var needed := badge.get_combined_minimum_size()
		var label_w := choice.get_theme_font("font").get_string_size(choice.text,HORIZONTAL_ALIGNMENT_LEFT,-1,choice.get_theme_font_size("font_size")).x
		choice.custom_minimum_size.x = label_w + needed.x + 16 * S.D
		choice.alignment = HORIZONTAL_ALIGNMENT_LEFT
		badge.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		badge.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
		badge.offset_left = -needed.x-4*S.D
		badge.offset_right = -4*S.D
		badge.offset_top = -needed.y/2 - 1.5*S.D   # le soulignement remonte le texte
		badge.offset_bottom = needed.y/2 - 1.5*S.D
	var spacer := Control.new()
	S.expand(spacer)
	bar.add_child(spacer)
	var propose := V.choice("Proposer un contrat" if target.is_empty() else "Proposer à %s" % target.name,false,func() -> void:
		if target.is_empty():
			action_pressed.emit("choose_partner")
		else:
			open_form())
	propose.clip_text = true
	propose.custom_minimum_size.x = mini((195 if _compact else 240),ceili(propose.get_theme_font("font").get_string_size(propose.text, HORIZONTAL_ALIGNMENT_LEFT, -1,propose.get_theme_font_size("font_size")).x / S.D) + 12) * S.D
	propose.tooltip_text = propose.text
	if target.is_empty() and not shell.tiny:
		propose.icon = preload("res://empire/atlas/pictogrammes/people.svg")
		propose.add_theme_constant_override("icon_max_width",15*S.D)
		propose.add_theme_color_override("icon_normal_color",M.GOLD)
		propose.custom_minimum_size.x += 24*S.D
	propose.add_theme_color_override("font_color",M.GOLD)
	bar.add_child(propose)
	if not target.is_empty():
		bar.add_child(V.choice("×",false,func() -> void:
			target = {}
			_draw()))
	V.rule(shell.body)
	var gap := Control.new()
	gap.custom_minimum_size.y = (7 if _compact else 11) * S.D
	shell.body.add_child(gap)
	var layout := V.split(shell.body)
	list = layout.scroll
	var visible_deals: Array = filtered.filter(func(d: Dictionary)->bool: return tab == "all" or d.status == tab)
	var idx := visible_deals.find_custom(func(d: Dictionary)->bool: return int(d.id) == selected)
	if idx < 0:
		idx = 0 if not visible_deals.is_empty() else -1
	selected = int(visible_deals[idx].id) if idx >= 0 else -1
	for d: Dictionary in visible_deals:
		_draw_row(layout.list,d)
	if idx >= 0:
		_draw_detail(layout.right,visible_deals[idx])
	else:
		layout.right.add_child(V.text("Aucun contrat" if target.is_empty() else "Aucun contrat avec %s" % target.name,14,18,M.TEXT,M.PLAYFAIR))
		var hint := V.text("Un contrat livre des marchandises à un autre joueur, ou en reçoit. Touche « Proposer » pour commencer.",12,13,M.SOFT)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		layout.right.add_child(hint)
	list.set_deferred("scroll_vertical",before)

func _badge(d: Dictionary) -> Control:
	var status := str(d.badge)
	var ink := V.POSITIVE if d.status == "active" else (M.GOLD if d.status == "proposed" else M.SOFT)
	var p := S.panel(ink.darkened(0.73),ink.darkened(0.5),4,5,1)
	p.size_flags_horizontal = Control.SIZE_SHRINK_END
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_child(V.text(status,10,12,ink,M.POPPINS_MEDIUM))
	return p

func _draw_row(parent: Control, d: Dictionary) -> void:
	var pair := V.item(parent,int(d.id) == selected,56 if _compact else 82,func() -> void:
		selected = int(d.id)
		_draw())
	var b: Button = pair[0]
	var row: HBoxContainer = pair[1]
	b.tooltip_text = "%s · %s · %s" % [d.partner,d.product_name,d.amount]
	b.accessibility_name = b.tooltip_text
	var icon := S.panel(Color("#e1e0d9"),M.LINE,4,1,1)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	icon.add_child(S.picture(ParcelArtCatalog.texture(str(d.product)),30 if _compact else 40))
	var namebox := S.col(1)
	namebox.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	S.expand(namebox)
	row.add_child(namebox)
	namebox.add_child(V.clipped(V.text(str(d.partner),13,15,M.TEXT,M.POPPINS_SEMI)))
	namebox.add_child(V.clipped(V.text("%s · %d × %s" % ["Vente" if d.seller else "Achat", d.qty,d.product_name],11,13,M.SOFT)))
	var amount := S.col(2)
	amount.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(amount)
	amount.add_child(V.text(d.amount,13,15,V.POSITIVE if d.seller else V.NEGATIVE,M.POPPINS_SEMI))
	amount.add_child(_badge(d))
	row.add_child(V.text("›",11,14,M.SOFT))
	for child: Control in row.find_children("*","Control",true,false):
		child.mouse_filter = MOUSE_FILTER_IGNORE

func _draw_detail(right: Control, d: Dictionary) -> void:
	var sc := S.scroll()
	right.add_child(sc)
	var col := S.col(4 if _compact else 10)
	S.expand(col)
	sc.add_child(col)
	var title := S.row(4)
	col.add_child(title)
	var titles := S.col(0)
	S.expand(titles)
	title.add_child(titles)
	titles.add_child(V.clipped(V.text(d.partner,11,13,M.SOFT)))
	titles.add_child(V.clipped(V.text("%s · %s" % ["Tu vends" if d.seller else "Tu achètes",d.product_name],16,22,M.TEXT,M.PLAYFAIR)))
	title.add_child(_badge(d))
	V.rule(col)
	V.stats(col,d.stats)
	var box := S.panel(Color("#1b2837"),M.LINE,5,7 if _compact else 12,4 if _compact else 10)
	col.add_child(box)
	var amount := S.row(5)
	box.add_child(amount)
	var legend := V.text("Reçu par livraison" if d.seller else "Payé par livraison",11,13,M.SOFT)
	S.expand(legend)
	amount.add_child(legend)
	amount.add_child(V.text(d.amount,14,16,V.POSITIVE if d.seller else V.NEGATIVE,M.POPPINS_SEMI))
	col.add_child(V.text(d.hint,11,13,M.SOFT))
	if not str(model.error).is_empty():
		col.add_child(V.text(model.error,11,13,V.NEGATIVE))
	var actions := S.row(8)
	right.add_child(actions)
	if d.status == "proposed" and d.badge == "Reçue":
		var decline := V.action(actions,"Refuser",func() -> void: confirm_action(d,false))
		var accept := V.action(actions,"Accepter",action_pressed.emit.bind("ans:%d:1"%d.id),true)
		decline.disabled = model.pending.has(int(d.id))
		accept.disabled = decline.disabled
	elif d.status == "active":
		V.action(actions,"Résilier le contrat",func() -> void: confirm_action(d,true)).disabled = model.pending.has(int(d.id))

func close_top() -> bool:
	if not is_instance_valid(overlay):
		return false
	remove_child(overlay)
	overlay.queue_free()
	overlay = null
	dialog = null
	inputs = null
	_form_scroll = null
	_submit = null
	_form_hint = null
	shell.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	return true

func _dialog(caption: String, form: bool) -> VBoxContainer:
	close_top()
	_dialog_form = form
	shell.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	overlay = ModalBackdrop.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(overlay)
	dialog = S.panel(Color("#223040"),M.GOLD_EDGE,10,12 if _compact else 16,6 if _compact else 16)
	dialog.oversampling_with_scale = OVERSAMPLING_WITH_SCALE_ENABLED
	overlay.panel = dialog
	overlay.add_child(dialog)
	overlay.dismissed.connect(close_top)
	var col := S.col(5 if _compact else 10)
	dialog.add_child(col)
	var top := S.row(4)
	col.add_child(top)
	var mark := S.panel(Color("#303e4e"),M.GOLD_EDGE,5,4,4)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(mark)
	var icon := S.picture(preload("res://empire/atlas/pictogrammes/market.svg"),13 if _compact else 15)
	icon.modulate = M.GOLD
	mark.add_child(icon)
	var title := V.text(caption,18,21,M.TEXT,M.PLAYFAIR)
	S.expand(title)
	top.add_child(title)
	var close := S.close(close_top)
	top.add_child(close)
	close.grab_focus()
	V.rule(col)
	_layout_dialog.call_deferred()
	return col

func _layout_dialog() -> void:
	if not is_instance_valid(dialog):
		return
	var area := UiTheme.modal_rect(size)
	var scale_factor := shell.frame.scale
	dialog.scale = scale_factor
	var allowed := area.size / scale_factor
	var width := (710 if _compact and _dialog_form else 580) * S.D
	var height := ((270 if _compact else 435) if _dialog_form else 175) * S.D
	if is_instance_valid(inputs):
		inputs.columns = 4 if _compact else 2
	dialog.size = allowed.min(Vector2(width,height))
	dialog.position = area.get_center() - dialog.size * dialog.scale * 0.5
	var focus := get_viewport().gui_get_focus_owner()
	if is_instance_valid(_form_scroll) and focus is LineEdit and _form_scroll.is_ancestor_of(focus):
		_form_scroll.ensure_control_visible.call_deferred(focus)

func confirm_action(d: Dictionary, cancel: bool) -> void:
	var col := _dialog("Résilier le contrat" if cancel else "Refuser la proposition",false)
	col.add_child(V.text("%s · %s" % [d.partner,d.product_name],14,16))
	var spacer := Control.new()
	V.stretch(spacer)
	col.add_child(spacer)
	var row := S.row(8)
	col.add_child(row)
	V.action(row,"Annuler",close_top)
	V.action(row,"Résilier" if cancel else "Refuser",func() -> void:
		close_top()
		action_pressed.emit(("cancel:%d" if cancel else "ans:%d:0") % d.id),true)

func _options(items: Array) -> OptionButton:
	var option := OptionButton.new()
	option.fit_to_longest_item = false
	option.clip_text = true
	for item: Variant in items:
		option.add_item(str(item))
	_style_input(option)
	return option

func _style_input(node: Control) -> void:
	node.custom_minimum_size.y = (35 if _compact else 39) * S.D
	node.add_theme_font_override("font",M.POPPINS_MEDIUM)
	node.add_theme_font_size_override("font_size",(12 if _compact else 14) * S.D)
	node.add_theme_stylebox_override("normal",S.box(Color("#19293b"),Color("#425771"),5,8,2))
	if node is OptionButton:
		UiTheme.dress_options(node, (12 if _compact else 14) * S.D)

func _field(title: String, node: Control) -> void:
	var col := S.col(2)
	S.expand(col)
	inputs.add_child(col)
	col.add_child(V.text(title,11,14))
	col.add_child(node)

func open_form() -> void:
	if target.is_empty() or model.products.is_empty():
		return
	var col := _dialog("Proposer un contrat",true)
	col.add_theme_constant_override("separation",(6 if _compact else 13) * S.D)
	var sc := S.scroll()
	_form_scroll = sc
	col.add_child(sc)
	var form := S.col(4 if _compact else 10)
	S.expand(form)
	sc.add_child(form)
	var identity := S.row(8)
	form.add_child(identity)
	if target.get("avatar_texture") != null:
		var ring := S.panel(M.BAR,M.GOLD_EDGE,28,1,1)
		ring.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		identity.add_child(ring)
		var portrait := S.picture(target.avatar_texture,32 if _compact else 52)
		var mask := ShaderMaterial.new()
		mask.shader = Ranks.MASQUE
		portrait.material = mask
		ring.add_child(portrait)
	else:
		var avatar := S.panel(M.BAR,M.GOLD_EDGE,27,3,1)
		avatar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		identity.add_child(avatar)
		var initial := V.text(str(target.name).left(1),15,21,M.GOLD)
		initial.custom_minimum_size = Vector2.ONE * (32 if _compact else 49) * S.D
		initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		avatar.add_child(initial)
	var labels := S.col(0)
	S.expand(labels)
	identity.add_child(labels)
	labels.add_child(V.clipped(V.text(str(target.name),17,23,M.TEXT,M.PLAYFAIR)))
	labels.add_child(V.clipped(V.text(str(target.company_name),11,14,M.SOFT)))
	var role := _options(["Je vends","J’achète"])
	role.custom_minimum_size.x = (92 if _compact else 110) * S.D
	identity.add_child(role)
	inputs = GridContainer.new()
	inputs.columns = 4 if _compact else 2
	inputs.add_theme_constant_override("h_separation",6 * S.D)
	inputs.add_theme_constant_override("v_separation",5 * S.D)
	form.add_child(inputs)
	var product := _options(model.products.map(func(p: Dictionary)->String: return p.name))
	_field("Produit",product)
	var freq := _options(["Ponctuelle","Tous les jours","Chaque semaine"])
	freq.select(1)
	_field("Fréquence",freq)
	var qty := LineEdit.new()
	qty.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	qty.text = "1"
	_style_input(qty)
	_field("Quantité par livraison",qty)
	var unit := LineEdit.new()
	unit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	_style_input(unit)
	_field("Prix unitaire en ducats",unit)
	var summary := S.panel(Color("#1b2938"),M.LINE,5,8,3 if _compact else 9)
	form.add_child(summary)
	var summary_row := S.row(4)
	summary.add_child(summary_row)
	var text := V.clipped(V.text("",11,13,M.SOFT))
	S.expand(text)
	summary_row.add_child(text)
	var total := V.text("",13,15,V.POSITIVE,M.POPPINS_SEMI)
	summary_row.add_child(total)
	_form_hint = V.clipped(V.text(("Première livraison si %s accepte. Aucun transfert à l’envoi." if not target.simulated else "%s évaluera le prix et les ressources à l’envoi.") % target.name,11,13,M.SOFT))
	form.add_child(_form_hint)
	var actions := S.row(9)
	col.add_child(actions)
	V.action(actions,"Annuler",close_top)
	var submit := V.action(actions,"Envoyer la proposition",func() -> void:
		var p: Dictionary = model.products[product.selected]
		var payload := {"role":"seller" if role.selected == 0 else "buyer","product":p.id,"qty":int(qty.text),"unit_cents":_cents(unit.text),"recurrence":["once","daily","weekly"][freq.selected]}
		if target.simulated:
			payload.merge({"partner":target.name,"simulated_id":target.id})
		else:
			payload.partner_id = target.id
		_sending = true
		_submit.disabled = true
		proposal_requested.emit(payload),true)
	_submit = submit
	var update := func(_change: Variant = null) -> void:
		var p: Dictionary = model.products[product.selected]
		var q := int(qty.text) if qty.text.is_valid_int() and qty.text.length() <= 15 else 0
		var cents := _cents(unit.text)
		submit.disabled = _sending or q <= 0 or cents <= 0 or cents > int(p.price) * ListingRules.MAX_PRICE_FACTOR or q > 9007199254740991 / maxi(1,cents)
		text.text = "Stock · %d u.   ·   Cours · %s d." % [p.stock,Money.amount(p.price)]
		total.text = "%s%s d. / livraison" % ["+" if role.selected == 0 else "−",Money.amount(q*cents) if not submit.disabled else "—"]
		total.add_theme_color_override("font_color",V.POSITIVE if role.selected == 0 else V.NEGATIVE)
	var choose := func(index: int) -> void:
		unit.text = ("%.2f" % (int(model.products[index].price) / 100.0)).replace(".",",")
		update.call()
	product.item_selected.connect(choose)
	role.item_selected.connect(update)
	qty.text_changed.connect(update)
	unit.text_changed.connect(update)
	choose.call(0)
	_layout_dialog.call_deferred()

func proposal_completed(accepted: bool, error: String) -> void:
	_sending = false
	if not is_instance_valid(_submit):
		return
	if accepted:
		close_top()
	else:
		_form_hint.text = error
		_form_hint.tooltip_text = error
		_form_hint.add_theme_color_override("font_color",V.NEGATIVE)
		_submit.disabled = false


func _cents(value: String) -> int:
	var parts := value.strip_edges().replace(",",".").split(".")
	if parts.size() > 2 or not parts[0].is_valid_int() or parts[0].length() > 10:
		return 0
	var minor := ""
	if parts.size() == 2:
		minor = parts[1]
		if minor.length() > 2 or (not minor.is_empty() and not minor.is_valid_int()) or minor.contains("-") or minor.contains("+"):
			return 0
	return int(parts[0]) * 100 + int(minor.rpad(2,"0"))
