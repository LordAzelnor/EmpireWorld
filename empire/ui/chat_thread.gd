class_name ChatThread
extends VBoxContainer
## Un compositeur appartient à un seul canal durant toute sa vie.

var remote: RemoteAuthority
var channel: String
var correspondent: String
var drafts: Dictionary
var _scroll := ScrollContainer.new()
var _rows := VBoxContainer.new()
var _older := Button.new()
var _latest := Button.new()
var _edit := LineEdit.new()
var _send := Button.new()
var _notice: Label
var _empty: Label
var _badges: Array = []   # [{slot, author, name}] : repeints quand les profils (avatars) changent
var _messages: Dictionary = {}
var _unread: Dictionary = {}
var _sending := false
var _loading := false
var _catch_up := false
# Curseur de la dernière page confirmée. Un message WSS peut précéder la réponse HTTP
# ou la première trame de reconnexion ; il ne doit pas faire sauter la page manquante.
var _page_tail := 0
var _events_since_page := 0
var _has_older := false
var _retry_direction := "before"
var _initial := false
var _positioning := 0
var _reading := false
var _read_timer := 0.0

func setup(authority: RemoteAuthority, destination: String, display_name: String, saved: Dictionary) -> void:
	remote = authority
	channel = destination
	correspondent = display_name
	drafts = saved
	_older.text = "Messages précédents"
	_style(_older)
	_older.hide()
	_older.pressed.connect(func() -> void: _load(_retry_direction))
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	UiTheme.touch_scroll(_scroll)
	add_child(_scroll)
	_rows.size_flags_horizontal = SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", UiTheme.sp(6))
	var history := VBoxContainer.new()
	history.size_flags_horizontal = SIZE_EXPAND_FILL
	_scroll.add_child(history)
	history.add_child(_older)
	history.add_child(_rows)
	_empty = UiTheme.a_label("", UiTheme.fs(23, 14), UiTheme.A_SOFT)
	_rows.add_child(_empty)
	_style(_latest)
	_latest.text = "↓ Messages récents"
	_latest.tooltip_text = "Voir les messages les plus récents"
	_latest.pressed.connect(_bottom)
	add_child(_latest)
	_latest.hide()
	_notice = UiTheme.a_label("", UiTheme.fs(20, 12), UiTheme.A_WARN)
	add_child(_notice)
	_notice.hide()
	var composer := HBoxContainer.new()
	add_child(composer)
	_edit.placeholder_text = "Écrire à tous…" if channel == "global" else "Écrire à " + correspondent + "…"
	_edit.accessibility_name = "Message pour " + correspondent
	_edit.max_length = 500
	_edit.size_flags_horizontal = SIZE_EXPAND_FILL
	_edit.add_theme_font_size_override("font_size", UiTheme.fs(24, 16))
	_edit.add_theme_color_override("font_color", UiTheme.A_TEXT)
	_edit.add_theme_color_override("caret_color", UiTheme.A_ACTION)
	_edit.add_theme_stylebox_override("normal", UiTheme.a_box(UiTheme.A_BG, UiTheme.A_BORDER, 0, 4, 10))
	var edit_focus: StyleBoxFlat = UiTheme.a_box(UiTheme.A_BG, UiTheme.A_FOCUS, 0, 4, 10)
	edit_focus.set_border_width_all(2)
	_edit.add_theme_stylebox_override("focus", edit_focus)
	composer.add_child(_edit)
	_send.text = "Envoyer"
	UiTheme.atlas_button(_send, "primary", UiTheme.tap(), UiTheme.fs(24, 15))
	composer.add_child(_send)
	_send.pressed.connect(_submit)
	_edit.text_submitted.connect(func(_text: String) -> void: _submit())
	var draft: Dictionary = drafts.get(channel, {})
	_edit.text = str(draft.get("body", ""))
	if draft.has("send_id"):
		_send.text = "Réessayer"
	_edit.text_changed.connect(func(value: String) -> void:
		drafts[channel] = {"body": value}
		_send.text = "Envoyer")
	if remote == null:
		_empty.text = "La messagerie nécessite le mode en ligne."
		_edit.editable = false
		_send.disabled = true
		return
	if channel == "global":
		var picker := ChatMentionPicker.new()
		add_child(picker)
		move_child(picker, _scroll.get_index() + 1)
		picker.setup(remote, _edit)
		picker.visibility_changed.connect(func() -> void: _scroll.visible = not picker.visible)
	remote.chat_connected.connect(_reconnect)
	remote.profiles_changed.connect(_repaint_badges)
	_load("")

func _style(button: Button) -> void:
	UiTheme.atlas_button(button, "secondary", UiTheme.tap(), UiTheme.fs(22, 14))

func _reconnect() -> void:
	if _loading:
		_catch_up = true
	else:
		_load("after" if _initial else "")

