extends VBoxContainer
## Sous-vue de Marché. L'horloge ne reconstruit jamais le formulaire.
const Rules = preload("res://empire/core/game/parcel_auction.gd")
const Social = preload("res://empire/ui/social_parcels.gd")
const S = preload("res://empire/ui/management_style.gd")
const M = preload("res://empire/ui/screen_modal.gd")
const D = S.D
const EDGE = Color("#405164")
const CARD = Color("#223041")
const GOLD = Color("#f1cf8c")
const SOFT = Color("#adbdcc")
const DARK = Color("#132031")
const NAMES = {"all":"En cours","bids":"Mes offres","mine":"Mes ventes"}
const RESULTS = {"withdrawn":"Retirée","unsold":"Invendue","cancelled":"Annulée","sold":"Vendue"}

signal requested(kind: String, payload: Dictionary)
var shell: Control
var overlay: Control
var st: GameState
var rs: Ruleset
var parcels := {}
var regions := []
var clock: Callable
var status := "loading"
var mode := "all"
var selected := ""
var browse := true
var query := ""
var draft := ""
var busy := false
var message := ""
var _sale := {}
var _q := {}
var _catalog: VBoxContainer
var _amount: LineEdit
var _submit: Button
var _total: Label
var _left: Label
var _warning: Label
var _dialog: Control
var _scroll: ScrollContainer
var _clock_labels := {}
var _last_second := -1
var _stamp := ""
var _draft_focus := false
var _expired := false
var _phone := false
var _compact := false
var _signature := ""

func setup(parent: Control, window: Control) -> void:
	overlay = parent
	shell = window
	size_flags_vertical = SIZE_EXPAND_FILL
	shell.metrics_changed.connect(_resize, CONNECT_DEFERRED)
	_resize()


func _resize() -> void:
	if not is_inside_tree() or not visible:
		return
	var had_form := is_instance_valid(_amount)
	_phone = shell.phone
	_compact = _phone and shell._target.size.x / shell.frame.scale.x / D < 890
	if had_form and _compact:
		browse = false
	var signature := str([_phone, _compact, shell.font_px, shell.tiny])
	if _signature != signature:
		_signature = signature
		draw()
	if is_instance_valid(_dialog):
		_layout_dialog()
	if is_instance_valid(_amount) and _amount.has_focus() and is_instance_valid(_scroll):
		_scroll.ensure_control_visible.call_deferred(_amount)


func refresh(data: Dictionary) -> void:
	if data.is_empty():
		draw()
		return
	st = data.state
	rs = data.rs
	parcels = data.parcels
	regions = data.regions
	clock = data.clock
	status = data.status
	if not visible:
		return
	# Ne pas perdre le curseur sur une synchronisation sans changement du devis.
	var fingerprint := [st.world_sales, st.cash(), st.level(), st.owned_count(),status,rs.published]
	if mode == "sell":
		fingerprint.append([st.parcel_development,st.buildings,st.employees,StockRules.used(st)])
	var stamp := JSON.stringify(fingerprint).sha256_text()
	if stamp == _stamp:
		return
	_stamp = stamp
	var newer: Dictionary = st.world_sales.get(selected,{})
	if is_instance_valid(_dialog) and (status != "online" or (_sale.get("status") == "ready" and Rules.preview(rs,st,int(_sale.pid)).quote != _sale.quote)):
		dismiss()
		message = "Le lot a changé · vérifie la vente."
	if _sale.get("status") == "open" and not newer.is_empty() and not _sale.mine and not _sale.lead and not busy:
		var updated := Rules.quote(rs,st,parcels[int(newer.pid)],newer)
		if _q.has("minimum") and (updated.reason != _q.reason or updated.minimum != _q.minimum):
			dismiss()
			message = "Devis modifié · vérifie les montants."
	if _sale.get("status") == "open" and not busy and int(newer.get("version",-1)) != int(_sale.version):
		dismiss()
		message = "Nouvelle offre · vérifie le minimum." if newer.get("status") == "open" else "Enchère clôturée."
		if not newer.is_empty() and newer.status != "open":
			mode = "mine" if newer.mine else "bids"
	draw()


