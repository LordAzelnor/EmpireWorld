extends InfoPanel
## Calendrier quotidien. Toutes les valeurs et actions viennent de l'autorité.
const M := preload("res://empire/ui/screen_modal.gd")

var shell := ScreenModal.new()
var page: String
var selected := -1
var list: ScrollContainer
var _model := {}


func _init(caption: String) -> void:
	super("", false)
	page = caption
	add_child(shell)
	shell.setup(page, "", "", preload("res://empire/ui/daily_calendar.svg"))
	shell._title.add_theme_font_size_override("font_size", M.fs(31))
	shell._title.add_theme_color_override("font_color", M.TEXT)
	shell.set_tabs([], "")
	shell.set_body_padding(16, 8, 16, 8)
	shell.body.add_theme_constant_override("separation", M.r(6))
	shell.closed.connect(closed.emit)


func title_text() -> String:
	return page


## Aucun tirage dans l’aperçu. Les rangs sont ceux qu’autorise le moteur
## pour le lot figé du jour, même si le calendrier vient d’être republié.
static func describe(rs: Ruleset, items: Array) -> Dictionary:
	var groups := {}
	for gift: Dictionary in items:
		var detail := WorldRewards.summary(rs, [gift])
		var title := ""
		match gift.kind:
			"resource": title = "Produits"
			"person": title = "Employés"
			"pack":
				title = "Packs"
				var ranks := EmployeeRules.premium_weights(rs, gift.allowed).keys()
				var n := int(gift.get("qty", 1))
				var count := "%d recrues" % n if n > 1 else "1 recrue"
				if ranks.is_empty():
					detail = "Tirage indisponible"
				elif ranks.size() == 1:
					detail = "%s · rang %s garanti" % [count, ranks[0]]
				else:
					detail = "%s · tirage parmi les rangs %s" % [count, ", ".join(ranks)]
			"ducats", "tokens": title = "Monnaies"
			"xp": title = "Expérience"
			"energy", "full": title = "Énergie"
			"boost": title = "Bonus"
			_: title = "Autres"
		if not groups.has(title):
			groups[title] = []
		groups[title].append(detail)
	var summary := WorldRewards.summary(rs, items)
	var line := "%d cadeaux" % items.size() if items.size() > 1 else ("Pack de recrues" if groups.has("Packs") else summary)
	return {"summary":summary, "line":line, "groups":groups}


func update_view(model: Dictionary) -> void:
	shell.set_wallet(model.cash, model.tokens)
	if _model == model:
		return
	var first_open := _model.is_empty()
	_model = model
	_draw_page()
	if first_open and selected >= 0:
		_focus_day()


func _focus_day() -> void:
	var current := list
	# Attendre la mise en page pour viser l’en-tête, pas la fin d’un grand lot.
	await get_tree().process_frame
	if is_instance_valid(current) and list == current and is_inside_tree():
		var card := current.get_child(0).get_child(selected)
		current.scroll_vertical = int(card.position.y)


func _draw_page() -> void:
	var offset := 0
	if is_instance_valid(list):
		offset = list.scroll_vertical
	shell.clear_body()
	shell.clear_footer()
	_rewards()
	list.set_deferred("scroll_vertical", offset)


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


func _make_list() -> VBoxContainer:
	list = ScrollContainer.new()
	UiTheme.touch_scroll(list)
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	shell.body.add_child(list)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", M.r(10))
	list.add_child(box)
	return box


func _rewards() -> void:
	var top := _row(shell.body)
	_label(top, "Série de %d jour%s" % [_model.streak, "s" if int(_model.streak) > 1 else ""], 17, M.GOLD, "semi", true)
	var days := _make_list()
	if selected < 0 or selected >= _model.days.size():
		selected = _model.current
	for i in _model.days.size():
		var d: Dictionary = _model.days[i]
		var accent: Color = [Color("#8bc5ac"), M.GOLD, M.SOFT][int(d.state)]
		var card := Button.new()
		var title := str(d.get("day","Jour %d" % (i+1)))
		var summary := str(d.get("summary",""))
		card.accessibility_name = "%s · %s · %s" % [title, summary if summary!="" else d.cash,d.label]
		card.custom_minimum_size.y = maxf(UiTheme.tap(), M.r(58))
		card.add_theme_stylebox_override("normal", M.box(M.RAISED if selected == i else M.BAR, accent if i == selected else M.LINE, 8, 14, 2))
		card.pressed.connect(func() -> void:
			selected = i
			_draw_page()
			_focus_day())
		var expanded: bool = selected == i and summary != "" and (d.groups.has("Packs") or d.line != summary)
		var parent := days
		if expanded:
			parent = VBoxContainer.new()
			parent.add_theme_constant_override("separation", M.r(4))
			days.add_child(parent)
		parent.add_child(card)
		var values := _row(card)
		values.mouse_filter = MOUSE_FILTER_IGNORE
		values.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, 0)
		values.offset_left = M.r(16)
		values.offset_right = -M.r(16)
		_label(values, title, 17, accent, "semi", summary=="")
		_label(values, str(d.label), 15, M.SOFT)
		if summary != "":
			var line := _label(values, d.line, 15, M.TEXT, "semi")
			line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var groups: Dictionary = d.groups
			if expanded:
				var panel := PanelContainer.new()
				panel.add_theme_stylebox_override("panel", M.box(M.BODY, M.LINE, 5, 12, 8))
				parent.add_child(panel)
				var stack := VBoxContainer.new()
				stack.add_theme_constant_override("separation", M.r(6))
				panel.add_child(stack)
				for category: String in groups:
					var row := _row(stack)
					row.mouse_filter = MOUSE_FILTER_IGNORE
					var heading := _label(row, category, 15, M.GOLD, "semi")
					heading.custom_minimum_size.x = M.r(110)
					heading.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
					_label(row, "\n".join(groups[category]), 15, M.TEXT, "regular", true)
			continue
		var icon := TextureRect.new()
		icon.texture = M.DUCAT
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = MOUSE_FILTER_IGNORE
		icon.custom_minimum_size.x = M.r(24)
		values.add_child(icon)
		_label(values, "%s · +%d XP%s" % [d.cash, d.xp, " · Énergie pleine" if d.energy else ""], 16, M.TEXT)

	var day: Dictionary = _model.days[selected]
	shell.set_footer_visible(true)
	var caption := "Jour %d · %s · %d XP%s" % [selected + 1, day.cash, day.xp, " · énergie pleine" if day.energy else ""]
	if day.get("summary","")!="":
		caption=str(day.get("day","Jour %d"%(selected+1)))+" · "+str(day.label)
	shell.set_status(_model.error if _model.error != "" else caption)
	var caption_action := ["Déjà récupérée", "Récupérer le jour %d" % (selected + 1), "À venir"][int(day.state)] as String
	var act := "claim"
	if day.has("day"):
		act="daily_retry:"+str(day.day)
		caption_action="Récupérer le lot"
	var claim := shell.add_footer_button(caption_action,"primary",action_pressed.emit.bind(act))
	claim.disabled = day.state != 1 or _model.pending
