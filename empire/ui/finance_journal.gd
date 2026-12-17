extends VBoxContainer

const S := preload("res://empire/ui/management_style.gd")
const WindowStyle := preload("res://empire/ui/economy_window.gd")
const M := preload("res://empire/ui/screen_modal.gd")
const GREEN := Color("#83daca")
const RED := Color("#ffa28b")
const MODE_LABELS := {"hand":"Manuelle", "auto":"Automatique", "away":"Hors ligne"}
const PERIODS := [1,-1,5,15,30,90]

var days := 1
var mode := "all"
var flow := "all"
var selected := -1
var entries: Array = []
var _income := 0
var _expenses := 0
var _since := 0
var _more := false
var _generation := 0
var _signature := ""
var _loading := false
var _error := ""
var _state: GameState
var _remote: RemoteAuthority
var _shell: WindowStyle
var _popup: Control
var _receipt: PanelContainer
var _buttons := {}
var _scroll: ScrollContainer
var _day := ""


func setup(shell: WindowStyle) -> void:
	_shell = shell
	size_flags_vertical = SIZE_EXPAND_FILL
	shell.metrics_changed.connect(_layout_changed)
	visibility_changed.connect(func() -> void:
		if not visible:
			close_detail())
	var timer := Timer.new()
	timer.wait_time = 1.0
	timer.autostart = true
	timer.timeout.connect(func() -> void:
		if is_visible_in_tree() and _state != null:
			refresh(_state, _remote))
	shell.add_child(timer)


func _layout_changed() -> void:
	if not is_visible_in_tree():
		return
	var open := is_instance_valid(_popup)
	close_detail()
	_draw_rows()
	if open and _shell.phone:
		_choose(selected, true)


func refresh(st: GameState, remote: RemoteAuthority) -> void:
	_state = st
	_remote = remote
	var now := int(remote.server_time_seconds() if remote else Time.get_unix_time_from_system())
	_day = Time.get_date_string_from_unix_time(now)
	var signature := "%s/%d/%s/%s/%d" % [_day, days, mode, flow, int(st.society.get("cash_sequence", 0))]
	if signature == _signature:
		return
	_signature = signature
	_generation += 1
	_fetch(false)


func _filter(key: String, value: Variant) -> void:
	set(key, value)
	selected = -1
	refresh(_state, _remote)


func _local_page(cursor: Dictionary) -> Dictionary:
	var midnight := Time.get_unix_time_from_datetime_string(_day + "T00:00:00") * 1000
	var lower := midnight - (1 if days == -1 else days - 1) * 86400000
	var upper := midnight + (0 if days == -1 else 1) * 86400000
	var rows := []
	var income := 0
	var expenses := 0
	for row: Dictionary in _state.cash_entries:
		var at := int(row.at_ms)
		if at < lower or at >= upper or (mode != "all" and mode != row.mode and not (mode == "auto" and row.mode == "away")):
			continue
		var net := int(row.net)
		income += maxi(0, net)
		expenses += mini(0, net)
		if (flow == "in" and net < 0) or (flow == "out" and net > 0):
			continue
		if not cursor.is_empty() and (at > int(cursor.at_ms) or (at == int(cursor.at_ms) and int(row.seq) >= int(cursor.seq))):
			continue
		rows.append(row)
	rows.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:
		return int(a.seq) > int(b.seq) if int(a.at_ms) == int(b.at_ms) else int(a.at_ms) > int(b.at_ms))
	return {"entries":rows.slice(0, 50), "more": rows.size() > 50, "income":income, "expenses":expenses, "since_ms": _state.society.get("cash_since_ms", 0)}


func _fetch(append: bool) -> void:
	var ticket := _generation
	_loading = true
	_error = ""
	if not append:
		entries = []
		_more = false
	var cursor: Dictionary = entries.back() if append else {}
	var result := await _remote.cash_transactions(days, mode, flow, cursor) if _remote else _local_page(cursor)
	if ticket != _generation or not is_inside_tree() or is_queued_for_deletion():
		return
	_loading = false
	_error = str(result.get("error", ""))
	if _error.is_empty():
		entries.append_array(result.entries)
		_income = int(result.income)
		_expenses = int(result.expenses)
		_since = int(result.get("since_ms", 0))
		_more = result.more
	_draw_rows()


func _button(text: String, callback: Callable, active := false) -> Button:
	var b := S.button(text, callback, "selected_tab" if active else "tab")
	b.add_theme_font_size_override("font_size", _shell.font_px*S.D)
	b.custom_minimum_size.y = (31 if _shell.tiny else (35 if _shell.phone else 37)) * S.D
	return b