func focus_sale(id: String) -> void:
	var item: Dictionary = st.world_sales.get(id,{})
	if item.is_empty():
		choose("all")
		message = "Enchère clôturée ou indisponible."
		draw()
		return
	choose("mine" if item.mine else ("bids" if item.seen else "all"),id)


func choose(group: String, id := "") -> void:
	mode = group
	query = ""
	browse = id.is_empty()
	selected = id
	draft = ""
	message = ""
	draw()


func _pick(id: String) -> void:
	if id != selected:
		draft = ""
	message = ""
	selected = id
	browse = false
	draw()


func back() -> bool:
	if dismiss():
		return true
	if _compact and not browse:
		browse = true
		draw()
		return true
	return false


func _font() -> int:
	return 11 if _phone else clampi(shell.font_px - 1,12,16)


func label(parent: Control, value: String, color := M.TEXT, px := 0, font := M.POPPINS_MEDIUM, wrap := false) -> Label:
	var l := S.label(value,px if px > 0 else _font(),color,font,wrap)
	parent.add_child(l)
	return l


func clip(l: Label) -> Label:
	S.expand(l)
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.tooltip_text = l.text
	return l


func button(parent: Control, caption: String, fn: Callable, role := "action") -> Button:
	var b := S.button(caption,fn,role)
	b.add_theme_font_size_override("font_size",_font()*D)
	b.custom_minimum_size.y = (39 if _phone else 35)*D
	parent.add_child(b)
	return b


func field(parent: Control, hint: String, value: String, numeric := false) -> LineEdit:
	var edit := LineEdit.new()
	edit.placeholder_text = hint
	edit.text = value
	edit.custom_minimum_size.y = (39 if _phone else 37)*D
	edit.add_theme_font_override("font",M.POPPINS_SEMI if numeric else M.POPPINS)
	edit.add_theme_font_size_override("font_size",(_font() + (2 if numeric else 0))*D)
	for key in ["normal","focus"]:
		edit.add_theme_stylebox_override(key,S.box(DARK, GOLD if key == "focus" else EDGE, 5, 9, 2))
	if numeric:
		edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
		edit.max_length = 17
		edit.text_submitted.connect(func(_t): edit.release_focus())
	S.expand(edit)
	parent.add_child(edit)
	return edit


func _now() -> int:
	return int(clock.call()) if clock.is_valid() else 0


func _time(sale: Dictionary) -> String:
	if sale.status == "ready":
		return "Disponible" if sale.reason.is_empty() else "Indisponible"
	if sale.status != "open":
		return "Remportée" if sale.lead and sale.status == "sold" else str(RESULTS.get(sale.status,"Terminée"))
	var seconds := ceili((int(sale.end_ms)-_now()) / 1000.0)
	return "%02d:%02d:%02d" % [seconds/3600, seconds/60%60, seconds%60] if seconds>0 else "Clôturée"


func _timer(parent: Control, sale: Dictionary, small := false) -> void:
	var l := label(parent, _time(sale), SOFT if small else GOLD, _font()-int(small),M.POPPINS_SEMI)
	if sale.status == "open":
		_clock_labels[l] = sale


func _process(_delta: float) -> void:
	if not is_visible_in_tree() or not clock.is_valid():
		return
	var second := _now()/1000
	if second == _last_second:
		return
	_last_second = second
	for l in _clock_labels.keys():
		if is_instance_valid(l):
			l.text = _time(_clock_labels[l])
		else:
			_clock_labels.erase(l)
	if not _expired and _sale.get("status") == "open" and int(_sale.end_ms) <= _now():
		dismiss()
		draw()


