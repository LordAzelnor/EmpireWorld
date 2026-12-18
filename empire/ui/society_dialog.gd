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
	if first_open and selected >= 0:
		list.ensure_control_visible.call_deferred(list.get_child(0).get_child(selected))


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
	_label(top, "Série de %d jours" % _model.streak, 17, M.GOLD, "semi", true)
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
		card.custom_minimum_size.y = maxf(UiTheme.tap(), M.r(44))
		card.add_theme_stylebox_override("normal", M.box(M.RAISED if selected == i else M.BODY, accent if i == selected else M.LINE, 5, 6, 2))
		card.pressed.connect(func() -> void:
			selected = i
			_draw_page())
		days.add_child(card)
		var values := HBoxContainer.new()
		values.add_theme_constant_override("separation",M.r(14))
		card.add_child(values)
		values.mouse_filter = MOUSE_FILTER_IGNORE
		values.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, M.r(6))
		_label(values, title, 17, accent, "semi", summary=="")
		_label(values, str(d.label), 15, M.SOFT)
		if summary!="":
			var details := _label(values,summary,15,M.TEXT,"regular",true)
			details.mouse_filter=MOUSE_FILTER_IGNORE
			details.resized.connect(func() -> void:
				card.custom_minimum_size.y=maxf(UiTheme.tap(),details.get_minimum_size().y + M.r(16)))
			continue
		var icon := TextureRect.new()
		icon.texture = M.DUCAT
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = MOUSE_FILTER_IGNORE
		icon.custom_minimum_size.x = M.r(21)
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
