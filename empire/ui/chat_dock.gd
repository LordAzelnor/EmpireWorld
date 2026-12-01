class_name ChatDock
extends Control
## Couche indépendante des vues de gestion : leur sélection et leur défilement sont conservés.
signal unread_changed(count: int)
signal threads_changed(threads: Array)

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
var _layout_in := 0.0
var _unread_total := 0
var _arrow: UiIcon

func setup(authority: RemoteAuthority) -> void:
	remote = authority
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(_drawer)
	_drawer.mouse_filter = MOUSE_FILTER_STOP
	_drawer.add_theme_stylebox_override("panel", UiTheme.a_box(UiTheme.A_BG, UiTheme.A_BORDER, 0, 4, UiTheme.sp(10)))
	_drawer.hide()
	_build_drawer()
	var glyph_size := UiTheme.fs(40, 25)
	var glyph := UiIcon.make(UiIcon.Kind.CHAT, glyph_size)
	_tab.add_child(glyph)
	glyph.set_anchors_and_offsets_preset(PRESET_CENTER_LEFT)
	glyph.position.x = UiTheme.sp(3)
	glyph.offset_top = -glyph_size * 0.5
	glyph.offset_bottom = glyph_size * 0.5
	_tab.custom_minimum_size.x = maxf(70, UiTheme.sp(50)) * 1.25
	_tab.tooltip_text = "Tchat global"
	_tab.accessibility_name = "Tchat global"
	UiTheme.atlas_button(_tab, "secondary", UiTheme.tap(), UiTheme.fs(22, 15))
	_tab.alignment = HORIZONTAL_ALIGNMENT_CENTER
	var arrow_size: float = glyph_size * 0.62
	_arrow = UiIcon.make(UiIcon.Kind.NEXT, arrow_size)   # flèche dessinée (pas de glyphe de police)
	_tab.add_child(_arrow)
	_arrow.set_anchors_and_offsets_preset(PRESET_CENTER_RIGHT)
	_arrow.offset_left = -arrow_size - UiTheme.sp(6)
	_arrow.offset_right = -UiTheme.sp(6)
	_arrow.offset_top = -arrow_size * 0.5
	_arrow.offset_bottom = arrow_size * 0.5
	_mention_badge = UiTheme.a_label("@", UiTheme.fs(20, 13), UiTheme.A_BG, true)
	_mention_badge.name = "MentionBadge"
	_mention_badge.mouse_filter = MOUSE_FILTER_IGNORE
	var badge_style := UiTheme.a_box(UiTheme.A_ACTION, UiTheme.A_ACTION, 0, 12, 3)
	badge_style.content_margin_top = 0
	badge_style.content_margin_bottom = 0
	_mention_badge.add_theme_stylebox_override("normal", badge_style)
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
	_tab.custom_minimum_size.y = maxf(_tab.get_minimum_size().y, UiTheme.tap()) * 1.25
	_tab.add_theme_font_size_override("font_size", UiTheme.fs(25, 17))
	_update_tab()
	if remote != null:
		remote.chat_event.connect(_event)
		remote.chat_connected.connect(_connected)
		_connected()

func _refresh_mentions() -> void:
	_mention_revision += 1
	var revision := _mention_revision
	var result := await remote.chat_request("mentions")
	if revision == _mention_revision and not result.has("error"):
		_set_mentioned(bool(result.unread))

func _set_mentioned(unread: bool) -> void:
	_mention_badge.visible = unread
	_tab.accessibility_name = "Tchat global · mention non lue" if unread else "Tchat global"

func _connected() -> void:
	_refresh_mentions()
	refresh_inbox()
	var gen := _generation
	var r := await remote.chat_request("global")
	if gen == _generation and not r.has("error") and not r.messages.is_empty():
		_global_last = maxi(_global_last, int(r.messages.back().id))
		_update_tab()

func _event(event: Dictionary) -> void:
	if not visible:
		return
	if event.type == "chat_mentions_read":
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