func _lots() -> Array:
	var items := []
	if mode == "sell":
		for pid in st.owners:
			var preview := Rules.preview(rs,st,int(pid))
			preview.merge({"id":"p%d" % pid,"status":"ready","mine":true})
			items.append(preview)
	else:
		for sale: Dictionary in st.world_sales.values():
			if (mode == "all" and sale.status == "open") or (mode == "mine" and sale.mine) or (mode == "bids" and sale.seen):
				items.append(sale)
		items.sort_custom(func(a,b):
			if (a.status == "open") != (b.status == "open"):
				return a.status == "open"
			return int(a.end_ms)<int(b.end_ms) if a.status == "open" else int(a.end_ms)>int(b.end_ms))
	return items


func draw() -> void:
	if not visible or not is_instance_valid(shell):
		return
	_phone = shell.phone
	_compact = _phone and shell._target.size.x / shell.frame.scale.x / D < 890
	_draft_focus = is_instance_valid(_amount) and _amount.has_focus()
	S.clear(self)
	_clock_labels.clear()
	_amount = null
	_submit = null
	_sale = {}
	_expired = false
	add_theme_constant_override("separation",(4 if _phone else 9)*D)
	var bar := S.row(4)
	add_child(bar)
	for key: String in NAMES:
		button(bar,NAMES[key],choose.bind(key),"selected_filter" if key==mode else "tab")
	var gap := Control.new()
	S.expand(gap)
	bar.add_child(gap)
	button(bar,"Règles",rules,"tab")
	button(bar,"+  Vendre une parcelle",choose.bind("sell"),"selected_filter" if mode=="sell" else "action")
	if status != "online" or st == null:
		var why := {"loading":"Chargement des enchères…","solo":"Les ventes entre joueurs sont disponibles dans le monde en ligne."}
		label(self,why.get(status,"Connexion interrompue · reprise automatique en cours…"),GOLD,0,M.POPPINS_MEDIUM,true)
		return
	var layout := S.row(8 if _phone else 11)
	layout.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(layout)
	var items := _lots()
	for item: Dictionary in items:
		if item.id == selected:
			_sale = item
	if _sale.is_empty() and not items.is_empty():
		_sale = items[0]
		selected = _sale.id
		draft = ""
	if not _compact or browse or items.is_empty():
		var sidebar := S.col(7)
		layout.add_child(sidebar)
		if _compact:
			S.expand(sidebar)
		else:
			sidebar.custom_minimum_size.x = (shell._target.size.x / shell.frame.scale.x * .285)
		var search := field(sidebar,"Nom, région, numéro…",query)
		var sc := S.scroll()
		sidebar.add_child(sc)
		_catalog = S.col(7)
		S.expand(_catalog)
		sc.add_child(_catalog)
		search.text_changed.connect(func(t): query=t; _list(items))
		_list(items)
	if not _compact or not browse:
		if _sale.is_empty():
			var note := label(layout,message if message != "" else "Aucune parcelle à afficher.",SOFT,0,M.POPPINS_MEDIUM,true)
			note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		else:
			_detail(layout)


func _describe(item: Dictionary) -> Dictionary:
	var p: Dictionary = parcels[int(item.pid)]
	return Social.describe(rs,p,regions[int(p.region)].name,"",item.lot)


