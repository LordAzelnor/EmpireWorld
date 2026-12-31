class_name ChatDock
extends Control
## Couche indépendante des vues de gestion : leur sélection et leur défilement sont conservés.
signal unread_changed(count: int)
signal threads_changed(threads: Array)

const PHONE_TAB_WIDTH := 72
const PHONE_TAB_HEIGHT := 50
const PHONE_TAB_CENTER := 134
const TAB_WIDTH := 1.05    # languette : moins large qu'avant (1,25) …
const TAB_HEIGHT := 1.4     # … et un peu plus haute (1,25)

var remote: RemoteAuthority
var _tab := Button.new()
var _mention_badge: Label
var _mention_revision := 0
var _drawer := PanelContainer.new()
var _tab_general: Button
var _tab_private: Button
var _general_holder: VBoxContainer
var _private_holder: VBoxContainer
var _page := "general"
var _thread: ChatThread
var _global: ChatThread
var _inbox_scroll: ScrollContainer
var _inbox_y := 0
var _list: VBoxContainer
var _threads: Array = []
var _drafts: Dictionary = {}
var _open := false
var _slide := 0.0
var _tween: Tween
var _pending := false
var _refreshing := false
var _generation := 0
var _global_seen := 0
var _global_last := 0
var _inbox_error := ""
var _layout_key := Rect2()
var _layout_unit := 0.0
var _layout_canvas := Vector2.ZERO
var _layout_in := 0.0
var _unread_total := 0
var _header: PanelContainer
var _heading: Label
var _status: Label
var _status_dot: Label
var _pages: HBoxContainer
var _sharp := false
var _global_dot: Panel
var _parcel_mode := false
var _map_context := true   # la languette n'existe que sur le monde et les régions (main.gd la masque ailleurs)
var _tab_symbols := HBoxContainer.new()

func setup(authority: RemoteAuthority) -> void:
	remote = authority
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(_drawer)
	_drawer.mouse_filter = MOUSE_FILTER_STOP
	_drawer.oversampling_with_scale = OVERSAMPLING_WITH_SCALE_ENABLED
	_drawer.scale = Vector2.ONE * _canvas_units_per_pixel()
	_drawer.add_theme_stylebox_override("panel", UiNight.frame(1.0, true, 6, 6, 7))
	_drawer.hide()
	_build_drawer()
	var mobile := UiTheme.phone_layout() and UiTheme.window_size().aspect() > 1
	var tab_ink := ChatSkin.TAB_ENTRY if mobile else ChatSkin.TAB_GOLD
	ChatSkin.tab_face(_tab, Color("#efce87") if mobile else Color("#203e57"), tab_ink)
	_tab.custom_minimum_size = tab_target()
	_tab.tooltip_text = "Tchat global"
	_tab.accessibility_name = "Tchat global"
	for state: String in ["normal", "hover", "pressed"]:
		var shape := _tab.get_theme_stylebox(state) as StyleBoxFlat
		shape.set_corner_radius_all(UiTheme.sp(16))
		shape.corner_radius_top_left = 0
		shape.corner_radius_bottom_left = 0
		shape.border_color = Color("#ffdf9a") if mobile else ChatSkin.TAB_GOLD
		shape.set_border_width_all(1)
	var symbols := _tab_symbols
	symbols.mouse_filter = MOUSE_FILTER_IGNORE
	symbols.add_theme_constant_override("separation", UiTheme.sp(5))
	_tab.add_child(symbols)
	symbols.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	symbols.alignment = BoxContainer.ALIGNMENT_CENTER
	for glyph: ChatSkin.Glyph in [ChatSkin.Glyph.CHAT, ChatSkin.Glyph.NEXT]:
		var pic := TextureRect.new()
		var side := UiTheme.fs(36, 27) if glyph == ChatSkin.Glyph.CHAT else UiTheme.fs(17, 13)
		pic.custom_minimum_size = Vector2(side, side)
		pic.size_flags_vertical = SIZE_SHRINK_CENTER
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.texture = ChatSkin.icon(glyph)
		pic.modulate = tab_ink
		pic.mouse_filter = MOUSE_FILTER_IGNORE
		symbols.add_child(pic)
	_global_dot = Panel.new()
	_global_dot.mouse_filter = MOUSE_FILTER_IGNORE
	_global_dot.add_theme_stylebox_override("panel", ChatSkin.box(UiTheme.RED if mobile else ChatSkin.TAB_GOLD, 8))
	_tab.add_child(_global_dot)
	_global_dot.set_anchors_and_offsets_preset(PRESET_TOP_RIGHT)
	_global_dot.offset_left = -UiTheme.sp(13)
	_global_dot.offset_right = -UiTheme.sp(5)
	_global_dot.offset_top = UiTheme.sp(5)
	_global_dot.offset_bottom = UiTheme.sp(13)
	_mention_badge = UiTheme.a_label("@", UiTheme.fs(20, 13), ChatSkin.TAB_GOLD if mobile else ChatSkin.TAB_PAPER, true)
	_mention_badge.name = "MentionBadge"
	_mention_badge.add_theme_stylebox_override("normal", ChatSkin.box(ChatSkin.TAB_ENTRY if mobile else ChatSkin.TAB_GOLD, 10, 4))
	_tab.add_child(_mention_badge)
	_mention_badge.set_anchors_and_offsets_preset(PRESET_TOP_RIGHT)
	_mention_badge.grow_horizontal = GROW_DIRECTION_BEGIN
	_mention_badge.hide()
	_tab.pressed.connect(func() -> void:
		if _open:
			_toggle(false)
		else:
			_show_page("general")
			_toggle(true))
	add_child(_tab)
	_update_tab()
	if remote != null:
		remote.status_changed.connect(_display_status)
		remote.chat_event.connect(_event)
		remote.chat_connected.connect(_connected)
		remote.blocks_changed.connect(_blocks_changed)
		_connected()