func _update_tab() -> void:
	_arrow.kind = UiIcon.Kind.BACK if _open else UiIcon.Kind.NEXT
	_arrow.queue_redraw()
	_tab.text = "•" if not _open and _global_last > _global_seen else ""
	if _tab_general != null:
		var fresh: bool = _page != "general" and _global_last > _global_seen
		_tab_general.text = "Général" + (" •" if fresh else "")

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

func _toggle(open: bool) -> void:
	_open = open
	if open:
		_global_seen = _global_last
		_drawer.show()
		_ensure_global()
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


## Tiroir : en-tête (onglets Général / Privé, fermeture) puis une page à la fois.
func _build_drawer() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", UiTheme.sp(8))
	_drawer.add_child(box)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", UiTheme.sp(6))
	box.add_child(header)
	_tab_general = Button.new()
	_tab_general.text = "Général"
	_tab_general.size_flags_horizontal = SIZE_EXPAND_FILL
	_tab_general.pressed.connect(_show_page.bind("general"))
	header.add_child(_tab_general)
	_tab_private = Button.new()
	_tab_private.size_flags_horizontal = SIZE_EXPAND_FILL
	_tab_private.pressed.connect(_show_page.bind("private"))
	header.add_child(_tab_private)
	var close := Button.new()
	close.text = "×"
	close.accessibility_name = "Fermer"
	UiTheme.atlas_button(close, "secondary", UiTheme.tap(), UiTheme.fs(26, 18))
	close.pressed.connect(func() -> void: _toggle(false))
	header.add_child(close)
	_general_holder = VBoxContainer.new()
	_general_holder.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(_general_holder)
	_private_holder = VBoxContainer.new()
	_private_holder.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(_private_holder)
	_private_holder.hide()
	_style_tabs()


func _style_tabs() -> void:
	_tab_private.text = "Privé" + (" (%d)" % _unread_total if _unread_total > 0 else "")
	_tab_private.accessibility_name = "Messages privés" + (", %d non lus" % _unread_total if _unread_total > 0 else "")
	var fs := UiTheme.fs(24, 15)
	UiTheme.atlas_button(_tab_general, "primary" if _page == "general" else "secondary", UiTheme.tap(), fs)
	UiTheme.atlas_button(_tab_private, "primary" if _page == "private" else "secondary", UiTheme.tap(), fs)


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
	if rect != _layout_key:
		_layout_key = rect
		_layout(rect)

func _layout(rect: Rect2) -> void:
	if rect.size.x <= 0:
		return
	var w := minf(maxf(640, UiTheme.sp(330)), rect.size.x * 0.66)
	var pad := float(UiTheme.sp(4))
	var h := maxf(1, rect.size.y - 2 * pad)
	_drawer.size = Vector2(w, h)
	_drawer.position = rect.position + Vector2(-(1.0 - _slide) * w, pad)
	_tab.position = rect.position + Vector2(_slide * w, (rect.size.y - _tab.size.y) / 2)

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
	if _contains(_drawer, point) or _contains(_tab, point):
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
	return int(remote.profiles.get(peer, {}).get("avatar", 0)) if remote != null else 0


func _open_thread_view(peer: int, display_name: String) -> void:
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", UiTheme.sp(8))
	_private_holder.add_child(head)
	var back := Button.new()
	back.text = "‹ Conversations"
	back.accessibility_name = "Retour aux conversations"
	UiTheme.atlas_button(back, "secondary", UiTheme.tap(), UiTheme.fs(22, 14))
	back.pressed.connect(_back_to_inbox)
	head.add_child(back)
	var side := float(UiTheme.fs(44, 30))
	var slot := Control.new()
	slot.custom_minimum_size = Vector2(side, side)
	slot.size_flags_vertical = SIZE_SHRINK_CENTER
	slot.add_child(AvatarAtlas.badge(_avatar_of(peer), display_name, side))
	head.add_child(slot)
	var who := UiTheme.a_label(display_name, UiTheme.fs(28, 17), UiTheme.A_TEXT, true)
	who.size_flags_horizontal = SIZE_EXPAND_FILL
	who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(who)
	_thread = _new_chat(_private_holder, str(peer), display_name)
	_thread.size_flags_vertical = SIZE_EXPAND_FILL