func _list(items: Array) -> void:
	S.clear(_catalog)
	for item: Dictionary in items:
		var data := _describe(item)
		if not query.is_empty() and not ("%s %s %s" % [data.title,data.region,item.pid]).to_lower().contains(query.to_lower()):
			continue
		var active: bool = selected == item.id
		var card := Button.new()
		card.name = "Lot_" + str(item.id)
		card.accessibility_name = data.title
		card.custom_minimum_size.y = (84 if _phone else 102)*D
		card.pressed.connect(_pick.bind(item.id))
		for key in ["normal","hover","pressed","focus"]:
			var face := S.box(Color("#324156") if active else CARD,GOLD if active else EDGE,7)
			face.border_width_left = (4 if active else 1)*D
			card.add_theme_stylebox_override(key,face)
		_catalog.add_child(card)
		var row := S.row(8)
		card.add_child(row)
		row.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		row.offset_left = 10*D
		row.offset_right = -6*D
		row.mouse_filter = MOUSE_FILTER_IGNORE
		if not _phone or _compact:
			var board := Social._board(data)
			board.blueprint_background = true
			board.size_flags_horizontal = SIZE_FILL
			board.custom_minimum_size.x = 74*D
			row.add_child(board)
		var meta := S.col(0)
		meta.size_flags_vertical = SIZE_SHRINK_CENTER
		meta.mouse_filter = MOUSE_FILTER_IGNORE
		S.expand(meta)
		row.add_child(meta)
		clip(label(meta,str(data.title).get_slice(" · ",0),M.TEXT,_font()+1,M.POPPINS_SEMI))
		clip(label(meta,"N° %d · Rang %s · Niv. %d" % [item.pid,data.rarity,data.level],SOFT,_font()-1))
		var prices := meta
		if _phone:
			var line := S.row(2)
			meta.add_child(line)
			label(line,"%d bât. ·" % data.buildings.size(),SOFT,_font()-1)
			clip(label(line,data.specialty,SOFT,_font()-1))
			prices = S.col(1)
			prices.size_flags_vertical = SIZE_SHRINK_CENTER
			row.add_child(prices)
		if item.status != "ready":
			label(prices,Money.amount(int(item.bid if item.count else item.start)), GOLD,0,M.POPPINS_SEMI)
		_timer(prices,item,true)
		if _phone:
			for value: Label in prices.get_children():
				value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		for child in card.find_children("*","Control",true,false):
			child.mouse_filter = MOUSE_FILTER_IGNORE
	if _catalog.get_child_count() == 0:
		label(_catalog, "Aucun résultat." if query != "" else "Aucune vente dans cette liste.", SOFT,0,M.POPPINS_MEDIUM,true)


func _detail(parent: Control) -> void:
	var data := _describe(_sale)
	var frame := S.panel(Color("#1a2634"),EDGE,8)
	S.expand(frame)
	parent.add_child(frame)
	var stack := S.col(0)
	frame.add_child(stack)
	var top := S.panel(Color.TRANSPARENT,Color.TRANSPARENT,0,9,5 if _phone else 11)
	stack.add_child(top)
	var head := S.row(7)
	top.add_child(head)
	if _compact:
		button(head,"‹  Liste",func(): browse=true; draw())
	var names := S.col(0)
	S.expand(names)
	head.add_child(names)
	var row := S.row(8)
	names.add_child(row)
	var title := label(row,str(data.title).get_slice(" · ",0),M.TEXT,16 if _phone else 22,M.PLAYFAIR)
	title.clip_text = true
	title.custom_minimum_size.x = minf(title.get_theme_font("font").get_string_size(title.text,HORIZONTAL_ALIGNMENT_LEFT,-1,title.get_theme_font_size("font_size")).x+2*D, (110 if _phone else 270)*D)
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	for badge in ["Rang " + data.rarity,"Niv. %d" % data.level]:
		var tag := S.panel(Color("#383b3c"), M.GOLD_EDGE,4,5,1)
		tag.size_flags_vertical = SIZE_SHRINK_CENTER
		row.add_child(tag)
		label(tag,badge,GOLD,_font()-1)
	clip(label(names,"%s · N° %d · %s" % [data.region,data.id,"Ta parcelle" if _sale.mine else "Vendeur " + _sale.seller_name],SOFT,_font()-1))
	_timer(head,_sale)
	var panels := S.row(0)
	panels.size_flags_vertical = SIZE_EXPAND_FILL
	stack.add_child(panels)
	_preview(_column(panels,1.08,Color("#1a2634")),data)
	var right := _column(panels,1.0,CARD)
	_scroll = right.get_parent() as ScrollContainer
	_form(right)


func _column(parent: Control, weight: float, color: Color) -> VBoxContainer:
	var block := S.panel(color,EDGE,3,8 if _phone else 12,7 if _phone else 12)
	S.expand(block,weight)
	parent.add_child(block)
	var scroll := S.scroll()
	block.add_child(scroll)
	var col := S.col(4 if _phone else 9)
	S.expand(col)
	col.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.add_child(col)
	return col


