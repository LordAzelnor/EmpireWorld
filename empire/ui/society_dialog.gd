extends InfoPanel
## Contrats et calendrier quotidien. Toutes les valeurs et actions viennent de l'autorité.
const M := preload("res://empire/ui/screen_modal.gd")

var shell := ScreenModal.new()
var page: String
var tab := "proposed"
var help_open := false
var expanded := {}
var selected := -1
var list: ScrollContainer
var _model := {}


func _init(caption: String) -> void:
	super("", false)
	page = caption
	add_child(shell)
	shell.setup(page, "", "", null)
	shell._title.add_theme_font_size_override("font_size", M.fs(31))
	shell._title.add_theme_color_override("font_color", M.TEXT)
	shell.set_tabs([], "")
	shell.set_body_padding(16, 8, 16, 8)
	shell.body.add_theme_constant_override("separation", M.r(6))
	shell.closed.connect(closed.emit)


func title_text() -> String:
	return page


func update_view(model: Dictionary) -> void:
	shell.set_wallet(model.cash, model.tokens)
	if _model == model:
		return
	var first_open := _model.is_empty()
	_model = model
	_draw_page()
	if first_open and page != "Contrats" and selected >= 0:
		list.ensure_control_visible.call_deferred(list.get_child(0).get_child(selected))


func _draw_page() -> void:
	var offset := 0
	if is_instance_valid(list):
		offset = list.scroll_horizontal if page != "Contrats" else list.scroll_vertical
	shell.clear_body()
	shell.clear_footer()
	if page == "Contrats":
		_contracts()
	else:
		_rewards()
	if page == "Contrats":
		list.set_deferred("scroll_vertical", offset)
	else:
		list.set_deferred("scroll_horizontal", offset)


func _row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", M.r(10))
	parent.add_child(row)
	return row


func _label(parent: Control, value: String, px: int = 17, color: Color = M.TEXT, weight: String = "regular", expand: bool = false) -> Label:
	var label := M.text(value, px, color, weight)
	if expand:
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label


func _button(parent: Control, value: String, cb: Callable, primary := false) -> Button:
	var btn := Button.new()
	btn.text = value
	btn.custom_minimum_size = Vector2(M.rc(44), M.rc(44))
	M.style_button(btn, "primary" if primary else "secondary", 16)
	btn.pressed.connect(cb)
	parent.add_child(btn)
	return btn


func _make_list(horizontal: bool) -> BoxContainer:
	list = ScrollContainer.new()
	UiTheme.touch_scroll(list)
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if horizontal else ScrollContainer.SCROLL_MODE_DISABLED
	list.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED if horizontal else ScrollContainer.SCROLL_MODE_AUTO
	shell.body.add_child(list)
	var box: BoxContainer = HBoxContainer.new() if horizontal else VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", M.r(10))
	list.add_child(box)
	return box


func _contracts() -> void:
	var bar := _row(shell.body)
	var sections: Array = _model.sections
	for item: Array in [["proposed", "Propositions"], ["active", "Actifs"], ["ended", "Historique"]]:
		var count := 0
		for s: Dictionary in sections:
			if s.get("status", "") == item[0]:
				count += 1
		if count == 0 and item[0] == "ended" and tab != "ended":
			continue
		var choice := _button(bar, "%s · %d" % [item[1], count], func() -> void:
			tab = item[0]
			list.scroll_vertical = 0
			_draw_page(), tab == item[0])
		if tab == item[0]:
			M.style_selected(choice)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)
	_button(bar, "Comment ça marche", func() -> void:
		help_open = not help_open
		_draw_page(), help_open)
	var cards := _make_list(false)
	if help_open:
		for pair: Array in sections[0].rows:
			_label(cards, "%s · %s" % pair, 17, M.SOFT, "regular", true)
	var count := 0
	for s: Dictionary in sections:
		if s.get("status", "") == tab:
			_deal(cards, s)
			count += 1
	if count == 0:
		_label(cards, {"proposed":"Aucune proposition en attente.", "active":"Aucun contrat actif.", "ended":"Aucun contrat terminé."}[tab], 20, M.SOFT)
	shell.set_footer_visible(true)
	shell.compact_note(_model.error if _model.error != "" else "Première livraison à l’acceptation, puis à chaque échéance.", M.ORANGE if _model.error != "" else M.SOFT)