func _refresh_mentions() -> void:
	_mention_revision += 1
	var revision := _mention_revision
	var result := await remote.chat_request("mentions")
	if revision == _mention_revision and not result.has("error"):
		_set_mentioned(bool(result.unread))

func _set_mentioned(unread: bool) -> void:
	_mention_badge.visible = unread
	_update_tab()
	_tab.accessibility_name = "Tchat global · mention non lue" if unread else "Tchat global"

func _connected() -> void:
	_refresh_mentions()
	refresh_inbox()
	var gen := _generation
	var r := await remote.chat_request("global")
	if gen == _generation and not r.has("error") and not r.messages.is_empty():
		_global_last = maxi(_global_last, int(r.messages.back().id))
		_update_tab()

## Blocage ou déblocage : les fils ouverts sont relus, la conversation privée d'un joueur bloqué se ferme.
func _blocks_changed() -> void:
	if not visible:
		return
	if is_instance_valid(_global):
		_general_holder.remove_child(_global)
		_global.queue_free()
		_global = null
		_ensure_global()
	if is_instance_valid(_thread) and remote.blocked.has(int(_thread.channel)):
		_show_inbox()
	_refresh_mentions()
	refresh_inbox()


func _event(event: Dictionary) -> void:
	if not visible:
		return
	if event.type in ["chat_mentions_read", "chat_removed"]:
		if is_instance_valid(_global):
			_global.receive(event)
		_refresh_mentions()
		return
	if event.type == "chat_message" and event.message.recipient_id == null:
		if bool(event.message.get("mention_unread", false)):
			_set_mentioned(true)
			_refresh_mentions()
		_global_last = maxi(_global_last, int(event.message.id))
		if _open and _page == "general":
			_global_seen = _global_last
		_update_tab()
		if is_instance_valid(_global):
			_global.receive(event)
		return
	if is_instance_valid(_thread):
		_thread.receive(event)
	refresh_inbox()