func _preview(box: Control, data: Dictionary) -> void:
	var p: Dictionary = parcels[int(data.id)]
	var board := Social._board(data)
	board.custom_minimum_size.y = ((92 if shell.tiny else 99) if _phone else clampf(UiTheme.layout_size().y * .227,138,248))*D
	box.add_child(board)
	var tile := S.panel(Color("#172333e0"),M.GOLD_EDGE,4,4,2)
	board.add_child(tile)
	tile.position = Vector2(5,5)*D
	tile.mouse_filter = MOUSE_FILTER_IGNORE
	label(tile,"%s · %s" % [rs.family_name(p.family),data.biome],GOLD,_font()-1)
	var head := S.row(3)
	box.add_child(head)
	clip(label(head,"Bâtiments inclus · %d" % data.buildings.size(),M.TEXT,_font(),M.POPPINS_SEMI))
	var rate := GameState.Land.factor(int(data.level)) - 10000
	var plot_effect := "Parcelle niv. %d · Productivité +%s %%" % [data.level, Money.amount(rate,true)]
	label(box, plot_effect, GOLD, _font()-1, M.POPPINS_MEDIUM, true)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation",4*D)
	grid.add_theme_constant_override("v_separation",(1 if _phone else 3)*D)
	box.add_child(grid)
	for entry: Array in _sale.lot.sites + _sale.lot.pads:
		var kind := str(entry[0])
		var def := rs.building(kind)
		if def.is_empty():
			def = rs.hq_kind(kind)
		var tile_button := Button.new()
		tile_button.name = "Effect_" + kind
		tile_button.flat = true
		tile_button.custom_minimum_size.y = (44 if _phone else 52)*D
		tile_button.clip_contents = true
		tile_button.accessibility_name = str(def.name)
		S.expand(tile_button)
		grid.add_child(tile_button)
		var effect := rs.site_bonus_text(p, str(def.get("family", ""))) if def.has("family") else ""
		var explanation := plot_effect + "\n\n" + (effect if effect != "" else "Aucun bonus de spécialité pour ce bâtiment.")
		tile_button.pressed.connect(_popup.bind(str(def.name), explanation))
		var row := S.row(4)
		tile_button.add_child(row)
		row.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		if not shell.tiny:
			var texture := AtlasTexture.new()
			texture.atlas = board._texture("buildings/"+kind)
			texture.region = ParcelScene.level_frame(int(entry[2]))
			row.add_child(S.picture(texture,24 if _phone else 30))
		var group := S.col(0)
		S.expand(group)
		row.add_child(group)
		clip(label(group,str(def.name),M.TEXT,_font()-1,M.POPPINS_MEDIUM))
		label(group,"Niveau %d" % entry[2],SOFT,_font()-2)
		for child in tile_button.find_children("*","Control",true,false):
			child.mouse_filter = MOUSE_FILTER_IGNORE
	label(box,"Les bâtiments gardent leur niveau. Le personnel et les stocks restent au vendeur.",SOFT,_font()-1,M.POPPINS,true)
	# Conserver le nom complet et les deux effets même sur une fiche étroite.
	var details := PackedStringArray([str(data.title), str(data.specialty)])
	for family in [p.family,p.get("family2","")]:
		var effect := rs.site_bonus_text(p, family)
		if effect != "":
			details.append(effect)
	label(box,"\n".join(details),S.RUN,_font()-1,M.POPPINS_MEDIUM,true)


func _line(box: Control, key: String, value: String, strong := false) -> Label:
	var row := S.row(3)
	box.add_child(row)
	clip(label(row,key,SOFT))
	var result := label(row,value,GOLD if strong else M.TEXT,_font()+int(strong),M.POPPINS_SEMI)
	return result