func _back_to_inbox() -> void:
	_show_inbox()
	refresh_inbox()


func _show_inbox() -> void:
	_clear_private()
	var scroll := ScrollContainer.new()
	_inbox_scroll = scroll
	UiTheme.touch_scroll(scroll)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_private_holder.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", UiTheme.sp(6))
	scroll.add_child(_list)
	_render_list()
	scroll.set_deferred("scroll_vertical", _inbox_y)


func _render_list() -> void:
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	if _inbox_error != "":
		var retry := Button.new()
		retry.text = _inbox_error + " · Réessayer"
		UiTheme.atlas_button(retry, "secondary", UiTheme.tap(), UiTheme.fs(22, 14))
		retry.pressed.connect(refresh_inbox)
		_list.add_child(retry)
	elif _threads.is_empty():
		var empty := UiTheme.a_label("Aucune conversation. Ouvre la fiche d'un joueur depuis le classement pour lui écrire." if remote != null else "La messagerie nécessite le mode en ligne.", UiTheme.fs(24, 14), UiTheme.A_SOFT)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_list.add_child(empty)
	for entry: Dictionary in _threads:
		_list.add_child(_inbox_row(entry))


## Une conversation : avatar, nom, aperçu du dernier message, pastille de non-lus.
func _inbox_row(entry: Dictionary) -> Button:
	var name := str(entry.get("username", entry.name))
	var count := int(entry.unread)
	var side := float(UiTheme.fs(48, 34))
	var btn := Button.new()
	UiTheme.atlas_button(btn, "secondary", maxf(side + 2.0 * UiTheme.sp(10), float(UiTheme.fs(88, 62))), UiTheme.fs(22, 14))
	btn.accessibility_name = name + (", %d non lus" % count if count > 0 else "")
	btn.pressed.connect(open_thread.bind(int(entry.peer), name))
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	margin.mouse_filter = MOUSE_FILTER_IGNORE
	for side_name in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side_name, UiTheme.sp(8))
	btn.add_child(margin)
	var line := HBoxContainer.new()
	line.mouse_filter = MOUSE_FILTER_IGNORE
	line.add_theme_constant_override("separation", UiTheme.sp(10))
	margin.add_child(line)
	var slot := Control.new()
	slot.custom_minimum_size = Vector2(side, side)
	slot.mouse_filter = MOUSE_FILTER_IGNORE
	slot.size_flags_vertical = SIZE_SHRINK_CENTER
	slot.add_child(AvatarAtlas.badge(_avatar_of(int(entry.peer)), name, side))
	line.add_child(slot)
	var col := VBoxContainer.new()
	col.mouse_filter = MOUSE_FILTER_IGNORE
	col.size_flags_horizontal = SIZE_EXPAND_FILL
	col.size_flags_vertical = SIZE_SHRINK_CENTER
	line.add_child(col)
	var who := UiTheme.a_label(name, UiTheme.fs(23, 14), UiTheme.A_TEXT, true)
	who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	who.clip_text = true
	col.add_child(who)
	var preview := UiTheme.a_label(str(entry.body).replace("\n", " "), UiTheme.fs(20, 12), UiTheme.A_ACTION if count > 0 else UiTheme.A_SOFT)
	preview.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	preview.clip_text = true
	col.add_child(preview)
	if count > 0:
		var pill := UiTheme.a_label(str(count), UiTheme.fs(20, 13), UiTheme.A_BG, true)
		var pill_style := UiTheme.a_box(UiTheme.A_ACTION, UiTheme.A_ACTION, 0, 12, 8)
		pill_style.content_margin_top = 0
		pill_style.content_margin_bottom = 0
		pill.add_theme_stylebox_override("normal", pill_style)
		pill.size_flags_vertical = SIZE_SHRINK_CENTER
		pill.mouse_filter = MOUSE_FILTER_IGNORE
		line.add_child(pill)
	return btn


func close_top() -> bool:
	if _open:
		if _page == "private" and _thread != null:
			_back_to_inbox()
		else:
			_toggle(false)
		return true
	return false


func reset_session() -> void:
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