## Vrai quand la carte (monde ou région) est seule à l'écran : sinon la languette est masquée, le tiroir reste utilisable.
func set_map_context(on: bool) -> void:
	if _map_context == on:
		return
	_map_context = on
	if not on and _open and _page == "general" and UiTheme.phone_layout():
		_toggle(false)
	_update_tab()


func _update_tab() -> void:
	_tab.visible = not _open and _map_context
	_global_dot.visible = _global_last > _global_seen and not _mention_badge.visible
	if _tab_general != null:
		var fresh: bool = _page != "general" and _global_last > _global_seen
		_tab_general.text = "Général" + ("  •" if fresh else "")
		_tab_general.accessibility_name = "Discussion générale" + (", nouveaux messages" if fresh else "")

func refresh_inbox() -> void:
	if remote == null or not visible:
		return
	if _refreshing:
		_pending = true
		return
	var gen := _generation
	_refreshing = true
	while true:
		_pending = false
		var r := await remote.chat_request("inbox")
		if gen != _generation or not is_inside_tree():
			return
		_inbox_error = str(r.get("error", ""))
		if not r.has("error"):
			_threads = r.threads
			_unread_total = int(r.total)
			_style_tabs()
			unread_changed.emit(_unread_total)
			threads_changed.emit(_threads)
		if is_instance_valid(_list):
			_render_list()
		if not _pending:
			break
	_refreshing = false

func _new_chat(parent: Control, channel: String, display_name: String) -> ChatThread:
	var view := ChatThread.new()
	parent.add_child(view)
	view.setup(remote, channel, display_name, _drafts)
	return view

## Bord droit de la languette, en coordonnées du viewport.
func tab_end() -> float:
	return _tab.get_global_rect().end.x