func _cash(box: Control, cents: int) -> void:
	var row := S.row(6)
	box.add_child(row)
	row.add_child(S.picture(M.DUCAT,21 if _phone else 27))
	clip(label(row,Money.amount(cents),GOLD,16 if _phone else 21,M.POPPINS_SEMI))


func _form(box: Control) -> void:
	var selling: bool = _sale.status == "ready"
	var price := 0 if selling else int(_sale.bid if _sale.count else _sale.start)
	var parcel: Dictionary = parcels[int(_sale.pid)]
	if message != "":
		label(box,message,GOLD,0,M.POPPINS_MEDIUM,true)
	if not selling and _sale.status != "open":
		label(box,_time(_sale),GOLD,17,M.POPPINS_SEMI)
		label(box,_sale.reason,SOFT,0,M.POPPINS_MEDIUM,true)
		if _sale.status == "sold":
			_line(box,"Adjudication",Money.amount(price))
			if _sale.lead:
				_receipt(box,true)
		elif _sale.mine and st.owners.has(int(_sale.pid)) and not st.for_sale(int(_sale.pid)):
			button(box,"Remettre en vente",choose.bind("sell","p%d" % _sale.pid),"gold")
		button(box,"Voir les enchères",choose.bind("all"))
		return
	_expired = not selling and int(_sale.end_ms) <= _now()
	var amount_box := box
	var summary := box
	var split: bool = _phone and not _expired and (selling or (not _sale.mine and not _sale.lead))
	if split:
		var halves := S.row(6)
		box.add_child(halves)
		summary = S.col(4)
		amount_box = S.col(3)
		for part in [summary,amount_box]:
			S.expand(part)
			halves.add_child(part)
	if selling:
		label(summary,"Mettre aux enchères",GOLD,13 if _phone else 18,M.POPPINS_SEMI)
		_q = _sale
	else:
		var row := S.row(3)
		summary.add_child(row)
		clip(label(row,"Meilleure offre" if _sale.count else "Prix de départ",SOFT))
		if not split:
			label(row,"%d offre%s" % [_sale.count,"s" if _sale.count != 1 else ""],GOLD,_font()-1)
		_cash(summary,price)
		if _expired:
			label(box,"Enchère clôturée · règlement en attente.",GOLD,0,M.POPPINS_MEDIUM,true)
			return
		if _sale.mine:
			_line(box,"Prix de départ",Money.amount(int(_sale.start)))
			_line(box,"Gain si vente",Money.amount(price),true)
			if not _sale.count:
				label(box,"Tu peux retirer cette annonce avant la première offre.",SOFT,0,M.POPPINS_MEDIUM,true)
				button(box,"Retirer l’annonce",_withdraw)
			else:
				label(box,"Première offre reçue · vente engagée.",GOLD,0,M.POPPINS_MEDIUM,true)
			return
		if _sale.lead:
			label(box,"Tu es en tête",S.RUN,16,M.POPPINS_SEMI)
			_receipt(box,false)
			return
		_q = Rules.quote(rs,st,parcel,_sale)
	if _q.reason != "":
		label(box,_q.reason,Color("#f2ad92"),0,M.POPPINS_MEDIUM,true)
		if selling:
			_capacity(box)
			if st.for_sale(int(_sale.pid)):
				button(box,"Voir l’annonce",focus_sale.bind(st.sale_on(int(_sale.pid))))
		return
	var initial := rs.parcel_price_cents(str(parcel.rarity)) if selling else int(_q.minimum)
	if draft == "":
		draft = "%d,%02d" % [initial/100,initial%100]
	label(amount_box,("Prix de départ" if selling else "Ton offre") + ("" if split else " · ducats"))
	_amount = field(amount_box,"0,00",draft,true)
	_amount.name = "AuctionAmount"
	if _draft_focus:
		_amount.grab_focus.call_deferred()
		_amount.caret_column = draft.length()
	if selling:
		_line(box,"Durée","%d h réelles" % rs.atelier.bid_hours)
		_capacity(box,not split)
	else:
		_line(box,"Offre minimale",Money.amount(int(_q.minimum)))
	_total = _line(box,"Gain au prix de départ" if selling else "Total à réserver","—",true)
	_left = _line(box,"Solde restant","—") if not selling and not split else null
	_warning = label(box,"",GOLD,0,M.POPPINS_MEDIUM,true)
	var spacer := Control.new()
	spacer.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(spacer)
	_submit = button(box,"Vérifier et publier" if selling else "Enchérir",_confirm,"gold")
	_submit.name = "AuctionSubmit"
	if split:
		if selling:
			label(box,_staff_text(),SOFT,_font()-1,M.POPPINS_MEDIUM,true)
		else:
			_left = _line(box,"Solde restant","—")
			_line(box,"Offres reçues",str(int(_sale.count)))
	_amount.text_changed.connect(_validate)
	_validate(draft)
	var note := "Le lot sera immobilisé. Retrait possible avant la première offre." if selling else "Seule ta mise est bloquée jusqu’à la clôture ou une surenchère."
	if not selling and _sale.seen:
		note = "Offre dépassée · montant intégral remboursé. " + note
	label(box,note,SOFT,_font()-1,M.POPPINS,true)


