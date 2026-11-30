class_name ChatDock
extends Control
## Couche indépendante des vues de gestion : leur sélection et leur défilement sont conservés.
signal unread_changed(count: int)

var remote: RemoteAuthority
var _tab := Button.new()
var _mention_badge: Label
var _mention_revision := 0
var _drawer := PanelContainer.new()
var _shade := ModalBackdrop.new()
var _modal := PanelContainer.new()
var _thread: ChatThread
var _global: ChatThread
var _inbox_scroll: ScrollContainer
var _inbox_y := 0
var _list: VBoxContainer
var _threads: Array = []
var _drafts: Dictionary = {}
var _from_inbox := false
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
var _previous_focus: WeakRef

func setup(authority: RemoteAuthority) -> void:
	remote = authority
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(_drawer)
	_drawer.mouse_filter = MOUSE_FILTER_STOP
	_drawer.add_theme_stylebox_override("panel", UiTheme.panel())
	_drawer.hide()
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
	_tab.text = "▸"
	UiTheme.atlas_button(_tab, "secondary", UiTheme.tap(), UiTheme.fs(22, 15))
	_tab.alignment = HORIZONTAL_ALIGNMENT_RIGHT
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
	_tab.pressed.connect(func() -> void: _toggle(not _open))
	add_child(_tab)
	_tab.custom_minimum_size.y = maxf(_tab.get_minimum_size().y, UiTheme.tap()) * 1.25
	_tab.add_theme_font_size_override("font_size", UiTheme.fs(25, 17))
	_update_tab()
	add_child(_shade)
	_shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_shade.color = Color(0.025, 0.08, 0.09, 0.72)
	_shade.mouse_filter = MOUSE_FILTER_STOP
	_shade.hide()
	_shade.panel = _modal
	_shade.dismissed.connect(close_top)
	_modal.mouse_filter = MOUSE_FILTER_STOP
	_shade.add_child(_modal)
	_modal.add_theme_stylebox_override("panel", UiTheme.panel())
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
		if _open:
			_global_seen = _global_last
		_update_tab()
		if is_instance_valid(_global):
			_global.receive(event)
		return
	if is_instance_valid(_thread):
		_thread.receive(event)
	refresh_inbox()

func _update_tab() -> void:
	_tab.text = "◀" if _open else "▸"
	if not _open and _global_last > _global_seen:
		_tab.text += " •"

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
			unread_changed.emit(int(r.total))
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
		if not is_instance_valid(_global):
			_global = _new_chat(_drawer, "global", "Tchat global")
			_global.closed.connect(func() -> void: _toggle(false))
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
		_tween.tween_callback(_global.set_process.bind(true))
	else:
		_tween.tween_callback(_drawer.hide)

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
	var w := minf(maxf(570, UiTheme.sp(310)), rect.size.x * 0.62)
	var pad := float(UiTheme.sp(4))
	var h := maxf(1, rect.size.y - 2 * pad)
	_drawer.size = Vector2(w, h)
	_drawer.position = rect.position + Vector2(-(1.0 - _slide) * w, pad)
	_tab.position = rect.position + Vector2(_slide * w, (rect.size.y - _tab.size.y) / 2)
	var mw := minf(maxf(780, rect.size.x * 0.56), rect.size.x - 2 * pad)
	var mh := minf(820, h)
	_modal.size = Vector2(mw, mh)
	_modal.position = rect.get_center() - _modal.size / 2

func _clear_modal() -> void:
	_release_edit(_modal)
	_thread = null
	_list = null
	_inbox_scroll = null
	for child in _modal.get_children():
		_modal.remove_child(child)
		child.queue_free()

func _enter_modal() -> void:
	if not _shade.visible:
		var origin := get_viewport().gui_get_focus_owner()
		_previous_focus = weakref(origin) if origin else null
	_shade.show()


func _input(event: InputEvent) -> void:
	if visible and (_open or _shade.visible) and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close_top()


func open_thread(peer: int, display_name: String, from_inbox := false) -> void:
	if from_inbox and _inbox_scroll:
		_inbox_y = _inbox_scroll.scroll_vertical
	_clear_modal()
	if _open:
		_toggle(false)
	_from_inbox = from_inbox
	_enter_modal()
	_thread = _new_chat(_modal, str(peer), display_name)
	_thread.closed.connect(close_top)

func open_inbox(restore := false) -> void:
	if not restore:
		_inbox_y = 0
	_clear_modal()
	if _open:
		_toggle(false)
	_enter_modal()
	var box := VBoxContainer.new()
	_modal.add_child(box)
	var header := HBoxContainer.new()
	box.add_child(header)
	var title := UiTheme.a_label("Messagerie", UiTheme.fs(34, 18), UiTheme.A_TEXT, true)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(title)
	var close := Button.new()
	close.text = "×"
	close.accessibility_name = "Fermer"
	UiTheme.atlas_button(close, "secondary", UiTheme.tap(), UiTheme.fs(26, 18))
	close.pressed.connect(close_top)
	header.add_child(close)
	var scroll := ScrollContainer.new()
	_inbox_scroll = scroll
	UiTheme.touch_scroll(scroll)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(_list)
	_render_list()
	scroll.set_deferred("scroll_vertical", _inbox_y)
	refresh_inbox()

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
		_list.add_child(UiTheme.a_label("Aucune conversation" if remote != null else "La messagerie nécessite le mode en ligne.", UiTheme.fs(24, 14), UiTheme.A_SOFT))
	for entry: Dictionary in _threads:
		var btn := Button.new()
		var count := int(entry.unread)
		btn.text = str(entry.get("username",entry.name)) + (" · %d non lu%s" % [count, "s" if count > 1 else ""] if count > 0 else "") + "\n" + str(entry.body).replace("\n", " ")
		btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		UiTheme.atlas_button(btn, "secondary", UiTheme.tap(), UiTheme.fs(23, 14))
		btn.pressed.connect(open_thread.bind(int(entry.peer), str(entry.get("username",entry.name)), true))
		_list.add_child(btn)

func close_top() -> bool:
	if _shade.visible:
		if _thread and _from_inbox:
			open_inbox(true)
		else:
			_clear_modal()
			_shade.hide()
			if _previous_focus:
				var origin: Control = _previous_focus.get_ref()
				if origin and origin.is_visible_in_tree():
					origin.grab_focus()
				_previous_focus = null
		return true
	if _open:
		_toggle(false)
		return true
	return false

func reset_session() -> void:
	_generation += 1
	_mention_revision += 1
	_set_mentioned(false)
	_refreshing = false
	_clear_modal()
	_shade.hide()
	_toggle(false)
	if _global:
		_drawer.remove_child(_global)
		_global.queue_free()
		_global = null
	_threads.clear()
	_drafts.clear()
	_global_seen = 0
	_global_last = 0
	unread_changed.emit(0)
	hide()