func _toggle(open: bool) -> void:
	_open = open
	if open:
		_global_seen = _global_last
		_drawer.show()
		_ensure_global()
		_layout(_layout_key)
	else:
		_release_edit(_drawer)
	if is_instance_valid(_global):
		_global.set_process(false)
	_update_tab()
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_method(_set_slide, _slide, 1.0 if open else 0.0, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if open:
		_tween.tween_callback(func() -> void:
			if is_instance_valid(_global):
				_global.set_process(true))
	else:
		_tween.tween_callback(_drawer.hide)


func _ensure_global() -> void:
	if not is_instance_valid(_global):
		_global = _new_chat(_general_holder, "global", "Tchat général")
		_global.size_flags_vertical = SIZE_EXPAND_FILL


## Tiroir : titre et état de la connexion, choix Général ou Privé, puis une page à la fois.
func _build_drawer() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	_drawer.add_child(box)
	_header = ChatSkin.band(box, ChatSkin.box(Color.TRANSPARENT, 0, 14, 0))
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	_header.add_child(header)
	var titles := NightKit.column()
	titles.alignment = BoxContainer.ALIGNMENT_CENTER
	titles.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(titles)
	_heading = ChatSkin.label("Discussion", 23, ChatSkin.INK, UiNight.PLAYFAIR)
	titles.add_child(_heading)
	var status_row := HBoxContainer.new()
	status_row.add_theme_constant_override("separation", 6)
	titles.add_child(status_row)
	_status_dot = ChatSkin.label("●", 12)
	status_row.add_child(_status_dot)
	_status = ChatSkin.label("", 13)
	status_row.add_child(_status)
	_display_status(remote.status if remote != null else "solo")
	var close := UiNight.round_button("x", "Replier le tchat", 44.0, 22.0)
	close.pressed.connect(func() -> void: _toggle(false))
	header.add_child(close)
	var strip := ChatSkin.band(box, ChatSkin.box(Color.TRANSPARENT, 0, 14, 4))
	_pages = HBoxContainer.new()
	_pages.add_theme_constant_override("separation", 6)
	strip.add_child(_pages)
	_general_holder = VBoxContainer.new()
	_general_holder.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(_general_holder)
	_private_holder = VBoxContainer.new()
	_private_holder.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(_private_holder)
	_private_holder.hide()
	_style_tabs()


func _style_tabs() -> void:
	if _tab_general == null:
		for page: String in ["general", "private"]:
			var made := Button.new()
			made.name = page.capitalize()
			made.pressed.connect(_show_page.bind(page))
			_pages.add_child(made)
		_tab_general = _pages.get_child(0)
		_tab_private = _pages.get_child(1)
	_tab_private.text = "Privé" + ("  %d" % _unread_total if _unread_total > 0 else "")
	_tab_private.accessibility_name = "Messages privés" + (", %d non lus" % _unread_total if _unread_total > 0 else "")
	for button: Button in [_tab_general, _tab_private]:
		var on := (button == _tab_general) == (_page == "general")
		button.custom_minimum_size = Vector2(44, 44)
		button.add_theme_font_override("font", UiNight.font(UiNight.MEDIUM))
		button.add_theme_font_size_override("font_size", 14)
		for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
			button.add_theme_color_override(state, UiNight.GOLD_LIGHT if on else UiNight.SOFT)
		button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
			var face := UiNight.box(UiNight.PICKED if on else (UiNight.TONE if state == "normal" else UiNight.TONE_UP), 20.0, 15.0)
			face.expand_margin_top = -3   # 38 de haut à l'œil, 44 sous le doigt
			face.expand_margin_bottom = -3
			button.add_theme_stylebox_override(state, face)
		button.add_theme_stylebox_override("focus", UiNight.focus(1.0, 20.0))


func _display_status(status: String) -> void:
	var labels := {"online": "En ligne", "reconnecting": "Reconnexion…", "offline": "Hors ligne", "solo": "Mode solo"}
	_status.text = labels.get(status, "Hors ligne")
	_status_dot.add_theme_color_override("font_color", UiNight.MAKE if status == "online" else UiNight.SELL)


func _show_page(page: String) -> void:
	_page = page
	_general_holder.visible = page == "general"
	_private_holder.visible = page == "private"
	if page == "general":
		_global_seen = _global_last
		_release_edit(_private_holder)
		_ensure_global_if_open()
	else:
		_release_edit(_general_holder)
		if _private_holder.get_child_count() == 0:
			_show_inbox()
		refresh_inbox()
	_style_tabs()
	_update_tab()


func _ensure_global_if_open() -> void:
	if _open:
		_ensure_global()


func _release_edit(parent: Control) -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if focus and parent.is_ancestor_of(focus):
		focus.release_focus()
		if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
			DisplayServer.virtual_keyboard_hide()

func _set_slide(value: float) -> void:
	_slide = value
	_layout(_layout_key)

func _process(delta: float) -> void:
	_layout_in -= delta
	if not is_visible_in_tree() or _layout_in > 0:
		return
	_layout_in = 0.10
	var rect := UiTheme.available_rect(size)
	if rect != _layout_key or size != _layout_canvas or _layout_unit != _canvas_units_per_pixel():
		_layout_unit = _canvas_units_per_pixel()
		_layout_canvas = size
		_layout_key = rect
		_layout(rect)

func _canvas_units_per_pixel() -> float:
	if not UiTheme.phone_layout() and not UiTheme.narrow_layout() and is_inside_tree():
		return UiNight.unit()
	var window := UiTheme.window_size()
	return 1.0 / maxf(0.1, minf(window.x / 1920.0, window.y / 1080.0))


## Facteur de réduction du tchat selon la fenêtre (en pixels réels) : 1 dès 1100 px de large, jusqu'à 0,6 en dessous ;
## 1 aussi en portrait (< 566 px) et sur téléphone en paysage (compact et bas), dont la mise en page est propre.
static func shrink_for(area: Vector2, compact: bool) -> float:
	if area.x < 566.0 or (area.y < 566.0 and compact):
		return 1.0
	return clampf(area.x / 1100.0, 0.6, 1.0)


static func tab_target() -> Vector2:
	if UiTheme.phone_layout() and UiTheme.window_size().aspect() > 1:
		return Vector2(UiTheme.sp(PHONE_TAB_WIDTH), UiTheme.sp(PHONE_TAB_HEIGHT))
	var target := Vector2(maxf(70, UiTheme.sp(50)) * TAB_WIDTH, UiTheme.tap() * TAB_HEIGHT)
	if UiTheme.compact_mode() and UiTheme.window_size().aspect() > 1:
		target.x += UiTheme.sp(6)
	return target


func _layout(rect: Rect2) -> void:
	if rect.size.x <= 0:
		return
	# Le papier est composé en pixels de référence, puis converti dans le canevas du jeu.
	var unit := _canvas_units_per_pixel()
	var area := rect.size / unit
	# Fenêtre réduite (navigateur PC) : sous 1100 px de large le tchat rétrécit avec la fenêtre (jusqu'à 60 %), au lieu de garder sa taille fixe.
	# Sur téléphone (paysage bas) et en portrait, la mise en page reste celle d'avant ; à partir de 1100 px elle est inchangée.
	var shrink := shrink_for(area, UiTheme.compact_mode())
	if shrink < 1.0:
		unit *= shrink
		area = rect.size / unit
	var low := area.y < 566
	var portrait := area.x < 566
	var inset := 5.0 if low or portrait else 19.0
	var top := 49.0 if low else (64.0 if portrait else 82.0)
	var bottom := 4.0 if low else 16.0
	var width := clampf(area.x * 0.32, 366.0, 520.0)
	if portrait:
		width = minf(430.0, area.x - 2 * inset)
	elif UiTheme.narrow_layout():
		width = area.x / 3.0
		top = 2.0
	# Quand le clavier réduit la zone, la priorité revient au canal et à sa saisie.
	if area.y < 275:
		top = 2.0
	_header.visible = area.y >= 240
	_header.custom_minimum_size.y = 46 if low else 66
	_heading.add_theme_font_size_override("font_size", 19 if low else 23)
	if not low and not portrait and not UiTheme.narrow_layout():   # sur PC, entre les deux barres
		var hud := get_tree().get_first_node_in_group(&"world_navigation")
		if hud != null and hud.is_visible_in_tree():
			top = (hud.status_bottom() - rect.position.y) / unit + 16.0
			bottom = (rect.end.y - hud.nav_top()) / unit + 16.0
	_heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS   # étroit (1/3 d'écran) : le titre ne force pas la largeur
	if not is_equal_approx(_drawer.scale.x, unit):
		_drawer.scale = Vector2.ONE * unit
		_sharp = false
	if not _sharp and _drawer.visible:   # les textes déjà posés gardent la finesse de l'ancienne échelle : on la leur fait recalculer
		_drawer.oversampling_with_scale = OVERSAMPLING_WITH_SCALE_DISABLED
		_drawer.oversampling_with_scale = OVERSAMPLING_WITH_SCALE_ENABLED
		_sharp = true
	_drawer.size = Vector2(width, minf(845, maxf(1, area.y - top - bottom)))
	_drawer.position = rect.position + Vector2(lerpf(-width - 10, inset, _slide), top) * unit
	if UiTheme.phone_layout() and UiTheme.window_size().aspect() > 1:
		# Même languette au-dessus des emplacements, sur la carte et sur le terrain.
		# Extension purement visuelle derrière la caméra, jamais de cible sous la découpe.
		_tab.custom_minimum_size = tab_target()
		_tab.reset_size()
		_tab_symbols.get_child(0).custom_minimum_size = Vector2.ONE * UiTheme.sp(34)
		_tab_symbols.get_child(1).custom_minimum_size = Vector2.ONE * UiTheme.sp(14)
		var y := maxf(rect.position.y, rect.end.y - UiTheme.sp(PHONE_TAB_CENTER) - _tab.size.y * 0.5)
		var band := UiTheme.row_area(size, rect, y - UiTheme.sp(1), y + _tab.size.y + UiTheme.sp(1))
		_tab.position = Vector2(band.position.x, y)
		for state in ["normal", "hover", "pressed"]:
			var skin := _tab.get_theme_stylebox(state) as StyleBoxFlat
			skin.expand_margin_left = band.position.x
		return
	_tab.custom_minimum_size = Vector2.ONE * UiTheme.tap() if _parcel_mode else tab_target()
	_tab.reset_size()
	_tab.position = rect.position + Vector2(UiTheme.sp(8) if _parcel_mode else 0, rect.size.y - UiTheme.sp(106) - _tab.size.y if _parcel_mode else (rect.size.y - _tab.size.y) / 2)


func set_parcel_mode(on: bool) -> void:
	if UiTheme.phone_layout():
		on = false
	if _parcel_mode == on:
		return
	_parcel_mode = on
	_tab_symbols.visible = not on
	_tab.icon = UiIcon.atlas_texture(UiIcon.Kind.CHAT) if on else null
	_tab.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tab.add_theme_constant_override("icon_max_width", UiTheme.sp(18))
	_layout(UiTheme.safe_rect(size))

func _clear_private() -> void:
	_release_edit(_private_holder)
	_thread = null
	_inbox_scroll = null
	_list = null
	for child in _private_holder.get_children():
		_private_holder.remove_child(child)
		child.queue_free()


func _input(event: InputEvent) -> void:
	if not visible or not _open:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close_top()
		return
	# Un appui hors du tiroir (et de sa languette) le ferme ; une fenêtre modale ouverte garde la priorité.
	var point := Vector2.ZERO
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		point = event.position
	elif event is InputEventScreenTouch and event.pressed:
		point = event.position
	else:
		return
	for modal: ModalBackdrop in get_tree().get_nodes_in_group(&"modal_backdrops"):
		if modal.is_visible_in_tree() and not modal.is_queued_for_deletion():
			return
	if _contains(_drawer, point) or (_tab.visible and _contains(_tab, point)):
		return
	get_viewport().set_input_as_handled()
	_toggle(false)


func _contains(control: Control, point: Vector2) -> bool:
	return Rect2(Vector2.ZERO, control.size).has_point(control.get_global_transform_with_canvas().affine_inverse() * point)


func open_thread(peer: int, display_name: String, _from_inbox := false) -> void:
	_page = "private"
	_general_holder.hide()
	_private_holder.show()
	_clear_private()
	_open_thread_view(peer, display_name)
	_style_tabs()
	if not _open:
		_toggle(true)


func open_inbox(restore := false) -> void:
	if not restore:
		_inbox_y = 0
	_show_page("private")
	if _private_holder.get_child_count() == 0 or _thread != null:
		_show_inbox()
	if not _open:
		_toggle(true)


func _avatar_of(peer: int) -> int:
	return AvatarAtlas.index_in(remote.profiles.get(peer, {})) if remote != null else 0


func _open_thread_view(peer: int, display_name: String) -> void:
	var band := ChatSkin.band(_private_holder, ChatSkin.box(Color.TRANSPARENT, 0, 8, 2))
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	band.add_child(head)
	var back := UiNight.round_button("left", "Retour aux conversations", 44.0, 20.0)
	back.pressed.connect(_back_to_inbox)
	head.add_child(back)
	head.add_child(_portrait(peer, display_name, 32.0))
	var who := NightKit.line(display_name, 15, ChatSkin.INK, UiNight.SEMI)
	head.add_child(who)
	_thread = _new_chat(_private_holder, str(peer), display_name)
	_thread.size_flags_vertical = SIZE_EXPAND_FILL


func _portrait(peer: int, display_name: String, side: float) -> Control:
	var slot := Control.new()
	slot.custom_minimum_size = Vector2(side, side)
	slot.size_flags_vertical = SIZE_SHRINK_CENTER
	slot.mouse_filter = MOUSE_FILTER_IGNORE
	slot.add_child(AvatarAtlas.badge(_avatar_of(peer), display_name, side))
	return slot


func _back_to_inbox() -> void:
	_show_inbox()
	refresh_inbox()


func _show_inbox() -> void:
	_clear_private()
	var scroll := ScrollContainer.new()
	_inbox_scroll = scroll
	UiTheme.touch_scroll(scroll)
	ChatSkin.scrollbar(scroll)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_private_holder.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 1)
	scroll.add_child(_list)
	_render_list()
	scroll.set_deferred("scroll_vertical", _inbox_y)