func _load(direction: String) -> void:
	if _loading or remote == null:
		return
	_loading = true
	_older.disabled = true
	var path := channel
	if direction == "after":
		path += "?after=%d" % _page_tail
	elif direction == "before" and not _messages.is_empty():
		path += "?before=%d" % int(_messages.keys().min())
	var r := await remote.chat_request(path)
	if not is_inside_tree() or is_queued_for_deletion():
		return
	_loading = false
	_older.disabled = false
	if r.has("error"):
		_notice.text = str(r.error)
		_notice.show()
		_retry_direction = direction
		_older.text = "Réessayer le chargement"
		_older.show()
		return
	_retry_direction = "before"
	_older.text = "Messages précédents"
	if direction != "before" and not r.messages.is_empty():
		_page_tail = maxi(_page_tail, int(r.messages.back().id))
	if direction != "before":
		_events_since_page = 0
	if direction != "after":
		_has_older = bool(r.more)
	_older.visible = _has_older
	if _send.text != "Réessayer":
		_notice.hide()
	_merge(r.messages, direction == "before" and _initial)
	_initial = true
	if _messages.is_empty():
		_empty.text = "Commence la discussion"
	if _catch_up or (direction == "after" and bool(r.more)):
		_catch_up = false
		_reconnect()

func _submit() -> void:
	if remote == null or _sending or _edit.text.strip_edges().is_empty():
		return
	var draft: Dictionary = drafts.get(channel, {}).duplicate()
	draft.body = _edit.text
	if not draft.has("send_id"):
		draft.send_id = GameCommand.new_id()
	drafts[channel] = draft
	_sending = true
	_send.disabled = true
	_edit.editable = false
	var result := await remote.chat_request(channel, draft)
	if not is_inside_tree() or is_queued_for_deletion():
		return
	_sending = false
	_edit.editable = true
	_send.disabled = false
	if result.has("error"):
		_notice.text = str(result.error)
		_notice.show()
		_send.text = "Réessayer"
	else:
		_merge([result.message], false)
		drafts.erase(channel)
		_edit.clear()
		_send.text = "Envoyer"
		_notice.hide()

func _is_own(msg: Dictionary) -> bool:
	if msg.has("is_own"):
		return bool(msg.is_own)
	# Compatibilité avec une passerelle antérieure pendant le déploiement.
	return remote.holding_id > 0 and remote.holding_id == int(msg.author_id)

func receive(event: Dictionary) -> void:
	if event.type in ["chat_read", "chat_mentions_read"]:
		if event.type == "chat_mentions_read" or str(int(event.peer)) == channel:
			for id in event.ids:
				_unread.erase(int(id))
		return
	var msg: Dictionary = event.message
	var target := "global"
	if msg.recipient_id != null:
		target = str(int(msg.recipient_id) if _is_own(msg) else int(msg.author_id))
	if target == channel:
		_merge([msg], false)
		_events_since_page += 1
		if _events_since_page >= 30 and not _loading:
			_reconnect()

func _at_bottom() -> bool:
	var bar := _scroll.get_v_scroll_bar()
	return bar.max_value - bar.page - bar.value <= 2.0

func _bottom() -> void:
	_scroll.scroll_vertical = ceili(_scroll.get_v_scroll_bar().max_value)
	_latest.hide()

## Mentions « @pseudo » : même motif que le sélecteur de mentions (ChatMentionPicker).
const MENTION_PATTERN: String = "(?<![\\p{L}\\p{N}_.@-])@[\\p{L}\\p{N}_.-]*[\\p{L}\\p{N}_]"
static var _mention_re: RegEx = null


## Texte d'un message en BBCode : le texte du joueur est neutralisé (« [ » littéral), les mentions passent en gras ;
## celles qui visent `me` (mon pseudo) prennent en plus la couleur d'accent.
static func mention_bbcode(text: String, me: String = "") -> String:
	if _mention_re == null:
		_mention_re = RegEx.create_from_string(MENTION_PATTERN)
	var safe: String = text.replace("[", "[lb]")
	var out := ""
	var at := 0
	for m in _mention_re.search_all(safe):
		var tag: String = m.get_string()
		out += safe.substr(at, m.get_start() - at)
		var mine: bool = me != "" and tag.substr(1).to_lower() == me.to_lower()
		out += ("[b][color=#%s]%s[/color][/b]" % [UiTheme.A_FOCUS.to_html(false), tag]) if mine else "[b]%s[/b]" % tag
		at = m.get_end()
	return out + safe.substr(at)


func _body_label(text: String) -> RichTextLabel:
	var size: int = UiTheme.fs(24, 15)
	var body := RichTextLabel.new()
	body.bbcode_enabled = true
	body.fit_content = true
	body.scroll_active = false
	body.selection_enabled = false
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE   # le défilement tactile passe à la liste
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_horizontal = SIZE_EXPAND_FILL
	body.add_theme_font_size_override("normal_font_size", size)
	body.add_theme_font_size_override("bold_font_size", size)
	body.add_theme_font_override("bold_font", UiTheme.bold_font())
	body.add_theme_color_override("default_color", UiTheme.A_TEXT)
	body.text = mention_bbcode(text, remote.username if remote != null else "")
	return body