func _field(parent: Control, labels: Array, values: Array, key: String) -> void:
	var opt := OptionButton.new()
	for item: String in labels:
		opt.add_item(item)
	opt.selected = values.find(get(key))
	opt.add_theme_stylebox_override("normal", S.box(Color("#263548"), M.LINE, 5, 9, 3))
	opt.add_theme_font_override("font", M.POPPINS_MEDIUM)
	opt.add_theme_font_size_override("font_size", _shell.font_px * S.D)
	opt.item_selected.connect(func(i: int) -> void: _filter(key, values[i]))
	opt.custom_minimum_size.x = ((135 if key == "mode" else 112) if _shell.phone and not _shell.tiny else (148 if key == "mode" else 120)) * S.D
	opt.accessibility_name = "Période" if key == "days" else "Mode de transaction"
	parent.add_child(opt)


static func _date_fr(iso: String) -> String:
	var months := ["janvier","février","mars","avril","mai","juin","juillet","août","septembre","octobre","novembre","décembre"]
	return "%d %s %s" % [int(iso.substr(8,2)), months[clampi(int(iso.substr(5,2))-1,0,11)], iso.left(4)]


static func _signed(cents: int) -> String:
	return ("+" if cents > 0 else "") + Money.amount(cents)


func _chip(parent: Control, value: String, color: Color) -> Label:
	var label := S.label(value, _shell.font_px, color, M.POPPINS_MEDIUM)
	parent.add_child(label)
	return label


func _draw_rows() -> void:
	var scroll_y := _scroll.scroll_vertical if is_instance_valid(_scroll) else 0
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_receipt = null
	_buttons.clear()
	add_theme_constant_override("separation", _shell.gap * S.D)
	var figures := S.panel(Color("#263548"), M.LINE, 7, 4)
	figures.custom_minimum_size.y = (_shell.font_px * (3 if _shell.phone else 3.6)) * S.D
	add_child(figures)
	var row := S.row(0)
	figures.add_child(row)
	for spec in [["Entrées", _income, GREEN], ["Sorties", _expenses, RED], ["Variation nette", _income+_expenses, M.GOLD]]:
		var group := S.row(6)
		S.expand(group)
		group.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_child(group)
		_chip(group, spec[0], M.TEXT)
		group.add_child(S.picture(M.DUCAT, 16))
		group.add_child(S.label(_signed(spec[1]), _shell.font_px + 2, spec[2], M.POPPINS_SEMI))
	var filters := S.row(6)
	add_child(filters)
	for key: String in ["all","in","out"]:
		var button := _button({"all":"Toutes","in":"Entrées","out":"Sorties"}[key], _filter.bind("flow", key), key == flow)
		button.custom_minimum_size.x = (66 if _shell.phone else 75) * S.D
		filters.add_child(button)
	var stretch := Control.new()
	S.expand(stretch)
	filters.add_child(stretch)
	_field(filters, ["Tous les modes","Automatiques","Hors ligne","Manuelles"], ["all","auto","away","hand"], "mode")
	_field(filters, ["Aujourd’hui","Hier","5 jours","15 jours","30 jours","90 jours"], PERIODS, "days")
	var cols := S.row(_shell.gap+6)
	cols.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(cols)
	_scroll = S.scroll()
	S.expand(_scroll, 1.8)
	cols.add_child(_scroll)
	var list := S.col(0)
	S.expand(list)
	_scroll.add_child(list)
	if _error != "":
		list.add_child(S.label(_error))
		list.add_child(_button("Réessayer", _fetch.bind(not entries.is_empty())))
	if entries.is_empty() and _error.is_empty():
		list.add_child(S.label("Chargement…" if _loading else "Aucune transaction pour ces filtres", _shell.font_px))
		if _since > 0:
			list.add_child(S.label("Journal disponible depuis le " + _date_fr(Time.get_date_string_from_unix_time(_since / 1000)), 11, M.SOFT))
		list.add_child(_button("Réinitialiser les filtres", _reset))
	var previous := ""
	for tx: Dictionary in entries:
		var date := Time.get_date_string_from_unix_time(int(tx.at_ms) / 1000)
		if date != previous:
			var heading := S.panel(Color("#283749"), M.LINE, 4, 9, 3)
			heading.custom_minimum_size.y = (23 if _shell.phone else 30) * S.D
			list.add_child(heading)
			var line := S.row(4)
			heading.add_child(line)
			var name_label := _chip(line, "Aujourd’hui" if date == _day else _date_fr(date), M.TEXT)
			S.expand(name_label)
			_chip(line, "Montant en ducats", M.SOFT)
			previous = date
		_add_row(list, tx)
	if not _more and not entries.is_empty() and _since > 0:
		var period_start := Time.get_unix_time_from_datetime_string(_day+"T00:00:00") - (1 if days == -1 else days-1)*86400
		if _since/1000 > period_start:
			list.add_child(S.label("Journal disponible depuis le " + _date_fr(Time.get_date_string_from_unix_time(_since/1000)),11,M.SOFT))
	if _more:
		list.add_child(_button("Afficher la suite", func() -> void:
			if not _loading:
				_fetch(true)))
	if not _shell.phone and not entries.is_empty():
		_receipt = S.panel(Color("#243344"), M.LINE, 7, 12, 10)
		S.expand(_receipt)
		cols.add_child(_receipt)
	_choose(selected, false)
	_scroll.set_deferred("scroll_vertical", scroll_y)