var _admin_messages: Array = []


func admin_message(title: String, text: String) -> void:
	_admin_messages.push_front(title+"\n"+text)
	if _admin_messages.size()>50:
		_admin_messages.resize(50)
	if is_instance_valid(_list):
		_render_list()


func _render_list() -> void:
	NightWindow.clear_box(_list)
	if _inbox_error != "":
		_list.add_child(NightKit.gap(8))
		_list.add_child(_paragraph(_inbox_error))
		var retry := Button.new()
		retry.text = "Réessayer"
		ChatSkin.button(retry)
		retry.pressed.connect(refresh_inbox)
		_list.add_child(retry)
	elif _threads.is_empty() and _admin_messages.is_empty():
		_list.add_child(NightKit.gap(8))
		_list.add_child(_paragraph("Aucune conversation. Ouvre la fiche d'un joueur depuis le classement pour lui écrire." if remote != null else "La messagerie nécessite le mode en ligne."))
	for text: String in _admin_messages:
		_list.add_child(_paragraph("Empire World · " + text, ChatSkin.INK, UiNight.TONE))
	for entry: Dictionary in _threads:
		_list.add_child(_inbox_row(entry))


func _paragraph(text: String, color := ChatSkin.MUTED, fill := Color.TRANSPARENT) -> Label:
	var words := NightKit.paragraph(text, 14, color)
	words.add_theme_stylebox_override("normal", ChatSkin.box(fill, 10, 14, 10 if fill.a > 0.0 else 0))
	return words


