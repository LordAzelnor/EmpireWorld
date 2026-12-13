extends Control
## Classement public. Les lignes arrivent déjà triées et numérotées par RankingRules.
signal closed
signal action_pressed(id: String)

const S := preload("res://empire/ui/management_style.gd")
const M := preload("res://empire/ui/screen_modal.gd")
const Ranks := preload("res://empire/ui/rank_banners/bandeau_classement.gd")
const PAGE_SIZE := 32

var metric := ""
var page := 0
var rows: Array = []
var tabs := {}
var players := {}
var scroll := S.scroll()
var list := S.col(1)
var podium := S.row(7)
var foot := S.row(8)
var frame: PanelContainer
var contracts: Button
var locate: Button
var close: Button
var _count := S.label("", 11, M.SOFT)
var _heading := S.label("", 10, M.SOFT)
var _tabs_row := S.row(2)
var _mine := -1
var _origin := -1
var _profile: ModalBackdrop
var _profile_data := {}
var _small: bool
var _tall: bool
var _reduced: bool


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var viewport_size := UiTheme.window_size()
	_small = viewport_size.y < 350
	_tall = viewport_size.y >= 520
	var backdrop := ModalBackdrop.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.dismissed.connect(closed.emit)
	add_child(backdrop)
	frame = S.panel(M.INK, Color("#6f654b"), 9, 1, 1)
	frame.oversampling_with_scale = OVERSAMPLING_WITH_SCALE_ENABLED
	backdrop.panel = frame
	add_child(frame)
	var stack := S.col(0)
	frame.add_child(stack)
	var bar := S.panel(M.BAR, M.LINE, 6, 12, 0 if _small else 3)
	stack.add_child(bar)
	var header := S.row(8)
	bar.add_child(header)
	header.name = "RankingHeader"
	header.custom_minimum_size.y = (60 if _tall else (44 if _small else 50)) * S.D
	var title := S.label("Classement", 22 if _small else 25, M.TEXT, M.PLAYFAIR)
	S.expand(title)
	header.add_child(title)
	contracts = S.button("Mes contrats", action_pressed.emit.bind("contracts"))
	S.header_target(contracts)
	header.add_child(contracts)
	close = S.button("×", closed.emit)
	S.header_target(close)
	close.accessibility_name = "Fermer le classement"
	close.set_meta("tut", "panel_close")
	close.add_theme_font_size_override("font_size", 19 * S.D)
	header.add_child(close)
	var body := S.panel(M.INK, Color.TRANSPARENT, 0, 8 if _small else 14, 5 if _small else 9)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(body)
	var content := S.col(6 if _small else 10)
	body.add_child(content)
	var criteria := S.row(5)
	content.add_child(criteria)
	var switches := S.panel(Color("#172431"), M.LINE, 5, 3, 1)
	criteria.add_child(switches)
	switches.add_child(_tabs_row)
	S.expand(_count)
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	criteria.add_child(_count)
	content.add_child(scroll)
	var ranking := S.col(6)
	S.expand(ranking)
	scroll.add_child(ranking)
	ranking.add_child(podium)
	var right := S.col(2)
	ranking.add_child(right)
	var headings := S.row(6)
	right.add_child(headings)
	var rank := S.label("Rang", 10, M.SOFT)
	rank.custom_minimum_size.x = 36 * S.D
	headings.add_child(rank)
	var who := S.label("Joueur", 10, M.SOFT)
	S.expand(who)
	headings.add_child(who)
	headings.add_child(_heading)
	S.expand(list)
	right.add_child(list)
	var footer := S.panel(Color("#243240"), M.LINE, 3, 12, 1)
	stack.add_child(footer)
	footer.add_child(foot)
	foot.custom_minimum_size.y = 44 * S.D
	var layout := S.layout.bind(self, frame, Vector2(1150, 500))
	resized.connect(layout)
	resized.connect(_resize_cards, CONNECT_DEFERRED)
	frame.minimum_size_changed.connect(layout, CONNECT_DEFERRED)
	layout.call()