func _reset() -> void:
	days = 1
	mode = "all"
	_filter("flow", "all")


func _tag(id: String) -> Control:
	var tint := Color("#b7c5d6") if id == "hand" else (GREEN if id == "auto" else Color("#cec4f1"))
	var badge := S.panel(tint.darkened(.78), tint.darkened(.58), 4, 5, 2)
	badge.size_flags_vertical = SIZE_SHRINK_CENTER
	badge.add_child(S.label(("☾ " if id == "away" else "") + MODE_LABELS.get(id,"Manuelle"), _shell.font_px-2, tint, M.POPPINS_MEDIUM))
	return badge


func _art(tx: Dictionary, size_px: int) -> Control:
	var product := str(tx.details.get("product", ""))
	var texture: Texture2D = ParcelArtCatalog.texture(product) if product != "" else null
	var pic := S.panel(Color("#e1e1dc") if texture else M.RAISED, M.LINE, 5, 3, 3)
	pic.size_flags_vertical = SIZE_SHRINK_CENTER
	pic.add_child(S.picture(texture if texture else UiIcon.atlas_texture(UiIcon.Kind.PERSON if tx.reason in ["Salaires","Formation","Recrutement","Cession d’employé"] else UiIcon.Kind.COINS), size_px))
	return pic


func _title(tx: Dictionary) -> String:
	var name := str(tx.reason)
	if tx.details.has("product"):
		name += " · " + str(get_node("/root/DataRegistry").ruleset.product_name(str(tx.details.product)))
	return name


func _add_row(list: Control, tx: Dictionary) -> void:
	var button := Button.new()
	button.custom_minimum_size.y = (43 if _shell.tiny else (50 if _shell.phone else 57)) * S.D
	button.pressed.connect(_choose.bind(int(tx.seq), true))
	button.accessibility_name = "%s · %s · %s" % [_title(tx), tx.source, _signed(int(tx.net))]
	button.tooltip_text = button.accessibility_name
	list.add_child(button)
	_buttons[int(tx.seq)] = button
	var row := S.row(7)
	button.add_child(row)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 8 * S.D
	row.offset_right = -8 * S.D
	var time := Time.get_time_string_from_unix_time(int(tx.at_ms) / 1000).left(5)
	var hour := S.label(time, _shell.font_px-2, M.SOFT)
	hour.custom_minimum_size.x = (45 if _shell.phone else 43) * S.D
	row.add_child(hour)
	row.add_child(_art(tx, 30))
	var desc := S.col(0)
	S.expand(desc)
	row.add_child(desc)
	for spec in [[_title(tx), M.TEXT, M.POPPINS_SEMI], [tx.source, M.SOFT, M.POPPINS]]:
		var lab := S.label(str(spec[0]), _shell.font_px if spec[1] == M.TEXT else _shell.font_px-1, spec[1], spec[2])
		lab.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		desc.add_child(lab)
	desc.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(_tag(tx.mode))
	var money := S.label(_signed(int(tx.net)), _shell.font_px+1, GREEN if int(tx.net)>0 else RED, M.POPPINS_SEMI)
	money.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	money.custom_minimum_size.x = (96 if _shell.phone and not _shell.tiny else 78) * S.D
	row.add_child(money)
	row.add_child(S.label("›", 16, M.GOLD))
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in row.find_children("*","Control",true,false):
		child.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _choose(id: int, clicked: bool) -> void:
	if entries.is_empty():
		return
	var index := entries.find_custom(func(tx: Dictionary) -> bool: return int(tx.seq) == id)
	var tx: Dictionary = entries[maxi(0, index)]
	selected = int(tx.seq)
	for seq: int in _buttons:
		var chosen := not _shell.phone and seq == selected
		var face := S.box(M.RAISED if chosen else Color.TRANSPARENT, M.LINE, 1)
		face.set_border_width_all(0)
		face.border_width_bottom = S.D
		if chosen:
			face.border_width_left = 3*S.D
			face.border_color = M.GOLD_EDGE
		for state: String in ["normal","hover","pressed","focus"]:
			_buttons[seq].add_theme_stylebox_override(state, face)
	if _shell.phone:
		if clicked:
			_show_popup(tx)
	elif is_instance_valid(_receipt):
		for child in _receipt.get_children():
			_receipt.remove_child(child)
			child.queue_free()
		_receipt.add_child(_slip(tx, false))