## Une conversation : avatar, nom, aperçu du dernier message, nombre de non-lus.
func _inbox_row(entry: Dictionary) -> NightKit.Row:
	var name := str(entry.get("username", entry.name))
	var count := int(entry.unread)
	var row := NightKit.Row.new(1.0, _portrait(int(entry.peer), name, 40.0), name, str(entry.body).replace("\n", " "))
	row.name = "Peer%d" % int(entry.peer)
	row.title.add_theme_font_size_override("font_size", 15)
	row.sub.add_theme_font_size_override("font_size", 13)
	row.custom_minimum_size.y = 60
	if count > 0:
		row.sub.add_theme_color_override("font_color", ChatSkin.INK)
		row.show_value(str(count), "", ChatSkin.GOLD)
	row.button.accessibility_name = name + (", %d non lus" % count if count > 0 else "")
	row.pressed.connect(open_thread.bind(int(entry.peer), name))
	return row


func close_top() -> bool:
	if _open:
		if _page == "private" and _thread != null:
			_back_to_inbox()
		else:
			_toggle(false)
		return true
	return false


func reset_session() -> void:
	_admin_messages.clear()
	_generation += 1
	_mention_revision += 1
	_set_mentioned(false)
	_refreshing = false
	_clear_private()
	_page = "general"
	_general_holder.show()
	_private_holder.hide()
	_toggle(false)
	if _global:
		_general_holder.remove_child(_global)
		_global.queue_free()
		_global = null
	_threads.clear()
	_drafts.clear()
	_global_seen = 0
	_global_last = 0
	_unread_total = 0
	_style_tabs()
	unread_changed.emit(0)
	threads_changed.emit([])
	hide()