func _merge(batch: Array, prepend: bool) -> void:
	if batch.is_empty():
		return
	var follow := not prepend and (_at_bottom() or not _initial)
	var old_anchor: Control
	var anchor_y := 0.0
	if prepend:
		for row in _rows.get_children():
			if row.visible and row.get_global_rect().end.y > _scroll.global_position.y:
				old_anchor = row
				anchor_y = row.global_position.y
				break
	var added := false
	for msg: Dictionary in batch:
		var id := int(msg.id)
		if _messages.has(id):
			continue
		var own := _is_own(msg)
		var seconds := int(float(msg.time_ms) / 1000.0)
		var local: Dictionary = Time.get_datetime_dict_from_unix_time(seconds + int(Time.get_time_zone_from_system().bias) * 60)
		var stamp := "%02d/%02d · %02d:%02d" % [local.day, local.month, local.hour, local.minute]
		var author: String = str(msg.author_username) if msg.has("author_username") else str(msg.author_name)
		var row := PanelContainer.new()
		row.size_flags_horizontal = SIZE_EXPAND_FILL
		var box: StyleBoxFlat = UiTheme.a_box(UiTheme.A_PANEL.lightened(0.07), UiTheme.A_ACTION.darkened(0.2) if own else UiTheme.A_BORDER, 0, 4, UiTheme.sp(8))
		row.add_theme_stylebox_override("panel", box)
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", UiTheme.sp(8))
		row.add_child(line)
		var side: float = float(UiTheme.fs(44, 30))
		var slot := Control.new()
		slot.custom_minimum_size = Vector2(side, side)
		slot.size_flags_vertical = SIZE_SHRINK_BEGIN
		line.add_child(slot)
		_badges.append({"slot": slot, "author": int(msg.author_id), "name": author, "side": side})
		_paint_badge(_badges.back())
		var col := VBoxContainer.new()
		col.size_flags_horizontal = SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 2)
		line.add_child(col)
		var head := HBoxContainer.new()
		col.add_child(head)
		var who := UiTheme.a_label(author, UiTheme.fs(21, 13), UiTheme.A_ACTION if own else UiTheme.A_TEXT, true)
		who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		who.size_flags_horizontal = SIZE_EXPAND_FILL
		head.add_child(who)
		head.add_child(UiTheme.a_label(stamp, UiTheme.fs(17, 11), UiTheme.A_SOFT))
		col.add_child(_body_label(str(msg.body)))
		_rows.add_child(row)
		_messages[id] = row
		if bool(msg.get("mention_unread", false)) or (channel != "global" and not own and msg.read_at == null):
			_unread[id] = row
		added = true
	if not added:
		return
	_empty.hide()
	var keys := _messages.keys()
	keys.sort()
	for i in keys.size():
		_rows.move_child(_messages[keys[i]], i)
	_positioning += 1
	await get_tree().process_frame
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if not is_inside_tree():
		return
	if is_instance_valid(old_anchor):
		_scroll.scroll_vertical += roundi(old_anchor.global_position.y - anchor_y)
	elif follow:
		_bottom()
	else:
		_latest.show()
	_positioning -= 1

## Avatar du joueur `author` (profil public, ou compte pour soi) dans sa pastille.
func _avatar_of(author: int) -> int:
	if remote == null:
		return 0
	if author == remote.holding_id:
		return int(remote.account.get("avatar", 0))
	return int(remote.profiles.get(author, {}).get("avatar", 0))


func _paint_badge(entry: Dictionary) -> void:
	var slot: Control = entry["slot"]
	if not is_instance_valid(slot):
		return
	for c in slot.get_children():
		slot.remove_child(c)
		c.queue_free()
	slot.add_child(AvatarAtlas.badge(_avatar_of(int(entry["author"])), str(entry["name"]), float(entry["side"])))


func _repaint_badges() -> void:
	for entry: Dictionary in _badges:
		_paint_badge(entry)


func _process(dt: float) -> void:
	if remote == null or not _scroll.is_visible_in_tree() or not _initial or _positioning > 0:
		return
	if _at_bottom():
		_latest.hide()
	_read_timer -= dt
	if _read_timer > 0 or _reading or _unread.is_empty() or not get_window().has_focus():
		return
	_read_timer = 0.25
	var visible_ids := []
	var area := _scroll.get_global_rect()
	for id in _unread:
		if area.intersects((_unread[id] as Control).get_global_rect()):
			visible_ids.append(id)
		if visible_ids.size() == 100:
			break
	if visible_ids.is_empty():
		return
	_reading = true
	var result := await remote.chat_request(channel + "/read", {"ids": visible_ids})
	_reading = false
	if not result.has("error"):
		for id in visible_ids:
			_unread.erase(id)