func _fact(box: Control, key: String, val: String, color := M.TEXT) -> void:
	var row := S.row(6)
	box.add_child(row)
	var title := S.label(key, _shell.font_px - 1, M.SOFT, M.POPPINS, true)
	row.add_child(title)
	var number := S.label(val, _shell.font_px, color, M.POPPINS_SEMI)
	number.tooltip_text = val
	row.add_child(number)


func _slip(tx: Dictionary, compact: bool) -> ScrollContainer:
	var scroll := S.scroll()
	var cols := S.row(14)
	S.expand(cols)
	scroll.add_child(cols)
	var left := S.col(9)
	S.expand(left)
	cols.add_child(left)
	var right := left
	if compact:
		right = S.col(4)
		S.expand(right)
		cols.add_child(right)
	var title := S.row(7)
	left.add_child(title)
	title.add_child(_art(tx, 31))
	var identity := S.col(0)
	S.expand(identity)
	title.add_child(identity)
	identity.add_child(S.label(_title(tx), _shell.font_px+1, M.TEXT, M.POPPINS_SEMI, true))
	identity.add_child(S.label(str(tx.source), _shell.font_px-1, M.SOFT, M.POPPINS, true))
	var date := Time.get_datetime_string_from_unix_time(int(tx.at_ms)/1000,true)
	var stamp := S.row(5)
	left.add_child(stamp)
	var date_label := S.label("%s · %s UTC" % [_date_fr(date.left(10)), date.substr(11,5)], _shell.font_px-1, M.SOFT)
	S.expand(date_label)
	stamp.add_child(date_label)
	stamp.add_child(_tag(tx.mode))
	var details: Dictionary = tx.details
	for person: Dictionary in details.get("employees", []):
		_fact(right, str(person.name), _signed(-int(person.wage))+" d.")
	for k: String in ["qty","unit_cents","gross","fees","bonus","level","parcel_id","skill"]:
		if not details.has(k) or (k == "bonus" and int(details.bonus) == 0) or (k == "gross" and details.has("employees") and int(details.get("bonus",0)) == 0):
			continue
		var labels := {"qty":"Quantité","unit_cents":"Prix unitaire","gross":"Montant brut","fees":"Frais du marché","bonus":"Bonus","level":"Niveau","parcel_id":"Parcelle","skill":"Compétence"}
		var val := str(details[k])
		if k in ["unit_cents","gross","fees","bonus"]:
			val = Money.amount(int(details[k]))+" d."
			if k == "fees":
				val = _signed(-int(details[k]))+" d."
			elif k == "bonus":
				val = _signed(int(details[k]))+" d."
		_fact(right, labels[k], val)
	var net := S.panel(Color("#293b4e"), M.LINE, 5, 7, 7)
	left.add_child(net)
	_fact(net, "Net encaissé" if int(tx.net)>0 else "Net débité", _signed(int(tx.net))+" ducats", GREEN if int(tx.net)>0 else RED)
	_fact(right, "Solde avant", Money.amount(int(tx.before_cents))+" d.")
	_fact(right, "Solde après", Money.amount(int(tx.after_cents))+" d.", M.GOLD)
	return scroll


func close_detail() -> bool:
	if not is_instance_valid(_popup):
		return false
	_popup.hide()
	_popup.queue_free()
	_popup = null
	return true


func _show_popup(tx: Dictionary) -> void:
	close_detail()
	var dim := ModalBackdrop.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color("#07121ed9")
	_shell.add_child(dim)
	_popup = dim
	dim.dismissed.connect(close_detail)
	var frame := S.panel(M.BODY, M.GOLD_EDGE, 8, 1, 1)
	dim.panel = frame
	dim.add_child(frame)
	frame.scale = _shell.frame.scale
	var area := _shell.frame.size
	frame.size = Vector2(minf(570*S.D, area.x-16*S.D), minf(204*S.D,area.y-16*S.D))
	frame.position = _shell.frame.position + (area-frame.size)*frame.scale/2
	var stack := S.col(0)
	frame.add_child(stack)
	var bar := S.panel(M.BAR, M.LINE, 5, 10, 3)
	stack.add_child(bar)
	var header := S.row(7)
	bar.add_child(header)
	header.add_child(UiIcon.make(UiIcon.Kind.CHART, 16*S.D))
	var title := S.label("Détail de la transaction",18,M.TEXT,M.PLAYFAIR)
	S.expand(title)
	header.add_child(title)
	var close := _button("×", close_detail)
	close.custom_minimum_size = Vector2(40,37)*S.D
	close.accessibility_name = "Fermer"
	header.add_child(close)
	var body := S.panel(M.CARD, Color.TRANSPARENT,0,12,8)
	body.size_flags_vertical = SIZE_EXPAND_FILL
	stack.add_child(body)
	body.add_child(_slip(tx,true))