func _receipt(box: Control, settled: bool) -> void:
	var receipt: Dictionary = st.society.parcel_offers[_sale.id]
	if settled and int(receipt.get("duty", 0)) > 0:
		_line(box,"Supplément historique", Money.amount(int(receipt.duty)))
	_line(box,"Total payé" if settled else "Total réservé",Money.amount(int(receipt.total)),true)


func _capacity(box: Control, people := true) -> void:
	_line(box,"Stock à conserver","%s unités" % Money.grouped(int(_q.used)))
	_line(box,"Capacité après vente","%s unités" % Money.grouped(int(_q.capacity)))
	if people:
		label(box,_staff_text(),SOFT,_font()-1,M.POPPINS_MEDIUM,true)


func _staff_text() -> String:
	var text := "Aucun employé à détacher." if _q.people.is_empty() else "À détacher · " + ", ".join(_q.people)
	if not st.manager_of(st.company_id()).is_empty():
		text += " Le manager reste affecté à l’entreprise."
	return text


func _validate(t: String) -> void:
	draft = t
	var amount := Rules.amount(t)
	var valid := amount > 0 and amount <= Rules.MAX_CENTS
	var reason := ""
	if not valid:
		reason = "Montant positif, deux décimales au plus."
	elif amount < int(_q.get("minimum",1)):
		reason = "Offre inférieure au minimum."
	elif is_instance_valid(_left) and amount > st.cash():
		reason = "Solde insuffisant."
	_total.text = Money.amount(amount) if valid else "—"
	if is_instance_valid(_left):
		_left.text = Money.amount(st.cash()-amount) if valid else "—"
	_warning.text = reason
	_warning.visible = reason != ""
	_submit.disabled = busy or reason != ""


func _confirm() -> void:
	if busy or _submit.disabled:
		return
	_amount.release_focus()
	var cents := Rules.amount(draft)
	var p: Dictionary = parcels[int(_sale.pid)]
	var data := _describe(_sale)
	var content := "%s · N° %d · %d bâtiment(s) inclus avec leurs niveaux.\n" % [p.name,p.id,data.buildings.size()]
	if _sale.status == "ready":
		var kind := "PublishParcelSale"
		var payload := {"parcel_id":int(p.id), "price_cents":cents,"quote":_q.quote,"confirmed":true}
		content += "Prix de départ · %s ducats\nClôture dans %d h réelles, hors prolongation.\n%s\n" % [Money.amount(cents),rs.atelier.bid_hours,_staff_text()]
		content += "Le personnel restera disponible même sans vente. Le stock reste dans ton entreprise. Le lot sera immobilisé. Retrait impossible dès la première offre."
		_popup("Publier l’annonce ?",content,"Publier",_send.bind(kind,payload))
	else:
		var total := cents
		content += "Ton offre · %s\nTotal réservé · %s ducats\nSolde disponible après offre · %s\nTon offre t’engage. Une surenchère libère tes fonds." % [Money.amount(cents),Money.amount(total),Money.amount(st.cash()-total)]
		_popup("Confirmer ton offre ?",content,"Confirmer mon offre",_send.bind("BidParcelSale",Rules.bid_payload(_sale,_q,cents)))