func _resize_cards() -> void:
	var dims := UiTheme.window_size()
	var small := dims.y < 350
	var tall := dims.y >= 520
	if small == _small and tall == _tall:
		return
	_small = small
	_tall = tall
	var header := frame.find_child("RankingHeader", true, false) as Control
	header.custom_minimum_size.y = (60 if tall else (44 if small else 50)) * S.D
	if metric.is_empty():
		return
	var before := scroll.scroll_vertical
	var id := _focused_id()
	_build_players()
	_build_footer()
	_focus_loop()
	if _profile == null and players.has(id):
		(players[id] as Button).grab_focus()
	scroll.set_deferred("scroll_vertical", before)


func _ready() -> void:
	var settings := get_node_or_null("/root/GameSettings")
	_reduced = (settings != null and bool(settings.get_value("reduced_motion"))) or (OS.has_feature("web") and bool(JavaScriptBridge.eval("window.matchMedia('(prefers-reduced-motion: reduce)').matches")))


func show_ranking(metrics: Array, current: String, data: Array) -> void:
	if tabs.is_empty():
		var group := ButtonGroup.new()
		for m: Array in metrics:
			var id := str(m[0])
			var title := str(m[1]).replace("'", "’") if id != "enterprise_value" else "Entreprises"
			var b := S.button(title, action_pressed.emit.bind("metric:" + id), "tab")
			b.tooltip_text = str(m[1])
			b.toggle_mode = true
			b.button_group = group
			b.gui_input.connect(_tab_key.bind(id))
			tabs[id] = b
			_tabs_row.add_child(b)
	var changed := metric != current
	if not changed and rows == data:
		return
	var position_before := scroll.scroll_vertical
	var previous_id := _focused_id()
	if changed:
		page = 0
	metric = current
	rows = data
	page = mini(page, _last_page())
	_mine = rows.find_custom(func(r: Dictionary) -> bool: return bool(r.is_player))
	for key: String in tabs:
		var b: Button = tabs[key]
		S.skin(b, "tab")
		b.set_pressed_no_signal(key == metric)
		b.custom_minimum_size.y = (30 if _small else 34) * S.D
		for state in ["normal", "pressed", "hover", "hover_pressed", "focus"]:
			var skin: StyleBoxFlat = b.get_theme_stylebox(state)
			skin.content_margin_left = (9 if _small else 13) * S.D
			skin.content_margin_right = skin.content_margin_left
		if key == metric:
			for state in ["normal", "pressed", "hover", "hover_pressed"]:
				var box: StyleBoxFlat = b.get_theme_stylebox(state)
				box.bg_color = M.RAISED
				box.border_color = M.GOLD
				box.border_width_bottom = 2 * S.D
			for state in ["font_color", "font_focus_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
				b.add_theme_color_override(state, M.GOLD)
	_heading.text = (tabs[metric] as Button).tooltip_text.replace("'", "’")
	_count.text = "%d joueur%s" % [rows.size(), "s" if rows.size() > 1 else ""]
	_build_players()
	_build_footer()
	if changed:
		scroll.scroll_vertical = 0
		if _profile == null:
			(tabs[metric] as Button).grab_focus()
	else:
		scroll.set_deferred("scroll_vertical", position_before)
		if previous_id >= 0 and players.has(previous_id) and _profile == null:
			(players[previous_id] as Button).grab_focus()
	_focus_loop()


func _tab_key(event: InputEvent, id: String) -> void:
	if not event is InputEventKey or not event.pressed:
		return
	var keys := tabs.keys()
	var i := keys.find(id)
	match event.keycode:
		KEY_LEFT: i = posmod(i - 1, keys.size())
		KEY_RIGHT: i = posmod(i + 1, keys.size())
		KEY_HOME: i = 0
		KEY_END: i = keys.size() - 1
		_: return
	accept_event()
	action_pressed.emit("metric:" + str(keys[i]))
	(tabs[keys[i]] as Button).grab_focus()


@warning_ignore("integer_division")
func _last_page() -> int:
	return maxi(0, rows.size() - 4) / PAGE_SIZE


func _build_players() -> void:
	S.clear(podium)
	S.clear(list)
	players.clear()
	if rows.is_empty():
		podium.add_child(S.label("Aucun joueur classé.", 14, M.SOFT))
		return
	for i: int in [1, 0, 2]:
		var slot := MarginContainer.new()
		# La marche fait partie de la hauteur minimale, sans rogner la carte.
		var step := 6 if _tall else 3
		slot.add_theme_constant_override("margin_top", i * step * S.D)
		S.expand(slot, 1.12 if i == 0 else 1.0)
		podium.add_child(slot)
		if i >= rows.size():
			continue
		var b := _player_button(rows[i], true)
		slot.add_child(b)
	if page > 0:
		list.add_child(S.button("Joueurs précédents", _change_page.bind(page - 1)))
	for i in range(3 + page * PAGE_SIZE, mini(rows.size(), 3 + (page + 1) * PAGE_SIZE)):
		list.add_child(_player_button(rows[i], false))
	if page < _last_page():
		list.add_child(S.button("Joueurs suivants", _change_page.bind(page + 1)))
	elif rows.size() <= 3:
		list.add_child(S.label("Tous les joueurs classés sont sur le podium.", 11, M.SOFT, M.POPPINS, true))


func _change_page(next: int) -> void:
	page = clampi(next, 0, _last_page())
	_build_players()
	scroll.scroll_vertical = 0
	_focus_loop()
	if rows.size() > 3:
		(players[int(rows[3 + page * PAGE_SIZE].id)] as Button).grab_focus()


func _label(text: String, px: int, color: Color, font: Font = M.POPPINS, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := S.label(text, px, color, font)
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.horizontal_alignment = align
	return l


func _avatar(row: Dictionary, side: int, accent: Color) -> Control:
	var ring := S.panel(Color("#182531"), accent, side, 1, 1)
	ring.custom_minimum_size = Vector2.ONE * side * S.D
	ring.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ring.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var texture: Texture2D = row.get("avatar_texture")
	if texture:
		var face := S.picture(texture, side - 2)
		var mat := ShaderMaterial.new()
		mat.shader = Ranks.MASQUE
		face.material = mat
		ring.add_child(face)
	else:
		var initials := ""
		for word in str(row.get("company_name", row.name)).split(" ", false):
			initials += word.left(1).to_upper()
			if initials.length() == 2:
				break
		if initials.is_empty():
			initials = str(row.name).left(1).to_upper()
		ring.add_child(_label(initials, maxi(10, side / 3), accent, M.POPPINS_SEMI, HORIZONTAL_ALIGNMENT_CENTER))
	return ring


func _rank_mark(place: int, tier: int) -> Control:
	var side := 20 if _small else 24
	var mark := Control.new()
	mark.custom_minimum_size = Vector2.ONE * side * S.D
	mark.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if tier >= 0:
		var art := S.picture(Ranks.FONDS[tier], side)
		art.stretch_mode = TextureRect.STRETCH_SCALE
		var mat := ShaderMaterial.new()
		mat.shader = Ranks.EFFET
		mat.set_shader_parameter("medal_only", true)
		mat.set_shader_parameter("organic", tier < 3)
		mat.set_shader_parameter("phase", place * 0.43)
		mat.set_shader_parameter("accent", Ranks.LUEURS[tier])
		mat.set_shader_parameter("reduced_motion", _reduced)
		art.material = mat
		mark.add_child(art)
	var number := S.label(str(place), 12, Color.WHITE, M.POPPINS_SEMI)
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mark.add_child(number)
	number.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return mark


func _player_button(row: Dictionary, champion: bool) -> Button:
	var place := int(row.rank)
	var tier := Ranks.tier_for(place)
	var accent: Color = Ranks.ACCENTS[tier] if tier >= 0 else M.SOFT
	var tier_name: String = Ranks.TITRES[tier] if tier >= 0 else ""
	var b := Button.new()
	b.set_meta("rank_id", int(row.id))
	b.accessibility_name = "Voir le profil de %s · Rang %d" % [row.name, place]
	b.accessibility_description = "%s · %s\n%s" % [row.metric_label, row.value_text, row.get("sub_text", "")]
	if str(row.get("points_text", "—")) != "—":
		b.accessibility_description += "\n%s points" % row.points_text
	b.tooltip_text = b.accessibility_name + "\n" + b.accessibility_description
	b.pressed.connect(_open_player.bind(int(row.id)))
	players[int(row.id)] = b
	var fill := M.BODY.lerp(accent, 0.09) if champion else M.INK
	var edge := accent.darkened(0.45) if champion else (M.GOLD_EDGE if row.is_player else M.LINE)
	for state in ["normal", "hover", "pressed", "focus"]:
		var face := S.box(fill if state == "normal" else fill.lightened(0.09), edge if state == "normal" else M.GOLD, 7 if champion else 3)
		if not champion and state == "normal" and not row.is_player:
			face.set_border_width_all(0)
			face.border_width_bottom = S.D
		if state == "focus":
			face.draw_center = false
			face.set_border_width_all(2 * S.D)
		b.add_theme_stylebox_override(state, face)
	var inner: BoxContainer = S.col(2 if _tall else (0 if _small else 1)) if champion else S.row(6)
	b.add_child(inner)
	inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inner.offset_left = 5 * S.D
	inner.offset_right = -5 * S.D
	inner.alignment = BoxContainer.ALIGNMENT_CENTER
	var mark := _rank_mark(place, tier)
	if champion:
		var pad := (7 if _tall else 4) * S.D
		inner.offset_top = pad
		inner.offset_bottom = -pad
		b.add_child(mark)
		mark.position = Vector2(pad, pad)
		if row.is_player:
			var me := S.label("Vous", 10, M.GOLD, M.POPPINS_SEMI)
			b.add_child(me)
			me.set_anchors_preset(Control.PRESET_TOP_RIGHT)
			me.grow_horizontal = Control.GROW_DIRECTION_BEGIN
			me.offset_right = -pad
			me.offset_left = -pad
			me.offset_top = pad
	else:
		inner.add_child(mark)
	var side := (36 if _tall else 29) if not champion else (34 if _small else (46 if _tall else 37))
	if champion and place == 1:
		side += 5
	inner.add_child(_avatar(row, side, accent))
	var identity := inner if champion else S.col(0)
	if not champion:
		b.custom_minimum_size.y = (57 if _tall else 45) * S.D
		S.expand(identity)
		identity.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		inner.add_child(identity)
	var align := HORIZONTAL_ALIGNMENT_CENTER if champion else HORIZONTAL_ALIGNMENT_LEFT
	var tier_label := _label(tier_name if champion else tier_name.capitalize(), 11 if _tall and champion else 9, accent, M.POPPINS, align)
	if champion and not tier_name.is_empty():
		identity.add_child(tier_label)
	else:
		tier_label.visible = not tier_name.is_empty()
	var name_l := _label(str(row.name), 10 if _small else (14 if _tall else 11), M.TEXT, M.POPPINS_SEMI, align)
	if not champion and row.is_player:
		var name_row := S.row(4)
		identity.add_child(name_row)
		S.expand(name_l)
		name_row.add_child(name_l)
		name_row.add_child(S.label("Vous", 9, M.GOLD))
	else:
		identity.add_child(name_l)
	if not champion:
		identity.add_child(tier_label)
	if champion:
		var rule := ColorRect.new()
		rule.color = Color(accent, 0.32)
		rule.custom_minimum_size.y = S.D
		inner.add_child(rule)
	var value := _value_box(row, champion, false)
	inner.add_child(value)
	if champion:
		# Un Button ne reprend pas automatiquement la hauteur de ses enfants.
		b.ready.connect(_fit_card.bind(b, inner), CONNECT_ONE_SHOT)
		inner.minimum_size_changed.connect(_fit_card.bind(b, inner))
	else:
		inner.add_child(S.label("›", 14, M.SOFT))
	for control: Control in b.find_children("*", "Control", true, false):
		control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


func _fit_card(button: Button, content: BoxContainer) -> void:
	button.custom_minimum_size.y = content.get_combined_minimum_size().y + content.offset_top - content.offset_bottom


func _value_box(row: Dictionary, champion: bool, personal: bool) -> BoxContainer:
	var box: BoxContainer = S.row(5) if champion else S.col(0)
	if champion:
		box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var align := HORIZONTAL_ALIGNMENT_CENTER if champion else HORIZONTAL_ALIGNMENT_RIGHT
	var amount: String = str(row.get("amount" if personal else "compact", row.value_text))
	var value := S.label(amount, (23 if _tall else 14) if champion else (14 if _tall else 12), M.GOLD if personal else M.TEXT, M.POPPINS_SEMI)
	value.horizontal_alignment = align
	box.add_child(value)
	var unit := S.label("niveau" if metric == "level" else "ducats", 9, M.SOFT)
	unit.horizontal_alignment = align
	box.add_child(unit)
	if champion and metric == "level":
		unit.text = "Niveau"
		box.move_child(unit, 0)
	box.tooltip_text = str(row.value_text)
	return box


func _build_footer() -> void:
	S.clear(foot)
	if _mine >= 0:
		var me: Dictionary = rows[_mine]
		foot.add_child(_avatar(me, 28, M.SOFT))
		var identity := S.col(0)
		S.expand(identity)
		identity.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		foot.add_child(identity)
		var name_row := S.row(5)
		identity.add_child(name_row)
		var name_l := _label(str(me.name), 12, M.TEXT, M.POPPINS_SEMI)
		name_l.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		name_l.custom_minimum_size.x = minf(170 * S.D, name_l.get_theme_font("font").get_string_size(name_l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12 * S.D).x + S.D)
		name_row.add_child(name_l)
		name_row.add_child(S.label("Vous", 9, M.GOLD))
		var tier := Ranks.tier_for(int(me.rank))
		var detail := "%d%s sur %d" % [me.rank, "ᵉ" if int(me.rank) > 1 else "ᵉʳ", rows.size()]
		if tier >= 0:
			detail += " · " + str(Ranks.TITRES[tier]).capitalize()
		identity.add_child(S.label(detail, 10, M.SOFT))
		foot.add_child(_value_box(me, false, true))
		foot.tooltip_text = "%s · %s" % [me.name, me.value_text]
	else:
		var unavailable := S.label("Position personnelle indisponible", 12, M.SOFT)
		S.expand(unavailable)
		foot.add_child(unavailable)
		foot.tooltip_text = ""
	locate = S.button("Ma position", _locate)
	S.header_target(locate)
	locate.disabled = _mine < 0
	foot.add_child(locate)


func _locate() -> void:
	if _mine < 0:
		return
	@warning_ignore("integer_division")
	var target_page := maxi(0, _mine - 3) / PAGE_SIZE
	if _mine >= 3 and target_page != page:
		_change_page(target_page)
	var target: Button = players[int(rows[_mine].id)]
	target.grab_focus()
	if _mine >= 3:
		scroll.ensure_control_visible.call_deferred(target)


func _open_player(id: int) -> void:
	_origin = id
	action_pressed.emit("player:%d" % id)


func _focused_id() -> int:
	var focus := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	return int(focus.get_meta("rank_id", -1)) if focus != null else -1


func context() -> Dictionary:
	return {"metric":metric, "page":page, "scroll":scroll.scroll_vertical, "focus":_origin if _profile != null else _focused_id()}


func restore(state: Dictionary) -> void:
	_change_page(int(state.page))
	var id := int(state.focus)
	if players.has(id):
		(players[id] as Button).grab_focus()
	else:
		contracts.grab_focus()
	scroll.set_deferred("scroll_vertical", int(state.scroll))


func _focus_loop() -> void:
	var items: Array[Button] = []
	var container: Control = _profile if _profile != null else frame
	for b: Button in container.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and not b.disabled:
			items.append(b)
	for i in items.size():
		var b := items[i]
		b.focus_next = b.get_path_to(items[(i + 1) % items.size()])
		b.focus_previous = b.get_path_to(items[posmod(i - 1, items.size())])


func show_profile(data: Dictionary) -> void:
	if _profile != null and _profile_data == data:
		return
	var initial := _profile == null
	var keep_action := ""
	var keep_scroll := 0
	if not initial:
		var focus := get_viewport().gui_get_focus_owner()
		keep_action = focus.text if focus is Button else ""
		keep_scroll = (_profile.find_child("ProfileScroll", true, false) as ScrollContainer).scroll_vertical
		_remove_profile()
	frame.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	_profile_data = data
	_origin = int(data.get("id", _origin))
	_profile = ModalBackdrop.new()
	_profile.color = Color("#0b1528bb")
	_profile.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_profile.dismissed.connect(action_pressed.emit.bind("ranking_back"))
	add_child(_profile)
	var card := S.panel(M.BAR, M.GOLD_EDGE, 8, 14, 9)
	card.oversampling_with_scale = OVERSAMPLING_WITH_SCALE_ENABLED
	_profile.panel = card
	_profile.add_child(card)
	var stack := S.col(6)
	card.add_child(stack)
	var header := S.row(8)
	stack.add_child(header)
	header.add_child(_avatar({"name":data.title, "company_name":data.company_name, "avatar_texture":data.get("logo")}, 39, M.GOLD))
	var name_l := S.label(data.title, 19, M.TEXT, M.PLAYFAIR, true)
	header.add_child(name_l)
	var back := S.button("×", action_pressed.emit.bind("ranking_back"))
	back.accessibility_name = "Revenir au classement"
	S.header_target(back)
	header.add_child(back)
	var sc := S.scroll()
	sc.name = "ProfileScroll"
	stack.add_child(sc)
	var stats := GridContainer.new()
	stats.columns = 2
	S.expand(stats)
	stats.add_theme_constant_override("h_separation", 6 * S.D)
	stats.add_theme_constant_override("v_separation", 6 * S.D)
	sc.add_child(stats)
	for pair: Array in data.rows:
		var tile := S.panel(M.BODY, M.LINE, 5, 6, 4)
		S.expand(tile)
		stats.add_child(tile)
		var values := S.col(0)
		tile.add_child(values)
		values.add_child(S.label(str(pair[0]), 10, M.SOFT, M.POPPINS, true))
		values.add_child(S.label(str(pair[1]), 13, M.TEXT, M.POPPINS_SEMI, true))
	var actions := S.row(8)
	stack.add_child(actions)
	var next_focus := back
	for spec: Array in data.buttons:
		var action := S.button(str(spec[1]), action_pressed.emit.bind(str(spec[0])))
		S.header_target(action)
		actions.add_child(action)
		if keep_action == action.text:
			next_focus = action
	var layout := S.layout.bind(self, card, Vector2(460, 315))
	_profile.resized.connect(layout)
	card.minimum_size_changed.connect(layout, CONNECT_DEFERRED)
	layout.call()
	sc.set_deferred("scroll_vertical", keep_scroll)
	_focus_loop()
	next_focus.grab_focus()


func _remove_profile() -> void:
	remove_child(_profile)
	_profile.queue_free()
	_profile = null
	_profile_data = {}


func close_profile() -> void:
	if _profile == null:
		return
	_remove_profile()
	frame.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	_focus_loop()
	if players.has(_origin):
		(players[_origin] as Button).grab_focus()
	else:
		(tabs[metric] as Button).grab_focus()