func _deal(parent: Control, data: Dictionary) -> void:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", M.box(M.BAR, M.LINE, 10, 14, 8))
	parent.add_child(card)
	var v := VBoxContainer.new()
	card.add_child(v)
	var head := _row(v)
	var initials := ""
	for word: String in str(data.partner).split(" ", false):
		if initials.length() < 2:
			initials += word.left(1).to_upper()
	var mark := PanelContainer.new()
	mark.add_theme_stylebox_override("panel", M.box(M.RAISED, M.GOLD_EDGE, 7, 6, 3))
	head.add_child(mark)
	_label(mark, initials, 23, M.GOLD, "serif")
	var company := VBoxContainer.new()
	company.add_theme_constant_override("separation", 0)
	company.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(company)
	_label(company, str(data.partner), 20, M.TEXT, "semi", true)
	_label(company, {"proposed":"Proposition de contrat", "active":"Contrat actif", "ended":"Contrat terminé"}[tab], 15, M.SOFT)
	var badge := PanelContainer.new()
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var accent := Color("#a7d6bc") if data.seller else M.GOLD
	badge.add_theme_stylebox_override("panel", M.box(M.BODY, accent.darkened(0.45), 5, 8, 3))
	head.add_child(badge)
	_label(badge, "Vous vendez" if data.seller else "Vous achetez", 16, accent, "medium")
	v.add_child(M.rule())
	var body_row := _row(v)
	var rows: Array = data.rows
	var name_label := M.text(rows[2][1], 19, M.TEXT, "semi")
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body_row.add_theme_constant_override("separation", M.r(12))
	var description := VBoxContainer.new()
	description.alignment = BoxContainer.ALIGNMENT_CENTER
	description.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_row.add_child(description)
	description.add_child(ProductPortrait.caption(data.pid, name_label, M.r(40)))
	_label(description, rows[1][1], 16, M.SOFT, "regular", true)
	for item: Array in [["Prix unitaire", data.unit, data.delta], ["Vous recevez" if data.seller else "Vous payez", data.amount, "par livraison"]]:
		var col := VBoxContainer.new()
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		body_row.add_child(col)
		_label(col, item[0], 15, M.SOFT)
		_label(col, item[1], 21, M.TEXT if item[0] == "Prix unitaire" else accent, "semi", true)
		_label(col, item[2], 15, M.SOFT, "regular", true)
	var commands := VBoxContainer.new()
	body_row.add_child(commands)
	var detail: bool = expanded.has(data.id)
	if tab != "proposed":
		_button(commands, "Masquer" if detail else "Voir le contrat", func() -> void:
			if detail:
				expanded.erase(data.id)
			else:
				expanded[data.id] = true
			_draw_page())
	if tab == "proposed" or detail:
		for a: Array in data.get("buttons", []):
			var button := _button(commands, a[1], func() -> void: action_pressed.emit(a[0]), str(a[0]).ends_with(":1"))
			button.disabled = _model.pending.has(data.id)
	v.add_child(M.rule())
	if tab == "proposed":
		var schedule := _row(v)
		_label(schedule, "À l’acceptation" if data.once else "À l’acceptation, puis selon la récurrence", 15, M.SOFT, "regular", true)
		if data.seller:
			_label(schedule, "%s · %s" % rows[5], 15, M.SOFT)
	for idx in range(5, rows.size()):
		if detail or rows[idx][0] == "Prochaine livraison":
			_label(v, "%s · %s" % rows[idx], 15, M.SOFT, "regular", true)


func _rewards() -> void:
	var top := _row(shell.body)
	_label(top, "Chaque jour, votre empire grandit.", 17, M.SOFT, "medium", true)
	_label(top, "Série · %d" % _model.streak, 18, M.GOLD, "semi")
	var days := _make_list(true)
	if selected < 0 or selected >= _model.days.size():
		selected = _model.current
	for i in _model.days.size():
		var d: Dictionary = _model.days[i]
		var accent: Color = [Color("#8bc5ac"), M.GOLD, M.SOFT][int(d.state)]
		var card := Button.new()
		card.accessibility_name = "Jour %d · %s · %s" % [i + 1, d.cash, d.label]
		card.custom_minimum_size.x = maxi(UiTheme.sp(133), M.r(178))
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("normal", M.box(M.RAISED if selected == i else M.BAR, accent if selected == i or d.state == 1 else M.LINE, 10, 8, 6))
		for state: String in ["pressed", "hover", "focus"]:
			card.add_theme_stylebox_override(state, M.box(M.RAISED, M.GOLD_EDGE, 10, 8, 6))
		card.pressed.connect(func() -> void:
			selected = i
			_draw_page())
		days.size_flags_vertical = Control.SIZE_EXPAND_FILL
		days.add_child(card)
		# Container minimum propagates to the button; its margins leave the full card tappable.
		var v := VBoxContainer.new()
		v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		v.offset_left = M.r(10)
		v.offset_right = -M.r(10)
		v.offset_top = M.r(12)
		v.offset_bottom = -M.r(8)
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(v)
		var day_label := _label(v, "Jour %d" % (i + 1), 19, accent, "semi")
		day_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		var icon := TextureRect.new()
		icon.texture = M.DUCAT
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.custom_minimum_size.y = M.r(64)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(icon)
		for value: String in [str(d.cash), "+%d XP" % d.xp, "Énergie pleine" if d.energy else ""]:
			if value != "":
				var l := _label(v, value, 21 if value == d.cash else 16, M.TEXT, "semi" if value == d.cash else "regular")
				l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var spacer := Control.new()
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
		v.add_child(spacer)
		v.add_child(M.rule())
		var state := _label(v, str(d.label), 17, accent)
		state.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		card.custom_minimum_size.y = v.get_combined_minimum_size().y + M.r(20)

	var day: Dictionary = _model.days[selected]
	shell.set_footer_visible(true)
	var caption := "Jour %d · %s · %d XP%s" % [selected + 1, day.cash, day.xp, " · énergie pleine" if day.energy else ""]
	shell.set_status(_model.error if _model.error != "" else caption)
	var caption_action := ["Déjà récupérée", "Récupérer le jour %d" % (selected + 1), "À venir"][int(day.state)] as String
	var claim := shell.add_footer_button(caption_action, "primary", func() -> void: action_pressed.emit("claim"))
	claim.disabled = day.state != 1 or _model.pending