func _withdraw() -> void:
	var payload := {"parcel_id":int(_sale.pid),"sale_id":_sale.id,"version":int(_sale.version)}
	_popup("Retirer la parcelle ?","Les bâtiments seront à nouveau disponibles. Le personnel restera détaché.","Retirer",_send.bind("WithdrawParcelSale",payload))


func rules() -> void:
	if rs == null:
		return
	var cfg := rs.atelier
	_popup("Règles des enchères","Le vendeur fixe le prix de départ. La vente dure %d h réelles. Sans offre, la parcelle redevient disponible.\n\nPour dépasser une offre, ajoute au moins %s %% ou le minimum régional si celui-ci est supérieur. Une surenchère dans les %d dernières minutes ajoute autant de minutes, jusqu’à %d h supplémentaires.\n\nLe prix est commun à tous les joueurs. Seule la mise est réservée. Si tu es dépassé, elle est remboursée. Le vendeur reçoit le montant de la mise gagnante.\n\nLes bâtiments gardent leur niveau. Ni le personnel ni le stock ne changent de propriétaire." % [cfg.bid_hours,Money.amount(int(cfg.bid_increment_bps),true),cfg.bid_extension_minutes,cfg.bid_max_extension_hours])


func _popup(title: String, text: String, action := "", cb := Callable()) -> void:
	dismiss()
	_dialog = Control.new()
	overlay.add_child(_dialog)
	_dialog.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var dim := ModalBackdrop.new()
	_dialog.add_child(dim)
	dim.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	dim.dismissed.connect(dismiss)
	var card := S.panel(CARD,M.GOLD_EDGE,10,14,12)
	_dialog.add_child(card)
	dim.panel = card
	var col := S.col(9)
	card.add_child(col)
	label(col,title,GOLD,19,M.PLAYFAIR)
	var sc := S.scroll()
	col.add_child(sc)
	label(sc,text,M.TEXT,_font()+1,M.POPPINS,true)
	var buttons := S.row(8)
	buttons.alignment = BoxContainer.ALIGNMENT_END
	col.add_child(buttons)
	button(buttons,"Annuler" if action else "Fermer",dismiss)
	if action != "":
		button(buttons,action,cb,"gold")
	_layout_dialog()


func _layout_dialog() -> void:
	var card: Control = _dialog.get_child(1)
	var area := UiTheme.available_rect(overlay.size)
	card.scale = overlay.size / UiTheme.layout_size() / D
	card.size = (area.size / card.scale - Vector2.ONE*10*D).min(Vector2(446,315)*D)
	card.position = area.get_center()-card.size*card.scale*.5


func dismiss() -> bool:
	if not is_instance_valid(_dialog):
		return false
	_dialog.queue_free()
	_dialog = null
	return true


func _send(kind: String, payload: Dictionary) -> void:
	dismiss()
	if busy or status != "online":
		return
	busy = true
	message = "Validation en cours…"
	draw()
	requested.emit(kind,payload)


func finished(kind: String, payload: Dictionary, result: CommandResult) -> void:
	busy = false
	browse = false
	if result.accepted:
		draft = ""
		if kind == "PublishParcelSale":
			mode = "mine"
			selected = st.sale_on(int(payload.parcel_id))
			message = "Annonce publiée."
		elif kind == "WithdrawParcelSale":
			mode = "sell"
			selected = "p%d" % payload.parcel_id
			message = "Annonce retirée."
		else:
			message = "Offre acceptée."
	else:
		message = result.detail if not result.detail.is_empty() else "Action refusée · vérifie le nouveau devis."
	draw()
